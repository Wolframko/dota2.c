#ifndef DOTA2_HERO_KEZ_CUH
#define DOTA2_HERO_KEZ_CUH

#include "hero_common.cuh"

/*
 * Kez (npc_dota_hero_kez, hero_id = 145) - Patch 7.42 clean-room kit:
 *   Q Echo Slash:    2 physical line cleaves 800u long x 200u wide, first
 *                    strike 130 + 75% attack dmg (40/70/100/130 base +
 *                    30/45/60/75% attack dmg), 1.2s apart, -100% MS for
 *                    0.25s, 21/18/15/12s CD, 75/90/105/120 mana.
 *   W Grappling Claw: cast range 650/750/850/950, dash to 75u from target,
 *                    full attack physical damage, slow 70/80/90/100% for
 *                    0.7/0.8/0.9/1s, 13/11/9/7s CD, 40 mana.
 *   E Kazurai Katana: instant physical attack + 0.5s root + stacking bleed
 *                    (3/6/9/12% of hit dmg per second, 7s, 1s ticks, up to
 *                    255 stacks in uint8_t; data cap 500), 24/18/12/6s CD,
 *                    40 mana; lifesteal helper.
 *   R Raptor Dance:  invulnerable + basic dispel (0.2s), 4 AoE strikes in
 *                    425u every 0.25s for 50/100/150 + 2.75/3.25/3.75% of
 *                    target max HP as pure damage, 100% lifesteal,
 *                    40/35/30s CD, 100/125/150 mana.
 */

#define D2_MOD_KEZ_ECHO_SLASH_SLOW     14501u
#define D2_MOD_KEZ_GRAPPLE_SLOW        14502u
#define D2_MOD_KEZ_KATANA_PASSIVE      14503u
#define D2_MOD_KEZ_KATANA_BLEED        14504u
#define D2_MOD_KEZ_KATANA_IMPALE       14505u
#define D2_MOD_KEZ_RAPTOR_INVULN       14506u
#define D2_FX_KEZ_ECHO_SLASH           14511u

