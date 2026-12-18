#!/usr/bin/env python3
"""30 Hz tick-by-tick .d2rep replay parity verification harness for dota2.c.

Validates ``build/libdota2_cpu.so`` against real Dota 2 Patch 7.42 ``.d2rep``
traces at native server tickrate (30 Hz, ``action_repeat = 1``) down to
sub-pixel precision on the 1024x1024 overview map (1 px = 18.5 world units).

Modes
-----
``--mode teacher-forced``
    1-tick residual physics audit.  Every trace tick ``t`` is loaded into the
    engine (heroes, towers, creeps, Roshan, cooldowns), tick-``t`` player
    orders are injected, the engine is stepped exactly one tick
    (``d2_step_batch(..., 1)``) and compared against ground truth at ``t+1``.
    Reports median / mean / p95 / p99 / max for ``Δpos_u``, ``Δpos_px``,
    ``Δyaw_deg``, ``Δhp``, ``Δmp``, ``Δgold``, ``Δxp`` overall and split into
    moving / stationary / order-change buckets plus per-hero tables.

``--mode open-loop``
    Multi-second continuous rollouts.  Each window is initialised ONCE from
    the trace snapshot at its start tick (plus the last active pre-window
    order) and then driven strictly by real tick-``t`` .dem orders at 30 Hz
    with no further state resync.  Default: 10 x 90-tick (3 s) and
    10 x 300-tick (10 s) laning windows, with per-window + aggregate parity
    metrics and ranked divergence causes with exact tick & hero names.

``--export-ghost-json PATH``
    Exports a compact, ready-to-stream 900-tick (30 s) ghost-overlay window
    with real .dem hero/creep states, simulated dota2.c hero states,
    per-tick hero orders and Δpx/ΔHP/ΔMP deltas.

The script writes a Markdown report (``--out docs/REPLAY_PARITY_REPORT.md``),
optional machine-readable metrics JSON (``--json PATH``) and returns exit
code 1 under ``--strict`` if parity gates fail.

Binary format (``.d2rep`` v1, tools/replay_extract):
    Header: <4sII> = magic b"D2RP", version=1, header_json_len
    Body:   UTF-8 JSON header + aligned TickRecord[] + CreepRecord[] +
            OrderRecord[] + CombatLogRecord[]
    Record sizes: TickRecord=1448, HeroTick=112, BuildingState=12,
                  RoshanState=20, CreepRecord=24, OrderRecord=36,
                  CombatLogRecord=24 bytes.

Coordinate notes:
    * Dota world x/y are already centered in [-8192, +8192].
    * replay_extract stores hero z as cellZ*128 + vecZ (not shifted by
      MAP_CENTER), so trace z is ~16384 + terrain elevation (0..384).  The
      loader subtracts ``Z_OFFSET = 16384`` when loading into D2Hero.z so it
      matches engine map_z / terrain elevation (used by high-ground miss
      checks).
    * Overview map projection: px = (wx + 9472) / 18.5, py = (9472 - wy) / 18.5.
"""

from __future__ import annotations

import argparse
import ctypes
import heapq
import json
import math
import mmap
import struct
import sys
import time
from collections import Counter, defaultdict
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Sequence, Tuple

import numpy as np

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
DEFAULT_TRACE = REPO_ROOT / "build" / "replays" / "9145684445_laning_30hz.d2rep"
DEFAULT_LIB = REPO_ROOT / "build" / "libdota2_cpu.so"
DEFAULT_MAP = REPO_ROOT / "build" / "dota_742.d2map"
DEFAULT_OUT = REPO_ROOT / "docs" / "REPLAY_PARITY_REPORT.md"
DEFAULT_GHOST = REPO_ROOT / "build" / "replays" / "ghost_overlay_sample.json"
DEFAULT_MAP_META = REPO_ROOT / "build" / "assets" / "map_meta.json"

D2_TICK_HZ = 30.0
D2_DT = 1.0 / 30.0
D2_MAP_HALF = 8192.0
D2_NAV_SIZE = 256
D2_NAV_CELL = 64.0
D2_OBS_DIM = 160
D2_MAX_HEROES = 10
D2_MAX_CREEPS = 64
D2_MAX_TOWERS = 24
D2_MAX_PROJ = 64
D2_MAX_RUNES = 4
D2_MAX_TREES = 2048
D2_MAX_WARDS = 16
D2_MAX_CAMPS = 18
D2_MODE_5V5 = 1

Z_OFFSET = 16384.0
MAP_SCALE = 18.5  # world units per overview pixel (map_meta.json fallback)
DEFAULT_MAP_META_DICT = {
    "width": 1024,
    "height": 1024,
    "pos_x": -9472.0,
    "pos_y": 9472.0,
    "scale": MAP_SCALE,
}
TELEPORT_STEP_LIMIT_U = 50.0  # trace step above this = blink/respawn/interp smear
DEAD_OR_TELEPORT_EXCLUDE = TELEPORT_STEP_LIMIT_U

# dota2.c D2CmdType (include/dota2.h)
D2_CMD_NOOP = 0
D2_CMD_MOVE = 1
D2_CMD_STOP = 2
D2_CMD_ATTACK_HERO = 3
D2_CMD_ATTACK_CREEP = 4
D2_CMD_ATTACK_TOWER = 5
D2_CMD_CAST_Q = 6
D2_CMD_CAST_W = 7
D2_CMD_CAST_E = 8
D2_CMD_CAST_R = 9
D2_CMD_USE_ITEM = 10
D2_CMD_BUY_ITEM = 11
D2_CMD_BUYBACK = 12
D2_CMD_PLACE_WARD = 13
D2_CMD_ATTACK_ROSHAN = 14

# Dota DOTA_UNIT_ORDER_* values observed in 7.42 .d2rep traces
DOTA_UNIT_ORDER_NONE = 0
DOTA_UNIT_ORDER_MOVE_TO_POSITION = 1
DOTA_UNIT_ORDER_MOVE_TO_TARGET = 2
DOTA_UNIT_ORDER_ATTACK_MOVE = 3
DOTA_UNIT_ORDER_ATTACK_TARGET = 4
DOTA_UNIT_ORDER_CAST_POSITION = 5
DOTA_UNIT_ORDER_CAST_TARGET = 6
DOTA_UNIT_ORDER_CAST_TARGET_TREE = 7
DOTA_UNIT_ORDER_CAST_NO_TARGET = 8
DOTA_UNIT_ORDER_CAST_TOGGLE = 9
DOTA_UNIT_ORDER_HOLD_POSITION = 10
DOTA_UNIT_ORDER_TRAIN_ABILITY = 11
DOTA_UNIT_ORDER_DROP_ITEM = 12
DOTA_UNIT_ORDER_GIVE_ITEM = 13
DOTA_UNIT_ORDER_PICKUP_ITEM = 14
DOTA_UNIT_ORDER_PICKUP_RUNE = 15
DOTA_UNIT_ORDER_PURCHASE_ITEM = 16
DOTA_UNIT_ORDER_SELL_ITEM = 17
DOTA_UNIT_ORDER_DISASSEMBLE_ITEM = 18
DOTA_UNIT_ORDER_MOVE_ITEM = 19
DOTA_UNIT_ORDER_CAST_TOGGLE_AUTO = 20
DOTA_UNIT_ORDER_STOP = 21
DOTA_UNIT_ORDER_TAUNT = 22
DOTA_UNIT_ORDER_BUYBACK = 24

ORDER_TYPE_NAMES: Dict[int, str] = {
    0: "NONE",
    1: "MOVE_TO_POSITION",
    2: "MOVE_TO_TARGET",
    3: "ATTACK_MOVE",
    4: "ATTACK_TARGET",
    5: "CAST_POSITION",
    6: "CAST_TARGET",
    7: "CAST_TARGET_TREE",
    8: "CAST_NO_TARGET",
    9: "CAST_TOGGLE",
    10: "HOLD_POSITION",
    11: "TRAIN_ABILITY",
    12: "DROP_ITEM",
    13: "GIVE_ITEM",
    14: "PICKUP_ITEM",
    15: "PICKUP_RUNE",
    16: "PURCHASE_ITEM",
    19: "MOVE_ITEM",
    20: "CAST_TOGGLE_AUTO",
    21: "STOP",
    24: "BUYBACK",
    30: "SET_ITEM_COMBINE_LOCK",
    33: "ATTACK_TARGET_ITEM_OR_UNUSED",
    40: "CUSTOM_40",
    43: "CUSTOM_43",
}

CMD_NAMES: Dict[int, str] = {
    D2_CMD_NOOP: "NOOP",
    D2_CMD_MOVE: "MOVE",
    D2_CMD_STOP: "STOP",
    D2_CMD_ATTACK_HERO: "ATTACK_HERO",
    D2_CMD_ATTACK_CREEP: "ATTACK_CREEP",
    D2_CMD_ATTACK_TOWER: "ATTACK_TOWER",
    D2_CMD_CAST_Q: "CAST_Q",
    D2_CMD_CAST_W: "CAST_W",
    D2_CMD_CAST_E: "CAST_E",
    D2_CMD_CAST_R: "CAST_R",
    D2_CMD_USE_ITEM: "USE_ITEM",
    D2_CMD_BUY_ITEM: "BUY_ITEM",
    D2_CMD_BUYBACK: "BUYBACK",
    D2_CMD_PLACE_WARD: "PLACE_WARD",
    D2_CMD_ATTACK_ROSHAN: "ATTACK_ROSHAN",
}

# .d2rep CombatLogRecord.cl_type mapping (tools/replay_extract/README.md)
CL_TYPE_NAMES: Dict[int, str] = {
    0: "OTHER",
    1: "DAMAGE",
    2: "HEAL",
    3: "MODIFIER_ADD",
    4: "MODIFIER_REMOVE",
    5: "DEATH",
    6: "ABILITY",
    7: "ITEM",
    8: "GOLD",
    9: "XP",
}


# ---------------------------------------------------------------------------
# .d2rep v1 structured dtypes (mirror tools/replay_extract/src/main.rs)
# ---------------------------------------------------------------------------

TICK_DTYPE = np.dtype([
    ("tick", "<u4"),
    ("game_time_sec", "<f4"),
    ("game_state", "u1"),
    ("_pad0", "V3"),
    ("creep_offset", "<u4"),
    ("creep_count", "<u2"),
    ("_pad1", "V2"),
    ("roshan", "V20"),
    ("heroes", "V112", (D2_MAX_HEROES,)),
    ("buildings", "V12", (D2_MAX_TOWERS,)),
])

HERO_DTYPE = np.dtype([
    ("x", "<f4"), ("y", "<f4"), ("z", "<f4"), ("yaw_rad", "<f4"),
    ("hp", "<f4"), ("max_hp", "<f4"), ("mp", "<f4"), ("max_mp", "<f4"),
    ("armor", "<f4"), ("move_speed", "<f4"),
    ("level", "<u4"), ("xp", "<u4"),
    ("gold", "<i4"), ("net_worth", "<i4"),
    ("cs", "<u4"), ("denies", "<u4"), ("kills", "<u4"), ("deaths", "<u4"),
    ("alive", "u1"), ("_pad0", "V3"), ("respawn_sec", "<i4"),
    ("unit_state64", "<u8"), ("cd", "<f4", (4,)),
    ("ability_lvl", "u1", (4,)), ("_pad1", "V4"),
])

BUILDING_DTYPE = np.dtype([
    ("hp", "<f4"), ("max_hp", "<f4"), ("alive", "u1"), ("_pad", "V3"),
])

ROSHAN_DTYPE = np.dtype([
    ("alive", "u1"), ("_pad", "V3"),
    ("x", "<f4"), ("y", "<f4"), ("hp", "<f4"), ("max_hp", "<f4"),
])

CREEP_DTYPE = np.dtype([
    ("ent_index", "<u4"), ("team", "u1"), ("is_neutral", "u1"),
    ("is_ranged", "u1"), ("_pad", "u1"),
    ("x", "<f4"), ("y", "<f4"), ("hp", "<f4"), ("max_hp", "<f4"),
])

ORDER_DTYPE = np.dtype([
    ("tick", "<u4"), ("order_type", "<i4"),
    ("target_x", "<f4"), ("target_y", "<f4"), ("target_z", "<f4"),
    ("target_ent", "<i4"), ("ability_ent", "<i4"), ("ability_name_id", "<u2"),
    ("slot", "i1"), ("target_slot", "i1"), ("ability_slot", "i1"),
    ("queue", "u1"), ("_pad", "V2"),
])

COMBAT_DTYPE = np.dtype([
    ("tick", "<u4"), ("value", "<i4"), ("health_after", "<i4"),
    ("attacker_name_id", "<u2"), ("target_name_id", "<u2"),
    ("inflictor_name_id", "<u2"), ("cl_type", "u1"),
    ("attacker_slot", "i1"), ("target_slot", "i1"),
    ("damage_type", "u1"), ("_pad", "u2"),
])

assert TICK_DTYPE.itemsize == 1448
assert HERO_DTYPE.itemsize == 112
assert BUILDING_DTYPE.itemsize == 12
assert ROSHAN_DTYPE.itemsize == 20
assert CREEP_DTYPE.itemsize == 24
assert ORDER_DTYPE.itemsize == 36
assert COMBAT_DTYPE.itemsize == 24


def _read_json_if_exists(path: Path) -> Optional[dict]:
    try:
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)
    except (OSError, json.JSONDecodeError):
        return None


class TickRecordView:
    """Zero-copy view of a single .d2rep timeline tick."""

    __slots__ = (
        "index", "tick", "game_time_sec", "game_state", "heroes",
        "towers", "creeps", "roshan", "orders",
    )

    def __init__(self, index: int, tick: int, game_time_sec: float,
                 game_state: int, heroes: np.void, towers: np.void,
                 creeps: np.ndarray, roshan: np.void, orders: np.ndarray):
        self.index = index
        self.tick = tick
        self.game_time_sec = game_time_sec
        self.game_state = game_state
        self.heroes = heroes
        self.towers = towers
        self.creeps = creeps
        self.roshan = roshan
        self.orders = orders


class D2RepTrace:
    """mmap + numpy loader for .d2rep v1 binary replay traces (< 0.2 s)."""

    def __init__(self, path: Path):
        t0 = time.perf_counter()
        self.path = Path(path)
        self._file = open(self.path, "rb")
        self._mm = mmap.mmap(self._file.fileno(), 0, access=mmap.ACCESS_READ)
        mm = self._mm
        file_size = len(mm)
        if file_size < 12:
            raise ValueError(f"truncated .d2rep header: {self.path}")
        magic, version, header_json_len = struct.unpack_from("<4sII", mm, 0)
        if magic != b"D2RP":
            raise ValueError(f"bad .d2rep magic {magic!r} in {self.path}")
        if version != 1:
            raise ValueError(f"unsupported .d2rep version {version}")
        if 12 + header_json_len > file_size:
            raise ValueError("header_json_len exceeds file size")
        self.header = json.loads(
            mm[12:12 + header_json_len].decode("utf-8").strip()
        )
        hdr = self.header
        self.match_id = int(hdr.get("match_id", 0))
        self.tick_rate = float(hdr.get("tick_rate", D2_TICK_HZ))
        self.num_ticks = int(hdr["num_ticks"])
        self.num_creeps = int(hdr["num_creeps"])
        self.num_orders = int(hdr["num_orders"])
        self.num_combat_events = int(hdr.get("num_combat_events", 0))
        self.strings: List[str] = list(hdr.get("strings", []))

        sizes = hdr.get("struct_sizes", {})
        expected_sizes = {
            "tick_record": 1448, "hero_tick": 112, "building_state": 12,
            "roshan_state": 20, "creep_record": 24, "order_record": 36,
            "combat_log_record": 24,
        }
        for key, want in expected_sizes.items():
            got = int(sizes.get(key, want))
            if got != want:
                raise ValueError(f"struct_sizes.{key}={got}, expected {want}")

        ticks_off = int(hdr["ticks_offset"])
        creeps_off = int(hdr["creeps_offset"])
        orders_off = int(hdr["orders_offset"])
        combat_off = int(hdr["combat_log_offset"])
        ticks_bytes = self.num_ticks * 1448
        creeps_bytes = self.num_creeps * 24
        orders_bytes = self.num_orders * 36
        combat_bytes = self.num_combat_events * 24
        if ticks_off < 12 + header_json_len or ticks_off + ticks_bytes > file_size:
            raise ValueError("ticks section out of bounds")
        if creeps_off + creeps_bytes > file_size:
            raise ValueError("creeps section out of bounds")
        if orders_off + orders_bytes > file_size:
            raise ValueError("orders section out of bounds")
        if combat_off + combat_bytes > file_size:
            raise ValueError("combat_log section out of bounds")

        self.ticks = np.frombuffer(
            mm, dtype=TICK_DTYPE, count=self.num_ticks, offset=ticks_off
        )
        self.heroes = np.frombuffer(
            self.ticks["heroes"].tobytes(),
            dtype=HERO_DTYPE,
            count=self.num_ticks * D2_MAX_HEROES,
        ).reshape(self.num_ticks, D2_MAX_HEROES)
        self.towers = np.frombuffer(
            self.ticks["buildings"].tobytes(),
            dtype=BUILDING_DTYPE,
            count=self.num_ticks * D2_MAX_TOWERS,
        ).reshape(self.num_ticks, D2_MAX_TOWERS)
        self.roshan = np.frombuffer(
            self.ticks["roshan"].tobytes(),
            dtype=ROSHAN_DTYPE,
            count=self.num_ticks,
        )
        self.creeps = np.frombuffer(
            mm, dtype=CREEP_DTYPE, count=self.num_creeps, offset=creeps_off
        )
        self.orders = np.frombuffer(
            mm, dtype=ORDER_DTYPE, count=self.num_orders, offset=orders_off
        )
        self.combat_log = np.frombuffer(
            mm, dtype=COMBAT_DTYPE, count=self.num_combat_events, offset=combat_off
        )

        self.heroes_meta: List[Dict[str, Any]] = list(hdr.get("heroes", []))
        self.hero_ids: List[int] = [int(h["hero_id"]) for h in self.heroes_meta]
        self.hero_names: List[str] = [
            str(h.get("npc_name", f"hero_{h['hero_id']}")).replace(
                "npc_dota_hero_", ""
            )
            for h in self.heroes_meta
        ]
        self.hero_ent_to_slot: Dict[int, int] = {
            int(h["ent_index"]): int(h["slot"])
            for h in self.heroes_meta
            if int(h.get("ent_index", -1)) >= 0
        }
        self.hero_teams: List[int] = [
            0 if int(h.get("team", 2)) == 2 else 1 for h in self.heroes_meta
        ]

        # Orders are emitted in non-decreasing tick order; keep a searchsorted
        # index so per-tick slicing is O(log N).
        self._order_ticks = self.orders["tick"]
        if self.num_orders > 1 and not bool(
            np.all(self._order_ticks[1:] >= self._order_ticks[:-1])
        ):
            order = np.argsort(self._order_ticks, kind="stable")
            self.orders = self.orders[order]
            self._order_ticks = self.orders["tick"]

        # Trace tick where game time crosses 0 s (horn) and pre-game index.
        gt = self.ticks["game_time_sec"]
        self.game_time_zero_idx = int(np.argmax(gt >= 0.0)) if bool(np.any(gt >= 0.0)) else 0

        # Per-slot respawn timers from ground truth (seconds until next alive).
        self.respawn_timers = np.zeros((self.num_ticks, D2_MAX_HEROES), dtype=np.float32)
        alive = self.heroes["alive"].astype(bool)
        for slot in range(D2_MAX_HEROES):
            next_alive = self.num_ticks
            col = alive[:, slot]
            rt = self.respawn_timers[:, slot]
            for i in range(self.num_ticks - 1, -1, -1):
                if col[i]:
                    next_alive = i
                elif next_alive < self.num_ticks:
                    rt[i] = (next_alive - i) / D2_TICK_HZ
                else:
                    rt[i] = 999.0

        self.raw_order_type_counts = Counter(
            int(x) for x in self.orders["order_type"].tolist()
        )
        self.load_time_ms = (time.perf_counter() - t0) * 1000.0

    # -- accessors ---------------------------------------------------------
    def close(self) -> None:
        try:
            self._mm.close()
        except BufferError:
            # numpy views into the mmap keep exported pointers alive; the OS
            # releases the mapping when the process exits.
            pass
        finally:
            self._file.close()

    def tick_at(self, idx: int) -> TickRecordView:
        if idx < 0 or idx >= self.num_ticks:
            raise IndexError(idx)
        row = self.ticks[idx]
        tk = int(row["tick"])
        lo = int(np.searchsorted(self._order_ticks, tk, side="left"))
        hi = int(np.searchsorted(self._order_ticks, tk, side="right"))
        c_off = int(row["creep_offset"])
        c_cnt = int(row["creep_count"])
        creeps = self.creeps[c_off:c_off + c_cnt]
        return TickRecordView(
            index=idx,
            tick=tk,
            game_time_sec=float(row["game_time_sec"]),
            game_state=int(row["game_state"]),
            heroes=self.heroes[idx],
            towers=self.towers[idx],
            creeps=creeps,
            roshan=self.roshan[idx],
            orders=self.orders[lo:hi],
        )

    def orders_at_tick(self, tick: int) -> np.ndarray:
        lo = int(np.searchsorted(self._order_ticks, tick, side="left"))
        hi = int(np.searchsorted(self._order_ticks, tick, side="right"))
        return self.orders[lo:hi]

    def orders_before_idx(self, idx: int) -> Dict[int, Tuple[int, int, float, float, int, int, int]]:
        """Latest active order per slot issued strictly before trace index idx.

        Returns slot -> (order_type, target_slot, tx, ty, target_ent, ability_slot, queue).
        Used to seed continuing move/attack state for open-loop window starts.
        """
        cutoff = int(self.ticks["tick"][idx])
        hi = int(np.searchsorted(self._order_ticks, cutoff, side="left"))
        latest: Dict[int, Tuple[int, int, float, float, int, int, int]] = {}
        for k in range(hi):
            o = self.orders[k]
            s = int(o["slot"])
            if s < 0 or s >= D2_MAX_HEROES:
                continue
            ot = int(o["order_type"])
            if ot not in (
                DOTA_UNIT_ORDER_MOVE_TO_POSITION,
                DOTA_UNIT_ORDER_MOVE_TO_TARGET,
                DOTA_UNIT_ORDER_ATTACK_MOVE,
                DOTA_UNIT_ORDER_ATTACK_TARGET,
                DOTA_UNIT_ORDER_HOLD_POSITION,
                DOTA_UNIT_ORDER_STOP,
            ):
                continue
            if int(o["queue"]):
                continue
            latest[s] = (
                ot,
                int(o["target_slot"]),
                float(o["target_x"]),
                float(o["target_y"]),
                int(o["target_ent"]),
                int(o["ability_slot"]),
                int(o["queue"]),
            )
        return latest

    def find_creep_record(self, tick_view: TickRecordView, ent_index: int) -> Optional[np.void]:
        if len(tick_view.creeps) == 0:
            return None
        idx = np.searchsorted(tick_view.creeps["ent_index"], ent_index)
        if 0 <= idx < len(tick_view.creeps) and int(tick_view.creeps["ent_index"][idx]) == ent_index:
            return tick_view.creeps[idx]
        match = np.where(tick_view.creeps["ent_index"] == ent_index)[0]
        if len(match):
            return tick_view.creeps[int(match[0])]
        return None


# ---------------------------------------------------------------------------
# ctypes ABI bridge (mirrors include/dota2.h; verified sizes)
# ---------------------------------------------------------------------------

class D2Action(ctypes.Structure):
    _fields_ = [
        ("cmd", ctypes.c_int32),
        ("tx", ctypes.c_float),
        ("ty", ctypes.c_float),
        ("target_idx", ctypes.c_int32),
    ]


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


class D2Hero(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("z", ctypes.c_float),
        ("yaw", ctypes.c_float),
        ("hp", ctypes.c_float), ("max_hp", ctypes.c_float),
        ("mp", ctypes.c_float), ("max_mp", ctypes.c_float),
        ("move_speed", ctypes.c_float), ("base_dmg", ctypes.c_float),
        ("armor", ctypes.c_float), ("attack_range", ctypes.c_float),
        ("attack_cd", ctypes.c_float), ("attack_windup", ctypes.c_float),
        ("attack_target_kind", ctypes.c_int32),
        ("attack_target_idx", ctypes.c_int32),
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
        ("_stage4_pad", ctypes.c_uint8 * (356 - 228)),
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
        ("heroes", D2Hero * D2_MAX_HEROES), ("creeps", D2Creep * D2_MAX_CREEPS),
        ("towers", D2Tower * D2_MAX_TOWERS), ("projs", D2Projectile * D2_MAX_PROJ),
        ("runes", D2Rune * D2_MAX_RUNES),
        ("step_reward", ctypes.c_float * 2),
        ("raze_fx_x", ctypes.c_float * 2), ("raze_fx_y", ctypes.c_float * 2),
        ("raze_fx_timer", ctypes.c_float * 2),
        ("roshan", D2Roshan),
        ("wards", D2Ward * D2_MAX_WARDS),
        ("camp_respawn", ctypes.c_float * D2_MAX_CAMPS),
        ("lineup", ctypes.c_int32 * D2_MAX_HEROES),
        ("_stage4_pad", ctypes.c_uint8 * (40128 - 10872)),
    ]


assert ctypes.sizeof(D2Action) == 16
assert ctypes.sizeof(D2Hero) == 356
assert ctypes.sizeof(D2Creep) == 52
assert ctypes.sizeof(D2Tower) == 48
assert ctypes.sizeof(D2Projectile) == 36
assert ctypes.sizeof(D2Rune) == 12
assert ctypes.sizeof(D2Roshan) == 48
assert ctypes.sizeof(D2Ward) == 16
assert ctypes.sizeof(D2EnvState) == 40128
assert ctypes.sizeof(D2MapData) == 213056

NO_WAVE_SENTINEL = 1_000_000_000
NO_CAMP_SENTINEL = 1.0e9


def _write_creep_from_trace(c: D2Creep, cr: np.void, z: float,
                            reset_ai: bool) -> None:
    c.x = float(cr["x"])
    c.y = float(cr["y"])
    c.z = z
    c.hp = float(cr["hp"])
    c.max_hp = float(cr["max_hp"])
    c.alive = 1
    team = 0 if int(cr["team"]) == 2 else 1
    c.team = team
    c.is_ranged = int(cr["is_ranged"])
    c.is_neutral = int(cr["is_neutral"])
    c.vis_mask = 0
    if reset_ai or int(c.camp_id) != 255 or int(c.max_hp) <= 0:
        c.camp_id = 255
        c.aggro_hero = -1
        c.aggro_timer = 0.0
        c.attack_cd = 0.0
        c.lane = 1
        c.wp_idx = 1 if team == 0 else 7
        c.is_ranged = int(cr["is_ranged"])
        if c.is_ranged:
            c.attack_range = 500.0
            c.dmg = 24.0
            c.armor = 0.0
        else:
            c.attack_range = 110.0
            c.dmg = 20.0
            c.armor = 2.0


