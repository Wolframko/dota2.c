#ifndef DOTA2_HERO_LYCAN_CUH
#define DOTA2_HERO_LYCAN_CUH

#include "hero_common.cuh"

/*
 * Lycan (npc_dota_hero_lycan, hero_id = 77) - clean-room Patch 7.42 numeric
 * kit:
 *   Q Summon Wolves: 2 wolves, 50s duration, 325/375/425/475 HP,
 *       22/32/42/52 damage, 1.2/1.1/1.0/0.9 BAT, 15% bash for 1s,
 *       30s CD, 115/120/125/130 mana, 0.3s cast point.
 *   W Howl: 2000 radius, 8s enemy debuff, -4/5/6/7 armor and
 *       -25/30/35/40% attack damage, 22/20/18/16s CD, 40 mana, 0.3s cast.
 *   E Feral Impulse: 900 aura, +10/20/30/40 damage and +2/4/6/8 HP regen/s.
 *   R Shapeshift: 25s, 550 MS haste, +225/325/425 max HP,
 *       40% PRD crit for 160/200/240% damage,
 *       105/95/85s CD, 100 mana, 1.1s transform.
 */

#define D2_MOD_LYCAN_WOLVES 57501u
#define D2_MOD_LYCAN_HOWL 57502u
#define D2_MOD_LYCAN_FERAL_IMPULSE 57503u
#define D2_MOD_LYCAN_SHAPESHIFT 57504u
#define D2_MOD_LYCAN_SHAPESHIFT_TRANSFORM 57505u

DOTA_HD int d2_hero_lycan_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_lycan_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD int d2_hero_lycan_summon_wolves_count(void) {
    return 2;
}

DOTA_HD float d2_hero_lycan_summon_wolves_duration(void) {
    return 50.0f;
}

