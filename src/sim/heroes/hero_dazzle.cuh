#ifndef DOTA2_HERO_DAZZLE_CUH
#define DOTA2_HERO_DAZZLE_CUH

#include "hero_common.cuh"

/*
 * Dazzle (npc_dota_hero_dazzle, hero_id = 50) - Patch 7.42 kit:
 *   Q Poison Touch: 16/28/40/52 physical hit + every-1s physical DoT for
 *      3.5/5/6.5/8s, -13/-16/-19/-22% slow, 2/4/6/8 targets in cone,
 *      500/600/700/800 range, 24/21/18/15s CD, 125/130/135/140 mana.
 *   W Shallow Grave: ally/self unkillable (INVULN) for 4/4.5/5/5.5s,
 *      900 range, 30/26/22/18s CD, 90/100/110/120 mana, +4 Weave armor 9.9s.
 *   E Shadow Wave: heal 85/105/125/145 and bounce around 475u radius to
 *      3/4/5/6 allies; each healed ally deals that much physical damage in
 *      185u. 800 range, 10/9/8/7s CD, 90 mana.
 *   R Nothl Projection: 12s self buff, -30/40/50% current cooldowns,
 *      +4 armor and 225/300/375 heal over the duration,
 *      70/60/50s CD, 100/150/200 mana.
 *   Innate Weave: ability actions shift armor by +/-4 for 9.9s.
 */

#define D2_MOD_DAZZLE_POISON_TOUCH          50001u
#define D2_MOD_DAZZLE_SHALLOW_GRAVE         50002u
#define D2_MOD_DAZZLE_WEAVE_ARMOR           50003u
#define D2_MOD_DAZZLE_NOTHL_PROJECTION      50004u
#define D2_MOD_DAZZLE_NOTHL_PROJECTION_CDR  50005u

#define D2_MOD_DAZZLE_POISON_TOUCH_DOT      D2_MOD_DAZZLE_POISON_TOUCH
#define D2_MOD_DAZZLE_SHALLOW_GRAVE_BUFF    D2_MOD_DAZZLE_SHALLOW_GRAVE
#define D2_MOD_DAZZLE_BAD_JUJU              D2_MOD_DAZZLE_NOTHL_PROJECTION
#define D2_MOD_DAZZLE_NOTHL_PROJECTION_BUFF D2_MOD_DAZZLE_NOTHL_PROJECTION
#define D2_MOD_DAZZLE_NOTHL              D2_MOD_DAZZLE_NOTHL_PROJECTION
#define D2_MOD_DAZZLE_SHALLOW_GRAVE_INVULN D2_MOD_DAZZLE_SHALLOW_GRAVE

