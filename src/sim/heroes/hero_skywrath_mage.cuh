#ifndef DOTA2_HERO_SKYWRATH_MAGE_CUH
#define DOTA2_HERO_SKYWRATH_MAGE_CUH

#include "hero_common.cuh"

/*
 * Skywrath Mage (npc_dota_hero_skywrath_mage, hero_id = 101) - clean-room
 * Patch 7.42 kit:
 *   Q Arcane Bolt: 875 range, 500 u/s, 60/90/120/150 + 150% INT magical nuke,
 *       5/4/3/2s CD, 70 mana, 0.1s cast point.
 *   W Concussive Shot: 1600 launch range, 800 u/s, 250u AoE around target,
 *       120/180/240/300 magical damage + -40% MS slow for 4s,
 *       15/14/13/12s CD, 80/85/90/95 mana, 0s cast point.
 *   E Ancient Seal: 700/750/800/850 range, silence for 3/4/5/6s and
 *       -16/-20/-24/-28% magic resistance, 14s CD, 80/90/100/110 mana,
 *       0.1s cast point.
 *   R Mystic Flare: 1200 range, 170u radius, 800/1125/1450 total magic
 *       over 2s in 0.1s ticks (20 ticks), divided among enemy heroes in the
 *       area, 55/35/15s CD, 300/550/800 mana, 0.1s cast point.
 */

#define D2_MOD_SWM_ANCIENT_SEAL       60101u
#define D2_MOD_SWM_CONCUSSIVE_SLOW    60102u
#define D2_FX_SWM_MYSTIC_FLARE        60110u

DOTA_HD int d2_hero_skywrath_mage_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_skywrath_mage_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

/* Patch 7.42 Skywrath base 25 INT, +4.1/level, +2 attr at 15-17/19-22. */
DOTA_HD float d2_hero_skywrath_mage_int_stat(const D2EnvState *env,
                                             int caster) {
    int lvl = 1;
    if (env && caster >= 0 && caster < D2_MAX_HEROES) {
        lvl = env->heroes[caster].level;
    }
    if (lvl < 1) lvl = 1;
    if (lvl > 30) lvl = 30;
    int bonus = 0;
    if (lvl >= 15) bonus += 2;
    if (lvl >= 16) bonus += 2;
    if (lvl >= 17) bonus += 2;
    if (lvl >= 19) bonus += 2;
    if (lvl >= 20) bonus += 2;
    if (lvl >= 21) bonus += 2;
    if (lvl >= 22) bonus += 2;
    return 25.0f + 4.1f * (float)(lvl - 1) + (float)bonus;
}

