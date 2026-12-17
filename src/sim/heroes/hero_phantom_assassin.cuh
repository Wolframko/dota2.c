#ifndef DOTA2_HERO_PHANTOM_ASSASSIN_CUH
#define DOTA2_HERO_PHANTOM_ASSASSIN_CUH

#include "hero_common.cuh"

/*
 * Phantom Assassin (npc_dota_hero_phantom_assassin, hero_id = 44) — Patch 7.42 kit:
 *   Q Stifling Dagger: 65/70/75/80 base + 30/45/60/75% attack damage physical,
 *                      -50% MS slow for 2.1/2.4/2.7/3.0s, 700..1150 range.
 *   W Phantom Strike:  blink up to 650/750/850/950 to target, +80/120/160/200 AS
 *                      for 3s, 2 charges, 40/45/50 mana.
 *   E Blur:            passive 20/30/40/50% evasion + active 20s +24% MS,
 *                      invisibility/phased, 45s CD, 40 mana.
 *   R Coup de Grace:   passive 17% PRD chance to crit for 200/325/450% total
 *                      damage (dagger crit chance 34%), 6/8/10s mark.
 */

#define D2_MOD_PA_STIFLING_DAGGER  44001u
#define D2_MOD_PA_PHANTOM_STRIKE   44002u
#define D2_MOD_PA_BLUR             44003u
#define D2_MOD_PA_BLUR_ACTIVE      44004u
#define D2_MOD_PA_COUP_DE_GRACE    44005u
#define D2_MOD_PA_MARK_OF_DEATH    44006u

DOTA_HD int d2_hero_phantom_assassin_pick_enemy(D2EnvState *env, int caster,
                                  int target_idx, float tx, float ty,
                                  float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            return target_idx;
        }
    }
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x;
        float cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = e->x - tx;
        float dy = e->y - ty;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

/* Q Stifling Dagger physical damage: base_damage + attack_factor * attack dmg. */
DOTA_HD float d2_hero_phantom_assassin_stifling_dagger_damage(int rank, float attack_dmg) {
    static const float base[4]  = { 65.0f, 70.0f, 75.0f, 80.0f };
    static const float factor[4] = { 0.30f, 0.45f, 0.60f, 0.75f };
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    return base[rank - 1] + factor[rank - 1] * attack_dmg;
}

/* E Blur passive evasion fraction. */
DOTA_HD float d2_hero_phantom_assassin_blur_evasion(int rank) {
    static const float ev[4] = { 0.20f, 0.30f, 0.40f, 0.50f };
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    return ev[rank - 1];
}

/*
 * R Coup de Grace PRD crit roll (17% chance, 200/325/450% total damage).
 * Returns 1 on crit; *out_dmg is base_dmg * crit multiplier (or base_dmg).
 */
DOTA_HD int d2_hero_phantom_assassin_coup_de_grace_roll(D2EnvState *env, D2HeroExtState *ext,
                                          int caster, int rank, float base_dmg,
                                          float *out_dmg) {
    static const float crit_pct[3] = { 200.0f, 325.0f, 450.0f };
    static const float mark_dur[3] = { 6.0f, 8.0f, 10.0f };
    if (rank < 1) rank = 1;
    if (rank > 3) rank = 3;
    int crit = 0;
    if (env && ext && caster >= 0 && caster < D2_MAX_HEROES) {
        crit = d2_prd_roll(0.17f, &ext->prd_streak[caster][3], &env->rng_state);
    }
    float mult = crit ? crit_pct[rank - 1] * 0.01f : 1.0f;
    if (out_dmg) *out_dmg = base_dmg * mult;
    if (crit && env && ext && caster >= 0 && caster < D2_MAX_HEROES) {
        D2Modifier mark{};
        mark.mod_id = D2_MOD_PA_MARK_OF_DEATH;
        mark.caster_slot = (int8_t)caster;
        mark.flags = 0u;
        mark.duration = mark_dur[rank - 1];
        d2_hc_apply_mod(env, ext, caster, &mark);
    }
    return crit;
}

DOTA_HD int d2_hero_phantom_assassin_cast(D2EnvState *env, D2HeroExtState *ext,
                                          const D2MapData *map, int caster,
                                          int slot, float tx, float ty,
                                          int target_idx) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Stifling Dagger */
        static const float range[4]   = { 700.0f, 850.0f, 1000.0f, 1150.0f };
        static const float slow_dur[4] = { 2.1f, 2.4f, 2.7f, 3.0f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        int tgt = d2_hero_phantom_assassin_pick_enemy(env, caster, target_idx, tx, ty, range[r]);
        if (tgt < 0) return 0;
        float raw = d2_hero_phantom_assassin_stifling_dagger_damage(rank, h->base_dmg);
        d2_hc_deal_hero_damage(env, ext, caster, tgt, raw, D2_DMG_PHYSICAL, 0);
        if (env->heroes[tgt].alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_PA_STIFLING_DAGGER;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = slow_dur[r];
            m.delta_ms_pct = -0.50f;
            d2_hc_apply_mod(env, ext, tgt, &m);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Phantom Strike — blink to target + attack speed buff */
        static const float cast_range[4] = { 650.0f, 750.0f, 850.0f, 950.0f };
        static const float bonus_as[4]   = { 80.0f, 120.0f, 160.0f, 200.0f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        int tgt = d2_hero_phantom_assassin_pick_enemy(env, caster, target_idx, tx, ty, cast_range[r]);
        if (tgt < 0) return 0;
        D2Hero *t = &env->heroes[tgt];
        d2_hc_blink_to(env, map, caster, t->x, t->y, cast_range[r]);
        D2Modifier m{};
        m.mod_id = D2_MOD_PA_PHANTOM_STRIKE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = 3.0f;
        m.delta_as = bonus_as[r];
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 2) {
        /* E: Blur — passive evasion + active MS/invis/phase */
        if (rank > 4) rank = 4;
        D2Modifier passive{};
        passive.mod_id = D2_MOD_PA_BLUR;
        passive.caster_slot = (int8_t)caster;
        passive.flags = 0u;
        passive.duration = -1.0f;
        passive.delta_evasion = d2_hero_phantom_assassin_blur_evasion(rank);
        d2_hc_apply_mod(env, ext, caster, &passive);

        D2Modifier active{};
        active.mod_id = D2_MOD_PA_BLUR_ACTIVE;
        active.caster_slot = (int8_t)caster;
        active.flags = 0u;
        active.duration = 20.0f;
        active.delta_ms_pct = 0.24f;
        active.state_mask = D2_STATE_INVIS | D2_STATE_PHASED;
        d2_hc_apply_mod(env, ext, caster, &active);
        return 1;
    }

    if (slot == 3) {
        /* R: Coup de Grace passive marker (crit rolled by helper) */
        if (rank > 3) rank = 3;
        D2Modifier m{};
        m.mod_id = D2_MOD_PA_COUP_DE_GRACE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_PHANTOM_ASSASSIN_CUH */
