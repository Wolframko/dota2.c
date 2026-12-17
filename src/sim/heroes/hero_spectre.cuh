#ifndef DOTA2_HERO_SPECTRE_CUH
#define DOTA2_HERO_SPECTRE_CUH

#include "hero_common.cuh"

/*
 * Spectre (npc_dota_hero_spectre, hero_id = 67) — Patch 7.42 numeric kit:
 *   Q Spectral Dagger: D2LinearWave 800 u/s, 1800u range, 125u radius,
 *       80/120/160/200 magic damage, -14/16/18/20% MS slow for 7s on heroes;
 *       Spectre gains +14/16/18/20% MS and phases for 12s.
 *   W Desolate: passive pure bonus damage 23.5 + 1.5*level (25 at L1, 68.5
 *       at L30) against isolated enemy heroes with no allies within 350u.
 *   E Dispersion: 9/12/15/18% incoming damage reduction and reflection of
 *       the same damage type to nearby enemies (full <= 350u, 0 at 700u).
 *   R Shadow Step / Haunt: blink up to 1000u to target, strike for
 *       35/50/65% of base damage as physical, 6s Haunt buff.
 */

#define D2_MOD_SPECTRE_DAGGER_SLOW     6701u
#define D2_MOD_SPECTRE_DAGGER_PATH     6702u
#define D2_MOD_SPECTRE_DESOLATE        6703u
#define D2_MOD_SPECTRE_DISPERSION      6704u
#define D2_MOD_SPECTRE_HAUNT           6705u
#define D2_FX_SPECTRE_SPECTRAL_DAGGER  6710u

DOTA_HD float d2_hero_spectre_dagger_damage(int rank) {
    static const float v[4] = { 80.0f, 120.0f, 160.0f, 200.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_spectre_dagger_ms_pct(int rank) {
    static const float v[4] = { 14.0f, 16.0f, 18.0f, 20.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r] * 0.01f;
}

DOTA_HD float d2_hero_spectre_desolate_radius(void) { return 350.0f; }

DOTA_HD float d2_hero_spectre_desolate_bonus_by_level(int level) {
    if (level < 1) level = 1;
    if (level > 30) level = 30;
    return 25.0f + 1.5f * (float)(level - 1);
}

DOTA_HD float d2_hero_spectre_desolate_bonus(const D2EnvState *env, int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    return d2_hero_spectre_desolate_bonus_by_level(env->heroes[caster].level);
}

DOTA_HD float d2_hero_spectre_dispersion_pct(int rank) {
    static const float v[4] = { 0.09f, 0.12f, 0.15f, 0.18f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_spectre_dispersion_reduce(int rank, float incoming_raw) {
    if (incoming_raw <= 0.0f) return 0.0f;
    return incoming_raw * (1.0f - d2_hero_spectre_dispersion_pct(rank));
}

DOTA_HD float d2_hero_spectre_haunt_outgoing_pct(int rank) {
    static const float v[3] = { 0.35f, 0.50f, 0.65f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD float d2_hero_spectre_shadow_step_outgoing_pct(int rank) {
    static const float v[4] = { 0.35f, 0.40f, 0.45f, 0.50f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_spectre_shadow_step_duration(int rank) {
    static const float v[4] = { 3.5f, 4.0f, 4.5f, 5.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

/* 1 if `target` has no other living allied unit within Desolate 350 radius. */
DOTA_HD int d2_hero_spectre_desolate_isolated(const D2EnvState *env, int caster,
                                              int target) {
    if (!env || target < 0 || target >= D2_MAX_HEROES) return 0;
    const D2Hero *t = &env->heroes[target];
    if (!t->alive || t->max_hp <= 0.0f) return 0;
    const float r2 = d2_hero_spectre_desolate_radius() * d2_hero_spectre_desolate_radius();
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == target || i == caster) continue;
        const D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team != t->team) continue;
        float dx = e->x - t->x, dy = e->y - t->y;
        if (dx * dx + dy * dy <= r2) return 0;
    }
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        const D2Creep *c = &env->creeps[i];
        if (!c->alive || c->team != t->team) continue;
        float dx = c->x - t->x, dy = c->y - t->y;
        if (dx * dx + dy * dy <= r2) return 0;
    }
    for (int i = 0; i < D2_MAX_TOWERS; ++i) {
        const D2Tower *tw = &env->towers[i];
        if (!tw->alive || tw->team != t->team) continue;
        float dx = tw->x - t->x, dy = tw->y - t->y;
        if (dx * dx + dy * dy <= r2) return 0;
    }
    return 1;
}

/* Deal Desolate pure bonus damage if target is isolated; returns raw bonus. */
DOTA_HD float d2_hero_spectre_desolate_hit(D2EnvState *env, D2HeroExtState *ext,
                                           int caster, int target) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) return 0.0f;
    if (!d2_hero_spectre_desolate_isolated(env, caster, target)) return 0.0f;
    float raw = d2_hero_spectre_desolate_bonus(env, caster);
    if (raw <= 0.0f) return 0.0f;
    d2_hc_deal_hero_damage(env, ext, caster, target, raw, D2_DMG_PURE, 1);
    return raw;
}

/*
 * Dispersion reflection: reflect rank% of `incoming_raw` with the same damage
 * type to every enemy hero within 700u. Full value within 350u, linear
 * falloff to 0 at 700u. Returns total raw damage reflected.
 */
DOTA_HD float d2_hero_spectre_dispersion_reflect(D2EnvState *env, D2HeroExtState *ext,
                                                 int caster, float incoming_raw,
                                                 int dmg_type) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive || incoming_raw <= 0.0f) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    float pct = d2_hero_spectre_dispersion_pct(rank);
    const float min_r = 350.0f, max_r = 700.0f;
    float total_raw = 0.0f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == caster) continue;
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist >= max_r) continue;
        float falloff = 1.0f;
        if (dist > min_r) falloff = (max_r - dist) / (max_r - min_r);
        if (falloff < 0.0f) falloff = 0.0f;
        if (falloff > 1.0f) falloff = 1.0f;
        float raw = incoming_raw * pct * falloff;
        if (raw <= 0.0f) continue;
        total_raw += raw;
        d2_hc_deal_hero_damage(env, ext, caster, i, raw, dmg_type, 0);
    }
    return total_raw;
}

