#ifndef DOTA2_HERO_WISP_CUH
#define DOTA2_HERO_WISP_CUH

#include "hero_common.cuh"

/*
 * Io / Wisp (npc_dota_hero_wisp, hero_id = 91) - clean-room Patch 7.42:
 *   Q Tether: dash to ally (700 latch range, 1600 cast range), ally +6/8/10/12%
 *       move speed, enemies passed through slowed 15/30/45/60% for 0.2s.
 *   W Spirits: 5 orbiting spirits for 15s, 30/50/70/90 magic burst each
 *       1s (revolution 5s), 425u orbit radius, 120/100/90 mana, 15s CD.
 *   E Overcharge: 7s, +35/60/85/110 attack speed, +8/10/12/14% spell amp,
 *       0.5/0.6/0.7/0.8% max HP per second HoT.
 *   R Relocate: 3.5/3.25/3.0s delayed global teleport thinker, 12s return.
 */

#define D2_MOD_WISP_TETHER           9101u
#define D2_MOD_WISP_TETHER_SLOW      9102u
#define D2_MOD_WISP_SPIRITS          9103u
#define D2_MOD_WISP_OVERCHARGE       9104u
#define D2_MOD_WISP_RELOCATE         9105u
#define D2_MOD_WISP_RELOCATE_RETURN  9106u
#define D2_FX_WISP_SPIRITS           9111u
#define D2_FX_WISP_RELOCATE          9112u

