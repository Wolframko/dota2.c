#ifndef DOTA2_HERO_DARK_SEER_CUH
#define DOTA2_HERO_DARK_SEER_CUH

#include "hero_common.cuh"

/*
 * Dark Seer (npc_dota_hero_dark_seer, hero_id = 55) - Patch 7.42 clean-room kit:
 *   Q Vacuum:        point AoE 325/400/475/550 radius, pulls enemies to the
 *                    centre, 0.3/0.4/0.5/0.6s stun, 70/130/190/250 magical,
 *                    450/500/550/600 cast range, 50/42/34/26s CD,
 *                    60/90/120/150 mana, 0.4s cast point.
 *   W Ion Shell:     275u periodic AoE around target/self for 20/22/24/26s,
 *                    30/50/70/90 magic per second in 0.2s ticks (6/10/14/18),
 *                    800 cast range, 9s CD, 100/110/120/130 mana.
 *   E Surge:         3/4/5/6s ally buff forcing speed to 550 (unslowable),
 *                    600 cast range, 24/19/14/9s CD, 50 mana, 0.4s cast point.
 *   R Wall of Replica: 1300u wall across caster-target line, 30s duration,
 *                    25/40/55 magic on crossing, -40% MS for 1s (BKB pierce),
 *                    1000 cast range, 100s CD, 125/250/375 mana, 0.2s cast.
 */

#define D2_MOD_DARK_SEER_VACUUM         5501u
#define D2_MOD_DARK_SEER_ION_SHELL      5502u
#define D2_MOD_DARK_SEER_SURGE          5503u
#define D2_MOD_DARK_SEER_WALL_SLOW      5504u
#define D2_MOD_DARK_SEER_WALL_REPLICA   5505u
#define D2_FX_DARK_SEER_ION_SHELL       5511u
#define D2_FX_DARK_SEER_WALL_REPLICA    5512u

