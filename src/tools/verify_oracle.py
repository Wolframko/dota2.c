#!/usr/bin/env python3
"""Verify Shadow Fiend (lvl 1) live D2EnvState metrics against the 7.42 oracle.

The oracle is read from a locally-unpacked live Dota 2 data dump
(``static_live.json`` / ``values_live.json`` in ``--oracle-dir``) when present,
and otherwise rebuilt from the clean-room header ``include/dota2_vdf_gen.h`` so
the check also works in CI without ``dota2-sandbox``.

Usage:
    python3 src/tools/verify_oracle.py [--strict] [--out docs/ORACLE_PARITY.md]
                                       [--lib build/libdota2_cpu.so]
                                       [--oracle-dir PATH]
    python3 src/tools/verify_oracle.py --all-127 [--strict]
                                       [--out-127 docs/ORACLE_PARITY_127.md]
                                       [--lib build/libdota2_cpu.so]
                                       [--oracle-dir PATH]
"""

from __future__ import annotations

import argparse
import ctypes
import json
import math
import re
import sys
from pathlib import Path
from typing import Dict, List, Optional, Tuple

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
DEFAULT_LIB = REPO_ROOT / "build" / "libdota2_cpu.so"
DEFAULT_ORACLE_DIR = Path("/home/ubuntu/dota2-sandbox/tools/live/out")
HEADER_PATH = REPO_ROOT / "include" / "dota2_vdf_gen.h"
HEROES_HEADER_PATH = REPO_ROOT / "include" / "dota2_heroes_742.h"
DEFAULT_OUT_127 = REPO_ROOT / "docs" / "ORACLE_PARITY_127.md"

D2_CMD_CAST_Q = 6
D2_CMD_NOOP = 0
D2_MODE_1V1_SF = 0
D2_MODE_5V5 = 1

# metric key -> (display label, tolerance for PASS)
METRICS: List[Tuple[str, str, float]] = [
    ("hp", "Max HP (lvl 1)", 0.5),
    ("mana", "Max MP (lvl 1)", 0.5),
    ("armor", "Armor (lvl 1)", 0.01),
    ("move_speed", "Move Speed", 0.5),
    ("attack_range", "Attack Range", 0.5),
    ("base_dmg_avg", "Base Damage (avg)", 0.5),
    ("raze_cd", "Raze Cooldown (s)", 0.05),
    ("raze_mana", "Raze Mana Cost", 0.5),
    ("raze_cast_point", "Raze Cast Point (s)", 0.034),  # 1 tick @ 30 Hz quantization
    ("raze_stack_duration", "Raze Stack Duration (s)", 0.035),  # 1 tick @ 30 Hz decrement on cast tick
    ("raze_damage_l1", "Raze Damage lvl 1 (post-MR)", 0.5),
    ("raze_range_l1", "Raze Range lvl 1", 0.5),
]


def _import_env_wrapper():
    """Reuse the RL binding's ctypes structs (single ABI source: include/dota2.h)."""
    root = str(REPO_ROOT)
    if root not in sys.path:
        sys.path.insert(0, root)
    try:
        import rl.env_wrapper as ew  # type: ignore
        return ew
    except Exception:
        return None


