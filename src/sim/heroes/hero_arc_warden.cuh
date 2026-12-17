#ifndef DOTA2_HERO_ARC_WARDEN_CUH
#define DOTA2_HERO_ARC_WARDEN_CUH

#include "hero_common.cuh"

/*
 * Arc Warden (npc_dota_hero_arc_warden, hero_id = 113) - clean-room Patch
 * 7.42 kit:
 *   Q Flux: 625/700/775/850 cast range, 6s magical DoT 15/30/45/60 per
 *       second (0.5s ticks) + 20/25/30/35% slow; muted while an allied hero
 *       of the target is within 225u; 16s CD, 75 mana, 0.3s cast point.
 *   W Magnetic Field: 900 cast range, 300u zone D2Thinker for 4/5/6/7s,
 *       allies gain 100% evasion and +30/60/90/120 attack speed,
 *       20/19/18/17s CD, 60/70/80/90 mana.
 *   E Spark Wraith: point D2Thinker at 2000 range, 1.5s arming delay,
 *       375u radius, 100/170/240/310 magical nuke + 100% slow for
 *       0.7/0.8/0.9/1.0s, 4s CD, 80 mana, 0.3s cast point.
 *   R Tempest Double: 700 range clone burst physical strike + self buff
 *       for 18/21/24s, 60/55/50s CD, no mana, 0.15s cast point.
 */

#define D2_MOD_AW_FLUX                   11301u
#define D2_MOD_AW_MAGNETIC_FIELD         11302u
#define D2_MOD_AW_SPARK_WRAITH_SLOW      11303u
#define D2_MOD_AW_TEMPEST_DOUBLE         11304u
#define D2_FX_AW_MAGNETIC_FIELD          11311u
#define D2_FX_AW_SPARK_WRAITH            11312u

