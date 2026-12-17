#ifndef DOTA2_HERO_TREANT_CUH
#define DOTA2_HERO_TREANT_CUH

#include "hero_common.cuh"

/*
 * Treant Protector (npc_dota_hero_treant, hero_id = 83) - Patch 7.42:
 *   Q Nature's Grasp: point vines at 1500 range, 135u latch radius,
 *       35/50/65/80 magic DPS (0.25s ticks), 25/30/35/40% slow for
 *       9/10/11/12s, 0.3s latch delay, 23/21/19/17s CD, 90 mana.
 *   W Leech Seed: 150 range, magical DoT 20/40/60/80, 650u allied heal
 *       pulses (flat 15/25/35/45 + 10/15/20/25% leech, 2 pulses, 5 allies),
 *       slow, 15/12/9/6s CD, 20 mana.
 *   E Living Armor: global ally buff, 12s, +4/7/10/13 armor and HP/s HoT,
 *       60/80/100/120 damage block charges, 24/21/18/15s CD, 80 mana.
 *   R Overgrowth: global BKB-piercing root + disarm, 3/4/5s, 95 magic
 *       per second, 800u radius, 110/100/90s CD, 200/250/300 mana.
 */

#define D2_MOD_TREANT_GRASP_SLOW     49701u
#define D2_MOD_TREANT_LEECH_SEED     49702u
#define D2_MOD_TREANT_LIVING_ARMOR   49703u
#define D2_MOD_TREANT_OVERGROWTH     49704u
#define D2_FX_TREANT_NATURES_GRASP   49711u

DOTA_HD int d2_hero_treant_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_treant_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

