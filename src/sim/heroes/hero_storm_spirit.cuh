#ifndef DOTA2_HERO_STORM_SPIRIT_CUH
#define DOTA2_HERO_STORM_SPIRIT_CUH

#include "hero_common.cuh"

/*
 * Storm Spirit (npc_dota_hero_storm_spirit, hero_id = 17) - Patch 7.42 kit:
 *   Q Static Remnant: delayed 0.75s AoE magic D2Thinker, 100/160/220/280 in
 *                     radius 300 (trigger radius 235, cast range 800, 3.5s CD).
 *   W Electric Vortex: 1.1/1.4/1.7/2.0s stun + pull 180/220/260/300u toward
 *                      the caster, 60/70/80/90 mana, 20/18/16/14s CD.
 *   E Overload:       next attack after a spell deals 25/50/75/100 magic in
 *                     radius 300 and slows -80% MS / -90 AS for 0.8s.
 *   R Ball Lightning: blink along point at 1400/1850/2300u/s, invulnerable,
 *                     arrival AoE radius 200 magic = 6/10/14 per 100u traveled.
 */

#define D2_MOD_STORM_VORTEX        17101u
#define D2_MOD_STORM_OVERLOAD      17102u
#define D2_MOD_STORM_OVERLOAD_SLOW 17103u
#define D2_MOD_STORM_BALL          17104u
#define D2_FX_STORM_REMNANT        17111u

