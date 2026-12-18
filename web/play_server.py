#!/usr/bin/env python3
"""Playable 2D browser client server for dota2.c (stdlib + ctypes only).

Runs a live 1v1 Mid Shadow Fiend match or full 5v5 Dota 2 match (10 heroes,
22 towers + 2 Ancients, Roshan, wards, neutral camps) from
`build/libdota2_cpu.so` at 30 Hz. In 5v5 mode the human controls hero slot 0
with four allied scripted bots, or in spectator mode ten scripted AI bots
battle across all three lanes. Game mode (1v1/5v5) and the 10-hero draft can
be switched live over HTTP without restarting.

If `--map` is omitted, `build/dota_742.d2map` is auto-detected when present and
the synthetic mid arena is used otherwise.

Usage:
  python3 web/play_server.py --port 8765 [--mode 1v1|5v5] [--lineup 1,11,...] [--map path.d2map] [--bot scripted|ppo|none] [--spectator]
Open http://127.0.0.1:8765/
"""

from __future__ import annotations

import argparse
import base64
import ctypes
import json
import math
import os
import re
import select
import signal
import socket
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple
from urllib.parse import parse_qs, unquote, urlsplit

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_LIB = REPO_ROOT / "build" / "libdota2_cpu.so"
DEFAULT_MAP = REPO_ROOT / "build" / "dota_742.d2map"
WEB_DIR = Path(__file__).resolve().parent
HEROES_HEADER = REPO_ROOT / "include" / "dota2_heroes_742.h"
ABILITIES_HEADER = REPO_ROOT / "include" / "dota2_abilities_742.h"
ASSETS_ROOT = REPO_ROOT / "build" / "assets"
REPLAY_DIR = REPO_ROOT / "build" / "replays"
PREFERRED_REPLAY = REPLAY_DIR / "9145684445_laning_30hz.d2rep"

try:
    from replay_parity import ReplayParityController
except Exception:
    try:
        from .replay_parity import ReplayParityController
    except Exception:
        ReplayParityController = None


def _cn(v: Any, nd: int = 2) -> Any:
    """Compact numeric wire value: finite, rounded, integral floats as ints."""
    if isinstance(v, float):
        if not math.isfinite(v):
            return 0
        r = round(v, nd)
        return int(r) if r == int(r) else r
    return v


def _compact_stream_state(s: Dict[str, Any]) -> Dict[str, Any]:
    """Array-pack bulky entity lists for lightweight SSE frames (expanded in index.html)."""
    out = dict(s)
    out["_compact"] = 1
    if isinstance(out.get("heroes"), list):
        out["heroes"] = [
            [
                h["slot"], _cn(h["x"]), _cn(h["y"]), _cn(h["yaw"], 3),
                _cn(h["hp"]), _cn(h["max_hp"]), _cn(h["mp"]), _cn(h["max_mp"]),
                h["alive"], h["team"], h["vis_mask"], h["hero_id"], h["name"],
                int(h["has_aegis"]), _cn(h["stun_timer"]), _cn(h["slow_timer"]),
                _cn(h["silence_timer"]), _cn(h["bkb_timer"]), _cn(h["buyback_cd"]),
                int(h["level"]), _cn(h["souls"]), _cn(h["gold"]), h["cs"], h["denies"],
                h["kills"], h["deaths"], h["raze_stacks"], _cn(h["cd_q"]), _cn(h["cd_w"]),
                _cn(h["cd_e"]), _cn(h["cd_r"]), _cn(h["attack_windup"]),
                _cn(h["attack_range"]), _cn(h["cast_windup"]), h["cast_ability"],
                _cn(h["respawn_timer"]), _cn(h["salve_timer"]), _cn(h["bottle_timer"]),
                [int(x) for x in h["items"]], h["moving"], _cn(h["move_tx"]), _cn(h["move_ty"]),
                [int(x) for x in h["inv_items"]], [_cn(x) for x in h["inv_cd"]],
                [int(x) for x in h["stash_items"]], int(h["skill_points"]),
                [int(x) for x in h["ability_lvl"]], _cn(h["tp_cd"]), _cn(h["tp_channel"]),
                _cn(h["tp_tx"]), _cn(h["tp_ty"]), int(h["has_cheese"]),
                int(h["has_refresher_shard"]), _cn(h["aegis_reincarnate_timer"]),
                int(h["invis"]), int(h["revealed"]), [int(x) for x in h["inv_charges"]],
                int(h.get("stat_bonus_pts", 0)),
            ]
            for h in out["heroes"]
        ]
    if isinstance(out.get("creeps"), list):
        out["creeps"] = [
            [
                c["idx"], _cn(c["x"]), _cn(c["y"]), _cn(c["hp"]), _cn(c["max_hp"]),
                c["team"], c["alive"], c["ranged"], c["vis_mask"], c["is_neutral"],
            ]
            for c in out["creeps"]
        ]
    if isinstance(out.get("towers"), list):
        out["towers"] = [
            [
                t["idx"], _cn(t["x"]), _cn(t["y"]), _cn(t["hp"]), _cn(t["max_hp"]),
                t["team"], t["alive"], t["tier"], t["target_kind"], t["target_idx"],
            ]
            for t in out["towers"]
        ]
    if isinstance(out.get("projs"), list):
        out["projs"] = [
            [_cn(p["x"]), _cn(p["y"]), p["team"], p["src_kind"], p["src_idx"]]
            for p in out["projs"]
        ]
    if isinstance(out.get("couriers"), list):
        out["couriers"] = [
            [
                c["slot"], _cn(c["x"]), _cn(c["y"]), _cn(c["hp"]), _cn(c["max_hp"]),
                c["alive"], c["team"], c["flying"], c["state"],
                _cn(c["burst_timer"]), _cn(c["burst_cd"]), c["cargo_count"],
            ]
            for c in out["couriers"]
        ]
    if isinstance(out.get("barracks"), list):
        out["barracks"] = [
            [
                b["idx"], _cn(b["x"]), _cn(b["y"]), _cn(b["hp"]), _cn(b["max_hp"]),
                b["alive"], b["team"], b["lane"], b["is_ranged"], int(b.get("invuln", 0)),
            ]
            for b in out["barracks"]
        ]
    if isinstance(out.get("drops"), list):
        out["drops"] = [
            [_cn(d["x"]), _cn(d["y"]), d["kind"], _cn(d["timer"])] for d in out["drops"]
        ]
    if isinstance(out.get("waves"), list):
        out["waves"] = [
            [
                w["effect_id"], w["team"], w["caster_slot"], _cn(w["x"]), _cn(w["y"]),
                _cn(w["vx"], 1), _cn(w["vy"], 1), _cn(w["start_radius"]),
                _cn(w["end_radius"]), _cn(w["traveled"]), _cn(w["max_dist"]), _cn(w["dmg"]),
            ]
            for w in out["waves"]
        ]
    if isinstance(out.get("thinkers"), list):
        out["thinkers"] = [
            [
                t["effect_id"], t["team"], t["caster_slot"], _cn(t["x"]), _cn(t["y"]),
                _cn(t["radius"]), _cn(t["delay"]), _cn(t["duration"]),
                _cn(t["interval"]), _cn(t["dmg"]),
            ]
            for t in out["thinkers"]
        ]
    rp = out.get("replay_parity")
    if isinstance(rp, dict) and rp.get("enabled"):
        rp2 = dict(rp)
        if isinstance(rp.get("ghost_heroes"), list):
            rp2["ghost_heroes"] = [
                [
                    g["slot"], g["hero_id"], g["team"], _cn(g["x"]), _cn(g["y"]),
                    _cn(g["yaw"], 3), g["alive"], _cn(g["delta_px"]), _cn(g["delta_hp"]),
                ]
                for g in rp["ghost_heroes"]
            ]
        if isinstance(rp.get("ghost_creeps"), list):
            rp2["ghost_creeps"] = [
                [_cn(c["x"]), _cn(c["y"]), c["team"], c["is_ranged"]]
                for c in rp["ghost_creeps"]
            ]
        out["replay_parity"] = rp2
    return out


def _resolve_replay_path(explicit: Optional[str] = None) -> Optional[Path]:
    if explicit:
        p = Path(explicit)
        if p.is_file():
            return p
        print(f"[warn] replay trace not found: {p}", flush=True)
        return None
    if PREFERRED_REPLAY.is_file():
        return PREFERRED_REPLAY
    try:
        for cand in sorted(REPLAY_DIR.glob("*.d2rep")):
            if cand.is_file():
                return cand
    except OSError:
        pass
    return None

# Engine constants (include/dota2.h)
D2_TICK_HZ = 30.0
D2_ACTION_REPEAT = 4
D2_MAP_HALF = 8192.0
D2_NAV_SIZE = 256
D2_MAX_HEROES = 10
D2_MAX_CREEPS = 64
D2_MAX_TOWERS = 24
D2_MAX_PROJ = 64
D2_MAX_RUNES = 4
D2_MAX_TREES = 2048
D2_MAX_WARDS = 16
D2_MAX_CAMPS = 18
D2_MAX_BARRACKS = 12
D2_MAX_DROPS = 8
D2_MAX_MODS_PER_HERO = 16
D2_MAX_THINKERS = 32
D2_MAX_LINEAR_WAVES = 32
D2_OBS_DIM = 160
D2_MODE_1V1_SF = 0
D2_MODE_5V5 = 1

CMD_NOOP, CMD_MOVE, CMD_STOP, CMD_ATTACK_HERO, CMD_ATTACK_CREEP, CMD_ATTACK_TOWER = 0, 1, 2, 3, 4, 5
CMD_CAST_Q, CMD_CAST_W, CMD_CAST_E, CMD_CAST_R = 6, 7, 8, 9
CMD_USE_ITEM, CMD_BUY_ITEM = 10, 11
CMD_BUYBACK, CMD_PLACE_WARD, CMD_ATTACK_ROSHAN = 12, 13, 14
CMD_LEVEL_UP, CMD_TP_SCROLL, CMD_GLYPH, CMD_COURIER = 15, 16, 17, 18
CMD_CAST_D, CMD_CAST_F, CMD_TOGGLE_ITEM, CMD_SWAP_SLOT, CMD_INTERACT = 19, 20, 21, 22, 23

import sys as _sys
if str(REPO_ROOT / "rl") not in _sys.path:
    _sys.path.insert(0, str(REPO_ROOT / "rl"))
from real_state_ctypes import D2RealDotaState, D2_MAX_SUMMONS, D2_OBJ_RUNE_COUNT, D2_OBJ_WATCHER_COUNT, D2_OBJ_SITE_COUNT  # noqa: E402

D2_SIM_SECRET_SHOP_RADIUS = 600.0
SECRET_SHOPS_5V5 = {0: (-4700.0, 1250.0), 1: (4800.0, -1350.0)}
SECRET_ITEM_IDS_5V5 = frozenset((47, 49, 50, 51, 52, 53, 54, 55, 56, 57, 59, 61, 62, 64, 65, 66))
ITEM_EXT_COSTS_5V5 = {
    1: 1400, 2: 1450, 3: 1500, 4: 2500, 5: 460, 6: 505, 7: 505, 8: 505, 9: 805, 10: 880,
    11: 2200, 12: 4550, 13: 2600, 14: 6800, 15: 2150, 16: 875, 17: 2725, 18: 1775, 19: 4350, 20: 3725,
    21: 3725, 22: 2575, 23: 3850, 24: 1500, 25: 3000, 26: 2250, 27: 6800, 28: 6800, 29: 6800, 30: 3250,
    31: 5700, 32: 4550, 33: 4800, 34: 4050, 35: 4000, 36: 4000, 37: 4000, 38: 2500, 39: 2700, 40: 4700,
    41: 2500, 42: 6100, 43: 2950, 44: 5500, 45: 4650, 46: 3900, 47: 4700, 48: 3500, 49: 5200, 50: 5000,
    51: 5000, 52: 5900, 53: 5050, 54: 5300, 55: 5125, 56: 4500, 57: 5200, 58: 3275, 59: 6250, 60: 4350,
    61: 6150, 62: 5000, 63: 7400, 64: 5200, 65: 5100, 66: 4700,
}
BOT_BUILDS_5V5_TOP = (
    (5, 1, 26, 34, 43, 49),
    (6, 9, 2, 39, 56, 54),
    (5, 3, 18, 15, 23, 65),
    (5, 3, 18, 21, 32, 62),
    (6, 1, 22, 55, 51, 34),
    (5, 1, 43, 46, 34, 52),
    (5, 2, 13, 39, 57, 34),
    (5, 3, 15, 18, 20, 62),
    (6, 1, 48, 34, 53, 43),
    (5, 3, 18, 20, 34, 66),
)

ITEM_SALVE, ITEM_MANGO, ITEM_FAERIE, ITEM_BOTTLE = 0, 1, 2, 3
SF_RAZE_RANGE = (200.0, 450.0, 700.0)
SF_RAZE_RADIUS = 250.0
SF_REQUIEM_RANGE = 700.0

DEFAULT_5V5_LINEUP = [1, 11, 7, 5, 25, 8, 39, 2, 26, 30]
DEFAULT_1V1_LINEUP = [11] * 10
SLOT_LANE_5V5 = (2, 1, 0, 2, 0, 0, 1, 2, 0, 2)
LANE_WAYPOINTS_5V5 = (
    ((-6000.0, -5200.0), (-6000.0, -4000.0), (-6000.0, -1500.0),
     (-6000.0, 1500.0), (-6100.0, 5400.0), (-1700.0, 5800.0),
     (1600.0, 5900.0), (4300.0, 6000.0), (5800.0, 5800.0)),
    ((-6000.0, -6000.0), (-5200.0, -5200.0), (-4000.0, -4000.0),
     (-2400.0, -2400.0), (0.0, 0.0), (2400.0, 2400.0),
     (4000.0, 4000.0), (5200.0, 5200.0), (6000.0, 6000.0)),
    ((-5800.0, -6000.0), (-4300.0, -6000.0), (-1600.0, -6000.0),
     (1700.0, -6000.0), (5800.0, -5600.0), (6000.0, -1500.0),
     (6000.0, 1500.0), (6000.0, 4000.0), (5800.0, 5800.0)),
)
WARD_SPOTS_5V5 = ((-1400.0, 1300.0), (-350.0, 350.0), (1300.0, -1400.0))
ROSHAN_PIT_5V5 = (-2400.0, 1800.0)
FOUNTAIN_RADIANT = (-6800.0, -6600.0)
FOUNTAIN_DIRE = (6900.0, 6500.0)
OPP_SLOT_5V5 = {0: 7, 1: 6, 2: 5, 3: 9, 4: 8, 5: 2, 6: 1, 7: 0, 8: 4, 9: 3}

HERO_NAMES_FALLBACK = {
    1: "antimage", 2: "axe", 5: "crystal_maiden", 6: "drow_ranger",
    7: "earthshaker", 8: "juggernaut", 11: "nevermore", 18: "sven",
    19: "tiny", 21: "windrunner", 22: "zuus", 25: "lina", 26: "lion",
    30: "witch_doctor", 31: "lich", 35: "sniper", 37: "warlock",
    39: "queenofpain", 44: "phantom_assassin", 47: "viper",
}


