#ifndef DOTA2_HERO_ALCHEMIST_CUH
#define DOTA2_HERO_ALCHEMIST_CUH

#include "hero_common.cuh"

/*
 * Alchemist (npc_dota_hero_alchemist, hero_id = 73) - clean-room Patch 7.42
 * numeric kit:
 *   Q Acid Spray: 900 range point, 350/400/450/500 radius, 25/30/35/40
 *       physical per second for 15s (1s tick D2Thinker), -3/-4/-5/-6 armor
 *       debuff, 21s CD, 120 mana, 0.1s cast point.
 *   W Unstable Concoction: 775 range, 250 radius, 150/220/290/360 physical
 *       AoE nuke + 1.75/2.25/2.75/3.25s stun, 17s CD, 100 mana, 5s brew.
 *   E Corrosive Weaponry: passive, attacks apply 2 stacks of -2.5/3/3.5/4%
 *       slow & status resistance reduction per stack, max 7/10/13/16 stacks,
 *       4s duration.
 *   R Chemical Rage: 30s, BAT set to 1.2/1.1/1.0, +50/85/120 HP regen/s,
 *       +20/30/40 MS, 60s CD, 50/75/100 mana, 0.35s transform.
 */

#define D2_MOD_ALC_ACID_SPRAY 57201u
#define D2_MOD_ALC_CONCOCTION_STUN 57202u
#define D2_MOD_ALC_CORROSIVE 57203u
#define D2_MOD_ALC_CORROSIVE_PASSIVE 57204u
#define D2_MOD_ALC_CHEMICAL_RAGE 57205u
#define D2_FX_ALC_ACID_SPRAY 57210u

