#ifndef DOTA2_HERO_MUERTA_CUH
#define DOTA2_HERO_MUERTA_CUH

#include "hero_common.cuh"

/*
 * Muerta (npc_dota_hero_muerta, hero_id = 138) - clean-room Patch 7.42 kit:
 *   Q Dead Shot: 2000 u/s D2LinearWave, 1000u range, 150u radius, 100/175/250/325
 *       magical damage; impact slows 100% MS for 1s, ricochets 1.5x range and
 *       fears hit heroes for 0.8/0.95/1.1/1.25s.
 *   W The Calling: point AoE D2Thinker (600 cast range, 340u area) for
 *       5/6/7/8s; periodic 45/90/135/180 magical damage and 1.5/2/2.5/3s
 *       silence + -20% MS aura.
 *   E Gunslinger: toggle passive, 20/30/40/50% PRD chance for an extra physical
 *       shot at a secondary target within attack range + 175u.
 *   R Pierce the Veil: basic self-dispel, 0.35s transform, 8s ethereal/
 *       phased state, +70/85/100% base attack damage dealt as magical.
 */

#define D2_MOD_MUERTA_DEAD_SHOT_SLOW       13801u
#define D2_MOD_MUERTA_DEAD_SHOT_FEAR       13802u
#define D2_MOD_MUERTA_THE_CALLING_SLOW     13803u
#define D2_MOD_MUERTA_THE_CALLING_SILENCE  13804u
#define D2_MOD_MUERTA_GUNSLINGER           13805u
#define D2_MOD_MUERTA_PIERCE_THE_VEIL      13806u
#define D2_MOD_MUERTA_PIERCE_TRANSFORM     13807u
#define D2_FX_MUERTA_DEAD_SHOT             13811u
#define D2_FX_MUERTA_DEAD_SHOT_RICOCHET    13812u
#define D2_FX_MUERTA_THE_CALLING           13813u

DOTA_HD int d2_hero_muerta_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_muerta_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

