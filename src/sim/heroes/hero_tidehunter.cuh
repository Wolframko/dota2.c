#ifndef DOTA2_HERO_TIDEHUNTER_CUH
#define DOTA2_HERO_TIDEHUNTER_CUH

#include "hero_common.cuh"

/*
 * Tidehunter (npc_dota_hero_tidehunter, hero_id = 29) - Patch 7.42 clean-room kit:
 *   Q Gush:          100/160/220/280 mag dmg, -3/-4/-5/-6 armor, -40% MS, 4s, 700 range.
 *   W Kraken Shell:  passive 15/35/55/75% dmg reduction + cleanse threshold 600/550/500/450;
 *                    active 4s double effectiveness (200%) with -40% self MS + strong dispel.
 *   E Anchor Smash:  50/100/150/200 + attack dmg physical AoE, -25/-30/-35/-40% enemy
 *                    attack damage for 6s.
 *   R Ravage:        1250u AoE, 275/365/455 mag dmg, 2.0/2.2/2.4s stun.
 */

#define D2_MOD_TH_GUSH             2901u
#define D2_MOD_TH_ANCHOR_SMASH     2902u
#define D2_MOD_TH_RAVAGE           2903u
#define D2_MOD_TH_KRAKEN_ACTIVE    2904u

DOTA_HD int d2_hero_tidehunter_find_target(const D2EnvState *env, int caster,
                                           float tx, float ty, int target_idx,
                                           float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES) {
        const D2Hero *t = &env->heroes[target_idx];
        if (t->alive && t->max_hp > 0.0f && t->team != h->team) return target_idx;
    }
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range * max_range;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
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

/* Patch 7.42 Kraken Shell passive reduction (fraction) and cleanse threshold. */
DOTA_HD float d2_hero_tidehunter_kraken_shell_passive(const D2EnvState *env,
                                                      const D2HeroExtState *ext,
                                                      int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 1);
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    static const float red[4] = { 0.15f, 0.35f, 0.55f, 0.75f };
    return red[rank - 1];
}

DOTA_HD float d2_hero_tidehunter_kraken_shell_threshold(const D2EnvState *env,
                                                        const D2HeroExtState *ext,
                                                        int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 1);
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    static const float thr[4] = { 600.0f, 550.0f, 500.0f, 450.0f };
    return thr[rank - 1];
}

/* Effective Kraken Shell damage reduction including the active 200% boost. */
DOTA_HD float d2_hero_tidehunter_kraken_shell_reduction(const D2EnvState *env,
                                                        const D2HeroExtState *ext,
                                                        int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    float red = d2_hero_tidehunter_kraken_shell_passive(env, ext, caster);
    int active = 0;
    if (ext) {
        const D2HeroModBank *bank = &ext->mods[caster];
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            const D2Modifier *m = &bank->mods[i];
            if (m->active && m->mod_id == D2_MOD_TH_KRAKEN_ACTIVE && m->remaining > 0.0f) {
                active = 1;
                break;
            }
        }
    }
    if (active) red *= 2.0f; /* active_pct_effectiveness = 200 */
    return red;
}

/* Strong dispel helper for Kraken Shell active. */
DOTA_HD int d2_hero_tidehunter_kraken_shell_dispel(D2EnvState *env,
                                                   D2HeroExtState *ext,
                                                   int caster) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    d2_mod_dispel(&ext->mods[caster], 1, 1);
    h->stun_timer = 0.0f;
    h->slow_timer = 0.0f;
    h->slow_pct = 0.0f;
    h->silence_timer = 0.0f;
    return 1;
}

DOTA_HD int d2_hero_tidehunter_cast(D2EnvState *env, D2HeroExtState *ext,
                                    const D2MapData *map, int caster,
                                    int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Gush: single-target magical nuke + armor shred + 40% slow for 4s */
        static const float gush_dmg[4]   = { 100.0f, 160.0f, 220.0f, 280.0f };
        static const float gush_armor[4] = { 3.0f, 4.0f, 5.0f, 6.0f };
        int r_idx = rank - 1;
        if (r_idx > 3) r_idx = 3;
        int tgt = d2_hero_tidehunter_find_target(env, caster, tx, ty,
                                                 target_idx, 700.0f);
        if (tgt < 0) return 0;
        d2_hc_deal_hero_damage(env, ext, caster, tgt, gush_dmg[r_idx],
                               D2_DMG_MAGICAL, 0);
        if (env->heroes[tgt].alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_TH_GUSH;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 4.0f;
            m.delta_armor = -gush_armor[r_idx];
            m.delta_ms_pct = -0.40f;
            d2_hc_apply_mod(env, ext, tgt, &m);
        }
        return 1;
    }

    if (slot == 1) {
        /* Kraken Shell active: strong dispel + 4s 200% reduction boost at -40% MS */
        d2_hero_tidehunter_kraken_shell_dispel(env, ext, caster);
        D2Modifier m{};
        m.mod_id = D2_MOD_TH_KRAKEN_ACTIVE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = 4.0f;
        m.delta_ms_pct = -0.40f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 2) {
        /* Anchor Smash: physical AoE around caster + enemy attack dmg reduction */
        static const float smash_bonus[4] = { 50.0f, 100.0f, 150.0f, 200.0f };
        static const float smash_red[4]   = { 0.25f, 0.30f, 0.35f, 0.40f };
        int r_idx = rank - 1;
        if (r_idx > 3) r_idx = 3;
        float raw = h->base_dmg + smash_bonus[r_idx];
        const float rad2 = 375.0f * 375.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x;
            float dy = e->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, raw, D2_DMG_PHYSICAL, 0);
            if (e->alive) {
                D2Modifier m{};
                m.mod_id = D2_MOD_TH_ANCHOR_SMASH;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = 6.0f;
                float base_dmg = (e->base_dmg > 1.0f) ? e->base_dmg : 100.0f;
                m.delta_dmg = -smash_red[r_idx] * base_dmg;
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        return 1;
    }

    if (slot == 3) {
        /* Ravage: 1250u magical AoE + 2.0/2.2/2.4s stun */
        static const float ravage_dmg[3] = { 275.0f, 365.0f, 455.0f };
        static const float ravage_stun[3] = { 2.0f, 2.2f, 2.4f };
        int r_idx = rank - 1;
        if (r_idx > 2) r_idx = 2;
        const float rad2 = 1250.0f * 1250.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x;
            float dy = e->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
            if (env->mode == 0) {
                d2_hc_deal_hero_damage(env, ext, caster, i, ravage_dmg[r_idx],
                                       D2_DMG_MAGICAL, 0);
            }
            if (e->alive) {
                D2Modifier m{};
                m.mod_id = D2_MOD_TH_RAVAGE;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = ravage_stun[r_idx];
                m.state_mask = D2_STATE_STUNNED;
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        if (env->mode != 0) {
            D2Thinker th{};
            th.effect_id = 2909u;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_MAGICAL;
            th.pierces_bkb = 0;
            th.x = h->x;
            th.y = h->y;
            th.radius = 1250.0f;
            th.delay = 18.0f / 30.0f;
            th.duration = 0.0f;
            th.interval = 0.0f;
            th.dmg = ravage_dmg[r_idx];
            th.apply_mod_id = 0u;
            th.apply_mod_dur = 0.0f;
            th.apply_state_mask = 0u;
            th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &th);
        }
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_TIDEHUNTER_CUH */
