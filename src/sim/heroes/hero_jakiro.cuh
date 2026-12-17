#ifndef DOTA2_HERO_JAKIRO_CUH
#define DOTA2_HERO_JAKIRO_CUH

#include "hero_common.cuh"

/*
 * Jakiro (npc_dota_hero_jakiro, hero_id = 64) - Patch 7.42 clean-room kit:
 *   Q Dual Breath: 850 range, speed 1050, radius 150 -> 275 magic wave,
 *       20/40/60/80 burn DPS for 5s (0.5s ticks), -25/-30/-35/-40% MS and
 *       -25/-30/-35/-40 AS, 135/150/165/180 mana, 12/11/10/9s CD.
 *   W Ice Path: 0.2s delay AoE (150 radius), 50 magic + 1.25/1.5/1.75/2.0s
 *       stun, 100 mana, 20/17/14/11s CD, path persists 3/3.5/4/4.5s.
 *   E Liquid Fire (Frost helper): 300 radius 12/24/36/48 DPS for 5s
 *       (0.5s ticks) + -30/-40/-50/-60 AS; Liquid Frost 8/16/24/32 DPS +
 *       15/20/25/30% MS slow.
 *   R Macropyre: 100/140/180 DPS magic (0.5s ticks) in 500-wide 1400 range
 *       line for 10s + 1s linger, 225/325/425 mana, 90/80/70s CD.
 */

#define D2_MOD_JAKIRO_DUAL_BREATH      6401u
#define D2_MOD_JAKIRO_ICE_PATH_STUN    6402u
#define D2_MOD_JAKIRO_LIQUID_FIRE      6403u
#define D2_MOD_JAKIRO_LIQUID_ICE       6404u
#define D2_MOD_JAKIRO_MACROPYRE        6405u
#define D2_FX_JAKIRO_DUAL_BREATH       6410u
#define D2_FX_JAKIRO_ICE_PATH          6411u
#define D2_FX_JAKIRO_MACROPYRE         6412u

/* Fill the Dual Breath burn + MS/AS slow modifier for current rank. */
DOTA_HD int d2_hero_jakiro_dual_breath_modifier(const D2EnvState *env,
                                                 const D2HeroExtState *ext,
                                                 int caster, D2Modifier *out) {
    if (!env || !out) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 0);
    if (rank <= 0) return 0;
    if (rank > 4) rank = 4;
    int r = rank - 1;
    static const float burn_dps[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
    static const float slow_ms[4] = { -0.25f, -0.30f, -0.35f, -0.40f };
    static const float slow_as[4] = { -25.0f, -30.0f, -35.0f, -40.0f };
    *out = D2Modifier{};
    out->mod_id = D2_MOD_JAKIRO_DUAL_BREATH;
    out->caster_slot = (int8_t)caster;
    out->flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    out->duration = 5.0f;
    out->tick_interval = 0.5f;
    out->dot_dmg = burn_dps[r] * 0.5f;
    out->dot_dmg_type = D2_DMG_MAGICAL;
    out->delta_ms_pct = slow_ms[r];
    out->delta_as = slow_as[r];
    return 1;
}

/* Liquid Fire AoE burn + attack speed slow around (cx, cy), radius 300. */
DOTA_HD int d2_hero_jakiro_liquid_fire_apply(D2EnvState *env,
                                              D2HeroExtState *ext,
                                              int caster, float cx, float cy) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    if (rank > 4) rank = 4;
    int r = rank - 1;
    static const float dps[4] = { 12.0f, 24.0f, 36.0f, 48.0f };
    static const float slow_as[4] = { -30.0f, -40.0f, -50.0f, -60.0f };
    const float rad2 = 300.0f * 300.0f;
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - cx, dy = e->y - cy;
        if (dx * dx + dy * dy > rad2) continue;
        ++hits;
        D2Modifier m{};
        m.mod_id = D2_MOD_JAKIRO_LIQUID_FIRE;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = 5.0f;
        m.tick_interval = 0.5f;
        m.dot_dmg = dps[r] * 0.5f;
        m.dot_dmg_type = D2_DMG_MAGICAL;
        m.delta_as = slow_as[r];
        d2_hc_apply_mod(env, ext, i, &m);
    }
    return hits;
}

