#ifndef DOTA2_HERO_OMNIKNIGHT_CUH
#define DOTA2_HERO_OMNIKNIGHT_CUH

#include "hero_common.cuh"

/*
 * Omniknight (npc_dota_hero_omniknight, hero_id = 57) - Patch 7.42 clean-room kit:
 *   Q Purification: heals target ally 90/160/230/300 and deals the same amount
 *                   as pure damage to enemies in a 260u radius around the ally,
 *                   700 cast range, 15/14/13/12s CD, 90/105/120/135 mana.
 *   W Martyr:       strong dispel + debuff immunity for 5s + 60% magic
 *                   resistance + 8/12/16/20 HP regen per second, 700 range,
 *                   40/35/30/25s CD, 90/105/120/135 mana.
 *   E Hammer of Purity: attack nuke 25/45/65/85 + 30/50/70/90% of attack damage
 *                   as pure damage (BKB piercing), -75% MS for 0.2s, 225 range,
 *                   13/10/7/4s CD, 0 mana.
 *   R Guardian Angel: 700u ally aura for 4/4.75/5.5s granting physical
 *                   immunity (modeled as massive armor), 100/90/80s CD,
 *                   125/175/225 mana, 0.4s cast point.
 */

#define D2_MOD_OMNIKNIGHT_PURIFICATION     5701u
#define D2_MOD_OMNIKNIGHT_MARTYR           5702u
#define D2_MOD_OMNIKNIGHT_HAMMER_PURITY    5703u
#define D2_MOD_OMNIKNIGHT_GUARDIAN_ANGEL   5704u
#define D2_MOD_OMNIKNIGHT_DEGEN_AURA       5705u

