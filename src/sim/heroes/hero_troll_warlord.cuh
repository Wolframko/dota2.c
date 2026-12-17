#ifndef DOTA2_HERO_TROLL_WARLORD_CUH
#define DOTA2_HERO_TROLL_WARLORD_CUH

#include "hero_common.cuh"

/*
 * Troll Warlord (npc_dota_hero_troll_warlord, hero_id = 95) - Patch 7.42 kit:
 *   Q Berserker's Rage: melee/ranged stance toggle (150 vs 500 range),
 *                       +15/25/35/45 MS & 20% ensnare helper.
 *   W Whirling Axes:    melee 450u AoE 75/120/165/210 magic + 60% blind 5s;
 *                       ranged D2LinearWave 950u, 1500 u/s, 100u wide,
 *                       60/80/100/120 magic + 40% slow 2.5/3/3.5/4s.
 *   E Fervor:           passive stacking AS, +15/20/25/30 per stack (max 10).
 *   R Battle Trance:    self +140/170/200 AS, +35% MS, 40/60/80% lifesteal,
 *                       15/20/25% status resist, 6.5s unkillable buff.
 */

#define D2_MOD_TW_RAGE           9501u
#define D2_MOD_TW_MAIM           9502u
#define D2_MOD_TW_BLIND          9503u
#define D2_MOD_TW_AXES_SLOW      9504u
#define D2_MOD_TW_AXES_SELF      9505u
#define D2_MOD_TW_FERVOR         9506u
#define D2_MOD_TW_TRANCE         9507u
#define D2_FX_TW_WHIRLING_AXES   9511u

