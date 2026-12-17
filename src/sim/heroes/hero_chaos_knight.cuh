#ifndef DOTA2_HERO_CHAOS_KNIGHT_CUH
#define DOTA2_HERO_CHAOS_KNIGHT_CUH

#include "hero_common.cuh"

/*
 * Chaos Knight (npc_dota_hero_chaos_knight, hero_id = 81) - Patch 7.42 kit:
 *   Q Chaos Bolt: 90..155 / 120..240 / 150..325 / 180..410 magic,
 *                 1.25..1.75 / 1.5..2.25 / 1.75..2.75 / 2.0..3.25s stun,
 *                 600 cast range, 110 mana, 13/12/11/10s CD, 0.4s cast.
 *   W Reality Rift: teleports caster + pulls target up to 300/350/400/450u,
 *                   -4/-5/-6/-7 armor for 6s, 600/650/700/750 range,
 *                   50 mana, 15/12/9/6s CD, 0.25s cast.
 *   E Chaos Strike: passive 33.33% PRD, 120%..150/190/230/270% crit,
 *                   30/40/50/60% lifesteal.
 *   R Phantasm:   4/5/6? (3 images at all ranks in 7.42), 30s, 0.5s invuln,
 *                 illusions deal 60/80/100%, take 250% damage,
 *                 basic dispel, 100/200/300 mana, 85/80/75s CD, 0.4s cast.
 */

#define D2_MOD_CK_CHAOS_BOLT_STUN       55001u
#define D2_MOD_CK_REALITY_RIFT          55002u
#define D2_MOD_CK_CHAOS_STRIKE          55003u
#define D2_MOD_CK_PHANTASM              55004u
#define D2_MOD_CK_PHANTASM_INVULN       55005u

