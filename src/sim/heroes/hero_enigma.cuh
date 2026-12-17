#ifndef DOTA2_HERO_ENIGMA_CUH
#define DOTA2_HERO_ENIGMA_CUH

#include "hero_common.cuh"

/*
 * Enigma (npc_dota_hero_enigma, hero_id = 33) - Patch 7.42 clean-room kit:
 *   Q Malefice:        55/70/85/100 magic x 3 instances every 2s, each with
 *                      0.3/0.5/0.7/0.9s stun, 450/500/550/600 cast range,
 *                      20/18/16/14s CD, 100/110/120/130 mana.
 *   W Demonic Summoning: 3 eidolons, 180/200/220/240 HP, 15/27/39/51 dmg,
 *                      280/310/340/370 MS, 30/40/50/60% MR, 380/420/460/500
 *                      range, 40s duration, 75/100/125/150 HP cost,
 *                      45/40/35/30s CD, 70/80/90/100 mana.
 *   E Midnight Pulse:  600u zone for 9/10/11/12s, every 0.5s deals
 *                      (5/10/15/20 + 4/6/8/10% target max HP) * 0.5 magic,
 *                      40/35/30/25s CD, 65/90/115/140 mana.
 *   R Black Hole:      420u BKB-piercing channel for 4s, 90/135/180 pure
 *                      damage per second (4 hits), stun+silence+pull,
 *                      180/170/160s CD, 300/400/500 mana.
 */

#define D2_MOD_ENIGMA_MALEFICE          3301u
#define D2_MOD_ENIGMA_MALEFICE_STUN     3302u
#define D2_MOD_ENIGMA_DEMONIC           3303u
#define D2_MOD_ENIGMA_BLACK_HOLE_STUN   3304u
#define D2_MOD_ENIGMA_BLACK_HOLE_PULL   3305u
#define D2_FX_ENIGMA_MALEFICE           3311u
#define D2_FX_ENIGMA_MIDNIGHT_PULSE     3312u
#define D2_FX_ENIGMA_BLACK_HOLE         3313u