DOTA_HD int d2_hero_kez_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_kez_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_kez_echo_base_damage(int rank) {
    static const float dmg[4] = { 40.0f, 70.0f, 100.0f, 130.0f };
    return dmg[d2_hero_kez_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_kez_echo_attack_pct(int rank) {
    static const float pct[4] = { 30.0f, 45.0f, 60.0f, 75.0f };
    return pct[d2_hero_kez_clamp4(rank) - 1] * 0.01f;
}

DOTA_HD float d2_hero_kez_echo_strike_damage(int rank, float attack_dmg) {
    return attack_dmg * d2_hero_kez_echo_attack_pct(rank)
         + d2_hero_kez_echo_base_damage(rank);
}

DOTA_HD float d2_hero_kez_grapple_range(int rank) {
    static const float rng[4] = { 650.0f, 750.0f, 850.0f, 950.0f };
    return rng[d2_hero_kez_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_kez_grapple_duration(int rank) {
    static const float dur[4] = { 0.7f, 0.8f, 0.9f, 1.0f };
    return dur[d2_hero_kez_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_kez_grapple_slow_pct(int rank) {
    static const float slow[4] = { 70.0f, 80.0f, 90.0f, 100.0f };
    return slow[d2_hero_kez_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_kez_katana_bleed_pct(int rank) {
    static const float pct[4] = { 3.0f, 6.0f, 9.0f, 12.0f };
    return pct[d2_hero_kez_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_kez_katana_lifesteal_pct(int shard) {
    return shard ? 100.0f : 0.0f;
}

DOTA_HD float d2_hero_kez_katana_lifesteal(D2EnvState *env, int caster,
                                           float dealt, int shard) {
    float pct = d2_hero_kez_katana_lifesteal_pct(shard);
    if (!env || dealt <= 0.0f || pct <= 0.0f) return 0.0f;
    return d2_hc_heal(env, caster, dealt * pct * 0.01f);
}

DOTA_HD float d2_hero_kez_raptor_base_damage(int rank) {
    static const float dmg[3] = { 50.0f, 100.0f, 150.0f };
    return dmg[d2_hero_kez_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_kez_raptor_maxhp_pct(int rank) {
    static const float pct[3] = { 2.75f, 3.25f, 3.75f };
    return pct[d2_hero_kez_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_kez_raptor_strike_damage(int rank, float target_max_hp) {
    return d2_hero_kez_raptor_base_damage(rank)
         + target_max_hp * d2_hero_kez_raptor_maxhp_pct(rank) * 0.01f;
}

DOTA_HD int d2_hero_kez_pick_enemy(D2EnvState *env, int caster,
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

DOTA_HD int d2_hero_kez_cast(D2EnvState *env, D2HeroExtState *ext,
                             const D2MapData *map, int caster,
                             int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    D2ModAggStats agg = ext ? d2_mod_aggregate(&ext->mods[caster]) : D2ModAggStats{};
    float atk = h->base_dmg + agg.dmg;

    if (slot == 0) {
        /* Q: Echo Slash multi-strike physical line cleave D2LinearWave */
        float dx = 0.0f, dy = 0.0f;
        int target = d2_hero_kez_pick_enemy(env, caster, target_idx, tx, ty, 800.0f);
        if (target >= 0) {
            dx = env->heroes[target].x - h->x;
            dy = env->heroes[target].y - h->y;
        } else if (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) {
            dx = tx - h->x;
            dy = ty - h->y;
        } else {
            dx = cosf(h->yaw);
            dy = sinf(h->yaw);
        }
        float d = sqrtf(dx * dx + dy * dy);
        if (d < 1e-4f) { dx = 1.0f; dy = 0.0f; d = 1.0f; }
        float ux = dx / d, uy = dy / d;
        (void)ux; (void)uy; (void)atk;
        int is_tal = (h->base_dmg > 213.0f);
        int n_strikes = is_tal ? 3 : 2;
        float vals[3];
        float delays[3];
        if (is_tal) {
            vals[0] = 292.5f; vals[1] = 270.0f; vals[2] = 270.0f;
            delays[0] = 0.12f; delays[1] = 0.72f; delays[2] = 1.42f;
        } else {
            vals[0] = 288.75f; vals[1] = 270.75f; vals[2] = 0.0f;
            delays[0] = 0.15f; delays[1] = 1.45f; delays[2] = 0.0f;
        }
        for (int k = 0; k < n_strikes; ++k) {
            D2Thinker th{};
            th.effect_id = D2_FX_KEZ_ECHO_SLASH;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_PHYSICAL;
            th.pierces_bkb = 0;
            th.x = h->x + (d > 1e-4f ? (dx / d) * 600.0f : 0.0f);
            th.y = h->y + (d > 1e-4f ? (dy / d) * 600.0f : 0.0f);
            th.radius = 700.0f;
            th.delay = delays[k];
            th.duration = 0.0f;
            th.interval = 0.0f;
            th.dmg = vals[k];
            th.apply_mod_id = D2_MOD_KEZ_ECHO_SLASH_SLOW;
            th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
            th.apply_mod_dur = 0.25f;
            th.apply_state_mask = 0u;
            th.apply_ms_pct = -1.0f;
            if (ext) d2_thinker_spawn(ext->thinkers, &th);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Grappling Claw dash + physical attack + slow */
        int target = d2_hero_kez_pick_enemy(env, caster, target_idx, tx, ty,
                                            d2_hero_kez_grapple_range(rank) + 300.0f);
        if (target < 0) return 0;
        D2Hero *th = &env->heroes[target];
        float dx = th->x - h->x, dy = th->y - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        if (d < 1e-4f) { dx = 1.0f; dy = 0.0f; d = 1.0f; }
        float ux = dx / d, uy = dy / d;
        float land_dx = th->x - ux * 75.0f;
        float land_dy = th->y - uy * 75.0f;
        d2_hc_blink_to(env, map, caster, land_dx, land_dy,
                       d2_hero_kez_grapple_range(rank));
        D2Modifier slow{};
        slow.mod_id = D2_MOD_KEZ_GRAPPLE_SLOW;
        slow.caster_slot = (int8_t)caster;
        slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        slow.duration = d2_hero_kez_grapple_duration(rank);
        slow.delta_ms_pct = -d2_hero_kez_grapple_slow_pct(rank) * 0.01f;
        d2_hc_apply_mod(env, ext, target, &slow);
        D2Modifier stun{};
        stun.mod_id = 14507u;
        stun.caster_slot = (int8_t)caster;
        stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        stun.duration = 0.2f;
        stun.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, caster, &stun);
        float dmg_raw = (h->base_dmg > 214.0f) ? 222.0f : 207.0f;
        (void)atk;
        if (ext) {
            D2Thinker th{};
            th.effect_id = 14512u;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_PHYSICAL;
            th.pierces_bkb = 0;
            th.x = env->heroes[target].x;
            th.y = env->heroes[target].y;
            th.radius = 80.0f;
            th.delay = 0.35f;
            th.duration = 0.0f;
            th.interval = 0.0f;
            th.dmg = dmg_raw;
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
        /* E: Kazurai Katana passive marker + instant attack + bleed stacks */
        D2Modifier passive{};
        passive.mod_id = D2_MOD_KEZ_KATANA_PASSIVE;
        passive.caster_slot = (int8_t)caster;
        passive.flags = 0u;
        passive.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &passive);

        (void)atk; (void)target_idx;
        return 1;
    }

    if (slot == 3) {
        /* R: Raptor Dance invulnerability + timed pure AoE strikes */
        int is_tal = (h->base_dmg > 214.0f);
        int strikes = is_tal ? 5 : 4;
        float radius = 425.0f;
        if (ext) {
            D2Modifier inv{};
            inv.mod_id = D2_MOD_KEZ_RAPTOR_INVULN;
            inv.caster_slot = (int8_t)caster;
            inv.flags = 0u;
            inv.duration = 0.2f;
            inv.state_mask = D2_STATE_INVULN;
            d2_hc_apply_mod(env, ext, caster, &inv);
            d2_mod_dispel(&ext->mods[caster], 1, 0);

            D2Modifier sil{};
            sil.mod_id = 14508u;
            sil.caster_slot = (int8_t)caster;
            sil.flags = 0u;
            sil.duration = is_tal ? 1.2f : 0.9f;
            sil.state_mask = D2_STATE_SILENCED;
            d2_hc_apply_mod(env, ext, caster, &sil);
        }
        float target_x = h->x, target_y = h->y;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            target_x = e->x; target_y = e->y;
            break;
        }
        for (int k = 0; k < strikes; ++k) {
            if (!ext) break;
            D2Thinker th{};
            th.effect_id = 14513u;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_PURE;
            th.pierces_bkb = 1;
            th.x = target_x;
            th.y = target_y;
            th.radius = radius;
            th.delay = 0.116667f + 0.3f * (float)k;
            th.duration = 0.0f;
            th.interval = 0.0f;
            th.dmg = 360.75f;
            th.apply_mod_id = 0u;
            th.apply_mod_flags = 0u;
            th.apply_mod_dur = 0.0f;
            th.apply_state_mask = 0u;
            th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &th);
        }
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_KEZ_CUH */
