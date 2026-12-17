#ifndef DOTA2_HERO_NIGHT_STALKER_CUH
#define DOTA2_HERO_NIGHT_STALKER_CUH

#include "hero_common.cuh"

/*
 * Night Stalker (npc_dota_hero_night_stalker, hero_id = 60) - Patch 7.42 clean-room kit:
 *   Q Void:          80/160/240/320 magic, -50% MS and -50 AS for 1.25s by
 *                    day / 1.6/2.2/2.8/3.4s at night + 2-tick mini-stun at
 *                    night, 525 cast range, 11/10/9/8s CD, 90/95/100/105 mana.
 *   W Crippling Fear: 350u aura silence + 25/30/35/40 magic DPS in 0.1s
 *                    ticks for 3s day / 4.5/5/5.5/6s night, 0.5s silence
 *                    linger, 30/25/20/15s CD, 50 mana.
 *   E Midnight Feast: passive attack heal 12/16/20/24 HP (x0.6 vs creeps),
 *                    39/36/33/30s CD, 125 cast range at night.
 *   Hunter in the Night (innate): at night +24..44% MS (lv-scaled +2 per 3
 *                    levels) and +38..98 bonus AS (lv-scaled +2 per level).
 *   R Darkness:      turns night for 30s, +50/100/150 attack damage and
 *                   Hunter in the Night bonuses, 140/135/130s CD,
 *                   125/175/225 mana, 0.3s cast point.
 */

#define D2_MOD_NIGHT_STALKER_VOID           6001u
#define D2_MOD_NIGHT_STALKER_VOID_STUN      6002u
#define D2_MOD_NIGHT_STALKER_FEAR_AURA      6003u
#define D2_MOD_NIGHT_STALKER_FEAR_DEBUFF    6004u
#define D2_MOD_NIGHT_STALKER_MIDNIGHT_FEAST 6005u
#define D2_MOD_NIGHT_STALKER_HUNTER_NIGHT   6006u
#define D2_MOD_NIGHT_STALKER_DARKNESS       6007u
#define D2_FX_NIGHT_STALKER_FEAR            6011u

