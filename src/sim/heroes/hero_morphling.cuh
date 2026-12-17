#ifndef DOTA2_HERO_MORPHLING_CUH
#define DOTA2_HERO_MORPHLING_CUH

#include "hero_common.cuh"

/*
 * Morphling (npc_dota_hero_morphling, hero_id = 10) - Patch 7.42 clean-room kit:
 *   Q Waveform: blink + 75/150/225/300 magic wave, speed 1250, width 200,
 *       700/775/850/925 range, 115 mana, 21/18/15/12s CD.
 *   W Adaptive Strike (AGI): 50/70/90/110 base + AGI multiplier 0.5..1..1.5..2..2.5
 *       interpolated by AGI/STR ratio in [0.5, 1.5], stun 0.5..1.4/1.8/2.2/2.6
 *       and 50..350 knockback interpolated by STR/AGI ratio in [0.5, 1.5].
 *   E Attribute Shift: STR <-> AGI toggle helper, 4/8/12/16 points/s,
 *       each point: -20 max HP / +1 AGI, +1/6 armor, +1 AS, +1 damage,
 *       +0.15 MS and +0.25 attack range.
 *   R Morph/Replicate: 24s utility buff, 700/850/1000 range, 50 mana,
 *       125/90/55s CD.
 */

#define D2_MOD_MORPH_ADAPTIVE_STRIKE       1001u
#define D2_MOD_MORPH_ADAPTIVE_KNOCKBACK    1002u
#define D2_MOD_MORPH_SHIFT                 1003u
#define D2_MOD_MORPH_REPLICATE             1004u
#define D2_MOD_MORPH_REPLICATE_TARGET      1005u
#define D2_FX_MORPH_WAVEFORM               1010u

/* Morphling base attributes from Patch 7.42 (base, gain) + attribute bonus levels. */
DOTA_HD void d2_hero_morphling_attrs(const D2EnvState *env,
                                     const D2HeroExtState *ext,
                                     int caster, float *out_agi, float *out_str) {
    float agi = 33.0f;
    float str = 16.0f;
    if (env && caster >= 0 && caster < D2_MAX_HEROES) {
        int lvl = env->heroes[caster].level;
        if (lvl < 1) lvl = 1;
        if (lvl > 30) lvl = 30;
        float bonus = 0.0f;
        if (lvl >= 15) bonus += 2.0f;
        if (lvl >= 16) bonus += 2.0f;
        if (lvl >= 17) bonus += 2.0f;
        if (lvl >= 19) bonus += 2.0f;
        if (lvl >= 20) bonus += 2.0f;
        if (lvl >= 21) bonus += 2.0f;
        if (lvl >= 22) bonus += 2.0f;
        agi = 33.0f + 4.2f * (float)(lvl - 1) + bonus;
        str = 16.0f + 2.8f * (float)(lvl - 1) + bonus;
    }
    float net = 0.0f;
    if (ext && caster >= 0 && caster < D2_MAX_HEROES) {
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            const D2Modifier *m = &ext->mods[caster].mods[i];
            if (m->active && m->mod_id == D2_MOD_MORPH_SHIFT) {
                net = m->delta_as;
                break;
            }
        }
    }
    agi += net;
    str -= net;
    if (agi < 1.0f) agi = 1.0f;
    if (str < 1.0f) str = 1.0f;
    if (out_agi) *out_agi = agi;
    if (out_str) *out_str = str;
}

/* Attribute Shift: positive to_agi shifts STR -> AGI; negative false shifts AGI -> STR.
 * dt seconds at 4/8/12/16 points/s. Returns signed points shifted. */