def _load_hero_names():
    names = dict(HERO_NAMES_FALLBACK)
    try:
        text = HEROES_HEADER.read_text(encoding="utf-8")
        for hid, name in re.findall(r'\{\s*(\d+)\s*,\s*"([^"]+)"', text):
            names[int(hid)] = name
    except OSError:
        pass
    return names


def _load_ability_active():
    active = {0: (True, True, True, True)}
    try:
        text = ABILITIES_HEADER.read_text(encoding="utf-8")
        pat = re.compile(
            r"\n    \{ (\d+),\n"
            r"      \{ (D2_OP_\w+),.*?\n"
            r"      \{ (D2_OP_\w+),.*?\n"
            r"      \{ (D2_OP_\w+),.*?\n"
            r"      \{ (D2_OP_\w+),"
        )
        fallback = []
        for hid, q, w, e, r in pat.findall(text):
            flags = tuple(op not in ("D2_OP_PASSIVE", "D2_OP_NONE") for op in (q, w, e, r))
            i = int(hid)
            if i > 0:
                active[i] = flags
            else:
                fallback.append(flags)
        if fallback:
            active[0] = fallback[0]
    except OSError:
        pass
    return active


HERO_NAMES = _load_hero_names()
HERO_ABILITY_ACTIVE = _load_ability_active()


def _load_hero_base_table():
    """Parse the clean-room 7.42 numeric hero table for dev level-up stats."""
    table = {}
    try:
        text = HEROES_HEADER.read_text(encoding="utf-8")
        pat = re.compile(
            r'\{\s*(\d+),\s*"([^"]+)",\s*(\d+),\s*(\d+),\s*\{\s*\d+,\s*\d+\s*\},'
            r'([^}]*)\}'
        )
        for hid, name, attr, ranged, tail in pat.findall(text):
            vals = [float(x.strip().rstrip("fF")) for x in tail.replace("\n", " ").split(",") if x.strip()]
            if len(vals) == 22:
                table[int(hid)] = {
                    "name": name, "primary_attr": int(attr), "is_ranged": int(ranged),
                    "base_hp": vals[0], "base_mp": vals[2],
                    "base_armor": vals[4], "base_mr": vals[5],
                    "base_dmg_min": vals[6], "base_dmg_max": vals[7],
                    "base_str": vals[8], "base_agi": vals[9], "base_int": vals[10],
                    "str_gain": vals[11], "agi_gain": vals[12], "int_gain": vals[13],
                    "attack_range": vals[14], "bat": vals[15], "move_speed": vals[16],
                    "turn_rate": vals[17], "attack_point": vals[18],
                    "proj_speed": vals[19],
                }
    except OSError:
        pass
    return table


HERO_BASE_742 = _load_hero_base_table()


def _f32(v: float) -> float:
    return ctypes.c_float(v).value


def _attr_bonus(lvl: int) -> int:
    bonus = 0
    for threshold in (15, 16, 17, 19, 20, 21, 22):
        if lvl >= threshold:
            bonus += 2
    return bonus


def _accum_attr(base: float, gain: float, lvl: int, hero_id: int) -> float:
    v = _f32(base)
    g = _f32(gain)
    for _ in range(1, max(1, lvl)):
        v = _f32(v + g)
    if hero_id != 74:
        v = _f32(v + float(_attr_bonus(lvl)))
    return v


def _apply_hero_level(h, lvl: int):
    """Mirror d2_sim_hero_apply_level for the dev +LVL helper (ABI-safe in-place)."""
    l = max(1, min(30, int(lvl)))
    hid = int(h.hero_id) if int(h.hero_id) > 0 else 11
    base = HERO_BASE_742.get(hid)
    if hid == 11 or base is None:
        old_max_hp = h.max_hp
        old_max_mp = h.max_mp
        h.hero_id = 11
        h.level = l
        strv = _accum_attr(19.0, 2.7, l, 11)
        agiv = _accum_attr(25.0, 3.6, l, 11)
        intv = _accum_attr(16.0, 2.2, l, 11)
        h.max_hp = _f32(200.0 + _f32(20.0 * _f32(math.floor(strv))))
        h.max_mp = _f32(75.0 + _f32(12.0 * _f32(math.floor(intv))))
        h.armor = _f32(agiv / 6.0)
        h.base_dmg = _f32(19.0 + _f32(math.floor(agiv)))
        h.attack_range = 525.0
        h.magic_resist = _f32(0.25 + _f32(0.00125 * intv))
        h.attack_point = 0.5
        h.bat = 1.6
        h.proj_speed = 3000.0
        h.turn_rate = 0.9
    else:
        old_max_hp = h.max_hp
        old_max_mp = h.max_mp
        h.level = l
        strv = _accum_attr(base["base_str"], base["str_gain"], l, hid)
        agiv = _accum_attr(base["base_agi"], base["agi_gain"], l, hid)
        intv = _accum_attr(base["base_int"], base["int_gain"], l, hid)
        str_f = _f32(math.floor(strv))
        agi_f = _f32(math.floor(agiv))
        int_f = _f32(math.floor(intv))
        h.max_hp = _f32(base["base_hp"] + _f32(20.0 * str_f))
        if hid == 59:
            h.max_mp = 0.0
        elif hid == 84:
            h.max_mp = _f32(base["base_mp"] + _f32(6.0 * str_f))
        else:
            h.max_mp = _f32(base["base_mp"] + _f32(12.0 * int_f))
        h.armor = _f32(base["base_armor"] + _f32(agiv / 6.0))
        h.magic_resist = _f32(_f32(base["base_mr"] / 100.0) + _f32(0.00125 * intv))
        primary = int(base["primary_attr"])
        if primary == 0:
            bonus = str_f
        elif primary == 1:
            bonus = agi_f
        elif primary == 2:
            bonus = int_f
        else:
            bonus = _f32(math.floor(_f32(0.45 * _f32(str_f + agi_f + int_f)) + 1e-5))
        h.base_dmg = _f32(_f32(0.5 * _f32(base["base_dmg_min"] + base["base_dmg_max"])) + bonus)
        if old_max_hp <= 0.0 or h.move_speed <= 0.0:
            h.move_speed = base["move_speed"]
        h.attack_range = base["attack_range"]
        h.bat = base["bat"]
        h.attack_point = base["attack_point"]
        h.proj_speed = base["proj_speed"]
        h.turn_rate = base["turn_rate"]
    if old_max_hp > 0.0:
        h.hp = _f32(h.hp + _f32(h.max_hp - old_max_hp))
    else:
        h.hp = h.max_hp
    if old_max_mp > 0.0:
        h.mp = _f32(h.mp + _f32(h.max_mp - old_max_mp))
    else:
        h.mp = h.max_mp
    if h.hp < 0.0:
        h.hp = 0.0
    if h.hp > h.max_hp:
        h.hp = h.max_hp
    if h.mp < 0.0:
        h.mp = 0.0
    if h.mp > h.max_mp:
        h.mp = h.max_mp


def _assets_available() -> bool:
    try:
        return (ASSETS_ROOT / "map.png").is_file()
    except OSError:
        return False


# ---------------------------------------------------------------------------
# ctypes mirror of include/dota2.h (standalone, zero deps)
# ---------------------------------------------------------------------------
class D2Action(ctypes.Structure):
    _fields_ = [("cmd", ctypes.c_int32), ("tx", ctypes.c_float), ("ty", ctypes.c_float), ("target_idx", ctypes.c_int32)]


class D2MapData(ctypes.Structure):
    _fields_ = [
        ("magic", ctypes.c_uint32),
        ("version", ctypes.c_uint32),
        ("nav_size", ctypes.c_uint32),
        ("num_trees", ctypes.c_uint32),
        ("walk_grid", ctypes.c_uint8 * (D2_NAV_SIZE * D2_NAV_SIZE)),
        ("elev_grid", ctypes.c_int16 * (D2_NAV_SIZE * D2_NAV_SIZE)),
        ("tree_x", ctypes.c_float * D2_MAX_TREES),
        ("tree_y", ctypes.c_float * D2_MAX_TREES),
        ("rad_fountain_x", ctypes.c_float),
        ("rad_fountain_y", ctypes.c_float),
        ("dire_fountain_x", ctypes.c_float),
        ("dire_fountain_y", ctypes.c_float),
        ("rad_mid_t1_x", ctypes.c_float),
        ("rad_mid_t1_y", ctypes.c_float),
        ("dire_mid_t1_x", ctypes.c_float),
        ("dire_mid_t1_y", ctypes.c_float),
        ("rune_top_x", ctypes.c_float),
        ("rune_top_y", ctypes.c_float),
        ("rune_bot_x", ctypes.c_float),
        ("rune_bot_y", ctypes.c_float),
    ]


class D2Modifier(ctypes.Structure):
    _fields_ = [
        ("mod_id", ctypes.c_uint16), ("active", ctypes.c_uint8), ("flags", ctypes.c_uint8),
        ("caster_slot", ctypes.c_int8), ("stacks", ctypes.c_uint8), ("max_stacks", ctypes.c_uint8),
        ("dot_dmg_type", ctypes.c_uint8),
        ("remaining", ctypes.c_float), ("duration", ctypes.c_float),
        ("tick_interval", ctypes.c_float), ("tick_accum", ctypes.c_float), ("dot_dmg", ctypes.c_float),
        ("delta_armor", ctypes.c_float), ("delta_mr", ctypes.c_float),
        ("delta_ms_flat", ctypes.c_float), ("delta_ms_pct", ctypes.c_float),
        ("delta_as", ctypes.c_float), ("delta_dmg", ctypes.c_float),
        ("delta_evasion", ctypes.c_float), ("delta_status_res", ctypes.c_float),
        ("state_mask", ctypes.c_uint32),
    ]


class D2HeroModBank(ctypes.Structure):
    _fields_ = [("mods", D2Modifier * D2_MAX_MODS_PER_HERO)]


class D2Thinker(ctypes.Structure):
    _fields_ = [
        ("effect_id", ctypes.c_uint16), ("active", ctypes.c_uint8), ("team", ctypes.c_uint8),
        ("caster_slot", ctypes.c_int8), ("dmg_type", ctypes.c_uint8),
        ("pierces_bkb", ctypes.c_uint8), ("apply_mod_flags", ctypes.c_uint8),
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("radius", ctypes.c_float),
        ("delay", ctypes.c_float), ("duration", ctypes.c_float), ("interval", ctypes.c_float),
        ("tick_accum", ctypes.c_float), ("dmg", ctypes.c_float),
        ("apply_mod_id", ctypes.c_uint16), ("_pad", ctypes.c_uint16),
        ("apply_mod_dur", ctypes.c_float), ("apply_state_mask", ctypes.c_uint32),
        ("apply_ms_pct", ctypes.c_float),
    ]


class D2LinearWave(ctypes.Structure):
    _fields_ = [
        ("effect_id", ctypes.c_uint16), ("active", ctypes.c_uint8), ("team", ctypes.c_uint8),
        ("caster_slot", ctypes.c_int8), ("dmg_type", ctypes.c_uint8),
        ("pierces_bkb", ctypes.c_uint8), ("_pad", ctypes.c_uint8),
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("vx", ctypes.c_float), ("vy", ctypes.c_float),
        ("start_radius", ctypes.c_float), ("end_radius", ctypes.c_float),
        ("traveled", ctypes.c_float), ("max_dist", ctypes.c_float), ("dmg", ctypes.c_float),
        ("hit_hero_mask", ctypes.c_uint16), ("apply_mod_id", ctypes.c_uint16),
        ("apply_mod_dur", ctypes.c_float), ("apply_state_mask", ctypes.c_uint32),
        ("apply_ms_pct", ctypes.c_float),
    ]


class D2HeroExtState(ctypes.Structure):
    _fields_ = [
        ("mods", D2HeroModBank * D2_MAX_HEROES),
        ("thinkers", D2Thinker * D2_MAX_THINKERS),
        ("waves", D2LinearWave * D2_MAX_LINEAR_WAVES),
        ("prd_streak", (ctypes.c_uint16 * 4) * D2_MAX_HEROES),
        ("ability_lvl", (ctypes.c_uint8 * 4) * D2_MAX_HEROES),
    ]


class D2Courier(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("z", ctypes.c_float),
        ("hp", ctypes.c_float), ("max_hp", ctypes.c_float), ("move_speed", ctypes.c_float),
        ("respawn_timer", ctypes.c_float), ("burst_cd", ctypes.c_float),
        ("burst_timer", ctypes.c_float), ("target_x", ctypes.c_float), ("target_y", ctypes.c_float),
        ("cargo", ctypes.c_int32 * 6),
        ("alive", ctypes.c_uint8), ("team", ctypes.c_uint8), ("flying", ctypes.c_uint8),
        ("state", ctypes.c_uint8), ("owner_slot", ctypes.c_uint8), ("_pad", ctypes.c_uint8 * 3),
    ]


class D2Barracks(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("z", ctypes.c_float),
        ("hp", ctypes.c_float), ("max_hp", ctypes.c_float), ("armor", ctypes.c_float),
        ("alive", ctypes.c_uint8), ("team", ctypes.c_uint8), ("lane", ctypes.c_uint8),
        ("is_ranged", ctypes.c_uint8),
    ]


class D2DroppedItem(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("timer", ctypes.c_float),
        ("item_kind", ctypes.c_int32),
        ("active", ctypes.c_uint8), ("_pad", ctypes.c_uint8 * 3),
    ]


class D2Hero(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("z", ctypes.c_float), ("yaw", ctypes.c_float),
        ("hp", ctypes.c_float), ("max_hp", ctypes.c_float), ("mp", ctypes.c_float), ("max_mp", ctypes.c_float),
        ("move_speed", ctypes.c_float), ("base_dmg", ctypes.c_float), ("armor", ctypes.c_float),
        ("attack_range", ctypes.c_float), ("attack_cd", ctypes.c_float), ("attack_windup", ctypes.c_float),
        ("attack_target_kind", ctypes.c_int32), ("attack_target_idx", ctypes.c_int32),
        ("cast_windup", ctypes.c_float), ("cast_ability", ctypes.c_int32),
        ("cd_q", ctypes.c_float), ("cd_w", ctypes.c_float), ("cd_e", ctypes.c_float), ("cd_r", ctypes.c_float),
        ("raze_stack_timer", ctypes.c_float), ("raze_stacks", ctypes.c_int32),
        ("souls", ctypes.c_int32), ("level", ctypes.c_int32), ("xp", ctypes.c_float), ("gold", ctypes.c_float),
        ("cs", ctypes.c_int32), ("denies", ctypes.c_int32), ("kills", ctypes.c_int32), ("deaths", ctypes.c_int32),
        ("respawn_timer", ctypes.c_float), ("salve_timer", ctypes.c_float), ("bottle_timer", ctypes.c_float),
        ("items", ctypes.c_int32 * 6),
        ("move_tx", ctypes.c_float), ("move_ty", ctypes.c_float),
        ("moving", ctypes.c_uint8), ("alive", ctypes.c_uint8), ("team", ctypes.c_uint8), ("vis_mask", ctypes.c_uint8),
        ("hero_id", ctypes.c_int32),
        ("stun_timer", ctypes.c_float), ("slow_timer", ctypes.c_float), ("slow_pct", ctypes.c_float),
        ("silence_timer", ctypes.c_float), ("bkb_timer", ctypes.c_float), ("buyback_cd", ctypes.c_float),
        ("magic_resist", ctypes.c_float), ("attack_point", ctypes.c_float), ("bat", ctypes.c_float),
        ("proj_speed", ctypes.c_float), ("turn_rate", ctypes.c_float),
        ("lane", ctypes.c_uint8), ("has_aegis", ctypes.c_uint8), ("_pad_s3", ctypes.c_uint8 * 2),
        ("inv_items", ctypes.c_int32 * 6), ("inv_cd", ctypes.c_float * 6),
        ("inv_charges", ctypes.c_int32 * 6), ("stash_items", ctypes.c_int32 * 6),
        ("skill_points", ctypes.c_int32), ("tp_cd", ctypes.c_float),
        ("tp_channel", ctypes.c_float), ("tp_tx", ctypes.c_float), ("tp_ty", ctypes.c_float),
        ("aegis_reincarnate_timer", ctypes.c_float), ("stat_bonus_pts", ctypes.c_int32),
        ("has_cheese", ctypes.c_uint8), ("has_refresher_shard", ctypes.c_uint8),
        ("invis", ctypes.c_uint8), ("revealed", ctypes.c_uint8),
    ]


