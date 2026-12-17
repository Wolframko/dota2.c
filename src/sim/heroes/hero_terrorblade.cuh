#ifndef DOTA2_HERO_TERRORBLADE_CUH
#define DOTA2_HERO_TERRORBLADE_CUH

#include "hero_common.cuh"

/*
 * Terrorblade (npc_dota_hero_terrorblade, hero_id = 109) - Patch 7.42 kit:
 *   Q Reflection: 400 radius around target, 5s, -15/20/25/30% MS and
 *                 -15/20/25/30 attack speed, illusion outgoing
 *                 30/45/60/75% of attack dmg as physical DoT,
 *                 700 cast range, 60/65/70/75 mana, 23/20/17/14s CD,
 *                 0.3s cast point.
 *   W Conjure Image: 34s, illusion deals 25/30/35/40% dmg,
 *                 takes 250% damage, 50/60/70/80 mana, 16s CD.
 *   E Metamorphosis: 35/40/45/50s, +20/40/60/80 base dmg,
 *                 +300/350/400/450 range, 1.5 BAT, ranged,
 *                 100 mana, 145/140/135/130s CD, 0.35s transform.
 *   R Sunder:      HP% swap within 475 range, target HP floor
 *                 35/30/25%, 100/75/50 mana, 110/75/40s CD, 0.35s cast.
 */

#define D2_MOD_TB_REFLECTION           56001u
#define D2_MOD_TB_CONJURE_IMAGE        56002u
#define D2_MOD_TB_METAMORPHOSIS        56003u

DOTA_HD int d2_hero_terrorblade_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_terrorblade_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_terrorblade_reflection_radius(void) {
    return 400.0f;
}

DOTA_HD float d2_hero_terrorblade_reflection_cast_range(void) {
    return 700.0f;
}

DOTA_HD float d2_hero_terrorblade_reflection_duration(void) {
    return 5.0f;
}

