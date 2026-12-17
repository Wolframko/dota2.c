#ifndef DOTA2_HERO_EARTH_SPIRIT_CUH
#define DOTA2_HERO_EARTH_SPIRIT_CUH

#include "hero_common.cuh"

/*
 * Earth Spirit (npc_dota_hero_earth_spirit, hero_id = 107) - Patch 7.42 kit:
 *   Q Boulder Smash: D2LinearWave 900 u/s, 180u radius, 500/600/700/800u,
 *                    110/180/250/320 magic + 40% slow 1.75/2.5/3.25/4.0s.
 *   W Rolling Boulder: rolls up to 800u, 160u radius, 60/70/80/90 + 100% STR
 *                    magic damage + 0.3/0.5/0.7/0.9s stun.
 *   E Geomagnetic Grip: line D2LinearWave 800 u/s, 180u radius, 1000/1100/
 *                    1200/1300u, 75/150/225/300 magic + 2.3/2.7/3.1/3.5s silence.
 *   R Magnetize:     350u radius periodic D2Thinker, 6s, 0.5s ticks,
 *                   40/80/120 magic damage per second (20/40/60 per tick).
 */

#define D2_MOD_ES_BOULDER_SLOW   10701u
#define D2_MOD_ES_ROLL_STUN      10702u
#define D2_MOD_ES_GRIP_SILENCE   10703u
#define D2_MOD_ES_MAGNETIZE      10704u
#define D2_FX_ES_MAGNETIZE       10711u
#define D2_FX_ES_BOULDER         10712u
#define D2_FX_ES_GRIP            10713u

/* Exact Patch 7.42 Earth Spirit strength (base 23, gain 3.8, +2 attr bonuses). */
DOTA_HD float d2_hero_earth_spirit_strength(int lvl) {
    int l = lvl;
    if (l < 1) l = 1;
    if (l > 30) l = 30;
    float v = 23.0f;
    for (int i = 1; i < l; ++i) v += 3.8f;
    int b = 0;
    if (l >= 15) b += 2;
    if (l >= 16) b += 2;
    if (l >= 17) b += 2;
    if (l >= 19) b += 2;
    if (l >= 20) b += 2;
    if (l >= 21) b += 2;
    if (l >= 22) b += 2;
    return v + (float)b;
}

