#ifndef DOTA2_HERO_PHOENIX_CUH
#define DOTA2_HERO_PHOENIX_CUH

#include "hero_common.cuh"

/*
 * Phoenix (npc_dota_hero_phoenix, hero_id = 110) - clean-room Patch 7.42 kit:
 *   Q Icarus Dive: arc dash up to 1100/1200/1300/1400u, costs 15% current HP,
 *       leaves a 200u burn line: 20/40/60/80 magical per second for 4s
 *       (0.2s ticks) and -10/15/20/25% movement slow, 0.2s cast point,
 *       40/35/30/25s CD, no mana.
 *   W Fire Spirits: point AoE (200u, 1400 cast range) magical DoT of
 *       20/40/60/80 per second for 4s (0.2s ticks) and -65/90/115/140
 *       attack speed for 4s, 50/40/30/20s CD, 100 mana.
 *   E Sun Ray: 6s periodic pure max-HP% damage D2Thinker (130u beam radius,
 *       1200 cast range, 20/25/30/35 base + 1.5/3/4.5/6% target max HP
 *       per second, 0.2s ticks) plus ally HoT (7/10/13/16 base +
 *       0.4/0.8/1.2/1.6% max HP per second), 30s CD, 90/105/120/135 mana.
 *   R Supernova: 6s invulnerable D2Thinker (1200u radius) dealing
 *       50/80/110 magical per second (0.2s ticks), on end stuns enemies
 *       1.8/2.1/2.4s (BKB-piercing) and refreshes Phoenix HP/MP;
 *       120s CD, 150/200/250 mana, 450 cast range.
 */

#define D2_MOD_PHOENIX_ICARUS_BURN       11001u
#define D2_MOD_PHOENIX_FIRE_SPIRIT       11002u
#define D2_MOD_PHOENIX_SUN_RAY           11003u
#define D2_MOD_PHOENIX_SUN_RAY_HEAL      11004u
#define D2_MOD_PHOENIX_SUPERNOVA         11005u
#define D2_MOD_PHOENIX_SUPERNOVA_STUN    11006u
#define D2_FX_PHOENIX_FIRE_SPIRITS       11011u
#define D2_FX_PHOENIX_SUN_RAY            11012u
#define D2_FX_PHOENIX_SUPERNOVA          11013u

