#ifndef DOTA2_HERO_URSA_CUH
#define DOTA2_HERO_URSA_CUH

#include "hero_common.cuh"

/*
 * Ursa (npc_dota_hero_ursa, hero_id = 70) - Patch 7.42 clean-room kit:
 *   Q Earthshock: 250u hop, 385u AoE, 80/140/200/260 magic,
 *       -16/-24/-32/-40% MS for 3.5s, 95 mana, 15/13/11/9s CD.
 *   W Overpower: 20s, +400 attack speed, 3/4/5/6 attacks,
 *       45/50/55/60 mana, 12/11/10/9s CD.
 *   E Fury Swipes: passive stacking physical bonus 12/20/28/36 per stack,
 *       8/12/16/20s reset window.
 *   R Enrage: 80% damage reduction + 50% status resistance for 4/4.5/5s,
 *       60/45/30s CD.
 */

#define D2_MOD_URSA_EARTHSHOCK        7001u
#define D2_MOD_URSA_OVER_POWER        7002u
#define D2_MOD_URSA_FURY_SWIPES       7003u
#define D2_MOD_URSA_ENRAGE            7004u

DOTA_HD float d2_hero_ursa_overpower_max_attacks(const D2EnvState *env,
                                                  const D2HeroExtState *ext,
                                                  int caster) {
    int rank = d2_hc_ability_rank(env, ext, caster, 1);
    if (rank <= 0) return 0.0f;
    if (rank > 4) rank = 4;
    static const float attacks[4] = { 3.0f, 4.0f, 5.0f, 6.0f };
    return attacks[rank - 1];
}

DOTA_HD float d2_hero_ursa_fury_swipes_per_stack(const D2EnvState *env,
                                                  const D2HeroExtState *ext,
                                                  int caster) {
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    if (rank > 4) rank = 4;
    static const float per_stack[4] = { 12.0f, 20.0f, 28.0f, 36.0f };
    return per_stack[rank - 1];
}

DOTA_HD float d2_hero_ursa_fury_swipes_reset_time(const D2EnvState *env,
                                                   const D2HeroExtState *ext,
                                                   int caster) {
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    if (rank > 4) rank = 4;
    static const float reset[4] = { 8.0f, 12.0f, 16.0f, 20.0f };
    return reset[rank - 1];
}

DOTA_HD int d2_hero_ursa_fury_swipes_stacks(const D2HeroExtState *ext,
                                             int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_URSA_FURY_SWIPES) {
            return (int)m->stacks;
        }
    }
    return 0;
}

/* Add one Fury Swipes stack (refreshes reset window). */
DOTA_HD int d2_hero_ursa_fury_swipes_apply_stack(D2EnvState *env,
                                                  D2HeroExtState *ext,
                                                  int caster, int target) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES) return 0;
    if (!env->heroes[target].alive) return 0;
    float per_stack = d2_hero_ursa_fury_swipes_per_stack(env, ext, caster);
    if (per_stack <= 0.0f) return 0;
    D2Modifier m{};
    m.mod_id = D2_MOD_URSA_FURY_SWIPES;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
              D2_MOD_FLAG_STACK_REFRESH;
    m.duration = d2_hero_ursa_fury_swipes_reset_time(env, ext, caster);
    m.max_stacks = 255;
    m.delta_dmg = per_stack;
    d2_hc_apply_mod(env, ext, target, &m);
    return d2_hero_ursa_fury_swipes_stacks(ext, target);
}

/* Physical attack with existing Fury Swipes stacks as bonus, then add a stack. */
DOTA_HD float d2_hero_ursa_fury_swipes_attack(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, int target,
                                               float attack_dmg) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    if (target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    D2Hero *t = &env->heroes[target];
    if (!t->alive || t->max_hp <= 0.0f || t->team == env->heroes[caster].team) return 0.0f;
    float per_stack = d2_hero_ursa_fury_swipes_per_stack(env, ext, caster);
    int stacks = d2_hero_ursa_fury_swipes_stacks(ext, target);
    float bonus = per_stack * (float)stacks;
    float raw = attack_dmg + bonus;
    if (raw < 0.0f) raw = 0.0f;
    d2_hc_deal_hero_damage(env, ext, caster, target, raw, D2_DMG_PHYSICAL, 0);
    if (env->heroes[target].alive) {
        d2_hero_ursa_fury_swipes_apply_stack(env, ext, caster, target);
    }
    return raw;
}