class ParityEngine:
    """ctypes bridge to build/libdota2_cpu.so (1-env D2_MODE_5V5 batch)."""

    def __init__(self, trace: D2RepTrace, lib_path: Path, map_path: Path):
        self.lib = ctypes.CDLL(str(lib_path))
        self.lib.d2_load_map.argtypes = [
            ctypes.c_char_p, ctypes.POINTER(D2MapData)
        ]
        self.lib.d2_load_map.restype = ctypes.c_int
        self.lib.d2_create_batch.argtypes = [
            ctypes.c_int, ctypes.c_int, ctypes.POINTER(D2MapData), ctypes.c_uint32
        ]
        self.lib.d2_create_batch.restype = ctypes.c_void_p
        self.lib.d2_destroy_batch.argtypes = [ctypes.c_void_p]
        self.lib.d2_destroy_batch.restype = None
        self.lib.d2_reset_batch.argtypes = [
            ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint8)
        ]
        self.lib.d2_reset_batch.restype = None
        self.lib.d2_step_batch.argtypes = [
            ctypes.c_void_p, ctypes.POINTER(D2Action), ctypes.c_int
        ]
        self.lib.d2_step_batch.restype = None
        self.lib.d2_get_env_ptr.argtypes = [ctypes.c_void_p, ctypes.c_int]
        self.lib.d2_get_env_ptr.restype = ctypes.POINTER(D2EnvState)
        self.lib.d2_set_lineup.argtypes = [
            ctypes.c_void_p, ctypes.POINTER(ctypes.c_int32)
        ]
        self.lib.d2_set_lineup.restype = None

        if self.lib.d2_load_map is None:
            raise RuntimeError("d2_load_map missing from engine library")
        self.map = D2MapData()
        rc = self.lib.d2_load_map(
            str(map_path).encode("utf-8"), ctypes.byref(self.map)
        )
        if rc != 0 or self.map.magic != 0x314D3244:
            raise RuntimeError(f"d2_load_map failed (rc={rc}, magic={self.map.magic:#x})")
        self.batch = self.lib.d2_create_batch(
            1, D2_MODE_5V5, ctypes.byref(self.map), 1337
        )
        if not self.batch:
            raise RuntimeError("d2_create_batch returned NULL")
        ids = (ctypes.c_int32 * D2_MAX_HEROES)(*trace.hero_ids)
        self.lib.d2_set_lineup(self.batch, ids)
        self.lib.d2_reset_batch(self.batch, None)
        self.env_ptr = self.lib.d2_get_env_ptr(self.batch, 0)
        if not self.env_ptr:
            raise RuntimeError("d2_get_env_ptr returned NULL")
        self.actions = (D2Action * D2_MAX_HEROES)()
        self._set_lineup_ids = list(trace.hero_ids)
        # Cache engine-derived hero base fields at level 1 (for diagnostics).
        env = self.env_ptr.contents
        self.hero_turn_rate = [float(env.heroes[s].turn_rate) for s in range(D2_MAX_HEROES)]
        self.hero_attack_point = [float(env.heroes[s].attack_point) for s in range(D2_MAX_HEROES)]
        self.hero_attack_range = [float(env.heroes[s].attack_range) for s in range(D2_MAX_HEROES)]

    def map_z(self, x: float, y: float) -> float:
        cx = int(math.floor((x + D2_MAP_HALF) / D2_NAV_CELL))
        cy = int(math.floor((y + D2_MAP_HALF) / D2_NAV_CELL))
        if cx < 0:
            cx = 0
        elif cx >= D2_NAV_SIZE:
            cx = D2_NAV_SIZE - 1
        if cy < 0:
            cy = 0
        elif cy >= D2_NAV_SIZE:
            cy = D2_NAV_SIZE - 1
        return float(self.map.elev_grid[cy * D2_NAV_SIZE + cx])

    def reset_batch(self) -> None:
        self.lib.d2_reset_batch(self.batch, None)

    def step(self, actions: Dict[int, Tuple[int, float, float, int]]) -> None:
        acts = self.actions
        for s in range(D2_MAX_HEROES):
            a = actions.get(s)
            if a is None:
                acts[s].cmd = D2_CMD_NOOP
                acts[s].tx = 0.0
                acts[s].ty = 0.0
                acts[s].target_idx = 0
            else:
                acts[s].cmd = int(a[0])
                acts[s].tx = float(a[1])
                acts[s].ty = float(a[2])
                acts[s].target_idx = int(a[3])
        self.lib.d2_step_batch(self.batch, acts, 1)

    def destroy(self) -> None:
        if getattr(self, "batch", None):
            self.lib.d2_destroy_batch(self.batch)
            self.batch = None


def load_snapshot(
    env_ptr: Any,
    tick_rec: TickRecordView,
    *,
    map_z: Optional[Any] = None,
    respawn_timers: Optional[Sequence[float]] = None,
    reset_actions: bool = True,
    sync_creeps: bool = True,
    next_wave_tick: int = NO_WAVE_SENTINEL,
    creep_priority_ents: Optional[Iterable[int]] = None,
) -> D2EnvState:
    """Copy exact ground-truth state at tick ``tick_rec`` into D2EnvState.

    Copies hero kinematics/resources/inventory counters/cooldowns (18 fields),
    tower HP/max_hp/alive, Roshan state and active creeps (up to 64; trace
    caps at 96).  ``reset_actions=True`` clears latent move/attack/cast state
    for fresh window starts; teacher-forced callers pass ``reset_actions=False``
    so the engine's continuing-order state machine persists across ticks.

    Hero z in .d2rep is offset by +16384 (extractor keeps raw cellZ*128+vecZ);
    it is normalised by ``Z_OFFSET`` to terrain elevation matching map_z.
    """
    env = env_ptr.contents if hasattr(env_ptr, "contents") else env_ptr
    env.tick = int(tick_rec.tick)
    env.game_time = float(tick_rec.game_time_sec)
    env.winner = -1
    env.mode = D2_MODE_5V5
    env.num_heroes = D2_MAX_HEROES
    env.num_towers = D2_MAX_TOWERS
    env.next_wave_tick = int(next_wave_tick)
    if reset_actions:
        for ci in range(D2_MAX_CAMPS):
            env.camp_respawn[ci] = NO_CAMP_SENTINEL

    rt = respawn_timers
    for s in range(D2_MAX_HEROES):
        h = env.heroes[s]
        t = tick_rec.heroes[s]
        h.x = float(t["x"])
        h.y = float(t["y"])
        h.z = float(t["z"]) - Z_OFFSET
        h.yaw = float(t["yaw_rad"])
        h.hp = float(t["hp"])
        h.max_hp = float(t["max_hp"])
        h.mp = float(t["mp"])
        h.max_mp = float(t["max_mp"])
        h.armor = float(t["armor"])
        h.move_speed = float(t["move_speed"])
        h.level = int(t["level"])
        h.xp = float(t["xp"])
        h.gold = float(t["gold"])
        h.cs = int(t["cs"])
        h.denies = int(t["denies"])
        h.kills = int(t["kills"])
        h.deaths = int(t["deaths"])
        h.alive = int(t["alive"])
        if rt is not None:
            h.respawn_timer = float(rt[s])
        else:
            rs = int(t["respawn_sec"])
            h.respawn_timer = float(rs) if rs > 0 else (0.0 if h.alive else 1.0)
        h.cd_q = float(t["cd"][0])
        h.cd_w = float(t["cd"][1])
        h.cd_e = float(t["cd"][2])
        h.cd_r = float(t["cd"][3])
        h.team = 0 if s < 5 else 1
        if reset_actions:
            h.moving = 0
            h.move_tx = 0.0
            h.move_ty = 0.0
            h.attack_target_kind = 0
            h.attack_target_idx = -1
            h.attack_windup = 0.0
            h.attack_cd = 0.0
            h.cast_windup = 0.0
            h.cast_ability = 0
            h.stun_timer = 0.0
            h.slow_timer = 0.0
            h.slow_pct = 0.0
            h.silence_timer = 0.0
            h.bkb_timer = 0.0
            h.raze_stacks = 0
            h.raze_stack_timer = 0.0

    for i in range(D2_MAX_TOWERS):
        b = tick_rec.towers[i]
        tw = env.towers[i]
        tw.hp = float(b["hp"])
        tw.max_hp = float(b["max_hp"])
        tw.alive = int(b["alive"])
        if reset_actions:
            tw.attack_cd = 0.0
            tw.target_kind = 0
            tw.target_idx = -1

    if sync_creeps:
        creeps = tick_rec.creeps
        selected: List[int] = list(range(min(D2_MAX_CREEPS, len(creeps))))
        if creep_priority_ents:
            prio = set(int(e) for e in creep_priority_ents)
            first = [j for j in selected if int(creeps[j]["ent_index"]) in prio]
            rest = [j for j in selected if int(creeps[j]["ent_index"]) not in prio]
            if len(first) + len(rest) > D2_MAX_CREEPS:
                rest = rest[:D2_MAX_CREEPS - len(first)]
            selected = first + rest
        selected_set = set(selected)
        for ci in range(D2_MAX_CREEPS):
            c = env.creeps[ci]
            if ci < len(selected):
                j = selected[ci]
                cr = creeps[j]
                if map_z is not None:
                    z = map_z(float(cr["x"]), float(cr["y"]))
                else:
                    z = 0.0
                _write_creep_from_trace(c, cr, z, reset_actions)
            else:
                c.alive = 0
                c.max_hp = 0.0
                c.hp = 0.0
                c.camp_id = 255
                c.aggro_hero = -1
                c.aggro_timer = 0.0
                c.attack_cd = 0.0

    r = tick_rec.roshan
    env.roshan.x = float(r["x"])
    env.roshan.y = float(r["y"])
    env.roshan.hp = float(r["hp"])
    env.roshan.max_hp = float(r["max_hp"])
    env.roshan.alive = int(r["alive"])
    env.roshan.aegis_carrier = -1
    return env


# ---------------------------------------------------------------------------
# Order -> D2Action mapping
# ---------------------------------------------------------------------------

class OrderMapper:
    """Maps DOTA_UNIT_ORDER_* records into dota2.c D2Action structs."""

    def __init__(self, trace: D2RepTrace):
        self.trace = trace
        self.counts = Counter()
        self.by_type = defaultdict(Counter)

    def map_order(
        self,
        o: Any,
        tick_rec: TickRecordView,
        env: D2EnvState,
        creep_map: Optional[Dict[int, int]] = None,
        count: bool = True,
    ) -> Tuple[Optional[Tuple[int, float, float, int]], Optional[int]]:
        """Map one OrderRecord to (D2Action tuple, source order_type)."""
        slot = int(o["slot"])
        if slot < 0 or slot >= D2_MAX_HEROES:
            if count:
                self.counts["slot_invalid"] += 1
            return None, None
        ot = int(o["order_type"])
        if count:
            self.by_type[ot]["seen"] += 1
        if int(o["queue"]):
            if count:
                self.counts["queue_skipped"] += 1
                self.by_type[ot]["queue_skipped"] += 1
            return None, None
        h = env.heroes[slot]
        tslot = int(o["target_slot"])
        tent = int(o["target_ent"])
        tx = float(o["target_x"])
        ty = float(o["target_y"])
        aslot = int(o["ability_slot"])
        act: Optional[Tuple[int, float, float, int]] = None
        heroes = tick_rec.heroes
        hero_ents = self.trace.hero_ent_to_slot
        creep_map = creep_map or {}

        if ot in (DOTA_UNIT_ORDER_MOVE_TO_POSITION, DOTA_UNIT_ORDER_ATTACK_MOVE):
            act = (D2_CMD_MOVE, tx, ty, 0)
        elif ot == DOTA_UNIT_ORDER_MOVE_TO_TARGET:
            if tent in hero_ents:
                ts = hero_ents[tent]
                act = (D2_CMD_MOVE, float(heroes[ts]["x"]), float(heroes[ts]["y"]), 0)
            else:
                act = self._resolve_creep_action(
                    D2_CMD_MOVE, self.trace, tick_rec, env,
                    creep_map, slot, tent,
                )
        elif ot == DOTA_UNIT_ORDER_ATTACK_TARGET:
            ts = tslot if 0 <= tslot < D2_MAX_HEROES else hero_ents.get(tent, -1)
            if 0 <= ts < D2_MAX_HEROES:
                act = (D2_CMD_ATTACK_HERO, 0.0, 0.0, ts)
            else:
                act = self._resolve_creep_action(
                    D2_CMD_ATTACK_CREEP, self.trace, tick_rec, env,
                    creep_map, slot, tent,
                )
        elif ot == DOTA_UNIT_ORDER_CAST_POSITION:
            if 0 <= aslot < 4:
                if not (math.isfinite(tx) and math.isfinite(ty)):
                    tx, ty = float(h.x), float(h.y)
                act = (D2_CMD_CAST_Q + aslot, tx, ty, tslot if 0 <= tslot < D2_MAX_HEROES else -1)
            elif count:
                self.counts["ability_slot_invalid"] += 1
        elif ot in (DOTA_UNIT_ORDER_CAST_TARGET, DOTA_UNIT_ORDER_CAST_TARGET_TREE):
            if 0 <= aslot < 4:
                ts = tslot if 0 <= tslot < D2_MAX_HEROES else hero_ents.get(tent, -1)
                # Anchor cast coordinates to the target's real position so
                # position-targeted fallback opcodes (e.g. generic blink)
                # do not teleport toward map origin.
                ctx, cty = float(h.x), float(h.y)
                if 0 <= ts < D2_MAX_HEROES:
                    ctx, cty = float(heroes[ts]["x"]), float(heroes[ts]["y"])
                else:
                    cr = self.trace.find_creep_record(tick_rec, tent)
                    if cr is not None:
                        ctx, cty = float(cr["x"]), float(cr["y"])
                act = (D2_CMD_CAST_Q + aslot, ctx, cty, ts if 0 <= ts < D2_MAX_HEROES else -1)
            elif count:
                self.counts["ability_slot_invalid"] += 1
        elif ot == DOTA_UNIT_ORDER_CAST_NO_TARGET:
            if 0 <= aslot < 4:
                act = (D2_CMD_CAST_Q + aslot, float(h.x), float(h.y), -1)
            elif count:
                self.counts["ability_slot_invalid"] += 1
        elif ot in (DOTA_UNIT_ORDER_HOLD_POSITION, DOTA_UNIT_ORDER_STOP):
            act = (D2_CMD_STOP, 0.0, 0.0, 0)
        elif ot == DOTA_UNIT_ORDER_BUYBACK:
            act = (D2_CMD_BUYBACK, 0.0, 0.0, 0)
        elif ot == 11 and 0 <= aslot <= 12:  # DOTA_UNIT_ORDER_TRAIN_ABILITY (Q/W/E/R/stats/talents)
            act = (15, 0.0, 0.0, aslot)
        elif ot == 24:  # DOTA_UNIT_ORDER_GLYPH
            act = (17, 0.0, 0.0, 0)
        elif ot == 9 and 0 <= aslot < 6:  # DOTA_UNIT_ORDER_CAST_TOGGLE (PT/Armlet)
            act = (21, 0.0, 0.0, aslot)
        elif ot == 19 and 0 <= aslot < 9:  # DOTA_UNIT_ORDER_MOVE_ITEM (main<->backpack)
            act = (22, float(max(0, min(8, tslot))), 0.0, aslot)
        else:
            if count:
                self.counts["unmapped_type"] += 1
                self.by_type[ot]["unmapped"] += 1
            return None, None

        if act is None:
            if count:
                self.counts["target_unresolved"] += 1
                self.by_type[ot]["unresolved"] += 1
            return None, None
        if count:
            self.counts["mapped"] += 1
            self.by_type[ot]["mapped"] += 1
        return act, ot

    def map_orders(
        self,
        tick_rec: TickRecordView,
        env: D2EnvState,
        creep_map: Optional[Dict[int, int]] = None,
    ) -> Tuple[Dict[int, Tuple[int, float, float, int]], Dict[int, int]]:
        """Return (slot -> (cmd, tx, ty, target_idx), slot -> source order_type).

        Multiple orders for the same hero in one tick are applied in record
        order; the last mapped order wins for the single 30 Hz engine step.
        Shift-queued orders (queue=1) are skipped (engine has no queue buffer).
        """
        actions: Dict[int, Tuple[int, float, float, int]] = {}
        action_order_type: Dict[int, int] = {}
        for o in tick_rec.orders:
            act, ot = self.map_order(o, tick_rec, env, creep_map)
            if act is None:
                continue
            slot = int(o["slot"])
            actions[slot] = act
            action_order_type[slot] = int(ot)
        return actions, action_order_type

    @staticmethod
    def _resolve_creep_action(
        cmd: int,
        trace: D2RepTrace,
        tick_rec: TickRecordView,
        env: D2EnvState,
        creep_map: Dict[int, int],
        caster_slot: int,
        target_ent: int,
    ) -> Optional[Tuple[int, float, float, int]]:
        if target_ent == 0:
            return None
        caster_team = int(env.heroes[caster_slot].team)
        if target_ent in creep_map:
            ci = creep_map[target_ent]
            if 0 <= ci < D2_MAX_CREEPS and int(env.creeps[ci].alive):
                if cmd == D2_CMD_MOVE:
                    return (D2_CMD_MOVE, float(env.creeps[ci].x), float(env.creeps[ci].y), 0)
                return (cmd, 0.0, 0.0, int(ci))
        # Fallback: locate the trace creep's real position and pick the
        # nearest live enemy engine creep (used in open-loop after engine
        # creeps have evolved away from trace positions).
        cr = trace.find_creep_record(tick_rec, target_ent)
        if cr is None:
            return None
        cx, cy = float(cr["x"]), float(cr["y"])
        best = -1
        best_d2 = 1500.0 * 1500.0
        for ci in range(D2_MAX_CREEPS):
            c = env.creeps[ci]
            if not c.alive:
                continue
            if int(c.team) == caster_team:
                continue
            dx = float(c.x) - cx
            dy = float(c.y) - cy
            d2 = dx * dx + dy * dy
            if d2 < best_d2:
                best_d2 = d2
                best = ci
        if best < 0:
            return None
        c = env.creeps[best]
        if cmd == D2_CMD_MOVE:
            return (D2_CMD_MOVE, float(c.x), float(c.y), 0)
        return (cmd, 0.0, 0.0, best)


# ---------------------------------------------------------------------------
# Statistics helpers
# ---------------------------------------------------------------------------

def summarize(values: Iterable[float]) -> Dict[str, Optional[float]]:
    arr = np.asarray(list(values) if not isinstance(values, np.ndarray) else values,
                     dtype=np.float64)
    n = int(arr.size)
    if n == 0:
        return {"n": 0, "median": None, "mean": None, "p95": None,
                "p99": None, "max": None, "min": None}
    return {
        "n": n,
        "median": float(np.median(arr)),
        "mean": float(arr.mean()),
        "p95": float(np.percentile(arr, 95.0)),
        "p99": float(np.percentile(arr, 99.0)),
        "max": float(arr.max()),
        "min": float(arr.min()),
    }


def _round(v: Optional[float], nd: int = 4) -> Optional[float]:
    if v is None or not math.isfinite(v):
        return None
    return round(float(v), nd)


def _fmt(v: Optional[float], digits: int = 3) -> str:
    if v is None or not math.isfinite(float(v)):
        return "n/a"
    if abs(v) < 0.5 * 10 ** (-digits):
        v = 0.0
    return f"{v:.{digits}f}"


def _angle_diff(a: float, b: float) -> float:
    return abs(math.remainder(a - b, 2.0 * math.pi))


def _bounded_push(heap: List[Tuple[float, int, Dict[str, Any]]], err: float,
                  event: Dict[str, Any], limit: int, seq: List[int]) -> None:
    seq[0] += 1
    item = (err, seq[0], event)
    if len(heap) < limit:
        heapq.heappush(heap, item)
    elif err > heap[0][0]:
        heapq.heapreplace(heap, item)


def _heap_sorted(heap: List[Tuple[float, int, Dict[str, Any]]]) -> List[Dict[str, Any]]:
    return [e for _, _, e in sorted(heap, key=lambda x: -x[0])]


def _dominant_cause_info(
    counts: Counter,
    err: Dict[str, float],
) -> Tuple[Optional[str], Optional[float]]:
    """Pick the cause contributing the largest summed residual for a slot."""
    if not counts:
        return None, None
    total = float(sum(err.values()))
    name = max(
        counts.keys(),
        key=lambda k: (float(err.get(k, 0.0)), int(counts[k])),
    )
    share = 100.0 * float(err.get(name, 0.0)) / total if total > 0.0 else 0.0
    return str(name), float(share)


def _per_hero_breakdown_entry(ph: Dict[str, Any], error_key: str) -> Dict[str, Any]:
    """Compact per-hero breakdown row shared by Markdown + JSON reports."""
    dpx = ph["dpx"]
    dyaw = ph["dyaw"]
    dhp = ph["dhp"]
    return {
        "slot": ph["slot"],
        "hero": ph["hero"],
        "hero_id": ph["hero_id"],
        "n": ph["n"],
        "dpx": {
            "median": _round(dpx.get("median"), 4),
            "p95": _round(dpx.get("p95"), 4),
            "max": _round(dpx.get("max"), 4),
        },
        "dyaw": {
            "median": _round(dyaw.get("median"), 3),
            "p95": _round(dyaw.get("p95"), 3),
            "max": _round(dyaw.get("max"), 3),
        },
        "dhp": {
            "median": _round(dhp.get("median"), 3),
            "p95": _round(dhp.get("p95"), 3),
            "max": _round(dhp.get("max"), 3),
        },
        "dmp": {
            "median": _round(ph["dmp"].get("median"), 3),
            "p95": _round(ph["dmp"].get("p95"), 3),
            "max": _round(ph["dmp"].get("max"), 3),
        },
        "dominant_cause": ph.get("dominant_cause"),
        "dominant_cause_share_pct": ph.get("dominant_cause_share_pct"),
        "cause_counts": ph.get("cause_counts", {}),
        "error_key": error_key,
    }


def _order_desc(order_type: Optional[int], action: Optional[Tuple[int, float, float, int]]) -> str:
    if order_type is None:
        return "-"
    name = ORDER_TYPE_NAMES.get(int(order_type), f"TYPE_{order_type}")
    if action is None:
        return name
    cmd = CMD_NAMES.get(int(action[0]), f"CMD_{action[0]}")
    return f"{name}->{cmd}"


# ---------------------------------------------------------------------------
# Cause classification (shared by teacher-forced and open-loop diagnostics)
# ---------------------------------------------------------------------------

def classify_step_error(
    *,
    gt_dx: float, gt_dy: float, sim_dx: float, sim_dy: float,
    exp_step: float, pre_moving: bool, pre_move_tx: float, pre_move_ty: float,
    pre_attack_kind: int, pre_cast_windup: float, pre_attack_windup: float,
    pre_yaw: float, pre_x: float, pre_y: float, pre_turn_rate: float,
    action: Optional[Tuple[int, float, float, int]],
    order_type: Optional[int],
    pre_horn: bool = False,
) -> Tuple[str, str, Dict[str, float]]:
    """Classify a single-tick residual into a primary cause + subcause."""
    gt_step = math.hypot(gt_dx, gt_dy)
    sim_step = math.hypot(sim_dx, sim_dy)
    info: Dict[str, float] = {
        "gt_step": gt_step, "sim_step": sim_step, "exp_step": exp_step,
    }
    if gt_step <= 0.5 and sim_step <= 0.5:
        return "stationary_match", "none", info
    if exp_step <= 0.0:
        exp_step = 0.01

    # Effective order state after applying the tick's action.
    moving = bool(pre_moving)
    move_tx, move_ty = pre_move_tx, pre_move_ty
    attack_kind = int(pre_attack_kind)
    cast_active = pre_cast_windup > 0.0
    attack_windup = pre_attack_windup > 0.0
    cmd = -1
    if action is not None:
        cmd = int(action[0])
        if cmd == D2_CMD_MOVE:
            moving = True
            move_tx, move_ty = float(action[1]), float(action[2])
            attack_kind = 0
            cast_active = False
            attack_windup = False
        elif cmd == D2_CMD_STOP:
            moving = False
            attack_kind = 0
            cast_active = False
            attack_windup = False
        elif cmd in (D2_CMD_ATTACK_HERO, D2_CMD_ATTACK_CREEP, D2_CMD_ATTACK_TOWER):
            moving = False
            attack_kind = 1 if cmd == D2_CMD_ATTACK_HERO else 2
            cast_active = False
        elif D2_CMD_CAST_Q <= cmd <= D2_CMD_CAST_R:
            moving = False
            attack_kind = 0
            cast_active = True
            attack_windup = False

    turn_rate = pre_turn_rate if pre_turn_rate > 0 else 0.9
    max_turn = turn_rate * (D2_DT / 0.03)
    yaw_to_target = 0.0
    if moving:
        yaw_to_target = _angle_diff(math.atan2(move_ty - pre_y, move_tx - pre_x), pre_yaw)
        info["yaw_to_target_deg"] = math.degrees(yaw_to_target)
    info["max_turn_deg"] = math.degrees(max_turn)

    # --- Ground truth moving, engine did not move -------------------------
    if gt_step > 0.5 and sim_step < 0.5:
        if cast_active and pre_cast_windup > 0.0:
            return "cast_point_lock", "cast_windup_no_move", info
        if cmd >= D2_CMD_CAST_Q and cmd <= D2_CMD_CAST_R:
            return "cast_point_lock", "cast_order_tick_no_move", info
        if attack_kind != 0 or attack_windup or (cmd in (D2_CMD_ATTACK_HERO, D2_CMD_ATTACK_CREEP, D2_CMD_ATTACK_TOWER)):
            return "attack_order_or_windup", "attack_phase_no_move", info
        if cmd == D2_CMD_STOP:
            return "stop_order_lock", "gt_moved_after_stop", info
        if moving:
            dist = math.hypot(move_tx - pre_x, move_ty - pre_y)
            if dist <= 12.0:
                return "arrival_radius_12u", "engine_arrived_threshold_12u", info
            if yaw_to_target > 0.5 + max_turn:
                return "turn_rate_gate", "yaw_outside_acceptance", info
            return "turn_rate_gate", "other_engine_no_move", info
        if gt_step > 1.35 * exp_step:
            # Real trace moves much faster than walk speed with no active
            # move order: ability-induced self-displacement (jump/leap/dash,
            # e.g. Techies Blast Off! at 44 u/tick).
            return "ability_self_displacement", "gt_haste_leap_no_engine_move", info
        return "idle_no_active_move", "pre_window_or_unmodeled_order", info

    # --- Ground truth stationary, engine moved ---------------------------
    if gt_step <= 0.5 and sim_step > 0.5:
        if sim_step > 2.0 * exp_step:
            return "engine_ability_displacement", "blink_or_knockback_from_cast", info
        return "engine_keeps_moving_vs_gt_stopped", "latent_move_or_attack_chase", info

    # --- Both moving ------------------------------------------------------
    if sim_step > 1.6 * exp_step and gt_step <= 1.4 * exp_step:
        return "engine_ability_displacement", "engine_blink_or_leap_resolution", info
    gt_ratio = gt_step / exp_step
    sim_ratio = sim_step / exp_step
    info["gt_ratio"] = gt_ratio
    info["sim_ratio"] = sim_ratio
    sim_bearing = math.atan2(sim_dy, sim_dx)
    gt_bearing = math.atan2(gt_dy, gt_dx)
    dir_diff = math.degrees(_angle_diff(sim_bearing, gt_bearing))
    info["dir_diff_deg"] = dir_diff

    if gt_ratio > 1.35:
        if abs(gt_ratio - 1.25) <= 0.04:
            return ("speed_scale_mismatch",
                    "pregame_25pct" if pre_horn else "speed_buff_25pct_like", info)
        return "speed_scale_mismatch", "ability_leap_or_haste_gt_135pct", info
    speed_tol = max(0.22, 0.05 * exp_step)
    if abs(gt_step - exp_step) > speed_tol or abs(sim_step - exp_step) > speed_tol:
        # Match +45 flat boots bonus (u/s) against observed speed.
        if abs(gt_step * D2_TICK_HZ - (exp_step * D2_TICK_HZ + 45.0)) <= 2.5 and gt_ratio > 1.05:
            return "speed_scale_mismatch", "flat_plus45_boots", info
        if gt_ratio > 1.05:
            if abs(gt_ratio - 1.25) <= 0.04:
                return ("speed_scale_mismatch",
                        "pregame_25pct" if pre_horn else "speed_buff_25pct_like", info)
            return "speed_scale_mismatch", "other_speed_buff_or_item", info
        if gt_ratio < 0.95:
            return "speed_scale_mismatch", "partial_step_or_slow", info
        if sim_ratio > 1.05 or sim_ratio < 0.95:
            return "speed_scale_mismatch", "engine_step_quantization_or_slide", info
        return "speed_scale_mismatch", "speed_residual", info
    if dir_diff > 5.0:
        return "path_direction_straight_vs_gridnav", "bearing_divergence", info
    return "small_residual", "rounding_or_minor", info


# ---------------------------------------------------------------------------
# Teacher-forced 1-tick audit
# ---------------------------------------------------------------------------

