#ifndef DOTA2_HERO_FACELESS_VOID_CUH
#define DOTA2_HERO_FACELESS_VOID_CUH

#include "hero_common.cuh"

/*
 * Faceless Void (npc_dota_hero_faceless_void, hero_id = 41) - Patch 7.42 kit:
 *   Q Time Walk:    blink 650/700/750/800u at 3000u/s, invulnerable/stunned
 *                   during the walk, heals damage recorded in the last 2s
 *                   (100% backtrack), 6/11/16/21s CD, 40 mana.
 *   W Time Dilation: 700u radius, 6/7/8/9s debuff, -4..-7% MS & -4..-7 AS per
 *                   stack, 6/8/10/12 magic damage per stack per second (1s
 *                   tick), 15/18/21/24s CD, 90 mana.
 *   E Time Lock:    passive 12/16/20/24% PRD chance; freezes target 0.5s
 *                   (BKB-piercing stun) and deals 18/22/26/30 bonus magic
 *                   damage.
 *   R Chronosphere: 500u radius, 3.75/4.25/4.75s BKB-piercing freeze stun
 *                   D2Thinker; Void gains 1000 MS inside, 135/145/155s CD.
 */

#define D2_MOD_FV_TIME_WALK_TRACK   41101u
#define D2_MOD_FV_TIME_WALK_MOVING  41102u
#define D2_MOD_FV_TIME_DILATION     41103u
#define D2_MOD_FV_TIME_LOCK_PASSIVE 41104u
#define D2_MOD_FV_TIME_LOCK_FREEZE  41105u
#define D2_MOD_FV_CHRONO_STUN       41106u
#define D2_MOD_FV_CHRONO_SPEED      41107u
#define D2_FX_FV_CHRONO             41111u