DOTA_HD int d2_hero_dark_seer_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_dark_seer_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_dark_seer_vacuum_damage(int rank) {
    static const float dmg[4] = { 70.0f, 130.0f, 190.0f, 250.0f };
    return dmg[d2_hero_dark_seer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dark_seer_vacuum_radius(int rank) {
    static const float rad[4] = { 325.0f, 400.0f, 475.0f, 550.0f };
    return rad[d2_hero_dark_seer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dark_seer_vacuum_cast_range(int rank) {
    static const float rng[4] = { 450.0f, 500.0f, 550.0f, 600.0f };
    return rng[d2_hero_dark_seer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dark_seer_vacuum_stun(int rank) {
    static const float stun[4] = { 0.3f, 0.4f, 0.5f, 0.6f };
    return stun[d2_hero_dark_seer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dark_seer_ion_shell_dps(int rank) {
    static const float dps[4] = { 30.0f, 50.0f, 70.0f, 90.0f };
    return dps[d2_hero_dark_seer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dark_seer_ion_shell_duration(int rank) {
    static const float dur[4] = { 20.0f, 22.0f, 24.0f, 26.0f };
    return dur[d2_hero_dark_seer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dark_seer_ion_shell_tick_interval(void) {
    return 0.2f;
}

DOTA_HD float d2_hero_dark_seer_ion_shell_tick_damage(int rank) {
    return d2_hero_dark_seer_ion_shell_dps(rank) *
           d2_hero_dark_seer_ion_shell_tick_interval();
}

DOTA_HD float d2_hero_dark_seer_ion_shell_radius(void) {
    return 275.0f;
}

DOTA_HD float d2_hero_dark_seer_surge_duration(int rank) {
    static const float dur[4] = { 3.0f, 4.0f, 5.0f, 6.0f };
    return dur[d2_hero_dark_seer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dark_seer_surge_speed_boost(void) {
    return 550.0f;
}

DOTA_HD float d2_hero_dark_seer_wall_damage(int rank) {
    static const float dmg[3] = { 25.0f, 40.0f, 55.0f };
    return dmg[d2_hero_dark_seer_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_dark_seer_wall_slow_pct(int rank) {
    (void)rank;
    return 40.0f;
}

DOTA_HD float d2_hero_dark_seer_wall_slow_duration(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_dark_seer_wall_duration(int rank) {
    (void)rank;
    return 30.0f;
}

DOTA_HD float d2_hero_dark_seer_wall_width(int rank) {
    (void)rank;
    return 1300.0f;
}

DOTA_HD float d2_hero_dark_seer_wall_replica_outgoing_pct(int rank) {
    static const float out[3] = { -30.0f, -20.0f, -10.0f };
    return out[d2_hero_dark_seer_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_dark_seer_wall_replica_incoming_pct(int rank) {
    (void)rank;
    return 100.0f;
}

DOTA_HD float d2_hero_dark_seer_wall_replica_effectiveness_pct(int rank) {
    (void)rank;
    return 60.0f;
}

DOTA_HD int d2_hero_dark_seer_pick_enemy(D2EnvState *env, int caster,
                                         int target_idx, float tx, float ty,
                                         float max_range) {
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f &&
            cand->team != env->heroes[caster].team) {
            return target_idx;
        }
    }
    const D2Hero *h = &env->heroes[caster];
    int best = -1;
    float best_d2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f ||
            e->team == h->team) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

DOTA_HD int d2_hero_dark_seer_pick_ally(D2EnvState *env, int caster,
                                        int target_idx) {
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES) {
        D2Hero *a = &env->heroes[target_idx];
        if (a->alive && a->max_hp > 0.0f &&
            a->team == env->heroes[caster].team) {
            return target_idx;
        }
    }
    return caster;
}

DOTA_HD int d2_hero_dark_seer_cast(D2EnvState *env, D2HeroExtState *ext,
                                   const D2MapData *map, int caster,
                                   int slot, float tx, float ty,
                                   int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Vacuum - pull enemies to the point, short stun, magical nuke. */
        float dx = tx - h->x, dy = ty - h->y;
        if (dx * dx + dy * dy < 1e-6f) {
            int t = d2_hero_dark_seer_pick_enemy(env, caster, target_idx,
                                                 tx, ty, 1e30f);
            if (t >= 0) {
                dx = env->heroes[t].x - h->x;
                dy = env->heroes[t].y - h->y;
            } else {
                dx = cosf(h->yaw);
                dy = sinf(h->yaw);
            }
        }
        float max_rng = d2_hero_dark_seer_vacuum_cast_range(rank);
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > max_rng && dist > 1e-4f) {
            dx *= max_rng / dist;
            dy *= max_rng / dist;
            dist = max_rng;
        }
        float cx = h->x + dx;
        float cy = h->y + dy;
        float radius = d2_hero_dark_seer_vacuum_radius(rank);
        float stun = d2_hero_dark_seer_vacuum_stun(rank);
        float dmg = d2_hero_dark_seer_vacuum_damage(rank);
        float rad2 = radius * radius;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                e->team == h->team) continue;
            float ex = e->x - cx, ey = e->y - cy;
            if (ex * ex + ey * ey > rad2) continue;
            float ed = sqrtf(ex * ex + ey * ey);
            if (ed > 30.0f) {
                float k = 30.0f / ed;
                e->x = cx + ex * k;
                e->y = cy + ey * k;
            }
            D2Modifier m{};
            m.mod_id = D2_MOD_DARK_SEER_VACUUM;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = stun;
            m.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        if (ext) {
            D2Thinker th{};
            th.effect_id = 5513u;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_MAGICAL;
            th.pierces_bkb = 0;
            th.x = cx;
            th.y = cy;
            th.radius = radius;
            th.delay = 19.0f / 30.0f;
            th.duration = 0.0f;
            th.interval = 0.0f;
            th.dmg = dmg;
            th.apply_mod_id = 0u;
            th.apply_mod_dur = 0.0f;
            th.apply_state_mask = 0u;
            th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &th);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Ion Shell - periodic AoE magical burn around target/self. */
        int carrier = target_idx;
        if (carrier < 0 || carrier >= D2_MAX_HEROES ||
            !env->heroes[carrier].alive || env->heroes[carrier].max_hp <= 0.0f) {
            carrier = caster;
        }
        D2Hero *u = &env->heroes[carrier];
        float dur = d2_hero_dark_seer_ion_shell_duration(rank);
        D2Modifier m{};
        m.mod_id = D2_MOD_DARK_SEER_ION_SHELL;
        m.caster_slot = (int8_t)caster;
        m.flags = (u->team != h->team) ?
                  (D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE) : 0u;
        m.duration = dur;
        d2_hc_apply_mod(env, ext, carrier, &m);
        if (ext && u->team == h->team) {
            D2Thinker th{};
            th.effect_id = D2_FX_DARK_SEER_ION_SHELL;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_MAGICAL;
            th.pierces_bkb = 0;
            th.x = u->x;
            th.y = u->y;
            th.radius = d2_hero_dark_seer_ion_shell_radius();
            th.delay = 0.0f;
            th.duration = dur;
            th.interval = d2_hero_dark_seer_ion_shell_tick_interval();
            th.dmg = d2_hero_dark_seer_ion_shell_tick_damage(rank);
            th.apply_mod_id = 0u;
            th.apply_mod_flags = 0u;
            th.apply_mod_dur = 0.0f;
            th.apply_state_mask = 0u;
            th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &th);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Surge - ally speed forced to 550 (unslowable). */
        int target = d2_hero_dark_seer_pick_ally(env, caster, target_idx);
        D2Hero *a = &env->heroes[target];
        if (ext) d2_mod_dispel(&ext->mods[target], 1, 0);
        a->slow_timer = 0.0f;
        a->slow_pct = 0.0f;
        D2Modifier m{};
        m.mod_id = D2_MOD_DARK_SEER_SURGE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_dark_seer_surge_duration(rank);
        float delta = d2_hero_dark_seer_surge_speed_boost() - a->move_speed;
        m.delta_ms_flat = (delta > 0.0f) ? delta : 0.0f;
        d2_hc_apply_mod(env, ext, target, &m);
        return 1;
    }

    /* slot == 3: Wall of Replica - wall damage + slow + replica lifetime thinker. */
    float dx = tx - h->x, dy = ty - h->y;
    if (dx * dx + dy * dy < 1e-6f) {
        int t = d2_hero_dark_seer_pick_enemy(env, caster, target_idx, tx, ty,
                                             1000.0f);
        if (t >= 0) {
            dx = env->heroes[t].x - h->x;
            dy = env->heroes[t].y - h->y;
        } else {
            dx = cosf(h->yaw) * 500.0f;
            dy = sinf(h->yaw) * 500.0f;
        }
    }
    float dist = sqrtf(dx * dx + dy * dy);
    if (dist > 1000.0f && dist > 1e-4f) {
        dx *= 1000.0f / dist;
        dy *= 1000.0f / dist;
        dist = 1000.0f;
    }
    float cx = h->x + dx;
    float cy = h->y + dy;
    float inv = (dist > 1e-4f) ? (1.0f / dist) : 1.0f;
    float ux = dx * inv, uy = dy * inv;
    float half_len = d2_hero_dark_seer_wall_width(rank) * 0.5f;
    float half_thick = 75.0f;
    float dmg = d2_hero_dark_seer_wall_damage(rank);
    float slow_pct = d2_hero_dark_seer_wall_slow_pct(rank) * 0.01f;
    float slow_dur = d2_hero_dark_seer_wall_slow_duration(rank);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f ||
            e->team == h->team) continue;
        float ex = e->x - cx, ey = e->y - cy;
        float side = ex * ux + ey * uy;
        float along = ex * (-uy) + ey * ux;
        if (fabsf(side) > half_thick || fabsf(along) > half_len) continue;
        d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_MAGICAL, 1);
        if (e->alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_DARK_SEER_WALL_SLOW;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                      D2_MOD_FLAG_PIERCES_BKB;
            m.duration = slow_dur;
            m.delta_ms_pct = -slow_pct;
            d2_hc_apply_mod(env, ext, i, &m);
        }
    }
    D2Modifier replica{};
    replica.mod_id = D2_MOD_DARK_SEER_WALL_REPLICA;
    replica.caster_slot = (int8_t)caster;
    replica.flags = 0u;
    replica.duration = d2_hero_dark_seer_wall_duration(rank);
    d2_hc_apply_mod(env, ext, caster, &replica);
    if (ext) {
        D2Thinker th{};
        th.effect_id = D2_FX_DARK_SEER_WALL_REPLICA;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 1;
        th.x = cx;
        th.y = cy;
        th.radius = half_len;
        th.delay = 0.0f;
        th.duration = d2_hero_dark_seer_wall_duration(rank);
        th.interval = 1.0f;
        th.dmg = 0.0f;
        th.apply_mod_id = D2_MOD_DARK_SEER_WALL_SLOW;
        th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                       D2_MOD_FLAG_DISPELLABLE |
                                       D2_MOD_FLAG_PIERCES_BKB);
        th.apply_mod_dur = 0.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = -slow_pct;
        d2_thinker_spawn(ext->thinkers, &th);
    }
    return 1;
}

#endif /* DOTA2_HERO_DARK_SEER_CUH */
