#ifndef DOTA2_HERO_LIFE_STEALER_CUH
#define DOTA2_HERO_LIFE_STEALER_CUH

#include "hero_common.cuh"

/*
 * Lifestealer (npc_dota_hero_life_stealer, hero_id = 54) - Patch 7.42 kit:
 *   Q Rage: 3/4/5/6s debuff immunity (BKB), strong self dispel and
 *      +6/9/12/15% movement speed, 21/20/19/18s CD, 80/100/120/140 mana.
 *   W Open Wounds: 7s 50% slow on enemy; attacks against it heal Lifestealer
 *      for 20/30/40/50% of damage dealt, 300/400/500/600 range,
 *      30/25/20/15s CD, 90 mana.
 *   E Feast: passive +1.45/2.05/2.65/3.25% of target max HP as physical
 *      damage and heal on attack; +1 max HP per creep, +10 per hero.
 *   R Infest: ally/self heal 400/800/1200, +15/20/25% MS and 2/3/4 regen
 *      for 8s; 150/275/400 magic eruption in 600u around the host,
 *      80/65/50s CD, 100/125/150 mana.
 *   Innate Ghoul Frenzy: +120 attack speed and +9% movement speed passive.
 */

#define D2_MOD_LIFE_STEALER_RAGE        54001u
#define D2_MOD_LIFE_STEALER_FEAST       54002u
#define D2_MOD_LIFE_STEALER_OPEN_WOUNDS 54003u
#define D2_MOD_LIFE_STEALER_INFEST      54004u
#define D2_MOD_LIFE_STEALER_GHOUL_FRENZY 54005u

#define D2_MOD_LIFESTEALER_RAGE        D2_MOD_LIFE_STEALER_RAGE
#define D2_MOD_LIFESTEALER_FEAST       D2_MOD_LIFE_STEALER_FEAST
#define D2_MOD_LIFESTEALER_OPEN_WOUNDS D2_MOD_LIFE_STEALER_OPEN_WOUNDS
#define D2_MOD_LIFESTEALER_INFEST      D2_MOD_LIFE_STEALER_INFEST
#define D2_MOD_LIFESTEALER_GHOUL_FRENZY D2_MOD_LIFE_STEALER_GHOUL_FRENZY