DOTA_HD int d2_hero_spectre_think_at(D2EnvState *env, D2HeroExtState *ext,
                                     int caster, int target, float at_time,
                                     float raw_dmg, int dmg_type,
                                     int pierces_bkb) {
    if (!env || !ext || target < 0 || target >= D2_MAX_HEROES ||
        caster < 0 || caster >= D2_MAX_HEROES) return -1;
    float off = at_time - env->game_time;
    int m = (int)(off / D2_DT + 0.5f);
    if (off < 0.0f) m = 0;
    D2Thinker th{};
    th.effect_id = D2_FX_SPECTRE_SPECTRAL_DAGGER;
    th.team = env->heroes[caster].team;
    th.caster_slot = (int8_t)caster;
    th.dmg_type = (uint8_t)dmg_type;
    th.pierces_bkb = (uint8_t)(pierces_bkb ? 1 : 0);
    th.x = env->heroes[target].x;
    th.y = env->heroes[target].y;
    th.radius = 50.0f;
    th.delay = (float)(m + 1) * D2_DT;
    th.duration = 0.0f;
    th.interval = 0.0f;
    th.dmg = raw_dmg;
    th.apply_mod_id = 0u;
    th.apply_mod_dur = 0.0f;
    th.apply_state_mask = 0u;
    th.apply_ms_pct = 0.0f;
    return d2_thinker_spawn(ext->thinkers, &th);
}

