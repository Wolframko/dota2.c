#ifndef DOTA2_HERO_MARS_CUH
#define DOTA2_HERO_MARS_CUH

#include "hero_common.cuh"

/*
 * Mars (npc_dota_hero_mars, hero_id = 129) - clean-room Patch 7.42:
 *   Q Spear of Mars: 900/1000/1100/1200 range, 125u-wide magical linear
 *       wave at 1400u/s, 100/175/250/325 damage + 1.3/1.6/1.9/2.2s stun,
 *       14/13/12/11s CD, 90/100/110/120 mana, 0.25s cast point.
 *   W God's Rebuke: 140-degree cone, 500/525/550/575 radius, 160/200/240/280%
 *       physical crit of attack damage + 5/10/15/20 bonus vs heroes,
 *       150u knockback (0.3s) and 40% slow for 2.5s, 14/12/10/8s CD,
 *       90 mana, 0.2s cast point.
 *   E Bulwark: passive 40/50/60/70% front physical damage reduction,
 *       20/25/30/35% side reduction (140-degree front, 240-degree side),
 *       70% redirect chance within 900u; 18% MS penalty while toggled.
 *   R Arena of Blood: 400 cast range, 550u arena, 0.1s formation, 5.5s
 *       duration, 14 warriors, 1s spear-wall 80/170/260 magic damage and
 *       leash/root, 105/95/85s CD, 150/200/250 mana, 0.2s cast point.
 */

#define D2_MOD_MARS_SPEAR_IMPALE         12901u
#define D2_MOD_MARS_SPEAR_STUN           D2_MOD_MARS_SPEAR_IMPALE
#define D2_MOD_MARS_SPEAR                D2_MOD_MARS_SPEAR_IMPALE
#define D2_MOD_MARS_GODS_REBUKE_KNOCKBACK 12902u
#define D2_MOD_MARS_GODS_REBUKE_KB       D2_MOD_MARS_GODS_REBUKE_KNOCKBACK
#define D2_MOD_MARS_GODS_REBUKE_SLOW     12903u
#define D2_MOD_MARS_BULWARK              12904u
#define D2_MOD_MARS_ARENA_OF_BLOOD_LEASH 12905u
#define D2_MOD_MARS_ARENA_LEASH          D2_MOD_MARS_ARENA_OF_BLOOD_LEASH
#define D2_FX_MARS_SPEAR                 12911u
#define D2_FX_MARS_ARENA_OF_BLOOD        12912u
#define D2_FX_MARS_ARENA                 D2_FX_MARS_ARENA_OF_BLOOD

DOTA_HD int d2_hero_mars_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_mars_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