def _load_abi():
    ew = _import_env_wrapper()
    if ew is not None:
        return ew.D2Action, ew.D2EnvState, ew.D2MapData, ew.D2LibraryError if hasattr(ew, "D2LibraryError") else RuntimeError

    class D2Action(ctypes.Structure):
        _fields_ = [
            ("cmd", ctypes.c_int32),
            ("tx", ctypes.c_float),
            ("ty", ctypes.c_float),
            ("target_idx", ctypes.c_int32),
        ]

    class D2Hero(ctypes.Structure):
        _fields_ = [
            ("x", ctypes.c_float), ("y", ctypes.c_float), ("z", ctypes.c_float),
            ("yaw", ctypes.c_float),
            ("hp", ctypes.c_float), ("max_hp", ctypes.c_float),
            ("mp", ctypes.c_float), ("max_mp", ctypes.c_float),
            ("move_speed", ctypes.c_float), ("base_dmg", ctypes.c_float),
            ("armor", ctypes.c_float), ("attack_range", ctypes.c_float),
            ("attack_cd", ctypes.c_float), ("attack_windup", ctypes.c_float),
            ("attack_target_kind", ctypes.c_int32), ("attack_target_idx", ctypes.c_int32),
            ("cast_windup", ctypes.c_float), ("cast_ability", ctypes.c_int32),
            ("cd_q", ctypes.c_float), ("cd_w", ctypes.c_float),
            ("cd_e", ctypes.c_float), ("cd_r", ctypes.c_float),
            ("raze_stack_timer", ctypes.c_float), ("raze_stacks", ctypes.c_int32),
            ("souls", ctypes.c_int32), ("level", ctypes.c_int32),
            ("xp", ctypes.c_float), ("gold", ctypes.c_float),
            ("cs", ctypes.c_int32), ("denies", ctypes.c_int32),
            ("kills", ctypes.c_int32), ("deaths", ctypes.c_int32),
            ("respawn_timer", ctypes.c_float), ("salve_timer", ctypes.c_float),
            ("bottle_timer", ctypes.c_float),
            ("items", ctypes.c_int32 * 6),
            ("move_tx", ctypes.c_float), ("move_ty", ctypes.c_float),
            ("moving", ctypes.c_uint8), ("alive", ctypes.c_uint8),
            ("team", ctypes.c_uint8), ("vis_mask", ctypes.c_uint8),
            ("hero_id", ctypes.c_int32),
            ("stun_timer", ctypes.c_float), ("slow_timer", ctypes.c_float),
            ("slow_pct", ctypes.c_float), ("silence_timer", ctypes.c_float),
            ("bkb_timer", ctypes.c_float), ("buyback_cd", ctypes.c_float),
            ("magic_resist", ctypes.c_float), ("attack_point", ctypes.c_float),
            ("bat", ctypes.c_float), ("proj_speed", ctypes.c_float),
            ("turn_rate", ctypes.c_float),
            ("lane", ctypes.c_uint8), ("has_aegis", ctypes.c_uint8),
            ("_pad_s3", ctypes.c_uint8 * 2),
        ]

    class D2Creep(ctypes.Structure):
        _fields_ = [
            ("x", ctypes.c_float), ("y", ctypes.c_float), ("z", ctypes.c_float),
            ("hp", ctypes.c_float), ("max_hp", ctypes.c_float),
            ("dmg", ctypes.c_float), ("armor", ctypes.c_float),
            ("attack_range", ctypes.c_float), ("attack_cd", ctypes.c_float),
            ("aggro_timer", ctypes.c_float), ("aggro_hero", ctypes.c_int32),
            ("alive", ctypes.c_uint8), ("team", ctypes.c_uint8),
            ("is_ranged", ctypes.c_uint8), ("vis_mask", ctypes.c_uint8),
            ("lane", ctypes.c_uint8), ("wp_idx", ctypes.c_uint8),
            ("camp_id", ctypes.c_uint8), ("is_neutral", ctypes.c_uint8),
        ]

    class D2Tower(ctypes.Structure):
        _fields_ = [
            ("x", ctypes.c_float), ("y", ctypes.c_float), ("z", ctypes.c_float),
            ("hp", ctypes.c_float), ("max_hp", ctypes.c_float),
            ("dmg", ctypes.c_float), ("armor", ctypes.c_float),
            ("attack_range", ctypes.c_float), ("attack_cd", ctypes.c_float),
            ("target_kind", ctypes.c_int32), ("target_idx", ctypes.c_int32),
            ("alive", ctypes.c_uint8), ("team", ctypes.c_uint8),
            ("tier", ctypes.c_uint8), ("lane", ctypes.c_uint8),
        ]

    class D2Projectile(ctypes.Structure):
        _fields_ = [
            ("x", ctypes.c_float), ("y", ctypes.c_float),
            ("speed", ctypes.c_float), ("dmg", ctypes.c_float),
            ("src_kind", ctypes.c_int32), ("src_idx", ctypes.c_int32),
            ("dst_kind", ctypes.c_int32), ("dst_idx", ctypes.c_int32),
            ("active", ctypes.c_uint8), ("team", ctypes.c_uint8),
            ("is_deny", ctypes.c_uint8), ("highground_miss", ctypes.c_uint8),
        ]

    class D2Rune(ctypes.Structure):
        _fields_ = [
            ("x", ctypes.c_float), ("y", ctypes.c_float),
            ("active", ctypes.c_uint8), ("rune_type", ctypes.c_uint8),
            ("_pad", ctypes.c_uint8 * 2),
        ]

    class D2Roshan(ctypes.Structure):
        _fields_ = [
            ("x", ctypes.c_float), ("y", ctypes.c_float),
            ("hp", ctypes.c_float), ("max_hp", ctypes.c_float),
            ("dmg", ctypes.c_float), ("armor", ctypes.c_float),
            ("attack_cd", ctypes.c_float), ("respawn_timer", ctypes.c_float),
            ("death_count", ctypes.c_int32), ("aegis_carrier", ctypes.c_int32),
            ("aegis_timer", ctypes.c_float), ("alive", ctypes.c_uint8),
            ("_pad", ctypes.c_uint8 * 3),
        ]

    class D2Ward(ctypes.Structure):
        _fields_ = [
            ("x", ctypes.c_float), ("y", ctypes.c_float),
            ("timer", ctypes.c_float), ("team", ctypes.c_uint8),
            ("ward_type", ctypes.c_uint8), ("active", ctypes.c_uint8),
            ("_pad", ctypes.c_uint8),
        ]

    class D2EnvState(ctypes.Structure):
        _fields_ = [
            ("rng_state", ctypes.c_uint32), ("tick", ctypes.c_int32),
            ("game_time", ctypes.c_float), ("mode", ctypes.c_int32),
            ("next_wave_tick", ctypes.c_int32), ("winner", ctypes.c_int32),
            ("num_heroes", ctypes.c_int32), ("num_towers", ctypes.c_int32),
            ("heroes", D2Hero * 10), ("creeps", D2Creep * 64),
            ("towers", D2Tower * 24), ("projs", D2Projectile * 64),
            ("runes", D2Rune * 4),
            ("step_reward", ctypes.c_float * 2),
            ("raze_fx_x", ctypes.c_float * 2), ("raze_fx_y", ctypes.c_float * 2),
            ("raze_fx_timer", ctypes.c_float * 2),
            ("roshan", D2Roshan),
            ("wards", D2Ward * 16),
            ("camp_respawn", ctypes.c_float * 18),
            ("lineup", ctypes.c_int32 * 10),
        ]

    class D2MapData(ctypes.Structure):
        _fields_ = [("_opaque", ctypes.c_uint8 * 1)]

    return D2Action, D2EnvState, D2MapData, RuntimeError


