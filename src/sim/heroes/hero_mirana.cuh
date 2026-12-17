#ifndef DOTA2_HERO_MIRANA_CUH
#define DOTA2_HERO_MIRANA_CUH

#include "hero_common.cuh"

/*
 * Mirana (npc_dota_hero_mirana, hero_id = 9) - Patch 7.42 clean-room kit:
 *   Q Starstorm:        675u AoE 75/150/225/300 magic, then second star on
 *                       the nearest enemy for 80% damage, 12s CD,
 *                       80/90/100/110 mana.
 *   W Sacred Arrow:     3000u, 900u/s, 115u wide D2LinearWave; 60/160/260/360
 *                       magic + 180 bonus scaled by distance/1500 (max 1),
 *                       stun 0.01 + (2.3/3.2/4.1/5 - 0.01) * scale,
 *                       19/18/17/16s CD, 90 mana.
 *   E Leap:             650u dash at 1300u/s, +6/12/18/24% MS and
 *                       +25/50/75/100 AS for 5s, 50 mana.
 *   R Moonlight Shadow: global allied invisibility + 9/12/15% MS
 *                       (and +9/12/15% outgoing damage) for 18s,
 *                       fade 2.5/2/1.5s, 120/110/100s CD, 125 mana.
 */

#define D2_MOD_MIRANA_ARROW_STUN        901u
#define D2_MOD_MIRANA_LEAP_MARK         902u
#define D2_MOD_MIRANA_LEAP              903u
#define D2_MOD_MIRANA_MOONLIGHT         904u
#define D2_FX_MIRANA_ARROW              911u

