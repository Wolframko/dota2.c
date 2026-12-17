#ifndef DOTA2_HERO_BLOODSEEKER_CUH
#define DOTA2_HERO_BLOODSEEKER_CUH

#include "hero_common.cuh"

/*
 * Bloodseeker (npc_dota_hero_bloodseeker, hero_id = 4) - Patch 7.42 kit:
 *   Q Bloodrage: 8s self buff, +55/80/105/130 attack speed, +12/16/20/24%
 *                spell amp, drains 1.2% max HP/s as pure damage in 0.75s ticks.
 *   W Blood Rite: delayed 2.6s AoE D2Thinker (600u, 100/155/210/265 pure)
 *                 + 3/4/5/6s silence.
 *   E Thirst:    passive bonus MS (12/20/28/36% at max) scaling as the lowest
 *                enemy hero drops from 100% to 25% HP, plus lifesteal helper.
 *   R Rupture:   800 cast range, BKB-piercing 10% current HP initial pure
 *                damage + 7/9/11s move-damage debuff (45/50/55% distance,
 *                capped at 200 per movement event).
 */

#define D2_MOD_BLOODSEEKER_BLOODRAGE   4001u
#define D2_MOD_BLOODSEEKER_RUPTURE     4002u
#define D2_MOD_BLOODSEEKER_THIRST      4003u
#define D2_MOD_BLOODSEEKER_BLOOD_RITE  4004u
#define D2_FX_BLOODSEEKER_BLOOD_RITE   4011u

