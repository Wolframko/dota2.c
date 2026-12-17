#ifndef DOTA2_HERO_ENCHANTRESS_CUH
#define DOTA2_HERO_ENCHANTRESS_CUH

#include "hero_common.cuh"

/*
 * Enchantress (npc_dota_hero_enchantress, hero_id = 58) - Patch 7.42 clean-room kit:
 *   Q Impetus:       pure bonus attack damage = 5/10/15/20% of distance,
 *                    capped at 1750u (max 87.5/175/262.5/350), doubled vs
 *                    illusions, 575 cast range, 40/45/50/55 mana,
 *                    6/4/2/0s CD.
 *   W Enchant:       basic dispel of target's buffs + -30/-40/-50/-60% MS for
 *                    3.5/4/4.5/5s, 500/600/700/800 cast range, 70 mana,
 *                    30/24/18/12s CD; dominates creeps (175/250/325/400 HP
 *                    bonus, 0/20/40/60 damage, 45/70/95/120s).
 *   E Nature's Attendants: 9 wisps heal 4/8/12/16 per 0.5s (144/288/432/576
 *                    per second total) for 7/9/11/13s (+0.5s live linger)
 *                    in a 275u radius, 35s CD, 140 mana.
 *   R Untouchable:   passive enemy attack-speed slow -110/-160/-210 for 4s,
 *                    BKB-piercing.
 */

#define D2_MOD_ENCHANTRESS_IMPETUS            5801u
#define D2_MOD_ENCHANTRESS_ENCHANT_SLOW       5802u
#define D2_MOD_ENCHANTRESS_NATURES_ATTENDANTS 5803u
#define D2_MOD_ENCHANTRESS_UNTOUCHABLE        5804u
#define D2_MOD_ENCHANTRESS_UNTOUCHABLE_SLOW   5805u

DOTA_HD int d2_hero_enchantress_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_enchantress_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_enchantress_impetus_distance_cap(int rank) {
    (void)rank;
    return 1750.0f;
}

