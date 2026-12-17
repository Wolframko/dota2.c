#ifndef DOTA2_HERO_RAZOR_CUH
#define DOTA2_HERO_RAZOR_CUH

#include "hero_common.cuh"

/*
 * Razor (npc_dota_hero_razor, hero_id = 15) - Patch 7.42 clean-room kit:
 *   Q Plasma Field: 700 radius expanding/contracting double hit,
 *       35/40/45/50 .. 80/115/150/185 magic scaled by distance,
 *       5..25/30/35/40% MS slow for 1.5s, 125 mana, 13/12/11/10s CD.
 *   W Static Link: 550 range, drains 6/12/18/24 damage for
 *       12/14/16/18s into caster, 45/50/55/60 mana, 44/36/28/20s CD.
 *   E Storm Surge: passive +1% MS per hero level (280 -> 364 at lvl30),
 *       retaliatory zap 20% chance: 65/100/135/170 magic to up to 3 targets
 *       in 700 radius, 25/30/35/40% slow 1s.
 *   R Eye of the Storm: 500 radius, 30s, strike every 0.7/0.6/0.5s,
 *       60/75/90 physical, each strike stacks -1 armor,
 *       100/150/200 mana, 80/70/60s CD.
 */

#define D2_MOD_RAZOR_PLASMA_SLOW       1501u
#define D2_MOD_RAZOR_STATIC_LINK_BUFF  1502u
#define D2_MOD_RAZOR_STATIC_LINK_DEBUFF 1503u
#define D2_MOD_RAZOR_STORM_SURGE       1504u
#define D2_MOD_RAZOR_STORM_SURGE_SLOW  1505u
#define D2_MOD_RAZOR_EYE_ARMOR         1506u
#define D2_MOD_RAZOR_EYE               1507u
#define D2_FX_RAZOR_PLASMA_FIELD       1510u
#define D2_FX_RAZOR_EYE_OF_THE_STORM   1511u

/* Plasma Field expanding or contracting pulse (distance scaled damage + slow). */
DOTA_HD int d2_hero_razor_plasma_field_pulse(D2EnvState *env,
                                              D2HeroExtState *ext,
                                              int caster, int contracting) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 0);
    if (rank <= 0) return 0;
    if (rank > 4) rank = 4;
    int r = rank - 1;
    static const float dmg_min[4] = { 35.0f, 40.0f, 45.0f, 50.0f };
    static const float dmg_max[4] = { 80.0f, 115.0f, 150.0f, 185.0f };
    static const float slow_min[4] = { 5.0f, 5.0f, 5.0f, 5.0f };
    static const float slow_max[4] = { 25.0f, 30.0f, 35.0f, 40.0f };
    (void)contracting;
    const float radius = 700.0f;
    const float rad2 = radius * radius;
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        float d2 = dx * dx + dy * dy;
        if (d2 > rad2) continue;
        float ratio = sqrtf(d2) / radius;
        if (ratio > 1.0f) ratio = 1.0f;
        float raw = dmg_min[r] + (dmg_max[r] - dmg_min[r]) * ratio;
        float slow_pct = slow_min[r] + (slow_max[r] - slow_min[r]) * ratio;
        ++hits;
        d2_hc_deal_hero_damage(env, ext, caster, i, raw, D2_DMG_MAGICAL, 0);
        if (e->alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_RAZOR_PLASMA_SLOW;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 1.5f;
            m.delta_ms_pct = -slow_pct * 0.01f;
            d2_hc_apply_mod(env, ext, i, &m);
        }
    }
    return hits;
}

DOTA_HD float d2_hero_razor_static_link_drain_rate(const D2EnvState *env,
                                                    const D2HeroExtState *ext,
                                                    int caster) {
    int rank = d2_hc_ability_rank(env, ext, caster, 1);
    if (rank <= 0) return 0.0f;
    if (rank > 4) rank = 4;
    static const float rate[4] = { 6.0f, 12.0f, 18.0f, 24.0f };
    return rate[rank - 1];
}