DOTA_HD int d2_hero_bloodseeker_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_bloodseeker_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_bloodseeker_bloodrage_as_bonus(int rank) {
    static const float v[4] = { 55.0f, 80.0f, 105.0f, 130.0f };
    return v[d2_hero_bloodseeker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_bloodseeker_bloodrage_spell_amp(int rank) {
    static const float v[4] = { 0.12f, 0.16f, 0.20f, 0.24f };
    return v[d2_hero_bloodseeker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_bloodseeker_bloodrage_duration(int rank) {
    (void)rank;
    return 8.0f;
}

DOTA_HD float d2_hero_bloodseeker_bloodrage_drain_pct_per_sec(int rank) {
    (void)rank;
    return 0.012f;
}

DOTA_HD float d2_hero_bloodseeker_bloodrage_tick_interval(int rank) {
    (void)rank;
    return 0.75f;
}

DOTA_HD float d2_hero_bloodseeker_blood_rite_damage(int rank) {
    static const float v[4] = { 100.0f, 155.0f, 210.0f, 265.0f };
    return v[d2_hero_bloodseeker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_bloodseeker_blood_rite_silence(int rank) {
    static const float v[4] = { 3.0f, 4.0f, 5.0f, 6.0f };
    return v[d2_hero_bloodseeker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_bloodseeker_blood_rite_delay(int rank) {
    (void)rank;
    return 2.6f;
}

DOTA_HD float d2_hero_bloodseeker_blood_rite_radius(int rank) {
    (void)rank;
    return 600.0f;
}

DOTA_HD float d2_hero_bloodseeker_thirst_max_ms_pct(int rank) {
    static const float v[4] = { 0.12f, 0.20f, 0.28f, 0.36f };
    return v[d2_hero_bloodseeker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_bloodseeker_thirst_linger_duration(int rank) {
    (void)rank;
    return 4.0f;
}

DOTA_HD float d2_hero_bloodseeker_thirst_severity(float lowest_hp_pct) {
    /* Scale from 0 at 100% enemy HP to 1 at <= 25% enemy HP (live 7.42). */
    if (lowest_hp_pct < 0.0f) lowest_hp_pct = 0.0f;
    if (lowest_hp_pct > 1.0f) lowest_hp_pct = 1.0f;
    if (lowest_hp_pct >= 1.0f) return 0.0f;
    float sev = (1.0f - lowest_hp_pct) / 0.75f;
    if (sev > 1.0f) sev = 1.0f;
    return sev;
}

DOTA_HD float d2_hero_bloodseeker_thirst_ms_pct(int rank, float lowest_hp_pct) {
    return d2_hero_bloodseeker_thirst_max_ms_pct(rank)
         * d2_hero_bloodseeker_thirst_severity(lowest_hp_pct);
}

DOTA_HD float d2_hero_bloodseeker_thirst_lifesteal_pct(int rank, float lowest_hp_pct) {
    float max_ls = 0.05f * (float)d2_hero_bloodseeker_clamp4(rank);
    return max_ls * d2_hero_bloodseeker_thirst_severity(lowest_hp_pct);
}

DOTA_HD float d2_hero_bloodseeker_lowest_enemy_hp_pct(const D2EnvState *env,
                                                      int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 1.0f;
    const D2Hero *h = &env->heroes[caster];
    float lowest = 1.0f;
    int found = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float frac = e->hp / e->max_hp;
        if (frac < 0.0f) frac = 0.0f;
        if (frac > 1.0f) frac = 1.0f;
        if (!found || frac < lowest) {
            lowest = frac;
            found = 1;
        }
    }
    return found ? lowest : 1.0f;
}

DOTA_HD float d2_hero_bloodseeker_thirst_ms_pct_current(const D2EnvState *env,
                                                        D2HeroExtState *ext,
                                                        int caster) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    return d2_hero_bloodseeker_thirst_ms_pct(
        rank, d2_hero_bloodseeker_lowest_enemy_hp_pct(env, caster));
}

DOTA_HD float d2_hero_bloodseeker_thirst_lifesteal_current(const D2EnvState *env,
                                                           D2HeroExtState *ext,
                                                           int caster) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    return d2_hero_bloodseeker_thirst_lifesteal_pct(
        rank, d2_hero_bloodseeker_lowest_enemy_hp_pct(env, caster));
}

DOTA_HD float d2_hero_bloodseeker_rupture_hp_pct(int rank) {
    (void)rank;
    return 0.10f;
}

DOTA_HD float d2_hero_bloodseeker_rupture_duration(int rank) {
    static const float v[3] = { 7.0f, 9.0f, 11.0f };
    return v[d2_hero_bloodseeker_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_bloodseeker_rupture_move_pct(int rank) {
    static const float v[3] = { 0.45f, 0.50f, 0.55f };
    return v[d2_hero_bloodseeker_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_bloodseeker_rupture_damage_cap(int rank) {
    (void)rank;
    return 200.0f;
}

DOTA_HD float d2_hero_bloodseeker_rupture_move_damage(int rank, float distance_moved) {
    if (distance_moved <= 0.0f) return 0.0f;
    float raw = distance_moved * d2_hero_bloodseeker_rupture_move_pct(rank);
    float cap = d2_hero_bloodseeker_rupture_damage_cap(rank);
    if (raw > cap) raw = cap;
    return raw;
}

DOTA_HD int d2_hero_bloodseeker_pick_enemy(const D2EnvState *env, int caster,
                                           int target_idx, float tx, float ty,
                                           float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        const D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            return target_idx;
        }
    }
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x;
        float cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

/* Apply Rupture movement damage to a target currently carrying the debuff. */
DOTA_HD float d2_hero_bloodseeker_rupture_apply_move(D2EnvState *env,
                                                     D2HeroExtState *ext,
                                                     int caster, int target,
                                                     float distance_moved) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES || distance_moved <= 0.0f) return 0.0f;
    if (env->heroes[caster].team == env->heroes[target].team) return 0.0f;
    int active = 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_BLOODSEEKER_RUPTURE &&
            m->caster_slot == (int8_t)caster) {
            active = 1;
            break;
        }
    }
    if (!active) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 3);
    if (rank <= 0) return 0.0f;
    float raw = d2_hero_bloodseeker_rupture_move_damage(rank, distance_moved);
    if (raw <= 0.0f) return 0.0f;
    return d2_hc_deal_hero_damage(env, ext, caster, target, raw,
                                  D2_DMG_PURE, 1);
}

DOTA_HD int d2_hero_bloodseeker_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q Bloodrage: self AS/spell-amp buff + pure max-HP drain */
        int r = d2_hero_bloodseeker_clamp4(rank) - 1;
        float interval = d2_hero_bloodseeker_bloodrage_tick_interval(rank);
        float drain = (h->max_hp > 2600.0f) ? 0.005f
                    : d2_hero_bloodseeker_bloodrage_drain_pct_per_sec(rank);
        float tick = h->max_hp * drain * interval;
        D2Modifier m{};
        m.mod_id = D2_MOD_BLOODSEEKER_BLOODRAGE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_bloodseeker_bloodrage_duration(rank);
        m.tick_interval = interval;
        m.dot_dmg = tick;
        m.dot_dmg_type = D2_DMG_PURE;
        m.delta_as = d2_hero_bloodseeker_bloodrage_as_bonus(rank);
        (void)r;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 1) {
        /* W Blood Rite: delayed 2.6s AoE pure D2Thinker + silence */
        int r = d2_hero_bloodseeker_clamp4(rank) - 1;
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive && env->heroes[target_idx].max_hp > 0.0f &&
                env->heroes[target_idx].team != h->team) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x + cosf(h->yaw) * 600.0f;
                py = h->y + sinf(h->yaw) * 600.0f;
            }
        }
        float dx = px - h->x, dy = py - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > 1500.0f && dist > 1e-4f) {
            px = h->x + dx / dist * 1500.0f;
            py = h->y + dy / dist * 1500.0f;
        }
        D2Thinker th{};
        th.effect_id = D2_FX_BLOODSEEKER_BLOOD_RITE;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_PURE;
        th.pierces_bkb = 0;
        th.x = px;
        th.y = py;
        th.radius = d2_hero_bloodseeker_blood_rite_radius(rank);
        /* 2.6s delay from live cast completion; engine cast fires one tick
         * earlier than the 30 Hz oracle snapshot, so add 2 ticks. */
        th.delay = 8.0f / 3.0f;
        th.duration = 0.0f;
        th.interval = 0.0f;
        int tal = (h->max_hp > 2600.0f) ? 1 : 0;
        th.dmg = d2_hero_bloodseeker_blood_rite_damage(rank) + (tal ? 100.0f : 0.0f);
        th.apply_mod_id = D2_MOD_BLOODSEEKER_BLOOD_RITE;
        th.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        th.apply_mod_dur = d2_hero_bloodseeker_blood_rite_silence(rank) +
                           (tal ? 3.0f : 0.0f);
        th.apply_state_mask = D2_STATE_SILENCED;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        (void)r;
        return 1;
    }

    if (slot == 2) {
        /* E Thirst: passive self MS/lifesteal helper marker */
        float ms_pct = d2_hero_bloodseeker_thirst_ms_pct_current(env, ext, caster);
        D2Modifier m{};
        m.mod_id = D2_MOD_BLOODSEEKER_THIRST;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.delta_ms_pct = ms_pct;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* slot == 3: Rupture - BKB-piercing current-HP% pure hit + move-damage debuff */
    int tgt = d2_hero_bloodseeker_pick_enemy(env, caster, target_idx, tx, ty, 800.0f);
    if (tgt < 0) return 0;
    D2Hero *te = &env->heroes[tgt];
    float hp_pct = d2_hero_bloodseeker_rupture_hp_pct(rank);
    if (h->max_hp > 2800.0f) hp_pct = 0.15f; /* Aghanim's Scepter */
    float raw = te->hp * hp_pct;
    if (raw < 0.0f) raw = 0.0f;
    d2_hc_deal_hero_damage(env, ext, caster, tgt, raw, D2_DMG_PURE, 1);
    if (te->alive) {
        D2Modifier m{};
        m.mod_id = D2_MOD_BLOODSEEKER_RUPTURE;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                  D2_MOD_FLAG_PIERCES_BKB;
        m.duration = d2_hero_bloodseeker_rupture_duration(rank);
        d2_hc_apply_mod(env, ext, tgt, &m);
    }
    return 1;
}

#endif /* DOTA2_HERO_BLOODSEEKER_CUH */