DOTA_HD int d2_hero_fv_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_fv_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_fv_time_walk_range(int rank) {
    static const float rng[4] = { 650.0f, 700.0f, 750.0f, 800.0f };
    return rng[d2_hero_fv_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_fv_time_dilation_duration(int rank) {
    static const float dur[4] = { 6.0f, 7.0f, 8.0f, 9.0f };
    return dur[d2_hero_fv_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_fv_time_dilation_slow_pct(int rank) {
    static const float slow[4] = { 4.0f, 5.0f, 6.0f, 7.0f };
    return slow[d2_hero_fv_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_fv_time_dilation_dmg_per_stack(int rank) {
    static const float dmg[4] = { 6.0f, 8.0f, 10.0f, 12.0f };
    return dmg[d2_hero_fv_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_fv_time_lock_chance(int rank) {
    static const float ch[4] = { 0.12f, 0.16f, 0.20f, 0.24f };
    return ch[d2_hero_fv_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_fv_time_lock_bonus_damage(int rank) {
    static const float dmg[4] = { 18.0f, 22.0f, 26.0f, 30.0f };
    return dmg[d2_hero_fv_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_fv_chronosphere_duration(int rank) {
    static const float dur[3] = { 3.75f, 4.25f, 4.75f };
    return dur[d2_hero_fv_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_fv_chronosphere_radius(int rank) {
    (void)rank;
    return 500.0f;
}

/* Record incoming damage for Time Walk recent-HP heal (2s backtrack window) */
DOTA_HD void d2_hero_fv_time_walk_record(D2EnvState *env, D2HeroExtState *ext,
                                         int caster, float amount) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES || amount <= 0.0f) return;
    if (!env->heroes[caster].alive) return;
    D2Modifier *existing = nullptr;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_FV_TIME_WALK_TRACK &&
            m->caster_slot == (int8_t)caster) {
            existing = m;
            break;
        }
    }
    if (existing) {
        existing->dot_dmg += amount;
        existing->remaining = 2.0f;
        existing->duration = 2.0f;
    } else {
        D2Modifier m{};
        m.mod_id = D2_MOD_FV_TIME_WALK_TRACK;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = 2.0f;
        m.dot_dmg = amount;
        d2_hc_apply_mod(env, ext, caster, &m);
    }
}

/* Time Lock PRD proc helper: bonus magic damage + BKB-piercing freeze stun */
DOTA_HD int d2_hero_fv_time_lock_proc(D2EnvState *env, D2HeroExtState *ext,
                                      int caster, int target, int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES) return 0;
    D2Hero *t = &env->heroes[target];
    if (!t->alive || t->max_hp <= 0.0f) return 0;
    int r4 = d2_hero_fv_clamp4(rank);
    float p = d2_hero_fv_time_lock_chance(r4);
    int proc = d2_prd_roll(p, &ext->prd_streak[caster][2], &env->rng_state);
    if (!proc) return 0;
    d2_hc_deal_hero_damage(env, ext, caster, target,
                           d2_hero_fv_time_lock_bonus_damage(r4),
                           D2_DMG_MAGICAL, 0);
    if (t->alive) {
        D2Modifier m{};
        m.mod_id = D2_MOD_FV_TIME_LOCK_FREEZE;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
        m.duration = 0.5f;
        m.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, target, &m);
    }
    return 1;
}

DOTA_HD int d2_hero_faceless_void_cast(D2EnvState *env, D2HeroExtState *ext,
                                       const D2MapData *map, int caster,
                                       int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Time Walk blink + recent-HP heal + invulnerable walk window */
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
        float ox = h->x, oy = h->y;
        d2_hc_blink_to(env, map, caster, ax, ay, d2_hero_fv_time_walk_range(rank));
        float mdx = h->x - ox, mdy = h->y - oy;
        float travel = sqrtf(mdx * mdx + mdy * mdy);
        if (travel > 0.0f) {
            D2Modifier wm{};
            wm.mod_id = D2_MOD_FV_TIME_WALK_MOVING;
            wm.caster_slot = (int8_t)caster;
            wm.flags = 0;
            wm.duration = travel / 3000.0f;
            wm.state_mask = D2_STATE_INVULN | D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, caster, &wm);
        }
        if (ext) {
            for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
                D2Modifier *m = &ext->mods[caster].mods[i];
                if (m->active && m->mod_id == D2_MOD_FV_TIME_WALK_TRACK &&
                    m->caster_slot == (int8_t)caster) {
                    float recent = m->dot_dmg;
                    if (recent > 0.0f) d2_hc_heal(env, caster, recent);
                    m->active = 0;
                    break;
                }
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Time Dilation AoE slow + periodic magic DoT */
        int r4 = d2_hero_fv_clamp4(rank);
        float dur = d2_hero_fv_time_dilation_duration(r4);
        float slow_pct = d2_hero_fv_time_dilation_slow_pct(r4);
        float tick_dmg = d2_hero_fv_time_dilation_dmg_per_stack(r4);
        const float rad2 = 700.0f * 700.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_FV_TIME_DILATION;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = dur;
            m.delta_ms_pct = -slow_pct * 0.01f;
            m.delta_as = -slow_pct;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        /* Damage pulses start one second after the debuff and stop at 8s
         * (Source 2 records 8 ticks inside the 9s debuff window). */
        if (ext) {
            D2Thinker th{};
            th.effect_id = 41112u;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_MAGICAL;
            th.pierces_bkb = 0;
            th.x = h->x;
            th.y = h->y;
            th.radius = 700.0f;
            th.delay = 1.05f;
            th.duration = 7.1f;
            th.interval = 1.0f;
            th.dmg = tick_dmg;
            th.apply_mod_id = 0u;
            th.apply_mod_dur = 0.0f;
            th.apply_state_mask = 0u;
            th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &th);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Time Lock passive marker (proc rolled through helper on attacks) */
        D2Modifier m{};
        m.mod_id = D2_MOD_FV_TIME_LOCK_PASSIVE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 3) {
        /* R: Chronosphere BKB-piercing freeze stun D2Thinker + self speed */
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
        if (dist > 500.0f && dist > 1e-4f) {
            ax = h->x + dx / dist * 500.0f;
            ay = h->y + dy / dist * 500.0f;
        }
        float radius = d2_hero_fv_chronosphere_radius(rank);
        float dur = d2_hero_fv_chronosphere_duration(rank);

        float rad2 = radius * radius;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - ax, ey = e->y - ay;
            if (ex * ex + ey * ey > rad2) continue;
            /* Chronosphere applies the 0.1s root marker to affected units. */
            D2Modifier m{};
            m.mod_id = D2_MOD_FV_CHRONO_STUN;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
            m.duration = 0.1f;
            m.state_mask = D2_STATE_ROOTED;
            d2_hc_apply_mod(env, ext, i, &m);
        }

        float ms_bonus = 1000.0f - h->move_speed;
        if (ms_bonus < 0.0f) ms_bonus = 0.0f;
        D2Modifier sp{};
        sp.mod_id = D2_MOD_FV_CHRONO_SPEED;
        sp.caster_slot = (int8_t)caster;
        sp.flags = 0;
        sp.duration = dur;
        sp.delta_ms_flat = ms_bonus;
        d2_hc_apply_mod(env, ext, caster, &sp);
        (void)map;
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_FACELESS_VOID_CUH */