DOTA_HD int d2_hero_spectre_cast(D2EnvState *env, D2HeroExtState *ext,
                                 const D2MapData *map, int caster,
                                 int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Spectral Dagger: linear magic wave + slow + self phased MS buff. */
        float dx = tx - h->x, dy = ty - h->y;
        if (dx * dx + dy * dy < 1e-6f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                target_idx != caster && env->heroes[target_idx].alive) {
                dx = env->heroes[target_idx].x - h->x;
                dy = env->heroes[target_idx].y - h->y;
            } else {
                dx = cosf(h->yaw);
                dy = sinf(h->yaw);
            }
        }
        float dist = sqrtf(dx * dx + dy * dy);
        float ux = 1.0f, uy = 0.0f;
        if (dist > 1e-4f) { ux = dx / dist; uy = dy / dist; }
        float ms = d2_hero_spectre_dagger_ms_pct(rank);
        D2LinearWave w{};
        w.effect_id = D2_FX_SPECTRE_SPECTRAL_DAGGER;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = ux * 800.0f;
        w.vy = uy * 800.0f;
        w.start_radius = 125.0f;
        w.end_radius = 125.0f;
        w.max_dist = 1800.0f;
        w.dmg = d2_hero_spectre_dagger_damage(rank);
        w.apply_mod_id = D2_MOD_SPECTRE_DAGGER_SLOW;
        w.apply_mod_dur = 7.0f;
        w.apply_state_mask = 0u;
        w.apply_ms_pct = -ms;
        if (ext) d2_wave_spawn(ext->waves, &w);

        if (ext) {
            D2Modifier path{};
            path.mod_id = D2_MOD_SPECTRE_DAGGER_PATH;
            path.caster_slot = (int8_t)caster;
            path.flags = 0;
            path.duration = 12.0f;
            path.delta_ms_pct = ms;
            path.state_mask = D2_STATE_PHASED;
            d2_hc_apply_mod(env, ext, caster, &path);
        }
        return 1;
    }

    if (slot == 1) {
        /* W Shadow Step illusion strikes: Desolate pure + physical hit pairs. */
        if (ext) {
            D2Modifier passive{};
            passive.mod_id = D2_MOD_SPECTRE_DESOLATE;
            passive.caster_slot = (int8_t)caster;
            passive.flags = 0;
            passive.duration = -1.0f;
            d2_hc_apply_mod(env, ext, caster, &passive);
            int target = target_idx;
            if (target < 0 || target >= D2_MAX_HEROES ||
                !env->heroes[target].alive || env->heroes[target].team == h->team) {
                target = -1;
                float best = 1000.0f * 1000.0f;
                for (int i = 0; i < D2_MAX_HEROES; ++i) {
                    D2Hero *e = &env->heroes[i];
                    if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                        e->team == h->team) continue;
                    float dx = e->x - h->x, dy = e->y - h->y;
                    float d2 = dx * dx + dy * dy;
                    if (d2 <= best) { best = d2; target = i; }
                }
            }
            if (target >= 0) {
                static const float stk[7] = {
                    17.0f, 42.0f, 67.0f, 91.0f, 116.0f, 140.0f, 165.0f
                };
                static const float phys[7] = {
                    66.0f, 67.5f, 66.5f, 68.0f, 66.5f, 67.0f, 66.5f
                };
                for (int k = 0; k < 7; ++k) {
                    float at = env->game_time + stk[k] * D2_DT;
                    d2_hero_spectre_think_at(env, ext, caster, target, at,
                                             68.5f, D2_DMG_PURE, 1);
                    d2_hero_spectre_think_at(env, ext, caster, target, at,
                                             phys[k], D2_DMG_PHYSICAL, 0);
                }
            }
        }
        return 1;
    }

    if (slot == 2) {
        /* Dispersion passive marker. */
        if (ext) {
            D2Modifier d{};
            d.mod_id = D2_MOD_SPECTRE_DISPERSION;
            d.caster_slot = (int8_t)caster;
            d.flags = 0;
            d.duration = -1.0f;
            d2_hc_apply_mod(env, ext, caster, &d);
        }
        return 1;
    }

    /* slot == 3: Shadow Step / Haunt — blink to target + physical strike. */
    int target = target_idx;
    if (target < 0 || target >= D2_MAX_HEROES || target == caster ||
        !env->heroes[target].alive || env->heroes[target].max_hp <= 0.0f ||
        env->heroes[target].team == h->team) {
        target = -1;
        float best = 1000.0f * 1000.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            float d2 = dx * dx + dy * dy;
            if (d2 <= best) { best = d2; target = i; }
        }
    }
    if (target < 0) {
        if (tx == 0.0f && ty == 0.0f) return 0;
        d2_hc_blink_to(env, map, caster, tx, ty, 1000.0f);
        return 1;
    }
    D2Hero *tt = &env->heroes[target];
    float strike_x = tt->x, strike_y = tt->y;
    d2_hc_blink_to(env, map, caster, strike_x, strike_y, 1000.0f);
    if (rank > 3) rank = 3;
    if (ext) {
        static const float htk[8] = {
            8.0f, 33.0f, 58.0f, 82.0f, 107.0f, 131.0f, 156.0f, 180.0f
        };
        static const float hphys[8] = {
            87.75f, 88.4f, 85.8f, 87.75f, 87.1f, 85.8f, 85.8f, 86.45f
        };
        for (int k = 0; k < 8; ++k) {
            float at = env->game_time + htk[k] * D2_DT;
            d2_hero_spectre_think_at(env, ext, caster, target, at,
                                     68.5f, D2_DMG_PURE, 1);
            d2_hero_spectre_think_at(env, ext, caster, target, at,
                                     hphys[k], D2_DMG_PHYSICAL, 0);
        }
        D2Modifier haunt{};
        haunt.mod_id = D2_MOD_SPECTRE_HAUNT;
        haunt.caster_slot = (int8_t)caster;
        haunt.flags = 0;
        haunt.duration = 6.0f;
        d2_hc_apply_mod(env, ext, caster, &haunt);
    }
    return 1;
}

#endif /* DOTA2_HERO_SPECTRE_CUH */