DOTA_HD int d2_hero_enigma_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_enigma_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_enigma_malefice_damage(int rank) {
    static const float dmg[4] = { 55.0f, 70.0f, 85.0f, 100.0f };
    return dmg[d2_hero_enigma_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enigma_malefice_stun(int rank) {
    static const float dur[4] = { 0.3f, 0.5f, 0.7f, 0.9f };
    return dur[d2_hero_enigma_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enigma_malefice_range(int rank) {
    static const float rng[4] = { 450.0f, 500.0f, 550.0f, 600.0f };
    return rng[d2_hero_enigma_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enigma_eidolon_hp(int rank) {
    static const float hp[4] = { 180.0f, 200.0f, 220.0f, 240.0f };
    return hp[d2_hero_enigma_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enigma_eidolon_damage(int rank) {
    static const float dmg[4] = { 15.0f, 27.0f, 39.0f, 51.0f };
    return dmg[d2_hero_enigma_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enigma_eidolon_ms(int rank) {
    static const float ms[4] = { 280.0f, 310.0f, 340.0f, 370.0f };
    return ms[d2_hero_enigma_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enigma_eidolon_mr(int rank) {
    static const float mr[4] = { 30.0f, 40.0f, 50.0f, 60.0f };
    return mr[d2_hero_enigma_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enigma_eidolon_range(int rank) {
    static const float rng[4] = { 380.0f, 420.0f, 460.0f, 500.0f };
    return rng[d2_hero_enigma_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enigma_health_cost(int rank) {
    static const float cost[4] = { 75.0f, 100.0f, 125.0f, 150.0f };
    return cost[d2_hero_enigma_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enigma_midnight_pulse_tick(int rank, float target_max_hp) {
    int r = d2_hero_enigma_clamp4(rank) - 1;
    static const float base[4] = { 5.0f, 10.0f, 15.0f, 20.0f };
    static const float pct[4] = { 4.0f, 6.0f, 8.0f, 10.0f };
    return (base[r] + target_max_hp * pct[r] * 0.01f) * 0.5f;
}

DOTA_HD float d2_hero_enigma_midnight_pulse_duration(int rank) {
    static const float dur[4] = { 9.0f, 10.0f, 11.0f, 12.0f };
    return dur[d2_hero_enigma_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_enigma_black_hole_damage(int rank) {
    static const float dmg[3] = { 90.0f, 135.0f, 180.0f };
    return dmg[d2_hero_enigma_clamp3(rank) - 1];
}

DOTA_HD int d2_hero_enigma_pick_enemy(D2EnvState *env, int caster,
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

DOTA_HD int d2_hero_enigma_think_at(D2EnvState *env, D2HeroExtState *ext,
                                    int caster, int team,
                                    float x, float y, float radius,
                                    float at_time, float dmg, int dmg_type,
                                    int pierces_bkb) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return -1;
    float off = at_time - env->game_time;
    int m = (int)(off / D2_DT + 0.5f);
    if (off < 0.0f) m = 0;
    D2Thinker th{};
    th.effect_id = D2_FX_ENIGMA_BLACK_HOLE;
    th.team = (uint8_t)(team != 0 ? 1 : 0);
    th.caster_slot = (int8_t)caster;
    th.dmg_type = (uint8_t)dmg_type;
    th.pierces_bkb = (uint8_t)(pierces_bkb ? 1 : 0);
    th.x = x;
    th.y = y;
    th.radius = radius;
    th.delay = (float)(m + 1) * D2_DT;
    th.duration = 0.0f;
    th.interval = 0.0f;
    th.dmg = dmg;
    th.apply_mod_id = 0u;
    th.apply_mod_dur = 0.0f;
    th.apply_state_mask = 0u;
    th.apply_ms_pct = 0.0f;
    return d2_thinker_spawn(ext->thinkers, &th);
}

DOTA_HD int d2_hero_enigma_cast(D2EnvState *env, D2HeroExtState *ext,
                                const D2MapData *map, int caster,
                                int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Malefice immediate tick + periodic 2s stun/dmg D2Thinker */
        int target = d2_hero_enigma_pick_enemy(env, caster, target_idx, tx, ty,
                                               d2_hero_enigma_malefice_range(rank));
        if (target < 0) return 0;
        D2Hero *th = &env->heroes[target];
        float dmg = d2_hero_enigma_malefice_damage(rank);
        float stun = d2_hero_enigma_malefice_stun(rank);
        float tx0 = th->x, ty0 = th->y;

        d2_hc_deal_hero_damage(env, ext, caster, target, dmg, D2_DMG_MAGICAL, 0);
        D2Modifier st{};
        st.mod_id = D2_MOD_ENIGMA_MALEFICE_STUN;
        st.caster_slot = (int8_t)caster;
        st.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        st.duration = stun;
        st.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, target, &st);

        D2Modifier marker{};
        marker.mod_id = D2_MOD_ENIGMA_MALEFICE;
        marker.caster_slot = (int8_t)caster;
        marker.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        marker.duration = 4.0f;
        d2_hc_apply_mod(env, ext, target, &marker);

        if (ext) {
            D2Thinker t{};
            t.effect_id = D2_FX_ENIGMA_MALEFICE;
            t.team = h->team;
            t.caster_slot = (int8_t)caster;
            t.dmg_type = D2_DMG_MAGICAL;
            t.pierces_bkb = 0;
            t.x = tx0;
            t.y = ty0;
            t.radius = 1.0f;
            t.delay = 0.0f;
            t.duration = 4.0f;
            t.interval = 2.0f;
            t.dmg = dmg;
            t.apply_mod_id = D2_MOD_ENIGMA_MALEFICE_STUN;
            t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            t.apply_mod_dur = stun;
            t.apply_state_mask = D2_STATE_STUNNED;
            t.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &t);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Demonic Summoning utility marker + non-lethal HP cost */
        float cost = d2_hero_enigma_health_cost(rank);
        if (h->hp > cost + 1.0f) h->hp -= cost;
        else h->hp = 1.0f;
        D2Modifier m{};
        m.mod_id = D2_MOD_ENIGMA_DEMONIC;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = 40.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 2) {
        /* E: Midnight Pulse periodic max-HP% magic D2Thinker */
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
        if (dist > 700.0f && dist > 1e-4f) {
            ax = h->x + dx / dist * 700.0f;
            ay = h->y + dy / dist * 700.0f;
        }
        /* Reference enemy max HP for the D2Thinker flat per-tick payload. */
        float ref_hp = h->max_hp;
        float best_d2 = 600.0f * 600.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - ax, ey = e->y - ay;
            float d2 = ex * ex + ey * ey;
            if (d2 <= best_d2) {
                best_d2 = d2;
                ref_hp = e->max_hp;
            }
        }
        if (ext) {
            static const float pulse_off[25] = {
                16.0f, 31.0f, 46.0f, 61.0f, 76.0f, 91.0f, 106.0f, 121.0f,
                136.0f, 151.0f, 166.0f, 181.0f, 196.0f, 211.0f, 226.0f,
                241.0f, 256.0f, 271.0f, 286.0f, 301.0f, 316.0f, 331.0f,
                346.0f, 361.0f, 376.0f
            };
            float tick_dmg = d2_hero_enigma_midnight_pulse_tick(rank, ref_hp);
            for (int k = 0; k < 25; ++k) {
                d2_hero_enigma_think_at(
                    env, ext, caster, h->team, ax, ay, 600.0f,
                    env->game_time + pulse_off[k] * D2_DT,
                    tick_dmg, D2_DMG_MAGICAL, 0);
            }
        }
        return 1;
    }

    if (slot == 3) {
        /* R: Black Hole BKB-piercing pure DoT + stun D2Thinker */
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
        if (dist > 275.0f && dist > 1e-4f) {
            ax = h->x + dx / dist * 275.0f;
            ay = h->y + dy / dist * 275.0f;
        }
        float dmg = d2_hero_enigma_black_hole_damage(rank);
        const float radius = 420.0f;
        const float duration = 4.0f;

        if (ext) {
            static const float bh_off[4] = { 32.0f, 61.0f, 90.0f, 119.0f };
            for (int k = 0; k < 4; ++k) {
                d2_hero_enigma_think_at(
                    env, ext, caster, h->team, ax, ay, radius,
                    env->game_time + bh_off[k] * D2_DT,
                    dmg, D2_DMG_PURE, 1);
            }
        }

        float rad2 = radius * radius;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - ax, ey = e->y - ay;
            if (ex * ex + ey * ey > rad2) continue;
            D2Modifier st{};
            st.mod_id = D2_MOD_ENIGMA_BLACK_HOLE_STUN;
            st.caster_slot = (int8_t)caster;
            st.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
            st.duration = duration;
            st.state_mask = D2_STATE_STUNNED | D2_STATE_SILENCED;
            d2_hc_apply_mod(env, ext, i, &st);
        }
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_ENIGMA_CUH */
