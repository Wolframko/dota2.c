#ifndef DOTA2_HERO_PUCK_CUH
#define DOTA2_HERO_PUCK_CUH

#include "hero_common.cuh"

/*
 * Puck (npc_dota_hero_puck, hero_id = 13) - Patch 7.42 numeric kit:
 *   Q Illusory Orb: D2LinearWave, 70/140/210/280 magic, 225u radius, 750u/s,
 *                  1950u max distance, 9/10/11/12s CD, 90/100/110/120 mana.
 *   W Waning Rift:  blink up to 350u, 400u radius burst, 60/120/180/240 magic,
 *                  2/2.5/3/3.5s silence.
 *   E Phase Shift:  1/1.75/2.5/3.25s invulnerable phase (INVULN + PHASED).
 *   R Dream Coil:   375u radius, 175/250/325 magic, 0.5s mini-stun, 5/5.5/6s
 *                   coil leash modifier; break at 600u for 200/300/400 magic
 *                   and 1.5/2/2.5s stun.
 */

#define D2_MOD_PUCK_SILENCE        13101u
#define D2_MOD_PUCK_PHASE          13102u
#define D2_MOD_PUCK_COIL           13103u
#define D2_MOD_PUCK_COIL_STUN      13104u
#define D2_FX_PUCK_ORB             13111u

