#ifndef DOTA2_HERO_COMMON_CUH
#define DOTA2_HERO_COMMON_CUH

#include "dota2.h"
#include "dota_nav.cuh"
#include "dota_modifiers.cuh"
#include <math.h>
#include <stdint.h>

/*
 * Shared clean-room DOTA_HD helper layer for modular per-hero implementations
 * in src/sim/heroes/hero_<name>.cuh.
 *
 * Every hero header uses ONLY these pure POD helpers + numeric Patch 7.42 tables
 * so all 127 heroes compile cleanly on both CPU (g++ -std=c++17 -Werror) and CUDA (nvcc).
 */

/* D2HeroExtState (modifier/thinker/wave/PRD/ability banks) is defined in
 * include/dota2_ext.h and embedded directly inside D2EnvState. */

/* Secret-shop gated Patch 7.42 completed items (high-tier secret-shop components). */
DOTA_HD int d2_item_requires_secret_shop(int item_id) {
    switch (item_id) {
        case 47: /* Radiance */
        case 49: /* Daedalus */
        case 50: /* Monkey King Bar */
        case 51: /* Butterfly */
        case 52: /* Eye of Skadi */
        case 53: /* Satanic */
        case 54: /* Heart of Tarrasque */
        case 55: /* Assault Cuirass */
        case 56: /* Shiva's Guard */
        case 57: /* Scythe of Vyse */
        case 59: /* Bloodthorn */
        case 61: /* Abyssal Blade */
        case 62: /* Refresher Orb */
        case 64: /* Ethereal Blade */
        case 65: /* Octarine Core */
        case 66: /* Bloodstone */
            return 1;
        default:
            return 0;
    }
}

/* Exact Dota 2 Patch 7.42 armor multiplier: 1 - (0.06 * a) / (1 + 0.06 * |a|) */
DOTA_HD float d2_hc_armor_mult(float armor) {
    float abs_a = fabsf(armor);
    return 1.0f - (0.06f * armor) / (1.0f + 0.06f * abs_a);
}

/* Exact post-mitigation damage calculation matching live Dota 2 7.42 Hero Demo */
DOTA_HD float d2_hc_mitigate_damage(float raw_dmg, int dmg_type, float armor, float mr,
                                    int target_bkb, int pierces_bkb) {
    if (raw_dmg <= 0.0f) return 0.0f;
    if (dmg_type == D2_DMG_PHYSICAL) {
        return raw_dmg * d2_hc_armor_mult(armor);
    }
    if (dmg_type == D2_DMG_PURE) {
        if (target_bkb && !pierces_bkb) return 0.0f;
        return raw_dmg;
    }
    /* Magical: BKB grants +60% magic resistance (multiplicative) in Patch 7.42 unless piercing */
    float eff_mr = mr;
    if (target_bkb && !pierces_bkb) {
        eff_mr = 1.0f - (1.0f - eff_mr) * 0.40f;
    }
    if (eff_mr > 0.99f) eff_mr = 0.99f;
    return raw_dmg * (1.0f - eff_mr);
}

