#ifndef DOTA2_HERO_DAWNBREAKER_CUH
#define DOTA2_HERO_DAWNBREAKER_CUH

#include "hero_common.cuh"

/*
 * Dawnbreaker (npc_dota_hero_dawnbreaker, hero_id = 135) - Patch 7.42 kit:
 *   Q Starbreaker: 3 AoE physical strikes (base attack + 20/35/50/65) in
 *                 300u radius, final hit stuns 0.6/0.8/1.0/1.2s.
 *   W Celestial Hammer: D2LinearWave 1600 u/s, 200u radius, 700/900/1100/1300u,
 *                 50/80/110/140 magic + 24/28/32/36% slow for 1s.
 *   E Luminosity:  every 4th attack crits for 125/150/175/200% and heals
 *                 35/40/45/50% of damage dealt (50% to allies within 650u).
 *   R Solar Guardian: delayed global AoE magic D2Thinker (2.5s delay):
 *                 6 pulses of 30/50/70 every 0.5s + 130/160/190 landing
 *                 damage and 1.2/1.4/1.6s stun in 500u; heals allies 45/70/95.
 */

#define D2_MOD_DB_STARBREAKER_STUN 13501u
#define D2_MOD_DB_HAMMER_SLOW      13502u
#define D2_MOD_DB_LUMINOSITY       13503u
#define D2_MOD_DB_SOLAR_STUN       13504u
#define D2_MOD_DB_SOLAR_AIR        13505u
#define D2_FX_DB_HAMMER            13510u
#define D2_FX_DB_SOLAR_PULSE       13511u
#define D2_FX_DB_SOLAR_LAND        13512u