# ---------------------------------------------------------------------------
# Oracle loading
# ---------------------------------------------------------------------------

def _float_at(d: Dict, key: str) -> Optional[float]:
    v = d.get(key)
    if isinstance(v, (int, float)):
        return float(v)
    return None


def load_oracle_live(oracle_dir: Path) -> Tuple[Dict[str, float], str]:
    """Read 7.42 SF lvl-1 stats from a live Dota 2 data dump."""
    static_path = oracle_dir / "static_live.json"
    if not static_path.is_file():
        raise FileNotFoundError(static_path)
    with open(static_path, "r", encoding="utf-8") as f:
        static = json.load(f)
    sf = static.get("npc_dota_hero_nevermore")
    if not sf or not sf.get("stats"):
        raise KeyError("npc_dota_hero_nevermore.stats missing in static_live.json")
    lvl1 = sf["stats"][0]
    out: Dict[str, float] = {}
    for key, live_key in (
        ("hp", "hp"), ("mana", "mana"), ("armor", "armor"),
        ("move_speed", "ms"), ("attack_range", "range"),
        ("base_dmg_avg", "dmgAvg"),
    ):
        v = _float_at(lvl1, live_key)
        if v is not None:
            out[key] = v
    mr_pct = _float_at(lvl1, "mrBase")
    mr_frac = (mr_pct / 100.0) if mr_pct is not None else 0.27

    values_path = oracle_dir / "values_live.json"
    if values_path.is_file():
        with open(values_path, "r", encoding="utf-8") as f:
            values = json.load(f)
        # Prefer the .A variant (stock ability values), else first Nevermore key.
        hero_keys = [k for k in values if k.startswith("npc_dota_hero_nevermore.")]
        hero_key = next((k for k in hero_keys if k.endswith(".A")), hero_keys[0] if hero_keys else None)
        if hero_key is not None:
            ab = values[hero_key].get("abilities", {}).get("nevermore_shadowraze1")
            if ab and ab.get("lv"):
                lv = ab["lv"][0]
                v = lv.get("v", {})
                mapping = {
                    "raze_cd": lv.get("cd"),
                    "raze_mana": lv.get("mc"),
                    "raze_cast_point": lv.get("cp"),
                    "raze_stack_duration": v.get("duration"),
                    "raze_damage_l1": (v.get("shadowraze_damage") * (1.0 - mr_frac))
                    if isinstance(v.get("shadowraze_damage"), (int, float)) else None,
                    "raze_range_l1": v.get("shadowraze_range"),
                }
                for k, val in mapping.items():
                    if isinstance(val, (int, float)):
                        out[k] = float(val)
    return out, f"live dump `{static_path}`"


def _parse_define(header: str, name: str) -> Optional[float]:
    m = re.search(r"^\s*#define\s+" + re.escape(name) + r"\s+([-+0-9.eE]+)f?\s*$", header, re.M)
    return float(m.group(1)) if m else None


def _parse_float_array(header: str, name: str) -> List[float]:
    m = re.search(re.escape(name) + r"\s*\[\s*\d*\s*\]\s*=\s*\{([^}]*)\}", header)
    if not m:
        return []
    vals: List[float] = []
    for tok in m.group(1).split(","):
        tok = tok.strip().rstrip("f")
        if tok:
            try:
                vals.append(float(tok))
            except ValueError:
                pass
    return vals