DOTA_HD int d2_hero_alchemist_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_alchemist_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_alchemist_acid_spray_radius(int rank) {
    static const float v[4] = { 350.0f, 400.0f, 450.0f, 500.0f };
    return v[d2_hero_alchemist_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_alchemist_acid_spray_damage(int rank) {
    static const float v[4] = { 25.0f, 30.0f, 35.0f, 40.0f };
    return v[d2_hero_alchemist_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_alchemist_acid_spray_armor_reduction(int rank) {
    static const float v[4] = { 3.0f, 4.0f, 5.0f, 6.0f };
    return v[d2_hero_alchemist_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_alchemist_acid_spray_duration(void) {
    return 15.0f;
}

DOTA_HD float d2_hero_alchemist_acid_spray_tick_rate(void) {
    return 1.0f;
}

DOTA_HD float d2_hero_alchemist_acid_spray_cast_range(void) {
    return 900.0f;
}

DOTA_HD float d2_hero_alchemist_unstable_concoction_damage(int rank) {
    static const float v[4] = { 150.0f, 220.0f, 290.0f, 360.0f };
    return v[d2_hero_alchemist_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_alchemist_unstable_concoction_stun(int rank) {
    static const float v[4] = { 1.75f, 2.25f, 2.75f, 3.25f };
    return v[d2_hero_alchemist_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_alchemist_unstable_concoction_radius(void) {
    return 250.0f;
}

DOTA_HD float d2_hero_alchemist_unstable_concoction_cast_range(void) {
    return 775.0f;
}

DOTA_HD float d2_hero_alchemist_unstable_concoction_brew_time(void) {
    return 5.0f;
}

DOTA_HD float d2_hero_alchemist_corrosive_slow_per_stack(int rank) {
    static const float v[4] = { 2.5f, 3.0f, 3.5f, 4.0f };
    return v[d2_hero_alchemist_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_alchemist_corrosive_attack_dmg_per_stack(int rank) {
    static const float v[4] = { 2.5f, 3.0f, 3.5f, 4.0f };
    return v[d2_hero_alchemist_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_alchemist_corrosive_max_stacks(int rank) {
    static const int v[4] = { 7, 10, 13, 16 };
    return v[d2_hero_alchemist_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_alchemist_corrosive_debuff_duration(void) {
    return 4.0f;
}

DOTA_HD int d2_hero_alchemist_corrosive_stacks_per_attack(void) {
    return 2;
}

DOTA_HD float d2_hero_alchemist_chemical_rage_bat(int rank) {
    static const float v[3] = { 1.2f, 1.1f, 1.0f };
    return v[d2_hero_alchemist_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_alchemist_chemical_rage_hp_regen(int rank) {
    static const float v[3] = { 50.0f, 85.0f, 120.0f };
    return v[d2_hero_alchemist_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_alchemist_chemical_rage_ms(int rank) {
    static const float v[3] = { 20.0f, 30.0f, 40.0f };
    return v[d2_hero_alchemist_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_alchemist_chemical_rage_duration(void) {
    return 30.0f;
}

/* Apply the Acid Spray -armor debuff to enemies in the zone at cast. */
DOTA_HD int d2_hero_alchemist_acid_spray_apply_debuff(D2EnvState *env,
                                                      D2HeroExtState *ext,
                                                      int caster, float cx,
                                                      float cy, int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    rank = d2_hero_alchemist_clamp4(rank);
    float rad = d2_hero_alchemist_acid_spray_radius(rank);
    float r2 = rad * rad;
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - cx, dy = e->y - cy;
        if (dx * dx + dy * dy > r2) continue;
        D2Modifier m{};
        m.mod_id = D2_MOD_ALC_ACID_SPRAY;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                  D2_MOD_FLAG_STACK_REFRESH;
        m.duration = d2_hero_alchemist_acid_spray_duration();
        m.delta_armor = -d2_hero_alchemist_acid_spray_armor_reduction(rank);
        d2_hc_apply_mod(env, ext, i, &m);
        ++hits;
    }
    return hits;
}

/* Detonate Unstable Concoction: AoE physical nuke + stun at (cx, cy). */
DOTA_HD int d2_hero_alchemist_unstable_concoction_explode(D2EnvState *env,
                                                          D2HeroExtState *ext,
                                                          int caster, float cx,
                                                          float cy, int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    rank = d2_hero_alchemist_clamp4(rank);
    float rad = d2_hero_alchemist_unstable_concoction_radius();
    float r2 = rad * rad;
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - cx, dy = e->y - cy;
        if (dx * dx + dy * dy > r2) continue;
        d2_hc_deal_hero_damage(env, ext, caster, i,
                               d2_hero_alchemist_unstable_concoction_damage(rank),
                               D2_DMG_PHYSICAL, 0);
        if (e->alive) {
            D2Modifier st{};
            st.mod_id = D2_MOD_ALC_CONCOCTION_STUN;
            st.caster_slot = (int8_t)caster;
            st.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            st.duration = d2_hero_alchemist_unstable_concoction_stun(rank);
            st.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, i, &st);
        }
        ++hits;
    }
    return hits;
}

/* Apply one attack's 2 stacks of Corrosive Weaponry to `target`. */
DOTA_HD int d2_hero_alchemist_corrosive_weaponry_attack(D2EnvState *env,
                                                        D2HeroExtState *ext,
                                                        int caster,
                                                        int target) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES || target == caster) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    rank = d2_hero_alchemist_clamp4(rank);
    float slow_pct = d2_hero_alchemist_corrosive_slow_per_stack(rank) * 0.01f;
    int max_stacks = d2_hero_alchemist_corrosive_max_stacks(rank);

    D2Modifier spec{};
    spec.mod_id = D2_MOD_ALC_CORROSIVE;
    spec.caster_slot = (int8_t)caster;
    spec.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                 D2_MOD_FLAG_STACK_REFRESH;
    spec.duration = d2_hero_alchemist_corrosive_debuff_duration();
    spec.max_stacks = (uint8_t)max_stacks;
    spec.delta_ms_pct = -slow_pct;
    spec.delta_status_res = -slow_pct;

    int adds = d2_hero_alchemist_corrosive_stacks_per_attack();
    for (int k = 0; k < adds; ++k) {
        d2_hc_apply_mod(env, ext, target, &spec);
    }
    D2Modifier *m = nullptr;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *cand = &ext->mods[target].mods[i];
        if (cand->active && cand->mod_id == D2_MOD_ALC_CORROSIVE &&
            cand->caster_slot == (int8_t)caster) {
            m = cand;
            break;
        }
    }
    if (!m) return 0;
    if (m->stacks > max_stacks) m->stacks = (uint8_t)max_stacks;
    m->delta_ms_pct = -slow_pct;
    m->delta_status_res = -slow_pct * (float)m->stacks;
    m->duration = d2_hero_alchemist_corrosive_debuff_duration();
    m->remaining = m->duration;
    if (t->slow_timer < m->remaining) t->slow_timer = m->remaining;
    float eff_slow = slow_pct * (float)m->stacks;
    if (eff_slow > 0.80f) eff_slow = 0.80f;
    if (eff_slow > t->slow_pct) t->slow_pct = eff_slow;
    return (int)m->stacks;
}

DOTA_HD int d2_hero_alchemist_corrosive_weaponry_stacks(
    const D2HeroExtState *ext, int hero) {
    if (!ext || hero < 0 || hero >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == D2_MOD_ALC_CORROSIVE) {
            return (int)m->stacks;
        }
    }
    return 0;
}

DOTA_HD int d2_hero_alchemist_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q: Acid Spray periodic physical AoE + -armor debuff. */
        int r4 = d2_hero_alchemist_clamp4(rank);
        float ax = tx, ay = ty;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            ax = env->heroes[target_idx].x;
            ay = env->heroes[target_idx].y;
        }
        float dx = ax - h->x, dy = ay - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        float maxr = d2_hero_alchemist_acid_spray_cast_range();
        if (d > maxr && d > 1e-4f) {
            ax = h->x + dx / d * maxr;
            ay = h->y + dy / d * maxr;
        }
        if (ext) {
            D2Thinker th{};
            th.effect_id = D2_FX_ALC_ACID_SPRAY;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_PHYSICAL;
            th.pierces_bkb = 0u;
            th.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            th.x = ax;
            th.y = ay;
            th.radius = d2_hero_alchemist_acid_spray_radius(r4);
            th.delay = 0.0f;
            th.duration = d2_hero_alchemist_acid_spray_duration();
            th.interval = d2_hero_alchemist_acid_spray_tick_rate();
            th.dmg = d2_hero_alchemist_acid_spray_damage(r4);
            th.apply_mod_id = D2_MOD_ALC_ACID_SPRAY;
            th.apply_mod_dur = d2_hero_alchemist_acid_spray_duration();
            th.apply_state_mask = 0u;
            th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &th);
            d2_hero_alchemist_acid_spray_apply_debuff(env, ext, caster,
                                                      ax, ay, r4);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Unstable Concoction AoE physical nuke + stun. */
        int r4 = d2_hero_alchemist_clamp4(rank);
        float cx = tx, cy = ty;
        int has_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team != h->team) {
            /* Apply at the target's position if in range. */
            D2Hero *t = &env->heroes[target_idx];
            float dx = t->x - h->x, dy = t->y - h->y;
            float d = sqrtf(dx * dx + dy * dy);
            float maxr = d2_hero_alchemist_unstable_concoction_cast_range();
            if (d <= maxr || !has_point) {
                cx = t->x;
                cy = t->y;
                has_point = 1;
            }
        }
        if (!has_point) {
            /* Pick nearest enemy in cast range, otherwise self. */
            float best = d2_hero_alchemist_unstable_concoction_cast_range();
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
        } else {
            float dx = cx - h->x, dy = cy - h->y;
            float d = sqrtf(dx * dx + dy * dy);
            float maxr = d2_hero_alchemist_unstable_concoction_cast_range();
            if (d > maxr && d > 1e-4f) {
                cx = h->x + dx / d * maxr;
                cy = h->y + dy / d * maxr;
            }
        }
        d2_hero_alchemist_unstable_concoction_explode(env, ext, caster,
                                                      cx, cy, r4);
        return 1;
    }

    if (slot == 2) {
        /* E: Corrosive Weaponry passive marker. */
        if (!ext) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_ALC_CORROSIVE_PASSIVE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.stacks = 1;
        m.max_stacks = 1;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* slot == 3: Chemical Rage - BAT reduction, HP regen and MS buff. */
    int r3 = d2_hero_alchemist_clamp3(rank);
    if (!ext) return 0;
    D2Modifier m{};
    m.mod_id = D2_MOD_ALC_CHEMICAL_RAGE;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_alchemist_chemical_rage_duration();
    m.delta_ms_flat = d2_hero_alchemist_chemical_rage_ms(r3);
    m.tick_interval = 1.0f;
    m.dot_dmg = -d2_hero_alchemist_chemical_rage_hp_regen(r3);
    m.dot_dmg_type = D2_DMG_PURE;
    d2_hc_apply_mod(env, ext, caster, &m);
    h->bat = d2_hero_alchemist_chemical_rage_bat(r3);
    return 1;
}

#endif /* DOTA2_HERO_ALCHEMIST_CUH */
