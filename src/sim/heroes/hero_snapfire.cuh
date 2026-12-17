#ifndef DOTA2_HERO_SNAPFIRE_CUH
#define DOTA2_HERO_SNAPFIRE_CUH

#include "hero_common.cuh"

/*
 * Snapfire (npc_dota_hero_snapfire, hero_id = 128) - clean-room Patch 7.42:
 *   Q Scatterblast: 800 range, 3000u/s widening wave (250->400u wide),
 *       100/160/220/280 magical, -100% MS / -100 AS slow for 1s; point-blank
 *       (450u) adds +25% damage and +50% slow duration (1.5s),
 *       17/14/11/8s CD, 85/90/95/100 mana, 0.4s cast point.
 *   W Firesnap Cookie: 650 range ally/self hop 425u (0.484s), 300u impact
 *       radius, 60/130/200/270 magical + 1.0/1.4/1.8/2.2s stun,
 *       18/17/16/15s CD, 105 mana, 0.2s cast point.
 *   E Lil' Shredder: self buff 6s, +300 AS and +160/240/320/400 attack
 *       range, 5 attacks of 20/35/50/65 + 35% attack damage physical,
 *       each hit -0.5 armor for 5s, 21/18/15/12s CD, 70/80/90/100 mana.
 *   R Mortimer Kisses: 3000 range, 8 lobbed globs over 5.5s, 275u radius,
 *       180/250/320 magic impact damage each, 60/80/100/s burn in 0.5s
 *       ticks (30/40/50 per tick), 15/20/25% slow for 1s,
 *       120/110/100s CD, 125/150/175 mana, 0.5s cast point.
 */

#define D2_MOD_SNAPFIRE_SCATTERBLAST_SLOW   12801u
#define D2_MOD_SNAPFIRE_SCATTERBLAST        D2_MOD_SNAPFIRE_SCATTERBLAST_SLOW
#define D2_MOD_SNAPFIRE_FIRESNAP_COOKIE_STUN 12802u
#define D2_MOD_SNAPFIRE_FIRESNAP_COOKIE     D2_MOD_SNAPFIRE_FIRESNAP_COOKIE_STUN
#define D2_MOD_SNAPFIRE_COOKIE_STUN         D2_MOD_SNAPFIRE_FIRESNAP_COOKIE_STUN
#define D2_MOD_SNAPFIRE_LIL_SHREDDER        12803u
#define D2_MOD_SNAPFIRE_LIL_SHREDDER_BUFF   D2_MOD_SNAPFIRE_LIL_SHREDDER
#define D2_MOD_SNAPFIRE_LIL_SHREDDER_AS     D2_MOD_SNAPFIRE_LIL_SHREDDER
#define D2_MOD_SNAPFIRE_LIL_SHREDDER_ARMOR  12804u
#define D2_MOD_SNAPFIRE_LIL_SHREDDER_ARMOR_SHRED D2_MOD_SNAPFIRE_LIL_SHREDDER_ARMOR
#define D2_MOD_SNAPFIRE_MORTIMER_KISSES     12805u
#define D2_MOD_SNAPFIRE_MORTIMER_KISSES_BURN D2_MOD_SNAPFIRE_MORTIMER_KISSES
#define D2_MOD_SNAPFIRE_MORTIMER_SLOW       12806u
#define D2_MOD_SNAPFIRE_MAGMA_BURN_SLOW     D2_MOD_SNAPFIRE_MORTIMER_SLOW
#define D2_FX_SNAPFIRE_SCATTERBLAST         12811u
#define D2_FX_SNAPFIRE_MORTIMER_KISSES      12812u
#define D2_FX_SNAPFIRE_MORTIMER_BURN        12813u
#define D2_FX_SNAPFIRE_MORTIMER             D2_FX_SNAPFIRE_MORTIMER_KISSES

DOTA_HD int d2_hero_snapfire_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_snapfire_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

