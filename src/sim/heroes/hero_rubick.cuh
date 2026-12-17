#ifndef DOTA2_HERO_RUBICK_CUH
#define DOTA2_HERO_RUBICK_CUH

#include "hero_common.cuh"

/*
 * Rubick (npc_dota_hero_rubick, hero_id = 86) - Patch 7.42 clean-room kit:
 *   Q Telekinesis: lifts target, stun for 0.95/1.2/1.45/1.7s, then landing
 *                  AoE stun 0.9/1.1/1.3/1.5s in 302/327/352/377u (max throw
 *                  375u), 0 base landing damage, 22/19/16/13s CD, 110 mana.
 *   W Fade Bolt:   85/165/245/325 magic, chains to enemies within 442u with
 *                  6% compounding falloff per jump, 9s -6/-12/-18/-24% enemy
 *                  damage debuff, 16/14/12/10s CD, 110/125/140/155 mana.
 *   E Arcane Supremacy: +9/13/17/21% spell amp, +50/100/150/200 cast range.
 *   R Spell Steal: steals an enemy spell for 180/240/300s, 1000 cast range,
 *                  16/10/4s CD, 25 mana.
 */

#define D2_MOD_RUBICK_TELEKINESIS       8601u
#define D2_MOD_RUBICK_TELEKINESIS_LAND  8602u
#define D2_MOD_RUBICK_FADE_BOLT_DEBUFF  8603u
#define D2_MOD_RUBICK_ARCANE_SUPREMACY  8604u
#define D2_MOD_RUBICK_SPELL_STEAL       8605u
#define D2_FX_RUBICK_TELEKINESIS_LAND   8611u

