#ifndef DOTA2_HERO_SAND_KING_CUH
#define DOTA2_HERO_SAND_KING_CUH

#include "hero_common.cuh"

/*
 * Sand King (npc_dota_hero_sand_king, hero_id = 16) - Patch 7.42 kit:
 *   Q Burrowstrike: 550/625/700/775 range blink + 150u line, 80/150/220/290 mag dmg,
 *                   1.2/1.4/1.6/1.8s stun.
 *   W Sand Storm:   475/550/625/700 radius periodic magical zone for 16/20/24/28s,
 *                   30/50/70/90 dmg/sec in 0.2s ticks, self invisibility.
 *   E Stinger:      230/250/270/290 radius physical attack + 50/80/110/140 bonus dmg,
 *                   +40% inner radius, 5s 10/12/14/16% slow.
 *   R Epicenter:    6s, 12/16/20 pulses, 60/70/80 mag dmg/pulse, 450u + 13u/pulse
 *                   growing radius, 3s -30/-40/-50% MS & AS slow.
 */

#define D2_MOD_SK_BURROW_STUN      1601u
#define D2_MOD_SK_SAND_STORM       1602u
#define D2_MOD_SK_STINGER_SLOW     1603u
#define D2_MOD_SK_EPICENTER_SLOW   1604u

