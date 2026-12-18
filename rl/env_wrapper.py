"""ctypes binding + PyTorch vectorized environment for the dota2.c simulation engine.

Supports both `build/libdota2_cpu.so` (zero-copy numpy/torch views) and
`build/libdota2_cuda.so` (zero-copy CUDA tensors exposed via
``__cuda_array_interface__`` / CuPy, stepped through ``d2_step_batch_device``).

Also provides:
  * factored action decoder (compact cmd / aim / target policy outputs -> D2Action)
  * a rule-based Scripted Shadow Fiend bot used both as web opponent and RL eval baseline.
"""

from __future__ import annotations

import ctypes
import math
import os
import re
from enum import IntEnum
from pathlib import Path
from typing import Optional, Sequence, Tuple, Union

import numpy as np

try:
    from real_state_ctypes import (
        D2RealDotaState,
        D2_ENTITY_FEAT,
        D2_ENTITY_MAX,
        D2_ENTITY_OBS_DIM,
        D2_GLOBAL_FEAT,
    )
except ImportError:
    from rl.real_state_ctypes import (  # type: ignore
        D2RealDotaState,
        D2_ENTITY_FEAT,
        D2_ENTITY_MAX,
        D2_ENTITY_OBS_DIM,
        D2_GLOBAL_FEAT,
    )

try:  # torch is optional for the lightweight web server
    import torch
except Exception:  # pragma: no cover
    torch = None  # type: ignore

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_CPU_LIB = REPO_ROOT / "build" / "libdota2_cpu.so"
DEFAULT_CUDA_LIB = REPO_ROOT / "build" / "libdota2_cuda.so"

# ---------------------------------------------------------------------------
# Engine constants (must mirror include/dota2.h)
# ---------------------------------------------------------------------------
D2_TICK_HZ = 30.0
D2_DT = 1.0 / 30.0
D2_ACTION_REPEAT = 4
D2_MAP_HALF = 8192.0
D2_NAV_SIZE = 256
D2_NAV_CELL = 64.0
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

CMD_NOOP = 0
CMD_MOVE = 1
CMD_STOP = 2
CMD_ATTACK_HERO = 3
CMD_ATTACK_CREEP = 4
CMD_ATTACK_TOWER = 5
CMD_CAST_Q = 6
CMD_CAST_W = 7
CMD_CAST_E = 8
CMD_CAST_R = 9
CMD_USE_ITEM = 10
CMD_BUY_ITEM = 11
CMD_BUYBACK = 12
CMD_PLACE_WARD = 13
CMD_ATTACK_ROSHAN = 14
CMD_LEVEL_UP = 15
CMD_TP_SCROLL = 16
CMD_GLYPH = 17
CMD_COURIER = 18
CMD_CAST_D = 19
CMD_CAST_F = 20
CMD_TOGGLE_ITEM = 21
CMD_SWAP_SLOT = 22
CMD_INTERACT = 23
NUM_CMD = 12  # 1v1 SF policy head size (kept for checkpoint compatibility)
NUM_CMD_5V5 = 19
NUM_CMD_FULL = 24

# Full command enum aliases matching include/dota2.h (0..23).
D2_CMD_NOOP = CMD_NOOP
D2_CMD_MOVE = CMD_MOVE
D2_CMD_STOP = CMD_STOP
D2_CMD_ATTACK_HERO = CMD_ATTACK_HERO
D2_CMD_ATTACK_CREEP = CMD_ATTACK_CREEP
D2_CMD_ATTACK_TOWER = CMD_ATTACK_TOWER
D2_CMD_CAST_Q = CMD_CAST_Q
D2_CMD_CAST_W = CMD_CAST_W
D2_CMD_CAST_E = CMD_CAST_E
D2_CMD_CAST_R = CMD_CAST_R
D2_CMD_USE_ITEM = CMD_USE_ITEM
D2_CMD_BUY_ITEM = CMD_BUY_ITEM
D2_CMD_BUYBACK = CMD_BUYBACK
D2_CMD_PLACE_WARD = CMD_PLACE_WARD
D2_CMD_ATTACK_ROSHAN = CMD_ATTACK_ROSHAN
D2_CMD_LEVEL_UP = CMD_LEVEL_UP
D2_CMD_TP_SCROLL = CMD_TP_SCROLL
D2_CMD_GLYPH = CMD_GLYPH
D2_CMD_COURIER = CMD_COURIER
D2_CMD_CAST_D = CMD_CAST_D
D2_CMD_CAST_F = CMD_CAST_F
D2_CMD_TOGGLE_ITEM = CMD_TOGGLE_ITEM
D2_CMD_SWAP_SLOT = CMD_SWAP_SLOT
D2_CMD_INTERACT = CMD_INTERACT


class D2CmdType(IntEnum):
    """Mirror of `enum D2CmdType` in include/dota2.h (commands 0..18)."""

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
    D2_CMD_LEVEL_UP = 15
    D2_CMD_TP_SCROLL = 16
    D2_CMD_GLYPH = 17
    D2_CMD_COURIER = 18
    NOOP = 0
    MOVE = 1
    STOP = 2
    ATTACK_HERO = 3
    ATTACK_CREEP = 4
    ATTACK_TOWER = 5
    CAST_Q = 6
    CAST_W = 7
    CAST_E = 8
    CAST_R = 9
    USE_ITEM = 10
    BUY_ITEM = 11
    BUYBACK = 12
    PLACE_WARD = 13
    ATTACK_ROSHAN = 14
    LEVEL_UP = 15
    TP_SCROLL = 16
    GLYPH = 17
    COURIER = 18

ITEM_SALVE = 0
ITEM_MANGO = 1
ITEM_FAERIE = 2
ITEM_BOTTLE = 3
BUY_SALVE = 0
BUY_MANGO = 1
BUY_FAERIE = 2
BUY_BRANCH = 3
BUY_BOOTS = 4
BUY_BOTTLE = 5

# Extended Patch 7.42 item registry (src/sim/items/item_registry_ext.cuh).
D2_NUM_ITEMS_EXT_742 = 67
MAX_ITEM_ID = 66
ITEM_REGISTRY_EXT_PATH = REPO_ROOT / "src" / "sim" / "items" / "item_registry_ext.cuh"
_ITEM_REG_LINE_RE = re.compile(
    r"^\s*\{\s*(\d+)\s*,\s*(\d+)\s*,.*?/\*\s*([A-Za-z0-9_]+)\s*\*/", re.MULTILINE
)


def _load_item_registry_ext(path: Path = ITEM_REGISTRY_EXT_PATH):
    names = {}
    costs = {}
    try:
        text = Path(path).read_text(encoding="utf-8")
        for sid, scost, sname in _ITEM_REG_LINE_RE.findall(text):
            iid = int(sid)
            if 1 <= iid <= MAX_ITEM_ID:
                names[iid] = sname.lower()
                costs[iid] = int(scost)
    except OSError:
        pass
    return dict(sorted(names.items())), dict(sorted(costs.items()))


ITEM_NAMES_66, ITEM_COSTS_66 = _load_item_registry_ext()

# Shadow Fiend spell constants (for the scripted bot / UI)
SF_RAZE_RANGE = (200.0, 450.0, 700.0)
SF_RAZE_CD = 10.0  # Q/W/E independent 10s charges in Dota 2 (engine specific)
SF_REQUIEM_RANGE = 1000.0

# ---------------------------------------------------------------------------
# Stage 3 hero roster helpers (parsed from include/dota2_heroes_742.h)
# ---------------------------------------------------------------------------
HEROES_HEADER_PATH = REPO_ROOT / "include" / "dota2_heroes_742.h"
ABILITIES_HEADER_PATH = REPO_ROOT / "include" / "dota2_abilities_742.h"

# Fallback for the 20 OpenAI-Five heroes in case the generated header is absent.
HERO_NAMES_FALLBACK = {
    1: "antimage",
    2: "axe",
    5: "crystal_maiden",
    6: "drow_ranger",
    7: "earthshaker",
    8: "juggernaut",
    11: "nevermore",
    18: "sven",
    19: "tiny",
    21: "windrunner",
    22: "zuus",
    25: "lina",
    26: "lion",
    30: "witch_doctor",
    31: "lich",
    35: "sniper",
    37: "warlock",
    39: "queenofpain",
    44: "phantom_assassin",
    47: "viper",
}

# Compact HUD labels for the 20 OpenAI-Five heroes.
HERO_LABELS_742 = {
    1: "AM",
    2: "Axe",
    5: "CM",
    6: "Drow",
    7: "ES",
    8: "Jugg",
    11: "SF",
    18: "Sven",
    19: "Tiny",
    21: "WR",
    22: "Zeus",
    25: "Lina",
    26: "Lion",
    30: "WD",
    31: "Lich",
    35: "Sniper",
    37: "Warlock",
    39: "QoP",
    44: "PA",
    47: "Viper",
}

DEFAULT_5V5_LINEUP = [1, 11, 7, 5, 25, 8, 39, 2, 26, 30]

# Engine's 2-1-2 lane assignment per slot (mirrors d2_sim_slot_lane_5v5).
SLOT_LANE_5V5 = (2, 1, 0, 2, 0, 0, 1, 2, 0, 2)

# 3-lane world waypoints (Radiant base -> Dire base), exact 7.42 engine geometry.
LANE_WAYPOINTS_5V5 = (
    (
        (-6000.0, -5200.0), (-6000.0, -4000.0), (-6000.0, -1500.0),
        (-6000.0, 1500.0), (-6100.0, 5400.0), (-1700.0, 5800.0),
        (1600.0, 5900.0), (4300.0, 6000.0), (5800.0, 5800.0),
    ),
    (
        (-6000.0, -6000.0), (-5200.0, -5200.0), (-4000.0, -4000.0),
        (-2400.0, -2400.0), (0.0, 0.0), (2400.0, 2400.0),
        (4000.0, 4000.0), (5200.0, 5200.0), (6000.0, 6000.0),
    ),
    (
        (-5800.0, -6000.0), (-4300.0, -6000.0), (-1600.0, -6000.0),
        (1700.0, -6000.0), (5800.0, -5600.0), (6000.0, -1500.0),
        (6000.0, 1500.0), (6000.0, 4000.0), (5800.0, 5800.0),
    ),
)

WARD_SPOTS_5V5 = (
    (-1400.0, 1300.0),   # top river / rune top
    (-350.0, 350.0),     # mid river
    (1300.0, -1400.0),   # bot river / rune bot
)
ROSHAN_PIT_5V5 = (-2400.0, 1800.0)
FOUNTAIN_RADIANT_5V5 = (-6800.0, -6600.0)
FOUNTAIN_DIRE_5V5 = (6900.0, 6500.0)
SECRET_SHOP_RADIANT_5V5 = (-4700.0, 1250.0)
SECRET_SHOP_DIRE_5V5 = (4800.0, -1350.0)

# Secret-shop gated items (mirror d2_item_requires_secret_shop).
ITEM_SECRET_SHOP_IDS = frozenset({
    47, 49, 50, 51, 52, 53, 54, 55, 56, 57, 59, 61, 62, 64, 65, 66,
})

# 5v5 item builds (registry IDs 1..66), ordered early -> late game.
ITEM_BUILDS_5V5 = {
    0: (5, 1, 26, 34, 48, 49),   # carry: Wand -> Power Treads -> Blink -> BKB -> Deso -> Daedalus
    1: (5, 1, 26, 34, 49, 51),   # mid:   Wand -> Power Treads -> Blink -> BKB -> Daedalus -> Butterfly
    2: (5, 2, 34, 26, 50, 54),   # offlane: Wand -> Phase -> BKB -> Blink -> MKB -> Heart
    3: (5, 3, 15, 26, 34, 20),   # soft support: Wand -> Arcane -> Glimmer -> Blink -> BKB -> Pipe
    4: (5, 3, 18, 15, 26, 34),   # hard support: Wand -> Arcane -> Mek -> Glimmer -> Blink -> BKB
}

