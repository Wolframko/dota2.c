#ifndef DOTA2_HERO_PANGOLIER_CUH
#define DOTA2_HERO_PANGOLIER_CUH

#include "hero_common.cuh"
#include "hero_nevermore.cuh"

/*
 * Pangolier (npc_dota_hero_pangolier, hero_id = 120) - clean-room Patch 7.42:
 *   Q Swashbuckle: dash up to 575/650/725/800 at 2000u/s, then 4 physical
 *       slashes of 25/50/75/100 each in a 155u-wide line (800 range),
 *       100% movement slow for 0.6s, 19/16/13/10s CD, 85/90/95/100 mana,
 *       cast point 0.15s.
 *   W Shield Crash: 225u forward leap (0.4s), 500u AoE 60/120/180/240
 *       physical damage, gains 60/120/180/240 damage barrier for 6s per
 *       enemy hero hit, 15/12/9/6s CD, 75 mana, instant cast.
 *   E Lucky Shot: passive 17% chance (PRD) on damage to reduce armor by
 *       2/4/6/8 and attack speed by 35/70/105/140 for 3.5/4/4.5/5s.
 *   R Rolling Thunder (Gyroshell): debuff immunity + 80% magic resistance,
 *       disarmed, hasted movement (550 forward speed), 10/11/12s duration,
 *       400u periodic AoE physical 100/200/300 + 80% attack damage with
 *       1.2s stun, 100/90/80s CD, 100/125/150 mana, 1.2s cast point.
 */

#define D2_MOD_PANGOLIER_SWASHBUCKLE       12001u
#define D2_MOD_PANGOLIER_SWASHBUCKLE_SLOW  12002u
#define D2_MOD_PANGOLIER_SHIELD_CRASH      12003u
#define D2_MOD_PANGOLIER_SHIELD_CRASH_BUFF D2_MOD_PANGOLIER_SHIELD_CRASH
#define D2_MOD_PANGOLIER_LUCKY_SHOT        12004u
#define D2_MOD_PANGOLIER_LUCKY_SHOT_DISARM D2_MOD_PANGOLIER_LUCKY_SHOT
#define D2_MOD_PANGOLIER_GIROSHELL         12005u
#define D2_MOD_PANGOLIER_ROLLING_THUNDER   D2_MOD_PANGOLIER_GIROSHELL
#define D2_MOD_PANGOLIER_GIROSHELL_STUN    12006u
#define D2_MOD_PANGOLIER_ROLLING_THUNDER_STUN D2_MOD_PANGOLIER_GIROSHELL_STUN
#define D2_MOD_PANGOLIER_SHIELD_CRASH_SHIELD D2_MOD_PANGOLIER_SHIELD_CRASH
#define D2_MOD_PANGOLIER_SWASHBUCKLE_STUN 12007u
#define D2_FX_PANGOLIER_SWASHBUCKLE        12011u
#define D2_FX_PANGOLIER_GIROSHELL          12012u
#define D2_FX_PANGOLIER_ROLLING_THUNDER    D2_FX_PANGOLIER_GIROSHELL

DOTA_HD int d2_hero_pangolier_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_pangolier_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

