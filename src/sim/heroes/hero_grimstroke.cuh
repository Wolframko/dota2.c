#ifndef DOTA2_HERO_GRIMSTROKE_CUH
#define DOTA2_HERO_GRIMSTROKE_CUH

#include "hero_common.cuh"

/*
 * Grimstroke (npc_dota_hero_grimstroke, hero_id = 121) - clean-room Patch 7.42:
 *   Q Stroke of Fate: 1400 range, 120->160u linear magical wave at 2000u/s,
 *       100/160/220/280 + 20/40/60/80 per hero (10/20/30/40 per creep),
 *       50/60/70/80% slow for 1.75s, 11/9/7/5s CD, 100/110/120/130 mana,
 *       0.6s cast point.
 *   W Phantom's Embrace: 900 range, 5s latch, 10/20/30/40 magic DPS
 *       (0.5s ticks) + silence, then 120/200/280/360 rend burst,
 *       30/26/22/18s CD, 80/100/120/140 mana.
 *   E Ink Swell: 650/700/750/800 ally range, 375u radius, 3s +20% MS buff,
 *       6/9/12/15 magic per 0.2s tick, delayed 120/200/280/360 magic +
 *       1.6/2.0/2.4/2.8s stun, 27/24/21/18s CD, 120/130/140/150 mana.
 *   R Soulbind: 700/800/900 range, 600u latch radius, BKB-piercing leash
 *       for 6/7/8s linking up to 2 enemy heroes, 70/65/60s CD,
 *       150/200/250 mana.
 */

#define D2_MOD_GRIMSTROKE_STROKE_OF_FATE_SLOW 12101u
#define D2_MOD_GRIMSTROKE_STROKE_OF_FATE      D2_MOD_GRIMSTROKE_STROKE_OF_FATE_SLOW
#define D2_MOD_GRIMSTROKE_DARK_ARTISTRY_SLOW  D2_MOD_GRIMSTROKE_STROKE_OF_FATE_SLOW
#define D2_MOD_GRIMSTROKE_PHANTOM_EMBRACE     12102u
#define D2_MOD_GRIMSTROKE_INK_CREATURE        D2_MOD_GRIMSTROKE_PHANTOM_EMBRACE
#define D2_MOD_GRIMSTROKE_PHANTOM_S_EMBRACE   D2_MOD_GRIMSTROKE_PHANTOM_EMBRACE
#define D2_MOD_GRIMSTROKE_INK_SWELL           12103u
#define D2_MOD_GRIMSTROKE_SPIRIT_WALK         D2_MOD_GRIMSTROKE_INK_SWELL
#define D2_MOD_GRIMSTROKE_INK_SWELL_BUFF      D2_MOD_GRIMSTROKE_INK_SWELL
#define D2_MOD_GRIMSTROKE_INK_SWELL_STUN      12104u
#define D2_MOD_GRIMSTROKE_SPIRIT_WALK_STUN    D2_MOD_GRIMSTROKE_INK_SWELL_STUN
#define D2_MOD_GRIMSTROKE_SOULBIND            12105u
#define D2_MOD_GRIMSTROKE_SOUL_CHAIN          D2_MOD_GRIMSTROKE_SOULBIND
#define D2_FX_GRIMSTROKE_STROKE_OF_FATE       12111u
#define D2_FX_GRIMSTROKE_PHANTOM_EMBRACE_REND 12112u
#define D2_FX_GRIMSTROKE_PHANTOM_EMBRACE      D2_FX_GRIMSTROKE_PHANTOM_EMBRACE_REND
#define D2_FX_GRIMSTROKE_INK_SWELL_DOT        12113u
#define D2_FX_GRIMSTROKE_INK_SWELL_BURST      12114u
#define D2_FX_GRIMSTROKE_INK_SWELL            D2_FX_GRIMSTROKE_INK_SWELL_BURST