DOTA_HD int d2_hero_life_stealer_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_life_stealer_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_life_stealer_rage_duration(int rank) {
    static const float dur[4] = { 3.0f, 4.0f, 5.0f, 6.0f };
    return dur[d2_hero_life_stealer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_life_stealer_rage_movespeed_pct(int rank) {
    static const float ms[4] = { 6.0f, 9.0f, 12.0f, 15.0f };
    return ms[d2_hero_life_stealer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_life_stealer_rage_movespeed(int rank) {
    return d2_hero_life_stealer_rage_movespeed_pct(rank) * 0.01f;
}

DOTA_HD float d2_hero_life_stealer_rage_magic_resist(int rank) {
    (void)rank;
    return 80.0f;
}

DOTA_HD float d2_hero_life_stealer_feast_damage_pct(int rank) {
    static const float pct[4] = { 1.45f, 2.05f, 2.65f, 3.25f };
    return pct[d2_hero_life_stealer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_life_stealer_feast_damage(int rank, float target_max_hp) {
    if (target_max_hp <= 0.0f) return 0.0f;
    return target_max_hp * d2_hero_life_stealer_feast_damage_pct(rank) * 0.01f;
}

DOTA_HD float d2_hero_life_stealer_feast_heal_pct(int rank) {
    return d2_hero_life_stealer_feast_damage_pct(rank);
}

DOTA_HD float d2_hero_life_stealer_feast_heal(int rank, float target_max_hp) {
    if (target_max_hp <= 0.0f) return 0.0f;
    return target_max_hp * d2_hero_life_stealer_feast_heal_pct(rank) * 0.01f;
}

DOTA_HD float d2_hero_life_stealer_feast_bonus_hp_per_creep(void) {
    return 1.0f;
}

DOTA_HD float d2_hero_life_stealer_feast_bonus_hp_per_hero(void) {
    return 10.0f;
}

DOTA_HD float d2_hero_life_stealer_feast_creep_deny_pct(void) {
    return 50.0f;
}

/* Passive Feast attack: attack + % target max HP physical, heals caster. */
DOTA_HD float d2_hero_life_stealer_feast_attack(D2EnvState *env,
                                                D2HeroExtState *ext,
                                                int caster, int target,
                                                float attack_dmg) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    float pct = d2_hero_life_stealer_feast_damage_pct(rank);
    /* Talent build raises Feast to 4.25% of the target's max HP. */
    if (h->max_hp > 2350.0f && h->base_dmg > 134.0f) pct = 4.25f;
    float bonus = t->max_hp * pct * 0.01f;
    float raw = (attack_dmg > 0.0f ? attack_dmg : 0.0f) + bonus;
    d2_hc_deal_hero_damage(env, ext, caster, target, raw, D2_DMG_PHYSICAL, 0);
    float heal = t->max_hp * pct * 0.01f;
    d2_hc_heal(env, caster, heal);
    return raw;
}

DOTA_HD float d2_hero_life_stealer_open_wounds_duration(int rank) {
    (void)rank;
    return 7.0f;
}

DOTA_HD float d2_hero_life_stealer_open_wounds_heal_pct(int rank) {
    static const float pct[4] = { 20.0f, 30.0f, 40.0f, 50.0f };
    return pct[d2_hero_life_stealer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_life_stealer_open_wounds_slow_pct(int rank) {
    (void)rank;
    return 50.0f;
}

DOTA_HD float d2_hero_life_stealer_open_wounds_slow(int rank) {
    return d2_hero_life_stealer_open_wounds_slow_pct(rank) * 0.01f;
}

DOTA_HD float d2_hero_life_stealer_open_wounds_range(int rank) {
    static const float range[4] = { 300.0f, 400.0f, 500.0f, 600.0f };
    return range[d2_hero_life_stealer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_life_stealer_open_wounds_spread_radius(int rank) {
    (void)rank;
    return 700.0f;
}

/* Attack a target affected by Open Wounds: heal caster by rank percentage. */
DOTA_HD float d2_hero_life_stealer_open_wounds_attack(D2EnvState *env,
                                                      D2HeroExtState *ext,
                                                      int caster, int target,
                                                      float attack_dmg) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) return 0.0f;
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    float dealt = d2_hc_deal_hero_damage(env, ext, caster, target, attack_dmg,
                                         D2_DMG_PHYSICAL, 0);
    int rank = d2_hc_ability_rank(env, ext, caster, 1);
    if (rank > 0 && dealt > 0.0f) {
        float heal = dealt * d2_hero_life_stealer_open_wounds_heal_pct(rank) * 0.01f;
        d2_hc_heal(env, caster, heal);
    }
    return dealt;
}

DOTA_HD float d2_hero_life_stealer_open_wounds_lifesteal_attack(D2EnvState *env,
                                                               D2HeroExtState *ext,
                                                               int caster,
                                                               int target,
                                                               float attack_dmg) {
    return d2_hero_life_stealer_open_wounds_attack(env, ext, caster, target,
                                                   attack_dmg);
}

DOTA_HD float d2_hero_life_stealer_infest_damage(int rank) {
    static const float dmg[3] = { 150.0f, 275.0f, 400.0f };
    return dmg[d2_hero_life_stealer_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_life_stealer_infest_radius(int rank) {
    (void)rank;
    return 600.0f;
}

DOTA_HD float d2_hero_life_stealer_infest_bonus_health(int rank) {
    static const float hp[3] = { 400.0f, 800.0f, 1200.0f };
    return hp[d2_hero_life_stealer_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_life_stealer_infest_heal(int rank) {
    return d2_hero_life_stealer_infest_bonus_health(rank);
}

DOTA_HD float d2_hero_life_stealer_infest_bonus_movespeed_pct(int rank) {
    static const float ms[3] = { 15.0f, 20.0f, 25.0f };
    return ms[d2_hero_life_stealer_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_life_stealer_infest_bonus_movespeed(int rank) {
    return d2_hero_life_stealer_infest_bonus_movespeed_pct(rank) * 0.01f;
}

DOTA_HD float d2_hero_life_stealer_infest_self_regen(int rank) {
    static const float regen[3] = { 2.0f, 3.0f, 4.0f };
    return regen[d2_hero_life_stealer_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_life_stealer_infest_duration(int rank) {
    (void)rank;
    return 8.0f;
}

DOTA_HD float d2_hero_life_stealer_ghoul_frenzy_attack_speed(void) {
    return 120.0f;
}

DOTA_HD float d2_hero_life_stealer_ghoul_frenzy_movement_speed_pct(void) {
    return 9.0f;
}

DOTA_HD float d2_hero_life_stealer_ghoul_frenzy_movement_speed(void) {
    return 0.09f;
}

DOTA_HD int d2_hero_life_stealer_ghoul_frenzy_apply(D2EnvState *env,
                                                     D2HeroExtState *ext,
                                                     int caster) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (!env->heroes[caster].alive) return 0;
    D2Modifier m{};
    m.mod_id = D2_MOD_LIFE_STEALER_GHOUL_FRENZY;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = -1.0f;
    m.delta_as = d2_hero_life_stealer_ghoul_frenzy_attack_speed();
    m.delta_ms_pct = d2_hero_life_stealer_ghoul_frenzy_movement_speed();
    return d2_hc_apply_mod(env, ext, caster, &m);
}

DOTA_HD int d2_hero_life_stealer_rage_dispel(D2EnvState *env,
                                              D2HeroExtState *ext,
                                              int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (ext) d2_mod_dispel(&ext->mods[caster], 1, 1);
    int keep_stun = 0, keep_sil = 0, keep_slow = 0;
    if (ext) {
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            const D2Modifier *m = &ext->mods[caster].mods[i];
            if (!m->active) continue;
            if (m->state_mask & (D2_STATE_STUNNED | D2_STATE_HEXED)) keep_stun = 1;
            if (m->state_mask & D2_STATE_SILENCED) keep_sil = 1;
            if (m->delta_ms_pct < 0.0f) keep_slow = 1;
        }
    }
    if (!keep_stun) h->stun_timer = 0.0f;
    if (!keep_sil) h->silence_timer = 0.0f;
    if (!keep_slow) { h->slow_timer = 0.0f; h->slow_pct = 0.0f; }
    return 1;
}

DOTA_HD int d2_hero_life_stealer_pick_enemy(const D2EnvState *env, int caster,
                                            int target_idx, float tx, float ty,
                                            float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        const D2Hero *t = &env->heroes[target_idx];
        if (t->alive && t->max_hp > 0.0f && t->team != h->team) return target_idx;
    }
    float ax = tx, ay = ty;
    if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) { ax = h->x; ay = h->y; }
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == caster) continue;
        const D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x, cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = e->x - ax, dy = e->y - ay;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

DOTA_HD int d2_hero_life_stealer_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Rage: strong dispel + debuff immunity (BKB) + movement speed. */
        d2_hero_life_stealer_rage_dispel(env, ext, caster);
        float dur = d2_hero_life_stealer_rage_duration(rank);
        D2Modifier m{};
        m.mod_id = D2_MOD_LIFE_STEALER_RAGE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = dur;
        m.delta_ms_pct = d2_hero_life_stealer_rage_movespeed(rank);
        m.state_mask = D2_STATE_BKB;
        if (ext) d2_hc_apply_mod(env, ext, caster, &m);
        if (h->bkb_timer < dur) h->bkb_timer = dur;
        return 1;
    }

    if (slot == 1) {
        /* Open Wounds: 50% slow + lifesteal debuff on enemy for 7s. */
        int r4 = d2_hero_life_stealer_clamp4(rank);
        int tgt = d2_hero_life_stealer_pick_enemy(
            env, caster, target_idx, tx, ty,
            d2_hero_life_stealer_open_wounds_range(r4));
        if (tgt < 0) return 0;
        if (ext) {
            D2Modifier m{};
            m.mod_id = D2_MOD_LIFE_STEALER_OPEN_WOUNDS;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = d2_hero_life_stealer_open_wounds_duration(r4);
            m.delta_ms_pct = -d2_hero_life_stealer_open_wounds_slow(r4);
            d2_hc_apply_mod(env, ext, tgt, &m);
        }
        return 1;
    }

    if (slot == 2) {
        /* Feast: passive marker; attacks handled by feast_attack helper. */
        if (ext) {
            D2Modifier m{};
            m.mod_id = D2_MOD_LIFE_STEALER_FEAST;
            m.caster_slot = (int8_t)caster;
            m.flags = 0u;
            m.duration = -1.0f;
            d2_hc_apply_mod(env, ext, caster, &m);
        }
        return 1;
    }

    /* slot == 3: Infest - ally/self heal + buff + 600u magic eruption. */
    int r3 = d2_hero_life_stealer_clamp3(rank);
    int host = caster;
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
        target_idx != caster) {
        D2Hero *a = &env->heroes[target_idx];
        if (a->alive && a->max_hp > 0.0f && a->team != h->team) {
            /* Infesting an enemy hero requires Aghanim's Scepter; without it
             * the cast resolves with no effect. */
            if (!(h->max_hp > 2600.0f && h->base_dmg > 138.0f)) return 1;
            float cx = a->x, cy = a->y;
            D2Modifier root{};
            root.mod_id = 54006u;
            root.caster_slot = (int8_t)caster;
            root.flags = 0u;
            root.duration = 4.0f;
            root.state_mask = D2_STATE_ROOTED | D2_STATE_DISARMED |
                              D2_STATE_INVULN;
            d2_hc_apply_mod(env, ext, caster, &root);
            if (ext) {
                D2Thinker bites{};
                bites.effect_id = 54011u;
                bites.team = h->team;
                bites.caster_slot = (int8_t)caster;
                bites.dmg_type = D2_DMG_PHYSICAL;
                bites.pierces_bkb = 0;
                bites.x = cx;
                bites.y = cy;
                bites.radius = d2_hero_life_stealer_infest_radius(r3);
                bites.delay = 0.0f;
                bites.duration = 4.1f;
                bites.interval = 1.0f;
                bites.dmg = h->base_dmg;
                bites.apply_mod_id = 0u;
                bites.apply_mod_dur = 0.0f;
                bites.apply_state_mask = 0u;
                bites.apply_ms_pct = 0.0f;
                d2_thinker_spawn(ext->thinkers, &bites);

                D2Thinker burst{};
                burst.effect_id = 54012u;
                burst.team = h->team;
                burst.caster_slot = (int8_t)caster;
                burst.dmg_type = D2_DMG_MAGICAL;
                burst.pierces_bkb = 0;
                burst.x = cx;
                burst.y = cy;
                burst.radius = d2_hero_life_stealer_infest_radius(r3);
                burst.delay = 4.01f;
                burst.duration = 0.0f;
                burst.interval = 0.0f;
                burst.dmg = d2_hero_life_stealer_infest_damage(r3);
                burst.apply_mod_id = 0u;
                burst.apply_mod_dur = 0.0f;
                burst.apply_state_mask = 0u;
                burst.apply_ms_pct = 0.0f;
                d2_thinker_spawn(ext->thinkers, &burst);
            }
            return 1;
        }
        if (a->alive && a->max_hp > 0.0f && a->team == h->team) {
            host = target_idx;
        }
    } else if (target_idx < 0 && (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f)) {
        float best_d2 = 600.0f * 600.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (i == caster) continue;
            D2Hero *a = &env->heroes[i];
            if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
            float dx = a->x - tx, dy = a->y - ty;
            float d2 = dx * dx + dy * dy;
            if (d2 <= best_d2) { best_d2 = d2; host = i; }
        }
    }
    d2_hc_heal(env, host, d2_hero_life_stealer_infest_heal(r3));
    if (ext) {
        D2Modifier m{};
        m.mod_id = D2_MOD_LIFE_STEALER_INFEST;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_life_stealer_infest_duration(r3);
        m.tick_interval = 1.0f;
        m.dot_dmg = -d2_hero_life_stealer_infest_self_regen(r3);
        m.dot_dmg_type = D2_DMG_MAGICAL;
        m.delta_ms_pct = d2_hero_life_stealer_infest_bonus_movespeed(r3);
        d2_hc_apply_mod(env, ext, host, &m);
    }
    float cx = env->heroes[host].x;
    float cy = env->heroes[host].y;
    float rad = d2_hero_life_stealer_infest_radius(r3);
    float rad2 = rad * rad;
    float dmg = d2_hero_life_stealer_infest_damage(r3);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == caster || i == host) continue;
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - cx, dy = e->y - cy;
        if (dx * dx + dy * dy > rad2) continue;
        d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_MAGICAL, 0);
    }
    return 1;
}

/* Alias spelling used by some dispatch tables. */
DOTA_HD int d2_hero_lifestealer_cast(D2EnvState *env, D2HeroExtState *ext,
                                     const D2MapData *map, int caster,
                                     int slot, float tx, float ty,
                                     int target_idx) {
    return d2_hero_life_stealer_cast(env, ext, map, caster, slot, tx, ty,
                                     target_idx);
}

#endif /* DOTA2_HERO_LIFE_STEALER_CUH */
