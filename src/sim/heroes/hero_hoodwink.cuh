#ifndef DOTA2_HERO_HOODWINK_CUH
#define DOTA2_HERO_HOODWINK_CUH

#include "hero_common.cuh"

/*
 * Hoodwink (npc_dota_hero_hoodwink, hero_id = 123) - clean-room Patch 7.42:
 *   Q Acorn Shot: 675/700/725/750 range, 80% attack damage + 45/90/135/180
 *       physical, bounces 2/3/4/5 times within 525u, 100% slow for 0.3s,
 *       19/16/13/10s CD, 70/80/90/100 mana, 0.2s cast point.
 *   W Bushwhack: 1000 range point trap (1200u/s projectile), 275u radius,
 *       90/180/270/360 magical, 1.4/1.6/1.8/2.0s stun, 15/14/13/12s CD,
 *       90/100/110/120 mana, 0.2s cast point.
 *   E Scurry: 3.5/4/4.5/5s, +20/24/28/32% MS, evasion + 275 attack range,
 *       2 charges, 35 mana, 30/24/18/12s charge restore.
 *   R Sharpshooter: 3000 range, 125u-wide magical wave at 2200u/s,
 *       550/875/1200 damage, 30/40/50% slow for 5s + BREAK, 350u recoil,
 *       45s CD, 150/200/250 mana.
 */

#define D2_MOD_HOODWINK_ACORN_SHOT_SLOW  12301u
#define D2_MOD_HOODWINK_ACORN_SHOT       D2_MOD_HOODWINK_ACORN_SHOT_SLOW
#define D2_MOD_HOODWINK_BUSHWHACK        12302u
#define D2_MOD_HOODWINK_BUSHWHACK_STUN   D2_MOD_HOODWINK_BUSHWHACK
#define D2_MOD_HOODWINK_BUSHWHACK_TRAP   D2_MOD_HOODWINK_BUSHWHACK
#define D2_MOD_HOODWINK_SCURRY           12303u
#define D2_MOD_HOODWINK_SCURRY_ACTIVE    D2_MOD_HOODWINK_SCURRY
#define D2_MOD_HOODWINK_SCURRY_BUFF      D2_MOD_HOODWINK_SCURRY
#define D2_MOD_HOODWINK_SHARPSHOOTER     12304u
#define D2_MOD_HOODWINK_SHARPSHOOTER_DEBUFF D2_MOD_HOODWINK_SHARPSHOOTER
#define D2_MOD_HOODWINK_SHARPSHOOTER_BREAK  D2_MOD_HOODWINK_SHARPSHOOTER
#define D2_FX_HOODWINK_BUSHWHACK         12311u
#define D2_FX_HOODWINK_BUSHWHACK_TRAP    D2_FX_HOODWINK_BUSHWHACK
#define D2_FX_HOODWINK_SHARPSHOOTER      12312u

