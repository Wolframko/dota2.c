#ifndef DOTA2_HERO_KUNKKA_CUH
#define DOTA2_HERO_KUNKKA_CUH

#include "hero_common.cuh"

/*
 * Kunkka (npc_dota_hero_kunkka, hero_id = 23) - Patch 7.42 numeric kit:
 *   Q Torrent:    1.6s delay, 250u radius magic D2Thinker, 110/180/250/320
 *                 total over 8 ticks of 0.2s, 1.4s stun, -40% MS slow for
 *                 1/2/3/4s after the stun, 10/12/14/16s CD, 90 mana.
 *   W Tidebringer: passive +35/70/105/140 attack damage; cone cleave
 *                 (150% attack damage) 650/775/900/1025u long, 150u ->
 *                 500/550/600/650u wide, 13/10/7/4s CD.
 *   E X Marks the Spot: enemy debuff marker 3s (ally 6s), 12..24s CD.
 *   R Ghostship:  crash after 2000/650s, 450u radius, 350/450/550 magic,
 *                 1.2s stun; allied heroes within 450u of the ship path get
 *                 Admiral's Rum 10s (+30.5% MS at level 30, 36% delayed dmg).
 */

#define D2_MOD_KUNKKA_TORRENT_STUN  23101u
#define D2_MOD_KUNKKA_TORRENT_SLOW  23102u
#define D2_MOD_KUNKKA_TIDEBRINGER   23103u
#define D2_MOD_KUNKKA_XMARKS        23104u
#define D2_MOD_KUNKKA_RUM           23105u
#define D2_MOD_KUNKKA_GHOST_STUN    23106u
#define D2_FX_KUNKKA_TORRENT        23111u
#define D2_FX_KUNKKA_TORRENT_SLOW   23112u
#define D2_FX_KUNKKA_GHOSTSHIP      23113u

