"""Shared bit-exact ctypes mirrors for include/dota2_real_state.h (D2RealDotaState).

Imported by both rl/env_wrapper.py and web/play_server.py so D2EnvState::real
is inspected cleanly (inventory742, backpack, neutral items, day/night, cut trees,
runes, Lotus Pools, Twin Gates, Watchers, Tormentor, Outposts, summons/illusions,
talents, Scepter/Shard, and homing spell projectiles).
"""

from __future__ import annotations

import ctypes

D2_MAX_HEROES = 10
D2_MAX_CREEPS = 64
D2_MAX_CAMPS = 18
D2_MAX_PROJ = 64
D2_MAX_SPELL_PROJS = 32
D2_MAX_SUMMONS = 32
D2_OBJ_RUNE_COUNT = 8
D2_OBJ_WATCHER_COUNT = 8
D2_OBJ_SITE_COUNT = 2
D2_ENTITY_MAX = 128
D2_ENTITY_FEAT = 48
D2_GLOBAL_FEAT = 64
D2_ENTITY_OBS_DIM = D2_GLOBAL_FEAT + D2_ENTITY_MAX * D2_ENTITY_FEAT  # 6208


class _D2ProjMirror(ctypes.Structure):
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


class D2Inventory742(ctypes.Structure):
    _fields_ = [
        ("main_slots", ctypes.c_int32 * 6),
        ("main_cd", ctypes.c_float * 6),
        ("main_charges", ctypes.c_int32 * 6),
        ("main_buy_time", ctypes.c_float * 6),
        ("main_unlock_cd", ctypes.c_float * 6),
        ("backpack", ctypes.c_int32 * 3),
        ("backpack_cd", ctypes.c_float * 3),
        ("backpack_charges", ctypes.c_int32 * 3),
        ("backpack_buy_time", ctypes.c_float * 3),
        ("stash", ctypes.c_int32 * 6),
        ("stash_charges", ctypes.c_int32 * 6),
        ("stash_cd", ctypes.c_float * 6),
        ("stash_buy_time", ctypes.c_float * 6),
        ("stash_unlock_cd", ctypes.c_float * 6),
        ("neutral_artifact", ctypes.c_int32),
        ("neutral_enchant", ctypes.c_int32),
        ("neutral_cd", ctypes.c_float),
        ("madstones", ctypes.c_int32),
        ("pt_attr", ctypes.c_uint8),
        ("armlet_on", ctypes.c_uint8),
        ("smoke_active", ctypes.c_uint8),
        ("smoke_timer", ctypes.c_float),
        ("tango_timer", ctypes.c_float),
        ("tango_iron_branch", ctypes.c_uint8),
        ("clarity_timer", ctypes.c_float),
        ("salve_timer", ctypes.c_float),
        ("bottle_timer", ctypes.c_float),
        ("dust_reveal_timer", ctypes.c_float),
        ("pending_hp", ctypes.c_float),
        ("dust_cd", ctypes.c_float),
        ("grenade_cd", ctypes.c_float),
        ("lotus_cd", ctypes.c_float),
        ("smoke_cd", ctypes.c_float),
        ("arcane_recipes", ctypes.c_int32),
        ("lance_recipes", ctypes.c_int32),
    ]


class D2LaneCreep(ctypes.Structure):
    _fields_ = [
        ("target_kind", ctypes.c_uint8),
        ("target_idx", ctypes.c_uint8),
        ("flags", ctypes.c_uint8),
    ]


class D2LaneRulesState(ctypes.Structure):
    _fields_ = [
        ("tree_cut_mask", ctypes.c_uint64 * 32),
        ("cut_tree_idx", ctypes.c_int16 * 64),
        ("cut_tree_timer", ctypes.c_float * 64),
        ("hero_aggro_cd", ctypes.c_float * D2_MAX_HEROES),
        ("reliable_gold", ctypes.c_float * D2_MAX_HEROES),
        ("unreliable_gold", ctypes.c_float * D2_MAX_HEROES),
        ("forced_night_timer", ctypes.c_float),
        ("assist_ticks", (ctypes.c_uint16 * D2_MAX_HEROES) * D2_MAX_HEROES),
        ("kill_streak", ctypes.c_uint8 * D2_MAX_HEROES),
        ("is_night", ctypes.c_uint8),
        ("forced_night", ctypes.c_uint8),
        ("cut_count", ctypes.c_uint8),
        ("camp_stack_count", ctypes.c_uint8 * D2_MAX_CAMPS),
        ("creep", D2LaneCreep * D2_MAX_CREEPS),
    ]


