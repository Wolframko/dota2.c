#ifndef DOTA2_REAL_STATE_H
#define DOTA2_REAL_STATE_H

#include <stdint.h>

/*
 * Pure POD state definitions for the full Patch 7.42 Dota 2 subsystems
 * embedded inside D2EnvState::real:
 *   - D2Inventory742[10]      (308 items, recipes, 3-slot backpack, stash, neutral crafting)
 *   - D2LaneRulesState        (creep/tower aggro, 2048 cuttable trees, reliable/unreliable gold, day/night, spawnboxes)
 *   - D2ObjectivesState       (8 runes, 2 Lotus Pools, 2 Twin Gates, 8 Watchers, Tormentor, 2 Outposts)
 *   - D2CombatUnifiedState    (32 homing spell projs, barriers, N-th hit counter, lifesteal)
 *   - D2SummonTalentState     (32 managed summons/illusions/clones, 8-bit talents, Scepter/Shard, D/F CDs)
 *
 * Included by include/dota2.h right after D2Projectile / D2DroppedItem.
 */

#ifndef D2_REAL_STATE_TYPES_DEFINED
#define D2_REAL_STATE_TYPES_DEFINED

/* ---------------- G2: Extended 308-Item Inventory & Neutral Crafting ---------------- */
typedef struct {
    int32_t main_slots[6];
    float   main_cd[6];
    int32_t main_charges[6];
    float   main_buy_time[6], main_unlock_cd[6];
    int32_t backpack[3];
    float   backpack_cd[3];
    int32_t backpack_charges[3];
    float   backpack_buy_time[3];
    int32_t stash[6], stash_charges[6];
    float   stash_cd[6], stash_buy_time[6], stash_unlock_cd[6];
    int32_t neutral_artifact, neutral_enchant;
    float   neutral_cd;
    int32_t madstones;
    uint8_t pt_attr, armlet_on, smoke_active;
    float   smoke_timer, tango_timer;
    uint8_t tango_iron_branch;
    float   clarity_timer, salve_timer, bottle_timer, dust_reveal_timer;
    float   pending_hp, dust_cd, grenade_cd, lotus_cd, smoke_cd;
    int32_t arcane_recipes, lance_recipes;
} D2Inventory742;

/* ---------------- G3: Lane Aggro, Destructible Trees, Vision & Economy ---------------- */
typedef struct {
    uint8_t target_kind, target_idx;
    uint8_t flags;
} D2LaneCreep;

enum { D2_LANE_SIEGE = 1, D2_LANE_INVULN = 2 };

typedef struct {
    uint64_t    tree_cut_mask[32];
    int16_t     cut_tree_idx[64];
    float       cut_tree_timer[64];
    float       hero_aggro_cd[D2_MAX_HEROES];
    float       reliable_gold[D2_MAX_HEROES];
    float       unreliable_gold[D2_MAX_HEROES];
    float       forced_night_timer;
    uint16_t    assist_ticks[D2_MAX_HEROES][D2_MAX_HEROES];
    uint8_t     kill_streak[D2_MAX_HEROES];
    uint8_t     is_night, forced_night;
    uint8_t     cut_count;
    uint8_t     camp_stack_count[D2_MAX_CAMPS];
    D2LaneCreep creep[D2_MAX_CREEPS];
} D2LaneRulesState;

/* ---------------- G4: Patch 7.42 Map Objectives ---------------- */
typedef enum {
    D2_RUNE_NONE = 0,
    D2_RUNE_WATER = 1,
    D2_RUNE_BOUNTY = 2,
    D2_RUNE_DOUBLE_DAMAGE = 3,
    D2_RUNE_HASTE = 4,
    D2_RUNE_REGENERATION = 5,
    D2_RUNE_INVISIBILITY = 6,
    D2_RUNE_ARCANE = 7,
    D2_RUNE_SHIELD = 8,
    D2_RUNE_ILLUSION = 9,
    D2_RUNE_WISDOM = 10
} D2RuneType742;

enum {
    D2_OBJ_BOUNTY_RADIANT, D2_OBJ_BOUNTY_DIRE,
    D2_OBJ_BOUNTY_TOP, D2_OBJ_BOUNTY_BOTTOM,
    D2_OBJ_RIVER_TOP, D2_OBJ_RIVER_BOTTOM,
    D2_OBJ_WISDOM_RADIANT, D2_OBJ_WISDOM_DIRE,
    D2_OBJ_RUNE_COUNT
};

enum {
    D2_OBJ_WATCHER_COUNT = 8,
    D2_OBJ_SITE_COUNT = 2,
    D2_RUNE_SPAWN_ILLUSIONS = 11,
    D2_RUNE_ILLUSION_COUNT = 2,
    D2_OBJ_LOTUS_CAP = 6
};

typedef struct { float x, y; } D2ObjPoint;

typedef struct {
    D2ObjPoint pos;
    uint8_t    type;
    uint16_t   bounty_count;
} D2RuneExt;

typedef struct {
    float expires_at[D2_RUNE_ILLUSION - D2_RUNE_DOUBLE_DAMAGE + 1];
} D2RuneBuff;

typedef struct {
    D2ObjPoint pos;
    uint8_t    lotus_count;
} D2ObjLotusPool;

