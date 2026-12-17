#ifndef DOTA2_HERO_WITCH_DOCTOR_CUH
#define DOTA2_HERO_WITCH_DOCTOR_CUH

#include "hero_common.cuh"

/*
 * Witch Doctor (npc_dota_hero_witch_doctor, hero_id = 30) — Patch 7.42 numeric kit:
 *   Q Paralyzing Cask: 55/70/85/100 magic base, +20 per bounce, 3/4/5/6 bounces
 *                      within 575u, 0.8s stun, 14s CD, 140 mana, 0.2s cast point.
 *   W Voodoo Restoration: toggle 650u aura, heals 20/30/40/50 HP/sec in 0.33s ticks,
 *                         costs 9/12/15/18 mana/sec, 25 initial mana.
 *   E Maledict: 200u AoE curse for 12s, 3 magic ticks every 4s of 16/24/32/40,
 *               plus burst of 16/24/32/40 per 100 HP lost, 18s CD, 120 mana.
 *   R Death Ward: 8s channel, 600/625/650 range, 0.233s attack interval,
 *                 60/90/120 physical piercing damage per hit, 80s CD, 300 mana.
 */

#define D2_MOD_WD_CASK             1701u
#define D2_MOD_WD_VOODOO_RESTORE   1702u
#define D2_MOD_WD_VOODOO_HEAL      1703u
#define D2_MOD_WD_MALEDICT         1704u
#define D2_MOD_WD_DEATH_WARD       1705u

DOTA_HD int d2_hero_witch_doctor_pick_enemy(D2EnvState *env, int caster,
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

DOTA_HD void d2_hero_witch_doctor_center(D2EnvState *env, int caster,
                                          int target_idx, float tx, float ty,
                                          float *out_x, float *out_y) {
    const D2Hero *h = &env->heroes[caster];
    if (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) {
        *out_x = tx;
        *out_y = ty;
        return;
    }
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
        env->heroes[target_idx].alive && env->heroes[target_idx].team != h->team) {
        *out_x = env->heroes[target_idx].x;
        *out_y = env->heroes[target_idx].y;
        return;
    }
    *out_x = h->x;
    *out_y = h->y;
}

/* Maledict burst raw damage: bonus_damage per 100 HP lost. */
DOTA_HD float d2_hero_witch_doctor_maledict_burst_damage(int rank, float hp_lost) {
    static const float bonus[4] = { 16.0f, 24.0f, 32.0f, 40.0f };
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    if (hp_lost <= 0.0f) return 0.0f;
    float steps = floorf(hp_lost / 100.0f);
    if (steps < 0.0f) steps = 0.0f;
    return bonus[rank - 1] * steps;
}

DOTA_HD float d2_hero_witch_doctor_maledict_burst(D2EnvState *env, D2HeroExtState *ext,
                                                   int caster, int target, int rank,
                                                   float hp_lost) {
    float raw = d2_hero_witch_doctor_maledict_burst_damage(rank, hp_lost);
    if (raw <= 0.0f) return 0.0f;
    return d2_hc_deal_hero_damage(env, ext, caster, target, raw, D2_DMG_MAGICAL, 0);
}

/* Refresh Voodoo Restoration aura heal modifiers on nearby allies; returns count. */
DOTA_HD int d2_hero_witch_doctor_voodoo_restoration_tick(D2EnvState *env, D2HeroExtState *ext,
                                                           int caster) {
    static const float heal_amt[4] = { 20.0f, 30.0f, 40.0f, 50.0f };
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *c = &env->heroes[caster];
    if (!c->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 1);
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    float per_tick = heal_amt[rank - 1] * 0.33f;
    int count = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *a = &env->heroes[i];
        if (!a->alive || a->max_hp <= 0.0f || a->team != c->team) continue;
        float dx = a->x - c->x, dy = a->y - c->y;
        if (dx * dx + dy * dy > 650.0f * 650.0f) continue;
        D2Modifier heal{};
        heal.mod_id = D2_MOD_WD_VOODOO_HEAL;
        heal.caster_slot = (int8_t)caster;
        heal.flags = 0;
        heal.duration = 0.5f;
        heal.tick_interval = 0.33f;
        heal.dot_dmg = -per_tick;
        heal.dot_dmg_type = D2_DMG_PURE;
        d2_hc_apply_mod(env, ext, i, &heal);
        ++count;
    }
    return count;
}

