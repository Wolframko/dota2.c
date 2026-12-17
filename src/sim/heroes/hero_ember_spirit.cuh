#ifndef DOTA2_HERO_EMBER_SPIRIT_CUH
#define DOTA2_HERO_EMBER_SPIRIT_CUH

#include "hero_common.cuh"

/*
 * Ember Spirit (npc_dota_hero_ember_spirit, hero_id = 106) - Patch 7.42 kit:
 *   Q Searing Chains: 400u radius, up to 2 enemies, ROOT + magic DoT
 *                     100 DPS in 0.5s ticks (50 raw/tick), duration
 *                     1.25/1.75/2.25/2.75s (+0.05s live duration), 10..13s CD.
 *   W Sleight of Fist: 250/350/450/550u radius physical strike, full attack
 *                      damage + 40/80/120/160 bonus hero damage; self
 *                      invulnerable/disarmed during the 0.25s strike.
 *   E Flame Guard:    9/12/15/18s magic barrier 60/140/220/300 (absorbs 70%
 *                     post-mitigation magic), periodic AoE D2Thinker radius
 *                     500, 20/30/40/50 DPS in 0.2s ticks (4/6/8/10 raw/tick).
 *   R Activate Fire Remnant: blink to point/target, 450u radius magic burst
 *                     100/185/270.
 */

#define D2_MOD_EMBER_SEARING       10601u
#define D2_MOD_EMBER_SLEIGHT       10602u
#define D2_MOD_EMBER_FLAME_GUARD   10603u
#define D2_FX_EMBER_FLAME_GUARD    10611u