DOTA_HD int d2_hero_mirana_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_mirana_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_mirana_starfall_damage(int rank) {
    static const float dmg[4] = { 75.0f, 150.0f, 225.0f, 300.0f };
    return dmg[d2_hero_mirana_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_mirana_starfall_secondary_pct(void) {
    return 0.80f;
}

DOTA_HD float d2_hero_mirana_arrow_base_damage(int rank) {
    static const float dmg[4] = { 60.0f, 160.0f, 260.0f, 360.0f };
    return dmg[d2_hero_mirana_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_mirana_arrow_damage(int rank, float distance) {
    float k = distance / 1500.0f;
    if (k < 0.0f) k = 0.0f;
    if (k > 1.0f) k = 1.0f;
    return d2_hero_mirana_arrow_base_damage(rank) + 180.0f * k;
}

DOTA_HD float d2_hero_mirana_arrow_stun(int rank, float distance) {
    static const float max_stun[4] = { 2.3f, 3.2f, 4.1f, 5.0f };
    float k = distance / 1500.0f;
    if (k < 0.0f) k = 0.0f;
    if (k > 1.0f) k = 1.0f;
    return 0.01f + (max_stun[d2_hero_mirana_clamp4(rank) - 1] - 0.01f) * k;
}

DOTA_HD float d2_hero_mirana_leap_bonus_pct(int rank) {
    static const float pct[4] = { 6.0f, 12.0f, 18.0f, 24.0f };
    return pct[d2_hero_mirana_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_mirana_leap_bonus_as(int rank) {
    static const float as[4] = { 25.0f, 50.0f, 75.0f, 100.0f };
    return as[d2_hero_mirana_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_mirana_moonlight_ms_pct(int rank) {
    static const float ms[3] = { 9.0f, 12.0f, 15.0f };
    return ms[d2_hero_mirana_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_mirana_moonlight_outgoing_pct(int rank) {
    return d2_hero_mirana_moonlight_ms_pct(rank);
}

DOTA_HD float d2_hero_mirana_moonlight_fade_delay(int rank) {
    static const float fade[3] = { 2.5f, 2.0f, 1.5f };
    return fade[d2_hero_mirana_clamp3(rank) - 1];
}

DOTA_HD int d2_hero_mirana_think_at(D2EnvState *env, D2HeroExtState *ext,
                                    int caster, int target, float at_time,
                                    float raw_dmg) {
    if (!env || !ext || target < 0 || target >= D2_MAX_HEROES ||
        caster < 0 || caster >= D2_MAX_HEROES) return -1;
    float off = at_time - env->game_time;
    int m = (int)(off / D2_DT + 0.5f);
    if (off < 0.0f) m = 0;
    D2Thinker th{};
    th.effect_id = D2_FX_MIRANA_ARROW;
    th.team = env->heroes[caster].team;
    th.caster_slot = (int8_t)caster;
    th.dmg_type = D2_DMG_MAGICAL;
    th.pierces_bkb = 0;
    th.x = env->heroes[target].x;
    th.y = env->heroes[target].y;
    th.radius = 50.0f;
    th.delay = (float)(m + 1) * D2_DT;
    th.duration = 0.0f;
    th.interval = 0.0f;
    th.dmg = raw_dmg;
    th.apply_mod_id = 0u;
    th.apply_mod_dur = 0.0f;
    th.apply_state_mask = 0u;
    th.apply_ms_pct = 0.0f;
    return d2_thinker_spawn(ext->thinkers, &th);
}

DOTA_HD int d2_hero_mirana_cast(D2EnvState *env, D2HeroExtState *ext,
                                const D2MapData *map, int caster,
                                int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Starstorm primary + delayed second star on nearest enemy */
        float dmg = d2_hero_mirana_starfall_damage(rank);
        int nearest = -1;
        float best_d2 = 1e30f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            float d2 = dx * dx + dy * dy;
            if (d2 <= best_d2) {
                best_d2 = d2;
                nearest = i;
            }
        }
        if (nearest >= 0 && ext) {
            d2_hero_mirana_think_at(env, ext, caster, nearest,
                                    env->game_time + 17.0f * D2_DT,
                                    dmg);
            d2_hero_mirana_think_at(env, ext, caster, nearest,
                                    env->game_time + 41.0f * D2_DT,
                                    dmg * d2_hero_mirana_starfall_secondary_pct());
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Sacred Arrow distance-scaled D2LinearWave + stun */
        float dx = 0.0f, dy = 0.0f;
        float ref_dist = 1500.0f;
        int has_ref = 0;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            dx = env->heroes[target_idx].x - h->x;
            dy = env->heroes[target_idx].y - h->y;
            ref_dist = sqrtf(dx * dx + dy * dy);
            has_ref = 1;
        } else if (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) {
            dx = tx - h->x;
            dy = ty - h->y;
            ref_dist = sqrtf(dx * dx + dy * dy);
            has_ref = 1;
        } else {
            dx = cosf(h->yaw);
            dy = sinf(h->yaw);
        }
        float d = sqrtf(dx * dx + dy * dy);
        if (d < 1e-4f) { dx = 1.0f; dy = 0.0f; d = 1.0f; }
        if (!has_ref) ref_dist = 1500.0f;
        float ux = dx / d, uy = dy / d;
        D2LinearWave w{};
        w.effect_id = D2_FX_MIRANA_ARROW;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = ux * 900.0f;
        w.vy = uy * 900.0f;
        w.start_radius = 115.0f;
        w.end_radius = 115.0f;
        w.max_dist = 3000.0f;
        w.dmg = d2_hero_mirana_arrow_damage(rank, ref_dist);
        w.apply_mod_id = D2_MOD_MIRANA_ARROW_STUN;
        w.apply_mod_dur = d2_hero_mirana_arrow_stun(rank, ref_dist);
        w.apply_state_mask = D2_STATE_STUNNED;
        w.apply_ms_pct = 0.0f;
        if (ext) d2_wave_spawn(ext->waves, &w);
        return 1;
    }

    if (slot == 2) {
        /* E: Leap 650u dash + MS/AS buff */
        float dx = 0.0f, dy = 0.0f;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            dx = env->heroes[target_idx].x - h->x;
            dy = env->heroes[target_idx].y - h->y;
        } else if (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) {
            dx = tx - h->x;
            dy = ty - h->y;
        } else {
            dx = cosf(h->yaw);
            dy = sinf(h->yaw);
        }
        float d = sqrtf(dx * dx + dy * dy);
        if (d < 1e-4f) { dx = 1.0f; dy = 0.0f; d = 1.0f; }
        float ux = dx / d, uy = dy / d;
        float ex = h->x + ux * 650.0f;
        float ey = h->y + uy * 650.0f;
        d2_hc_blink_to(env, map, caster, ex, ey, 650.0f);

        D2Modifier mark{};
        mark.mod_id = D2_MOD_MIRANA_LEAP_MARK;
        mark.caster_slot = (int8_t)caster;
        mark.flags = 0u;
        mark.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &mark);

        D2Modifier m{};
        m.mod_id = D2_MOD_MIRANA_LEAP;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = 5.0f;
        m.delta_ms_pct = d2_hero_mirana_leap_bonus_pct(rank) * 0.01f;
        m.delta_as = d2_hero_mirana_leap_bonus_as(rank);
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 3) {
        /* R: Moonlight Shadow global allied invisibility + MS buff */
        float ms = d2_hero_mirana_moonlight_ms_pct(rank) * 0.01f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *a = &env->heroes[i];
            if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_MIRANA_MOONLIGHT;
            m.caster_slot = (int8_t)caster;
            m.flags = 0u;
            m.duration = 18.0f;
            m.state_mask = D2_STATE_INVIS;
            m.delta_ms_pct = ms;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_MIRANA_CUH */