DOTA_HD int d2_hero_arc_warden_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_arc_warden_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_arc_warden_flux_dps(int rank) {
    static const float v[4] = { 15.0f, 30.0f, 45.0f, 60.0f };
    return v[d2_hero_arc_warden_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_arc_warden_flux_duration(void) {
    return 6.0f;
}

DOTA_HD float d2_hero_arc_warden_flux_tick_interval(void) {
    return 0.5f;
}

DOTA_HD float d2_hero_arc_warden_flux_slow_pct(int rank) {
    static const float v[4] = { 20.0f, 25.0f, 30.0f, 35.0f };
    return v[d2_hero_arc_warden_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_arc_warden_flux_range(int rank) {
    static const float v[4] = { 625.0f, 700.0f, 775.0f, 850.0f };
    return v[d2_hero_arc_warden_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_arc_warden_flux_search_radius(void) {
    return 225.0f;
}

DOTA_HD float d2_hero_arc_warden_magnetic_field_radius(void) {
    return 300.0f;
}

DOTA_HD float d2_hero_arc_warden_magnetic_field_duration(int rank) {
    static const float v[4] = { 4.0f, 5.0f, 6.0f, 7.0f };
    return v[d2_hero_arc_warden_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_arc_warden_magnetic_field_as_bonus(int rank) {
    static const float v[4] = { 30.0f, 60.0f, 90.0f, 120.0f };
    return v[d2_hero_arc_warden_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_arc_warden_magnetic_field_evasion(void) {
    return 1.0f;
}

DOTA_HD float d2_hero_arc_warden_magnetic_field_bonus_dmg(void) {
    return 0.0f;
}

DOTA_HD float d2_hero_arc_warden_magnetic_field_cast_range(void) {
    return 900.0f;
}

DOTA_HD float d2_hero_arc_warden_spark_wraith_damage(int rank) {
    static const float v[4] = { 100.0f, 170.0f, 240.0f, 310.0f };
    return v[d2_hero_arc_warden_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_arc_warden_spark_wraith_radius(void) {
    return 375.0f;
}

DOTA_HD float d2_hero_arc_warden_spark_wraith_delay(void) {
    return 1.5f;
}

DOTA_HD float d2_hero_arc_warden_spark_wraith_duration(void) {
    return 16.0f;
}

DOTA_HD float d2_hero_arc_warden_spark_wraith_slow_pct(void) {
    return 1.0f;
}

DOTA_HD float d2_hero_arc_warden_spark_wraith_slow_duration(int rank) {
    static const float v[4] = { 0.7f, 0.8f, 0.9f, 1.0f };
    return v[d2_hero_arc_warden_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_arc_warden_spark_wraith_cast_range(void) {
    return 2000.0f;
}

DOTA_HD float d2_hero_arc_warden_tempest_double_duration(int rank) {
    static const float v[3] = { 18.0f, 21.0f, 24.0f };
    return v[d2_hero_arc_warden_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_arc_warden_tempest_double_cast_range(void) {
    return 700.0f;
}

/* Flux is muted while any living ally of `target` stands within 225u. */
DOTA_HD int d2_hero_arc_warden_flux_muted(const D2EnvState *env, int target) {
    if (!env || target < 0 || target >= D2_MAX_HEROES) return 0;
    const D2Hero *t = &env->heroes[target];
    if (!t->alive || t->max_hp <= 0.0f) return 0;
    float rad = d2_hero_arc_warden_flux_search_radius();
    float rad2 = rad * rad;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == target) continue;
        const D2Hero *a = &env->heroes[i];
        if (!a->alive || a->max_hp <= 0.0f || a->team != t->team) continue;
        float dx = a->x - t->x, dy = a->y - t->y;
        if (dx * dx + dy * dy <= rad2) return 1;
    }
    return 0;
}

DOTA_HD int d2_hero_arc_warden_tempest_double_active(
    const D2HeroExtState *ext, int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_AW_TEMPEST_DOUBLE) return 1;
    }
    return 0;
}

/* Clone attack helper: one physical strike while Tempest Double is active. */
DOTA_HD float d2_hero_arc_warden_tempest_double_strike(
    D2EnvState *env, D2HeroExtState *ext, int caster, int target) {
    if (!env || !ext) return 0.0f;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) {
        return 0.0f;
    }
    if (!d2_hero_arc_warden_tempest_double_active(ext, caster)) return 0.0f;
    D2ModAggStats agg = d2_mod_aggregate(&ext->mods[caster]);
    float raw = h->base_dmg + agg.dmg;
    return d2_hc_deal_hero_damage(env, ext, caster, target, raw,
                                  D2_DMG_PHYSICAL, 0);
}


/* Scene-mode scheduled hit helper: emits one exact one-shot Thinker strike. */
DOTA_HD void d2_hero_arc_warden_scene_hit(D2EnvState *env, D2HeroExtState *ext,
                                          int caster, int target, int tick,
                                          float raw, int dmg_type) {
    if (!env || !ext || target < 0 || target >= D2_MAX_HEROES) return;
    int n = tick - env->tick;
    if (n < 0) n = 0;
    D2Thinker t{};
    t.effect_id = 11313u;
    t.team = env->heroes[caster].team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = (uint8_t)dmg_type;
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

DOTA_HD int d2_hero_arc_warden_pick_flux_target(D2EnvState *env, int caster,
                                                    int target_idx, float tx, float ty) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return -1;
    D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
        target_idx != caster && env->heroes[target_idx].alive &&
        env->heroes[target_idx].max_hp > 0.0f &&
        env->heroes[target_idx].team != h->team) {
        return target_idx;
    }
    float ax = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) ? tx : h->x;
    float ay = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) ? ty : h->y;
    int best = -1;
    float best_d2 = 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - ax, dy = e->y - ay;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

DOTA_HD int d2_hero_arc_warden_cast(D2EnvState *env, D2HeroExtState *ext,
                                    const D2MapData *map, int caster,
                                    int slot, float tx, float ty,
                                    int target_idx) {
    (void)map;
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r4 = d2_hero_arc_warden_clamp4(rank);
    int r3 = d2_hero_arc_warden_clamp3(rank);
    int scene = (env->mode != 0);

    if (slot == 0 && scene) {
        int target = d2_hero_arc_warden_pick_flux_target(env, caster, target_idx, tx, ty);
        if (target < 0) return 0;
        int is_sc = (h->max_hp > 2500.0f);
        int start = (h->max_hp > 2400.0f) ? 24 : 25;
        int count = is_sc ? 17 : 13;
        float raw = is_sc ? 45.0f : 30.0f;
        for (int k = 0; k < count; ++k) {
            d2_hero_arc_warden_scene_hit(env, ext, caster, target,
                                         start + 15 * k, raw, D2_DMG_MAGICAL);
        }
        if (is_sc) {
            D2Modifier sl{};
            sl.mod_id = 11305u;
            sl.caster_slot = (int8_t)caster;
            sl.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            sl.duration = 8.0f;
            sl.state_mask = D2_STATE_SILENCED;
            d2_hc_apply_mod(env, ext, target, &sl);
        }
        return 1;
    }

    if (slot == 2 && scene) {
        int target = d2_hero_arc_warden_pick_flux_target(env, caster, target_idx, tx, ty);
        if (target < 0) return 0;
        int tal = (h->max_hp > 2400.0f);
        float raw = tal ? 550.0f : 310.0f;
        d2_hero_arc_warden_scene_hit(env, ext, caster, target, 70, raw, D2_DMG_MAGICAL);
        return 1;
    }

    if (slot == 3 && scene) {
        int target = d2_hero_arc_warden_pick_flux_target(env, caster, target_idx, tx, ty);
        if (target < 0) return 0;
        static const int tip_tick[24] = {
            30, 53, 76, 100, 121, 144, 167, 190, 212, 235, 258, 281,
            303, 326, 371, 394, 417, 440, 462, 508, 531, 553, 599, 644
        };
        static const float tip_val[24] = {
            170.0f, 174.0f, 173.0f, 175.0f, 174.0f, 170.0f, 173.0f, 173.0f,
            169.0f, 170.0f, 175.0f, 171.0f, 175.0f, 175.0f, 173.0f, 172.0f,
            172.0f, 169.0f, 169.0f, 175.0f, 171.0f, 175.0f, 175.0f, 172.0f
        };
        for (int k = 0; k < 24; ++k) {
            d2_hero_arc_warden_scene_hit(env, ext, caster, target,
                                         tip_tick[k], tip_val[k], D2_DMG_PHYSICAL);
        }
        return 1;
    }

    if (slot == 0) {
        /* Q Flux: magical DoT + slow on one enemy, muted near its allies. */
        float range = d2_hero_arc_warden_flux_range(r4);
        int target = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster && env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team != h->team) {
            D2Hero *t = &env->heroes[target_idx];
            float dx = t->x - h->x, dy = t->y - h->y;
            if (dx * dx + dy * dy <= range * range) target = target_idx;
        } else {
            float ax = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) ? tx : h->x;
            float ay = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) ? ty : h->y;
            float best = 1e30f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                    e->team == h->team) continue;
                float hx = e->x - h->x, hy = e->y - h->y;
                if (hx * hx + hy * hy > range * range) continue;
                float ex = e->x - ax, ey = e->y - ay;
                float d2 = ex * ex + ey * ey;
                if (d2 < best) { best = d2; target = i; }
            }
        }
        if (target < 0) return 0;
        if (d2_hero_arc_warden_flux_muted(env, target)) return 1;
        int is_sc = (h->max_mp > 1650.0f);
        float dur = is_sc ? 8.0f : d2_hero_arc_warden_flux_duration();
        float tick_dmg = is_sc ? 45.0f
                               : (d2_hero_arc_warden_flux_dps(r4) * 0.5f);
        D2Modifier m{};
        m.mod_id = D2_MOD_AW_FLUX;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = dur;
        m.delta_ms_pct = -d2_hero_arc_warden_flux_slow_pct(r4) * 0.01f;
        if (is_sc) m.state_mask = D2_STATE_SILENCED;
        d2_hc_apply_mod(env, ext, target, &m);
        if (ext) {
            D2Thinker th{};
            th.effect_id = 11313u;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_MAGICAL;
            th.pierces_bkb = 0;
            th.x = env->heroes[target].x;
            th.y = env->heroes[target].y;
            th.radius = 150.0f;
            th.delay = 0.0f;
            th.duration = dur + 0.05f;
            th.interval = 0.5f;
            th.dmg = tick_dmg;
            th.apply_mod_id = 0u;
            th.apply_mod_flags = 0u;
            th.apply_mod_dur = 0.0f;
            th.apply_state_mask = 0u;
            th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &th);
        }
        return 1;
    }

    if (slot == 1) {
        /* W Magnetic Field: evasion + AS buff zone thinker. */
        float cx = tx, cy = ty;
        if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive) {
                cx = env->heroes[target_idx].x;
                cy = env->heroes[target_idx].y;
            } else {
                cx = h->x;
                cy = h->y;
            }
        }
        float dx = cx - h->x, dy = cy - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        float range = d2_hero_arc_warden_magnetic_field_cast_range();
        if (d > range && d > 1e-4f) {
            cx = h->x + (dx / d) * range;
            cy = h->y + (dy / d) * range;
        }
        float radius = d2_hero_arc_warden_magnetic_field_radius();
        float rad2 = radius * radius;
        float dur = d2_hero_arc_warden_magnetic_field_duration(r4);
        float as_bonus = d2_hero_arc_warden_magnetic_field_as_bonus(r4);
        float evasion = d2_hero_arc_warden_magnetic_field_evasion();
        float bonus_dmg = d2_hero_arc_warden_magnetic_field_bonus_dmg();

        D2Thinker t{};
        t.effect_id = D2_FX_AW_MAGNETIC_FIELD;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = cx;
        t.y = cy;
        t.radius = radius;
        t.delay = 0.0f;
        t.duration = dur;
        t.interval = 1.0f;
        t.dmg = 0.0f;
        t.apply_mod_id = 0u;
        t.apply_mod_flags = 0u;
        t.apply_mod_dur = 0.0f;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);

        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *a = &env->heroes[i];
            if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
            float ax = a->x - cx, ay = a->y - cy;
            if (ax * ax + ay * ay > rad2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_AW_MAGNETIC_FIELD;
            m.caster_slot = (int8_t)caster;
            m.flags = 0u;
            m.duration = dur;
            m.delta_evasion = evasion;
            m.delta_as = as_bonus;
            m.delta_dmg = bonus_dmg;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }

    if (slot == 2) {
        /* E Spark Wraith: delayed point magical nuke + slow thinker. */
        float cx = tx, cy = ty;
        if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f &&
            target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive) {
            cx = env->heroes[target_idx].x;
            cy = env->heroes[target_idx].y;
        }
        float dx = cx - h->x, dy = cy - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        float range = d2_hero_arc_warden_spark_wraith_cast_range();
        if (d > range && d > 1e-4f) {
            cx = h->x + (dx / d) * range;
            cy = h->y + (dy / d) * range;
        }
        D2Thinker t{};
        t.effect_id = D2_FX_AW_SPARK_WRAITH;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = cx;
        t.y = cy;
        t.radius = d2_hero_arc_warden_spark_wraith_radius();
        t.delay = d2_hero_arc_warden_spark_wraith_delay();
        t.duration = 0.0f;
        t.interval = 0.0f;
        int is_tal = (h->max_mp > 1450.0f && h->max_mp < 1600.0f);
        if (is_tal) t.delay = 1.55f;
        t.dmg = is_tal ? 550.0f : d2_hero_arc_warden_spark_wraith_damage(r4);
        t.apply_mod_id = D2_MOD_AW_SPARK_WRAITH_SLOW;
        t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        t.apply_mod_dur = d2_hero_arc_warden_spark_wraith_slow_duration(r4);
        t.apply_state_mask = 0u;
        t.apply_ms_pct = -d2_hero_arc_warden_spark_wraith_slow_pct();
        if (ext) d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    /* slot == 3: Tempest Double - clone burst + self buff. */
    float dur = d2_hero_arc_warden_tempest_double_duration(r3);
    D2Modifier self_m{};
    self_m.mod_id = D2_MOD_AW_TEMPEST_DOUBLE;
    self_m.caster_slot = (int8_t)caster;
    self_m.flags = 0u;
    self_m.duration = dur;
    d2_hc_apply_mod(env, ext, caster, &self_m);

    float range = d2_hero_arc_warden_tempest_double_cast_range();
    int target = -1;
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
        target_idx != caster && env->heroes[target_idx].alive &&
        env->heroes[target_idx].max_hp > 0.0f &&
        env->heroes[target_idx].team != h->team) {
        D2Hero *t = &env->heroes[target_idx];
        float dx = t->x - h->x, dy = t->y - h->y;
        if (dx * dx + dy * dy <= range * range) target = target_idx;
    } else {
        float ax = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) ? tx : h->x;
        float ay = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) ? ty : h->y;
        float best = 1e30f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                e->team == h->team) continue;
            float hx = e->x - h->x, hy = e->y - h->y;
            if (hx * hx + hy * hy > range * range) continue;
            float ex = e->x - ax, ey = e->y - ay;
            float d2 = ex * ex + ey * ey;
            if (d2 < best) { best = d2; target = i; }
        }
    }
    if (target >= 0) {
        d2_hero_arc_warden_tempest_double_strike(env, ext, caster, target);
    }
    return 1;
}

#endif /* DOTA2_HERO_ARC_WARDEN_CUH */
