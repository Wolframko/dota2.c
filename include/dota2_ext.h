#ifndef DOTA2_EXT_H
#define DOTA2_EXT_H

#include <stdint.h>

/*
 * Shared POD runtime banks for the 127-hero clean-room Patch 7.42 engine:
 *   - D2Modifier pool (16 active modifiers / hero)
 *   - D2Thinker pool (32 / env)
 *   - D2LinearWave pool (32 / env)
 *   - D2HeroExtState embedded directly inside D2EnvState
 *
 * Pure POD, zero STL/heap, CPU + CUDA compatible.  Kept in a separate
 * header so include/dota2.h can embed D2HeroExtState without pulling in
 * the DOTA_HD helper functions from dota_modifiers.cuh / hero_common.cuh.
 */

#define D2_MAX_MODS_PER_HERO  16
#define D2_MAX_THINKERS       32
#define D2_MAX_LINEAR_WAVES   32

/* Unit state bitmask (matches Source 2 m_nUnitState64 concepts) */
#define D2_STATE_STUNNED      (1u << 0)
#define D2_STATE_SILENCED     (1u << 1)
#define D2_STATE_ROOTED       (1u << 2)
#define D2_STATE_DISARMED     (1u << 3)
#define D2_STATE_HEXED        (1u << 4)
#define D2_STATE_FEARED       (1u << 5)
#define D2_STATE_BROKEN       (1u << 6)
#define D2_STATE_BKB          (1u << 7)
#define D2_STATE_INVULN       (1u << 8)
#define D2_STATE_INVIS        (1u << 9)
#define D2_STATE_MUTED        (1u << 10)
#define D2_STATE_PHASED       (1u << 11)

/* Modifier flags */
#define D2_MOD_FLAG_DEBUFF        (1u << 0)
#define D2_MOD_FLAG_DISPELLABLE   (1u << 1)
#define D2_MOD_FLAG_PIERCES_BKB   (1u << 2)
#define D2_MOD_FLAG_PERSIST_DEATH (1u << 3)
#define D2_MOD_FLAG_STACK_REFRESH (1u << 4)

typedef struct {
    uint16_t mod_id;          /* unique modifier type ID (0 = empty slot) */
    uint8_t  active;
    uint8_t  flags;           /* D2_MOD_FLAG_* */
    int8_t   caster_slot;     /* hero slot 0..9 or -1 */
    uint8_t  stacks;          /* 1..255 */
    uint8_t  max_stacks;
    uint8_t  dot_dmg_type;    /* D2_DMG_PHYSICAL / MAGICAL / PURE */
    float    remaining;       /* seconds remaining (<0 = permanent passive/aura) */
    float    duration;        /* initial duration */
    float    tick_interval;   /* >0 for periodic DoT/HoT */
    float    tick_accum;      /* accumulator towards tick_interval */
    float    dot_dmg;         /* damage per tick (+dmg, negative = HoT heal) */
    /* Additive stat deltas (scaled by stacks when stackable) */
    float    delta_armor;
    float    delta_mr;        /* fractional MR delta */
    float    delta_ms_flat;
    float    delta_ms_pct;    /* e.g. -0.20 = 20% slow, +0.30 = 30% haste */
    float    delta_as;
    float    delta_dmg;
    float    delta_evasion;
    float    delta_status_res;
    uint32_t state_mask;      /* D2_STATE_* bitmask */
} D2Modifier;

typedef struct {
    D2Modifier mods[D2_MAX_MODS_PER_HERO];
} D2HeroModBank;

typedef struct {
    float    armor;
    float    mr;
    float    ms_flat;
    float    ms_pct;
    float    as;
    float    dmg;
    float    evasion;
    float    status_res;
    uint32_t state_mask;
} D2ModAggStats;

typedef struct {
    uint16_t effect_id;
    uint8_t  active;
    uint8_t  team;
    int8_t   caster_slot;
    uint8_t  dmg_type;
    uint8_t  pierces_bkb;
    uint8_t  apply_mod_flags;
    float    x, y, radius;
    float    delay;           /* >0 until first detonation */
    float    duration;        /* remaining active duration after delay */
    float    interval;        /* >0 for periodic AoE ticks (0 = one-shot detonation) */
    float    tick_accum;
    float    dmg;
    uint16_t apply_mod_id;
    uint16_t _pad;
    float    apply_mod_dur;
    uint32_t apply_state_mask;
    float    apply_ms_pct;
} D2Thinker;

typedef struct {
    uint16_t effect_id;
    uint8_t  active;
    uint8_t  team;
    int8_t   caster_slot;
    uint8_t  dmg_type;
    uint8_t  pierces_bkb;
    uint8_t  _pad;
    float    x, y;
    float    vx, vy;          /* velocity units/sec */
    float    start_radius;
    float    end_radius;
    float    traveled;
    float    max_dist;
    float    dmg;
    uint16_t hit_hero_mask;   /* bit i = hero slot i already hit */
    uint16_t apply_mod_id;
    float    apply_mod_dur;
    uint32_t apply_state_mask;
    float    apply_ms_pct;
} D2LinearWave;

/* Per-match extended Wave 0 runtime banks (modifiers, thinkers, linear waves, PRD streaks) */
typedef struct {
    D2HeroModBank mods[D2_MAX_HEROES];
    D2Thinker     thinkers[D2_MAX_THINKERS];
    D2LinearWave  waves[D2_MAX_LINEAR_WAVES];
    uint16_t      prd_streak[D2_MAX_HEROES][4]; /* per-hero per-slot PRD streak */
    uint8_t       ability_lvl[D2_MAX_HEROES][4]; /* explicit Q/W/E/R learned ranks */
} D2HeroExtState;

#endif /* DOTA2_EXT_H */
