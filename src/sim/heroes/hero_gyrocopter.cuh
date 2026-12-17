#ifndef DOTA2_HERO_GYROCOPTER_CUH
#define DOTA2_HERO_GYROCOPTER_CUH

#include "hero_common.cuh"

/*
 * Gyrocopter (npc_dota_hero_gyrocopter, hero_id = 72) - Patch 7.42 numeric kit:
 *   Q Rocket Barrage: 3s, 0.1s interval, 400 radius, 8/14/20/26 magic per
 *                     rocket, 75 mana, 7/6.5/6/5.5s CD.
 *   W Homing Missile: 90/180/270/360 magic + 1.3/1.7/2.1/2.5s stun after
 *                     2.5s pre-flight + travel (500 speed, 1500 max distance),
 *                     1050 cast range, 120 mana, 26/21/16/11s CD.
 *   E Flak Cannon:  4/5/6/7 attacks, 12s, 1050 radius, 50% attack damage,
 *                   800 projectile speed, 50/60/70/80 mana, 25s CD.
 *   R Call Down:    2 delayed strikes (2.0s + 3.0s) in 425 radius,
 *                   200/350/500 magic each, -60% MS for 4s, 1000 cast range,
 *                   150/200/250 mana, 75/65/55s CD.
 */

#define D2_MOD_GYRO_HOMING_STUN        52001u
#define D2_MOD_GYRO_FLAK_CANNON        52002u
#define D2_MOD_GYRO_CALL_DOWN_SLOW     52003u
#define D2_FX_GYRO_ROCKET_BARRAGE      52010u
#define D2_FX_GYRO_HOMING_MISSILE      52011u
#define D2_FX_GYRO_CALL_DOWN           52012u

