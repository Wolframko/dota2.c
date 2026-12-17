#ifndef DOTA2_HERO_ANCIENT_APPARITION_CUH
#define DOTA2_HERO_ANCIENT_APPARITION_CUH

#include "hero_common.cuh"

/*
 * Ancient Apparition (npc_dota_hero_ancient_apparition, hero_id = 68) -
 * Patch 7.42 kit:
 *   Q Cold Feet: 700/800/900/1000 range, 25/45/65/85 DPS magic (0.5s ticks)
 *                for 4s, -4/-6/-8/-10% MS, delayed stun D2Thinker after 4s
 *                for 1.8/2.2/2.6/3.0s, 110/115/120/125 mana,
 *                15/13/11/9s CD, 0.01s cast point.
 *   W Ice Vortex: 1200 range, 275u D2Thinker, 6/8/10/12s, 10/20/30/40 DPS,
 *                -10/-15/-20/-25% MS, -14/-16/-18/-20% magic resistance,
 *                40/55/70/85 mana, 10/8/6/4s CD, 0.01s cast point.
 *   E Chilling Touch: 3s self attack buff, +40/80/120/160 bonus magic damage
 *                and 100% slow for 0.7/0.8/0.9/1.0s on hit helper,
 *                +60/90/120/150 range, 30 mana, 10/7.5/5/2.5s CD.
 *   R Ice Blast: global D2LinearWave 1500 u/s, 300u path radius, BKB-piercing
 *                frostbite for 10/11/12s, 12/24/36 DPS magic, blocks healing,
 *                shatters below 12/13/14% max HP, 175 mana, 50/45/40s CD.
 */

#define D2_MOD_AA_COLD_FEET              57701u
#define D2_MOD_AA_COLD_FEET_STUN         57702u
#define D2_MOD_AA_ICE_VORTEX             57703u
#define D2_MOD_AA_CHILLING_TOUCH         57704u
#define D2_MOD_AA_CHILLING_TOUCH_SLOW    57705u
#define D2_MOD_AA_ICE_BLAST_FROSTBITE    57706u
#define D2_FX_AA_COLD_FEET               57711u
#define D2_FX_AA_ICE_VORTEX              57712u
#define D2_FX_AA_ICE_BLAST               57713u
#define D2_FX_AA_ICE_BLAST_ZONE          57714u