def _trace_creep_slot_sync(
    engine: ParityEngine,
    trace: D2RepTrace,
    tick_rec: TickRecordView,
    slot_ent: List[Optional[int]],
    ent_slot: Dict[int, int],
    targeted_ents: Iterable[int],
    reset_all: bool = False,
) -> Dict[int, int]:
    """Persist engine creep slots across teacher-forced ticks by ent_index.

    Trace has up to 96 creeps/tick; engine holds 64.  Selection priority:
    (0) creeps referenced by an attack order this tick, (1) creeps within
    1500 u of any hero, (2) remaining trace creeps by ent_index order.
    Existing slots keep their attack_cd/aggro state to avoid 1-tick attack
    cadence artefacts.
    """
    env = engine.env_ptr.contents
    creeps = tick_rec.creeps
    n_c = len(creeps)
    targeted = set(int(e) for e in targeted_ents)
    if n_c:
        hx = np.array([float(tick_rec.heroes[s]["x"]) for s in range(D2_MAX_HEROES)])
        hy = np.array([float(tick_rec.heroes[s]["y"]) for s in range(D2_MAX_HEROES)])
        cx = creeps["x"].astype(np.float64)
        cy = creeps["y"].astype(np.float64)
        dx = cx[:, None] - hx[None, :]
        dy = cy[:, None] - hy[None, :]
        dmin = np.sqrt((dx * dx + dy * dy).min(axis=1))
        ent_arr = creeps["ent_index"].astype(np.int64)
        in_target = np.isin(ent_arr, np.fromiter(targeted, dtype=np.int64, count=len(targeted))) if targeted else np.zeros(n_c, dtype=bool)
        pri = np.where(in_target, 0, np.where(dmin <= 1500.0, 1, 2))
        order = np.lexsort((np.arange(n_c), dmin, pri))
        chosen = [int(creeps[j]["ent_index"]) for j in order[:D2_MAX_CREEPS]]
    else:
        chosen = []
    chosen_set = set(chosen)
    # release dropped entities
    for si in range(D2_MAX_CREEPS):
        ent = slot_ent[si]
        if ent is not None and ent not in chosen_set:
            ent_slot.pop(ent, None)
            slot_ent[si] = None
            c = env.creeps[si]
            c.alive = 0
            c.hp = 0.0
            c.max_hp = 0.0
            c.aggro_hero = -1
            c.aggro_timer = 0.0
            c.attack_cd = 0.0
    free = [si for si in range(D2_MAX_CREEPS) if slot_ent[si] is None]
    for ent in chosen:
        if ent not in ent_slot:
            si = free.pop(0)
            slot_ent[si] = ent
            ent_slot[ent] = si
    j_by_ent: Dict[int, int] = {}
    for j in range(n_c):
        j_by_ent[int(creeps[j]["ent_index"])] = j
    creep_map: Dict[int, int] = {}
    for si in range(D2_MAX_CREEPS):
        ent = slot_ent[si]
        if ent is None:
            continue
        j = j_by_ent.get(ent)
        if j is None:
            continue
        cr = creeps[j]
        c = env.creeps[si]
        was_init = reset_all or int(c.max_hp) <= 0.0 or int(c.camp_id) != 255
        z = engine.map_z(float(cr["x"]), float(cr["y"]))
        c.x = float(cr["x"])
        c.y = float(cr["y"])
        c.z = z
        c.hp = float(cr["hp"])
        c.max_hp = float(cr["max_hp"])
        c.alive = 1
        team = 0 if int(cr["team"]) == 2 else 1
        c.team = team
        c.is_ranged = int(cr["is_ranged"])
        c.is_neutral = int(cr["is_neutral"])
        c.vis_mask = 0
        if was_init:
            c.camp_id = 255
            c.aggro_hero = -1
            c.aggro_timer = 0.0
            c.attack_cd = 0.0
            c.lane = 1
            c.wp_idx = 1 if team == 0 else 7
            if c.is_ranged:
                c.attack_range = 500.0
                c.dmg = 24.0
                c.armor = 0.0
            else:
                c.attack_range = 110.0
                c.dmg = 20.0
                c.armor = 2.0
        creep_map[ent] = si
    return creep_map


def run_teacher_forced(
    trace: D2RepTrace,
    engine: ParityEngine,
    *,
    stride: int = 1,
    max_ticks: Optional[int] = None,
) -> Dict[str, Any]:
    n = trace.num_ticks
    last_pair = n - 2
    if max_ticks is not None:
        last_pair = min(last_pair, int(max_ticks) - 1)
    step_every = max(1, int(stride))

    metric_keys = ["du", "dyaw", "dhp", "dmp", "dgold", "dxp", "dcs",
                   "gt_step", "sim_step", "gt_ratio", "sim_ratio", "dir_diff_deg"]
    data: Dict[str, List[float]] = {k: [] for k in metric_keys}
    slots: List[int] = []
    idxs: List[int] = []
    ticks: List[int] = []
    has_order_flags: List[bool] = []
    order_types: List[int] = []
    cause_ids: List[int] = []
    subcause_ids: List[int] = []
    cause_names: List[str] = []
    subcause_names: List[str] = []
    cause_index: Dict[str, int] = {}
    subcause_index: Dict[str, int] = {}

    cause_acc: Dict[str, List[Any]] = defaultdict(lambda: [0, 0.0, None])
    subcause_acc: Dict[str, List[Any]] = defaultdict(lambda: [0, 0.0, None])
    slot_cause_count: List[Counter] = [Counter() for _ in range(D2_MAX_HEROES)]
    slot_cause_err: List[Dict[str, float]] = [
        defaultdict(float) for _ in range(D2_MAX_HEROES)
    ]
    top_events_heap: List[Tuple[float, int, Dict[str, Any]]] = []
    top_hp_heap: List[Tuple[float, int, Dict[str, Any]]] = []
    top_mp_heap: List[Tuple[float, int, Dict[str, Any]]] = []
    seq = [0]
    excluded_dead = 0
    excluded_teleport = 0
    eligible_ticks = 0
    total_pairs = last_pair + 1
    mapped_steps = 0
    yaw_sim_max_events = 0
    hp_gt_up_ticks = 0
    hp_gt_up_sim_flat = 0

    # Cast-timing audit: per trace tick, count mapped CAST_* orders vs engine
    # accepted casts vs ground-truth cooldown starts.
    cast_order_n = np.zeros(max(0, last_pair + 1), dtype=np.int32)
    cast_sim_n = np.zeros(max(0, last_pair + 1), dtype=np.int32)
    cast_gt_n = np.zeros(max(0, last_pair + 1), dtype=np.int32)
    cast_totals = {
        "cast_orders": 0, "sim_accepted": 0, "gt_cd_started": 0,
        "matched_both": 0, "matched_neither": 0, "mismatch": 0,
        "gt_cd_delay_sum_ticks": 0,
    }
    cast_mismatch_events: List[Dict[str, Any]] = []

    slot_ent: List[Optional[int]] = [None] * D2_MAX_CREEPS
    ent_slot: Dict[int, int] = {}
    engine.reset_batch()
    env = engine.env_ptr.contents
    # Disable wave/camp auto-spawns; ground-truth creeps are synced every tick.
    env.next_wave_tick = NO_WAVE_SENTINEL
    for ci in range(D2_MAX_CAMPS):
        env.camp_respawn[ci] = NO_CAMP_SENTINEL
    env.winner = -1
    env.mode = D2_MODE_5V5
    env.num_heroes = D2_MAX_HEROES
    env.num_towers = D2_MAX_TOWERS

    t0 = time.perf_counter()
    for idx in range(last_pair + 1):
        tick_rec = trace.tick_at(idx)
        # map orders first (targeted creep ents get priority in creep sync)
        # We need env info for target resolution; env current state is close
        # enough for team/creep-alive checks; do creep sync after orders?
        # Orders reference trace creeps/heroes directly; resolve after sync.
        targeted_ents = []
        for o in tick_rec.orders:
            if int(o["order_type"]) in (DOTA_UNIT_ORDER_ATTACK_TARGET,):
                ot_slot = int(o["target_slot"])
                if ot_slot < 0 and int(o["target_ent"]) > 0:
                    targeted_ents.append(int(o["target_ent"]))

        load_snapshot(
            engine.env_ptr,
            tick_rec,
            map_z=engine.map_z,
            respawn_timers=trace.respawn_timers[idx].tolist(),
            reset_actions=False,
            sync_creeps=False,
            next_wave_tick=NO_WAVE_SENTINEL,
        )
        env = engine.env_ptr.contents
        creep_map = _trace_creep_slot_sync(
            engine, trace, tick_rec, slot_ent, ent_slot, targeted_ents,
            reset_all=False,
        )
        actions, action_ot = mapper_map_orders(engine, trace, tick_rec, creep_map)
        mapped_steps += len(actions)

        # Capture pre-step engine state for cause diagnostics.
        pre: List[Tuple[float, float, float, bool, float, float, int, float, float]] = []
        for s in range(D2_MAX_HEROES):
            h = env.heroes[s]
            pre.append((
                float(h.x), float(h.y), float(h.yaw),
                bool(int(h.moving)), float(h.move_tx), float(h.move_ty),
                int(h.attack_target_kind), float(h.cast_windup),
                float(h.turn_rate),
            ))
        # Also need attack_windup pre-step (not stored above) -> read later cheaply.
        pre_attack_windup = [float(env.heroes[s].attack_windup) for s in range(D2_MAX_HEROES)]

        cast_attempts: List[Tuple[int, int, float]] = []
        for s, act in actions.items():
            cmd = int(act[0])
            if D2_CMD_CAST_Q <= cmd <= D2_CMD_CAST_R:
                k = cmd - D2_CMD_CAST_Q
                cast_attempts.append((int(s), k, float(tick_rec.heroes[s]["cd"][k])))

        engine.step(actions)
        env = engine.env_ptr.contents
        nxt = trace.heroes[idx + 1]

        if cast_attempts:
            n_cast = len(cast_attempts)
            cast_order_n[idx] += n_cast
            cast_totals["cast_orders"] += n_cast
            for s, k, pre_cd in cast_attempts:
                h_c = env.heroes[s]
                if k == 0:
                    sim_cd = float(h_c.cd_q)
                elif k == 1:
                    sim_cd = float(h_c.cd_w)
                elif k == 2:
                    sim_cd = float(h_c.cd_e)
                else:
                    sim_cd = float(h_c.cd_r)
                sim_accepted = bool(
                    sim_cd > pre_cd + 1e-4 or float(h_c.cast_windup) > 0.0
                    or int(h_c.cast_ability) == k + 1
                )
                # Trace cast-point resolution can delay the ability cooldown
                # by up to ~0.5-0.8 s (order accepted -> cast point -> cd).
                look_hi = min(trace.num_ticks, idx + 31)
                cd_future = trace.heroes[idx + 1:look_hi, s]["cd"][:, k]
                gt_started = False
                gt_delay = -1
                gt_cd_after = float(nxt[s]["cd"][k])
                if cd_future.size:
                    hits = np.flatnonzero(
                        cd_future.astype(np.float64) > pre_cd + 1e-4
                    )
                    if hits.size:
                        gt_started = True
                        gt_delay = int(hits[0]) + 1
                        gt_cd_after = float(cd_future[int(hits[0])])
                cast_sim_n[idx] += int(sim_accepted)
                cast_gt_n[idx] += int(gt_started)
                cast_totals["sim_accepted"] += int(sim_accepted)
                cast_totals["gt_cd_started"] += int(gt_started)
                if gt_delay > 0:
                    cast_totals["gt_cd_delay_sum_ticks"] += gt_delay
                if sim_accepted and gt_started:
                    cast_totals["matched_both"] += 1
                elif (not sim_accepted) and (not gt_started):
                    cast_totals["matched_neither"] += 1
                else:
                    cast_totals["mismatch"] += 1
                    if len(cast_mismatch_events) < 30:
                        cast_mismatch_events.append({
                            "tick": int(tick_rec.tick),
                            "game_time_sec": _round(tick_rec.game_time_sec, 3),
                            "slot": int(s),
                            "hero": trace.hero_names[s],
                            "ability_cmd": CMD_NAMES.get(D2_CMD_CAST_Q + k, f"CAST_{k}"),
                            "sim_accepted": sim_accepted,
                            "gt_cd_started": gt_started,
                            "gt_cd_delay_ticks": int(gt_delay),
                            "sim_cd": _round(sim_cd, 3),
                            "gt_cd": _round(gt_cd_after, 3),
                        })

        if (idx % step_every) != 0:
            continue
        eligible_ticks += 1
        hh = tick_rec.heroes
        for s in range(D2_MAX_HEROES):
            if int(hh[s]["alive"]) == 0 or int(nxt[s]["alive"]) == 0:
                excluded_dead += 1
                continue
            gt_x0, gt_y0 = float(hh[s]["x"]), float(hh[s]["y"])
            gt_x1, gt_y1 = float(nxt[s]["x"]), float(nxt[s]["y"])
            gt_dx, gt_dy = gt_x1 - gt_x0, gt_y1 - gt_y0
            gt_step = math.hypot(gt_dx, gt_dy)
            if gt_step > DEAD_OR_TELEPORT_EXCLUDE:
                excluded_teleport += 1
                continue
            h = env.heroes[s]
            sim_dx = float(h.x) - gt_x0
            sim_dy = float(h.y) - gt_y0
            # Residual vs GT t+1
            du = math.hypot(float(h.x) - gt_x1, float(h.y) - gt_y1)
            sim_step = math.hypot(sim_dx, sim_dy)
            dyaw = math.degrees(_angle_diff(float(h.yaw), float(nxt[s]["yaw_rad"])))
            dhp = abs(float(h.hp) - float(nxt[s]["hp"]))
            dmp = abs(float(h.mp) - float(nxt[s]["mp"]))
            dgold = abs(float(h.gold) - float(nxt[s]["gold"]))
            dxp = abs(float(h.xp) - float(nxt[s]["xp"]))
            dcs = abs(float(h.cs) - float(nxt[s]["cs"]))

            act = actions.get(s)
            ot = action_ot.get(s)
            order_flag = act is not None
            exp_step = float(hh[s]["move_speed"]) / D2_TICK_HZ
            gt_ratio = gt_step / exp_step if exp_step > 0 else 0.0
            sim_ratio = sim_step / exp_step if exp_step > 0 else 0.0
            sim_b = math.atan2(sim_dy, sim_dx) if sim_step > 1e-6 else 0.0
            gt_b = math.atan2(gt_dy, gt_dx) if gt_step > 1e-6 else 0.0
            dir_diff = math.degrees(_angle_diff(sim_b, gt_b)) if (sim_step > 0.5 and gt_step > 0.5) else 0.0

            cause, subcause, info = classify_step_error(
                gt_dx=gt_dx, gt_dy=gt_dy, sim_dx=sim_dx, sim_dy=sim_dy,
                exp_step=exp_step,
                pre_moving=pre[s][3], pre_move_tx=pre[s][4], pre_move_ty=pre[s][5],
                pre_attack_kind=pre[s][6], pre_cast_windup=pre[s][7],
                pre_attack_windup=pre_attack_windup[s],
                pre_yaw=pre[s][2], pre_x=pre[s][0], pre_y=pre[s][1],
                pre_turn_rate=pre[s][8], action=act, order_type=ot,
                pre_horn=float(tick_rec.game_time_sec) < 0.0,
            )
            event = {
                "kind": "teacher_forced",
                "idx": int(idx), "tick": int(tick_rec.tick), "slot": int(s),
                "hero": trace.hero_names[s],
                "game_time_sec": _round(tick_rec.game_time_sec, 3),
                "cause": cause, "subcause": subcause,
                "du_u": _round(du, 3), "dpx": _round(du / MAP_SCALE, 4),
                "gt_step_u": _round(gt_step, 3), "sim_step_u": _round(sim_step, 3),
                "exp_step_u": _round(exp_step, 3),
                "yaw_to_target_deg": _round(info.get("yaw_to_target_deg"), 2),
                "max_turn_deg": _round(info.get("max_turn_deg"), 2),
                "dir_diff_deg": _round(dir_diff, 2),
                "order_type": ot, "order_desc": _order_desc(ot, act),
                "order_tx": _round(act[1], 2) if act else None,
                "order_ty": _round(act[2], 2) if act else None,
                "order_target_idx": int(act[3]) if act else None,
                "dhp": _round(dhp, 2), "dmp": _round(dmp, 2),
                "dgold": _round(dgold, 2), "dxp": _round(dxp, 2),
                "gt_yaw_deg": _round(math.degrees(float(hh[s]["yaw_rad"])), 2),
                "sim_yaw_deg": _round(math.degrees(float(h.yaw)), 2),
                "gt_hp": _round(float(nxt[s]["hp"]), 2),
                "sim_hp": _round(float(h.hp), 2),
                "gt_mp": _round(float(nxt[s]["mp"]), 2),
                "sim_mp": _round(float(h.mp), 2),
            }
            data["du"].append(du)
            data["dyaw"].append(dyaw)
            data["dhp"].append(dhp)
            data["dmp"].append(dmp)
            data["dgold"].append(dgold)
            data["dxp"].append(dxp)
            data["dcs"].append(dcs)
            data["gt_step"].append(gt_step)
            data["sim_step"].append(sim_step)
            data["gt_ratio"].append(gt_ratio)
            data["sim_ratio"].append(sim_ratio)
            data["dir_diff_deg"].append(dir_diff)
            slots.append(s)
            idxs.append(idx)
            ticks.append(int(tick_rec.tick))
            has_order_flags.append(order_flag)
            order_types.append(int(ot) if ot is not None else -1)
            if cause not in cause_index:
                cause_index[cause] = len(cause_names)
                cause_names.append(cause)
            cause_ids.append(cause_index[cause])
            if subcause not in subcause_index:
                subcause_index[subcause] = len(subcause_names)
                subcause_names.append(subcause)
            subcause_ids.append(subcause_index[subcause])

            acc = cause_acc[cause]
            acc[0] += 1
            acc[1] += du
            if acc[2] is None or du > acc[2]["du_u"]:
                acc[2] = event
            sacc = subcause_acc[subcause]
            sacc[0] += 1
            sacc[1] += du
            if sacc[2] is None or du > sacc[2]["du_u"]:
                sacc[2] = event
            _bounded_push(top_events_heap, du, event, 20, seq)
            _bounded_push(top_hp_heap, dhp, event, 10, seq)
            _bounded_push(top_mp_heap, dmp, event, 10, seq)
            slot_cause_count[s][cause] += 1
            slot_cause_err[s][cause] += du
            # Track regen/combat resource context.
            gt_hp_inc = float(nxt[s]["hp"]) - float(hh[s]["hp"])
            sim_hp_inc = float(h.hp) - float(hh[s]["hp"])
            if gt_hp_inc > 0.0 and abs(sim_hp_inc) < 1e-6:
                hp_gt_up_ticks += 1
                hp_gt_up_sim_flat += 1
            # Engine rotates faster than trace? Count saturated yaw errors.
            if dyaw > 25.0:
                yaw_sim_max_events += 1

    elapsed = time.perf_counter() - t0
    arr = {k: np.asarray(v, dtype=np.float64) for k, v in data.items()}
    slots_a = np.asarray(slots, dtype=np.int32)
    has_order_a = np.asarray(has_order_flags, dtype=bool)
    gt_step_a = arr["gt_step"]

    def bucket_mask(name: str) -> np.ndarray:
        if name == "all":
            return np.ones(len(slots_a), dtype=bool)
        if name == "moving":
            return gt_step_a > 0.5
        if name == "stationary":
            return gt_step_a <= 0.5
        if name == "order_change":
            return has_order_a
        raise KeyError(name)

    bucket_metrics: Dict[str, Dict[str, Any]] = {}
    for bname in ("all", "moving", "stationary", "order_change"):
        m = bucket_mask(bname)
        n_b = int(m.sum())
        blk: Dict[str, Any] = {"n": n_b}
        for key in ("du", "dyaw", "dhp", "dmp", "dgold", "dxp", "dcs"):
            blk[key] = summarize(arr[key][m]) if n_b else summarize(np.array([]))
        blk["dpx"] = summarize(arr["du"][m] / MAP_SCALE) if n_b else summarize(np.array([]))
        if n_b:
            dpx_vals = arr["du"][m] / MAP_SCALE
            blk["subpixel_pct_lt_0_25"] = float((dpx_vals < 0.25).mean() * 100.0)
            blk["subpixel_pct_lt_0_5"] = float((dpx_vals < 0.5).mean() * 100.0)
            blk["subpixel_pct_lt_1_0"] = float((dpx_vals < 1.0).mean() * 100.0)
            blk["subpixel_pct_gt_1_0"] = float((dpx_vals > 1.0).mean() * 100.0)
        bucket_metrics[bname] = blk

    per_hero: List[Dict[str, Any]] = []
    for s in range(D2_MAX_HEROES):
        m = slots_a == s
        n_h = int(m.sum())
        dom_cause, dom_share = _dominant_cause_info(
            slot_cause_count[s], slot_cause_err[s]
        )
        per_hero.append({
            "slot": s,
            "hero_id": trace.hero_ids[s],
            "hero": trace.hero_names[s],
            "n": n_h,
            "dpx": summarize(arr["du"][m] / MAP_SCALE) if n_h else summarize(np.array([])),
            "du": summarize(arr["du"][m]) if n_h else summarize(np.array([])),
            "dyaw": summarize(arr["dyaw"][m]) if n_h else summarize(np.array([])),
            "dhp": summarize(arr["dhp"][m]) if n_h else summarize(np.array([])),
            "dmp": summarize(arr["dmp"][m]) if n_h else summarize(np.array([])),
            "dgold": summarize(arr["dgold"][m]) if n_h else summarize(np.array([])),
            "dxp": summarize(arr["dxp"][m]) if n_h else summarize(np.array([])),
            "dcs": summarize(arr["dcs"][m]) if n_h else summarize(np.array([])),
            "moving_n": int((m & (gt_step_a > 0.5)).sum()),
            "stationary_n": int((m & (gt_step_a <= 0.5)).sum()),
            "order_change_n": int((m & has_order_a).sum()),
            "dominant_cause": dom_cause,
            "dominant_cause_share_pct": _round(dom_share, 2),
            "cause_counts": {str(k): int(v) for k, v in slot_cause_count[s].items()},
            "cause_total_du_u": {
                str(k): _round(v, 2) for k, v in sorted(
                    slot_cause_err[s].items(), key=lambda kv: -kv[1]
                )
            },
        })

    causes_out: List[Dict[str, Any]] = []
    for name, (cnt, sm, worst) in sorted(cause_acc.items(), key=lambda kv: -kv[1][1]):
        causes_out.append({
            "cause": name,
            "hero_ticks": int(cnt),
            "total_du_u": _round(sm, 2),
            "mean_du_u": _round(sm / cnt if cnt else 0.0, 3),
            "worst_event": worst,
        })
    subcauses_out: List[Dict[str, Any]] = []
    for name, (cnt, sm, worst) in sorted(subcause_acc.items(), key=lambda kv: -kv[1][1]):
        # map subcause to primary cause via worst event
        subcauses_out.append({
            "subcause": name,
            "primary_cause": worst["cause"] if worst else None,
            "hero_ticks": int(cnt),
            "total_du_u": _round(sm, 2),
            "mean_du_u": _round(sm / cnt if cnt else 0.0, 3),
            "worst_event": worst,
        })

    return {
        "ticks_total": trace.num_ticks,
        "tick_pairs": total_pairs,
        "stride": step_every,
        "evaluated_ticks": eligible_ticks,
        "eligible_hero_ticks": int(len(slots_a)),
        "excluded_dead_hero_ticks": int(excluded_dead),
        "excluded_teleport_hero_ticks": int(excluded_teleport),
        "mapped_action_steps": int(mapped_steps),
        "elapsed_sec": _round(elapsed, 3),
        "buckets": bucket_metrics,
        "per_hero": per_hero,
        "causes": causes_out,
        "subcauses": subcauses_out,
        "top_events": _heap_sorted(top_events_heap),
        "top_hp_events": _heap_sorted(top_hp_heap),
        "top_mp_events": _heap_sorted(top_mp_heap),
        "regen_context": {
            "hero_ticks_gt_hp_up_sim_flat": int(hp_gt_up_sim_flat),
            "yaw_error_gt25deg_ticks": int(yaw_sim_max_events),
        },
        "cast_timing": {
            **{k: int(v) for k, v in cast_totals.items() if k != "gt_cd_delay_sum_ticks"},
            "gt_cd_delay_ticks_mean": _round(
                cast_totals["gt_cd_delay_sum_ticks"] / max(1, cast_totals["gt_cd_started"]),
                2,
            ),
            "match_pct": _round(
                100.0 * (
                    cast_totals["matched_both"] + cast_totals["matched_neither"]
                ) / max(1, cast_totals["cast_orders"]),
                2,
            ),
            "mismatch_examples": cast_mismatch_events,
        },
        "_raw": {
            "idx": np.asarray(idxs, dtype=np.int32),
            "slot": slots_a,
            "du": arr["du"],
            "dyaw": arr["dyaw"],
            "dhp": arr["dhp"],
            "dmp": arr["dmp"],
            "dgold": arr["dgold"],
            "dxp": arr["dxp"],
            "dcs": arr["dcs"],
            "gt_step": arr["gt_step"],
            "sim_step": arr["sim_step"],
            "has_order": has_order_a,
            "cast_order_n": cast_order_n,
            "cast_sim_n": cast_sim_n,
            "cast_gt_n": cast_gt_n,
        },
    }


# Order mapper instance injection to keep teacher-forced loop concise.
def mapper_map_orders(engine: ParityEngine, trace: D2RepTrace,
                      tick_rec: TickRecordView, creep_map: Dict[int, int]):
    mapper = trace.__dict__.get("_order_mapper")
    if mapper is None:
        mapper = OrderMapper(trace)
        trace.__dict__["_order_mapper"] = mapper
    env = engine.env_ptr.contents
    return mapper.map_orders(tick_rec, env, creep_map)


# ---------------------------------------------------------------------------
# Open-loop rollout windows
# ---------------------------------------------------------------------------

def _initialise_env_for_window(
    trace: D2RepTrace,
    engine: ParityEngine,
    start_idx: int,
    mapper: OrderMapper,
    *,
    enable_waves: bool = True,
) -> TickRecordView:
    first = trace.tick_at(start_idx)
    engine.reset_batch()
    env = engine.env_ptr.contents
    env.next_wave_tick = NO_WAVE_SENTINEL
    for ci in range(D2_MAX_CAMPS):
        env.camp_respawn[ci] = NO_CAMP_SENTINEL
    load_snapshot(
        engine.env_ptr, first,
        map_z=engine.map_z,
        respawn_timers=trace.respawn_timers[start_idx].tolist(),
        reset_actions=True,
        sync_creeps=True,
        next_wave_tick=NO_WAVE_SENTINEL,
        creep_priority_ents=[
            int(e) for e in first.creeps["ent_index"].tolist()
        ],
    )
    env = engine.env_ptr.contents
    if enable_waves:
        # Real Dota 2 7.42 lane waves spawn every 30 s (900 ticks) starting
        # at game time 0 s (trace tick where game_time crosses 0).
        horn_tick = int(trace.ticks["tick"][trace.game_time_zero_idx])
        wave_tick = horn_tick + 900 * max(
            0, (int(first.tick) + 1 - horn_tick + 899) // 900
        )
        while wave_tick <= int(first.tick):
            wave_tick += 900
        env.next_wave_tick = wave_tick
    else:
        env.next_wave_tick = NO_WAVE_SENTINEL

    # Seed continuing orders from orders issued before the window start.
    prior = trace.orders_before_idx(start_idx)
    creep_map0 = {
        int(cr["ent_index"]): ci
        for ci, cr in enumerate(first.creeps[:D2_MAX_CREEPS])
    }
    for s, info in prior.items():
        ot, tslot, tx, ty, tent, aslot, queue = info
        h = env.heroes[s]
        if ot in (DOTA_UNIT_ORDER_MOVE_TO_POSITION, DOTA_UNIT_ORDER_ATTACK_MOVE):
            h.moving = 1
            h.move_tx = tx
            h.move_ty = ty
            h.attack_target_kind = 0
            h.attack_target_idx = -1
        elif ot == DOTA_UNIT_ORDER_MOVE_TO_TARGET:
            if tent in trace.hero_ent_to_slot:
                ts = trace.hero_ent_to_slot[tent]
                h.moving = 1
                h.move_tx = float(first.heroes[ts]["x"])
                h.move_ty = float(first.heroes[ts]["y"])
                h.attack_target_kind = 0
            else:
                cr = trace.find_creep_record(first, tent)
                if cr is not None:
                    h.moving = 1
                    h.move_tx = float(cr["x"])
                    h.move_ty = float(cr["y"])
        elif ot == DOTA_UNIT_ORDER_ATTACK_TARGET:
            ts = tslot if 0 <= tslot < D2_MAX_HEROES else trace.hero_ent_to_slot.get(tent, -1)
            if 0 <= ts < D2_MAX_HEROES:
                h.attack_target_kind = 1
                h.attack_target_idx = ts
                h.moving = 0
            elif tent in creep_map0:
                h.attack_target_kind = 2
                h.attack_target_idx = creep_map0[tent]
                h.moving = 0
        elif ot in (DOTA_UNIT_ORDER_HOLD_POSITION, DOTA_UNIT_ORDER_STOP):
            h.moving = 0
            h.attack_target_kind = 0
            h.attack_target_idx = -1
    return first