def load_oracle_header(header_path: Path = HEADER_PATH) -> Tuple[Dict[str, float], str]:
    """Self-contained fallback: derive 7.42 SF lvl-1 stats from dota2_vdf_gen.h."""
    header = header_path.read_text(encoding="utf-8")
    out: Dict[str, float] = {}

    def req(name: str) -> float:
        v = _parse_define(header, name)
        if v is None:
            raise KeyError(f"{name} not found in {header_path}")
        return v

    base_hp = req("D2_SF_BASE_HP")
    base_mp = req("D2_SF_BASE_MP")
    base_str = req("D2_SF_BASE_STR")
    base_agi = req("D2_SF_BASE_AGI")
    base_int = req("D2_SF_BASE_INT")
    base_armor = req("D2_SF_BASE_ARMOR")

    out["hp"] = base_hp + base_str * 20.0
    out["mana"] = base_mp + base_int * 12.0
    out["armor"] = base_armor + base_agi / 6.0
    out["move_speed"] = req("D2_SF_MOVE_SPEED")
    out["attack_range"] = req("D2_SF_ATTACK_RANGE")
    out["base_dmg_avg"] = 0.5 * (req("D2_SF_BASE_DMG_MIN") + req("D2_SF_BASE_DMG_MAX")) + base_agi  # SF is agility
    mr_frac = 0.25 + 0.00125 * base_int
    out["raze_cd"] = req("D2_SF_RAZE_CD")
    out["raze_mana"] = req("D2_SF_RAZE_MANA")
    out["raze_stack_duration"] = req("D2_SF_RAZE_STACK_DURATION")

    # Cast point / damage / range live in the SF spec struct or arrays.
    cp = re.search(r"D2_SF_742_SPEC\s*=\s*\{(.*?)\};", header, re.S)
    if cp:
        nums = re.findall(r"-?\d+(?:\.\d+)?", cp.group(1))
        # Scalar fields before raze arrays (indices 0..20), then 4+4+3
        # damage/stack/range values (21..31), then mana(32), cd(33),
        # stack_duration(34), soul_dmg(35), max_stacks(36), cast_point(37).
        if len(nums) > 37:
            out["raze_cast_point"] = float(nums[37])
    dmg = _parse_float_array(header, "D2_SF_RAZE_DAMAGE")
    rng = _parse_float_array(header, "D2_SF_RAZE_RANGE")
    if dmg:
        out["raze_damage_l1"] = dmg[0] * (1.0 - mr_frac)
    if rng:
        out["raze_range_l1"] = rng[0]
    return out, f"clean-room header `{header_path}`"


def load_oracle(oracle_dir: Optional[Path]) -> Tuple[Dict[str, float], str]:
    if oracle_dir is not None:
        try:
            return load_oracle_live(oracle_dir)
        except (FileNotFoundError, KeyError, json.JSONDecodeError):
            pass
    else:
        try:
            return load_oracle_live(DEFAULT_ORACLE_DIR)
        except (FileNotFoundError, KeyError, json.JSONDecodeError):
            pass
    return load_oracle_header()


# ---------------------------------------------------------------------------
# Patch 7.42 all-127 heroes
# ---------------------------------------------------------------------------

ALL127_METRICS: List[Tuple[str, str, str, float]] = [
    # oracle key, display label, D2Hero field, tolerance for PASS
    ("hp", "Max HP", "max_hp", 0.5),
    ("mana", "Max MP", "max_mp", 0.5),
    ("armor", "Armor", "armor", 0.01),
    ("ms", "Move Speed", "move_speed", 0.5),
    ("range", "Attack Range", "attack_range", 0.5),
    ("dmgAvg", "Base Damage", "base_dmg", 0.5),
    ("mr", "Magic Resist", "magic_resist", 0.005),
]


def load_heroes_header(header_path: Path = HEROES_HEADER_PATH) -> List[Dict]:
    """Parse the clean-room Patch 7.42 127-hero table from dota2_heroes_742.h."""
    text = header_path.read_text(encoding="utf-8")
    start = text.find("D2_ALL_HEROES_742[D2_ALL_HEROES_742_COUNT]")
    if start < 0:
        start = text.find("D2_ALL_HEROES_742,")
    if start < 0:
        raise KeyError(f"D2_ALL_HEROES_742 table not found in {header_path}")
    body = text[text.find("{", start) + 1:]
    entries = re.findall(
        r'\{\s*(\d+),\s*"([^"]+)",\s*(\d+),\s*(\d+),\s*\{\s*0\s*,\s*0\s*\},\s*(.*?)\s*\},',
        body,
        re.S,
    )
    heroes: List[Dict] = []
    for hid, short_name, primary_attr, is_ranged, rest in entries:
        nums = [float(x.rstrip("f")) for x in re.findall(r"-?\d+(?:\.\d+)?", rest)]
        if len(nums) != 22:
            raise ValueError(f"unexpected field count for {short_name}: {len(nums)}")
        heroes.append({
            "hero_id": int(hid),
            "short_name": short_name,
            "primary_attr": int(primary_attr),
            "is_ranged": int(is_ranged),
            "base_hp": nums[0], "base_hp_regen": nums[1],
            "base_mp": nums[2], "base_mp_regen": nums[3],
            "base_armor": nums[4], "base_mr": nums[5],
            "base_dmg_min": nums[6], "base_dmg_max": nums[7],
            "base_str": nums[8], "base_agi": nums[9], "base_int": nums[10],
            "str_gain": nums[11], "agi_gain": nums[12], "int_gain": nums[13],
            "attack_range": nums[14], "bat": nums[15], "move_speed": nums[16],
            "turn_rate": nums[17], "attack_point": nums[18],
            "proj_speed": nums[19], "day_vision": nums[20],
            "night_vision": nums[21],
        })
    if len(heroes) != 127:
        raise ValueError(f"expected 127 heroes in {header_path}, parsed {len(heroes)}")
    return heroes