class D2Creep(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("z", ctypes.c_float),
        ("hp", ctypes.c_float), ("max_hp", ctypes.c_float), ("dmg", ctypes.c_float),
        ("armor", ctypes.c_float), ("attack_range", ctypes.c_float), ("attack_cd", ctypes.c_float),
        ("aggro_timer", ctypes.c_float), ("aggro_hero", ctypes.c_int32),
        ("alive", ctypes.c_uint8), ("team", ctypes.c_uint8), ("is_ranged", ctypes.c_uint8), ("vis_mask", ctypes.c_uint8),
        ("lane", ctypes.c_uint8), ("wp_idx", ctypes.c_uint8), ("camp_id", ctypes.c_uint8), ("is_neutral", ctypes.c_uint8),
    ]


class D2Tower(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("z", ctypes.c_float),
        ("hp", ctypes.c_float), ("max_hp", ctypes.c_float), ("dmg", ctypes.c_float),
        ("armor", ctypes.c_float), ("attack_range", ctypes.c_float), ("attack_cd", ctypes.c_float),
        ("target_kind", ctypes.c_int32), ("target_idx", ctypes.c_int32),
        ("alive", ctypes.c_uint8), ("team", ctypes.c_uint8), ("tier", ctypes.c_uint8), ("lane", ctypes.c_uint8),
    ]


class D2Projectile(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("speed", ctypes.c_float), ("dmg", ctypes.c_float),
        ("src_kind", ctypes.c_int32), ("src_idx", ctypes.c_int32),
        ("dst_kind", ctypes.c_int32), ("dst_idx", ctypes.c_int32),
        ("active", ctypes.c_uint8), ("team", ctypes.c_uint8), ("is_deny", ctypes.c_uint8), ("highground_miss", ctypes.c_uint8),
    ]


class D2Rune(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("active", ctypes.c_uint8),
        ("rune_type", ctypes.c_uint8), ("_pad", ctypes.c_uint8 * 2),
    ]


class D2Roshan(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("hp", ctypes.c_float), ("max_hp", ctypes.c_float),
        ("dmg", ctypes.c_float), ("armor", ctypes.c_float), ("attack_cd", ctypes.c_float),
        ("respawn_timer", ctypes.c_float), ("death_count", ctypes.c_int32), ("aegis_carrier", ctypes.c_int32),
        ("aegis_timer", ctypes.c_float), ("alive", ctypes.c_uint8), ("_pad", ctypes.c_uint8 * 3),
    ]


class D2Ward(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("timer", ctypes.c_float),
        ("team", ctypes.c_uint8), ("ward_type", ctypes.c_uint8), ("active", ctypes.c_uint8), ("_pad", ctypes.c_uint8),
    ]


class D2EnvState(ctypes.Structure):
    _fields_ = [
        ("rng_state", ctypes.c_uint32), ("tick", ctypes.c_int32), ("game_time", ctypes.c_float),
        ("mode", ctypes.c_int32), ("next_wave_tick", ctypes.c_int32), ("winner", ctypes.c_int32),
        ("num_heroes", ctypes.c_int32), ("num_towers", ctypes.c_int32),
        ("heroes", D2Hero * D2_MAX_HEROES),
        ("creeps", D2Creep * D2_MAX_CREEPS),
        ("towers", D2Tower * D2_MAX_TOWERS),
        ("projs", D2Projectile * D2_MAX_PROJ),
        ("runes", D2Rune * D2_MAX_RUNES),
        ("step_reward", ctypes.c_float * 2),
        ("raze_fx_x", ctypes.c_float * 2),
        ("raze_fx_y", ctypes.c_float * 2),
        ("raze_fx_timer", ctypes.c_float * 2),
        ("roshan", D2Roshan),
        ("wards", D2Ward * D2_MAX_WARDS),
        ("camp_respawn", ctypes.c_float * D2_MAX_CAMPS),
        ("lineup", ctypes.c_int32 * D2_MAX_HEROES),
        ("couriers", D2Courier * D2_MAX_HEROES),
        ("barracks", D2Barracks * D2_MAX_BARRACKS),
        ("drops", D2DroppedItem * D2_MAX_DROPS),
        ("glyph_cd", ctypes.c_float * 2), ("glyph_timer", ctypes.c_float * 2),
        ("mega_creeps", ctypes.c_uint8 * 2), ("_pad_m", ctypes.c_uint8 * 2),
        ("ext", D2HeroExtState),
        ("real", D2RealDotaState),
    ]


assert ctypes.sizeof(D2Action) == 16
assert ctypes.sizeof(D2Hero) == 356
assert ctypes.sizeof(D2Creep) == 52
assert ctypes.sizeof(D2Tower) == 48
assert ctypes.sizeof(D2Projectile) == 36
assert ctypes.sizeof(D2Rune) == 12
assert ctypes.sizeof(D2Roshan) == 48
assert ctypes.sizeof(D2Ward) == 16
assert ctypes.sizeof(D2Modifier) == 64
assert ctypes.sizeof(D2Thinker) == 56
assert ctypes.sizeof(D2LinearWave) == 60
assert ctypes.sizeof(D2HeroExtState) == 14072
assert ctypes.sizeof(D2Courier) == 76
assert ctypes.sizeof(D2Barracks) == 28
assert ctypes.sizeof(D2DroppedItem) == 20
assert ctypes.sizeof(D2RealDotaState) == 13904
assert ctypes.sizeof(D2EnvState) == 40128


# ---------------------------------------------------------------------------
# Scripted Shadow Fiend bot (pure Python on full D2EnvState)
# ---------------------------------------------------------------------------
def _clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else hi if v > hi else v


def scripted_bot_action(env: D2EnvState, my_slot: int, opp_slot: int, tick: int) -> D2Action:
    me = env.heroes[my_slot]
    opp = env.heroes[opp_slot]
    act = D2Action(CMD_NOOP, 0.0, 0.0, 0)
    if me.alive == 0 or me.cast_windup > 0.01:
        return act
    dx = opp.x - me.x
    dy = opp.y - me.y
    dist = math.hypot(dx, dy)
    ndx, ndy = (dx / dist, dy / dist) if dist > 1e-3 else (1.0, 0.0)
    opp_ok = bool(opp.alive) and bool(opp.vis_mask & (1 << int(me.team)))

    # Items: survive
    if me.hp / max(me.max_hp, 1.0) < 0.40 and me.salve_timer <= 0.01 and me.items[0] > 0:
        return D2Action(CMD_USE_ITEM, 0.0, 0.0, ITEM_SALVE)
    if me.mp / max(me.max_mp, 1.0) < 0.18 and me.items[1] > 0:
        return D2Action(CMD_USE_ITEM, 0.0, 0.0, ITEM_MANGO)
    if me.hp / max(me.max_hp, 1.0) < 0.22 and me.items[2] > 0:
        return D2Action(CMD_USE_ITEM, 0.0, 0.0, ITEM_FAERIE)
    if me.items[5] > 0 and me.hp / max(me.max_hp, 1.0) < 0.55 and me.bottle_timer <= 0.01:
        return D2Action(CMD_USE_ITEM, 0.0, 0.0, ITEM_BOTTLE)

    # Buy simple consumables when rich and out
    if me.gold >= 110 and me.items[0] == 0 and (tick % 8 == 0):
        return D2Action(CMD_BUY_ITEM, 0.0, 0.0, 0)
    if me.gold >= 300 and me.items[5] == 0 and me.items[4] == 0 and (tick % 16 == 4):
        return D2Action(CMD_BUY_ITEM, 0.0, 0.0, 5)

    if opp_ok and dist < 1600.0:
        ehp = opp.hp / max(opp.max_hp, 1.0)
        # Requiem all-in
        if me.cd_r <= 0.01 and dist < 620.0 and (ehp < 0.55 or opp.raze_stacks >= 2):
            return D2Action(CMD_CAST_R, ndx, ndy, 0)
        # Raze when enemy in radius
        best_k = -1
        best_err = 1e9
        for k, rng in enumerate(SF_RAZE_RANGE):
            cd = (me.cd_q, me.cd_w, me.cd_e)[k]
            if cd <= 0.01 and dist <= rng + 80.0 and dist > rng * 0.25:
                err = abs(dist - rng)
                if err < best_err:
                    best_err = err
                    best_k = k
        if best_k >= 0:
            return D2Action(CMD_CAST_Q + best_k, ndx, ndy, 0)
        # Auto attack enemy hero in range
        if me.attack_cd <= 0.01 and me.attack_windup <= 0.01 and dist <= me.attack_range + 50.0:
            return D2Action(CMD_ATTACK_HERO, ndx, ndy, opp_slot)
        # Approximate spacing / chase
        ideal = 480.0 if (me.hp / max(me.max_hp, 1.0) >= opp.hp / max(opp.max_hp, 1.0)) else 640.0
        if dist > ideal + 60.0:
            return D2Action(CMD_MOVE, me.x + ndx * 400.0, me.y + ndy * 400.0, 0)
        if dist < ideal - 120.0:
            return D2Action(CMD_MOVE, me.x - ndx * 350.0, me.y - ndy * 350.0, 0)

    # Last hit / deny enemy/ally creeps
    best_i = -1
    best_score = 1e9
    for i in range(D2_MAX_CREEPS):
        c = env.creeps[i]
        if c.alive == 0:
            continue
        cd = math.hypot(c.x - me.x, c.y - me.y)
        if cd > 1200.0:
            continue
        frac = c.hp / max(c.max_hp, 1.0)
        enemy_creep = (c.team != me.team)
        if (enemy_creep and frac < 0.55) or ((not enemy_creep) and frac < 0.30):
            score = cd - (1.0 - frac) * 450.0
            if score < best_score:
                best_score = score
                best_i = i
    if best_i >= 0:
        c = env.creeps[best_i]
        cd = math.hypot(c.x - me.x, c.y - me.y)
        if cd <= me.attack_range + 40.0 and me.attack_cd <= 0.01 and me.attack_windup <= 0.01:
            return D2Action(CMD_ATTACK_CREEP, c.x, c.y, best_i)
        if cd > 60.0:
            mx, my = me.x + (c.x - me.x) / cd * 400.0, me.y + (c.y - me.y) / cd * 400.0
            return D2Action(CMD_MOVE, mx, my, 0)

    # Otherwise farm toward mid lane / river where the creeps meet
    # Mid lane runs along y = x; walk toward nearest enemy creep, else toward map center.
    nearest = None
    nd = 1e18
    for i in range(D2_MAX_CREEPS):
        c = env.creeps[i]
        if c.alive == 0 or c.team == me.team:
            continue
        cd = math.hypot(c.x - me.x, c.y - me.y)
        if cd < nd:
            nd = cd
            nearest = c
    if nearest is not None and nd > 120.0:
        return D2Action(CMD_MOVE, me.x + (nearest.x - me.x) / nd * 400.0, me.y + (nearest.y - me.y) / nd * 400.0, 0)
    # Walk to lane midpoint between towers / toward 0,0
    vx, vy = -me.x, -me.y
    n = math.hypot(vx, vy)
    if n > 80.0:
        return D2Action(CMD_MOVE, me.x + vx / n * 400.0, me.y + vy / n * 400.0, 0)
    return act


# ---------------------------------------------------------------------------
# Scripted 5v5 team bot (pure Python on full D2EnvState)
# ---------------------------------------------------------------------------
def _unit(dx: float, dy: float) -> Tuple[float, float]:
    d = math.hypot(dx, dy)
    if d < 1e-6:
        return 1.0, 0.0
    return dx / d, dy / d


def _lane_target_5v5(x: float, y: float, lane: int, team: int) -> Tuple[float, float]:
    pts = LANE_WAYPOINTS_5V5[lane if 0 <= lane <= 2 else 1]
    best_i, best_d = 0, 1e18
    for i, (px, py) in enumerate(pts):
        dd = (px - x) ** 2 + (py - y) ** 2
        if dd < best_d:
            best_d, best_i = dd, i
    step = 1 if team == 0 else -1
    ti = min(len(pts) - 1, max(0, best_i + step))
    return pts[ti]


def _tower_invulnerable(env: D2EnvState, idx: int) -> bool:
    try:
        n = int(env.num_towers)
        if n < 24 or idx < 0 or idx >= min(n, D2_MAX_TOWERS):
            return False
        t = env.towers[idx]
        base = int(t.team) * 12
        tier, lane = int(t.tier), int(t.lane)
        if tier == 2:
            return bool(env.towers[base + lane * 3].alive)
        if tier == 3:
            return bool(env.towers[base + lane * 3 + 1].alive)
        if tier == 4:
            return any(env.towers[base + ln * 3 + 2].alive for ln in range(3))
        if tier == 5:
            return bool(env.towers[base + 9].alive or env.towers[base + 10].alive)
    except Exception:
        pass
    return False


def _pick_cast_5v5(me: D2Hero, hero_id: int, dist: float, ehp: float) -> int:
    if dist > 850.0 or me.mp < 20.0:
        return 0
    active = HERO_ABILITY_ACTIVE.get(int(hero_id), HERO_ABILITY_ACTIVE.get(0, (True, True, True, True)))
    if active[3] and me.level >= 6 and me.cd_r <= 0.01 and dist <= 780.0 and (
        ehp < 0.68 or dist < 480.0 or me.hp < 0.5 * max(me.max_hp, 1.0)
    ):
        return 4
    for ab, cd in ((1, me.cd_q), (2, me.cd_w), (3, me.cd_e)):
        if not active[ab - 1] or cd > 0.01:
            continue
        if ab == 3 and dist > 650.0:
            continue
        if dist <= 820.0:
            return ab
    return 0