DOTA_HD float d2_hero_sand_king_seg_dist2(float px, float py,
                                          float x0, float y0,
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

DOTA_HD float d2_hero_sand_king_epicenter_radius(int rank, int pulse) {
    if (rank < 1) rank = 1;
    if (rank > 3) rank = 3;
    (void)rank;
    if (pulse < 0) pulse = 0;
    return 450.0f + 13.0f * (float)pulse;
}

DOTA_HD int d2_hero_sand_king_cast(D2EnvState *env, D2HeroExtState *ext,
                                   const D2MapData *map, int caster,
                                   int slot, float tx, float ty, int target_idx) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Burrowstrike: blink along point, damage + stun enemies along the line */
        static const float burrow_dmg[4]  = { 80.0f, 150.0f, 220.0f, 290.0f };
        static const float burrow_stun[4] = { 1.2f, 1.4f, 1.6f, 1.8f };
        static const float burrow_range[4] = { 550.0f, 625.0f, 700.0f, 775.0f };
        int r_idx = rank - 1;
        if (r_idx > 3) r_idx = 3;

        float dest_x = tx;
        float dest_y = ty;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES) {
            const D2Hero *t = &env->heroes[target_idx];
            if (t->alive && t->max_hp > 0.0f && t->team != h->team) {
                dest_x = t->x;
                dest_y = t->y;
            }
        }
        float old_x = h->x;
        float old_y = h->y;
        d2_hc_blink_to(env, map, caster, dest_x, dest_y, burrow_range[r_idx]);
        float new_x = h->x;
        float new_y = h->y;
        float width = 150.0f;
        float wid2 = width * width;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            if (d2_hero_sand_king_seg_dist2(e->x, e->y, old_x, old_y,
                                            new_x, new_y) > wid2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, burrow_dmg[r_idx],
                                   D2_DMG_MAGICAL, 0);
            if (e->alive) {
                D2Modifier m{};
                m.mod_id = D2_MOD_SK_BURROW_STUN;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = burrow_stun[r_idx];
                m.state_mask = D2_STATE_STUNNED;
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* Sand Storm: periodic AoE thinker (dmg/sec * 0.2s tick) + self invis */
        static const float storm_radius[4] = { 475.0f, 550.0f, 625.0f, 700.0f };
        static const float storm_dps[4]    = { 30.0f, 50.0f, 70.0f, 90.0f };
        static const float storm_dur[4]    = { 16.0f, 20.0f, 24.0f, 28.0f };
        int r_idx = rank - 1;
        if (r_idx > 3) r_idx = 3;
        float tick_rate = 0.2f;

        D2Thinker th{};
        th.effect_id = 1602u;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = h->x;
        th.y = h->y;
        th.radius = storm_radius[r_idx];
        th.delay = 0.0f;
        th.duration = storm_dur[r_idx];
        th.interval = tick_rate;
        th.dmg = storm_dps[r_idx] * tick_rate;
        d2_thinker_spawn(ext->thinkers, &th);

        D2Modifier inv{};
        inv.mod_id = D2_MOD_SK_SAND_STORM;
        inv.caster_slot = (int8_t)caster;
        inv.flags = 0;
        inv.duration = storm_dur[r_idx];
        inv.state_mask = D2_STATE_INVIS;
        d2_hc_apply_mod(env, ext, caster, &inv);
        return 1;
    }

    if (slot == 2) {
        /* Stinger (scorpion_strike): AoE physical attack + slow */
        static const float sting_radius[4] = { 230.0f, 250.0f, 270.0f, 290.0f };
        static const float sting_inner[4]  = { 120.0f, 140.0f, 160.0f, 180.0f };
        static const float sting_bonus[4]  = { 50.0f, 80.0f, 110.0f, 140.0f };
        static const float sting_slow[4]   = { 0.10f, 0.12f, 0.14f, 0.16f };
        int r_idx = rank - 1;
        if (r_idx > 3) r_idx = 3;

        float cx = tx;
        float cy = ty;
        int use_target = 0;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES) {
            const D2Hero *t = &env->heroes[target_idx];
            if (t->alive && t->max_hp > 0.0f && t->team != h->team) {
                cx = t->x;
                cy = t->y;
                use_target = 1;
            }
        }
        (void)use_target;
        /* Clamp point-target to 200 cast range around Sand King. */
        float dx = cx - h->x;
        float dy = cy - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > 200.0f && dist > 1e-4f) {
            cx = h->x + (dx / dist) * 200.0f;
            cy = h->y + (dy / dist) * 200.0f;
        }
        float rad2 = sting_radius[r_idx] * sting_radius[r_idx];
        float inner2 = sting_inner[r_idx] * sting_inner[r_idx];
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - cx;
            float ey = e->y - cy;
            float ed2 = ex * ex + ey * ey;
            if (ed2 > rad2) continue;
            float mult = (ed2 <= inner2) ? 1.40f : 1.0f;
            float raw = h->base_dmg * mult + sting_bonus[r_idx];
            d2_hc_deal_hero_damage(env, ext, caster, i, raw, D2_DMG_PHYSICAL, 0);
            if (e->alive) {
                D2Modifier m{};
                m.mod_id = D2_MOD_SK_STINGER_SLOW;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = 5.0f;
                m.delta_ms_pct = -sting_slow[r_idx];
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        return 1;
    }

    if (slot == 3) {
        /* Epicenter: periodic AoE thinker, 6s, 12/16/20 pulses, MS/AS slow */
        static const float epi_dmg[3]  = { 60.0f, 70.0f, 80.0f };
        static const float epi_slow[3] = { 0.30f, 0.40f, 0.50f };
        static const int epi_pulses[3] = { 12, 16, 20 };
        int r_idx = rank - 1;
        if (r_idx > 2) r_idx = 2;
        int pulses = epi_pulses[r_idx];
        float interval = 6.0f / (float)pulses;

        D2Thinker th{};
        th.effect_id = 1604u;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = h->x;
        th.y = h->y;
        th.radius = 450.0f;
        th.delay = 0.0f;
        th.duration = 6.0f;
        th.interval = interval;
        th.dmg = epi_dmg[r_idx];
        th.apply_mod_id = D2_MOD_SK_EPICENTER_SLOW;
        th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        th.apply_mod_dur = 3.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = -epi_slow[r_idx];
        d2_thinker_spawn(ext->thinkers, &th);

        /* Also apply the 3s MS/AS slow to enemies inside the base radius. */
        const float rad2 = 450.0f * 450.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x;
            float dy = e->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_SK_EPICENTER_SLOW;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 3.0f;
            m.delta_ms_pct = -epi_slow[r_idx];
            m.delta_as = -epi_slow[r_idx] * 100.0f;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_SAND_KING_CUH */
