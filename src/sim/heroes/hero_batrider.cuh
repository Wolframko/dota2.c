#ifndef DOTA2_HERO_BATRIDER_CUH
#define DOTA2_HERO_BATRIDER_CUH

#include "hero_common.cuh"

/*
 * Batrider (npc_dota_hero_batrider, hero_id = 65) - Patch 7.42 kit:
 *   Q Sticky Napalm: 600 range, 375u AoE, 1 stack/cast (max 10), 7s,
 *                    -2/-4/-6/-8% MS per stack, +6/12/18/24 magical amp
 *                    per stack, 25 mana, 4s CD.
 *   W Flamebreak:   400u AoE, 30/60/90/120 impact magic + 25/30/35/40 DPS
 *                   for 2/3/4/5s, -6/-12/-18/-24% MS, 250u knockback,
 *                   110 mana, 22/19/16/13s CD, 0.2s cast point.
 *   E Firefly:      15s flying/haste +12/18/24/30% MS, 250u trail D2Thinker
 *                   20/40/60/80 DPS, 0.5s ticks, 100 mana, 48/42/36/30s CD.
 *   R Flaming Lasso: BKB-piercing 2.25/2.75/3.25s stun/leash + magical DoT
 *                   125/250/375 total (0.5s ticks), 125/150/175 mana,
 *                   90/75/60s CD, 0.3s cast point.
 */

#define D2_MOD_BAT_NAPALM             65001u
#define D2_MOD_BAT_FLAMEBREAK         65002u
#define D2_MOD_BAT_FLAMEBREAK_KB      65003u
#define D2_MOD_BAT_FIREFLY            65004u
#define D2_MOD_BAT_LASSO              65005u
#define D2_MOD_BAT_LASSO_SELF         65006u
#define D2_FX_BAT_FIREFLY             65011u

DOTA_HD int d2_hero_batrider_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_batrider_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD void d2_hero_batrider_point(const D2EnvState *env, int caster,
                                    float tx, float ty, int target_idx,
                                    float *ox, float *oy) {
    const D2Hero *h = &env->heroes[caster];
    float ax = tx, ay = ty;
    if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team != h->team) {
            ax = env->heroes[target_idx].x;
            ay = env->heroes[target_idx].y;
        } else {
            ax = h->x;
            ay = h->y;
        }
    }
    *ox = ax;
    *oy = ay;
}