/* Deal spell/attack damage from hero `caster` to hero `target`, returning actual HP dealt */
DOTA_HD float d2_hc_deal_hero_damage(D2EnvState *env, D2HeroExtState *ext,
                                     int caster, int target,
                                     float raw_dmg, int dmg_type, int pierces_bkb) {
    if (target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    D2Hero *th = &env->heroes[target];
    if (!th->alive || th->max_hp <= 0.0f) return 0.0f;
    if (th->aegis_reincarnate_timer > 0.0f) return 0.0f;
    D2ModAggStats agg = ext ? d2_mod_aggregate(&ext->mods[target]) : D2ModAggStats{};
    if (agg.state_mask & D2_STATE_INVULN) return 0.0f;
    int bkb = (th->bkb_timer > 0.0f) || ((agg.state_mask & D2_STATE_BKB) != 0);
    float eff_armor = th->armor + agg.armor;
    float eff_mr = 1.0f - (1.0f - th->magic_resist) * (1.0f - agg.mr);
    float dealt = d2_hc_mitigate_damage(raw_dmg, dmg_type, eff_armor, eff_mr, bkb, pierces_bkb);
    if (dealt <= 0.0f) return 0.0f;
    float prev_hp = th->hp;
    th->hp -= dealt;
    if (th->hp <= 0.0f) {
        if (th->has_aegis) {
            th->has_aegis = 0u;
            th->hp = th->max_hp;
            th->mp = th->max_mp;
            th->alive = 1u;
            th->respawn_timer = 0.0f;
            th->aegis_reincarnate_timer = 5.0f;
            th->moving = 0u;
            th->attack_windup = 0.0f;
            th->cast_windup = 0.0f;
            th->cast_ability = 0;
            th->attack_target_kind = 0;
            th->attack_target_idx = -1;
            env->roshan.aegis_carrier = -1;
            env->roshan.aegis_timer = 0.0f;
            return prev_hp - th->hp;
        }
        th->hp = 0.0f;
        th->alive = 0;
        th->deaths += 1;
        th->respawn_timer = 12.0f + 2.0f * (float)th->level;
        if (caster >= 0 && caster < D2_MAX_HEROES && caster != target) {
            env->heroes[caster].kills += 1;
        }
    }
    return prev_hp - th->hp;
}

/* Apply a modifier spec to hero `target` and mirror key CC timers onto D2Hero */
DOTA_HD int d2_hc_apply_mod(D2EnvState *env, D2HeroExtState *ext,
                            int target, const D2Modifier *spec) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    D2Hero *th = &env->heroes[target];
    if (!th->alive) return 0;
    D2ModAggStats agg = d2_mod_aggregate(&ext->mods[target]);
    int bkb = (th->bkb_timer > 0.0f) || ((agg.state_mask & D2_STATE_BKB) != 0);
    int ok = d2_mod_apply(&ext->mods[target], spec, bkb, agg.status_res);
    if (ok && spec->duration > 0.0f) {
        float eff_dur = spec->duration * (1.0f - agg.status_res);
        if ((spec->state_mask & (D2_STATE_STUNNED | D2_STATE_HEXED)) && eff_dur > th->stun_timer) {
            th->stun_timer = eff_dur;
        }
        if ((spec->state_mask & D2_STATE_SILENCED) && eff_dur > th->silence_timer) {
            th->silence_timer = eff_dur;
        }
        if (spec->delta_ms_pct < 0.0f && eff_dur > th->slow_timer) {
            th->slow_timer = eff_dur;
            float sp = -spec->delta_ms_pct;
            if (sp > th->slow_pct) th->slow_pct = sp;
        }
        if ((spec->state_mask & D2_STATE_BKB) && spec->duration > th->bkb_timer) {
            th->bkb_timer = spec->duration;
        }
    }
    return ok;
}

/* Blink / teleport hero up to `max_dist` toward `(tx, ty)`, snapping to walkable GridNav */
DOTA_HD void d2_hc_blink_to(D2EnvState *env, const D2MapData *map,
                            int caster, float tx, float ty, float max_dist) {
    D2Hero *h = &env->heroes[caster];
    float dx = tx - h->x;
    float dy = ty - h->y;
    float d = sqrtf(dx * dx + dy * dy);
    float nx = tx, ny = ty;
    if (d > max_dist && d > 1e-4f) {
        nx = h->x + (dx / d) * max_dist;
        ny = h->y + (dy / d) * max_dist;
    }
    if (map) {
        d2_nav_find_nearest_walkable(map, nx, ny, &nx, &ny);
        int cx = d2_nav_world_to_cell(nx);
        int cy = d2_nav_world_to_cell(ny);
        h->z = (float)map->elev_grid[cy * D2_NAV_SIZE + cx];
    }
    h->x = nx;
    h->y = ny;
    if (d > 1e-4f) h->yaw = atan2f(dy, dx);
}

/* Heal hero clamped to max_hp */
DOTA_HD float d2_hc_heal(D2EnvState *env, int target, float amount) {
    if (target < 0 || target >= D2_MAX_HEROES || amount <= 0.0f) return 0.0f;
    D2Hero *h = &env->heroes[target];
    if (!h->alive) return 0.0f;
    float before = h->hp;
    h->hp += amount;
    if (h->hp > h->max_hp) h->hp = h->max_hp;
    return h->hp - before;
}

/* Default ability rank from hero level (standard Dota 2 1/3/5/7 or ult 6/12/18) */
DOTA_HD int d2_hc_ability_rank(const D2EnvState *env, const D2HeroExtState *ext,
                               int caster, int slot) {
    if (ext && ext->ability_lvl[caster][slot] > 0) {
        return (int)ext->ability_lvl[caster][slot];
    }
    int lvl = env->heroes[caster].level;
    if (slot == 3) {
        if (lvl >= 18) return 3;
        if (lvl >= 12) return 2;
        if (lvl >= 6)  return 1;
        return 0;
    }
    int r = (lvl + 1) / 2;
    if (r < 1) r = 1;
    if (r > 4) r = 4;
    return r;
}

#endif /* DOTA2_HERO_COMMON_CUH */