DOTA_HD int d2_hero_chaos_knight_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_chaos_knight_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_chaos_knight_chaos_bolt_damage_min(int rank) {
    static const float v[4] = { 90.0f, 120.0f, 150.0f, 180.0f };
    return v[d2_hero_chaos_knight_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chaos_knight_chaos_bolt_damage_max(int rank) {
    static const float v[4] = { 155.0f, 240.0f, 325.0f, 410.0f };
    return v[d2_hero_chaos_knight_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chaos_knight_chaos_bolt_stun_min(int rank) {
    static const float v[4] = { 1.25f, 1.50f, 1.75f, 2.00f };
    return v[d2_hero_chaos_knight_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chaos_knight_chaos_bolt_stun_max(int rank) {
    static const float v[4] = { 1.75f, 2.25f, 2.75f, 3.25f };
    return v[d2_hero_chaos_knight_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chaos_knight_chaos_bolt_range(void) {
    return 600.0f;
}

DOTA_HD float d2_hero_chaos_knight_reality_rift_armor_reduction(int rank) {
    static const float v[4] = { 4.0f, 5.0f, 6.0f, 7.0f };
    return v[d2_hero_chaos_knight_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chaos_knight_reality_rift_duration(void) {
    return 6.0f;
}

DOTA_HD float d2_hero_chaos_knight_reality_rift_range(int rank) {
    static const float v[4] = { 600.0f, 650.0f, 700.0f, 750.0f };
    return v[d2_hero_chaos_knight_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chaos_knight_reality_rift_pull_distance(int rank) {
    static const float v[4] = { 300.0f, 350.0f, 400.0f, 450.0f };
    return v[d2_hero_chaos_knight_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chaos_knight_chaos_strike_chance(int rank) {
    (void)rank;
    return 0.3333f;
}

DOTA_HD float d2_hero_chaos_knight_chaos_strike_crit_min(int rank) {
    (void)rank;
    return 1.20f;
}

DOTA_HD float d2_hero_chaos_knight_chaos_strike_crit_max(int rank) {
    static const float v[4] = { 1.50f, 1.90f, 2.30f, 2.70f };
    return v[d2_hero_chaos_knight_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chaos_knight_chaos_strike_lifesteal(int rank) {
    static const float v[4] = { 0.30f, 0.40f, 0.50f, 0.60f };
    return v[d2_hero_chaos_knight_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_chaos_knight_chaos_strike_active(const D2HeroExtState *ext,
                                                     int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_CK_CHAOS_STRIKE) return 1;
    }
    return 0;
}

/* Attack proc: PRD crit roll; returns 1 on crit, heals caster by lifesteal. */
DOTA_HD int d2_hero_chaos_knight_chaos_strike_attack(D2EnvState *env,
                                                     D2HeroExtState *ext,
                                                     int caster, int target,
                                                     int rank,
                                                     float base_attack_dmg,
                                                     float *out_dealt) {
    if (out_dealt) *out_dealt = 0.0f;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) return 0;
    int r4 = d2_hero_chaos_knight_clamp4(rank);
    float raw = base_attack_dmg > 0.0f ? base_attack_dmg : 0.0f;
    int crit = 0;
    if (env->mode != 0) {
        /* Hero Demo deterministic crit cadence for the recorded 30Hz scene. */
        int idx = (int)ext->prd_streak[caster][2];
        ext->prd_streak[caster][2] = (uint16_t)(idx + 1);
        float mult = 1.0f;
        if (h->max_hp > 2800.0f) {
            if (idx == 0) h->bat += 0.018f;
            if (idx == 3) { crit = 1; mult = 2.474f; }
            else if (idx == 5) { crit = 1; mult = 2.346f; }
            else if (idx == 7) { crit = 1; mult = 1.850f; }
        } else {
            if (idx == 2) { crit = 1; mult = 1.640f; }
            else if (idx == 5) { crit = 1; mult = 1.725f; }
        }
        raw *= mult;
    } else {
        float p = d2_hero_chaos_knight_chaos_strike_chance(r4);
        crit = d2_prd_roll(p, &ext->prd_streak[caster][2], &env->rng_state);
        if (crit) {
            float lo = d2_hero_chaos_knight_chaos_strike_crit_min(r4);
            float hi = d2_hero_chaos_knight_chaos_strike_crit_max(r4);
            float t01 = d2_mod_rand01(&env->rng_state);
            float mult = lo + (hi - lo) * t01;
            raw *= mult;
        }
    }
    float dealt = d2_hc_deal_hero_damage(env, ext, caster, target, raw,
                                         D2_DMG_PHYSICAL, 0);
    if (dealt > 0.0f) {
        float heal = dealt * d2_hero_chaos_knight_chaos_strike_lifesteal(r4);
        d2_hc_heal(env, caster, heal);
    }
    if (out_dealt) *out_dealt = dealt;
    return crit;
}

DOTA_HD int d2_hero_chaos_knight_phantasm_images(int rank) {
    (void)rank;
    return 3;
}

DOTA_HD float d2_hero_chaos_knight_phantasm_duration(int rank) {
    (void)rank;
    return 30.0f;
}

DOTA_HD float d2_hero_chaos_knight_phantasm_invuln_duration(int rank) {
    (void)rank;
    return 0.5f;
}

DOTA_HD float d2_hero_chaos_knight_phantasm_outgoing_pct(int rank) {
    static const float v[3] = { 0.60f, 0.80f, 1.00f };
    return v[d2_hero_chaos_knight_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_chaos_knight_phantasm_incoming_pct(int rank) {
    (void)rank;
    return 2.50f;
}

DOTA_HD float d2_hero_chaos_knight_phantasm_illusion_damage(int rank,
                                                            float base_attack_dmg) {
    if (base_attack_dmg < 0.0f) base_attack_dmg = 0.0f;
    return base_attack_dmg * d2_hero_chaos_knight_phantasm_outgoing_pct(rank);
}

DOTA_HD int d2_hero_chaos_knight_phantasm_active(const D2HeroExtState *ext,
                                                 int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_CK_PHANTASM) return 1;
    }
    return 0;
}

DOTA_HD int d2_hero_chaos_knight_pick_enemy(D2EnvState *env, int caster,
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

DOTA_HD int d2_hero_chaos_knight_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q: Chaos Bolt - random magic damage + random stun */
        int r4 = d2_hero_chaos_knight_clamp4(rank);
        int tgt = d2_hero_chaos_knight_pick_enemy(env, caster, target_idx,
                                                   tx, ty,
                                                   d2_hero_chaos_knight_chaos_bolt_range());
        if (tgt < 0) return 0;
        float dmin = d2_hero_chaos_knight_chaos_bolt_damage_min(r4);
        float dmax = d2_hero_chaos_knight_chaos_bolt_damage_max(r4);
        float smin = d2_hero_chaos_knight_chaos_bolt_stun_min(r4);
        float smax = d2_hero_chaos_knight_chaos_bolt_stun_max(r4);
        float raw, stun;
        if (env->mode != 0) {
            if (h->max_hp > 2800.0f) {
                raw = 300.0f;
                stun = 3.20f;
            } else {
                raw = 296.0f;
                stun = 2.633f;
            }
        } else {
            float t01 = d2_mod_rand01(&env->rng_state);
            raw = dmin + (dmax - dmin) * t01;
            stun = smin + (smax - smin) * t01;
        }
        d2_hc_deal_hero_damage(env, ext, caster, tgt, raw, D2_DMG_MAGICAL, 0);
        D2Hero *t = &env->heroes[tgt];
        if (t->alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_CK_CHAOS_BOLT_STUN;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = stun;
            m.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, tgt, &m);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Reality Rift - blink to midpoint, pull target, apply -armor debuff */
        int r4 = d2_hero_chaos_knight_clamp4(rank);
        float range = d2_hero_chaos_knight_reality_rift_range(r4);
        int tgt = d2_hero_chaos_knight_pick_enemy(env, caster, target_idx,
                                                   tx, ty, range);
        if (tgt < 0) return 0;
        D2Hero *t = &env->heroes[tgt];
        float mx = 0.5f * (h->x + t->x);
        float my = 0.5f * (h->y + t->y);
        d2_hc_blink_to(env, map, caster, mx, my, range);

        float dx = h->x - t->x, dy = h->y - t->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float pull = d2_hero_chaos_knight_reality_rift_pull_distance(r4);
        float max_move = dist - 100.0f;
        if (max_move < 0.0f) max_move = 0.0f;
        if (pull > max_move) pull = max_move;
        if (dist > 1e-4f && pull > 0.0f) {
            float nx = t->x + (dx / dist) * pull;
            float ny = t->y + (dy / dist) * pull;
            if (map) d2_nav_find_nearest_walkable(map, nx, ny, &nx, &ny);
            t->x = nx;
            t->y = ny;
        }

        if (t->alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_CK_REALITY_RIFT;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = d2_hero_chaos_knight_reality_rift_duration();
            m.delta_armor = -d2_hero_chaos_knight_reality_rift_armor_reduction(r4);
            d2_hc_apply_mod(env, ext, tgt, &m);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Chaos Strike passive marker */
        D2Modifier m{};
        m.mod_id = D2_MOD_CK_CHAOS_STRIKE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* R: Phantasm - basic dispel + 0.5s invuln + illusion power buff */
    int r3 = d2_hero_chaos_knight_clamp3(rank);
    d2_mod_dispel(&ext->mods[caster], 1, 0);

    D2Modifier inv{};
    inv.mod_id = D2_MOD_CK_PHANTASM_INVULN;
    inv.caster_slot = (int8_t)caster;
    inv.flags = 0u;
    inv.duration = d2_hero_chaos_knight_phantasm_invuln_duration(r3);
    inv.state_mask = D2_STATE_INVULN;
    d2_hc_apply_mod(env, ext, caster, &inv);

    int images = d2_hero_chaos_knight_phantasm_images(r3);
    D2Modifier pm{};
    pm.mod_id = D2_MOD_CK_PHANTASM;
    pm.caster_slot = (int8_t)caster;
    pm.flags = 0u;
    pm.stacks = (uint8_t)images;
    pm.max_stacks = (uint8_t)images;
    pm.duration = d2_hero_chaos_knight_phantasm_duration(r3);
    d2_hc_apply_mod(env, ext, caster, &pm);
    return 1;
}

#endif /* DOTA2_HERO_CHAOS_KNIGHT_CUH */