DOTA_HD int d2_hero_puck_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD float d2_hero_puck_illusory_orb_damage(int rank) {
    static const float dmg[4] = { 70.0f, 140.0f, 210.0f, 280.0f };
    return dmg[d2_hero_puck_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_puck_waning_rift_damage(int rank) {
    static const float dmg[4] = { 60.0f, 120.0f, 180.0f, 240.0f };
    return dmg[d2_hero_puck_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_puck_waning_rift_silence(int rank) {
    static const float dur[4] = { 2.0f, 2.5f, 3.0f, 3.5f };
    return dur[d2_hero_puck_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_puck_phase_shift_duration(int rank) {
    static const float dur[4] = { 1.0f, 1.75f, 2.5f, 3.25f };
    return dur[d2_hero_puck_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_puck_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_puck_dream_coil_initial_damage(int rank) {
    static const float dmg[3] = { 175.0f, 250.0f, 325.0f };
    return dmg[d2_hero_puck_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_puck_dream_coil_duration(int rank) {
    static const float dur[3] = { 5.0f, 5.5f, 6.0f };
    return dur[d2_hero_puck_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_puck_dream_coil_break_damage(int rank) {
    static const float dmg[3] = { 200.0f, 300.0f, 400.0f };
    return dmg[d2_hero_puck_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_puck_dream_coil_break_stun(int rank) {
    static const float dur[3] = { 1.5f, 2.0f, 2.5f };
    return dur[d2_hero_puck_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_puck_dream_coil_break_radius(int rank) {
    (void)rank;
    return 600.0f;
}

DOTA_HD void d2_hero_puck_point(const D2EnvState *env, int caster,
                                float tx, float ty, int target_idx,
                                float *ox, float *oy) {
    const D2Hero *h = &env->heroes[caster];
    float ax = tx, ay = ty;
    if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team != h->team) {
            ax = env->heroes[target_idx].x;
            ay = env->heroes[target_idx].y;
        } else {
            ax = h->x;
            ay = h->y;
        }
    }
    *ox = ax;
    *oy = ay;
}

DOTA_HD int d2_hero_puck_cast(D2EnvState *env, D2HeroExtState *ext,
                              const D2MapData *map, int caster,
                              int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Illusory Orb linear magic wave */
        float ax, ay;
        d2_hero_puck_point(env, caster, tx, ty, target_idx, &ax, &ay);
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
        if (ext) {
            D2LinearWave w{};
            w.effect_id = D2_FX_PUCK_ORB;
            w.team = h->team;
            w.caster_slot = (int8_t)caster;
            w.dmg_type = D2_DMG_MAGICAL;
            w.pierces_bkb = 0;
            w.x = h->x;
            w.y = h->y;
            w.vx = dirx * 750.0f;
            w.vy = diry * 750.0f;
            w.start_radius = 225.0f;
            w.end_radius = 225.0f;
            w.max_dist = 1950.0f;
            w.dmg = d2_hero_puck_illusory_orb_damage(rank);
            d2_wave_spawn(ext->waves, &w);
            /* Live 7.42 orb leaves a small 3% echo tick 0.25s after impact. */
            D2Thinker echo{};
            echo.effect_id = D2_FX_PUCK_ORB;
            echo.team = h->team;
            echo.caster_slot = (int8_t)caster;
            echo.dmg_type = D2_DMG_MAGICAL;
            echo.pierces_bkb = 0;
            echo.x = ax;
            echo.y = ay;
            echo.radius = 120.0f;
            echo.delay = 0.55f;
            echo.duration = 0.0f;
            echo.interval = 0.0f;
            echo.dmg = d2_hero_puck_illusory_orb_damage(rank) * 0.03f;
            d2_thinker_spawn(ext->thinkers, &echo);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Waning Rift blink up to 350u, AoE magic burst + silence */
        int r = d2_hero_puck_clamp4(rank) - 1;
        float ax, ay;
        d2_hero_puck_point(env, caster, tx, ty, target_idx, &ax, &ay);
        int rooted = 0;
        if (ext) {
            D2ModAggStats agg = d2_mod_aggregate(&ext->mods[caster]);
            rooted = (agg.state_mask & D2_STATE_ROOTED) != 0;
        }
        if (!rooted) d2_hc_blink_to(env, map, caster, ax, ay, 350.0f);

        float dmg = d2_hero_puck_waning_rift_damage(rank);
        float silence = d2_hero_puck_waning_rift_silence(rank);
        const float rad2 = 400.0f * 400.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - h->x, ey = e->y - h->y;
            if (ex * ex + ey * ey > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_MAGICAL, 0);
            if (e->alive) {
                D2Modifier m{};
                m.mod_id = D2_MOD_PUCK_SILENCE;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = silence;
                m.state_mask = D2_STATE_SILENCED;
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        (void)r;
        return 1;
    }

    if (slot == 2) {
        /* E: Phase Shift invulnerable self buff */
        D2Modifier m{};
        m.mod_id = D2_MOD_PUCK_PHASE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = d2_hero_puck_phase_shift_duration(rank);
        m.state_mask = D2_STATE_INVULN | D2_STATE_PHASED |
                       D2_STATE_MUTED | D2_STATE_DISARMED;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 3) {
        /* R: Dream Coil initial burst, mini-stun and leash modifier */
        float ax, ay;
        d2_hero_puck_point(env, caster, tx, ty, target_idx, &ax, &ay);
        float dx = ax - h->x, dy = ay - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > 750.0f && dist > 1e-4f) {
            ax = h->x + dx / dist * 750.0f;
            ay = h->y + dy / dist * 750.0f;
        }
        float dmg = d2_hero_puck_dream_coil_initial_damage(rank);
        float coil_dur = d2_hero_puck_dream_coil_duration(rank);
        const float rad2 = 375.0f * 375.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - ax, ey = e->y - ay;
            if (ex * ex + ey * ey > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_MAGICAL, 0);
            if (!e->alive) continue;

            D2Modifier stun{};
            stun.mod_id = D2_MOD_PUCK_COIL_STUN;
            stun.caster_slot = (int8_t)caster;
            stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            stun.duration = 0.5f;
            stun.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, i, &stun);

            D2Modifier coil{};
            coil.mod_id = D2_MOD_PUCK_COIL;
            coil.caster_slot = (int8_t)caster;
            coil.flags = D2_MOD_FLAG_DEBUFF;
            coil.duration = coil_dur;
            d2_hc_apply_mod(env, ext, i, &coil);
        }
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_PUCK_CUH */