DOTA_HD int d2_hero_gyrocopter_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_gyrocopter_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_gyrocopter_rocket_barrage_damage(int rank) {
    static const float v[4] = { 8.0f, 14.0f, 20.0f, 26.0f };
    return v[d2_hero_gyrocopter_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_gyrocopter_rocket_barrage_duration(void) {
    return 3.0f;
}

DOTA_HD float d2_hero_gyrocopter_rocket_barrage_radius(void) {
    return 400.0f;
}

DOTA_HD float d2_hero_gyrocopter_rocket_barrage_interval(void) {
    return 0.1f;
}

DOTA_HD float d2_hero_gyrocopter_homing_missile_damage(int rank) {
    static const float v[4] = { 90.0f, 180.0f, 270.0f, 360.0f };
    return v[d2_hero_gyrocopter_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_gyrocopter_homing_missile_stun(int rank) {
    static const float v[4] = { 1.3f, 1.7f, 2.1f, 2.5f };
    return v[d2_hero_gyrocopter_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_gyrocopter_homing_missile_range(void) {
    return 1050.0f;
}

DOTA_HD float d2_hero_gyrocopter_homing_missile_pre_flight(void) {
    return 2.5f;
}

DOTA_HD float d2_hero_gyrocopter_homing_missile_speed(void) {
    return 500.0f;
}

DOTA_HD float d2_hero_gyrocopter_homing_missile_max_distance(void) {
    return 1500.0f;
}

DOTA_HD float d2_hero_gyrocopter_homing_missile_delay(float dist) {
    if (dist < 0.0f) dist = 0.0f;
    if (dist > d2_hero_gyrocopter_homing_missile_max_distance()) {
        dist = d2_hero_gyrocopter_homing_missile_max_distance();
    }
    return d2_hero_gyrocopter_homing_missile_pre_flight()
         + dist / d2_hero_gyrocopter_homing_missile_speed();
}

DOTA_HD int d2_hero_gyrocopter_flak_cannon_max_attacks(int rank) {
    static const int v[4] = { 4, 5, 6, 7 };
    return v[d2_hero_gyrocopter_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_gyrocopter_flak_cannon_duration(void) {
    return 12.0f;
}

DOTA_HD float d2_hero_gyrocopter_flak_cannon_radius(void) {
    return 1050.0f;
}

DOTA_HD float d2_hero_gyrocopter_flak_cannon_effectiveness(void) {
    return 0.50f;
}

DOTA_HD float d2_hero_gyrocopter_flak_cannon_projectile_speed(void) {
    return 800.0f;
}

DOTA_HD float d2_hero_gyrocopter_call_down_damage(int rank) {
    static const float v[3] = { 200.0f, 350.0f, 500.0f };
    return v[d2_hero_gyrocopter_clamp3(rank) - 1];
}

DOTA_HD int d2_hero_gyrocopter_call_down_strikes(void) {
    return 2;
}

DOTA_HD float d2_hero_gyrocopter_call_down_radius(void) {
    return 425.0f;
}

DOTA_HD float d2_hero_gyrocopter_call_down_slow_pct(void) {
    return 0.60f;
}

DOTA_HD float d2_hero_gyrocopter_call_down_slow_duration(void) {
    return 4.0f;
}

DOTA_HD float d2_hero_gyrocopter_call_down_first_delay(void) {
    return 2.0f;
}

DOTA_HD float d2_hero_gyrocopter_call_down_second_delay(void) {
    return 3.0f;
}

DOTA_HD float d2_hero_gyrocopter_call_down_range(void) {
    return 1000.0f;
}

DOTA_HD float d2_hero_gyrocopter_flak_cannon_secondary_damage(float attack_dmg) {
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    return attack_dmg * d2_hero_gyrocopter_flak_cannon_effectiveness();
}

DOTA_HD int d2_hero_gyrocopter_flak_cannon_active(const D2HeroExtState *ext,
                                                  int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_GYRO_FLAK_CANNON) return 1;
    }
    return 0;
}

/* Consume one Flak Cannon charge: secondary physical hits around primary target. */
DOTA_HD int d2_hero_gyrocopter_flak_cannon_attack(D2EnvState *env,
                                                  D2HeroExtState *ext,
                                                  int caster, int target_idx,
                                                  float tx, float ty,
                                                  float attack_dmg) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    D2Modifier *fm = nullptr;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_GYRO_FLAK_CANNON) {
            fm = m;
            break;
        }
    }
    if (!fm) return 0;

    int primary = -1;
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *t = &env->heroes[target_idx];
        if (t->alive && t->max_hp > 0.0f && t->team != h->team) primary = target_idx;
    }
    if (primary < 0) {
        float px = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) ? tx : h->x;
        float py = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) ? ty : h->y;
        float best = 1e30f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - px, dy = e->y - py;
            float d2 = dx * dx + dy * dy;
            if (d2 < best) {
                best = d2;
                primary = i;
            }
        }
    }
    if (primary < 0) return 0;

    float cx = env->heroes[primary].x;
    float cy = env->heroes[primary].y;
    float rad = d2_hero_gyrocopter_flak_cannon_radius();
    float rad2 = rad * rad;
    float raw = d2_hero_gyrocopter_flak_cannon_secondary_damage(attack_dmg);
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == caster || i == primary) continue;
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - cx, dy = e->y - cy;
        if (dx * dx + dy * dy > rad2) continue;
        d2_hc_deal_hero_damage(env, ext, caster, i, raw, D2_DMG_PHYSICAL, 0);
        ++hits;
    }
    if (fm->stacks > 1) {
        fm->stacks = (uint8_t)(fm->stacks - 1u);
    } else {
        fm->active = 0;
    }
    return hits;
}

DOTA_HD int d2_hero_gyrocopter_pick_point(D2EnvState *env, int caster,
                                           int target_idx, float tx, float ty,
                                           float max_range,
                                           float *out_x, float *out_y) {
    const D2Hero *h = &env->heroes[caster];
    float ax = tx, ay = ty;
    if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            ax = env->heroes[target_idx].x;
            ay = env->heroes[target_idx].y;
        } else {
            ax = h->x;
            ay = h->y;
        }
    }
    float dx = ax - h->x, dy = ay - h->y;
    float dist = sqrtf(dx * dx + dy * dy);
    if (dist > max_range && dist > 1e-4f) {
        ax = h->x + dx / dist * max_range;
        ay = h->y + dy / dist * max_range;
        dist = max_range;
    }
    if (out_x) *out_x = ax;
    if (out_y) *out_y = ay;
    return 1;
}