class D2ObjPoint(ctypes.Structure):
    _fields_ = [("x", ctypes.c_float), ("y", ctypes.c_float)]


class D2RuneExt(ctypes.Structure):
    _fields_ = [
        ("pos", D2ObjPoint),
        ("type", ctypes.c_uint8),
        ("bounty_count", ctypes.c_uint16),
    ]


class D2RuneBuff(ctypes.Structure):
    _fields_ = [("expires_at", ctypes.c_float * 7)]


class D2ObjLotusPool(ctypes.Structure):
    _fields_ = [("pos", D2ObjPoint), ("lotus_count", ctypes.c_uint8)]


class D2ObjWatcher(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float),
        ("y", ctypes.c_float),
        ("active_timer", ctypes.c_float),
        ("disabled_timer", ctypes.c_float),
        ("transition_at", ctypes.c_float),
        ("owner_team", ctypes.c_int8),
    ]


class D2ObjOutpost(ctypes.Structure):
    _fields_ = [("pos", D2ObjPoint), ("owner_team", ctypes.c_uint8)]


class D2ObjTormentor(ctypes.Structure):
    _fields_ = [
        ("pos", D2ObjPoint),
        ("hp", ctypes.c_float),
        ("max_hp", ctypes.c_float),
        ("barrier", ctypes.c_float),
        ("max_barrier", ctypes.c_float),
        ("barrier_regen", ctypes.c_float),
        ("armor", ctypes.c_float),
        ("mr", ctypes.c_float),
        ("respawn_at", ctypes.c_float),
        ("death_count", ctypes.c_uint32),
        ("alive", ctypes.c_uint8),
        ("side", ctypes.c_uint8),
    ]


class D2ObjChannel(ctypes.Structure):
    _fields_ = [
        ("ends_at", ctypes.c_float),
        ("kind", ctypes.c_uint8),
        ("site", ctypes.c_uint8),
    ]


class D2ObjectivesState(ctypes.Structure):
    _fields_ = [
        ("runes", D2RuneExt * D2_OBJ_RUNE_COUNT),
        ("rune_buffs", D2RuneBuff * D2_MAX_HEROES),
        ("shield_barrier", ctypes.c_float * D2_MAX_HEROES),
        ("reliable_gold", ctypes.c_float * D2_MAX_HEROES),
        ("has_shard", ctypes.c_uint8 * D2_MAX_HEROES),
        ("has_bottle", ctypes.c_uint8 * D2_MAX_HEROES),
        ("lotus_pools", D2ObjLotusPool * D2_OBJ_SITE_COUNT),
        ("twin_gates", D2ObjPoint * D2_OBJ_SITE_COUNT),
        ("twin_gate_elevation", ctypes.c_float * D2_OBJ_SITE_COUNT),
        ("watchers", D2ObjWatcher * D2_OBJ_WATCHER_COUNT),
        ("outposts", D2ObjOutpost * D2_OBJ_SITE_COUNT),
        ("tormentor_pits", D2ObjPoint * D2_OBJ_SITE_COUNT),
        ("tormentor", D2ObjTormentor),
        ("channels", D2ObjChannel * D2_MAX_HEROES),
        ("lotus_pickups", ctypes.c_uint32 * D2_MAX_HEROES),
        ("game_time", ctypes.c_float),
        ("rng_state", ctypes.c_uint32),
        ("next_river_spawn", ctypes.c_uint32),
        ("last_power_type", ctypes.c_uint8),
        ("next_power_side", ctypes.c_uint8),
    ]