_HERO_NAME_RE = re.compile(r'\{\s*(\d+)\s*,\s*"([^"]+)"')
_KIT_RE = re.compile(
    r"\n    \{ (\d+),\n"
    r"      \{ (D2_OP_\w+),.*?\n"
    r"      \{ (D2_OP_\w+),.*?\n"
    r"      \{ (D2_OP_\w+),.*?\n"
    r"      \{ (D2_OP_\w+),"
)


def _load_hero_names_742(path: Path = HEROES_HEADER_PATH) -> dict:
    names = dict(HERO_NAMES_FALLBACK)
    try:
        text = Path(path).read_text(encoding="utf-8")
        for hid, name in _HERO_NAME_RE.findall(text):
            names[int(hid)] = name
    except OSError:
        pass
    return dict(sorted(names.items()))


def _load_ability_active_742(path: Path = ABILITIES_HEADER_PATH) -> dict:
    """hero_id -> tuple(bool active for Q, W, E, R)."""
    active = {0: (True, True, True, True)}
    try:
        text = Path(path).read_text(encoding="utf-8")
        fallback = []
        for hid, q, w, e, r in _KIT_RE.findall(text):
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


HERO_NAMES_742 = _load_hero_names_742()
HERO_ABILITY_ACTIVE_742 = _load_ability_active_742()


def hero_name(hero_id: int) -> str:
    """Stable npc_dota_hero_* short name for a 7.42 hero id."""
    return HERO_NAMES_742.get(int(hero_id), f"hero_{int(hero_id)}")


def hero_label(hero_id: int) -> str:
    """Compact HUD label (AM, SF, ES, CM, QoP, ...)."""
    hid = int(hero_id)
    if hid in HERO_LABELS_742:
        return HERO_LABELS_742[hid]
    name = hero_name(hid)
    parts = [p for p in name.split("_") if p]
    if len(parts) > 1:
        return "".join(p[0].upper() for p in parts)[:4]
    return name[:4].capitalize()


# ---------------------------------------------------------------------------
# ctypes structs (single ABI source: include/dota2.h)
# ---------------------------------------------------------------------------


class D2Action(ctypes.Structure):
    _fields_ = [
        ("cmd", ctypes.c_int32),
        ("tx", ctypes.c_float),
        ("ty", ctypes.c_float),
        ("target_idx", ctypes.c_int32),
    ]


_D2_ACTION_DTYPE = np.dtype(
    [("cmd", "<i4"), ("tx", "<f4"), ("ty", "<f4"), ("target_idx", "<i4")], align=False
)
assert ctypes.sizeof(D2Action) == _D2_ACTION_DTYPE.itemsize == 16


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
        ("x", ctypes.c_float),
        ("y", ctypes.c_float),
        ("z", ctypes.c_float),
        ("yaw", ctypes.c_float),
        ("hp", ctypes.c_float),
        ("max_hp", ctypes.c_float),
        ("mp", ctypes.c_float),
        ("max_mp", ctypes.c_float),
        ("move_speed", ctypes.c_float),
        ("base_dmg", ctypes.c_float),
        ("armor", ctypes.c_float),
        ("attack_range", ctypes.c_float),
        ("attack_cd", ctypes.c_float),
        ("attack_windup", ctypes.c_float),
        ("attack_target_kind", ctypes.c_int32),
        ("attack_target_idx", ctypes.c_int32),
        ("cast_windup", ctypes.c_float),
        ("cast_ability", ctypes.c_int32),
        ("cd_q", ctypes.c_float),
        ("cd_w", ctypes.c_float),
        ("cd_e", ctypes.c_float),
        ("cd_r", ctypes.c_float),
        ("raze_stack_timer", ctypes.c_float),
        ("raze_stacks", ctypes.c_int32),
        ("souls", ctypes.c_int32),
        ("level", ctypes.c_int32),
        ("xp", ctypes.c_float),
        ("gold", ctypes.c_float),
        ("cs", ctypes.c_int32),
        ("denies", ctypes.c_int32),
        ("kills", ctypes.c_int32),
        ("deaths", ctypes.c_int32),
        ("respawn_timer", ctypes.c_float),
        ("salve_timer", ctypes.c_float),
        ("bottle_timer", ctypes.c_float),
        ("items", ctypes.c_int32 * 6),
        ("move_tx", ctypes.c_float),
        ("move_ty", ctypes.c_float),
        ("moving", ctypes.c_uint8),
        ("alive", ctypes.c_uint8),
        ("team", ctypes.c_uint8),
        ("vis_mask", ctypes.c_uint8),
        ("hero_id", ctypes.c_int32),
        ("stun_timer", ctypes.c_float),
        ("slow_timer", ctypes.c_float),
        ("slow_pct", ctypes.c_float),
        ("silence_timer", ctypes.c_float),
        ("bkb_timer", ctypes.c_float),
        ("buyback_cd", ctypes.c_float),
        ("magic_resist", ctypes.c_float),
        ("attack_point", ctypes.c_float),
        ("bat", ctypes.c_float),
        ("proj_speed", ctypes.c_float),
        ("turn_rate", ctypes.c_float),
        ("lane", ctypes.c_uint8),
        ("has_aegis", ctypes.c_uint8),
        ("_pad_s3", ctypes.c_uint8 * 2),
        # Stage 4: full macro inventory, level-up, TP, Aegis/Cheese/Shard
        ("inv_items", ctypes.c_int32 * 6),
        ("inv_cd", ctypes.c_float * 6),
        ("inv_charges", ctypes.c_int32 * 6),
        ("stash_items", ctypes.c_int32 * 6),
        ("skill_points", ctypes.c_int32),
        ("tp_cd", ctypes.c_float),
        ("tp_channel", ctypes.c_float),
        ("tp_tx", ctypes.c_float),
        ("tp_ty", ctypes.c_float),
        ("aegis_reincarnate_timer", ctypes.c_float),
        ("stat_bonus_pts", ctypes.c_int32),
        ("has_cheese", ctypes.c_uint8),
        ("has_refresher_shard", ctypes.c_uint8),
        ("invis", ctypes.c_uint8),
        ("revealed", ctypes.c_uint8),
    ]


class D2Creep(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float),
        ("y", ctypes.c_float),
        ("z", ctypes.c_float),
        ("hp", ctypes.c_float),
        ("max_hp", ctypes.c_float),
        ("dmg", ctypes.c_float),
        ("armor", ctypes.c_float),
        ("attack_range", ctypes.c_float),
        ("attack_cd", ctypes.c_float),
        ("aggro_timer", ctypes.c_float),
        ("aggro_hero", ctypes.c_int32),
        ("alive", ctypes.c_uint8),
        ("team", ctypes.c_uint8),
        ("is_ranged", ctypes.c_uint8),
        ("vis_mask", ctypes.c_uint8),
        ("lane", ctypes.c_uint8),
        ("wp_idx", ctypes.c_uint8),
        ("camp_id", ctypes.c_uint8),
        ("is_neutral", ctypes.c_uint8),
    ]


class D2Tower(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float),
        ("y", ctypes.c_float),
        ("z", ctypes.c_float),
        ("hp", ctypes.c_float),
        ("max_hp", ctypes.c_float),
        ("dmg", ctypes.c_float),
        ("armor", ctypes.c_float),
        ("attack_range", ctypes.c_float),
        ("attack_cd", ctypes.c_float),
        ("target_kind", ctypes.c_int32),
        ("target_idx", ctypes.c_int32),
        ("alive", ctypes.c_uint8),
        ("team", ctypes.c_uint8),
        ("tier", ctypes.c_uint8),
        ("lane", ctypes.c_uint8),
    ]


class D2Projectile(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float),
        ("y", ctypes.c_float),
        ("speed", ctypes.c_float),
        ("dmg", ctypes.c_float),
        ("src_kind", ctypes.c_int32),
        ("src_idx", ctypes.c_int32),
        ("dst_kind", ctypes.c_int32),
        ("dst_idx", ctypes.c_int32),
        ("active", ctypes.c_uint8),
        ("team", ctypes.c_uint8),
        ("is_deny", ctypes.c_uint8),
        ("highground_miss", ctypes.c_uint8),
    ]


class D2Rune(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float),
        ("y", ctypes.c_float),
        ("active", ctypes.c_uint8),
        ("rune_type", ctypes.c_uint8),
        ("_pad", ctypes.c_uint8 * 2),
    ]


class D2Roshan(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float),
        ("y", ctypes.c_float),
        ("hp", ctypes.c_float),
        ("max_hp", ctypes.c_float),
        ("dmg", ctypes.c_float),
        ("armor", ctypes.c_float),
        ("attack_cd", ctypes.c_float),
        ("respawn_timer", ctypes.c_float),
        ("death_count", ctypes.c_int32),
        ("aegis_carrier", ctypes.c_int32),
        ("aegis_timer", ctypes.c_float),
        ("alive", ctypes.c_uint8),
        ("_pad", ctypes.c_uint8 * 3),
    ]


class D2Ward(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float),
        ("y", ctypes.c_float),
        ("timer", ctypes.c_float),
        ("team", ctypes.c_uint8),
        ("ward_type", ctypes.c_uint8),
        ("active", ctypes.c_uint8),
        ("_pad", ctypes.c_uint8),
    ]


class D2Courier(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float),
        ("y", ctypes.c_float),
        ("z", ctypes.c_float),
        ("hp", ctypes.c_float),
        ("max_hp", ctypes.c_float),
        ("move_speed", ctypes.c_float),
        ("respawn_timer", ctypes.c_float),
        ("burst_cd", ctypes.c_float),
        ("burst_timer", ctypes.c_float),
        ("target_x", ctypes.c_float),
        ("target_y", ctypes.c_float),
        ("cargo", ctypes.c_int32 * 6),
        ("alive", ctypes.c_uint8),
        ("team", ctypes.c_uint8),
        ("flying", ctypes.c_uint8),
        ("state", ctypes.c_uint8),
        ("owner_slot", ctypes.c_uint8),
        ("_pad", ctypes.c_uint8 * 3),
    ]


class D2Barracks(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float),
        ("y", ctypes.c_float),
        ("z", ctypes.c_float),
        ("hp", ctypes.c_float),
        ("max_hp", ctypes.c_float),
        ("armor", ctypes.c_float),
        ("alive", ctypes.c_uint8),
        ("team", ctypes.c_uint8),
        ("lane", ctypes.c_uint8),
        ("is_ranged", ctypes.c_uint8),
    ]


class D2DroppedItem(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float),
        ("y", ctypes.c_float),
        ("timer", ctypes.c_float),
        ("item_kind", ctypes.c_int32),
        ("active", ctypes.c_uint8),
        ("_pad", ctypes.c_uint8 * 3),
    ]


class D2Modifier(ctypes.Structure):
    _fields_ = [
        ("mod_id", ctypes.c_uint16),
        ("active", ctypes.c_uint8),
        ("flags", ctypes.c_uint8),
        ("caster_slot", ctypes.c_int8),
        ("stacks", ctypes.c_uint8),
        ("max_stacks", ctypes.c_uint8),
        ("dot_dmg_type", ctypes.c_uint8),
        ("remaining", ctypes.c_float),
        ("duration", ctypes.c_float),
        ("tick_interval", ctypes.c_float),
        ("tick_accum", ctypes.c_float),
        ("dot_dmg", ctypes.c_float),
        ("delta_armor", ctypes.c_float),
        ("delta_mr", ctypes.c_float),
        ("delta_ms_flat", ctypes.c_float),
        ("delta_ms_pct", ctypes.c_float),
        ("delta_as", ctypes.c_float),
        ("delta_dmg", ctypes.c_float),
        ("delta_evasion", ctypes.c_float),
        ("delta_status_res", ctypes.c_float),
        ("state_mask", ctypes.c_uint32),
    ]


class D2HeroModBank(ctypes.Structure):
    _fields_ = [("mods", D2Modifier * D2_MAX_MODS_PER_HERO)]