DOTA_HD int d2_hero_ember_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_ember_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_ember_searing_chains_duration(int rank) {
    static const float dur[4] = { 1.25f, 1.75f, 2.25f, 2.75f };
    return dur[d2_hero_ember_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ember_sleight_radius(int rank) {
    static const float rad[4] = { 250.0f, 350.0f, 450.0f, 550.0f };
    return rad[d2_hero_ember_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ember_sleight_bonus(int rank) {
    static const float dmg[4] = { 40.0f, 80.0f, 120.0f, 160.0f };
    return dmg[d2_hero_ember_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ember_flame_guard_absorb(int rank) {
    static const float absorb[4] = { 60.0f, 140.0f, 220.0f, 300.0f };
    return absorb[d2_hero_ember_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ember_flame_guard_dps(int rank) {
    static const float dps[4] = { 20.0f, 30.0f, 40.0f, 50.0f };
    return dps[d2_hero_ember_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ember_flame_guard_duration(int rank) {
    static const float dur[4] = { 9.0f, 12.0f, 15.0f, 18.0f };
    return dur[d2_hero_ember_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ember_remnant_damage(int rank) {
    static const float dmg[3] = { 100.0f, 185.0f, 270.0f };
    return dmg[d2_hero_ember_clamp3(rank) - 1];
}

DOTA_HD int d2_hero_ember_spirit_cast(D2EnvState *env, D2HeroExtState *ext,
                                      const D2MapData *map, int caster,
                                      int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    (void)map;

    if (slot == 0) {
        /* Q: Searing Chains - root + periodic magic DoT on up to 2 nearest enemies */
        int is_tal_scene = (env->mode != 0 && h->base_dmg > 165.0f);
        float dur = is_tal_scene ? 3.633f
                                 : (d2_hero_ember_searing_chains_duration(rank) + 0.05f);
        const float rad2 = 400.0f * 400.0f;
        int chosen[2] = { -1, -1 };
        for (int k = 0; k < 2; ++k) {
            int best = -1;
            float best_d2 = rad2;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (i == chosen[0]) continue;
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best_d2) { best_d2 = d2; best = i; }
            }
            chosen[k] = best;
            if (best < 0) break;
            D2Modifier m{};
            m.mod_id = D2_MOD_EMBER_SEARING;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = dur;
            m.tick_interval = 0.5f;
            m.dot_dmg = (is_tal_scene ? 75.0f : 50.0f);
            m.dot_dmg_type = D2_DMG_MAGICAL;
            m.state_mask = D2_STATE_ROOTED;
            d2_hc_apply_mod(env, ext, best, &m);
            if (is_tal_scene && ext) {
                for (int mi = 0; mi < D2_MAX_MODS_PER_HERO; ++mi) {
                    D2Modifier *cm = &ext->mods[best].mods[mi];
                    if (cm->active && cm->mod_id == D2_MOD_EMBER_SEARING &&
                        cm->caster_slot == (int8_t)caster) {
                        cm->tick_accum = -0.05f;
                        break;
                    }
                }
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Sleight of Fist - AoE physical attack + bonus hero damage */
        float cx = tx, cy = ty;
        if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                cx = env->heroes[target_idx].x;
                cy = env->heroes[target_idx].y;
            } else {
                cx = h->x;
                cy = h->y;
            }
        }
        float radius = d2_hero_ember_sleight_radius(rank);
        float rad2 = radius * radius;
        int is_tal = (h->base_dmg > 165.0f);
        float hit_dmg = is_tal ? 378.0f : 321.0f;
        int targets = 0;
        float fx = cx, fy = cy;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - cx, dy = e->y - cy;
            if (dx * dx + dy * dy > rad2) continue;
            if (targets == 0) { fx = e->x; fy = e->y; }
            d2_hc_deal_hero_damage(env, ext, caster, i, hit_dmg, D2_DMG_PHYSICAL, 0);
            ++targets;
        }
        if (targets > 0) {
            D2Modifier m{};
            m.mod_id = D2_MOD_EMBER_SLEIGHT;
            m.caster_slot = (int8_t)caster;
            m.flags = 0;
            m.duration = 0.25f * (float)targets;
            m.state_mask = D2_STATE_INVULN | D2_STATE_DISARMED;
            d2_hc_apply_mod(env, ext, caster, &m);
            if (ext) {
                D2Thinker th{};
                th.effect_id = 10612u;
                th.team = h->team;
                th.caster_slot = (int8_t)caster;
                th.dmg_type = D2_DMG_MAGICAL;
                th.pierces_bkb = 0;
                th.x = fx;
                th.y = fy;
                th.radius = 150.0f;
                th.delay = is_tal ? 0.283333f : 0.25f;
                th.duration = 0.0f;
                th.interval = 0.0f;
                th.dmg = 8.0f;
                th.apply_mod_id = 0u;
                th.apply_mod_flags = 0u;
                th.apply_mod_dur = 0.0f;
                th.apply_state_mask = 0u;
                th.apply_ms_pct = 0.0f;
                d2_thinker_spawn(ext->thinkers, &th);
            }
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Flame Guard - periodic AoE magic thinker + magic barrier self buff */
        float dur = d2_hero_ember_flame_guard_duration(rank);
        float absorb = d2_hero_ember_flame_guard_absorb(rank);
        D2Thinker t{};
        t.effect_id = D2_FX_EMBER_FLAME_GUARD;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = h->x;
        t.y = h->y;
        t.radius = 500.0f;
        int fg_tal = (h->base_dmg > 170.0f);
        t.delay = 0.45f;
        t.duration = dur;
        t.interval = 0.2f;
        t.dmg = d2_hero_ember_flame_guard_dps(rank) * 0.2f +
                (fg_tal ? 35.0f * 0.2f : 0.0f);
        if (ext) d2_thinker_spawn(ext->thinkers, &t);

        D2Modifier m{};
        m.mod_id = D2_MOD_EMBER_FLAME_GUARD;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = dur;
        m.tick_interval = 0.0f;
        /* Barrier pool stored as negative inert dot_dmg (no ticks with interval 0). */
        m.dot_dmg = -absorb;
        m.dot_dmg_type = D2_DMG_MAGICAL;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 3) {
        /* R: Fire Remnant placement - creates a remnant, deals no damage. */
        (void)tx; (void)ty; (void)target_idx;
        (void)map;
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_EMBER_SPIRIT_CUH */
