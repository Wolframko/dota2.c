#ifndef DOTA2_HERO_JUGGERNAUT_CUH
#define DOTA2_HERO_JUGGERNAUT_CUH

#include "hero_common.cuh"

/*
 * Juggernaut (npc_dota_hero_juggernaut, hero_id = 8) — Patch 7.42 numeric kit:
 *   Q Blade Fury: 5s spin, 260u radius, 0.2s tick, 85/115/145/175 magic per tick,
 *                 self debuff immunity (BKB state) + disarm, 18s CD, 110 mana.
 *   W Healing Ward: 400u aura, heals 2/3/4/5% max HP per second, 60s CD, 120 mana.
 *   E Blade Dance: 35% PRD crit chance, 140/160/180/200% total crit damage.
 *   R Omnislash: 3.0/3.25/3.5s physical slash burst, 25/30/35 bonus damage per
 *                slash, self invulnerable/rooted/disarmed, 120s CD, 350 mana.
 */

#define D2_MOD_JUGG_BLADE_FURY    1401u
#define D2_MOD_JUGG_HEALING_WARD  1402u
#define D2_MOD_JUGG_WARD_HOT      1403u
#define D2_MOD_JUGG_BLADE_DANCE   1404u
#define D2_MOD_JUGG_OMNISLASH     1405u

DOTA_HD int d2_hero_juggernaut_pick_enemy(D2EnvState *env, int caster,
                                           int target_idx, float tx, float ty,
                                           float max_range) {
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != env->heroes[caster].team) {
            return target_idx;
        }
    }
    const D2Hero *h = &env->heroes[caster];
    int best = -1;
    float best_d2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

/* Blade Dance PRD crit roll. Returns 1 on crit; *out_dmg is final hit damage. */
DOTA_HD int d2_hero_juggernaut_blade_dance_roll(D2EnvState *env, D2HeroExtState *ext,
                                                 int caster, int rank, float base_dmg,
                                                 float *out_dmg) {
    static const float crit_mult_pct[4] = { 140.0f, 160.0f, 180.0f, 200.0f };
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    int crit = 0;
    if (env && ext) {
        crit = d2_prd_roll(0.35f, &ext->prd_streak[caster][2], &env->rng_state);
    }
    float mult = crit ? crit_mult_pct[rank - 1] * 0.01f : 1.0f;
    if (out_dmg) *out_dmg = base_dmg * mult;
    return crit;
}

DOTA_HD float d2_hero_juggernaut_healing_ward_heal_tick(D2EnvState *env, int caster,
                                                         int rank, float dt) {
    static const float heal_pct[4] = { 2.0f, 3.0f, 4.0f, 5.0f };
    if (!env || caster < 0 || caster >= D2_MAX_HEROES || dt <= 0.0f) return 0.0f;
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    const D2Hero *c = &env->heroes[caster];
    float pct = heal_pct[rank - 1] * 0.01f;
    float total = 0.0f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *a = &env->heroes[i];
        if (!a->alive || a->max_hp <= 0.0f || a->team != c->team) continue;
        float dx = a->x - c->x, dy = a->y - c->y;
        if (dx * dx + dy * dy > 400.0f * 400.0f) continue;
        total += d2_hc_heal(env, i, a->max_hp * pct * dt);
    }
    return total;
}