typedef struct {
    float  x, y;
    float  active_timer, disabled_timer;
    float  transition_at;
    int8_t owner_team;
} D2ObjWatcher;

typedef struct {
    D2ObjPoint pos;
    uint8_t    owner_team;
} D2ObjOutpost;

typedef struct {
    D2ObjPoint pos;
    float      hp, max_hp;
    float      barrier, max_barrier, barrier_regen;
    float      armor, mr;
    float      respawn_at;
    uint32_t   death_count;
    uint8_t    alive, side;
} D2ObjTormentor;

typedef enum {
    D2_OBJ_CHANNEL_NONE,
    D2_OBJ_CHANNEL_LOTUS,
    D2_OBJ_CHANNEL_GATE,
    D2_OBJ_CHANNEL_WATCHER_CAPTURE,
    D2_OBJ_CHANNEL_WATCHER_SABOTAGE,
    D2_OBJ_CHANNEL_OUTPOST
} D2ObjChannelKind;

typedef struct {
    float   ends_at;
    uint8_t kind, site;
} D2ObjChannel;

typedef struct {
    D2RuneExt      runes[D2_OBJ_RUNE_COUNT];
    D2RuneBuff     rune_buffs[D2_MAX_HEROES];
    float          shield_barrier[D2_MAX_HEROES];
    float          reliable_gold[D2_MAX_HEROES];
    uint8_t        has_shard[D2_MAX_HEROES];
    uint8_t        has_bottle[D2_MAX_HEROES];
    D2ObjLotusPool lotus_pools[D2_OBJ_SITE_COUNT];
    D2ObjPoint     twin_gates[D2_OBJ_SITE_COUNT];
    float          twin_gate_elevation[D2_OBJ_SITE_COUNT];
    D2ObjWatcher   watchers[D2_OBJ_WATCHER_COUNT];
    D2ObjOutpost   outposts[D2_OBJ_SITE_COUNT];
    D2ObjPoint     tormentor_pits[D2_OBJ_SITE_COUNT];
    D2ObjTormentor tormentor;
    D2ObjChannel   channels[D2_MAX_HEROES];
    uint32_t       lotus_pickups[D2_MAX_HEROES];
    float          game_time;
    uint32_t       rng_state;
    uint32_t       next_river_spawn;
    uint8_t        last_power_type, next_power_side;
} D2ObjectivesState;

/* ---------------- G1: Unified Combat (Homing Spell Projs, Barriers, Lifesteal) ---------------- */
#define D2_MAX_SPELL_PROJS 32
#ifndef D2_STATE_ETHEREAL
#define D2_STATE_ETHEREAL (1u << 12)
#endif

typedef struct D2SpellProj {
    float    x, y, speed, dmg, aoe_radius;
    int8_t   caster_slot, target_slot;
    uint8_t  active, team, dmg_type, pierces_bkb, disjointable, ability_slot;
    uint16_t apply_mod_id, _pad;
    float    apply_mod_dur, apply_ms_pct;
    uint32_t apply_state_mask;
} D2SpellProj;

typedef struct D2CombatUnifiedState {
    D2SpellProj spell_projs[D2_MAX_SPELL_PROJS];
    float       phys_barrier[D2_MAX_HEROES];
    float       magic_barrier[D2_MAX_HEROES];
    float       all_barrier[D2_MAX_HEROES];
    uint8_t     hit_counter[D2_MAX_HEROES];
    float       lifesteal_pct[D2_MAX_HEROES];
    float       spell_lifesteal_pct[D2_MAX_HEROES];
} D2CombatUnifiedState;

/* ---------------- G5: Managed Summons / Illusions / Clones & Talents / Scepter / Shard ---------------- */
#define D2_MAX_SUMMONS 32

typedef struct D2Summon {
    float   x, y, z, yaw;
    float   hp, max_hp, mp, max_mp;
    float   dmg, armor, mr, move_speed, attack_range, attack_cd, bat, proj_speed;
    float   lifetime, dmg_dealt_mult, dmg_taken_mult, bounty_gold, bounty_xp;
    float   vis_day, vis_night;
    int32_t owner_slot, kind;
    uint8_t team, is_illusion, is_clone, is_ward_unit, alive, vis_mask;
    int32_t order_cmd;
    float   order_tx, order_ty;
    int32_t order_target_kind, order_target_idx;
} D2Summon;

typedef struct D2SummonTalentState {
    D2Summon     summons[D2_MAX_SUMMONS];
    uint8_t      talent_mask[D2_MAX_HEROES];
    uint8_t      has_scepter[D2_MAX_HEROES];
    uint8_t      has_shard[D2_MAX_HEROES];
    float        cd_d[D2_MAX_HEROES];
    float        cd_f[D2_MAX_HEROES];
    D2Projectile summon_projectiles[D2_MAX_PROJ];
} D2SummonTalentState;

/* Aggregate container appended to D2EnvState (preserves all prior field offsets!) */
typedef struct {
    D2Inventory742       inv742[D2_MAX_HEROES];
    D2LaneRulesState     lane_rules;
    D2ObjectivesState    objectives;
    D2CombatUnifiedState combat;
    D2SummonTalentState  summons;
} D2RealDotaState;

#endif /* D2_REAL_STATE_TYPES_DEFINED */
#endif /* DOTA2_REAL_STATE_H */