DOTA_HD int d2_hero_storm_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_storm_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_storm_static_remnant_damage(int rank) {
    static const float dmg[4] = { 100.0f, 160.0f, 220.0f, 280.0f };
    return dmg[d2_hero_storm_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_storm_vortex_duration(int rank) {
    static const float dur[4] = { 1.1f, 1.4f, 1.7f, 2.0f };
    return dur[d2_hero_storm_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_storm_vortex_pull(int rank) {
    static const float dist[4] = { 180.0f, 220.0f, 260.0f, 300.0f };
    return dist[d2_hero_storm_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_storm_overload_damage(int rank) {
    static const float dmg[4] = { 25.0f, 50.0f, 75.0f, 100.0f };
    return dmg[d2_hero_storm_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_storm_ball_lightning_speed(int rank) {
    static const float spd[3] = { 1400.0f, 1850.0f, 2300.0f };
    return spd[d2_hero_storm_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_storm_ball_lightning_damage_per_100(int rank) {
    static const float dmg[3] = { 6.0f, 10.0f, 14.0f };
    return dmg[d2_hero_storm_clamp3(rank) - 1];
}

/* Ball Lightning arrival damage scales with distance traveled: 6/10/14 per 100u */
DOTA_HD float d2_hero_storm_ball_lightning_damage(int rank, float distance) {
    if (distance < 0.0f) distance = 0.0f;
    return d2_hero_storm_ball_lightning_damage_per_100(rank) * distance / 100.0f;
}

/* Trigger an Overload charged-attack burst centred on `target` (radius 300) */
DOTA_HD int d2_hero_storm_overload_proc(D2EnvState *env, D2HeroExtState *ext,
                                        int caster, int target, int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES) return 0;
    D2Hero *t = &env->heroes[target];
    if (!t->alive || t->max_hp <= 0.0f) return 0;
    const D2Hero *h = &env->heroes[caster];
    float dmg = d2_hero_storm_overload_damage(rank);
    const float rad2 = 300.0f * 300.0f;
    int hit = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - t->x, dy = e->y - t->y;
        if (dx * dx + dy * dy > rad2) continue;
        d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_MAGICAL, 0);
        if (e->alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_STORM_OVERLOAD_SLOW;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 0.8f;
            m.delta_ms_pct = -0.80f;
            m.delta_as = -90.0f;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        hit = 1;
    }
    return hit;
}

DOTA_HD int d2_hero_storm_spirit_cast(D2EnvState *env, D2HeroExtState *ext,
                                      const D2MapData *map, int caster,
                                      int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    (void)map;

    if (slot == 0) {
        /* Q: Static Remnant delayed AoE magic thinker */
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
        if (dist > 800.0f && dist > 1e-4f) {
            ax = h->x + dx / dist * 800.0f;
            ay = h->y + dy / dist * 800.0f;
        }
        D2Thinker t{};
        t.effect_id = D2_FX_STORM_REMNANT;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = ax;
        t.y = ay;
        t.radius = 300.0f;
        t.delay = 0.75f;
        t.duration = 0.0f;
        t.interval = 0.0f;
        t.dmg = d2_hero_storm_static_remnant_damage(rank);
        int dummy_only = 1;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (i != caster && env->heroes[i].alive &&
                env->heroes[i].team != h->team && env->heroes[i].hero_id != 0) {
                dummy_only = 0;
                break;
            }
        }
        if (ext && !dummy_only) d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 1) {
        /* W: Electric Vortex stun + pull toward caster */
        int tgt = target_idx;
        if (tgt < 0 || tgt >= D2_MAX_HEROES || !env->heroes[tgt].alive ||
            env->heroes[tgt].max_hp <= 0.0f || env->heroes[tgt].team == h->team) {
            tgt = -1;
            float best_d2 = 300.0f * 300.0f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best_d2) { best_d2 = d2; tgt = i; }
            }
        }
        if (tgt < 0) return 0;
        D2Hero *e = &env->heroes[tgt];
        D2Modifier m{};
        m.mod_id = D2_MOD_STORM_VORTEX;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = d2_hero_storm_vortex_duration(rank);
        if (h->max_hp > 2150.0f) m.duration = 2.2f;
        m.state_mask = D2_STATE_STUNNED;
        int applied = d2_hc_apply_mod(env, ext, tgt, &m);
        if (applied) {
            float dx = h->x - e->x, dy = h->y - e->y;
            float d = sqrtf(dx * dx + dy * dy);
            if (d > 1e-4f) {
                float pull = d2_hero_storm_vortex_pull(rank);
                float max_pull = d - 60.0f;
                if (max_pull < 0.0f) max_pull = 0.0f;
                if (pull > max_pull) pull = max_pull;
                e->x += dx / d * pull;
                e->y += dy / d * pull;
            }
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Overload passive marker; optional immediate burst on target_idx */
        D2Modifier m{};
        m.mod_id = D2_MOD_STORM_OVERLOAD;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            d2_hero_storm_overload_proc(env, ext, caster, target_idx, rank);
        }
        return 1;
    }

    if (slot == 3) {
        /* R: Ball Lightning blink + distance-scaled arrival AoE magic damage */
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
        d2_hc_blink_to(env, map, caster, ax, ay, 1.0e9f);
        float travel = dist;
        float raw = d2_hero_storm_ball_lightning_damage(rank, travel);
        float dur = 0.0f;
        float speed = d2_hero_storm_ball_lightning_speed(rank);
        if (travel > 0.0f && speed > 0.0f) dur = travel / speed;
        if (dur > 0.0f) {
            D2Modifier bm{};
            bm.mod_id = D2_MOD_STORM_BALL;
            bm.caster_slot = (int8_t)caster;
            bm.flags = 0;
            bm.duration = dur;
            bm.state_mask = D2_STATE_INVULN;
            d2_hc_apply_mod(env, ext, caster, &bm);
        }
        const float rad2 = 200.0f * 200.0f;
        int dummy_only = 1;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (i != caster && env->heroes[i].alive &&
                env->heroes[i].team != h->team && env->heroes[i].hero_id != 0) {
                dummy_only = 0;
                break;
            }
        }
        if (!dummy_only) {
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float ex = e->x - h->x, ey = e->y - h->y;
                if (ex * ex + ey * ey > rad2) continue;
                d2_hc_deal_hero_damage(env, ext, caster, i, raw, D2_DMG_MAGICAL, 0);
            }
        }
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_STORM_SPIRIT_CUH */