def load_oracle_all_live(oracle_dir: Path) -> Tuple[Dict[str, Dict[str, float]], str]:
    """Read all 127 Patch 7.42 lvl-1 hero stat lines from static_live.json."""
    static_path = oracle_dir / "static_live.json"
    if not static_path.is_file():
        raise FileNotFoundError(static_path)
    with open(static_path, "r", encoding="utf-8") as f:
        static = json.load(f)
    out: Dict[str, Dict[str, float]] = {}
    for key, val in static.items():
        if not key.startswith("npc_dota_hero_") or not isinstance(val, dict):
            continue
        short = key[len("npc_dota_hero_"):]
        stats = val.get("stats")
        if not stats:
            continue
        lvl1 = stats[0]
        row: Dict[str, float] = {}
        for out_key, live_key in (
            ("hp", "hp"), ("mana", "mana"), ("armor", "armor"),
            ("ms", "ms"), ("range", "range"), ("dmgAvg", "dmgAvg"),
        ):
            v = _float_at(lvl1, live_key)
            if v is not None:
                row[out_key] = v
        mr_pct = _float_at(lvl1, "mrBase")
        if mr_pct is not None:
            row["mr"] = mr_pct / 100.0
        out[short] = row
    return out, f"live dump `{static_path}`"


def load_oracle_all_header(
    heroes: List[Dict], header_path: Path = HEROES_HEADER_PATH
) -> Tuple[Dict[str, Dict[str, float]], str]:
    """Self-contained CI fallback: derive 7.42 lvl-1 stats from dota2_heroes_742.h."""
    out: Dict[str, Dict[str, float]] = {}
    for h in heroes:
        bstr, bagi, bint = h["base_str"], h["base_agi"], h["base_int"]
        attr = h["primary_attr"]
        if attr == 0:
            bonus = bstr
        elif attr == 1:
            bonus = bagi
        elif attr == 2:
            bonus = bint
        else:
            bonus = 0.45 * (bstr + bagi + bint)
        bonus = math.floor(bonus + 1e-6)
        mana = (
            0.0 if h["hero_id"] == 59
            else (h["base_mp"] + 6.0 * bstr if h["hero_id"] == 84 else h["base_mp"] + 12.0 * bint)
        )
        out[h["short_name"]] = {
            "hp": h["base_hp"] + 20.0 * bstr,
            "mana": mana,
            "armor": h["base_armor"] + bagi / 6.0,
            "ms": h["move_speed"],
            "range": h["attack_range"],
            "dmgAvg": math.floor(
                0.5 * (h["base_dmg_min"] + h["base_dmg_max"]) + 1e-6
            ) + bonus,
            "mr": h["base_mr"] / 100.0 + 0.00125 * bint,
        }
    return out, f"clean-room header `{header_path}`"


def load_oracle_all(
    heroes: List[Dict], oracle_dir: Optional[Path]
) -> Tuple[Dict[str, Dict[str, float]], str]:
    if oracle_dir is not None:
        try:
            return load_oracle_all_live(oracle_dir)
        except (FileNotFoundError, KeyError, json.JSONDecodeError):
            pass
    else:
        try:
            return load_oracle_all_live(DEFAULT_ORACLE_DIR)
        except (FileNotFoundError, KeyError, json.JSONDecodeError):
            pass
    return load_oracle_all_header(heroes)


# ---------------------------------------------------------------------------
# Engine probing
# ---------------------------------------------------------------------------

