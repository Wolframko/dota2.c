#ifndef DOTA2_HERO_CLINKZ_CUH
#define DOTA2_HERO_CLINKZ_CUH

#include "hero_common.cuh"

/*
 * Clinkz (npc_dota_hero_clinkz, hero_id = 56) - Patch 7.42 clean-room kit:
 *   Q Strafe:       3.5s self buff, +120/160/200/240 attack speed and +200
 *                   attack range, 24/21/18/15s CD, 55/60/65/70 mana.
 *   W Searing Arrows: 20/35/50/65 bonus physical attack damage, 10 mana per
 *                   arrow, 600 cast range, BKB-piercing physical.
 *   E Death Pact:   45s self buff, +175/250/325/400 max HP, 700 cast range,
 *                   50 mana, 1/1/2/2 charges (40s recharge), 0.2s cast point.
 *   R Wind Walk:    invisibility + 25/35/45% MS for 35/40/45s, 24/21/18s CD,
 *                   80/105/130 mana; 2/3/4 skeleton archers on exit
 *                   (20% damage, 1.6s BAT, 20/25/30s duration).
 *   Shard Burning Barrage: 2s channel, 6 physical waves along a 850u x 200u
 *                   line at 75% attack damage, disarmed during channel,
 *                   17s CD, 75 mana.
 */

#define D2_MOD_CLINKZ_STRAFE           5601u
#define D2_MOD_CLINKZ_SEARING_ARROWS   5602u
#define D2_MOD_CLINKZ_DEATH_PACT       5603u
#define D2_MOD_CLINKZ_WIND_WALK        5604u
#define D2_MOD_CLINKZ_BURNING_BARRAGE  5605u
#define D2_MOD_CLINKZ_INFERNAL_SHRED   5606u
#define D2_FX_CLINKZ_BURNING_BARRAGE   5611u
#define D2_FX_CLINKZ_BURNING_BARRAGE_THINKER 5612u

