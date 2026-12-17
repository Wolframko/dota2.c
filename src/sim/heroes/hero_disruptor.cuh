#ifndef DOTA2_HERO_DISRUPTOR_CUH
#define DOTA2_HERO_DISRUPTOR_CUH

#include "hero_common.cuh"

/*
 * Disruptor (npc_dota_hero_disruptor, hero_id = 87) - clean-room Patch 7.42:
 *   Q Thunder Strike: 800 range, 260u AoE, 4 strikes 2s apart (6s),
 *       30/60/90/120 magical each, 100% slow for 0.3s.
 *   W Glimpse: 600/1000/1400/1800 range, 4s backtrack, 25 minimum damage and
 *       20/25/30/35% of moved distance as magic (cap 100/160/220/280).
 *   E Kinetic Field: 900 range, 350u, 1s formation, 2.6/3.2/3.8/4.4s root.
 *   R Static Storm: 550u, 6s, 20 pulses (0.3s), ramping to 200/275/350 dps
 *       magic + silence.
 */

#define D2_MOD_DISRUPTOR_THUNDER_SLOW    8701u
#define D2_MOD_DISRUPTOR_THUNDER_MARK    8702u
#define D2_MOD_DISRUPTOR_GLIMPSE         8703u
#define D2_MOD_DISRUPTOR_KINETIC_FIELD   8704u
#define D2_MOD_DISRUPTOR_STATIC_STORM    8705u
#define D2_FX_DISRUPTOR_THUNDER_STRIKE   8711u
#define D2_FX_DISRUPTOR_KINETIC_FIELD    8712u
#define D2_FX_DISRUPTOR_STATIC_STORM     8713u