def run_open_loop_windows(
    trace: D2RepTrace,
    engine: ParityEngine,
    mapper: OrderMapper,
    *,
    window_len: int,
    n_windows: int,
    start_min_idx: Optional[int] = None,
) -> Dict[str, Any]:
    n = trace.num_ticks
    if start_min_idx is None:
        start_min_idx = trace.game_time_zero_idx
    max_start = n - 1 - window_len
    if max_start < start_min_idx:
        raise ValueError(f"window_len={window_len} too long for trace")
    if n_windows <= 1:
        starts = [start_min_idx]
    else:
        starts = sorted(set(
            int(round(v)) for v in np.linspace(start_min_idx, max_start, n_windows)
        ))

    metric_keys = ["du", "dyaw", "dhp", "dmp", "dgold", "dxp", "dcs"]
    all_data: Dict[str, List[float]] = {k: [] for k in metric_keys}
    all_slots: List[int] = []
    all_win: List[int] = []
    all_k: List[int] = []
    all_tainted: List[bool] = []
    all_has_order: List[bool] = []
    all_gt_step: List[float] = []
    cause_acc: Dict[str, List[Any]] = defaultdict(lambda: [0, 0.0, None])
    subcause_acc: Dict[str, List[Any]] = defaultdict(lambda: [0, 0.0, None])
    desync_acc: Dict[str, List[Any]] = defaultdict(lambda: [0, 0.0, None])
    slot_cause_count: List[Counter] = [Counter() for _ in range(D2_MAX_HEROES)]
    slot_cause_err: List[Dict[str, float]] = [
        defaultdict(float) for _ in range(D2_MAX_HEROES)
    ]
    top_events_heap: List[Tuple[float, int, Dict[str, Any]]] = []
    top_hp_heap: List[Tuple[float, int, Dict[str, Any]]] = []
    desync_heap: List[Tuple[float, int, Dict[str, Any]]] = []
    seq = [0]
    windows_out: List[Dict[str, Any]] = []
    growth_k = sorted(set(k for k in (15, 30, 60, 150, 300) if k < window_len) | {window_len - 1})
    excluded_dead = 0
    excluded_teleport = 0
    tainted_hero_ticks_total = 0
    clean_hero_ticks_total = 0
    regen_examples: List[Dict[str, Any]] = []

    t0 = time.perf_counter()
    for wi, start_idx in enumerate(starts):
        first = _initialise_env_for_window(trace, engine, start_idx, mapper)
        win_rows: Dict[str, List[float]] = {k: [] for k in metric_keys}
        win_slots: List[int] = []
        win_tainted: List[bool] = []
        win_excl_dead = 0
        win_excl_tp = 0
        win_desync_count = 0
        tainted = [False] * D2_MAX_HEROES
        # static creep map for initial snapshot (ent -> engine creep idx)
        creep_map0 = {
            int(cr["ent_index"]): ci
            for ci, cr in enumerate(first.creeps[:D2_MAX_CREEPS])
        }
        for k in range(window_len):
            idx = start_idx + k
            tick_rec = trace.tick_at(idx)
            env = engine.env_ptr.contents
            creep_map = creep_map0
            actions, action_ot = mapper.map_orders(tick_rec, env, creep_map)
            pre = []
            for s in range(D2_MAX_HEROES):
                h = env.heroes[s]
                pre.append((
                    float(h.x), float(h.y), float(h.yaw),
                    bool(int(h.moving)), float(h.move_tx), float(h.move_ty),
                    int(h.attack_target_kind), float(h.cast_windup),
                    float(h.attack_windup), float(h.turn_rate),
                    int(h.alive), float(h.hp),
                ))
            engine.step(actions)
            env = engine.env_ptr.contents
            nxt = trace.heroes[idx + 1]
            hh = tick_rec.heroes
            gt_alive_next = nxt["alive"]

            # Death / respawn desync detection (engine hero died or respawned
            # while ground truth differs -> combat cadence divergence, not a
            # pure movement-physics residual; excluded from clean aggregates).
            for s in range(D2_MAX_HEROES):
                h = env.heroes[s]
                pre_al = pre[s][10]
                post_al = int(h.alive)
                gt_al = int(gt_alive_next[s])
                respawned = pre_al == 0 and post_al == 1
                died = pre_al == 1 and post_al == 0
                alive_mismatch = post_al != gt_al
                if respawned or died or (alive_mismatch and not tainted[s]):
                    sub = ("engine_respawn_fountain_teleport" if respawned else
                           "engine_hero_died_gt_alive" if died else
                           "alive_state_mismatch")
                    du_d = math.hypot(float(h.x) - float(nxt[s]["x"]),
                                      float(h.y) - float(nxt[s]["y"]))
                    dhp_d = abs(float(h.hp) - float(nxt[s]["hp"]))
                    dmp_d = abs(float(h.mp) - float(nxt[s]["mp"]))
                    ev = {
                        "kind": "desync", "window": wi,
                        "window_start_tick": int(first.tick),
                        "idx": int(idx), "tick": int(tick_rec.tick),
                        "slot": int(s), "hero": trace.hero_names[s],
                        "game_time_sec": _round(tick_rec.game_time_sec, 3),
                        "cause": "sim_death_respawn_desync", "subcause": sub,
                        "du_u": _round(du_d, 2), "dpx": _round(du_d / MAP_SCALE, 3),
                        "sim_step_u": _round(math.hypot(float(h.x) - pre[s][0],
                                                       float(h.y) - pre[s][1]), 2),
                        "dhp": _round(dhp_d, 2), "dmp": _round(dmp_d, 2),
                        "pre_alive": int(pre_al), "post_alive": int(post_al),
                        "gt_alive_next": int(gt_al),
                        "gt_hp": _round(float(nxt[s]["hp"]), 2),
                        "sim_hp": _round(float(h.hp), 2),
                    }
                    if not tainted[s]:
                        win_desync_count += 1
                    tainted[s] = True
                    key = sub
                    acc = desync_acc[key]
                    acc[0] += 1
                    acc[1] += du_d
                    if acc[2] is None or du_d > acc[2]["du_u"]:
                        acc[2] = ev
                    _bounded_push(desync_heap, du_d, ev, 12, seq)

            pre_horn = float(tick_rec.game_time_sec) < 0.0
            for s in range(D2_MAX_HEROES):
                if int(hh[s]["alive"]) == 0 or int(nxt[s]["alive"]) == 0:
                    win_excl_dead += 1
                    excluded_dead += 1
                    continue
                gt_x0, gt_y0 = float(hh[s]["x"]), float(hh[s]["y"])
                gt_x1, gt_y1 = float(nxt[s]["x"]), float(nxt[s]["y"])
                gt_dx, gt_dy = gt_x1 - gt_x0, gt_y1 - gt_y0
                gt_step = math.hypot(gt_dx, gt_dy)
                if gt_step > DEAD_OR_TELEPORT_EXCLUDE:
                    win_excl_tp += 1
                    excluded_teleport += 1
                    # Ground truth blinked/teleported (or extractor smeared a
                    # respawn). If the engine did not reproduce that jump,
                    # subsequent ticks carry a constant position offset: flag
                    # it as out-of-band desync rather than movement physics.
                    h_tp = env.heroes[s]
                    du_tp = math.hypot(float(h_tp.x) - gt_x1, float(h_tp.y) - gt_y1)
                    if (not tainted[s]) and du_tp > 200.0:
                        tainted[s] = True
                        win_desync_count += 1
                        ev = {
                            "kind": "desync", "window": wi,
                            "window_start_tick": int(first.tick),
                            "idx": int(idx), "tick": int(tick_rec.tick),
                            "slot": int(s), "hero": trace.hero_names[s],
                            "game_time_sec": _round(tick_rec.game_time_sec, 3),
                            "cause": "ability_teleport_desync",
                            "subcause": "gt_teleport_not_reproduced",
                            "du_u": _round(du_tp, 2),
                            "dpx": _round(du_tp / MAP_SCALE, 3),
                            "sim_step_u": _round(math.hypot(float(h_tp.x) - pre[s][0],
                                                           float(h_tp.y) - pre[s][1]), 2),
                            "gt_step_u": _round(gt_step, 2),
                            "dhp": _round(abs(float(h_tp.hp) - float(nxt[s]["hp"])), 2),
                            "dmp": _round(abs(float(h_tp.mp) - float(nxt[s]["mp"])), 2),
                            "pre_alive": int(pre[s][10]), "post_alive": int(h_tp.alive),
                            "gt_alive_next": int(gt_alive_next[s]),
                            "gt_hp": _round(float(nxt[s]["hp"]), 2),
                            "sim_hp": _round(float(h_tp.hp), 2),
                        }
                        acc = desync_acc["gt_teleport_not_reproduced"]
                        acc[0] += 1
                        acc[1] += du_tp
                        if acc[2] is None or du_tp > acc[2]["du_u"]:
                            acc[2] = ev
                        _bounded_push(desync_heap, du_tp, ev, 12, seq)
                    continue
                h = env.heroes[s]
                px, py = pre[s][0], pre[s][1]
                sim_dx = float(h.x) - px
                sim_dy = float(h.y) - py
                step_err = math.hypot(sim_dx - gt_dx, sim_dy - gt_dy)
                du = math.hypot(float(h.x) - gt_x1, float(h.y) - gt_y1)
                dyaw = math.degrees(_angle_diff(float(h.yaw), float(nxt[s]["yaw_rad"])))
                dhp = abs(float(h.hp) - float(nxt[s]["hp"]))
                dmp = abs(float(h.mp) - float(nxt[s]["mp"]))
                dgold = abs(float(h.gold) - float(nxt[s]["gold"]))
                dxp = abs(float(h.xp) - float(nxt[s]["xp"]))
                dcs = abs(float(h.cs) - float(nxt[s]["cs"]))
                exp_step = float(hh[s]["move_speed"]) / D2_TICK_HZ
                act = actions.get(s)
                ot = action_ot.get(s)
                is_clean = not tainted[s]
                win_rows["du"].append(du)
                win_rows["dyaw"].append(dyaw)
                win_rows["dhp"].append(dhp)
                win_rows["dmp"].append(dmp)
                win_rows["dgold"].append(dgold)
                win_rows["dxp"].append(dxp)
                win_rows["dcs"].append(dcs)
                win_slots.append(s)
                win_tainted.append(not is_clean)
                all_data["du"].append(du)
                all_data["dyaw"].append(dyaw)
                all_data["dhp"].append(dhp)
                all_data["dmp"].append(dmp)
                all_data["dgold"].append(dgold)
                all_data["dxp"].append(dxp)
                all_data["dcs"].append(dcs)
                all_slots.append(s)
                all_win.append(wi)
                all_k.append(k)
                all_tainted.append(not is_clean)
                all_has_order.append(act is not None)
                all_gt_step.append(gt_step)
                if not is_clean:
                    tainted_hero_ticks_total += 1
                    continue
                clean_hero_ticks_total += 1
                cause, subcause, info = classify_step_error(
                    gt_dx=gt_dx, gt_dy=gt_dy, sim_dx=sim_dx, sim_dy=sim_dy,
                    exp_step=exp_step,
                    pre_moving=pre[s][3], pre_move_tx=pre[s][4], pre_move_ty=pre[s][5],
                    pre_attack_kind=pre[s][6], pre_cast_windup=pre[s][7],
                    pre_attack_windup=pre[s][8],
                    pre_yaw=pre[s][2], pre_x=px, pre_y=py,
                    pre_turn_rate=pre[s][9], action=act, order_type=ot,
                    pre_horn=pre_horn,
                )
                event = {
                    "kind": "open_loop",
                    "window": wi, "window_start_tick": int(first.tick),
                    "idx": int(idx), "tick": int(tick_rec.tick),
                    "slot": int(s), "hero": trace.hero_names[s],
                    "game_time_sec": _round(tick_rec.game_time_sec, 3),
                    "cause": cause, "subcause": subcause,
                    "step_err_u": _round(step_err, 3),
                    "du_u": _round(du, 3), "dpx": _round(du / MAP_SCALE, 4),
                    "gt_step_u": _round(gt_step, 3),
                    "sim_step_u": _round(math.hypot(sim_dx, sim_dy), 3),
                    "exp_step_u": _round(exp_step, 3),
                    "yaw_to_target_deg": _round(info.get("yaw_to_target_deg"), 2),
                    "dir_diff_deg": _round(info.get("dir_diff_deg"), 2),
                    "order_type": ot, "order_desc": _order_desc(ot, act),
                    "order_tx": _round(act[1], 2) if act else None,
                    "order_ty": _round(act[2], 2) if act else None,
                    "order_target_idx": int(act[3]) if act else None,
                    "dhp": _round(dhp, 2), "dmp": _round(dmp, 2),
                    "gt_hp": _round(float(nxt[s]["hp"]), 2),
                    "sim_hp": _round(float(h.hp), 2),
                    "gt_mp": _round(float(nxt[s]["mp"]), 2),
                    "sim_mp": _round(float(h.mp), 2),
                }
                acc = cause_acc[cause]
                acc[0] += 1
                acc[1] += step_err
                if acc[2] is None or step_err > acc[2]["step_err_u"]:
                    acc[2] = event
                sacc = subcause_acc[subcause]
                sacc[0] += 1
                sacc[1] += step_err
                if sacc[2] is None or step_err > sacc[2]["step_err_u"]:
                    sacc[2] = event
                _bounded_push(top_events_heap, step_err, event, 25, seq)
                _bounded_push(top_hp_heap, dhp, event, 10, seq)
                slot_cause_count[s][cause] += 1
                slot_cause_err[s][cause] += step_err
                gt_hp_inc = float(nxt[s]["hp"]) - float(hh[s]["hp"])
                if gt_hp_inc > 0.0 and len(regen_examples) < 8 and k >= 5:
                    if gt_step <= 0.5 and du < 15.0 and dhp >= 1.0:
                        regen_examples.append(event)

        arr_w = {k: np.asarray(v, dtype=np.float64) for k, v in win_rows.items()}
        clean_mask_w = ~np.asarray(win_tainted, dtype=bool)
        n_w = len(win_slots)
        n_clean = int(clean_mask_w.sum())

        def _masked_summary(key: str, mask: np.ndarray, scale: float = 1.0) -> Dict[str, Any]:
            if int(mask.sum()) == 0:
                return summarize(np.array([]))
            return summarize(arr_w[key][mask] / scale)

        windows_out.append({
            "window": wi,
            "start_idx": int(start_idx),
            "start_tick": int(first.tick),
            "start_game_time_sec": _round(first.game_time_sec, 3),
            "end_tick": int(trace.ticks["tick"][start_idx + window_len]),
            "ticks": int(window_len),
            "hero_ticks": int(n_w),
            "clean_hero_ticks": int(n_clean),
            "tainted_hero_ticks": int(n_w - n_clean),
            "desync_events": int(win_desync_count),
            "excluded_dead": int(win_excl_dead),
            "excluded_teleport": int(win_excl_tp),
            "du": _masked_summary("du", clean_mask_w),
            "dpx": _masked_summary("du", clean_mask_w, MAP_SCALE),
            "dyaw": _masked_summary("dyaw", clean_mask_w),
            "dhp": _masked_summary("dhp", clean_mask_w),
            "dmp": _masked_summary("dmp", clean_mask_w),
            "dgold": _masked_summary("dgold", clean_mask_w),
            "dxp": _masked_summary("dxp", clean_mask_w),
            "dcs": _masked_summary("dcs", clean_mask_w),
            "du_raw": summarize(arr_w["du"]),
            "dpx_raw": summarize(arr_w["du"] / MAP_SCALE),
            "dyaw_raw": summarize(arr_w["dyaw"]),
            "dhp_raw": summarize(arr_w["dhp"]),
            "dmp_raw": summarize(arr_w["dmp"]),
            "dgold_raw": summarize(arr_w["dgold"]),
            "dxp_raw": summarize(arr_w["dxp"]),
            "dcs_raw": summarize(arr_w["dcs"]),
        })

    elapsed = time.perf_counter() - t0
    arr_all = {k: np.asarray(v, dtype=np.float64) for k, v in all_data.items()}
    slots_a = np.asarray(all_slots, dtype=np.int32)
    wins_a = np.asarray(all_win, dtype=np.int32)
    ks_a = np.asarray(all_k, dtype=np.int32)
    clean_mask = ~np.asarray(all_tainted, dtype=bool)
    n_clean_all = int(clean_mask.sum())

    def _agg(mask: np.ndarray) -> Dict[str, Any]:
        def sm(key: str, scale: float = 1.0) -> Dict[str, Any]:
            if int(mask.sum()) == 0:
                return summarize(np.array([]))
            return summarize(arr_all[key][mask] / scale)
        return {
            "hero_ticks": int(mask.sum()),
            "du": sm("du"), "dpx": sm("du", MAP_SCALE), "dyaw": sm("dyaw"),
            "dhp": sm("dhp"), "dmp": sm("dmp"),
            "dgold": sm("dgold"), "dxp": sm("dxp"), "dcs": sm("dcs"),
        }

    aggregate_clean = _agg(clean_mask)
    aggregate_clean.update({
        "n_windows": len(windows_out),
        "window_len_ticks": int(window_len),
        "excluded_dead": int(excluded_dead),
        "excluded_teleport": int(excluded_teleport),
        "tainted_hero_ticks": int(len(all_slots) - n_clean_all),
        "desync_events": int(sum(w["desync_events"] for w in windows_out)),
    })
    aggregate_raw = _agg(np.ones(len(slots_a), dtype=bool))
    aggregate_raw.update({
        "n_windows": len(windows_out),
        "window_len_ticks": int(window_len),
        "excluded_dead": int(excluded_dead),
        "excluded_teleport": int(excluded_teleport),
    })
    per_hero: List[Dict[str, Any]] = []
    for s in range(D2_MAX_HEROES):
        m = (slots_a == s) & clean_mask
        n_h = int(m.sum())
        dom_cause, dom_share = _dominant_cause_info(
            slot_cause_count[s], slot_cause_err[s]
        )
        per_hero.append({
            "slot": s, "hero": trace.hero_names[s], "hero_id": trace.hero_ids[s],
            "n": n_h,
            "dpx": summarize(arr_all["du"][m] / MAP_SCALE) if n_h else summarize(np.array([])),
            "du": summarize(arr_all["du"][m]) if n_h else summarize(np.array([])),
            "dyaw": summarize(arr_all["dyaw"][m]) if n_h else summarize(np.array([])),
            "dhp": summarize(arr_all["dhp"][m]) if n_h else summarize(np.array([])),
            "dmp": summarize(arr_all["dmp"][m]) if n_h else summarize(np.array([])),
            "dgold": summarize(arr_all["dgold"][m]) if n_h else summarize(np.array([])),
            "dxp": summarize(arr_all["dxp"][m]) if n_h else summarize(np.array([])),
            "dcs": summarize(arr_all["dcs"][m]) if n_h else summarize(np.array([])),
            "dominant_cause": dom_cause,
            "dominant_cause_share_pct": _round(dom_share, 2),
            "cause_counts": {str(k): int(v) for k, v in slot_cause_count[s].items()},
            "cause_total_step_err_u": {
                str(k): _round(v, 2) for k, v in sorted(
                    slot_cause_err[s].items(), key=lambda kv: -kv[1]
                )
            },
        })
    causes_out = []
    total_step_err = max(1e-9, sum(v[1] for v in cause_acc.values()))
    for name, (cnt, sm, worst) in sorted(cause_acc.items(), key=lambda kv: -kv[1][1]):
        causes_out.append({
            "cause": name,
            "hero_ticks": int(cnt),
            "total_step_err_u": _round(sm, 2),
            "mean_step_err_u": _round(sm / cnt if cnt else 0.0, 3),
            "share_pct": _round(100.0 * sm / total_step_err, 2),
            "worst_event": worst,
        })
    subcauses_out = []
    for name, (cnt, sm, worst) in sorted(subcause_acc.items(), key=lambda kv: -kv[1][1]):
        subcauses_out.append({
            "subcause": name,
            "primary_cause": worst["cause"] if worst else None,
            "hero_ticks": int(cnt),
            "total_step_err_u": _round(sm, 2),
            "mean_step_err_u": _round(sm / cnt if cnt else 0.0, 3),
            "worst_event": worst,
        })
    desync_out = []
    for name, (cnt, sm, worst) in sorted(desync_acc.items(), key=lambda kv: -kv[1][0]):
        desync_out.append({
            "subcause": name,
            "events": int(cnt),
            "total_du_u": _round(sm, 2),
            "worst_event": worst,
        })
    growth_out = []
    for k in growth_k:
        m = (ks_a == k) & clean_mask
        if int(m.sum()):
            growth_out.append({
                "elapsed_sec": _round(k / D2_TICK_HZ, 2),
                "k": int(k),
                "hero_ticks": int(m.sum()),
                "dpx": summarize(arr_all["du"][m] / MAP_SCALE),
                "du": summarize(arr_all["du"][m]),
            })
    return {
        "window_len_ticks": int(window_len),
        "n_windows": len(windows_out),
        "starts": starts,
        "elapsed_sec": _round(elapsed, 3),
        "windows": windows_out,
        "aggregate": aggregate_clean,
        "aggregate_raw": aggregate_raw,
        "per_hero": per_hero,
        "causes": causes_out,
        "subcauses": subcauses_out,
        "desync_causes": desync_out,
        "desync_events": _heap_sorted(desync_heap),
        "top_events": _heap_sorted(top_events_heap),
        "top_hp_events": _heap_sorted(top_hp_heap),
        "growth": growth_out,
        "regen_examples": regen_examples,
        "_raw": {
            "du": arr_all["du"],
            "dyaw": arr_all["dyaw"],
            "dhp": arr_all["dhp"],
            "dmp": arr_all["dmp"],
            "dgold": arr_all["dgold"],
            "dxp": arr_all["dxp"],
            "dcs": arr_all["dcs"],
            "slot": slots_a,
            "window": wins_a,
            "k": ks_a,
            "tainted": np.asarray(all_tainted, dtype=bool),
            "has_order": np.asarray(all_has_order, dtype=bool),
            "gt_step": np.asarray(all_gt_step, dtype=np.float64),
        },
    }


# ---------------------------------------------------------------------------
# Combat-log & macro progression audit
# ---------------------------------------------------------------------------

def _combat_name(trace: D2RepTrace, idx: Any) -> str:
    j = int(idx)
    if 0 <= j < len(trace.strings):
        return trace.strings[j]
    return ""


def _gt_resource_deltas(trace: D2RepTrace, i0: int, i1: int) -> Dict[str, float]:
    """Ground-truth resource changes over trace tick indices [i0, i1)."""
    if i1 <= i0 + 1:
        i1 = min(trace.num_ticks, i0 + 2)
    i1 = max(i0 + 1, min(i1, trace.num_ticks))
    h0 = trace.heroes[i0]
    h1 = trace.heroes[i1 - 1]
    out: Dict[str, float] = {}
    for key in ("hp", "mp", "gold", "xp", "cs"):
        a = h0[key].astype(np.float64)
        b = h1[key].astype(np.float64)
        out[f"{key}_delta_sum"] = _round(float(np.sum(b - a)), 3)
    # Positive per-tick CS gains (last hits over the window).
    cs = trace.heroes[i0:i1]["cs"].astype(np.int64)
    if cs.shape[0] > 1:
        out["cs_gains"] = int(np.maximum(np.diff(cs, axis=0), 0).sum())
    else:
        out["cs_gains"] = 0
    kills = trace.heroes[i0:i1]["kills"].astype(np.int64)
    out["kills_delta_sum"] = int(kills[-1].sum() - kills[0].sum())
    return out


def compute_combat_macro_audit(
    trace: D2RepTrace,
    tf: Optional[Dict[str, Any]],
    ol_short: Optional[Dict[str, Any]],
    ol_long: Optional[Dict[str, Any]],
) -> Dict[str, Any]:
    """Parse .d2rep CombatLogRecord[] and cross-check macro progression.

    Summarises combat-log damage/heal/kill/cast/item/gold/xp events, derives
    creep kills and CS gains, and cross-checks fixed 10 s trace windows plus
    open-loop rollout windows for ΔHP, ΔMP, Δgold, ΔXP, ΔCS and cast timing
    between ground truth and the simulated engine.
    """
    cl = trace.combat_log
    ticks = trace.ticks["tick"].astype(np.int64)
    n = trace.num_ticks
    if cl.size:
        cl_tick = cl["tick"].astype(np.int64)
        cl_type = cl["cl_type"].astype(np.int32)
        cl_val = cl["value"].astype(np.int64)
        cl_as = cl["attacker_slot"].astype(np.int32)
        cl_ts = cl["target_slot"].astype(np.int32)
        cl_dt = cl["damage_type"].astype(np.int32)
        atk_names = [_combat_name(trace, v) for v in cl["attacker_name_id"].tolist()]
        tgt_names = [_combat_name(trace, v) for v in cl["target_name_id"].tolist()]
        infl_names = [_combat_name(trace, v) for v in cl["inflictor_name_id"].tolist()]
        tgt_is_creep = np.asarray(["creep" in s for s in tgt_names], dtype=bool)
    else:
        cl_tick = np.zeros(0, dtype=np.int64)
        cl_type = np.zeros(0, dtype=np.int32)
        cl_val = np.zeros(0, dtype=np.int64)
        cl_as = np.zeros(0, dtype=np.int32)
        cl_ts = np.zeros(0, dtype=np.int32)
        cl_dt = np.zeros(0, dtype=np.int32)
        atk_names = []
        tgt_names = []
        infl_names = []
        tgt_is_creep = np.zeros(0, dtype=bool)

    def _slot_hist(mask: np.ndarray, slots: np.ndarray,
                   values: Optional[np.ndarray] = None) -> Dict[str, Dict[str, float]]:
        out: Dict[str, Dict[str, float]] = {}
        for s in range(D2_MAX_HEROES):
            m = mask & (slots == s)
            if not m.any():
                continue
            rec: Dict[str, float] = {"count": int(m.sum())}
            if values is not None:
                rec["total"] = float(values[m].sum())
            out[str(s)] = rec
        return out

    cl_type_counts = {
        CL_TYPE_NAMES.get(t, f"TYPE_{t}"): int((cl_type == t).sum())
        for t in range(10)
    }
    dmg_m = cl_type == 1
    heal_m = cl_type == 2
    death_m = cl_type == 5
    ability_m = cl_type == 6
    item_m = cl_type == 7
    gold_m = cl_type == 8
    xp_m = cl_type == 9

    hero_death_m = death_m & (cl_ts >= 0)
    hero_kill_m = hero_death_m & (cl_as >= 0)
    creep_death_m = death_m & tgt_is_creep
    hero_creep_kill_m = creep_death_m & (cl_as >= 0)

    ability_by_slot = _slot_hist(ability_m & (cl_as >= 0), cl_as)
    item_by_slot = _slot_hist(item_m & (cl_as >= 0), cl_as)
    dmg_by_attacker = _slot_hist(dmg_m & (cl_as >= 0), cl_as, cl_val)
    dmg_by_target = _slot_hist(dmg_m & (cl_ts >= 0), cl_ts, cl_val)
    gold_by_slot = _slot_hist(gold_m & (cl_ts >= 0), cl_ts, cl_val)
    xp_by_slot = _slot_hist(xp_m & (cl_ts >= 0), cl_ts, cl_val)
    creep_kills_by_slot = _slot_hist(hero_creep_kill_m, cl_as)

    dmg_types: Dict[str, Dict[str, float]] = {}
    for dtv in sorted(set(cl_dt[dmg_m].tolist())):
        m = dmg_m & (cl_dt == dtv)
        dmg_types[str(int(dtv))] = {
            "events": int(m.sum()), "total": float(cl_val[m].sum()),
        }
    ability_names = Counter(
        infl_names[i] for i in np.flatnonzero(ability_m & (cl_as >= 0)).tolist()
        if infl_names[i]
    )
    item_names = Counter(
        infl_names[i] for i in np.flatnonzero(item_m & (cl_as >= 0)).tolist()
        if infl_names[i]
    )
    heal_vals = cl_val[heal_m]
    kill_events = []
    for i in np.flatnonzero(hero_death_m).tolist():
        if len(kill_events) >= 60:
            break
        kill_events.append({
            "tick": int(cl_tick[i]),
            "attacker_slot": int(cl_as[i]),
            "target_slot": int(cl_ts[i]),
            "attacker": atk_names[i],
            "target": tgt_names[i],
            "inflictor": infl_names[i],
            "value": int(cl_val[i]),
        })

    cs_diff = np.diff(trace.heroes["cs"].astype(np.int64), axis=0)
    trace_cs_gains_by_slot = {
        str(s): int(np.maximum(cs_diff[:, s], 0).sum()) for s in range(D2_MAX_HEROES)
    }
    trace_kills_by_slot = {
        str(s): int(trace.heroes[-1, s]["kills"]) - int(trace.heroes[0, s]["kills"])
        for s in range(D2_MAX_HEROES)
    }
    trace_deaths_by_slot = {
        str(s): int(trace.heroes[-1, s]["deaths"]) - int(trace.heroes[0, s]["deaths"])
        for s in range(D2_MAX_HEROES)
    }

    def _combat_counts(lo: int, hi: int) -> Dict[str, int]:
        m = (cl_tick >= lo) & (cl_tick < hi) if cl.size else np.zeros(0, dtype=bool)
        return {
            "damage_events": int((m & dmg_m).sum()),
            "damage_total": int(cl_val[m & dmg_m].sum()) if cl.size else 0,
            "heal_events": int((m & heal_m).sum()),
            "hero_deaths": int((m & hero_death_m).sum()),
            "hero_kills": int((m & hero_kill_m).sum()),
            "creep_deaths": int((m & creep_death_m).sum()),
            "hero_creep_kills": int((m & hero_creep_kill_m).sum()),
            "ability_casts": int((m & ability_m & (cl_as >= 0)).sum()),
            "item_uses": int((m & item_m & (cl_as >= 0)).sum()),
            "gold_events": int((m & gold_m).sum()),
            "xp_events": int((m & xp_m).sum()),
        }

    summary = {
        "cl_type_counts": cl_type_counts,
        "damage": {
            "events": int(dmg_m.sum()),
            "total": int(cl_val[dmg_m].sum()),
            "mean": _round(float(cl_val[dmg_m].mean()) if dmg_m.any() else 0.0, 3),
            "max": int(cl_val[dmg_m].max()) if dmg_m.any() else 0,
            "by_attacker_slot": dmg_by_attacker,
            "by_target_slot": dmg_by_target,
            "damage_types": dmg_types,
        },
        "heal": {
            "events": int(heal_m.sum()),
            "total": int(heal_vals.sum()) if heal_vals.size else 0,
        },
        "kills": {
            "hero_deaths": int(hero_death_m.sum()),
            "hero_kills_by_hero": int(hero_kill_m.sum()),
            "creep_deaths": int(creep_death_m.sum()),
            "hero_creep_kills": int(hero_creep_kill_m.sum()),
            "creep_kills_by_slot": creep_kills_by_slot,
            "trace_cs_gains_by_slot": trace_cs_gains_by_slot,
            "trace_kills_by_slot": trace_kills_by_slot,
            "trace_deaths_by_slot": trace_deaths_by_slot,
            "events_sample": kill_events,
        },
        "casts": {
            "ability_events": int((ability_m & (cl_as >= 0)).sum()),
            "item_events": int((item_m & (cl_as >= 0)).sum()),
            "ability_by_slot": ability_by_slot,
            "item_by_slot": item_by_slot,
            "top_abilities": [
                {"name": k, "count": int(v)} for k, v in ability_names.most_common(12)
            ],
            "top_items": [
                {"name": k, "count": int(v)} for k, v in item_names.most_common(12)
            ],
        },
        "gold": {
            "events": int(gold_m.sum()),
            "total": int(cl_val[gold_m].sum()),
            "by_slot": gold_by_slot,
        },
        "xp": {
            "events": int(xp_m.sum()),
            "total": int(cl_val[xp_m].sum()),
            "by_slot": xp_by_slot,
        },
    }

    raw = tf.get("_raw") if isinstance(tf, dict) else None
    cast_timing = tf.get("cast_timing") if isinstance(tf, dict) else None

    # Fixed 300-tick (10 s) macro progression bins with GT vs TF residuals.
    macro_windows: List[Dict[str, Any]] = []
    bin_ticks = 300
    for i0 in range(0, n, bin_ticks):
        i1 = min(n, i0 + bin_ticks)
        if i1 <= i0:
            continue
        tick_lo = int(ticks[i0])
        tick_hi = int(ticks[i1 - 1]) + 1
        counts = _combat_counts(tick_lo, tick_hi)
        gt_res = _gt_resource_deltas(trace, i0, i1)
        blk: Dict[str, Any] = {
            "idx_start": int(i0),
            "idx_end": int(i1 - 1),
            "tick_start": tick_lo,
            "tick_end": int(ticks[i1 - 1]),
            "t0_sec": _round(float(trace.ticks["game_time_sec"][i0]), 3),
            "t1_sec": _round(float(trace.ticks["game_time_sec"][i1 - 1]), 3),
            "combat": counts,
            "gt_resource_delta": gt_res,
        }
        if raw is not None:
            idxa = raw["idx"]
            m = (idxa >= i0) & (idxa < i1)
            n_t = int(m.sum())
            blk["tf_hero_ticks"] = n_t
            for key in ("du", "dyaw", "dhp", "dmp", "dgold", "dxp", "dcs"):
                blk[f"tf_{key}"] = (
                    summarize(raw[key][m]) if n_t else summarize(np.array([]))
                )
            blk["tf_dpx"] = (
                summarize(raw["du"][m] / MAP_SCALE) if n_t else summarize(np.array([]))
            )
            c0 = int(raw["cast_order_n"][i0:i1].sum())
            cs = int(raw["cast_sim_n"][i0:i1].sum())
            cg = int(raw["cast_gt_n"][i0:i1].sum())
            blk["cast_timing"] = {
                "cast_orders": c0, "sim_accepted": cs, "gt_cd_started": cg,
            }
        macro_windows.append(blk)

    # Open-loop per-window cross-check.
    ol_crosscheck: List[Dict[str, Any]] = []
    for series_name, ol in (("short", ol_short), ("long", ol_long)):
        if ol is None:
            continue
        for w in ol["windows"]:
            i0 = int(w["start_idx"])
            i1 = min(n, i0 + int(w["ticks"]) + 1)
            tick_lo = int(ticks[i0])
            tick_hi = int(ticks[min(n - 1, i1 - 1)]) + 1
            counts = _combat_counts(tick_lo, tick_hi)
            gt_res = _gt_resource_deltas(trace, i0, i1)
            entry: Dict[str, Any] = {
                "series": series_name,
                "window": int(w["window"]),
                "start_idx": i0,
                "start_tick": int(w["start_tick"]),
                "end_tick": int(w["end_tick"]),
                "t0_sec": w["start_game_time_sec"],
                "ticks": int(w["ticks"]),
                "combat": counts,
                "gt_resource_delta": gt_res,
                "residual": {
                    "dpx": w["dpx"], "dhp": w["dhp"], "dmp": w["dmp"],
                    "dgold": w["dgold"], "dxp": w["dxp"], "dcs": w["dcs"],
                },
            }
            if raw is not None:
                idxa = raw["idx"]
                m = (idxa >= i0) & (idxa < i1)
                entry["cast_timing"] = {
                    "cast_orders": int(raw["cast_order_n"][i0:i1].sum()),
                    "sim_accepted": int(raw["cast_sim_n"][i0:i1].sum()),
                    "gt_cd_started": int(raw["cast_gt_n"][i0:i1].sum()),
                }
            ol_crosscheck.append(entry)

    return {
        "combat_log_summary": summary,
        "macro_windows": macro_windows,
        "open_loop_windows": ol_crosscheck,
        "cast_timing": cast_timing,
    }