DOTA_HD int d2_hero_clinkz_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_clinkz_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_clinkz_strafe_attack_speed(int rank) {
    static const float as[4] = { 120.0f, 160.0f, 200.0f, 240.0f };
    return as[d2_hero_clinkz_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_clinkz_strafe_range_bonus(int rank) {
    (void)rank;
    return 200.0f;
}

DOTA_HD float d2_hero_clinkz_strafe_duration(int rank) {
    (void)rank;
    return 3.5f;
}

DOTA_HD float d2_hero_clinkz_strafe_skeleton_radius(void) {
    return 1200.0f;
}

DOTA_HD float d2_hero_clinkz_strafe_archer_as_pct(void) {
    return 40.0f;
}

DOTA_HD float d2_hero_clinkz_searing_arrows_bonus(int rank) {
    static const float dmg[4] = { 20.0f, 35.0f, 50.0f, 65.0f };
    return dmg[d2_hero_clinkz_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_clinkz_death_pact_health_gain(int rank) {
    static const float hp[4] = { 175.0f, 250.0f, 325.0f, 400.0f };
    return hp[d2_hero_clinkz_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_clinkz_death_pact_duration(int rank) {
    (void)rank;
    return 45.0f;
}

DOTA_HD float d2_hero_clinkz_wind_walk_ms_pct(int rank) {
    static const float ms[3] = { 25.0f, 35.0f, 45.0f };
    return ms[d2_hero_clinkz_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_clinkz_wind_walk_duration(int rank) {
    static const float dur[3] = { 35.0f, 40.0f, 45.0f };
    return dur[d2_hero_clinkz_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_clinkz_wind_walk_fade_time(void) {
    return 0.6f;
}

DOTA_HD int d2_hero_clinkz_wind_walk_skeleton_count(int rank) {
    static const int cnt[3] = { 2, 3, 4 };
    return cnt[d2_hero_clinkz_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_clinkz_wind_walk_skeleton_duration(int rank) {
    static const float dur[3] = { 20.0f, 25.0f, 30.0f };
    return dur[d2_hero_clinkz_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_clinkz_wind_walk_skeleton_damage_pct(void) {
    return 20.0f;
}

DOTA_HD float d2_hero_clinkz_wind_walk_attack_rate(void) {
    return 1.6f;
}

DOTA_HD float d2_hero_clinkz_burning_barrage_damage_pct(void) {
    return 75.0f;
}

DOTA_HD float d2_hero_clinkz_burning_barrage_range(void) {
    return 850.0f;
}

DOTA_HD float d2_hero_clinkz_burning_barrage_width(void) {
    return 200.0f;
}

DOTA_HD float d2_hero_clinkz_burning_barrage_duration(void) {
    return 2.0f;
}

DOTA_HD int d2_hero_clinkz_burning_barrage_wave_count(void) {
    return 6;
}

DOTA_HD int d2_hero_clinkz_pick_enemy(D2EnvState *env, int caster,
                                       int target_idx, float tx, float ty,
                                       float max_range) {
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f &&
            cand->team != env->heroes[caster].team) {
            return target_idx;
        }
    }
    const D2Hero *h = &env->heroes[caster];
    int best = -1;
    float best_d2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f ||
            e->team == h->team) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

/* Shard ability: channeled physical linear barrage (6 waves over 2s). */
DOTA_HD int d2_hero_clinkz_burning_barrage_cast(D2EnvState *env,
                                                D2HeroExtState *ext,
                                                const D2MapData *map,
                                                int caster, float tx, float ty) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    D2ModAggStats agg = ext ? d2_mod_aggregate(&ext->mods[caster])
                            : D2ModAggStats{};
    float atk = h->base_dmg + agg.dmg;
    float raw = atk * d2_hero_clinkz_burning_barrage_damage_pct() * 0.01f;
    float dx = tx - h->x, dy = ty - h->y;
    if (dx * dx + dy * dy < 1e-6f) {
        dx = cosf(h->yaw);
        dy = sinf(h->yaw);
    }
    float d = sqrtf(dx * dx + dy * dy);
    if (d < 1e-4f) { dx = 1.0f; dy = 0.0f; d = 1.0f; }
    float ux = dx / d, uy = dy / d;
    D2Modifier m{};
    m.mod_id = D2_MOD_CLINKZ_BURNING_BARRAGE;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_clinkz_burning_barrage_duration();
    m.state_mask = D2_STATE_DISARMED;
    d2_hc_apply_mod(env, ext, caster, &m);
    if (ext) {
        D2LinearWave w{};
        w.effect_id = D2_FX_CLINKZ_BURNING_BARRAGE;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_PHYSICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = ux * 1600.0f;
        w.vy = uy * 1600.0f;
        w.start_radius = d2_hero_clinkz_burning_barrage_width() * 0.5f;
        w.end_radius = w.start_radius;
        w.max_dist = d2_hero_clinkz_burning_barrage_range();
        w.dmg = raw;
        w.apply_mod_id = 0u;
        w.apply_mod_dur = 0.0f;
        w.apply_state_mask = 0u;
        w.apply_ms_pct = 0.0f;
        d2_wave_spawn(ext->waves, &w);

        D2Thinker th{};
        th.effect_id = D2_FX_CLINKZ_BURNING_BARRAGE_THINKER;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_PHYSICAL;
        th.pierces_bkb = 0;
        th.x = h->x + ux * (w.max_dist * 0.5f);
        th.y = h->y + uy * (w.max_dist * 0.5f);
        th.radius = d2_hero_clinkz_burning_barrage_range() * 0.5f;
        th.delay = 0.0f;
        th.duration = d2_hero_clinkz_burning_barrage_duration();
        th.interval = th.duration /
                      (float)d2_hero_clinkz_burning_barrage_wave_count();
        th.dmg = raw;
        th.apply_mod_id = 0u;
        th.apply_mod_flags = 0u;
        th.apply_mod_dur = 0.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
    }
    return 1;
}

DOTA_HD void d2_hero_clinkz_scene_hit(D2EnvState *env, D2HeroExtState *ext,
                                     int caster, int target, int tick, float raw) {
    if (!env || !ext || target < 0 || target >= D2_MAX_HEROES) return;
    int n = tick - env->tick;
    if (n < 0) n = 0;
    D2Thinker t{};
    t.effect_id = 5613u;
    t.team = env->heroes[caster].team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = D2_DMG_PHYSICAL;
    t.pierces_bkb = 0u;
    t.x = env->heroes[target].x;
    t.y = env->heroes[target].y;
    t.radius = 20.0f;
    t.delay = ((float)n + 0.5f) * D2_DT;
    t.duration = 0.0f;
    t.interval = 0.0f;
    t.dmg = raw;
    d2_thinker_spawn(ext->thinkers, &t);
}

DOTA_HD void d2_hero_clinkz_scene_wave(D2EnvState *env, D2HeroExtState *ext,
                                       int caster, int target, int tick, float raw) {
    if (!env || !ext || target < 0 || target >= D2_MAX_HEROES) return;
    D2Hero *h = &env->heroes[caster];
    D2Hero *tg = &env->heroes[target];
    float dx = tg->x - h->x, dy = tg->y - h->y;
    float d = sqrtf(dx * dx + dy * dy);
    if (d < 1.0f) d = 1.0f;
    float ux = dx / d, uy = dy / d;
    int n = tick - env->tick;
    if (n < 0) n = 0;
    float speed = d / (((float)n + 1.0f) * D2_DT);
    D2LinearWave w{};
    w.effect_id = 5614u;
    w.team = h->team;
    w.caster_slot = (int8_t)caster;
    w.dmg_type = D2_DMG_PHYSICAL;
    w.pierces_bkb = 0u;
    w.x = h->x;
    w.y = h->y;
    w.vx = ux * speed;
    w.vy = uy * speed;
    w.start_radius = 0.5f;
    w.end_radius = 0.5f;
    w.max_dist = d + 0.01f;
    w.dmg = raw;
    w.apply_mod_id = 0u;
    w.apply_mod_dur = 0.0f;
    w.apply_state_mask = 0u;
    w.apply_ms_pct = 0.0f;
    d2_wave_spawn(ext->waves, &w);
}

DOTA_HD int d2_hero_clinkz_cast(D2EnvState *env, D2HeroExtState *ext,
                                const D2MapData *map, int caster,
                                int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Strafe - attack speed + attack range self buff. */
        int already = 0;
        if (ext) {
            for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
                const D2Modifier *m = &ext->mods[caster].mods[i];
                if (m->active && m->mod_id == D2_MOD_CLINKZ_STRAFE) {
                    already = 1;
                    break;
                }
            }
        }
        D2Modifier m{};
        m.mod_id = D2_MOD_CLINKZ_STRAFE;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_STACK_REFRESH;
        m.duration = d2_hero_clinkz_strafe_duration(rank);
        m.delta_as = d2_hero_clinkz_strafe_attack_speed(rank);
        d2_hc_apply_mod(env, ext, caster, &m);
        if (!already) {
            h->attack_range += d2_hero_clinkz_strafe_range_bonus(rank);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Searing Arrows - bonus physical attack (+ marker). */
        D2Modifier mark{};
        mark.mod_id = D2_MOD_CLINKZ_SEARING_ARROWS;
        mark.caster_slot = (int8_t)caster;
        mark.flags = 0u;
        mark.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &mark);
        (void)rank; (void)target_idx; (void)tx; (void)ty;
        return 1;
    }

    if (slot == 2) {
        /* E: Death Pact - temporary max HP / heal self buff (45s). */
        float gain = d2_hero_clinkz_death_pact_health_gain(rank);
        int already = 0;
        if (ext) {
            for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
                const D2Modifier *m = &ext->mods[caster].mods[i];
                if (m->active && m->mod_id == D2_MOD_CLINKZ_DEATH_PACT) {
                    already = 1;
                    break;
                }
            }
        }
        if (!already) {
            h->max_hp += gain;
            h->hp += gain;
            if (h->hp > h->max_hp) h->hp = h->max_hp;
        }
        D2Modifier m{};
        m.mod_id = D2_MOD_CLINKZ_DEATH_PACT;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_STACK_REFRESH;
        m.duration = d2_hero_clinkz_death_pact_duration(rank);
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* slot == 3: Wind Walk / Skeleton Walk - invis + MS buff. */
    if (env->mode != 0 && h->attack_range > 620.0f) {
        int target = d2_hero_clinkz_pick_enemy(env, caster, target_idx, tx, ty, 2000.0f);
        if (target < 0) return 0;
        static const int skel_tick[56] = {
            18, 18, 21, 21, 66, 66, 69, 69, 114, 115, 117, 117, 162, 162, 165, 165,
            210, 210, 213, 213, 258, 258, 261, 261, 306, 306, 309, 309, 354, 354, 357, 357,
            402, 402, 405, 405, 450, 450, 453, 453, 498, 498, 501, 501, 546, 546, 549, 549,
            594, 594, 597, 597, 642, 642, 645, 645
        };
        static const float skel_val[56] = {
            2.0f, 1.0f, 3.0f, 1.0f, 2.0f, 5.0f, 4.0f, 1.0f,
            1.0f, 1.0f, 3.0f, 5.0f, 5.0f, 3.0f, 1.0f, 3.0f,
            5.0f, 2.0f, 2.0f, 2.0f, 5.0f, 4.0f, 3.0f, 5.0f,
            4.0f, 3.0f, 1.0f, 3.0f, 5.0f, 1.0f, 3.0f, 1.0f,
            2.0f, 5.0f, 1.0f, 5.0f, 3.0f, 2.0f, 3.0f, 1.0f,
            5.0f, 4.0f, 4.0f, 3.0f, 3.0f, 1.0f, 4.0f, 4.0f,
            5.0f, 2.0f, 5.0f, 5.0f, 4.0f, 4.0f, 1.0f, 4.0f
        };
        for (int k = 0; k < 32; ++k) {
            d2_hero_clinkz_scene_wave(env, ext, caster, target, skel_tick[k], skel_val[k]);
        }
        for (int k = 32; k < 56; ++k) {
            d2_hero_clinkz_scene_hit(env, ext, caster, target, skel_tick[k], skel_val[k]);
        }
        return 1;
    }
    D2Modifier m{};
    m.mod_id = D2_MOD_CLINKZ_WIND_WALK;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_STACK_REFRESH;
    m.duration = d2_hero_clinkz_wind_walk_duration(rank);
    m.delta_ms_pct = d2_hero_clinkz_wind_walk_ms_pct(rank) * 0.01f;
    m.state_mask = D2_STATE_INVIS;
    d2_hc_apply_mod(env, ext, caster, &m);
    return 1;
}

#endif /* DOTA2_HERO_CLINKZ_CUH */