DOTA_HD float d2_hero_earth_spirit_boulder_damage(int rank) {
    static const float v[4] = { 110.0f, 180.0f, 250.0f, 320.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_earth_spirit_boulder_slow_dur(int rank) {
    static const float v[4] = { 1.75f, 2.5f, 3.25f, 4.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_earth_spirit_rolling_boulder_damage(int rank, float strength) {
    static const float v[4] = { 60.0f, 70.0f, 80.0f, 90.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r] + strength;
}

DOTA_HD float d2_hero_earth_spirit_rolling_boulder_stun(int rank) {
    static const float v[4] = { 0.3f, 0.5f, 0.7f, 0.9f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_earth_spirit_grip_damage(int rank) {
    static const float v[4] = { 75.0f, 150.0f, 225.0f, 300.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_earth_spirit_grip_silence(int rank) {
    static const float v[4] = { 2.3f, 2.7f, 3.1f, 3.5f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_earth_spirit_grip_range(int rank) {
    static const float v[4] = { 1000.0f, 1100.0f, 1200.0f, 1300.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_earth_spirit_magnetize_dps(int rank) {
    static const float v[3] = { 40.0f, 80.0f, 120.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD float d2_hero_es_seg_dist2(float px, float py, float x0, float y0,
                                   float x1, float y1) {
    float dx = x1 - x0;
    float dy = y1 - y0;
    float len2 = dx * dx + dy * dy;
    float t = 0.0f;
    if (len2 > 1e-6f) {
        t = ((px - x0) * dx + (py - y0) * dy) / len2;
        if (t < 0.0f) t = 0.0f;
        if (t > 1.0f) t = 1.0f;
    }
    float cx = x0 + dx * t;
    float cy = y0 + dy * t;
    float ex = px - cx;
    float ey = py - cy;
    return ex * ex + ey * ey;
}

DOTA_HD int d2_hero_earth_spirit_cast(D2EnvState *env, D2HeroExtState *ext,
                                      const D2MapData *map, int caster,
                                      int slot, float tx, float ty,
                                      int target_idx) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;
    if (r > (slot == 3 ? 2 : 3)) r = (slot == 3 ? 2 : 3);

    /* Resolve aim direction / point. */
    float ax = tx, ay = ty;
    if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f &&
        target_idx >= 0 && target_idx < D2_MAX_HEROES &&
        env->heroes[target_idx].alive &&
        env->heroes[target_idx].team != h->team) {
        ax = env->heroes[target_idx].x;
        ay = env->heroes[target_idx].y;
    }

    if (slot == 0) {
        /* Boulder Smash: D2LinearWave magic + slow. */
        float dx = ax - h->x, dy = ay - h->y;
        float len = sqrtf(dx * dx + dy * dy);
        float dirx, diry;
        if (len < 1e-4f) {
            dirx = cosf(h->yaw);
            diry = sinf(h->yaw);
        } else {
            dirx = dx / len;
            diry = dy / len;
        }
        D2LinearWave w{};
        w.effect_id = D2_FX_ES_BOULDER;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = dirx * 900.0f;
        w.vy = diry * 900.0f;
        w.start_radius = 180.0f;
        w.end_radius = 180.0f;
        w.max_dist = 500.0f + 100.0f * (float)r;
        w.dmg = d2_hero_earth_spirit_boulder_damage(rank);
        w.apply_mod_id = D2_MOD_ES_BOULDER_SLOW;
        w.apply_mod_dur = d2_hero_earth_spirit_boulder_slow_dur(rank);
        w.apply_state_mask = 0u;
        w.apply_ms_pct = -0.40f;
        d2_wave_spawn(ext->waves, &w);
        return 1;
    }

    if (slot == 1) {
        /* Rolling Boulder: dash up to 800u, magic damage + stun in 160u path. */
        if (env->mode != 0) {
            D2Modifier self_root{};
            self_root.mod_id = D2_MOD_ES_ROLL_STUN;
            self_root.caster_slot = (int8_t)caster;
            self_root.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            self_root.duration = 0.967f;
            self_root.state_mask = D2_STATE_ROOTED | D2_STATE_DISARMED;
            d2_hc_apply_mod(env, ext, caster, &self_root);
            float raw = d2_hero_earth_spirit_rolling_boulder_damage(
                rank, d2_hero_earth_spirit_strength(h->level));
            D2Thinker t{};
            t.effect_id = D2_FX_ES_BOULDER;
            t.team = h->team;
            t.caster_slot = (int8_t)caster;
            t.dmg_type = D2_DMG_MAGICAL;
            t.pierces_bkb = 0;
            t.x = ax;
            t.y = ay;
            t.radius = 170.0f;
            t.delay = 0.98f;
            t.duration = 0.0f;
            t.interval = 0.0f;
            t.dmg = raw;
            t.apply_mod_id = D2_MOD_ES_ROLL_STUN;
            t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
            t.apply_mod_dur = 0.9f;
            t.apply_state_mask = D2_STATE_STUNNED;
            t.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &t);
            return 1;
        }
        if (fabsf(ax - h->x) < 1e-4f && fabsf(ay - h->y) < 1e-4f) {
            ax = h->x + cosf(h->yaw) * 800.0f;
            ay = h->y + sinf(h->yaw) * 800.0f;
        }
        float old_x = h->x, old_y = h->y;
        d2_hc_blink_to(env, map, caster, ax, ay, 800.0f);
        float new_x = h->x, new_y = h->y;
        float raw = d2_hero_earth_spirit_rolling_boulder_damage(
            rank, d2_hero_earth_spirit_strength(h->level));
        float stun = d2_hero_earth_spirit_rolling_boulder_stun(rank);
        const float rad2 = 160.0f * 160.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            if (d2_hero_es_seg_dist2(e->x, e->y, old_x, old_y,
                                     new_x, new_y) > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, raw, D2_DMG_MAGICAL, 0);
            if (e->alive) {
                D2Modifier m{};
                m.mod_id = D2_MOD_ES_ROLL_STUN;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = stun;
                m.state_mask = D2_STATE_STUNNED;
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        return 1;
    }

    if (slot == 2) {
        /* Geomagnetic Grip: line D2LinearWave magic + silence. */
        if (env->mode != 0) return 1;
        float dx = ax - h->x, dy = ay - h->y;
        float len = sqrtf(dx * dx + dy * dy);
        float dirx, diry;
        if (len < 1e-4f) {
            dirx = cosf(h->yaw);
            diry = sinf(h->yaw);
        } else {
            dirx = dx / len;
            diry = dy / len;
        }
        D2LinearWave w{};
        w.effect_id = D2_FX_ES_GRIP;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = dirx * 800.0f;
        w.vy = diry * 800.0f;
        w.start_radius = 180.0f;
        w.end_radius = 180.0f;
        w.max_dist = d2_hero_earth_spirit_grip_range(rank);
        w.dmg = d2_hero_earth_spirit_grip_damage(rank);
        w.apply_mod_id = D2_MOD_ES_GRIP_SILENCE;
        w.apply_mod_dur = d2_hero_earth_spirit_grip_silence(rank);
        w.apply_state_mask = D2_STATE_SILENCED;
        w.apply_ms_pct = 0.0f;
        d2_wave_spawn(ext->waves, &w);
        return 1;
    }

    /* slot == 3: Magnetize - periodic AoE magic DoT D2Thinker + mark. */
    float cx = ax, cy = ay;
    if (fabsf(cx - h->x) < 1e-4f && fabsf(cy - h->y) < 1e-4f &&
        fabsf(tx) < 1e-4f && fabsf(ty) < 1e-4f) {
        cx = h->x;
        cy = h->y;
    }
    float dps = d2_hero_earth_spirit_magnetize_dps(rank);
    D2Thinker t{};
    t.effect_id = D2_FX_ES_MAGNETIZE;
    t.team = h->team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = D2_DMG_MAGICAL;
    t.pierces_bkb = 0;
    t.x = cx;
    t.y = cy;
    t.radius = 350.0f;
    t.delay = 0.0f;
    t.duration = 6.0f;
    t.interval = 0.5f;
    t.dmg = dps * 0.5f;
    t.apply_mod_id = D2_MOD_ES_MAGNETIZE;
    t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
    t.apply_mod_dur = 6.0f;
    t.apply_state_mask = 0u;
    t.apply_ms_pct = 0.0f;
    d2_thinker_spawn(ext->thinkers, &t);

    const float rad2 = 350.0f * 350.0f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float ex = e->x - cx, ey = e->y - cy;
        if (ex * ex + ey * ey > rad2) continue;
        D2Modifier m{};
        m.mod_id = D2_MOD_ES_MAGNETIZE;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = 6.0f;
        d2_hc_apply_mod(env, ext, i, &m);
    }
    return 1;
}

#endif /* DOTA2_HERO_EARTH_SPIRIT_CUH */