class D2Thinker(ctypes.Structure):
    _fields_ = [
        ("effect_id", ctypes.c_uint16),
        ("active", ctypes.c_uint8),
        ("team", ctypes.c_uint8),
        ("caster_slot", ctypes.c_int8),
        ("dmg_type", ctypes.c_uint8),
        ("pierces_bkb", ctypes.c_uint8),
        ("apply_mod_flags", ctypes.c_uint8),
        ("x", ctypes.c_float),
        ("y", ctypes.c_float),
        ("radius", ctypes.c_float),
        ("delay", ctypes.c_float),
        ("duration", ctypes.c_float),
        ("interval", ctypes.c_float),
        ("tick_accum", ctypes.c_float),
        ("dmg", ctypes.c_float),
        ("apply_mod_id", ctypes.c_uint16),
        ("_pad", ctypes.c_uint16),
        ("apply_mod_dur", ctypes.c_float),
        ("apply_state_mask", ctypes.c_uint32),
        ("apply_ms_pct", ctypes.c_float),
    ]


class D2LinearWave(ctypes.Structure):
    _fields_ = [
        ("effect_id", ctypes.c_uint16),
        ("active", ctypes.c_uint8),
        ("team", ctypes.c_uint8),
        ("caster_slot", ctypes.c_int8),
        ("dmg_type", ctypes.c_uint8),
        ("pierces_bkb", ctypes.c_uint8),
        ("_pad", ctypes.c_uint8),
        ("x", ctypes.c_float),
        ("y", ctypes.c_float),
        ("vx", ctypes.c_float),
        ("vy", ctypes.c_float),
        ("start_radius", ctypes.c_float),
        ("end_radius", ctypes.c_float),
        ("traveled", ctypes.c_float),
        ("max_dist", ctypes.c_float),
        ("dmg", ctypes.c_float),
        ("hit_hero_mask", ctypes.c_uint16),
        ("apply_mod_id", ctypes.c_uint16),
        ("apply_mod_dur", ctypes.c_float),
        ("apply_state_mask", ctypes.c_uint32),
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


class D2EnvState(ctypes.Structure):
    _fields_ = [
        ("rng_state", ctypes.c_uint32),
        ("tick", ctypes.c_int32),
        ("game_time", ctypes.c_float),
        ("mode", ctypes.c_int32),
        ("next_wave_tick", ctypes.c_int32),
        ("winner", ctypes.c_int32),
        ("num_heroes", ctypes.c_int32),
        ("num_towers", ctypes.c_int32),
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
        ("glyph_cd", ctypes.c_float * 2),
        ("glyph_timer", ctypes.c_float * 2),
        ("mega_creeps", ctypes.c_uint8 * 2),
        ("_pad_m", ctypes.c_uint8 * 2),
        ("ext", D2HeroExtState),
        ("real", D2RealDotaState),
    ]


assert ctypes.sizeof(D2Hero) == 356
assert ctypes.sizeof(D2Creep) == 52
assert ctypes.sizeof(D2Tower) == 48
assert ctypes.sizeof(D2Projectile) == 36
assert ctypes.sizeof(D2Rune) == 12
assert ctypes.sizeof(D2Roshan) == 48
assert ctypes.sizeof(D2Ward) == 16
assert ctypes.sizeof(D2Courier) == 76
assert ctypes.sizeof(D2Barracks) == 28
assert ctypes.sizeof(D2DroppedItem) == 20
assert ctypes.sizeof(D2Modifier) == 64
assert ctypes.sizeof(D2Thinker) == 56
assert ctypes.sizeof(D2LinearWave) == 60
assert ctypes.sizeof(D2HeroExtState) == 14072
assert ctypes.sizeof(D2RealDotaState) == 13904
assert ctypes.sizeof(D2EnvState) == 40128

# ---------------------------------------------------------------------------
# Observation layout constants (mirror d2_sim_build_obs in src/sim/dota_sim.cuh)
#   Self(24) + Enemy(20) + Towers(10) + Creeps(12*8=96) + Runes(6) + Global(4) = 160
# All features are normalized by the simulator; the helpers below document the
# exact de-normalization factors used by the scripted bot / web client.
# ---------------------------------------------------------------------------
OBS_DIM = D2_OBS_DIM
OBS_SELF = 0        # 24 floats
OBS_ENEMY = 24      # 20 floats
OBS_TOWERS = 44     # 10 floats (own tower 5 + enemy tower 5)
OBS_CREEPS = 54     # 96 floats (12 nearest * 8)
OBS_RUNES = 150     # 6 floats (2 rune spots * 3)
OBS_GLOBAL = 156    # 4 floats

# Self block (24): x/8192, y/8192, z/512, yaw/pi, hp_frac, mp_frac, mspeed/400,
# dmg/100, armor/20, atk_range/1000, atk_cd/2, atk_windup*2, cast_windup/2,
# cast_ability/4, cd_q/10, cd_w/10, cd_e/10, cd_r/120, raze_stacks/4, souls/20,
# level/30, gold/1000, cs/100, alive
SELF_X, SELF_Y, SELF_Z, SELF_YAW = 0, 1, 2, 3
SELF_HP_FRAC, SELF_MP_FRAC, SELF_MS, SELF_DMG = 4, 5, 6, 7
SELF_ARMOR, SELF_ATK_RANGE, SELF_ATTACK_CD, SELF_ATTACK_WINDUP = 8, 9, 10, 11
SELF_CAST_WINDUP, SELF_CAST_ABILITY = 12, 13
SELF_CD_Q, SELF_CD_W, SELF_CD_E, SELF_CD_R = 14, 15, 16, 17
SELF_RAZE_STACKS, SELF_SOULS, SELF_LEVEL = 18, 19, 20
SELF_GOLD, SELF_CS, SELF_ALIVE = 21, 22, 23

# Enemy block (20, FoW-masked -> all zeros when not visible):
# rel_dx/1800, rel_dy/1800, rel_z/256, dist/1800, hp_frac, mp_frac, yaw/pi,
# dmg/100, armor/20, atk_range/1000, atk_cd/2, atk_windup*2, cast_windup/2,
# cast_ability/4, cd_q/10, cd_w/10, cd_e/10, raze_stacks/4, souls/20, level/30
ENEMY_DX, ENEMY_DY, ENEMY_DZ, ENEMY_DIST = 24, 25, 26, 27
ENEMY_HP_FRAC, ENEMY_MP_FRAC, ENEMY_YAW, ENEMY_DMG = 28, 29, 30, 31
ENEMY_ARMOR, ENEMY_ATK_RANGE, ENEMY_ATTACK_CD, ENEMY_ATTACK_WINDUP = 32, 33, 34, 35
ENEMY_CAST_WINDUP, ENEMY_CAST_ABILITY = 36, 37
ENEMY_CD_Q, ENEMY_CD_W, ENEMY_CD_E = 38, 39, 40
ENEMY_RAZE_STACKS, ENEMY_SOULS, ENEMY_LEVEL = 41, 42, 43

# Towers (10): own tower [alive, hp_frac, x/8192, y/8192, z/512],
#              enemy tower [alive, hp_frac, x/8192, y/8192, z/512]
TOWER_OWN_ALIVE, TOWER_OWN_HP, TOWER_OWN_X, TOWER_OWN_Y, TOWER_OWN_Z = 44, 45, 46, 47, 48
TOWER_EN_ALIVE, TOWER_EN_HP, TOWER_EN_X, TOWER_EN_Y, TOWER_EN_Z = 49, 50, 51, 52, 53

# Creep block (12 nearest visible, 8 floats each):
# alive, is_enemy, rel_dx/1800, rel_dy/1800, z/512, hp_frac, dmg/100, is_ranged
CREEP_STRIDE = 8
CREEP_ALIVE, CREEP_IS_ENEMY, CREEP_REL_X, CREEP_REL_Y = 0, 1, 2, 3
CREEP_Z, CREEP_HP_FRAC, CREEP_DMG, CREEP_IS_RANGED = 4, 5, 6, 7

# Rune spots (2 x 3): active, rune_type/4, dist/8192
RUNE_STRIDE = 3
# Global (4): game_time/900, my_kills/4, enemy_kills/4, own_tower_hp_frac
GLOBAL_TIME, GLOBAL_MY_KILLS, GLOBAL_ENEMY_KILLS, GLOBAL_OWN_TOWER_HP = 156, 157, 158, 159

# Direction vectors for an 8-way discrete aim head (N, E, S, W, NE, SE, SW, NW)
AIM_DIRS = np.array(
    [
        [0.0, 1.0],
        [1.0, 0.0],
        [0.0, -1.0],
        [-1.0, 0.0],
        [0.70710678, 0.70710678],
        [0.70710678, -0.70710678],
        [-0.70710678, -0.70710678],
        [-0.70710678, 0.70710678],
    ],
    dtype=np.float32,
)
NUM_AIM_DIRS = 8


# ---------------------------------------------------------------------------
# Library loader
# ---------------------------------------------------------------------------
class D2LibraryError(RuntimeError):
    pass


def load_library(use_cuda: bool = False, lib_dir: Optional[str] = None) -> ctypes.CDLL:
    lib_path = Path(lib_dir) if lib_dir else REPO_ROOT / "build"
    path = lib_path / ("libdota2_cuda.so" if use_cuda else "libdota2_cpu.so")
    if not path.exists():
        raise D2LibraryError(
            f"Shared library not found: {path}. Build it with `make cpu`"
            + (" / `make cuda`" if use_cuda else "")
        )
    lib = ctypes.CDLL(str(path))

    lib.d2_init_synthetic_mid_map.argtypes = [ctypes.POINTER(D2MapData)]
    lib.d2_init_synthetic_mid_map.restype = None
    lib.d2_load_map.argtypes = [ctypes.c_char_p, ctypes.POINTER(D2MapData)]
    lib.d2_load_map.restype = ctypes.c_int
    lib.d2_save_map.argtypes = [ctypes.c_char_p, ctypes.POINTER(D2MapData)]
    lib.d2_save_map.restype = ctypes.c_int
    lib.d2_create_batch.argtypes = [
        ctypes.c_int,
        ctypes.c_int,
        ctypes.POINTER(D2MapData),
        ctypes.c_uint32,
    ]
    lib.d2_create_batch.restype = ctypes.c_void_p
    lib.d2_destroy_batch.argtypes = [ctypes.c_void_p]
    lib.d2_destroy_batch.restype = None
    lib.d2_reset_batch.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint8)]
    lib.d2_reset_batch.restype = None
    try:
        lib.d2_set_lineup.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int32)]
        lib.d2_set_lineup.restype = None
    except AttributeError:
        pass
    lib.d2_step_batch.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int]
    lib.d2_step_batch.restype = None
    lib.d2_batch_is_cuda.argtypes = [ctypes.c_void_p]
    lib.d2_batch_is_cuda.restype = ctypes.c_int
    lib.d2_batch_num_envs.argtypes = [ctypes.c_void_p]
    lib.d2_batch_num_envs.restype = ctypes.c_int
    lib.d2_batch_agents_per_env.argtypes = [ctypes.c_void_p]
    lib.d2_batch_agents_per_env.restype = ctypes.c_int
    for fn in ("d2_get_obs_ptr", "d2_get_rew_ptr", "d2_get_done_ptr"):
        f = getattr(lib, fn)
        f.argtypes = [ctypes.c_void_p]
        f.restype = ctypes.c_void_p
    try:
        lib.d2_enable_entity_obs.argtypes = [ctypes.c_void_p, ctypes.c_int]
        lib.d2_enable_entity_obs.restype = None
        lib.d2_get_entity_obs_ptr.argtypes = [ctypes.c_void_p]
        lib.d2_get_entity_obs_ptr.restype = ctypes.c_void_p
    except AttributeError:
        pass
    lib.d2_get_env_ptr.argtypes = [ctypes.c_void_p, ctypes.c_int]
    lib.d2_get_env_ptr.restype = ctypes.POINTER(D2EnvState)

    # Optional CUDA-only device-action step: void d2_step_batch_device(D2Batch*, const D2Action*, int)
    try:
        f = lib.d2_step_batch_device
        f.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int]
        f.restype = None
    except AttributeError:
        pass
    # Optional CUDA batch stream synchronization (d2_step_batch_device is async)
    try:
        f = lib.d2_batch_synchronize
        f.argtypes = [ctypes.c_void_p]
        f.restype = None
    except AttributeError:
        pass
    return lib


