#ifndef DOTA2_HERO_SKELETON_KING_CUH
#define DOTA2_HERO_SKELETON_KING_CUH

#include "hero_common.cuh"

/*
 * Wraith King (npc_dota_hero_skeleton_king, hero_id = 42) - Patch 7.42 kit:
 *   Q Wraithfire Blast: 80/100/120/140 magic + 1.2/1.4/1.6/1.8s stun,
 *                 20/40/60/80 magic DoT per second for 2s (tick 1s) and
 *                 -20% MS for stun+2s, 525 cast range, 95/110/125/140 mana,
 *                 14/12/10/8s CD, 0.35s cast point.
 *   W Bone Guard: 3/4/5/6 skeleton charges, 40s, 0.25s spawn interval,
 *                 skeleton dmg 34/39/43/49, +24/28/32/36 hero dmg,
 *                 35% building damage reduction, 70/80/90/100 mana, 45s CD.
 *   E Mortal Strike: guaranteed 160/200/240/280% crit every 5s CD.
 *   R Reincarnation: 3s delay, revives at full HP/MP, 600 radius AoE
 *                 -75% MS / -75 AS slow for 4s, 180/150/120s CD,
 *                 220/110/0 mana.
 */

#define D2_MOD_SK_HELLFIRE_STUN        42001u
#define D2_MOD_SK_HELLFIRE_BLAST       42002u
#define D2_MOD_SK_BONE_GUARD           42003u
#define D2_MOD_SK_MORTAL_STRIKE        42004u
#define D2_MOD_SK_REINCARNATION        42005u
#define D2_MOD_SK_REINCARNATION_SLOW   42006u

