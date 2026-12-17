#ifndef DOTA2_HERO_BREWMASTER_CUH
#define DOTA2_HERO_BREWMASTER_CUH

#include "hero_common.cuh"

/*
 * Brewmaster (npc_dota_hero_brewmaster, hero_id = 78) - clean-room Patch 7.42
 * numeric kit:
 *   Q Thunder Clap: 400 radius around caster, 80/160/240/320 magic,
 *       -15/30/45/60% MS and -15/30/45/60 attack speed slow for
 *       3.5/3.75/4.0/4.25s, 18/16/14/12s CD, 100 mana, 0.3s cast point.
 *   W Cinder Brew: 950 range point, 400 radius, 40/70/100/130 physical
 *       impact + 5s debuff, -24/28/32/36% MS slow and 75/150/225/300
 *       physical ignite DoT over 5s, 19/17/15/13s CD, 50/60/70/80 mana,
 *       0.2s cast point.
 *   E Drunken Brawler: passive +3/5/7/9 armor, +4/6/8/10% MS,
 *       +10/20/30/40 AS, 15/20/25/30% evasion, 8/12/16/20% magic resist,
 *       20% PRD crit for 120/140/160/180% damage.
 *   R Primal Split: 16/20/24s invulnerable/hasted split with boulder burst
 *       of 35/70/105 physical damage in 350u, 140/130/120s CD,
 *       150/200/250 mana, 0.55s cast point.
 */

#define D2_MOD_BRM_THUNDER_CLAP 57601u
#define D2_MOD_BRM_CINDER_BREW 57602u
#define D2_MOD_BRM_DRUNKEN_BRAWLER 57603u
#define D2_MOD_BRM_PRIMAL_SPLIT 57604u

DOTA_HD int d2_hero_brewmaster_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_brewmaster_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_brewmaster_thunder_clap_radius(void) {
    return 400.0f;
}

