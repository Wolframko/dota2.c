#ifndef DOTA2_HERO_OGRE_MAGI_CUH
#define DOTA2_HERO_OGRE_MAGI_CUH

#include "hero_common.cuh"

/*
 * Ogre Magi (npc_dota_hero_ogre_magi, hero_id = 84) - Patch 7.42:
 *   Q Fireblast: 525 range, 100/150/200/250 magic + 1.2s stun,
 *       14/12/10/8s CD, 85/95/105/115 mana, 0.45s cast point.
 *   W Ignite: 700/800/900/1000 range, 10/25/40/55 magic/s for 7s,
 *       -25% MS slow, 17s CD, 80/90/100/110 mana.
 *   E Bloodlust: 650 range ally/self, 30s, +6/8/10/12% MS and
 *       +35/50/65/80 AS (self +40/60/80/100 AS),
 *       20/18/16/14s CD, 40/50/60/70 mana.
 *   R Multicast: passive PRD 2x/3x/4x multiplier on Q/W/E casts:
 *       base 75% 2x, 30% 3x, 15% 4x + strength/16%; every 16 strength
 *       adds 1%.
 */

#define D2_MOD_OGRE_FIREBLAST_STUN   49801u
#define D2_MOD_OGRE_IGNITE           49802u
#define D2_MOD_OGRE_BLOODLUST        49803u
#define D2_MOD_OGRE_MULTICAST        49804u

DOTA_HD int d2_hero_ogre_magi_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_ogre_magi_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

/* --- Ogre attributes: 26 STR + 4/level + +2 at bonus levels --- */
DOTA_HD int d2_hero_ogre_magi_strength(int hero_level) {
    int lvl = hero_level;
    if (lvl < 1) lvl = 1;
    int str = 26 + 4 * (lvl - 1);
    static const int bonus_lvls[7] = { 15, 16, 17, 19, 20, 21, 22 };
    for (int i = 0; i < 7; ++i) {
        if (lvl >= bonus_lvls[i]) str += 2;
    }
    return str;
}

/* --- R Multicast --- */
DOTA_HD float d2_hero_ogre_magi_multicast_base_pct(int rank, int tier) {
    int r = d2_hero_ogre_magi_clamp3(rank);
    if (tier == 2) return 75.0f;
    if (tier == 3) {
        if (r >= 2) return 30.0f;
        return 0.0f;
    }
    if (tier == 4) {
        if (r >= 3) return 15.0f;
        return 0.0f;
    }
    return 0.0f;
}

DOTA_HD float d2_hero_ogre_magi_multicast_chance_pct(int rank, int strength,
                                                      int tier) {
    float pct = d2_hero_ogre_magi_multicast_base_pct(rank, tier);
    if (pct <= 0.0f) return 0.0f;
    if (strength > 0) pct += (float)strength / 16.0f;
    if (pct > 100.0f) pct = 100.0f;
    return pct;
}

DOTA_HD float d2_hero_ogre_magi_multicast_chance(int rank, int strength,
                                                  int tier) {
    return d2_hero_ogre_magi_multicast_chance_pct(rank, strength, tier) * 0.01f;
}

/* Pure roll mapping helper: uniform roll [0,1) -> 1/2/3/4 casts. */
DOTA_HD int d2_hero_ogre_magi_multicast_multiplier(int rank, int strength,
                                                    float roll01) {
    float p2 = d2_hero_ogre_magi_multicast_chance(rank, strength, 2);
    float p3 = d2_hero_ogre_magi_multicast_chance(rank, strength, 3);
    float p4 = d2_hero_ogre_magi_multicast_chance(rank, strength, 4);
    if (roll01 < 0.0f) roll01 = 0.0f;
    if (p4 > 0.0f && roll01 < p4) return 4;
    if (p3 > 0.0f && roll01 < p3) return 3;
    if (p2 > 0.0f && roll01 < p2) return 2;
    return 1;
}

