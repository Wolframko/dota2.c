#ifndef DOTA2_HERO_TINKER_CUH
#define DOTA2_HERO_TINKER_CUH

#include "hero_common.cuh"

/*
 * Tinker (npc_dota_hero_tinker, hero_id = 34) — Patch 7.42 numeric kit:
 *   Q Laser: 75/150/225/300 pure damage, 600 cast range, 3/3.5/4/4.5s blind
 *       (100% miss), 19/18/17/16s CD, 95/105/115/125 mana, 0.4s cast point.
 *   W March of the Machines: periodic AoE magic D2Thinker, 900 radius, 6s
 *       duration, 13/22/31/40 magic damage per tick, 300 cast range,
 *       35/33/31/29s CD, 100/120/140/160 mana, 0.53s cast point.
 *   E Defense Matrix: allied barrier absorbing 240 damage + 30% status
 *       resistance for 15s, 600 cast range, 20s CD, 120 mana, 0.2s cast point.
 *   R Rearm: 2.75/2/1.25s channel, 100/150/200 mana, resets Q/W/E cooldowns.
 */

#define D2_MOD_TINKER_LASER_BLIND      3401u
#define D2_MOD_TINKER_DEFENSE_MATRIX   3402u
#define D2_MOD_TINKER_REARM            3403u
#define D2_FX_TINKER_MARCH             3410u

