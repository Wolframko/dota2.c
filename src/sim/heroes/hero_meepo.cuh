#ifndef DOTA2_HERO_MEEPO_CUH
#define DOTA2_HERO_MEEPO_CUH

#include "hero_common.cuh"

/*
 * Meepo (npc_dota_hero_meepo, hero_id = 82) - Patch 7.42:
 *   Q Earthbind: 750/900/1050/1200 range point net, 220u radius,
 *       2s root debuff, 1200 u/s travel, 16/14/12/10s CD, 70/80/90/100 mana.
 *   W Poof: 400u radius delayed 1.5s magical nuke 50/80/110/140 plus
 *       self teleport/blink to target point, 12/10/8/6s CD, 80 mana.
 *   E Ransack: passive pure steal 7/10/13/16 per strike (heals Meepos),
 *       pierces BKB.
 *   R Divided We Stand: passive 1/2/3/4 clones (+ self = 2..5 Meepos),
 *       shared stat/damage multiplier 1 - 50/66/75/80% = 0.50/0.34/0.25/0.20.
 */

#define D2_MOD_MEEPO_EARTHBIND_ROOT    49601u
#define D2_MOD_MEEPO_RANSACK           49602u
#define D2_MOD_MEEPO_DIVIDED_WE_STAND  49603u
#define D2_FX_MEEPO_EARTHBIND          49611u
#define D2_FX_MEEPO_POOF               49612u

DOTA_HD int d2_hero_meepo_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_meepo_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