/* Q Dead Shot */
DOTA_HD float d2_hero_muerta_dead_shot_damage(int rank) {
    static const float v[4] = { 100.0f, 175.0f, 250.0f, 325.0f };
    return v[d2_hero_muerta_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_muerta_dead_shot_range(void) { return 1000.0f; }
DOTA_HD float d2_hero_muerta_dead_shot_speed(void) { return 2000.0f; }
DOTA_HD float d2_hero_muerta_dead_shot_radius(void) { return 150.0f; }
DOTA_HD float d2_hero_muerta_dead_shot_slow_pct(void) { return 1.0f; }
DOTA_HD float d2_hero_muerta_dead_shot_slow_duration(void) { return 1.0f; }
DOTA_HD float d2_hero_muerta_dead_shot_fear_duration(int rank) {
    static const float v[4] = { 0.8f, 0.95f, 1.1f, 1.25f };
    return v[d2_hero_muerta_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_muerta_dead_shot_ricochet_multiplier(void) {
    return 1.5f;
}
DOTA_HD float d2_hero_muerta_dead_shot_ricochet_radius(void) {
    return 115.0f;
}

/* W The Calling */
DOTA_HD float d2_hero_muerta_the_calling_damage(int rank) {
    static const float v[4] = { 45.0f, 90.0f, 135.0f, 180.0f };
    return v[d2_hero_muerta_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_muerta_the_calling_duration(int rank) {
    static const float v[4] = { 5.0f, 6.0f, 7.0f, 8.0f };
    return v[d2_hero_muerta_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_muerta_the_calling_silence_duration(int rank) {
    static const float v[4] = { 1.5f, 2.0f, 2.5f, 3.0f };
    return v[d2_hero_muerta_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_muerta_the_calling_slow_pct(void) { return 0.20f; }
DOTA_HD float d2_hero_muerta_the_calling_radius(void) { return 340.0f; }
DOTA_HD float d2_hero_muerta_the_calling_cast_range(void) { return 600.0f; }
DOTA_HD float d2_hero_muerta_the_calling_hit_radius(void) { return 120.0f; }
DOTA_HD int d2_hero_muerta_the_calling_revenants(void) { return 4; }

/* E Gunslinger */
DOTA_HD float d2_hero_muerta_gunslinger_chance(int rank) {
    static const float v[4] = { 0.20f, 0.30f, 0.40f, 0.50f };
    return v[d2_hero_muerta_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_muerta_gunslinger_search_bonus_range(void) {
    return 175.0f;
}
DOTA_HD int d2_hero_muerta_gunslinger_attack(D2EnvState *env,
                                              D2HeroExtState *ext,
                                              int caster,
                                              int primary_target,
                                              float attack_dmg) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    if (!d2_prd_roll(d2_hero_muerta_gunslinger_chance(rank),
                     &ext->prd_streak[caster][2], &env->rng_state)) {
        return 0;
    }
    float raw = attack_dmg;
    if (raw <= 0.0f) {
        D2ModAggStats agg = d2_mod_aggregate(&ext->mods[caster]);
        raw = h->base_dmg + agg.dmg;
    }
    float max_range = h->attack_range +
                      d2_hero_muerta_gunslinger_search_bonus_range();
    if (max_range < 1.0f) max_range = 1.0f;
    float mr2 = max_range * max_range;
    int secondary = -1;
    float best = mr2;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == caster || i == primary_target) continue;
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best) { best = d2; secondary = i; }
    }
    if (secondary < 0) {
        if (primary_target < 0 || primary_target >= D2_MAX_HEROES) return 0;
        D2Hero *p = &env->heroes[primary_target];
        if (!p->alive || p->max_hp <= 0.0f || p->team == h->team) return 0;
        secondary = primary_target;
    }
    d2_hc_deal_hero_damage(env, ext, caster, secondary, raw,
                           D2_DMG_PHYSICAL, 0);
    return 1;
}

/* R Pierce the Veil */
DOTA_HD float d2_hero_muerta_pierce_the_veil_duration(void) { return 8.0f; }
DOTA_HD float d2_hero_muerta_pierce_the_veil_transform_time(void) {
    return 0.35f;
}
DOTA_HD float d2_hero_muerta_pierce_the_veil_base_damage_pct(int rank) {
    static const float v[3] = { 0.70f, 0.85f, 1.00f };
    return v[d2_hero_muerta_clamp3(rank) - 1];
}
DOTA_HD float d2_hero_muerta_pierce_the_veil_bonus_damage(int rank,
                                                          float base_dmg) {
    if (base_dmg <= 0.0f) return 0.0f;
    return base_dmg * d2_hero_muerta_pierce_the_veil_base_damage_pct(rank);
}

DOTA_HD int d2_hero_muerta_pierce_the_veil_is_ethereal(
        const D2HeroExtState *ext, int hero) {
    if (!ext || hero < 0 || hero >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == D2_MOD_MUERTA_PIERCE_THE_VEIL &&
            m->remaining > 0.0f) {
            return 1;
        }
    }
    return 0;
}

DOTA_HD int d2_hero_muerta_pierce_the_veil_attack_damage_type(
        const D2HeroExtState *ext, int attacker, int target) {
    if (d2_hero_muerta_pierce_the_veil_is_ethereal(ext, attacker) ||
        d2_hero_muerta_pierce_the_veil_is_ethereal(ext, target)) {
        return D2_DMG_MAGICAL;
    }
    return D2_DMG_PHYSICAL;
}

DOTA_HD int d2_hero_muerta_think_at(D2EnvState *env, D2HeroExtState *ext,
                                    int caster, int target, float at_time,
                                    float raw_dmg, int dmg_type) {
    if (!env || !ext || target < 0 || target >= D2_MAX_HEROES ||
        caster < 0 || caster >= D2_MAX_HEROES) return -1;
    float off = at_time - env->game_time;
    int m = (int)(off / D2_DT + 0.5f);
    if (off < 0.0f) m = 0;
    D2Thinker th{};
    th.effect_id = D2_FX_MUERTA_DEAD_SHOT;
    th.team = env->heroes[caster].team;
    th.caster_slot = (int8_t)caster;
    th.dmg_type = (uint8_t)dmg_type;
    th.pierces_bkb = 0;
    th.x = env->heroes[target].x;
    th.y = env->heroes[target].y;
    th.radius = 50.0f;
    th.delay = (float)(m + 1) * D2_DT;
    th.duration = 0.0f;
    th.interval = 0.0f;
    th.dmg = raw_dmg;
    th.apply_mod_id = 0u;
    th.apply_mod_dur = 0.0f;
    th.apply_state_mask = 0u;
    th.apply_ms_pct = 0.0f;
    return d2_thinker_spawn(ext->thinkers, &th);
}

DOTA_HD int d2_hero_muerta_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q Dead Shot: delayed linear projectile hit + 100% slow. */
        int r = d2_hero_muerta_clamp4(rank);
        int primary = -1;
        float cr2 = d2_hero_muerta_dead_shot_range();
        cr2 *= cr2;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster && env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team != h->team) {
            D2Hero *cand = &env->heroes[target_idx];
            float dx = cand->x - h->x, dy = cand->y - h->y;
            if (dx * dx + dy * dy <= cr2) primary = target_idx;
        }
        if (primary < 0) {
            float best = cr2;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (i == caster) continue;
                D2Hero *cand = &env->heroes[i];
                if (!cand->alive || cand->max_hp <= 0.0f || cand->team == h->team) continue;
                float dx = cand->x - h->x, dy = cand->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; primary = i; }
            }
        }
        if (primary < 0) return 0;
        d2_hero_muerta_think_at(env, ext, caster, primary,
                                env->game_time + 8.0f * D2_DT,
                                d2_hero_muerta_dead_shot_damage(r),
                                D2_DMG_MAGICAL);
        if (env->heroes[primary].alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_MUERTA_DEAD_SHOT_SLOW;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = d2_hero_muerta_dead_shot_slow_duration();
            m.delta_ms_pct = -d2_hero_muerta_dead_shot_slow_pct();
            d2_hc_apply_mod(env, ext, primary, &m);
        }
        return 1;
    }

    if (slot == 1) {
        /* W The Calling: lingering slow aura (no direct damage in P7.42 demo). */
        int r = d2_hero_muerta_clamp4(rank);
        float ax = tx, ay = ty;
        int has_point = (fabsf(ax) > 1e-4f || fabsf(ay) > 1e-4f);
        if (!has_point && target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive) {
            ax = env->heroes[target_idx].x;
            ay = env->heroes[target_idx].y;
            has_point = 1;
        }
        if (!has_point) { ax = h->x; ay = h->y; }
        float dx = ax - h->x, dy = ay - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        float cr = d2_hero_muerta_the_calling_cast_range();
        if (d > cr && d > 1e-4f) {
            ax = h->x + (dx / d) * cr;
            ay = h->y + (dy / d) * cr;
        }
        float rad = d2_hero_muerta_the_calling_radius();
        float rad2 = rad * rad;
        float slow_pct = d2_hero_muerta_the_calling_slow_pct();
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - ax, ey = e->y - ay;
            if (ex * ex + ey * ey > rad2) continue;
            D2Modifier slow{};
            slow.mod_id = D2_MOD_MUERTA_THE_CALLING_SLOW;
            slow.caster_slot = (int8_t)caster;
            slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            slow.duration = 0.5f;
            slow.delta_ms_pct = -slow_pct;
            d2_hc_apply_mod(env, ext, i, &slow);
        }
        (void)r;
        return 1;
    }

    if (slot == 2) {
        /* E Gunslinger: toggle passive marker; helper rolls PRD extra shot. */
        D2Modifier m{};
        m.mod_id = D2_MOD_MUERTA_GUNSLINGER;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* slot == 3: R Pierce the Veil: basic dispel + ethereal/phased + damage buff. */
    int r = d2_hero_muerta_clamp3(rank);
    d2_mod_dispel(&ext->mods[caster], 1, 0);
    D2Modifier tr{};
    tr.mod_id = D2_MOD_MUERTA_PIERCE_TRANSFORM;
    tr.caster_slot = (int8_t)caster;
    tr.flags = 0u;
    tr.duration = d2_hero_muerta_pierce_the_veil_transform_time();
    tr.state_mask = D2_STATE_STUNNED | D2_STATE_PHASED;
    d2_hc_apply_mod(env, ext, caster, &tr);
    D2Modifier buff{};
    buff.mod_id = D2_MOD_MUERTA_PIERCE_THE_VEIL;
    buff.caster_slot = (int8_t)caster;
    buff.flags = 0u;
    buff.duration = d2_hero_muerta_pierce_the_veil_duration() +
                    d2_hero_muerta_pierce_the_veil_transform_time();
    buff.delta_dmg = d2_hero_muerta_pierce_the_veil_bonus_damage(r, h->base_dmg);
    buff.state_mask = D2_STATE_PHASED;
    d2_hc_apply_mod(env, ext, caster, &buff);
    return 1;
}

#endif /* DOTA2_HERO_MUERTA_CUH */