/* ---------------- Q Scatterblast ---------------- */
DOTA_HD float d2_hero_snapfire_scatterblast_damage(int rank) {
    static const float v[4] = { 100.0f, 160.0f, 220.0f, 280.0f };
    return v[d2_hero_snapfire_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_snapfire_scatterblast_cast_range(int rank) {
    (void)rank;
    return 800.0f;
}

DOTA_HD float d2_hero_snapfire_scatterblast_speed(int rank) {
    (void)rank;
    return 3000.0f;
}

DOTA_HD float d2_hero_snapfire_scatterblast_blast_width_initial(int rank) {
    (void)rank;
    return 250.0f;
}

DOTA_HD float d2_hero_snapfire_scatterblast_blast_width_end(int rank) {
    (void)rank;
    return 400.0f;
}

DOTA_HD float d2_hero_snapfire_scatterblast_slow_pct(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_snapfire_scatterblast_movement_slow_pct(int rank) {
    return d2_hero_snapfire_scatterblast_slow_pct(rank);
}

DOTA_HD float d2_hero_snapfire_scatterblast_attack_slow_pct(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_snapfire_scatterblast_attack_slow(int rank) {
    return d2_hero_snapfire_scatterblast_attack_slow_pct(rank) * 100.0f;
}

DOTA_HD float d2_hero_snapfire_scatterblast_duration(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_snapfire_scatterblast_debuff_duration(int rank) {
    return d2_hero_snapfire_scatterblast_duration(rank);
}

DOTA_HD float d2_hero_snapfire_scatterblast_slow_duration(int rank) {
    return d2_hero_snapfire_scatterblast_duration(rank);
}

DOTA_HD float d2_hero_snapfire_scatterblast_point_blank_range(int rank) {
    (void)rank;
    return 450.0f;
}

DOTA_HD float d2_hero_snapfire_scatterblast_point_blank_dmg_bonus_pct(int rank) {
    (void)rank;
    return 0.25f;
}

DOTA_HD float d2_hero_snapfire_scatterblast_point_blank_debuff_duration_pct(int rank) {
    (void)rank;
    return 0.50f;
}

DOTA_HD float d2_hero_snapfire_scatterblast_point_blank_damage_mult(int rank) {
    return 1.0f + d2_hero_snapfire_scatterblast_point_blank_dmg_bonus_pct(rank);
}

DOTA_HD float d2_hero_snapfire_scatterblast_point_blank_duration_mult(int rank) {
    return 1.0f + d2_hero_snapfire_scatterblast_point_blank_debuff_duration_pct(rank);
}

DOTA_HD float d2_hero_snapfire_scatterblast_damage_at_distance(int rank,
                                                               float dist) {
    float dmg = d2_hero_snapfire_scatterblast_damage(rank);
    if (dist >= 0.0f &&
        dist <= d2_hero_snapfire_scatterblast_point_blank_range(rank)) {
        dmg *= d2_hero_snapfire_scatterblast_point_blank_damage_mult(rank);
    }
    return dmg;
}

DOTA_HD float d2_hero_snapfire_scatterblast_slow_duration_at_distance(int rank,
                                                                       float dist) {
    float dur = d2_hero_snapfire_scatterblast_duration(rank);
    if (dist >= 0.0f &&
        dist <= d2_hero_snapfire_scatterblast_point_blank_range(rank)) {
        dur *= d2_hero_snapfire_scatterblast_point_blank_duration_mult(rank);
    }
    return dur;
}

/* ---------------- W Firesnap Cookie ---------------- */
DOTA_HD float d2_hero_snapfire_firesnap_cookie_damage(int rank) {
    static const float v[4] = { 60.0f, 130.0f, 200.0f, 270.0f };
    return v[d2_hero_snapfire_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_snapfire_firesnap_cookie_impact_damage(int rank) {
    return d2_hero_snapfire_firesnap_cookie_damage(rank);
}

DOTA_HD float d2_hero_snapfire_firesnap_cookie_stun_duration(int rank) {
    static const float v[4] = { 1.0f, 1.4f, 1.8f, 2.2f };
    return v[d2_hero_snapfire_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_snapfire_firesnap_cookie_radius(int rank) {
    (void)rank;
    return 300.0f;
}

DOTA_HD float d2_hero_snapfire_firesnap_cookie_impact_radius(int rank) {
    return d2_hero_snapfire_firesnap_cookie_radius(rank);
}

DOTA_HD float d2_hero_snapfire_firesnap_cookie_stun(int rank) {
    return d2_hero_snapfire_firesnap_cookie_stun_duration(rank);
}

DOTA_HD float d2_hero_snapfire_firesnap_cookie_cast_range(int rank) {
    (void)rank;
    return 650.0f;
}

DOTA_HD float d2_hero_snapfire_firesnap_cookie_jump_distance(int rank) {
    (void)rank;
    return 425.0f;
}

DOTA_HD float d2_hero_snapfire_firesnap_cookie_jump_horizontal_distance(int rank) {
    return d2_hero_snapfire_firesnap_cookie_jump_distance(rank);
}

DOTA_HD float d2_hero_snapfire_firesnap_cookie_jump_duration(int rank) {
    (void)rank;
    return 0.484f;
}

DOTA_HD float d2_hero_snapfire_firesnap_cookie_projectile_speed(int rank) {
    (void)rank;
    return 1200.0f;
}

/* ---------------- E Lil' Shredder ---------------- */
DOTA_HD float d2_hero_snapfire_lil_shredder_damage(int rank) {
    static const float v[4] = { 20.0f, 35.0f, 50.0f, 65.0f };
    return v[d2_hero_snapfire_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_snapfire_lil_shredder_damage_pct(int rank) {
    (void)rank;
    return 0.35f;
}

DOTA_HD float d2_hero_snapfire_lil_shredder_attack_damage(int rank,
                                                          float attack_dmg) {
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    return d2_hero_snapfire_lil_shredder_damage(rank) +
           d2_hero_snapfire_lil_shredder_damage_pct(rank) * attack_dmg;
}

DOTA_HD int d2_hero_snapfire_lil_shredder_buffed_attacks(int rank) {
    (void)rank;
    return 5;
}

DOTA_HD float d2_hero_snapfire_lil_shredder_duration(int rank) {
    (void)rank;
    return 6.0f;
}

DOTA_HD float d2_hero_snapfire_lil_shredder_attack_speed_bonus(int rank) {
    (void)rank;
    return 300.0f;
}

DOTA_HD float d2_hero_snapfire_lil_shredder_attack_range_bonus(int rank) {
    static const float v[4] = { 160.0f, 240.0f, 320.0f, 400.0f };
    return v[d2_hero_snapfire_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_snapfire_lil_shredder_armor_reduction_per_attack(int rank) {
    (void)rank;
    return 0.5f;
}

DOTA_HD float d2_hero_snapfire_lil_shredder_armor_duration(int rank) {
    (void)rank;
    return 5.0f;
}

DOTA_HD float d2_hero_snapfire_lil_shredder_base_attack_time(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD int d2_hero_snapfire_lil_shredder_apply_armor(D2EnvState *env,
                                                       D2HeroExtState *ext,
                                                       int caster, int target,
                                                       int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) return 0;
    int r = d2_hero_snapfire_clamp4(rank);
    D2Modifier m{};
    m.mod_id = D2_MOD_SNAPFIRE_LIL_SHREDDER_ARMOR;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
              D2_MOD_FLAG_STACK_REFRESH;
    m.duration = d2_hero_snapfire_lil_shredder_armor_duration(r);
    m.max_stacks = 20;
    m.delta_armor = -d2_hero_snapfire_lil_shredder_armor_reduction_per_attack(r);
    return d2_hc_apply_mod(env, ext, target, &m);
}

/* One Lil' Shredder attack: physical fixed+% attack damage and -0.5 armor. */
DOTA_HD int d2_hero_snapfire_lil_shredder_hit(D2EnvState *env,
                                              D2HeroExtState *ext,
                                              int caster, int target,
                                              int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) return 0;
    int r = d2_hero_snapfire_clamp4(rank);
    D2ModAggStats agg = d2_mod_aggregate(&ext->mods[caster]);
    float raw = d2_hero_snapfire_lil_shredder_attack_damage(
        r, h->base_dmg + agg.dmg);
    d2_hc_deal_hero_damage(env, ext, caster, target, raw,
                           D2_DMG_PHYSICAL, 0);
    if (t->alive) {
        d2_hero_snapfire_lil_shredder_apply_armor(env, ext, caster, target, r);
    }
    return 1;
}

DOTA_HD int d2_hero_snapfire_lil_shredder_attack_hit(D2EnvState *env,
                                                     D2HeroExtState *ext,
                                                     int caster, int target,
                                                     int rank) {
    return d2_hero_snapfire_lil_shredder_hit(env, ext, caster, target, rank);
}

DOTA_HD int d2_hero_snapfire_lil_shredder_attack(D2EnvState *env,
                                                 D2HeroExtState *ext,
                                                 int caster, int target,
                                                 int rank) {
    return d2_hero_snapfire_lil_shredder_hit(env, ext, caster, target, rank);
}

DOTA_HD float d2_hero_snapfire_lil_shredder_armor_shred_per_attack(int rank) {
    return d2_hero_snapfire_lil_shredder_armor_reduction_per_attack(rank);
}

/* ---------------- R Mortimer Kisses ---------------- */
DOTA_HD float d2_hero_snapfire_mortimer_kisses_damage_per_impact(int rank) {
    static const float v[3] = { 180.0f, 250.0f, 320.0f };
    return v[d2_hero_snapfire_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_impact_damage(int rank) {
    return d2_hero_snapfire_mortimer_kisses_damage_per_impact(rank);
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_burn_damage(int rank) {
    static const float v[3] = { 60.0f, 80.0f, 100.0f };
    return v[d2_hero_snapfire_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_burn_interval(int rank) {
    (void)rank;
    return 0.5f;
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_burn_tick_damage(int rank) {
    return d2_hero_snapfire_mortimer_kisses_burn_damage(rank) *
           d2_hero_snapfire_mortimer_kisses_burn_interval(rank);
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_impact_radius(int rank) {
    (void)rank;
    return 275.0f;
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_cast_range(int rank) {
    (void)rank;
    return 3000.0f;
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_min_range(int rank) {
    (void)rank;
    return 600.0f;
}

DOTA_HD int d2_hero_snapfire_mortimer_kisses_projectile_count(int rank) {
    (void)rank;
    return 8;
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_projectile_speed(int rank) {
    (void)rank;
    return 1300.0f;
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_duration(int rank) {
    (void)rank;
    return 5.5f;
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_impact_interval(int rank) {
    return d2_hero_snapfire_mortimer_kisses_duration(rank) /
           (float)d2_hero_snapfire_mortimer_kisses_projectile_count(rank);
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_min_lob_travel_time(int rank) {
    (void)rank;
    return 0.8f;
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_burn_ground_duration(int rank) {
    (void)rank;
    return 3.5f;
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_burn_linger_duration(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_move_slow_pct(int rank) {
    static const float v[3] = { 0.15f, 0.20f, 0.25f };
    return v[d2_hero_snapfire_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_slow_pct(int rank) {
    return d2_hero_snapfire_mortimer_kisses_move_slow_pct(rank);
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_radius(int rank) {
    return d2_hero_snapfire_mortimer_kisses_impact_radius(rank);
}

DOTA_HD float d2_hero_snapfire_mortimer_kisses_burn_dps(int rank) {
    return d2_hero_snapfire_mortimer_kisses_burn_damage(rank);
}

DOTA_HD int d2_hero_snapfire_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q: Scatterblast widening magical cone/wave + slow (point-blank bonus). */
        int r = d2_hero_snapfire_clamp4(rank);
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
        float range = d2_hero_snapfire_scatterblast_cast_range(r);
        if (dist > range && dist > 1e-4f) {
            px = h->x + dx / dist * range;
            py = h->y + dy / dist * range;
            dist = range;
        }
        float ux, uy;
        if (dist < 1e-4f) {
            ux = cosf(h->yaw);
            uy = sinf(h->yaw);
        } else {
            ux = (px - h->x) / dist;
            uy = (py - h->y) / dist;
        }
        float point_dist = dist;
        float raw = d2_hero_snapfire_scatterblast_damage_at_distance(r, point_dist);
        float slow_dur =
            d2_hero_snapfire_scatterblast_slow_duration_at_distance(r, point_dist);
        float width0 = d2_hero_snapfire_scatterblast_blast_width_initial(r);
        float width1 = d2_hero_snapfire_scatterblast_blast_width_end(r);

        D2LinearWave w{};
        w.effect_id = D2_FX_SNAPFIRE_SCATTERBLAST;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0u;
        w.x = h->x;
        w.y = h->y;
        w.vx = ux * d2_hero_snapfire_scatterblast_speed(r);
        w.vy = uy * d2_hero_snapfire_scatterblast_speed(r);
        w.start_radius = width0 * 0.5f;
        w.end_radius = width1 * 0.5f;
        w.max_dist = range;
        w.dmg = raw;
        w.apply_mod_id = D2_MOD_SNAPFIRE_SCATTERBLAST_SLOW;
        w.apply_mod_dur = slow_dur;
        w.apply_state_mask = 0u;
        w.apply_ms_pct = -d2_hero_snapfire_scatterblast_slow_pct(r);
        d2_wave_spawn(ext->waves, &w);

        /* Immediate slow representation (includes attack-speed slow). */
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                e->team == h->team) continue;
            float ex = e->x - h->x, ey = e->y - h->y;
            float along = ex * ux + ey * uy;
            float perp = fabsf(ex * (-uy) + ey * ux);
            if (along < 0.0f || along > range) continue;
            float frac = range > 1e-4f ? along / range : 1.0f;
            float half_w = 0.5f * (width0 + (width1 - width0) * frac);
            if (perp > half_w) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_SNAPFIRE_SCATTERBLAST_SLOW;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = d2_hero_snapfire_scatterblast_slow_duration_at_distance(
                r, along);
            m.delta_ms_pct = -d2_hero_snapfire_scatterblast_slow_pct(r);
            m.delta_as = -d2_hero_snapfire_scatterblast_attack_slow(r);
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Firesnap Cookie hop + AoE magic stun/nuke. */
        int r = d2_hero_snapfire_clamp4(rank);
        int recipient = caster;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f) {
            recipient = target_idx;
        }
        D2Hero *u = &env->heroes[recipient];
        float ox = u->x, oy = u->y;
        float dx, dy;
        if (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) {
            dx = tx - ox;
            dy = ty - oy;
        } else if (recipient != caster) {
            dx = h->x - ox;
            dy = h->y - oy;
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
        float jump = d2_hero_snapfire_firesnap_cookie_jump_distance(r);
        float land_x = ox + ux * jump;
        float land_y = oy + uy * jump;
        d2_hc_blink_to(env, map, recipient, land_x, land_y, jump);
        u = &env->heroes[recipient];
        float cx = u->x, cy = u->y;
        float radius = d2_hero_snapfire_firesnap_cookie_radius(r);
        float rad2 = radius * radius;
        float dmg = d2_hero_snapfire_firesnap_cookie_damage(r);
        float stun = d2_hero_snapfire_firesnap_cookie_stun_duration(r);
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - cx, ey = e->y - cy;
            if (ex * ex + ey * ey > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg,
                                   D2_DMG_MAGICAL, 0);
            if (!e->alive) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_SNAPFIRE_FIRESNAP_COOKIE_STUN;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = stun;
            m.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Lil' Shredder AS/range buff + attack helper. */
        int r = d2_hero_snapfire_clamp4(rank);
        int already = 0;
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            const D2Modifier *m = &ext->mods[caster].mods[i];
            if (m->active && m->mod_id == D2_MOD_SNAPFIRE_LIL_SHREDDER &&
                m->caster_slot == (int8_t)caster) {
                already = 1;
                break;
            }
        }
        int attacks = d2_hero_snapfire_lil_shredder_buffed_attacks(r);
        D2Modifier m{};
        m.mod_id = D2_MOD_SNAPFIRE_LIL_SHREDDER;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_snapfire_lil_shredder_duration(r);
        m.delta_as = d2_hero_snapfire_lil_shredder_attack_speed_bonus(r);
        m.stacks = 1;
        m.max_stacks = (uint8_t)attacks;
        d2_hc_apply_mod(env, ext, caster, &m);
        if (!already) {
            h->attack_range +=
                d2_hero_snapfire_lil_shredder_attack_range_bonus(r);
        }
        return 1;
    }

    /* slot == 3: Mortimer Kisses periodic long-range AoE magic + burn slow. */
    int r = d2_hero_snapfire_clamp3(rank);
    float px = tx, py = ty;
    if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            px = env->heroes[target_idx].x;
            py = env->heroes[target_idx].y;
        } else {
            px = h->x + cosf(h->yaw) * 1000.0f;
            py = h->y + sinf(h->yaw) * 1000.0f;
        }
    }
    float dx = px - h->x, dy = py - h->y;
    float dist = sqrtf(dx * dx + dy * dy);
    float range = d2_hero_snapfire_mortimer_kisses_cast_range(r);
    if (dist > range && dist > 1e-4f) {
        px = h->x + dx / dist * range;
        py = h->y + dy / dist * range;
    }
    float radius = d2_hero_snapfire_mortimer_kisses_impact_radius(r);
    float delay = d2_hero_snapfire_mortimer_kisses_min_lob_travel_time(r);
    float dur = d2_hero_snapfire_mortimer_kisses_duration(r);
    float slow = d2_hero_snapfire_mortimer_kisses_move_slow_pct(r);
    float slow_dur = d2_hero_snapfire_mortimer_kisses_burn_linger_duration(r);

    D2Modifier self{};
    self.mod_id = D2_MOD_SNAPFIRE_MORTIMER_KISSES;
    self.caster_slot = (int8_t)caster;
    self.flags = 0u;
    self.duration = dur;
    self.state_mask = D2_STATE_DISARMED;
    d2_hc_apply_mod(env, ext, caster, &self);

    D2Thinker impact{};
    impact.effect_id = D2_FX_SNAPFIRE_MORTIMER_KISSES;
    impact.team = h->team;
    impact.caster_slot = (int8_t)caster;
    impact.dmg_type = D2_DMG_MAGICAL;
    impact.pierces_bkb = 0u;
    impact.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                       D2_MOD_FLAG_DISPELLABLE);
    impact.x = px;
    impact.y = py;
    impact.radius = radius;
    impact.delay = delay;
    impact.duration = dur;
    impact.interval = d2_hero_snapfire_mortimer_kisses_impact_interval(r);
    impact.dmg = d2_hero_snapfire_mortimer_kisses_damage_per_impact(r);
    impact.apply_mod_id = D2_MOD_SNAPFIRE_MORTIMER_SLOW;
    impact.apply_mod_dur = slow_dur;
    impact.apply_state_mask = 0u;
    impact.apply_ms_pct = -slow;
    d2_thinker_spawn(ext->thinkers, &impact);

    D2Thinker burn{};
    burn.effect_id = D2_FX_SNAPFIRE_MORTIMER_BURN;
    burn.team = h->team;
    burn.caster_slot = (int8_t)caster;
    burn.dmg_type = D2_DMG_MAGICAL;
    burn.pierces_bkb = 0u;
    burn.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                     D2_MOD_FLAG_DISPELLABLE);
    burn.x = px;
    burn.y = py;
    burn.radius = radius;
    burn.delay = delay;
    burn.duration = dur;
    burn.interval = d2_hero_snapfire_mortimer_kisses_burn_interval(r);
    burn.dmg = d2_hero_snapfire_mortimer_kisses_burn_tick_damage(r);
    burn.apply_mod_id = D2_MOD_SNAPFIRE_MORTIMER_SLOW;
    burn.apply_mod_dur = slow_dur;
    burn.apply_state_mask = 0u;
    burn.apply_ms_pct = -slow;
    d2_thinker_spawn(ext->thinkers, &burn);
    return 1;
}

#endif /* DOTA2_HERO_SNAPFIRE_CUH */