/*
 * Roll Multicast with persistent per-ability-slot PRD streak:
 * single PRD roll for "at least 2x", then conditional uniform roll
 * selects 2x/3x/4x preserving cumulative thresholds p2/p3/p4.
 */
DOTA_HD int d2_hero_ogre_magi_multicast_roll(D2EnvState *env,
                                              D2HeroExtState *ext,
                                              int caster, int slot) {
    if (!env || !ext) return 1;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 1;
    if (slot < 0 || slot > 3) return 1;
    int rank3 = d2_hc_ability_rank(env, ext, caster, 3);
    if (rank3 <= 0) return 1;
    int r3 = d2_hero_ogre_magi_clamp3(rank3);
    int strength = d2_hero_ogre_magi_strength(env->heroes[caster].level);
    float p2 = d2_hero_ogre_magi_multicast_chance(r3, strength, 2);
    if (p2 <= 0.0f) return 1;
    int proc = d2_prd_roll(p2, &ext->prd_streak[caster][slot],
                           &env->rng_state);
    if (!proc) return 1;
    if (r3 < 2) return 2;
    float u = d2_mod_rand01(&env->rng_state);
    float p3 = d2_hero_ogre_magi_multicast_chance(r3, strength, 3);
    float p4 = d2_hero_ogre_magi_multicast_chance(r3, strength, 4);
    if (r3 >= 3 && p4 > 0.0f && p2 > 0.0f && u < p4 / p2) return 4;
    if (p3 > 0.0f && p2 > 0.0f && u < p3 / p2) return 3;
    return 2;
}

DOTA_HD int d2_hero_ogre_magi_multicast_active(const D2HeroExtState *ext,
                                                int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_OGRE_MULTICAST) return 1;
    }
    return 0;
}