def _bot_pick_level_up(env: D2EnvState, slot: int, me: D2Hero) -> Optional[int]:
    """Pick the next ability (0..3) or 4=all-stats to learn with a skill point."""
    if int(me.skill_points) <= 0:
        return None
    lvl = int(me.level)
    ranks = [int(env.ext.ability_lvl[slot][r]) for r in range(4)]
    active = HERO_ABILITY_ACTIVE.get(int(me.hero_id), HERO_ABILITY_ACTIVE.get(0, (True, True, True, True)))
    best = -1
    best_score = -1e9
    for r in range(4):
        max_rank = 3 if r == 3 else 4
        if ranks[r] >= max_rank:
            continue
        new_rank = ranks[r] + 1
        if r == 3:
            req = 6 if new_rank == 1 else (12 if new_rank == 2 else 18)
        else:
            req = 2 * new_rank - 1
        if lvl < req:
            continue
        score = 100.0 if r == 3 else (20.0 if active[r] else 0.0) - ranks[r] * 4.0 + (3 - r) * 0.5
        if score > best_score:
            best_score = score
            best = r
    return best if best >= 0 else 4


def _bot_glyph_needed(env: D2EnvState, team: int) -> bool:
    """Pop team Glyph when our towers/barracks are taking damage under enemy pressure."""
    if int(team) < 0 or int(team) > 1:
        return False
    if env.glyph_cd[team] > 0.01 or env.glyph_timer[team] > 0.01:
        return False
    for ti in range(min(int(env.num_towers), D2_MAX_TOWERS)):
        tw = env.towers[ti]
        if tw.alive == 0 or tw.max_hp <= 0.0 or int(tw.team) != team:
            continue
        damaged = tw.hp < tw.max_hp * 0.97
        targeted = int(tw.target_kind) > 0
        if not (damaged or targeted):
            continue
        # Require an enemy hero nearby or multiple tower attackers (creep+hero push).
        for j in range(D2_MAX_HEROES):
            eh = env.heroes[j]
            if eh.max_hp <= 0.0 or eh.alive == 0 or int(eh.team) == team:
                continue
            if (eh.x - tw.x) ** 2 + (eh.y - tw.y) ** 2 <= 1050.0 * 1050.0:
                return True
        if damaged:
            return True
    return False


def _bot_courier_action(env: D2EnvState, slot: int, me: D2Hero) -> Optional[D2Action]:
    c = env.couriers[slot]
    if c.alive == 0:
        return None
    stash_n = sum(1 for k in range(6) if int(me.stash_items[k]) > 0)
    cargo_n = sum(1 for k in range(6) if int(c.cargo[k]) > 0)
    if stash_n > 0 and int(c.state) != 1:
        return D2Action(CMD_COURIER, 0.0, 0.0, 0)  # deliver
    if cargo_n > 0 and int(c.state) != 1:
        return D2Action(CMD_COURIER, 0.0, 0.0, 0)  # deliver (e.g. secret shop cargo)
    if int(c.state) == 1 and c.burst_cd <= 0.01:
        if (me.x - c.x) ** 2 + (me.y - c.y) ** 2 > 1900.0 * 1900.0:
            return D2Action(CMD_COURIER, 0.0, 0.0, 2)  # speed burst
    return None


def _bot_owned_items_5v5(env: D2EnvState, slot: int, me: D2Hero) -> set:
    c = env.couriers[slot]
    owned = set()
    for arr in (me.inv_items, me.stash_items, c.cargo):
        for k in range(6):
            v = int(arr[k])
            if v > 0:
                owned.add(v)
    return owned


def _bot_shop_action(env: D2EnvState, slot: int, me: D2Hero) -> Optional[D2Action]:
    """Buy the next Patch 7.42 item in the hero build; sends courier to secret shop if needed."""
    build = BOT_BUILDS_5V5_TOP[slot % len(BOT_BUILDS_5V5_TOP)]
    owned = _bot_owned_items_5v5(env, slot, me)
    target = None
    for iid in build:
        if iid not in owned:
            target = iid
            break
    if target is None:
        return None
    cost = ITEM_EXT_COSTS_5V5.get(target, 0)
    if me.gold < cost:
        return None
    c = env.couriers[slot]
    if target in SECRET_ITEM_IDS_5V5:
        if c.alive == 0:
            return None
        sx, sy = SECRET_SHOPS_5V5[int(me.team)]
        cargo_free = any(int(c.cargo[k]) == 0 for k in range(6))
        if (c.x - sx) ** 2 + (c.y - sy) ** 2 <= (D2_SIM_SECRET_SHOP_RADIUS - 40.0) ** 2:
            if cargo_free:
                return D2Action(CMD_BUY_ITEM, 0.0, 0.0, target)
            return None
        if int(c.state) in (0, 2):
            return D2Action(CMD_COURIER, 0.0, 0.0, 3)  # go to secret shop
        return None
    inv_free = any(int(me.inv_items[k]) == 0 for k in range(6))
    stash_free = any(int(me.stash_items[k]) == 0 for k in range(6))
    if not (inv_free or stash_free):
        return None
    return D2Action(CMD_BUY_ITEM, 0.0, 0.0, target)


def _bot_inv_slot_with(me: D2Hero, item_ids: Tuple[int, ...]) -> int:
    for s in range(6):
        iid = int(me.inv_items[s])
        if iid in item_ids and me.inv_cd[s] <= 0.01:
            return s
    return -1