DOTA_HD int d2_hero_grimstroke_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_grimstroke_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD int d2_hero_grimstroke_pick_enemy(D2EnvState *env, int caster,
                                          int target_idx, float tx, float ty,
                                          float max_range) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return -1;
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        const D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            float dx = cand->x - h->x, dy = cand->y - h->y;
            float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
            if (dx * dx + dy * dy <= r2) return target_idx;
        }
    }
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    float ax = use_point ? tx : h->x;
    float ay = use_point ? ty : h->y;
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cx = e->x - h->x, cy = e->y - h->y;
        if (cx * cx + cy * cy > r2) continue;
        float dx = e->x - ax, dy = e->y - ay;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

/* ---------------- Q Stroke of Fate / Dark Artistry ---------------- */
DOTA_HD float d2_hero_grimstroke_stroke_of_fate_damage(int rank) {
    static const float v[4] = { 100.0f, 160.0f, 220.0f, 280.0f };
    return v[d2_hero_grimstroke_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_grimstroke_stroke_of_fate_bonus_per_hero(int rank) {
    static const float v[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
    return v[d2_hero_grimstroke_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_grimstroke_stroke_of_fate_bonus_per_creep(int rank) {
    static const float v[4] = { 10.0f, 20.0f, 30.0f, 40.0f };
    return v[d2_hero_grimstroke_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_grimstroke_stroke_of_fate_damage_with_targets(int rank,
                                                                    int heroes,
                                                                    int creeps) {
    if (heroes < 0) heroes = 0;
    if (creeps < 0) creeps = 0;
    int extra_heroes = heroes > 0 ? heroes - 1 : 0;
    return d2_hero_grimstroke_stroke_of_fate_damage(rank) +
           d2_hero_grimstroke_stroke_of_fate_bonus_per_hero(rank) *
               (float)extra_heroes +
           d2_hero_grimstroke_stroke_of_fate_bonus_per_creep(rank) * (float)creeps;
}

DOTA_HD float d2_hero_grimstroke_stroke_of_fate_slow_pct(int rank) {
    static const float v[4] = { 0.50f, 0.60f, 0.70f, 0.80f };
    return v[d2_hero_grimstroke_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_grimstroke_stroke_of_fate_slow_duration(int rank) {
    (void)rank;
    return 1.75f;
}

DOTA_HD float d2_hero_grimstroke_stroke_of_fate_cast_range(int rank) {
    (void)rank;
    return 1400.0f;
}

DOTA_HD float d2_hero_grimstroke_stroke_of_fate_projectile_speed(int rank) {
    (void)rank;
    return 2000.0f;
}

DOTA_HD float d2_hero_grimstroke_stroke_of_fate_start_radius(int rank) {
    (void)rank;
    return 120.0f;
}

DOTA_HD float d2_hero_grimstroke_stroke_of_fate_end_radius(int rank) {
    (void)rank;
    return 160.0f;
}

/* Aliases using the live internal ability name. */
DOTA_HD float d2_hero_grimstroke_dark_artistry_damage(int rank) {
    return d2_hero_grimstroke_stroke_of_fate_damage(rank);
}

DOTA_HD float d2_hero_grimstroke_dark_artistry_bonus_per_hero(int rank) {
    return d2_hero_grimstroke_stroke_of_fate_bonus_per_hero(rank);
}

DOTA_HD float d2_hero_grimstroke_dark_artistry_bonus_per_creep(int rank) {
    return d2_hero_grimstroke_stroke_of_fate_bonus_per_creep(rank);
}

DOTA_HD float d2_hero_grimstroke_dark_artistry_slow_pct(int rank) {
    return d2_hero_grimstroke_stroke_of_fate_slow_pct(rank);
}

DOTA_HD float d2_hero_grimstroke_stroke_of_fate_bonus_damage_per_hero(int rank) {
    return d2_hero_grimstroke_stroke_of_fate_bonus_per_hero(rank);
}

DOTA_HD float d2_hero_grimstroke_stroke_of_fate_bonus_damage_per_creep(int rank) {
    return d2_hero_grimstroke_stroke_of_fate_bonus_per_creep(rank);
}

DOTA_HD float d2_hero_grimstroke_stroke_of_fate_slow(int rank) {
    return d2_hero_grimstroke_stroke_of_fate_slow_pct(rank);
}

/* ---------------- W Phantom's Embrace / Ink Creature ---------------- */
DOTA_HD float d2_hero_grimstroke_phantom_embrace_dps(int rank) {
    static const float v[4] = { 10.0f, 20.0f, 30.0f, 40.0f };
    return v[d2_hero_grimstroke_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_grimstroke_phantom_embrace_damage_per_second(int rank) {
    return d2_hero_grimstroke_phantom_embrace_dps(rank);
}

DOTA_HD float d2_hero_grimstroke_phantom_embrace_tick_interval(int rank) {
    (void)rank;
    return 0.5f;
}

DOTA_HD float d2_hero_grimstroke_phantom_embrace_tick_damage(int rank) {
    return d2_hero_grimstroke_phantom_embrace_dps(rank) *
           d2_hero_grimstroke_phantom_embrace_tick_interval(rank);
}

DOTA_HD float d2_hero_grimstroke_phantom_embrace_pop_damage(int rank) {
    static const float v[4] = { 120.0f, 200.0f, 280.0f, 360.0f };
    return v[d2_hero_grimstroke_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_grimstroke_phantom_embrace_latch_duration(int rank) {
    (void)rank;
    return 5.0f;
}

DOTA_HD float d2_hero_grimstroke_phantom_embrace_cast_range(int rank) {
    (void)rank;
    return 900.0f;
}

DOTA_HD float d2_hero_grimstroke_phantom_embrace_speed(int rank) {
    (void)rank;
    return 1150.0f;
}

DOTA_HD int d2_hero_grimstroke_phantom_embrace_destroy_attacks(int rank) {
    static const int v[4] = { 2, 2, 3, 3 };
    return v[d2_hero_grimstroke_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_grimstroke_phantom_embrace_search_radius(int rank) {
    (void)rank;
    return 1000.0f;
}

DOTA_HD float d2_hero_grimstroke_ink_creature_dps(int rank) {
    return d2_hero_grimstroke_phantom_embrace_dps(rank);
}

DOTA_HD float d2_hero_grimstroke_ink_creature_pop_damage(int rank) {
    return d2_hero_grimstroke_phantom_embrace_pop_damage(rank);
}

DOTA_HD float d2_hero_grimstroke_phantom_embrace_duration(int rank) {
    return d2_hero_grimstroke_phantom_embrace_latch_duration(rank);
}

DOTA_HD float d2_hero_grimstroke_phantom_embrace_burst_damage(int rank) {
    return d2_hero_grimstroke_phantom_embrace_pop_damage(rank);
}

DOTA_HD float d2_hero_grimstroke_ink_creature_damage_per_second(int rank) {
    return d2_hero_grimstroke_phantom_embrace_dps(rank);
}

DOTA_HD float d2_hero_grimstroke_ink_creature_latch_duration(int rank) {
    return d2_hero_grimstroke_phantom_embrace_latch_duration(rank);
}

DOTA_HD float d2_hero_grimstroke_ink_creature_tick_interval(int rank) {
    return d2_hero_grimstroke_phantom_embrace_tick_interval(rank);
}

DOTA_HD float d2_hero_grimstroke_ink_creature_cast_range(int rank) {
    return d2_hero_grimstroke_phantom_embrace_cast_range(rank);
}

/* ---------------- E Ink Swell / Spirit Walk ---------------- */
DOTA_HD float d2_hero_grimstroke_ink_swell_ms_pct(int rank) {
    (void)rank;
    return 0.20f;
}

DOTA_HD float d2_hero_grimstroke_ink_swell_duration(int rank) {
    (void)rank;
    return 3.0f;
}

DOTA_HD float d2_hero_grimstroke_ink_swell_cast_range(int rank) {
    static const float v[4] = { 650.0f, 700.0f, 750.0f, 800.0f };
    return v[d2_hero_grimstroke_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_grimstroke_ink_swell_radius(int rank) {
    (void)rank;
    return 375.0f;
}

DOTA_HD float d2_hero_grimstroke_ink_swell_damage_per_tick(int rank) {
    static const float v[4] = { 6.0f, 9.0f, 12.0f, 15.0f };
    return v[d2_hero_grimstroke_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_grimstroke_ink_swell_tick_interval(int rank) {
    (void)rank;
    return 0.2f;
}

DOTA_HD float d2_hero_grimstroke_ink_swell_max_damage(int rank) {
    static const float v[4] = { 120.0f, 200.0f, 280.0f, 360.0f };
    return v[d2_hero_grimstroke_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_grimstroke_ink_swell_max_stun(int rank) {
    static const float v[4] = { 1.6f, 2.0f, 2.4f, 2.8f };
    return v[d2_hero_grimstroke_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_grimstroke_ink_swell_max_threshold_duration(int rank) {
    (void)rank;
    return 2.5f;
}

DOTA_HD float d2_hero_grimstroke_spirit_walk_ms_pct(int rank) {
    return d2_hero_grimstroke_ink_swell_ms_pct(rank);
}

DOTA_HD float d2_hero_grimstroke_spirit_walk_duration(int rank) {
    return d2_hero_grimstroke_ink_swell_duration(rank);
}

DOTA_HD float d2_hero_grimstroke_spirit_walk_radius(int rank) {
    return d2_hero_grimstroke_ink_swell_radius(rank);
}

DOTA_HD float d2_hero_grimstroke_spirit_walk_damage_per_tick(int rank) {
    return d2_hero_grimstroke_ink_swell_damage_per_tick(rank);
}

DOTA_HD float d2_hero_grimstroke_spirit_walk_max_damage(int rank) {
    return d2_hero_grimstroke_ink_swell_max_damage(rank);
}

DOTA_HD float d2_hero_grimstroke_spirit_walk_max_stun(int rank) {
    return d2_hero_grimstroke_ink_swell_max_stun(rank);
}

/* ---------------- R Soulbind / Soul Chain ---------------- */
DOTA_HD float d2_hero_grimstroke_soulbind_duration(int rank) {
    static const float v[3] = { 6.0f, 7.0f, 8.0f };
    return v[d2_hero_grimstroke_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_grimstroke_soulbind_cast_range(int rank) {
    static const float v[3] = { 700.0f, 800.0f, 900.0f };
    return v[d2_hero_grimstroke_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_grimstroke_soulbind_latch_radius(int rank) {
    (void)rank;
    return 600.0f;
}

DOTA_HD float d2_hero_grimstroke_soulbind_break_distance(int rank) {
    (void)rank;
    return 700.0f;
}

DOTA_HD float d2_hero_grimstroke_soulbind_slow_pct(int rank) {
    (void)rank;
    return 0.50f;
}

DOTA_HD int d2_hero_grimstroke_soulbind_max_targets(int rank) {
    (void)rank;
    return 2;
}

DOTA_HD float d2_hero_grimstroke_soul_chain_duration(int rank) {
    return d2_hero_grimstroke_soulbind_duration(rank);
}

DOTA_HD float d2_hero_grimstroke_soul_chain_cast_range(int rank) {
    return d2_hero_grimstroke_soulbind_cast_range(rank);
}

DOTA_HD int d2_hero_grimstroke_cast(D2EnvState *env, D2HeroExtState *ext,
                                   const D2MapData *map, int caster,
                                   int slot, float tx, float ty,
                                   int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Stroke of Fate linear magical wave + slow. */
        int r = d2_hero_grimstroke_clamp4(rank);
        float dx, dy;
        if (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) {
            dx = tx - h->x;
            dy = ty - h->y;
        } else if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                   env->heroes[target_idx].alive &&
                   env->heroes[target_idx].team != h->team) {
            dx = env->heroes[target_idx].x - h->x;
            dy = env->heroes[target_idx].y - h->y;
        } else {
            dx = cosf(h->yaw);
            dy = sinf(h->yaw);
        }
        float len = sqrtf(dx * dx + dy * dy);
        float ux, uy;
        if (len < 1e-4f) {
            ux = cosf(h->yaw);
            uy = sinf(h->yaw);
        } else {
            ux = dx / len;
            uy = dy / len;
        }
        float speed = d2_hero_grimstroke_stroke_of_fate_projectile_speed(r);
        D2LinearWave w{};
        w.effect_id = D2_FX_GRIMSTROKE_STROKE_OF_FATE;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0u;
        w.x = h->x;
        w.y = h->y;
        w.vx = ux * speed;
        w.vy = uy * speed;
        w.start_radius = d2_hero_grimstroke_stroke_of_fate_start_radius(r);
        w.end_radius = d2_hero_grimstroke_stroke_of_fate_end_radius(r);
        w.max_dist = d2_hero_grimstroke_stroke_of_fate_cast_range(r);
        w.dmg = d2_hero_grimstroke_stroke_of_fate_damage(r);
        w.apply_mod_id = D2_MOD_GRIMSTROKE_STROKE_OF_FATE_SLOW;
        w.apply_mod_dur = d2_hero_grimstroke_stroke_of_fate_slow_duration(r);
        w.apply_state_mask = 0u;
        w.apply_ms_pct = -d2_hero_grimstroke_stroke_of_fate_slow_pct(r);
        d2_wave_spawn(ext->waves, &w);
        return 1;
    }

    if (slot == 1) {
        /* W: Phantom's Embrace silence + periodic magic DoT + final rend burst. */
        int r = d2_hero_grimstroke_clamp4(rank);
        int tgt = d2_hero_grimstroke_pick_enemy(
            env, caster, target_idx, tx, ty,
            d2_hero_grimstroke_phantom_embrace_cast_range(r));
        if (tgt < 0) return 0;
        D2Hero *t = &env->heroes[tgt];
        float tx0 = t->x, ty0 = t->y;
        float latch = d2_hero_grimstroke_phantom_embrace_latch_duration(r);
        D2Modifier m{};
        m.mod_id = D2_MOD_GRIMSTROKE_PHANTOM_EMBRACE;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = latch;
        m.tick_interval = d2_hero_grimstroke_phantom_embrace_tick_interval(r);
        m.dot_dmg = d2_hero_grimstroke_phantom_embrace_tick_damage(r);
        m.dot_dmg_type = D2_DMG_MAGICAL;
        m.state_mask = D2_STATE_SILENCED;
        d2_hc_apply_mod(env, ext, tgt, &m);
        /* First latch damage lands ~0.27s after the cast, then every 0.5s. */
        for (int mi = 0; mi < D2_MAX_MODS_PER_HERO; ++mi) {
            D2Modifier *pm = &ext->mods[tgt].mods[mi];
            if (pm->active && pm->mod_id == D2_MOD_GRIMSTROKE_PHANTOM_EMBRACE &&
                pm->caster_slot == (int8_t)caster) {
                pm->tick_accum = 0.22f;
                break;
            }
        }

        D2Thinker rend{};
        rend.effect_id = D2_FX_GRIMSTROKE_PHANTOM_EMBRACE_REND;
        rend.team = h->team;
        rend.caster_slot = (int8_t)caster;
        rend.dmg_type = D2_DMG_MAGICAL;
        rend.pierces_bkb = 0u;
        rend.apply_mod_flags = 0u;
        rend.x = tx0;
        rend.y = ty0;
        rend.radius = 200.0f;
        rend.delay = latch + 0.28f;
        rend.duration = 0.0f;
        rend.interval = 0.0f;
        rend.dmg = d2_hero_grimstroke_phantom_embrace_pop_damage(r);
        rend.apply_mod_id = 0u;
        rend.apply_mod_dur = 0.0f;
        rend.apply_state_mask = 0u;
        rend.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &rend);
        return 1;
    }

    if (slot == 2) {
        /* E: Ink Swell ally MS buff + periodic AoE DoT + delayed stun/nuke. */
        int r = d2_hero_grimstroke_clamp4(rank);
        int ally = caster;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team == h->team) {
            ally = target_idx;
        } else {
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (i == caster) continue;
                const D2Hero *cand = &env->heroes[i];
                if (!cand->alive || cand->max_hp <= 0.0f ||
                    cand->team != h->team) continue;
                ally = i;
                break;
            }
        }
        D2Hero *a = &env->heroes[ally];
        float ax = a->x, ay = a->y;
        float dur = d2_hero_grimstroke_ink_swell_duration(r);

        D2Modifier buff{};
        buff.mod_id = D2_MOD_GRIMSTROKE_INK_SWELL;
        buff.caster_slot = (int8_t)caster;
        buff.flags = 0u;
        buff.duration = dur;
        buff.delta_ms_pct = d2_hero_grimstroke_ink_swell_ms_pct(r);
        d2_hc_apply_mod(env, ext, ally, &buff);

        /* Ink Swell pulses 14 times at 0.2s, then detonates near 3s. */
        D2Thinker dot{};
        dot.effect_id = D2_FX_GRIMSTROKE_INK_SWELL_DOT;
        dot.team = h->team;
        dot.caster_slot = (int8_t)caster;
        dot.dmg_type = D2_DMG_MAGICAL;
        dot.pierces_bkb = 0u;
        dot.apply_mod_flags = 0u;
        dot.x = ax;
        dot.y = ay;
        dot.radius = d2_hero_grimstroke_ink_swell_radius(r);
        dot.delay = 0.28f;
        dot.duration = 2.72f;
        dot.interval = d2_hero_grimstroke_ink_swell_tick_interval(r);
        dot.dmg = d2_hero_grimstroke_ink_swell_damage_per_tick(r);
        dot.apply_mod_id = 0u;
        dot.apply_mod_dur = 0.0f;
        dot.apply_state_mask = 0u;
        dot.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &dot);

        D2Thinker burst{};
        burst.effect_id = D2_FX_GRIMSTROKE_INK_SWELL_BURST;
        burst.team = h->team;
        burst.caster_slot = (int8_t)caster;
        burst.dmg_type = D2_DMG_MAGICAL;
        burst.pierces_bkb = 0u;
        burst.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                          D2_MOD_FLAG_DISPELLABLE);
        burst.x = ax;
        burst.y = ay;
        burst.radius = d2_hero_grimstroke_ink_swell_radius(r);
        burst.delay = 3.01f;
        burst.duration = 0.0f;
        burst.interval = 0.0f;
        burst.dmg = d2_hero_grimstroke_ink_swell_max_damage(r);
        burst.apply_mod_id = D2_MOD_GRIMSTROKE_INK_SWELL_STUN;
        burst.apply_mod_dur = d2_hero_grimstroke_ink_swell_max_stun(r);
        burst.apply_state_mask = D2_STATE_STUNNED;
        burst.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &burst);
        return 1;
    }

    /* slot == 3: Soulbind BKB-piercing leash + slow linking up to 2 enemies. */
    int r = d2_hero_grimstroke_clamp3(rank);
    int primary = d2_hero_grimstroke_pick_enemy(
        env, caster, target_idx, tx, ty,
        d2_hero_grimstroke_soulbind_cast_range(r));
    if (primary < 0) return 0;
    float dur = d2_hero_grimstroke_soulbind_duration(r);
    int linked[D2_MAX_HEROES];
    for (int i = 0; i < D2_MAX_HEROES; ++i) linked[i] = 0;
    linked[primary] = 1;
    int max_targets = d2_hero_grimstroke_soulbind_max_targets(r);
    int count = 1;
    if (count < max_targets) {
        const D2Hero *p = &env->heroes[primary];
        float latch_r = d2_hero_grimstroke_soulbind_latch_radius(r);
        float latch_r2 = latch_r * latch_r;
        int second = -1;
        float best_d2 = latch_r2;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (i == caster || i == primary || !env->heroes[i].alive ||
                env->heroes[i].max_hp <= 0.0f ||
                env->heroes[i].team == h->team) continue;
            float dx = env->heroes[i].x - p->x;
            float dy = env->heroes[i].y - p->y;
            float d2 = dx * dx + dy * dy;
            if (d2 <= best_d2) {
                best_d2 = d2;
                second = i;
            }
        }
        if (second >= 0) {
            linked[second] = 1;
            ++count;
        }
    }
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (!linked[i]) continue;
        D2Modifier m{};
        m.mod_id = D2_MOD_GRIMSTROKE_SOULBIND;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                  D2_MOD_FLAG_PIERCES_BKB;
        m.duration = dur;
        m.state_mask = D2_STATE_ROOTED;
        m.delta_ms_pct = -d2_hero_grimstroke_soulbind_slow_pct(r);
        d2_hc_apply_mod(env, ext, i, &m);
    }
    return 1;
}

#endif /* DOTA2_HERO_GRIMSTROKE_CUH */