DOTA_HD float d2_hero_batrider_sticky_napalm_damage(int rank) {
    static const float v[4] = { 6.0f, 12.0f, 18.0f, 24.0f };
    return v[d2_hero_batrider_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_batrider_sticky_napalm_application_damage(int rank) {
    static const float v[4] = { 7.0f, 14.0f, 21.0f, 28.0f };
    return v[d2_hero_batrider_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_batrider_sticky_napalm_slow_per_stack(int rank) {
    static const float v[4] = { 0.02f, 0.04f, 0.06f, 0.08f };
    return v[d2_hero_batrider_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_batrider_sticky_napalm_radius(void) {
    return 375.0f;
}

DOTA_HD float d2_hero_batrider_sticky_napalm_cast_range(void) {
    return 600.0f;
}

DOTA_HD int d2_hero_batrider_sticky_napalm_max_stacks(void) {
    return 10;
}

DOTA_HD float d2_hero_batrider_sticky_napalm_duration(void) {
    return 7.0f;
}

DOTA_HD int d2_hero_batrider_sticky_napalm_stacks(const D2HeroExtState *ext,
                                                   int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_BAT_NAPALM) {
            return (int)(m->stacks > 0 ? m->stacks : 1);
        }
    }
    return 0;
}

/* Bonus magical amp damage accumulated on a napalm-stacked target. */
DOTA_HD float d2_hero_batrider_sticky_napalm_bonus_damage(
        const D2HeroExtState *ext, int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_BAT_NAPALM) {
            int stacks = (int)(m->stacks > 0 ? m->stacks : 1);
            return m->dot_dmg * (float)stacks;
        }
    }
    return 0.0f;
}

/* Hit proc helper: deals base magical damage + napalm amp bonus. */
DOTA_HD float d2_hero_batrider_sticky_napalm_proc(D2EnvState *env,
                                                   D2HeroExtState *ext,
                                                   int caster, int target,
                                                   float raw_dmg) {
    if (!env || !ext) return 0.0f;
    if (caster < 0 || caster >= D2_MAX_HEROES || target < 0 ||
        target >= D2_MAX_HEROES) {
        return 0.0f;
    }
    if (!env->heroes[caster].alive) return 0.0f;
    D2Hero *t = &env->heroes[target];
    if (!t->alive || t->max_hp <= 0.0f ||
        t->team == env->heroes[caster].team) {
        return 0.0f;
    }
    float total = raw_dmg > 0.0f ? raw_dmg : 0.0f;
    total += d2_hero_batrider_sticky_napalm_bonus_damage(ext, target);
    if (total <= 0.0f) return 0.0f;
    return d2_hc_deal_hero_damage(env, ext, caster, target, total,
                                  D2_DMG_MAGICAL, 0);
}

DOTA_HD float d2_hero_batrider_flamebreak_impact(int rank) {
    static const float v[4] = { 30.0f, 60.0f, 90.0f, 120.0f };
    return v[d2_hero_batrider_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_batrider_flamebreak_dps(int rank) {
    static const float v[4] = { 25.0f, 30.0f, 35.0f, 40.0f };
    return v[d2_hero_batrider_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_batrider_flamebreak_duration(int rank) {
    static const float v[4] = { 2.0f, 3.0f, 4.0f, 5.0f };
    return v[d2_hero_batrider_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_batrider_flamebreak_slow_pct(int rank) {
    static const float v[4] = { 0.06f, 0.12f, 0.18f, 0.24f };
    return v[d2_hero_batrider_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_batrider_flamebreak_radius(void) {
    return 400.0f;
}

DOTA_HD float d2_hero_batrider_flamebreak_knockback_distance(void) {
    return 250.0f;
}

DOTA_HD float d2_hero_batrider_flamebreak_knockback_duration(void) {
    return 0.35f;
}

DOTA_HD float d2_hero_batrider_firefly_dps(int rank) {
    static const float v[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
    return v[d2_hero_batrider_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_batrider_firefly_ms_pct(int rank) {
    static const float v[4] = { 0.12f, 0.18f, 0.24f, 0.30f };
    return v[d2_hero_batrider_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_batrider_firefly_duration(void) {
    return 15.0f;
}

DOTA_HD float d2_hero_batrider_firefly_radius(void) {
    return 250.0f;
}

DOTA_HD float d2_hero_batrider_firefly_tick_interval(void) {
    return 0.5f;
}

DOTA_HD float d2_hero_batrider_flaming_lasso_damage(int rank) {
    static const float v[3] = { 125.0f, 250.0f, 375.0f };
    return v[d2_hero_batrider_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_batrider_flaming_lasso_duration(int rank) {
    static const float v[3] = { 2.25f, 2.75f, 3.25f };
    return v[d2_hero_batrider_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_batrider_flaming_lasso_tick_interval(void) {
    return 0.5f;
}

DOTA_HD float d2_hero_batrider_flaming_lasso_break_distance(void) {
    return 425.0f;
}

DOTA_HD int d2_hero_batrider_pick_enemy(const D2EnvState *env, int caster,
                                         int target_idx, float tx, float ty,
                                         float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        const D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            return target_idx;
        }
    }
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    float ax = use_point ? tx : h->x;
    float ay = use_point ? ty : h->y;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    int best = -1;
    float best_d2 = 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) {
            continue;
        }
        float cdx = e->x - h->x, cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = e->x - ax, dy = e->y - ay;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD int d2_hero_batrider_cast(D2EnvState *env, D2HeroExtState *ext,
                                  const D2MapData *map, int caster,
                                  int slot, float tx, float ty,
                                  int target_idx) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Sticky Napalm stacking AoE slow + bonus magic amp debuff. */
        int rk = d2_hero_batrider_clamp4(rank);
        float px, py;
        d2_hero_batrider_point(env, caster, tx, ty, target_idx, &px, &py);
        float rad = d2_hero_batrider_sticky_napalm_radius();
        float r2 = rad * rad;
        int hits = 0;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - px, dy = e->y - py;
            if (dx * dx + dy * dy > r2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_BAT_NAPALM;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                      D2_MOD_FLAG_STACK_REFRESH;
            m.max_stacks = (uint8_t)d2_hero_batrider_sticky_napalm_max_stacks();
            m.duration = d2_hero_batrider_sticky_napalm_duration();
            m.delta_ms_pct = -d2_hero_batrider_sticky_napalm_slow_per_stack(rk);
            m.dot_dmg = d2_hero_batrider_sticky_napalm_damage(rk);
            m.dot_dmg_type = D2_DMG_MAGICAL;
            if (d2_hc_apply_mod(env, ext, i, &m)) {
                /* Sticky Napalm deals its application damage on cast. */
                d2_hc_deal_hero_damage(
                    env, ext, caster, i,
                    d2_hero_batrider_sticky_napalm_application_damage(rk),
                    D2_DMG_MAGICAL, 0);
                ++hits;
            }
        }
        (void)hits;
        return 1;
    }

    if (slot == 1) {
        /* W: Flamebreak point AoE impact + magical DoT + knockback. */
        int rk = d2_hero_batrider_clamp4(rank);
        float px, py;
        d2_hero_batrider_point(env, caster, tx, ty, target_idx, &px, &py);
        float rad = d2_hero_batrider_flamebreak_radius();
        float r2 = rad * rad;
        float impact = d2_hero_batrider_flamebreak_impact(rk);
        float dps = d2_hero_batrider_flamebreak_dps(rk);
        float dur = d2_hero_batrider_flamebreak_duration(rk);
        float slow = d2_hero_batrider_flamebreak_slow_pct(rk);
        float kb_dist = d2_hero_batrider_flamebreak_knockback_distance();
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - px, dy = e->y - py;
            if (dx * dx + dy * dy > r2) continue;

            d2_hc_deal_hero_damage(env, ext, caster, i, impact,
                                   D2_DMG_MAGICAL, 0);
            if (!e->alive) continue;

            D2Modifier dot{};
            dot.mod_id = D2_MOD_BAT_FLAMEBREAK;
            dot.caster_slot = (int8_t)caster;
            dot.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            dot.duration = dur;
            dot.tick_interval = 1.0f;
            dot.dot_dmg = dps;
            dot.dot_dmg_type = D2_DMG_MAGICAL;
            dot.delta_ms_pct = -slow;
            d2_hc_apply_mod(env, ext, i, &dot);

            D2Modifier kb{};
            kb.mod_id = D2_MOD_BAT_FLAMEBREAK_KB;
            kb.caster_slot = (int8_t)caster;
            kb.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            kb.duration = d2_hero_batrider_flamebreak_knockback_duration();
            d2_hc_apply_mod(env, ext, i, &kb);

            float klen = sqrtf(dx * dx + dy * dy);
            float kx, ky;
            if (klen > 1e-4f) {
                kx = dx / klen;
                ky = dy / klen;
            } else {
                float cdx = px - h->x, cdy = py - h->y;
                float clen = sqrtf(cdx * cdx + cdy * cdy);
                if (clen > 1e-4f) {
                    kx = cdx / clen;
                    ky = cdy / clen;
                } else {
                    kx = cosf(h->yaw);
                    ky = sinf(h->yaw);
                }
            }
            float nx = e->x + kx * kb_dist;
            float ny = e->y + ky * kb_dist;
            if (map) d2_nav_find_nearest_walkable(map, nx, ny, &nx, &ny);
            e->x = nx;
            e->y = ny;
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Firefly flying/haste buff + periodic D2Thinker trail burn. */
        int rk = d2_hero_batrider_clamp4(rank);
        float dur = d2_hero_batrider_firefly_duration();
        D2Modifier m{};
        m.mod_id = D2_MOD_BAT_FIREFLY;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = dur;
        m.delta_ms_pct = d2_hero_batrider_firefly_ms_pct(rk);
        m.state_mask = D2_STATE_PHASED;
        d2_hc_apply_mod(env, ext, caster, &m);

        float dmg_tick = d2_hero_batrider_firefly_dps(rk) *
                         d2_hero_batrider_firefly_tick_interval();
        D2Thinker t{};
        t.effect_id = D2_FX_BAT_FIREFLY;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = h->x;
        t.y = h->y;
        t.radius = d2_hero_batrider_firefly_radius();
        t.delay = 0.0f;
        t.duration = dur;
        t.interval = d2_hero_batrider_firefly_tick_interval();
        t.dmg = dmg_tick;
        t.apply_mod_id = 0u;
        t.apply_mod_flags = 0u;
        t.apply_mod_dur = 0.0f;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    /* R: Flaming Lasso BKB-piercing stun/leash + magical DoT. */
    int rk = d2_hero_batrider_clamp3(rank);
    int tgt = d2_hero_batrider_pick_enemy(env, caster, target_idx, tx, ty, 200.0f);
    if (tgt < 0) return 0;
    float dur = d2_hero_batrider_flaming_lasso_duration(rk);
    float interval = d2_hero_batrider_flaming_lasso_tick_interval();
    float total = d2_hero_batrider_flaming_lasso_damage(rk);
    float ticks = dur / interval;
    if (ticks < 1.0f) ticks = 1.0f;
    D2Modifier m{};
    m.mod_id = D2_MOD_BAT_LASSO;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
              D2_MOD_FLAG_PIERCES_BKB;
    m.duration = dur;
    m.tick_interval = interval;
    m.dot_dmg = total / ticks;
    m.dot_dmg_type = D2_DMG_MAGICAL;
    m.state_mask = D2_STATE_STUNNED | D2_STATE_ROOTED;
    d2_hc_apply_mod(env, ext, tgt, &m);

    D2Modifier self_m{};
    self_m.mod_id = D2_MOD_BAT_LASSO_SELF;
    self_m.caster_slot = (int8_t)caster;
    self_m.flags = 0u;
    self_m.duration = dur;
    d2_hc_apply_mod(env, ext, caster, &self_m);

    return 1;
}

#endif /* DOTA2_HERO_BATRIDER_CUH */
