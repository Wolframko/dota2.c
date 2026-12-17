#ifndef DOTA2_HERO_ABYSSAL_UNDERLORD_CUH
#define DOTA2_HERO_ABYSSAL_UNDERLORD_CUH

#include "hero_common.cuh"

/*
 * Underlord (npc_dota_hero_abyssal_underlord, hero_id = 108) - clean-room
 * Patch 7.42 kit:
 *   Q Firestorm: 675 range, 425u radius, 6 waves over 7s (1s interval),
 *       30/55/80/105 magic per wave + 1.5/2/2.5/3% target max HP magic burn
 *       per second for 2s, 16/15/14/13s CD, 110/125/140/155 mana,
 *       0.5s cast point.
 *   W Pit of Malice: 675 range, 400u radius, 12s zone ticking every 3.6s
 *       for 20/30/40/50 BKB-piercing magic and a 1.5/1.6/1.7/1.8s root,
 *       30/25/20/15s CD, 110/120/130/140 mana, 0.25s cast point.
 *   E Atrophy Aura: 900u aura, -8/-16/-24/-32% enemy base damage; enemy
 *       heroes dying nearby grant +30/35/40/45 damage (30/40/50/60s), creeps
 *       grant +2/4/6/8, passive.
 *   R Fiend's Gate / Dark Portal: global teleport, 20s portal (3.5/3.25/3s
 *       channel), grants allies within 1200u +MS and a max-HP% barrier for 6s
 *       (8.75% + 0.25%/level HP barrier, +10% + 0.5%/level MS),
 *       115/105/95s CD, 175 mana, 0s cast point.
 */

#define D2_MOD_UL_FIRESTORM_BURN      60801u
#define D2_MOD_UL_PIT_ROOT            60802u
#define D2_MOD_UL_ATROPHY_DEBUFF      60803u
#define D2_MOD_UL_ATROPHY_HERO_BUFF   60804u
#define D2_MOD_UL_ATROPHY_CREEP_BUFF  60805u
#define D2_MOD_UL_ATROPHY_PASSIVE     60806u
#define D2_MOD_UL_FIENDS_GATE_BUFF    60807u
#define D2_MOD_UL_PIT_SLOW           60808u
#define D2_FX_UL_FIRESTORM            60810u
#define D2_FX_UL_PIT_OF_MALICE        60811u

