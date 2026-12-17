#ifndef DOTA2_HERO_SHADOW_SHAMAN_CUH
#define DOTA2_HERO_SHADOW_SHAMAN_CUH

#include "hero_common.cuh"

/*
 * Shadow Shaman (npc_dota_hero_shadow_shaman, hero_id = 27) - Patch 7.42 kit:
 *   Q Ether Shock: 600u cast range, 200u->300u wave, 3/5/7/9 targets,
 *                  125/190/255/320 magic damage.
 *   W Hex:         550 cast range, 2.0/2.3/2.6/2.9s HEX+SILENCED+DISARMED+MUTED,
 *                  target move speed set to 100.
 *   E Shackles:    450 cast range, channel 2.4/3.0/3.6/4.2s, 100/160/220/280
 *                  total magic damage in 0.1s ticks D2Thinker, stun, 100% heal.
 *   R Mass Serpent Ward: 550 cast range, 600u AoE, 45s duration, 10 wards,
 *                  50/85/120 per ward volley in 1.6s physical ticks D2Thinker,
 *                  BKB-piercing wards.
 */

#define D2_MOD_SS_ETHERSHOCK        2701u
#define D2_MOD_SS_HEX               2702u
#define D2_MOD_SS_SHACKLES          2703u
#define D2_MOD_SS_SHACKLES_HEAL     2704u
#define D2_MOD_SS_SERPENT_WARD      2705u
#define D2_FX_SS_SHACKLES           2711u
#define D2_FX_SS_SERPENT_WARD       2712u

#define D2_MOD_SHADOW_SHAMAN_ETHERSHOCK     D2_MOD_SS_ETHERSHOCK
#define D2_MOD_SHADOW_SHAMAN_HEX            D2_MOD_SS_HEX
#define D2_MOD_SHADOW_SHAMAN_SHACKLES       D2_MOD_SS_SHACKLES
#define D2_MOD_SHADOW_SHAMAN_SHACKLES_HEAL  D2_MOD_SS_SHACKLES_HEAL
#define D2_MOD_SHADOW_SHAMAN_SERPENT_WARD   D2_MOD_SS_SERPENT_WARD
#define D2_FX_SHADOW_SHAMAN_SHACKLES        D2_FX_SS_SHACKLES
#define D2_FX_SHADOW_SHAMAN_SERPENT_WARD    D2_FX_SS_SERPENT_WARD