DOTA_HD float d2_hero_brewmaster_thunder_clap_damage(int rank) {
    static const float v[4] = { 80.0f, 160.0f, 240.0f, 320.0f };
    return v[d2_hero_brewmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_brewmaster_thunder_clap_slow_pct(int rank) {
    static const float v[4] = { 15.0f, 30.0f, 45.0f, 60.0f };
    return v[d2_hero_brewmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_brewmaster_thunder_clap_attack_speed_slow(int rank) {
    static const float v[4] = { 15.0f, 30.0f, 45.0f, 60.0f };
    return v[d2_hero_brewmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_brewmaster_thunder_clap_duration(int rank) {
    static const float v[4] = { 3.5f, 3.75f, 4.0f, 4.25f };
    return v[d2_hero_brewmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_brewmaster_cinder_brew_radius(void) {
    return 400.0f;
}

DOTA_HD float d2_hero_brewmaster_cinder_brew_cast_range(void) {
    return 950.0f;
}

DOTA_HD float d2_hero_brewmaster_cinder_brew_duration(void) {
    return 5.0f;
}

DOTA_HD float d2_hero_brewmaster_cinder_brew_slow_pct(int rank) {
    static const float v[4] = { 24.0f, 28.0f, 32.0f, 36.0f };
    return v[d2_hero_brewmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_brewmaster_cinder_brew_impact_damage(int rank) {
    static const float v[4] = { 40.0f, 70.0f, 100.0f, 130.0f };
    return v[d2_hero_brewmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_brewmaster_cinder_brew_total_ignite(int rank) {
    static const float v[4] = { 75.0f, 150.0f, 225.0f, 300.0f };
    return v[d2_hero_brewmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_brewmaster_cinder_brew_ignite_tick(int rank) {
    return d2_hero_brewmaster_cinder_brew_total_ignite(rank) /
           d2_hero_brewmaster_cinder_brew_duration();
}

DOTA_HD float d2_hero_brewmaster_drunken_brawler_armor(int rank) {
    static const float v[4] = { 3.0f, 5.0f, 7.0f, 9.0f };
    return v[d2_hero_brewmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_brewmaster_drunken_brawler_ms_pct(int rank) {
    static const float v[4] = { 4.0f, 6.0f, 8.0f, 10.0f };
    return v[d2_hero_brewmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_brewmaster_drunken_brawler_evasion_pct(int rank) {
    static const float v[4] = { 15.0f, 20.0f, 25.0f, 30.0f };
    return v[d2_hero_brewmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_brewmaster_drunken_brawler_crit_chance(void) {
    return 0.20f;
}

DOTA_HD float d2_hero_brewmaster_drunken_brawler_crit_multiplier(int rank) {
    static const float v[4] = { 1.2f, 1.4f, 1.6f, 1.8f };
    return v[d2_hero_brewmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_brewmaster_drunken_brawler_attack_speed(int rank) {
    static const float v[4] = { 10.0f, 20.0f, 30.0f, 40.0f };
    return v[d2_hero_brewmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_brewmaster_drunken_brawler_magic_resist_pct(int rank) {
    static const float v[4] = { 8.0f, 12.0f, 16.0f, 20.0f };
    return v[d2_hero_brewmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_brewmaster_primal_split_duration(int rank) {
    static const float v[3] = { 16.0f, 20.0f, 24.0f };
    return v[d2_hero_brewmaster_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_brewmaster_primal_split_damage(int rank) {
    static const float v[3] = { 35.0f, 70.0f, 105.0f };
    return v[d2_hero_brewmaster_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_brewmaster_primal_split_boulder_radius(void) {
    return 350.0f;
}

/* Drunken Brawler PRD crit roll (20%, pity streak in slot 2). */
DOTA_HD int d2_hero_brewmaster_drunken_brawler_crit_roll(
    D2EnvState *env, D2HeroExtState *ext, int caster, int rank,
    float base_dmg, float *out_dmg) {
    rank = d2_hero_brewmaster_clamp4(rank);
    int crit = 0;
    if (env && ext && caster >= 0 && caster < D2_MAX_HEROES) {
        crit = d2_prd_roll(d2_hero_brewmaster_drunken_brawler_crit_chance(),
                           &ext->prd_streak[caster][2], &env->rng_state);
    }
    float mult = crit
                     ? d2_hero_brewmaster_drunken_brawler_crit_multiplier(rank)
                     : 1.0f;
    if (out_dmg) *out_dmg = base_dmg * mult;
    return crit;
}

/* Primal Split boulder burst around the transformed Brewmaster. */
DOTA_HD int d2_hero_brewmaster_primal_split_boulder(D2EnvState *env,
                                                    D2HeroExtState *ext,
                                                    int caster, int rank) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    rank = d2_hero_brewmaster_clamp3(rank);
    float rad = d2_hero_brewmaster_primal_split_boulder_radius();
    float r2 = rad * rad;
    float dmg = d2_hero_brewmaster_primal_split_damage(rank);
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        if (dx * dx + dy * dy > r2) continue;
        d2_hc_deal_hero_damage(env, ext, caster, i, dmg,
                               D2_DMG_PHYSICAL, 0);
        ++hits;
    }
    return hits;
}

DOTA_HD int d2_hero_brewmaster_cast(D2EnvState *env, D2HeroExtState *ext,
                                    const D2MapData *map, int caster,
                                    int slot, float tx, float ty,
                                    int target_idx) {
    (void)map;
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Thunder Clap - AoE magic nuke + MS/AS slow. */
        int r4 = d2_hero_brewmaster_clamp4(rank);
        float rad = d2_hero_brewmaster_thunder_clap_radius();
        float r2 = rad * rad;
        float slow = d2_hero_brewmaster_thunder_clap_slow_pct(r4);
        float as_slow = d2_hero_brewmaster_thunder_clap_attack_speed_slow(r4);
        float dur = d2_hero_brewmaster_thunder_clap_duration(r4);
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > r2) continue;
            d2_hc_deal_hero_damage(
                env, ext, caster, i,
                d2_hero_brewmaster_thunder_clap_damage(r4),
                D2_DMG_MAGICAL, 0);
            if (!e->alive || !ext) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_BRM_THUNDER_CLAP;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = dur;
            m.delta_ms_pct = -slow * 0.01f;
            m.delta_as = -as_slow;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Cinder Brew - AoE physical impact + slow/ignited DoT debuff. */
        int r4 = d2_hero_brewmaster_clamp4(rank);
        float cx = tx, cy = ty;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            cx = env->heroes[target_idx].x;
            cy = env->heroes[target_idx].y;
        } else if (fabsf(tx) < 1e-4f && fabsf(ty) < 1e-4f) {
            float best = d2_hero_brewmaster_cinder_brew_cast_range();
            best = best * best;
            int found = -1;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; found = i; }
            }
            if (found >= 0) {
                cx = env->heroes[found].x;
                cy = env->heroes[found].y;
            } else {
                cx = h->x;
                cy = h->y;
            }
        }
        float dx = cx - h->x, dy = cy - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        float maxr = d2_hero_brewmaster_cinder_brew_cast_range();
        if (d > maxr && d > 1e-4f) {
            cx = h->x + dx / d * maxr;
            cy = h->y + dy / d * maxr;
        }
        float rad = d2_hero_brewmaster_cinder_brew_radius();
        float r2 = rad * rad;
        float slow = d2_hero_brewmaster_cinder_brew_slow_pct(r4);
        float impact = d2_hero_brewmaster_cinder_brew_impact_damage(r4);
        float dur = d2_hero_brewmaster_cinder_brew_duration();
        /* Cinder Brew arms first, then detonates ~0.45s after the cast. */
        if (ext) {
            D2Thinker burst{};
            burst.effect_id = 57611u;
            burst.team = h->team;
            burst.caster_slot = (int8_t)caster;
            burst.dmg_type = D2_DMG_PHYSICAL;
            burst.pierces_bkb = 0;
            burst.x = cx;
            burst.y = cy;
            burst.radius = rad;
            burst.delay = 0.45f;
            burst.duration = 0.0f;
            burst.interval = 0.0f;
            burst.dmg = impact;
            burst.apply_mod_id = 0u;
            burst.apply_mod_dur = 0.0f;
            burst.apply_state_mask = 0u;
            burst.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &burst);
        }
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - cx, ey = e->y - cy;
            if (ex * ex + ey * ey > r2) continue;
            if (!ext) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_BRM_CINDER_BREW;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = dur;
            m.delta_ms_pct = -slow * 0.01f;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Drunken Brawler stance buff (evasion/crit/armor/MS). */
        if (!ext) return 0;
        int r4 = d2_hero_brewmaster_clamp4(rank);
        D2Modifier m{};
        m.mod_id = D2_MOD_BRM_DRUNKEN_BRAWLER;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.stacks = 1;
        m.max_stacks = 1;
        m.delta_armor = d2_hero_brewmaster_drunken_brawler_armor(r4);
        m.delta_ms_pct =
            d2_hero_brewmaster_drunken_brawler_ms_pct(r4) * 0.01f;
        m.delta_as = d2_hero_brewmaster_drunken_brawler_attack_speed(r4);
        m.delta_evasion =
            d2_hero_brewmaster_drunken_brawler_evasion_pct(r4) * 0.01f;
        m.delta_mr =
            d2_hero_brewmaster_drunken_brawler_magic_resist_pct(r4) * 0.01f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* slot == 3: Primal Split - invulnerable/haste buff + boulder burst. */
    if (!ext) return 0;
    int r3 = d2_hero_brewmaster_clamp3(rank);
    D2Modifier m{};
    m.mod_id = D2_MOD_BRM_PRIMAL_SPLIT;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_brewmaster_primal_split_duration(r3);
    m.stacks = 1;
    m.max_stacks = 1;
    m.state_mask = D2_STATE_INVULN | D2_STATE_PHASED;
    m.delta_ms_pct = 0.30f;
    d2_hc_apply_mod(env, ext, caster, &m);
    d2_hero_brewmaster_primal_split_boulder(env, ext, caster, r3);
    return 1;
}

#endif /* DOTA2_HERO_BREWMASTER_CUH */