/* --- Q Fireblast --- */
DOTA_HD float d2_hero_ogre_magi_fireblast_damage(int rank) {
    static const float v[4] = { 100.0f, 150.0f, 200.0f, 250.0f };
    return v[d2_hero_ogre_magi_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ogre_magi_fireblast_stun(void) {
    return 1.2f;
}

DOTA_HD float d2_hero_ogre_magi_fireblast_cast_range(void) {
    return 525.0f;
}

DOTA_HD float d2_hero_ogre_magi_fireblast_hit(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, int target,
                                               int rank) {
    if (!env || !ext) return 0.0f;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    if (!env->heroes[target].alive ||
        env->heroes[target].team == env->heroes[caster].team) return 0.0f;
    float raw = d2_hero_ogre_magi_fireblast_damage(rank);
    /* Level-10? talent build adds +50% Fireblast damage (375 at rank 4). */
    if (env->heroes[caster].base_dmg > 250.0f) raw = 375.0f;
    float dealt = d2_hc_deal_hero_damage(env, ext, caster, target,
                                         raw, D2_DMG_MAGICAL, 0);
    if (env->heroes[target].alive) {
        D2Modifier st{};
        st.mod_id = D2_MOD_OGRE_FIREBLAST_STUN;
        st.caster_slot = (int8_t)caster;
        st.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        st.duration = d2_hero_ogre_magi_fireblast_stun();
        st.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, target, &st);
    }
    return dealt;
}

/* --- W Ignite --- */
DOTA_HD float d2_hero_ogre_magi_ignite_burn(int rank) {
    static const float v[4] = { 10.0f, 25.0f, 40.0f, 55.0f };
    return v[d2_hero_ogre_magi_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ogre_magi_ignite_duration(void) {
    return 7.0f;
}

DOTA_HD float d2_hero_ogre_magi_ignite_slow_pct(void) {
    return 0.25f;
}

DOTA_HD float d2_hero_ogre_magi_ignite_cast_range(int rank) {
    static const float v[4] = { 700.0f, 800.0f, 900.0f, 1000.0f };
    return v[d2_hero_ogre_magi_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ogre_magi_ignite_multicast_aoe(void) {
    return 1400.0f;
}

DOTA_HD int d2_hero_ogre_magi_ignite_apply(D2EnvState *env,
                                            D2HeroExtState *ext,
                                            int caster, int target,
                                            int rank) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    if (!env->heroes[target].alive ||
        env->heroes[target].team == env->heroes[caster].team) return 0;
    int r = d2_hero_ogre_magi_clamp4(rank);
    float burn = d2_hero_ogre_magi_ignite_burn(r);
    if (env->heroes[caster].base_dmg > 250.0f) burn = 65.0f;
    float dur = d2_hero_ogre_magi_ignite_duration();
    /* Ignite hitting an already burning unit adds to the burn duration. */
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_OGRE_IGNITE &&
            m->caster_slot == (int8_t)caster) {
            m->remaining += dur;
            m->dot_dmg = burn;
            m->delta_ms_pct = -d2_hero_ogre_magi_ignite_slow_pct();
            return 1;
        }
    }
    D2Modifier m{};
    m.mod_id = D2_MOD_OGRE_IGNITE;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    m.duration = dur;
    m.delta_ms_pct = -d2_hero_ogre_magi_ignite_slow_pct();
    int ok = d2_hc_apply_mod(env, ext, target, &m);
    /* Live 7.42: projectile lands ~0.5s after cast, then 8 ticks at 1s. */
    D2Thinker th{};
    th.effect_id = 49811u;
    th.team = env->heroes[caster].team;
    th.caster_slot = (int8_t)caster;
    th.dmg_type = D2_DMG_MAGICAL;
    th.x = env->heroes[target].x;
    th.y = env->heroes[target].y;
    th.radius = 100.0f;
    th.delay = 16.0f / 30.0f;
    th.duration = 7.1f;
    th.interval = 1.0f;
    th.dmg = burn;
    d2_thinker_spawn(ext->thinkers, &th);
    return ok;
}

/* --- E Bloodlust --- */
DOTA_HD float d2_hero_ogre_magi_bloodlust_attack_speed(int rank) {
    static const float v[4] = { 35.0f, 50.0f, 65.0f, 80.0f };
    return v[d2_hero_ogre_magi_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ogre_magi_bloodlust_self_bonus(int rank) {
    static const float v[4] = { 40.0f, 60.0f, 80.0f, 100.0f };
    return v[d2_hero_ogre_magi_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ogre_magi_bloodlust_move_speed_pct(int rank) {
    static const float v[4] = { 0.06f, 0.08f, 0.10f, 0.12f };
    return v[d2_hero_ogre_magi_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ogre_magi_bloodlust_duration(void) {
    return 30.0f;
}

DOTA_HD float d2_hero_ogre_magi_bloodlust_cast_range(void) {
    return 650.0f;
}

DOTA_HD float d2_hero_ogre_magi_bloodlust_multicast_aoe(void) {
    return 700.0f;
}

DOTA_HD int d2_hero_ogre_magi_bloodlust_apply(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, int target,
                                               int rank) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    if (!env->heroes[target].alive) return 0;
    if (env->heroes[target].team != env->heroes[caster].team) return 0;
    int r = d2_hero_ogre_magi_clamp4(rank);
    float as_bonus = (target == caster)
                   ? d2_hero_ogre_magi_bloodlust_self_bonus(r)
                   : d2_hero_ogre_magi_bloodlust_attack_speed(r);
    D2Modifier m{};
    m.mod_id = D2_MOD_OGRE_BLOODLUST;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_ogre_magi_bloodlust_duration();
    m.delta_ms_pct = d2_hero_ogre_magi_bloodlust_move_speed_pct(r);
    m.delta_as = as_bonus;
    m.stacks = 1;
    m.max_stacks = 1;
    return d2_hc_apply_mod(env, ext, target, &m);
}

DOTA_HD int d2_hero_ogre_magi_pick_enemy(D2EnvState *env, int caster,
                                           int target_idx, float max_range) {
    const D2Hero *h = &env->heroes[caster];
    float r2 = max_range * max_range;
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            float dx = cand->x - h->x, dy = cand->y - h->y;
            if (dx * dx + dy * dy <= r2) return target_idx;
            return -1;
        }
    }
    int best = -1;
    float best_d2 = r2;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

DOTA_HD int d2_hero_ogre_magi_cast(D2EnvState *env, D2HeroExtState *ext,
                                   const D2MapData *map, int caster,
                                   int slot, float tx, float ty,
                                   int target_idx) {
    (void)map;
    (void)tx;
    (void)ty;
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Fireblast magic nuke + stun, multicast repeats on same target. */
        int target = d2_hero_ogre_magi_pick_enemy(
            env, caster, target_idx, d2_hero_ogre_magi_fireblast_cast_range());
        if (target < 0) return 0;
        int mult = (ext && ext->ability_lvl[caster][3] > 0)
                 ? d2_hero_ogre_magi_multicast_roll(env, ext, caster, 0) : 1;
        for (int i = 0; i < mult; ++i) {
            if (!env->heroes[target].alive) break;
            d2_hero_ogre_magi_fireblast_hit(env, ext, caster, target, rank);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Ignite magic DoT + 25% slow, multicast spreads within 1400u. */
        int target = d2_hero_ogre_magi_pick_enemy(
            env, caster, target_idx, d2_hero_ogre_magi_ignite_cast_range(rank));
        if (target < 0) return 0;
        int mult = (ext && ext->ability_lvl[caster][3] > 0)
                 ? d2_hero_ogre_magi_multicast_roll(env, ext, caster, 1) : 1;
        d2_hero_ogre_magi_ignite_apply(env, ext, caster, target, rank);
        float aoe = d2_hero_ogre_magi_ignite_multicast_aoe();
        float aoe2 = aoe * aoe;
        for (int k = 1; k < mult; ++k) {
            int next = -1;
            float best_d = aoe2;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                    e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 > aoe2) continue;
                if (d2 < best_d) { best_d = d2; next = i; }
            }
            if (next < 0) next = target;
            d2_hero_ogre_magi_ignite_apply(env, ext, caster, next, rank);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Bloodlust ally/self MS + AS buff, multicast nearby allies. */
        int target = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team == h->team) {
            if (target_idx == caster) {
                target = caster;
            } else {
                float dx = env->heroes[target_idx].x - h->x;
                float dy = env->heroes[target_idx].y - h->y;
                float cr = d2_hero_ogre_magi_bloodlust_cast_range();
                if (dx * dx + dy * dy > cr * cr) return 0;
                target = target_idx;
            }
        } else if (target_idx < 0 || target_idx == caster) {
            target = caster;
        } else {
            return 0;
        }
        int mult = (ext && ext->ability_lvl[caster][3] > 0)
                 ? d2_hero_ogre_magi_multicast_roll(env, ext, caster, 2) : 1;
        d2_hero_ogre_magi_bloodlust_apply(env, ext, caster, target, rank);
        float aoe = d2_hero_ogre_magi_bloodlust_multicast_aoe();
        float aoe2 = aoe * aoe;
        uint32_t used = (1u << (uint32_t)target);
        for (int k = 1; k < mult; ++k) {
            int next = -1;
            float best_d = aoe2;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (used & (1u << (uint32_t)i)) continue;
                D2Hero *a = &env->heroes[i];
                if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
                float dx = a->x - h->x, dy = a->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 > aoe2) continue;
                if (d2 < best_d) { best_d = d2; next = i; }
            }
            if (next < 0) next = target;
            else used |= (1u << (uint32_t)next);
            d2_hero_ogre_magi_bloodlust_apply(env, ext, caster, next, rank);
        }
        return 1;
    }

    /* R: Multicast passive marker. */
    D2Modifier m{};
    m.mod_id = D2_MOD_OGRE_MULTICAST;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = -1.0f;
    m.stacks = (uint8_t)d2_hero_ogre_magi_clamp3(rank);
    m.max_stacks = 3;
    return d2_hc_apply_mod(env, ext, caster, &m);
}

#endif /* DOTA2_HERO_OGRE_MAGI_CUH */