DOTA_HD int d2_hero_gyrocopter_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q: Rocket Barrage - rapid periodic AoE magic D2Thinker */
        D2Thinker th{};
        th.effect_id = D2_FX_GYRO_ROCKET_BARRAGE;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0u;
        th.x = h->x;
        th.y = h->y;
        th.radius = d2_hero_gyrocopter_rocket_barrage_radius();
        th.delay = 0.0f;
        th.duration = d2_hero_gyrocopter_rocket_barrage_duration();
        th.interval = d2_hero_gyrocopter_rocket_barrage_interval();
        th.dmg = d2_hero_gyrocopter_rocket_barrage_damage(rank);
        th.apply_mod_id = 0u;
        th.apply_mod_flags = 0u;
        th.apply_mod_dur = 0.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    if (slot == 1) {
        /* W: Homing Missile - delayed single-target magic damage + stun */
        float ax, ay;
        d2_hero_gyrocopter_pick_point(env, caster, target_idx, tx, ty,
                                      d2_hero_gyrocopter_homing_missile_max_distance(),
                                      &ax, &ay);
        float dx = ax - h->x, dy = ay - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        D2Thinker th{};
        th.effect_id = D2_FX_GYRO_HOMING_MISSILE;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0u;
        th.x = ax;
        th.y = ay;
        th.radius = 200.0f;
        th.delay = d2_hero_gyrocopter_homing_missile_delay(dist);
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = d2_hero_gyrocopter_homing_missile_damage(rank);
        th.apply_mod_id = D2_MOD_GYRO_HOMING_STUN;
        th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        th.apply_mod_dur = d2_hero_gyrocopter_homing_missile_stun(rank);
        th.apply_state_mask = D2_STATE_STUNNED;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    if (slot == 2) {
        /* E: Flak Cannon - self buff with max attack charges */
        int max_atk = d2_hero_gyrocopter_flak_cannon_max_attacks(rank);
        D2Modifier m{};
        m.mod_id = D2_MOD_GYRO_FLAK_CANNON;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.stacks = (uint8_t)max_atk;
        m.max_stacks = (uint8_t)max_atk;
        m.duration = d2_hero_gyrocopter_flak_cannon_duration();
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* R: Call Down - 2 delayed AoE magic strikes + slow */
    int r3 = d2_hero_gyrocopter_clamp3(rank);
    float ax, ay;
    d2_hero_gyrocopter_pick_point(env, caster, target_idx, tx, ty,
                                  d2_hero_gyrocopter_call_down_range(),
                                  &ax, &ay);
    float delays[2] = {
        d2_hero_gyrocopter_call_down_first_delay(),
        d2_hero_gyrocopter_call_down_second_delay()
    };
    for (int k = 0; k < 2; ++k) {
        D2Thinker th{};
        th.effect_id = D2_FX_GYRO_CALL_DOWN;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0u;
        th.x = ax;
        th.y = ay;
        th.radius = d2_hero_gyrocopter_call_down_radius();
        th.delay = delays[k];
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = d2_hero_gyrocopter_call_down_damage(r3);
        th.apply_mod_id = D2_MOD_GYRO_CALL_DOWN_SLOW;
        th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        th.apply_mod_dur = d2_hero_gyrocopter_call_down_slow_duration();
        th.apply_state_mask = 0u;
        th.apply_ms_pct = -d2_hero_gyrocopter_call_down_slow_pct();
        d2_thinker_spawn(ext->thinkers, &th);
    }
    return 1;
}

#endif /* DOTA2_HERO_GYROCOPTER_CUH */