DOTA_HD int d2_hero_wisp_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_wisp_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_wisp_tether_ms_pct(int rank) {
    static const float v[4] = { 0.06f, 0.08f, 0.10f, 0.12f };
    return v[d2_hero_wisp_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_wisp_tether_slow_pct(int rank) {
    static const float v[4] = { 0.15f, 0.30f, 0.45f, 0.60f };
    return v[d2_hero_wisp_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_wisp_tether_slow_duration(int rank) {
    (void)rank;
    return 0.2f;
}

DOTA_HD float d2_hero_wisp_tether_cast_range(void) {
    return 1600.0f;
}

DOTA_HD float d2_hero_wisp_tether_latch_distance(void) {
    return 700.0f;
}

DOTA_HD float d2_hero_wisp_tether_latch_speed(void) {
    return 1000.0f;
}

DOTA_HD float d2_hero_wisp_tether_duration(int rank) {
    (void)rank;
    return 12.0f;
}

DOTA_HD float d2_hero_wisp_tether_slow_radius(void) {
    return 150.0f;
}

DOTA_HD float d2_hero_wisp_spirits_damage(int rank) {
    static const float v[4] = { 30.0f, 50.0f, 70.0f, 90.0f };
    return v[d2_hero_wisp_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_wisp_spirits_creep_damage(int rank) {
    static const float v[4] = { 12.0f, 18.0f, 24.0f, 30.0f };
    return v[d2_hero_wisp_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_wisp_spirits_count(int rank) {
    (void)rank;
    return 5;
}

DOTA_HD float d2_hero_wisp_spirits_duration(int rank) {
    (void)rank;
    return 15.0f;
}

DOTA_HD float d2_hero_wisp_spirits_radius(int rank) {
    (void)rank;
    return 425.0f;
}

DOTA_HD float d2_hero_wisp_spirits_hit_radius(int rank) {
    (void)rank;
    return 150.0f;
}

DOTA_HD float d2_hero_wisp_spirits_hero_hit_radius(int rank) {
    (void)rank;
    return 110.0f;
}

DOTA_HD float d2_hero_wisp_spirits_explode_radius(int rank) {
    (void)rank;
    return 360.0f;
}

DOTA_HD float d2_hero_wisp_spirits_revolution_time(int rank) {
    (void)rank;
    return 5.0f;
}

DOTA_HD float d2_hero_wisp_spirits_interval(int rank) {
    return d2_hero_wisp_spirits_revolution_time(rank) /
           (float)d2_hero_wisp_spirits_count(rank);
}

DOTA_HD float d2_hero_wisp_overcharge_as_bonus(int rank) {
    static const float v[4] = { 35.0f, 60.0f, 85.0f, 110.0f };
    return v[d2_hero_wisp_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_wisp_overcharge_spell_amp(int rank) {
    static const float v[4] = { 0.08f, 0.10f, 0.12f, 0.14f };
    return v[d2_hero_wisp_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_wisp_overcharge_duration(int rank) {
    (void)rank;
    return 7.0f;
}

DOTA_HD float d2_hero_wisp_overcharge_hp_regen_pct(int rank) {
    static const float v[4] = { 0.005f, 0.006f, 0.007f, 0.008f };
    return v[d2_hero_wisp_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_wisp_overcharge_hp_regen_per_sec(int rank,
                                                       float max_hp) {
    if (max_hp <= 0.0f) return 0.0f;
    return max_hp * d2_hero_wisp_overcharge_hp_regen_pct(rank);
}

DOTA_HD float d2_hero_wisp_overcharge_tick_interval(void) {
    return 0.5f;
}

DOTA_HD float d2_hero_wisp_relocate_cast_delay(int rank) {
    static const float v[3] = { 3.5f, 3.25f, 3.0f };
    return v[d2_hero_wisp_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_wisp_relocate_return_time(int rank) {
    (void)rank;
    return 12.0f;
}

DOTA_HD float d2_hero_wisp_seg_dist2(float px, float py,
                                     float x0, float y0,
                                     float x1, float y1) {
    float dx = x1 - x0;
    float dy = y1 - y0;
    float len2 = dx * dx + dy * dy;
    float t = 0.0f;
    if (len2 > 1e-6f) {
        t = ((px - x0) * dx + (py - y0) * dy) / len2;
        if (t < 0.0f) t = 0.0f;
        if (t > 1.0f) t = 1.0f;
    }
    float cx = x0 + dx * t;
    float cy = y0 + dy * t;
    float ex = px - cx;
    float ey = py - cy;
    return ex * ex + ey * ey;
}

/* Apply Overcharge AS + max-HP% HoT buff to one hero. */
DOTA_HD int d2_hero_wisp_overcharge_apply(D2EnvState *env,
                                          D2HeroExtState *ext,
                                          int caster, int recipient,
                                          int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        recipient < 0 || recipient >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[recipient];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f) return 0;
    int r = d2_hero_wisp_clamp4(rank);
    float interval = d2_hero_wisp_overcharge_tick_interval();
    float per_sec = d2_hero_wisp_overcharge_hp_regen_per_sec(r, t->max_hp);
    D2Modifier m{};
    m.mod_id = D2_MOD_WISP_OVERCHARGE;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_wisp_overcharge_duration(r);
    m.tick_interval = interval;
    m.dot_dmg = -(per_sec * interval);
    m.dot_dmg_type = D2_DMG_PURE;
    m.delta_as = d2_hero_wisp_overcharge_as_bonus(r);
    return d2_hc_apply_mod(env, ext, recipient, &m);
}

DOTA_HD int d2_hero_wisp_pick_ally(const D2EnvState *env, int caster,
                                   int target_idx, float tx, float ty,
                                   float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        const D2Hero *a = &env->heroes[target_idx];
        if (a->alive && a->max_hp > 0.0f && a->team == h->team) {
            float dx = a->x - h->x, dy = a->y - h->y;
            if (max_range <= 0.0f || dx * dx + dy * dy <= max_range * max_range) {
                return target_idx;
            }
        }
    }
    float px = tx, py = ty;
    if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
        px = h->x;
        py = h->y;
    }
    int best = -1;
    float best_d2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *a = &env->heroes[i];
        if (i == caster || !a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
        float cdx = a->x - h->x, cdy = a->y - h->y;
        if (max_range > 0.0f && cdx * cdx + cdy * cdy > max_range * max_range) continue;
        float dx = a->x - px, dy = a->y - py;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD int d2_hero_wisp_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q Tether: dash to ally + ally MS buff + enemy pass-through slow. */
        int r = d2_hero_wisp_clamp4(rank);
        int ally = d2_hero_wisp_pick_ally(env, caster, target_idx, tx, ty,
                                          d2_hero_wisp_tether_cast_range());
        if (ally < 0) return 0;
        D2Hero *a = &env->heroes[ally];
        float old_x = h->x, old_y = h->y;
        float latch = d2_hero_wisp_tether_latch_distance();
        d2_hc_blink_to(env, map, caster, a->x, a->y, latch);
        float new_x = h->x, new_y = h->y;

        /* Pass-through slow along the dash segment. */
        float slow_rad = d2_hero_wisp_tether_slow_radius();
        float slow_rad2 = slow_rad * slow_rad;
        float slow_pct = d2_hero_wisp_tether_slow_pct(r);
        float slow_dur = d2_hero_wisp_tether_slow_duration(r);
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || i == ally || !e->alive || e->max_hp <= 0.0f ||
                e->team == h->team) continue;
            if (d2_hero_wisp_seg_dist2(e->x, e->y, old_x, old_y, new_x, new_y) >
                slow_rad2) continue;
            D2Modifier sm{};
            sm.mod_id = D2_MOD_WISP_TETHER_SLOW;
            sm.caster_slot = (int8_t)caster;
            sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            sm.duration = slow_dur;
            sm.delta_ms_pct = -slow_pct;
            d2_hc_apply_mod(env, ext, i, &sm);
        }

        D2Modifier haste{};
        haste.mod_id = D2_MOD_WISP_TETHER;
        haste.caster_slot = (int8_t)caster;
        haste.flags = 0u;
        haste.duration = d2_hero_wisp_tether_duration(r);
        haste.delta_ms_pct = d2_hero_wisp_tether_ms_pct(r);
        d2_hc_apply_mod(env, ext, ally, &haste);
        return 1;
    }

    if (slot == 1) {
        /* W Spirits: periodic orbiting magical burst D2Thinker + self marker. */
        int r = d2_hero_wisp_clamp4(rank);
        D2Thinker th{};
        th.effect_id = D2_FX_WISP_SPIRITS;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = h->x;
        th.y = h->y;
        th.radius = d2_hero_wisp_spirits_radius(r);
        th.delay = 0.0f;
        th.duration = d2_hero_wisp_spirits_duration(r);
        th.interval = d2_hero_wisp_spirits_interval(r);
        th.dmg = d2_hero_wisp_spirits_damage(r);
        th.apply_mod_id = 0u;
        th.apply_mod_dur = 0.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);

        D2Modifier m{};
        m.mod_id = D2_MOD_WISP_SPIRITS;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_wisp_spirits_duration(r);
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 2) {
        /* E Overcharge: AS + spell amp + max-HP% HoT buff. */
        int r = d2_hero_wisp_clamp4(rank);
        int applied = d2_hero_wisp_overcharge_apply(env, ext, caster, caster, r);
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster && env->heroes[target_idx].alive &&
            env->heroes[target_idx].team == h->team) {
            d2_hero_wisp_overcharge_apply(env, ext, caster, target_idx, r);
        }
        return applied;
    }

    /* R Relocate: delayed global teleport thinker + return window markers. */
    int r = d2_hero_wisp_clamp3(rank);
    float dest_x = tx, dest_y = ty;
    if (fabsf(dest_x) < 1e-4f && fabsf(dest_y) < 1e-4f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            dest_x = env->heroes[target_idx].x;
            dest_y = env->heroes[target_idx].y;
        } else {
            dest_x = h->x;
            dest_y = h->y;
        }
    }
    float delay = d2_hero_wisp_relocate_cast_delay(r);
    float ret = d2_hero_wisp_relocate_return_time(r);
    D2Thinker th{};
    th.effect_id = D2_FX_WISP_RELOCATE;
    th.team = h->team;
    th.caster_slot = (int8_t)caster;
    th.dmg_type = D2_DMG_PURE;
    th.pierces_bkb = 0;
    th.x = dest_x;
    th.y = dest_y;
    th.radius = 1.0f;
    th.delay = delay;
    th.duration = ret;
    th.interval = 0.0f;
    th.dmg = 0.0f;
    th.apply_mod_id = 0u;
    th.apply_mod_dur = 0.0f;
    th.apply_state_mask = 0u;
    th.apply_ms_pct = 0.0f;
    d2_thinker_spawn(ext->thinkers, &th);

    D2Modifier tp{};
    tp.mod_id = D2_MOD_WISP_RELOCATE;
    tp.caster_slot = (int8_t)caster;
    tp.flags = 0u;
    tp.duration = delay;
    d2_hc_apply_mod(env, ext, caster, &tp);
    D2Modifier retm{};
    retm.mod_id = D2_MOD_WISP_RELOCATE_RETURN;
    retm.caster_slot = (int8_t)caster;
    retm.flags = 0u;
    retm.duration = ret;
    d2_hc_apply_mod(env, ext, caster, &retm);
    return 1;
}

#endif /* DOTA2_HERO_WISP_CUH */