DOTA_HD float d2_hero_troll_warlord_rage_ms(int rank) {
    static const float v[4] = { 15.0f, 25.0f, 35.0f, 45.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_troll_warlord_rage_armor(int rank) {
    static const float v[4] = { 0.0f, 0.0f, 0.0f, 0.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_troll_warlord_rage_ensnare_chance(int rank) {
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return 0.20f;
}

DOTA_HD float d2_hero_troll_warlord_rage_ensnare_duration(int rank) {
    static const float v[4] = { 0.8f, 1.2f, 1.6f, 2.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_troll_warlord_rage_maim_damage(int rank) {
    static const float v[4] = { 10.0f, 15.0f, 20.0f, 25.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_troll_warlord_rage_maim_slow(int rank) {
    static const float v[4] = { 0.08f, 0.16f, 0.24f, 0.32f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_troll_warlord_rage_maim_duration(int rank) {
    return d2_hero_troll_warlord_rage_ensnare_duration(rank);
}

DOTA_HD float d2_hero_troll_warlord_axes_melee_damage(int rank) {
    static const float v[4] = { 75.0f, 120.0f, 165.0f, 210.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_troll_warlord_axes_blind_pct(int rank) {
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return 0.60f;
}

DOTA_HD float d2_hero_troll_warlord_axes_ranged_damage(int rank) {
    static const float v[4] = { 60.0f, 80.0f, 100.0f, 120.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_troll_warlord_axes_slow_duration(int rank) {
    static const float v[4] = { 2.5f, 3.0f, 3.5f, 4.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_troll_warlord_axes_slow_pct(int rank) {
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return 0.40f;
}

DOTA_HD float d2_hero_troll_warlord_fervor_as(int rank) {
    static const float v[4] = { 15.0f, 20.0f, 25.0f, 30.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD int d2_hero_troll_warlord_fervor_max_stacks(int rank) {
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return 10;
}

DOTA_HD float d2_hero_troll_warlord_trance_as(int rank) {
    static const float v[3] = { 140.0f, 170.0f, 200.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD float d2_hero_troll_warlord_trance_lifesteal(int rank) {
    static const float v[3] = { 0.40f, 0.60f, 0.80f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD float d2_hero_troll_warlord_trance_status_res(int rank) {
    static const float v[3] = { 0.15f, 0.20f, 0.25f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

/* Apply a landed Berserker's Rage maim proc: physical bonus + AS/MS slow. */
DOTA_HD float d2_hero_troll_warlord_maim_proc(D2EnvState *env,
                                              D2HeroExtState *ext,
                                              int caster, int target) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 0);
    if (rank <= 0) return 0.0f;
    D2Hero *e = &env->heroes[target];
    if (!e->alive || e->max_hp <= 0.0f) return 0.0f;
    float dealt = d2_hc_deal_hero_damage(env, ext, caster, target,
                                         d2_hero_troll_warlord_rage_maim_damage(rank),
                                         D2_DMG_PHYSICAL, 0);
    if (e->alive) {
        float slow = d2_hero_troll_warlord_rage_maim_slow(rank);
        D2Modifier m{};
        m.mod_id = D2_MOD_TW_MAIM;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = d2_hero_troll_warlord_rage_maim_duration(rank);
        m.delta_ms_pct = -slow;
        m.delta_as = -slow * 100.0f;
        d2_hc_apply_mod(env, ext, target, &m);
    }
    return dealt;
}

DOTA_HD int d2_hero_troll_warlord_battle_trance_active(const D2EnvState *env,
                                                        const D2HeroExtState *ext,
                                                        int target) {
    (void)env;
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_TW_TRANCE) return 1;
    }
    return 0;
}

DOTA_HD void d2_hero_troll_warlord_battle_trance_guard(D2EnvState *env,
                                                       D2HeroExtState *ext,
                                                       int target) {
    if (!env || !ext || target < 0 || target >= D2_MAX_HEROES) return;
    if (!d2_hero_troll_warlord_battle_trance_active(env, ext, target)) return;
    D2Hero *h = &env->heroes[target];
    if (!h->alive || h->hp <= 1.0f) {
        h->alive = 1;
        h->hp = 1.0f;
    }
}

DOTA_HD int d2_hero_troll_warlord_cast(D2EnvState *env, D2HeroExtState *ext,
                                        const D2MapData *map, int caster,
                                        int slot, float tx, float ty,
                                        int target_idx) {
    (void)map; (void)target_idx;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;
    if (r > (slot == 3 ? 2 : 3)) r = (slot == 3 ? 2 : 3);

    if (slot == 0) {
        /* Berserker's Rage: toggle melee/ranged stance. */
        int melee = 0;
        if (h->attack_range > 0.0f && h->attack_range <= 250.0f) melee = 1;
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            D2Modifier *m = &ext->mods[caster].mods[i];
            if (m->active && m->mod_id == D2_MOD_TW_RAGE) { melee = 1; break; }
        }
        if (melee) {
            for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
                D2Modifier *m = &ext->mods[caster].mods[i];
                if (m->active && m->mod_id == D2_MOD_TW_RAGE) m->active = 0;
            }
            h->attack_range = 500.0f;
        } else {
            h->attack_range = 150.0f;
            D2Modifier m{};
            m.mod_id = D2_MOD_TW_RAGE;
            m.caster_slot = (int8_t)caster;
            m.flags = 0u;
            m.duration = -1.0f;
            m.delta_armor = d2_hero_troll_warlord_rage_armor(rank);
            m.delta_ms_flat = d2_hero_troll_warlord_rage_ms(rank);
            d2_hc_apply_mod(env, ext, caster, &m);
        }
        return 1;
    }

    if (slot == 1) {
        int melee = 0;
        if (h->attack_range > 0.0f && h->attack_range <= 250.0f) melee = 1;
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            const D2Modifier *m = &ext->mods[caster].mods[i];
            if (m->active && m->mod_id == D2_MOD_TW_RAGE) { melee = 1; break; }
        }

        if (melee) {
            /* Melee Whirling Axes: 450u AoE magic + blind. */
            float dmg = d2_hero_troll_warlord_axes_melee_damage(rank);
            float blind = d2_hero_troll_warlord_axes_blind_pct(rank);
            const float rad2 = 450.0f * 450.0f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                if (dx * dx + dy * dy > rad2) continue;
                d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_MAGICAL, 0);
                if (e->alive) {
                    D2Modifier b{};
                    b.mod_id = D2_MOD_TW_BLIND;
                    b.caster_slot = (int8_t)caster;
                    b.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                    b.duration = 5.0f;
                    b.delta_evasion = -blind;
                    d2_hc_apply_mod(env, ext, i, &b);
                }
            }
            D2Modifier self{};
            self.mod_id = D2_MOD_TW_AXES_SELF;
            self.caster_slot = (int8_t)caster;
            self.flags = 0u;
            self.duration = 3.0f;
            d2_hc_apply_mod(env, ext, caster, &self);
            return 1;
        }

        /* Ranged Whirling Axes: D2LinearWave magic + slow. */
        float dx = tx - h->x, dy = ty - h->y;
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
        w.effect_id = D2_FX_TW_WHIRLING_AXES;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = dirx * 1500.0f;
        w.vy = diry * 1500.0f;
        w.start_radius = 50.0f;
        w.end_radius = 50.0f;
        w.max_dist = 950.0f;
        w.dmg = d2_hero_troll_warlord_axes_ranged_damage(rank);
        w.apply_mod_id = D2_MOD_TW_AXES_SLOW;
        w.apply_mod_dur = d2_hero_troll_warlord_axes_slow_duration(rank);
        w.apply_state_mask = 0u;
        w.apply_ms_pct = -d2_hero_troll_warlord_axes_slow_pct(rank);
        d2_wave_spawn(ext->waves, &w);
        return 1;
    }

    if (slot == 2) {
        if (env->mode != 0 && ext) {
            /* Hero Demo melee Whirling Axes (E slot): 450u magic AoE that
             * detonates 0.5s after the cast and blinds for 5s. */
            D2Thinker t{};
            t.effect_id = D2_FX_TW_WHIRLING_AXES;
            t.team = h->team;
            t.caster_slot = (int8_t)caster;
            t.dmg_type = D2_DMG_MAGICAL;
            t.pierces_bkb = 0;
            t.x = h->x;
            t.y = h->y;
            t.radius = 450.0f;
            t.delay = 16.0f / 30.0f;
            t.duration = 0.0f;
            t.interval = 0.0f;
            t.dmg = d2_hero_troll_warlord_axes_melee_damage(rank);
            d2_thinker_spawn(ext->thinkers, &t);
            return 1;
        }
        /* Fervor: add one passive AS stack (max 10). */
        D2Modifier m{};
        m.mod_id = D2_MOD_TW_FERVOR;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_STACK_REFRESH;
        m.duration = -1.0f;
        m.max_stacks = (uint8_t)d2_hero_troll_warlord_fervor_max_stacks(rank);
        m.delta_as = (rank >= 4) ? 30.0f : d2_hero_troll_warlord_fervor_as(rank);
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* slot == 3: Battle Trance self buff. */
    D2Modifier m{};
    m.mod_id = D2_MOD_TW_TRANCE;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_PERSIST_DEATH;
    m.duration = 6.5f;
    m.delta_as = d2_hero_troll_warlord_trance_as(rank);
    m.delta_ms_pct = 0.35f;
    m.delta_status_res = d2_hero_troll_warlord_trance_status_res(rank);
    d2_hc_apply_mod(env, ext, caster, &m);
    (void)r;
    return 1;
}

#endif /* DOTA2_HERO_TROLL_WARLORD_CUH */