DOTA_HD int d2_hero_juggernaut_cast(D2EnvState *env, D2HeroExtState *ext,
                                     const D2MapData *map, int caster,
                                     int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Blade Fury: 5s periodic magic AoE + BKB debuff immunity/self disarm */
        static const float tick_dmg[4] = { 85.0f, 115.0f, 145.0f, 175.0f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        if (ext) {
            D2Thinker th{};
            th.effect_id = D2_MOD_JUGG_BLADE_FURY;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_MAGICAL;
            th.pierces_bkb = 0;
            th.x = h->x;
            th.y = h->y;
            th.radius = 260.0f;
            th.delay = 0.0f;
            th.duration = 5.0f;
            th.interval = 0.2f;
            /* DPS value is per-second; each 0.2s tick deals 20% of it. */
            th.dmg = tick_dmg[r] * 0.2f;
            d2_thinker_spawn(ext->thinkers, &th);

            D2Modifier m{};
            m.mod_id = D2_MOD_JUGG_BLADE_FURY;
            m.caster_slot = (int8_t)caster;
            m.flags = 0;
            m.duration = 5.0f;
            m.state_mask = D2_STATE_BKB | D2_STATE_DISARMED;
            d2_hc_apply_mod(env, ext, caster, &m);
        }
        return 1;
    }

    if (slot == 1) {
        /* Healing Ward: periodic AoE heal D2Thinker + per-ally %max HP HoT */
        static const float heal_pct[4] = { 2.0f, 3.0f, 4.0f, 5.0f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        float wx = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) ? tx : h->x;
        float wy = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) ? ty : h->y;
        if (ext) {
            D2Thinker th{};
            th.effect_id = D2_MOD_JUGG_HEALING_WARD;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_PURE;
            th.pierces_bkb = 1;
            th.x = wx;
            th.y = wy;
            th.radius = 400.0f;
            th.delay = 0.0f;
            th.duration = 25.0f;
            th.interval = 1.0f;
            /* Negative dmg is heal: percent of max HP per second (negated). */
            th.dmg = -(heal_pct[r] * 0.01f * h->max_hp);
            d2_thinker_spawn(ext->thinkers, &th);

            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *a = &env->heroes[i];
                if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
                float dx = a->x - wx, dy = a->y - wy;
                if (dx * dx + dy * dy > 400.0f * 400.0f) continue;
                D2Modifier hot{};
                hot.mod_id = D2_MOD_JUGG_WARD_HOT;
                hot.caster_slot = (int8_t)caster;
                hot.flags = 0;
                hot.duration = 25.0f;
                hot.tick_interval = 1.0f;
                hot.dot_dmg = -(heal_pct[r] * 0.01f * a->max_hp);
                hot.dot_dmg_type = D2_DMG_PURE;
                d2_hc_apply_mod(env, ext, i, &hot);
            }
        }
        return 1;
    }

    if (slot == 2) {
        /* Blade Dance passive marker (crit rolled via helper on attack) */
        if (rank > 4) rank = 4;
        if (ext) {
            D2Modifier m{};
            m.mod_id = D2_MOD_JUGG_BLADE_DANCE;
            m.caster_slot = (int8_t)caster;
            m.flags = 0;
            m.duration = -1.0f;
            d2_hc_apply_mod(env, ext, caster, &m);
        }
        return 1;
    }

    if (slot == 3) {
        /* Omnislash: invulnerable physical slash burst */
        static const float bonus_dmg[3] = { 25.0f, 30.0f, 35.0f };
        static const float dur[3] = { 3.0f, 3.25f, 3.5f };
        if (rank > 3) rank = 3;
        int r = rank - 1;
        int t = d2_hero_juggernaut_pick_enemy(env, caster, target_idx, tx, ty, 450.0f);
        if (t < 0) return 0;
        D2ModAggStats agg = ext ? d2_mod_aggregate(&ext->mods[caster]) : D2ModAggStats{};
        float slash_dmg = h->base_dmg + agg.dmg + bonus_dmg[r];
        int slashes = (int)ceilf(dur[r] / 0.3666667f);
        if (slashes < 1) slashes = 1;
        for (int k = 0; k < slashes; ++k) {
            if (!env->heroes[t].alive) break;
            d2_hc_deal_hero_damage(env, ext, caster, t, slash_dmg, D2_DMG_PHYSICAL, 0);
        }
        if (ext) {
            D2Modifier m{};
            m.mod_id = D2_MOD_JUGG_OMNISLASH;
            m.caster_slot = (int8_t)caster;
            m.flags = 0;
            m.duration = dur[r];
            m.state_mask = D2_STATE_INVULN | D2_STATE_ROOTED | D2_STATE_DISARMED;
            d2_hc_apply_mod(env, ext, caster, &m);
        }
        (void)map;
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_JUGGERNAUT_CUH */