/* Lightning strikes on low health enemy (lowest HP in 500u). */
DOTA_HD int d2_hero_razor_eye_of_the_storm_strike(D2EnvState *env,
                                                   D2HeroExtState *ext,
                                                   int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 3);
    if (rank <= 0) return 0;
    if (rank > 3) rank = 3;
    int r = rank - 1;
    static const float dmg[3] = { 60.0f, 75.0f, 90.0f };
    const float rad2 = 500.0f * 500.0f;
    int target = -1;
    float best_hp = 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;
        if (e->hp < best_hp) { best_hp = e->hp; target = i; }
    }
    if (target < 0) return 0;
    D2Modifier armor{};
    armor.mod_id = D2_MOD_RAZOR_EYE_ARMOR;
    armor.caster_slot = (int8_t)caster;
    armor.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                  D2_MOD_FLAG_STACK_REFRESH;
    armor.duration = 30.0f;
    armor.max_stacks = 255;
    armor.delta_armor = -1.0f;
    d2_hc_apply_mod(env, ext, target, &armor);
    d2_hc_deal_hero_damage(env, ext, caster, target, dmg[r],
                           D2_DMG_PHYSICAL, 0);
    return 1;
}

DOTA_HD float d2_hero_razor_storm_surge_ms_pct(const D2EnvState *env,
                                                int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    int lvl = env->heroes[caster].level;
    if (lvl < 1) lvl = 1;
    if (lvl > 30) lvl = 30;
    return 0.01f * (float)lvl;
}

/* Retaliatory zap: force_proc=1 guarantees trigger; otherwise 20% PRD. */
DOTA_HD int d2_hero_razor_storm_surge_zap(D2EnvState *env,
                                           D2HeroExtState *ext,
                                           int caster, int target_idx,
                                           int force_proc) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    if (rank > 4) rank = 4;
    int r = rank - 1;
    static const float dmg[4] = { 65.0f, 100.0f, 135.0f, 170.0f };
    static const float slow[4] = { 25.0f, 30.0f, 35.0f, 40.0f };
    if (!force_proc) {
        uint16_t *streak = 0;
        uint32_t *rng = 0;
        uint16_t local_streak = 0;
        uint32_t local_rng = 0x1234567u;
        if (ext) streak = &ext->prd_streak[caster][2];
        else streak = &local_streak;
        if (env) rng = &env->rng_state;
        else rng = &local_rng;
        if (!d2_prd_roll(0.20f, streak, rng)) return 0;
    }
    const float rad2 = 700.0f * 700.0f;
    int primary = target_idx;
    if (primary < 0 || primary >= D2_MAX_HEROES ||
        !env->heroes[primary].alive || env->heroes[primary].max_hp <= 0.0f ||
        env->heroes[primary].team == h->team) {
        primary = -1;
        float best = rad2;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            float d2 = dx * dx + dy * dy;
            if (d2 <= best) { best = d2; primary = i; }
        }
    }
    if (primary < 0) return 0;
    int hit[D2_MAX_HEROES];
    for (int i = 0; i < D2_MAX_HEROES; ++i) hit[i] = 0;
    int count = 0;
    /* Primary target first, then closest other enemies within 700u. */
    for (int pass = 0; pass < D2_MAX_HEROES && count < 3; ++pass) {
        int t = -1;
        if (pass == 0) {
            t = primary;
        } else {
            float best = 1e30f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (hit[i] || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 > rad2) continue;
                if (d2 < best) { best = d2; t = i; }
            }
        }
        if (t < 0) break;
        hit[t] = 1;
        ++count;
        d2_hc_deal_hero_damage(env, ext, caster, t, dmg[r], D2_DMG_MAGICAL, 0);
        if (env->heroes[t].alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_RAZOR_STORM_SURGE_SLOW;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 1.0f;
            m.delta_ms_pct = -slow[r] * 0.01f;
            d2_hc_apply_mod(env, ext, t, &m);
        }
    }
    return count;
}