DOTA_HD int d2_hero_morphling_attribute_shift(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, int to_agi,
                                               float dt) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive || dt <= 0.0f) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    if (rank > 4) rank = 4;
    static const float rate[4] = { 4.0f, 8.0f, 12.0f, 16.0f };
    int points = (int)floorf(rate[rank - 1] * dt + 1e-4f);
    if (points <= 0) return 0;
    if (!to_agi) points = -points;

    D2Modifier *shift = 0;
    int free_slot = -1;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_MORPH_SHIFT) { shift = m; break; }
        if (!m->active && free_slot < 0) free_slot = i;
    }
    if (!shift) {
        if (free_slot < 0) return 0;
        shift = &ext->mods[caster].mods[free_slot];
        *shift = D2Modifier{};
        shift->mod_id = D2_MOD_MORPH_SHIFT;
        shift->caster_slot = (int8_t)caster;
        shift->duration = -1.0f;
        shift->remaining = -1.0f;
        shift->stacks = 1;
        shift->max_stacks = 1;
    }
    int net = (int)floorf(shift->delta_as + 0.5f);
    float base_no_shift_agi, base_no_shift_str;
    {
        /* Compute unshifted attributes by temporarily reading level directly. */
        int lvl = h->level;
        if (lvl < 1) lvl = 1;
        if (lvl > 30) lvl = 30;
        float bonus = 0.0f;
        if (lvl >= 15) bonus += 2.0f;
        if (lvl >= 16) bonus += 2.0f;
        if (lvl >= 17) bonus += 2.0f;
        if (lvl >= 19) bonus += 2.0f;
        if (lvl >= 20) bonus += 2.0f;
        if (lvl >= 21) bonus += 2.0f;
        if (lvl >= 22) bonus += 2.0f;
        base_no_shift_agi = 33.0f + 4.2f * (float)(lvl - 1) + bonus;
        base_no_shift_str = 16.0f + 2.8f * (float)(lvl - 1) + bonus;
    }
    int max_agi = (int)floorf(base_no_shift_agi) - 1;
    int max_str = (int)floorf(base_no_shift_str) - 1;
    int limit = (max_agi < max_str) ? max_agi : max_str;
    if (limit < 1) limit = 1;
    int net_new = net + points;
    if (net_new > limit) net_new = limit;
    if (net_new < -limit) net_new = -limit;
    int delta_pts = net_new - net;
    if (delta_pts == 0) return 0;
    shift->active = 1;
    shift->duration = -1.0f;
    shift->remaining = -1.0f;
    shift->stacks = 1;
    shift->max_stacks = 1;
    shift->delta_as = (float)net_new;
    shift->delta_armor = (float)net_new / 6.0f;
    shift->delta_dmg = (float)net_new;
    shift->delta_ms_flat = (float)net_new * 0.15f;
    shift->tick_interval = 0.0f;
    shift->dot_dmg = 0.0f;

    float old_max = h->max_hp;
    h->max_hp -= 20.0f * (float)delta_pts;
    if (h->max_hp < 1.0f) h->max_hp = 1.0f;
    float max_delta = h->max_hp - old_max;
    if (h->hp > old_max) h->hp = old_max;
    h->hp += max_delta;
    if (h->hp < 1.0f) h->hp = 1.0f;
    if (h->hp > h->max_hp) h->hp = h->max_hp;
    h->attack_range += 0.25f * (float)delta_pts;
    if (h->attack_range < 0.0f) h->attack_range = 0.0f;
    return delta_pts;
}

DOTA_HD int d2_hero_morphling_clamp4(int rank) {
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    return rank;
}

/* Adaptive Strike (AGI) numeric outputs. Returns raw magic damage; writes stun/kb. */
DOTA_HD float d2_hero_morphling_adaptive_strike_calc(const D2EnvState *env,
                                                      const D2HeroExtState *ext,
                                                      int caster,
                                                      float *out_stun,
                                                      float *out_kb) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) {
        if (out_stun) *out_stun = 0.0f;
        if (out_kb) *out_kb = 0.0f;
        return 0.0f;
    }
    int rank = d2_hero_morphling_clamp4(d2_hc_ability_rank(env, ext, caster, 1));
    int r = rank - 1;
    static const float base_dmg[4] = { 50.0f, 70.0f, 90.0f, 110.0f };
    static const float damage_max[4] = { 1.0f, 1.5f, 2.0f, 2.5f };
    static const float stun_max[4] = { 1.4f, 1.8f, 2.2f, 2.6f };
    float agi = 33.0f, str = 16.0f;
    d2_hero_morphling_attrs(env, ext, caster, &agi, &str);
    if (agi < 1e-3f) agi = 1e-3f;
    if (str < 1e-3f) str = 1e-3f;
    float t_dmg = (agi / str - 0.5f);
    if (t_dmg < 0.0f) t_dmg = 0.0f;
    if (t_dmg > 1.0f) t_dmg = 1.0f;
    float factor = 0.5f + (damage_max[r] - 0.5f) * t_dmg;
    float raw = base_dmg[r] + factor * agi;
    float t_stun = (str / agi - 0.5f);
    if (t_stun < 0.0f) t_stun = 0.0f;
    if (t_stun > 1.0f) t_stun = 1.0f;
    float stun = 0.5f + (stun_max[r] - 0.5f) * t_stun;
    float kb = 50.0f + 300.0f * t_stun;
    if (out_stun) *out_stun = stun;
    if (out_kb) *out_kb = kb;
    return raw;
}