/* ---------------- Q Spear of Mars ---------------- */
DOTA_HD float d2_hero_mars_spear_damage(int rank) {
    static const float v[4] = { 100.0f, 175.0f, 250.0f, 325.0f };
    return v[d2_hero_mars_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_mars_spear_range(int rank) {
    static const float v[4] = { 900.0f, 1000.0f, 1100.0f, 1200.0f };
    return v[d2_hero_mars_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_mars_spear_speed(int rank) {
    (void)rank;
    return 1400.0f;
}

DOTA_HD float d2_hero_mars_spear_width(int rank) {
    (void)rank;
    return 125.0f;
}

DOTA_HD float d2_hero_mars_spear_stun_duration(int rank) {
    static const float v[4] = { 1.3f, 1.6f, 1.9f, 2.2f };
    return v[d2_hero_mars_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_mars_spear_stun(int rank) {
    return d2_hero_mars_spear_stun_duration(rank);
}

DOTA_HD float d2_hero_mars_spear_knockback_distance(int rank) {
    (void)rank;
    return 75.0f;
}

DOTA_HD float d2_hero_mars_spear_knockback_duration(int rank) {
    (void)rank;
    return 0.25f;
}

DOTA_HD int d2_hero_mars_spear_max_impale_targets(int rank) {
    (void)rank;
    return 1;
}

/* ---------------- W God's Rebuke ---------------- */
DOTA_HD float d2_hero_mars_gods_rebuke_crit_mult(int rank) {
    static const float v[4] = { 1.6f, 2.0f, 2.4f, 2.8f };
    return v[d2_hero_mars_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_mars_gods_rebuke_crit_pct(int rank) {
    return d2_hero_mars_gods_rebuke_crit_mult(rank) * 100.0f;
}

DOTA_HD float d2_hero_mars_gods_rebuke_bonus_vs_heroes(int rank) {
    static const float v[4] = { 5.0f, 10.0f, 15.0f, 20.0f };
    return v[d2_hero_mars_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_mars_gods_rebuke_bonus_hero_damage(int rank) {
    return d2_hero_mars_gods_rebuke_bonus_vs_heroes(rank);
}

DOTA_HD float d2_hero_mars_gods_rebuke_crit(int rank) {
    return d2_hero_mars_gods_rebuke_crit_mult(rank);
}

DOTA_HD float d2_hero_mars_gods_rebuke_radius(int rank) {
    static const float v[4] = { 500.0f, 525.0f, 550.0f, 575.0f };
    return v[d2_hero_mars_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_mars_gods_rebuke_cast_range(int rank) {
    return d2_hero_mars_gods_rebuke_radius(rank);
}

DOTA_HD float d2_hero_mars_gods_rebuke_angle(int rank) {
    (void)rank;
    return 140.0f;
}

DOTA_HD float d2_hero_mars_gods_rebuke_knockback_distance(int rank) {
    (void)rank;
    return 150.0f;
}

DOTA_HD float d2_hero_mars_gods_rebuke_knockback_duration(int rank) {
    (void)rank;
    return 0.3f;
}

DOTA_HD float d2_hero_mars_gods_rebuke_slow_pct(int rank) {
    (void)rank;
    return 0.40f;
}

DOTA_HD float d2_hero_mars_gods_rebuke_slow_duration(int rank) {
    (void)rank;
    return 2.5f;
}

DOTA_HD float d2_hero_mars_gods_rebuke_damage(int rank, float attack_dmg,
                                             int target_is_hero) {
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    float raw = attack_dmg * d2_hero_mars_gods_rebuke_crit_mult(rank);
    if (target_is_hero) raw += d2_hero_mars_gods_rebuke_bonus_vs_heroes(rank);
    return raw;
}

/* ---------------- E Bulwark ---------------- */
DOTA_HD float d2_hero_mars_bulwark_front_reduction(int rank) {
    static const float v[4] = { 0.40f, 0.50f, 0.60f, 0.70f };
    return v[d2_hero_mars_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_mars_bulwark_side_reduction(int rank) {
    static const float v[4] = { 0.20f, 0.25f, 0.30f, 0.35f };
    return v[d2_hero_mars_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_mars_bulwark_forward_angle(int rank) {
    (void)rank;
    return 140.0f;
}

DOTA_HD float d2_hero_mars_bulwark_side_angle(int rank) {
    (void)rank;
    return 240.0f;
}

DOTA_HD float d2_hero_mars_bulwark_redirect_chance(int rank) {
    (void)rank;
    return 0.70f;
}

DOTA_HD float d2_hero_mars_bulwark_redirect_range(int rank) {
    (void)rank;
    return 900.0f;
}

DOTA_HD float d2_hero_mars_bulwark_redirect_speed_penalty(int rank) {
    (void)rank;
    return 0.18f;
}

/* Fraction of physical damage blocked for a relative angle (radians). */
DOTA_HD float d2_hero_mars_bulwark_physical_damage_reduction(int rank,
                                                             float rel_angle) {
    while (rel_angle > 3.14159265358979323846f)
        rel_angle -= 6.28318530717958647692f;
    while (rel_angle < -3.14159265358979323846f)
        rel_angle += 6.28318530717958647692f;
    float a = fabsf(rel_angle);
    float half_front = d2_hero_mars_bulwark_forward_angle(rank) *
                       0.5f * 0.01745329251994329577f;
    float half_side = d2_hero_mars_bulwark_side_angle(rank) *
                      0.5f * 0.01745329251994329577f;
    if (a <= half_front) return d2_hero_mars_bulwark_front_reduction(rank);
    if (a <= half_side) return d2_hero_mars_bulwark_side_reduction(rank);
    return 0.0f;
}

DOTA_HD float d2_hero_mars_bulwark_mitigate(int rank, float incoming_dmg,
                                            float rel_angle) {
    if (incoming_dmg <= 0.0f) return 0.0f;
    float red = d2_hero_mars_bulwark_physical_damage_reduction(rank, rel_angle);
    return incoming_dmg * (1.0f - red);
}

DOTA_HD float d2_hero_mars_bulwark_damage_after(int rank, float incoming_dmg,
                                                float rel_angle) {
    return d2_hero_mars_bulwark_mitigate(rank, incoming_dmg, rel_angle);
}

DOTA_HD float d2_hero_mars_bulwark_damage_reduction(int rank,
                                                    float rel_angle) {
    return d2_hero_mars_bulwark_physical_damage_reduction(rank, rel_angle);
}

DOTA_HD float d2_hero_mars_bulwark_front_damage_reduction(int rank) {
    return d2_hero_mars_bulwark_front_reduction(rank);
}

DOTA_HD float d2_hero_mars_bulwark_side_damage_reduction(int rank) {
    return d2_hero_mars_bulwark_side_reduction(rank);
}

/* ---------------- R Arena of Blood ---------------- */
DOTA_HD float d2_hero_mars_arena_of_blood_damage(int rank) {
    static const float v[3] = { 80.0f, 170.0f, 260.0f };
    return v[d2_hero_mars_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_mars_arena_of_blood_spear_damage(int rank) {
    return d2_hero_mars_arena_of_blood_damage(rank);
}

DOTA_HD float d2_hero_mars_arena_of_blood_radius(int rank) {
    (void)rank;
    return 550.0f;
}

DOTA_HD float d2_hero_mars_arena_of_blood_width(int rank) {
    (void)rank;
    return 100.0f;
}

DOTA_HD float d2_hero_mars_arena_of_blood_duration(int rank) {
    (void)rank;
    return 5.5f;
}

DOTA_HD float d2_hero_mars_arena_of_blood_formation_time(int rank) {
    (void)rank;
    return 0.1f;
}

DOTA_HD float d2_hero_mars_arena_of_blood_interval(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_mars_arena_of_blood_spear_distance_from_wall(int rank) {
    (void)rank;
    return 160.0f;
}

DOTA_HD int d2_hero_mars_arena_of_blood_warrior_count(int rank) {
    (void)rank;
    return 14;
}

DOTA_HD float d2_hero_mars_arena_of_blood_cast_range(int rank) {
    (void)rank;
    return 400.0f;
}

DOTA_HD int d2_hero_mars_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q: Spear of Mars linear magical wave + stun. */
        int r = d2_hero_mars_clamp4(rank);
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
        float speed = d2_hero_mars_spear_speed(r);
        float width = d2_hero_mars_spear_width(r);
        D2LinearWave w{};
        w.effect_id = D2_FX_MARS_SPEAR;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0u;
        w.x = h->x;
        w.y = h->y;
        w.vx = ux * speed;
        w.vy = uy * speed;
        w.start_radius = width;
        w.end_radius = width;
        w.max_dist = d2_hero_mars_spear_range(r);
        w.dmg = d2_hero_mars_spear_damage(r);
        w.apply_mod_id = D2_MOD_MARS_SPEAR_IMPALE;
        w.apply_mod_dur = d2_hero_mars_spear_stun_duration(r);
        w.apply_state_mask = D2_STATE_STUNNED;
        w.apply_ms_pct = 0.0f;
        d2_wave_spawn(ext->waves, &w);
        return 1;
    }

    if (slot == 1) {
        /* W: God's Rebuke cone physical crit + hero bonus + knockback + slow. */
        int r = d2_hero_mars_clamp4(rank);
        float fx, fy;
        if (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) {
            fx = tx - h->x;
            fy = ty - h->y;
        } else if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                   env->heroes[target_idx].alive &&
                   env->heroes[target_idx].team != h->team) {
            fx = env->heroes[target_idx].x - h->x;
            fy = env->heroes[target_idx].y - h->y;
        } else {
            fx = cosf(h->yaw);
            fy = sinf(h->yaw);
        }
        float flen = sqrtf(fx * fx + fy * fy);
        if (flen < 1e-4f) {
            fx = cosf(h->yaw);
            fy = sinf(h->yaw);
            flen = 1.0f;
        }
        float fux = fx / flen, fuy = fy / flen;
        float radius = d2_hero_mars_gods_rebuke_radius(r);
        float rad2 = radius * radius;
        float half_angle = d2_hero_mars_gods_rebuke_angle(r) * 0.5f *
                           0.01745329251994329577f;
        float cos_half = cosf(half_angle);
        D2ModAggStats agg = d2_mod_aggregate(&ext->mods[caster]);
        float attack_dmg = h->base_dmg + agg.dmg;
        float kb_dist = d2_hero_mars_gods_rebuke_knockback_distance(r);
        float kb_dur = d2_hero_mars_gods_rebuke_knockback_duration(r);
        float slow_pct = d2_hero_mars_gods_rebuke_slow_pct(r);
        float slow_dur = d2_hero_mars_gods_rebuke_slow_duration(r);
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                e->team == h->team) continue;
            float ex = e->x - h->x, ey = e->y - h->y;
            float dist2 = ex * ex + ey * ey;
            if (dist2 > rad2) continue;
            float dist = sqrtf(dist2);
            if (dist > 1e-4f) {
                float dot = (ex * fux + ey * fuy) / dist;
                if (dot < cos_half) continue;
            }
            float raw = d2_hero_mars_gods_rebuke_damage(r, attack_dmg, 1);
            d2_hc_deal_hero_damage(env, ext, caster, i, raw,
                                   D2_DMG_PHYSICAL, 0);
            if (!e->alive) continue;
            D2Modifier kb{};
            kb.mod_id = D2_MOD_MARS_GODS_REBUKE_KNOCKBACK;
            kb.caster_slot = (int8_t)caster;
            kb.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            kb.duration = kb_dur;
            d2_hc_apply_mod(env, ext, i, &kb);
            D2Modifier slow{};
            slow.mod_id = D2_MOD_MARS_GODS_REBUKE_SLOW;
            slow.caster_slot = (int8_t)caster;
            slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            slow.duration = slow_dur;
            slow.delta_ms_pct = -slow_pct;
            d2_hc_apply_mod(env, ext, i, &slow);
            float kx = dist > 1e-4f ? ex / dist : fux;
            float ky = dist > 1e-4f ? ey / dist : fuy;
            float nx = e->x + kx * kb_dist;
            float ny = e->y + ky * kb_dist;
            if (map) d2_nav_find_nearest_walkable(map, nx, ny, &nx, &ny);
            e->x = nx;
            e->y = ny;
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Bulwark passive marker (front/side reduction via helper). */
        D2Modifier m{};
        m.mod_id = D2_MOD_MARS_BULWARK;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* slot == 3: Arena of Blood periodic AoE spear-wall thinker + leash. */
    int r = d2_hero_mars_clamp3(rank);
    float px = tx, py = ty;
    if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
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
    float cast_range = d2_hero_mars_arena_of_blood_cast_range(r);
    if (dist > cast_range && dist > 1e-4f) {
        px = h->x + dx / dist * cast_range;
        py = h->y + dy / dist * cast_range;
    }
    float radius = d2_hero_mars_arena_of_blood_radius(r);
    float dur = d2_hero_mars_arena_of_blood_duration(r);
    float interval = d2_hero_mars_arena_of_blood_interval(r);

    D2Thinker th{};
    th.effect_id = D2_FX_MARS_ARENA_OF_BLOOD;
    th.team = h->team;
    th.caster_slot = (int8_t)caster;
    th.dmg_type = D2_DMG_MAGICAL;
    th.pierces_bkb = 0u;
    th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                   D2_MOD_FLAG_DISPELLABLE);
    th.x = px;
    th.y = py;
    th.radius = radius;
    th.delay = d2_hero_mars_arena_of_blood_formation_time(r);
    th.duration = dur;
    th.interval = interval;
    th.dmg = d2_hero_mars_arena_of_blood_damage(r);
    th.apply_mod_id = D2_MOD_MARS_ARENA_OF_BLOOD_LEASH;
    th.apply_mod_dur = 0.5f;
    th.apply_state_mask = D2_STATE_ROOTED;
    th.apply_ms_pct = 0.0f;
    d2_thinker_spawn(ext->thinkers, &th);

    /* Immediate leash on enemies inside the arena at cast. */
    float rad2 = radius * radius;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f ||
            e->team == h->team) continue;
        float ex = e->x - px, ey = e->y - py;
        if (ex * ex + ey * ey > rad2) continue;
        D2Modifier leash{};
        leash.mod_id = D2_MOD_MARS_ARENA_OF_BLOOD_LEASH;
        leash.caster_slot = (int8_t)caster;
        leash.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        leash.duration = 0.5f;
        leash.state_mask = D2_STATE_ROOTED;
        d2_hc_apply_mod(env, ext, i, &leash);
    }
    return 1;
}

#endif /* DOTA2_HERO_MARS_CUH */