DOTA_HD int d2_hero_dazzle_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_dazzle_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_dazzle_poison_touch_damage(int rank) {
    static const float dmg[4] = { 16.0f, 28.0f, 40.0f, 52.0f };
    return dmg[d2_hero_dazzle_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dazzle_poison_touch_duration(int rank) {
    static const float dur[4] = { 3.5f, 5.0f, 6.5f, 8.0f };
    return dur[d2_hero_dazzle_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dazzle_poison_touch_slow_pct(int rank) {
    static const float slow[4] = { 13.0f, 16.0f, 19.0f, 22.0f };
    return slow[d2_hero_dazzle_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dazzle_poison_touch_slow(int rank) {
    return d2_hero_dazzle_poison_touch_slow_pct(rank) * 0.01f;
}

DOTA_HD int d2_hero_dazzle_poison_touch_targets(int rank) {
    static const int n[4] = { 2, 4, 6, 8 };
    return n[d2_hero_dazzle_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dazzle_poison_touch_range(int rank) {
    static const float r[4] = { 500.0f, 600.0f, 700.0f, 800.0f };
    return r[d2_hero_dazzle_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dazzle_poison_touch_end_distance(int rank) {
    static const float r[4] = { 600.0f, 700.0f, 800.0f, 900.0f };
    return r[d2_hero_dazzle_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dazzle_poison_touch_end_radius(int rank) {
    (void)rank;
    return 300.0f;
}

DOTA_HD float d2_hero_dazzle_poison_touch_armor(int rank) {
    (void)rank;
    return -4.0f;
}

DOTA_HD float d2_hero_dazzle_shallow_grave_duration(int rank) {
    static const float dur[4] = { 4.0f, 4.5f, 5.0f, 5.5f };
    return dur[d2_hero_dazzle_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dazzle_shallow_grave_heal_amplify(int rank) {
    static const float amp[4] = { 3.0f, 5.0f, 7.0f, 9.0f };
    return amp[d2_hero_dazzle_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_dazzle_shallow_grave_active(const D2HeroExtState *ext,
                                                int hero) {
    if (!ext || hero < 0 || hero >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == D2_MOD_DAZZLE_SHALLOW_GRAVE) return 1;
    }
    return 0;
}

DOTA_HD float d2_hero_dazzle_shadow_wave_damage(int rank) {
    static const float dmg[4] = { 85.0f, 105.0f, 125.0f, 145.0f };
    return dmg[d2_hero_dazzle_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dazzle_shadow_wave_heal(int rank) {
    return d2_hero_dazzle_shadow_wave_damage(rank);
}

DOTA_HD float d2_hero_dazzle_shadow_wave_bounce_radius(int rank) {
    (void)rank;
    return 475.0f;
}

DOTA_HD float d2_hero_dazzle_shadow_wave_damage_radius(int rank) {
    (void)rank;
    return 185.0f;
}

DOTA_HD int d2_hero_dazzle_shadow_wave_max_targets(int rank) {
    static const int n[4] = { 3, 4, 5, 6 };
    return n[d2_hero_dazzle_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dazzle_nothl_projection_duration(int rank) {
    (void)rank;
    return 12.0f;
}

DOTA_HD float d2_hero_dazzle_nothl_projection_cdr(int rank) {
    static const float cdr[3] = { 30.0f, 40.0f, 50.0f };
    return cdr[d2_hero_dazzle_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_dazzle_bad_juju_cdr(int rank) {
    return d2_hero_dazzle_nothl_projection_cdr(rank);
}

DOTA_HD float d2_hero_dazzle_nothl_projection_heal(int rank) {
    static const float heal[3] = { 225.0f, 300.0f, 375.0f };
    return heal[d2_hero_dazzle_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_dazzle_nothl_projection_poison_hex(int rank) {
    static const float hex[3] = { 1.4f, 1.6f, 1.8f };
    return hex[d2_hero_dazzle_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_dazzle_weave_armor_change(void) {
    return 4.0f;
}

DOTA_HD float d2_hero_dazzle_weave_duration(void) {
    return 9.9f;
}

DOTA_HD int d2_hero_dazzle_pick_enemy(const D2EnvState *env, int caster,
                                      int target_idx, float tx, float ty,
                                      float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        const D2Hero *t = &env->heroes[target_idx];
        if (t->alive && t->max_hp > 0.0f && t->team != h->team) return target_idx;
    }
    float ax = tx, ay = ty;
    if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) { ax = h->x; ay = h->y; }
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == caster) continue;
        const D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x, cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = e->x - ax, dy = e->y - ay;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

DOTA_HD int d2_hero_dazzle_pick_ally(const D2EnvState *env, int caster,
                                      int target_idx, float tx, float ty,
                                      float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES) {
        const D2Hero *a = &env->heroes[target_idx];
        if (a->alive && a->max_hp > 0.0f && a->team == h->team) return target_idx;
    }
    if (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) {
        int best = -1;
        float best_d2 = max_range * max_range;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (i == caster) continue;
            const D2Hero *a = &env->heroes[i];
            if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
            float dx = a->x - tx, dy = a->y - ty;
            float d2 = dx * dx + dy * dy;
            if (d2 <= best_d2) { best_d2 = d2; best = i; }
        }
        if (best >= 0) return best;
    }
    return caster;
}

DOTA_HD void d2_hero_dazzle_weave_armor_apply(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, int target) {
    if (!env || !ext || target < 0 || target >= D2_MAX_HEROES) return;
    if (!env->heroes[target].alive) return;
    D2Modifier m{};
    m.mod_id = D2_MOD_DAZZLE_WEAVE_ARMOR;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_dazzle_weave_duration();
    m.delta_armor = d2_hero_dazzle_weave_armor_change();
    d2_hc_apply_mod(env, ext, target, &m);
}

DOTA_HD int d2_hero_dazzle_cast(D2EnvState *env, D2HeroExtState *ext,
                                const D2MapData *map, int caster,
                                int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Poison Touch: physical hit + DoT + slow across a forward cone. */
        int r4 = d2_hero_dazzle_clamp4(rank);
        float range = d2_hero_dazzle_poison_touch_range(r4);
        int primary = d2_hero_dazzle_pick_enemy(env, caster, target_idx, tx, ty,
                                                 range);
        if (primary < 0) return 0;
        float dx = env->heroes[primary].x - h->x;
        float dy = env->heroes[primary].y - h->y;
        if (dx * dx + dy * dy < 1e-6f) { dx = cosf(h->yaw); dy = sinf(h->yaw); }
        float dist = sqrtf(dx * dx + dy * dy);
        float ux = 1.0f, uy = 0.0f;
        if (dist > 1e-4f) { ux = dx / dist; uy = dy / dist; }
        float end_dist = d2_hero_dazzle_poison_touch_end_distance(r4);
        float end_rad = d2_hero_dazzle_poison_touch_end_radius(r4);
        int max_targets = d2_hero_dazzle_poison_touch_targets(r4);
        int hits[D2_MAX_HEROES];
        float hit_d2[D2_MAX_HEROES];
        int nhits = 0;
        hits[nhits] = primary;
        hit_d2[nhits] = -1.0f;
        ++nhits;
        for (int i = 0; i < D2_MAX_HEROES && nhits < max_targets; ++i) {
            if (i == caster || i == primary) continue;
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - h->x, ey = e->y - h->y;
            float fwd = ex * ux + ey * uy;
            if (fwd < -100.0f || fwd > end_dist) continue;
            float lat = fabsf(-ex * uy + ey * ux);
            if (lat > end_rad) continue;
            float d2 = ex * ex + ey * ey;
            int pos = nhits;
            while (pos > 1 && hit_d2[pos - 1] > d2) {
                hit_d2[pos] = hit_d2[pos - 1];
                hits[pos] = hits[pos - 1];
                --pos;
            }
            hits[pos] = i;
            hit_d2[pos] = d2;
            ++nhits;
        }
        float dmg = d2_hero_dazzle_poison_touch_damage(r4);
        float slow = d2_hero_dazzle_poison_touch_slow(r4);
        float dur = d2_hero_dazzle_poison_touch_duration(r4);
        for (int k = 0; k < nhits; ++k) {
            int i = hits[k];
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_PHYSICAL, 0);
            if (!env->heroes[i].alive) continue;
            if (ext) {
                D2Modifier m{};
                m.mod_id = D2_MOD_DAZZLE_POISON_TOUCH;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = dur;
                m.tick_interval = 1.0f;
                m.dot_dmg = dmg;
                m.dot_dmg_type = D2_DMG_PHYSICAL;
                m.delta_ms_pct = -slow;
                m.delta_armor = d2_hero_dazzle_poison_touch_armor(r4);
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* Shallow Grave: ally/self cannot die (INVULN) + Weave armor. */
        int tgt = d2_hero_dazzle_pick_ally(env, caster, target_idx, tx, ty, 900.0f);
        if (ext) {
            D2Modifier m{};
            m.mod_id = D2_MOD_DAZZLE_SHALLOW_GRAVE;
            m.caster_slot = (int8_t)caster;
            m.flags = 0u;
            m.duration = d2_hero_dazzle_shallow_grave_duration(rank);
            m.state_mask = D2_STATE_INVULN;
            d2_hc_apply_mod(env, ext, tgt, &m);
            d2_hero_dazzle_weave_armor_apply(env, ext, caster, tgt);
        }
        return 1;
    }

    if (slot == 2) {
        /* Shadow Wave: heal chain + physical AoE pulse from each healed ally. */
        int r4 = d2_hero_dazzle_clamp4(rank);
        int first = d2_hero_dazzle_pick_ally(env, caster, target_idx, tx, ty, 800.0f);
        int max_targets = d2_hero_dazzle_shadow_wave_max_targets(r4);
        float bounce_r2 = d2_hero_dazzle_shadow_wave_bounce_radius(r4);
        bounce_r2 *= bounce_r2;
        int healed[D2_MAX_HEROES];
        int nhealed = 0;
        healed[nhealed++] = first;
        while (nhealed < max_targets) {
            int last = healed[nhealed - 1];
            int best = -1;
            float best_d2 = bounce_r2;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (!env->heroes[i].alive || env->heroes[i].max_hp <= 0.0f ||
                    env->heroes[i].team != h->team) continue;
                int already = 0;
                for (int k = 0; k < nhealed; ++k) {
                    if (healed[k] == i) { already = 1; break; }
                }
                if (already) continue;
                float dx = env->heroes[i].x - env->heroes[last].x;
                float dy = env->heroes[i].y - env->heroes[last].y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best_d2) { best_d2 = d2; best = i; }
            }
            if (best < 0) break;
            healed[nhealed++] = best;
        }
        float heal = d2_hero_dazzle_shadow_wave_heal(r4);
        float dmg = d2_hero_dazzle_shadow_wave_damage(r4);
        float dr = d2_hero_dazzle_shadow_wave_damage_radius(r4);
        float dr2 = dr * dr;
        for (int k = 0; k < nhealed; ++k) {
            int ally = healed[k];
            d2_hc_heal(env, ally, heal);
            if (ext) d2_hero_dazzle_weave_armor_apply(env, ext, caster, ally);
            float ax = env->heroes[ally].x;
            float ay = env->heroes[ally].y;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                    e->team == h->team) continue;
                float dx = e->x - ax, dy = e->y - ay;
                if (dx * dx + dy * dy > dr2) continue;
                d2_hc_deal_hero_damage(env, ext, caster, i, dmg,
                                       D2_DMG_PHYSICAL, 1);
            }
        }
        return 1;
    }

    /* slot == 3: Nothl Projection - CD reduction + armor/heal-over-time buff. */
    int r3 = d2_hero_dazzle_clamp3(rank);
    float cdr = d2_hero_dazzle_nothl_projection_cdr(r3) * 0.01f;
    if (h->cd_q > 0.0f) h->cd_q *= (1.0f - cdr);
    if (h->cd_w > 0.0f) h->cd_w *= (1.0f - cdr);
    if (h->cd_e > 0.0f) h->cd_e *= (1.0f - cdr);
    if (h->cd_r > 0.0f) h->cd_r *= (1.0f - cdr);
    if (ext) {
        float dur = d2_hero_dazzle_nothl_projection_duration(r3);
        float heal = d2_hero_dazzle_nothl_projection_heal(r3);
        D2Modifier m{};
        m.mod_id = D2_MOD_DAZZLE_NOTHL_PROJECTION;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = dur;
        m.tick_interval = 1.0f;
        m.dot_dmg = -(heal / dur);
        m.delta_armor = 4.0f;
        d2_hc_apply_mod(env, ext, caster, &m);

        D2Modifier c{};
        c.mod_id = D2_MOD_DAZZLE_NOTHL_PROJECTION_CDR;
        c.caster_slot = (int8_t)caster;
        c.flags = 0u;
        c.duration = dur;
        d2_hc_apply_mod(env, ext, caster, &c);
    }
    return 1;
}

#endif /* DOTA2_HERO_DAZZLE_CUH */