DOTA_HD int d2_hero_razor_cast(D2EnvState *env, D2HeroExtState *ext,
                               const D2MapData *map, int caster,
                               int slot, float tx, float ty, int target_idx) {
    (void)map;
    (void)tx;
    (void)ty;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;

    if (slot == 0) {
        /* Plasma Field: expanding hit now + contracting D2Thinker after 2.2s. */
        static const float dmg_max[4] = { 80.0f, 115.0f, 150.0f, 185.0f };
        static const float slow_max[4] = { 25.0f, 30.0f, 35.0f, 40.0f };
        if (r > 3) r = 3;
        d2_hero_razor_plasma_field_pulse(env, ext, caster, 0);
        D2Thinker t{};
        t.effect_id = D2_FX_RAZOR_PLASMA_FIELD;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        t.x = h->x;
        t.y = h->y;
        t.radius = 700.0f;
        t.delay = 2.2f;
        t.duration = 0.0f;
        t.interval = 0.0f;
        t.dmg = dmg_max[r];
        t.apply_mod_id = D2_MOD_RAZOR_PLASMA_SLOW;
        t.apply_mod_dur = 1.5f;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = -slow_max[r] * 0.01f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 1) {
        /* Static Link: damage drain buff on Razor + matching debuff on target. */
        static const float duration[4] = { 12.0f, 14.0f, 16.0f, 18.0f };
        static const float rate[4] = { 6.0f, 12.0f, 18.0f, 24.0f };
        if (r > 3) r = 3;
        int target = target_idx;
        if (target < 0 || target >= D2_MAX_HEROES ||
            !env->heroes[target].alive || env->heroes[target].max_hp <= 0.0f ||
            env->heroes[target].team == h->team) {
            target = -1;
            float best = 550.0f * 550.0f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; target = i; }
            }
        }
        if (target < 0) return 0;
        D2Modifier buff{};
        buff.mod_id = D2_MOD_RAZOR_STATIC_LINK_BUFF;
        buff.caster_slot = (int8_t)caster;
        buff.flags = 0;
        buff.duration = duration[r];
        buff.delta_dmg = rate[r];
        d2_hc_apply_mod(env, ext, caster, &buff);
        D2Modifier debuff{};
        debuff.mod_id = D2_MOD_RAZOR_STATIC_LINK_DEBUFF;
        debuff.caster_slot = (int8_t)caster;
        debuff.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        debuff.duration = duration[r];
        debuff.delta_dmg = -rate[r];
        d2_hc_apply_mod(env, ext, target, &debuff);
        return 1;
    }

    if (slot == 2) {
        /* Storm Surge: passive MS + retaliatory zap helper. */
        D2Modifier m{};
        m.mod_id = D2_MOD_RAZOR_STORM_SURGE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = -1.0f;
        m.delta_ms_pct = d2_hero_razor_storm_surge_ms_pct(env, caster);
        d2_hc_apply_mod(env, ext, caster, &m);
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES) {
            d2_hero_razor_storm_surge_zap(env, ext, caster, target_idx, 1);
        }
        return 1;
    }

    /* slot == 3: Eye of the Storm periodic physical D2Thinker + self marker. */
    static const float interval[3] = { 0.7f, 0.6f, 0.5f };
    static const float dmg[3] = { 60.0f, 75.0f, 90.0f };
    if (r > 2) r = 2;
    D2Modifier eye{};
    eye.mod_id = D2_MOD_RAZOR_EYE;
    eye.caster_slot = (int8_t)caster;
    eye.flags = 0;
    eye.duration = 30.0f;
    d2_hc_apply_mod(env, ext, caster, &eye);
    D2Thinker t{};
    t.effect_id = D2_FX_RAZOR_EYE_OF_THE_STORM;
    t.team = h->team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = D2_DMG_PHYSICAL;
    t.pierces_bkb = 0;
    t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                        D2_MOD_FLAG_STACK_REFRESH;
    t.x = h->x;
    t.y = h->y;
    t.radius = 500.0f;
    t.delay = 0.0f;
    t.duration = 30.0f;
    t.interval = interval[r];
    t.dmg = dmg[r];
    t.apply_mod_id = D2_MOD_RAZOR_EYE_ARMOR;
    t.apply_mod_dur = 30.0f;
    t.apply_state_mask = 0u;
    t.apply_ms_pct = 0.0f;
    if (ext) d2_thinker_spawn(ext->thinkers, &t);
    return 1;
}

#endif /* DOTA2_HERO_RAZOR_CUH */