DOTA_HD float d2_hero_lycan_summon_wolves_hp(int rank) {
    static const float v[4] = { 325.0f, 375.0f, 425.0f, 475.0f };
    return v[d2_hero_lycan_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_lycan_summon_wolves_damage(int rank) {
    static const float v[4] = { 22.0f, 32.0f, 42.0f, 52.0f };
    return v[d2_hero_lycan_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_lycan_summon_wolves_bat(int rank) {
    static const float v[4] = { 1.2f, 1.1f, 1.0f, 0.9f };
    return v[d2_hero_lycan_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_lycan_summon_wolves_bash_chance(void) {
    return 0.15f;
}

DOTA_HD float d2_hero_lycan_summon_wolves_bash_duration(void) {
    return 1.0f;
}

DOTA_HD float d2_hero_lycan_summon_wolves_burst_damage(int rank) {
    return d2_hero_lycan_summon_wolves_damage(rank) *
           (float)d2_hero_lycan_summon_wolves_count();
}

DOTA_HD int d2_hero_lycan_wolves_active(const D2HeroExtState *ext,
                                        int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_LYCAN_WOLVES) {
            return (int)m->stacks;
        }
    }
    return 0;
}

/* Summon Wolves burst helper: both wolves strike `target` once (physical). */
DOTA_HD int d2_hero_lycan_summon_wolves_burst(D2EnvState *env,
                                              D2HeroExtState *ext,
                                              int caster, int target) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES || target == caster) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 0);
    if (rank <= 0) return 0;
    rank = d2_hero_lycan_clamp4(rank);
    if (!d2_hero_lycan_wolves_active(ext, caster)) return 0;
    d2_hc_deal_hero_damage(env, ext, caster, target,
                           d2_hero_lycan_summon_wolves_burst_damage(rank),
                           D2_DMG_PHYSICAL, 0);
    return 1;
}

DOTA_HD float d2_hero_lycan_howl_radius(void) {
    return 2000.0f;
}

DOTA_HD float d2_hero_lycan_howl_duration(void) {
    return 8.0f;
}

DOTA_HD float d2_hero_lycan_howl_armor(int rank) {
    static const float v[4] = { 4.0f, 5.0f, 6.0f, 7.0f };
    return v[d2_hero_lycan_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_lycan_howl_attack_dmg_reduction_pct(int rank) {
    static const float v[4] = { 25.0f, 30.0f, 35.0f, 40.0f };
    return v[d2_hero_lycan_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_lycan_feral_impulse_damage(int rank) {
    static const float v[4] = { 10.0f, 20.0f, 30.0f, 40.0f };
    return v[d2_hero_lycan_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_lycan_feral_impulse_hp_regen(int rank) {
    static const float v[4] = { 2.0f, 4.0f, 6.0f, 8.0f };
    return v[d2_hero_lycan_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_lycan_feral_impulse_radius(void) {
    return 900.0f;
}

/* Feral Impulse aura: self + allied heroes in 900u gain damage + HP regen. */
DOTA_HD int d2_hero_lycan_feral_impulse_apply(D2EnvState *env,
                                              D2HeroExtState *ext,
                                              int caster) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    rank = d2_hero_lycan_clamp4(rank);
    float rad = d2_hero_lycan_feral_impulse_radius();
    float r2 = rad * rad;
    int applied = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *a = &env->heroes[i];
        if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
        float dx = a->x - h->x, dy = a->y - h->y;
        if (dx * dx + dy * dy > r2) continue;
        D2Modifier m{};
        m.mod_id = D2_MOD_LYCAN_FERAL_IMPULSE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.max_stacks = 1;
        m.delta_dmg = d2_hero_lycan_feral_impulse_damage(rank);
        m.tick_interval = 1.0f;
        m.dot_dmg = -d2_hero_lycan_feral_impulse_hp_regen(rank);
        m.dot_dmg_type = D2_DMG_PURE;
        d2_hc_apply_mod(env, ext, i, &m);
        ++applied;
    }
    return applied;
}

DOTA_HD float d2_hero_lycan_shapeshift_duration(void) {
    return 25.0f;
}

DOTA_HD float d2_hero_lycan_shapeshift_speed(void) {
    return 550.0f;
}

DOTA_HD float d2_hero_lycan_shapeshift_health_bonus(int rank) {
    static const float v[3] = { 225.0f, 325.0f, 425.0f };
    return v[d2_hero_lycan_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_lycan_shapeshift_crit_chance(void) {
    return 0.40f;
}

DOTA_HD float d2_hero_lycan_shapeshift_crit_multiplier(int rank) {
    static const float v[3] = { 1.6f, 2.0f, 2.4f };
    return v[d2_hero_lycan_clamp3(rank) - 1];
}

DOTA_HD int d2_hero_lycan_shapeshift_active(const D2HeroExtState *ext,
                                            int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_LYCAN_SHAPESHIFT) return 1;
    }
    return 0;
}

/* Shapeshift PRD crit roll (40%, pity streak in slot 3). */
DOTA_HD int d2_hero_lycan_shapeshift_crit_roll(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, int rank,
                                               float base_dmg,
                                               float *out_dmg) {
    rank = d2_hero_lycan_clamp3(rank);
    int crit = 0;
    if (env && ext && caster >= 0 && caster < D2_MAX_HEROES) {
        crit = d2_prd_roll(d2_hero_lycan_shapeshift_crit_chance(),
                           &ext->prd_streak[caster][3], &env->rng_state);
    }
    float mult = crit ? d2_hero_lycan_shapeshift_crit_multiplier(rank) : 1.0f;
    if (out_dmg) *out_dmg = base_dmg * mult;
    return crit;
}

DOTA_HD int d2_hero_lycan_cast(D2EnvState *env, D2HeroExtState *ext,
                               const D2MapData *map, int caster,
                               int slot, float tx, float ty,
                               int target_idx) {
    (void)map; (void)tx; (void)ty; (void)target_idx;
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Summon Wolves marker (2 wolves, 50s). */
        if (!ext) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_LYCAN_WOLVES;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_STACK_REFRESH;
        m.duration = d2_hero_lycan_summon_wolves_duration();
        m.stacks = (uint8_t)d2_hero_lycan_summon_wolves_count();
        m.max_stacks = (uint8_t)d2_hero_lycan_summon_wolves_count();
        d2_hc_apply_mod(env, ext, caster, &m);
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            D2Modifier *am = &ext->mods[caster].mods[i];
            if (am->active && am->mod_id == D2_MOD_LYCAN_WOLVES) {
                am->stacks = (uint8_t)d2_hero_lycan_summon_wolves_count();
                am->duration = d2_hero_lycan_summon_wolves_duration();
                am->remaining = am->duration;
                break;
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Howl - global enemy -armor and -attack damage debuff. */
        if (!ext) return 0;
        int r4 = d2_hero_lycan_clamp4(rank);
        float rad = d2_hero_lycan_howl_radius();
        float r2 = rad * rad;
        float red = d2_hero_lycan_howl_attack_dmg_reduction_pct(r4) * 0.01f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > r2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_LYCAN_HOWL;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = d2_hero_lycan_howl_duration();
            m.delta_armor = -d2_hero_lycan_howl_armor(r4);
            m.delta_dmg = -e->base_dmg * red;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Feral Impulse aura helper. */
        if (!ext) return 0;
        d2_hero_lycan_feral_impulse_apply(env, ext, caster);
        return 1;
    }

    /* slot == 3: Shapeshift - 550 MS haste + crit + bonus HP. */
    if (!ext) return 0;
    int r3 = d2_hero_lycan_clamp3(rank);
    int was_active = d2_hero_lycan_shapeshift_active(ext, caster);
    D2Modifier tr{};
    tr.mod_id = D2_MOD_LYCAN_SHAPESHIFT_TRANSFORM;
    tr.caster_slot = (int8_t)caster;
    tr.flags = 0u;
    tr.duration = 1.1f;
    tr.state_mask = D2_STATE_STUNNED;
    d2_hc_apply_mod(env, ext, caster, &tr);
    D2Modifier m{};
    m.mod_id = D2_MOD_LYCAN_SHAPESHIFT;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_lycan_shapeshift_duration();
    m.delta_ms_flat = d2_hero_lycan_shapeshift_speed() - h->move_speed;
    m.stacks = 1;
    m.max_stacks = 1;
    d2_hc_apply_mod(env, ext, caster, &m);
    if (!was_active) {
        float hp_bonus = d2_hero_lycan_shapeshift_health_bonus(r3);
        h->max_hp += hp_bonus;
        h->hp += hp_bonus;
        if (h->hp > h->max_hp) h->hp = h->max_hp;
    }
    return 1;
}

#endif /* DOTA2_HERO_LYCAN_CUH */
