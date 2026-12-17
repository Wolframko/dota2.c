#ifndef DOTA2_HERO_DEATH_PROPHET_CUH
#define DOTA2_HERO_DEATH_PROPHET_CUH

#include "hero_common.cuh"

/*
 * Death Prophet (npc_dota_hero_death_prophet, hero_id = 43) - Patch 7.42 kit:
 *   Q Crypt Swarm: 100/175/250/325 magic linear wave, speed 1100,
 *       range 900, radius 110 -> 300, 80/90/100/110 mana, 10/9/8/7s CD.
 *   W Silence: 450 radius AoE SILENCE for 3.5/4/4.5/5s,
 *       900 range, 80/90/100/110 mana, 17/15/13/11s CD.
 *   E Spirit Siphon: 6s, 25/50/75/100 magic DPS (0.25s ticks),
 *       heals 25% of raw drain, slows target MS, 500 range,
 *       60 mana, 35s charge restore.
 *   R Exorcism: periodic physical spirits D2Thinker, 700 radius,
 *       65/68/71 physical per spirit, 0.25s ghost spawn rate,
 *       200/300/400 mana, 145/135/125s CD.
 */

#define D2_MOD_DP_SILENCE              4301u
#define D2_MOD_DP_SPIRIT_SIPHON        4302u
#define D2_MOD_DP_SPIRIT_SIPHON_HEAL   4303u
#define D2_MOD_DP_EXORCISM             4304u
#define D2_FX_DP_CRYPT_SWARM           4310u
#define D2_FX_DP_EXORCISM              4311u

DOTA_HD float d2_hero_death_prophet_siphon_heal_pct(void) {
    return 0.25f;
}

DOTA_HD int d2_hero_death_prophet_cast(D2EnvState *env, D2HeroExtState *ext,
                                       const D2MapData *map, int caster,
                                       int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;

    if (slot == 0) {
        /* Crypt Swarm: traveling magic linear wave. */
        static const float dmg[4] = { 100.0f, 175.0f, 250.0f, 325.0f };
        if (r > 3) r = 3;
        float dx = tx - h->x, dy = ty - h->y;
        if (dx * dx + dy * dy < 1e-6f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive) {
                dx = env->heroes[target_idx].x - h->x;
                dy = env->heroes[target_idx].y - h->y;
            } else {
                dx = cosf(h->yaw);
                dy = sinf(h->yaw);
            }
        }
        float dist = sqrtf(dx * dx + dy * dy);
        float ux = 1.0f, uy = 0.0f;
        if (dist > 1e-4f) { ux = dx / dist; uy = dy / dist; }
        D2LinearWave w{};
        w.effect_id = D2_FX_DP_CRYPT_SWARM;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = ux * 1100.0f;
        w.vy = uy * 1100.0f;
        w.start_radius = 110.0f;
        w.end_radius = 300.0f;
        w.max_dist = 900.0f;
        w.dmg = dmg[r];
        w.apply_mod_id = D2_MOD_DP_SILENCE;
        w.apply_mod_dur = 0.5f;
        w.apply_state_mask = 0u;
        w.apply_ms_pct = -0.20f;
        if (ext) d2_wave_spawn(ext->waves, &w);
        return 1;
    }

    if (slot == 1) {
        /* Silence: AoE SILENCE modifier around target point. */
        static const float duration[4] = { 3.5f, 4.0f, 4.5f, 5.0f };
        if (r > 3) r = 3;
        float cx = tx, cy = ty;
        if (cx == 0.0f && cy == 0.0f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive) {
                cx = env->heroes[target_idx].x;
                cy = env->heroes[target_idx].y;
            } else {
                cx = h->x;
                cy = h->y;
            }
        }
        const float rad2 = 450.0f * 450.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - cx, dy = e->y - cy;
            if (dx * dx + dy * dy > rad2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_DP_SILENCE;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = duration[r];
            m.state_mask = D2_STATE_SILENCED;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }

    if (slot == 2) {
        /* Spirit Siphon: periodic magic drain on target + periodic self heal + slow. */
        static const float dps[4] = { 25.0f, 50.0f, 75.0f, 100.0f };
        if (r > 3) r = 3;
        int target = target_idx;
        if (target < 0 || target >= D2_MAX_HEROES ||
            !env->heroes[target].alive || env->heroes[target].max_hp <= 0.0f ||
            env->heroes[target].team == h->team) {
            target = -1;
            float best = 500.0f * 500.0f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; target = i; }
            }
        }
        if (target < 0) return 0;
        float tick = dps[r] * 0.25f; /* 0.25s tick interval */
        D2Modifier drain{};
        drain.mod_id = D2_MOD_DP_SPIRIT_SIPHON;
        drain.caster_slot = (int8_t)caster;
        drain.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        drain.duration = 6.0f;
        drain.tick_interval = 0.25f;
        drain.dot_dmg = tick;
        drain.dot_dmg_type = D2_DMG_MAGICAL;
        drain.delta_ms_pct = -0.20f;
        d2_hc_apply_mod(env, ext, target, &drain);
        D2Modifier heal{};
        heal.mod_id = D2_MOD_DP_SPIRIT_SIPHON_HEAL;
        heal.caster_slot = (int8_t)caster;
        heal.flags = 0;
        heal.duration = 6.0f;
        heal.tick_interval = 0.25f;
        heal.dot_dmg = -(tick * d2_hero_death_prophet_siphon_heal_pct());
        heal.dot_dmg_type = D2_DMG_MAGICAL;
        d2_hc_apply_mod(env, ext, caster, &heal);
        return 1;
    }

    /* slot == 3: Exorcism periodic physical spirits D2Thinker + self marker. */
    static const float avg_dmg[3] = { 65.0f, 68.0f, 71.0f };
    if (r > 2) r = 2;
    D2Modifier exo{};
    exo.mod_id = D2_MOD_DP_EXORCISM;
    exo.caster_slot = (int8_t)caster;
    exo.flags = 0;
    exo.duration = 40.0f;
    d2_hc_apply_mod(env, ext, caster, &exo);
    D2Thinker t{};
    t.effect_id = D2_FX_DP_EXORCISM;
    t.team = h->team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = D2_DMG_PHYSICAL;
    t.pierces_bkb = 0;
    t.x = h->x;
    t.y = h->y;
    t.radius = 700.0f;
    t.delay = 0.0f;
    t.duration = 40.0f;
    t.interval = 0.25f; /* ghost_spawn_rate */
    t.dmg = avg_dmg[r];
    t.apply_mod_id = 0u;
    t.apply_mod_dur = 0.0f;
    t.apply_state_mask = 0u;
    t.apply_ms_pct = 0.0f;
    if (ext) d2_thinker_spawn(ext->thinkers, &t);
    return 1;
}

#endif /* DOTA2_HERO_DEATH_PROPHET_CUH */