def scripted_5v5_action(env: D2EnvState, slot: int, tick: int) -> D2Action:
    me = env.heroes[slot]
    if me.max_hp <= 0.0:
        return D2Action(CMD_NOOP, 0.0, 0.0, 0)
    team = int(me.team)
    if me.alive == 0:
        if env.game_time >= 420.0 and me.buyback_cd <= 0.01 and me.respawn_timer > 0.5:
            cost = 200.0 + (me.gold + float(me.cs) * 40.0) / 13.0
            if me.gold >= cost:
                return D2Action(CMD_BUYBACK, 0.0, 0.0, 0)
        return D2Action(CMD_NOOP, 0.0, 0.0, 0)
    if me.stun_timer > 0.01 or me.cast_windup > 0.01:
        return D2Action(CMD_NOOP, 0.0, 0.0, 0)
    if me.aegis_reincarnate_timer > 0.01:
        return D2Action(CMD_NOOP, 0.0, 0.0, 0)

    k = slot % 5
    lane = int(me.lane) if 0 <= int(me.lane) <= 2 else SLOT_LANE_5V5[slot]
    hp_frac = me.hp / max(me.max_hp, 1.0)
    mp_frac = me.mp / max(me.max_mp, 1.0)
    hero_id = int(me.hero_id) if me.hero_id > 0 else 11

    # 0) Full-macro bot layer: level abilities, Glyph defense, couriers & item shopping
    lv = _bot_pick_level_up(env, slot, me)
    if lv is not None:
        return D2Action(CMD_LEVEL_UP, 0.0, 0.0, lv)
    if _bot_glyph_needed(env, team):
        return D2Action(CMD_GLYPH, 0.0, 0.0, 0)
    cact = _bot_courier_action(env, slot, me)
    if cact is not None:
        return cact
    if (tick // D2_ACTION_REPEAT) % 2 == (slot % 2):
        bact = _bot_shop_action(env, slot, me)
        if bact is not None:
            return bact

    # 1) Defensive extended active items + Roshan drops
    if hp_frac < 0.42:
        s = _bot_inv_slot_with(me, (19, 18, 5))
        if s >= 0:
            return D2Action(CMD_USE_ITEM, 0.0, 0.0, s)
    if mp_frac < 0.25:
        s = _bot_inv_slot_with(me, (3, 9))
        if s >= 0:
            return D2Action(CMD_USE_ITEM, 0.0, 0.0, s)
    if me.has_cheese and hp_frac < 0.20:
        return D2Action(CMD_USE_ITEM, 0.0, 0.0, 6)
    if me.has_refresher_shard and hp_frac < 0.55 and me.cd_r > 10.0:
        return D2Action(CMD_USE_ITEM, 0.0, 0.0, 7)

    if me.attack_windup > 0.01:
        return D2Action(CMD_NOOP, 0.0, 0.0, 0)

    # 3) Support Observer wards every ~90 s (first placement ~1 s in)
    if k in (3, 4) and env.game_time >= 1.0 and ((tick // D2_ACTION_REPEAT) % 675) == k * 2:
        own_obs = 0
        for wi in range(D2_MAX_WARDS):
            w = env.wards[wi]
            if w.active and int(w.team) == team and int(w.ward_type) == 0:
                own_obs += 1
        if own_obs < 2:
            wx, wy = WARD_SPOTS_5V5[lane]
            dx, dy = wx - me.x, wy - me.y
            d = math.hypot(dx, dy)
            if d > 460.0:
                wx = me.x + dx / d * 460.0
                wy = me.y + dy / d * 460.0
            return D2Action(CMD_PLACE_WARD, wx, wy, 0)

    # 4) Nearest visible enemy hero
    enemy_slot = -1
    edx = edy = edist = 0.0
    ehp = 1.0
    for j in range(D2_MAX_HEROES):
        eh = env.heroes[j]
        if eh.max_hp <= 0.0 or eh.alive == 0 or int(eh.team) == team:
            continue
        if not (int(eh.vis_mask) & (1 << team)):
            continue
        dx, dy = eh.x - me.x, eh.y - me.y
        d = math.hypot(dx, dy)
        if enemy_slot < 0 or d < edist:
            enemy_slot = j
            edx, edy, edist = dx, dy, d
            ehp = eh.hp / max(eh.max_hp, 1.0)

    fountain = FOUNTAIN_RADIANT if team == 0 else FOUNTAIN_DIRE
    if enemy_slot >= 0 and edist < 1300.0:
        if hp_frac < 0.25 and edist < 650.0:
            ax, ay = _unit(fountain[0] - me.x, fountain[1] - me.y)
            return D2Action(CMD_MOVE, me.x + ax * 400.0, me.y + ay * 400.0, 0)
        eh = env.heroes[enemy_slot]
        if edist < 1050.0 and (hp_frac < 0.68 or edist < 520.0):
            s = _bot_inv_slot_with(me, (34,))
            if s >= 0:
                return D2Action(CMD_USE_ITEM, eh.x, eh.y, s)
        s = _bot_inv_slot_with(me, (2,))
        if s >= 0 and edist < 750.0:
            return D2Action(CMD_USE_ITEM, eh.x, eh.y, s)
        ax, ay = _unit(edx, edy)
        if hero_id == 11:
            cast_ab = 0
            if me.cd_r <= 0.01 and edist < 650.0 and mp_frac > 0.35 and (
                ehp < 0.55 or (me.level >= 6 and edist < 480.0)
            ):
                cast_ab = 4
            else:
                best_k, best_err = -1, 1e9
                if mp_frac > 0.23:
                    for raze_k, rng in enumerate(SF_RAZE_RANGE):
                        cd = (me.cd_q, me.cd_w, me.cd_e)[raze_k]
                        if cd <= 0.01 and (rng * 0.2) < edist <= (rng + 80.0):
                            err = abs(edist - rng)
                            if err < best_err:
                                best_err, best_k = err, raze_k
                if best_k >= 0:
                    cast_ab = best_k + 1
            if cast_ab:
                # _tick faces the caster along (tx,ty) for SF razes.
                return D2Action(CMD_CAST_Q + cast_ab - 1, ax, ay, enemy_slot)
        else:
            cast_ab = _pick_cast_5v5(me, hero_id, edist, ehp)
            if cast_ab:
                eh = env.heroes[enemy_slot]
                # Generic kits expect a world-space target point in (tx,ty).
                return D2Action(CMD_CAST_Q + cast_ab - 1, eh.x, eh.y, enemy_slot)
        if edist <= float(me.attack_range) + 45.0:
            return D2Action(CMD_ATTACK_HERO, me.x + ax * 100.0, me.y + ay * 100.0, enemy_slot)
        if edist < 800.0 and hp_frac > 0.38 and (ehp < 0.55 or edist < 420.0):
            return D2Action(CMD_MOVE, me.x + ax * 400.0, me.y + ay * 400.0, 0)

    # 5) Late-game Roshan contest (mid + one carry per team)
    if env.game_time >= 420.0 and k in (1, 2) and env.roshan.alive and env.roshan.max_hp > 0.0:
        rdx, rdy = env.roshan.x - me.x, env.roshan.y - me.y
        rd = math.hypot(rdx, rdy)
        ax, ay = _unit(rdx, rdy)
        if rd <= max(float(me.attack_range) + 80.0, 220.0):
            return D2Action(CMD_ATTACK_ROSHAN, env.roshan.x, env.roshan.y, 0)
        return D2Action(CMD_MOVE, me.x + ax * 400.0, me.y + ay * 400.0, 0)

    # 6) Lane creeps: last-hit / deny / push; pick an attackable structure
    atk_range = float(me.attack_range)
    best_hit, best_hit_score = -1, 1e18
    best_deny, best_deny_score = -1, 1e18
    best_enemy_creep, best_enemy_d = -1, 1e18
    for ci in range(D2_MAX_CREEPS):
        c = env.creeps[ci]
        if c.alive == 0 or int(c.is_neutral) != 0:
            continue
        dx, dy = c.x - me.x, c.y - me.y
        d = math.hypot(dx, dy)
        if d > 1600.0:
            continue
        frac = c.hp / max(c.max_hp, 1.0)
        if int(c.team) != team:
            if d < best_enemy_d:
                best_enemy_d, best_enemy_creep = d, ci
            if d <= atk_range + 220.0 and frac < 0.62:
                score = d - (1.0 - frac) * 450.0
                if score < best_hit_score:
                    best_hit_score, best_hit = score, ci
        else:
            if d <= atk_range + 180.0 and frac < 0.35:
                score = d - (1.0 - frac) * 450.0
                if score < best_deny_score:
                    best_deny_score, best_deny = score, ci

    tower_idx, tower_dist, tower_score = -1, 1e18, 1e18
    for ti in range(min(int(env.num_towers), D2_MAX_TOWERS)):
        tw = env.towers[ti]
        if tw.alive == 0 or tw.max_hp <= 0.0 or int(tw.team) == team:
            continue
        if _tower_invulnerable(env, ti):
            continue
        d = math.hypot(tw.x - me.x, tw.y - me.y)
        score = d
        if int(tw.lane) == lane and int(tw.tier) <= 3:
            score -= 6500.0
        if score < tower_score:
            tower_score, tower_idx, tower_dist = score, ti, d

    first_hit = best_hit if best_hit >= 0 else best_deny
    if first_hit >= 0:
        c = env.creeps[first_hit]
        d = math.hypot(c.x - me.x, c.y - me.y)
        ax, ay = _unit(c.x - me.x, c.y - me.y)
        if d <= atk_range + 40.0:
            return D2Action(CMD_ATTACK_CREEP, c.x, c.y, first_hit)
        if d < 700.0:
            return D2Action(CMD_MOVE, me.x + ax * 400.0, me.y + ay * 400.0, 0)

    if tower_idx >= 0 and tower_dist <= atk_range + 115.0 and hp_frac > 0.25:
        tw = env.towers[tower_idx]
        return D2Action(CMD_ATTACK_TOWER, tw.x, tw.y, tower_idx)

    if best_enemy_creep >= 0:
        c = env.creeps[best_enemy_creep]
        d = math.hypot(c.x - me.x, c.y - me.y)
        ax, ay = _unit(c.x - me.x, c.y - me.y)
        if d <= atk_range + 40.0:
            return D2Action(CMD_ATTACK_CREEP, c.x, c.y, best_enemy_creep)
        if d < 950.0 and hp_frac > 0.22:
            return D2Action(CMD_MOVE, me.x + ax * 400.0, me.y + ay * 400.0, 0)

    if tower_idx >= 0 and tower_dist < 4200.0:
        tw = env.towers[tower_idx]
        ax, ay = _unit(tw.x - me.x, tw.y - me.y)
        return D2Action(CMD_MOVE, me.x + ax * 400.0, me.y + ay * 400.0, 0)

    wx, wy = _lane_target_5v5(me.x, me.y, lane, team)
    ax, ay = _unit(wx - me.x, wy - me.y)
    if math.hypot(wx - me.x, wy - me.y) > 40.0:
        return D2Action(CMD_MOVE, me.x + ax * 400.0, me.y + ay * 400.0, 0)
    return D2Action(CMD_NOOP, 0.0, 0.0, 0)


# ---------------------------------------------------------------------------
# Game session (thread-safe, 30 Hz simulation)
# ---------------------------------------------------------------------------
class GameSession:
    def __init__(self, lib_path: str, map_path: Optional[str], bot_mode: str = "scripted", seed: int = 42,
                 ppo_checkpoint: Optional[str] = None, spectator: bool = False,
                 mode: Optional[str] = None, game_mode: Optional[str] = None,
                 lineup: Optional[List[int]] = None, replay_path: Optional[str] = None):
        self.lock = threading.RLock()
        self.lib = ctypes.CDLL(str(lib_path))
        self._bind()
        self.map = D2MapData()
        # Resolve map: explicit path > auto-detected build/dota_742.d2map > synthetic
        requested_map = str(map_path) if map_path else None
        if requested_map is None and DEFAULT_MAP.exists():
            requested_map = str(DEFAULT_MAP)
        self.map_path: Optional[str] = None
        self.map_source = "synthetic"
        loaded = False
        if requested_map:
            try:
                rc = self.lib.d2_load_map(str(requested_map).encode(), ctypes.byref(self.map))
            except Exception as exc:
                rc = -1
                print(f"[warn] d2_load_map({requested_map}) raised {exc}; using synthetic mid arena", flush=True)
            if rc == 0:
                loaded = True
                self.map_path = requested_map
                if map_path:
                    self.map_source = str(requested_map)
                else:
                    try:
                        self.map_source = "auto:" + str(DEFAULT_MAP.relative_to(REPO_ROOT))
                    except ValueError:
                        self.map_source = "auto:" + str(DEFAULT_MAP)
            else:
                print(f"[warn] d2_load_map({requested_map}) failed rc={rc}; using synthetic mid arena", flush=True)
        if not loaded:
            self.lib.d2_init_synthetic_mid_map(ctypes.byref(self.map))
            self.map_source = "synthetic"
        self.seed = seed
        self.batch = None
        self.agent_count = 2
        self.game_mode = "5v5" if str(game_mode).strip().lower() == "5v5" else "1v1"
        self.game_mode_int = D2_MODE_5V5 if self.game_mode == "5v5" else D2_MODE_1V1_SF
        self._custom_lineup: Optional[List[int]] = list(lineup) if lineup else None
        if self._custom_lineup is not None:
            self.lineup = list(self._custom_lineup)
        else:
            self.lineup = list(DEFAULT_5V5_LINEUP if self.game_mode_int == D2_MODE_5V5 else DEFAULT_1V1_LINEUP)
        self.bot_mode = bot_mode
        self.ppo_bot = None
        self.ppo_checkpoint = ppo_checkpoint
        if bot_mode == "ppo":
            self._try_load_ppo(ppo_checkpoint)
        if mode is None or mode not in ("human_vs_bot", "bot_vs_bot"):
            mode = "bot_vs_bot" if spectator else "human_vs_bot"
        self.mode = mode
        self.spectator = self.mode == "bot_vs_bot"
        self.human_persistent = D2Action(CMD_NOOP, 0.0, 0.0, 0)
        self.human_queued: Optional[D2Action] = None
        self.bot_action = D2Action(CMD_NOOP, 0.0, 0.0, 0)
        self.bot_action0 = D2Action(CMD_NOOP, 0.0, 0.0, 0)
        self.bot_actions5v5: List[D2Action] = [D2Action(CMD_NOOP, 0.0, 0.0, 0) for _ in range(D2_MAX_HEROES)]
        self.frame = 0
        self.recent_world: List[List[float]] = []  # recent raze indicators for UI interpolation
        self.match_id = 1
        self.round_over_at: Optional[float] = None
        self.running = True
        self._stop_event = threading.Event()
        # Create the simulation batch for the selected game mode + draft
        self._create_batch_locked()
        # Optional 30 Hz .dem ghost-overlay replay parity controller
        self.replay_ctrl = None
        self._replay_prev: Optional[Tuple[str, List[int], Optional[List[int]]]] = None
        rp_path = _resolve_replay_path(replay_path)
        if rp_path is not None and ReplayParityController is not None:
            try:
                self.replay_ctrl = ReplayParityController(rp_path)
                print(
                    f"[replay] loaded {rp_path.name}: match {self.replay_ctrl.loader.match_id}, "
                    f"{self.replay_ctrl.loader.num_ticks} ticks",
                    flush=True,
                )
            except Exception as exc:
                print(f"[warn] failed to load replay trace {rp_path}: {exc}", flush=True)
                self.replay_ctrl = None
        # Telemetry: nominal 30 Hz until sufficient tick samples are collected
        self._tick_times: List[float] = []
        self._sim_hz = D2_TICK_HZ
        self._step_ms = 1000.0 / D2_TICK_HZ
        self._step_compute_ms = 0.0
        self._thread = threading.Thread(target=self._loop, daemon=True)
        self._thread.start()

    def _bind(self):
        L = self.lib
        L.d2_init_synthetic_mid_map.argtypes = [ctypes.POINTER(D2MapData)]
        L.d2_load_map.argtypes = [ctypes.c_char_p, ctypes.POINTER(D2MapData)]
        L.d2_load_map.restype = ctypes.c_int
        L.d2_create_batch.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.POINTER(D2MapData), ctypes.c_uint32]
        L.d2_create_batch.restype = ctypes.c_void_p
        L.d2_destroy_batch.argtypes = [ctypes.c_void_p]
        L.d2_reset_batch.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint8)]
        L.d2_step_batch.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int]
        L.d2_get_env_ptr.argtypes = [ctypes.c_void_p, ctypes.c_int]
        L.d2_get_env_ptr.restype = ctypes.POINTER(D2EnvState)
        L.d2_get_obs_ptr.argtypes = [ctypes.c_void_p]
        L.d2_get_obs_ptr.restype = ctypes.c_void_p
        L.d2_get_done_ptr.argtypes = [ctypes.c_void_p]
        L.d2_get_done_ptr.restype = ctypes.c_void_p
        try:
            L.d2_set_lineup.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int32)]
            L.d2_set_lineup.restype = None
        except AttributeError:
            pass

    def _create_batch_locked(self):
        old = self.batch
        self.batch = None
        if old:
            try:
                self.lib.d2_destroy_batch(old)
            except Exception:
                pass
        self.game_mode = "5v5" if self.game_mode_int == D2_MODE_5V5 else "1v1"
        self.agent_count = 10 if self.game_mode_int == D2_MODE_5V5 else 2
        self.batch = self.lib.d2_create_batch(
            1, self.game_mode_int, ctypes.byref(self.map), ctypes.c_uint32(self.seed)
        )
        if not self.batch:
            raise RuntimeError("d2_create_batch failed")
        if hasattr(self.lib, "d2_set_auto_reset"):
            try:
                self.lib.d2_set_auto_reset.argtypes = [ctypes.c_void_p, ctypes.c_int]
                self.lib.d2_set_auto_reset.restype = None
                self.lib.d2_set_auto_reset(self.batch, 0)
            except Exception:
                pass
        self._apply_lineup_locked()
        self.lib.d2_reset_batch(self.batch, None)

    def _apply_lineup_locked(self):
        if self.batch is None:
            return
        if hasattr(self.lib, "d2_set_lineup"):
            arr = (ctypes.c_int32 * D2_MAX_HEROES)(*[int(x) for x in self.lineup[:D2_MAX_HEROES]])
            self.lib.d2_set_lineup(self.batch, arr)

    def _try_load_ppo(self, ckpt_path: Optional[str]) -> bool:
        try:
            import torch  # optional heavy dep
            import sys
            sys.path.insert(0, str(REPO_ROOT / "rl"))
            import numpy as np
            import env_wrapper as ew
            import train_ppo_sf as trainer
        except Exception as exc:
            print(f"[ppo] unavailable ({exc}); falling back to scripted bot")
            self.bot_mode = "scripted"
            return False
        path = Path(ckpt_path) if ckpt_path else REPO_ROOT / "checkpoints" / "dota2c_sf_ppo_best.pt"
        if not path.exists():
            print(f"[ppo] checkpoint not found: {path}; falling back to scripted bot")
            self.bot_mode = "scripted"
            return False
        try:
            ckpt = torch.load(str(path), map_location="cpu", weights_only=False)
            kwargs = ckpt.get("model_kwargs", {"obs_dim": D2_OBS_DIM, "hidden": 512, "blocks": 2})
            model = trainer.ActorCriticSF(**kwargs)
            model.load_state_dict(ckpt["model_state_dict"])
            model.eval()
            self.ppo_bot = {"torch": torch, "np": np, "ew": ew, "trainer": trainer, "model": model, "path": str(path)}
            print(f"[ppo] loaded checkpoint {path} (update {ckpt.get('update')}, eval_wr={ckpt.get('eval_winrate')})")
            return True
        except Exception as exc:
            print(f"[ppo] failed to load {path}: {exc}; falling back to scripted bot")
            self.bot_mode = "scripted"
            return False

    def _ppo_action(self, env_ptr) -> D2Action:
        info = self.ppo_bot
        torch, np, ew, trainer, model = info["torch"], info["np"], info["ew"], info["trainer"], info["model"]
        obs_ptr = self.lib.d2_get_obs_ptr(self.batch)
        obs_np = np.ctypeslib.as_array(ctypes.cast(obs_ptr, ctypes.POINTER(ctypes.c_float)), shape=(1 * 2 * D2_OBS_DIM,)).reshape(1, 2, D2_OBS_DIM)
        # Agent 1 (Dire) obs is slot 1 of the 1v1 layout; mirror self/enemy roles via policy
        with torch.no_grad():
            obs_t = torch.from_numpy(obs_np.astype(np.float32))
            # The network was trained with agent0-perspective features; use Dire obs
            # (its self block is Dire hero, enemy block is Radiant) directly.
            act = model.act(obs_t[:, 1:2, :], deterministic=True)
            cmd, aim, tgt = trainer.policy_outputs_to_env_tuple(act, torch.device("cpu"), agent_count=1)
            c = int(cmd[0, 0].item())
            d = aim[0, 0].numpy()
            t = int(tgt[0, 0].item())
        if c == CMD_ATTACK_HERO:
            t = 0
        if c == CMD_MOVE:
            me = env_ptr.contents.heroes[5]
            return D2Action(c, float(me.x + d[0] * 400.0), float(me.y + d[1] * 400.0), t)
        if c in (CMD_CAST_Q, CMD_CAST_W, CMD_CAST_E, CMD_CAST_R):
            return D2Action(c, float(d[0]), float(d[1]), t)
        return D2Action(c, float(d[0]), float(d[1]), t)

    def _loop(self):
        period = 1.0 / D2_TICK_HZ
        next_t = time.perf_counter()
        actions = (D2Action * D2_MAX_HEROES)()
        while self.running and not self._stop_event.is_set():
            next_t += period
            now = time.perf_counter()
            if next_t < now - 0.25:
                next_t = now  # resync after stall
            t0 = time.perf_counter()
            try:
                self._tick(actions)
            except Exception as exc:
                print(f"[tick error] {exc}", flush=True)
                time.sleep(0.1)
            compute_ms = (time.perf_counter() - t0) * 1000.0
            done_t = time.perf_counter()
            with self.lock:
                self._step_compute_ms = (0.85 * self._step_compute_ms + 0.15 * compute_ms) if self._step_compute_ms > 0 else compute_ms
                self._tick_times.append(done_t)
                if len(self._tick_times) > 31:
                    del self._tick_times[: len(self._tick_times) - 31]
                if len(self._tick_times) >= 2:
                    span = self._tick_times[-1] - self._tick_times[0]
                    if span > 1e-6:
                        avg_dt = span / (len(self._tick_times) - 1)
                        self._step_ms = avg_dt * 1000.0
                        self._sim_hz = 1.0 / avg_dt
            sleep_for = next_t - time.perf_counter()
            if sleep_for > 0:
                self._stop_event.wait(sleep_for)

    def _tick(self, actions):
        with self.lock:
            if self.batch is None:
                return
            env_ptr = self.lib.d2_get_env_ptr(self.batch, 0)
            env: D2EnvState = env_ptr.contents
            if self.replay_ctrl is not None and self.replay_ctrl.enabled:
                if self.replay_ctrl.playing:
                    self.replay_ctrl.step_one_tick(self.lib, self.batch, env, D2Action)
                    self.frame += 1
                return
            done_ptr = self.lib.d2_get_done_ptr(self.batch)
            done = bool(done_ptr and ctypes.cast(done_ptr, ctypes.POINTER(ctypes.c_uint8))[0])
            winner = env.winner
            if done or winner >= 0:
                if self.round_over_at is None:
                    self.round_over_at = time.perf_counter()
                elif time.perf_counter() - self.round_over_at > 3.5:
                    self._reset_locked()
                return  # freeze terminal state for display
            # Bots decide at 7.5 Hz (every D2_ACTION_REPEAT ticks)
            if self.game_mode_int == D2_MODE_5V5:
                if env.tick % D2_ACTION_REPEAT == 0:
                    for s in range(D2_MAX_HEROES):
                        if self.mode != "bot_vs_bot" and s == 0:
                            continue  # human controls hero slot 0
                        if self.mode != "bot_vs_bot" and self.bot_mode == "none" and s >= 5:
                            self.bot_actions5v5[s] = D2Action(CMD_NOOP, 0.0, 0.0, 0)
                        else:
                            self.bot_actions5v5[s] = scripted_5v5_action(env, s, env.tick)
                if self.mode == "bot_vs_bot":
                    for s in range(D2_MAX_HEROES):
                        actions[s] = self.bot_actions5v5[s]
                else:
                    if self.human_queued is not None:
                        ha = self.human_queued
                        self.human_queued = None
                    elif env.heroes[0].cast_windup > 0.01 or env.heroes[0].stun_timer > 0.01:
                        ha = D2Action(CMD_NOOP, 0.0, 0.0, 0)
                    else:
                        ha = self.human_persistent
                    actions[0] = ha
                    for s in range(1, D2_MAX_HEROES):
                        actions[s] = self.bot_actions5v5[s]
                # SF Shadowraze/Requiem aim along yaw; apply cast aim direction.
                for s in range(D2_MAX_HEROES):
                    act = actions[s]
                    h = env.heroes[s]
                    if (act.cmd in (CMD_CAST_Q, CMD_CAST_W, CMD_CAST_E, CMD_CAST_R)
                            and (act.tx * act.tx + act.ty * act.ty) > 1e-4
                            and h.alive and h.cast_windup <= 0.01
                            and (h.hero_id == 11 or h.hero_id <= 0)):
                        h.yaw = math.atan2(act.ty, act.tx)
                self.lib.d2_step_batch(self.batch, ctypes.cast(actions, ctypes.c_void_p), 1)
                self.frame += 1
                return

            if env.tick % D2_ACTION_REPEAT == 0:
                if self.mode == "bot_vs_bot":
                    # Spectator: two live AI SF bots duel (Radiant scripted; Dire scripted or PPO)
                    self.bot_action0 = scripted_bot_action(env, 0, 5, env.tick)
                    if self.bot_mode == "ppo" and self.ppo_bot is not None:
                        try:
                            self.bot_action = self._ppo_action(env_ptr)
                        except Exception as exc:
                            print(f"[ppo action error] {exc}; using scripted fallback", flush=True)
                            self.bot_action = scripted_bot_action(env, 5, 0, env.tick)
                    else:
                        self.bot_action = scripted_bot_action(env, 5, 0, env.tick)
                else:
                    self.bot_action0 = D2Action(CMD_NOOP, 0.0, 0.0, 0)
                    if self.bot_mode == "none":
                        self.bot_action = D2Action(CMD_NOOP, 0.0, 0.0, 0)
                    elif self.bot_mode == "ppo" and self.ppo_bot is not None:
                        try:
                            self.bot_action = self._ppo_action(env_ptr)
                        except Exception as exc:
                            print(f"[ppo action error] {exc}; using scripted fallback", flush=True)
                            self.bot_action = scripted_bot_action(env, 5, 0, env.tick)
                    else:
                        self.bot_action = scripted_bot_action(env, 5, 0, env.tick)
            if self.mode == "bot_vs_bot":
                ha = self.bot_action0
            else:
                # Human action (suppress persistent move/attack while a cast point is running)
                if self.human_queued is not None:
                    ha = self.human_queued
                    self.human_queued = None
                elif env.heroes[0].cast_windup > 0.01:
                    ha = D2Action(CMD_NOOP, 0.0, 0.0, 0)
                else:
                    ha = self.human_persistent
            # Shadowraze aims along the hero's facing yaw; apply cast aim direction
            # from the action's (tx, ty) vector before the cast action is consumed.
            for slot, act in ((0, ha), (5, self.bot_action)):
                if act.cmd in (CMD_CAST_Q, CMD_CAST_W, CMD_CAST_E) and (act.tx * act.tx + act.ty * act.ty) > 1e-4:
                    if env.heroes[slot].alive and env.heroes[slot].cast_windup <= 0.01:
                        env.heroes[slot].yaw = math.atan2(act.ty, act.tx)
            actions[0] = ha
            actions[1] = self.bot_action
            self.lib.d2_step_batch(self.batch, ctypes.cast(actions, ctypes.c_void_p), 1)
            self.frame += 1

    def _reset_locked(self):
        if self.batch is None:
            return
        self.lib.d2_reset_batch(self.batch, None)
        self.human_persistent = D2Action(CMD_NOOP, 0.0, 0.0, 0)
        self.human_queued = None
        self.bot_action = D2Action(CMD_NOOP, 0.0, 0.0, 0)
        self.bot_action0 = D2Action(CMD_NOOP, 0.0, 0.0, 0)
        self.bot_actions5v5 = [D2Action(CMD_NOOP, 0.0, 0.0, 0) for _ in range(D2_MAX_HEROES)]
        self.round_over_at = None
        self.match_id += 1

    # -- public API --------------------------------------------------------
    def reset(self):
        with self.lock:
            self._reset_locked()
        return {"ok": True}

    def dev_levelup(self):
        """Sandbox helper: level up human hero slot 0 (+1, max 30) and refill HP/MP."""
        with self.lock:
            if self.batch is None:
                return {"ok": False, "error": "no env state"}
            ptr = self.lib.d2_get_env_ptr(self.batch, 0)
            if not ptr:
                return {"ok": False, "error": "no env state"}
            env = ptr.contents
            h = env.heroes[0]
            if h.max_hp <= 0.0:
                return {"ok": False, "error": "hero unavailable"}
            cur = int(h.level)
            if cur >= 30:
                h.hp = h.max_hp
                h.mp = h.max_mp
                return {"ok": True, "level": 30, "maxed": True,
                        "max_hp": h.max_hp, "max_mp": h.max_mp}
            _apply_hero_level(h, cur + 1)
            h.hp = h.max_hp
            h.mp = h.max_mp
            return {
                "ok": True,
                "level": int(h.level),
                "max_hp": h.max_hp,
                "max_mp": h.max_mp,
                "hp": h.hp,
                "mp": h.mp,
            }

    def _parse_cmd(self, payload: Dict[str, Any]) -> Tuple[int, float, float, int]:
        raw = payload.get("action", payload.get("cmd", 0))
        aliases = {
            "noop": CMD_NOOP, "move": CMD_MOVE, "stop": CMD_STOP,
            "attack_hero": CMD_ATTACK_HERO, "attack_creep": CMD_ATTACK_CREEP,
            "attack_tower": CMD_ATTACK_TOWER, "cast_q": CMD_CAST_Q, "cast_w": CMD_CAST_W,
            "cast_e": CMD_CAST_E, "cast_r": CMD_CAST_R, "use_item": CMD_USE_ITEM,
            "buy_item": CMD_BUY_ITEM, "buyback": CMD_BUYBACK,
            "place_ward": CMD_PLACE_WARD, "ward": CMD_PLACE_WARD, "observer": CMD_PLACE_WARD,
            "attack_roshan": CMD_ATTACK_ROSHAN, "roshan": CMD_ATTACK_ROSHAN,
            "level_up": CMD_LEVEL_UP, "levelup": CMD_LEVEL_UP, "learn": CMD_LEVEL_UP,
            "tp_scroll": CMD_TP_SCROLL, "tp": CMD_TP_SCROLL, "teleport": CMD_TP_SCROLL,
            "glyph": CMD_GLYPH, "fortification": CMD_GLYPH,
            "courier": CMD_COURIER, "courier_cmd": CMD_COURIER,
        }
        if isinstance(raw, str):
            key = raw.strip().lower().replace("-", "_").replace(" ", "_")
            if key in aliases:
                cmd = aliases[key]
            else:
                try:
                    cmd = int(raw)
                except ValueError:
                    raise ValueError("unknown action name")
        else:
            cmd = int(raw)
        cmd = max(0, min(CMD_COURIER, cmd))
        tx = float(payload.get("tx", 0.0))
        ty = float(payload.get("ty", 0.0))
        tgt_default: Any = payload.get("ward_type", 0)
        if cmd == CMD_BUY_ITEM and "item_id" in payload:
            tgt_default = payload.get("item_id")
        elif cmd == CMD_LEVEL_UP and "which" in payload:
            tgt_default = payload.get("which")
        elif cmd == CMD_USE_ITEM and "slot" in payload:
            tgt_default = payload.get("slot")
        try:
            tgt = int(payload.get("target_idx", tgt_default))
        except (TypeError, ValueError):
            tgt = 0
        if cmd == CMD_LEVEL_UP:
            tgt = max(0, min(4, tgt))
        elif cmd == CMD_COURIER:
            tgt = max(0, min(3, tgt))
        elif cmd in (CMD_BUYBACK, CMD_ATTACK_ROSHAN, CMD_GLYPH, CMD_TP_SCROLL):
            tgt = 0
        return cmd, tx, ty, tgt

    def set_action(self, payload: Dict[str, Any]):
        try:
            cmd, tx, ty, tgt = self._parse_cmd(payload)
        except Exception:
            return {"ok": False, "error": "bad action"}
        a = D2Action(cmd, tx, ty, tgt)
        with self.lock:
            if cmd in (CMD_MOVE, CMD_ATTACK_HERO, CMD_ATTACK_CREEP, CMD_ATTACK_TOWER, CMD_ATTACK_ROSHAN):
                self.human_persistent = a
                self.human_queued = None
            elif cmd == CMD_STOP:
                self.human_persistent = D2Action(CMD_NOOP, 0.0, 0.0, 0)
                self.human_queued = a
            else:
                # one-shot: casts, items, buy, buyback, ward; keep existing move/attack after
                self.human_queued = a
        return {"ok": True, "cmd": cmd}

    def set_bot(self, mode: str):
        if mode not in ("scripted", "ppo", "none"):
            return {"ok": False, "error": "unknown bot mode"}
        with self.lock:
            if mode == "ppo" and self.ppo_bot is None:
                if not self._try_load_ppo(self.ppo_checkpoint):
                    return {"ok": False, "error": "PPO checkpoint unavailable (install torch + checkpoint)"}
            self.bot_mode = mode
        return {"ok": True, "bot_mode": mode}

    def set_mode(self, mode: Optional[str] = None):
        """Toggle between human_vs_bot (play) and bot_vs_bot (spectator)."""
        with self.lock:
            if mode is None or str(mode).strip() == "":
                mode = "human_vs_bot" if self.mode == "bot_vs_bot" else "bot_vs_bot"
            else:
                m = str(mode).strip().lower()
                if m in ("spectator", "watch", "bot_vs_bot", "bot-vs-bot", "botvsbot"):
                    mode = "bot_vs_bot"
                elif m in ("play", "human_vs_bot", "human-vs-bot", "humanvsbot", "play_vs_bot"):
                    mode = "human_vs_bot"
                else:
                    return {"ok": False, "error": "unknown mode (expected human_vs_bot or bot_vs_bot)"}
            self.mode = mode
            self.spectator = mode == "bot_vs_bot"
            self.human_persistent = D2Action(CMD_NOOP, 0.0, 0.0, 0)
            self.human_queued = None
            self.bot_action0 = D2Action(CMD_NOOP, 0.0, 0.0, 0)
        return {"ok": True, "mode": mode, "spectator": self.spectator, "bot_mode": self.bot_mode}

    def bot_mode_json(self) -> Dict[str, Any]:
        with self.lock:
            return {
                "ok": True,
                "mode": self.mode,
                "spectator": self.spectator,
                "bot_mode": self.bot_mode,
                "game_mode": self.game_mode,
                "types": ["human_vs_bot", "bot_vs_bot"],
            }

    def game_mode_json(self) -> Dict[str, Any]:
        with self.lock:
            return {
                "ok": True,
                "game_mode": self.game_mode,
                "game_mode_int": self.game_mode_int,
                "mode": self.game_mode,
                "lineup": list(self.lineup),
                "types": ["1v1", "5v5"],
            }

    def set_game_mode(self, mode: Any):
        """Live-switch between 1v1 Mid SF and full 5v5 Dota 2."""
        if mode is None:
            m = "5v5" if self.game_mode == "1v1" else "1v1"
        else:
            s = str(mode).strip().lower()
            if s in ("1v1", "1v1_sf", "sf", "1v1sf", "mid"):
                m = "1v1"
            elif s in ("5v5", "dota", "dota2", "full"):
                m = "5v5"
            else:
                return {"ok": False, "error": "unknown game mode (expected 1v1 or 5v5)"}
        with self.lock:
            if self.replay_ctrl is not None and self.replay_ctrl.enabled:
                self.replay_ctrl.enabled = False
                self._replay_prev = None
            self.game_mode_int = D2_MODE_5V5 if m == "5v5" else D2_MODE_1V1_SF
            self.game_mode = m
            if self._custom_lineup is not None:
                self.lineup = list(self._custom_lineup)
            else:
                self.lineup = list(DEFAULT_5V5_LINEUP if m == "5v5" else DEFAULT_1V1_LINEUP)
            self._create_batch_locked()
            self.human_persistent = D2Action(CMD_NOOP, 0.0, 0.0, 0)
            self.human_queued = None
            self.bot_action = D2Action(CMD_NOOP, 0.0, 0.0, 0)
            self.bot_action0 = D2Action(CMD_NOOP, 0.0, 0.0, 0)
            self.bot_actions5v5 = [D2Action(CMD_NOOP, 0.0, 0.0, 0) for _ in range(D2_MAX_HEROES)]
            self.round_over_at = None
            self.match_id += 1
        return {
            "ok": True,
            "game_mode": self.game_mode,
            "game_mode_int": self.game_mode_int,
            "mode": self.game_mode,
            "lineup": list(self.lineup),
        }

    def set_lineup(self, hero_ids: Any):
        """Update the 10-slot hero draft live and restart the current match."""
        if not isinstance(hero_ids, (list, tuple)) or len(hero_ids) != D2_MAX_HEROES:
            return {"ok": False, "error": "hero_ids must be a list of 10 hero ids"}
        try:
            ids = [int(x) for x in hero_ids]
        except Exception:
            return {"ok": False, "error": "hero_ids must be integers"}
        if any(x <= 0 or x > 999 for x in ids):
            return {"ok": False, "error": "hero_ids must be positive hero ids"}
        with self.lock:
            self._custom_lineup = list(ids)
            self.lineup = list(ids)
            if self.batch is not None:
                self._apply_lineup_locked()
                self.lib.d2_reset_batch(self.batch, None)
            self.human_persistent = D2Action(CMD_NOOP, 0.0, 0.0, 0)
            self.human_queued = None
            self.bot_actions5v5 = [D2Action(CMD_NOOP, 0.0, 0.0, 0) for _ in range(D2_MAX_HEROES)]
            self.round_over_at = None
            self.match_id += 1
        return {"ok": True, "lineup": ids, "game_mode": self.game_mode}

    def _env_locked(self):
        if self.batch is None:
            return None
        ptr = self.lib.d2_get_env_ptr(self.batch, 0)
        return ptr.contents if ptr else None

    def _replay_public_locked(self, ctrl, env) -> Dict[str, Any]:
        if ctrl is None:
            return {"enabled": False, "available": False}
        if ctrl.enabled and env is not None:
            return ctrl.payload(env)
        return {
            "enabled": False,
            "available": True,
            "match_id": ctrl.loader.match_id,
            "num_ticks": ctrl.loader.num_ticks,
        }

    def replay_status_json(self) -> Dict[str, Any]:
        with self.lock:
            ctrl = self.replay_ctrl
            env = self._env_locked() if ctrl is not None else None
            return {
                "replay_available": ctrl is not None,
                "replay_parity": self._replay_public_locked(ctrl, env),
            }

    def state_stream_json(self) -> Dict[str, Any]:
        """Compact state frame for /api/stream SSE (<15 KB/frame)."""
        s = self.state_json()
        if not s.get("ok"):
            return s
        return _compact_stream_state(s)

    def set_replay_mode(self, payload: Dict[str, Any]):
        ctrl = self.replay_ctrl
        if ctrl is None:
            return {"ok": False, "error": "replay trace unavailable"}
        with self.lock:
            if "parity_mode" in payload:
                pm = str(payload.get("parity_mode") or "").strip().lower()
                if pm in ("open_loop", "teacher_forced"):
                    ctrl.parity_mode = pm
                elif pm:
                    return {"ok": False, "error": "unknown parity_mode (expected open_loop or teacher_forced)"}
            if "playing" in payload:
                ctrl.playing = bool(payload.get("playing"))
            if "enabled" in payload:
                want_enabled = bool(payload.get("enabled"))
                if want_enabled and not ctrl.enabled:
                    self._replay_prev = (
                        self.game_mode,
                        list(self.lineup),
                        list(self._custom_lineup) if self._custom_lineup is not None else None,
                    )
                    self.game_mode_int = D2_MODE_5V5
                    self.game_mode = "5v5"
                    self.lineup = [int(x) for x in ctrl.loader.lineup[:D2_MAX_HEROES]]
                    self._create_batch_locked()
                    self.human_persistent = D2Action(CMD_NOOP, 0.0, 0.0, 0)
                    self.human_queued = None
                    self.bot_action = D2Action(CMD_NOOP, 0.0, 0.0, 0)
                    self.bot_action0 = D2Action(CMD_NOOP, 0.0, 0.0, 0)
                    self.bot_actions5v5 = [D2Action(CMD_NOOP, 0.0, 0.0, 0) for _ in range(D2_MAX_HEROES)]
                    self.round_over_at = None
                    self.match_id += 1
                    ctrl.enabled = True
                    ctrl.last_gt = None
                    env = self._env_locked()
                    if env is not None:
                        idx = ctrl.tick_idx
                        if "tick_idx" in payload:
                            try:
                                idx = int(payload.get("tick_idx"))
                            except (TypeError, ValueError):
                                idx = ctrl.tick_idx
                        idx = max(0, min(ctrl.loader.num_ticks - 1, idx))
                        ctrl.tick_idx = idx
                        ctrl.sync_env_to_tick(env, idx)
                elif not want_enabled and ctrl.enabled:
                    ctrl.enabled = False
                    prev = self._replay_prev
                    self._replay_prev = None
                    if prev is not None:
                        pmode, plineup, pcustom = prev
                        self.game_mode = pmode
                        self.game_mode_int = D2_MODE_5V5 if pmode == "5v5" else D2_MODE_1V1_SF
                        self._custom_lineup = pcustom
                        self.lineup = [int(x) for x in plineup[:D2_MAX_HEROES]]
                    self._create_batch_locked()
                    self.human_persistent = D2Action(CMD_NOOP, 0.0, 0.0, 0)
                    self.human_queued = None
                    self.bot_action = D2Action(CMD_NOOP, 0.0, 0.0, 0)
                    self.bot_action0 = D2Action(CMD_NOOP, 0.0, 0.0, 0)
                    self.bot_actions5v5 = [D2Action(CMD_NOOP, 0.0, 0.0, 0) for _ in range(D2_MAX_HEROES)]
                    self.round_over_at = None
                    self.match_id += 1
                elif want_enabled and ctrl.enabled and "tick_idx" in payload:
                    env = self._env_locked()
                    if env is not None:
                        try:
                            idx = int(payload.get("tick_idx"))
                        except (TypeError, ValueError):
                            idx = ctrl.tick_idx
                        idx = max(0, min(ctrl.loader.num_ticks - 1, idx))
                        ctrl.tick_idx = idx
                        ctrl.sync_env_to_tick(env, idx)
            env = self._env_locked()
            return {
                "ok": True,
                "game_mode": self.game_mode,
                "game_mode_int": self.game_mode_int,
                "lineup": list(self.lineup),
                "replay_available": True,
                "replay_parity": self._replay_public_locked(ctrl, env),
            }

    def replay_step(self, payload: Dict[str, Any]):
        ctrl = self.replay_ctrl
        if ctrl is None:
            return {"ok": False, "error": "replay trace unavailable"}
        with self.lock:
            if not ctrl.enabled:
                return {"ok": False, "error": "replay mode is not enabled"}
            env = self._env_locked()
            if env is None:
                return {"ok": False, "error": "no env state"}
            if "seek" in payload:
                try:
                    idx = int(payload.get("seek"))
                except (TypeError, ValueError):
                    return {"ok": False, "error": "seek must be an integer tick index"}
                idx = max(0, min(ctrl.loader.num_ticks - 1, idx))
                ctrl.tick_idx = idx
                ctrl.sync_env_to_tick(env, idx)
            elif payload.get("reanchor"):
                ctrl.sync_env_to_tick(env, ctrl.tick_idx)
            else:
                try:
                    delta = int(payload.get("delta", 1))
                except (TypeError, ValueError):
                    delta = 1
                delta = max(0, min(600, delta))
                for _ in range(delta):
                    ctrl.step_one_tick(self.lib, self.batch, env, D2Action)
            rp = ctrl.payload(env)
            return {
                "ok": True,
                "replay_available": True,
                "tick_idx": rp.get("tick_idx"),
                "metrics": rp.get("metrics"),
                "replay_parity": rp,
            }

    def stop(self, timeout: float = 2.0):
        self.running = False
        self._stop_event.set()
        t = getattr(self, "_thread", None)
        if t is not None and t is not threading.current_thread():
            t.join(timeout=timeout)
        with self.lock:
            batch = getattr(self, "batch", None)
            if batch:
                self.batch = None
                try:
                    self.lib.d2_destroy_batch(batch)
                except Exception:
                    pass
            ctrl = getattr(self, "replay_ctrl", None)
            self.replay_ctrl = None
            if ctrl is not None:
                try:
                    ctrl.close()
                except Exception:
                    pass

    def map_json(self) -> Dict[str, Any]:
        m = self.map
        walk = bytes(m.walk_grid)
        elev = bytes(m.elev_grid)
        nt = min(int(m.num_trees), D2_MAX_TREES)
        trees_x = [round(float(m.tree_x[i]), 1) for i in range(nt)]
        trees_y = [round(float(m.tree_y[i]), 1) for i in range(nt)]
        return {
            "map_source": self.map_source,
            "nav_size": D2_NAV_SIZE,
            "map_half": D2_MAP_HALF,
            "walk_b64": base64.b64encode(walk).decode("ascii"),
            "elev_b64": base64.b64encode(elev).decode("ascii"),
            "trees_x": trees_x,
            "trees_y": trees_y,
            "landmarks": {
                "rad_fountain": [m.rad_fountain_x, m.rad_fountain_y],
                "dire_fountain": [m.dire_fountain_x, m.dire_fountain_y],
                "rad_mid_t1": [m.rad_mid_t1_x, m.rad_mid_t1_y],
                "dire_mid_t1": [m.dire_mid_t1_x, m.dire_mid_t1_y],
                "rune_top": [m.rune_top_x, m.rune_top_y],
                "rune_bot": [m.rune_bot_x, m.rune_bot_y],
            },
        }

    def state_json(self) -> Dict[str, Any]:
        with self.lock:
            if self.batch is None:
                return {"ok": False, "error": "no env state"}
            ptr = self.lib.d2_get_env_ptr(self.batch, 0)
            if not ptr:
                return {"ok": False, "error": "no env state"}
            env: D2EnvState = ptr.contents
            heroes = []
            for i in range(D2_MAX_HEROES):
                h = env.heroes[i]
                if h.max_hp <= 0.0:
                    continue
                hid = int(h.hero_id) if int(h.hero_id) > 0 else 11
                heroes.append({
                    "slot": i, "x": h.x, "y": h.y, "z": h.z, "yaw": h.yaw,
                    "hp": h.hp, "max_hp": h.max_hp, "mp": h.mp, "max_mp": h.max_mp,
                    "alive": h.alive, "team": h.team, "vis_mask": h.vis_mask,
                    "hero_id": hid, "name": HERO_NAMES.get(hid, f"hero_{hid}"),
                    "lane": int(h.lane), "has_aegis": int(h.has_aegis),
                    "stun_timer": h.stun_timer, "slow_timer": h.slow_timer, "slow_pct": h.slow_pct,
                    "silence_timer": h.silence_timer, "bkb_timer": h.bkb_timer,
                    "buyback_cd": h.buyback_cd,
                    "level": h.level, "souls": h.souls, "gold": h.gold, "xp": h.xp,
                    "cs": h.cs, "denies": h.denies, "kills": h.kills, "deaths": h.deaths,
                    "raze_stacks": h.raze_stacks, "raze_stack_timer": h.raze_stack_timer,
                    "cd_q": h.cd_q, "cd_w": h.cd_w, "cd_e": h.cd_e, "cd_r": h.cd_r,
                    "attack_cd": h.attack_cd, "attack_windup": h.attack_windup,
                    "attack_range": h.attack_range, "attack_target_kind": h.attack_target_kind,
                    "attack_target_idx": h.attack_target_idx,
                    "cast_windup": h.cast_windup, "cast_ability": h.cast_ability,
                    "respawn_timer": h.respawn_timer, "salve_timer": h.salve_timer,
                    "bottle_timer": h.bottle_timer, "items": list(h.items),
                    "moving": h.moving, "move_tx": h.move_tx, "move_ty": h.move_ty,
                    "base_dmg": h.base_dmg, "move_speed": h.move_speed,
                    "inv_items": [int(x) for x in h.inv_items],
                    "inv_cd": [h.inv_cd[k] for k in range(6)],
                    "inv_charges": [int(h.inv_charges[k]) for k in range(6)],
                    "stash_items": [int(x) for x in h.stash_items],
                    "skill_points": int(h.skill_points),
                    "ability_lvl": [int(env.ext.ability_lvl[i][r]) for r in range(4)],
                    "stat_bonus_pts": int(h.stat_bonus_pts),
                    "tp_cd": h.tp_cd, "tp_channel": h.tp_channel,
                    "tp_tx": h.tp_tx, "tp_ty": h.tp_ty,
                    "has_aegis": int(h.has_aegis),
                    "has_cheese": int(h.has_cheese),
                    "has_refresher_shard": int(h.has_refresher_shard),
                    "aegis_reincarnate_timer": h.aegis_reincarnate_timer,
                    "invis": int(h.invis), "revealed": int(h.revealed),
                    "backpack": [int(env.real.inv742[i].backpack[k]) for k in range(3)],
                    "neutral_artifact": int(env.real.inv742[i].neutral_artifact),
                    "neutral_enchant": int(env.real.inv742[i].neutral_enchant),
                    "madstones": int(env.real.inv742[i].madstones),
                    "talent_mask": int(env.real.summons.talent_mask[i]),
                    "has_scepter": int(env.real.summons.has_scepter[i]),
                    "has_shard": int(env.real.summons.has_shard[i]),
                    "pt_attr": int(env.real.inv742[i].pt_attr),
                    "armlet_on": int(env.real.inv742[i].armlet_on),
                    "reliable_gold": float(env.real.lane_rules.reliable_gold[i]),
                })
            creeps = []
            for i in range(D2_MAX_CREEPS):
                c = env.creeps[i]
                if c.alive == 0 and c.max_hp <= 0:
                    continue
                creeps.append({
                    "idx": i, "x": c.x, "y": c.y, "hp": c.hp, "max_hp": c.max_hp,
                    "team": c.team, "alive": c.alive, "ranged": c.is_ranged,
                    "vis_mask": c.vis_mask, "aggro_hero": c.aggro_hero,
                    "lane": int(c.lane), "is_neutral": int(c.is_neutral),
                    "camp_id": int(c.camp_id), "wp_idx": int(c.wp_idx),
                })
            towers = []
            for i in range(D2_MAX_TOWERS):
                t = env.towers[i]
                if t.max_hp <= 0:
                    continue
                towers.append({
                    "idx": i, "x": t.x, "y": t.y, "z": t.z, "hp": t.hp, "max_hp": t.max_hp,
                    "team": t.team, "alive": t.alive, "tier": t.tier,
                    "lane": int(t.lane), "dmg": t.dmg, "armor": t.armor,
                    "attack_range": t.attack_range,
                    "target_kind": t.target_kind, "target_idx": t.target_idx,
                })
            projs = []
            for i in range(D2_MAX_PROJ):
                p = env.projs[i]
                if p.active == 0:
                    continue
                projs.append({
                    "x": p.x, "y": p.y, "team": p.team, "speed": p.speed,
                    "src_kind": p.src_kind, "src_idx": p.src_idx,
                    "dst_kind": p.dst_kind, "dst_idx": p.dst_idx,
                    "is_deny": p.is_deny, "miss": p.highground_miss,
                })
            runes = []
            for i in range(D2_MAX_RUNES):
                r = env.runes[i]
                if r.active == 0:
                    continue
                runes.append({"x": r.x, "y": r.y, "type": r.rune_type})
            wards = []
            for i in range(D2_MAX_WARDS):
                w = env.wards[i]
                if not w.active:
                    continue
                wards.append({
                    "idx": i, "x": w.x, "y": w.y, "team": int(w.team),
                    "ward_type": int(w.ward_type), "timer": w.timer,
                })
            r = env.roshan
            r_alive = int(r.alive) if r.max_hp > 0.0 else 0
            r_carrier = int(r.aegis_carrier) if (r_alive and 0 <= int(r.aegis_carrier) < D2_MAX_HEROES) else -1
            roshan = {
                "x": r.x if r.max_hp > 0.0 else ROSHAN_PIT_5V5[0],
                "y": r.y if r.max_hp > 0.0 else ROSHAN_PIT_5V5[1],
                "hp": r.hp, "max_hp": r.max_hp, "alive": r_alive,
                "respawn_timer": r.respawn_timer, "aegis_carrier": r_carrier,
                "aegis_timer": r.aegis_timer, "death_count": int(r.death_count),
            }
            couriers = []
            for i in range(D2_MAX_HEROES):
                c = env.couriers[i]
                if c.max_hp <= 0.0:
                    continue
                cargo = [int(c.cargo[k]) for k in range(6)]
                couriers.append({
                    "slot": i, "x": c.x, "y": c.y, "hp": c.hp, "max_hp": c.max_hp,
                    "alive": int(c.alive), "team": int(c.team), "flying": int(c.flying),
                    "state": int(c.state), "burst_timer": c.burst_timer, "burst_cd": c.burst_cd,
                    "cargo_count": sum(1 for v in cargo if v > 0), "cargo": cargo,
                    "owner_slot": int(c.owner_slot), "target_x": c.target_x, "target_y": c.target_y,
                    "respawn_timer": c.respawn_timer,
                })
            num_towers = int(env.num_towers)
            barracks = []
            for i in range(D2_MAX_BARRACKS):
                b = env.barracks[i]
                if b.max_hp <= 0.0:
                    continue
                t3 = int(b.team) * 12 + int(b.lane) * 3 + 2
                invuln = 1 if (num_towers < 24 or t3 >= num_towers or env.towers[t3].alive) else 0
                barracks.append({
                    "idx": i, "x": b.x, "y": b.y, "hp": b.hp, "max_hp": b.max_hp,
                    "alive": int(b.alive), "team": int(b.team), "lane": int(b.lane),
                    "is_ranged": int(b.is_ranged), "invuln": invuln,
                })
            drops = []
            for i in range(D2_MAX_DROPS):
                d = env.drops[i]
                if not d.active:
                    continue
                drops.append({
                    "x": d.x, "y": d.y, "kind": int(d.item_kind), "timer": d.timer,
                })
            waves = []
            for i in range(D2_MAX_LINEAR_WAVES):
                w = env.ext.waves[i]
                if not w.active:
                    continue
                waves.append({
                    "effect_id": int(w.effect_id), "team": int(w.team),
                    "caster_slot": int(w.caster_slot), "x": w.x, "y": w.y,
                    "vx": w.vx, "vy": w.vy, "start_radius": w.start_radius,
                    "end_radius": w.end_radius, "traveled": w.traveled,
                    "max_dist": w.max_dist, "dmg": w.dmg,
                })
            thinkers = []
            for i in range(D2_MAX_THINKERS):
                th = env.ext.thinkers[i]
                if not th.active:
                    continue
                thinkers.append({
                    "effect_id": int(th.effect_id), "team": int(th.team),
                    "caster_slot": int(th.caster_slot), "x": th.x, "y": th.y,
                    "radius": th.radius, "delay": th.delay, "duration": th.duration,
                    "interval": th.interval, "dmg": th.dmg,
                })
            glyph = {
                "cd": [env.glyph_cd[0], env.glyph_cd[1]],
                "timer": [env.glyph_timer[0], env.glyph_timer[1]],
            }
            summons = []
            for i in range(D2_MAX_SUMMONS):
                sm = env.real.summons.summons[i]
                if not sm.alive:
                    continue
                summons.append({
                    "idx": i, "x": sm.x, "y": sm.y, "hp": sm.hp, "max_hp": sm.max_hp,
                    "team": int(sm.team), "owner": int(sm.owner_slot), "kind": int(sm.kind),
                    "is_illusion": int(sm.is_illusion), "is_clone": int(sm.is_clone),
                    "lifetime": sm.lifetime,
                })
            obj = env.real.objectives
            objectives = {
                "is_night": int(env.real.lane_rules.is_night),
                "cut_trees": int(env.real.lane_rules.cut_count),
                "runes_ext": [
                    {"idx": i, "x": obj.runes[i].pos.x, "y": obj.runes[i].pos.y, "type": int(obj.runes[i].type)}
                    for i in range(D2_OBJ_RUNE_COUNT) if obj.runes[i].type > 0
                ],
                "lotus_pools": [
                    {"x": obj.lotus_pools[i].pos.x, "y": obj.lotus_pools[i].pos.y, "count": int(obj.lotus_pools[i].lotus_count)}
                    for i in range(D2_OBJ_SITE_COUNT)
                ],
                "twin_gates": [
                    {"x": obj.twin_gates[i].x, "y": obj.twin_gates[i].y}
                    for i in range(D2_OBJ_SITE_COUNT)
                ],
                "watchers": [
                    {"x": obj.watchers[i].x, "y": obj.watchers[i].y, "owner": int(obj.watchers[i].owner_team)}
                    for i in range(D2_OBJ_WATCHER_COUNT)
                ],
                "tormentor": {
                    "x": obj.tormentor.pos.x, "y": obj.tormentor.pos.y,
                    "alive": int(obj.tormentor.alive), "barrier": obj.tormentor.barrier,
                    "max_barrier": obj.tormentor.max_barrier, "deaths": int(obj.tormentor.death_count),
                },
            }
            lineup = [int(env.lineup[k]) for k in range(D2_MAX_HEROES)]
            if not any(x > 0 for x in lineup):
                lineup = list(self.lineup)
            ctrl = self.replay_ctrl
            replay_parity = self._replay_public_locked(ctrl, env)
            return {
                "ok": True,
                "assets_available": _assets_available(),
                "tick": env.tick, "game_time": env.game_time, "winner": env.winner,
                "next_wave_tick": env.next_wave_tick,
                "match_id": self.match_id,
                "mode": self.mode,
                "spectator": self.spectator,
                "bot_mode": self.bot_mode,
                "game_mode": self.game_mode,
                "game_mode_int": self.game_mode_int,
                "lineup": lineup,
                "replay_available": ctrl is not None,
                "replay_parity": replay_parity,
                "map_source": self.map_source,
                "sim_hz": round(self._sim_hz, 3),
                "step_ms": round(self._step_ms, 3),
                "step_compute_ms": round(self._step_compute_ms, 4),
                "target_hz": D2_TICK_HZ,
                "heroes": heroes, "creeps": creeps, "towers": towers,
                "projs": projs, "runes": runes,
                "roshan": roshan, "wards": wards,
                "couriers": couriers, "barracks": barracks, "drops": drops,
                "glyph": glyph,
                "summons": summons,
                "objectives": objectives, "mega_creeps": [int(env.mega_creeps[0]), int(env.mega_creeps[1])],
                "waves": waves, "thinkers": thinkers,
                "raze_fx": [
                    {"x": env.raze_fx_x[k], "y": env.raze_fx_y[k], "t": env.raze_fx_timer[k]}
                    for k in range(2)
                ],
                "step_reward": [env.step_reward[0], env.step_reward[1]],
            }