DOTA_HD int d2_hero_skeleton_king_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_skeleton_king_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_skeleton_king_hellfire_blast_damage(int rank) {
    static const float v[4] = { 80.0f, 100.0f, 120.0f, 140.0f };
    return v[d2_hero_skeleton_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_skeleton_king_hellfire_blast_stun(int rank) {
    static const float v[4] = { 1.2f, 1.4f, 1.6f, 1.8f };
    return v[d2_hero_skeleton_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_skeleton_king_hellfire_blast_dot(int rank) {
    static const float v[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
    return v[d2_hero_skeleton_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_skeleton_king_hellfire_blast_dot_duration(void) {
    return 2.0f;
}

DOTA_HD float d2_hero_skeleton_king_hellfire_blast_slow_pct(void) {
    return 0.20f;
}

DOTA_HD float d2_hero_skeleton_king_hellfire_blast_debuff_duration(int rank) {
    return d2_hero_skeleton_king_hellfire_blast_stun(rank)
         + d2_hero_skeleton_king_hellfire_blast_dot_duration();
}

DOTA_HD float d2_hero_skeleton_king_hellfire_blast_range(void) {
    return 525.0f;
}

DOTA_HD int d2_hero_skeleton_king_bone_guard_charges(int rank) {
    static const int v[4] = { 3, 4, 5, 6 };
    return v[d2_hero_skeleton_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_skeleton_king_bone_guard_skeleton_damage(int rank) {
    static const float v[4] = { 34.0f, 39.0f, 43.0f, 49.0f };
    return v[d2_hero_skeleton_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_skeleton_king_bone_guard_bonus_hero_damage(int rank) {
    static const float v[4] = { 24.0f, 28.0f, 32.0f, 36.0f };
    return v[d2_hero_skeleton_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_skeleton_king_bone_guard_duration(void) {
    return 40.0f;
}

DOTA_HD float d2_hero_skeleton_king_bone_guard_spawn_interval(void) {
    return 0.25f;
}

DOTA_HD float d2_hero_skeleton_king_bone_guard_building_reduction(void) {
    return 0.35f;
}

DOTA_HD float d2_hero_skeleton_king_bone_guard_building_multiplier(void) {
    return 1.0f - d2_hero_skeleton_king_bone_guard_building_reduction();
}

DOTA_HD float d2_hero_skeleton_king_bone_guard_building_damage(float raw_dmg) {
    if (raw_dmg <= 0.0f) return 0.0f;
    return raw_dmg * d2_hero_skeleton_king_bone_guard_building_multiplier();
}

DOTA_HD int d2_hero_skeleton_king_bone_guard_active(const D2HeroExtState *ext,
                                                    int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_SK_BONE_GUARD) return 1;
    }
    return 0;
}

DOTA_HD float d2_hero_skeleton_king_mortal_strike_cooldown(int rank) {
    (void)rank;
    return 5.0f;
}

DOTA_HD float d2_hero_skeleton_king_mortal_strike_crit_mult(int rank) {
    static const float v[4] = { 1.60f, 2.00f, 2.40f, 2.80f };
    return v[d2_hero_skeleton_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_skeleton_king_mortal_strike_damage(int rank,
                                                         float base_attack_dmg) {
    if (base_attack_dmg < 0.0f) base_attack_dmg = 0.0f;
    return base_attack_dmg * d2_hero_skeleton_king_mortal_strike_crit_mult(rank);
}

DOTA_HD int d2_hero_skeleton_king_mortal_strike_active(const D2HeroExtState *ext,
                                                       int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_SK_MORTAL_STRIKE) return 1;
    }
    return 0;
}

/* Guaranteed cooldown-gated crit attack; returns actual physical HP damage. */
DOTA_HD float d2_hero_skeleton_king_mortal_strike_attack(D2EnvState *env,
                                                         D2HeroExtState *ext,
                                                         int caster, int target,
                                                         int rank,
                                                         float base_attack_dmg) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    if (!env->heroes[caster].alive || !env->heroes[target].alive) return 0.0f;
    if (env->heroes[target].team == env->heroes[caster].team) return 0.0f;
    float raw = d2_hero_skeleton_king_mortal_strike_damage(rank, base_attack_dmg);
    return d2_hc_deal_hero_damage(env, ext, caster, target, raw,
                                  D2_DMG_PHYSICAL, 0);
}

DOTA_HD float d2_hero_skeleton_king_reincarnation_cooldown(int rank) {
    static const float v[3] = { 180.0f, 150.0f, 120.0f };
    return v[d2_hero_skeleton_king_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_skeleton_king_reincarnation_mana_cost(int rank) {
    static const float v[3] = { 220.0f, 110.0f, 0.0f };
    return v[d2_hero_skeleton_king_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_skeleton_king_reincarnation_delay(void) {
    return 3.0f;
}

DOTA_HD float d2_hero_skeleton_king_reincarnation_slow_radius(void) {
    return 600.0f;
}

DOTA_HD float d2_hero_skeleton_king_reincarnation_slow_duration(void) {
    return 4.0f;
}

DOTA_HD float d2_hero_skeleton_king_reincarnation_slow_ms_pct(void) {
    return 0.75f;
}

DOTA_HD float d2_hero_skeleton_king_reincarnation_slow_as(void) {
    return 75.0f;
}

DOTA_HD int d2_hero_skeleton_king_reincarnation_active(const D2HeroExtState *ext,
                                                       int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_SK_REINCARNATION) return 1;
    }
    return 0;
}

/* Reincarnation AoE slow on death/revive; returns number of enemies slowed. */
DOTA_HD int d2_hero_skeleton_king_reincarnation_trigger(D2EnvState *env,
                                                        D2HeroExtState *ext,
                                                        int caster, int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    const D2Hero *h = &env->heroes[caster];
    float rad = d2_hero_skeleton_king_reincarnation_slow_radius();
    float rad2 = rad * rad;
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;
        D2Modifier m{};
        m.mod_id = D2_MOD_SK_REINCARNATION_SLOW;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = d2_hero_skeleton_king_reincarnation_slow_duration();
        m.delta_ms_pct = -d2_hero_skeleton_king_reincarnation_slow_ms_pct();
        m.delta_as = -d2_hero_skeleton_king_reincarnation_slow_as();
        m.stacks = (uint8_t)d2_hero_skeleton_king_clamp3(rank);
        m.max_stacks = (uint8_t)d2_hero_skeleton_king_clamp3(rank);
        d2_hc_apply_mod(env, ext, i, &m);
        ++hits;
    }
    return hits;
}

DOTA_HD int d2_hero_skeleton_king_reincarnation_revive(D2EnvState *env,
                                                       D2HeroExtState *ext,
                                                       int caster, int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    h->alive = 1;
    h->hp = h->max_hp;
    h->mp = h->max_mp;
    h->stun_timer = 0.0f;
    h->slow_timer = 0.0f;
    h->slow_pct = 0.0f;
    h->respawn_timer = 0.0f;
    return d2_hero_skeleton_king_reincarnation_trigger(env, ext, caster, rank);
}

DOTA_HD int d2_hero_skeleton_king_pick_enemy(D2EnvState *env, int caster,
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

DOTA_HD int d2_hero_skeleton_king_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q: Wraithfire Blast - magic nuke + stun + periodic magic DoT + slow */
        int tgt = d2_hero_skeleton_king_pick_enemy(env, caster, target_idx,
                                                    tx, ty,
                                                    d2_hero_skeleton_king_hellfire_blast_range());
        if (tgt < 0) return 0;
        d2_hc_deal_hero_damage(env, ext, caster, tgt,
                               d2_hero_skeleton_king_hellfire_blast_damage(rank),
                               D2_DMG_MAGICAL, 0);
        D2Hero *t = &env->heroes[tgt];
        if (t->alive) {
            D2Modifier stun{};
            stun.mod_id = D2_MOD_SK_HELLFIRE_STUN;
            stun.caster_slot = (int8_t)caster;
            stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            stun.duration = d2_hero_skeleton_king_hellfire_blast_stun(rank);
            stun.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, tgt, &stun);

            D2Modifier slow_m{};
            slow_m.mod_id = D2_MOD_SK_HELLFIRE_BLAST;
            slow_m.caster_slot = (int8_t)caster;
            slow_m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            slow_m.duration = d2_hero_skeleton_king_hellfire_blast_debuff_duration(rank);
            slow_m.delta_ms_pct = -d2_hero_skeleton_king_hellfire_blast_slow_pct();
            d2_hc_apply_mod(env, ext, tgt, &slow_m);

            /* Live 7.42: delayed Burn ticks begin after the stun ends. */
            float dist = sqrtf((t->x - h->x) * (t->x - h->x) +
                               (t->y - h->y) * (t->y - h->y));
            float flight = dist / 1200.0f;
            float base_delay = flight +
                d2_hero_skeleton_king_hellfire_blast_stun(rank) + 0.01f;
            float dot = d2_hero_skeleton_king_hellfire_blast_dot(rank);
            for (int k = 0; k < 3; ++k) {
                D2Thinker th{};
                th.effect_id = D2_MOD_SK_HELLFIRE_BLAST;
                th.team = h->team;
                th.caster_slot = (int8_t)caster;
                th.dmg_type = D2_DMG_MAGICAL;
                th.pierces_bkb = 0;
                th.x = t->x;
                th.y = t->y;
                th.radius = 200.0f;
                th.delay = base_delay + 1.0f * (float)k;
                th.duration = 0.0f;
                th.interval = 0.0f;
                th.dmg = dot;
                d2_thinker_spawn(ext->thinkers, &th);
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Bone Guard - skeleton charges / buff marker */
        int charges = d2_hero_skeleton_king_bone_guard_charges(rank);
        D2Modifier m{};
        m.mod_id = D2_MOD_SK_BONE_GUARD;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.stacks = (uint8_t)charges;
        m.max_stacks = (uint8_t)charges;
        m.duration = d2_hero_skeleton_king_bone_guard_duration();
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 2) {
        /* E: Mortal Strike - guaranteed-KD crit passive marker */
        D2Modifier m{};
        m.mod_id = D2_MOD_SK_MORTAL_STRIKE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* R: Reincarnation - passive revive marker + AoE slow helper */
    D2Modifier m{};
    m.mod_id = D2_MOD_SK_REINCARNATION;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.stacks = (uint8_t)d2_hero_skeleton_king_clamp3(rank);
    m.max_stacks = (uint8_t)d2_hero_skeleton_king_clamp3(rank);
    m.duration = -1.0f;
    d2_hc_apply_mod(env, ext, caster, &m);
    return 1;
}

#endif /* DOTA2_HERO_SKELETON_KING_CUH */