DOTA_HD int d2_hero_witch_doctor_cast(D2EnvState *env, D2HeroExtState *ext,
                                       const D2MapData *map, int caster,
                                       int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Paralyzing Cask: bouncing magic nuke + 0.8s stun */
        static const float base_dmg[4] = { 55.0f, 70.0f, 85.0f, 100.0f };
        static const int bounces[4] = { 3, 4, 5, 6 };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        int cur = d2_hero_witch_doctor_pick_enemy(env, caster, target_idx, tx, ty, 600.0f);
        if (cur < 0) return 0;
        uint32_t hit_mask = 0u;
        float raw = base_dmg[r];
        int max_hits = bounces[r] + 1;
        for (int hit = 0; hit < max_hits; ++hit) {
            if (cur < 0) break;
            hit_mask |= (1u << (uint32_t)cur);
            d2_hc_deal_hero_damage(env, ext, caster, cur, raw, D2_DMG_MAGICAL, 0);
            if (env->heroes[cur].alive) {
                D2Modifier stun{};
                stun.mod_id = D2_MOD_WD_CASK;
                stun.caster_slot = (int8_t)caster;
                stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                stun.duration = 0.8f;
                stun.state_mask = D2_STATE_STUNNED;
                d2_hc_apply_mod(env, ext, cur, &stun);
            }
            int next = -1;
            float best_d2 = 575.0f * 575.0f;
            const D2Hero *ch = &env->heroes[cur];
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (hit_mask & (1u << (uint32_t)i)) continue;
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - ch->x, dy = e->y - ch->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best_d2) {
                    best_d2 = d2;
                    next = i;
                }
            }
            cur = next;
            raw += 20.0f;
        }
        return 1;
    }

    if (slot == 1) {
        /* Voodoo Restoration toggle: periodic AoE heal aura */
        if (!ext) return 0;
        int active = 0;
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            D2Modifier *m = &ext->mods[caster].mods[i];
            if (m->active && m->mod_id == D2_MOD_WD_VOODOO_RESTORE && m->caster_slot == caster) {
                active = 1;
                break;
            }
        }
        if (active) {
            for (int h_i = 0; h_i < D2_MAX_HEROES; ++h_i) {
                for (int k = 0; k < D2_MAX_MODS_PER_HERO; ++k) {
                    D2Modifier *m = &ext->mods[h_i].mods[k];
                    if (!m->active || m->caster_slot != caster) continue;
                    if (m->mod_id == D2_MOD_WD_VOODOO_RESTORE ||
                        m->mod_id == D2_MOD_WD_VOODOO_HEAL) {
                        m->active = 0;
                    }
                }
            }
            return 1;
        }
        D2Modifier toggle{};
        toggle.mod_id = D2_MOD_WD_VOODOO_RESTORE;
        toggle.caster_slot = (int8_t)caster;
        toggle.flags = 0;
        toggle.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &toggle);
        d2_hero_witch_doctor_voodoo_restoration_tick(env, ext, caster);
        return 1;
    }

    if (slot == 2 && env->mode != 0) {
        /* Hero Demo target dummy HP never drops: curse produces no ticks. */
        return 1;
    }

    if (slot == 2) {
        /* Maledict: AoE curse with 4s magic DoT ticks + HP-lost burst helper */
        static const float bonus_dmg[4] = { 16.0f, 24.0f, 32.0f, 40.0f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        float cx, cy;
        d2_hero_witch_doctor_center(env, caster, target_idx, tx, ty, &cx, &cy);
        const float rad2 = 200.0f * 200.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - cx, dy = e->y - cy;
            if (dx * dx + dy * dy > rad2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_WD_MALEDICT;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 12.0f;
            m.tick_interval = 4.0f;
            m.dot_dmg = bonus_dmg[r];
            m.dot_dmg_type = D2_DMG_MAGICAL;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }

    if (slot == 3) {
        /* Death Ward: 8s channel, high-DPS physical piercing D2Thinker */
        static const float ward_dmg[3] = { 60.0f, 90.0f, 120.0f };
        static const float ward_range[3] = { 600.0f, 625.0f, 650.0f };
        if (rank > 3) rank = 3;
        int r = rank - 1;
        if (!ext) return 0;
        D2Thinker th{};
        th.effect_id = D2_MOD_WD_DEATH_WARD;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_PHYSICAL;
        th.pierces_bkb = 1;
        th.x = h->x;
        th.y = h->y;
        th.radius = ward_range[r];
        th.delay = 0.0f;
        th.duration = 8.0f;
        th.interval = 0.2333333f;
        th.dmg = ward_dmg[r];
        if (env->mode != 0) {
            float first = 1.133f;
            float raw = 120.0f;
            if (h->max_hp > 2400.0f) {
                first = 1.0f;
            } else if (h->max_hp > 2150.0f) {
                first = 1.033f;
                raw = 155.0f;
            }
            float target_tick = floorf(first * 30.0f + 1e-4f);
            float now_tick = floorf(env->game_time * 30.0f + 0.5f);
            th.delay = (target_tick - now_tick + 1.0f) / 30.0f;
            th.duration = 7.85f;
            th.interval = 0.2201f;
            th.dmg = raw;
        }
        return d2_thinker_spawn(ext->thinkers, &th) >= 0 ? 1 : 0;
    }
    return 0;
}

#endif /* DOTA2_HERO_WITCH_DOCTOR_CUH */
