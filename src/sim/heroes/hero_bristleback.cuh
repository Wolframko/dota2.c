#ifndef DOTA2_HERO_BRISTLEBACK_CUH
#define DOTA2_HERO_BRISTLEBACK_CUH

#include "hero_common.cuh"

/*
 * Bristleback (npc_dota_hero_bristleback, hero_id = 99) - Patch 7.42 kit:
 *   Q Viscous Nasal Goo: stackable (max 6, 5s) armor shred + slow:
 *                        base armor 1/2/3/4 + per-stack armor 1/2/3/4,
 *                        base slow 12% + per-stack slow 3/6/9/12%.
 *   W Quill Spray:       700u AoE physical, 25/45/65/85 base + 30 per existing
 *                        quill stack (cap 500), 14s stacking debuff.
 *   E Bristleback:       passive rear/side damage reduction helper:
 *                        back 16/24/32/40% within 70 deg of rear,
 *                        side 8/12/16/20% within 110 deg of rear.
 *   R Warpath:           each cast adds stack (max 8/10/12, 16/18/20s):
 *                        +12/16/20 dmg and +2/2.5/3% MS per stack.
 */

#define D2_MOD_BB_GOO_BASE         9901u
#define D2_MOD_BB_GOO_STACK        9902u
#define D2_MOD_BB_QUILL_STACK      9903u
#define D2_MOD_BB_WARPATH          9904u

DOTA_HD int d2_hero_bristleback_find_target(const D2EnvState *env, int caster,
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

/* Bristleback passive damage reduction toward an attacker position. */
DOTA_HD float d2_hero_bristleback_damage_reduction(const D2EnvState *env,
                                                   const D2HeroExtState *ext,
                                                   int caster,
                                                   float attacker_x,
                                                   float attacker_y) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    const D2Hero *h = &env->heroes[caster];
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    static const float back_red[4] = { 0.16f, 0.24f, 0.32f, 0.40f };
    static const float side_red[4] = { 0.08f, 0.12f, 0.16f, 0.20f };
    float dx = attacker_x - h->x;
    float dy = attacker_y - h->y;
    if (dx * dx + dy * dy < 1e-6f) return 0.0f;
    float ang = atan2f(dy, dx);
    float diff = ang - h->yaw;
    while (diff > D2_PI_F) diff -= 2.0f * D2_PI_F;
    while (diff < -D2_PI_F) diff += 2.0f * D2_PI_F;
    if (diff < 0.0f) diff = -diff;
    float from_back = D2_PI_F - diff; /* 0 = directly behind, pi = directly in front */
    float deg = 57.2957795131f;
    if (from_back <= 70.0f / deg) return back_red[rank - 1];
    if (from_back <= 110.0f / deg) return side_red[rank - 1];
    return 0.0f;
}

DOTA_HD float d2_hero_bristleback_mitigate(const D2EnvState *env,
                                           const D2HeroExtState *ext,
                                           int caster,
                                           float attacker_x, float attacker_y,
                                           float raw_dmg) {
    float red = d2_hero_bristleback_damage_reduction(env, ext, caster,
                                                     attacker_x, attacker_y);
    float out = raw_dmg * (1.0f - red);
    return out < 0.0f ? 0.0f : out;
}