DOTA_HD int d2_hero_abyssal_underlord_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_abyssal_underlord_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_abyssal_underlord_firestorm_wave_damage(int rank) {
    static const float v[4] = { 30.0f, 55.0f, 80.0f, 105.0f };
    return v[d2_hero_abyssal_underlord_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_abyssal_underlord_firestorm_burn_pct(int rank) {
    static const float v[4] = { 1.5f, 2.0f, 2.5f, 3.0f };
    return v[d2_hero_abyssal_underlord_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_abyssal_underlord_firestorm_burn_tick(
    int rank, float target_max_hp) {
    if (target_max_hp <= 0.0f) return 0.0f;
    return target_max_hp
         * d2_hero_abyssal_underlord_firestorm_burn_pct(rank) * 0.01f;
}

DOTA_HD int d2_hero_abyssal_underlord_firestorm_wave_count(void) {
    return 6;
}

DOTA_HD float d2_hero_abyssal_underlord_firestorm_duration(void) {
    return 7.0f;
}

DOTA_HD float d2_hero_abyssal_underlord_firestorm_interval(void) {
    return 1.0f;
}

DOTA_HD float d2_hero_abyssal_underlord_firestorm_radius(void) {
    return 425.0f;
}

DOTA_HD float d2_hero_abyssal_underlord_firestorm_burn_duration(void) {
    return 2.0f;
}

DOTA_HD float d2_hero_abyssal_underlord_firestorm_cast_range(void) {
    return 675.0f;
}

DOTA_HD float d2_hero_abyssal_underlord_pit_damage(int rank) {
    static const float v[4] = { 20.0f, 30.0f, 40.0f, 50.0f };
    return v[d2_hero_abyssal_underlord_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_abyssal_underlord_pit_ensnare_duration(int rank) {
    static const float v[4] = { 1.5f, 1.6f, 1.7f, 1.8f };
    return v[d2_hero_abyssal_underlord_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_abyssal_underlord_pit_radius(void) {
    return 400.0f;
}

DOTA_HD float d2_hero_abyssal_underlord_pit_duration(void) {
    return 12.0f;
}

DOTA_HD float d2_hero_abyssal_underlord_pit_interval(void) {
    return 3.6f;
}

DOTA_HD float d2_hero_abyssal_underlord_pit_cast_range(void) {
    return 675.0f;
}

DOTA_HD float d2_hero_abyssal_underlord_atrophy_radius(void) {
    return 900.0f;
}

DOTA_HD float d2_hero_abyssal_underlord_atrophy_reduction_pct(int rank) {
    static const float v[4] = { 8.0f, 16.0f, 24.0f, 32.0f };
    return v[d2_hero_abyssal_underlord_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_abyssal_underlord_atrophy_bonus_from_hero(int rank) {
    static const float v[4] = { 30.0f, 35.0f, 40.0f, 45.0f };
    return v[d2_hero_abyssal_underlord_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_abyssal_underlord_atrophy_bonus_from_creep(int rank) {
    static const float v[4] = { 2.0f, 4.0f, 6.0f, 8.0f };
    return v[d2_hero_abyssal_underlord_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_abyssal_underlord_atrophy_bonus_duration(int rank) {
    static const float v[4] = { 30.0f, 40.0f, 50.0f, 60.0f };
    return v[d2_hero_abyssal_underlord_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_abyssal_underlord_dark_portal_duration(void) {
    return 20.0f;
}

DOTA_HD float d2_hero_abyssal_underlord_dark_portal_warp_channel(int rank) {
    static const float v[3] = { 3.5f, 3.25f, 3.0f };
    return v[d2_hero_abyssal_underlord_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_abyssal_underlord_dark_portal_min_distance(void) {
    return 1500.0f;
}

DOTA_HD float d2_hero_abyssal_underlord_dark_portal_fountain_distance(void) {
    return 1425.0f;
}

/* Raid Boss innate scaling: L1 8.75% barrier / +10% MS, +0.25 / +0.5 per level. */
DOTA_HD float d2_hero_abyssal_underlord_fiends_gate_barrier_pct(
    float hero_level) {
    if (hero_level < 1.0f) hero_level = 1.0f;
    if (hero_level > 30.0f) hero_level = 30.0f;
    return 8.75f + 0.25f * (hero_level - 1.0f);
}

DOTA_HD float d2_hero_abyssal_underlord_fiends_gate_bonus_ms(
    float hero_level) {
    if (hero_level < 1.0f) hero_level = 1.0f;
    if (hero_level > 30.0f) hero_level = 30.0f;
    return 10.0f + 0.5f * (hero_level - 1.0f);
}

DOTA_HD float d2_hero_abyssal_underlord_fiends_gate_barrier(
    float hero_level, float max_hp) {
    if (max_hp <= 0.0f) return 0.0f;
    return max_hp
         * d2_hero_abyssal_underlord_fiends_gate_barrier_pct(hero_level)
         * 0.01f;
}

DOTA_HD float d2_hero_abyssal_underlord_fiends_gate_buff_duration(void) {
    return 6.0f;
}

DOTA_HD float d2_hero_abyssal_underlord_fiends_gate_ally_radius(void) {
    return 1200.0f;
}

/* Atrophy Aura: reduce base damage of enemies within 900u. */
DOTA_HD int d2_hero_abyssal_underlord_atrophy_apply(D2EnvState *env,
                                                    D2HeroExtState *ext,
                                                    int caster) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    int r4 = d2_hero_abyssal_underlord_clamp4(rank);
    float pct = d2_hero_abyssal_underlord_atrophy_reduction_pct(r4) * 0.01f;
    float rad = d2_hero_abyssal_underlord_atrophy_radius();
    float r2 = rad * rad;
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        if (dx * dx + dy * dy > r2) continue;
        D2Modifier m{};
        m.mod_id = D2_MOD_UL_ATROPHY_DEBUFF;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = 0.5f;
        m.delta_dmg = -(e->base_dmg * pct);
        d2_hc_apply_mod(env, ext, i, &m);
        ++hits;
    }
    return hits;
}

/* Atrophy Aura kill reward: hero +45 / creep +8 at rank 4. */
DOTA_HD float d2_hero_abyssal_underlord_atrophy_gain(D2EnvState *env,
                                                     D2HeroExtState *ext,
                                                     int caster,
                                                     int from_hero) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    if (!env->heroes[caster].alive) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    int r4 = d2_hero_abyssal_underlord_clamp4(rank);
    float bonus = from_hero
                ? d2_hero_abyssal_underlord_atrophy_bonus_from_hero(r4)
                : d2_hero_abyssal_underlord_atrophy_bonus_from_creep(r4);
    D2Modifier m{};
    m.mod_id = from_hero ? D2_MOD_UL_ATROPHY_HERO_BUFF
                         : D2_MOD_UL_ATROPHY_CREEP_BUFF;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_abyssal_underlord_atrophy_bonus_duration(r4);
    m.stacks = 1;
    m.max_stacks = 255;
    m.delta_dmg = bonus;
    int ok = d2_hc_apply_mod(env, ext, caster, &m);
    return ok ? bonus : 0.0f;
}

DOTA_HD int d2_hero_abyssal_underlord_cast(D2EnvState *env,
                                           D2HeroExtState *ext,
                                           const D2MapData *map, int caster,
                                           int slot, float tx, float ty,
                                           int target_idx) {
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Firestorm - periodic 6-wave magic D2Thinker + max-HP% burn. */
        if (!ext) return 0;
        int r4 = d2_hero_abyssal_underlord_clamp4(rank);
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].max_hp > 0.0f &&
                env->heroes[target_idx].team != h->team) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x;
                py = h->y;
            }
        }
        float dx = px - h->x, dy = py - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float maxr = d2_hero_abyssal_underlord_firestorm_cast_range();
        if (dist > maxr && dist > 1e-4f) {
            px = h->x + dx / dist * maxr;
            py = h->y + dy / dist * maxr;
        }
        float rad = d2_hero_abyssal_underlord_firestorm_radius();
        D2Thinker t{};
        t.effect_id = D2_FX_UL_FIRESTORM;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = px;
        t.y = py;
        t.radius = rad;
        t.delay = 0.0f;
        t.duration = d2_hero_abyssal_underlord_firestorm_duration();
        t.interval = d2_hero_abyssal_underlord_firestorm_interval();
        t.dmg = d2_hero_abyssal_underlord_firestorm_wave_damage(r4);
        t.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &t);

        float r2 = rad * rad;
        float burn_dur =
            d2_hero_abyssal_underlord_firestorm_burn_duration();
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - px, ey = e->y - py;
            if (ex * ex + ey * ey > r2) continue;
            D2Modifier burn{};
            burn.mod_id = D2_MOD_UL_FIRESTORM_BURN;
            burn.caster_slot = (int8_t)caster;
            burn.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                         D2_MOD_FLAG_STACK_REFRESH;
            burn.duration = burn_dur;
            burn.tick_interval = d2_hero_abyssal_underlord_firestorm_interval();
            burn.dot_dmg =
                d2_hero_abyssal_underlord_firestorm_burn_tick(r4, e->max_hp);
            burn.dot_dmg_type = D2_DMG_MAGICAL;
            d2_hc_apply_mod(env, ext, i, &burn);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Pit of Malice - periodic BKB-piercing AoE root D2Thinker. */
        if (!ext) return 0;
        int r4 = d2_hero_abyssal_underlord_clamp4(rank);
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].max_hp > 0.0f &&
                env->heroes[target_idx].team != h->team) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x;
                py = h->y;
            }
        }
        float dx = px - h->x, dy = py - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float maxr = d2_hero_abyssal_underlord_pit_cast_range();
        if (dist > maxr && dist > 1e-4f) {
            px = h->x + dx / dist * maxr;
            py = h->y + dy / dist * maxr;
        }
        D2Thinker t{};
        t.effect_id = D2_FX_UL_PIT_OF_MALICE;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 1;
        t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                      D2_MOD_FLAG_DISPELLABLE |
                                      D2_MOD_FLAG_PIERCES_BKB);
        t.x = px;
        t.y = py;
        t.radius = d2_hero_abyssal_underlord_pit_radius();
        t.delay = 0.0f;
        t.duration = d2_hero_abyssal_underlord_pit_duration();
        /* 30 Hz server cadence places consecutive ensnares 109 ticks apart. */
        t.interval = d2_hero_abyssal_underlord_pit_interval() + D2_DT * 0.5f;
        t.dmg = d2_hero_abyssal_underlord_pit_damage(r4);
        t.apply_mod_id = D2_MOD_UL_PIT_ROOT;
        t.apply_mod_dur =
            d2_hero_abyssal_underlord_pit_ensnare_duration(r4);
        t.apply_state_mask = D2_STATE_ROOTED;
        t.apply_ms_pct = 0.0f;
        int ok = d2_thinker_spawn(ext->thinkers, &t) >= 0 ? 1 : 0;
        /* Pit of Malice also applies a brief 0.5s 50% slow on the placer. */
        float r2 = t.radius * t.radius;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - px, ey = e->y - py;
            if (ex * ex + ey * ey > r2) continue;
            D2Modifier slow{};
            slow.mod_id = D2_MOD_UL_PIT_SLOW;
            slow.caster_slot = (int8_t)caster;
            slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            slow.duration = 0.5f;
            slow.delta_ms_pct = -0.5f;
            d2_hc_apply_mod(env, ext, i, &slow);
        }
        return ok;
    }

    if (slot == 2) {
        /* E: Atrophy Aura passive marker + enemy base damage reduction. */
        if (!ext) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_UL_ATROPHY_PASSIVE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.stacks = 1;
        m.max_stacks = 1;
        d2_hc_apply_mod(env, ext, caster, &m);
        d2_hero_abyssal_underlord_atrophy_apply(env, ext, caster);
        return 1;
    }

    /* slot == 3: Fiend's Gate / Dark Portal - global teleport + ally buff. */
    if (!ext) return 0;
    float px = tx, py = ty;
    if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f) {
            px = env->heroes[target_idx].x;
            py = env->heroes[target_idx].y;
        } else {
            px = h->x;
            py = h->y;
        }
    }
    d2_hc_blink_to(env, map, caster, px, py, 1.0e9f);
    float lvl = (float)(h->level > 0 ? h->level : 1);
    float barrier_pct =
        d2_hero_abyssal_underlord_fiends_gate_barrier_pct(lvl) * 0.01f;
    float bonus_ms =
        d2_hero_abyssal_underlord_fiends_gate_bonus_ms(lvl) * 0.01f;
    float dur = d2_hero_abyssal_underlord_fiends_gate_buff_duration();
    float rad = d2_hero_abyssal_underlord_fiends_gate_ally_radius();
    float r2 = rad * rad;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *a = &env->heroes[i];
        if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
        float dx = a->x - h->x, dy = a->y - h->y;
        if (i != caster && dx * dx + dy * dy > r2) continue;
        D2Modifier m{};
        m.mod_id = D2_MOD_UL_FIENDS_GATE_BUFF;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = dur;
        m.tick_interval = 0.0f;
        m.dot_dmg = -(a->max_hp * barrier_pct); /* inert damage barrier */
        m.dot_dmg_type = D2_DMG_MAGICAL;
        m.delta_ms_pct = bonus_ms;
        d2_hc_apply_mod(env, ext, i, &m);
    }
    return 1;
}

#endif /* DOTA2_HERO_ABYSSAL_UNDERLORD_CUH */