DOTA_HD int d2_hero_ursa_enrage_active(const D2HeroExtState *ext, int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_URSA_ENRAGE) return 1;
    }
    return 0;
}

DOTA_HD float d2_hero_ursa_enrage_damage_reduction(const D2HeroExtState *ext,
                                                    int caster) {
    return d2_hero_ursa_enrage_active(ext, caster) ? 0.80f : 0.0f;
}

DOTA_HD float d2_hero_ursa_enrage_mitigate(const D2HeroExtState *ext,
                                            int caster, float incoming_dmg) {
    if (incoming_dmg <= 0.0f) return 0.0f;
    float red = d2_hero_ursa_enrage_damage_reduction(ext, caster);
    return incoming_dmg * (1.0f - red);
}

DOTA_HD int d2_hero_ursa_cast(D2EnvState *env, D2HeroExtState *ext,
                              const D2MapData *map, int caster,
                              int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;

    if (slot == 0) {
        /* Earthshock: hop 250u, then AoE magic damage + MS slow. */
        static const float dmg[4] = { 80.0f, 140.0f, 200.0f, 260.0f };
        static const float slow[4] = { -0.16f, -0.24f, -0.32f, -0.40f };
        if (r > 3) r = 3;
        float dx = tx - h->x, dy = ty - h->y;
        if (dx * dx + dy * dy < 1e-6f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive) {
                dx = env->heroes[target_idx].x - h->x;
                dy = env->heroes[target_idx].y - h->y;
            } else {
                dx = cosf(h->yaw);
                dy = sinf(h->yaw);
            }
        }
        float d = sqrtf(dx * dx + dy * dy);
        if (d > 1e-4f) {
            float hx = h->x + (dx / d) * 250.0f;
            float hy = h->y + (dy / d) * 250.0f;
            d2_hc_blink_to(env, map, caster, hx, hy, 250.0f);
        }
        const float rad2 = 385.0f * 385.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - h->x, ey = e->y - h->y;
            if (ex * ex + ey * ey > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg[r], D2_DMG_MAGICAL, 0);
            if (e->alive) {
                D2Modifier m{};
                m.mod_id = D2_MOD_URSA_EARTHSHOCK;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = 3.5f;
                m.delta_ms_pct = slow[r];
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* Overpower: +400 AS with 3/4/5/6 attack charges, 20s. */
        static const float max_att[4] = { 3.0f, 4.0f, 5.0f, 6.0f };
        if (r > 3) r = 3;
        float ma = max_att[r];
        D2Modifier m{};
        m.mod_id = D2_MOD_URSA_OVER_POWER;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = 20.0f;
        m.stacks = (uint8_t)ma;
        m.max_stacks = (uint8_t)ma;
        m.delta_as = 400.0f / ma;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 2) {
        /* Fury Swipes passive: execute a basic attack helper roll. */
        int target = target_idx;
        if (target < 0 || target >= D2_MAX_HEROES ||
            !env->heroes[target].alive || env->heroes[target].team == h->team) {
            target = -1;
            float best = 150.0f * 150.0f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float ex = e->x - h->x, ey = e->y - h->y;
                float d2 = ex * ex + ey * ey;
                if (d2 <= best) { best = d2; target = i; }
            }
        }
        if (target >= 0) {
            d2_hero_ursa_fury_swipes_attack(env, ext, caster, target, h->base_dmg);
        }
        return 1;
    }

    /* slot == 3: Enrage self buff (80% damage reduction + 50% status res). */
    static const float duration[3] = { 4.0f, 4.5f, 5.0f };
    if (r > 2) r = 2;
    D2Modifier m{};
    m.mod_id = D2_MOD_URSA_ENRAGE;
    m.caster_slot = (int8_t)caster;
    m.flags = 0;
    m.duration = duration[r];
    m.delta_status_res = 0.50f;
    d2_hc_apply_mod(env, ext, caster, &m);
    return 1;
}

#endif /* DOTA2_HERO_URSA_CUH */