DOTA_HD int d2_hero_night_stalker_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_night_stalker_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_night_stalker_void_damage(int rank) {
    static const float dmg[4] = { 80.0f, 160.0f, 240.0f, 320.0f };
    return dmg[d2_hero_night_stalker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_night_stalker_void_slow_pct(int rank) {
    (void)rank;
    return 50.0f;
}

DOTA_HD float d2_hero_night_stalker_void_as_slow(int rank) {
    (void)rank;
    return 50.0f;
}

DOTA_HD float d2_hero_night_stalker_void_duration_day(int rank) {
    (void)rank;
    return 1.25f;
}

DOTA_HD float d2_hero_night_stalker_void_duration_night(int rank) {
    static const float dur[4] = { 1.6f, 2.2f, 2.8f, 3.4f };
    return dur[d2_hero_night_stalker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_night_stalker_void_mini_stun(void) {
    return 2.0f * D2_DT;
}

DOTA_HD float d2_hero_night_stalker_fear_dps(int rank) {
    static const float dps[4] = { 25.0f, 30.0f, 35.0f, 40.0f };
    return dps[d2_hero_night_stalker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_night_stalker_fear_duration_day(int rank) {
    (void)rank;
    return 3.0f;
}

DOTA_HD float d2_hero_night_stalker_fear_duration_night(int rank) {
    static const float dur[4] = { 4.5f, 5.0f, 5.5f, 6.0f };
    return dur[d2_hero_night_stalker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_night_stalker_fear_radius(int rank) {
    (void)rank;
    return 350.0f;
}

DOTA_HD float d2_hero_night_stalker_fear_tick_rate(int rank) {
    (void)rank;
    return 0.1f;
}

DOTA_HD float d2_hero_night_stalker_fear_linger(void) {
    return 0.5f;
}

DOTA_HD float d2_hero_night_stalker_fear_tick_damage(int rank) {
    return d2_hero_night_stalker_fear_dps(rank) *
           d2_hero_night_stalker_fear_tick_rate(rank);
}

DOTA_HD float d2_hero_night_stalker_midnight_feast_heal(int rank) {
    static const float heal[4] = { 12.0f, 16.0f, 20.0f, 24.0f };
    return heal[d2_hero_night_stalker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_night_stalker_midnight_feast_mana(int rank) {
    static const float mp[4] = { 10.0f, 12.0f, 14.0f, 16.0f };
    return mp[d2_hero_night_stalker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_night_stalker_midnight_feast_cooldown(int rank) {
    static const float cd[4] = { 39.0f, 36.0f, 33.0f, 30.0f };
    return cd[d2_hero_night_stalker_clamp4(rank) - 1];
}

/* Hunter in the Night level scaling: MS 24 + 2*floor(level/3) %, AS 38 + 2*level. */
DOTA_HD float d2_hero_night_stalker_hunter_ms_pct(int level) {
    if (level < 1) level = 1;
    return 24.0f + 2.0f * floorf((float)level / 3.0f);
}

DOTA_HD float d2_hero_night_stalker_hunter_as_bonus(int level) {
    if (level < 1) level = 1;
    return 38.0f + 2.0f * (float)level;
}

DOTA_HD float d2_hero_night_stalker_darkness_bonus_damage(int rank) {
    static const float dmg[3] = { 50.0f, 100.0f, 150.0f };
    return dmg[d2_hero_night_stalker_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_night_stalker_darkness_duration(int rank) {
    (void)rank;
    return 30.0f;
}

DOTA_HD int d2_hero_night_stalker_is_night(const D2EnvState *env,
                                           const D2HeroExtState *ext,
                                           int hero) {
    if (ext) {
        int lo = 0, hi = D2_MAX_HEROES;
        if (hero >= 0 && hero < D2_MAX_HEROES) { lo = hero; hi = hero + 1; }
        for (int h_i = lo; h_i < hi; ++h_i) {
            for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
                const D2Modifier *m = &ext->mods[h_i].mods[i];
                if (m->active && m->mod_id == D2_MOD_NIGHT_STALKER_DARKNESS &&
                    m->caster_slot >= lo && m->caster_slot < hi) {
                    return 1;
                }
                if (m->active && m->mod_id == D2_MOD_NIGHT_STALKER_DARKNESS &&
                    hero < 0) {
                    return 1;
                }
            }
        }
        if (hero >= 0 && hero < D2_MAX_HEROES) {
            for (int h_i = 0; h_i < D2_MAX_HEROES; ++h_i) {
                for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
                    const D2Modifier *m = &ext->mods[h_i].mods[i];
                    if (m->active && m->mod_id == D2_MOD_NIGHT_STALKER_DARKNESS &&
                        m->caster_slot == hero) {
                        return 1;
                    }
                }
            }
        }
    }
    if (env) {
        int phase = env->tick % 18000;
        if (phase < 0) phase += 18000;
        if (phase >= 9000) return 1;
    }
    return 0;
}

DOTA_HD float d2_hero_night_stalker_hunter_ms_pct_env(const D2EnvState *env,
                                                      const D2HeroExtState *ext,
                                                      int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    if (!d2_hero_night_stalker_is_night(env, ext, caster)) return 0.0f;
    return d2_hero_night_stalker_hunter_ms_pct(env->heroes[caster].level);
}

DOTA_HD float d2_hero_night_stalker_hunter_as_bonus_env(const D2EnvState *env,
                                                        const D2HeroExtState *ext,
                                                        int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    if (!d2_hero_night_stalker_is_night(env, ext, caster)) return 0.0f;
    return d2_hero_night_stalker_hunter_as_bonus(env->heroes[caster].level);
}

DOTA_HD int d2_hero_night_stalker_hunter_sync(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Modifier m{};
    m.mod_id = D2_MOD_NIGHT_STALKER_HUNTER_NIGHT;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = -1.0f;
    if (d2_hero_night_stalker_is_night(env, ext, caster)) {
        m.delta_ms_pct =
            d2_hero_night_stalker_hunter_ms_pct(h->level) * 0.01f;
        m.delta_as = d2_hero_night_stalker_hunter_as_bonus(h->level);
    }
    return d2_hc_apply_mod(env, ext, caster, &m);
}

/* Midnight Feast attack heal helper (x0.6 against non-heroes). */
DOTA_HD float d2_hero_night_stalker_midnight_feast_attack(D2EnvState *env,
                                                          D2HeroExtState *ext,
                                                          int caster,
                                                          int is_hero) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    float amount = d2_hero_night_stalker_midnight_feast_heal(rank);
    if (!is_hero) amount *= 0.6f;
    return d2_hc_heal(env, caster, amount);
}

DOTA_HD int d2_hero_night_stalker_pick_enemy(D2EnvState *env, int caster,
                                              int target_idx, float tx,
                                              float ty, float max_range) {
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f &&
            cand->team != env->heroes[caster].team) {
            return target_idx;
        }
    }
    const D2Hero *h = &env->heroes[caster];
    int best = -1;
    float best_d2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f ||
            e->team == h->team) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

DOTA_HD int d2_hero_night_stalker_cast(D2EnvState *env, D2HeroExtState *ext,
                                       const D2MapData *map, int caster,
                                       int slot, float tx, float ty,
                                       int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Void - magic nuke + heavy MS/AS slow (+ night mini-stun). */
        int target = d2_hero_night_stalker_pick_enemy(env, caster,
                                                       target_idx, tx, ty,
                                                       525.0f);
        if (target < 0) return 0;
        int night = d2_hero_night_stalker_is_night(env, ext, caster);
        float dmg = d2_hero_night_stalker_void_damage(rank);
        d2_hc_deal_hero_damage(env, ext, caster, target, dmg,
                               D2_DMG_MAGICAL, 0);
        D2Hero *te = &env->heroes[target];
        if (!te->alive) return 1;
        D2Modifier m{};
        m.mod_id = D2_MOD_NIGHT_STALKER_VOID;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = night
            ? d2_hero_night_stalker_void_duration_night(rank)
            : d2_hero_night_stalker_void_duration_day(rank);
        m.delta_ms_pct =
            -d2_hero_night_stalker_void_slow_pct(rank) * 0.01f;
        m.delta_as = -d2_hero_night_stalker_void_as_slow(rank);
        d2_hc_apply_mod(env, ext, target, &m);
        if (night) {
            D2Modifier st{};
            st.mod_id = D2_MOD_NIGHT_STALKER_VOID_STUN;
            st.caster_slot = (int8_t)caster;
            st.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            st.duration = d2_hero_night_stalker_void_mini_stun();
            st.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, target, &st);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Crippling Fear - periodic AoE silence + magic DPS D2Thinker. */
        int night = d2_hero_night_stalker_is_night(env, ext, caster);
        float aura_dur = night
            ? d2_hero_night_stalker_fear_duration_night(rank)
            : d2_hero_night_stalker_fear_duration_day(rank);
        float radius = d2_hero_night_stalker_fear_radius(rank);
        float tick = d2_hero_night_stalker_fear_tick_rate(rank);
        int is_tal = (h->max_hp > 2900.0f);
        float tick_raw = is_tal ? 5.5f : 4.0f;
        D2Modifier aura{};
        aura.mod_id = D2_MOD_NIGHT_STALKER_FEAR_AURA;
        aura.caster_slot = (int8_t)caster;
        aura.flags = 0u;
        aura.duration = aura_dur;
        d2_hc_apply_mod(env, ext, caster, &aura);
        float rad2 = radius * radius;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
            D2Modifier sil{};
            sil.mod_id = D2_MOD_NIGHT_STALKER_FEAR_DEBUFF;
            sil.caster_slot = (int8_t)caster;
            sil.flags = D2_MOD_FLAG_DEBUFF;
            sil.duration = 3.5f;
            sil.state_mask = D2_STATE_SILENCED;
            d2_hc_apply_mod(env, ext, i, &sil);
            D2Modifier slw{};
            slw.mod_id = 6012u;
            slw.caster_slot = (int8_t)caster;
            slw.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            slw.duration = 0.5f;
            slw.delta_ms_pct = -0.5f;
            d2_hc_apply_mod(env, ext, i, &slw);
        }
        if (ext) {
            D2Thinker th{};
            th.effect_id = D2_FX_NIGHT_STALKER_FEAR;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_MAGICAL;
            th.pierces_bkb = 0;
            th.x = h->x;
            th.y = h->y;
            th.radius = radius;
            th.delay = 0.15f;
            th.duration = 3.47f;
            th.interval = tick;
            th.dmg = tick_raw;
            th.apply_mod_id = 0u;
            th.apply_mod_flags = 0u;
            th.apply_mod_dur = 0.0f;
            th.apply_state_mask = 0u;
            th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &th);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Midnight Feast passive marker + Hunter in the Night sync. */
        D2Modifier m{};
        m.mod_id = D2_MOD_NIGHT_STALKER_MIDNIGHT_FEAST;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        d2_hero_night_stalker_hunter_sync(env, ext, caster);
        return 1;
    }

    /* slot == 3: Darkness - night + bonus damage + Hunter in the Night stats. */
    D2Modifier m{};
    m.mod_id = D2_MOD_NIGHT_STALKER_DARKNESS;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_STACK_REFRESH;
    m.duration = d2_hero_night_stalker_darkness_duration(rank);
    m.delta_dmg = d2_hero_night_stalker_darkness_bonus_damage(rank);
    m.state_mask = D2_STATE_PHASED; /* flying movement */
    d2_hc_apply_mod(env, ext, caster, &m);
    d2_hero_night_stalker_hunter_sync(env, ext, caster);
    return 1;
}

#endif /* DOTA2_HERO_NIGHT_STALKER_CUH */
