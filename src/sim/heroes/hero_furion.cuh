#ifndef DOTA2_HERO_FURION_CUH
#define DOTA2_HERO_FURION_CUH

#include "hero_common.cuh"

/*
 * Nature's Prophet / Furion (npc_dota_hero_furion, hero_id = 53) - Patch 7.42 kit:
 *   Q Sprout: target point 275u AoE, 70/140/210/280 magic, roots for
 *      2.5/3/3.5/4s, 625/700/775/850 range, 14/12/10/8s CD, 70/80/90/100 mana.
 *   W Teleportation: global point teleport, 3s cast point, 3s self barrier
 *      (100/150/200/250) and +10/15/20/25 damage buff,
 *      80/60/40/20s CD, 50/60/70/80 mana.
 *   E Force of Nature: 2/3/4/5 treants within 150/225/300/375u, 15/25/35/45
 *      treant damage, 425/450/475/500 HP, 50s duration, 750 range,
 *      45/40/35/30s CD, 85/90/95/100 mana.
 *   R Wrath of Nature: global multi-bounce 100/140/180 magic, +10% damage
 *      per bounce, up to 16 targets, 0.15s jump delay, 85s CD,
 *      130/160/190 mana.
 */

#define D2_MOD_FURION_SPROUT_ROOT      53001u
#define D2_MOD_FURION_TELEPORTATION    53002u
#define D2_MOD_FURION_FORCE_OF_NATURE  53003u
#define D2_MOD_FURION_WRATH_OF_NATURE  53004u
#define D2_FX_FURION_SPROUT            53010u
#define D2_FX_FURION_FORCE_OF_NATURE   53011u
#define D2_FX_FURION_WRATH_OF_NATURE   53012u

#define D2_MOD_FURION_SPROUT           D2_MOD_FURION_SPROUT_ROOT
#define D2_MOD_FURION_SPROUT_ROOT_MOD  D2_MOD_FURION_SPROUT_ROOT
#define D2_MOD_FURION_TELEPORT         D2_MOD_FURION_TELEPORTATION
#define D2_MOD_FURION_TELEPORT_BUFF    D2_MOD_FURION_TELEPORTATION
#define D2_MOD_FURION_NATURES_CALL     D2_MOD_FURION_FORCE_OF_NATURE
#define D2_MOD_NP_SPROUT_ROOT          D2_MOD_FURION_SPROUT_ROOT
#define D2_MOD_NP_TELEPORTATION        D2_MOD_FURION_TELEPORTATION
#define D2_MOD_NP_SPROUT               D2_MOD_FURION_SPROUT_ROOT
#define D2_MOD_NP_FORCE_OF_NATURE      D2_MOD_FURION_FORCE_OF_NATURE
#define D2_MOD_NP_WRATH_OF_NATURE      D2_MOD_FURION_WRATH_OF_NATURE
#define D2_FX_NP_SPROUT                D2_FX_FURION_SPROUT
#define D2_FX_NP_FORCE_OF_NATURE       D2_FX_FURION_FORCE_OF_NATURE
#define D2_FX_FURION_SPROUT_ROOT       D2_FX_FURION_SPROUT