def load_map(lib: ctypes.CDLL, map_path: Optional[str] = None) -> D2MapData:
    m = D2MapData()
    if map_path:
        rc = lib.d2_load_map(str(map_path).encode(), ctypes.byref(m))
        if rc != 0:
            raise D2LibraryError(f"d2_load_map failed for {map_path} (rc={rc})")
    else:
        lib.d2_init_synthetic_mid_map(ctypes.byref(m))
    return m


def save_map(lib: ctypes.CDLL, path: str, m: D2MapData) -> int:
    return int(lib.d2_save_map(str(path).encode(), ctypes.byref(m)))


# ---------------------------------------------------------------------------
# Factored action decoding: compact policy outputs -> D2Action
# ---------------------------------------------------------------------------
def aim_to_dir(aim: "torch.Tensor") -> "torch.Tensor":
    """Accept continuous float (...,2) vectors or integer 8-dir indices -> unit (...,2)."""
    if aim.is_floating_point() and aim.ndim >= 1 and aim.shape[-1] == 2:
        norm = aim.norm(dim=-1, keepdim=True).clamp_min(1e-6)
        return aim / norm
    dirs = torch.as_tensor(AIM_DIRS, dtype=torch.float32, device=aim.device)
    if aim.ndim >= 1 and aim.shape[-1] == NUM_AIM_DIRS:
        idx = aim.argmax(dim=-1)
    elif aim.ndim >= 1 and aim.shape[-1] == 1:
        idx = aim[..., 0].long()
    else:
        idx = aim.long()
    return dirs[idx % NUM_AIM_DIRS]


def decode_actions_torch(
    cmd: "torch.Tensor",
    aim: "torch.Tensor",
    target_idx: Optional["torch.Tensor"],
    obs: "torch.Tensor",
    move_step: float = 400.0,
    world_target_casts: bool = False,
) -> "torch.Tensor":
    """Decode factored policy outputs into a packed D2Action tensor [N, A, 4] int32.

    Layout matches C struct D2Action {int32 cmd; float tx; float ty; int32 target_idx}:
      col 0 = cmd (int32 bits), col 1 = tx (float bits), col 2 = ty (float bits),
      col 3 = target_idx (int32).
    For MOVE, aim direction is converted into a world target `self + dir * move_step`.
    For casts/attacks, (tx, ty) carries the aim direction (unit vector) which the
    engine resolves relative to the caster / target. With world_target_casts
    (5v5 generic hero kits), cast tx/ty are expanded to the visible enemy world
    target (or self + dir * 700 if none), and PLACE_WARD targets self + dir * 450.
    """
    if torch is None:
        raise RuntimeError("torch is required for decode_actions_torch")
    N, A = cmd.shape
    device = cmd.device
    cmd = cmd.long()
    d = aim_to_dir(aim.reshape(N, A, -1)).float()
    if target_idx is None:
        tgt = torch.zeros((N, A), dtype=torch.int64, device=device)
    else:
        tgt = target_idx.long()

    obs_f = obs.float()
    self_xy = obs_f[..., 0:2].float() * D2_MAP_HALF  # self x,y are normalized by 1/8192
    tx = d[..., 0]
    ty = d[..., 1]
    is_move = (cmd == CMD_MOVE)
    mx = self_xy[..., 0] + d[..., 0] * move_step
    my = self_xy[..., 1] + d[..., 1] * move_step
    tx = torch.where(is_move, mx, tx)
    ty = torch.where(is_move, my, ty)
    if world_target_casts:
        enemy_vis = obs_f[..., ENEMY_HP_FRAC] > 1e-4
        ex = self_xy[..., 0] + obs_f[..., ENEMY_DX] * 1800.0
        ey = self_xy[..., 1] + obs_f[..., ENEMY_DY] * 1800.0
        cast_x = torch.where(enemy_vis, ex, self_xy[..., 0] + d[..., 0] * 700.0)
        cast_y = torch.where(enemy_vis, ey, self_xy[..., 1] + d[..., 1] * 700.0)
        is_cast = (cmd >= CMD_CAST_Q) & (cmd <= CMD_CAST_R)
        tx = torch.where(is_cast, cast_x, tx)
        ty = torch.where(is_cast, cast_y, ty)
        is_ward = cmd == CMD_PLACE_WARD
        wx = self_xy[..., 0] + d[..., 0] * 450.0
        wy = self_xy[..., 1] + d[..., 1] * 450.0
        tx = torch.where(is_ward, wx, tx)
        ty = torch.where(is_ward, wy, ty)
    is_tp = cmd == CMD_TP_SCROLL
    tpx = self_xy[..., 0] + d[..., 0] * 12000.0
    tpy = self_xy[..., 1] + d[..., 1] * 12000.0
    tx = torch.where(is_tp, tpx, tx)
    ty = torch.where(is_tp, tpy, ty)

    cmd_i = cmd.to(torch.int32)
    tx_i = tx.contiguous().view(torch.int32)
    ty_i = ty.contiguous().view(torch.int32)
    tgt_i = tgt.to(torch.int32)
    return torch.stack([cmd_i, tx_i, ty_i, tgt_i], dim=-1).contiguous()


def decode_actions_numpy(
    cmd: np.ndarray,
    aim: np.ndarray,
    target_idx: Optional[np.ndarray],
    obs: np.ndarray,
    move_step: float = 400.0,
    world_target_casts: bool = False,
) -> np.ndarray:
    """Numpy version of decode_actions_torch -> structured array matching D2Action."""
    cmd = np.asarray(cmd, dtype=np.int64)
    N, A = cmd.shape
    aim_raw = np.asarray(aim).reshape(N, A, -1)
    if np.issubdtype(aim_raw.dtype, np.floating) and aim_raw.shape[-1] == 2:
        norm = np.maximum(np.linalg.norm(aim_raw.astype(np.float32), axis=-1, keepdims=True), 1e-6)
        d = (aim_raw.astype(np.float32) / norm).astype(np.float32)
    else:
        idx = aim_raw.argmax(axis=-1) if aim_raw.shape[-1] == NUM_AIM_DIRS else aim_raw[..., 0].astype(np.int64)
        d = AIM_DIRS[idx % len(AIM_DIRS)]
    tgt = (np.zeros((N, A), dtype=np.int32) if target_idx is None
           else np.asarray(target_idx, dtype=np.int32).reshape(N, A))
    obs_arr = np.asarray(obs, dtype=np.float32)
    self_xy = obs_arr[..., 0:2] * D2_MAP_HALF
    out = np.zeros((N, A), dtype=_D2_ACTION_DTYPE)
    out["cmd"] = cmd.astype(np.int32)
    out["tx"] = d[..., 0]
    out["ty"] = d[..., 1]
    move = cmd == CMD_MOVE
    out["tx"][move] = (self_xy[..., 0] + d[..., 0] * move_step)[move]
    out["ty"][move] = (self_xy[..., 1] + d[..., 1] * move_step)[move]
    if world_target_casts:
        enemy_vis = obs_arr[..., ENEMY_HP_FRAC] > 1e-4
        ex = self_xy[..., 0] + obs_arr[..., ENEMY_DX] * 1800.0
        ey = self_xy[..., 1] + obs_arr[..., ENEMY_DY] * 1800.0
        cast_x = np.where(enemy_vis, ex, self_xy[..., 0] + d[..., 0] * 700.0)
        cast_y = np.where(enemy_vis, ey, self_xy[..., 1] + d[..., 1] * 700.0)
        is_cast = (cmd >= CMD_CAST_Q) & (cmd <= CMD_CAST_R)
        out["tx"] = np.where(is_cast, cast_x, out["tx"]).astype(np.float32)
        out["ty"] = np.where(is_cast, cast_y, out["ty"]).astype(np.float32)
        is_ward = cmd == CMD_PLACE_WARD
        wx = self_xy[..., 0] + d[..., 0] * 450.0
        wy = self_xy[..., 1] + d[..., 1] * 450.0
        out["tx"] = np.where(is_ward, wx, out["tx"]).astype(np.float32)
        out["ty"] = np.where(is_ward, wy, out["ty"]).astype(np.float32)
    is_tp = cmd == CMD_TP_SCROLL
    tpx = self_xy[..., 0] + d[..., 0] * 12000.0
    tpy = self_xy[..., 1] + d[..., 1] * 12000.0
    out["tx"] = np.where(is_tp, tpx, out["tx"]).astype(np.float32)
    out["ty"] = np.where(is_tp, tpy, out["ty"]).astype(np.float32)
    out["target_idx"] = tgt
    return out