DOTA_HD int d2_hero_disruptor_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_disruptor_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_disruptor_thunder_strike_damage(int rank) {
    static const float v[4] = { 30.0f, 60.0f, 90.0f, 120.0f };
    return v[d2_hero_disruptor_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_disruptor_thunder_strike_radius(int rank) {
    (void)rank;
    return 260.0f;
}

DOTA_HD int d2_hero_disruptor_thunder_strike_strikes(int rank) {
    (void)rank;
    return 4;
}

DOTA_HD float d2_hero_disruptor_thunder_strike_interval(int rank) {
    (void)rank;
    return 2.0f;
}

DOTA_HD float d2_hero_disruptor_thunder_strike_duration(int rank) {
    (void)rank;
    return 6.0f;
}

DOTA_HD float d2_hero_disruptor_thunder_strike_slow_pct(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_disruptor_thunder_strike_slow_duration(int rank) {
    (void)rank;
    return 0.3f;
}

DOTA_HD float d2_hero_disruptor_thunder_strike_range(int rank) {
    (void)rank;
    return 800.0f;
}

DOTA_HD float d2_hero_disruptor_glimpse_cast_range(int rank) {
    static const float v[4] = { 600.0f, 1000.0f, 1400.0f, 1800.0f };
    return v[d2_hero_disruptor_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_disruptor_glimpse_backtrack_time(int rank) {
    (void)rank;
    return 4.0f;
}

DOTA_HD float d2_hero_disruptor_glimpse_min_damage(int rank) {
    (void)rank;
    return 25.0f;
}

DOTA_HD float d2_hero_disruptor_glimpse_max_damage(int rank) {
    static const float v[4] = { 100.0f, 160.0f, 220.0f, 280.0f };
    return v[d2_hero_disruptor_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_disruptor_glimpse_distance_pct(int rank) {
    static const float v[4] = { 0.20f, 0.25f, 0.30f, 0.35f };
    return v[d2_hero_disruptor_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_disruptor_glimpse_damage(int rank, float distance) {
    if (distance < 0.0f) distance = 0.0f;
    int r = d2_hero_disruptor_clamp4(rank);
    float raw = distance * d2_hero_disruptor_glimpse_distance_pct(r);
    float min_d = d2_hero_disruptor_glimpse_min_damage(r);
    float max_d = d2_hero_disruptor_glimpse_max_damage(r);
    if (raw < min_d) raw = min_d;
    if (raw > max_d) raw = max_d;
    return raw;
}

/* Resolve Glimpse on an enemy: reposition to backtrack point + distance nuke. */
DOTA_HD float d2_hero_disruptor_glimpse_resolve(D2EnvState *env,
                                                D2HeroExtState *ext,
                                                int caster, int target,
                                                int rank, float back_x,
                                                float back_y) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES || target == caster) return 0.0f;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) return 0.0f;
    float dx = t->x - back_x;
    float dy = t->y - back_y;
    float moved = sqrtf(dx * dx + dy * dy);
    t->x = back_x;
    t->y = back_y;
    float raw = d2_hero_disruptor_glimpse_damage(rank, moved);
    float dealt = d2_hc_deal_hero_damage(env, ext, caster, target, raw,
                                         D2_DMG_MAGICAL, 0);
    if (t->alive) {
        D2Modifier m{};
        m.mod_id = D2_MOD_DISRUPTOR_GLIMPSE;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = d2_hero_disruptor_glimpse_backtrack_time(rank);
        d2_hc_apply_mod(env, ext, target, &m);
    }
    return dealt;
}

DOTA_HD float d2_hero_disruptor_kinetic_field_radius(int rank) {
    (void)rank;
    return 350.0f;
}

DOTA_HD float d2_hero_disruptor_kinetic_field_formation_time(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_disruptor_kinetic_field_duration(int rank) {
    static const float v[4] = { 2.6f, 3.2f, 3.8f, 4.4f };
    return v[d2_hero_disruptor_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_disruptor_kinetic_field_cast_range(int rank) {
    (void)rank;
    return 900.0f;
}

DOTA_HD float d2_hero_disruptor_static_storm_radius(int rank) {
    (void)rank;
    return 550.0f;
}

DOTA_HD float d2_hero_disruptor_static_storm_duration(int rank) {
    (void)rank;
    return 6.0f;
}

DOTA_HD int d2_hero_disruptor_static_storm_pulses(int rank) {
    (void)rank;
    return 20;
}

DOTA_HD float d2_hero_disruptor_static_storm_interval(int rank) {
    return d2_hero_disruptor_static_storm_duration(rank) /
           (float)d2_hero_disruptor_static_storm_pulses(rank);
}

DOTA_HD float d2_hero_disruptor_static_storm_max_dps(int rank) {
    static const float v[3] = { 200.0f, 275.0f, 350.0f };
    return v[d2_hero_disruptor_clamp3(rank) - 1];
}

/* Live-linear ramp pulse damage (pulse 1..20, rank 3 pulse 20 = 87.5). */
DOTA_HD float d2_hero_disruptor_static_storm_pulse_damage(int rank, int pulse) {
    int r = d2_hero_disruptor_clamp3(rank);
    int pulses = d2_hero_disruptor_static_storm_pulses(rank);
    if (pulse < 1) pulse = 1;
    if (pulse > pulses) pulse = pulses;
    return d2_hero_disruptor_static_storm_max_dps(r) * (float)pulse /
           (4.0f * (float)pulses);
}

DOTA_HD float d2_hero_disruptor_static_storm_tick_damage(int rank) {
    /* Average pulse over the full ramp (20 pulses sum matches live total). */
    int pulses = d2_hero_disruptor_static_storm_pulses(rank);
    float sum = 0.0f;
    for (int p = 1; p <= pulses; ++p) {
        sum += d2_hero_disruptor_static_storm_pulse_damage(rank, p);
    }
    return sum / (float)pulses;
}

DOTA_HD int d2_hero_disruptor_pick_enemy(const D2EnvState *env, int caster,
                                         int target_idx, float tx, float ty,
                                         float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        const D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            float dx = cand->x - h->x, dy = cand->y - h->y;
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
        const D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x, cdy = e->y - h->y;
        if (max_range > 0.0f && cdx * cdx + cdy * cdy > max_range * max_range) continue;
        float dx = e->x - px, dy = e->y - py;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD int d2_hero_disruptor_cast(D2EnvState *env, D2HeroExtState *ext,
                                   const D2MapData *map, int caster,
                                   int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q Thunder Strike: immediate strike + periodic D2Thinker + slow. */
        int r = d2_hero_disruptor_clamp4(rank);
        int target = d2_hero_disruptor_pick_enemy(env, caster, target_idx, tx, ty,
                                                  d2_hero_disruptor_thunder_strike_range(r));
        if (target < 0) return 0;
        D2Hero *t = &env->heroes[target];
        float dmg = d2_hero_disruptor_thunder_strike_damage(r);
        float slow_dur = d2_hero_disruptor_thunder_strike_slow_duration(r);
        float cx = t->x, cy = t->y;

        d2_hc_deal_hero_damage(env, ext, caster, target, dmg, D2_DMG_MAGICAL, 0);
        if (t->alive) {
            D2Modifier slow{};
            slow.mod_id = D2_MOD_DISRUPTOR_THUNDER_SLOW;
            slow.caster_slot = (int8_t)caster;
            slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            slow.duration = slow_dur;
            slow.delta_ms_pct = -d2_hero_disruptor_thunder_strike_slow_pct(r);
            slow.delta_as = -80.0f;
            d2_hc_apply_mod(env, ext, target, &slow);

            D2Modifier marker{};
            marker.mod_id = D2_MOD_DISRUPTOR_THUNDER_MARK;
            marker.caster_slot = (int8_t)caster;
            marker.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            marker.duration = d2_hero_disruptor_thunder_strike_duration(r);
            d2_hc_apply_mod(env, ext, target, &marker);
        }

        D2Thinker th{};
        th.effect_id = D2_FX_DISRUPTOR_THUNDER_STRIKE;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        th.x = cx;
        th.y = cy;
        th.radius = d2_hero_disruptor_thunder_strike_radius(r);
        th.delay = 0.0f;
        th.duration = d2_hero_disruptor_thunder_strike_duration(r);
        th.interval = d2_hero_disruptor_thunder_strike_interval(r);
        th.dmg = dmg;
        th.apply_mod_id = D2_MOD_DISRUPTOR_THUNDER_SLOW;
        th.apply_mod_dur = slow_dur;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = -d2_hero_disruptor_thunder_strike_slow_pct(r);
        d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    if (slot == 1) {
        /* W Glimpse: reposition target, then lands its magic nuke ~0.1s
         * later (live 7.42 demo timing). */
        int r = d2_hero_disruptor_clamp4(rank);
        int target = d2_hero_disruptor_pick_enemy(env, caster, target_idx, tx, ty,
                                                  d2_hero_disruptor_glimpse_cast_range(r));
        if (target < 0) return 0;
        D2Hero *t = &env->heroes[target];
        float back_x = t->x, back_y = t->y;
        if (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) {
            float ddx = tx - t->x, ddy = ty - t->y;
            if (ddx * ddx + ddy * ddy > 1e-6f) {
                back_x = tx;
                back_y = ty;
            }
        }
        D2Hero *h = &env->heroes[caster];
        float mdx = t->x - back_x, mdy = t->y - back_y;
        float moved = sqrtf(mdx * mdx + mdy * mdy);
        t->x = back_x;
        t->y = back_y;
        D2Modifier gm{};
        gm.mod_id = D2_MOD_DISRUPTOR_GLIMPSE;
        gm.caster_slot = (int8_t)caster;
        gm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        gm.duration = d2_hero_disruptor_glimpse_backtrack_time(r);
        d2_hc_apply_mod(env, ext, target, &gm);
        float raw = d2_hero_disruptor_glimpse_damage(r, moved);
        D2Thinker th{};
        th.effect_id = D2_FX_DISRUPTOR_THUNDER_STRIKE;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = back_x;
        th.y = back_y;
        th.radius = 120.0f;
        th.delay = 0.11f;
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = raw;
        d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    if (slot == 2) {
        /* E Kinetic Field: delayed AoE leash/root D2Thinker. */
        int r = d2_hero_disruptor_clamp4(rank);
        float cx = tx, cy = ty;
        if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                cx = env->heroes[target_idx].x;
                cy = env->heroes[target_idx].y;
            } else {
                cx = h->x;
                cy = h->y;
            }
        }
        float dx = cx - h->x, dy = cy - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float range = d2_hero_disruptor_kinetic_field_cast_range(r);
        if (dist > range && dist > 1e-4f) {
            cx = h->x + dx / dist * range;
            cy = h->y + dy / dist * range;
        }
        D2Thinker th{};
        th.effect_id = D2_FX_DISRUPTOR_KINETIC_FIELD;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        th.x = cx;
        th.y = cy;
        th.radius = d2_hero_disruptor_kinetic_field_radius(r);
        th.delay = d2_hero_disruptor_kinetic_field_formation_time(r);
        th.duration = d2_hero_disruptor_kinetic_field_duration(r);
        th.interval = 0.5f;
        th.dmg = 0.0f;
        th.apply_mod_id = D2_MOD_DISRUPTOR_KINETIC_FIELD;
        th.apply_mod_dur = 0.5f;
        th.apply_state_mask = D2_STATE_ROOTED;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    /* R Static Storm: 19 linear-ramp pulses (0.3s apart, 0.3s initial delay)
     * plus one 6s silence debuff on enemies inside. */
    int r = d2_hero_disruptor_clamp3(rank);
    float cx = tx, cy = ty;
    if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            cx = env->heroes[target_idx].x;
            cy = env->heroes[target_idx].y;
        } else {
            cx = h->x;
            cy = h->y;
        }
    }
    float dx = cx - h->x, dy = cy - h->y;
    float dist = sqrtf(dx * dx + dy * dy);
    if (dist > 800.0f && dist > 1e-4f) {
        cx = h->x + dx / dist * 800.0f;
        cy = h->y + dy / dist * 800.0f;
    }
    float radius = d2_hero_disruptor_static_storm_radius(r);
    float rad2 = radius * radius;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float ex = e->x - cx, ey = e->y - cy;
        if (ex * ex + ey * ey > rad2) continue;
        D2Modifier sil{};
        sil.mod_id = D2_MOD_DISRUPTOR_STATIC_STORM;
        sil.caster_slot = (int8_t)caster;
        sil.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        sil.duration = 6.0f;
        sil.state_mask = D2_STATE_SILENCED;
        d2_hc_apply_mod(env, ext, i, &sil);
    }
    for (int p = 0; p < 19; ++p) {
        D2Thinker th{};
        th.effect_id = D2_FX_DISRUPTOR_STATIC_STORM;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = cx;
        th.y = cy;
        th.radius = radius;
        th.delay = 0.35f + 0.3f * (float)p;
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = d2_hero_disruptor_static_storm_pulse_damage(r, p + 1);
        d2_thinker_spawn(ext->thinkers, &th);
    }
    return 1;
}

#endif /* DOTA2_HERO_DISRUPTOR_CUH */