DOTA_HD float d2_hero_terrorblade_reflection_slow_pct(int rank) {
    static const float v[4] = { 0.15f, 0.20f, 0.25f, 0.30f };
    return v[d2_hero_terrorblade_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_terrorblade_reflection_outgoing_pct(int rank) {
    static const float v[4] = { 0.30f, 0.45f, 0.60f, 0.75f };
    return v[d2_hero_terrorblade_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_terrorblade_reflection_illusion_effectiveness(void) {
    return 0.25f;
}

DOTA_HD float d2_hero_terrorblade_reflection_dps(int rank, float attack_dmg) {
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    return attack_dmg * d2_hero_terrorblade_reflection_outgoing_pct(rank)
         * d2_hero_terrorblade_reflection_illusion_effectiveness();
}

DOTA_HD float d2_hero_terrorblade_conjure_image_outgoing_pct(int rank) {
    static const float v[4] = { 0.25f, 0.30f, 0.35f, 0.40f };
    return v[d2_hero_terrorblade_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_terrorblade_conjure_image_incoming_pct(int rank) {
    (void)rank;
    return 2.50f;
}

DOTA_HD float d2_hero_terrorblade_conjure_image_duration(void) {
    return 34.0f;
}

DOTA_HD float d2_hero_terrorblade_conjure_image_outgoing_damage(int rank,
                                                                float attack_dmg) {
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    return attack_dmg * d2_hero_terrorblade_conjure_image_outgoing_pct(rank);
}

DOTA_HD float d2_hero_terrorblade_conjure_image_incoming_damage(int rank,
                                                                float raw_dmg) {
    if (raw_dmg <= 0.0f) return 0.0f;
    return raw_dmg * d2_hero_terrorblade_conjure_image_incoming_pct(rank);
}

DOTA_HD int d2_hero_terrorblade_conjure_image_active(const D2HeroExtState *ext,
                                                     int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_TB_CONJURE_IMAGE) return 1;
    }
    return 0;
}

DOTA_HD float d2_hero_terrorblade_metamorphosis_bonus_damage(int rank) {
    static const float v[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
    return v[d2_hero_terrorblade_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_terrorblade_metamorphosis_bonus_range(int rank) {
    static const float v[4] = { 300.0f, 350.0f, 400.0f, 450.0f };
    return v[d2_hero_terrorblade_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_terrorblade_metamorphosis_duration(int rank) {
    static const float v[4] = { 35.0f, 40.0f, 45.0f, 50.0f };
    return v[d2_hero_terrorblade_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_terrorblade_metamorphosis_bat(void) {
    return 1.5f;
}

DOTA_HD float d2_hero_terrorblade_metamorphosis_projectile_speed(void) {
    return 900.0f;
}

DOTA_HD float d2_hero_terrorblade_metamorphosis_range(float base_range, int rank) {
    return base_range + d2_hero_terrorblade_metamorphosis_bonus_range(rank);
}

DOTA_HD int d2_hero_terrorblade_metamorphosis_active(const D2HeroExtState *ext,
                                                     int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_TB_METAMORPHOSIS) return 1;
    }
    return 0;
}

DOTA_HD float d2_hero_terrorblade_sunder_cooldown(int rank) {
    static const float v[3] = { 110.0f, 75.0f, 40.0f };
    return v[d2_hero_terrorblade_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_terrorblade_sunder_mana_cost(int rank) {
    static const float v[3] = { 100.0f, 75.0f, 50.0f };
    return v[d2_hero_terrorblade_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_terrorblade_sunder_range(void) {
    return 475.0f;
}

DOTA_HD float d2_hero_terrorblade_sunder_min_hp_pct(int rank) {
    static const float v[3] = { 0.35f, 0.30f, 0.25f };
    return v[d2_hero_terrorblade_clamp3(rank) - 1];
}

/* Swap HP percentages; target HP is floored at min_hp_pct * target.max_hp. */
DOTA_HD int d2_hero_terrorblade_sunder_swap(D2EnvState *env,
                                            D2HeroExtState *ext,
                                            int caster, int target, int rank) {
    (void)ext;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES || caster == target) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || h->max_hp <= 0.0f || t->max_hp <= 0.0f) return 0;
    if (t->team == h->team) return 0;
    float c_pct = h->hp / h->max_hp;
    float t_pct = t->hp / t->max_hp;
    if (c_pct < 0.0f) c_pct = 0.0f;
    if (c_pct > 1.0f) c_pct = 1.0f;
    if (t_pct < 0.0f) t_pct = 0.0f;
    if (t_pct > 1.0f) t_pct = 1.0f;
    float new_h = t_pct * h->max_hp;
    float new_t = c_pct * t->max_hp;
    float floor_hp = d2_hero_terrorblade_sunder_min_hp_pct(rank) * t->max_hp;
    if (new_t < floor_hp) new_t = floor_hp;
    if (new_t > t->max_hp) new_t = t->max_hp;
    if (new_h < 1.0f) new_h = 1.0f;
    if (new_h > h->max_hp) new_h = h->max_hp;
    h->hp = new_h;
    t->hp = new_t;
    return 1;
}

DOTA_HD int d2_hero_terrorblade_pick_enemy(D2EnvState *env, int caster,
                                            int target_idx, float tx, float ty,
                                            float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            float dx = cand->x - h->x, dy = cand->y - h->y;
            if (dx * dx + dy * dy <= max_range * max_range) return target_idx;
        }
    }
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    float ax = use_point ? tx : h->x;
    float ay = use_point ? ty : h->y;
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range * max_range;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cx = e->x - h->x, cy = e->y - h->y;
        if (cx * cx + cy * cy > r2) continue;
        float dx = e->x - ax, dy = e->y - ay;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD int d2_hero_terrorblade_cast(D2EnvState *env, D2HeroExtState *ext,
                                     const D2MapData *map, int caster,
                                     int slot, float tx, float ty,
                                     int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Reflection - AoE slow + illusion physical DoT */
        int r4 = d2_hero_terrorblade_clamp4(rank);
        float cx = tx, cy = ty;
        if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                cx = env->heroes[target_idx].x;
                cy = env->heroes[target_idx].y;
            } else {
                int tgt = d2_hero_terrorblade_pick_enemy(
                    env, caster, -1, 0.0f, 0.0f,
                    d2_hero_terrorblade_reflection_cast_range());
                if (tgt < 0) return 0;
                cx = env->heroes[tgt].x;
                cy = env->heroes[tgt].y;
            }
        }
        float rad = d2_hero_terrorblade_reflection_radius();
        float rad2 = rad * rad;
        float slow = d2_hero_terrorblade_reflection_slow_pct(r4);
        float dur = d2_hero_terrorblade_reflection_duration();
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - cx, dy = e->y - cy;
            if (dx * dx + dy * dy > rad2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_TB_REFLECTION;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = dur;
            m.tick_interval = 0.0f;
            m.dot_dmg = 0.0f;
            m.dot_dmg_type = D2_DMG_PHYSICAL;
            m.delta_ms_pct = -slow;
            m.delta_as = -100.0f * slow;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Conjure Image - illusion stat buff marker */
        int r4 = d2_hero_terrorblade_clamp4(rank);
        D2Modifier m{};
        m.mod_id = D2_MOD_TB_CONJURE_IMAGE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.stacks = (uint8_t)r4;
        m.max_stacks = (uint8_t)r4;
        m.duration = d2_hero_terrorblade_conjure_image_duration();
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 2) {
        /* E: Metamorphosis - ranged form + bonus base damage */
        int r4 = d2_hero_terrorblade_clamp4(rank);
        int was_active = d2_hero_terrorblade_metamorphosis_active(ext, caster);
        if (!was_active) {
            h->attack_range += d2_hero_terrorblade_metamorphosis_bonus_range(r4);
            h->proj_speed = d2_hero_terrorblade_metamorphosis_projectile_speed();
            h->bat = d2_hero_terrorblade_metamorphosis_bat();
        }
        D2Modifier m{};
        m.mod_id = D2_MOD_TB_METAMORPHOSIS;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_terrorblade_metamorphosis_duration(r4);
        m.delta_dmg = d2_hero_terrorblade_metamorphosis_bonus_damage(r4);
        d2_hc_apply_mod(env, ext, caster, &m);
        /* Live 7.42 transformation applies a brief 0.334s self-stun. */
        D2Modifier tf{};
        tf.mod_id = (uint16_t)(D2_MOD_TB_METAMORPHOSIS + 16u);
        tf.caster_slot = (int8_t)caster;
        tf.flags = D2_MOD_FLAG_DEBUFF;
        tf.duration = 0.334f;
        tf.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, caster, &tf);
        return 1;
    }

    /* R: Sunder - HP% swap with target minimum HP floor */
    int r3 = d2_hero_terrorblade_clamp3(rank);
    int tgt = d2_hero_terrorblade_pick_enemy(env, caster, target_idx, tx, ty,
                                             d2_hero_terrorblade_sunder_range());
    if (tgt < 0) return 0;
    return d2_hero_terrorblade_sunder_swap(env, ext, caster, tgt, r3);
}

#endif /* DOTA2_HERO_TERRORBLADE_CUH */