DOTA_HD int d2_hero_furion_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_furion_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_furion_sprout_damage(int rank) {
    static const float dmg[4] = { 70.0f, 140.0f, 210.0f, 280.0f };
    return dmg[d2_hero_furion_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_furion_sprout_duration(int rank) {
    static const float dur[4] = { 2.5f, 3.0f, 3.5f, 4.0f };
    return dur[d2_hero_furion_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_furion_sprout_radius(int rank) {
    (void)rank;
    return 275.0f;
}

DOTA_HD float d2_hero_furion_sprout_range(int rank) {
    static const float range[4] = { 625.0f, 700.0f, 775.0f, 850.0f };
    return range[d2_hero_furion_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_furion_teleportation_barrier(int rank) {
    static const float barrier[4] = { 100.0f, 150.0f, 200.0f, 250.0f };
    return barrier[d2_hero_furion_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_furion_teleport_barrier(int rank) {
    return d2_hero_furion_teleportation_barrier(rank);
}

DOTA_HD float d2_hero_furion_teleportation_bonus_damage(int rank) {
    static const float bonus[4] = { 10.0f, 15.0f, 20.0f, 25.0f };
    return bonus[d2_hero_furion_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_furion_teleport_bonus_damage(int rank) {
    return d2_hero_furion_teleportation_bonus_damage(rank);
}

DOTA_HD float d2_hero_furion_teleportation_buff_duration(int rank) {
    (void)rank;
    return 3.0f;
}

DOTA_HD float d2_hero_furion_teleportation_cast_point(int rank) {
    (void)rank;
    return 3.0f;
}

DOTA_HD float d2_hero_furion_force_of_nature_treant_damage(int rank) {
    static const float dmg[4] = { 15.0f, 25.0f, 35.0f, 45.0f };
    return dmg[d2_hero_furion_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_furion_force_of_nature_treant_health(int rank) {
    static const float hp[4] = { 425.0f, 450.0f, 475.0f, 500.0f };
    return hp[d2_hero_furion_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_furion_force_of_nature_treant_max_health(int rank) {
    return d2_hero_furion_force_of_nature_treant_health(rank);
}

DOTA_HD int d2_hero_furion_force_of_nature_max_treants(int rank) {
    static const int n[4] = { 2, 3, 4, 5 };
    return n[d2_hero_furion_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_furion_force_of_nature_area(int rank) {
    static const float rad[4] = { 150.0f, 225.0f, 300.0f, 375.0f };
    return rad[d2_hero_furion_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_furion_force_of_nature_duration(int rank) {
    static const float dur[4] = { 50.0f, 50.0f, 50.0f, 50.0f };
    return dur[d2_hero_furion_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_furion_force_of_nature_treant_movespeed(int rank) {
    static const float ms[4] = { 300.0f, 315.0f, 330.0f, 345.0f };
    return ms[d2_hero_furion_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_furion_force_of_nature_treant_armor(int rank) {
    static const float armor[4] = { 1.0f, 2.0f, 3.0f, 4.0f };
    return armor[d2_hero_furion_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_furion_force_of_nature_bonus_hero_damage(int rank) {
    static const float bonus[4] = { 5.0f, 10.0f, 15.0f, 20.0f };
    return bonus[d2_hero_furion_clamp4(rank) - 1];
}

#define d2_hero_furion_natures_call_treant_damage d2_hero_furion_force_of_nature_treant_damage
#define d2_hero_furion_natures_call_max_treants d2_hero_furion_force_of_nature_max_treants
#define d2_hero_furion_natures_call_area d2_hero_furion_force_of_nature_area

DOTA_HD float d2_hero_furion_wrath_of_nature_base_damage(int rank) {
    static const float dmg[3] = { 100.0f, 140.0f, 180.0f };
    return dmg[d2_hero_furion_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_furion_wrath_of_nature_damage(int rank, int bounce) {
    if (bounce < 0) bounce = 0;
    float base = d2_hero_furion_wrath_of_nature_base_damage(rank);
    return base * (1.0f + 0.10f * (float)bounce);
}

DOTA_HD float d2_hero_furion_wrath_of_nature_bounce_damage(int rank, int bounce) {
    return d2_hero_furion_wrath_of_nature_damage(rank, bounce);
}

DOTA_HD float d2_hero_furion_wrath_of_nature_percent_add(void) {
    return 10.0f;
}

DOTA_HD int d2_hero_furion_wrath_of_nature_max_targets(void) {
    return 16;
}

DOTA_HD float d2_hero_furion_wrath_of_nature_jump_delay(void) {
    return 0.15f;
}

DOTA_HD int d2_hero_furion_cast(D2EnvState *env, D2HeroExtState *ext,
                                const D2MapData *map, int caster,
                                int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Sprout: roots and damages enemies in a 275u D2Thinker area. */
        int r4 = d2_hero_furion_clamp4(rank);
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x + cosf(h->yaw) * d2_hero_furion_sprout_range(r4);
                py = h->y + sinf(h->yaw) * d2_hero_furion_sprout_range(r4);
            }
        }
        if (ext) {
            D2Thinker t{};
            t.effect_id = D2_FX_FURION_SPROUT;
            t.team = h->team;
            t.caster_slot = (int8_t)caster;
            t.dmg_type = D2_DMG_MAGICAL;
            t.pierces_bkb = 0;
            t.x = px;
            t.y = py;
            t.radius = d2_hero_furion_sprout_radius(r4);
            t.delay = 0.0f;
            t.duration = d2_hero_furion_sprout_duration(r4);
            t.interval = 0.0f;
            t.dmg = d2_hero_furion_sprout_damage(r4);
            t.apply_mod_id = D2_MOD_FURION_SPROUT_ROOT;
            t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
            t.apply_mod_dur = d2_hero_furion_sprout_duration(r4);
            t.apply_state_mask = D2_STATE_ROOTED;
            t.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &t);
        }
        return 1;
    }

    if (slot == 1) {
        /* Teleportation: global point teleport with walkable snap + buff. */
        int r4 = d2_hero_furion_clamp4(rank);
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            }
        }
        const float lim = D2_MAP_HALF - 32.0f;
        if (px < -lim) px = -lim;
        if (px > lim) px = lim;
        if (py < -lim) py = -lim;
        if (py > lim) py = lim;
        if (map) {
            float nx = px, ny = py;
            if (d2_nav_find_nearest_walkable(map, px, py, &nx, &ny)) {
                px = nx;
                py = ny;
            }
            int cx = d2_nav_world_to_cell(px);
            int cy = d2_nav_world_to_cell(py);
            h->z = (float)map->elev_grid[cy * D2_NAV_SIZE + cx];
        }
        float dx = px - h->x, dy = py - h->y;
        if (dx * dx + dy * dy > 1e-6f) h->yaw = atan2f(dy, dx);
        h->x = px;
        h->y = py;
        if (ext) {
            D2Modifier m{};
            m.mod_id = D2_MOD_FURION_TELEPORTATION;
            m.caster_slot = (int8_t)caster;
            m.flags = 0u;
            m.duration = d2_hero_furion_teleportation_buff_duration(r4);
            m.dot_dmg = -d2_hero_furion_teleportation_barrier(r4);
            m.delta_dmg = d2_hero_furion_teleportation_bonus_damage(r4);
            d2_hc_apply_mod(env, ext, caster, &m);
        }
        return 1;
    }

    if (slot == 2) {
        /* Force of Nature: treant pack D2Thinker + AoE helper stats. */
        int r4 = d2_hero_furion_clamp4(rank);
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x;
                py = h->y;
            }
        }
        if (ext) {
            D2Thinker t{};
            t.effect_id = D2_FX_FURION_FORCE_OF_NATURE;
            t.team = h->team;
            t.caster_slot = (int8_t)caster;
            t.dmg_type = D2_DMG_PHYSICAL;
            t.pierces_bkb = 0;
            t.x = px;
            t.y = py;
            t.radius = d2_hero_furion_force_of_nature_area(r4);
            t.delay = 0.0f;
            t.duration = d2_hero_furion_force_of_nature_duration(r4);
            t.interval = 1.0f;
            t.dmg = d2_hero_furion_force_of_nature_treant_damage(r4);
            t.apply_mod_id = 0u;
            t.apply_mod_flags = 0u;
            t.apply_mod_dur = 0.0f;
            t.apply_state_mask = 0u;
            t.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &t);

            D2Modifier mark{};
            mark.mod_id = D2_MOD_FURION_FORCE_OF_NATURE;
            mark.caster_slot = (int8_t)caster;
            mark.flags = 0u;
            mark.duration = d2_hero_furion_force_of_nature_duration(r4);
            mark.stacks = (uint8_t)r4;
            mark.max_stacks = 5;
            d2_hc_apply_mod(env, ext, caster, &mark);
        }
        return 1;
    }

    /* slot == 3: Wrath of Nature - global multi-bounce scaling magic nuke. */
    int r3 = d2_hero_furion_clamp3(rank);
    float ax = tx, ay = ty;
    if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive) {
            ax = env->heroes[target_idx].x;
            ay = env->heroes[target_idx].y;
        } else {
            ax = h->x;
            ay = h->y;
        }
    }
    int order[D2_MAX_HEROES];
    float od2[D2_MAX_HEROES];
    int n = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == caster) continue;
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - ax, dy = e->y - ay;
        float d2 = dx * dx + dy * dy;
        int pos = n;
        while (pos > 0 && od2[pos - 1] > d2) {
            od2[pos] = od2[pos - 1];
            order[pos] = order[pos - 1];
            --pos;
        }
        order[pos] = i;
        od2[pos] = d2;
        ++n;
    }
    int max_targets = d2_hero_furion_wrath_of_nature_max_targets();
    if (n > max_targets) n = max_targets;
    for (int k = 0; k < n; ++k) {
        float raw = d2_hero_furion_wrath_of_nature_damage(r3, k);
        d2_hc_deal_hero_damage(env, ext, caster, order[k], raw,
                               D2_DMG_MAGICAL, 0);
    }
    return 1;
}

DOTA_HD int d2_hero_natures_prophet_cast(D2EnvState *env, D2HeroExtState *ext,
                                         const D2MapData *map, int caster,
                                         int slot, float tx, float ty,
                                         int target_idx) {
    return d2_hero_furion_cast(env, ext, map, caster, slot, tx, ty, target_idx);
}

#endif /* DOTA2_HERO_FURION_CUH */