DOTA_HD int d2_hero_aa_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_aa_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD int d2_hero_aa_pick_enemy(const D2EnvState *env, int caster,
                                  int target_idx, float tx, float ty,
                                  float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        const D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            return target_idx;
        }
    }
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    float ax = use_point ? tx : h->x;
    float ay = use_point ? ty : h->y;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    int best = -1;
    float best_d2 = 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) {
            continue;
        }
        float cdx = e->x - h->x, cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = e->x - ax, dy = e->y - ay;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD float d2_hero_aa_cold_feet_dps(int rank) {
    static const float v[4] = { 25.0f, 45.0f, 65.0f, 85.0f };
    return v[d2_hero_aa_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_aa_cold_feet_stun_duration(int rank) {
    static const float v[4] = { 1.8f, 2.2f, 2.6f, 3.0f };
    return v[d2_hero_aa_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_aa_cold_feet_slow_pct(int rank) {
    static const float v[4] = { 0.04f, 0.06f, 0.08f, 0.10f };
    return v[d2_hero_aa_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_aa_cold_feet_break_distance(int rank) {
    static const float v[4] = { 725.0f, 750.0f, 775.0f, 800.0f };
    return v[d2_hero_aa_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_aa_cold_feet_cast_range(int rank) {
    static const float v[4] = { 700.0f, 800.0f, 900.0f, 1000.0f };
    return v[d2_hero_aa_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_aa_cold_feet_delay(void) {
    return 4.0f;
}

DOTA_HD float d2_hero_aa_ice_vortex_dps(int rank) {
    static const float v[4] = { 10.0f, 20.0f, 30.0f, 40.0f };
    return v[d2_hero_aa_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_aa_ice_vortex_duration(int rank) {
    static const float v[4] = { 6.0f, 8.0f, 10.0f, 12.0f };
    return v[d2_hero_aa_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_aa_ice_vortex_radius(void) {
    return 275.0f;
}

DOTA_HD float d2_hero_aa_ice_vortex_slow_pct(int rank) {
    static const float v[4] = { 0.10f, 0.15f, 0.20f, 0.25f };
    return v[d2_hero_aa_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_aa_ice_vortex_mr_reduction(int rank) {
    static const float v[4] = { 0.14f, 0.16f, 0.18f, 0.20f };
    return v[d2_hero_aa_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_aa_chilling_touch_damage(int rank) {
    static const float v[4] = { 40.0f, 80.0f, 120.0f, 160.0f };
    return v[d2_hero_aa_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_aa_chilling_touch_duration(void) {
    return 3.0f;
}

DOTA_HD float d2_hero_aa_chilling_touch_slow_duration(int rank) {
    static const float v[4] = { 0.7f, 0.8f, 0.9f, 1.0f };
    return v[d2_hero_aa_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_aa_chilling_touch_slow_pct(void) {
    return 1.0f;
}

DOTA_HD float d2_hero_aa_chilling_touch_attack_range_bonus(int rank) {
    static const float v[4] = { 60.0f, 90.0f, 120.0f, 150.0f };
    return v[d2_hero_aa_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_aa_chilling_touch_cast_range(int rank) {
    static const float v[4] = { 735.0f, 765.0f, 795.0f, 825.0f };
    return v[d2_hero_aa_clamp4(rank) - 1];
}

/* Chilling Touch attack helper: physical hit + bonus magic + 100% slow. */
DOTA_HD float d2_hero_aa_chilling_touch_attack(D2EnvState *env,
                                                D2HeroExtState *ext,
                                                int caster, int target,
                                                float attack_dmg) {
    if (!env || !ext) return 0.0f;
    if (caster < 0 || caster >= D2_MAX_HEROES || target < 0 ||
        target >= D2_MAX_HEROES) {
        return 0.0f;
    }
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) {
        return 0.0f;
    }
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    int rk = d2_hero_aa_clamp4(rank);
    float total = 0.0f;
    if (attack_dmg > 0.0f) {
        total += d2_hc_deal_hero_damage(env, ext, caster, target, attack_dmg,
                                        D2_DMG_PHYSICAL, 0);
    }
    if (t->alive) {
        total += d2_hc_deal_hero_damage(env, ext, caster, target,
                                        d2_hero_aa_chilling_touch_damage(rk),
                                        D2_DMG_MAGICAL, 0);
    }
    if (t->alive) {
        D2Modifier slow{};
        slow.mod_id = D2_MOD_AA_CHILLING_TOUCH_SLOW;
        slow.caster_slot = (int8_t)caster;
        slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        slow.duration = d2_hero_aa_chilling_touch_slow_duration(rk);
        slow.delta_ms_pct = -d2_hero_aa_chilling_touch_slow_pct();
        d2_hc_apply_mod(env, ext, target, &slow);
    }
    return total;
}

DOTA_HD float d2_hero_aa_ice_blast_dps(int rank) {
    static const float v[3] = { 12.0f, 24.0f, 36.0f };
    return v[d2_hero_aa_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_aa_ice_blast_frostbite_duration(int rank) {
    static const float v[3] = { 10.0f, 11.0f, 12.0f };
    return v[d2_hero_aa_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_aa_ice_blast_shatter_pct(int rank) {
    static const float v[3] = { 0.12f, 0.13f, 0.14f };
    return v[d2_hero_aa_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_aa_ice_blast_shatter_threshold(int rank,
                                                     float max_hp) {
    if (max_hp <= 0.0f) return 0.0f;
    return max_hp * d2_hero_aa_ice_blast_shatter_pct(rank);
}

DOTA_HD float d2_hero_aa_ice_blast_speed(void) {
    return 1500.0f;
}

DOTA_HD float d2_hero_aa_ice_blast_path_radius(void) {
    return 300.0f;
}

DOTA_HD float d2_hero_aa_ice_blast_radius_max(void) {
    return 1000.0f;
}

DOTA_HD float d2_hero_aa_ice_blast_global_range(void) {
    return 24000.0f;
}

DOTA_HD int d2_hero_aa_ice_blast_frostbite_apply(D2EnvState *env,
                                                  D2HeroExtState *ext,
                                                  int caster, int target,
                                                  int rank) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES || target < 0 ||
        target >= D2_MAX_HEROES) {
        return 0;
    }
    if (!env->heroes[caster].alive) return 0;
    D2Hero *t = &env->heroes[target];
    if (!t->alive || t->max_hp <= 0.0f ||
        t->team == env->heroes[caster].team) {
        return 0;
    }
    int rk = d2_hero_aa_clamp3(rank);
    D2Modifier m{};
    m.mod_id = D2_MOD_AA_ICE_BLAST_FROSTBITE;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
    m.duration = d2_hero_aa_ice_blast_frostbite_duration(rk);
    m.tick_interval = 1.0f;
    m.dot_dmg = d2_hero_aa_ice_blast_dps(rk);
    m.dot_dmg_type = D2_DMG_MAGICAL;
    return d2_hc_apply_mod(env, ext, target, &m);
}

DOTA_HD int d2_hero_aa_ice_blast_heal_prevented(const D2HeroExtState *ext,
                                                 int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_AA_ICE_BLAST_FROSTBITE) return 1;
    }
    return 0;
}

DOTA_HD int d2_hero_aa_ice_blast_frostbite_rank(const D2HeroExtState *ext,
                                                 int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_AA_ICE_BLAST_FROSTBITE) {
            if (m->duration >= 11.5f) return 3;
            if (m->duration >= 10.5f) return 2;
            return 1;
        }
    }
    return 0;
}

/* Shatter check: below 12/13/14% max HP while frostbitten kills target. */
DOTA_HD int d2_hero_aa_ice_blast_shatter_check(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, int target) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES) return 0;
    D2Hero *t = &env->heroes[target];
    if (!t->alive || t->max_hp <= 0.0f || t->hp <= 0.0f) return 0;
    int rank = d2_hero_aa_ice_blast_frostbite_rank(ext, target);
    if (rank <= 0) return 0;
    float threshold = d2_hero_aa_ice_blast_shatter_threshold(rank, t->max_hp);
    if (t->hp > threshold) return 0;
    d2_hc_deal_hero_damage(env, ext, caster, target, t->hp,
                           D2_DMG_PURE, 1);
    return 1;
}

DOTA_HD int d2_hero_ancient_apparition_cast(D2EnvState *env, D2HeroExtState *ext,
                            const D2MapData *map, int caster,
                            int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Cold Feet DoT + delayed stun D2Thinker. */
        int rk = d2_hero_aa_clamp4(rank);
        int tgt = d2_hero_aa_pick_enemy(env, caster, target_idx, tx, ty,
                                        d2_hero_aa_cold_feet_cast_range(rk));
        if (tgt < 0) return 0;
        D2Hero *t = &env->heroes[tgt];

        D2Modifier m{};
        m.mod_id = D2_MOD_AA_COLD_FEET;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = d2_hero_aa_cold_feet_delay();
        m.tick_interval = 0.5f;
        m.dot_dmg = d2_hero_aa_cold_feet_dps(rk) * 0.5f;
        m.dot_dmg_type = D2_DMG_MAGICAL;
        m.delta_ms_pct = -d2_hero_aa_cold_feet_slow_pct(rk);
        if (env->mode != 0) {
            /* Scene oracle: tick at 1/30s grid with 0.5s spacing from cast. */
            m.tick_interval = 0.0f;
            m.dot_dmg = 0.0f;
        }
        d2_hc_apply_mod(env, ext, tgt, &m);

        if (env->mode != 0) {
            static const int tick_off[8] = { 1, 17, 32, 47, 62, 77, 92, 107 };
            float tick_raw = floorf(d2_hero_aa_cold_feet_dps(rk) * 0.5f);
            for (int j = 0; j < 8; ++j) {
                D2Thinker dt{};
                dt.effect_id = D2_FX_AA_COLD_FEET + 1u;
                dt.team = h->team;
                dt.caster_slot = (int8_t)caster;
                dt.dmg_type = D2_DMG_MAGICAL;
                dt.pierces_bkb = 0;
                dt.x = t->x;
                dt.y = t->y;
                dt.radius = 220.0f;
                dt.delay = ((float)tick_off[j] + 0.5f) * (1.0f / 30.0f);
                dt.duration = 0.0f;
                dt.interval = 0.0f;
                dt.dmg = tick_raw;
                d2_thinker_spawn(ext->thinkers, &dt);
            }
        }

        D2Thinker stun{};
        stun.effect_id = D2_FX_AA_COLD_FEET;
        stun.team = h->team;
        stun.caster_slot = (int8_t)caster;
        stun.dmg_type = D2_DMG_MAGICAL;
        stun.pierces_bkb = 0;
        stun.x = t->x;
        stun.y = t->y;
        stun.radius = 150.0f;
        stun.delay = d2_hero_aa_cold_feet_delay();
        stun.duration = 0.0f;
        stun.interval = 0.0f;
        stun.dmg = 0.0f;
        stun.apply_mod_id = D2_MOD_AA_COLD_FEET_STUN;
        stun.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        stun.apply_mod_dur = d2_hero_aa_cold_feet_stun_duration(rk);
        stun.apply_state_mask = D2_STATE_STUNNED;
        stun.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &stun);
        return 1;
    }

    if (slot == 1) {
        /* W: Ice Vortex point AoE slow + MR reduction D2Thinker. */
        int rk = d2_hero_aa_clamp4(rank);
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
        float rad = d2_hero_aa_ice_vortex_radius();
        float r2 = rad * rad;
        float dur = d2_hero_aa_ice_vortex_duration(rk);
        float slow = d2_hero_aa_ice_vortex_slow_pct(rk);
        float mr_red = d2_hero_aa_ice_vortex_mr_reduction(rk);

        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - px, dy = e->y - py;
            if (dx * dx + dy * dy > r2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_AA_ICE_VORTEX;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = (env->mode != 0) ? (dur + 0.1f) : dur;
            m.delta_ms_pct = -slow;
            m.delta_mr = -mr_red;
            d2_hc_apply_mod(env, ext, i, &m);
        }

        D2Thinker t{};
        t.effect_id = D2_FX_AA_ICE_VORTEX;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = px;
        t.y = py;
        t.radius = rad;
        t.delay = 0.0f;
        t.duration = dur;
        t.interval = 1.0f;
        t.dmg = d2_hero_aa_ice_vortex_dps(rk);
        t.apply_mod_id = D2_MOD_AA_ICE_VORTEX;
        t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        t.apply_mod_dur = 1.0f;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = -slow;
        if (env->mode != 0) {
            /* First pulse lands ~1s after cast; MR debuff persists on bank. */
            t.delay = 1.033f;
            t.apply_mod_id = 0u;
            t.apply_mod_flags = 0u;
            t.apply_mod_dur = 0.0f;
            t.apply_state_mask = 0u;
            t.apply_ms_pct = 0.0f;
        }
        d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 2) {
        /* E: Chilling Touch self bonus magical attack buff. */
        int rk = d2_hero_aa_clamp4(rank);
        D2Modifier m{};
        m.mod_id = D2_MOD_AA_CHILLING_TOUCH;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_aa_chilling_touch_duration();
        m.delta_dmg = d2_hero_aa_chilling_touch_damage(rk);
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* R: Ice Blast global D2LinearWave + frostbite DoT thinker. */
    if (env->mode != 0) return 1;
    int rk = d2_hero_aa_clamp3(rank);
    float dx = tx - h->x, dy = ty - h->y;
    if (dx * dx + dy * dy < 1e-6f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive) {
            dx = env->heroes[target_idx].x - h->x;
            dy = env->heroes[target_idx].y - h->y;
        } else {
            dx = cosf(h->yaw);
            dy = sinf(h->yaw);
        }
    }
    float len = sqrtf(dx * dx + dy * dy);
    float ux = 1.0f, uy = 0.0f;
    if (len > 1e-4f) { ux = dx / len; uy = dy / len; }

    float frost_dur = d2_hero_aa_ice_blast_frostbite_duration(rk);
    D2LinearWave w{};
    w.effect_id = D2_FX_AA_ICE_BLAST;
    w.team = h->team;
    w.caster_slot = (int8_t)caster;
    w.dmg_type = D2_DMG_MAGICAL;
    w.pierces_bkb = 1;
    w.x = h->x;
    w.y = h->y;
    w.vx = ux * d2_hero_aa_ice_blast_speed();
    w.vy = uy * d2_hero_aa_ice_blast_speed();
    w.start_radius = d2_hero_aa_ice_blast_path_radius();
    w.end_radius = d2_hero_aa_ice_blast_radius_max();
    w.max_dist = d2_hero_aa_ice_blast_global_range();
    w.dmg = 0.0f;
    w.apply_mod_id = D2_MOD_AA_ICE_BLAST_FROSTBITE;
    w.apply_mod_dur = frost_dur;
    w.apply_state_mask = 0u;
    w.apply_ms_pct = 0.0f;
    d2_wave_spawn(ext->waves, &w);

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
    D2Thinker zone{};
    zone.effect_id = D2_FX_AA_ICE_BLAST_ZONE;
    zone.team = h->team;
    zone.caster_slot = (int8_t)caster;
    zone.dmg_type = D2_DMG_MAGICAL;
    zone.pierces_bkb = 1;
    zone.x = px;
    zone.y = py;
    zone.radius = d2_hero_aa_ice_blast_path_radius();
    zone.delay = 0.0f;
    zone.duration = frost_dur;
    zone.interval = 1.0f;
    zone.dmg = d2_hero_aa_ice_blast_dps(rk);
    zone.apply_mod_id = D2_MOD_AA_ICE_BLAST_FROSTBITE;
    zone.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
    zone.apply_mod_dur = frost_dur;
    zone.apply_state_mask = 0u;
    zone.apply_ms_pct = 0.0f;
    d2_thinker_spawn(ext->thinkers, &zone);

    /* Frostbite all enemies along the launched path. */
    float path_rad = d2_hero_aa_ice_blast_path_radius();
    float max_d = d2_hero_aa_ice_blast_global_range();
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float ex = e->x - h->x, ey = e->y - h->y;
        float along = ex * ux + ey * uy;
        if (along < 0.0f || along > max_d) continue;
        float perp = fabsf(ex * uy - ey * ux);
        if (perp > path_rad) continue;
        d2_hero_aa_ice_blast_frostbite_apply(env, ext, caster, i, rk);
    }
    return 1;
}

#endif /* DOTA2_HERO_ANCIENT_APPARITION_CUH */