# ---------------------------------------------------------------------------
# Multi-trace pooling & per-hero breakdown helpers
# ---------------------------------------------------------------------------

def _strip_raw(obj: Any) -> Any:
    if isinstance(obj, dict):
        return {k: _strip_raw(v) for k, v in obj.items() if not str(k).startswith("_raw")}
    if isinstance(obj, list):
        return [_strip_raw(v) for v in obj]
    return obj


def build_per_hero_breakdown(
    tf: Optional[Dict[str, Any]],
    ol_short: Optional[Dict[str, Any]],
    ol_long: Optional[Dict[str, Any]],
) -> Dict[str, Any]:
    out: Dict[str, Any] = {}
    if tf is not None:
        out["teacher_forced"] = [
            _per_hero_breakdown_entry(ph, "du_u") for ph in tf["per_hero"]
        ]
    if ol_short is not None:
        out["open_loop_short"] = [
            _per_hero_breakdown_entry(ph, "step_err_u") for ph in ol_short["per_hero"]
        ]
    if ol_long is not None:
        out["open_loop_long"] = [
            _per_hero_breakdown_entry(ph, "step_err_u") for ph in ol_long["per_hero"]
        ]
    return out


def pool_teacher_forced(results: Sequence[Optional[Dict[str, Any]]]) -> Optional[Dict[str, Any]]:
    raws = [r["_raw"] for r in results if r is not None and "_raw" in r]
    if not raws:
        return None
    cat = {k: np.concatenate([r[k] for r in raws]) for k in (
        "idx", "slot", "du", "dyaw", "dhp", "dmp", "dgold", "dxp", "dcs",
        "gt_step", "sim_step", "has_order",
    )}
    slots_a = cat["slot"]
    gt_step_a = cat["gt_step"]
    has_order_a = cat["has_order"]
    masks = {
        "all": np.ones(len(slots_a), dtype=bool),
        "moving": gt_step_a > 0.5,
        "stationary": gt_step_a <= 0.5,
        "order_change": has_order_a,
    }
    buckets: Dict[str, Any] = {}
    for bname, m in masks.items():
        n_b = int(m.sum())
        blk: Dict[str, Any] = {"n": n_b}
        for key in ("du", "dyaw", "dhp", "dmp", "dgold", "dxp", "dcs"):
            blk[key] = summarize(cat[key][m]) if n_b else summarize(np.array([]))
        blk["dpx"] = (
            summarize(cat["du"][m] / MAP_SCALE) if n_b else summarize(np.array([]))
        )
        if n_b:
            dpx_vals = cat["du"][m] / MAP_SCALE
            blk["subpixel_pct_lt_0_25"] = float((dpx_vals < 0.25).mean() * 100.0)
            blk["subpixel_pct_lt_0_5"] = float((dpx_vals < 0.5).mean() * 100.0)
            blk["subpixel_pct_lt_1_0"] = float((dpx_vals < 1.0).mean() * 100.0)
            blk["subpixel_pct_gt_1_0"] = float((dpx_vals > 1.0).mean() * 100.0)
        buckets[bname] = blk
    return {
        "n_traces": len(raws),
        "eligible_hero_ticks": int(len(slots_a)),
        "buckets": buckets,
    }


def pool_open_loop(results: Sequence[Optional[Dict[str, Any]]]) -> Optional[Dict[str, Any]]:
    raws = [r["_raw"] for r in results if r is not None and "_raw" in r]
    if not raws:
        return None
    cat = {k: np.concatenate([r[k] for r in raws]) for k in (
        "du", "dyaw", "dhp", "dmp", "dgold", "dxp", "dcs",
    )}
    tainted = np.concatenate([r["tainted"] for r in raws])
    clean_mask = ~tainted

    def _agg(mask: np.ndarray) -> Dict[str, Any]:
        def sm(key: str, scale: float = 1.0) -> Dict[str, Any]:
            if int(mask.sum()) == 0:
                return summarize(np.array([]))
            return summarize(cat[key][mask] / scale)
        return {
            "hero_ticks": int(mask.sum()),
            "du": sm("du"), "dpx": sm("du", MAP_SCALE), "dyaw": sm("dyaw"),
            "dhp": sm("dhp"), "dmp": sm("dmp"),
            "dgold": sm("dgold"), "dxp": sm("dxp"), "dcs": sm("dcs"),
        }

    clean = _agg(clean_mask)
    clean.update({
        "n_traces": len(raws),
        "tainted_hero_ticks": int((~clean_mask).sum()),
        "desync_events": int(sum(
            (r.get("aggregate") or {}).get("desync_events", 0)
            for r in results if r is not None
        )),
    })
    raw = _agg(np.ones(len(tainted), dtype=bool))
    raw["n_traces"] = len(raws)
    return {"n_traces": len(raws), "aggregate": clean, "aggregate_raw": raw}


# ---------------------------------------------------------------------------
# Ghost overlay export
# ---------------------------------------------------------------------------

def _ghost_window_probe(
    trace: D2RepTrace,
    engine: ParityEngine,
    mapper: OrderMapper,
    start_idx: int,
    num_frames: int,
) -> int:
    """Count simulated death/respawn desync events in a candidate window."""
    first = _initialise_env_for_window(trace, engine, start_idx, mapper)
    creep_map0 = {
        int(cr["ent_index"]): ci
        for ci, cr in enumerate(first.creeps[:D2_MAX_CREEPS])
    }
    bad = 0
    for k in range(num_frames - 1):
        idx = start_idx + k
        tick_rec = trace.tick_at(idx)
        env = engine.env_ptr.contents
        acts, _ = mapper.map_orders(tick_rec, env, creep_map0)
        pre_alive = [int(env.heroes[s].alive) for s in range(D2_MAX_HEROES)]
        pre_x = [float(env.heroes[s].x) for s in range(D2_MAX_HEROES)]
        pre_y = [float(env.heroes[s].y) for s in range(D2_MAX_HEROES)]
        engine.step(acts)
        env = engine.env_ptr.contents
        nxt = trace.heroes[idx + 1]
        for s in range(D2_MAX_HEROES):
            h = env.heroes[s]
            post_al = int(h.alive)
            if pre_alive[s] == 0 and post_al == 1:
                bad += 1
            if pre_alive[s] == 1 and post_al == 0:
                bad += 1
            if post_al != int(nxt[s]["alive"]):
                bad += 1
            if math.hypot(float(h.x) - pre_x[s], float(h.y) - pre_y[s]) > 2500.0:
                bad += 1
    return bad


def select_ghost_window_start(
    trace: D2RepTrace,
    engine: ParityEngine,
    mapper: OrderMapper,
    window_len: int = 900,
) -> int:
    """Pick the most order-dense clean post-horn laning window (no sim death
    respawn desync) for the ghost overlay sample."""
    n = trace.num_ticks
    min_idx = trace.game_time_zero_idx
    max_start = n - 1 - window_len
    if max_start < min_idx:
        return 0
    ticks = trace._order_ticks
    t0 = int(trace.ticks["tick"][0])
    counts = []
    for st in range(min_idx, max_start + 1, 50):
        lo = t0 + st
        hi = lo + window_len
        cnt = int(np.searchsorted(ticks, hi, side="left") -
                  np.searchsorted(ticks, lo, side="left"))
        counts.append((cnt, st))
    counts.sort(reverse=True)
    candidates: List[Tuple[int, int]] = []
    for cnt, st in counts:
        if all(abs(st - sel_st) >= 200 for _, sel_st in candidates):
            candidates.append((cnt, st))
        if len(candidates) >= 14:
            break
    for cnt, st in candidates:
        probe_mapper = OrderMapper(trace)
        bad = _ghost_window_probe(trace, engine, probe_mapper, st, window_len)
        if bad == 0:
            return st
    return candidates[0][1] if candidates else min_idx