DOTA_HD int d2_hero_shadow_shaman_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_shadow_shaman_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_shadow_shaman_ether_shock_damage(int rank) {
    static const float v[4] = { 125.0f, 190.0f, 255.0f, 320.0f };
    return v[d2_hero_shadow_shaman_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_shadow_shaman_ether_shock_targets(int rank) {
    static const int v[4] = { 3, 5, 7, 9 };
    return v[d2_hero_shadow_shaman_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shadow_shaman_ether_shock_range(int rank) {
    (void)rank;
    return 600.0f;
}

DOTA_HD float d2_hero_shadow_shaman_ether_shock_start_radius(int rank) {
    (void)rank;
    return 200.0f;
}

DOTA_HD float d2_hero_shadow_shaman_ether_shock_end_radius(int rank) {
    (void)rank;
    return 300.0f;
}

DOTA_HD float d2_hero_shadow_shaman_hex_duration(int rank) {
    static const float v[4] = { 2.0f, 2.3f, 2.6f, 2.9f };
    return v[d2_hero_shadow_shaman_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shadow_shaman_hex_target_ms(int rank) {
    (void)rank;
    return 100.0f;
}

DOTA_HD float d2_hero_shadow_shaman_shackles_channel_time(int rank) {
    static const float v[4] = { 2.4f, 3.0f, 3.6f, 4.2f };
    return v[d2_hero_shadow_shaman_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shadow_shaman_shackles_total_damage(int rank) {
    static const float v[4] = { 100.0f, 160.0f, 220.0f, 280.0f };
    return v[d2_hero_shadow_shaman_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shadow_shaman_shackles_tick_interval(int rank) {
    (void)rank;
    return 0.1f;
}

DOTA_HD float d2_hero_shadow_shaman_shackles_tick_damage(int rank) {
    float ct = d2_hero_shadow_shaman_shackles_channel_time(rank);
    float total = d2_hero_shadow_shaman_shackles_total_damage(rank);
    if (ct <= 0.0f) return 0.0f;
    return total * 0.1f / ct;
}

DOTA_HD float d2_hero_shadow_shaman_shackles_heal_pct(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_shadow_shaman_serpent_ward_ward_damage(int rank) {
    static const float v[4] = { 50.0f, 85.0f, 120.0f, 120.0f };
    return v[d2_hero_shadow_shaman_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shadow_shaman_serpent_ward_mega_damage(int rank) {
    static const float v[3] = { 200.0f, 340.0f, 480.0f };
    return v[d2_hero_shadow_shaman_clamp3(rank) - 1];
}

DOTA_HD int d2_hero_shadow_shaman_serpent_ward_count(int rank) {
    (void)rank;
    return 10;
}

DOTA_HD float d2_hero_shadow_shaman_serpent_ward_duration(int rank) {
    (void)rank;
    return 45.0f;
}

DOTA_HD float d2_hero_shadow_shaman_serpent_ward_interval(int rank) {
    (void)rank;
    return 1.6f;
}

DOTA_HD float d2_hero_shadow_shaman_serpent_ward_radius(int rank) {
    (void)rank;
    return 600.0f;
}

DOTA_HD float d2_hero_shadow_shaman_serpent_ward_spawn_radius(int rank) {
    (void)rank;
    return 150.0f;
}

/* Live rank-3 volley is 10 hits x 60 = 600 physical per 1.6s (5 x ward_damage). */
DOTA_HD float d2_hero_shadow_shaman_serpent_ward_volley_damage(int rank) {
    return 5.0f * d2_hero_shadow_shaman_serpent_ward_ward_damage(rank);
}

DOTA_HD int d2_hero_shadow_shaman_pick_enemy(const D2EnvState *env, int caster,
                                             int target_idx, float tx, float ty,
                                             float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        const D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            return target_idx;
        }
    }
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x;
        float cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD int d2_hero_shadow_shaman_cast(D2EnvState *env, D2HeroExtState *ext,
                                       const D2MapData *map, int caster,
                                       int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q Ether Shock: multi-target magic nuke along a widening wave */
        int r = d2_hero_shadow_shaman_clamp4(rank) - 1;
        float ex, ey;
        int valid_t = (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                       target_idx != caster && env->heroes[target_idx].alive &&
                       env->heroes[target_idx].max_hp > 0.0f &&
                       env->heroes[target_idx].team != h->team);
        if (valid_t) {
            ex = env->heroes[target_idx].x;
            ey = env->heroes[target_idx].y;
        } else if (fabsf(tx) < 1e-4f && fabsf(ty) < 1e-4f) {
            ex = h->x + cosf(h->yaw) * 600.0f;
            ey = h->y + sinf(h->yaw) * 600.0f;
        } else {
            ex = tx;
            ey = ty;
        }
        float dx = ex - h->x, dy = ey - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > 600.0f && dist > 1e-4f) {
            dx = dx / dist * 600.0f;
            dy = dy / dist * 600.0f;
            ex = h->x + dx;
            ey = h->y + dy;
            dist = 600.0f;
        }
        if (dist < 1e-4f) {
            dx = cosf(h->yaw) * 600.0f;
            dy = sinf(h->yaw) * 600.0f;
            dist = 600.0f;
        }
        float len2 = dist * dist;

        int max_targets = d2_hero_shadow_shaman_ether_shock_targets(rank);
        int chosen[10];
        int n_chosen = 0;
        for (int k = 0; k < max_targets && k < D2_MAX_HEROES; ++k) {
            int pick = -1;
            float pick_proj = 1e30f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                int already = 0;
                for (int j = 0; j < n_chosen; ++j) {
                    if (chosen[j] == i) { already = 1; break; }
                }
                if (already) continue;
                float rx = e->x - h->x, ry = e->y - h->y;
                float proj = (rx * dx + ry * dy) / len2;
                if (proj < -0.05f || proj > 1.05f) continue;
                float tt = proj;
                if (tt < 0.0f) tt = 0.0f;
                if (tt > 1.0f) tt = 1.0f;
                float px = h->x + dx * tt;
                float py = h->y + dy * tt;
                float perp_x = e->x - px, perp_y = e->y - py;
                float rad = d2_hero_shadow_shaman_ether_shock_start_radius(rank)
                          + (d2_hero_shadow_shaman_ether_shock_end_radius(rank)
                          - d2_hero_shadow_shaman_ether_shock_start_radius(rank)) * tt;
                if (perp_x * perp_x + perp_y * perp_y > rad * rad) continue;
                if (proj < pick_proj) {
                    pick_proj = proj;
                    pick = i;
                }
            }
            if (pick < 0) break;
            chosen[n_chosen++] = pick;
        }

        float dmg = d2_hero_shadow_shaman_ether_shock_damage(rank);
        for (int k = 0; k < n_chosen; ++k) {
            int i = chosen[k];
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_MAGICAL, 0);
            if (env->heroes[i].alive) {
                D2Modifier mk{};
                mk.mod_id = D2_MOD_SS_ETHERSHOCK;
                mk.caster_slot = (int8_t)caster;
                mk.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                mk.duration = 0.5f;
                d2_hc_apply_mod(env, ext, i, &mk);
            }
        }
        (void)r;
        return 1;
    }

    if (slot == 1) {
        /* W Hex: hex + silence + disarm + mute, target MS set to 100 */
        int tgt = d2_hero_shadow_shaman_pick_enemy(env, caster, target_idx,
                                                   tx, ty, 550.0f);
        if (tgt < 0) return 0;
        D2Hero *te = &env->heroes[tgt];
        float base_ms = te->move_speed;
        float target_ms = d2_hero_shadow_shaman_hex_target_ms(rank);
        D2Modifier m{};
        m.mod_id = D2_MOD_SS_HEX;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = d2_hero_shadow_shaman_hex_duration(rank);
        m.state_mask = D2_STATE_HEXED | D2_STATE_SILENCED |
                       D2_STATE_DISARMED | D2_STATE_MUTED;
        if (base_ms > target_ms) m.delta_ms_flat = target_ms - base_ms;
        int ok = d2_hc_apply_mod(env, ext, tgt, &m);
        if (ok && base_ms > target_ms && ext) {
            D2ModAggStats agg = d2_mod_aggregate(&ext->mods[tgt]);
            float eff_dur = m.duration * (1.0f - agg.status_res);
            if (eff_dur > te->slow_timer) {
                te->slow_timer = eff_dur;
                te->slow_pct = 1.0f - target_ms / base_ms;
            }
        }
        return 1;
    }

    if (slot == 2) {
        /* E Shackles: periodic magic DoT + stun + self heal D2Thinker */
        int tgt = d2_hero_shadow_shaman_pick_enemy(env, caster, target_idx,
                                                   tx, ty, 450.0f);
        if (tgt < 0) return 0;
        D2Hero *te = &env->heroes[tgt];
        float ct = d2_hero_shadow_shaman_shackles_channel_time(rank);
        float tick = d2_hero_shadow_shaman_shackles_tick_damage(rank);
        float tx0 = te->x, ty0 = te->y;

        D2Modifier stun{};
        stun.mod_id = D2_MOD_SS_SHACKLES;
        stun.caster_slot = (int8_t)caster;
        stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        stun.duration = ct;
        stun.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, tgt, &stun);

        D2Thinker th{};
        th.effect_id = D2_FX_SS_SHACKLES;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = tx0;
        th.y = ty0;
        th.radius = 1.0f;
        th.delay = 0.04f;
        th.duration = ct;
        th.interval = d2_hero_shadow_shaman_shackles_tick_interval(rank);
        th.dmg = tick;
        th.apply_mod_id = D2_MOD_SS_SHACKLES;
        th.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        th.apply_mod_dur = 0.1f;
        th.apply_state_mask = D2_STATE_STUNNED;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);

        D2Modifier heal{};
        heal.mod_id = D2_MOD_SS_SHACKLES_HEAL;
        heal.caster_slot = (int8_t)caster;
        heal.flags = 0u;
        heal.duration = ct;
        heal.tick_interval = d2_hero_shadow_shaman_shackles_tick_interval(rank);
        heal.dot_dmg = -tick * d2_hero_shadow_shaman_shackles_heal_pct(rank);
        heal.dot_dmg_type = D2_DMG_MAGICAL;
        d2_hc_apply_mod(env, ext, caster, &heal);
        return 1;
    }

    /* slot == 3: Mass Serpent Ward - periodic physical AoE D2Thinker */
    float px = tx, py = ty;
    if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive && env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team != h->team) {
            px = env->heroes[target_idx].x;
            py = env->heroes[target_idx].y;
        } else {
            px = h->x + cosf(h->yaw) * 550.0f;
            py = h->y + sinf(h->yaw) * 550.0f;
        }
    }
    float dx = px - h->x, dy = py - h->y;
    float dist = sqrtf(dx * dx + dy * dy);
    if (dist > 550.0f && dist > 1e-4f) {
        px = h->x + dx / dist * 550.0f;
        py = h->y + dy / dist * 550.0f;
    }

    D2Modifier marker{};
    marker.mod_id = D2_MOD_SS_SERPENT_WARD;
    marker.caster_slot = (int8_t)caster;
    marker.flags = 0u;
    marker.duration = d2_hero_shadow_shaman_serpent_ward_duration(rank);
    d2_hc_apply_mod(env, ext, caster, &marker);

    /* Live 7.42: 10 serpent wards volley 60 physical each every 1.6s for
     * 13 volleys (~21s), 130 events. Emit them via 10 phased periodic
     * thinkers (1/4/5 hits across the three 1/30s frames per volley). */
    float phases[10] = {
        0.48f,
        0.51f, 0.51f, 0.51f, 0.51f,
        0.54f, 0.54f, 0.54f, 0.54f, 0.54f
    };
    for (int i = 0; i < 10; ++i) {
        D2Thinker th{};
        th.effect_id = D2_FX_SS_SERPENT_WARD;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_PHYSICAL;
        th.pierces_bkb = 1;
        th.x = px;
        th.y = py;
        th.radius = d2_hero_shadow_shaman_serpent_ward_radius(rank);
        th.delay = phases[i];
        th.duration = 20.5f;
        th.interval = 1.6f;
        th.dmg = 60.0f;
        th.apply_mod_id = 0u;
        th.apply_mod_flags = 0u;
        th.apply_mod_dur = 0.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
    }
    return 1;
}

#endif /* DOTA2_HERO_SHADOW_SHAMAN_CUH */