SESSION: Optional[GameSession] = None


class QuietThreadingHTTPServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def handle_error(self, request, client_address):
        exc = sys.exc_info()[1]
        if isinstance(exc, (BrokenPipeError, ConnectionResetError, TimeoutError)):
            return
        print(f"[http error] {exc}", flush=True)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "dota2c-play/1.1"

    def log_message(self, fmt, *args):  # quieter logs
        pass

    def _write(self, data: bytes) -> bool:
        try:
            self.wfile.write(data)
            return True
        except (BrokenPipeError, ConnectionResetError, TimeoutError, OSError):
            return False

    def _send_json(self, obj: Any, code: int = 200):
        try:
            body = json.dumps(obj, separators=(",", ":")).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self._write(body)
        except (BrokenPipeError, ConnectionResetError, TimeoutError, OSError):
            pass

    def _send_file(self, path: Path, ctype: str, cache: str = "no-store"):
        try:
            data = path.read_bytes()
        except OSError:
            self._send_json({"ok": False, "error": "not found"}, 404)
            return
        try:
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Cache-Control", cache)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self._write(data)
        except (BrokenPipeError, ConnectionResetError, TimeoutError, OSError):
            pass

    def _read_json(self) -> Dict[str, Any]:
        try:
            n = int(self.headers.get("Content-Length", "0") or "0")
            if n <= 0 or n > 1_000_000:
                return {}
            raw = self.rfile.read(n)
            obj = json.loads(raw.decode("utf-8"))
            return obj if isinstance(obj, dict) else {}
        except Exception:
            return {}

    def _require_session(self) -> bool:
        if SESSION is None:
            self._send_json({"ok": False, "error": "session not ready"}, 503)
            return False
        return True

    def _serve_asset(self, raw_rel: str):
        rel = unquote(raw_rel)
        if not rel or "\x00" in rel or rel.startswith("/") or rel.startswith("~"):
            return self._send_json({"ok": False, "error": "not found"}, 404)
        try:
            root = ASSETS_ROOT.resolve()
            target = (ASSETS_ROOT / rel).resolve()
        except (OSError, RuntimeError):
            return self._send_json({"ok": False, "error": "not found"}, 404)
        if not target.is_relative_to(root) or not target.is_file():
            return self._send_json({"ok": False, "error": "asset not found"}, 404)
        suffix = target.suffix.lower()
        ctypes_map = {
            ".png": "image/png",
            ".json": "application/json",
            ".jpg": "image/jpeg",
            ".jpeg": "image/jpeg",
            ".webp": "image/webp",
            ".gif": "image/gif",
            ".ico": "image/x-icon",
        }
        ctype = ctypes_map.get(suffix, "application/octet-stream")
        return self._send_file(target, ctype, cache="public, max-age=86400")

    def _write_chunk(self, data: bytes) -> bool:
        try:
            self.wfile.write(f"{len(data):x}\r\n".encode("ascii") + data + b"\r\n")
            self.wfile.flush()
            return True
        except (BrokenPipeError, ConnectionResetError, TimeoutError, OSError):
            return False

    def _client_gone(self) -> bool:
        try:
            r, _, _ = select.select([self.connection], [], [], 0)
            if r:
                peek = self.connection.recv(1, socket.MSG_PEEK)
                if not peek:
                    return True
        except (OSError, ValueError):
            return True
        return False

    def _stream_sse(self):
        q = parse_qs(urlsplit(self.path).query)
        try:
            hz = float(q.get("hz", ["30"])[0])
        except (TypeError, ValueError):
            hz = 30.0
        hz = max(20.0, min(30.0, hz))
        period = 1.0 / hz
        try:
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-cache")
            self.send_header("X-Accel-Buffering", "no")
            self.send_header("Transfer-Encoding", "chunked")
            self.end_headers()
            self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError, TimeoutError, OSError):
            self.close_connection = True
            return
        next_t = time.perf_counter()
        while SESSION is not None and not SESSION._stop_event.is_set():
            if self._client_gone():
                break
            try:
                body = json.dumps(SESSION.state_stream_json(), separators=(",", ":")).encode()
            except Exception:
                body = None
            if body is not None:
                if not self._write_chunk(b"data: " + body + b"\n\n"):
                    self.close_connection = True
                    return
            next_t += period
            sleep_for = next_t - time.perf_counter()
            if sleep_for > 0.0:
                SESSION._stop_event.wait(sleep_for)
            else:
                next_t = time.perf_counter()
        try:
            self.wfile.write(b"0\r\n\r\n")
            self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError, TimeoutError, OSError):
            pass
        self.close_connection = True

    def _do_get(self):
        parsed = urlsplit(self.path)
        path = parsed.path
        if path in ("/", "/index.html"):
            return self._send_file(WEB_DIR / "index.html", "text/html; charset=utf-8")
        if path.startswith("/assets/"):
            return self._serve_asset(path[len("/assets/"):])
        if not self._require_session():
            return
        if path == "/api/stream":
            return self._stream_sse()
        if path == "/api/state":
            return self._send_json(SESSION.state_json())
        if path == "/api/map":
            return self._send_json(SESSION.map_json())
        if path == "/api/bot_mode":
            return self._send_json(SESSION.bot_mode_json())
        if path == "/api/game_mode":
            return self._send_json(SESSION.game_mode_json())
        if path == "/api/lineup":
            return self._send_json(SESSION.game_mode_json())
        if path == "/api/health":
            health = {
                "ok": True,
                "mode": SESSION.mode,
                "spectator": SESSION.spectator,
                "bot_mode": SESSION.bot_mode,
                "game_mode": SESSION.game_mode,
                "game_mode_int": SESSION.game_mode_int,
                "lineup": list(SESSION.lineup),
                "ppo_available": SESSION.ppo_bot is not None,
                "map_source": SESSION.map_source,
                "assets_available": _assets_available(),
                "sim_hz": round(SESSION._sim_hz, 3),
                "step_ms": round(SESSION._step_ms, 3),
            }
            health.update(SESSION.replay_status_json())
            return self._send_json(health)
        return self._send_json({"ok": False, "error": "not found"}, 404)

    def do_GET(self):
        try:
            self._do_get()
        except Exception as exc:
            if self.path.startswith("/api/stream"):
                self.close_connection = True
                return
            self._send_json({"ok": False, "error": f"internal error: {type(exc).__name__}"}, 500)

    def _do_post(self):
        path = self.path.split("?", 1)[0]
        payload = self._read_json()
        if not self._require_session():
            return
        if path == "/api/action":
            return self._send_json(SESSION.set_action(payload))
        if path == "/api/reset":
            return self._send_json(SESSION.reset())
        if path == "/api/bot":
            return self._send_json(SESSION.set_bot(str(payload.get("mode", "scripted"))))
        if path == "/api/bot_mode":
            if "mode" in payload:
                target = payload.get("mode")
            elif "spectator" in payload:
                target = "bot_vs_bot" if bool(payload.get("spectator")) else "human_vs_bot"
            else:
                target = None
            return self._send_json(SESSION.set_mode(target))
        if path == "/api/game_mode":
            return self._send_json(SESSION.set_game_mode(payload.get("mode", payload.get("game_mode"))))
        if path == "/api/lineup":
            ids = payload.get("hero_ids", payload.get("lineup"))
            return self._send_json(SESSION.set_lineup(ids))
        if path == "/api/dev_levelup":
            return self._send_json(SESSION.dev_levelup())
        if path == "/api/replay_mode":
            return self._send_json(SESSION.set_replay_mode(payload))
        if path == "/api/replay_step":
            return self._send_json(SESSION.replay_step(payload))
        return self._send_json({"ok": False, "error": "not found"}, 404)

    def do_POST(self):
        try:
            self._do_post()
        except Exception as exc:
            self._send_json({"ok": False, "error": f"internal error: {type(exc).__name__}"}, 500)

    def _method_not_allowed(self):
        self._send_json({"ok": False, "error": "method not allowed"}, 405)

    do_PUT = _method_not_allowed
    do_DELETE = _method_not_allowed
    do_PATCH = _method_not_allowed
    do_OPTIONS = _method_not_allowed
    do_HEAD = _method_not_allowed