class D2SpellProj(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float),
        ("y", ctypes.c_float),
        ("speed", ctypes.c_float),
        ("dmg", ctypes.c_float),
        ("aoe_radius", ctypes.c_float),
        ("caster_slot", ctypes.c_int8),
        ("target_slot", ctypes.c_int8),
        ("active", ctypes.c_uint8),
        ("team", ctypes.c_uint8),
        ("dmg_type", ctypes.c_uint8),
        ("pierces_bkb", ctypes.c_uint8),
        ("disjointable", ctypes.c_uint8),
        ("ability_slot", ctypes.c_uint8),
        ("apply_mod_id", ctypes.c_uint16),
        ("_pad", ctypes.c_uint16),
        ("apply_mod_dur", ctypes.c_float),
        ("apply_ms_pct", ctypes.c_float),
        ("apply_state_mask", ctypes.c_uint32),
    ]


class D2CombatUnifiedState(ctypes.Structure):
    _fields_ = [
        ("spell_projs", D2SpellProj * D2_MAX_SPELL_PROJS),
        ("phys_barrier", ctypes.c_float * D2_MAX_HEROES),
        ("magic_barrier", ctypes.c_float * D2_MAX_HEROES),
        ("all_barrier", ctypes.c_float * D2_MAX_HEROES),
        ("hit_counter", ctypes.c_uint8 * D2_MAX_HEROES),
        ("lifesteal_pct", ctypes.c_float * D2_MAX_HEROES),
        ("spell_lifesteal_pct", ctypes.c_float * D2_MAX_HEROES),
    ]


class D2Summon(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("z", ctypes.c_float), ("yaw", ctypes.c_float),
        ("hp", ctypes.c_float), ("max_hp", ctypes.c_float), ("mp", ctypes.c_float), ("max_mp", ctypes.c_float),
        ("dmg", ctypes.c_float), ("armor", ctypes.c_float), ("mr", ctypes.c_float), ("move_speed", ctypes.c_float),
        ("attack_range", ctypes.c_float), ("attack_cd", ctypes.c_float), ("bat", ctypes.c_float), ("proj_speed", ctypes.c_float),
        ("lifetime", ctypes.c_float), ("dmg_dealt_mult", ctypes.c_float), ("dmg_taken_mult", ctypes.c_float),
        ("bounty_gold", ctypes.c_float), ("bounty_xp", ctypes.c_float),
        ("vis_day", ctypes.c_float), ("vis_night", ctypes.c_float),
        ("owner_slot", ctypes.c_int32), ("kind", ctypes.c_int32),
        ("team", ctypes.c_uint8), ("is_illusion", ctypes.c_uint8), ("is_clone", ctypes.c_uint8),
        ("is_ward_unit", ctypes.c_uint8), ("alive", ctypes.c_uint8), ("vis_mask", ctypes.c_uint8),
        ("order_cmd", ctypes.c_int32),
        ("order_tx", ctypes.c_float), ("order_ty", ctypes.c_float),
        ("order_target_kind", ctypes.c_int32), ("order_target_idx", ctypes.c_int32),
    ]


class D2SummonTalentState(ctypes.Structure):
    _fields_ = [
        ("summons", D2Summon * D2_MAX_SUMMONS),
        ("talent_mask", ctypes.c_uint8 * D2_MAX_HEROES),
        ("has_scepter", ctypes.c_uint8 * D2_MAX_HEROES),
        ("has_shard", ctypes.c_uint8 * D2_MAX_HEROES),
        ("cd_d", ctypes.c_float * D2_MAX_HEROES),
        ("cd_f", ctypes.c_float * D2_MAX_HEROES),
        ("summon_projectiles", _D2ProjMirror * D2_MAX_PROJ),
    ]


class D2RealDotaState(ctypes.Structure):
    _fields_ = [
        ("inv742", D2Inventory742 * D2_MAX_HEROES),
        ("lane_rules", D2LaneRulesState),
        ("objectives", D2ObjectivesState),
        ("combat", D2CombatUnifiedState),
        ("summons", D2SummonTalentState),
    ]