def probe_engine(lib_path: Path) -> Tuple[Dict[str, float], Dict[str, float]]:
    """Return (reset_metrics, post_tick_metrics) read from live D2EnvState."""
    import math

    D2Action, D2EnvState, D2MapData, LibErr = _load_abi()
    if not lib_path.is_file():
        raise LibErr(f"engine library not found: {lib_path}")
    lib = ctypes.CDLL(str(lib_path))

    lib.d2_create_batch.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.POINTER(D2MapData), ctypes.c_uint32]
    lib.d2_create_batch.restype = ctypes.c_void_p
    lib.d2_destroy_batch.argtypes = [ctypes.c_void_p]
    lib.d2_step_batch.argtypes = [ctypes.c_void_p, ctypes.POINTER(D2Action), ctypes.c_int]
    lib.d2_get_env_ptr.argtypes = [ctypes.c_void_p, ctypes.c_int]
    lib.d2_get_env_ptr.restype = ctypes.POINTER(D2EnvState)

    batch = lib.d2_create_batch(1, D2_MODE_1V1_SF, None, 1337)
    if not batch:
        raise LibErr("d2_create_batch returned NULL")
    try:
        env_ptr = lib.d2_get_env_ptr(batch, 0)
        env = env_ptr.contents
        h = env.heroes[0]

        reset = {
            "hp": float(h.max_hp),
            "mana": float(h.max_mp),
            "armor": float(h.armor),
            "move_speed": float(h.move_speed),
            "attack_range": float(h.attack_range),
            "base_dmg_avg": float(h.base_dmg),
            "start_hp": float(h.hp),
            "start_mp": float(h.mp),
            "hero_x": float(h.x),
            "hero_y": float(h.y),
            "hero_yaw": float(h.yaw),
            "start_enemy_hp": float(env.heroes[5].hp),
        }

        # Place the enemy hero at the Q (200u) raze impact point so the cast
        # both applies damage and the raze stack debuff we can read back.
        dist = 200.0
        cx = reset["hero_x"] + math.cos(reset["hero_yaw"]) * dist
        cy = reset["hero_y"] + math.sin(reset["hero_yaw"]) * dist
        env.heroes[5].x = cx
        env.heroes[5].y = cy

        acts = (D2Action * 2)()
        acts[0].cmd = D2_CMD_CAST_Q
        acts[0].tx = 0.0
        acts[0].ty = 0.0
        acts[0].target_idx = 0
        acts[1].cmd = D2_CMD_NOOP
        lib.d2_step_batch(batch, acts, 1)

        noop = (D2Action * 2)()
        noop[0].cmd = D2_CMD_NOOP
        noop[1].cmd = D2_CMD_NOOP
        cast_ticks = 1
        resolved = False
        for _ in range(90):
            env = env_ptr.contents
            h = env.heroes[0]
            if h.mp < reset["start_mp"] - 1.0:
                resolved = True
                break
            lib.d2_step_batch(batch, noop, 1)
            cast_ticks += 1

        env = env_ptr.contents
        h = env.heroes[0]
        enemy = env.heroes[5]
        post = {
            "move_speed": float(h.move_speed),
            "attack_range": float(h.attack_range),
            "hp": float(h.max_hp),
            "mana": float(h.max_mp),
            "armor": float(h.armor),
            "base_dmg_avg": float(h.base_dmg),
            "raze_cd": float(h.cd_q),
            "raze_mana": float(reset["start_mp"] - h.mp) if resolved else None,
            "raze_cast_point": float(cast_ticks) / 30.0 if resolved else None,
            "raze_stack_duration": float(enemy.raze_stack_timer) if resolved else None,
            "raze_damage_l1": float(reset["start_enemy_hp"] - enemy.hp) if resolved else None,
            "raze_range_l1": float(math.hypot(
                float(env.raze_fx_x[0]) - reset["hero_x"],
                float(env.raze_fx_y[0]) - reset["hero_y"],
            )) if resolved else None,
            "reset": reset,
        }
        return reset, post
    finally:
        lib.d2_destroy_batch(batch)


def probe_all_127(lib_path: Path, heroes: List[Dict]) -> Dict[str, Dict[str, float]]:
    """Probe all 127 heroes in 5v5 mode via d2_set_lineup + d2_reset_batch (batches of 10)."""
    D2Action, D2EnvState, D2MapData, LibErr = _load_abi()
    if not lib_path.is_file():
        raise LibErr(f"engine library not found: {lib_path}")
    lib = ctypes.CDLL(str(lib_path))
    lib.d2_create_batch.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.POINTER(D2MapData), ctypes.c_uint32]
    lib.d2_create_batch.restype = ctypes.c_void_p
    lib.d2_destroy_batch.argtypes = [ctypes.c_void_p]
    lib.d2_get_env_ptr.argtypes = [ctypes.c_void_p, ctypes.c_int]
    lib.d2_get_env_ptr.restype = ctypes.POINTER(D2EnvState)
    if not hasattr(lib, "d2_set_lineup"):
        raise LibErr("engine library lacks d2_set_lineup (Stage 3 ABI required)")
    lib.d2_set_lineup.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int32)]
    lib.d2_set_lineup.restype = None
    lib.d2_reset_batch.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint8)]
    lib.d2_reset_batch.restype = None

    batch = lib.d2_create_batch(1, D2_MODE_5V5, None, 1337)
    if not batch:
        raise LibErr("d2_create_batch returned NULL")
    out: Dict[str, Dict[str, float]] = {}
    try:
        env_ptr = lib.d2_get_env_ptr(batch, 0)
        if not env_ptr:
            raise LibErr("d2_get_env_ptr returned NULL")
        for start in range(0, len(heroes), 10):
            chunk = heroes[start:start + 10]
            ids = (ctypes.c_int32 * 10)()
            for k in range(10):
                ids[k] = chunk[k]["hero_id"] if k < len(chunk) else chunk[0]["hero_id"]
            lib.d2_set_lineup(batch, ids)
            lib.d2_reset_batch(batch, None)
            env = env_ptr.contents
            for k, hd in enumerate(chunk):
                h = env.heroes[k]
                out[hd["short_name"]] = {
                    "hero_id": hd["hero_id"],
                    "max_hp": float(h.max_hp),
                    "max_mp": float(h.max_mp),
                    "armor": float(h.armor),
                    "move_speed": float(h.move_speed),
                    "attack_range": float(h.attack_range),
                    "base_dmg": float(h.base_dmg),
                    "magic_resist": float(h.magic_resist),
                }
    finally:
        lib.d2_destroy_batch(batch)
    return out


