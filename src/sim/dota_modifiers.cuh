#ifndef DOTA2_MODIFIERS_CUH
#define DOTA2_MODIFIERS_CUH

#include "dota2.h"
#include <math.h>
#include <stdint.h>

/*
 * Pure DOTA_HD, zero-heap Wave 0 1:1 Engine Primitives:
 *   1. D2Modifier pool (16 active modifiers / hero): buffs, debuffs, periodic DoTs,
 *      stacking effects, stat deltas, and unit state flags (STUN/SILENCE/ROOT/DISARM/HEX/FEAR/BREAK/BKB/INVULN)
 *   2. D2Thinker pool (32 / env): delayed AoE strikes (LSA, Torrent, Sunstrike) and
 *      ground periodic zones (Acid Spray, Shrapnel, Macropyre, Chronosphere)
 *   3. D2LinearWave pool (32 / env): travelling linear spell projectiles (Dragon Slave,
 *      Requiem lines, Powershot, Earth Spike, Crypt Swarm) with per-hero hit bitmask
 *   4. Exact Valve Dota 2 PRD (Pseudo-Random Distribution) RNG table & roll function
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

/* Damage types (matches Dota 2 DAMAGE_TYPE_*) */
#define D2_DMG_PHYSICAL 1
#define D2_DMG_MAGICAL  2
#define D2_DMG_PURE     4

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

/* Exact Valve Dota 2 PRD C(p) lookup for p in [0.05..0.95] (5% increments) + binary search fallback */
DOTA_HD float d2_prd_c_from_p(float p) {
    if (p <= 0.0f) return 0.0f;
    if (p >= 1.0f) return 1.0f;
    /* Compute exact C via monotonic binary search on expected trials E[N] = 1/p */
    float lo = 0.0f, hi = p;
    for (int it = 0; it < 22; ++it) {
        float mid = 0.5f * (lo + hi);
        float p_fail_cum = 1.0f;
        float expected_n = 0.0f;
        int max_n = (int)ceilf(1.0f / (mid > 1e-6f ? mid : 1e-6f));
        if (max_n > 200) max_n = 200;
        for (int n = 1; n <= max_n; ++n) {
            float pn = mid * (float)n;
            if (pn > 1.0f) pn = 1.0f;
            float prob_hit_at_n = p_fail_cum * pn;
            expected_n += (float)n * prob_hit_at_n;
            p_fail_cum *= (1.0f - pn);
            if (p_fail_cum < 1e-7f) break;
        }
        float actual_p = (expected_n > 1e-6f) ? (1.0f / expected_n) : 1.0f;
        if (actual_p < p) lo = mid;
        else              hi = mid;
    }
    return 0.5f * (lo + hi);
}

DOTA_HD uint32_t d2_mod_xorshift32(uint32_t *state) {
    uint32_t x = *state;
    if (x == 0u) x = 0x9E3779B9u;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    *state = x;
    return x;
}

DOTA_HD float d2_mod_rand01(uint32_t *state) {
    return (float)(d2_mod_xorshift32(state) & 0x00FFFFFFu) * (1.0f / 16777216.0f);
}

/* Roll Dota 2 PRD with persistent per-ability streak counter `streak` (starts at 0) */
DOTA_HD int d2_prd_roll(float p, uint16_t *streak, uint32_t *rng_state) {
    if (p <= 0.0f) return 0;
    if (p >= 1.0f) { *streak = 0; return 1; }
    float c = d2_prd_c_from_p(p);
    uint16_t n = (uint16_t)(*streak + 1u);
    float thresh = c * (float)n;
    if (thresh >= 1.0f || d2_mod_rand01(rng_state) < thresh) {
        *streak = 0;
        return 1;
    }
    *streak = n;
    return 0;
}

/* Apply or refresh/stack a modifier into a hero's fixed 16-slot modifier bank */
DOTA_HD int d2_mod_apply(D2HeroModBank *bank, const D2Modifier *spec,
                         int target_has_bkb, float target_status_res) {
    if ((spec->flags & D2_MOD_FLAG_DEBUFF) && target_has_bkb &&
        !(spec->flags & D2_MOD_FLAG_PIERCES_BKB)) {
        return 0; /* Blocked by Debuff Immunity (BKB) */
    }
    float dur = spec->duration;
    if (dur > 0.0f && (spec->flags & D2_MOD_FLAG_DEBUFF)) {
        float sr = target_status_res;
        if (sr < -0.5f) sr = -0.5f;
        if (sr > 0.9f)  sr = 0.9f;
        dur *= (1.0f - sr);
    }

    int free_slot = -1;
    int shortest_slot = 0;
    float shortest_rem = 1e30f;

    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &bank->mods[i];
        if (m->active && m->mod_id == spec->mod_id && m->caster_slot == spec->caster_slot) {
            if (m->max_stacks > 1 && m->stacks < m->max_stacks) {
                m->stacks = (uint8_t)(m->stacks + 1u);
            }
            if ((spec->flags & D2_MOD_FLAG_STACK_REFRESH) || dur > m->remaining || dur < 0.0f) {
                m->remaining = dur;
                m->duration = dur;
            }
            m->dot_dmg = spec->dot_dmg;
            m->delta_armor = spec->delta_armor;
            m->delta_mr = spec->delta_mr;
            m->delta_ms_flat = spec->delta_ms_flat;
            m->delta_ms_pct = spec->delta_ms_pct;
            m->delta_as = spec->delta_as;
            m->delta_dmg = spec->delta_dmg;
            m->state_mask = spec->state_mask;
            return 1;
        }
        if (!m->active && free_slot < 0) free_slot = i;
        if (m->active && m->remaining >= 0.0f && m->remaining < shortest_rem) {
            shortest_rem = m->remaining;
            shortest_slot = i;
        }
    }

    int idx = (free_slot >= 0) ? free_slot : shortest_slot;
    bank->mods[idx] = *spec;
    bank->mods[idx].active = 1;
    bank->mods[idx].remaining = dur;
    bank->mods[idx].duration = dur;
    bank->mods[idx].tick_accum = 0.0f;
    if (bank->mods[idx].stacks == 0) bank->mods[idx].stacks = 1;
    if (bank->mods[idx].max_stacks == 0) bank->mods[idx].max_stacks = 1;
    return 1;
}