def export_ghost_overlay(
    trace: D2RepTrace,
    engine: ParityEngine,
    mapper: OrderMapper,
    out_path: Path,
    *,
    start_idx: Optional[int] = None,
    num_frames: int = 900,
) -> Dict[str, Any]:
    n = trace.num_ticks
    if num_frames > n - 1:
        num_frames = n - 1
    if start_idx is None:
        start_idx = select_ghost_window_start(trace, engine, mapper, num_frames)
    start_idx = max(0, min(int(start_idx), n - 1 - num_frames))
    first = _initialise_env_for_window(trace, engine, start_idx, mapper)
    map_meta = _read_json_if_exists(DEFAULT_MAP_META) or DEFAULT_MAP_META_DICT
    scale = float(map_meta.get("scale", MAP_SCALE))

    hero_fields = ["x", "y", "z", "yaw", "hp", "max_hp", "mp", "max_mp",
                   "alive", "level", "cs", "gold"]
    delta_fields = ["dpx", "dhp", "dmp"]
    creep_fields = ["ent_index", "team", "is_ranged", "x", "y", "hp", "max_hp"]
    order_fields = ["slot", "cmd", "tx", "ty", "target_idx"]

    frames: List[Dict[str, Any]] = []
    last_du: List[float] = []
    # Frame 0: initial snapshot (sim identical to real after load).
    for k in range(num_frames):
        idx = start_idx + k
        tick_rec = trace.tick_at(idx)
        if k > 0:
            pass
        env = engine.env_ptr.contents
        real_heroes = []
        sim_heroes = []
        deltas = []
        for s in range(D2_MAX_HEROES):
            rh = tick_rec.heroes[s]
            sh = env.heroes[s]
            rx, ry = float(rh["x"]), float(rh["y"])
            sx, sy = float(sh.x), float(sh.y)
            du = math.hypot(sx - rx, sy - ry)
            last_du.append(du)
            real_heroes.append([
                round(rx, 2), round(ry, 2),
                round(float(rh["z"]) - Z_OFFSET, 1),
                round(float(rh["yaw_rad"]), 4),
                round(float(rh["hp"]), 1), round(float(rh["max_hp"]), 1),
                round(float(rh["mp"]), 1), round(float(rh["max_mp"]), 1),
                int(rh["alive"]), int(rh["level"]), int(rh["cs"]), int(rh["gold"]),
            ])
            sim_heroes.append([
                round(sx, 2), round(sy, 2), round(float(sh.z), 1),
                round(float(sh.yaw), 4),
                round(float(sh.hp), 1), round(float(sh.max_hp), 1),
                round(float(sh.mp), 1), round(float(sh.max_mp), 1),
                int(sh.alive), int(sh.level), int(sh.cs), int(sh.gold),
            ])
            deltas.append([
                round(du / scale, 4),
                round(abs(float(sh.hp) - float(rh["hp"])), 1),
                round(abs(float(sh.mp) - float(rh["mp"])), 1),
            ])
        creeps_out = []
        for cr in tick_rec.creeps:
            creeps_out.append([
                int(cr["ent_index"]),
                0 if int(cr["team"]) == 2 else 1,
                int(cr["is_ranged"]),
                round(float(cr["x"]), 1), round(float(cr["y"]), 1),
                round(float(cr["hp"]), 1), round(float(cr["max_hp"]), 0),
            ])
        # Orders at this tick mapped to compact D2Action tuples.
        env = engine.env_ptr.contents
        creep_map = {
            int(cr["ent_index"]): ci
            for ci, cr in enumerate(tick_rec.creeps[:D2_MAX_CREEPS])
        }
        orders_actions, _ = mapper.map_orders(tick_rec, env, creep_map)
        orders_out = [
            [int(s), int(a[0]), round(float(a[1]), 1), round(float(a[2]), 1), int(a[3])]
            for s, a in sorted(orders_actions.items())
        ]
        frames.append({
            "tick": int(tick_rec.tick),
            "t": round(float(tick_rec.game_time_sec), 4),
            "real": real_heroes,
            "sim": sim_heroes,
            "d": deltas,
            "orders": orders_out,
            "creeps": creeps_out,
        })
        # Step engine to next frame except after last frame.
        if k < num_frames - 1:
            engine.step(orders_actions)

    size_bytes = 0
    out_path.parent.mkdir(parents=True, exist_ok=True)
    doc = {
        "schema": "dota2.c.ghost_overlay.v1",
        "generated_by": "src/tools/verify_replay_parity.py",
        "match_id": trace.match_id,
        "tick_rate": trace.tick_rate,
        "num_frames": num_frames,
        "start_tick": int(trace.ticks["tick"][start_idx]),
        "end_tick": int(trace.ticks["tick"][start_idx + num_frames - 1]),
        "start_game_time_sec": round(float(trace.ticks["game_time_sec"][start_idx]), 3),
        "end_game_time_sec": round(float(trace.ticks["game_time_sec"][start_idx + num_frames - 1]), 3),
        "map": {
            "width": int(map_meta.get("width", 1024)),
            "height": int(map_meta.get("height", 1024)),
            "pos_x": float(map_meta.get("pos_x", -9472.0)),
            "pos_y": float(map_meta.get("pos_y", 9472.0)),
            "scale": scale,
        },
        "heroes": [
            {
                "slot": s,
                "hero_id": trace.hero_ids[s],
                "npc_name": "npc_dota_hero_" + trace.hero_names[s],
                "team": trace.hero_teams[s],
            }
            for s in range(D2_MAX_HEROES)
        ],
        "fields": {
            "hero": hero_fields,
            "delta": delta_fields,
            "creep": creep_fields,
            "order": order_fields,
            "order_cmd_names": {str(k): v for k, v in CMD_NAMES.items()},
        },
        "frames": frames,
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(doc, f, separators=(",", ":"))
    size_bytes = out_path.stat().st_size
    final_px = summarize([d / scale for d in last_du[-D2_MAX_HEROES:]]) if last_du else summarize(np.array([]))
    return {
        "path": str(out_path),
        "size_bytes": int(size_bytes),
        "num_frames": int(num_frames),
        "start_idx": int(start_idx),
        "start_tick": int(trace.ticks["tick"][start_idx]),
        "end_tick": int(trace.ticks["tick"][start_idx + num_frames - 1]),
        "start_game_time_sec": round(float(trace.ticks["game_time_sec"][start_idx]), 3),
        "end_game_time_sec": round(float(trace.ticks["game_time_sec"][start_idx + num_frames - 1]), 3),
        "final_frame_dpx": final_px,
        "schema": doc["schema"],
    }


# ---------------------------------------------------------------------------
# Movement-speed calibration audit (trace-only)
# ---------------------------------------------------------------------------

def compute_speed_audit(trace: D2RepTrace, engine: ParityEngine) -> Dict[str, Any]:
    n = trace.num_ticks
    H = trace.heroes
    x = H["x"].astype(np.float64)
    y = H["y"].astype(np.float64)
    dx = x[1:] - x[:-1]
    dy = y[1:] - y[:-1]
    ds = np.sqrt(dx * dx + dy * dy)
    alive = (H[:-1, :]["alive"] > 0) & (H[1:, :]["alive"] > 0)
    gt = trace.ticks["game_time_sec"][:-1].astype(np.float64)
    rows: List[Dict[str, Any]] = []
    for s in range(D2_MAX_HEROES):
        ms = float(H[0, s]["move_speed"])
        exp = ms / D2_TICK_HZ
        d = ds[:, s]
        ok = alive[:, s] & (d > 0.5) & (d <= TELEPORT_STEP_LIMIT_U)
        vals = d[ok]
        n_mv = int(vals.size)
        if n_mv:
            med = float(np.median(vals))
            p10 = float(np.percentile(vals, 10))
            p90 = float(np.percentile(vals, 90))
            ratio = med / exp if exp > 0 else 0.0
            # Cluster observed speeds (u/s, rounded to nearest 1 u/s)
            speed_round = np.round(vals * D2_TICK_HZ).astype(int)
            cnt = Counter(speed_round.tolist())
            top_modes = [
                (int(spd), int(c)) for spd, c in cnt.most_common(4)
            ]
            fast_105 = int((vals > 1.05 * exp).sum())
            fast_135 = int((vals > 1.35 * exp).sum())
            slow_095 = int((vals < 0.95 * exp).sum())
            vals_gt = gt[ok]
            pre_mask = vals_gt < 0.0
            m125 = np.abs(vals / exp - 1.25) <= 0.04
            m45 = np.abs(vals * D2_TICK_HZ - (ms + 45.0)) <= 2.5
            mode_125 = int(m125.sum())
            mode_plus45 = int(m45.sum())
            mode_125_pre = int((m125 & pre_mask).sum())
            mode_125_post = int((m125 & ~pre_mask).sum())
            mode_plus45_pre = int((m45 & pre_mask).sum())
            mode_plus45_post = int((m45 & ~pre_mask).sum())
        else:
            med = p10 = p90 = ratio = 0.0
            top_modes = []
            fast_105 = fast_135 = slow_095 = mode_125 = mode_plus45 = 0
            mode_125_pre = mode_125_post = mode_plus45_pre = mode_plus45_post = 0
        # Observed yaw turn per tick vs engine turn-rate model
        yaw = H[:, s]["yaw_rad"].astype(np.float64)
        dyaw = np.degrees(np.abs(np.angle(np.exp(1j * np.diff(yaw)))))
        dyaw_alive = dyaw[alive[:, s]] if alive[:, s].any() else dyaw
        nonzero = dyaw_alive[dyaw_alive > 0.5]
        yaw_max = float(nonzero.max()) if nonzero.size else 0.0
        yaw_p99 = float(np.percentile(nonzero, 99)) if nonzero.size else 0.0
        turn_rate = float(engine.hero_turn_rate[s])
        engine_max_turn_tick = turn_rate * (D2_TICK_HZ / 33.3333333333)  # * (1/30)/0.03
        engine_max_turn_deg = math.degrees(turn_rate * (D2_DT / 0.03))
        rows.append({
            "slot": s,
            "hero": trace.hero_names[s],
            "move_speed": ms,
            "expected_step": _round(exp, 4),
            "moving_ticks": n_mv,
            "real_median_step": _round(med, 4),
            "ratio": _round(ratio, 4),
            "inferred_speed": _round(med * D2_TICK_HZ, 2),
            "delta_u_s": _round(med * D2_TICK_HZ - ms, 2),
            "step_p10": _round(p10, 3),
            "step_p90": _round(p90, 3),
            "top_mode_speeds": top_modes,
            "fast_ticks_gt_1_05x": fast_105,
            "leap_ticks_gt_1_35x": fast_135,
            "slow_ticks_lt_0_95x": slow_095,
            "mode_1_25x_ticks": mode_125,
            "mode_plus45_ticks": mode_plus45,
            "mode_1_25x_pre_horn_ticks": mode_125_pre,
            "mode_1_25x_post_horn_ticks": mode_125_post,
            "mode_plus45_pre_horn_ticks": mode_plus45_pre,
            "mode_plus45_post_horn_ticks": mode_plus45_post,
            "engine_turn_rate": _round(turn_rate, 3),
            "engine_max_turn_deg_per_tick": _round(engine_max_turn_deg, 2),
            "trace_yaw_nonzero_max_deg": _round(yaw_max, 2),
            "trace_yaw_nonzero_p99_deg": _round(yaw_p99, 2),
        })
    # Trace-wide regen stats for resource finding.
    hp = H["hp"].astype(np.float64)
    mp = H["mp"].astype(np.float64)
    dhp = np.diff(hp, axis=0)
    dmp = np.diff(mp, axis=0)
    alive_pairs = alive
    hp_up = dhp[alive_pairs]
    mp_up = dmp[alive_pairs]
    speed_summary = {
        "heroes": rows,
        "overall_median_ratio": _round(float(np.median([r["ratio"] for r in rows])), 4),
        "total_mode_1_25x_ticks": int(sum(r["mode_1_25x_ticks"] for r in rows)),
        "total_mode_1_25x_pre_horn_ticks": int(sum(r["mode_1_25x_pre_horn_ticks"] for r in rows)),
        "total_mode_1_25x_post_horn_ticks": int(sum(r["mode_1_25x_post_horn_ticks"] for r in rows)),
        "total_mode_plus45_ticks": int(sum(r["mode_plus45_ticks"] for r in rows)),
        "total_mode_plus45_pre_horn_ticks": int(sum(r["mode_plus45_pre_horn_ticks"] for r in rows)),
        "total_mode_plus45_post_horn_ticks": int(sum(r["mode_plus45_post_horn_ticks"] for r in rows)),
        "total_leap_ticks": int(sum(r["leap_ticks_gt_1_35x"] for r in rows)),
        "trace_regen": {
            "hp_positive_ticks": int((hp_up > 0).sum()),
            "hp_positive_median": _round(float(np.median(hp_up[hp_up > 0])) if (hp_up > 0).any() else 0.0, 4),
            "hp_zero_frac": _round(float((hp_up == 0).mean()), 4),
            "mp_positive_ticks": int((mp_up > 0).sum()),
            "mp_positive_median": _round(float(np.median(mp_up[mp_up > 0])) if (mp_up > 0).any() else 0.0, 4),
            "mp_zero_frac": _round(float((mp_up == 0).mean()), 4),
        },
    }
    return speed_summary


# ---------------------------------------------------------------------------
# Gate evaluation
# ---------------------------------------------------------------------------

def evaluate_gates(
    trace: D2RepTrace,
    tf: Optional[Dict[str, Any]],
    ol_short: Optional[Dict[str, Any]],
    ol_long: Optional[Dict[str, Any]],
) -> List[Dict[str, Any]]:
    gates: List[Dict[str, Any]] = []

    def add(name: str, threshold: float, unit: str, measured: Optional[float],
            op: str = "<=") -> None:
        if measured is None:
            status = "SKIP"
        elif op == "<=":
            status = "PASS" if measured <= threshold + 1e-9 else "FAIL"
        else:
            status = "PASS" if measured >= threshold - 1e-9 else "FAIL"
        gates.append({
            "name": name, "threshold": threshold, "op": op, "unit": unit,
            "measured": _round(measured, 4) if measured is not None else None,
            "status": status,
        })

    add("loader_load_ms", 200.0, "ms", trace.load_time_ms)
    if tf is not None:
        b = tf["buckets"]["all"]
        add("teacher_forced_median_dpx", 0.5, "px", b["dpx"]["median"])
        add("teacher_forced_p95_dpx", 1.0, "px", b["dpx"]["p95"])
        add("teacher_forced_median_dyaw", 3.0, "deg", b["dyaw"]["median"])
    if ol_short is not None:
        agg = ol_short["aggregate"]
        add("open_loop_3s_clean_median_dpx", 0.5, "px", agg["dpx"]["median"])
        add("open_loop_3s_clean_p95_dpx", 1.0, "px", agg["dpx"]["p95"])
    if ol_long is not None:
        agg = ol_long["aggregate"]
        add("open_loop_10s_clean_median_dpx", 0.5, "px", agg["dpx"]["median"])
        add("open_loop_10s_clean_p95_dpx", 1.0, "px", agg["dpx"]["p95"])
    return gates


# ---------------------------------------------------------------------------
# Markdown report builder
# ---------------------------------------------------------------------------

def _table(headers: Sequence[str], aligns: Sequence[str], rows: Sequence[Sequence[str]]) -> List[str]:
    out = ["| " + " | ".join(headers) + " |",
           "|" + "|".join(aligns) + "|"]
    for r in rows:
        out.append("| " + " | ".join(str(c) for c in r) + " |")
    return out


def _stat_cells(summary: Dict[str, Optional[float]], nd: int, px: bool = False) -> List[str]:
    keys = ["median", "mean", "p95", "p99", "max"]
    return [_fmt(summary.get(k), nd) for k in keys]


def build_report(
    *,
    trace: D2RepTrace,
    engine: ParityEngine,
    mapper: OrderMapper,
    map_meta: Dict[str, Any],
    tf: Optional[Dict[str, Any]],
    ol_short: Optional[Dict[str, Any]],
    ol_long: Optional[Dict[str, Any]],
    speed_audit: Dict[str, Any],
    ghost: Optional[Dict[str, Any]],
    gates: List[Dict[str, Any]],
    combat_audit: Optional[Dict[str, Any]] = None,
) -> str:
    L: List[str] = []
    scale = float(map_meta.get("scale", MAP_SCALE))
    L.append("# 30 Hz Tick-by-Tick Replay Parity Report — Match 9145684445")
    L.append("")
    L.append("Generated by `python3 src/tools/verify_replay_parity.py` for Patch 7.42.")
    L.append("")
    L.append("## 1. Inputs & Setup")
    L.append("")
    L.append(f"- **Trace:** `{trace.path.relative_to(REPO_ROOT) if trace.path.is_relative_to(REPO_ROOT) else trace.path}` "
             f"({trace.path.stat().st_size / 1e6:.2f} MB, match `{trace.match_id}`)")
    L.append(f"- **Timeline:** {trace.num_ticks:,} ticks @ {trace.tick_rate:.1f} Hz, raw ticks "
             f"{int(trace.ticks['tick'][0])}–{int(trace.ticks['tick'][-1])}, game time "
             f"{float(trace.ticks['game_time_sec'][0]):.3f} s .. {float(trace.ticks['game_time_sec'][-1]):.3f} s")
    L.append(f"- **Trace contents:** {trace.num_orders:,} orders ({sum(1 for s in trace.orders['slot'] if 0 <= int(s) < 10):,} with valid hero slot), "
             f"{trace.num_combat_events:,} combat-log entries, {trace.num_creeps:,} creep samples (max "
             f"{int(trace.ticks['creep_count'].max())}/tick; extractor cap 96)")
    L.append(f"- **Engine:** `build/libdota2_cpu.so`, map `build/dota_742.d2map`; 1-env `D2_MODE_5V5` batch "
             f"with lineup `{trace.hero_ids}`; steps via `d2_step_batch(batch, actions, 1)` at exact 30 Hz.")
    L.append(f"- **Map projection:** {int(map_meta.get('width', 1024))}×{int(map_meta.get('height', 1024))}, "
             f"`pos_x={map_meta.get('pos_x', -9472.0)}`, `pos_y={map_meta.get('pos_y', 9472.0)}`, "
             f"`1 px = {scale:.1f} u`; **`Δpx = Δpos_u / {scale:.1f}`**.")
    L.append(f"- **Loader benchmark (`D2RepTrace`, mmap + numpy):** **{trace.load_time_ms:.2f} ms** "
             f"(budget < 200 ms).")
    L.append("- **z normalization:** `.d2rep` hero `z` stores `cellZ*128+vecZ` (~16384 + terrain elevation); "
             "`load_snapshot` subtracts 16384 so `D2Hero.z` matches engine terrain elevation `map_z`.")
    L.append("")
    hero_rows = []
    for s in range(D2_MAX_HEROES):
        hero_rows.append([
            s, trace.hero_names[s], trace.hero_ids[s],
            "Radiant" if trace.hero_teams[s] == 0 else "Dire",
            int(trace.heroes_meta[s].get("ent_index", -1)),
        ])
    L.extend(_table(
        ["Slot", "Hero", "hero_id", "Team", "ent_index"],
        ["---:", "---", "---:", "---", "---:"],
        hero_rows,
    ))
    L.append("")
    L.append("### Order mapping (`OrderRecord.order_type` → `D2Action`)")
    L.append("")
    type_map_desc = {
        1: "`D2_CMD_MOVE` (tx,ty)",
        2: "`D2_CMD_MOVE` to target entity pos",
        3: "`D2_CMD_MOVE` (attack-move approximation)",
        4: "`D2_CMD_ATTACK_HERO/CREEP` target_idx",
        5: "`D2_CMD_CAST_Q..R` at (tx,ty)",
        6: "`D2_CMD_CAST_Q..R` target_idx (+ anchored tx,ty)",
        8: "`D2_CMD_CAST_Q..R` self-anchored",
        10: "`D2_CMD_STOP`",
        21: "`D2_CMD_STOP`",
        24: "`D2_CMD_BUYBACK`",
    }
    ord_rows = []
    for ot, cnt in sorted(trace.raw_order_type_counts.items(), key=lambda kv: -kv[1]):
        name = ORDER_TYPE_NAMES.get(ot, f"TYPE_{ot}")
        desc = type_map_desc.get(ot, "skipped (no engine semantics)")
        ord_rows.append([ot, name, f"{cnt:,}", desc])
    L.extend(_table(
        ["order_type", "Name", "Raw count", "Engine mapping"],
        ["---:", "---", "---:", "---"],
        ord_rows,
    ))
    mc = mapper.counts
    L.append("")
    L.append(f"Runtime mapping totals: **{mc['mapped']:,} mapped** order events; "
             f"skipped: slot_invalid={mc['slot_invalid']:,}, queue_skipped={mc['queue_skipped']:,}, "
             f"unmapped_type={mc['unmapped_type']:,}, ability_slot_invalid={mc['ability_slot_invalid']:,}, "
             f"target_unresolved={mc['target_unresolved']:,}. Multiple orders for one hero in the same tick "
             f"collapse to the last mapped order for the single 30 Hz step.")
    L.append("")

    # ---- Teacher-forced section -----------------------------------------
    if tf is not None:
        L.append("## 2. Teacher-Forced 1-Tick Residual Audit (`--mode teacher-forced`, stride="
                 f"{tf['stride']})")
        L.append("")
        L.append(f"- At every trace tick `t`: sync full ground-truth snapshot (heroes, towers, creeps, Roshan, "
                 f"cooldowns; persistent move/attack/cast state), inject tick-`t` player orders, step **1 tick** "
                 f"(`action_repeat=1`), compare against ground truth at `t+1`.")
        L.append(f"- Evaluated **{tf['eligible_hero_ticks']:,} eligible hero-ticks** across "
                 f"{tf['evaluated_ticks']:,} tick pairs (of {tf['tick_pairs'] * D2_MAX_HEROES:,} max); "
                 f"excluded dead-in-either-tick={tf['excluded_dead_hero_ticks']:,}, "
                 f"teleport/interpolation smear (`gt_step > {DEAD_OR_TELEPORT_EXCLUDE:.0f} u`)="
                 f"{tf['excluded_teleport_hero_ticks']:,}; mapped action steps={tf['mapped_action_steps']:,}; "
                 f"elapsed {tf['elapsed_sec']:.2f} s.")
        L.append("")
        L.append("### 2.1 Position & facing residuals (median / mean / p95 / p99 / max)")
        L.append("")
        rows = []
        for bname in ("all", "moving", "stationary", "order_change"):
            b = tf["buckets"][bname]
            du = b["du"]
            dpx = b["dpx"]
            yaw = b["dyaw"]
            rows.append([
                bname, f"{b['n']:,}",
                _fmt(du["median"], 3), _fmt(du["mean"], 3), _fmt(du["p95"], 3),
                _fmt(du["p99"], 3), _fmt(du["max"], 3),
                _fmt(dpx["median"], 4), _fmt(dpx["mean"], 4), _fmt(dpx["p95"], 4),
                _fmt(dpx["p99"], 4), _fmt(dpx["max"], 4),
                _fmt(yaw["median"], 2), _fmt(yaw["p95"], 2), _fmt(yaw["p99"], 2),
            ])
        L.extend(_table(
            ["Bucket", "Hero-ticks", "Δpos_u med", "mean", "p95", "p99", "max",
             "Δpx med", "mean", "p95", "p99", "max", "Δyaw° med", "p95", "p99"],
            ["---", "---:", "---:", "---:", "---:", "---:", "---:", "---:", "---:", "---:", "---:", "---:", "---:", "---:", "---:"],
            rows,
        ))
        L.append("")
        L.append("Sub-pixel rates (teacher-forced): "
                 + "; ".join(
                     f"**{b}** Δpx<0.25: {tf['buckets'][b].get('subpixel_pct_lt_0_25', 0.0):.1f}%, "
                     f"<0.5: {tf['buckets'][b].get('subpixel_pct_lt_0_5', 0.0):.1f}%, "
                     f"<1.0: {tf['buckets'][b].get('subpixel_pct_lt_1_0', 0.0):.1f}%"
                     for b in ("all", "moving", "stationary", "order_change")
                 ) + ".")
        L.append("")
        L.append("### 2.2 Resource & progression residuals")
        L.append("")
        rows = []
        for bname in ("all", "moving", "stationary", "order_change"):
            b = tf["buckets"][bname]
            row = [bname]
            for key in ("dhp", "dmp", "dgold", "dxp", "dcs"):
                s = b[key]
                row.extend([_fmt(s["median"], 2), _fmt(s["mean"], 3), _fmt(s["p95"], 2), _fmt(s["max"], 2)])
            rows.append(row)
        L.extend(_table(
            ["Bucket",
             "ΔHP med", "mean", "p95", "max",
             "ΔMP med", "mean", "p95", "max",
             "Δgold med", "mean", "p95", "max",
             "ΔXP med", "mean", "p95", "max",
             "ΔCS med", "mean", "p95", "max"],
            ["---"] + ["---:"] * 20,
            rows,
        ))
        L.append("")
        L.append("### 2.3 Per-Hero Parity Breakdown — teacher-forced (all 10 slots)")
        L.append("")
        rows = []
        for ph in tf["per_hero"]:
            dom = ph.get("dominant_cause") or "n/a"
            if ph.get("dominant_cause_share_pct") is not None:
                dom = f"{dom} ({_fmt(ph['dominant_cause_share_pct'], 1)}%)"
            rows.append([
                ph["slot"], ph["hero"], f"{ph['n']:,}",
                _fmt(ph["dpx"]["median"], 4), _fmt(ph["dpx"]["p95"], 4),
                _fmt(ph["dpx"]["max"], 4),
                _fmt(ph["dyaw"]["median"], 2), _fmt(ph["dyaw"]["p95"], 2),
                _fmt(ph["dyaw"]["max"], 2),
                _fmt(ph["dhp"]["median"], 2), _fmt(ph["dhp"]["p95"], 2),
                _fmt(ph["dhp"]["max"], 2),
                _fmt(ph["dmp"]["p95"], 2),
                _fmt(ph["dgold"]["max"], 2), _fmt(ph["dxp"]["max"], 2),
                dom,
            ])
        L.extend(_table(
            ["Slot", "Hero", "Hero-ticks", "Δpx med", "p95", "max",
             "Δyaw° med", "p95", "max", "ΔHP med", "p95", "max",
             "ΔMP p95", "ΔGold max", "ΔXP max", "Dominant cause"],
            ["---:", "---", "---:", "---:", "---:", "---:", "---:", "---:", "---:",
             "---:", "---:", "---:", "---:", "---:", "---:", "---"],
            rows,
        ))
        L.append("")

    # ---- Open-loop section ----------------------------------------------
    for title, ol in (
        ("3. Open-Loop 30 Hz Rollouts — 3.0 s windows (90 ticks × "
         f"{ol_short['n_windows'] if ol_short else 0})", ol_short),
        ("4. Open-Loop 30 Hz Rollouts — 10.0 s windows (300 ticks × "
         f"{ol_long['n_windows'] if ol_long else 0})", ol_long),
    ):
        if ol is None:
            continue
        if title.startswith("3."):
            L.append("## 3. Open-Loop 30 Hz Rollout Windows (`--mode open-loop`)")
            L.append("")
            L.append("- Each window is initialised **once** from the ground-truth trace snapshot at its start tick "
                     "(heroes, towers, creeps, Roshan, cooldowns + last active pre-window move/attack order) and then "
                     "driven strictly by real tick-`t` `.dem` player orders at 30 Hz (`action_repeat=1`) with **no "
                     "state resync**. Windows start on/after game time 0 s and are evenly spaced across the laning trace.")
            L.append("- Exclusions: dead-in-either-tick, trace step > 50 u teleport/blink smear, and **clean-movement "
                     "exclusion** of engine hero death/respawn desync (once an engine hero dies/respawns differently "
                     "from the trace, that hero's remaining ticks in the window are reported in raw aggregates and "
                     "§5.4, not in clean physics metrics). Engine creep wave spawns align to the real 30 s wave clock; "
                     "camp auto-spawns are disabled.")
            L.append("")
            L.append(f"### 3.1 Per-window — {ol['window_len_ticks']} ticks = {ol['window_len_ticks']/D2_TICK_HZ:.1f} s")
        else:
            L.append("")
            L.append(f"### 4.1 Per-window — {ol['window_len_ticks']} ticks = {ol['window_len_ticks']/D2_TICK_HZ:.1f} s")
        L.append("")
        rows = []
        for w in ol["windows"]:
            rows.append([
                w["window"], w["start_tick"], _fmt(w["start_game_time_sec"], 2),
                f"{w['clean_hero_ticks']:,}",
                _fmt(w["dpx"]["median"], 3), _fmt(w["dpx"]["p95"], 3), _fmt(w["dpx"]["max"], 3),
                _fmt(w["dpx_raw"]["p95"], 2), _fmt(w["dpx_raw"]["max"], 2),
                _fmt(w["du"]["median"], 2), _fmt(w["du"]["p95"], 2),
                _fmt(w["dyaw"]["median"], 2), _fmt(w["dyaw"]["p95"], 2),
                _fmt(w["dhp"]["p95"], 2), _fmt(w["dmp"]["p95"], 2),
                w["desync_events"],
            ])
        agg = ol["aggregate"]
        raw = ol["aggregate_raw"]
        rows.append([
            "**aggregate (clean)**", "-", "-", f"{agg['hero_ticks']:,}",
            f"**{_fmt(agg['dpx']['median'], 3)}**", f"**{_fmt(agg['dpx']['p95'], 3)}**",
            f"**{_fmt(agg['dpx']['max'], 3)}**",
            f"**{_fmt(raw['dpx']['p95'], 2)}**", f"**{_fmt(raw['dpx']['max'], 2)}**",
            f"**{_fmt(agg['du']['median'], 2)}**", f"**{_fmt(agg['du']['p95'], 2)}**",
            f"**{_fmt(agg['dyaw']['median'], 2)}**", f"**{_fmt(agg['dyaw']['p95'], 2)}**",
            f"**{_fmt(agg['dhp']['p95'], 2)}**", f"**{_fmt(agg['dmp']['p95'], 2)}**",
            f"**{agg['desync_events']}**",
        ])
        L.extend(_table(
            ["#", "Start tick", "t0 (s)", "Clean ticks",
             "Δpx med", "p95", "max",
             "Raw Δpx p95", "Raw max",
             "Δpos_u med", "p95", "Δyaw° med", "p95", "ΔHP p95", "ΔMP p95", "Desync"],
            ["---:", "---:", "---:", "---:"] + ["---:"] * 12,
            rows,
        ))
        L.append("")
        L.append(f"Raw aggregate including engine death/respawn-desync ticks ({raw['hero_ticks'] - agg['hero_ticks']:,} "
                 f"tainted hero-ticks): Δpx median {_fmt(raw['dpx']['median'], 3)}, p95 {_fmt(raw['dpx']['p95'], 3)}, "
                 f"max {_fmt(raw['dpx']['max'], 3)}; ΔHP p95 {_fmt(raw['dhp']['p95'], 2)}; "
                 f"ΔMP p95 {_fmt(raw['dmp']['p95'], 2)}.")
        L.append("")
        # Per-hero aggregate table (all 10 hero slots).
        L.append(f"#### Per-Hero Parity Breakdown — open-loop {ol['window_len_ticks']} ticks (all 10 slots)")
        L.append("")
        rows = []
        for ph in ol["per_hero"]:
            dom = ph.get("dominant_cause") or "n/a"
            if ph.get("dominant_cause_share_pct") is not None:
                dom = f"{dom} ({_fmt(ph['dominant_cause_share_pct'], 1)}%)"
            rows.append([
                ph["slot"], ph["hero"], f"{ph['n']:,}",
                _fmt(ph["dpx"]["median"], 3), _fmt(ph["dpx"]["p95"], 3),
                _fmt(ph["dpx"]["max"], 3),
                _fmt(ph["dyaw"]["median"], 2), _fmt(ph["dyaw"]["p95"], 2),
                _fmt(ph["dyaw"]["max"], 2),
                _fmt(ph["dhp"]["median"], 2), _fmt(ph["dhp"]["p95"], 2),
                _fmt(ph["dhp"]["max"], 2),
                _fmt(ph["dmp"]["p95"], 2),
                _fmt(ph["du"]["p95"], 2),
                dom,
            ])
        L.extend(_table(
            ["Slot", "Hero", "Clean hero-ticks", "Δpx med", "p95", "max",
             "Δyaw° med", "p95", "max", "ΔHP med", "p95", "max",
             "ΔMP p95", "Δpos_u p95", "Dominant cause"],
            ["---:", "---", "---:", "---:", "---:", "---:", "---:", "---:", "---:",
             "---:", "---:", "---:", "---:", "---:", "---"],
            rows,
        ))
        L.append("")
        if title.startswith("4."):
            L.append("### 4.2 Divergence growth on 10 s windows (clean)")
            L.append("")
            rows = []
            for g in ol["growth"]:
                rows.append([
                    _fmt(g["elapsed_sec"], 2), g["k"], f"{g['hero_ticks']:,}",
                    _fmt(g["dpx"]["median"], 3), _fmt(g["dpx"]["p95"], 3), _fmt(g["dpx"]["max"], 3),
                    _fmt(g["du"]["median"], 2), _fmt(g["du"]["p95"], 2),
                ])
            L.extend(_table(
                ["Elapsed (s)", "Tick k", "Hero-ticks",
                 "Δpx med", "p95", "max", "Δpos_u med", "p95"],
                ["---:", "---:", "---:", "---:", "---:", "---:", "---:", "---:"],
                rows,
            ))
            L.append("")
    # ---- Divergence causes ----------------------------------------------
    L.append("## 5. Top Divergence Causes (exact tick & hero)")
    L.append("")
    if ol_short is not None or ol_long is not None:
        # Combine clean cause totals across 3s + 10s windows for ranking.
        combined: Dict[str, Dict[str, Any]] = {}
        total_err = 0.0
        for ol in (ol_short, ol_long):
            if ol is None:
                continue
            for c in ol["causes"]:
                rec = combined.setdefault(c["cause"], {
                    "hero_ticks": 0, "total_step_err_u": 0.0, "worst_event": None,
                })
                rec["hero_ticks"] += c["hero_ticks"]
                rec["total_step_err_u"] += c["total_step_err_u"]
                total_err += c["total_step_err_u"]
                w = c.get("worst_event")
                if w is not None:
                    cur = rec["worst_event"]
                    if cur is None or w["step_err_u"] > cur["step_err_u"]:
                        rec["worst_event"] = w
        combined_phys = {k: v for k, v in combined.items()
                         if k not in ("small_residual", "stationary_match")}
        total_err = sum(v["total_step_err_u"] for v in combined_phys.values())
        ranked = sorted(combined_phys.items(), key=lambda kv: -kv[1]["total_step_err_u"])
        L.append("### 5.1 Top 5 movement-physics divergence causes")
        L.append("")
        L.append("Ranked by summed per-tick open-loop step error `‖Δsim_step − Δgt_step‖` across all "
                 "clean (non-desync) 3 s + 10 s window hero-ticks. Isolates where divergence is injected; "
                 "cumulative window error is in §3–§4.")
        L.append("")
        rows = []
        for rank, (name, rec) in enumerate(ranked[:5], 1):
            w = rec["worst_event"] or {}
            ex = (f"tick {w.get('tick', 'n/a')} · {w.get('hero', 'n/a')} · "
                  f"{_fmt(w.get('step_err_u'), 2)} u") if w else "-"
            rows.append([
                rank, name, f"{rec['hero_ticks']:,}",
                f"{rec['total_step_err_u']:.1f}",
                f"{rec['total_step_err_u'] / max(1, rec['hero_ticks']):.2f}",
                f"{100.0 * rec['total_step_err_u'] / max(1e-9, total_err):.1f}%",
                ex,
            ])
        L.extend(_table(
            ["#", "Cause", "Hero-ticks", "Total step err (u)",
             "Mean (u)", "Share", "Worst example (tick · hero · error)"],
            ["---:", "---", "---:", "---:", "---:", "---:", "---"],
            rows,
        ))
        if len(ranked) > 5:
            L.append("")
            L.append("Next-ranked causes: " + ", ".join(
                f"{name} ({rec['hero_ticks']:,} ticks, {rec['total_step_err_u']:.0f} u)"
                for name, rec in ranked[5:8]
            ) + ".")
        L.append("")
        L.append("### 5.2 Detailed cause sub-breakdown (open-loop, clean)")
        L.append("")
        sub_tot: Dict[str, Dict[str, Any]] = {}
        for ol in (ol_short, ol_long):
            if ol is None:
                continue
            for sc in ol["subcauses"]:
                rec = sub_tot.setdefault(sc["subcause"], {
                    "primary": sc["primary_cause"], "hero_ticks": 0,
                    "total_step_err_u": 0.0, "worst_event": None,
                })
                rec["hero_ticks"] += sc["hero_ticks"]
                rec["total_step_err_u"] += sc["total_step_err_u"]
                w = sc.get("worst_event")
                if w is not None:
                    cur = rec["worst_event"]
                    if cur is None or w["step_err_u"] > cur["step_err_u"]:
                        rec["worst_event"] = w
        rows = []
        for name, rec in sorted(sub_tot.items(), key=lambda kv: -kv[1]["total_step_err_u"])[:12]:
            w = rec["worst_event"] or {}
            ex = (f"tick {w.get('tick', 'n/a')} · {w.get('hero', 'n/a')}") if w else "-"
            rows.append([
                name, rec["primary"], f"{rec['hero_ticks']:,}",
                f"{rec['total_step_err_u']:.1f}",
                f"{rec['total_step_err_u'] / max(1, rec['hero_ticks']):.2f}",
                ex,
                _order_desc(w.get("order_type"), None) if w else "-",
            ])
        L.extend(_table(
            ["Subcause", "Primary", "Hero-ticks", "Total err (u)", "Mean (u)",
             "Worst (tick · hero)", "Order at worst"],
            ["---", "---", "---:", "---:", "---:", "---", "---"],
            rows,
        ))
        L.append("")
        top_events = []
        for ol in (ol_short, ol_long):
            if ol is not None:
                top_events.extend(ol["top_events"])
        top_events.sort(key=lambda e: -e.get("step_err_u", 0.0))
        L.append("### 5.3 Worst individual clean open-loop step-error events")
        L.append("")
        rows = []
        for e in top_events[:12]:
            rows.append([
                e["tick"], e["hero"], e["cause"], e["subcause"],
                _fmt(e.get("step_err_u"), 2), _fmt(e.get("du_u"), 2), _fmt(e.get("dpx"), 3),
                _fmt(e.get("gt_step_u"), 2), _fmt(e.get("sim_step_u"), 2),
                _fmt(e.get("yaw_to_target_deg"), 1),
                e.get("order_desc", "-"),
            ])
        L.extend(_table(
            ["Tick", "Hero", "Cause", "Subcause", "Step err u", "Δpos u", "Δpx",
             "GT step", "Sim step", "yaw→tgt°", "Order"],
            ["---:", "---", "---", "---", "---:", "---:", "---:", "---:", "---:", "---:", "---"],
            rows,
        ))
        L.append("")
        # Death / respawn desync events
        desync_events = []
        for ol in (ol_short, ol_long):
            if ol is not None:
                desync_events.extend(ol.get("desync_events", []))
        desync_events.sort(key=lambda e: -e.get("du_u", 0.0))
        L.append("### 5.4 Out-of-band state desync (engine death/respawn & GT blink/teleport mismatch, excluded from clean move stats)")
        L.append("")
        if desync_events:
            rows = []
            for e in desync_events[:10]:
                rows.append([
                    e["tick"], e["hero"], e["subcause"],
                    f"{e['window_start_tick']}",
                    _fmt(e.get("du_u"), 1), _fmt(e.get("dpx"), 2),
                    _fmt(e.get("gt_hp"), 1), _fmt(e.get("sim_hp"), 1),
                ])
            L.extend(_table(
                ["Tick", "Hero", "Desync", "Window start tick", "Δpos u", "Δpx",
                 "GT HP", "Sim HP"],
                ["---:", "---", "---", "---:", "---:", "---:", "---:", "---:"],
                rows,
            ))
            L.append("")
            L.append("Engine heroes can die/respawn at the fountain on a different tick than ground truth "
                     "(wrong combat damage/regen cadence), or ground-truth blink/teleport jumps are not reproduced "
                     "by the engine; both leave a large constant Δpos offset. These hero-ticks are counted "
                     "separately and excluded from clean movement-physics parity metrics.")
        else:
            L.append("No out-of-band death/respawn or teleport desync events occurred in the selected windows.")
        L.append("")
        # Resource divergence examples
        L.append("### 5.5 Resource drift & regen cause")
        L.append("")
        L.append("The engine's hero timer tick has no passive HP/MP regeneration, while the trace HP/MP "
                 "increments over time; creep/tower/ability damage cadence also differs. "
                 f"Trace-wide alive-tick HP increments: median {_fmt(speed_audit['trace_regen']['hp_positive_median'], 2)} "
                 f"(positive on {speed_audit['trace_regen']['hp_positive_ticks']:,} hero-ticks, zero on "
                 f"{100.0 * speed_audit['trace_regen']['hp_zero_frac']:.1f}% of alive hero-ticks); "
                 f"MP median increment {_fmt(speed_audit['trace_regen']['mp_positive_median'], 2)}.")
        ex_events = []
        if ol_long is not None:
            ex_events = list(ol_long.get("regen_examples", []))
        if not ex_events and ol_short is not None:
            ex_events = list(ol_short.get("regen_examples", []))
        rows = []
        for e in ex_events[:5]:
            rows.append([
                e["tick"], e["hero"], _fmt(e.get("gt_hp"), 1), _fmt(e.get("sim_hp"), 1),
                _fmt(e.get("dhp"), 1), _fmt(e.get("dmp"), 1), _fmt(e.get("du_u"), 2),
            ])
        if rows:
            L.extend(_table(
                ["Tick", "Hero", "GT HP", "Sim HP", "ΔHP", "ΔMP", "Δpos u"],
                ["---:", "---", "---:", "---:", "---:", "---:", "---:"],
                rows,
            ))
        else:
            L.append("No clean stationary regen example was sampled in the selected windows.")
        L.append("")

    if tf is not None:
        L.append("### 5.6 Teacher-forced cause breakdown (all ticks)")
        L.append("")
        rows = []
        for c in tf["causes"]:
            w = c.get("worst_event") or {}
            rows.append([
                c["cause"], f"{c['hero_ticks']:,}", f"{c['total_du_u']:.1f}",
                _fmt(c["mean_du_u"], 2), f"{100.0 * c['total_du_u'] / max(1e-9, sum(x['total_du_u'] for x in tf['causes'])):.1f}%",
                f"tick {w.get('tick', 'n/a')} · {w.get('hero', 'n/a')} · {_fmt(w.get('du_u'), 2)} u",
            ])
        L.extend(_table(
            ["Cause", "Hero-ticks", "Total Δpos u", "Mean u", "Share", "Worst example"],
            ["---", "---:", "---:", "---:", "---:", "---"],
            rows[:10],
        ))
        L.append("")
        rows = []
        for sc in tf["subcauses"][:10]:
            rows.append([
                sc["subcause"], sc["primary_cause"], f"{sc['hero_ticks']:,}",
                f"{sc['total_du_u']:.1f}", _fmt(sc["mean_du_u"], 2),
            ])
        L.extend(_table(
            ["Subcause", "Primary", "Hero-ticks", "Total Δpos u", "Mean u"],
            ["---", "---", "---:", "---:", "---:"],
            rows,
        ))
        L.append("")
        L.append("### 5.7 Worst individual teacher-forced residual events")
        L.append("")
        rows = []
        for e in tf["top_events"][:12]:
            rows.append([
                e["tick"], e["hero"], e["cause"], e["subcause"],
                _fmt(e.get("du_u"), 2), _fmt(e.get("dpx"), 3),
                _fmt(e.get("gt_step_u"), 2), _fmt(e.get("sim_step_u"), 2),
                _fmt(e.get("yaw_to_target_deg"), 1), e.get("order_desc", "-"),
                _fmt(e.get("dhp"), 1), _fmt(e.get("dmp"), 1),
            ])
        L.extend(_table(
            ["Tick", "Hero", "Cause", "Subcause", "Δpos u", "Δpx", "GT step",
             "Sim step", "yaw→tgt°", "Order", "ΔHP", "ΔMP"],
            ["---:", "---", "---", "---", "---:", "---:", "---:", "---:", "---:", "---", "---:", "---:"],
            rows,
        ))
        L.append("")
        if tf["top_hp_events"]:
            L.append("Top teacher-forced HP residuals: " + "; ".join(
                f"tick {e['tick']} {e['hero']} ΔHP={_fmt(e['dhp'], 1)} ({e['cause']}"
                + (f", {e['order_desc']}" if e.get("order_desc") != "-" else "") + ")"
                for e in tf["top_hp_events"][:4]
            ) + ".")
            L.append("")
    # ---- Combat-log & macro progression audit ---------------------------
    if combat_audit is not None:
        L.append("## 6. Combat-Log & Macro Progression Audit")
        L.append("")
        csum = combat_audit["combat_log_summary"]
        cc = csum["cl_type_counts"]
        L.append("- **CombatLogRecord[] by type:** " + ", ".join(
            f"`{k}`={v:,}" for k, v in cc.items() if v
        ) + ".")
        dmg = csum["damage"]
        kills = csum["kills"]
        casts = csum["casts"]
        L.append(f"- **Damage:** {dmg['events']:,} events, total {dmg['total']:,} "
                 f"(mean {_fmt(dmg.get('mean'), 2)}, max {dmg['max']}); damage types "
                 + ", ".join(f"type {k}={v['events']:,}" for k, v in dmg["damage_types"].items())
                 + ". Heal events: " + f"{csum['heal']['events']:,} (total {csum['heal']['total']:,}).")
        L.append(f"- **Kills & creep kills:** {kills['hero_deaths']:,} hero deaths "
                 f"({kills['hero_kills_by_hero']:,} credited to heroes), "
                 f"{kills['creep_deaths']:,} creep deaths ({kills['hero_creep_kills']:,} last-hit/deny by heroes); "
                 f"trace CS gains by hero: "
                 + ", ".join(f"{s}:{v}" for s, v in kills["trace_cs_gains_by_slot"].items())
                 + "; trace kills by hero: "
                 + ", ".join(f"{s}:{v}" for s, v in kills["trace_kills_by_slot"].items()) + ".")
        L.append(f"- **Casts & items:** {casts['ability_events']:,} hero ability events, "
                 f"{casts['item_events']:,} hero item events; top abilities: "
                 + ", ".join(f"`{a['name']}`×{a['count']}" for a in casts["top_abilities"][:6])
                 + "; top items: "
                 + ", ".join(f"`{a['name']}`×{a['count']}" for a in casts["top_items"][:6]) + ".")
        L.append(f"- **Gold/XP:** {csum['gold']['events']:,} gold events (total {csum['gold']['total']:,}), "
                 f"{csum['xp']['events']:,} XP events (total {csum['xp']['total']:,}).")
        ct = combat_audit.get("cast_timing")
        if ct:
            L.append(f"- **Cast timing cross-check (teacher-forced):** "
                     f"{ct['cast_orders']:,} mapped CAST_* orders, engine accepted "
                     f"{ct['sim_accepted']:,}, ground-truth cooldown started "
                     f"{ct['gt_cd_started']:,}; matched {ct['matched_both']:,} both / "
                     f"{ct['matched_neither']:,} neither, mismatch {ct['mismatch']:,} "
                     f"({_fmt(ct.get('match_pct'), 1)}% timing match).")
        L.append("")
        L.append("### 6.1 Per-window macro progression & residual cross-check (300-tick / 10 s bins)")
        L.append("")
        rows = []
        for w in combat_audit["macro_windows"]:
            c = w["combat"]
            g = w["gt_resource_delta"]
            tf_dpx = w.get("tf_dpx")
            tf_dhp = w.get("tf_dhp")
            tf_dmp = w.get("tf_dmp")
            tf_dgold = w.get("tf_dgold")
            tf_dxp = w.get("tf_dxp")
            tf_dcs = w.get("tf_dcs")
            cst = w.get("cast_timing") or {}
            rows.append([
                f"{_fmt(w['t0_sec'], 1)}–{_fmt(w['t1_sec'], 1)}",
                f"{c['damage_events']:,}", f"{c['damage_total']:,}",
                f"{c['hero_deaths']:,}", f"{c['hero_creep_kills']:,}",
                f"{c['ability_casts']:,}", f"{c['item_uses']:,}",
                f"{g['hp_delta_sum']:+.0f}", f"{g['mp_delta_sum']:+.0f}",
                f"{g['gold_delta_sum']:+.0f}", f"{g['xp_delta_sum']:+.0f}",
                f"{g['cs_gains']:,}",
                _fmt(tf_dpx["median"] if tf_dpx else None, 3),
                _fmt(tf_dpx["p95"] if tf_dpx else None, 3),
                _fmt(tf_dhp["p95"] if tf_dhp else None, 2),
                _fmt(tf_dmp["p95"] if tf_dmp else None, 2),
                _fmt(tf_dgold["p95"] if tf_dgold else None, 2),
                _fmt(tf_dxp["p95"] if tf_dxp else None, 2),
                _fmt(tf_dcs["p95"] if tf_dcs else None, 2),
                (f"{cst.get('cast_orders', 0)}/{cst.get('sim_accepted', 0)}/"
                 f"{cst.get('gt_cd_started', 0)}" if cst else "n/a"),
            ])
        L.extend(_table(
            ["Window (s)", "Dmg ev", "Dmg total", "Hero deaths", "Hero creep kills",
             "Casts", "Items", "GT ΔHP", "GT ΔMP", "GT Δgold", "GT ΔXP", "GT CS gains",
             "TF Δpx med", "TF Δpx p95", "TF ΔHP p95", "TF ΔMP p95",
             "TF Δgold p95", "TF ΔXP p95", "TF ΔCS p95", "Cast ord/sim/gt"],
            ["---"] + ["---:"] * 19,
            rows,
        ))
        L.append("")
        L.append("`Cast ord/sim/gt` = trace CAST_* orders / engine accepted casts / "
                 "ground-truth ability cooldown starts in the bin.")
        L.append("")
        ol_cc = combat_audit.get("open_loop_windows") or []
        if ol_cc:
            L.append("### 6.2 Open-loop rollout windows — combat-log & resource cross-check")
            L.append("")
            rows = []
            for w in ol_cc:
                c = w["combat"]
                g = w["gt_resource_delta"]
                r = w["residual"]
                cst = w.get("cast_timing") or {}
                rows.append([
                    w["series"], w["window"], _fmt(w["t0_sec"], 1),
                    f"{w['ticks']}", f"{c['damage_events']:,}", f"{c['hero_deaths']:,}",
                    f"{c['hero_creep_kills']:,}", f"{c['ability_casts']:,}",
                    f"{g['gold_delta_sum']:+.0f}", f"{g['cs_gains']:,}",
                    _fmt(r["dpx"]["median"], 3), _fmt(r["dpx"]["p95"], 3),
                    _fmt(r["dhp"]["p95"], 2), _fmt(r["dmp"]["p95"], 2),
                    _fmt(r["dgold"]["p95"], 2), _fmt(r["dxp"]["p95"], 2),
                    _fmt(r["dcs"]["p95"], 2),
                    (f"{cst.get('cast_orders', 0)}/{cst.get('sim_accepted', 0)}"
                     if cst else "n/a"),
                ])
            L.extend(_table(
                ["Series", "#", "t0 (s)", "Ticks", "Dmg ev", "Hero deaths",
                 "Creep kills", "Casts", "GT Δgold", "GT CS gains",
                 "Δpx med", "Δpx p95", "ΔHP p95", "ΔMP p95",
                 "Δgold p95", "ΔXP p95", "ΔCS p95", "Cast ord/sim"],
                ["---", "---:", "---:", "---:", "---:", "---:", "---:", "---:",
                 "---:", "---:", "---:", "---:", "---:", "---:", "---:", "---:",
                 "---:", "---:"],
                rows,
            ))
            L.append("")
        if ct and ct.get("mismatch_examples"):
            L.append("#### Cast-timing mismatch examples")
            L.append("")
            rows = []
            for e in ct["mismatch_examples"][:10]:
                rows.append([
                    e["tick"], _fmt(e["game_time_sec"], 1), e["hero"],
                    e["ability_cmd"], "yes" if e["sim_accepted"] else "no",
                    "yes" if e["gt_cd_started"] else "no",
                    _fmt(e.get("sim_cd"), 2), _fmt(e.get("gt_cd"), 2),
                ])
            L.extend(_table(
                ["Tick", "t (s)", "Hero", "Cmd", "Sim accepted", "GT cd started",
                 "Sim cd", "GT cd"],
                ["---:", "---:", "---", "---", "---", "---", "---:", "---:"],
                rows,
            ))
            L.append("")

    # ---- Movement speed audit -------------------------------------------
    L.append("## 7. Movement-Speed Calibration Audit (real Δpos/tick vs ms/30)")
    L.append("")
    L.append("Ground-truth moving ticks = alive in both ticks, `0.5 u < Δpos/tick ≤ 50 u` "
             "(teleports/blink smear excluded). `ms` is the trace `m_iMoveSpeed` field; `ms/30` is the engine's "
             "per-tick step. Top modes are observed `Δpos × 30` in u/s.")
    L.append("")
    rows = []
    for h in speed_audit["heroes"]:
        modes = ", ".join(f"{spd}×{cnt}" for spd, cnt in h["top_mode_speeds"][:3])
        rows.append([
            h["slot"], h["hero"], _fmt(h["move_speed"], 0), _fmt(h["expected_step"], 3),
            f"{h['moving_ticks']:,}", _fmt(h["real_median_step"], 3), _fmt(h["ratio"], 3),
            _fmt(h["inferred_speed"], 1), f"{h['delta_u_s']:+.1f}",
            f"{100.0 * h['fast_ticks_gt_1_05x'] / max(1, h['moving_ticks']):.1f}%",
            f"{100.0 * h['slow_ticks_lt_0_95x'] / max(1, h['moving_ticks']):.1f}%",
            modes,
        ])
    L.extend(_table(
        ["Slot", "Hero", "ms u/s", "ms/30 u/tick", "Moving ticks", "Real median Δpos/tick",
         "Ratio", "Inferred u/s", "Δ u/s", ">1.05×", "<0.95×", "Top real speed modes (u/s×ticks)"],
        ["---:", "---", "---:", "---:", "---:", "---:", "---:", "---:", "---:", "---:", "---:", "---"],
        rows,
    ))
    L.append("")
    rows = []
    for h in speed_audit["heroes"]:
        rows.append([
            h["slot"], h["hero"],
            f"{h['mode_1_25x_ticks']:,} ({h['mode_1_25x_pre_horn_ticks']}/{h['mode_1_25x_post_horn_ticks']})",
            f"{h['mode_plus45_ticks']:,} ({h['mode_plus45_pre_horn_ticks']}/{h['mode_plus45_post_horn_ticks']})",
            f"{h['leap_ticks_gt_1_35x']:,}",
            _fmt(h["engine_turn_rate"], 2), _fmt(h["engine_max_turn_deg_per_tick"], 1),
            _fmt(h["trace_yaw_nonzero_p99_deg"], 1), _fmt(h["trace_yaw_nonzero_max_deg"], 1),
        ])
    L.extend(_table(
        ["Slot", "Hero", "×1.25-like ticks (pre/post horn)", "+45 u/s ticks (pre/post horn)",
         ">1.35× (leap/haste) ticks",
         "Engine turn_rate", "Engine max turn°/tick", "Trace yaw p99°/tick", "Trace yaw max°/tick"],
        ["---:", "---", "---:", "---:", "---:", "---:", "---:", "---:", "---:"],
        rows,
    ))
    L.append("")
    L.append("**Speed calibration findings:**")
    L.append("")
    sr = speed_audit["trace_regen"]
    L.append("- Trace `m_iMoveSpeed` captures base move speed only. The real displacement contains modifiers not "
             "present in that field: `×1.25`-like speed segments "
             f"({speed_audit['total_mode_1_25x_pre_horn_ticks']:,} pre-horn / "
             f"{speed_audit['total_mode_1_25x_post_horn_ticks']:,} post-horn ticks) and flat `+45 u/s` item "
             f"(Boots of Speed) steps ({speed_audit['total_mode_plus45_pre_horn_ticks']:,} pre-horn / "
             f"{speed_audit['total_mode_plus45_post_horn_ticks']:,} post-horn ticks). Example: Bounty Hunter's "
             "trace `ms`=325 but real displacement is 12.34 u/tick = 370 u/s (base+45 boots) and 13.44 u/tick = "
             "403 u/s (pre-horn ×1.24 or in-game boots + Shadow Walk/buff); engine always steps 10.83 u/tick.")
    L.append("- Ability/leap self-displacement exceeds the `>1.35×` band on "
             f"{speed_audit['total_leap_ticks']:,} hero-ticks; the clearest is Techies Blast Off! at tick "
             "32861–32879 (44.0 u/tick = 1320 u/s vs engine 310 u/s).")
    L.append("- Partial/slow moving ticks (`<0.95× ms/30`) come from turning arcs, path cornering, attack "
             "stops and creep-block; the engine always applies the full `ms/30` step once facing is inside "
             "its gate.")
    L.append("")

    # ---- Ghost export ----------------------------------------------------
    if ghost is not None:
        L.append("## 8. Ghost-Overlay Export")
        L.append("")
        rel = ghost["path"]
        if Path(rel).is_relative_to(REPO_ROOT):
            rel = str(Path(rel).relative_to(REPO_ROOT))
        L.append(f"- Wrote `{rel}` ({ghost['size_bytes'] / 1e6:.2f} MB) — schema `{ghost['schema']}`.")
        L.append(f"- Window: **{ghost['num_frames']} frames @ 30 Hz** ({ghost['num_frames']/D2_TICK_HZ:.1f} s), "
                 f"trace ticks {ghost['start_tick']}–{ghost['end_tick']}, game time "
                 f"{ghost['start_game_time_sec']:.3f} s .. {ghost['end_game_time_sec']:.3f} s "
                 f"(start idx {ghost['start_idx']}).")
        L.append("- Each frame carries: real `.dem` hero states (`real[10][12]`), simulated dota2.c hero states "
                 "(`sim[10][12]`), per-hero deltas (`d[10][3]` = Δpx, ΔHP, ΔMP), real creep states "
                 "(`creeps[][7]`) and mapped D2Action orders (`orders[][5]`: slot, cmd, tx, ty, target_idx).")
        fp = ghost["final_frame_dpx"]
        L.append(f"- Final-frame ghost window error: Δpx median {_fmt(fp['median'], 3)}, p95 {_fmt(fp['p95'], 3)}, "
                 f"max {_fmt(fp['max'], 3)}. Frame 0 is the exact synced snapshot (Δ=0).")
        L.append("- Auto-selection probes the highest-order-density 900-tick post-horn laning windows and picks the "
                 "first with zero simulated hero death/respawn-desync transitions, so the overlay sample shows "
                 "movement-physics divergence without 8–10 s fountain respawn jumps.")
        L.append("")

    # ---- Gates -----------------------------------------------------------
    L.append("## 9. Parity Gate Status (`--strict`)")
    L.append("")
    rows = []
    failures = 0
    for g in gates:
        if g["status"] == "FAIL":
            failures += 1
        meas = _fmt(g["measured"], 3) if g["measured"] is not None else "n/a"
        rows.append([
            g["name"], f"{g['op']} {_fmt(g['threshold'], 3)} {g['unit']}", meas, g["status"],
        ])
    L.extend(_table(
        ["Gate", "Threshold", "Measured", "Status"],
        ["---", "---:", "---:", ":---:"],
        rows,
    ))
    L.append("")
    L.append(f"Gate summary: **{len(gates) - failures}/{len(gates)} PASS**"
             + (f", {failures} FAIL (strict exit code 1)" if failures else " (strict exit code 0)")
             + ".")
    L.append("")

    # ---- Findings --------------------------------------------------------
    L.append("## 10. Prioritized Calibration Findings")
    L.append("")
    tf_all = tf["buckets"]["all"] if tf else None
    ol3 = ol_short["aggregate"] if ol_short else None
    ol10 = ol_long["aggregate"] if ol_long else None
    comb_causes: Dict[str, List[float]] = {}
    for ol in (ol_short, ol_long):
        if ol is None:
            continue
        for c in ol["causes"]:
            rec = comb_causes.setdefault(c["cause"], [0, 0.0])
            rec[0] += c["hero_ticks"]
            rec[1] += c["total_step_err_u"]
    path_stats = comb_causes.get("path_direction_straight_vs_gridnav", [0, 0.0])
    speed_stats = comb_causes.get("speed_scale_mismatch", [0, 0.0])
    desync_all: List[Dict[str, Any]] = []
    for ol in (ol_short, ol_long):
        if ol is not None:
            desync_all.extend(ol.get("desync_events", []))
    desync_all.sort(key=lambda e: -e.get("du_u", 0.0))
    worst_desync = desync_all[0] if desync_all else None
    desync_phrase = ""
    if worst_desync is not None:
        desync_phrase = (f" Out-of-band desync also occurs in open-loop (worst: tick {worst_desync['tick']} "
                         f"{worst_desync['hero']} {worst_desync['subcause']}, "
                         f"Δpos {_fmt(worst_desync['du_u'], 0)} u): engine hero death/respawn or GT blink/"
                         "teleport mismatch leaves a large constant Δpos offset until excluded as desync.")
    L.append("1. **Turn-rate model & start-move gate (yaw p95 = "
             + (_fmt(tf["buckets"]["all"]["dyaw"]["p95"], 1) if tf else "n/a")
             + "°).** `d2_sim_hero_order_tick` rotates by `turn_rate * (D2_DT/0.03)` = up to 38–51°/tick and "
             "refuses to translate until residual heading ≤ 0.5 rad (total acceptance 0.5+max_turn ≈ 67–78°); "
             "the real trace rotates at ≤ 21.8–24.6°/tick (p99) while already moving. Teacher-forced moving-tick "
             "median Δyaw "
             + (_fmt(tf["buckets"]["moving"]["dyaw"]["median"], 2) if tf else "n/a")
             + "°; `turn_rate_gate` accounts for "
             + (f"{next((c['hero_ticks'] for c in tf['causes'] if c['cause']=='turn_rate_gate'), 0):,} "
                if tf else "n/a")
             + "no-move hero-ticks. Calibrate: cap empirical yaw rate near trace p99 (~0.38–0.43 rad/tick), "
             "allow movement while turning along current heading, remove the 0.5 rad translation gate.")
    L.append("2. **Straight-line steering toward cursor vs GridNav A\\*/path + turn inertia.** "
             "`d2_sim_move_step_goal` steers directly at `(move_tx, move_ty)` with wall-slide; real heroes follow "
             "waypoint paths and turn arcs (only ~53% of trace moving steps point within 2° of the active order "
             f"target). Clean open-loop `path_direction_straight_vs_gridnav`: {int(path_stats[0]):,} hero-ticks, "
             f"{path_stats[1]:.0f} u summed step error; teacher-forced bearing divergence "
             + (f"{next((c['total_du_u'] for c in tf['causes'] if c['cause']=='path_direction_straight_vs_gridnav'), 0):.0f} u."
                if tf else "n/a")
             + " Calibrate with GridNav A\\* waypoint following + hull radius (24u hero) and creep-block.")
    L.append("3. **Move-speed modifiers absent from synced state.** Real displacement shows `×1.25`-like pre-game/"
             "haste segments and flat `+45 u/s` boots steps not present in trace `m_iMoveSpeed` (see §7); ability "
             "leaps (Techies Blast Off! tick 32861–32879 at 44 u/tick = 1320 u/s, Warlock 15 u/tick) are unmodeled. "
             f"Clean open-loop `speed_scale_mismatch`: {int(speed_stats[0]):,} hero-ticks, "
             f"{speed_stats[1]:.0f} u summed step error. Calibrate: copy effective move speed (base + flat "
             "bonuses) into snapshot, apply pre-horn ×1.25, model leap/dash self-displacement "
             "(unit_state64 bit 0x3).")
    L.append("4. **Cast point / ability kit fallback mismatch (huge single-tick outliers).** The 107 heroes outside "
             "the hand-written kit table use role-fallback kits; e.g. Bounty Hunter W (Jinada) maps to the AGI "
             "fallback `D2_OP_BLINK` (850 u, 0.25 s cast point), producing single-tick 125–385 u teleports at "
             "ticks 28991, 30683, 31259, 31569 while real Jinada does not displace the hero. Cast windup ticks "
             "(`cast_point_lock`) and anchored cast coordinates cause additional residuals. Calibrate: per-hero "
             "7.42 ability opcodes/cast points, and ensure cast-target orders never trigger blink-like relocation.")
    L.append("5. **Combat/resource cadence: missing passive HP/MP regen, engine death desync + creep/tower stats.** "
             "The engine applies no per-tick hero HP/MP regen (trace HP rises by ~"
             + _fmt(sr["hp_positive_median"], 0)
             + " on regen ticks; trace MP rises by ~"
             + _fmt(sr["mp_positive_median"], 1)
             + "), though teacher-forced ΔHP p95 is only "
             + (_fmt(tf["buckets"]["all"]["dhp"]["p95"], 1) if tf else "n/a")
             + " because state is resynced each tick; clean open-loop 10 s ΔHP p95 is "
             + (_fmt(ol10["dhp"]["p95"], 1) if ol10 else "n/a")
             + "." + desync_phrase
             + " Tower base max-HP tiers in trace (2500/2600/4500) differ from engine 2200/2600/3200, and trace "
             "creep samples cap at 96 vs engine `D2_MAX_CREEPS=64`. Calibrate: per-tick base regen "
             "(str/agi/int + flat), combat damage cadence/matchups, creep/tower 7.42 stats and 96-slot creep capacity.")
    L.append("")
    if tf_all and ol3 and ol10:
        L.append("### Measured summary")
        L.append("")
        L.append(f"- **Teacher-forced** ({tf_all['n']:,} eligible hero-ticks): median **{_fmt(tf_all['dpx']['median'], 3)} px**, "
                 f"mean {_fmt(tf_all['dpx']['mean'], 3)} px, p95 **{_fmt(tf_all['dpx']['p95'], 3)} px**, "
                 f"p99 {_fmt(tf_all['dpx']['p99'], 3)} px, max {_fmt(tf_all['dpx']['max'], 3)} px; "
                 f"moving Δpx median {_fmt(tf['buckets']['moving']['dpx']['median'], 3)} px / p95 "
                 f"{_fmt(tf['buckets']['moving']['dpx']['p95'], 3)} px.")
        ol3_raw = ol_short["aggregate_raw"] if ol_short is not None else None
        ol10_raw = ol_long["aggregate_raw"] if ol_long is not None else None
        L.append(f"- **Open-loop 3 s (clean)** ({ol3['hero_ticks']:,} hero-ticks, "
                 f"{ol3.get('tainted_hero_ticks', 0):,} desync tainted): median **{_fmt(ol3['dpx']['median'], 2)} px**, "
                 f"p95 **{_fmt(ol3['dpx']['p95'], 2)} px**, max {_fmt(ol3['dpx']['max'], 2)} px; "
                 f"ΔHP p95 {_fmt(ol3['dhp']['p95'], 1)}"
                 + (f"; raw p95 {_fmt(ol3_raw['dpx']['p95'], 2)} px, raw max {_fmt(ol3_raw['dpx']['max'], 2)} px."
                    if ol3_raw else "."))
        L.append(f"- **Open-loop 10 s (clean)** ({ol10['hero_ticks']:,} hero-ticks, "
                 f"{ol10.get('tainted_hero_ticks', 0):,} desync tainted): median **{_fmt(ol10['dpx']['median'], 2)} px**, "
                 f"p95 **{_fmt(ol10['dpx']['p95'], 2)} px**, max {_fmt(ol10['dpx']['max'], 2)} px; "
                 f"ΔHP p95 {_fmt(ol10['dhp']['p95'], 1)}, ΔMP p95 {_fmt(ol10['dmp']['p95'], 1)}"
                 + (f"; raw p95 {_fmt(ol10_raw['dpx']['p95'], 2)} px, raw max {_fmt(ol10_raw['dpx']['max'], 2)} px."
                    if ol10_raw else "."))
        L.append("")
    return "\n".join(L) + "\n"


def _per_hero_breakdown_rows(entries: Optional[Sequence[Dict[str, Any]]]) -> List[List[Any]]:
    rows: List[List[Any]] = []
    if not entries:
        return rows
    for ph in entries:
        dpx = ph.get("dpx") or {}
        dyaw = ph.get("dyaw") or {}
        dhp = ph.get("dhp") or {}
        dom = ph.get("dominant_cause") or "n/a"
        if ph.get("dominant_cause_share_pct") is not None:
            dom = f"{dom} ({_fmt(ph['dominant_cause_share_pct'], 1)}%)"
        rows.append([
            ph["slot"], ph["hero"], f"{ph['n']:,}",
            _fmt(dpx.get("median"), 4), _fmt(dpx.get("p95"), 4), _fmt(dpx.get("max"), 4),
            _fmt(dyaw.get("median"), 2), _fmt(dyaw.get("p95"), 2), _fmt(dyaw.get("max"), 2),
            _fmt(dhp.get("median"), 2), _fmt(dhp.get("p95"), 2), _fmt(dhp.get("max"), 2),
            dom,
        ])
    return rows


def build_multi_report(
    *,
    summary_rows: List[Dict[str, Any]],
    aggregate: Dict[str, Any],
    trace_entries: List[Dict[str, Any]],
    map_meta: Dict[str, Any],
) -> str:
    L: List[str] = []
    scale = float(map_meta.get("scale", MAP_SCALE))
    L.append(f"# Multi-Trace 30 Hz Replay Parity Report — {len(trace_entries)} traces")
    L.append("")
    L.append("Generated by `python3 src/tools/verify_replay_parity.py --traces ...` for Patch 7.42. "
             f"`Δpx = Δpos_u / {scale:.1f}`.")
    L.append("")
    L.append("## 1. Cross-Match Unified Summary")
    L.append("")
    rows = []
    for r in summary_rows:
        rows.append([
            r["name"], r["match_id"],
            f"{_fmt(r['first_sec'], 1)}..{_fmt(r['last_sec'], 1)}",
            f"{r['num_ticks']:,}",
            _fmt(r.get("tf_dpx_median"), 4), _fmt(r.get("tf_dpx_p95"), 4),
            _fmt(r.get("tf_dyaw_median"), 2), _fmt(r.get("tf_dhp_p95"), 2),
            _fmt(r.get("ol3_dpx_median"), 3), _fmt(r.get("ol3_dpx_p95"), 3),
            _fmt(r.get("ol10_dpx_median"), 3), _fmt(r.get("ol10_dpx_p95"), 3),
            f"{r['gates_pass']}/{r['gates_total']}",
        ])
    agg_tf = (aggregate or {}).get("teacher_forced")
    agg_o3 = (aggregate or {}).get("open_loop_short")
    agg_o10 = (aggregate or {}).get("open_loop_long")
    if agg_tf:
        b = agg_tf["buckets"]["all"]
        rows.append([
            "**pooled aggregate**", "-", "-",
            f"-", f"**{_fmt(b['dpx']['median'], 4)}**", f"**{_fmt(b['dpx']['p95'], 4)}**",
            f"**{_fmt(b['dyaw']['median'], 2)}**", f"**{_fmt(b['dhp']['p95'], 2)}**",
            (f"**{_fmt(agg_o3['aggregate']['dpx']['median'], 3)}**" if agg_o3 else "n/a"),
            (f"**{_fmt(agg_o3['aggregate']['dpx']['p95'], 3)}**" if agg_o3 else "n/a"),
            (f"**{_fmt(agg_o10['aggregate']['dpx']['median'], 3)}**" if agg_o10 else "n/a"),
            (f"**{_fmt(agg_o10['aggregate']['dpx']['p95'], 3)}**" if agg_o10 else "n/a"),
            "-",
        ])
    L.extend(_table(
        ["Trace", "Match", "Game time (s)", "Ticks",
         "TF Δpx med", "TF Δpx p95", "TF Δyaw° med", "TF ΔHP p95",
         "OL3 Δpx med", "OL3 p95", "OL10 Δpx med", "OL10 p95", "Gates"],
        ["---", "---:", "---:", "---:", "---:", "---:", "---:", "---:",
         "---:", "---:", "---:", "---:", "---:"],
        rows,
    ))
    L.append("")
    L.append("## 2. Pooled Aggregate (all traces)")
    L.append("")
    if agg_tf:
        b = agg_tf["buckets"]["all"]
        mv = agg_tf["buckets"]["moving"]
        st = agg_tf["buckets"]["stationary"]
        oc = agg_tf["buckets"]["order_change"]
        L.append(f"- **Teacher-forced pooled** ({agg_tf['eligible_hero_ticks']:,} hero-ticks across "
                 f"{agg_tf['n_traces']} traces): Δpx median **{_fmt(b['dpx']['median'], 4)}**, "
                 f"mean {_fmt(b['dpx']['mean'], 4)}, p95 **{_fmt(b['dpx']['p95'], 4)}**, "
                 f"p99 {_fmt(b['dpx']['p99'], 4)}, max {_fmt(b['dpx']['max'], 4)}; "
                 f"moving Δpx median {_fmt(mv['dpx']['median'], 4)} / p95 {_fmt(mv['dpx']['p95'], 4)}; "
                 f"stationary median {_fmt(st['dpx']['median'], 4)}; order-change median {_fmt(oc['dpx']['median'], 4)}; "
                 f"Δyaw median {_fmt(b['dyaw']['median'], 2)}° / p95 {_fmt(b['dyaw']['p95'], 2)}°; "
                 f"ΔHP p95 {_fmt(b['dhp']['p95'], 2)}; ΔMP p95 {_fmt(b['dmp']['p95'], 2)}; "
                 f"Δgold p95 {_fmt(b['dgold']['p95'], 2)}; ΔXP p95 {_fmt(b['dxp']['p95'], 2)}; "
                 f"ΔCS p95 {_fmt(b['dcs']['p95'], 2)}.")
    if agg_o3:
        a = agg_o3["aggregate"]
        ar = agg_o3["aggregate_raw"]
        L.append(f"- **Open-loop 3 s pooled (clean)** ({a['hero_ticks']:,} clean / {a.get('tainted_hero_ticks', 0):,} tainted): "
                 f"Δpx median **{_fmt(a['dpx']['median'], 3)}**, p95 **{_fmt(a['dpx']['p95'], 3)}**, "
                 f"max {_fmt(a['dpx']['max'], 3)}; ΔHP p95 {_fmt(a['dhp']['p95'], 2)}, "
                 f"ΔMP p95 {_fmt(a['dmp']['p95'], 2)}, Δgold p95 {_fmt(a['dgold']['p95'], 2)}, "
                 f"ΔXP p95 {_fmt(a['dxp']['p95'], 2)}, ΔCS p95 {_fmt(a['dcs']['p95'], 2)}; "
                 f"raw Δpx p95 {_fmt(ar['dpx']['p95'], 3)} / max {_fmt(ar['dpx']['max'], 3)}.")
    if agg_o10:
        a = agg_o10["aggregate"]
        ar = agg_o10["aggregate_raw"]
        L.append(f"- **Open-loop 10 s pooled (clean)** ({a['hero_ticks']:,} clean / {a.get('tainted_hero_ticks', 0):,} tainted): "
                 f"Δpx median **{_fmt(a['dpx']['median'], 3)}**, p95 **{_fmt(a['dpx']['p95'], 3)}**, "
                 f"max {_fmt(a['dpx']['max'], 3)}; ΔHP p95 {_fmt(a['dhp']['p95'], 2)}, "
                 f"ΔMP p95 {_fmt(a['dmp']['p95'], 2)}, Δgold p95 {_fmt(a['dgold']['p95'], 2)}, "
                 f"ΔXP p95 {_fmt(a['dxp']['p95'], 2)}, ΔCS p95 {_fmt(a['dcs']['p95'], 2)}; "
                 f"raw Δpx p95 {_fmt(ar['dpx']['p95'], 3)} / max {_fmt(ar['dpx']['max'], 3)}.")
    L.append("")
    L.append("## 3. Per-Hero Parity Breakdown (all 10 hero slots)")
    L.append("")
    for entry in trace_entries:
        name = entry["summary"]["name"]
        L.append(f"### {name} (match {entry['summary']['match_id']})")
        L.append("")
        phb = entry.get("per_hero_breakdown") or {}
        for key, label in (
            ("teacher_forced", "Teacher-forced 1-tick"),
            ("open_loop_short", "Open-loop 3 s"),
            ("open_loop_long", "Open-loop 10 s"),
        ):
            if key not in phb:
                continue
            L.append(f"#### {label} — all 10 slots")
            L.append("")
            L.extend(_table(
                ["Slot", "Hero", "Hero-ticks", "Δpx med", "p95", "max",
                 "Δyaw° med", "p95", "max", "ΔHP med", "p95", "max", "Dominant cause"],
                ["---:", "---", "---:", "---:", "---:", "---:", "---:", "---:", "---:",
                 "---:", "---:", "---:", "---"],
                _per_hero_breakdown_rows(phb[key]),
            ))
            L.append("")
    L.append("## 4. Combat-Log & Macro Progression Audit")
    L.append("")
    for entry in trace_entries:
        name = entry["summary"]["name"]
        ca = entry.get("combat_audit") or {}
        csum = ca.get("combat_log_summary") or {}
        L.append(f"### {name} (match {entry['summary']['match_id']})")
        L.append("")
        if csum:
            dmg = csum["damage"]
            kills = csum["kills"]
            casts = csum["casts"]
            L.append(f"- Combat log: damage {dmg['events']:,} events / {dmg['total']:,} total; "
                     f"hero deaths {kills['hero_deaths']:,} (hero kills {kills['hero_kills_by_hero']:,}), "
                     f"creep deaths {kills['creep_deaths']:,} (hero creep kills {kills['hero_creep_kills']:,}); "
                     f"ability casts {casts['ability_events']:,}, item uses {casts['item_events']:,}; "
                     f"gold events {csum['gold']['events']:,}, XP events {csum['xp']['events']:,}.")
        ct = ca.get("cast_timing")
        if ct:
            L.append(f"- Cast timing (TF): {ct['cast_orders']:,} cast orders, engine accepted "
                     f"{ct['sim_accepted']:,}, GT cd started {ct['gt_cd_started']:,}, "
                     f"match {_fmt(ct.get('match_pct'), 1)}%, mismatch {ct['mismatch']:,}.")
        L.append("")
        macro_rows = []
        for w in ca.get("macro_windows", []):
            c = w["combat"]
            g = w["gt_resource_delta"]
            cast = w.get("cast_timing") or {}
            dpx = w.get("tf_dpx")
            macro_rows.append([
                f"{_fmt(w['t0_sec'], 1)}–{_fmt(w['t1_sec'], 1)}",
                f"{c['damage_events']:,}", f"{c['hero_deaths']:,}",
                f"{c['hero_creep_kills']:,}", f"{c['ability_casts']:,}",
                f"{g['gold_delta_sum']:+.0f}", f"{g['cs_gains']:,}",
                _fmt(dpx['median'] if dpx else None, 3),
                _fmt(dpx['p95'] if dpx else None, 3),
                _fmt(w['tf_dhp']['p95'] if w.get('tf_dhp') else None, 2),
                _fmt(w['tf_dmp']['p95'] if w.get('tf_dmp') else None, 2),
                _fmt(w['tf_dgold']['p95'] if w.get('tf_dgold') else None, 2),
                _fmt(w['tf_dxp']['p95'] if w.get('tf_dxp') else None, 2),
                _fmt(w['tf_dcs']['p95'] if w.get('tf_dcs') else None, 2),
                (f"{cast.get('cast_orders', 0)}/{cast.get('sim_accepted', 0)}"
                 if cast else "n/a"),
            ])
        if macro_rows:
            L.extend(_table(
                ["Window (s)", "Dmg ev", "Hero deaths", "Creep kills", "Casts",
                 "GT Δgold", "GT CS gains", "TF Δpx med", "TF Δpx p95",
                 "TF ΔHP p95", "TF ΔMP p95", "TF Δgold p95", "TF ΔXP p95",
                 "TF ΔCS p95", "Cast ord/sim"],
                ["---"] + ["---:"] * 14,
                macro_rows,
            ))
            L.append("")
    L.append("## 5. Gate Status (per trace)")
    L.append("")
    rows = []
    for entry in trace_entries:
        fail = 0
        for g in entry["gates"]:
            if g["status"] == "FAIL":
                fail += 1
            meas = _fmt(g["measured"], 3) if g["measured"] is not None else "n/a"
            rows.append([
                entry["summary"]["name"], g["name"],
                f"{g['op']} {_fmt(g['threshold'], 3)} {g['unit']}",
                meas, g["status"],
            ])
    L.extend(_table(
        ["Trace", "Gate", "Threshold", "Measured", "Status"],
        ["---", "---", "---:", "---:", ":---:"],
        rows,
    ))
    L.append("")
    L.append("## 6. Inputs")
    L.append("")
    for entry in trace_entries:
        s = entry["summary"]
        L.append(f"- `{s['trace']}` — match {s['match_id']}, {s['num_ticks']:,} ticks, "
                 f"{s['num_orders']:,} orders, {s['num_combat_events']:,} combat-log entries, "
                 f"game time {_fmt(s['first_sec'], 3)}..{_fmt(s['last_sec'], 3)} s.")
    L.append("")
    return "\n".join(L) + "\n"


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------

def parse_args(argv: Optional[Sequence[str]] = None) -> argparse.Namespace:
    p = argparse.ArgumentParser(
        description="30 Hz tick-by-tick .d2rep replay parity verification harness for dota2.c"
    )
    p.add_argument("--trace", type=Path, default=DEFAULT_TRACE,
                   help="Input .d2rep v1 trace (default: build/replays/9145684445_laning_30hz.d2rep)")
    p.add_argument("--traces", nargs="+", type=Path, default=None,
                   help="Multi-trace batch mode: two or more .d2rep traces to verify and aggregate")
    p.add_argument("--trace-dir", type=Path, default=None,
                   help="Multi-trace batch mode: directory of .d2rep traces (uses --trace-glob)")
    p.add_argument("--trace-glob", default="*.d2rep",
                   help="Glob pattern for --trace-dir (default: *.d2rep)")
    p.add_argument("--lib", type=Path, default=DEFAULT_LIB,
                   help="Engine shared library (default: build/libdota2_cpu.so)")
    p.add_argument("--map", type=Path, default=DEFAULT_MAP,
                   help="Compiled map .d2map (default: build/dota_742.d2map)")
    p.add_argument("--mode", choices=["all", "teacher-forced", "open-loop"], default="all",
                   help="Verification mode to run (default: all)")
    p.add_argument("--stride", type=int, default=1,
                   help="Evaluate teacher-forced every N-th tick (default: 1 = every tick)")
    p.add_argument("--max-ticks", type=int, default=None,
                   help="Optional cap on teacher-forced tick pairs (debug/smoke)")
    p.add_argument("--open-loop-windows", type=int, default=10,
                   help="Number of open-loop windows per length (default: 10)")
    p.add_argument("--open-loop-ticks", type=int, default=90,
                   help="Short open-loop window length in ticks (default: 90 = 3.0 s)")
    p.add_argument("--open-loop-long-ticks", type=int, default=300,
                   help="Long open-loop window length in ticks (default: 300 = 10.0 s)")
    p.add_argument("--window-start-min-sec", type=float, default=0.0,
                   help="Minimum game time (s) for open-loop window starts (default: 0.0)")
    p.add_argument("--out", type=Path, default=None,
                   help="Markdown report path (default: docs/REPLAY_PARITY_REPORT.md when --mode all)")
    p.add_argument("--json", type=Path, default=None,
                   help="Optional machine-readable metrics JSON output path")
    p.add_argument("--export-ghost-json", type=Path, default=None,
                   help="Export 900-tick ghost-overlay window JSON to this path")
    p.add_argument("--ghost-start-idx", type=int, default=None,
                   help="Override ghost window start trace index (default: auto top-density laning window)")
    p.add_argument("--ghost-ticks", type=int, default=900,
                   help="Number of frames in ghost overlay export (default: 900 = 30 s)")
    p.add_argument("--strict", action="store_true",
                   help="Exit 1 when any parity gate fails")
    return p.parse_args(argv)


def _trace_metrics_dict(
    trace: D2RepTrace,
    mapper: OrderMapper,
    map_meta: Dict[str, Any],
    speed_audit: Dict[str, Any],
    tf: Optional[Dict[str, Any]],
    ol_short: Optional[Dict[str, Any]],
    ol_long: Optional[Dict[str, Any]],
    ghost: Optional[Dict[str, Any]],
    gates: List[Dict[str, Any]],
    combat_audit: Dict[str, Any],
    per_hero_breakdown: Dict[str, Any],
) -> Dict[str, Any]:
    return {
        "tool": "src/tools/verify_replay_parity.py",
        "trace": {
            "path": str(trace.path),
            "match_id": trace.match_id,
            "tick_rate": trace.tick_rate,
            "num_ticks": trace.num_ticks,
            "num_creeps": trace.num_creeps,
            "num_orders": trace.num_orders,
            "num_combat_events": trace.num_combat_events,
            "start_tick": int(trace.ticks["tick"][0]),
            "end_tick": int(trace.ticks["tick"][-1]),
            "first_game_time_sec": float(trace.ticks["game_time_sec"][0]),
            "last_game_time_sec": float(trace.ticks["game_time_sec"][-1]),
            "load_time_ms": _round(trace.load_time_ms, 3),
            "heroes": [
                {
                    "slot": s, "hero_id": trace.hero_ids[s],
                    "npc_name": trace.hero_names[s], "team": trace.hero_teams[s],
                }
                for s in range(D2_MAX_HEROES)
            ],
            "raw_order_type_counts": {
                str(k): int(v) for k, v in trace.raw_order_type_counts.items()
            },
            "order_mapping_runtime": dict(mapper.counts),
        },
        "map": {k: map_meta.get(k) for k in ("width", "height", "pos_x", "pos_y", "scale")},
        "speed_audit": speed_audit,
        "teacher_forced": _strip_raw(tf),
        "open_loop_short": _strip_raw(ol_short),
        "open_loop_long": _strip_raw(ol_long),
        "ghost_export": ghost,
        "per_hero_breakdown": per_hero_breakdown,
        "combat_macro_audit": _strip_raw(combat_audit),
        "gates": gates,
    }


def _run_multi_trace(
    args: argparse.Namespace,
    paths: List[Path],
    map_meta: Dict[str, Any],
    t_start: float,
) -> int:
    entries: List[Dict[str, Any]] = []
    summary_rows: List[Dict[str, Any]] = []
    trace_entries: List[Dict[str, Any]] = []
    tf_list: List[Optional[Dict[str, Any]]] = []
    ols_list: List[Optional[Dict[str, Any]]] = []
    oll_list: List[Optional[Dict[str, Any]]] = []
    total_fail = 0

    for path in paths:
        trace = D2RepTrace(path)
        engine = ParityEngine(trace, args.lib, args.map)
        mapper = OrderMapper(trace)
        speed_audit = compute_speed_audit(trace, engine)
        tf = ol_short = ol_long = ghost = None
        g0 = trace.game_time_zero_idx
        min_start_idx = int(np.searchsorted(
            trace.ticks["game_time_sec"],
            float(args.window_start_min_sec),
            side="left",
        )) if args.mode != "teacher-forced" else g0
        if min_start_idx < 0:
            min_start_idx = g0
        try:
            if args.mode in ("all", "teacher-forced"):
                tf = run_teacher_forced(
                    trace, engine, stride=max(1, int(args.stride)),
                    max_ticks=args.max_ticks,
                )
            if args.mode in ("all", "open-loop"):
                ol_short = run_open_loop_windows(
                    trace, engine, mapper,
                    window_len=int(args.open_loop_ticks),
                    n_windows=int(args.open_loop_windows),
                    start_min_idx=min_start_idx,
                )
                if int(args.open_loop_long_ticks) != int(args.open_loop_ticks):
                    ol_long = run_open_loop_windows(
                        trace, engine, mapper,
                        window_len=int(args.open_loop_long_ticks),
                        n_windows=int(args.open_loop_windows),
                        start_min_idx=min_start_idx,
                    )
            if args.export_ghost_json is not None and len(paths) == 1:
                ghost = export_ghost_overlay(
                    trace, engine, mapper, args.export_ghost_json,
                    start_idx=args.ghost_start_idx,
                    num_frames=int(args.ghost_ticks),
                )
        finally:
            engine.destroy()

        gates = evaluate_gates(trace, tf, ol_short, ol_long)
        combat_audit = compute_combat_macro_audit(trace, tf, ol_short, ol_long)
        per_hero_breakdown = build_per_hero_breakdown(tf, ol_short, ol_long)
        entries.append(_trace_metrics_dict(
            trace, mapper, map_meta, speed_audit, tf, ol_short, ol_long,
            ghost, gates, combat_audit, per_hero_breakdown,
        ))
        tf_list.append(tf)
        ols_list.append(ol_short)
        oll_list.append(ol_long)

        b_tf = tf["buckets"]["all"] if tf is not None else None
        a3 = ol_short["aggregate"] if ol_short is not None else None
        a10 = ol_long["aggregate"] if ol_long is not None else None
        fails = sum(1 for g in gates if g["status"] == "FAIL")
        total_fail += fails
        summary = {
            "name": path.name,
            "trace": str(path),
            "match_id": trace.match_id,
            "num_ticks": trace.num_ticks,
            "num_orders": trace.num_orders,
            "num_combat_events": trace.num_combat_events,
            "first_sec": float(trace.ticks["game_time_sec"][0]),
            "last_sec": float(trace.ticks["game_time_sec"][-1]),
            "tf_hero_ticks": b_tf["n"] if b_tf else None,
            "tf_dpx_median": _round(b_tf["dpx"]["median"], 4) if b_tf else None,
            "tf_dpx_p95": _round(b_tf["dpx"]["p95"], 4) if b_tf else None,
            "tf_dyaw_median": _round(b_tf["dyaw"]["median"], 3) if b_tf else None,
            "tf_dhp_p95": _round(b_tf["dhp"]["p95"], 3) if b_tf else None,
            "ol3_hero_ticks": a3["hero_ticks"] if a3 else None,
            "ol3_dpx_median": _round(a3["dpx"]["median"], 4) if a3 else None,
            "ol3_dpx_p95": _round(a3["dpx"]["p95"], 4) if a3 else None,
            "ol10_hero_ticks": a10["hero_ticks"] if a10 else None,
            "ol10_dpx_median": _round(a10["dpx"]["median"], 4) if a10 else None,
            "ol10_dpx_p95": _round(a10["dpx"]["p95"], 4) if a10 else None,
            "gates_pass": len(gates) - fails,
            "gates_total": len(gates),
            "gates_fail": fails,
        }
        summary_rows.append(summary)
        trace_entries.append({
            "summary": summary,
            "per_hero_breakdown": per_hero_breakdown,
            "combat_audit": _strip_raw(combat_audit),
            "gates": gates,
        })
        print(f"[trace] {path.name} match={trace.match_id} ticks={trace.num_ticks} "
              f"t={summary['first_sec']:.1f}..{summary['last_sec']:.1f}s | "
              f"TF Δpx med {_fmt(summary['tf_dpx_median'], 4)} p95 {_fmt(summary['tf_dpx_p95'], 4)} | "
              f"OL3 med {_fmt(summary['ol3_dpx_median'], 3)} p95 {_fmt(summary['ol3_dpx_p95'], 3)} | "
              f"OL10 med {_fmt(summary['ol10_dpx_median'], 3)} p95 {_fmt(summary['ol10_dpx_p95'], 3)} | "
              f"gates {summary['gates_pass']}/{summary['gates_total']}")
        trace.close()

    aggregate = {
        "n_traces": len(paths),
        "teacher_forced": pool_teacher_forced(tf_list),
        "open_loop_short": pool_open_loop(ols_list),
        "open_loop_long": pool_open_loop(oll_list),
    }
    metrics: Dict[str, Any] = {
        "tool": "src/tools/verify_replay_parity.py",
        "multi_trace": True,
        "map": {k: map_meta.get(k) for k in ("width", "height", "pos_x", "pos_y", "scale")},
        "summary_table": summary_rows,
        "aggregate": aggregate,
        "traces": entries,
        "gates": {
            "n_traces": len(paths),
            "fail_total": total_fail,
            "all_pass": total_fail == 0,
        },
        "total_elapsed_sec": _round(time.perf_counter() - t_start, 3),
    }

    if args.out is not None:
        report = build_multi_report(
            summary_rows=summary_rows, aggregate=aggregate,
            trace_entries=trace_entries, map_meta=map_meta,
        )
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(report, encoding="utf-8")
        print(f"[report] wrote {args.out}")

    if args.json is not None:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        with open(args.json, "w", encoding="utf-8") as f:
            json.dump(metrics, f, indent=1)
        print(f"[json] wrote {args.json}")

    agg_tf = aggregate.get("teacher_forced")
    if agg_tf:
        b = agg_tf["buckets"]["all"]
        print(f"[pooled teacher-forced] {b['n']:,} hero-ticks | "
              f"Δpx med {_fmt(b['dpx']['median'], 4)} p95 {_fmt(b['dpx']['p95'], 4)} "
              f"max {_fmt(b['dpx']['max'], 4)} | Δyaw° med {_fmt(b['dyaw']['median'], 2)} "
              f"p95 {_fmt(b['dyaw']['p95'], 2)} | ΔHP p95 {_fmt(b['dhp']['p95'], 2)}")
    for label, key in (("open-loop 3s", "open_loop_short"), ("open-loop 10s", "open_loop_long")):
        pooled = aggregate.get(key)
        if not pooled:
            continue
        a = pooled["aggregate"]
        print(f"[pooled {label}] {a['hero_ticks']:,} clean hero-ticks | "
              f"Δpx med {_fmt(a['dpx']['median'], 3)} p95 {_fmt(a['dpx']['p95'], 3)} "
              f"max {_fmt(a['dpx']['max'], 3)} | Δyaw° med {_fmt(a['dyaw']['median'], 2)} "
              f"p95 {_fmt(a['dyaw']['p95'], 2)} | ΔHP p95 {_fmt(a['dhp']['p95'], 2)}")
    print(f"[multi gates] {len(paths)} traces, {total_fail} failing gates | "
          f"total {time.perf_counter() - t_start:.2f}s")
    if args.strict and total_fail > 0:
        return 1
    return 0


def main(argv: Optional[Sequence[str]] = None) -> int:
    args = parse_args(argv)
    t_start = time.perf_counter()
    map_meta = _read_json_if_exists(DEFAULT_MAP_META) or DEFAULT_MAP_META_DICT
    if args.traces is not None or args.trace_dir is not None:
        if args.traces is not None:
            paths = [Path(p) for p in args.traces]
        else:
            paths = sorted(Path(args.trace_dir).glob(args.trace_glob))
        if not paths:
            print("[error] no .d2rep traces matched for multi-trace mode", file=sys.stderr)
            return 2
        return _run_multi_trace(args, paths, map_meta, t_start)
    trace = D2RepTrace(args.trace)
    engine = ParityEngine(trace, args.lib, args.map)
    mapper = OrderMapper(trace)

    tf = None
    ol_short = None
    ol_long = None
    ghost = None
    speed_audit = compute_speed_audit(trace, engine)

    g0 = trace.game_time_zero_idx
    min_start_idx = int(np.searchsorted(
        trace.ticks["game_time_sec"],
        float(args.window_start_min_sec),
        side="left",
    )) if args.mode != "teacher-forced" else g0
    if min_start_idx < 0:
        min_start_idx = g0

    try:
        if args.mode in ("all", "teacher-forced"):
            tf = run_teacher_forced(
                trace, engine, stride=max(1, int(args.stride)),
                max_ticks=args.max_ticks,
            )
        if args.mode in ("all", "open-loop"):
            ol_short = run_open_loop_windows(
                trace, engine, mapper,
                window_len=int(args.open_loop_ticks),
                n_windows=int(args.open_loop_windows),
                start_min_idx=min_start_idx,
            )
            if int(args.open_loop_long_ticks) != int(args.open_loop_ticks):
                ol_long = run_open_loop_windows(
                    trace, engine, mapper,
                    window_len=int(args.open_loop_long_ticks),
                    n_windows=int(args.open_loop_windows),
                    start_min_idx=min_start_idx,
                )
        if args.export_ghost_json is not None:
            ghost = export_ghost_overlay(
                trace, engine, mapper, args.export_ghost_json,
                start_idx=args.ghost_start_idx,
                num_frames=int(args.ghost_ticks),
            )
    finally:
        engine.destroy()

    gates = evaluate_gates(trace, tf, ol_short, ol_long)
    combat_audit = compute_combat_macro_audit(trace, tf, ol_short, ol_long)
    per_hero_breakdown = build_per_hero_breakdown(tf, ol_short, ol_long)

    metrics: Dict[str, Any] = _trace_metrics_dict(
        trace, mapper, map_meta, speed_audit, tf, ol_short, ol_long,
        ghost, gates, combat_audit, per_hero_breakdown,
    )
    metrics["total_elapsed_sec"] = _round(time.perf_counter() - t_start, 3)

    out_path = args.out
    if out_path is None and args.mode == "all":
        out_path = DEFAULT_OUT
    if out_path is not None:
        report = build_report(
            trace=trace, engine=engine, mapper=mapper, map_meta=map_meta,
            tf=tf, ol_short=ol_short, ol_long=ol_long,
            speed_audit=speed_audit, ghost=ghost, gates=gates,
            combat_audit=combat_audit,
        )
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(report, encoding="utf-8")
        print(f"[report] wrote {out_path}")

    if args.json is not None:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        with open(args.json, "w", encoding="utf-8") as f:
            json.dump(metrics, f, indent=1)
        print(f"[json] wrote {args.json}")

    # Console summary.
    print(f"[loader] {trace.load_time_ms:.2f} ms | {trace.num_ticks} ticks | "
          f"{trace.num_orders} orders | {trace.num_creeps} creep samples")
    if tf is not None:
        b = tf["buckets"]["all"]
        mv = tf["buckets"]["moving"]
        st = tf["buckets"]["stationary"]
        oc = tf["buckets"]["order_change"]
        print(f"[teacher-forced] {b['n']} hero-ticks | Δpx med {b['dpx']['median']:.4f} "
              f"mean {b['dpx']['mean']:.4f} p95 {b['dpx']['p95']:.4f} "
              f"p99 {b['dpx']['p99']:.4f} max {b['dpx']['max']:.4f} | "
              f"Δpos_u med {b['du']['median']:.3f} p95 {b['du']['p95']:.3f} | "
              f"Δyaw° med {b['dyaw']['median']:.2f} p95 {b['dyaw']['p95']:.2f} | "
              f"moving Δpx med {mv['dpx']['median']:.4f} p95 {mv['dpx']['p95']:.4f} | "
              f"stationary med {st['dpx']['median']:.4f} | order-change med {oc['dpx']['median']:.4f}")
        print(f"[teacher-forced causes] " + ", ".join(
            f"{c['cause']}={c['hero_ticks']} ({c['total_du_u']:.0f}u)"
            for c in tf["causes"][:6]
        ))
    for label, ol in (("open-loop 3s", ol_short), ("open-loop 10s", ol_long)):
        if ol is None:
            continue
        agg = ol["aggregate"]
        print(f"[{label}] {ol['n_windows']} windows x {ol['window_len_ticks']} ticks | "
              f"{agg['hero_ticks']} hero-ticks | Δpx med {agg['dpx']['median']:.3f} "
              f"p95 {agg['dpx']['p95']:.3f} max {agg['dpx']['max']:.3f} | "
              f"Δpos_u med {agg['du']['median']:.2f} p95 {agg['du']['p95']:.2f} | "
              f"Δyaw° med {agg['dyaw']['median']:.2f} p95 {agg['dyaw']['p95']:.2f} | "
              f"ΔHP p95 {agg['dhp']['p95']:.2f} ΔMP p95 {agg['dmp']['p95']:.2f}")
        if ol is ol_long:
            print("[open-loop 10s causes] " + ", ".join(
                f"{c['cause']}={c['hero_ticks']} ({c['total_step_err_u']:.0f}u)"
                for c in ol["causes"][:6]
            ))
        for w in ol["windows"]:
            print(f"  win{w['window']:02d} t0={w['start_game_time_sec']:6.1f}s "
                  f"ticks={w['start_tick']}..{w['end_tick']} Δpx med={w['dpx']['median']:.3f} "
                  f"p95={w['dpx']['p95']:.3f} max={w['dpx']['max']:.2f} "
                  f"ΔHP p95={w['dhp']['p95']:.1f} ΔMP p95={w['dmp']['p95']:.1f}")
    print("[speed audit] hero: ms -> inferred u/s (ratio), modes")
    for h in speed_audit["heroes"]:
        modes = ",".join(f"{s}x{c}" for s, c in h["top_mode_speeds"][:3])
        print(f"  {h['slot']} {h['hero']:14s} {h['move_speed']:.0f} -> {h['inferred_speed']:.1f} u/s "
              f"(ratio {h['ratio']:.3f}, Δ{h['delta_u_s']:+.1f}) modes[{modes}] "
              f"x1.25={h['mode_1_25x_ticks']} +45={h['mode_plus45_ticks']} "
              f"leap={h['leap_ticks_gt_1_35x']} yaw_max={h['trace_yaw_nonzero_max_deg']:.1f}° "
              f"(engine {h['engine_max_turn_deg_per_tick']:.1f}°)")
    if ghost is not None:
        print(f"[ghost] {ghost['path']} | {ghost['num_frames']} frames "
              f"ticks {ghost['start_tick']}..{ghost['end_tick']} "
              f"({ghost['start_game_time_sec']:.1f}..{ghost['end_game_time_sec']:.1f}s) "
              f"| {ghost['size_bytes']/1e6:.2f} MB | final Δpx med "
              f"{ghost['final_frame_dpx']['median']:.2f} p95 {ghost['final_frame_dpx']['p95']:.2f}")
    fail = sum(1 for g in gates if g["status"] == "FAIL")
    print(f"[gates] {len(gates) - fail}/{len(gates)} PASS, {fail} FAIL "
          f"| total {time.perf_counter() - t_start:.2f}s")
    for g in gates:
        print(f"  {g['status']:4s} {g['name']}: "
              f"{_fmt(g['measured'], 3) if g['measured'] is not None else 'n/a'} "
              f"{g['op']} {_fmt(g['threshold'], 3)} {g['unit']}")
    trace.close()
    if args.strict and fail > 0:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