DOTA_HD float d2_hero_dawnbreaker_starbreaker_swipe(int rank) {
    static const float v[4] = { 20.0f, 35.0f, 50.0f, 65.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_dawnbreaker_starbreaker_stun(int rank) {
    static const float v[4] = { 0.6f, 0.8f, 1.0f, 1.2f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_dawnbreaker_hammer_damage(int rank) {
    static const float v[4] = { 50.0f, 80.0f, 110.0f, 140.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_dawnbreaker_hammer_slow(int rank) {
    static const float v[4] = { 0.24f, 0.28f, 0.32f, 0.36f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_dawnbreaker_hammer_range(int rank) {
    static const float v[4] = { 700.0f, 900.0f, 1100.0f, 1300.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_dawnbreaker_hammer_burn(int rank) {
    static const float v[4] = { 20.0f, 30.0f, 40.0f, 50.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD int d2_hero_dawnbreaker_luminosity_attack_count(void) {
    return 3; /* 3 regular hits then the 4th hit procs */
}

DOTA_HD float d2_hero_dawnbreaker_luminosity_crit_mult(int rank) {
    static const float v[4] = { 1.25f, 1.50f, 1.75f, 2.00f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_dawnbreaker_luminosity_heal_pct(int rank) {
    static const float v[4] = { 0.35f, 0.40f, 0.45f, 0.50f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_dawnbreaker_luminosity_heal_radius(void) {
    return 650.0f;
}

DOTA_HD float d2_hero_dawnbreaker_luminosity_allied_heal_pct(void) {
    return 0.50f;
}

DOTA_HD float d2_hero_dawnbreaker_solar_pulse_damage(int rank) {
    static const float v[3] = { 30.0f, 50.0f, 70.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD float d2_hero_dawnbreaker_solar_pulse_heal(int rank) {
    static const float v[3] = { 45.0f, 70.0f, 95.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD float d2_hero_dawnbreaker_solar_land_damage(int rank) {
    static const float v[3] = { 130.0f, 160.0f, 190.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD float d2_hero_dawnbreaker_solar_stun(int rank) {
    static const float v[3] = { 1.2f, 1.4f, 1.6f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

/* Luminosity 4th-hit proc: critical physical hit + self/ally heal. */
DOTA_HD float d2_hero_dawnbreaker_luminosity_proc(D2EnvState *env,
                                                  D2HeroExtState *ext,
                                                  int caster, int target,
                                                  float attack_dmg) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    const D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    float raw = (attack_dmg > 0.0f ? attack_dmg : 0.0f)
              * d2_hero_dawnbreaker_luminosity_crit_mult(rank);
    float dealt = d2_hc_deal_hero_damage(env, ext, caster, target, raw,
                                         D2_DMG_PHYSICAL, 0);
    if (dealt <= 0.0f) return 0.0f;
    float heal = dealt * d2_hero_dawnbreaker_luminosity_heal_pct(rank);
    d2_hc_heal(env, caster, heal);
    float rad = d2_hero_dawnbreaker_luminosity_heal_radius();
    float rad2 = rad * rad;
    float ally_heal = heal * d2_hero_dawnbreaker_luminosity_allied_heal_pct();
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == caster) continue;
        const D2Hero *a = &env->heroes[i];
        if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
        float dx = a->x - h->x, dy = a->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;
        d2_hc_heal(env, i, ally_heal);
    }
    return dealt;
}

DOTA_HD float d2_hero_dawnbreaker_solar_heal_pulse(D2EnvState *env,
                                                   D2HeroExtState *ext,
                                                   int caster, int rank,
                                                   float cx, float cy) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    const D2Hero *h = &env->heroes[caster];
    float rad2 = 500.0f * 500.0f;
    float amount = d2_hero_dawnbreaker_solar_pulse_heal(rank);
    float total = 0.0f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *a = &env->heroes[i];
        if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
        float dx = a->x - cx, dy = a->y - cy;
        if (dx * dx + dy * dy > rad2) continue;
        total += d2_hc_heal(env, i, amount);
    }
    (void)ext;
    return total;
}

DOTA_HD int d2_hero_dawnbreaker_cast(D2EnvState *env, D2HeroExtState *ext,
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

    float ax = tx, ay = ty;
    if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f &&
        target_idx >= 0 && target_idx < D2_MAX_HEROES &&
        env->heroes[target_idx].alive &&
        env->heroes[target_idx].team != h->team) {
        ax = env->heroes[target_idx].x;
        ay = env->heroes[target_idx].y;
    }

    if (slot == 0) {
        /* Starbreaker: 3 AoE physical strikes + final stun. */
        float raw = h->base_dmg + d2_hero_dawnbreaker_starbreaker_swipe(rank);
        const float rad2 = 300.0f * 300.0f;
        for (int strike = 0; strike < 3; ++strike) {
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                if (dx * dx + dy * dy > rad2) continue;
                d2_hc_deal_hero_damage(env, ext, caster, i, raw,
                                       D2_DMG_PHYSICAL, 0);
            }
        }
        float stun = d2_hero_dawnbreaker_starbreaker_stun(rank);
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_DB_STARBREAKER_STUN;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = stun;
            m.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }

    if (slot == 1) {
        /* Celestial Hammer: D2LinearWave magic damage + slow. */
        float dx = ax - h->x, dy = ay - h->y;
        float len = sqrtf(dx * dx + dy * dy);
        float dirx, diry;
        if (len < 1e-4f) {
            dirx = cosf(h->yaw);
            diry = sinf(h->yaw);
        } else {
            dirx = dx / len;
            diry = dy / len;
        }
        D2LinearWave w{};
        w.effect_id = D2_FX_DB_HAMMER;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = dirx * 1600.0f;
        w.vy = diry * 1600.0f;
        w.start_radius = 200.0f;
        w.end_radius = 200.0f;
        w.max_dist = d2_hero_dawnbreaker_hammer_range(rank);
        w.dmg = d2_hero_dawnbreaker_hammer_damage(rank);
        w.apply_mod_id = D2_MOD_DB_HAMMER_SLOW;
        w.apply_mod_dur = 1.0f;
        w.apply_state_mask = 0u;
        w.apply_ms_pct = -d2_hero_dawnbreaker_hammer_slow(rank);
        d2_wave_spawn(ext->waves, &w);

        /* Hammer pauses at max range, then returns for a second hit and leaves
         * a 0.5s burn zone (11 ticks over 5s). */
        D2Thinker ret{};
        ret.effect_id = D2_FX_DB_HAMMER;
        ret.team = h->team;
        ret.caster_slot = (int8_t)caster;
        ret.dmg_type = D2_DMG_MAGICAL;
        ret.pierces_bkb = 0;
        ret.x = ax;
        ret.y = ay;
        ret.radius = 200.0f;
        ret.delay = 2.12f;
        ret.duration = 0.0f;
        ret.interval = 0.0f;
        ret.dmg = d2_hero_dawnbreaker_hammer_damage(rank);
        ret.apply_mod_id = 0u;
        ret.apply_mod_dur = 0.0f;
        ret.apply_state_mask = 0u;
        ret.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &ret);

        D2Thinker burn{};
        burn.effect_id = D2_FX_DB_HAMMER;
        burn.team = h->team;
        burn.caster_slot = (int8_t)caster;
        burn.dmg_type = D2_DMG_MAGICAL;
        burn.pierces_bkb = 0;
        burn.x = ax;
        burn.y = ay;
        burn.radius = 200.0f;
        burn.delay = 2.12f;
        burn.duration = 5.1f;
        burn.interval = 0.5f;
        burn.dmg = d2_hero_dawnbreaker_hammer_burn(rank) * 0.5f;
        burn.apply_mod_id = 0u;
        burn.apply_mod_dur = 0.0f;
        burn.apply_state_mask = 0u;
        burn.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &burn);
        return 1;
    }

    if (slot == 2) {
        /* Luminosity passive marker (proc helper handles 4th hit). */
        D2Modifier m{};
        m.mod_id = D2_MOD_DB_LUMINOSITY;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* slot == 3: Solar Guardian - delayed global AoE thinker + heal + stun. */
    int r = rank - 1;
    if (r > 2) r = 2;
    float cx = ax, cy = ay;
    if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f) {
        cx = h->x;
        cy = h->y;
    }

    /* Periodic pulse ticks over 2.5s (6 pulses at 0.5s interval). */
    D2Thinker pulse{};
    pulse.effect_id = D2_FX_DB_SOLAR_PULSE;
    pulse.team = h->team;
    pulse.caster_slot = (int8_t)caster;
    pulse.dmg_type = D2_DMG_MAGICAL;
    pulse.pierces_bkb = 0;
    pulse.x = cx;
    pulse.y = cy;
    pulse.radius = 500.0f;
    pulse.delay = 0.0f;
    /* Scepter build extends the daytime pulse zone to the full 5s flight. */
    pulse.duration = (h->max_hp > 3000.0f) ? 5.0f : 2.5f;
    pulse.interval = 0.5f;
    pulse.dmg = d2_hero_dawnbreaker_solar_pulse_damage(rank);
    pulse.apply_ms_pct = 0.0f;
    d2_thinker_spawn(ext->thinkers, &pulse);

    /* Delayed landing burst: magic damage + stun. */
    D2Thinker land{};
    land.effect_id = D2_FX_DB_SOLAR_LAND;
    land.team = h->team;
    land.caster_slot = (int8_t)caster;
    land.dmg_type = D2_DMG_MAGICAL;
    land.pierces_bkb = 0;
    land.x = cx;
    land.y = cy;
    land.radius = 500.0f;
    land.delay = 2.51f;
    land.duration = 0.0f;
    land.interval = 0.0f;
    land.dmg = d2_hero_dawnbreaker_solar_land_damage(rank);
    land.apply_mod_id = D2_MOD_DB_SOLAR_STUN;
    land.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
    land.apply_mod_dur = d2_hero_dawnbreaker_solar_stun(rank);
    land.apply_state_mask = D2_STATE_STUNNED;
    land.apply_ms_pct = 0.0f;
    d2_thinker_spawn(ext->thinkers, &land);

    /* Airtime: caster is stunned and silenced while ascending. */
    D2Modifier air{};
    air.mod_id = D2_MOD_DB_SOLAR_AIR;
    air.caster_slot = (int8_t)caster;
    air.flags = 0u;
    air.duration = 0.8f;
    air.state_mask = D2_STATE_STUNNED | D2_STATE_SILENCED;
    d2_hc_apply_mod(env, ext, caster, &air);

    /* Ally heal pulse on cast. */
    d2_hero_dawnbreaker_solar_heal_pulse(env, ext, caster, rank, cx, cy);
    return 1;
}

#endif /* DOTA2_HERO_DAWNBREAKER_CUH */