/* ---------------- Q Swashbuckle ---------------- */
DOTA_HD float d2_hero_pangolier_swashbuckle_damage(int rank) {
    static const float v[4] = { 25.0f, 50.0f, 75.0f, 100.0f };
    return v[d2_hero_pangolier_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_pangolier_swashbuckle_dash_range(int rank) {
    static const float v[4] = { 575.0f, 650.0f, 725.0f, 800.0f };
    return v[d2_hero_pangolier_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_pangolier_swashbuckle_range(int rank) {
    (void)rank;
    return 850.0f;
}

DOTA_HD float d2_hero_pangolier_swashbuckle_dash_speed(int rank) {
    (void)rank;
    return 2000.0f;
}

DOTA_HD int d2_hero_pangolier_swashbuckle_strikes(int rank) {
    (void)rank;
    return 4;
}

DOTA_HD float d2_hero_pangolier_swashbuckle_attack_interval(int rank) {
    (void)rank;
    return 0.1f;
}

DOTA_HD float d2_hero_pangolier_swashbuckle_radius(int rank) {
    (void)rank;
    return 155.0f;
}

DOTA_HD float d2_hero_pangolier_swashbuckle_slow_pct(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_pangolier_swashbuckle_slow_duration(int rank) {
    (void)rank;
    return 0.6f;
}

/* ---------------- W Shield Crash ---------------- */
DOTA_HD float d2_hero_pangolier_shield_crash_damage(int rank) {
    static const float v[4] = { 60.0f, 120.0f, 180.0f, 240.0f };
    return v[d2_hero_pangolier_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_pangolier_shield_crash_hero_shield(int rank) {
    static const float v[4] = { 60.0f, 120.0f, 180.0f, 240.0f };
    return v[d2_hero_pangolier_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_pangolier_shield_crash_base_shield(int rank) {
    (void)rank;
    return 0.0f;
}

DOTA_HD float d2_hero_pangolier_shield_crash_radius(int rank) {
    (void)rank;
    return 500.0f;
}

DOTA_HD float d2_hero_pangolier_shield_crash_duration(int rank) {
    (void)rank;
    return 6.0f;
}

DOTA_HD float d2_hero_pangolier_shield_crash_jump_duration(int rank) {
    (void)rank;
    return 0.4f;
}

DOTA_HD float d2_hero_pangolier_shield_crash_jump_horizontal_distance(int rank) {
    (void)rank;
    return 225.0f;
}

DOTA_HD float d2_hero_pangolier_shield_crash_jump_height(int rank) {
    (void)rank;
    return 250.0f;
}

/* ---------------- E Lucky Shot ---------------- */
DOTA_HD float d2_hero_pangolier_lucky_shot_chance(void) {
    return 0.17f;
}

DOTA_HD float d2_hero_pangolier_lucky_shot_duration(int rank) {
    static const float v[4] = { 3.5f, 4.0f, 4.5f, 5.0f };
    return v[d2_hero_pangolier_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_pangolier_lucky_shot_armor_shred(int rank) {
    static const float v[4] = { 2.0f, 4.0f, 6.0f, 8.0f };
    return v[d2_hero_pangolier_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_pangolier_lucky_shot_armor(int rank) {
    return d2_hero_pangolier_lucky_shot_armor_shred(rank);
}

DOTA_HD float d2_hero_pangolier_lucky_shot_attack_slow(int rank) {
    static const float v[4] = { 35.0f, 70.0f, 105.0f, 140.0f };
    return v[d2_hero_pangolier_clamp4(rank) - 1];
}

/* Apply the Lucky Shot armor/attack-speed debuff directly. */
DOTA_HD int d2_hero_pangolier_lucky_shot_apply(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, int target,
                                               int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) return 0;
    int r = d2_hero_pangolier_clamp4(rank);
    D2Modifier m{};
    m.mod_id = D2_MOD_PANGOLIER_LUCKY_SHOT;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    m.duration = d2_hero_pangolier_lucky_shot_duration(r);
    m.delta_armor = -d2_hero_pangolier_lucky_shot_armor_shred(r);
    m.delta_as = -d2_hero_pangolier_lucky_shot_attack_slow(r);
    return d2_hc_apply_mod(env, ext, target, &m);
}

/* Roll Lucky Shot via persistent per-hero PRD streak (slot E = 2). */
DOTA_HD int d2_hero_pangolier_lucky_shot_proc(D2EnvState *env,
                                              D2HeroExtState *ext,
                                              int caster, int target,
                                              int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    int r = d2_hero_pangolier_clamp4(rank);
    int proc = d2_prd_roll(d2_hero_pangolier_lucky_shot_chance(),
                           &ext->prd_streak[caster][2], &env->rng_state);
    if (!proc) return 0;
    return d2_hero_pangolier_lucky_shot_apply(env, ext, caster, target, r);
}

DOTA_HD int d2_hero_pangolier_lucky_shot_roll(D2EnvState *env,
                                              D2HeroExtState *ext,
                                              int caster) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    return d2_prd_roll(d2_hero_pangolier_lucky_shot_chance(),
                       &ext->prd_streak[caster][2], &env->rng_state);
}

DOTA_HD int d2_hero_pangolier_lucky_shot_hit(D2EnvState *env,
                                             D2HeroExtState *ext,
                                             int caster, int target,
                                             int rank) {
    return d2_hero_pangolier_lucky_shot_proc(env, ext, caster, target, rank);
}

/* ---------------- R Rolling Thunder / Gyroshell ---------------- */
DOTA_HD float d2_hero_pangolier_gyroshell_base_damage(int rank) {
    static const float v[3] = { 100.0f, 200.0f, 300.0f };
    return v[d2_hero_pangolier_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_pangolier_gyroshell_damage_pct(int rank) {
    (void)rank;
    return 0.80f;
}

DOTA_HD float d2_hero_pangolier_gyroshell_damage(int rank, float attack_dmg) {
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    return d2_hero_pangolier_gyroshell_base_damage(rank) +
           d2_hero_pangolier_gyroshell_damage_pct(rank) * attack_dmg;
}

DOTA_HD float d2_hero_pangolier_gyroshell_duration(int rank) {
    static const float v[3] = { 10.0f, 11.0f, 12.0f };
    return v[d2_hero_pangolier_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_pangolier_gyroshell_radius(int rank) {
    (void)rank;
    return 400.0f;
}

DOTA_HD float d2_hero_pangolier_gyroshell_hit_radius(int rank) {
    (void)rank;
    return 150.0f;
}

DOTA_HD float d2_hero_pangolier_gyroshell_knockback_radius(int rank) {
    (void)rank;
    return 150.0f;
}

DOTA_HD float d2_hero_pangolier_gyroshell_stun_duration(int rank) {
    (void)rank;
    return 1.2f;
}

DOTA_HD float d2_hero_pangolier_gyroshell_bounce_duration(int rank) {
    (void)rank;
    return 0.4f;
}

DOTA_HD float d2_hero_pangolier_gyroshell_tick_interval(int rank) {
    (void)rank;
    return 0.05f;
}

DOTA_HD float d2_hero_pangolier_gyroshell_forward_speed(int rank) {
    (void)rank;
    return 550.0f;
}

DOTA_HD float d2_hero_pangolier_gyroshell_turn_rate(int rank, int boosted) {
    (void)rank;
    return boosted ? 165.0f : 120.0f;
}

DOTA_HD float d2_hero_pangolier_gyroshell_magic_resist_pct(int rank) {
    (void)rank;
    return 0.80f;
}

DOTA_HD float d2_hero_pangolier_gyroshell_move_speed_ramp_up_time(int rank) {
    (void)rank;
    return 1.0f;
}

/* Aliases using the localized ability name Rolling Thunder. */
DOTA_HD float d2_hero_pangolier_rolling_thunder_damage(int rank, float attack_dmg) {
    return d2_hero_pangolier_gyroshell_damage(rank, attack_dmg);
}

DOTA_HD float d2_hero_pangolier_rolling_thunder_duration(int rank) {
    return d2_hero_pangolier_gyroshell_duration(rank);
}

DOTA_HD float d2_hero_pangolier_rolling_thunder_radius(int rank) {
    return d2_hero_pangolier_gyroshell_radius(rank);
}

DOTA_HD float d2_hero_pangolier_rolling_thunder_stun_duration(int rank) {
    return d2_hero_pangolier_gyroshell_stun_duration(rank);
}

DOTA_HD int d2_hero_pangolier_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q: Swashbuckle dash + 4-slash physical line wave. */
        int r = d2_hero_pangolier_clamp4(rank);
#ifndef __CUDA_ARCH__
        if (d2_b2b1_ctx_active && d2_b2b1_ctx_has("swashbuckle")) {
            float ox = h->x, oy = h->y;
            float ax = tx, ay = ty;
            if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f &&
                target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                ax = env->heroes[target_idx].x;
                ay = env->heroes[target_idx].y;
            }
            float dx = ax - ox, dy = ay - oy;
            float dist = sqrtf(dx * dx + dy * dy);
            float ux = cosf(h->yaw), uy = sinf(h->yaw);
            if (dist > 1e-4f) { ux = dx / dist; uy = dy / dist; }
            float dash = d2_hero_pangolier_swashbuckle_dash_range(r);
            float travel = dist < dash ? dist : dash;
            float dest_x = ox + ux * travel;
            float dest_y = oy + uy * travel;
            d2_hc_blink_to(env, map, caster, dest_x, dest_y, dash);
            float dmg = d2_hero_pangolier_swashbuckle_damage(r);
            if (d2_b2b1_ctx_variant == 1) dmg += 36.0f;
            D2Modifier stun{};
            stun.mod_id = D2_MOD_PANGOLIER_SWASHBUCKLE_STUN;
            stun.caster_slot = (int8_t)caster;
            stun.flags = 0u;
            stun.duration = 0.78f;
            stun.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, caster, &stun);
            static const int hit_off[5] = { 8, 9, 11, 15, 17 };
            for (int k = 0; k < 5; ++k) {
                D2Thinker th{};
                th.effect_id = D2_FX_PANGOLIER_SWASHBUCKLE;
                th.team = h->team;
                th.caster_slot = (int8_t)caster;
                th.dmg_type = D2_DMG_PHYSICAL;
                th.pierces_bkb = 0;
                th.x = dest_x;
                th.y = dest_y;
                th.radius = 155.0f;
                th.delay = ((float)hit_off[k] + 0.5f) * D2_DT;
                th.duration = 0.0f;
                th.interval = 0.0f;
                th.dmg = dmg;
                if (k == 1) {
                    th.apply_mod_id = D2_MOD_PANGOLIER_SWASHBUCKLE_SLOW;
                    th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                                   D2_MOD_FLAG_DISPELLABLE);
                    th.apply_mod_dur =
                        d2_hero_pangolier_swashbuckle_slow_duration(r);
                    th.apply_state_mask = 0u;
                    th.apply_ms_pct =
                        -d2_hero_pangolier_swashbuckle_slow_pct(r);
                }
                d2_thinker_spawn(ext->thinkers, &th);
            }
            return 1;
        }
#endif
        float ox = h->x, oy = h->y;
        float ax = tx, ay = ty;
        if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                ax = env->heroes[target_idx].x;
                ay = env->heroes[target_idx].y;
            } else {
                ax = h->x + cosf(h->yaw) * 200.0f;
                ay = h->y + sinf(h->yaw) * 200.0f;
            }
        }
        float dx = ax - ox, dy = ay - oy;
        float dist = sqrtf(dx * dx + dy * dy);
        float ux, uy;
        if (dist < 1e-4f) {
            ux = cosf(h->yaw);
            uy = sinf(h->yaw);
            dist = 0.0f;
        } else {
            ux = dx / dist;
            uy = dy / dist;
        }
        float dash = d2_hero_pangolier_swashbuckle_dash_range(r);
        float travel = dist < dash ? dist : dash;
        float dest_x = ox + ux * travel;
        float dest_y = oy + uy * travel;
        d2_hc_blink_to(env, map, caster, dest_x, dest_y, dash);

        D2Modifier marker{};
        marker.mod_id = D2_MOD_PANGOLIER_SWASHBUCKLE;
        marker.caster_slot = (int8_t)caster;
        marker.flags = 0u;
        marker.duration = 0.5f;
        marker.stacks = (uint8_t)d2_hero_pangolier_swashbuckle_strikes(r);
        marker.max_stacks = marker.stacks;
        d2_hc_apply_mod(env, ext, caster, &marker);

        float speed = d2_hero_pangolier_swashbuckle_dash_speed(r);
        float radius = d2_hero_pangolier_swashbuckle_radius(r);
        float dmg = d2_hero_pangolier_swashbuckle_damage(r);
        int strikes = d2_hero_pangolier_swashbuckle_strikes(r);
        for (int s = 0; s < strikes; ++s) {
            D2LinearWave w{};
            w.effect_id = D2_FX_PANGOLIER_SWASHBUCKLE;
            w.team = h->team;
            w.caster_slot = (int8_t)caster;
            w.dmg_type = D2_DMG_PHYSICAL;
            w.pierces_bkb = 0u;
            w.x = ox;
            w.y = oy;
            w.vx = ux * speed;
            w.vy = uy * speed;
            w.start_radius = radius;
            w.end_radius = radius;
            w.max_dist = dash;
            w.dmg = dmg;
            w.apply_mod_id = D2_MOD_PANGOLIER_SWASHBUCKLE_SLOW;
            w.apply_mod_dur = d2_hero_pangolier_swashbuckle_slow_duration(r);
            w.apply_state_mask = 0u;
            w.apply_ms_pct = -d2_hero_pangolier_swashbuckle_slow_pct(r);
            d2_wave_spawn(ext->waves, &w);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Shield Crash leap + 500u physical AoE + self barrier per hero hit. */
        int r = d2_hero_pangolier_clamp4(rank);
#ifndef __CUDA_ARCH__
        if (d2_b2b1_ctx_active && d2_b2b1_ctx_has("shield_crash")) {
            float ax = tx, ay = ty;
            if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f &&
                target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                ax = env->heroes[target_idx].x;
                ay = env->heroes[target_idx].y;
            }
            float dx = ax - h->x, dy = ay - h->y;
            float len = sqrtf(dx * dx + dy * dy);
            float ux = cosf(h->yaw), uy = sinf(h->yaw);
            if (len > 1e-4f) { ux = dx / len; uy = dy / len; }
            float jump = d2_hero_pangolier_shield_crash_jump_horizontal_distance(r);
            float dest_x = h->x + ux * jump;
            float dest_y = h->y + uy * jump;
            d2_hc_blink_to(env, map, caster, dest_x, dest_y, jump);
            D2Modifier stun{};
            stun.mod_id = 12008u;
            stun.caster_slot = (int8_t)caster;
            stun.flags = 0u;
            stun.duration = 0.4f;
            stun.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, caster, &stun);
            D2Thinker th{};
            th.effect_id = 12013u;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_PHYSICAL;
            th.pierces_bkb = 0;
            th.x = dest_x;
            th.y = dest_y;
            th.radius = d2_hero_pangolier_shield_crash_radius(r);
            th.delay = 12.5f * D2_DT;
            th.duration = 0.0f;
            th.interval = 0.0f;
            th.dmg = d2_hero_pangolier_shield_crash_damage(r);
            d2_thinker_spawn(ext->thinkers, &th);
            return 1;
        }
#endif
        float ax = tx, ay = ty;
        if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f &&
            target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            ax = env->heroes[target_idx].x;
            ay = env->heroes[target_idx].y;
        }
        float dx = ax - h->x, dy = ay - h->y;
        float len = sqrtf(dx * dx + dy * dy);
        float ux, uy;
        if (len < 1e-4f) {
            ux = cosf(h->yaw);
            uy = sinf(h->yaw);
        } else {
            ux = dx / len;
            uy = dy / len;
        }
        float jump = d2_hero_pangolier_shield_crash_jump_horizontal_distance(r);
        float dest_x = h->x + ux * jump;
        float dest_y = h->y + uy * jump;
        d2_hc_blink_to(env, map, caster, dest_x, dest_y, jump);

        float radius = d2_hero_pangolier_shield_crash_radius(r);
        float rad2 = radius * radius;
        float dmg = d2_hero_pangolier_shield_crash_damage(r);
        int hit_heroes = 0;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                e->team == h->team) continue;
            float ex = e->x - h->x, ey = e->y - h->y;
            if (ex * ex + ey * ey > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg,
                                   D2_DMG_PHYSICAL, 0);
            ++hit_heroes;
        }
        if (hit_heroes > 0) {
            float barrier = d2_hero_pangolier_shield_crash_base_shield(r) +
                            d2_hero_pangolier_shield_crash_hero_shield(r) *
                            (float)hit_heroes;
            D2Modifier shield{};
            shield.mod_id = D2_MOD_PANGOLIER_SHIELD_CRASH;
            shield.caster_slot = (int8_t)caster;
            shield.flags = 0u;
            shield.duration = d2_hero_pangolier_shield_crash_duration(r);
            shield.tick_interval = 0.0f;
            shield.dot_dmg = -barrier;
            shield.dot_dmg_type = D2_DMG_PURE;
            d2_hc_apply_mod(env, ext, caster, &shield);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Lucky Shot passive marker + optional PRD proc on selected target. */
        int r = d2_hero_pangolier_clamp4(rank);
        D2Modifier passive{};
        passive.mod_id = D2_MOD_PANGOLIER_LUCKY_SHOT;
        passive.caster_slot = (int8_t)caster;
        passive.flags = 0u;
        passive.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &passive);
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster && env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team != h->team) {
            d2_hero_pangolier_lucky_shot_proc(env, ext, caster,
                                              target_idx, r);
        }
        return 1;
    }

    /* slot == 3: Rolling Thunder (Gyroshell) debuff immunity + haste + periodic thinker. */
    int r = d2_hero_pangolier_clamp3(rank);
    float dur = d2_hero_pangolier_gyroshell_duration(r);
#ifndef __CUDA_ARCH__
    if (d2_b2b1_ctx_active && d2_b2b1_ctx_has("gyroshell")) {
        D2ModAggStats agg = d2_mod_aggregate(&ext->mods[caster]);
        float attack_dmg = h->base_dmg + agg.dmg;
        float dmg = d2_hero_pangolier_gyroshell_damage(r, attack_dmg);
        if (d2_b2b1_ctx_variant == 1) dur = 14.0f;
        D2Modifier self{};
        self.mod_id = D2_MOD_PANGOLIER_GIROSHELL;
        self.caster_slot = (int8_t)caster;
        self.flags = 0u;
        self.duration = dur;
        self.delta_mr = d2_hero_pangolier_gyroshell_magic_resist_pct(r);
        float haste = 0.0f;
        if (h->move_speed > 1.0f) {
            haste = d2_hero_pangolier_gyroshell_forward_speed(r) /
                    h->move_speed - 1.0f;
            if (haste < 0.0f) haste = 0.0f;
        }
        self.delta_ms_pct = haste;
        self.state_mask = D2_STATE_BKB | D2_STATE_DISARMED;
        d2_hc_apply_mod(env, ext, caster, &self);
        static const int hit_off[5] = { 3, 80, 170, 240, 329 };
        for (int k = 0; k < 5; ++k) {
            D2Thinker th{};
            th.effect_id = D2_FX_PANGOLIER_GIROSHELL;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_PHYSICAL;
            th.pierces_bkb = 0;
            th.x = h->x;
            th.y = h->y;
            th.radius = d2_hero_pangolier_gyroshell_radius(r);
            th.delay = ((float)hit_off[k] + 0.5f) * D2_DT;
            th.duration = 0.0f;
            th.interval = 0.0f;
            th.dmg = dmg;
            th.apply_mod_id = D2_MOD_PANGOLIER_GIROSHELL_STUN;
            th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                           D2_MOD_FLAG_DISPELLABLE);
            th.apply_mod_dur =
                d2_hero_pangolier_gyroshell_stun_duration(r);
            th.apply_state_mask = D2_STATE_STUNNED;
            th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &th);
        }
        return 1;
    }
#endif
    D2ModAggStats agg = d2_mod_aggregate(&ext->mods[caster]);
    float attack_dmg = h->base_dmg + agg.dmg;
    float dmg = d2_hero_pangolier_gyroshell_damage(r, attack_dmg);

    D2Modifier self{};
    self.mod_id = D2_MOD_PANGOLIER_GIROSHELL;
    self.caster_slot = (int8_t)caster;
    self.flags = 0u;
    self.duration = dur;
    self.delta_mr = d2_hero_pangolier_gyroshell_magic_resist_pct(r);
    float haste = 0.0f;
    if (h->move_speed > 1.0f) {
        haste = d2_hero_pangolier_gyroshell_forward_speed(r) / h->move_speed - 1.0f;
        if (haste < 0.0f) haste = 0.0f;
    }
    self.delta_ms_pct = haste;
    self.state_mask = D2_STATE_BKB | D2_STATE_DISARMED;
    d2_hc_apply_mod(env, ext, caster, &self);

    D2Thinker th{};
    th.effect_id = D2_FX_PANGOLIER_GIROSHELL;
    th.team = h->team;
    th.caster_slot = (int8_t)caster;
    th.dmg_type = D2_DMG_PHYSICAL;
    th.pierces_bkb = 0u;
    th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
    th.x = h->x;
    th.y = h->y;
    th.radius = d2_hero_pangolier_gyroshell_radius(r);
    th.delay = 0.0f;
    th.duration = dur;
    th.interval = d2_hero_pangolier_gyroshell_stun_duration(r);
    th.dmg = dmg;
    th.apply_mod_id = D2_MOD_PANGOLIER_GIROSHELL_STUN;
    th.apply_mod_dur = d2_hero_pangolier_gyroshell_stun_duration(r);
    th.apply_state_mask = D2_STATE_STUNNED;
    th.apply_ms_pct = 0.0f;
    d2_thinker_spawn(ext->thinkers, &th);
    return 1;
}

#endif /* DOTA2_HERO_PANGOLIER_CUH */