DOTA_HD int d2_hero_hoodwink_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_hoodwink_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD int d2_hero_hoodwink_pick_enemy(D2EnvState *env, int caster,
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

/* ---------------- Q Acorn Shot ---------------- */
DOTA_HD float d2_hero_hoodwink_acorn_shot_bonus_damage(int rank) {
    static const float v[4] = { 45.0f, 90.0f, 135.0f, 180.0f };
    return v[d2_hero_hoodwink_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_hoodwink_acorn_shot_acorn_damage(int rank) {
    return d2_hero_hoodwink_acorn_shot_bonus_damage(rank);
}

DOTA_HD float d2_hero_hoodwink_acorn_shot_base_damage_pct(int rank) {
    (void)rank;
    return 0.80f;
}

DOTA_HD float d2_hero_hoodwink_acorn_shot_damage(int rank, float attack_dmg) {
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    return d2_hero_hoodwink_acorn_shot_bonus_damage(rank) +
           d2_hero_hoodwink_acorn_shot_base_damage_pct(rank) * attack_dmg;
}

DOTA_HD int d2_hero_hoodwink_acorn_shot_bounces(int rank) {
    static const int v[4] = { 2, 3, 4, 5 };
    return v[d2_hero_hoodwink_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_hoodwink_acorn_shot_bounce_count(int rank) {
    return d2_hero_hoodwink_acorn_shot_bounces(rank);
}

DOTA_HD float d2_hero_hoodwink_acorn_shot_bounce_range(int rank) {
    (void)rank;
    return 525.0f;
}

DOTA_HD float d2_hero_hoodwink_acorn_shot_cast_range(int rank) {
    static const float v[4] = { 675.0f, 700.0f, 725.0f, 750.0f };
    return v[d2_hero_hoodwink_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_hoodwink_acorn_shot_projectile_speed(int rank) {
    (void)rank;
    return 2200.0f;
}

DOTA_HD float d2_hero_hoodwink_acorn_shot_slow_pct(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_hoodwink_acorn_shot_slow_duration(int rank) {
    (void)rank;
    return 0.3f;
}

/* ---------------- W Bushwhack ---------------- */
DOTA_HD float d2_hero_hoodwink_bushwhack_damage(int rank) {
    static const float v[4] = { 90.0f, 180.0f, 270.0f, 360.0f };
    return v[d2_hero_hoodwink_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_hoodwink_bushwhack_total_damage(int rank) {
    return d2_hero_hoodwink_bushwhack_damage(rank);
}

DOTA_HD float d2_hero_hoodwink_bushwhack_radius(int rank) {
    (void)rank;
    return 275.0f;
}

DOTA_HD float d2_hero_hoodwink_bushwhack_stun_duration(int rank) {
    static const float v[4] = { 1.4f, 1.6f, 1.8f, 2.0f };
    return v[d2_hero_hoodwink_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_hoodwink_bushwhack_cast_range(int rank) {
    (void)rank;
    return 1000.0f;
}

DOTA_HD float d2_hero_hoodwink_bushwhack_projectile_speed(int rank) {
    (void)rank;
    return 1200.0f;
}

/* ---------------- E Scurry ---------------- */
DOTA_HD float d2_hero_hoodwink_scurry_ms_pct(int rank) {
    static const float v[4] = { 0.20f, 0.24f, 0.28f, 0.32f };
    return v[d2_hero_hoodwink_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_hoodwink_scurry_duration(int rank) {
    static const float v[4] = { 3.5f, 4.0f, 4.5f, 5.0f };
    return v[d2_hero_hoodwink_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_hoodwink_scurry_evasion(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_hoodwink_scurry_evasion_multiplier(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_hoodwink_scurry_radius(int rank) {
    (void)rank;
    return 275.0f;
}

DOTA_HD float d2_hero_hoodwink_scurry_attack_range_bonus(int rank) {
    return d2_hero_hoodwink_scurry_radius(rank);
}

DOTA_HD float d2_hero_hoodwink_scurry_bonus_attack_range(int rank) {
    return d2_hero_hoodwink_scurry_attack_range_bonus(rank);
}

DOTA_HD int d2_hero_hoodwink_scurry_charges(int rank) {
    (void)rank;
    return 2;
}

/* ---------------- R Sharpshooter ---------------- */
DOTA_HD float d2_hero_hoodwink_sharpshooter_damage(int rank) {
    static const float v[3] = { 550.0f, 875.0f, 1200.0f };
    return v[d2_hero_hoodwink_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_hoodwink_sharpshooter_max_damage(int rank) {
    return d2_hero_hoodwink_sharpshooter_damage(rank);
}

DOTA_HD float d2_hero_hoodwink_sharpshooter_range(int rank) {
    (void)rank;
    return 3000.0f;
}

DOTA_HD float d2_hero_hoodwink_sharpshooter_arrow_range(int rank) {
    return d2_hero_hoodwink_sharpshooter_range(rank);
}

DOTA_HD float d2_hero_hoodwink_sharpshooter_misfire_time(int rank) {
    (void)rank;
    return 5.0f;
}

DOTA_HD float d2_hero_hoodwink_sharpshooter_arrow_speed(int rank) {
    (void)rank;
    return 2200.0f;
}

DOTA_HD float d2_hero_hoodwink_sharpshooter_arrow_width(int rank) {
    (void)rank;
    return 125.0f;
}

DOTA_HD float d2_hero_hoodwink_sharpshooter_slow_pct(int rank) {
    static const float v[3] = { 0.30f, 0.40f, 0.50f };
    return v[d2_hero_hoodwink_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_hoodwink_sharpshooter_slow_duration(int rank) {
    (void)rank;
    return 5.0f;
}

DOTA_HD float d2_hero_hoodwink_sharpshooter_recoil_distance(int rank) {
    (void)rank;
    return 350.0f;
}

DOTA_HD float d2_hero_hoodwink_sharpshooter_recoil_duration(int rank) {
    (void)rank;
    return 0.4f;
}

DOTA_HD float d2_hero_hoodwink_sharpshooter_max_charge_time(int rank) {
    (void)rank;
    return 3.0f;
}

DOTA_HD int d2_hero_hoodwink_cast(D2EnvState *env, D2HeroExtState *ext,
                                  const D2MapData *map, int caster,
                                  int slot, float tx, float ty,
                                  int target_idx) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Acorn Shot bouncing physical attack + bonus damage + slow. */
        int r = d2_hero_hoodwink_clamp4(rank);
        int primary = d2_hero_hoodwink_pick_enemy(
            env, caster, target_idx, tx, ty,
            d2_hero_hoodwink_acorn_shot_cast_range(r));
        if (primary < 0) return 0;
        D2ModAggStats agg = d2_mod_aggregate(&ext->mods[caster]);
        float attack_dmg = h->base_dmg + agg.dmg;
        float raw = d2_hero_hoodwink_acorn_shot_damage(r, attack_dmg);
        float slow = d2_hero_hoodwink_acorn_shot_slow_pct(r);
        float slow_dur = d2_hero_hoodwink_acorn_shot_slow_duration(r);
        int bounces = d2_hero_hoodwink_acorn_shot_bounces(r);
        float br = d2_hero_hoodwink_acorn_shot_bounce_range(r);
        uint32_t visited = 0u;
        int cur = primary;
        for (int hit = 0; hit <= bounces; ++hit) {
            if (cur < 0) break;
            visited |= (1u << (uint32_t)cur);
            D2Hero *t = &env->heroes[cur];
            d2_hc_deal_hero_damage(env, ext, caster, cur, raw,
                                   D2_DMG_PHYSICAL, 0);
            if (t->alive) {
                D2Modifier m{};
                m.mod_id = D2_MOD_HOODWINK_ACORN_SHOT_SLOW;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = slow_dur;
                m.delta_ms_pct = -slow;
                d2_hc_apply_mod(env, ext, cur, &m);
            }
            if (hit >= bounces) break;
            int next = -1;
            float best_d2 = br * br;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (visited & (1u << (uint32_t)i)) continue;
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - t->x, dy = e->y - t->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best_d2) {
                    best_d2 = d2;
                    next = i;
                }
            }
            cur = next;
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Bushwhack point AoE magical nuke + stun thinker. */
        int r = d2_hero_hoodwink_clamp4(rank);
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x + cosf(h->yaw) * 500.0f;
                py = h->y + sinf(h->yaw) * 500.0f;
            }
        }
        float dx = px - h->x, dy = py - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float range = d2_hero_hoodwink_bushwhack_cast_range(r);
        if (dist > range && dist > 1e-4f) {
            px = h->x + dx / dist * range;
            py = h->y + dy / dist * range;
            dist = range;
        }
        D2Thinker th{};
        th.effect_id = D2_FX_HOODWINK_BUSHWHACK;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0u;
        th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                       D2_MOD_FLAG_DISPELLABLE);
        th.x = px;
        th.y = py;
        th.radius = d2_hero_hoodwink_bushwhack_radius(r);
        th.delay = dist / d2_hero_hoodwink_bushwhack_projectile_speed(r);
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = d2_hero_hoodwink_bushwhack_damage(r);
        th.apply_mod_id = D2_MOD_HOODWINK_BUSHWHACK;
        th.apply_mod_dur = d2_hero_hoodwink_bushwhack_stun_duration(r);
        th.apply_state_mask = D2_STATE_STUNNED;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    if (slot == 2) {
        /* E: Scurry movement speed, evasion, phased + attack range buff. */
        int r = d2_hero_hoodwink_clamp4(rank);
        int already = 0;
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            const D2Modifier *m = &ext->mods[caster].mods[i];
            if (m->active && m->mod_id == D2_MOD_HOODWINK_SCURRY &&
                m->caster_slot == (int8_t)caster) {
                already = 1;
                break;
            }
        }
        D2Modifier m{};
        m.mod_id = D2_MOD_HOODWINK_SCURRY;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_hoodwink_scurry_duration(r);
        m.delta_ms_pct = d2_hero_hoodwink_scurry_ms_pct(r);
        m.delta_evasion = d2_hero_hoodwink_scurry_evasion(r);
        m.state_mask = D2_STATE_PHASED;
        d2_hc_apply_mod(env, ext, caster, &m);
        if (!already) {
            h->attack_range += d2_hero_hoodwink_scurry_attack_range_bonus(r);
        }
        return 1;
    }

    /* slot == 3: Sharpshooter long-range magical linear wave + BREAK + slow. */
    int r = d2_hero_hoodwink_clamp3(rank);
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
    float ox = h->x, oy = h->y;
    float speed = d2_hero_hoodwink_sharpshooter_arrow_speed(r);
    D2LinearWave w{};
    w.effect_id = D2_FX_HOODWINK_SHARPSHOOTER;
    w.team = h->team;
    w.caster_slot = (int8_t)caster;
    w.dmg_type = D2_DMG_MAGICAL;
    w.pierces_bkb = 0u;
    w.x = ox;
    w.y = oy;
    w.vx = ux * speed;
    w.vy = uy * speed;
    w.start_radius = d2_hero_hoodwink_sharpshooter_arrow_width(r);
    w.end_radius = w.start_radius;
    w.max_dist = d2_hero_hoodwink_sharpshooter_range(r);
    w.dmg = d2_hero_hoodwink_sharpshooter_damage(r);
    w.apply_mod_id = D2_MOD_HOODWINK_SHARPSHOOTER;
    w.apply_mod_dur = d2_hero_hoodwink_sharpshooter_slow_duration(r);
    w.apply_state_mask = D2_STATE_BROKEN;
    w.apply_ms_pct = -d2_hero_hoodwink_sharpshooter_slow_pct(r);
    d2_wave_spawn(ext->waves, &w);

    float recoil = d2_hero_hoodwink_sharpshooter_recoil_distance(r);
    float rx = ox - ux * recoil;
    float ry = oy - uy * recoil;
    d2_hc_blink_to(env, map, caster, rx, ry, recoil);
    return 1;
}

#endif /* DOTA2_HERO_HOODWINK_CUH */