/* Basic or strong dispel (strong_dispel=1 also clears stuns if marked dispellable) */
DOTA_HD void d2_mod_dispel(D2HeroModBank *bank, int remove_debuffs, int strong_dispel) {
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &bank->mods[i];
        if (!m->active) continue;
        int is_debuff = (m->flags & D2_MOD_FLAG_DEBUFF) != 0;
        if (is_debuff != remove_debuffs) continue;
        if (!(m->flags & D2_MOD_FLAG_DISPELLABLE)) continue;
        if (!strong_dispel && (m->state_mask & D2_STATE_STUNNED)) continue;
        m->active = 0;
    }
}

/* Aggregate all active modifier stat deltas and unit states in a single branchless pass */
DOTA_HD D2ModAggStats d2_mod_aggregate(const D2HeroModBank *bank) {
    D2ModAggStats agg;
    agg.armor = 0.0f;
    agg.mr = 0.0f;
    agg.ms_flat = 0.0f;
    agg.ms_pct = 0.0f;
    agg.as = 0.0f;
    agg.dmg = 0.0f;
    agg.evasion = 0.0f;
    agg.status_res = 0.0f;
    agg.state_mask = 0u;
    float mr_prod = 1.0f;
    float ev_prod = 1.0f;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &bank->mods[i];
        if (!m->active) continue;
        float s = (float)(m->stacks > 0 ? m->stacks : 1);
        agg.armor   += m->delta_armor * s;
        agg.ms_flat += m->delta_ms_flat * s;
        agg.ms_pct  += m->delta_ms_pct * s;
        agg.as      += m->delta_as * s;
        agg.dmg     += m->delta_dmg * s;
        if (m->delta_mr != 0.0f) {
            mr_prod *= (1.0f - m->delta_mr * s);
        }
        if (m->delta_evasion > 0.0f) {
            ev_prod *= (1.0f - m->delta_evasion);
        }
        if (m->delta_status_res > agg.status_res) {
            agg.status_res = m->delta_status_res;
        }
        agg.state_mask |= m->state_mask;
    }
    agg.mr = 1.0f - mr_prod;
    agg.evasion = 1.0f - ev_prod;
    return agg;
}

/* Advance modifier timers by dt; invokes optional periodic DoT/HoT accumulator */
DOTA_HD void d2_mod_tick_bank(D2HeroModBank *bank, float dt,
                              float *out_phys_dot, float *out_mag_dot,
                              float *out_pure_dot, float *out_heal) {
    *out_phys_dot = 0.0f;
    *out_mag_dot  = 0.0f;
    *out_pure_dot = 0.0f;
    *out_heal     = 0.0f;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &bank->mods[i];
        if (!m->active) continue;
        if (m->tick_interval > 0.0f && m->dot_dmg != 0.0f) {
            m->tick_accum += dt;
            while (m->tick_accum + 1e-6f >= m->tick_interval) {
                m->tick_accum -= m->tick_interval;
                float val = m->dot_dmg * (float)(m->stacks > 0 ? m->stacks : 1);
                if (val < 0.0f) {
                    *out_heal += -val;
                } else if (m->dot_dmg_type == D2_DMG_PHYSICAL) {
                    *out_phys_dot += val;
                } else if (m->dot_dmg_type == D2_DMG_PURE) {
                    *out_pure_dot += val;
                } else {
                    *out_mag_dot += val;
                }
            }
        }
        if (m->remaining >= 0.0f) {
            m->remaining -= dt;
            if (m->remaining <= 1e-5f) {
                m->active = 0;
            }
        }
    }
}

/* Spawn a linear wave projectile (e.g., Dragon Slave, Powershot, Earth Spike, Requiem line) */
DOTA_HD int d2_wave_spawn(D2LinearWave waves[D2_MAX_LINEAR_WAVES], const D2LinearWave *spec) {
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i) {
        if (!waves[i].active) {
            waves[i] = *spec;
            waves[i].active = 1;
            waves[i].traveled = 0.0f;
            waves[i].hit_hero_mask = 0u;
            return i;
        }
    }
    return -1;
}

/* Spawn a delayed or periodic AoE thinker (e.g., Light Strike Array, Acid Spray, Shrapnel) */
DOTA_HD int d2_thinker_spawn(D2Thinker thinkers[D2_MAX_THINKERS], const D2Thinker *spec) {
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        if (!thinkers[i].active) {
            thinkers[i] = *spec;
            thinkers[i].active = 1;
            thinkers[i].tick_accum = 0.0f;
            return i;
        }
    }
    return -1;
}

#endif /* DOTA2_MODIFIERS_CUH */