DOTA_HD int d2_hero_omniknight_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_omniknight_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_omniknight_purification_heal(int rank) {
    static const float heal[4] = { 90.0f, 160.0f, 230.0f, 300.0f };
    return heal[d2_hero_omniknight_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_omniknight_purification_radius(int rank) {
    (void)rank;
    return 260.0f;
}

DOTA_HD float d2_hero_omniknight_martyr_hp_regen(int rank) {
    static const float regen[4] = { 8.0f, 12.0f, 16.0f, 20.0f };
    return regen[d2_hero_omniknight_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_omniknight_martyr_magic_resist_pct(int rank) {
    (void)rank;
    return 60.0f;
}

DOTA_HD float d2_hero_omniknight_martyr_duration(int rank) {
    (void)rank;
    return 5.0f;
}

DOTA_HD float d2_hero_omniknight_hammer_bonus_damage(int rank) {
    static const float bonus[4] = { 25.0f, 45.0f, 65.0f, 85.0f };
    return bonus[d2_hero_omniknight_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_omniknight_hammer_base_damage_pct(int rank) {
    static const float pct[4] = { 30.0f, 50.0f, 70.0f, 90.0f };
    return pct[d2_hero_omniknight_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_omniknight_hammer_damage(int rank, float attack_dmg) {
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    return d2_hero_omniknight_hammer_bonus_damage(rank) +
           attack_dmg * d2_hero_omniknight_hammer_base_damage_pct(rank) * 0.01f;
}

/* Patch 7.42 ability-spec flat pure damage scalar (rank 1..4: 30/50/70/90). */
DOTA_HD float d2_hero_omniknight_hammer_base_damage(int rank) {
    static const float base[4] = { 30.0f, 50.0f, 70.0f, 90.0f };
    return base[d2_hero_omniknight_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_omniknight_hammer_slow_pct(int rank) {
    (void)rank;
    return 75.0f;
}

DOTA_HD float d2_hero_omniknight_hammer_slow_duration(int rank) {
    (void)rank;
    return 0.2f;
}

DOTA_HD float d2_hero_omniknight_hammer_heal_pct(int rank) {
    (void)rank;
    return 40.0f;
}

DOTA_HD float d2_hero_omniknight_hammer_heal_duration(int rank) {
    (void)rank;
    return 4.0f;
}

DOTA_HD int d2_hero_omniknight_hammer_total_ticks(int rank) {
    (void)rank;
    return 4;
}

DOTA_HD float d2_hero_omniknight_guardian_angel_duration(int rank) {
    static const float dur[3] = { 4.0f, 4.75f, 5.5f };
    return dur[d2_hero_omniknight_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_omniknight_guardian_angel_radius(int rank) {
    (void)rank;
    return 700.0f;
}

DOTA_HD int d2_hero_omniknight_pick_enemy(D2EnvState *env, int caster,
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

DOTA_HD int d2_hero_omniknight_pick_ally(D2EnvState *env, int caster,
                                         int target_idx) {
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES) {
        D2Hero *a = &env->heroes[target_idx];
        if (a->alive && a->max_hp > 0.0f &&
            a->team == env->heroes[caster].team) {
            return target_idx;
        }
    }
    return caster;
}

DOTA_HD int d2_hero_omniknight_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q: Purification - ally heal + pure AoE nuke around the ally. */
        int target = d2_hero_omniknight_pick_ally(env, caster, target_idx);
        D2Hero *a = &env->heroes[target];
        float amount = d2_hero_omniknight_purification_heal(rank);
        d2_hc_heal(env, target, amount);
        float radius = d2_hero_omniknight_purification_radius(rank) + 24.0f;
        float rad2 = radius * radius;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || i == target || !e->alive ||
                e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - a->x, dy = e->y - a->y;
            if (dx * dx + dy * dy > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, amount,
                                   D2_DMG_PURE, 1);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Martyr - strong dispel, BKB/debuff immunity, MR, HP regen. */
        int target = d2_hero_omniknight_pick_ally(env, caster, target_idx);
        D2Hero *a = &env->heroes[target];
        d2_mod_dispel(&ext->mods[target], 1, 1);
        a->stun_timer = 0.0f;
        a->slow_timer = 0.0f;
        a->slow_pct = 0.0f;
        a->silence_timer = 0.0f;
        D2Modifier m{};
        m.mod_id = D2_MOD_OMNIKNIGHT_MARTYR;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_omniknight_martyr_duration(rank);
        m.state_mask = D2_STATE_BKB;
        m.delta_mr = d2_hero_omniknight_martyr_magic_resist_pct(rank) * 0.01f;
        m.tick_interval = 1.0f;
        m.dot_dmg = -d2_hero_omniknight_martyr_hp_regen(rank);
        m.dot_dmg_type = D2_DMG_PURE;
        d2_hc_apply_mod(env, ext, target, &m);
        return 1;
    }

    if (slot == 2) {
        /* E: Hammer of Purity - pure attack nuke + short heavy slow. */
        int target = d2_hero_omniknight_pick_enemy(env, caster, target_idx,
                                                   tx, ty, 225.0f);
        if (target < 0) return 0;
        D2ModAggStats agg = ext ? d2_mod_aggregate(&ext->mods[caster])
                                : D2ModAggStats{};
        float atk = h->base_dmg + agg.dmg;
        float raw = d2_hero_omniknight_hammer_damage(rank, atk);
        d2_hc_deal_hero_damage(env, ext, caster, target, raw,
                               D2_DMG_PURE, 1);
        D2Hero *te = &env->heroes[target];
        if (te->alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_OMNIKNIGHT_HAMMER_PURITY;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                      D2_MOD_FLAG_PIERCES_BKB;
            m.duration = d2_hero_omniknight_hammer_slow_duration(rank);
            m.delta_ms_pct =
                -d2_hero_omniknight_hammer_slow_pct(rank) * 0.01f;
            d2_hc_apply_mod(env, ext, target, &m);
        }
        return 1;
    }

    /* slot == 3: Guardian Angel - physical immunity aura for nearby allies. */
    float dur = d2_hero_omniknight_guardian_angel_duration(rank);
    float radius = d2_hero_omniknight_guardian_angel_radius(rank);
    float rad2 = radius * radius;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *a = &env->heroes[i];
        if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
        if (i != caster) {
            float dx = a->x - h->x, dy = a->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
        }
        D2Modifier m{};
        m.mod_id = D2_MOD_OMNIKNIGHT_GUARDIAN_ANGEL;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = dur;
        /* Physical immunity modeled as massive armor (magic still applies). */
        m.delta_armor = 10000000.0f;
        d2_hc_apply_mod(env, ext, i, &m);
    }
    return 1;
}

#endif /* DOTA2_HERO_OMNIKNIGHT_CUH */