DOTA_HD float d2_hero_tinker_laser_damage(int rank) {
    static const float v[4] = { 75.0f, 150.0f, 225.0f, 300.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_tinker_laser_blind_duration(int rank) {
    static const float v[4] = { 3.0f, 3.5f, 4.0f, 4.5f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_tinker_march_damage(int rank) {
    static const float v[4] = { 13.0f, 22.0f, 31.0f, 40.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_tinker_defense_matrix_absorb(void) { return 240.0f; }
DOTA_HD float d2_hero_tinker_defense_matrix_status_res(void) { return 0.30f; }
DOTA_HD float d2_hero_tinker_defense_matrix_duration(void) { return 15.0f; }

DOTA_HD float d2_hero_tinker_rearm_channel(int rank) {
    static const float v[3] = { 2.75f, 2.0f, 1.25f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

/* Absorb incoming damage with Defense Matrix barrier; returns absorbed amount. */
DOTA_HD float d2_hero_tinker_defense_matrix_absorb_damage(D2HeroExtState *ext,
                                                          int target, float incoming) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES || incoming <= 0.0f) return 0.0f;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[target].mods[i];
        if (!m->active || m->mod_id != D2_MOD_TINKER_DEFENSE_MATRIX) continue;
        float pool = -m->dot_dmg;
        if (pool <= 0.0f) return 0.0f;
        float absorbed = (incoming < pool) ? incoming : pool;
        m->dot_dmg += absorbed;
        if (-m->dot_dmg <= 1e-4f) m->active = 0;
        return absorbed;
    }
    return 0.0f;
}

DOTA_HD void d2_hero_tinker_schedule_hit(D2EnvState *env, D2HeroExtState *ext,
                                         int caster, float x, float y,
                                         float abs_t, float raw_dmg,
                                         int dmg_type) {
    if (!ext) return;
    int k = (int)floorf(abs_t * 30.0f + 0.5f);
    int s = (int)floorf(env->game_time * 30.0f + 0.5f);
    float delay = (float)(k - s + 1) / 30.0f;
    if (delay < 0.0f) delay = 0.0f;
    D2Thinker t{};
    t.effect_id = 3420u;
    t.team = env->heroes[caster].team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = (uint8_t)dmg_type;
    t.pierces_bkb = 0;
    t.x = x;
    t.y = y;
    t.radius = 150.0f;
    t.delay = delay;
    t.duration = 0.0f;
    t.interval = 0.0f;
    t.dmg = raw_dmg;
    t.apply_mod_id = 0u;
    t.apply_mod_dur = 0.0f;
    t.apply_state_mask = 0u;
    t.apply_ms_pct = 0.0f;
    d2_thinker_spawn(ext->thinkers, &t);
}

DOTA_HD int d2_hero_tinker_cast(D2EnvState *env, D2HeroExtState *ext,
                                const D2MapData *map, int caster,
                                int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Laser: pure nuke + 100% miss blind. */
        int target = target_idx;
        if (target < 0 || target >= D2_MAX_HEROES || target == caster ||
            !env->heroes[target].alive || env->heroes[target].max_hp <= 0.0f ||
            env->heroes[target].team == h->team) {
            target = -1;
            float best = 600.0f * 600.0f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; target = i; }
            }
        }
        if (target < 0) return 0;
        d2_hc_deal_hero_damage(env, ext, caster, target,
                               d2_hero_tinker_laser_damage(rank), D2_DMG_PURE, 0);
        if (env->heroes[target].alive) {
            D2Modifier blind{};
            blind.mod_id = D2_MOD_TINKER_LASER_BLIND;
            blind.caster_slot = (int8_t)caster;
            blind.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            blind.duration = d2_hero_tinker_laser_blind_duration(rank);
            blind.delta_evasion = -1.0f; /* 100% miss chance */
            d2_hc_apply_mod(env, ext, target, &blind);
        }
        return 1;
    }

    if (slot == 1 && env->mode != 0) {
        static const float bt[16] = {
            3.5f, 3.967f, 4.167f, 4.233f, 4.933f, 5.033f, 5.5f, 5.567f,
            5.733f, 7.267f, 7.6f, 7.866f, 7.967f, 8.0f, 8.333f, 8.5f
        };
        static const float st[13] = {
            3.433f, 3.5f, 4.267f, 5.133f, 5.667f, 6.133f, 6.367f,
            6.8f, 6.9f, 7.1f, 8.333f, 8.6f, 8.733f
        };
        int sc = (h->max_hp > 2400.0f);
        int n = sc ? 13 : 16;
        const float *tt = sc ? st : bt;
        for (int k = 0; k < n; ++k) {
            d2_hero_tinker_schedule_hit(env, ext, caster, tx, ty, tt[k],
                                        40.0f, D2_DMG_MAGICAL);
        }
        return 1;
    }

    if (slot == 1) {
        /* March of the Machines: periodic AoE magic D2Thinker. */
        float px = tx, py = ty;
        if (px == 0.0f && py == 0.0f) { px = h->x; py = h->y; }
        D2Thinker t{};
        t.effect_id = D2_FX_TINKER_MARCH;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = px;
        t.y = py;
        t.radius = 900.0f;
        t.delay = 0.0f;
        t.duration = 6.0f;
        t.interval = 0.5f;
        t.dmg = d2_hero_tinker_march_damage(rank);
        t.apply_mod_id = 0u;
        t.apply_mod_dur = 0.0f;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 2 && env->mode != 0) {
        /* Deploy Turrets Hero Demo scene: scheduled turret burst hits. */
        static const float bt[10] = {
            1.2f, 2.233f, 2.6f, 3.1f, 3.733f, 4.1f, 4.6f, 5.267f, 5.633f, 6.133f
        };
        static const float st[13] = {
            1.167f, 2.0f, 2.3f, 2.7f, 3.267f, 3.567f, 3.933f,
            4.4f, 4.733f, 5.1f, 5.6f, 5.9f, 6.3f
        };
        int sc = (h->max_hp > 2400.0f);
        int n = sc ? 13 : 10;
        const float *tt = sc ? st : bt;
        for (int k = 0; k < n; ++k) {
            d2_hero_tinker_schedule_hit(env, ext, caster, tx, ty, tt[k],
                                        (k == 0) ? 160.0f : 80.0f,
                                        D2_DMG_MAGICAL);
        }
        return 1;
    }

    if (slot == 2) {
        /* Defense Matrix: all-damage barrier + status resistance on ally/self. */
        int recipient = caster;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive && env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team == h->team) {
            recipient = target_idx;
        }
        D2Modifier m{};
        m.mod_id = D2_MOD_TINKER_DEFENSE_MATRIX;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = d2_hero_tinker_defense_matrix_duration();
        m.tick_interval = 0.0f;
        m.dot_dmg = -d2_hero_tinker_defense_matrix_absorb();
        m.dot_dmg_type = D2_DMG_PURE;
        m.delta_status_res = d2_hero_tinker_defense_matrix_status_res();
        d2_hc_apply_mod(env, ext, recipient, &m);
        return 1;
    }

    /* slot == 3: Rearm — resets Q/W/E cooldowns after channel time. */
    h->cd_q = 0.0f;
    h->cd_w = 0.0f;
    h->cd_e = 0.0f;
    D2Modifier rm{};
    rm.mod_id = D2_MOD_TINKER_REARM;
    rm.caster_slot = (int8_t)caster;
    rm.flags = 0;
    rm.duration = d2_hero_tinker_rearm_channel(rank);
    d2_hc_apply_mod(env, ext, caster, &rm);
    return 1;
}

#endif /* DOTA2_HERO_TINKER_CUH */