DOTA_HD int d2_hero_bristleback_cast(D2EnvState *env, D2HeroExtState *ext,
                                     const D2MapData *map, int caster,
                                     int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Viscous Nasal Goo: base + stacking armor shred and slow */
        static const float goo_base_armor[4] = { 1.0f, 2.0f, 3.0f, 4.0f };
        static const float goo_stack_armor[4] = { 1.0f, 2.0f, 3.0f, 4.0f };
        static const float goo_stack_slow[4] = { 0.03f, 0.06f, 0.09f, 0.12f };
        int r_idx = rank - 1;
        if (r_idx > 3) r_idx = 3;
        int tgt = d2_hero_bristleback_find_target(env, caster, tx, ty,
                                                  target_idx, 650.0f);
        if (tgt < 0) return 0;

        D2Modifier base{};
        base.mod_id = D2_MOD_BB_GOO_BASE;
        base.caster_slot = (int8_t)caster;
        base.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        base.duration = 5.0f;
        base.delta_armor = -goo_base_armor[r_idx];
        base.delta_ms_pct = -0.12f;
        d2_hc_apply_mod(env, ext, tgt, &base);

        D2Modifier st{};
        st.mod_id = D2_MOD_BB_GOO_STACK;
        st.caster_slot = (int8_t)caster;
        st.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                   D2_MOD_FLAG_STACK_REFRESH;
        st.duration = 5.0f;
        st.max_stacks = 6;
        st.delta_armor = -goo_stack_armor[r_idx];
        st.delta_ms_pct = -goo_stack_slow[r_idx];
        d2_hc_apply_mod(env, ext, tgt, &st);

        /* Mirror exact stacked slow onto D2Hero.slow_pct. */
        D2ModAggStats agg = d2_mod_aggregate(&ext->mods[tgt]);
        if (agg.ms_pct < 0.0f) {
            float sp = -agg.ms_pct;
            if (sp > 0.95f) sp = 0.95f;
            if (sp > env->heroes[tgt].slow_pct) env->heroes[tgt].slow_pct = sp;
            env->heroes[tgt].slow_timer = 5.0f;
        }
        return 1;
    }

    if (slot == 1) {
        /* Quill Spray: AoE physical, bonus scales with existing quill stacks */
        static const float quill_base[4] = { 25.0f, 45.0f, 65.0f, 85.0f };
        static const float quill_stack_dmg = 30.0f;
        static const float quill_stack_dur = 14.0f;
        static const float quill_max_dmg = 500.0f;
        int r_idx = rank - 1;
        if (r_idx > 3) r_idx = 3;
        const float rad2 = 700.0f * 700.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x;
            float dy = e->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;

            int prior = 0;
            D2HeroModBank *bank = &ext->mods[i];
            for (int k = 0; k < D2_MAX_MODS_PER_HERO; ++k) {
                D2Modifier *m = &bank->mods[k];
                if (m->active && m->mod_id == D2_MOD_BB_QUILL_STACK &&
                    m->caster_slot == (int8_t)caster && m->remaining > 0.0f) {
                    prior = (int)m->stacks;
                    break;
                }
            }
            float bonus = quill_stack_dmg * (float)prior;
            if (bonus > quill_max_dmg) bonus = quill_max_dmg;
            float raw = quill_base[r_idx] + bonus;
            d2_hc_deal_hero_damage(env, ext, caster, i, raw, D2_DMG_PHYSICAL, 0);
            if (e->alive) {
                D2Modifier m{};
                m.mod_id = D2_MOD_BB_QUILL_STACK;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                          D2_MOD_FLAG_STACK_REFRESH;
                m.duration = quill_stack_dur;
                m.max_stacks = 255;
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        return 1;
    }

    if (slot == 2) {
        /* Passive Bristleback: reduction is provided by the helper functions. */
        return 1;
    }

    if (slot == 3) {
        /* Warpath: stacking self damage + % movement speed buff */
        static const int warpath_max[3]   = { 8, 10, 12 };
        static const float warpath_dmg[3] = { 12.0f, 16.0f, 20.0f };
        static const float warpath_ms[3]  = { 0.02f, 0.025f, 0.03f };
        static const float warpath_dur[3] = { 16.0f, 18.0f, 20.0f };
        int r_idx = rank - 1;
        if (r_idx > 2) r_idx = 2;
        D2Modifier m{};
        m.mod_id = D2_MOD_BB_WARPATH;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = warpath_dur[r_idx];
        m.max_stacks = (uint8_t)warpath_max[r_idx];
        m.delta_dmg = warpath_dmg[r_idx];
        m.delta_ms_pct = warpath_ms[r_idx];
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_BRISTLEBACK_CUH */