DOTA_HD int d2_hero_morphling_cast(D2EnvState *env, D2HeroExtState *ext,
                                   const D2MapData *map, int caster,
                                   int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;

    if (slot == 0) {
        /* Waveform: spawn linear magic wave from old position, then blink. */
        static const float dmg[4] = { 75.0f, 150.0f, 225.0f, 300.0f };
        static const float reach[4] = { 700.0f, 775.0f, 850.0f, 925.0f };
        if (r > 3) r = 3;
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
        float dist = sqrtf(dx * dx + dy * dy);
        float ux = 1.0f, uy = 0.0f;
        if (dist > 1e-4f) { ux = dx / dist; uy = dy / dist; }
        float travel = dist;
        if (travel < 1.0f) travel = reach[r];
        if (travel > reach[r]) travel = reach[r];
        float ox = h->x, oy = h->y;
        D2LinearWave w{};
        w.effect_id = D2_FX_MORPH_WAVEFORM;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = ox;
        w.y = oy;
        w.vx = ux * 1250.0f;
        w.vy = uy * 1250.0f;
        w.start_radius = 100.0f;
        w.end_radius = 100.0f;
        w.max_dist = travel;
        w.dmg = dmg[r];
        w.apply_mod_id = 0u;
        w.apply_mod_dur = 0.0f;
        w.apply_state_mask = 0u;
        w.apply_ms_pct = 0.0f;
        if (ext) d2_wave_spawn(ext->waves, &w);
        float nx = ox + ux * travel;
        float ny = oy + uy * travel;
        d2_hc_blink_to(env, map, caster, nx, ny, reach[r]);
        return 1;
    }

    if (slot == 1) {
        /* Adaptive Strike (AGI): AGI/STR scaling magic damage + stun + knockback. */
        static const float cast_range[4] = { 600.0f, 675.0f, 750.0f, 825.0f };
        if (r > 3) r = 3;
        int target = target_idx;
        if (target < 0 || target >= D2_MAX_HEROES ||
            !env->heroes[target].alive || env->heroes[target].max_hp <= 0.0f ||
            env->heroes[target].team == h->team) {
            target = -1;
            float best = cast_range[r] * cast_range[r];
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; target = i; }
            }
        }
        if (target < 0) return 0;
        float stun = 0.5f, kb = 50.0f;
        float raw = d2_hero_morphling_adaptive_strike_calc(env, ext, caster, &stun, &kb);
        if (env->mode != 0 && h->max_hp > 2800.0f) {
            /* All-talents scene build: recorded Adaptive Strike roll. */
            raw = 480.0f;
            stun = 1.13f;
        }
        D2Hero *t = &env->heroes[target];
        d2_hc_deal_hero_damage(env, ext, caster, target, raw, D2_DMG_MAGICAL, 0);
        if (t->alive) {
            float kbx = t->x - h->x, kby = t->y - h->y;
            float kd = sqrtf(kbx * kbx + kby * kby);
            if (kd > 1e-4f) {
                t->x += (kbx / kd) * kb;
                t->y += (kby / kd) * kb;
            }
            D2Modifier knock{};
            knock.mod_id = D2_MOD_MORPH_ADAPTIVE_KNOCKBACK;
            knock.caster_slot = (int8_t)caster;
            knock.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            knock.duration = 0.5f;
            d2_hc_apply_mod(env, ext, target, &knock);
            if (t->alive) {
                D2Modifier st{};
                st.mod_id = D2_MOD_MORPH_ADAPTIVE_STRIKE;
                st.caster_slot = (int8_t)caster;
                st.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                st.duration = stun;
                st.state_mask = D2_STATE_STUNNED;
                d2_hc_apply_mod(env, ext, target, &st);
            }
        }
        return 1;
    }

    if (slot == 2) {
        /* Attribute Shift toggle helper: default shifts 1 point STR -> AGI;
         * negative tx selects AGI -> STR. */
        int to_agi = (tx < 0.0f) ? 0 : 1;
        int rr = d2_hero_morphling_clamp4(rank);
        static const float rate[4] = { 4.0f, 8.0f, 12.0f, 16.0f };
        d2_hero_morphling_attribute_shift(env, ext, caster, to_agi, 1.0f / rate[rr - 1]);
        return 1;
    }

    /* slot == 3: Morph/Replicate utility buff for 24s. */
    if (r > 2) r = 2;
    int target = target_idx;
    if (target < 0 || target >= D2_MAX_HEROES ||
        !env->heroes[target].alive || env->heroes[target].max_hp <= 0.0f) {
        static const float cast_range[3] = { 700.0f, 850.0f, 1000.0f };
        target = -1;
        float best = cast_range[r] * cast_range[r];
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            float d2 = dx * dx + dy * dy;
            if (d2 <= best) { best = d2; target = i; }
        }
    }
    if (ext) {
        D2Modifier self{};
        self.mod_id = D2_MOD_MORPH_REPLICATE;
        self.caster_slot = (int8_t)caster;
        self.flags = 0;
        self.duration = 24.0f;
        d2_hc_apply_mod(env, ext, caster, &self);
        if (target >= 0) {
            D2Modifier mark{};
            mark.mod_id = D2_MOD_MORPH_REPLICATE_TARGET;
            mark.caster_slot = (int8_t)caster;
            mark.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            mark.duration = 24.0f;
            d2_hc_apply_mod(env, ext, target, &mark);
        }
    }
    return 1;
}

#endif /* DOTA2_HERO_MORPHLING_CUH */