DOTA_HD float d2_hero_enchantress_impetus_damage_pct(int rank) {
    static const float pct[4] = { 5.0f, 10.0f, 15.0f, 20.0f };
    return pct[d2_hero_enchantress_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enchantress_impetus_illusion_multiplier(int rank) {
    (void)rank;
    return 2.0f;
}

DOTA_HD float d2_hero_enchantress_impetus_damage(int rank, float distance) {
    if (distance < 0.0f) distance = 0.0f;
    float cap = d2_hero_enchantress_impetus_distance_cap(rank);
    if (distance > cap) distance = cap;
    return distance * d2_hero_enchantress_impetus_damage_pct(rank) * 0.01f;
}

DOTA_HD float d2_hero_enchantress_impetus_attack_damage(int rank,
                                                       float distance,
                                                       int is_illusion) {
    float d = d2_hero_enchantress_impetus_damage(rank, distance);
    if (is_illusion) d *= d2_hero_enchantress_impetus_illusion_multiplier(rank);
    return d;
}

DOTA_HD float d2_hero_enchantress_enchant_cast_range(int rank) {
    static const float rng[4] = { 500.0f, 600.0f, 700.0f, 800.0f };
    return rng[d2_hero_enchantress_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enchantress_enchant_slow_pct(int rank) {
    static const float slow[4] = { 30.0f, 40.0f, 50.0f, 60.0f };
    return slow[d2_hero_enchantress_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enchantress_enchant_slow_duration(int rank) {
    static const float dur[4] = { 3.5f, 4.0f, 4.5f, 5.0f };
    return dur[d2_hero_enchantress_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enchantress_enchant_attack_range_bonus(int rank) {
    static const float rng[4] = { 50.0f, 100.0f, 150.0f, 200.0f };
    return rng[d2_hero_enchantress_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enchantress_enchant_creep_health(int rank) {
    static const float hp[4] = { 175.0f, 250.0f, 325.0f, 400.0f };
    return hp[d2_hero_enchantress_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enchantress_enchant_creep_damage(int rank) {
    static const float dmg[4] = { 0.0f, 20.0f, 40.0f, 60.0f };
    return dmg[d2_hero_enchantress_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enchantress_enchant_dominate_duration(int rank) {
    static const float dur[4] = { 45.0f, 70.0f, 95.0f, 120.0f };
    return dur[d2_hero_enchantress_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enchantress_attendants_heal(int rank) {
    static const float heal[4] = { 4.0f, 8.0f, 12.0f, 16.0f };
    return heal[d2_hero_enchantress_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enchantress_attendants_heal_duration(int rank) {
    static const float dur[4] = { 7.0f, 9.0f, 11.0f, 13.0f };
    return dur[d2_hero_enchantress_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enchantress_attendants_duration(int rank) {
    /* Live linger: heal_duration + 0.5s (rank4 = 13.5s). */
    return d2_hero_enchantress_attendants_heal_duration(rank) + 0.5f;
}

DOTA_HD float d2_hero_enchantress_attendants_heal_interval(int rank) {
    (void)rank;
    return 0.5f;
}

DOTA_HD float d2_hero_enchantress_attendants_radius(int rank) {
    (void)rank;
    return 275.0f;
}

DOTA_HD int d2_hero_enchantress_attendants_wisp_count(int rank) {
    (void)rank;
    return 9;
}

DOTA_HD float d2_hero_enchantress_attendants_total_max_heal(int rank) {
    static const float total[4] = { 252.0f, 648.0f, 1188.0f, 1872.0f };
    return total[d2_hero_enchantress_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enchantress_attendants_heal_per_tick(int rank) {
    return d2_hero_enchantress_attendants_heal(rank) *
           (float)d2_hero_enchantress_attendants_wisp_count(rank) *
           d2_hero_enchantress_attendants_heal_interval(rank);
}

DOTA_HD float d2_hero_enchantress_untouchable_slow(int rank) {
    static const float slow[3] = { 110.0f, 160.0f, 210.0f };
    return slow[d2_hero_enchantress_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_enchantress_untouchable_slow_duration(int rank) {
    (void)rank;
    return 4.0f;
}

DOTA_HD int d2_hero_enchantress_pick_enemy(D2EnvState *env, int caster,
                                            int target_idx, float tx, float ty,
                                            float max_range) {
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

/* Untouchable trigger: slow attacker's attack speed when it attacks Enchantress. */
DOTA_HD int d2_hero_enchantress_untouchable_slow_attacker(D2EnvState *env,
                                                          D2HeroExtState *ext,
                                                          int caster,
                                                          int attacker,
                                                          int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        attacker < 0 || attacker >= D2_MAX_HEROES || attacker == caster) {
        return 0;
    }
    D2Hero *a = &env->heroes[attacker];
    if (!a->alive || a->max_hp <= 0.0f ||
        a->team == env->heroes[caster].team) return 0;
    D2Modifier m{};
    m.mod_id = D2_MOD_ENCHANTRESS_UNTOUCHABLE_SLOW;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
              D2_MOD_FLAG_PIERCES_BKB;
    m.duration = d2_hero_enchantress_untouchable_slow_duration(rank);
    m.delta_as = -d2_hero_enchantress_untouchable_slow(rank);
    return d2_hc_apply_mod(env, ext, attacker, &m);
}

DOTA_HD int d2_hero_enchantress_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q: Impetus - distance-scaled pure bonus attack/cast damage. */
        D2Modifier mark{};
        mark.mod_id = D2_MOD_ENCHANTRESS_IMPETUS;
        mark.caster_slot = (int8_t)caster;
        mark.flags = 0u;
        mark.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &mark);
        int target = d2_hero_enchantress_pick_enemy(
            env, caster, target_idx, tx, ty,
            d2_hero_enchantress_impetus_distance_cap(rank));
        if (target < 0) return 1;
        D2Hero *t = &env->heroes[target];
        float dx = t->x - h->x, dy = t->y - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float raw = d2_hero_enchantress_impetus_damage(rank, dist);
        d2_hc_deal_hero_damage(env, ext, caster, target, raw,
                               D2_DMG_PURE, 0);
        return 1;
    }

    if (slot == 1) {
        /* W: Enchant - basic dispel of target buffs + movement slow. */
        int target = d2_hero_enchantress_pick_enemy(
            env, caster, target_idx, tx, ty,
            d2_hero_enchantress_enchant_cast_range(rank));
        if (target < 0) return 0;
        if (ext) d2_mod_dispel(&ext->mods[target], 0, 0);
        D2Hero *te = &env->heroes[target];
        if (!te->alive) return 1;
        D2Modifier m{};
        m.mod_id = D2_MOD_ENCHANTRESS_ENCHANT_SLOW;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = d2_hero_enchantress_enchant_slow_duration(rank);
        m.delta_ms_pct =
            -d2_hero_enchantress_enchant_slow_pct(rank) * 0.01f;
        d2_hc_apply_mod(env, ext, target, &m);
        return 1;
    }

    if (slot == 2) {
        /* E: Nature's Attendants - periodic AoE heal HoT in 275u. */
        float dur = d2_hero_enchantress_attendants_duration(rank);
        float interval = d2_hero_enchantress_attendants_heal_interval(rank);
        float per_tick = d2_hero_enchantress_attendants_heal_per_tick(rank);
        float radius = d2_hero_enchantress_attendants_radius(rank);
        float rad2 = radius * radius;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *a = &env->heroes[i];
            if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
            if (i != caster) {
                float dx = a->x - h->x, dy = a->y - h->y;
                if (dx * dx + dy * dy > rad2) continue;
            }
            D2Modifier m{};
            m.mod_id = D2_MOD_ENCHANTRESS_NATURES_ATTENDANTS;
            m.caster_slot = (int8_t)caster;
            m.flags = 0u;
            m.duration = dur;
            m.tick_interval = interval;
            m.dot_dmg = -per_tick;
            m.dot_dmg_type = D2_DMG_PURE;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }

    /* slot == 3: Untouchable passive marker + optional slow on target_idx. */
    D2Modifier passive{};
    passive.mod_id = D2_MOD_ENCHANTRESS_UNTOUCHABLE;
    passive.caster_slot = (int8_t)caster;
    passive.flags = 0u;
    passive.duration = -1.0f;
    d2_hc_apply_mod(env, ext, caster, &passive);
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
        target_idx != caster && env->heroes[target_idx].alive) {
        d2_hero_enchantress_untouchable_slow_attacker(env, ext, caster,
                                                       target_idx, rank);
    }
    return 1;
}

#endif /* DOTA2_HERO_ENCHANTRESS_CUH */