/* Liquid Frost helper: single-target chill DoT + movement slow. */
DOTA_HD int d2_hero_jakiro_liquid_ice_apply(D2EnvState *env,
                                             D2HeroExtState *ext,
                                             int caster, int target) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    if (rank > 4) rank = 4;
    int r = rank - 1;
    static const float dps[4] = { 8.0f, 16.0f, 24.0f, 32.0f };
    static const float slow_ms[4] = { -0.15f, -0.20f, -0.25f, -0.30f };
    D2Modifier m{};
    m.mod_id = D2_MOD_JAKIRO_LIQUID_ICE;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    m.duration = 5.0f;
    m.tick_interval = 0.5f;
    m.dot_dmg = dps[r] * 0.5f;
    m.dot_dmg_type = D2_DMG_MAGICAL;
    m.delta_ms_pct = slow_ms[r];
    return d2_hc_apply_mod(env, ext, target, &m);
}

DOTA_HD int d2_hero_jakiro_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Dual Breath: linear magic wave + burn/(MS & AS) slow modifier. */
        static const float slow_ms[4] = { -0.25f, -0.30f, -0.35f, -0.40f };
        if (env->mode != 0) {
            int rr = r > 3 ? 3 : r;
            int tal = (h->attack_range > 500.0f);
            float raw_tick = (tal ? 160.0f : 80.0f) * 0.5f;
            if (r < 2) raw_tick = (tal ? 40.0f : 20.0f) * 0.5f;
            if (r == 2) raw_tick = (tal ? 120.0f : 60.0f) * 0.5f;
            static const int tick_off[10] = { 17, 32, 47, 62, 77, 92, 107, 122, 137, 152 };
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                D2Modifier sm{};
                sm.mod_id = D2_MOD_JAKIRO_DUAL_BREATH;
                sm.caster_slot = (int8_t)caster;
                sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                sm.duration = 5.0f;
                sm.tick_interval = 0.0f;
                sm.dot_dmg = 0.0f;
                sm.delta_ms_pct = slow_ms[rr];
                sm.delta_as = -25.0f - 5.0f * (float)rr;
                d2_hc_apply_mod(env, ext, i, &sm);
                for (int j = 0; j < 10; ++j) {
                    D2Thinker bt{};
                    bt.effect_id = D2_FX_JAKIRO_DUAL_BREATH + 1u;
                    bt.team = h->team;
                    bt.caster_slot = (int8_t)caster;
                    bt.dmg_type = D2_DMG_MAGICAL;
                    bt.pierces_bkb = 0;
                    bt.x = e->x;
                    bt.y = e->y;
                    bt.radius = 220.0f;
                    bt.delay = ((float)tick_off[j] + 0.5f) * (1.0f / 30.0f);
                    bt.duration = 0.0f;
                    bt.interval = 0.0f;
                    bt.dmg = raw_tick;
                    d2_thinker_spawn(ext->thinkers, &bt);
                }
            }
            return 1;
        }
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
        w.effect_id = D2_FX_JAKIRO_DUAL_BREATH;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = ux * 1050.0f;
        w.vy = uy * 1050.0f;
        w.start_radius = 150.0f;
        w.end_radius = 275.0f;
        w.max_dist = 850.0f;
        w.dmg = 0.0f;
        w.apply_mod_id = D2_MOD_JAKIRO_DUAL_BREATH;
        w.apply_mod_dur = 5.0f;
        w.apply_state_mask = 0u;
        w.apply_ms_pct = slow_ms[r];
        if (ext) d2_wave_spawn(ext->waves, &w);

        /* Apply burn/slow to enemies in the breath path. */
        if (ext) {
            D2Modifier m{};
            if (d2_hero_jakiro_dual_breath_modifier(env, ext, caster, &m)) {
                for (int i = 0; i < D2_MAX_HEROES; ++i) {
                    D2Hero *e = &env->heroes[i];
                    if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                    float ex = e->x - h->x, ey = e->y - h->y;
                    float fwd = ex * ux + ey * uy;
                    if (fwd < 0.0f || fwd > 850.0f) continue;
                    float lat = fabsf(-ex * uy + ey * ux);
                    float rad = 150.0f + (275.0f - 150.0f) * (fwd / 850.0f);
                    if (lat > rad) continue;
                    d2_hc_apply_mod(env, ext, i, &m);
                }
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* Ice Path: delayed AoE magic damage + stun D2Thinker. */
        static const float stun[4] = { 1.25f, 1.5f, 1.75f, 2.0f };
        static const float path_dur[4] = { 3.0f, 3.5f, 4.0f, 4.5f };
        if (r > 3) r = 3;
        int tal = (env->mode != 0 && h->attack_range > 500.0f);
        D2Thinker t{};
        t.effect_id = D2_FX_JAKIRO_ICE_PATH;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        t.x = tx;
        t.y = ty;
        t.radius = 150.0f;
        t.delay = 0.2f;
        t.duration = path_dur[r];
        t.interval = 0.0f;
        t.dmg = tal ? 150.0f : 50.0f;
        t.apply_mod_id = D2_MOD_JAKIRO_ICE_PATH_STUN;
        t.apply_mod_dur = tal ? 2.4f : stun[r];
        t.apply_state_mask = D2_STATE_STUNNED;
        t.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 2) {
        /* Liquid Fire: AoE burn DoT + attack speed slow around target. */
        int target = target_idx;
        if (target < 0 || target >= D2_MAX_HEROES ||
            !env->heroes[target].alive || env->heroes[target].max_hp <= 0.0f ||
            env->heroes[target].team == h->team) {
            target = -1;
            float best = 600.0f * 600.0f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; target = i; }
            }
        }
        if (target < 0) return 0;
        d2_hero_jakiro_liquid_fire_apply(env, ext, caster,
                                         env->heroes[target].x,
                                         env->heroes[target].y);
        return 1;
    }

    /* slot == 3: Macropyre periodic AoE magic D2Thinker. */
    static const float dps[3] = { 100.0f, 140.0f, 180.0f };
    if (r > 2) r = 2;
    int sc = (env->mode != 0 && h->max_hp > 2800.0f);
    int tal = (env->mode != 0 && h->attack_range > 500.0f);
    float mdps = dps[r];
    if (tal) mdps += 25.0f;
    D2Thinker t{};
    t.effect_id = D2_FX_JAKIRO_MACROPYRE;
    t.team = h->team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = sc ? D2_DMG_PURE : D2_DMG_MAGICAL;
    t.pierces_bkb = sc ? 1u : 0u;
    t.x = tx;
    t.y = ty;
    t.radius = 250.0f; /* 500u path width */
    t.delay = 0.0f;
    t.duration = sc ? 12.0f : 11.0f;
    t.interval = 0.5f;
    t.dmg = mdps * 0.5f;
    t.apply_mod_id = D2_MOD_JAKIRO_MACROPYRE;
    t.apply_mod_dur = 1.0f;
    t.apply_state_mask = 0u;
    t.apply_ms_pct = 0.0f;
    if (env->mode != 0) {
        t.delay = 0.55f;
        t.apply_mod_id = 0u;
        t.apply_mod_dur = 0.0f;
    }
    if (ext) d2_thinker_spawn(ext->thinkers, &t);
    return 1;
}

#endif /* DOTA2_HERO_JAKIRO_CUH */