DOTA_HD int d2_hero_kunkka_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_kunkka_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_kunkka_torrent_damage(int rank) {
    static const float dmg[4] = { 110.0f, 180.0f, 250.0f, 320.0f };
    return dmg[d2_hero_kunkka_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_kunkka_torrent_slow_duration(int rank) {
    static const float dur[4] = { 1.0f, 2.0f, 3.0f, 4.0f };
    return dur[d2_hero_kunkka_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_kunkka_tidebringer_bonus(int rank) {
    static const float dmg[4] = { 35.0f, 70.0f, 105.0f, 140.0f };
    return dmg[d2_hero_kunkka_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_kunkka_tidebringer_range(int rank) {
    static const float rng[4] = { 650.0f, 775.0f, 900.0f, 1025.0f };
    return rng[d2_hero_kunkka_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_kunkka_ghostship_damage(int rank) {
    static const float dmg[3] = { 350.0f, 450.0f, 550.0f };
    return dmg[d2_hero_kunkka_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_kunkka_ghostship_delay(void) {
    return 2000.0f / 650.0f;
}

/* Distance from point (px,py) to segment (x0,y0)-(x1,y1) */
DOTA_HD float d2_hero_kunkka_seg_dist(float px, float py,
                                      float x0, float y0, float x1, float y1) {
    float dx = x1 - x0, dy = y1 - y0;
    float len2 = dx * dx + dy * dy;
    float t = 0.0f;
    if (len2 > 1e-6f) {
        t = ((px - x0) * dx + (py - y0) * dy) / len2;
        if (t < 0.0f) t = 0.0f;
        if (t > 1.0f) t = 1.0f;
    }
    float cx = x0 + dx * t, cy = y0 + dy * t;
    float ex = px - cx, ey = py - cy;
    return sqrtf(ex * ex + ey * ey);
}

/* Tidebringer physical cleave: full attack damage to primary, 150% to cone targets */
DOTA_HD int d2_hero_kunkka_tidebringer_cleave(D2EnvState *env, D2HeroExtState *ext,
                                              int caster, int rank,
                                              float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int r = d2_hero_kunkka_clamp4(rank) - 1;
    float dist = d2_hero_kunkka_tidebringer_range(rank);
    float start_w = 150.0f;
    static const float end_w_tab[4] = { 500.0f, 550.0f, 600.0f, 650.0f };
    float end_w = end_w_tab[r];

    int primary = -1;
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
        env->heroes[target_idx].alive && env->heroes[target_idx].max_hp > 0.0f &&
        env->heroes[target_idx].team != h->team) {
        primary = target_idx;
    }
    float dirx, diry;
    if (primary >= 0) {
        dirx = env->heroes[primary].x - h->x;
        diry = env->heroes[primary].y - h->y;
        float len = sqrtf(dirx * dirx + diry * diry);
        if (len > 1e-4f) { dirx /= len; diry /= len; }
        else { dirx = cosf(h->yaw); diry = sinf(h->yaw); }
    } else if (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) {
        dirx = tx - h->x; diry = ty - h->y;
        float len = sqrtf(dirx * dirx + diry * diry);
        if (len > 1e-4f) { dirx /= len; diry /= len; }
        else { dirx = cosf(h->yaw); diry = sinf(h->yaw); }
    } else {
        dirx = cosf(h->yaw);
        diry = sinf(h->yaw);
    }

    D2ModAggStats agg = ext ? d2_mod_aggregate(&ext->mods[caster]) : D2ModAggStats{};
    float atk = h->base_dmg + agg.dmg;
    if (atk <= 0.0f) return 0;

    int hits = 0;
    if (primary >= 0) {
        d2_hc_deal_hero_damage(env, ext, caster, primary, atk, D2_DMG_PHYSICAL, 0);
        ++hits;
    }
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == primary) continue;
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float rx = e->x - h->x, ry = e->y - h->y;
        float along = rx * dirx + ry * diry;
        if (along < 0.0f || along > dist) continue;
        float perp = fabsf(rx * diry - ry * dirx);
        float half_w = 0.5f * (start_w + (end_w - start_w) * (along / dist));
        if (perp > half_w) continue;
        d2_hc_deal_hero_damage(env, ext, caster, i, atk * 1.5f, D2_DMG_PHYSICAL, 0);
        ++hits;
    }
    return hits;
}

DOTA_HD int d2_hero_kunkka_cast(D2EnvState *env, D2HeroExtState *ext,
                                const D2MapData *map, int caster,
                                int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Torrent delayed AoE magic thinker + stun + slow */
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
        if (dist > 1300.0f && dist > 1e-4f) {
            ax = h->x + dx / dist * 1300.0f;
            ay = h->y + dy / dist * 1300.0f;
        }
        int r4 = d2_hero_kunkka_clamp4(rank);
        float total = d2_hero_kunkka_torrent_damage(rank);
        float per_tick = total / 8.0f;

        D2Thinker t{};
        t.effect_id = D2_FX_KUNKKA_TORRENT;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = ax;
        t.y = ay;
        t.radius = 250.0f;
        t.delay = 1.6f;
        t.duration = 1.4f;
        t.interval = 0.2f;
        t.dmg = per_tick;
        t.apply_mod_id = D2_MOD_KUNKKA_TORRENT_STUN;
        t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        t.apply_mod_dur = 1.4f;
        t.apply_state_mask = D2_STATE_STUNNED;
        t.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);

        D2Thinker ts{};
        ts.effect_id = D2_FX_KUNKKA_TORRENT_SLOW;
        ts.team = h->team;
        ts.caster_slot = (int8_t)caster;
        ts.dmg_type = D2_DMG_MAGICAL;
        ts.pierces_bkb = 0;
        ts.x = ax;
        ts.y = ay;
        ts.radius = 250.0f;
        ts.delay = 1.6f;
        ts.duration = 0.0f;
        ts.interval = 0.0f;
        ts.dmg = 0.0f;
        ts.apply_mod_id = D2_MOD_KUNKKA_TORRENT_SLOW;
        ts.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        ts.apply_mod_dur = 1.4f + d2_hero_kunkka_torrent_slow_duration(rank);
        ts.apply_state_mask = 0u;
        ts.apply_ms_pct = -0.40f;
        if (ext) d2_thinker_spawn(ext->thinkers, &ts);
        (void)r4;
        return 1;
    }

    if (slot == 1) {
        /* W: Tidebringer passive attack-damage bonus modifier */
        D2Modifier m{};
        m.mod_id = D2_MOD_KUNKKA_TIDEBRINGER;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = -1.0f;
        m.delta_dmg = d2_hero_kunkka_tidebringer_bonus(rank);
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 2) {
        /* E: X Marks the Spot debuff marker */
        int tgt = target_idx;
        if (tgt < 0 || tgt >= D2_MAX_HEROES || !env->heroes[tgt].alive ||
            env->heroes[tgt].max_hp <= 0.0f) {
            tgt = -1;
            static const float cast_range[4] = { 675.0f, 750.0f, 875.0f, 1000.0f };
            float cr = cast_range[d2_hero_kunkka_clamp4(rank) - 1];
            float best_d2 = cr * cr;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best_d2) { best_d2 = d2; tgt = i; }
            }
        }
        if (tgt < 0) return 0;
        int ally = (env->heroes[tgt].team == h->team);
        D2Modifier m{};
        m.mod_id = D2_MOD_KUNKKA_XMARKS;
        m.caster_slot = (int8_t)caster;
        m.flags = ally ? 0u : (D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        m.duration = ally ? 6.0f : 3.0f;
        d2_hc_apply_mod(env, ext, tgt, &m);
        return 1;
    }

    if (slot == 3) {
        /* R: Ghostship delayed AoE magic thinker + stun + allied Rum buff */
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
        if (dist > 1000.0f && dist > 1e-4f) {
            ax = h->x + dx / dist * 1000.0f;
            ay = h->y + dy / dist * 1000.0f;
            dx = ax - h->x;
            dy = ay - h->y;
            dist = 1000.0f;
        }
        float dirx, diry;
        if (dist > 1e-4f) { dirx = dx / dist; diry = dy / dist; }
        else { dirx = cosf(h->yaw); diry = sinf(h->yaw); }
        float delay = d2_hero_kunkka_ghostship_delay();
        float width = 450.0f;

        D2Thinker t{};
        t.effect_id = D2_FX_KUNKKA_GHOSTSHIP;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = ax;
        t.y = ay;
        t.radius = width;
        t.delay = delay;
        t.duration = 0.0f;
        t.interval = 0.0f;
        t.dmg = d2_hero_kunkka_ghostship_damage(rank);
        t.apply_mod_id = D2_MOD_KUNKKA_GHOST_STUN;
        t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        t.apply_mod_dur = 1.2f;
        t.apply_state_mask = D2_STATE_STUNNED;
        t.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);

        /* Ship path segment from 2000u behind crash point to crash point */
        float sx = ax - dirx * 2000.0f;
        float sy = ay - diry * 2000.0f;
        float ms_bonus_pct = 7.75f + 0.25f * (float)h->level;
        float rum_ms = ms_bonus_pct * 0.01f * 2.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *a = &env->heroes[i];
            if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
            float dseg = d2_hero_kunkka_seg_dist(a->x, a->y, sx, sy, ax, ay);
            if (dseg > width) continue;
            D2Modifier rm{};
            rm.mod_id = D2_MOD_KUNKKA_RUM;
            rm.caster_slot = (int8_t)caster;
            rm.flags = 0;
            rm.duration = 10.0f;
            rm.delta_ms_pct = rum_ms;
            d2_hc_apply_mod(env, ext, i, &rm);
        }
        (void)map;
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_KUNKKA_CUH */