/* --- Q Nature's Grasp --- */
DOTA_HD float d2_hero_treant_natures_grasp_dps(int rank) {
    static const float v[4] = { 35.0f, 50.0f, 65.0f, 80.0f };
    return v[d2_hero_treant_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_treant_natures_grasp_slow_pct(int rank) {
    static const float v[4] = { 0.25f, 0.30f, 0.35f, 0.40f };
    return v[d2_hero_treant_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_treant_natures_grasp_duration(int rank) {
    static const float v[4] = { 9.0f, 10.0f, 11.0f, 12.0f };
    return v[d2_hero_treant_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_treant_natures_grasp_tick_interval(void) {
    return 0.25f;
}

DOTA_HD float d2_hero_treant_natures_grasp_tick_damage(int rank) {
    return d2_hero_treant_natures_grasp_dps(rank) * 0.25f;
}

DOTA_HD float d2_hero_treant_natures_grasp_latch_radius(void) {
    return 135.0f;
}

DOTA_HD float d2_hero_treant_natures_grasp_cast_range(void) {
    return 1500.0f;
}

DOTA_HD float d2_hero_treant_natures_grasp_latch_delay(void) {
    return 0.3f;
}

/* --- W Leech Seed --- */
DOTA_HD float d2_hero_treant_leech_seed_damage(int rank) {
    static const float v[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
    return v[d2_hero_treant_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_treant_leech_seed_heal(int rank) {
    static const float v[4] = { 10.0f, 15.0f, 20.0f, 25.0f };
    return v[d2_hero_treant_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_treant_leech_seed_flat_heal(int rank) {
    static const float v[4] = { 15.0f, 25.0f, 35.0f, 45.0f };
    return v[d2_hero_treant_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_treant_leech_seed_duration(int rank) {
    static const float v[4] = { 0.75f, 1.0f, 1.25f, 1.5f };
    return v[d2_hero_treant_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_treant_leech_seed_slow_pct(void) {
    return 0.25f;
}

DOTA_HD float d2_hero_treant_leech_seed_radius(void) {
    return 650.0f;
}

DOTA_HD int d2_hero_treant_leech_seed_max_heal_units(void) {
    return 5;
}

DOTA_HD int d2_hero_treant_leech_seed_pulses(void) {
    return 2;
}

DOTA_HD float d2_hero_treant_leech_seed_cast_range(void) {
    return 150.0f;
}

/* Heal per pulse: flat heal + leech fraction of seed damage. */
DOTA_HD float d2_hero_treant_leech_seed_heal_per_pulse(int rank) {
    int r = d2_hero_treant_clamp4(rank);
    return d2_hero_treant_leech_seed_flat_heal(r) +
           d2_hero_treant_leech_seed_damage(r) *
           (d2_hero_treant_leech_seed_heal(r) * 0.01f);
}

/* One allied AoE healing pulse centered on the seeded target. */
DOTA_HD int d2_hero_treant_leech_seed_pulse(D2EnvState *env,
                                             D2HeroExtState *ext,
                                             int caster, int target,
                                             int rank) {
    (void)ext;
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    D2Hero *c = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!c->alive || !t->alive) return 0;
    float radius = d2_hero_treant_leech_seed_radius();
    float r2 = radius * radius;
    float amount = d2_hero_treant_leech_seed_heal_per_pulse(rank);
    int max_units = d2_hero_treant_leech_seed_max_heal_units();
    int healed = 0;
    uint32_t used = 0u;
    for (int n = 0; n < max_units; ++n) {
        float best_d = 1e30f;
        int best = -1;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (used & (1u << (uint32_t)i)) continue;
            D2Hero *a = &env->heroes[i];
            if (!a->alive || a->max_hp <= 0.0f || a->team != c->team) continue;
            float dx = a->x - t->x, dy = a->y - t->y;
            float d2 = dx * dx + dy * dy;
            if (d2 > r2 || d2 >= best_d) continue;
            best_d = d2;
            best = i;
        }
        if (best < 0) break;
        used |= (1u << (uint32_t)best);
        if (d2_hc_heal(env, best, amount) > 0.0f) ++healed;
    }
    return healed;
}

/* --- E Living Armor --- */
DOTA_HD float d2_hero_treant_living_armor_heal_per_sec(int rank) {
    static const float v[4] = { 4.0f, 7.0f, 10.0f, 13.0f };
    return v[d2_hero_treant_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_treant_living_armor_block(int rank) {
    static const float v[4] = { 60.0f, 80.0f, 100.0f, 120.0f };
    return v[d2_hero_treant_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_treant_living_armor_duration(void) {
    return 12.0f;
}

DOTA_HD float d2_hero_treant_living_armor_armor(int rank) {
    return d2_hero_treant_living_armor_heal_per_sec(rank);
}

DOTA_HD int d2_hero_treant_living_armor_apply(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, int target,
                                               int rank) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    if (!env->heroes[target].alive) return 0;
    if (env->heroes[target].team != env->heroes[caster].team) return 0;
    int r = d2_hero_treant_clamp4(rank);
    D2Modifier m{};
    m.mod_id = D2_MOD_TREANT_LIVING_ARMOR;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_treant_living_armor_duration();
    m.tick_interval = 1.0f;
    m.dot_dmg = -d2_hero_treant_living_armor_heal_per_sec(r);
    m.dot_dmg_type = D2_DMG_MAGICAL;
    m.delta_armor = d2_hero_treant_living_armor_armor(r);
    m.stacks = 1;
    m.max_stacks = 1;
    return d2_hc_apply_mod(env, ext, target, &m);
}

/* --- R Overgrowth --- */
DOTA_HD float d2_hero_treant_overgrowth_duration(int rank) {
    static const float v[3] = { 3.0f, 4.0f, 5.0f };
    return v[d2_hero_treant_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_treant_overgrowth_damage(int rank) {
    (void)rank;
    return 95.0f;
}

DOTA_HD float d2_hero_treant_overgrowth_radius(void) {
    return 800.0f;
}

DOTA_HD float d2_hero_treant_overgrowth_tick_interval(void) {
    return 1.0f;
}

DOTA_HD int d2_hero_treant_overgrowth_apply(D2EnvState *env,
                                             D2HeroExtState *ext,
                                             int caster, int rank) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int r = d2_hero_treant_clamp3(rank);
    float dur = d2_hero_treant_overgrowth_duration(r);
    float dmg = d2_hero_treant_overgrowth_damage(r);
    int applied = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        D2Modifier m{};
        m.mod_id = D2_MOD_TREANT_OVERGROWTH;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                  D2_MOD_FLAG_PIERCES_BKB;
        m.duration = dur;
        m.tick_interval = d2_hero_treant_overgrowth_tick_interval();
        m.dot_dmg = dmg;
        m.dot_dmg_type = D2_DMG_MAGICAL;
        m.state_mask = D2_STATE_ROOTED | D2_STATE_DISARMED;
        if (d2_hc_apply_mod(env, ext, i, &m)) ++applied;
    }
    return applied > 0 ? 1 : 0;
}

DOTA_HD int d2_hero_treant_cast(D2EnvState *env, D2HeroExtState *ext,
                                const D2MapData *map, int caster,
                                int slot, float tx, float ty,
                                int target_idx) {
    (void)map;
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Nature's Grasp periodic magic DoT + slow D2Thinker. */
        float ax = tx, ay = ty;
        if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                ax = env->heroes[target_idx].x;
                ay = env->heroes[target_idx].y;
            } else {
                ax = h->x;
                ay = h->y;
            }
        }
        float dx = ax - h->x, dy = ay - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float max_r = d2_hero_treant_natures_grasp_cast_range();
        if (dist > max_r && dist > 1e-4f) {
            ax = h->x + dx / dist * max_r;
            ay = h->y + dy / dist * max_r;
        }
        D2Thinker t{};
        t.effect_id = D2_FX_TREANT_NATURES_GRASP;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0u;
        t.x = ax;
        t.y = ay;
        t.radius = d2_hero_treant_natures_grasp_latch_radius();
        t.delay = d2_hero_treant_natures_grasp_latch_delay();
        t.duration = d2_hero_treant_natures_grasp_duration(rank);
        t.interval = d2_hero_treant_natures_grasp_tick_interval();
        t.dmg = d2_hero_treant_natures_grasp_tick_damage(rank);
        t.apply_mod_id = D2_MOD_TREANT_GRASP_SLOW;
        t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        t.apply_mod_dur = 0.5f;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = -d2_hero_treant_natures_grasp_slow_pct(rank);
        d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 1) {
        /* W: Leech Seed target magic DoT + allied AoE heal + slow. */
        int target = -1;
        float cr = d2_hero_treant_leech_seed_cast_range();
        float cr2 = cr * cr;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
            D2Hero *cand = &env->heroes[target_idx];
            if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
                float dx = cand->x - h->x, dy = cand->y - h->y;
                if (dx * dx + dy * dy > cr2) return 0;
                target = target_idx;
            }
        }
        if (target < 0) {
            float best_d = cr2;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                    e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best_d) { best_d = d2; target = i; }
            }
        }
        if (target < 0) return 0;
        float dur = d2_hero_treant_leech_seed_duration(rank);
        D2Modifier m{};
        m.mod_id = D2_MOD_TREANT_LEECH_SEED;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = dur;
        m.tick_interval = dur * 0.5f;
        m.dot_dmg = d2_hero_treant_leech_seed_damage(rank) * 0.5f;
        m.dot_dmg_type = D2_DMG_MAGICAL;
        m.delta_ms_pct = -d2_hero_treant_leech_seed_slow_pct();
        m.state_mask = D2_STATE_ROOTED | D2_STATE_DISARMED;
        d2_hc_apply_mod(env, ext, target, &m);
        /* Emit the first allied healing pulse immediately. */
        d2_hero_treant_leech_seed_pulse(env, ext, caster, target, rank);
        return 1;
    }

    if (slot == 2) {
        /* E: Living Armor global ally armor + HoT buff. */
        int target = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team == h->team) {
            target = target_idx;
        } else {
            target = caster;
        }
        return d2_hero_treant_living_armor_apply(env, ext, caster, target, rank);
    }

    /* R: Overgrowth global BKB-piercing root + disarm + magic DoT. */
    return d2_hero_treant_overgrowth_apply(env, ext, caster, rank);
}

#endif /* DOTA2_HERO_TREANT_CUH */