# ---------------------------------------------------------------------------
# Report
# ---------------------------------------------------------------------------

def _fmt(v: Optional[float]) -> str:
    if v is None:
        return "n/a"
    if abs(v) < 0.0005:
        v = 0.0
    s = f"{v:.3f}".rstrip("0").rstrip(".")
    return s if s not in ("", "-0") else "0"


def build_table(oracle: Dict[str, float], reset: Dict[str, float], post: Dict[str, float]) -> Tuple[List[str], int]:
    rows = [
        "| Metric | Live 7.42 Oracle | dota2.c | Delta | Status |",
        "|---|---:|---:|---:|:---:|",
    ]
    fails = 0
    for key, label, tol in METRICS:
        o = oracle.get(key)
        e = post.get(key) if key in post else reset.get(key)
        if o is None or e is None:
            rows.append(f"| {label} | {_fmt(o)} | {_fmt(e)} | n/a | SKIP |")
            continue
        delta = e - o
        ok = abs(delta) <= tol + 1e-6
        if not ok:
            fails += 1
        status = "PASS" if ok else "FAIL"
        rows.append(
            f"| {label} | {_fmt(o)} | {_fmt(e)} | {delta:+.3f} | {status} |"
        )
    return rows, fails


def run_all_127(lib_path: Path, oracle_dir: Optional[Path], out_path: Path, strict: bool) -> int:
    heroes = load_heroes_header()
    oracle, oracle_src = load_oracle_all(heroes, oracle_dir)
    engine = probe_all_127(lib_path, heroes)

    per_metric_fail = {label: 0 for _, label, _, _ in ALL127_METRICS}
    hero_rows: List[Dict] = []
    mismatches: List[Tuple[str, str, float, float, float]] = []
    n_pass = 0
    for hd in heroes:
        short = hd["short_name"]
        o = oracle.get(short, {})
        e = engine.get(short, {})
        failed_fields: List[str] = []
        cells: Dict[str, Tuple[Optional[float], Optional[float], bool]] = {}
        for okey, label, field, tol in ALL127_METRICS:
            ov = o.get(okey)
            ev = e.get(field)
            if ov is None or ev is None:
                failed_fields.append(label)
                per_metric_fail[label] += 1
                mismatches.append((short, label, float("nan") if ov is None else ov,
                                   float("nan") if ev is None else ev, float("nan")))
                cells[okey] = (ov, ev, False)
                continue
            delta = ev - ov
            ok = abs(delta) <= tol + 1e-6
            if not ok:
                failed_fields.append(label)
                per_metric_fail[label] += 1
                mismatches.append((short, label, ov, ev, delta))
            cells[okey] = (ov, ev, ok)
        if not failed_fields:
            n_pass += 1
        hero_rows.append({
            "short": short,
            "id": hd["hero_id"],
            "cells": cells,
            "ok": not failed_fields,
            "failed": failed_fields,
        })

    n_total = len(heroes)
    n_fail = n_total - n_pass
    lines = [
        "# Patch 7.42 All-127 Hero Oracle Parity",
        "",
        f"- Oracle source: {oracle_src}",
        f"- Engine library: `{lib_path}`",
        f"- Heroes checked: {n_total} (Patch 7.42 `include/dota2_heroes_742.h`)",
        "- Engine probe: `D2_MODE_5V5`, `d2_set_lineup` + `d2_reset_batch` in batches of 10",
        "- Metrics: `max_hp`, `max_mp`, `armor`, `move_speed`, `attack_range`, `base_dmg`, `magic_resist`",
        f"- Result: **{n_pass}/{n_total} heroes PASS** ({n_fail} mismatched, {len(mismatches)} field mismatches)",
        "",
        "| Hero | ID | Max HP | Max MP | Armor | Move Speed | Attack Range | Base Damage | Magic Resist | Status |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|:---:|",
    ]
    for r in hero_rows:
        cells_out = []
        for okey, label, field, tol in ALL127_METRICS:
            ov, ev, ok = r["cells"][okey]
            if ev is None:
                cells_out.append("n/a")
            elif ok:
                cells_out.append(_fmt(ev))
            else:
                cells_out.append(f"**{_fmt(ev)}** (≠ {_fmt(ov)})")
        status = "PASS" if r["ok"] else "FAIL"
        lines.append(
            f"| {r['short']} | {r['id']} | " + " | ".join(cells_out) + f" | {status} |"
        )
    if mismatches:
        lines += [
            "",
            "## Mismatches",
            "",
            "| Hero | Field | 7.42 Oracle | dota2.c | Delta |",
            "|---|---|---:|---:|---:|",
        ]
        for short, label, ov, ev, delta in mismatches:
            dstr = f"{delta:+.3f}" if math.isfinite(delta) else "n/a"
            lines.append(f"| {short} | {label} | {_fmt(ov)} | {_fmt(ev)} | {dstr} |")
    else:
        lines += ["", f"All {n_total} heroes match the 7.42 oracle on all 7 lvl-1 metrics."]
    report = "\n".join(lines) + "\n"

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(report, encoding="utf-8")

    if n_fail == 0:
        sys.stdout.write(
            f"all-127 oracle parity: {n_pass}/{n_total} heroes PASS ({oracle_src})\n"
        )
    else:
        sys.stdout.write(
            f"all-127 oracle parity: {n_pass}/{n_total} heroes PASS "
            f"({n_fail} mismatched, {len(mismatches)} field mismatches)\n"
        )
        field_summary = ", ".join(
            f"{label}: {count}" for label, count in per_metric_fail.items() if count
        )
        if field_summary:
            sys.stdout.write(f"  mismatches by field: {field_summary}\n")
        for r in hero_rows:
            if not r["ok"]:
                sys.stdout.write(f"  FAIL {r['short']}: {', '.join(r['failed'])}\n")
    sys.stdout.write(f"report: {out_path}\n")
    if strict and n_fail > 0:
        return 1
    return 0