DOTA_HD int d2_hero_phoenix_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_phoenix_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_phoenix_icarus_dive_damage(int rank) {
    static const float v[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
    return v[d2_hero_phoenix_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_phoenix_icarus_dive_dash_length(int rank) {
    static const float v[4] = { 1100.0f, 1200.0f, 1300.0f, 1400.0f };
    return v[d2_hero_phoenix_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_phoenix_icarus_dive_slow_pct(int rank) {
    static const float v[4] = { 10.0f, 15.0f, 20.0f, 25.0f };
    return v[d2_hero_phoenix_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_phoenix_icarus_dive_duration(void) {
    return 4.0f;
}

DOTA_HD float d2_hero_phoenix_icarus_dive_tick_interval(void) {
    return 0.2f;
}

DOTA_HD float d2_hero_phoenix_icarus_dive_radius(void) {
    return 200.0f;
}

DOTA_HD float d2_hero_phoenix_icarus_dive_hp_cost_pct(void) {
    return 15.0f;
}

DOTA_HD float d2_hero_phoenix_fire_spirits_damage(int rank) {
    static const float v[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
    return v[d2_hero_phoenix_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_phoenix_fire_spirits_attack_slow(int rank) {
    static const float v[4] = { 65.0f, 90.0f, 115.0f, 140.0f };
    return v[d2_hero_phoenix_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_phoenix_fire_spirits_duration(void) {
    return 4.0f;
}

DOTA_HD float d2_hero_phoenix_fire_spirits_tick_interval(void) {
    return 0.2f;
}

DOTA_HD float d2_hero_phoenix_fire_spirits_radius(void) {
    return 200.0f;
}

DOTA_HD float d2_hero_phoenix_fire_spirits_cast_range(void) {
    return 1400.0f;
}

DOTA_HD int d2_hero_phoenix_fire_spirits_count(void) {
    return 5;
}

DOTA_HD float d2_hero_phoenix_sun_ray_base_damage(int rank) {
    static const float v[4] = { 20.0f, 25.0f, 30.0f, 35.0f };
    return v[d2_hero_phoenix_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_phoenix_sun_ray_hp_damage_pct(int rank) {
    static const float v[4] = { 1.5f, 3.0f, 4.5f, 6.0f };
    return v[d2_hero_phoenix_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_phoenix_sun_ray_base_heal(int rank) {
    static const float v[4] = { 7.0f, 10.0f, 13.0f, 16.0f };
    return v[d2_hero_phoenix_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_phoenix_sun_ray_hp_heal_pct(int rank) {
    static const float v[4] = { 0.4f, 0.8f, 1.2f, 1.6f };
    return v[d2_hero_phoenix_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_phoenix_sun_ray_duration(void) {
    return 6.0f;
}

DOTA_HD float d2_hero_phoenix_sun_ray_tick_interval(void) {
    return 0.2f;
}

DOTA_HD float d2_hero_phoenix_sun_ray_radius(void) {
    return 130.0f;
}

DOTA_HD float d2_hero_phoenix_sun_ray_cast_range(void) {
    return 1200.0f;
}

DOTA_HD float d2_hero_phoenix_sun_ray_damage_per_second(int rank,
                                                       float target_max_hp) {
    if (target_max_hp < 0.0f) target_max_hp = 0.0f;
    return d2_hero_phoenix_sun_ray_base_damage(rank) +
           target_max_hp * d2_hero_phoenix_sun_ray_hp_damage_pct(rank) * 0.01f;
}

DOTA_HD float d2_hero_phoenix_sun_ray_heal_per_second(int rank,
                                                     float target_max_hp) {
    if (target_max_hp < 0.0f) target_max_hp = 0.0f;
    return d2_hero_phoenix_sun_ray_base_heal(rank) +
           target_max_hp * d2_hero_phoenix_sun_ray_hp_heal_pct(rank) * 0.01f;
}

DOTA_HD float d2_hero_phoenix_supernova_dps(int rank) {
    static const float v[3] = { 50.0f, 80.0f, 110.0f };
    return v[d2_hero_phoenix_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_phoenix_supernova_stun(int rank) {
    static const float v[3] = { 1.8f, 2.1f, 2.4f };
    return v[d2_hero_phoenix_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_phoenix_supernova_duration(void) {
    return 6.0f;
}

DOTA_HD float d2_hero_phoenix_supernova_tick_interval(void) {
    return 0.2f;
}

DOTA_HD float d2_hero_phoenix_supernova_radius(void) {
    return 1200.0f;
}

DOTA_HD float d2_hero_phoenix_supernova_cast_range(void) {
    return 450.0f;
}

/* End of Supernova: full HP/MP refresh and removal of the hiding state. */
DOTA_HD int d2_hero_phoenix_supernova_end(D2EnvState *env,
                                         D2HeroExtState *ext, int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (ext) {
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            D2Modifier *m = &ext->mods[caster].mods[i];
            if (m->active && m->mod_id == D2_MOD_PHOENIX_SUPERNOVA) {
                m->active = 0;
            }
        }
    }
    h->alive = 1;
    h->hp = h->max_hp;
    h->mp = h->max_mp;
    h->stun_timer = 0.0f;
    h->silence_timer = 0.0f;
    h->slow_timer = 0.0f;
    h->slow_pct = 0.0f;
    return 1;
}

DOTA_HD int d2_hero_phoenix_cast(D2EnvState *env, D2HeroExtState *ext,
                                 const D2MapData *map, int caster,
                                 int slot, float tx, float ty, int target_idx) {
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r4 = d2_hero_phoenix_clamp4(rank);
    int r3 = d2_hero_phoenix_clamp3(rank);

    if (slot == 0) {
        /* Q Icarus Dive: 15% current HP cost, line burn + slow, arc dash. */
        float sx = h->x, sy = h->y;
        float ax = tx, ay = ty;
        if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f &&
            target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            ax = env->heroes[target_idx].x;
            ay = env->heroes[target_idx].y;
        }
        float dx = ax - sx, dy = ay - sy;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist < 1e-4f) {
            dx = cosf(h->yaw);
            dy = sinf(h->yaw);
            dist = 1.0f;
        }
        float max_len = d2_hero_phoenix_icarus_dive_dash_length(r4);
        float nx = sx + (dx / dist) * (dist <= max_len ? dist : max_len);
        float ny = sy + (dy / dist) * (dist <= max_len ? dist : max_len);

        float cost = h->hp * d2_hero_phoenix_icarus_dive_hp_cost_pct() * 0.01f;
        h->hp -= cost;
        if (h->hp < 1.0f) h->hp = 1.0f;

        float vx = nx - sx, vy = ny - sy;
        float len2 = vx * vx + vy * vy;
        float rad = d2_hero_phoenix_icarus_dive_radius();
        float rad2 = rad * rad;
        float interval = d2_hero_phoenix_icarus_dive_tick_interval();
        float dur = d2_hero_phoenix_icarus_dive_duration();
        float dps = d2_hero_phoenix_icarus_dive_damage(r4);
        float slow = d2_hero_phoenix_icarus_dive_slow_pct(r4) * 0.01f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                e->team == h->team) continue;
            float tpara = 0.0f;
            if (len2 > 1e-4f) {
                tpara = ((e->x - sx) * vx + (e->y - sy) * vy) / len2;
                if (tpara < 0.0f) tpara = 0.0f;
                if (tpara > 1.0f) tpara = 1.0f;
            }
            float px = sx + vx * tpara;
            float py = sy + vy * tpara;
            float ddx = e->x - px, ddy = e->y - py;
            if (ddx * ddx + ddy * ddy > rad2) continue;
            D2Modifier burn{};
            burn.mod_id = D2_MOD_PHOENIX_ICARUS_BURN;
            burn.caster_slot = (int8_t)caster;
            burn.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            burn.duration = dur;
            burn.tick_interval = interval;
            burn.dot_dmg = dps * interval;
            burn.dot_dmg_type = D2_DMG_MAGICAL;
            burn.delta_ms_pct = -slow;
            d2_hc_apply_mod(env, ext, i, &burn);
        }
        d2_hc_blink_to(env, map, caster, nx, ny, max_len);
        return 1;
    }

    if (slot == 1) {
        /* W Fire Spirits: point AoE magical DoT + heavy attack speed slow. */
        float cx = tx, cy = ty;
        if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f &&
            target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            cx = env->heroes[target_idx].x;
            cy = env->heroes[target_idx].y;
        }
        float dx = cx - h->x, dy = cy - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        float range = d2_hero_phoenix_fire_spirits_cast_range();
        if (d > range && d > 1e-4f) {
            cx = h->x + (dx / d) * range;
            cy = h->y + (dy / d) * range;
        }
        float interval = d2_hero_phoenix_fire_spirits_tick_interval();
        float dur = d2_hero_phoenix_fire_spirits_duration();
        float dps = d2_hero_phoenix_fire_spirits_damage(r4);
        float as_slow = d2_hero_phoenix_fire_spirits_attack_slow(r4);
        float radius = d2_hero_phoenix_fire_spirits_radius();

        D2Thinker t{};
        t.effect_id = D2_FX_PHOENIX_FIRE_SPIRITS;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = cx;
        t.y = cy;
        t.radius = radius;
        t.delay = 0.0f;
        t.duration = dur;
        t.interval = interval;
        t.dmg = dps * interval;
        t.apply_mod_id = D2_MOD_PHOENIX_FIRE_SPIRIT;
        t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        t.apply_mod_dur = dur;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);

        float rad2 = radius * radius;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                e->team == h->team) continue;
            float ex = e->x - cx, ey = e->y - cy;
            if (ex * ex + ey * ey > rad2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_PHOENIX_FIRE_SPIRIT;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = dur;
            m.tick_interval = interval;
            m.dot_dmg = dps * interval;
            m.dot_dmg_type = D2_DMG_MAGICAL;
            m.delta_as = -as_slow;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }

    if (slot == 2) {
        /* E Sun Ray: focused pure max-HP% periodic damage + ally HoT. */
        float cx = tx, cy = ty;
        if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f &&
            target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            cx = env->heroes[target_idx].x;
            cy = env->heroes[target_idx].y;
        }
        float dx = cx - h->x, dy = cy - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        float range = d2_hero_phoenix_sun_ray_cast_range();
        if (d > range && d > 1e-4f) {
            cx = h->x + (dx / d) * range;
            cy = h->y + (dy / d) * range;
        }
        float radius = d2_hero_phoenix_sun_ray_radius();
        float rad2 = radius * radius;

        /* Pick primary enemy for max-HP scaling of the beam damage. */
        int primary = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster &&
            env->heroes[target_idx].alive && env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team != h->team) {
            primary = target_idx;
        } else {
            float best = 1e30f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                    e->team == h->team) continue;
                float ex = e->x - cx, ey = e->y - cy;
                float d2 = ex * ex + ey * ey;
                if (d2 < best) { best = d2; primary = i; }
            }
        }
        float target_max_hp = (primary >= 0) ? env->heroes[primary].max_hp : 0.0f;
        float interval = d2_hero_phoenix_sun_ray_tick_interval();
        float dur = d2_hero_phoenix_sun_ray_duration();
        float dps = d2_hero_phoenix_sun_ray_damage_per_second(r4, target_max_hp);

        D2Thinker t{};
        t.effect_id = D2_FX_PHOENIX_SUN_RAY;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_PURE;
        t.pierces_bkb = 1;
        t.x = cx;
        t.y = cy;
        t.radius = radius;
        t.delay = 0.0f;
        t.duration = dur;
        t.interval = interval;
        t.dmg = dps * interval;
        t.apply_mod_id = 0u;
        t.apply_mod_flags = 0u;
        t.apply_mod_dur = 0.0f;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);

        /* Phoenix is rooted/disarmed while channeling the ray. */
        D2Modifier ray{};
        ray.mod_id = D2_MOD_PHOENIX_SUN_RAY;
        ray.caster_slot = (int8_t)caster;
        ray.flags = 0u;
        ray.duration = dur;
        ray.state_mask = D2_STATE_ROOTED | D2_STATE_DISARMED;
        d2_hc_apply_mod(env, ext, caster, &ray);

        /* HoT to Phoenix and allies inside the beam radius. */
        float heal_interval = interval;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *a = &env->heroes[i];
            if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
            int in_beam = (i == caster) ? 1 : 0;
            float ax = a->x - cx, ay = a->y - cy;
            if (ax * ax + ay * ay <= rad2) in_beam = 1;
            if (!in_beam) continue;
            D2Modifier hot{};
            hot.mod_id = D2_MOD_PHOENIX_SUN_RAY_HEAL;
            hot.caster_slot = (int8_t)caster;
            hot.flags = 0u;
            hot.duration = dur;
            hot.tick_interval = heal_interval;
            hot.dot_dmg = -(d2_hero_phoenix_sun_ray_heal_per_second(r4, a->max_hp) *
                            heal_interval);
            hot.dot_dmg_type = D2_DMG_PURE;
            d2_hc_apply_mod(env, ext, i, &hot);
        }
        return 1;
    }

    /* slot == 3: Supernova - 6s invulnerable AoE D2Thinker + ending stun. */
    float interval = d2_hero_phoenix_supernova_tick_interval();
    float dur = d2_hero_phoenix_supernova_duration();
    float dps = d2_hero_phoenix_supernova_dps(r3);
    float stun = d2_hero_phoenix_supernova_stun(r3);

    D2Modifier hide{};
    hide.mod_id = D2_MOD_PHOENIX_SUPERNOVA;
    hide.caster_slot = (int8_t)caster;
    hide.flags = 0u;
    hide.duration = dur;
    hide.state_mask = D2_STATE_INVULN | D2_STATE_ROOTED | D2_STATE_DISARMED |
                      D2_STATE_SILENCED | D2_STATE_INVIS;
    d2_hc_apply_mod(env, ext, caster, &hide);

    D2Thinker t{};
    t.effect_id = D2_FX_PHOENIX_SUPERNOVA;
    t.team = h->team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = D2_DMG_MAGICAL;
    t.pierces_bkb = 0;
    t.x = h->x;
    t.y = h->y;
    t.radius = d2_hero_phoenix_supernova_radius();
    t.delay = 0.0f;
    t.duration = dur;
    t.interval = interval;
    t.dmg = dps * interval;
    t.apply_mod_id = D2_MOD_PHOENIX_SUPERNOVA_STUN;
    t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                                  D2_MOD_FLAG_PIERCES_BKB);
    t.apply_mod_dur = stun;
    t.apply_state_mask = D2_STATE_STUNNED;
    t.apply_ms_pct = 0.0f;
    if (ext) d2_thinker_spawn(ext->thinkers, &t);
    return 1;
}

#endif /* DOTA2_HERO_PHOENIX_CUH */