# ---------------------------------------------------------------------------
# Vectorized environment
# ---------------------------------------------------------------------------
class Dota2VecEnv:
    """Zero-copy vectorized 1v1 (or 5v5) Shadow Fiend environment.

    obs  : torch.Tensor [N, A, 160] float32
    rew  : torch.Tensor [N, A]      float32
    done : torch.Tensor [N]         bool / uint8 view (`.bool()` as needed)
    """

    def __init__(
        self,
        num_envs: int,
        mode: int = D2_MODE_1V1_SF,
        use_cuda: bool = False,
        map_path: Optional[str] = None,
        seed: int = 42,
        lib_dir: Optional[str] = None,
        require_cuda: bool = True,
        entity_obs: bool = False,
    ):
        self.num_envs = int(num_envs)
        self.mode = int(mode)
        self.use_cuda_requested = bool(use_cuda)
        self.entity_obs_enabled = bool(entity_obs)
        self.lib = load_library(use_cuda=use_cuda, lib_dir=lib_dir)
        self.map = load_map(self.lib, map_path)
        self._map_ref = self.map  # keep alive
        self.batch = self.lib.d2_create_batch(
            self.num_envs, self.mode, ctypes.byref(self.map), ctypes.c_uint32(seed)
        )
        if not self.batch:
            raise D2LibraryError("d2_create_batch returned NULL")
        self.is_cuda = bool(self.lib.d2_batch_is_cuda(self.batch))
        if require_cuda and use_cuda and not self.is_cuda:
            raise D2LibraryError("Requested CUDA env but library reports is_cuda=0")
        self.agents_per_env = int(self.lib.d2_batch_agents_per_env(self.batch))
        self._device = torch.device("cuda" if self.is_cuda else "cpu") if torch else None
        self._owners = []  # keep cuda memory owners alive
        self.entity_obs = None
        self._entity_obs_np = None
        if self.entity_obs_enabled and hasattr(self.lib, "d2_enable_entity_obs"):
            self.lib.d2_enable_entity_obs(self.batch, 1)
        self._refresh_views()
        # initial reset
        self.lib.d2_reset_batch(self.batch, None)

    # -- zero-copy views ---------------------------------------------------
    def _refresh_views(self):
        N, A = self.num_envs, self.agents_per_env
        obs_shape = (N, A, D2_OBS_DIM)
        eobs_shape = (N, A, D2_ENTITY_OBS_DIM)
        rew_shape = (N, A)
        done_shape = (N,)
        obs_ptr = self.lib.d2_get_obs_ptr(self.batch)
        eobs_ptr = (
            self.lib.d2_get_entity_obs_ptr(self.batch)
            if (self.entity_obs_enabled and hasattr(self.lib, "d2_get_entity_obs_ptr"))
            else None
        )
        rew_ptr = self.lib.d2_get_rew_ptr(self.batch)
        done_ptr = self.lib.d2_get_done_ptr(self.batch)
        if not self.is_cuda:
            self._obs_np = np.ctypeslib.as_array(
                ctypes.cast(obs_ptr, ctypes.POINTER(ctypes.c_float)), shape=(N * A * D2_OBS_DIM,)
            ).reshape(obs_shape)
            self._rew_np = np.ctypeslib.as_array(
                ctypes.cast(rew_ptr, ctypes.POINTER(ctypes.c_float)), shape=(N * A,)
            ).reshape(rew_shape)
            self._done_np = np.ctypeslib.as_array(
                ctypes.cast(done_ptr, ctypes.POINTER(ctypes.c_uint8)), shape=(N,)
            )
            if eobs_ptr:
                self._entity_obs_np = np.ctypeslib.as_array(
                    ctypes.cast(eobs_ptr, ctypes.POINTER(ctypes.c_float)),
                    shape=(N * A * D2_ENTITY_OBS_DIM,),
                ).reshape(eobs_shape)
            if torch is not None:
                self.obs = torch.from_numpy(self._obs_np)
                self.rew = torch.from_numpy(self._rew_np)
                self.done = torch.from_numpy(self._done_np)  # uint8 [N]
                self.entity_obs = torch.from_numpy(self._entity_obs_np) if self._entity_obs_np is not None else None
            else:
                self.obs, self.rew, self.done = self._obs_np, self._rew_np, self._done_np
                self.entity_obs = self._entity_obs_np
        else:
            self._obs_np = self._rew_np = self._done_np = self._entity_obs_np = None
            self.obs = self._wrap_cuda(obs_ptr, obs_shape, torch.float32, "obs")
            self.rew = self._wrap_cuda(rew_ptr, rew_shape, torch.float32, "rew")
            self.done = self._wrap_cuda(done_ptr, done_shape, torch.uint8, "done")
            self.entity_obs = self._wrap_cuda(eobs_ptr, eobs_shape, torch.float32, "entity_obs") if eobs_ptr else None

    def _wrap_cuda(self, ptr: int, shape, dtype, name: str):
        if torch is None:
            raise D2LibraryError("torch is required for CUDA env views")
        if not ptr:
            raise D2LibraryError(f"NULL CUDA pointer for {name}")
        np_dt = np.uint8 if dtype == torch.uint8 else np.float32
        nbytes = int(np.prod(shape)) * int(np.dtype(np_dt).itemsize)
        # Preferred: CuPy UnownedMemory -> __cuda_array_interface__ -> torch (zero-copy)
        try:
            import cupy as cp  # type: ignore

            mem = cp.cuda.UnownedMemory(ptr, nbytes, self.batch)
            cp_arr = cp.ndarray(
                shape,
                dtype=np.dtype(np_dt),
                memptr=cp.cuda.MemoryPointer(mem, 0),
            )
            self._owners.append(cp_arr)
            return torch.as_tensor(cp_arr, device="cuda")
        except Exception:
            pass
        # Fallback: manual __cuda_array_interface__ + torch.as_tensor
        try:

            class _CAIView:
                def __init__(self):
                    self.__cuda_array_interface__ = {
                        "shape": tuple(shape),
                        "typestr": np.dtype(np_dt).str,
                        "data": (int(ptr), False),
                        "version": 3,
                    }

            view = _CAIView()
            self._owners.append(view)
            return torch.as_tensor(view, device="cuda")
        except Exception as exc:
            raise D2LibraryError(
                f"Failed to create zero-copy CUDA tensor for {name} at 0x{ptr:x}: {exc}. "
                "Install cupy-cuda12x or use torch >= 2.0 with __cuda_array_interface__ support."
            ) from exc

    # -- lifecycle ---------------------------------------------------------
    def set_lineup(self, hero_ids: Sequence[int]):
        """Configure the 10-slot hero draft (applied on the next reset)."""
        ids = [int(x) for x in hero_ids]
        if len(ids) != D2_MAX_HEROES:
            raise ValueError(f"lineup must contain {D2_MAX_HEROES} hero ids, got {len(ids)}")
        if not hasattr(self.lib, "d2_set_lineup"):
            raise D2LibraryError("library does not export d2_set_lineup")
        arr = (ctypes.c_int32 * D2_MAX_HEROES)(*ids)
        self.lib.d2_set_lineup(self.batch, arr)
        return ids

    def get_lineup(self):
        return [int(self.get_env_state(0).lineup[k]) for k in range(D2_MAX_HEROES)] if not self.is_cuda else []

    def reset(self, mask: Optional[np.ndarray] = None):
        if mask is None:
            self.lib.d2_reset_batch(self.batch, None)
        else:
            m = np.ascontiguousarray(mask, dtype=np.uint8)
            assert m.shape == (self.num_envs,)
            self.lib.d2_reset_batch(self.batch, m.ctypes.data_as(ctypes.POINTER(ctypes.c_uint8)))
        return self.obs, self.rew, self.done

    def step(
        self,
        actions: Union[np.ndarray, "torch.Tensor", Tuple["torch.Tensor", ...]],
        action_repeat: int = D2_ACTION_REPEAT,
    ):
        """Step all envs. `actions` can be:
          * tuple (cmd, aim, target_idx) -> factored decode using current obs
          * numpy structured array [N, A] matching D2Action
          * packed int32 torch tensor [N, A, 4] (as returned by decode_actions_torch)
          * list/array of D2Action (via numpy)
        """
        N, A = self.num_envs, self.agents_per_env
        if isinstance(actions, tuple):
            cmd, aim, tgt = actions
            if torch is not None and isinstance(cmd, torch.Tensor):
                packed = decode_actions_torch(
                    cmd, aim, tgt, self.obs,
                    world_target_casts=(self.mode == D2_MODE_5V5),
                )
                self._step_packed(packed, action_repeat)
            else:
                arr = decode_actions_numpy(
                    np.asarray(cmd), np.asarray(aim), None if tgt is None else np.asarray(tgt),
                    self._obs_np if self._obs_np is not None else np.asarray(self.obs),
                    world_target_casts=(self.mode == D2_MODE_5V5),
                )
                self.lib.d2_step_batch(self.batch, arr.ctypes.data, int(action_repeat))
        elif torch is not None and isinstance(actions, torch.Tensor):
            self._step_packed(actions, action_repeat)
        else:
            arr = np.ascontiguousarray(actions, dtype=_D2_ACTION_DTYPE)
            if arr.shape != (N, A):
                raise ValueError(f"actions shape {arr.shape} != {(N, A)}")
            self.lib.d2_step_batch(self.batch, arr.ctypes.data, int(action_repeat))
        return self.obs, self.rew, self.done

    def _step_packed(self, packed: "torch.Tensor", action_repeat: int):
        packed = packed.contiguous()
        if self.is_cuda:
            packed_dev = packed.to(device="cuda", dtype=torch.int32) if not packed.is_cuda else packed
            if hasattr(self.lib, "d2_step_batch_device"):
                self.lib.d2_step_batch_device(self.batch, ctypes.c_void_p(packed_dev.data_ptr()), int(action_repeat))
                if hasattr(self.lib, "d2_batch_synchronize"):
                    self.lib.d2_batch_synchronize(self.batch)
            else:
                # Fallback: library exposes only host-actions API (sync copy)
                host = packed_dev.cpu().numpy().view(_D2_ACTION_DTYPE).reshape(self.num_envs, self.agents_per_env)
                host = np.ascontiguousarray(host)
                self.lib.d2_step_batch(self.batch, host.ctypes.data, int(action_repeat))
        else:
            arr = packed.detach().cpu().numpy().astype(np.int32, copy=False)
            arr = np.ascontiguousarray(arr.reshape(self.num_envs, self.agents_per_env, 4))
            raw = np.ascontiguousarray(arr).view(_D2_ACTION_DTYPE).reshape(self.num_envs, self.agents_per_env)
            self.lib.d2_step_batch(self.batch, raw.ctypes.data, int(action_repeat))

    def get_env_state(self, env_idx: int = 0) -> D2EnvState:
        """Host-side D2EnvState inspection (CPU only)."""
        if self.is_cuda:
            raise D2LibraryError("d2_get_env_ptr is host-inspection only on CPU builds")
        ptr = self.lib.d2_get_env_ptr(self.batch, int(env_idx))
        if not ptr:
            raise D2LibraryError(f"d2_get_env_ptr returned NULL for env {env_idx}")
        return ptr.contents

    def close(self):
        if getattr(self, "batch", None):
            self.lib.d2_destroy_batch(self.batch)
            self.batch = None
        self._owners.clear()

    def __del__(self):
        try:
            self.close()
        except Exception:
            pass


# ---------------------------------------------------------------------------
# Scripted Shadow Fiend bot (tensor or numpy, obs [...,160] -> factored action)
# ---------------------------------------------------------------------------
def _scripted_sf_numpy(obs: np.ndarray, player: int = 0):
    """Rule-based 1v1 Shadow Fiend bot operating on [N, 160] normalized obs.

    Engine semantics: Shadowraze Q/W/E resolve after a 0.55 s cast point in the
    direction of the hero's current yaw (move/attack orders turn the hero at
    ~1 rad/tick). The bot therefore faces the target with a MOVE order before
    casting when yaw error is large, then casts on a subsequent decision step.
    Returns (cmd int64 [N], aim float32 [N, 2], target int32 [N]).
    """
    obs = np.asarray(obs, dtype=np.float32)
    if obs.ndim == 1:
        obs = obs[None, :]
    N = obs.shape[0]
    cmd = np.zeros(N, dtype=np.int64)
    aim = np.zeros((N, 2), dtype=np.float32)
    aim[:, 0] = 1.0
    tgt = np.zeros(N, dtype=np.int32)
    if N == 0:
        return cmd, aim, tgt

    sx = obs[:, SELF_X] * D2_MAP_HALF
    sy = obs[:, SELF_Y] * D2_MAP_HALF
    yaw = obs[:, SELF_YAW] * np.pi
    hp = obs[:, SELF_HP_FRAC]
    mp = obs[:, SELF_MP_FRAC]
    atk_cd = obs[:, SELF_ATTACK_CD] * 2.0
    atk_windup = obs[:, SELF_ATTACK_WINDUP] * 0.5
    cast_windup = obs[:, SELF_CAST_WINDUP] * 2.0
    atk_range = obs[:, SELF_ATK_RANGE] * 1000.0
    cd_q = obs[:, SELF_CD_Q] * 10.0
    cd_w = obs[:, SELF_CD_W] * 10.0
    cd_e = obs[:, SELF_CD_E] * 10.0
    cd_r = obs[:, SELF_CD_R] * 120.0
    alive = obs[:, SELF_ALIVE] > 0.5

    edx = obs[:, ENEMY_DX] * 1800.0
    edy = obs[:, ENEMY_DY] * 1800.0
    edist = np.hypot(edx, edy)
    evis = (obs[:, ENEMY_HP_FRAC] > 1e-4) & (edist > 1e-3)
    ehp = obs[:, ENEMY_HP_FRAC]
    estacks = obs[:, ENEMY_RAZE_STACKS] * 4.0

    enemy_hero_slot = 5 if player == 0 else 0
    raze_cds = (cd_q, cd_w, cd_e)

    for i in range(N):
        if not alive[i]:
            cmd[i] = CMD_NOOP
            continue
        if cast_windup[i] > 0.01 or atk_windup[i] > 0.01:
            cmd[i] = CMD_NOOP
            continue

        c = CMD_NOOP
        t = 0
        ax, ay = 1.0, 0.0

        # 1) Defensive consumables
        if hp[i] < 0.40:
            c, t = CMD_USE_ITEM, ITEM_SALVE
            cmd[i] = c; tgt[i] = t
            continue
        if mp[i] < 0.16:
            c, t = CMD_USE_ITEM, ITEM_MANGO
            cmd[i] = c; tgt[i] = t
            continue
        if hp[i] < 0.22:
            c, t = CMD_USE_ITEM, ITEM_FAERIE
            cmd[i] = c; tgt[i] = t
            continue

        if evis[i]:
            d = float(edist[i])
            dx = float(edx[i] / d)
            dy = float(edy[i] / d)
            ax, ay = dx, dy
            desired_yaw = math.atan2(dy, dx)
            yaw_err = (desired_yaw - float(yaw[i]) + math.pi) % (2.0 * math.pi) - math.pi

            # 2) Requiem all-in
            if cd_r[i] <= 0.01 and d < 650.0 and mp[i] > 0.45 and (ehp[i] < 0.55 or estacks[i] >= 2.0):
                c, t = CMD_CAST_R, 0
            else:
                # 3) Pick best ready raze whose center brackets the enemy distance
                best_k, best_err = -1, 1e9
                if mp[i] > 0.23:
                    for k in range(3):
                        rng = SF_RAZE_RANGE[k]
                        if raze_cds[k][i] <= 0.01 and (rng * 0.2) < d <= (rng + 80.0):
                            err = abs(d - rng)
                            if err < best_err:
                                best_err = err
                                best_k = k
                if best_k >= 0:
                    if abs(yaw_err) <= 0.20:
                        c, t = CMD_CAST_Q + best_k, 0
                    else:
                        # Turn toward the enemy first (next decision casts on-line)
                        c = CMD_MOVE
                        ax = math.cos(desired_yaw)
                        ay = math.sin(desired_yaw)
                        tx = sx[i] + ax * 160.0
                        ty = sy[i] + ay * 160.0
                        cmd[i] = c
                        tgt[i] = 0
                        aim[i, 0], aim[i, 1] = ax, ay
                        # encode exact world move target via special tx/ty below
                        # (caller only gets dir; decode MOVE uses self + dir*400,
                        #  which is close enough to face the enemy in one step)
                        continue
                elif atk_cd[i] <= 0.01 and d <= float(atk_range[i]) + 45.0:
                    c, t = CMD_ATTACK_HERO, enemy_hero_slot
                elif d > 470.0:
                    c = CMD_MOVE
                    ax, ay = dx, dy
                else:
                    # Stay in range facing the enemy (auto-attack when ready)
                    c, t = CMD_ATTACK_HERO, enemy_hero_slot
        else:
            # 4) No visible enemy: push mid lane toward the enemy T1 / river
            if obs[i, TOWER_EN_ALIVE] > 0.5:
                etx = float(obs[i, TOWER_EN_X]) * D2_MAP_HALF
                ety = float(obs[i, TOWER_EN_Y]) * D2_MAP_HALF
                vx, vy = etx - sx[i], ety - sy[i]
                n = float(np.hypot(vx, vy))
                if n > 1500.0:
                    c, ax, ay = CMD_MOVE, vx / max(n, 1e-3), vy / max(n, 1e-3)
                elif n > 100.0:
                    c, ax, ay = CMD_MOVE, vx / max(n, 1e-3), vy / max(n, 1e-3)
            if c == CMD_NOOP:
                # Move toward the mid river crossing (0,0)
                n = float(np.hypot(sx[i], sy[i]))
                if n > 350.0:
                    c, ax, ay = CMD_MOVE, -sx[i] / n, -sy[i] / n
                else:
                    # small orbit so we never stall
                    c, ax, ay = CMD_MOVE, 0.707, 0.707

        cmd[i] = c
        if c == CMD_ATTACK_HERO:
            tgt[i] = enemy_hero_slot
        else:
            tgt[i] = t
        if c in (CMD_CAST_Q, CMD_CAST_W, CMD_CAST_E) and c != CMD_NOOP:
            tgt[i] = 0
        n = float(np.hypot(ax, ay))
        if n > 1e-6:
            aim[i, 0], aim[i, 1] = ax / n, ay / n
    return cmd, aim, tgt