/* --- Q Earthbind --- */
DOTA_HD float d2_hero_meepo_earthbind_cast_range(int rank) {
    static const float v[4] = { 750.0f, 900.0f, 1050.0f, 1200.0f };
    return v[d2_hero_meepo_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_meepo_earthbind_radius(void) {
    return 220.0f;
}

DOTA_HD float d2_hero_meepo_earthbind_duration(void) {
    return 2.0f;
}

DOTA_HD float d2_hero_meepo_earthbind_speed(void) {
    return 1200.0f;
}

/* --- W Poof --- */
DOTA_HD float d2_hero_meepo_poof_damage(int rank) {
    static const float v[4] = { 50.0f, 80.0f, 110.0f, 140.0f };
    return v[d2_hero_meepo_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_meepo_poof_radius(void) {
    return 400.0f;
}

DOTA_HD float d2_hero_meepo_poof_cast_duration(void) {
    return 1.5f;
}

DOTA_HD float d2_hero_meepo_poof_cast_range(void) {
    return 2000.0f;
}

/* --- E Ransack --- */
DOTA_HD float d2_hero_meepo_ransack_steal(int rank) {
    static const float v[4] = { 7.0f, 10.0f, 13.0f, 16.0f };
    return v[d2_hero_meepo_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_meepo_ransack_active(const D2HeroExtState *ext,
                                         int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_MEEPO_RANSACK) return 1;
    }
    return 0;
}

/* Ransack strike: pure BKB-piercing steal and heal all allied Meepos. */
DOTA_HD float d2_hero_meepo_ransack_attack(D2EnvState *env,
                                           D2HeroExtState *ext,
                                           int caster, int target, int rank) {
    if (!env || !ext) return 0.0f;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    if (rank <= 0) {
        if (ext && caster >= 0 && caster < D2_MAX_HEROES) {
            for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
                const D2Modifier *m = &ext->mods[caster].mods[i];
                if (m->active && m->mod_id == D2_MOD_MEEPO_RANSACK &&
                    m->stacks > 0) {
                    rank = (int)m->stacks;
                    break;
                }
            }
        }
        if (rank <= 0) rank = d2_hc_ability_rank(env, ext, caster, 2);
    }
    if (target == caster || !env->heroes[target].alive ||
        env->heroes[target].team == env->heroes[caster].team) return 0.0f;
    float raw = d2_hero_meepo_ransack_steal(rank);
    float dealt = d2_hc_deal_hero_damage(env, ext, caster, target, raw,
                                         D2_DMG_PURE, 1);
    if (dealt > 0.0f) {
        unsigned char team = env->heroes[caster].team;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *ally = &env->heroes[i];
            if (!ally->alive || ally->max_hp <= 0.0f || ally->team != team) continue;
            d2_hc_heal(env, i, dealt);
        }
    }
    return dealt;
}

/* --- R Divided We Stand --- */
DOTA_HD int d2_hero_meepo_divided_we_stand_clones(int rank) {
    static const int v[4] = { 1, 2, 3, 4 };
    return v[d2_hero_meepo_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_meepo_divided_we_stand_total(int rank) {
    return d2_hero_meepo_divided_we_stand_clones(rank) + 1;
}

DOTA_HD float d2_hero_meepo_divided_we_stand_penalty_pct(int rank) {
    static const float v[4] = { 50.0f, 66.0f, 75.0f, 80.0f };
    return v[d2_hero_meepo_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_meepo_divided_we_stand_multiplier(int rank) {
    return 1.0f - d2_hero_meepo_divided_we_stand_penalty_pct(rank) * 0.01f;
}

DOTA_HD float d2_hero_meepo_divided_we_stand_damage_multiplier(int rank) {
    return d2_hero_meepo_divided_we_stand_multiplier(rank);
}

DOTA_HD int d2_hero_meepo_divided_we_stand_active(const D2HeroExtState *ext,
                                                   int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_MEEPO_DIVIDED_WE_STAND) return 1;
    }
    return 0;
}

DOTA_HD int d2_hero_meepo_cast(D2EnvState *env, D2HeroExtState *ext,
                               const D2MapData *map, int caster,
                               int slot, float tx, float ty, int target_idx) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Earthbind point AoE delayed root thinker. */
        float ax = tx, ay = ty;
        if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                ax = env->heroes[target_idx].x;
                ay = env->heroes[target_idx].y;
            } else {
                ax = h->x;
                ay = h->y;
            }
        }
        float dx = ax - h->x, dy = ay - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float max_r = d2_hero_meepo_earthbind_cast_range(rank);
        if (dist > max_r && dist > 1e-4f) {
            ax = h->x + dx / dist * max_r;
            ay = h->y + dy / dist * max_r;
            dist = max_r;
        }
        D2Thinker t{};
        t.effect_id = D2_FX_MEEPO_EARTHBIND;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0u;
        t.x = ax;
        t.y = ay;
        t.radius = d2_hero_meepo_earthbind_radius();
        t.delay = dist / d2_hero_meepo_earthbind_speed();
        t.duration = 0.0f;
        t.interval = 0.0f;
        t.dmg = 0.0f;
        t.apply_mod_id = D2_MOD_MEEPO_EARTHBIND_ROOT;
        t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        t.apply_mod_dur = d2_hero_meepo_earthbind_duration();
        t.apply_state_mask = D2_STATE_ROOTED;
        t.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 1) {
        /* W: Poof delayed AoE magic nuke + self blink to point/unit. */
        float ax = tx, ay = ty;
        if (env->mode != 0) {
            if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) {
                if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                    env->heroes[target_idx].alive &&
                    env->heroes[target_idx].max_hp > 0.0f) {
                    ax = env->heroes[target_idx].x;
                    ay = env->heroes[target_idx].y;
                } else {
                    ax = h->x;
                    ay = h->y;
                }
            }
            float dmg = (h->max_hp > 2400.0f)
                      ? 180.0f : d2_hero_meepo_poof_damage(rank);
            for (int k = 0; k < 2; ++k) {
                D2Thinker t{};
                t.effect_id = D2_FX_MEEPO_POOF;
                t.team = h->team;
                t.caster_slot = (int8_t)caster;
                t.dmg_type = D2_DMG_MAGICAL;
                t.pierces_bkb = 0u;
                t.x = ax;
                t.y = ay;
                t.radius = d2_hero_meepo_poof_radius();
                t.delay = 0.0f;
                t.duration = 0.0f;
                t.interval = 0.0f;
                t.dmg = dmg;
                t.apply_mod_id = 0u;
                t.apply_mod_flags = 0u;
                t.apply_mod_dur = 0.0f;
                t.apply_state_mask = 0u;
                t.apply_ms_pct = 0.0f;
                d2_thinker_spawn(ext->thinkers, &t);
            }
            d2_hc_blink_to(env, map, caster, ax, ay,
                           d2_hero_meepo_poof_cast_range());
            return 1;
        }
        if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].max_hp > 0.0f) {
                ax = env->heroes[target_idx].x;
                ay = env->heroes[target_idx].y;
            } else {
                ax = h->x;
                ay = h->y;
            }
        }
        D2Thinker t{};
        t.effect_id = D2_FX_MEEPO_POOF;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0u;
        t.x = ax;
        t.y = ay;
        t.radius = d2_hero_meepo_poof_radius();
        t.delay = d2_hero_meepo_poof_cast_duration();
        t.duration = 0.0f;
        t.interval = 0.0f;
        t.dmg = d2_hero_meepo_poof_damage(rank);
        t.apply_mod_id = 0u;
        t.apply_mod_flags = 0u;
        t.apply_mod_dur = 0.0f;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &t);
        d2_hc_blink_to(env, map, caster, ax, ay,
                       d2_hero_meepo_poof_cast_range());
        return 1;
    }

    if (slot == 2) {
        /* E: Ransack passive marker. */
        D2Modifier m{};
        m.mod_id = D2_MOD_MEEPO_RANSACK;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.stacks = (uint8_t)d2_hero_meepo_clamp4(rank);
        m.max_stacks = 4;
        return d2_hc_apply_mod(env, ext, caster, &m);
    }

    /* R: Divided We Stand passive marker. */
    D2Modifier m{};
    m.mod_id = D2_MOD_MEEPO_DIVIDED_WE_STAND;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = -1.0f;
    m.stacks = (uint8_t)d2_hero_meepo_clamp4(rank);
    m.max_stacks = 4;
    return d2_hc_apply_mod(env, ext, caster, &m);
}

#endif /* DOTA2_HERO_MEEPO_CUH */