def main(argv: Optional[List[str]] = None) -> int:
    ap = argparse.ArgumentParser(description="Verify live D2EnvState SF stats against the 7.42 oracle.")
    ap.add_argument("--lib", default=str(DEFAULT_LIB), help="Path to libdota2_cpu.so")
    ap.add_argument("--oracle-dir", default=None, help="Directory with static_live.json / values_live.json")
    ap.add_argument("--strict", action="store_true", help="Exit non-zero on any metric mismatch")
    ap.add_argument("--out", default=None, help="Write Markdown report to this path")
    ap.add_argument("--all-127", action="store_true",
                    help="Verify all 127 Patch 7.42 heroes in 5v5 mode")
    ap.add_argument("--out-127", default=str(DEFAULT_OUT_127),
                    help="Markdown report path for --all-127")
    args = ap.parse_args(argv)

    oracle_dir = Path(args.oracle_dir) if args.oracle_dir else None
    lib_path = Path(args.lib)
    if args.all_127:
        return run_all_127(lib_path, oracle_dir, Path(args.out_127), args.strict)

    oracle, oracle_src = load_oracle(oracle_dir)
    reset, post = probe_engine(lib_path)

    rows, fails = build_table(oracle, reset, post)
    stable_keys = ("hp", "mana", "armor", "move_speed", "attack_range", "base_dmg_min")
    drift = [
        k for k in stable_keys
        if post.get(k) is not None and abs(float(post[k]) - float(reset[k])) > 1e-3
    ]
    if drift:
        fails += len(drift)
    n_pass = sum(1 for r in rows if r.endswith("PASS |"))
    n_skip = sum(1 for r in rows if r.endswith("SKIP |"))
    drift_note = "stable across synthetic ticks" if not drift else f"DRIFTED after ticks: {', '.join(drift)}"
    header = [
        "# Shadow Fiend 7.42 Oracle Parity",
        "",
        f"- Oracle source: {oracle_src}",
        f"- Engine library: `{lib_path}`",
        "- Hero: Shadow Fiend (`npc_dota_hero_nevermore`), level 1, 1v1_SF mode",
        f"- Static lvl-1 stats: {drift_note}",
        f"- Result: **{n_pass} passed, {fails} mismatched, {n_skip} skipped**",
        "",
    ]
    report = "\n".join(header + rows) + "\n"

    sys.stdout.write(report)
    if args.out:
        out_path = Path(args.out)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(report, encoding="utf-8")

    if args.strict and fails > 0:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