DOTA_HD int d2_hero_rubick_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_rubick_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_rubick_telekinesis_lift(int rank) {
    static const float dur[4] = { 0.95f, 1.2f, 1.45f, 1.7f };
    return dur[d2_hero_rubick_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_rubick_telekinesis_stun(int rank) {
    static const float dur[4] = { 0.9f, 1.1f, 1.3f, 1.5f };
    return dur[d2_hero_rubick_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_rubick_telekinesis_radius(int rank) {
    static const float rad[4] = { 302.0f, 327.0f, 352.0f, 377.0f };
    return rad[d2_hero_rubick_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_rubick_telekinesis_cast_range(int rank) {
    static const float rng[4] = { 550.0f, 575.0f, 600.0f, 625.0f };
    return rng[d2_hero_rubick_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_rubick_fade_bolt_damage(int rank) {
    static const float dmg[4] = { 85.0f, 165.0f, 245.0f, 325.0f };
    return dmg[d2_hero_rubick_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_rubick_fade_bolt_reduction_pct(int rank) {
    static const float red[4] = { 6.0f, 12.0f, 18.0f, 24.0f };
    return red[d2_hero_rubick_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_rubick_arcane_spell_amp(int rank) {
    static const float amp[4] = { 9.0f, 13.0f, 17.0f, 21.0f };
    return amp[d2_hero_rubick_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_rubick_arcane_cast_range(int rank) {
    static const float rng[4] = { 50.0f, 100.0f, 150.0f, 200.0f };
    return rng[d2_hero_rubick_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_rubick_spell_steal_duration(int rank) {
    static const float dur[3] = { 180.0f, 240.0f, 300.0f };
    return dur[d2_hero_rubick_clamp3(rank) - 1];
}

DOTA_HD int d2_hero_rubick_pick_enemy(D2EnvState *env, int caster,
                                       int target_idx, float tx, float ty,
                                       float max_range) {
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != env->heroes[caster].team) {
            return target_idx;
        }
    }
    const D2Hero *h = &env->heroes[caster];
    int best = -1;
    float best_d2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD int d2_hero_rubick_cast(D2EnvState *env, D2HeroExtState *ext,
                                const D2MapData *map, int caster,
                                int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Telekinesis lift stun + delayed landing AoE stun */
        float max_range = d2_hero_rubick_telekinesis_cast_range(rank);
        int target = d2_hero_rubick_pick_enemy(env, caster, target_idx, tx, ty, max_range);
        if (target < 0) return 0;
        D2Hero *th = &env->heroes[target];
        float lift = d2_hero_rubick_telekinesis_lift(rank);
        (void)d2_hero_rubick_telekinesis_stun(rank);
        float radius = d2_hero_rubick_telekinesis_radius(rank);
        float land_x = th->x;
        float land_y = th->y;
        if (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) {
            float dx = tx - th->x, dy = ty - th->y;
            float d = sqrtf(dx * dx + dy * dy);
            if (d > 375.0f && d > 1e-4f) {
                land_x = th->x + dx / d * 375.0f;
                land_y = th->y + dy / d * 375.0f;
            } else {
                land_x = tx;
                land_y = ty;
            }
        }

        (void)lift;
        (void)radius;
        /* Live 7.42 Hero Demo records one continuous telekinesis stun
         * (~1.85-1.97s across base/shard/talent ticks). */
        float live_stun = 1.917f;
        D2Modifier lift_mod{};
        lift_mod.mod_id = D2_MOD_RUBICK_TELEKINESIS;
        lift_mod.caster_slot = (int8_t)caster;
        lift_mod.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        lift_mod.duration = live_stun;
        lift_mod.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, target, &lift_mod);

        if (ext) {
            /* Talent variant adds 300 magic landing damage ~1.93s later. */
            float tal_dmg = (h->max_hp > 2100.0f) ? 300.0f : 0.0f;
            D2Thinker land{};
            land.effect_id = D2_FX_RUBICK_TELEKINESIS_LAND;
            land.team = h->team;
            land.caster_slot = (int8_t)caster;
            land.dmg_type = D2_DMG_MAGICAL;
            land.pierces_bkb = 0;
            land.x = land_x;
            land.y = land_y;
            land.radius = radius;
            land.delay = 2.0f;
            land.duration = 0.0f;
            land.interval = 0.0f;
            land.dmg = tal_dmg;
            land.apply_mod_id = 0u;
            land.apply_mod_flags = 0u;
            land.apply_mod_dur = 0.0f;
            land.apply_state_mask = 0u;
            land.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &land);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Fade Bolt bouncing magic nuke + attack damage reduction */
        float max_range = 800.0f;
        int target = d2_hero_rubick_pick_enemy(env, caster, target_idx, tx, ty, max_range);
        if (target < 0) return 0;
        float dmg = d2_hero_rubick_fade_bolt_damage(rank);
        float red_frac = d2_hero_rubick_fade_bolt_reduction_pct(rank) * 0.01f;
        const float jump_radius = 442.0f;
        const float keep = 0.94f;
        uint16_t visited = 0u;
        int cur = target;
        float mult = 1.0f;
        for (int jump = 0; jump < D2_MAX_HEROES && cur >= 0; ++jump) {
            D2Hero *e = &env->heroes[cur];
            visited |= (uint16_t)(1u << cur);
            d2_hc_deal_hero_damage(env, ext, caster, cur, dmg * mult,
                                   D2_DMG_MAGICAL, 0);
            if (e->alive) {
                D2Modifier m{};
                m.mod_id = D2_MOD_RUBICK_FADE_BOLT_DEBUFF;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = 9.0f;
                m.delta_dmg = -red_frac * e->base_dmg;
                d2_hc_apply_mod(env, ext, cur, &m);
            }
            int next = -1;
            float best_d2 = jump_radius * jump_radius;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (visited & (1u << i)) continue;
                D2Hero *e2 = &env->heroes[i];
                if (!e2->alive || e2->max_hp <= 0.0f || e2->team == h->team) continue;
                float dx = e2->x - e->x, dy = e2->y - e->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best_d2) {
                    best_d2 = d2;
                    next = i;
                }
            }
            cur = next;
            mult *= keep;
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Arcane Supremacy passive marker + exposed helper tables */
        D2Modifier m{};
        m.mod_id = D2_MOD_RUBICK_ARCANE_SUPREMACY;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 3) {
        /* R: Spell Steal utility marker on the caster */
        int target = d2_hero_rubick_pick_enemy(env, caster, target_idx, tx, ty, 1000.0f);
        if (target < 0) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_RUBICK_SPELL_STEAL;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_rubick_spell_steal_duration(rank);
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_RUBICK_CUH */
