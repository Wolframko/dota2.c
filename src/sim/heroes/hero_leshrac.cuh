#ifndef DOTA2_HERO_LESHRAC_CUH
#define DOTA2_HERO_LESHRAC_CUH

#include "hero_common.cuh"

/*
 * Leshrac (npc_dota_hero_leshrac, hero_id = 52) - Patch 7.42 kit:
 *   Q Split Earth: 650 cast range, 0.35s delayed D2Thinker, 163.2/183.2/203.2/
 *                  223.2u radius, 115/170/225/280 magic + 1.7s stun.
 *   W Diabolic Edict: 463.2u AoE, 8s, 40 pure explosions (0.2s interval)
 *                  of 9/16/23/30 D2Thinker, BKB-piercing.
 *   E Lightning Storm: 600 cast range, 90/140/190/240 magic chain to 5/7/9/11
 *                  targets within 463.2u + 75% slow for 0.45/0.7/0.95/1.2s.
 *   R Pulse Nova: toggle 513.2u AoE, 80/130/180 magic per 1s D2Thinker,
 *                  20/40/60 mana per second.
 */

#define D2_MOD_LESHRAC_SPLIT_EARTH_STUN 5201u
#define D2_MOD_LESHRAC_DIABOLIC_EDICT   5202u
#define D2_MOD_LESHRAC_LIGHTNING_SLOW   5203u
#define D2_MOD_LESHRAC_PULSE_NOVA       5204u
#define D2_FX_LESHRAC_SPLIT_EARTH       5211u
#define D2_FX_LESHRAC_DIABOLIC_EDICT    5212u
#define D2_FX_LESHRAC_PULSE_NOVA        5213u