def scripted_sf_policy(obs, player: int = 0):
    """Rule-based Shadow Fiend bot.

    `obs`: torch.Tensor [N,160] / [N,A,160] or np.ndarray -> returns dict with
    `cmd` int64 [N,A], `aim` float32 [N,A,2], `target_idx` int32 [N,A] on the
    same device/dtype family as the input (torch in -> torch out).
    """
    if torch is not None and isinstance(obs, torch.Tensor):
        was_2d = obs.ndim == 2
        o = obs.reshape(-1, obs.shape[-1])
        # Run on CPU numpy (small decision network, negligible cost per step)
        oc = o.detach().float().cpu().numpy()
        c, a, t = _scripted_sf_numpy(oc, player=player)
        A = 1 if was_2d else obs.shape[1]
        dev = obs.device
        return {
            "cmd": torch.as_tensor(c, dtype=torch.long, device=dev).reshape(-1, A),
            "aim": torch.as_tensor(a, dtype=torch.float32, device=dev).reshape(-1, A, 2),
            "target_idx": torch.as_tensor(t, dtype=torch.int32, device=dev).reshape(-1, A),
        }
    arr = np.asarray(obs, dtype=np.float32)
    shape2 = arr.ndim == 2
    o = arr.reshape(-1, arr.shape[-1])
    c, a, t = _scripted_sf_numpy(o, player=player)
    A = 1 if shape2 else arr.shape[-2]
    return {
        "cmd": c.reshape(-1, A),
        "aim": a.reshape(-1, A, 2),
        "target_idx": t.reshape(-1, A),
    }


# ---------------------------------------------------------------------------
# Scripted 5v5 team bot (state-aware when a D2EnvState is supplied)
# ---------------------------------------------------------------------------
OPP_SLOT_5V5 = {0: 7, 1: 6, 2: 5, 3: 9, 4: 8, 5: 2, 6: 1, 7: 0, 8: 4, 9: 3}


def _deref_state(state_ptr):
    if state_ptr is None:
        return None
    if isinstance(state_ptr, D2EnvState):
        return state_ptr
    try:
        if hasattr(state_ptr, "contents"):
            s = state_ptr.contents
            if isinstance(s, D2EnvState):
                return s
    except Exception:
        pass
    if hasattr(state_ptr, "heroes") and hasattr(state_ptr, "towers"):
        return state_ptr
    return None


def _states_from_ptr(state_ptr, n: int):
    if state_ptr is None:
        return [None] * n
    if callable(state_ptr):
        return [_deref_state(state_ptr(i)) for i in range(n)]
    if isinstance(state_ptr, (list, tuple)):
        out = []
        for i in range(n):
            if i < len(state_ptr):
                out.append(_deref_state(state_ptr[i]))
            elif state_ptr:
                out.append(_deref_state(state_ptr[-1]))
            else:
                out.append(None)
        return out
    st = _deref_state(state_ptr)
    return [st if i == 0 else None for i in range(n)]


def _unit_dir(dx: float, dy: float):
    d = math.hypot(dx, dy)
    if d < 1e-6:
        return 1.0, 0.0
    return dx / d, dy / d


def _lane_target_5v5(x: float, y: float, lane: int, team: int):
    pts = LANE_WAYPOINTS_5V5[lane if 0 <= lane <= 2 else 1]
    best_i = 0
    best_d = 1e18
    for i, (px, py) in enumerate(pts):
        dd = (px - x) * (px - x) + (py - y) * (py - y)
        if dd < best_d:
            best_d = dd
            best_i = i
    step = 1 if team == 0 else -1
    ti = best_i + step
    if ti < 0:
        ti = 0
    if ti >= len(pts):
        ti = len(pts) - 1
    return pts[ti]


def _tower_invulnerable_state(st, idx: int) -> bool:
    try:
        n = int(st.num_towers)
        if n < 24 or idx < 0 or idx >= min(n, D2_MAX_TOWERS):
            return False
        t = st.towers[idx]
        base = int(t.team) * 12
        tier = int(t.tier)
        lane = int(t.lane)
        if tier == 2:
            return bool(st.towers[base + lane * 3].alive)
        if tier == 3:
            return bool(st.towers[base + lane * 3 + 1].alive)
        if tier == 4:
            for ln in range(3):
                if st.towers[base + ln * 3 + 2].alive:
                    return True
            return False
        if tier == 5:
            return bool(st.towers[base + 9].alive or st.towers[base + 10].alive)
    except Exception:
        pass
    return False


def _pick_cast_generic_5v5(me, hero_id: int, dist: float, ehp: float) -> int:
    if dist > 850.0 or me.mp < 20.0:
        return 0
    active = HERO_ABILITY_ACTIVE_742.get(int(hero_id), HERO_ABILITY_ACTIVE_742.get(0, (True, True, True, True)))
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


def _pick_levelup_target_5v5(st, slot: int, me):
    """Return the next D2_CMD_LEVEL_UP target_idx (0=Q,1=W,2=E,3=R,4=stats)."""
    try:
        if int(me.skill_points) <= 0:
            return None
    except Exception:
        return None
    lvl = int(me.level)
    try:
        ranks = [int(st.ext.ability_lvl[slot][i]) for i in range(4)]
    except Exception:
        ranks = [0, 0, 0, 0]
    # Ultimate priority at levels 6/12/18, then Q/W/E, then All-Stats.
    r_rank = ranks[3]
    if r_rank < 3:
        req = (6, 12, 18)[max(0, min(r_rank, 2))]
        if lvl >= req:
            return 3
    for i in (0, 1, 2):
        cur = ranks[i]
        if cur >= 4:
            continue
        req = 2 * (cur + 1) - 1  # ranks 1/2/3/4 require levels 1/3/5/7
        if lvl >= req:
            return i
    return 4


def _owned_items_5v5(me, courier=None):
    own = {}
    for arr in (me.inv_items, me.stash_items):
        for s in range(6):
            iid = int(arr[s])
            if iid > 0:
                own[iid] = own.get(iid, 0) + 1
    if courier is not None:
        try:
            for s in range(6):
                iid = int(courier.cargo[s])
                if iid > 0:
                    own[iid] = own.get(iid, 0) + 1
        except Exception:
            pass
    return own


def _choose_buy_5v5(st, slot: int, me, team: int, k: int):
    """Pick the next 66-item registry purchase and courier route."""
    try:
        build = ITEM_BUILDS_5V5.get(int(k), ITEM_BUILDS_5V5[1])
    except Exception:
        build = ITEM_BUILDS_5V5[1]
    try:
        courier = st.couriers[slot]
    except Exception:
        courier = None
    owned = _owned_items_5v5(me, courier)
    want = None
    for iid in build:
        if owned.get(int(iid), 0) <= 0:
            want = int(iid)
            break
    if want is None:
        return None
    cost = int(ITEM_COSTS_66.get(want, 0))
    if cost <= 0 or float(me.gold) + 1e-3 < cost:
        return None
    inv_free = any(int(me.inv_items[s]) == 0 for s in range(6))
    stash_free = any(int(me.stash_items[s]) == 0 for s in range(6))
    if want in ITEM_SECRET_SHOP_IDS:
        sx, sy = SECRET_SHOP_RADIANT_5V5 if team == 0 else SECRET_SHOP_DIRE_5V5
        if math.hypot(me.x - sx, me.y - sy) <= 600.0:
            if inv_free:
                return CMD_BUY_ITEM, 0.0, 0.0, want
            return None
        if courier is not None and courier.alive:
            if math.hypot(courier.x - sx, courier.y - sy) <= 600.0:
                if any(int(courier.cargo[s]) == 0 for s in range(6)):
                    return CMD_BUY_ITEM, 0.0, 0.0, want
                return None
            if int(courier.state) != 3:
                return CMD_COURIER, 0.0, 0.0, 3
        return None
    if not inv_free and not stash_free:
        return None
    return CMD_BUY_ITEM, 0.0, 0.0, want


def _courier_under_threat_5v5(st, me, courier, team: int, hero_hp_frac: float) -> bool:
    try:
        if float(courier.hp) < 0.75 * max(float(courier.max_hp), 1.0):
            return True
        cx, cy = float(courier.x), float(courier.y)
        mx, my = float(me.x), float(me.y)
        for j in range(D2_MAX_HEROES):
            eh = st.heroes[j]
            if eh.max_hp <= 0.0 or not eh.alive or int(eh.team) == team:
                continue
            if not (int(eh.vis_mask) & (1 << team)):
                continue
            if math.hypot(eh.x - cx, eh.y - cy) <= 900.0:
                return True
            if hero_hp_frac < 0.5 and math.hypot(eh.x - mx, eh.y - my) <= 700.0:
                return True
    except Exception:
        pass
    return False


def _glyph_needed_5v5(st, team: int) -> bool:
    try:
        if float(st.glyph_cd[team]) > 0.01 or float(st.glyph_timer[team]) > 0.01:
            return False
        n = min(int(st.num_towers), D2_MAX_TOWERS)
        for ti in range(n):
            tw = st.towers[ti]
            if not tw.alive or int(tw.team) != team or tw.max_hp <= 0.0:
                continue
            if float(tw.hp) < 0.5 * float(tw.max_hp):
                return True
    except Exception:
        pass
    return False


def _base_defending_5v5(st, team: int) -> bool:
    try:
        n = min(int(st.num_towers), D2_MAX_TOWERS)
        for ti in range(n):
            tw = st.towers[ti]
            if not tw.alive or int(tw.team) != team or tw.max_hp <= 0.0:
                continue
            tier = int(tw.tier)
            lane = int(tw.lane)
            if tier >= 3 or lane == 3 or tier == 5:
                if float(tw.hp) < 0.6 * float(tw.max_hp):
                    return True
    except Exception:
        pass
    return False


