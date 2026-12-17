#ifndef DOTA2_HERO_WINDRUNNER_CUH
#define DOTA2_HERO_WINDRUNNER_CUH

#include "hero_common.cuh"

/*
 * Windranger (npc_dota_hero_windrunner, hero_id = 21) — Patch 7.42 kit:
 *   Q Shackleshot: 1.75/2.25/2.75/3.25s stun when latched to a second enemy
 *                  within 575u / 23 degrees behind the primary target, else
 *                  fail stun 0.6s; no damage.
 *   W Powershot:   magical D2LinearWave 170/270/370/470, range 3000, speed 3000,
 *                  width 125, slow 22/28/34/40% for 3s.
 *   E Windrun:     self buff for 3/4/5/6s, 100% evasion, +50% move speed.
 *   R Focus Fire:  self attack-speed buff +350/425/500 for 20s.
 */

#define D2_MOD_WR_SHACKLESHOT   2101u
#define D2_MOD_WR_POWERSHOT_SLOW 2102u
#define D2_MOD_WR_WINDRUN       2103u
#define D2_MOD_WR_FOCUSFIRE     2104u
#define D2_FX_WR_POWERSHOT      2111u

DOTA_HD int d2_hero_windrunner_cast(D2EnvState *env, D2HeroExtState *ext,
                                    const D2MapData *map, int caster,
                                    int slot, float tx, float ty, int target_idx) {
    (void)map;
    D2Hero *h = &env->heroes[caster];
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;

    if (slot == 0) {
        /* Q: Shackleshot */
        const float stun_dur[4] = { 1.75f, 2.25f, 2.75f, 3.25f };
        const float fail_stun = 0.6f;
        const float shackle_dist = 575.0f;
        const float cos_angle = 0.92050485345f; /* cos(23 deg) */
        int primary = target_idx;
        if (primary < 0 || primary >= D2_MAX_HEROES || !env->heroes[primary].alive ||
            env->heroes[primary].team == h->team) {
            primary = -1;
            float best = 1e30f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - tx, dy = e->y - ty;
                float d = dx * dx + dy * dy;
                if (d < best) { best = d; primary = i; }
            }
        }
        if (primary < 0) return 0;
        D2Hero *p = &env->heroes[primary];
        float ax = p->x - h->x, ay = p->y - h->y;
        float ad = sqrtf(ax * ax + ay * ay);
        int latched = 0;
        if (ad > 1e-4f) {
            float pux = ax / ad, puy = ay / ad;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (i == primary) continue;
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float sx = e->x - p->x, sy = e->y - p->y;
                float sd = sqrtf(sx * sx + sy * sy);
                if (sd > shackle_dist || sd < 1e-4f) continue;
                float dot = (sx * pux + sy * puy) / sd;
                if (dot >= cos_angle) { latched = 1; break; }
            }
        }
        D2Modifier m{};
        m.mod_id = D2_MOD_WR_SHACKLESHOT;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = latched ? stun_dur[r] : fail_stun;
        m.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, primary, &m);
        return 1;
    }

    if (slot == 1 && env->mode != 0) {
        const float dmg[4] = { 170.0f, 270.0f, 370.0f, 470.0f };
        const float slow[4] = { 0.22f, 0.28f, 0.34f, 0.40f };
        D2Thinker th{};
        th.effect_id = D2_FX_WR_POWERSHOT;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = tx;
        th.y = ty;
        th.radius = 125.0f;
        th.delay = 35.0f / 30.0f;
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = dmg[r];
        th.apply_mod_id = D2_MOD_WR_POWERSHOT_SLOW;
        th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        th.apply_mod_dur = 3.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = -slow[r];
        d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    if (slot == 1) {
        /* W: Powershot */
        const float dmg[4] = { 170.0f, 270.0f, 370.0f, 470.0f };
        const float slow[4] = { 0.22f, 0.28f, 0.34f, 0.40f };
        float dx, dy;
        if (tx != 0.0f || ty != 0.0f) {
            dx = tx - h->x; dy = ty - h->y;
        } else if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                   env->heroes[target_idx].alive) {
            dx = env->heroes[target_idx].x - h->x;
            dy = env->heroes[target_idx].y - h->y;
        } else {
            dx = cosf(h->yaw); dy = sinf(h->yaw);
        }
        float d = sqrtf(dx * dx + dy * dy);
        if (d < 1e-4f) { dx = 1.0f; dy = 0.0f; d = 1.0f; }
        D2LinearWave w{};
        w.effect_id = D2_FX_WR_POWERSHOT;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = (dx / d) * 3000.0f;
        w.vy = (dy / d) * 3000.0f;
        w.start_radius = 125.0f;
        w.end_radius = 125.0f;
        w.max_dist = 3000.0f;
        w.dmg = dmg[r];
        w.apply_mod_id = D2_MOD_WR_POWERSHOT_SLOW;
        w.apply_mod_dur = 3.0f;
        w.apply_state_mask = 0u;
        w.apply_ms_pct = -slow[r];
        if (ext) d2_wave_spawn(ext->waves, &w);
        return 1;
    }

    if (slot == 2) {
        /* E: Windrun */
        const float dur[4] = { 3.0f, 4.0f, 5.0f, 6.0f };
        D2Modifier m{};
        m.mod_id = D2_MOD_WR_WINDRUN;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = dur[r];
        m.delta_evasion = 1.0f;
        m.delta_ms_pct = 0.50f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 3) {
        /* R: Focus Fire */
        const float as_bonus[3] = { 350.0f, 425.0f, 500.0f };
        D2Modifier m{};
        m.mod_id = D2_MOD_WR_FOCUSFIRE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = 20.0f;
        m.delta_as = as_bonus[r];
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_WINDRUNNER_CUH */