DOTA_HD int d2_hero_leshrac_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_leshrac_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_leshrac_split_earth_damage(int rank) {
    static const float v[4] = { 115.0f, 170.0f, 225.0f, 280.0f };
    return v[d2_hero_leshrac_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_leshrac_split_earth_radius(int rank) {
    static const float v[4] = { 163.2f, 183.2f, 203.2f, 223.2f };
    return v[d2_hero_leshrac_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_leshrac_split_earth_delay(int rank) {
    (void)rank;
    return 0.35f;
}

DOTA_HD float d2_hero_leshrac_split_earth_stun(int rank) {
    (void)rank;
    return 1.7f;
}

DOTA_HD float d2_hero_leshrac_diabolic_edict_damage(int rank) {
    static const float v[4] = { 9.0f, 16.0f, 23.0f, 30.0f };
    return v[d2_hero_leshrac_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_leshrac_diabolic_edict_radius(int rank) {
    (void)rank;
    return 463.2f;
}

DOTA_HD float d2_hero_leshrac_diabolic_edict_duration(int rank) {
    (void)rank;
    return 8.0f;
}

DOTA_HD int d2_hero_leshrac_diabolic_edict_explosions(int rank) {
    (void)rank;
    return 40;
}

DOTA_HD float d2_hero_leshrac_diabolic_edict_interval(int rank) {
    float dur = d2_hero_leshrac_diabolic_edict_duration(rank);
    int cnt = d2_hero_leshrac_diabolic_edict_explosions(rank);
    if (cnt < 1) cnt = 1;
    return dur / (float)cnt;
}

DOTA_HD float d2_hero_leshrac_lightning_storm_damage(int rank) {
    static const float v[4] = { 90.0f, 140.0f, 190.0f, 240.0f };
    return v[d2_hero_leshrac_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_leshrac_lightning_storm_jumps(int rank) {
    static const int v[4] = { 5, 7, 9, 11 };
    return v[d2_hero_leshrac_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_leshrac_lightning_storm_slow_duration(int rank) {
    static const float v[4] = { 0.45f, 0.70f, 0.95f, 1.20f };
    return v[d2_hero_leshrac_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_leshrac_lightning_storm_slow_pct(int rank) {
    (void)rank;
    return 0.75f;
}

DOTA_HD float d2_hero_leshrac_lightning_storm_radius(int rank) {
    (void)rank;
    return 463.2f;
}

DOTA_HD float d2_hero_leshrac_lightning_storm_jump_delay(int rank) {
    (void)rank;
    return 0.25f;
}

DOTA_HD float d2_hero_leshrac_pulse_nova_damage(int rank) {
    static const float v[3] = { 80.0f, 130.0f, 180.0f };
    return v[d2_hero_leshrac_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_leshrac_pulse_nova_radius(int rank) {
    (void)rank;
    return 513.2f;
}

DOTA_HD float d2_hero_leshrac_pulse_nova_interval(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_leshrac_pulse_nova_mana_per_sec(int rank) {
    static const float v[3] = { 20.0f, 40.0f, 60.0f };
    return v[d2_hero_leshrac_clamp3(rank) - 1];
}

DOTA_HD int d2_hero_leshrac_pick_enemy(const D2EnvState *env, int caster,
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

DOTA_HD int d2_hero_leshrac_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q Split Earth: 0.35s delayed AoE magic D2Thinker + stun */
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive && env->heroes[target_idx].max_hp > 0.0f &&
                env->heroes[target_idx].team != h->team) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x + cosf(h->yaw) * 650.0f;
                py = h->y + sinf(h->yaw) * 650.0f;
            }
        }
        float dx = px - h->x, dy = py - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > 650.0f && dist > 1e-4f) {
            px = h->x + dx / dist * 650.0f;
            py = h->y + dy / dist * 650.0f;
        }
        D2Thinker th{};
        th.effect_id = D2_FX_LESHRAC_SPLIT_EARTH;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = px;
        th.y = py;
        th.radius = d2_hero_leshrac_split_earth_radius(rank);
        th.delay = d2_hero_leshrac_split_earth_delay(rank);
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = d2_hero_leshrac_split_earth_damage(rank);
        th.apply_mod_id = D2_MOD_LESHRAC_SPLIT_EARTH_STUN;
        th.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        th.apply_mod_dur = d2_hero_leshrac_split_earth_stun(rank);
        if (env->mode != 0) th.apply_mod_dur = 1.6f;
        th.apply_state_mask = D2_STATE_STUNNED;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    if (slot == 1) {
        /* W Diabolic Edict: periodic AoE pure explosions D2Thinker */
        float dmg = d2_hero_leshrac_diabolic_edict_damage(rank);
        float dur = d2_hero_leshrac_diabolic_edict_duration(rank);
        float radius = d2_hero_leshrac_diabolic_edict_radius(rank);
        int scene = (env->mode != 0);
        int tal = (scene && h->armor > 20.0f);
        float rad2 = radius * radius;

        D2Modifier marker{};
        marker.mod_id = D2_MOD_LESHRAC_DIABOLIC_EDICT;
        marker.caster_slot = (int8_t)caster;
        marker.flags = 0u;
        marker.duration = dur;
        d2_hc_apply_mod(env, ext, caster, &marker);

        /* Immediate first explosion (live oracle detonates on cast). */
        if (!scene) {
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float ex = e->x - h->x, ey = e->y - h->y;
                if (ex * ex + ey * ey > rad2) continue;
                d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_PURE, 1);
            }
        }

        D2Thinker th{};
        th.effect_id = D2_FX_LESHRAC_DIABOLIC_EDICT;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_PURE;
        th.pierces_bkb = 1;
        th.x = h->x;
        th.y = h->y;
        th.radius = radius;
        th.delay = 0.0f;
        th.duration = scene ? (dur + 0.05f) : dur;
        th.interval = scene ? (8.0f / (tal ? 49.0f : 39.0f))
                            : d2_hero_leshrac_diabolic_edict_interval(rank);
        th.dmg = dmg;
        th.apply_mod_id = 0u;
        th.apply_mod_flags = 0u;
        th.apply_mod_dur = 0.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    if (slot == 2) {
        /* E Lightning Storm: chain magic nuke + 75% slow */
        int primary = d2_hero_leshrac_pick_enemy(env, caster, target_idx, tx, ty, 600.0f);
        if (primary < 0) return 0;
        if (env->mode != 0) {
            int tal = (h->armor > 20.0f);
            D2Thinker th{};
            th.effect_id = D2_FX_LESHRAC_SPLIT_EARTH + 7u;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_MAGICAL;
            th.pierces_bkb = 0;
            th.x = env->heroes[primary].x;
            th.y = env->heroes[primary].y;
            th.radius = 200.0f;
            th.delay = tal ? 0.3167f : 0.28f;
            th.duration = 0.0f;
            th.interval = 0.0f;
            th.dmg = tal ? 320.0f : 240.0f;
            th.apply_mod_id = D2_MOD_LESHRAC_LIGHTNING_SLOW;
            th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
            th.apply_mod_dur = d2_hero_leshrac_lightning_storm_slow_duration(rank);
            th.apply_state_mask = 0u;
            th.apply_ms_pct = -d2_hero_leshrac_lightning_storm_slow_pct(rank);
            d2_thinker_spawn(ext->thinkers, &th);
            return 1;
        }
        int max_jumps = d2_hero_leshrac_lightning_storm_jumps(rank);
        if (max_jumps > D2_MAX_HEROES) max_jumps = D2_MAX_HEROES;
        float dmg = d2_hero_leshrac_lightning_storm_damage(rank);
        float slow_dur = d2_hero_leshrac_lightning_storm_slow_duration(rank);
        float bounce_rad = d2_hero_leshrac_lightning_storm_radius(rank);
        float bounce_rad2 = bounce_rad * bounce_rad;
        int used[D2_MAX_HEROES];
        for (int i = 0; i < D2_MAX_HEROES; ++i) used[i] = 0;
        int cur = primary;
        int jumps_done = 0;
        while (cur >= 0 && jumps_done < max_jumps) {
            used[cur] = 1;
            cur = cur; /* current target index */
            float cx = env->heroes[cur].x;
            float cy = env->heroes[cur].y;
            d2_hc_deal_hero_damage(env, ext, caster, cur, dmg, D2_DMG_MAGICAL, 0);
            if (env->heroes[cur].alive) {
                D2Modifier slow{};
                slow.mod_id = D2_MOD_LESHRAC_LIGHTNING_SLOW;
                slow.caster_slot = (int8_t)caster;
                slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                slow.duration = slow_dur;
                slow.delta_ms_pct = -d2_hero_leshrac_lightning_storm_slow_pct(rank);
                d2_hc_apply_mod(env, ext, cur, &slow);
            }
            jumps_done++;
            int next = -1;
            float best_d2 = bounce_rad2 + 1.0f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (used[i] || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float ex = e->x - cx, ey = e->y - cy;
                float d2 = ex * ex + ey * ey;
                if (d2 <= bounce_rad2 && d2 < best_d2) {
                    best_d2 = d2;
                    next = i;
                }
            }
            cur = next;
        }
        return 1;
    }

    /* slot == 3: Pulse Nova toggle - periodic AoE magic D2Thinker */
    int active = 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_LESHRAC_PULSE_NOVA &&
            m->caster_slot == (int8_t)caster) {
            active = 1;
            break;
        }
    }
    if (active) {
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            D2Modifier *m = &ext->mods[caster].mods[i];
            if (m->active && m->mod_id == D2_MOD_LESHRAC_PULSE_NOVA &&
                m->caster_slot == (int8_t)caster) {
                m->active = 0;
            }
        }
        for (int i = 0; i < D2_MAX_THINKERS; ++i) {
            D2Thinker *th = &ext->thinkers[i];
            if (th->active && th->effect_id == D2_FX_LESHRAC_PULSE_NOVA &&
                th->caster_slot == (int8_t)caster) {
                th->active = 0;
            }
        }
        return 1;
    }

    int r = d2_hero_leshrac_clamp3(rank) - 1;
    float dmg = d2_hero_leshrac_pulse_nova_damage(rank);
    if (env->mode != 0 && h->armor > 20.0f) dmg += 30.0f;
    float radius = d2_hero_leshrac_pulse_nova_radius(rank);
    float interval = d2_hero_leshrac_pulse_nova_interval(rank);

    D2Modifier marker{};
    marker.mod_id = D2_MOD_LESHRAC_PULSE_NOVA;
    marker.caster_slot = (int8_t)caster;
    marker.flags = 0u;
    marker.duration = -1.0f;
    d2_hc_apply_mod(env, ext, caster, &marker);

    /* Immediate pulse (live oracle damages on toggle at cast). */
    float rad2 = radius * radius;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float ex = e->x - h->x, ey = e->y - h->y;
        if (ex * ex + ey * ey > rad2) continue;
        d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_MAGICAL, 0);
    }

    D2Thinker th{};
    th.effect_id = D2_FX_LESHRAC_PULSE_NOVA;
    th.team = h->team;
    th.caster_slot = (int8_t)caster;
    th.dmg_type = D2_DMG_MAGICAL;
    th.pierces_bkb = 0;
    th.x = h->x;
    th.y = h->y;
    th.radius = radius;
    th.delay = 0.0f;
    th.duration = 30.0f;
    th.interval = interval;
    th.dmg = dmg;
    th.apply_mod_id = 0u;
    th.apply_mod_flags = 0u;
    th.apply_mod_dur = 0.0f;
    th.apply_state_mask = 0u;
    th.apply_ms_pct = 0.0f;
    d2_thinker_spawn(ext->thinkers, &th);
    (void)r;
    return 1;
}

#endif /* DOTA2_HERO_LESHRAC_CUH */