def _scripted_5v5_state_act(st, slot: int, tick: int):
    """State-aware 5v5 bot action for one hero slot -> (cmd, ax, ay, target_idx)."""
    me = st.heroes[slot]
    if me.max_hp <= 0.0:
        return CMD_NOOP, 0.0, 0.0, 0
    team = int(me.team)
    if not me.alive:
        if st.game_time >= 420.0 and me.buyback_cd <= 0.01 and me.respawn_timer > 0.5:
            cost = 200.0 + (me.gold + (float(me.cs) * 40.0)) / 13.0
            if me.gold >= cost:
                return CMD_BUYBACK, 0.0, 0.0, 0
        return CMD_NOOP, 0.0, 0.0, 0
    # While channeling TP Scroll, NOOP preserves the 3 s channel (other orders cancel it).
    if me.tp_channel > 0.01:
        return CMD_NOOP, 0.0, 0.0, 0
    if me.stun_timer > 0.01 or me.cast_windup > 0.01 or me.attack_windup > 0.01:
        return CMD_NOOP, 0.0, 0.0, 0

    k = slot % 5
    lane = int(me.lane) if 0 <= int(me.lane) <= 2 else SLOT_LANE_5V5[slot]
    hp_frac = me.hp / max(me.max_hp, 1.0)
    mp_frac = me.mp / max(me.max_mp, 1.0)
    hero_id = int(me.hero_id) if me.hero_id > 0 else 11
    fountain = FOUNTAIN_RADIANT_5V5 if team == 0 else FOUNTAIN_DIRE_5V5

    # 0) Spend skill points (R at 6/12/18, then Q/W/E, else all-stats).
    lv_target = _pick_levelup_target_5v5(st, slot, me)
    if lv_target is not None:
        return CMD_LEVEL_UP, 0.0, 0.0, int(lv_target)

    # 0b) Courier: deliver stash/cargo, speed burst under threat.
    try:
        courier = st.couriers[slot]
    except Exception:
        courier = None
    has_stash = any(int(me.stash_items[s]) > 0 for s in range(6))
    has_cargo = False
    if courier is not None:
        try:
            has_cargo = courier.alive and any(int(courier.cargo[s]) > 0 for s in range(6))
        except Exception:
            has_cargo = False
        if courier.alive:
            if has_stash or (has_cargo and int(courier.state) in (0, 3)):
                return CMD_COURIER, 0.0, 0.0, 0
            if int(courier.state) == 1 and float(courier.burst_cd) <= 0.01 and \
                    _courier_under_threat_5v5(st, me, courier, team, hp_frac):
                return CMD_COURIER, 0.0, 0.0, 2

    # 0c) Team Glyph of Fortification when an allied tower is under heavy attack.
    if _glyph_needed_5v5(st, team):
        first_alive = -1
        for s in range(team * 5, team * 5 + 5):
            h = st.heroes[s]
            if h.max_hp > 0.0 and h.alive:
                first_alive = s
                break
        if slot == first_alive:
            return CMD_GLYPH, 0.0, 0.0, 0

    # 0d) 66-item registry shopping (stash + courier delivery / secret shop).
    buy_act = _choose_buy_5v5(st, slot, me, team, k)
    if buy_act is not None:
        return buy_act

    # 0e) TP Scroll home when low HP or defending the base.
    if me.tp_cd <= 0.01 and me.silence_timer <= 0.01:
        dist_fountain = math.hypot(me.x - fountain[0], me.y - fountain[1])
        low_hp_tp = hp_frac < 0.30 and dist_fountain > 1200.0
        defend_tp = _base_defending_5v5(st, team) and dist_fountain > 2500.0 and hp_frac > 0.20
        if low_hp_tp or defend_tp:
            ax, ay = _unit_dir(fountain[0] - me.x, fountain[1] - me.y)
            return CMD_TP_SCROLL, ax, ay, 0

    # 1) Defensive consumables
    if hp_frac < 0.40 and me.salve_timer <= 0.01 and me.items[0] > 0:
        return CMD_USE_ITEM, 0.0, 0.0, ITEM_SALVE
    if mp_frac < 0.18 and me.items[1] > 0:
        return CMD_USE_ITEM, 0.0, 0.0, ITEM_MANGO
    if hp_frac < 0.22 and me.items[2] > 0:
        return CMD_USE_ITEM, 0.0, 0.0, ITEM_FAERIE
    if me.items[5] > 0 and hp_frac < 0.55 and me.bottle_timer <= 0.01:
        return CMD_USE_ITEM, 0.0, 0.0, ITEM_BOTTLE

    # 3) Support Observer wards every ~90 s (first one ~1 s into the match)
    if k in (3, 4) and st.game_time >= 1.0 and ((tick // D2_ACTION_REPEAT) % 675) == k * 2:
        own_obs = 0
        for wi in range(D2_MAX_WARDS):
            w = st.wards[wi]
            if w.active and int(w.team) == team and int(w.ward_type) == 0:
                own_obs += 1
        if own_obs < 2:
            wx, wy = WARD_SPOTS_5V5[lane]
            ax, ay = _unit_dir(wx - me.x, wy - me.y)
            return CMD_PLACE_WARD, ax, ay, 0

    # 4) Find nearest visible enemy hero
    enemy_slot = -1
    edx = edy = edist = 0.0
    ehp = 1.0
    for j in range(D2_MAX_HEROES):
        eh = st.heroes[j]
        if eh.max_hp <= 0.0 or not eh.alive or int(eh.team) == team:
            continue
        if not (int(eh.vis_mask) & (1 << team)):
            continue
        dx, dy = eh.x - me.x, eh.y - me.y
        d = math.hypot(dx, dy)
        if enemy_slot < 0 or d < edist:
            enemy_slot = j
            edx, edy, edist = dx, dy, d
            ehp = eh.hp / max(eh.max_hp, 1.0)

    if enemy_slot >= 0 and edist < 1300.0:
        # Retreat when nearly dead
        if hp_frac < 0.25 and edist < 650.0:
            ax, ay = _unit_dir(fountain[0] - me.x, fountain[1] - me.y)
            return CMD_MOVE, ax, ay, 0
        ax, ay = _unit_dir(edx, edy)
        cast_ab = 0
        if hero_id == 11:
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
                desired = math.atan2(edy, edx)
                yaw_err = (desired - float(me.yaw) + math.pi) % (2.0 * math.pi) - math.pi
                if abs(yaw_err) <= 0.40:
                    return CMD_CAST_Q + cast_ab - 1, ax, ay, enemy_slot
                return CMD_MOVE, ax, ay, 0
        else:
            cast_ab = _pick_cast_generic_5v5(me, hero_id, edist, ehp)
            if cast_ab:
                return CMD_CAST_Q + cast_ab - 1, ax, ay, enemy_slot
        if edist <= float(me.attack_range) + 45.0:
            return CMD_ATTACK_HERO, ax, ay, enemy_slot
        if edist < 800.0 and hp_frac > 0.38 and (ehp < 0.55 or edist < 420.0):
            return CMD_MOVE, ax, ay, 0

    # 5) Late-game Roshan contest (mid + one carry per team)
    if st.game_time >= 420.0 and k in (1, 2) and st.roshan.alive and st.roshan.max_hp > 0.0:
        rdx, rdy = st.roshan.x - me.x, st.roshan.y - me.y
        rd = math.hypot(rdx, rdy)
        ax, ay = _unit_dir(rdx, rdy)
        reach = max(float(me.attack_range) + 80.0, 220.0)
        if rd <= reach:
            return CMD_ATTACK_ROSHAN, ax, ay, 0
        return CMD_MOVE, ax, ay, 0

    # 6) Lane creeps: last hit / deny / push
    best_hit = -1
    best_hit_score = 1e18
    best_deny = -1
    best_deny_score = 1e18
    best_enemy_creep = -1
    best_enemy_d = 1e18
    atk_range = float(me.attack_range)
    for ci in range(D2_MAX_CREEPS):
        c = st.creeps[ci]
        if not c.alive or int(c.is_neutral) != 0:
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

    # Pick an attackable enemy structure (respecting tower backdoor protection)
    tower_idx = -1
    tower_dist = 1e18
    tower_score = 1e18
    n_towers = min(int(st.num_towers), D2_MAX_TOWERS)
    for ti in range(n_towers):
        tw = st.towers[ti]
        if not tw.alive or tw.max_hp <= 0.0 or int(tw.team) == team:
            continue
        if _tower_invulnerable_state(st, ti):
            continue
        d = math.hypot(tw.x - me.x, tw.y - me.y)
        score = d
        if int(tw.lane) == lane and int(tw.tier) <= 3:
            score -= 6500.0
        if score < tower_score:
            tower_score, tower_idx, tower_dist = score, ti, d

    first_hit = best_hit if best_hit >= 0 else best_deny
    if first_hit >= 0:
        c = st.creeps[first_hit]
        d = math.hypot(c.x - me.x, c.y - me.y)
        ax, ay = _unit_dir(c.x - me.x, c.y - me.y)
        if d <= atk_range + 40.0:
            return CMD_ATTACK_CREEP, ax, ay, first_hit
        if d < 700.0:
            return CMD_MOVE, ax, ay, 0

    if tower_idx >= 0 and tower_dist <= atk_range + 115.0 and hp_frac > 0.25:
        tw = st.towers[tower_idx]
        ax, ay = _unit_dir(tw.x - me.x, tw.y - me.y)
        return CMD_ATTACK_TOWER, ax, ay, tower_idx

    if best_enemy_creep >= 0:
        c = st.creeps[best_enemy_creep]
        d = math.hypot(c.x - me.x, c.y - me.y)
        ax, ay = _unit_dir(c.x - me.x, c.y - me.y)
        if d <= atk_range + 40.0:
            return CMD_ATTACK_CREEP, ax, ay, best_enemy_creep
        if d < 950.0 and hp_frac > 0.22:
            return CMD_MOVE, ax, ay, 0

    if tower_idx >= 0:
        tw = st.towers[tower_idx]
        ax, ay = _unit_dir(tw.x - me.x, tw.y - me.y)
        if tower_dist < 4200.0:
            return CMD_MOVE, ax, ay, 0

    # 7) Walk the assigned lane waypoints
    wx, wy = _lane_target_5v5(me.x, me.y, lane, team)
    ax, ay = _unit_dir(wx - me.x, wy - me.y)
    if math.hypot(wx - me.x, wy - me.y) > 40.0:
        return CMD_MOVE, ax, ay, 0
    return CMD_NOOP, 0.0, 0.0, 0


def _scripted_5v5_obs_act(obs_row, slot: int, hero_id: int, tick: int):
    """Pure-observation fallback for the 5v5 scripted bot."""
    o = obs_row
    sx = float(o[SELF_X]) * D2_MAP_HALF
    sy = float(o[SELF_Y]) * D2_MAP_HALF
    yaw = float(o[SELF_YAW]) * math.pi
    hp = float(o[SELF_HP_FRAC])
    mp = float(o[SELF_MP_FRAC])
    atk_windup = float(o[SELF_ATTACK_WINDUP]) * 0.5
    cast_windup = float(o[SELF_CAST_WINDUP]) * 2.0
    atk_range = float(o[SELF_ATK_RANGE]) * 1000.0
    cd_q = float(o[SELF_CD_Q]) * 10.0
    cd_w = float(o[SELF_CD_W]) * 10.0
    cd_e = float(o[SELF_CD_E]) * 10.0
    cd_r = float(o[SELF_CD_R]) * 120.0
    level = int(round(float(o[SELF_LEVEL]) * 30.0))
    gold = float(o[SELF_GOLD]) * 1000.0
    cs = float(o[SELF_CS]) * 100.0
    alive = float(o[SELF_ALIVE]) > 0.5
    edx = float(o[ENEMY_DX]) * 1800.0
    edy = float(o[ENEMY_DY]) * 1800.0
    edist = math.hypot(edx, edy)
    evis = (float(o[ENEMY_HP_FRAC]) > 1e-4) and edist > 1e-3
    ehp = float(o[ENEMY_HP_FRAC])
    gt = float(o[GLOBAL_TIME]) * 900.0
    team = 0 if slot < 5 else 1
    k = slot % 5
    lane = SLOT_LANE_5V5[slot]

    if not alive:
        if gt >= 420.0:
            cost = 200.0 + (gold + cs * 40.0) / 13.0
            if gold >= cost:
                return CMD_BUYBACK, 0.0, 0.0, 0
        return CMD_NOOP, 0.0, 0.0, 0
    if cast_windup > 0.01 or atk_windup > 0.01:
        return CMD_NOOP, 0.0, 0.0, 0

    # Observer wards on a 90 s cadence for supports
    if k in (3, 4) and gt >= 1.0:
        dstep = int(round(gt * 7.5))
        if dstep >= k * 2 and ((dstep - k * 2) % 675) == 0:
            wx, wy = WARD_SPOTS_5V5[lane]
            ax, ay = _unit_dir(wx - sx, wy - sy)
            return CMD_PLACE_WARD, ax, ay, 0

    fountain = FOUNTAIN_RADIANT_5V5 if team == 0 else FOUNTAIN_DIRE_5V5
    opp_slot = OPP_SLOT_5V5[slot]

    if evis and edist < 1300.0:
        if hp < 0.25 and edist < 650.0:
            ax, ay = _unit_dir(fountain[0] - sx, fountain[1] - sy)
            return CMD_MOVE, ax, ay, 0
        ax, ay = _unit_dir(edx, edy)
        cast_ab = 0
        if hero_id == 11:
            if cd_r <= 0.01 and edist < 650.0 and mp > 0.35 and (
                ehp < 0.55 or (level >= 6 and edist < 480.0)
            ):
                cast_ab = 4
            else:
                best_k, best_err = -1, 1e9
                if mp > 0.23:
                    for raze_k, rng in enumerate(SF_RAZE_RANGE):
                        cd = (cd_q, cd_w, cd_e)[raze_k]
                        if cd <= 0.01 and (rng * 0.2) < edist <= (rng + 80.0):
                            err = abs(edist - rng)
                            if err < best_err:
                                best_err, best_k = err, raze_k
                if best_k >= 0:
                    cast_ab = best_k + 1
            if cast_ab:
                desired = math.atan2(edy, edx)
                yaw_err = (desired - yaw + math.pi) % (2.0 * math.pi) - math.pi
                if abs(yaw_err) <= 0.40:
                    return CMD_CAST_Q + cast_ab - 1, ax, ay, opp_slot
                return CMD_MOVE, ax, ay, 0
        else:
            active = HERO_ABILITY_ACTIVE_742.get(int(hero_id), HERO_ABILITY_ACTIVE_742.get(0, (True, True, True, True)))
            if mp > 0.12 and edist <= 820.0:
                if active[3] and level >= 6 and cd_r <= 0.01 and edist <= 780.0 and (
                    ehp < 0.68 or edist < 480.0 or hp < 0.5
                ):
                    cast_ab = 4
                else:
                    for ab, cd in ((1, cd_q), (2, cd_w), (3, cd_e)):
                        if active[ab - 1] and cd <= 0.01 and not (ab == 3 and edist > 650.0):
                            cast_ab = ab
                            break
            if cast_ab:
                return CMD_CAST_Q + cast_ab - 1, ax, ay, opp_slot
        if edist <= atk_range + 45.0:
            return CMD_ATTACK_HERO, ax, ay, opp_slot
        if edist < 780.0 and hp > 0.38 and (ehp < 0.55 or edist < 420.0):
            return CMD_MOVE, ax, ay, 0

    # Late-game Roshan
    if gt >= 420.0 and k in (1, 2):
        rx, ry = ROSHAN_PIT_5V5
        rdx, rdy = rx - sx, ry - sy
        rd = math.hypot(rdx, rdy)
        ax, ay = _unit_dir(rdx, rdy)
        if rd <= 300.0:
            return CMD_ATTACK_ROSHAN, ax, ay, 0
        if rd < 2600.0:
            return CMD_MOVE, ax, ay, 0

    # Nearest visible enemy creep (obs has no creep slot id -> approach only)
    nearest_creep_d = 1e18
    nearest_creep_x = nearest_creep_y = 0.0
    for ci in range(12):
        base = OBS_CREEPS + ci * CREEP_STRIDE
        if o[base + CREEP_ALIVE] < 0.5:
            continue
        if o[base + CREEP_IS_ENEMY] < 0.5:
            continue
        cx = sx + float(o[base + CREEP_REL_X]) * 1800.0
        cy = sy + float(o[base + CREEP_REL_Y]) * 1800.0
        cd = math.hypot(cx - sx, cy - sy)
        if cd < nearest_creep_d:
            nearest_creep_d = cd
            nearest_creep_x, nearest_creep_y = cx, cy

    # Enemy tower block (Stage 3: registers first enemy structure)
    if float(o[TOWER_EN_ALIVE]) > 0.5:
        twx = float(o[TOWER_EN_X]) * D2_MAP_HALF
        twy = float(o[TOWER_EN_Y]) * D2_MAP_HALF
        td = math.hypot(twx - sx, twy - sy)
        ax, ay = _unit_dir(twx - sx, twy - sy)
        if td <= atk_range + 100.0 and hp > 0.25:
            tower_target = 12 if team == 0 else 0
            return CMD_ATTACK_TOWER, ax, ay, tower_target
        if td < 1100.0:
            return CMD_MOVE, ax, ay, 0
    if nearest_creep_d < 900.0:
        ax, ay = _unit_dir(nearest_creep_x - sx, nearest_creep_y - sy)
        if nearest_creep_d > atk_range:
            return CMD_MOVE, ax, ay, 0

    wx, wy = _lane_target_5v5(sx, sy, lane, team)
    ax, ay = _unit_dir(wx - sx, wy - sy)
    if math.hypot(wx - sx, wy - sy) > 40.0:
        return CMD_MOVE, ax, ay, 0
    return CMD_NOOP, 0.0, 0.0, 0


def _scripted_5v5_numpy(obs: np.ndarray, states=None, slot_ids=None, lineup=None):
    obs = np.asarray(obs, dtype=np.float32)
    if obs.ndim == 2:
        obs = obs[:, None, :]
    N, A, _ = obs.shape
    cmd = np.zeros((N, A), dtype=np.int64)
    aim = np.zeros((N, A, 2), dtype=np.float32)
    aim[..., 0] = 1.0
    tgt = np.zeros((N, A), dtype=np.int32)
    if slot_ids is None:
        if A == 10:
            slot_ids = list(range(10))
        elif A == 5:
            slot_ids = list(range(5))
        else:
            slot_ids = list(range(A))
    if lineup is None:
        lineup = DEFAULT_5V5_LINEUP
    for i in range(N):
        st = states[i] if states is not None else None
        for a in range(A):
            slot = int(slot_ids[a]) % D2_MAX_HEROES
            if st is not None and getattr(st, "heroes", None) is not None:
                tick = int(getattr(st, "tick", 0))
                c, ax, ay, t = _scripted_5v5_state_act(st, slot, tick)
            else:
                hid = int(lineup[slot]) if slot < len(lineup) else 11
                tick = int(round(float(obs[i, a, GLOBAL_TIME]) * 900.0 * 30.0))
                c, ax, ay, t = _scripted_5v5_obs_act(obs[i, a], slot, hid, tick)
            cmd[i, a] = int(c)
            n = math.hypot(ax, ay)
            if n > 1e-6:
                aim[i, a, 0] = ax / n
                aim[i, a, 1] = ay / n
            tgt[i, a] = int(t)
    return cmd, aim, tgt


def scripted_5v5_policy(obs, state_ptr=None, player: int = 0, team=None, lineup=None):
    """Rule-based 5v5 team bot (all 10 heroes, or a 5-agent team subset).

    `obs` is [N, A, 160] (A=10 full match, or A=5 with `team` 0/1). When
    `state_ptr` is supplied (D2EnvState / pointer / list), the bot uses full
    state for lane creeps, wards, Roshan, structures and buyback; otherwise it
    falls back to pure-observation decisions. Returns dict with `cmd` int64,
    `aim` float32 and `target_idx` int32 matching `scripted_sf_policy`.
    """
    is_torch = torch is not None and isinstance(obs, torch.Tensor)
    if is_torch:
        orig = obs
        if orig.ndim == 3:
            N, A = orig.shape[0], orig.shape[1]
            o_np = orig.detach().float().cpu().numpy()
        elif orig.ndim == 2:
            N, A = orig.shape[0], 1
            o_np = orig.reshape(N, 1, orig.shape[-1]).detach().float().cpu().numpy()
        else:
            N, A = 1, 1
            o_np = orig.reshape(1, 1, -1).detach().float().cpu().numpy()
    else:
        arr = np.asarray(obs, dtype=np.float32)
        if arr.ndim == 3:
            N, A = arr.shape[0], arr.shape[1]
            o_np = arr
        elif arr.ndim == 2:
            N, A = arr.shape[0], 1
            o_np = arr[:, None, :]
        else:
            N, A = 1, 1
            o_np = arr.reshape(1, 1, -1)

    if A == 10:
        slot_ids = list(range(10))
    elif A == 5:
        base = 5 if team == 1 else 0
        slot_ids = [base + i for i in range(5)]
    elif A == 1:
        slot_ids = [int(player) % D2_MAX_HEROES]
    else:
        base = 5 if team == 1 else 0
        slot_ids = [(base + i) % D2_MAX_HEROES for i in range(A)]

    states = _states_from_ptr(state_ptr, N)
    # Fill hero ids from state when available
    line = list(lineup) if lineup is not None else list(DEFAULT_5V5_LINEUP)
    c, a, t = _scripted_5v5_numpy(o_np, states=states, slot_ids=slot_ids, lineup=line)

    if is_torch:
        dev = orig.device
        return {
            "cmd": torch.as_tensor(c, dtype=torch.long, device=dev).reshape(N, A),
            "aim": torch.as_tensor(a, dtype=torch.float32, device=dev).reshape(N, A, 2),
            "target_idx": torch.as_tensor(t, dtype=torch.int32, device=dev).reshape(N, A),
        }
    return {
        "cmd": c.reshape(N, A),
        "aim": a.reshape(N, A, 2),
        "target_idx": t.reshape(N, A),
    }


__all__ = [
    "D2Action",
    "D2MapData",
    "D2EnvState",
    "D2Hero",
    "D2Creep",
    "D2Tower",
    "D2Projectile",
    "D2Rune",
    "D2Roshan",
    "D2Ward",
    "D2Courier",
    "D2Barracks",
    "D2DroppedItem",
    "D2Modifier",
    "D2HeroModBank",
    "D2Thinker",
    "D2LinearWave",
    "D2HeroExtState",
    "Dota2VecEnv",
    "load_library",
    "load_map",
    "save_map",
    "decode_actions_torch",
    "decode_actions_numpy",
    "scripted_sf_policy",
    "scripted_5v5_policy",
    "HERO_NAMES_742",
    "HERO_LABELS_742",
    "HERO_ABILITY_ACTIVE_742",
    "DEFAULT_5V5_LINEUP",
    "SLOT_LANE_5V5",
    "LANE_WAYPOINTS_5V5",
    "ITEM_NAMES_66",
    "ITEM_COSTS_66",
    "ITEM_SECRET_SHOP_IDS",
    "ITEM_BUILDS_5V5",
    "SECRET_SHOP_RADIANT_5V5",
    "SECRET_SHOP_DIRE_5V5",
    "hero_name",
    "hero_label",
    "aim_to_dir",
    "CMD_BUYBACK",
    "CMD_PLACE_WARD",
    "CMD_ATTACK_ROSHAN",
    "CMD_LEVEL_UP",
    "CMD_TP_SCROLL",
    "CMD_GLYPH",
    "CMD_COURIER",
    "D2CmdType",
    "D2_CMD_LEVEL_UP",
    "D2_CMD_TP_SCROLL",
    "D2_CMD_GLYPH",
    "D2_CMD_COURIER",
    "NUM_CMD",
    "NUM_CMD_5V5",
    "MAX_ITEM_ID",
]