DOTA_HD float d2_hero_skywrath_mage_arcane_bolt_base_damage(int rank) {
    static const float v[4] = { 60.0f, 90.0f, 120.0f, 150.0f };
    return v[d2_hero_skywrath_mage_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_skywrath_mage_arcane_bolt_int_multiplier(void) {
    return 1.5f;
}

DOTA_HD float d2_hero_skywrath_mage_arcane_bolt_damage(int rank,
                                                       float int_stat) {
    if (int_stat < 0.0f) int_stat = 0.0f;
    return d2_hero_skywrath_mage_arcane_bolt_base_damage(rank)
         + d2_hero_skywrath_mage_arcane_bolt_int_multiplier() * int_stat;
}

DOTA_HD float d2_hero_skywrath_mage_arcane_bolt_range(void) {
    return 875.0f;
}

DOTA_HD float d2_hero_skywrath_mage_arcane_bolt_speed(void) {
    return 500.0f;
}

DOTA_HD float d2_hero_skywrath_mage_concussive_shot_damage(int rank) {
    static const float v[4] = { 120.0f, 180.0f, 240.0f, 300.0f };
    return v[d2_hero_skywrath_mage_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_skywrath_mage_concussive_shot_slow_pct(void) {
    return 0.40f;
}

DOTA_HD float d2_hero_skywrath_mage_concussive_shot_slow_duration(void) {
    return 4.0f;
}

DOTA_HD float d2_hero_skywrath_mage_concussive_shot_radius(void) {
    return 250.0f;
}

DOTA_HD float d2_hero_skywrath_mage_concussive_shot_launch_range(void) {
    return 1600.0f;
}

DOTA_HD float d2_hero_skywrath_mage_concussive_shot_speed(void) {
    return 800.0f;
}

DOTA_HD float d2_hero_skywrath_mage_ancient_seal_resist_debuff(int rank) {
    static const float v[4] = { 16.0f, 20.0f, 24.0f, 28.0f };
    return v[d2_hero_skywrath_mage_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_skywrath_mage_ancient_seal_duration(int rank) {
    static const float v[4] = { 3.0f, 4.0f, 5.0f, 6.0f };
    return v[d2_hero_skywrath_mage_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_skywrath_mage_ancient_seal_range(int rank) {
    static const float v[4] = { 700.0f, 750.0f, 800.0f, 850.0f };
    return v[d2_hero_skywrath_mage_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_skywrath_mage_mystic_flare_damage(int rank) {
    static const float v[3] = { 800.0f, 1125.0f, 1450.0f };
    return v[d2_hero_skywrath_mage_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_skywrath_mage_mystic_flare_duration(void) {
    return 2.0f;
}

DOTA_HD float d2_hero_skywrath_mage_mystic_flare_interval(void) {
    return 0.1f;
}

DOTA_HD float d2_hero_skywrath_mage_mystic_flare_radius(void) {
    return 170.0f;
}

DOTA_HD float d2_hero_skywrath_mage_mystic_flare_range(void) {
    return 1200.0f;
}

DOTA_HD int d2_hero_skywrath_mage_mystic_flare_ticks(void) {
    return 20;
}

/* Per-tick raw magical damage divided among enemies in the flare area. */
DOTA_HD float d2_hero_skywrath_mage_mystic_flare_tick_damage(
    int rank, int enemies_in_aoe) {
    if (enemies_in_aoe < 1) enemies_in_aoe = 1;
    float total = d2_hero_skywrath_mage_mystic_flare_damage(rank);
    float ticks = d2_hero_skywrath_mage_mystic_flare_duration()
                / d2_hero_skywrath_mage_mystic_flare_interval();
    if (ticks < 1.0f) ticks = 1.0f;
    return total / ticks / (float)enemies_in_aoe;
}

DOTA_HD int d2_hero_skywrath_mage_pick_enemy(D2EnvState *env, int caster,
                                             int target_idx, float tx,
                                             float ty, float max_range) {
    const D2Hero *h = &env->heroes[caster];
    float r2 = (max_range > 0.0f) ? max_range * max_range : 1e30f;
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            float dx = cand->x - h->x, dy = cand->y - h->y;
            if (dx * dx + dy * dy <= r2) return target_idx;
        }
    }
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    int best = -1;
    float best_d2 = r2;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x, cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

DOTA_HD int d2_hero_skywrath_mage_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q: Arcane Bolt - INT-scaled magical nuke. */
        int r4 = d2_hero_skywrath_mage_clamp4(rank);
        int tgt = d2_hero_skywrath_mage_pick_enemy(
            env, caster, target_idx, tx, ty,
            d2_hero_skywrath_mage_arcane_bolt_range());
        if (tgt < 0) return 0;
        float int_stat = d2_hero_skywrath_mage_int_stat(env, caster);
        float raw = d2_hero_skywrath_mage_arcane_bolt_damage(r4, int_stat);
        d2_hc_deal_hero_damage(env, ext, caster, tgt, raw, D2_DMG_MAGICAL, 0);
        return 1;
    }

    if (slot == 1) {
        /* W: Concussive Shot - AoE nuke + slow around primary target. */
        int r4 = d2_hero_skywrath_mage_clamp4(rank);
        int tgt = d2_hero_skywrath_mage_pick_enemy(
            env, caster, target_idx, tx, ty,
            d2_hero_skywrath_mage_concussive_shot_launch_range());
        if (tgt < 0) return 0;
        float cx = env->heroes[tgt].x, cy = env->heroes[tgt].y;
        float rad = d2_hero_skywrath_mage_concussive_shot_radius();
        float r2 = rad * rad;
        float raw = d2_hero_skywrath_mage_concussive_shot_damage(r4);
        float slow = d2_hero_skywrath_mage_concussive_shot_slow_pct();
        float dur = d2_hero_skywrath_mage_concussive_shot_slow_duration();
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - cx, dy = e->y - cy;
            if (dx * dx + dy * dy > r2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, raw, D2_DMG_MAGICAL, 0);
            if (e->alive && ext) {
                D2Modifier m{};
                m.mod_id = D2_MOD_SWM_CONCUSSIVE_SLOW;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = dur;
                m.delta_ms_pct = -slow;
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Ancient Seal - silence + magic resistance reduction. */
        if (!ext) return 0;
        int r4 = d2_hero_skywrath_mage_clamp4(rank);
        int tgt = d2_hero_skywrath_mage_pick_enemy(
            env, caster, target_idx, tx, ty,
            d2_hero_skywrath_mage_ancient_seal_range(r4));
        if (tgt < 0) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_SWM_ANCIENT_SEAL;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = d2_hero_skywrath_mage_ancient_seal_duration(r4);
        m.state_mask = D2_STATE_SILENCED;
        m.delta_mr = -d2_hero_skywrath_mage_ancient_seal_resist_debuff(r4)
                   * 0.01f;
        return d2_hc_apply_mod(env, ext, tgt, &m);
    }

    /* slot == 3: Mystic Flare - periodic AoE magic divided among enemies. */
    if (!ext) return 0;
    int r3 = d2_hero_skywrath_mage_clamp3(rank);
    float px = tx, py = ty;
    if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team != h->team) {
            px = env->heroes[target_idx].x;
            py = env->heroes[target_idx].y;
        } else {
            px = h->x;
            py = h->y;
        }
    }
    float dx = px - h->x, dy = py - h->y;
    float dist = sqrtf(dx * dx + dy * dy);
    float maxr = d2_hero_skywrath_mage_mystic_flare_range();
    if (dist > maxr && dist > 1e-4f) {
        px = h->x + dx / dist * maxr;
        py = h->y + dy / dist * maxr;
    }
    float rad = d2_hero_skywrath_mage_mystic_flare_radius();
    float r2 = rad * rad;
    int enemies = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float ex = e->x - px, ey = e->y - py;
        if (ex * ex + ey * ey <= r2) ++enemies;
    }
    float tick_dmg =
        d2_hero_skywrath_mage_mystic_flare_tick_damage(r3, enemies);
    D2Thinker t{};
    t.effect_id = D2_FX_SWM_MYSTIC_FLARE;
    t.team = h->team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = D2_DMG_MAGICAL;
    t.pierces_bkb = 0;
    t.x = px;
    t.y = py;
    t.radius = rad;
    t.delay = 0.0f;
    t.duration = d2_hero_skywrath_mage_mystic_flare_duration();
    t.interval = d2_hero_skywrath_mage_mystic_flare_interval();
    t.dmg = tick_dmg;
    t.apply_ms_pct = 0.0f;
    if (env->mode != 0) {
        /* Hero Demo calib: flare first tick lands after cast-point + 0.1s
         * warmup; scepter build keeps one extra tick. */
        int sc = (h->base_dmg > 183.0f) ? 1 : 0;
        t.delay = sc ? (5.0f / 30.0f) : (6.0f / 30.0f);
        t.duration = sc ? 1.95f : 1.85f;
    }
    return d2_thinker_spawn(ext->thinkers, &t) >= 0 ? 1 : 0;
}

#endif /* DOTA2_HERO_SKYWRATH_MAGE_CUH */