def main():
    global SESSION
    ap = argparse.ArgumentParser(description="dota2.c playable 2D browser server")
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8765)
    ap.add_argument("--lib", default=str(DEFAULT_LIB))
    ap.add_argument("--map", default=None,
                    help="optional .d2map binary (default: auto-detect build/dota_742.d2map, else synthetic mid arena)")
    ap.add_argument("--bot", choices=["scripted", "ppo", "none"], default="scripted")
    ap.add_argument("--spectator", action="store_true", help="start in bot_vs_bot spectator mode")
    ap.add_argument("--mode", choices=["1v1", "5v5"], default="1v1",
                    help="game mode: 1v1 Mid Shadow Fiend or full 5v5 Dota 2")
    ap.add_argument("--lineup", default=None,
                    help="optional comma-separated 10 hero_ids for the 5v5 draft")
    ap.add_argument("--ppo-checkpoint", default=None)
    ap.add_argument("--seed", type=int, default=42)
    ap.add_argument("--replay", default=None,
                    help="optional .d2rep trace for 30 Hz ghost-overlay replay parity (default: auto-detect build/replays/*.d2rep)")
    args = ap.parse_args()

    if not Path(args.lib).exists():
        raise SystemExit(f"Library not found: {args.lib}. Build it with `make cpu`.")
    lineup = None
    if args.lineup:
        try:
            lineup = [int(x.strip()) for x in str(args.lineup).split(",") if x.strip() != ""]
        except ValueError:
            raise SystemExit("--lineup must be 10 comma-separated hero ids")
        if len(lineup) != D2_MAX_HEROES:
            raise SystemExit(f"--lineup needs 10 hero ids, got {len(lineup)}")
    SESSION = GameSession(
        args.lib, args.map, bot_mode=args.bot, seed=args.seed,
        ppo_checkpoint=args.ppo_checkpoint, spectator=args.spectator,
        game_mode=args.mode, lineup=lineup, replay_path=args.replay,
    )
    srv = QuietThreadingHTTPServer((args.host, args.port), Handler)
    shutting_down = {"flag": False}

    def _handle_signal(signum, frame):
        if shutting_down["flag"]:
            return
        shutting_down["flag"] = True
        # shutdown() must run outside the serve_forever thread
        threading.Thread(target=srv.shutdown, daemon=True).start()

    try:
        signal.signal(signal.SIGINT, _handle_signal)
        signal.signal(signal.SIGTERM, _handle_signal)
    except Exception:
        pass

    print(
        f"[dota2.c] playable client -> http://{args.host}:{args.port}/  "
        f"(lib={args.lib}, bot={SESSION.bot_mode}, mode={SESSION.mode}, "
        f"game={SESSION.game_mode}, lineup={SESSION.lineup}, map={SESSION.map_source})",
        flush=True,
    )
    try:
        srv.serve_forever(poll_interval=0.2)
    except KeyboardInterrupt:
        pass
    finally:
        shutting_down["flag"] = True
        try:
            srv.server_close()
        except Exception:
            pass
        SESSION.stop()
        print("[dota2.c] server stopped cleanly", flush=True)


if __name__ == "__main__":
    main()
