#ifndef DOTA2_SIM_CUH
#define DOTA2_SIM_CUH
#define D2_SIM_HEADER_INCLUDED

#include "dota2.h"
#include "dota2_vdf_gen.h"
#include "dota2_abilities_742.h"
#include "dota2_innates_742.h"
#include "dota2_ability_specs_742.h"
#include "dota2_talents_742.h"
#include "dota_nav.cuh"
#include "heroes/hero_registry.cuh"
#include "items/item_registry_ext.cuh"
#include "systems/sys_items_742.cuh"
#include "systems/sys_lane_rules.cuh"
#include "systems/sys_objectives_742.cuh"
#include "systems/sys_combat_unified.cuh"
#include <math.h>
#include <stdint.h>

/* Single-source CPU + CUDA Dota 2 simulation core.
 * Pure POD, no STL, no dynamic allocation.  Under nvcc DOTA_HD is
 * __host__ __device__ __forceinline__; under g++/clang it is static inline.
 * This header is intentionally the only place where simulation rules live so
 * CPU and CUDA backends are bit-identical. */

#define D2_SIM_PI               3.14159265358979323846f
#define D2_SIM_TWO_PI           6.28318530717958647692f
#define D2_SIM_LANE_UNIT        0.70710678118654752440f
#define D2_SIM_HIGH_GROUND_Z    200.0f
#define D2_SIM_HERO_VIS_DAY     1800.0f
#define D2_SIM_HERO_VIS_NIGHT   800.0f
#define D2_SIM_TOWER_VIS_DAY    1900.0f
#define D2_SIM_TOWER_VIS_NIGHT  800.0f
#define D2_SIM_CREEP_VIS        750.0f
#define D2_SIM_TICK_PER_DAY     9000    /* 300 s at 30 Hz */
#define D2_SIM_TICK_PER_CYCLE   18000   /* 600 s full day/night */
#define D2_SIM_TICK_PER_WAVE    900     /* 30 s */
#define D2_SIM_TICK_PER_RUNE    3600    /* 120 s */
#define D2_SIM_TICK_MATCH_END   27000   /* 15 min */
#define D2_SIM_TURN_RATE_RAD_PER_003 0.9f

DOTA_HD void d2_sim_zero(void *ptr, unsigned long bytes) {
    uint8_t *p = (uint8_t *)ptr;
    for (unsigned long i = 0; i < bytes; ++i) p[i] = 0u;
}

DOTA_HD uint32_t d2_sim_rand_u32(uint32_t *state) {
    uint32_t x = *state;
    if (x == 0u) x = 0x6C8E9CF5u;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    *state = x;
    return x;
}

DOTA_HD float d2_sim_rand01(uint32_t *state) {
    return (float)(d2_sim_rand_u32(state) >> 8) * (1.0f / 16777216.0f);
}

DOTA_HD int d2_sim_clampi(int v, int lo, int hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

DOTA_HD float d2_sim_clampf(float v, float lo, float hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

DOTA_HD float d2_sim_absf(float v) {
    return v < 0.0f ? -v : v;
}

DOTA_HD float d2_sim_wrap_pi(float a) {
    if (a > D2_SIM_PI) a -= D2_SIM_TWO_PI;
    if (a < -D2_SIM_PI) a += D2_SIM_TWO_PI;
    if (a > D2_SIM_PI) a -= D2_SIM_TWO_PI;
    if (a < -D2_SIM_PI) a += D2_SIM_TWO_PI;
    return a;
}

DOTA_HD float d2_sim_rotate_toward(float *yaw, float target, float max_step) {
    float d = d2_sim_wrap_pi(target - *yaw);
    if (d > max_step) d = max_step;
    else if (d < -max_step) d = -max_step;
    *yaw = d2_sim_wrap_pi(*yaw + d);
    return d2_sim_wrap_pi(target - *yaw);
}

/* ---------------- Shadow Fiend exact Patch 7.42 live-parity rules ---------------- */

#define D2_SIM_DMG_PHYSICAL 0
#define D2_SIM_DMG_MAGICAL  1
#define D2_SIM_DMG_PURE     2
#define D2_SF_PRESENCE_RADIUS 1200.0f
#define D2_SIM_TICK_MATCH_END_5V5 81000 /* 45 min at 30 Hz */
#define D2_SIM_ROSHAN_X (-2400.0f)
#define D2_SIM_ROSHAN_Y 1800.0f
#define D2_SIM_ROSHAN_DAY_X 2900.0f
#define D2_SIM_ROSHAN_DAY_Y (-2500.0f)
#define D2_SIM_ROSHAN_NIGHT_X (-2700.0f)
#define D2_SIM_ROSHAN_NIGHT_Y 2200.0f
#define D2_SIM_CAMP_WAVE_TICKS 1800 /* 60 s at 30 Hz */
#define D2_SIM_BASE_SHOP_RADIUS 900.0f
#define D2_SIM_SECRET_SHOP_RADIUS 600.0f
#define D2_SIM_SECRET_RAD_X (-4700.0f)
#define D2_SIM_SECRET_RAD_Y 1250.0f
#define D2_SIM_SECRET_DIRE_X 4800.0f
#define D2_SIM_SECRET_DIRE_Y (-1350.0f)
#define D2_SIM_GLYPH_CD 300.0f
#define D2_SIM_GLYPH_DUR 7.0f
#define D2_SIM_TP_CHANNEL 3.0f
#define D2_SIM_TP_CD 80.0f
#define D2_SIM_COURIER_BASE_MS 305.0f
#define D2_SIM_COURIER_FLY_MS 390.0f
#define D2_SIM_BARRACKS_MELEE_HP 2200.0f
#define D2_SIM_BARRACKS_RANGED_HP 1300.0f

DOTA_HD int d2_sim_at_secret_shop(float x, float y, float extra_radius) {
    float r = D2_SIM_SECRET_SHOP_RADIUS + extra_radius;
    float r2 = r * r;
    float dx = x - D2_SIM_SECRET_RAD_X, dy = y - D2_SIM_SECRET_RAD_Y;
    if (dx * dx + dy * dy <= r2) return 1;
    dx = x - D2_SIM_SECRET_DIRE_X; dy = y - D2_SIM_SECRET_DIRE_Y;
    if (dx * dx + dy * dy <= r2) return 1;
    return 0;
}

DOTA_HD int d2_sim_at_base_shop(const D2EnvState *env, const D2MapData *map,
                                int hero_slot) {
    if (!env || !map || hero_slot < 0 || hero_slot >= D2_MAX_HEROES) return 0;
    const D2Hero *h = &env->heroes[hero_slot];
    float fx = (h->team == 0u) ? map->rad_fountain_x : map->dire_fountain_x;
    float fy = (h->team == 0u) ? map->rad_fountain_y : map->dire_fountain_y;
    float dx = h->x - fx, dy = h->y - fy;
    return (dx * dx + dy * dy <= D2_SIM_BASE_SHOP_RADIUS * D2_SIM_BASE_SHOP_RADIUS) ? 1 : 0;
}

DOTA_HD int d2_sim_sf_clamp_level(int lvl) {
    if (lvl < 1) return 1;
    if (lvl > 30) return 30;
    return lvl;
}

/* Exact Dota 2 Patch 7.42 experience table (XP needed to advance from level L). */
DOTA_HD float d2_sim_xp_to_next(int lvl) {
    static const float xp_table[31] = {
        0.0f,
        250.0f,   /* 1 -> 2 */
        400.0f,   /* 2 -> 3 */
        550.0f,   /* 3 -> 4 */
        800.0f,   /* 4 -> 5 */
        850.0f,   /* 5 -> 6 */
        925.0f,   /* 6 -> 7 */
        1050.0f,  /* 7 -> 8 */
        1150.0f,  /* 8 -> 9 */
        1225.0f,  /* 9 -> 10 */
        1300.0f,  /* 10 -> 11 */
        1375.0f,  /* 11 -> 12 */
        1450.0f,  /* 12 -> 13 */
        1525.0f,  /* 13 -> 14 */
        1600.0f,  /* 14 -> 15 */
        1675.0f,  /* 15 -> 16 */
        1750.0f,  /* 16 -> 17 */
        1825.0f,  /* 17 -> 18 */
        1900.0f,  /* 18 -> 19 */
        2000.0f,  /* 19 -> 20 */
        2200.0f,  /* 20 -> 21 */
        2400.0f,  /* 21 -> 22 */
        2600.0f,  /* 22 -> 23 */
        2800.0f,  /* 23 -> 24 */
        3000.0f,  /* 24 -> 25 */
        4000.0f,  /* 25 -> 26 */
        5000.0f,  /* 26 -> 27 */
        6000.0f,  /* 27 -> 28 */
        7000.0f,  /* 28 -> 29 */
        8000.0f   /* 29 -> 30 */
    };
    if (lvl < 1) lvl = 1;
    if (lvl >= 30) return 0.0f;
    return xp_table[lvl];
}

/* Live 7.42 attribute bonus: +2 to all attributes at levels 15,16,17,19,20,21,22. */
DOTA_HD int d2_sim_sf_attr_bonus(int lvl) {
    int b = 0;
    if (lvl >= 15) b += 2;
    if (lvl >= 16) b += 2;
    if (lvl >= 17) b += 2;
    if (lvl >= 19) b += 2;
    if (lvl >= 20) b += 2;
    if (lvl >= 21) b += 2;
    if (lvl >= 22) b += 2;
    return b;
}

/* Live client accumulates per-level gains in fp32; keeping that exact order
 * reproduces its floor() outcomes for derived HP/MP/damage (e.g. lvl 6 AGI
 * lands at 42.999996, so base damage is 61 rather than 62). */
DOTA_HD float d2_sim_sf_accum_attr(float base, float gain, int lvl) {
    float v = base;
    for (int l = 1; l < lvl; ++l) v += gain;
    return v + (float)d2_sim_sf_attr_bonus(lvl);
}

DOTA_HD float d2_sim_sf_str(int lvl) {
    return d2_sim_sf_accum_attr(D2_SF_BASE_STR, D2_SF_STR_GAIN,
                                d2_sim_sf_clamp_level(lvl));
}

DOTA_HD float d2_sim_sf_agi(int lvl) {
    return d2_sim_sf_accum_attr(D2_SF_BASE_AGI, D2_SF_AGI_GAIN,
                                d2_sim_sf_clamp_level(lvl));
}

DOTA_HD float d2_sim_sf_int(int lvl) {
    return d2_sim_sf_accum_attr(D2_SF_BASE_INT, D2_SF_INT_GAIN,
                                d2_sim_sf_clamp_level(lvl));
}

DOTA_HD float d2_sim_sf_max_hp(int lvl) {
    return D2_SF_BASE_HP + 20.0f * floorf(d2_sim_sf_str(lvl));
}

DOTA_HD float d2_sim_sf_hp_regen(int lvl) {
    return D2_SF_BASE_HP_REGEN + 0.1f * d2_sim_sf_str(lvl);
}

DOTA_HD float d2_sim_sf_max_mp(int lvl) {
    return D2_SF_BASE_MP + 12.0f * floorf(d2_sim_sf_int(lvl));
}

DOTA_HD float d2_sim_sf_mp_regen(int lvl) {
    return D2_SF_BASE_MANA_REGEN + 0.05f * d2_sim_sf_int(lvl);
}

DOTA_HD float d2_sim_sf_armor(int lvl) {
    return d2_sim_sf_agi(lvl) / 6.0f;
}

DOTA_HD float d2_sim_sf_magic_resist(int lvl) {
    return 0.25f + 0.00125f * d2_sim_sf_int(lvl);
}

DOTA_HD float d2_sim_sf_attack_speed(int lvl) {
    return 100.0f + d2_sim_sf_agi(lvl);
}

DOTA_HD float d2_sim_sf_attack_interval(int lvl) {
    return D2_SF_BAT / (d2_sim_sf_attack_speed(lvl) / 100.0f);
}

DOTA_HD float d2_sim_sf_base_dmg(int lvl) {
    return 19.0f + floorf(d2_sim_sf_agi(lvl));
}

DOTA_HD float d2_sim_sf_soul_dmg_per_soul(int lvl) {
    int l = d2_sim_sf_clamp_level(lvl);
    return D2_SF_NECRO_SOUL_DMG_BASE +
           D2_SF_NECRO_SOUL_DMG_PER6 * (float)(l / 6);
}

DOTA_HD int d2_sim_sf_raze_level(int lvl) {
    if (lvl <= 2) return 1;
    if (lvl <= 4) return 2;
    if (lvl <= 6) return 3;
    return 4;
}

DOTA_HD float d2_sim_sf_raze_damage(int lvl) {
    int r = d2_sim_sf_raze_level(lvl);
    if (r == 1) return 85.0f;   /* D2_SF_RAZE_DAMAGE[0] */
    if (r == 2) return 150.0f;  /* D2_SF_RAZE_DAMAGE[1] */
    if (r == 3) return 215.0f;  /* D2_SF_RAZE_DAMAGE[2] */
    return 280.0f;              /* D2_SF_RAZE_DAMAGE[3] */
}

DOTA_HD float d2_sim_sf_raze_stack_damage(int lvl) {
    int r = d2_sim_sf_raze_level(lvl);
    if (r == 1) return 20.0f;   /* D2_SF_RAZE_STACK_DAMAGE[0] */
    if (r == 2) return 40.0f;   /* D2_SF_RAZE_STACK_DAMAGE[1] */
    if (r == 3) return 60.0f;   /* D2_SF_RAZE_STACK_DAMAGE[2] */
    return 80.0f;               /* D2_SF_RAZE_STACK_DAMAGE[3] */
}

DOTA_HD float d2_sim_sf_raze_slow_pct(int lvl) {
    int r = d2_sim_sf_raze_level(lvl);
    if (r == 1) return 0.12f;
    if (r == 2) return 0.15f;
    if (r == 3) return 0.18f;
    return 0.21f;
}

DOTA_HD int d2_sim_sf_presence_level(int lvl) {
    if (lvl < 4) return 0;
    int r = 1 + (lvl - 4) / 6;
    if (r > 4) r = 4;
    return r;
}

/* Presence of the Dark Lord: -3/-4/-5/-6 enemy armor aura in 1200 radius. */
DOTA_HD float d2_sim_sf_presence_armor_reduction(int lvl) {
    int r = d2_sim_sf_presence_level(lvl);
    if (r <= 0) return 0.0f;
    if (r == 1) return 3.0f;
    if (r == 2) return 4.0f;
    if (r == 3) return 5.0f;
    return 6.0f;
}

DOTA_HD int d2_sim_sf_requiem_level(int lvl) {
    if (lvl >= 18) return 3;
    if (lvl >= 12) return 2;
    if (lvl >= 6) return 1;
    return 0;
}

DOTA_HD float d2_sim_sf_requiem_damage(int lvl) {
    int r = d2_sim_sf_requiem_level(lvl);
    if (r == 1) return 80.0f;   /* D2_SF_REQUIEM_DAMAGE[0] */
    if (r == 2) return 120.0f;  /* D2_SF_REQUIEM_DAMAGE[1] */
    if (r == 3) return 160.0f;  /* D2_SF_REQUIEM_DAMAGE[2] */
    return 0.0f;
}

DOTA_HD float d2_sim_sf_requiem_mana(int lvl) {
    int r = d2_sim_sf_requiem_level(lvl);
    if (r == 1) return 150.0f;  /* D2_SF_REQUIEM_MANA[0] */
    if (r == 2) return 175.0f;  /* D2_SF_REQUIEM_MANA[1] */
    if (r == 3) return 200.0f;  /* D2_SF_REQUIEM_MANA[2] */
    return 150.0f;
}

DOTA_HD float d2_sim_sf_requiem_cd(int lvl) {
    int r = d2_sim_sf_requiem_level(lvl);
    if (r == 1) return 120.0f;  /* D2_SF_REQUIEM_CD[0] */
    if (r == 2) return 110.0f;  /* D2_SF_REQUIEM_CD[1] */
    if (r == 3) return 100.0f;  /* D2_SF_REQUIEM_CD[2] */
    return 120.0f;
}

/* ---------------- Patch 7.42 generic 127-hero stat helpers ---------------- */

DOTA_HD int d2_sim_hero_id_valid(int32_t hero_id) {
    if (hero_id <= 0) return 0;
    int idx = d2_find_hero_742_index(hero_id);
    return D2_ALL_HEROES_742[idx].hero_id == hero_id;
}

DOTA_HD const D2HeroBase742 *d2_sim_hero_base(int32_t hero_id) {
    int idx = d2_find_hero_742_index(hero_id);
    if (D2_ALL_HEROES_742[idx].hero_id != hero_id) idx = 10; /* SF fallback */
    return &D2_ALL_HEROES_742[idx];
}

/* Exact 7.42 attribute accumulation (+2 all attrs at levels 15/16/17/19/20/21/22,
 * except Invoker hero_id=74 who has no attribute bonus levels). */
DOTA_HD float d2_sim_hero_attr_at_level(float base, float gain, int lvl,
                                        int32_t hero_id) {
    int l = d2_sim_sf_clamp_level(lvl);
    float v = base;
    for (int i = 1; i < l; ++i) v += gain;
    if (hero_id != 74) v += (float)d2_sim_sf_attr_bonus(l);
    return v;
}

DOTA_HD float d2_sim_hero_str(int32_t hero_id, int lvl) {
    const D2HeroBase742 *b = d2_sim_hero_base(hero_id);
    return d2_sim_hero_attr_at_level(b->base_str, b->str_gain, lvl, b->hero_id);
}

DOTA_HD float d2_sim_hero_agi(int32_t hero_id, int lvl) {
    const D2HeroBase742 *b = d2_sim_hero_base(hero_id);
    return d2_sim_hero_attr_at_level(b->base_agi, b->agi_gain, lvl, b->hero_id);
}

DOTA_HD float d2_sim_hero_int(int32_t hero_id, int lvl) {
    const D2HeroBase742 *b = d2_sim_hero_base(hero_id);
    return d2_sim_hero_attr_at_level(b->base_int, b->int_gain, lvl, b->hero_id);
}

DOTA_HD float d2_sim_hero_max_hp(int32_t hero_id, int lvl) {
    const D2HeroBase742 *b = d2_sim_hero_base(hero_id);
    return b->base_hp + 20.0f * floorf(d2_sim_hero_str(hero_id, lvl));
}

DOTA_HD float d2_sim_hero_max_mp(int32_t hero_id, int lvl) {
    const D2HeroBase742 *b = d2_sim_hero_base(hero_id);
    if (hero_id == 59) return 0.0f; /* Huskar: Blood Magic innate (0 mana) */
    if (hero_id == 84) return b->base_mp + 6.0f * floorf(d2_sim_hero_str(hero_id, lvl)); /* Ogre Magi: Dumb Luck */
    return b->base_mp + 12.0f * floorf(d2_sim_hero_int(hero_id, lvl));
}

DOTA_HD float d2_sim_hero_armor(int32_t hero_id, int lvl) {
    const D2HeroBase742 *b = d2_sim_hero_base(hero_id);
    return b->base_armor + d2_sim_hero_agi(hero_id, lvl) / 6.0f;
}

DOTA_HD float d2_sim_hero_mr(int32_t hero_id, int lvl) {
    const D2HeroBase742 *b = d2_sim_hero_base(hero_id);
    return b->base_mr / 100.0f + 0.00125f * d2_sim_hero_int(hero_id, lvl);
}

DOTA_HD float d2_sim_hero_base_dmg(int32_t hero_id, int lvl) {
    const D2HeroBase742 *b = d2_sim_hero_base(hero_id);
    float str = floorf(d2_sim_hero_str(hero_id, lvl));
    float agi = floorf(d2_sim_hero_agi(hero_id, lvl));
    float intv = floorf(d2_sim_hero_int(hero_id, lvl));
    float bonus = 0.0f;
    if (b->primary_attr == 0u) bonus = str;
    else if (b->primary_attr == 1u) bonus = agi;
    else if (b->primary_attr == 2u) bonus = intv;
    else bonus = floorf(0.45f * (str + agi + intv) + 1e-5f);
    return 0.5f * (b->base_dmg_min + b->base_dmg_max) + bonus;
}

DOTA_HD float d2_sim_hero_magic_resist(const D2Hero *h) {
    if (h->magic_resist > 0.0f) return h->magic_resist;
    if (h->hero_id == 11 || h->hero_id <= 0) {
        return d2_sim_sf_magic_resist(h->level);
    }
    if (!d2_sim_hero_id_valid(h->hero_id)) {
        return d2_sim_sf_magic_resist(h->level);
    }
    return d2_sim_hero_mr(h->hero_id, h->level);
}

DOTA_HD float d2_sim_hero_attack_interval(const D2Hero *h) {
    if (h->hero_id == 11 || h->hero_id <= 0) {
        return d2_sim_sf_attack_interval(h->level);
    }
    const D2HeroBase742 *b = d2_sim_hero_base(h->hero_id);
    float agi = d2_sim_hero_agi(b->hero_id, h->level);
    float bat = (h->bat > 0.0f) ? h->bat : b->bat;
    return bat / ((100.0f + agi) / 100.0f);
}

DOTA_HD float d2_sim_armor_multiplier(float armor) {
    return 1.0f - (0.06f * armor) / (1.0f + 0.06f * d2_sim_absf(armor));
}

DOTA_HD float d2_sim_magic_multiplier(const D2Hero *h) {
    return 1.0f - d2_sim_hero_magic_resist(h);
}

/* Synchronize stored derived stats with the hero's level and grant any
 * max HP/MP increase to the current pools on level-up. */
DOTA_HD void d2_sim_sf_apply_level(D2Hero *h, int lvl) {
    float old_max_hp = h->max_hp;
    float old_max_mp = h->max_mp;
    int l = d2_sim_sf_clamp_level(lvl);
    h->hero_id = 11;
    h->level = l;
    h->max_hp = d2_sim_sf_max_hp(l);
    h->max_mp = d2_sim_sf_max_mp(l);
    h->armor = d2_sim_sf_armor(l);
    h->base_dmg = d2_sim_sf_base_dmg(l);
    h->attack_range = D2_SF_ATTACK_RANGE;
    h->magic_resist = d2_sim_sf_magic_resist(l);
    h->move_speed = D2_SF_MOVE_SPEED + ((h->items[4] > 0) ? 45.0f : 0.0f);
    h->attack_point = D2_SF_ATTACK_POINT;
    h->bat = D2_SF_BAT;
    h->proj_speed = D2_SF_PROJECTILE_SPEED;
    h->turn_rate = D2_SF_TURN_RATE;
    if (old_max_hp > 0.0f) h->hp += h->max_hp - old_max_hp;
    else h->hp = h->max_hp;
    if (old_max_mp > 0.0f) h->mp += h->max_mp - old_max_mp;
    else h->mp = h->max_mp;
    if (h->hp < 0.0f) h->hp = 0.0f;
    if (h->hp > h->max_hp) h->hp = h->max_hp;
    if (h->mp < 0.0f) h->mp = 0.0f;
    if (h->mp > h->max_mp) h->mp = h->max_mp;
}

DOTA_HD_NOINLINE void d2_sim_hero_apply_level(D2Hero *h, int lvl) {
    if (!h) return;
    int l = d2_sim_sf_clamp_level(lvl);
    if (h->hero_id == 11) {
        d2_sim_sf_apply_level(h, l);
        return;
    }
    if (h->hero_id <= 0) {
        h->hero_id = 11;
        d2_sim_sf_apply_level(h, l);
        return;
    }
    int idx = d2_find_hero_742_index(h->hero_id);
    if (D2_ALL_HEROES_742[idx].hero_id != h->hero_id) {
        h->hero_id = 11;
        d2_sim_sf_apply_level(h, l);
        return;
    }
    const D2HeroBase742 *b = &D2_ALL_HEROES_742[idx];
    const D2HeroInnate742 *inn = d2_find_innate_742(b->hero_id);
    uint16_t iflags = inn ? inn->flags : 0u;
    float old_max_hp = h->max_hp;
    float old_max_mp = h->max_mp;
    int bonus_attr = (iflags & D2_INNATE_NO_BONUS_ATTR_LVLS) ? 0 : d2_sim_sf_attr_bonus(l);
    int ev = l / 2;

    /* Double-precision attributes drive HP/MP/armor/MR/MS/range (exact Source 2 7.42 parity). */
    double s_d = (double)b->base_str + (double)b->str_gain * (double)(l - 1) + (double)bonus_attr;
    double a_d = (double)b->base_agi + (double)b->agi_gain * (double)(l - 1) + (double)bonus_attr;
    double i_d = (iflags & D2_INNATE_ZERO_INT) ? 0.0
               : ((double)b->base_int + (double)b->int_gain * (double)(l - 1) + (double)bonus_attr);
    if (inn && inn->pct_agi_bonus != 0.0f) {
        a_d += (double)inn->pct_agi_bonus * (double)b->base_agi;
    }

    /* Iterative fp32 attribute accumulation drives Source 2 attack-damage floor() outcomes. */
    float s_f = b->base_str;
    float a_f = b->base_agi;
    float i_f = (iflags & D2_INNATE_ZERO_INT) ? 0.0f : b->base_int;
    for (int lv = 1; lv < l; ++lv) {
        s_f += b->str_gain;
        a_f += b->agi_gain;
        if (!(iflags & D2_INNATE_ZERO_INT)) i_f += b->int_gain;
    }
    s_f += (float)bonus_attr;
    a_f += (float)bonus_attr;
    if (!(iflags & D2_INNATE_ZERO_INT)) i_f += (float)bonus_attr;
    if (inn && inn->pct_agi_bonus != 0.0f) {
        a_f += inn->pct_agi_bonus * b->base_agi;
    }

    h->level = l;
    double hp_d = (double)b->base_hp + 20.0 * floor(s_d + 1e-6);
    if (inn && inn->hp_per_even_lvl != 0.0f) hp_d += (double)inn->hp_per_even_lvl * (double)ev;
    h->max_hp = (float)hp_d;

    double mp_d;
    if (iflags & D2_INNATE_NO_MANA) mp_d = 0.0;
    else if (iflags & D2_INNATE_STR_TO_MANA) mp_d = (double)b->base_mp + 6.0 * floor(s_d + 1e-6);
    else mp_d = (double)b->base_mp + 12.0 * floor(i_d + 1e-6);
    h->max_mp = (float)mp_d;

    double armor_d = (double)b->base_armor
                   + (a_d / 6.0) * (1.0 + (inn ? (double)inn->armor_from_agi_pct : 0.0))
                   + (inn ? ((double)inn->flat_armor + (double)inn->armor_per_lvl * (double)(l - 1)) : 0.0);
    h->armor = (float)armor_d;
    h->magic_resist = (float)(((double)b->base_mr + 0.125 * i_d) / 100.0);

    double ms_d = (double)b->move_speed * (1.0 + (inn ? ((double)inn->pct_ms_base + (double)inn->pct_ms_per_lvl * (double)(l - 1)) : 0.0))
                + (inn ? ((double)inn->flat_ms + (double)inn->ms_per_lvl * (double)(l - 1)
                        + (double)inn->ms_per_agi * a_d + (double)inn->ms_from_str_pct * s_d) : 0.0);
    if (inn && inn->int_per_ms > 0.0f) {
        ms_d += ceil(i_d / (double)inn->int_per_ms - 1e-9);
    }

    double rng_d = (double)b->attack_range
                 + (inn ? ((double)inn->flat_range + (double)inn->range_per_lvl * (double)(l - 1)
                         + (double)inn->range_per_agi * a_d + (double)inn->range_per_even_lvl * (double)ev) : 0.0);

    float sum_f32 = (s_f + a_f) + i_f;
    double sum_f = floor((double)sum_f32);
    double attr_dmg = 0.0;
    if (b->primary_attr == 0u) attr_dmg = floor((double)s_f + 1e-9);
    else if (b->primary_attr == 1u) attr_dmg = floor((double)a_f + 1e-9);
    else if (b->primary_attr == 2u) attr_dmg = floor((double)i_f + 1e-9);
    else {
        double coef = 0.45 * (1.0 + (inn ? (double)inn->attr_dmg_pct_bonus : 0.0));
        attr_dmg = floor(coef * sum_f + 1e-9);
    }

    double dmin = (double)b->base_dmg_min + attr_dmg;
    double dmax = (double)b->base_dmg_max + attr_dmg;
    if (inn) {
        double flat = (double)inn->flat_dmg + (double)inn->dmg_per_lvl * (double)(l - 1);
        dmin += flat;
        dmax += flat;
        if (inn->base_dmg_agi_pct != 0.0f) {
            double add = ceil(a_d * (double)inn->base_dmg_agi_pct - 1e-9);
            double swap = ceil(((double)b->base_dmg_min + a_d + add
                                + ((double)b->base_dmg_max - (double)b->base_dmg_min) * 0.5)
                               * (double)inn->base_dmg_swap_pct - 1e-9);
            dmin += add + swap;
            dmax += add + swap;
        }
    }
    double raw = (dmin + dmax) * 0.5;
    if (inn) {
        double pct = (double)inn->pct_dmg_mult + (double)inn->pct_dmg_mult_per_lvl * (double)(l - 1);
        if (pct != 0.0) raw *= (1.0 + pct);
        if (inn->dmg_per_str_base != 0.0f || inn->dmg_per_str_per_lvl != 0.0f) {
            raw += floor(s_d * ((double)inn->dmg_per_str_base + (double)inn->dmg_per_str_per_lvl * (double)(l - 1)) + 1e-9);
        }
        if (inn->dmg_per_hp_pct != 0.0f) {
            raw += hp_d * (double)inn->dmg_per_hp_pct;
        }
    }
    if (inn && inn->dmg_round == 1u) h->base_dmg = (float)ceil(raw - 1e-9);
    else h->base_dmg = (float)floor(raw + 1e-9);

    h->move_speed = (float)ms_d + ((h->items[4] > 0) ? 45.0f : 0.0f);
    h->attack_range = (float)rng_d;
    h->bat = b->bat;
    h->attack_point = b->attack_point;
    h->proj_speed = b->proj_speed;
    h->turn_rate = b->turn_rate;
    if (old_max_hp > 0.0f) h->hp += h->max_hp - old_max_hp;
    else h->hp = h->max_hp;
    if (old_max_mp > 0.0f) h->mp += h->max_mp - old_max_mp;
    else h->mp = h->max_mp;
    if (h->hp < 0.0f) h->hp = 0.0f;
    if (h->hp > h->max_hp) h->hp = h->max_hp;
    if (h->mp < 0.0f) h->mp = 0.0f;
    if (h->mp > h->max_mp) h->mp = h->max_mp;
}

/* Recompute level-derived stats, then reapply all-stats bonuses and inventory
 * passives.  Preserves current HP/MP percentage-equivalent damage state by
 * closing the max-HP/MP deltas exactly as d2_sim_hero_apply_level does. */
DOTA_HD void d2_sim_hero_recompute_stats(D2Hero *h) {
    if (!h) return;
    d2_sim_hero_apply_level(h, h->level);
    if (h->stat_bonus_pts > 0) {
        for (int i = 0; i < h->stat_bonus_pts; ++i) {
            h->max_hp += 44.0f;
            h->hp += 44.0f;
            h->max_mp += 24.0f;
            h->mp += 24.0f;
            h->armor += 0.333333343f;
            h->base_dmg += 2.0f;
        }
    }
    for (int s = 0; s < 6; ++s) {
        if (h->inv_items[s] > 0) d2_item_ext_apply_passives(h, h->inv_items[s]);
    }
    if (h->hp < 0.0f) h->hp = 0.0f;
    if (h->hp > h->max_hp) h->hp = h->max_hp;
    if (h->mp < 0.0f) h->mp = 0.0f;
    if (h->mp > h->max_mp) h->mp = h->max_mp;
}

DOTA_HD float d2_sim_presence_armor_aura(const D2EnvState *env, int team,
                                         float x, float y) {
    if (!env) return 0.0f;
    float best = 0.0f;
    float r2 = D2_SF_PRESENCE_RADIUS * D2_SF_PRESENCE_RADIUS;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *eh = &env->heroes[i];
        if (eh->max_hp <= 0.0f || !eh->alive || (int)eh->team == team) continue;
        float red = d2_sim_sf_presence_armor_reduction(eh->level);
        if (red <= 0.0f) continue;
        float dx = eh->x - x;
        float dy = eh->y - y;
        if (dx * dx + dy * dy <= r2 && red > best) best = red;
    }
    return best;
}

DOTA_HD float d2_sim_effective_hero_armor(const D2EnvState *env, int target_slot) {
    const D2Hero *t = &env->heroes[target_slot];
    return t->armor - d2_sim_presence_armor_aura(env, (int)t->team, t->x, t->y);
}

DOTA_HD int d2_sim_agents_per_env(int mode) {
    return (mode == D2_MODE_1V1_SF) ? 2 : 10;
}

DOTA_HD int d2_sim_agent_to_slot(int mode, int agent) {
    if (mode == D2_MODE_1V1_SF) {
        if (agent == 0) return 0;
        if (agent == 1) return 5;
        return -1;
    }
    if (agent >= 0 && agent < D2_MAX_HEROES) return agent;
    return -1;
}

DOTA_HD int d2_sim_is_day(int tick) {
    int phase = tick % D2_SIM_TICK_PER_CYCLE;
    if (phase < 0) phase += D2_SIM_TICK_PER_CYCLE;
    return phase < D2_SIM_TICK_PER_DAY ? 1 : 0;
}

/* ---------------- Synthetic Mid Map (-8192..8192, 256x256 NavGrid) ---------------- */

DOTA_HD void d2_sim_init_synthetic_map(D2MapData *map) {
    d2_sim_zero(map, (unsigned long)sizeof(D2MapData));
    map->magic = D2_MAP_MAGIC;
    map->version = 1u;
    map->nav_size = (uint32_t)D2_NAV_SIZE;

    map->rad_fountain_x = -6600.0f;
    map->rad_fountain_y = -6600.0f;
    map->dire_fountain_x = 6600.0f;
    map->dire_fountain_y = 6600.0f;
    map->rad_mid_t1_x = -2400.0f;
    map->rad_mid_t1_y = -2400.0f;
    map->dire_mid_t1_x = 2400.0f;
    map->dire_mid_t1_y = 2400.0f;
    map->rune_top_x = -900.0f;
    map->rune_top_y = 900.0f;
    map->rune_bot_x = 900.0f;
    map->rune_bot_y = -900.0f;

    int tree_count = 0;
    for (int cy = 0; cy < D2_NAV_SIZE; ++cy) {
        float y = -D2_MAP_HALF + ((float)cy + 0.5f) * D2_NAV_CELL;
        for (int cx = 0; cx < D2_NAV_SIZE; ++cx) {
            float x = -D2_MAP_HALF + ((float)cx + 0.5f) * D2_NAV_CELL;
            float s = x + y;       /* along mid diagonal: negative Radiant, positive Dire */
            float d = x - y;       /* perpendicular to mid lane */
            uint8_t flags = 1u;    /* bit 0 walkable */
            int16_t z = 128;       /* low ground */

            if (d2_sim_absf(s) < 360.0f) {
                z = 0;
                flags |= 4u;       /* bit 2 river */
            } else if (d2_sim_absf(s) >= 3000.0f) {
                z = 256;           /* Radiant / Dire mid highground */
            }

            uint32_t hsh = ((uint32_t)cx * 73856093u) ^ ((uint32_t)cy * 19349663u);
            hsh ^= hsh >> 13;
            hsh *= 0x85ebca6bu;
            hsh ^= hsh >> 16;
            if (d2_sim_absf(d) > 1900.0f && d2_sim_absf(s) > 420.0f &&
                tree_count < D2_MAX_TREES && (hsh % 25u) == 0u) {
                flags = 2u;        /* bit 1 tree, not walkable */
                float jx = ((float)((hsh >> 8) & 31u) / 31.0f - 0.5f) * 40.0f;
                float jy = ((float)((hsh >> 16) & 31u) / 31.0f - 0.5f) * 40.0f;
                map->tree_x[tree_count] = x + jx;
                map->tree_y[tree_count] = y + jy;
                ++tree_count;
            }

            map->walk_grid[cy * D2_NAV_SIZE + cx] = flags;
            map->elev_grid[cy * D2_NAV_SIZE + cx] = z;
        }
    }
    map->num_trees = (uint32_t)tree_count;
}

DOTA_HD int d2_sim_cell_index(const D2MapData *map, float x, float y) {
    (void)map;
    int cx = (int)floorf((x + D2_MAP_HALF) / D2_NAV_CELL);
    int cy = (int)floorf((y + D2_MAP_HALF) / D2_NAV_CELL);
    cx = d2_sim_clampi(cx, 0, D2_NAV_SIZE - 1);
    cy = d2_sim_clampi(cy, 0, D2_NAV_SIZE - 1);
    return cy * D2_NAV_SIZE + cx;
}

DOTA_HD float d2_sim_map_z(const D2MapData *map, float x, float y) {
    return (float)map->elev_grid[d2_sim_cell_index(map, x, y)];
}

DOTA_HD int d2_sim_walkable(const D2MapData *map, float x, float y) {
    if (x < -D2_MAP_HALF || x > D2_MAP_HALF || y < -D2_MAP_HALF || y > D2_MAP_HALF) return 0;
    uint8_t f = map->walk_grid[d2_sim_cell_index(map, x, y)];
    return (f & 1u) != 0u;
}

DOTA_HD int d2_sim_move_unit(const D2MapData *map, float *x, float *y, float nx, float ny) {
    if (d2_sim_walkable(map, nx, ny)) { *x = nx; *y = ny; return 1; }
    if (d2_sim_walkable(map, nx, *y)) { *x = nx; return 1; }
    if (d2_sim_walkable(map, *x, ny)) { *y = ny; return 1; }
    return 0;
}

/* Find the nearest walkable NavGrid cell center for a coordinate that sits
 * inside blocked terrain (base/fountain geometry, trees, cliffs, water).
 * If (x, y) is already walkable it is returned unchanged. Returns 1 when the
 * coordinate was relocated onto a walkable cell center, 0 otherwise. */
DOTA_HD int d2_sim_find_nearest_walkable(const D2MapData *map, float x, float y,
                                         float *out_x, float *out_y) {
    if (d2_sim_walkable(map, x, y)) {
        if (out_x) *out_x = x;
        if (out_y) *out_y = y;
        return 0;
    }
    int cx = (int)floorf((x + D2_MAP_HALF) / D2_NAV_CELL);
    int cy = (int)floorf((y + D2_MAP_HALF) / D2_NAV_CELL);
    if (cx < 0) cx = 0;
    if (cx >= D2_NAV_SIZE) cx = D2_NAV_SIZE - 1;
    if (cy < 0) cy = 0;
    if (cy >= D2_NAV_SIZE) cy = D2_NAV_SIZE - 1;
    for (int r = 1; r <= 16; ++r) {
        int found = 0;
        int best_d2 = 0x7fffffff;
        int best_dx = 0, best_dy = 0;
        for (int dy = -r; dy <= r; ++dy) {
            for (int dx = -r; dx <= r; ++dx) {
                if (dx > -r && dx < r && dy > -r && dy < r) continue;
                int nx = cx + dx;
                int ny = cy + dy;
                if (nx < 0 || nx >= D2_NAV_SIZE || ny < 0 || ny >= D2_NAV_SIZE) continue;
                if (!(map->walk_grid[ny * D2_NAV_SIZE + nx] & 1u)) continue;
                int d2 = dx * dx + dy * dy;
                if (!found || d2 < best_d2) {
                    found = 1;
                    best_d2 = d2;
                    best_dx = dx;
                    best_dy = dy;
                }
            }
        }
        if (found) {
            if (out_x) {
                *out_x = -D2_MAP_HALF + ((float)(cx + best_dx) + 0.5f) * D2_NAV_CELL;
            }
            if (out_y) {
                *out_y = -D2_MAP_HALF + ((float)(cy + best_dy) + 0.5f) * D2_NAV_CELL;
            }
            return 1;
        }
    }
    if (out_x) *out_x = x;
    if (out_y) *out_y = y;
    return 0;
}

/* Steer a unit by step_len along (ux, uy), sliding along obstacles and
 * trying rotated headings (closest to the desired heading on the wall's
 * open side first). If the unit is standing inside blocked terrain, nudge
 * it toward the nearest walkable cell center instead of letting it freeze
 * forever. Returns 1 if the position changed. */
DOTA_HD int d2_sim_move_step_goal(const D2MapData *map, float *x, float *y,
                                  float ux, float uy, float step_len,
                                  float goal_x, float goal_y) {
    if (!x || !y || step_len <= 0.0f) return 0;
    float len = sqrtf(ux * ux + uy * uy);
    if (!(len > 1.0e-6f)) return 0;
    float inv_len = 1.0f / len;
    ux *= inv_len;
    uy *= inv_len;

    if (!d2_sim_walkable(map, *x, *y)) {
        float wx = *x, wy = *y;
        d2_sim_find_nearest_walkable(map, *x, *y, &wx, &wy);
        float bx = wx - *x;
        float by = wy - *y;
        float bd = sqrtf(bx * bx + by * by);
        if (bd > 1.0e-4f) {
            float move = (step_len < bd) ? step_len : bd;
            float inv_bd = move / bd;
            *x += bx * inv_bd;
            *y += by * inv_bd;
            return 1;
        }
    }

    float nx = *x + ux * step_len;
    float ny = *y + uy * step_len;
    if (d2_sim_walkable(map, nx, ny)) { *x = nx; *y = ny; return 1; }

    /* Left (+90 deg, CCW) obstacle tangent; follow a consistent side so
     * sliding never oscillates against the goal line. goal_x/goal_y are
     * kept in the signature for callers that bias initial side selection. */
    (void)goal_x; (void)goal_y;
    int side = 1;
    float ptx = -uy;
    float pty = ux;

    /* Axis-aligned wall slides, unless they would undo the chosen tangent. */
    if (ux > 0.2f || ux < -0.2f) {
        float dot_t = ux * ptx;
        if (dot_t >= -1.0e-4f) {
            nx = *x + ux * step_len;
            ny = *y;
            if (d2_sim_walkable(map, nx, ny)) { *x = nx; return 1; }
        }
    }
    if (uy > 0.2f || uy < -0.2f) {
        float dot_t = uy * pty;
        if (dot_t >= -1.0e-4f) {
            nx = *x;
            ny = *y + uy * step_len;
            if (d2_sim_walkable(map, nx, ny)) { *y = ny; return 1; }
        }
    }

    /* Rotated steering angles: 30/60/90/120 deg, trying the open side first. */
    for (int pass = 0; pass < 2; ++pass) {
        float sign = (pass == 0) ? (float)side : (float)(-side);
        for (int ai = 0; ai < 6; ++ai) {
            float ca, sa_mag;
            if (ai == 0) { ca = 0.8660254f; sa_mag = 0.5f; }
            else if (ai == 1) { ca = 0.5f; sa_mag = 0.8660254f; }
            else if (ai == 2) { ca = 0.0f; sa_mag = 1.0f; }
            else if (ai == 3) { ca = -0.5f; sa_mag = 0.8660254f; }
            else if (ai == 4) { ca = -0.8660254f; sa_mag = 0.5f; }
            else { ca = -1.0f; sa_mag = 0.0f; }
            float sa = sa_mag * sign;
            float rx = ux * ca - uy * sa;
            float ry = ux * sa + uy * ca;
            float cx = *x + rx * step_len;
            float cy = *y + ry * step_len;
            if (d2_sim_walkable(map, cx, cy)) {
                *x = cx;
                *y = cy;
                return 1;
            }
        }
    }
    return 0;
}

DOTA_HD int d2_sim_move_step(const D2MapData *map, float *x, float *y,
                              float ux, float uy, float step_len) {
    float len = sqrtf(ux * ux + uy * uy);
    if (!(len > 1.0e-6f)) return 0;
    float gx = *x + ux * (1.0f / len);
    float gy = *y + uy * (1.0f / len);
    return d2_sim_move_step_goal(map, x, y, ux, uy, step_len, gx, gy);
}

DOTA_HD int d2_sim_los_clear(const D2MapData *map, float x0, float y0, float x1, float y1) {
    float dx = x1 - x0;
    float dy = y1 - y0;
    float dist2 = dx * dx + dy * dy;
    if (dist2 < 1.0f) return 1;
    float dist = sqrtf(dist2);
    int steps = (int)(dist * (1.0f / 24.0f)) + 1;
    if (steps > 256) steps = 256;
    float inv = 1.0f / (float)steps;
    for (int i = 1; i < steps; ++i) {
        float t = (float)i * inv;
        float x = x0 + dx * t;
        float y = y0 + dy * t;
        uint8_t f = map->walk_grid[d2_sim_cell_index(map, x, y)];
        if (f & 2u) return 0;
    }
    return 1;
}

DOTA_HD int d2_sim_source_sees(const D2MapData *map,
                               float sx, float sy, float sz, float vis_radius,
                               float tx, float ty, float tz) {
    float dx = tx - sx;
    float dy = ty - sy;
    if (dx * dx + dy * dy > vis_radius * vis_radius) return 0;
    /* Units on lower ground cannot see uphill onto mid highground clifftops. */
    if (tz > sz + 32.0f && tz >= D2_SIM_HIGH_GROUND_Z) return 0;
    return d2_sim_los_clear(map, sx, sy, tx, ty);
}

DOTA_HD int d2_sim_source_sees_env(const D2EnvState *env, const D2MapData *map,
                                   float sx, float sy, float sz, float vis_radius,
                                   float tx, float ty, float tz) {
    float dx = tx - sx;
    float dy = ty - sy;
    if (dx * dx + dy * dy > vis_radius * vis_radius) return 0;
    if (tz > sz + 32.0f && tz >= D2_SIM_HIGH_GROUND_Z) return 0;
    if (env && env->real.lane_rules.cut_count > 0) {
        return !d2_lane_los_blocked_by_live_trees(map, &env->real.lane_rules, sx, sy, tx, ty);
    }
    return d2_sim_los_clear(map, sx, sy, tx, ty);
}

DOTA_HD int d2_sim_team_sees_point(const D2EnvState *env, const D2MapData *map,
                                   int team, float tx, float ty, float tz, int day) {
    float tower_r = day ? D2_SIM_TOWER_VIS_DAY : D2_SIM_TOWER_VIS_NIGHT;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *h = &env->heroes[i];
        if (h->max_hp <= 0.0f || !h->alive || (int)h->team != team) continue;
        float hero_r = day ? D2_SIM_HERO_VIS_DAY : D2_SIM_HERO_VIS_NIGHT;
        if (env->mode == D2_MODE_5V5 && h->hero_id > 0) {
            const D2HeroMeta742 *meta = d2_find_hero_meta_742(h->hero_id);
            if (meta) hero_r = day ? meta->vis_day : meta->vis_night;
        }
        if (d2_sim_source_sees_env(env, map, h->x, h->y, h->z, hero_r, tx, ty, tz)) return 1;
    }
    for (int i = 0; i < env->num_towers; ++i) {
        const D2Tower *t = &env->towers[i];
        if (!t->alive || (int)t->team != team) continue;
        if (d2_sim_source_sees_env(env, map, t->x, t->y, t->z, tower_r, tx, ty, tz)) return 1;
    }
    for (int i = 0; i < D2_MAX_WARDS; ++i) {
        const D2Ward *w = &env->wards[i];
        if (!w->active || (int)w->team != team) continue;
        float wr = (w->ward_type == 0u) ? 1600.0f : 1000.0f;
        float wz = d2_sim_map_z(map, w->x, w->y);
        if (d2_sim_source_sees_env(env, map, w->x, w->y, wz, wr, tx, ty, tz)) return 1;
    }
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        const D2Creep *c = &env->creeps[i];
        if (!c->alive || (int)c->team != team) continue;
        if (d2_sim_source_sees_env(env, map, c->x, c->y, c->z, D2_SIM_CREEP_VIS, tx, ty, tz)) return 1;
    }
    if (env->mode == D2_MODE_5V5) {
        if (d2_obj_watcher_sees_point(&env->real.objectives, team, tx, ty)) return 1;
        if (d2_obj_outpost_sees_point(&env->real.objectives, team, tx, ty)) return 1;
        for (int i = 0; i < D2_MAX_SUMMONS; ++i) {
            const D2Summon *s = &env->real.summons.summons[i];
            if (!s->alive || (int)s->team != team) continue;
            float sr = day ? (s->vis_day > 0.0f ? s->vis_day : 800.0f)
                           : (s->vis_night > 0.0f ? s->vis_night : 400.0f);
            if (d2_sim_source_sees_env(env, map, s->x, s->y, s->z, sr, tx, ty, tz)) return 1;
        }
    }
    return 0;
}

/* True sight on an invisible hero: enemy Sentry ward within 1000u, enemy
 * Tower within 700u, or Dust of Appearance reveal timer. */
DOTA_HD int d2_sim_hero_revealed_by_enemy(const D2EnvState *env, const D2Hero *h) {
    if (!env || !h) return 0;
    int slot = (int)(h - env->heroes);
    if (slot >= 0 && slot < D2_MAX_HEROES && env->real.inv742[slot].dust_reveal_timer > 0.0f) return 1;
    for (int i = 0; i < D2_MAX_WARDS; ++i) {
        const D2Ward *w = &env->wards[i];
        if (!w->active || w->ward_type != 1u || w->team == h->team) continue;
        float dx = h->x - w->x, dy = h->y - w->y;
        if (dx * dx + dy * dy <= 1000.0f * 1000.0f) return 1;
    }
    for (int i = 0; i < env->num_towers; ++i) {
        const D2Tower *t = &env->towers[i];
        if (!t->alive || t->team == h->team) continue;
        float dx = h->x - t->x, dy = h->y - t->y;
        if (dx * dx + dy * dy <= 700.0f * 700.0f) return 1;
    }
    return 0;
}

DOTA_HD void d2_sim_compute_vis(const D2EnvState *env, const D2MapData *map,
                                int team, int day, uint8_t *hero_vis,
                                uint8_t *creep_vis, uint8_t *tower_vis) {
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *h = &env->heroes[i];
        uint8_t v = 0u;
        if (h->max_hp > 0.0f && h->alive) {
            if ((int)h->team == team) v = 1u;
            else if (h->invis) {
                if (d2_sim_hero_revealed_by_enemy(env, h)) v = 1u;
            } else if (d2_sim_team_sees_point(env, map, team, h->x, h->y, h->z, day)) v = 1u;
        }
        hero_vis[i] = v;
    }
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        const D2Creep *c = &env->creeps[i];
        uint8_t v = 0u;
        if (c->alive) {
            if ((int)c->team == team) v = 1u;
            else if (d2_sim_team_sees_point(env, map, team, c->x, c->y, c->z, day)) v = 1u;
        }
        creep_vis[i] = v;
    }
    for (int i = 0; i < D2_MAX_TOWERS; ++i) {
        const D2Tower *t = &env->towers[i];
        uint8_t v = 0u;
        if (i < env->num_towers && t->alive) {
            if ((int)t->team == team) v = 1u;
            else if (d2_sim_team_sees_point(env, map, team, t->x, t->y, t->z, day)) v = 1u;
        }
        tower_vis[i] = v;
    }
}

DOTA_HD void d2_sim_update_vis(D2EnvState *env, const D2MapData *map) {
    int day = d2_sim_is_day(env->tick);
    uint8_t hv[2][D2_MAX_HEROES];
    uint8_t cv[2][D2_MAX_CREEPS];
    uint8_t tv[2][D2_MAX_TOWERS];
    for (int t = 0; t < 2; ++t) {
        d2_sim_compute_vis(env, map, t, day, hv[t], cv[t], tv[t]);
    }
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *h = &env->heroes[i];
        if (h->max_hp <= 0.0f) { h->vis_mask = 0u; h->revealed = 0u; continue; }
        if (h->invis) h->revealed = (uint8_t)(d2_sim_hero_revealed_by_enemy(env, h) ? 1u : 0u);
        else h->revealed = 0u;
        uint8_t m = 0u;
        if (hv[0][i]) m |= 1u;
        if (hv[1][i]) m |= 2u;
        h->vis_mask = m;
    }
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        D2Creep *c = &env->creeps[i];
        if (!c->alive) { c->vis_mask = 0u; continue; }
        uint8_t m = 0u;
        if (cv[0][i]) m |= 1u;
        if (cv[1][i]) m |= 2u;
        c->vis_mask = m;
    }
}

DOTA_HD void d2_sim_update_fow(D2EnvState *env, const D2MapData *map) {
    d2_sim_update_vis(env, map);
}

/* ---------------- Rewards / progression ---------------- */

DOTA_HD void d2_sim_add_reward(D2EnvState *env, int team, float value) {
    if (team != 0 && team != 1) return;
    env->step_reward[team] += value;
    env->step_reward[1 - team] -= value;
}

DOTA_HD float d2_sim_hero_mspeed(const D2Hero *h) {
    float ms = h->move_speed;
    if (h->raze_stacks > 0 && h->raze_stack_timer > 0.0f) {
        float slow = d2_sim_sf_raze_slow_pct(h->level) * (float)h->raze_stacks;
        if (slow > 0.95f) slow = 0.95f;
        ms *= (1.0f - slow);
    }
    if (h->slow_timer > 0.0f && h->slow_pct > 0.0f) {
        float slow = h->slow_pct;
        if (slow > 0.95f) slow = 0.95f;
        ms *= (1.0f - slow);
    }
    return ms;
}

DOTA_HD void d2_sim_add_xp(D2Hero *h, float xp_add) {
    if (h->max_hp <= 0.0f) return;
    h->xp += xp_add;
    while (h->level < 30) {
        float need = d2_sim_xp_to_next(h->level);
        if (need <= 0.0f || h->xp < need) break;
        h->xp -= need;
        h->level += 1;
        h->skill_points += 1;
        d2_sim_hero_recompute_stats(h);
    }
}

DOTA_HD int d2_sim_tower_invulnerable(const D2EnvState *env, int tower_idx) {
    if (!env || env->num_towers < 24) return 0;
    if (tower_idx < 0 || tower_idx >= env->num_towers) return 0;
    const D2Tower *t = &env->towers[tower_idx];
    int base = (int)t->team * 12;
    if (t->tier == 2u) {
        int t1 = base + (int)t->lane * 3;
        if (t1 >= 0 && t1 < env->num_towers) return env->towers[t1].alive ? 1 : 0;
    } else if (t->tier == 3u) {
        int t2 = base + (int)t->lane * 3 + 1;
        if (t2 >= 0 && t2 < env->num_towers) return env->towers[t2].alive ? 1 : 0;
    } else if (t->tier == 4u) {
        int t3a = base + 2;
        int t3b = base + 5;
        int t3c = base + 8;
        if (t3a < env->num_towers && t3b < env->num_towers && t3c < env->num_towers) {
            return (env->towers[t3a].alive && env->towers[t3b].alive && env->towers[t3c].alive) ? 1 : 0;
        }
    } else if (t->tier == 5u) {
        int t4a = base + 9;
        int t4b = base + 10;
        if (t4a < env->num_towers && t4b < env->num_towers) {
            return (env->towers[t4a].alive || env->towers[t4b].alive) ? 1 : 0;
        }
    }
    return 0;
}

DOTA_HD void d2_sim_damage_tower(D2EnvState *env, int tower_idx, float dmg, int src_team) {
    if (tower_idx < 0 || tower_idx >= env->num_towers) return;
    if (d2_sim_tower_invulnerable(env, tower_idx)) return;
    D2Tower *t = &env->towers[tower_idx];
    if (!t->alive || dmg <= 0.0f) return;
    if (env->glyph_timer[(int)t->team] > 0.0f) return;
    float final_dmg = dmg * d2_sim_armor_multiplier(t->armor);
    if (final_dmg <= 0.0f) return;
    float actual = final_dmg < t->hp ? final_dmg : t->hp;
    t->hp -= final_dmg;
    if (t->hp < 0.0f) t->hp = 0.0f;
    d2_sim_add_reward(env, src_team, actual * 0.001f);
    if (t->hp <= 0.0f) {
        t->alive = 0u;
        t->target_kind = 0;
        t->target_idx = -1;
        /* Destroying any T1/T2/T3 structure resets the defending team's Glyph CD. */
        if (t->tier >= 1u && t->tier <= 3u) {
            env->glyph_cd[(int)t->team] = 0.0f;
        }
    }
}

DOTA_HD int d2_sim_barracks_invulnerable(const D2EnvState *env, int bidx) {
    if (!env || bidx < 0 || bidx >= D2_MAX_BARRACKS) return 1;
    const D2Barracks *b = &env->barracks[bidx];
    if (env->num_towers < 24) return 1;
    int t3 = (int)b->team * 12 + (int)b->lane * 3 + 2;
    if (t3 >= 0 && t3 < env->num_towers) return env->towers[t3].alive ? 1 : 0;
    return 0;
}

DOTA_HD void d2_sim_damage_barracks(D2EnvState *env, int bidx, float dmg, int src_team) {
    if (!env || bidx < 0 || bidx >= D2_MAX_BARRACKS) return;
    D2Barracks *b = &env->barracks[bidx];
    if (!b->alive || b->max_hp <= 0.0f || dmg <= 0.0f) return;
    if (d2_sim_barracks_invulnerable(env, bidx)) return;
    if (env->glyph_timer[(int)b->team] > 0.0f) return;
    float final_dmg = dmg * d2_sim_armor_multiplier(b->armor);
    if (final_dmg <= 0.0f) return;
    float actual = final_dmg < b->hp ? final_dmg : b->hp;
    b->hp -= final_dmg;
    if (b->hp < 0.0f) b->hp = 0.0f;
    d2_sim_add_reward(env, src_team, actual * 0.001f);
    if (b->hp <= 0.0f) {
        b->alive = 0u;
        int enemy_team = 1 - (int)b->team;
        if (b->lane < 3u) {
            env->mega_creeps[enemy_team] = (uint8_t)(env->mega_creeps[enemy_team] | (1u << b->lane));
        }
        int remaining = 0;
        for (int i = 0; i < D2_MAX_BARRACKS; ++i) {
            if (env->barracks[i].alive && env->barracks[i].team == b->team) ++remaining;
        }
        if (remaining == 0) {
            env->mega_creeps[enemy_team] = (uint8_t)(env->mega_creeps[enemy_team] | 0x0Fu);
        }
    }
}

DOTA_HD void d2_sim_spawn_drop(D2EnvState *env, float x, float y, int kind) {
    if (!env) return;
    int di = -1;
    for (int i = 0; i < D2_MAX_DROPS; ++i) {
        if (!env->drops[i].active) { di = i; break; }
    }
    if (di < 0) di = 0;
    D2DroppedItem *d = &env->drops[di];
    d->x = x;
    d->y = y;
    d->timer = 300.0f;
    d->item_kind = kind;
    d->active = 1u;
    d->_pad[0] = d->_pad[1] = d->_pad[2] = 0u;
}

DOTA_HD void d2_sim_pickup_drops(D2EnvState *env) {
    if (!env) return;
    for (int di = 0; di < D2_MAX_DROPS; ++di) {
        D2DroppedItem *d = &env->drops[di];
        if (!d->active) continue;
        int best = -1;
        float best_d2 = 160.0f * 160.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            const D2Hero *h = &env->heroes[i];
            if (!h->alive || h->max_hp <= 0.0f) continue;
            float dx = h->x - d->x, dy = h->y - d->y;
            float d2 = dx * dx + dy * dy;
            if (d2 <= best_d2) { best_d2 = d2; best = i; }
        }
        if (best < 0) continue;
        D2Hero *h = &env->heroes[best];
        if (d->item_kind == 1) {
            h->has_aegis = 1u;
            env->roshan.aegis_carrier = best;
            env->roshan.aegis_timer = 300.0f;
            d->active = 0u;
        } else if (d->item_kind == 2) {
            h->has_cheese = 1u;
            d->active = 0u;
        } else if (d->item_kind == 3) {
            h->has_refresher_shard = 1u;
            d->active = 0u;
        }
    }
}

DOTA_HD void d2_sim_roshan_spawn(D2EnvState *env, const D2MapData *map) {
    (void)map;
    if (!env) return;
    D2Roshan *r = &env->roshan;
    float minutes = env->game_time / 60.0f;
    if (minutes < 0.0f) minutes = 0.0f;
    /* Keep the reset-frame legacy pit for 1v1/SF parity checks; from the first
     * simulated tick onward Roshan patrols the day/night river pits. */
    if (env->tick == 0 && env->game_time == 0.0f) {
        r->x = D2_SIM_ROSHAN_X;
        r->y = D2_SIM_ROSHAN_Y;
    } else if (d2_sim_is_day(env->tick)) {
        r->x = D2_SIM_ROSHAN_DAY_X;
        r->y = D2_SIM_ROSHAN_DAY_Y;
    } else {
        r->x = D2_SIM_ROSHAN_NIGHT_X;
        r->y = D2_SIM_ROSHAN_NIGHT_Y;
    }
    r->max_hp = 6000.0f + 130.0f * minutes;
    r->hp = r->max_hp;
    r->dmg = 75.0f + 7.0f * minutes;
    r->armor = 30.0f + 0.4f * minutes;
    r->attack_cd = 0.0f;
    r->respawn_timer = 0.0f;
    r->alive = 1u;
}

DOTA_HD void d2_sim_damage_roshan(D2EnvState *env, float dmg, int src_kind,
                                  int src_idx, int src_team) {
    (void)src_team;
    if (!env || env->mode != D2_MODE_5V5) return;
    D2Roshan *r = &env->roshan;
    if (!r->alive || r->max_hp <= 0.0f || r->hp <= 0.0f || dmg <= 0.0f) return;
    float final_dmg = dmg * d2_sim_armor_multiplier(r->armor);
    if (final_dmg <= 0.0f) return;
    r->hp -= final_dmg;
    if (r->hp <= 0.0f) {
        r->hp = 0.0f;
        r->alive = 0u;
        r->death_count += 1;
        uint32_t rv = d2_sim_rand_u32(&env->rng_state);
        r->respawn_timer = 480.0f + (float)(rv % 181u); /* 480..660s RNG */
        if (r->respawn_timer > 660.0f) r->respawn_timer = 660.0f;
        if (src_kind == 1 && src_idx >= 0 && src_idx < D2_MAX_HEROES) {
            D2Hero *k = &env->heroes[src_idx];
            if (k->max_hp > 0.0f) k->gold += 300.0f;
        }
        /* Roshan drops: Aegis (death >=1), Cheese (>=2), Refresher Shard (>=3). */
        float dx = r->x;
        float dy = r->y;
        d2_sim_spawn_drop(env, dx, dy, 1);
        if (r->death_count >= 2) d2_sim_spawn_drop(env, dx + 40.0f, dy, 2);
        if (r->death_count >= 3) d2_sim_spawn_drop(env, dx - 40.0f, dy, 3);
        d2_sim_pickup_drops(env);
    }
}

DOTA_HD_NOINLINE void d2_sim_damage_hero_ex(D2EnvState *env, int target_slot, float dmg,
                                   int src_kind, int src_idx, int src_team,
                                   int is_hero_dmg, int dmg_type) {
    if (target_slot < 0 || target_slot >= D2_MAX_HEROES) return;
    D2Hero *t = &env->heroes[target_slot];
    if (t->max_hp <= 0.0f || !t->alive || dmg <= 0.0f) return;
    if (t->aegis_reincarnate_timer > 0.0f) return; /* invulnerable during Aegis reincarnation */
    D2ModAggStats agg0 = d2_mod_aggregate(&env->ext.mods[target_slot]);
    if (agg0.state_mask & D2_STATE_INVULN) return;
    float final_dmg = dmg;
    if (dmg_type == D2_SIM_DMG_PHYSICAL) {
        float eff_armor = d2_sim_effective_hero_armor(env, target_slot) + agg0.armor;
        final_dmg = dmg * d2_sim_armor_multiplier(eff_armor);
    } else if (dmg_type == D2_SIM_DMG_MAGICAL) {
        float eff_mr = 1.0f - d2_sim_magic_multiplier(t);
        eff_mr = 1.0f - (1.0f - eff_mr) * (1.0f - agg0.mr);
        int bkb = (t->bkb_timer > 0.0f) || ((agg0.state_mask & D2_STATE_BKB) != 0);
        if (bkb) eff_mr = 1.0f - (1.0f - eff_mr) * 0.40f;
        if (eff_mr > 0.99f) eff_mr = 0.99f;
        final_dmg = dmg * (1.0f - eff_mr);
    }
    if (final_dmg <= 0.0f) return;
    /* Absorb damage through Rune Shield barrier and unified physical/magical/all barriers. */
    if (env->mode == D2_MODE_5V5) {
        int from_hero_or_rosh = (src_kind == 1 || src_kind == 4) && (src_team != (int)t->team);
        final_dmg = d2_obj_on_hero_damage(&env->real.objectives, target_slot, final_dmg, from_hero_or_rosh);
        if (dmg_type == D2_SIM_DMG_PHYSICAL && env->real.combat.phys_barrier[target_slot] > 0.0f) {
            float ab = final_dmg < env->real.combat.phys_barrier[target_slot] ? final_dmg : env->real.combat.phys_barrier[target_slot];
            env->real.combat.phys_barrier[target_slot] -= ab;
            final_dmg -= ab;
        } else if (dmg_type == D2_SIM_DMG_MAGICAL && env->real.combat.magic_barrier[target_slot] > 0.0f) {
            float ab = final_dmg < env->real.combat.magic_barrier[target_slot] ? final_dmg : env->real.combat.magic_barrier[target_slot];
            env->real.combat.magic_barrier[target_slot] -= ab;
            final_dmg -= ab;
        }
        if (final_dmg > 0.0f && env->real.combat.all_barrier[target_slot] > 0.0f) {
            float ab = final_dmg < env->real.combat.all_barrier[target_slot] ? final_dmg : env->real.combat.all_barrier[target_slot];
            env->real.combat.all_barrier[target_slot] -= ab;
            final_dmg -= ab;
        }
        if (from_hero_or_rosh) {
            env->real.inv742[target_slot].salve_timer = 0.0f;
            env->real.inv742[target_slot].clarity_timer = 0.0f;
            env->real.inv742[target_slot].bottle_timer = 0.0f;
        }
        if (src_kind == 1 && src_idx >= 0 && src_idx < D2_MAX_HEROES && src_team != (int)t->team) {
            d2_lane_record_assist(&env->real.lane_rules, src_idx, target_slot);
        }
        if (final_dmg <= 0.0f) return;
    }
    float actual = final_dmg < t->hp ? final_dmg : t->hp;
    if (is_hero_dmg && src_team != (int)t->team) {
        d2_sim_add_reward(env, src_team, actual * 0.0005f);
    }
    t->hp -= final_dmg;
    if (t->hp < 0.0f) t->hp = 0.0f;
    if (src_team != (int)t->team) t->salve_timer = 0.0f;
    if (t->hp <= 0.0f) {
        if (t->has_aegis) {
            t->has_aegis = 0u;
            env->roshan.aegis_carrier = -1;
            env->roshan.aegis_timer = 0.0f;
            t->hp = t->max_hp;
            t->mp = t->max_mp;
            t->alive = 1u;
            t->respawn_timer = 0.0f;
            t->aegis_reincarnate_timer = 5.0f;
            t->moving = 0u;
            t->attack_windup = 0.0f;
            t->attack_target_kind = 0;
            t->attack_target_idx = -1;
            t->cast_windup = 0.0f;
            t->cast_ability = 0;
            t->tp_channel = 0.0f;
            return;
        }
        t->alive = 0u;
        t->deaths += 1;
        t->respawn_timer = 6.0f + 2.0f * (float)t->level;
        t->souls = (t->souls * 7) / 10; /* release 30% on death */
        t->moving = 0u;
        t->attack_windup = 0.0f;
        t->attack_target_kind = 0;
        t->attack_target_idx = -1;
        t->cast_windup = 0.0f;
        t->cast_ability = 0;
        t->salve_timer = 0.0f;
        t->bottle_timer = 0.0f;
        t->raze_stacks = 0;
        t->raze_stack_timer = 0.0f;
        d2_sim_add_reward(env, (int)t->team, -1.5f);
        if (env->mode == D2_MODE_5V5) {
            float v_nw = t->gold + (float)t->cs * 40.0f + (float)t->level * 250.0f;
            d2_lane_apply_death_gold_loss(env, &env->real.lane_rules, target_slot, v_nw);
            if (src_kind == 1 && src_idx >= 0 && src_idx < D2_MAX_HEROES) {
                D2Hero *killer = &env->heroes[src_idx];
                if (killer->max_hp > 0.0f && killer->team != t->team) {
                    killer->kills += 1;
                    float v_xp = (float)t->level * 400.0f + t->xp;
                    uint16_t rec = d2_lane_award_kill_assist(env, &env->real.lane_rules, src_idx, target_slot, v_nw, v_xp);
                    for (int ri = 0; ri < D2_MAX_HEROES; ++ri) {
                        if (rec & (1u << ri)) d2_sim_add_xp(&env->heroes[ri], 0.0f);
                    }
                    if (killer->souls < D2_SF_NECRO_MAX_SOULS) {
                        killer->souls += D2_SF_NECRO_HERO_KILL_SOULS;
                        if (killer->souls > D2_SF_NECRO_MAX_SOULS) killer->souls = D2_SF_NECRO_MAX_SOULS;
                    }
                }
            }
        } else if (src_kind == 1 && src_idx >= 0 && src_idx < D2_MAX_HEROES) {
            D2Hero *killer = &env->heroes[src_idx];
            if (killer->max_hp > 0.0f && killer->team != t->team) {
                killer->kills += 1;
                killer->gold += 150.0f;
                if (killer->souls < D2_SF_NECRO_MAX_SOULS) {
                    killer->souls += D2_SF_NECRO_HERO_KILL_SOULS;
                    if (killer->souls > D2_SF_NECRO_MAX_SOULS) {
                        killer->souls = D2_SF_NECRO_MAX_SOULS;
                    }
                }
                d2_sim_add_xp(killer, 100.0f);
            }
        }
    }
}

DOTA_HD void d2_sim_damage_hero(D2EnvState *env, int target_slot, float dmg,
                                int src_kind, int src_idx, int src_team, int is_hero_dmg) {
    d2_sim_damage_hero_ex(env, target_slot, dmg, src_kind, src_idx, src_team,
                          is_hero_dmg, D2_SIM_DMG_PHYSICAL);
}

DOTA_HD void d2_sim_damage_creep_ex(D2EnvState *env, int ci, float dmg,
                                    int src_kind, int src_idx, int src_team,
                                    int is_deny, int dmg_type) {
    if (ci < 0 || ci >= D2_MAX_CREEPS) return;
    D2Creep *c = &env->creeps[ci];
    if (!c->alive || dmg <= 0.0f) return;
    if (!c->is_neutral && env->glyph_timer[(int)c->team] > 0.0f) {
        return; /* Glyph of Fortification: allied lane creeps take 0 damage */
    }
    (void)src_team;
    float final_dmg = dmg;
    if (dmg_type == D2_SIM_DMG_PHYSICAL) {
        float armor = c->armor - d2_sim_presence_armor_aura(env, (int)c->team, c->x, c->y);
        final_dmg = dmg * d2_sim_armor_multiplier(armor);
    }
    if (final_dmg <= 0.0f) return;
    int was_neutral = (int)c->is_neutral;
    c->hp -= final_dmg;
    if (c->hp > 0.0f) return;
    c->hp = 0.0f;
    c->alive = 0u;
    c->aggro_timer = 0.0f;
    c->aggro_hero = -1;
    c->vis_mask = 0u;

    int creep_team = (int)c->team;
    int enemy_team = 1 - creep_team;
    float normal_xp = c->is_ranged ? 45.0f : 35.0f;

    if (src_kind == 1 && src_idx >= 0 && src_idx < D2_MAX_HEROES) {
        D2Hero *kh = &env->heroes[src_idx];
        if (kh->max_hp > 0.0f) {
            if (was_neutral) {
                if (!is_deny) {
                    if (env->mode == D2_MODE_5V5) {
                        d2_lane_add_gold(env, &env->real.lane_rules, src_idx, 30.0f, 0);
                        env->real.inv742[src_idx].madstones += 1;
                        if (c->camp_id < D2_MAX_CAMPS && env->real.lane_rules.camp_stack_count[c->camp_id] > 0) {
                            int any_left = 0;
                            for (int oi = 0; oi < D2_MAX_CREEPS; ++oi) {
                                if (oi != ci && env->creeps[oi].alive && env->creeps[oi].is_neutral &&
                                    env->creeps[oi].camp_id == c->camp_id) { any_left = 1; break; }
                            }
                            if (!any_left) env->real.lane_rules.camp_stack_count[c->camp_id] = 0u;
                        }
                    } else {
                        kh->gold += 30.0f;
                    }
                    d2_sim_add_xp(kh, 35.0f);
                }
            } else if (is_deny && (int)kh->team == creep_team) {
                kh->denies += 1;
                if (kh->souls < D2_SF_NECRO_MAX_SOULS) kh->souls += D2_SF_NECRO_CREEP_SOULS;
                d2_sim_add_reward(env, (int)kh->team, 0.06f);
            } else if (!is_deny && (int)kh->team == enemy_team) {
                kh->cs += 1;
                if (kh->souls < D2_SF_NECRO_MAX_SOULS) kh->souls += D2_SF_NECRO_CREEP_SOULS;
                float bounty = c->is_ranged ? 45.0f : 40.0f;
                if (env->mode == D2_MODE_5V5) d2_lane_add_gold(env, &env->real.lane_rules, src_idx, bounty, 0);
                else kh->gold += bounty;
                d2_sim_add_reward(env, (int)kh->team, 0.08f);
            }
        }
    }

    if (!was_neutral) {
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *h = &env->heroes[i];
            if (h->max_hp <= 0.0f || !h->alive || (int)h->team != enemy_team) continue;
            float dx = h->x - c->x;
            float dy = h->y - c->y;
            if (dx * dx + dy * dy <= 1500.0f * 1500.0f) {
                float add = is_deny ? normal_xp * 0.5f : normal_xp;
                d2_sim_add_xp(h, add);
            }
        }
    }
}

DOTA_HD void d2_sim_damage_creep(D2EnvState *env, int ci, float dmg,
                                 int src_kind, int src_idx, int src_team, int is_deny) {
    d2_sim_damage_creep_ex(env, ci, dmg, src_kind, src_idx, src_team,
                           is_deny, D2_SIM_DMG_PHYSICAL);
}

#include "systems/sys_summons_talents.cuh"

/* ---------------- Setup / Reset ---------------- */

/* 3-lane world waypoints (Radiant base -> Dire base), real 7.42 map corners:
 * top lane via (-6100, 5400), mid diagonal, bot lane via (5800, -5600). */
D2_DEFINE_CONST_TABLE(float, D2_SIM_LANE_WP, [3][9][2], {
    { /* lane 0: top */
        { -6000.0f, -5200.0f }, { -6000.0f, -4000.0f }, { -6000.0f, -1500.0f },
        { -6000.0f,  1500.0f }, { -6100.0f,  5400.0f }, { -1700.0f,  5800.0f },
        {  1600.0f,  5900.0f }, {  4300.0f,  6000.0f }, {  5800.0f,  5800.0f }
    },
    { /* lane 1: mid */
        { -6000.0f, -6000.0f }, { -5200.0f, -5200.0f }, { -4000.0f, -4000.0f },
        { -2400.0f, -2400.0f }, {     0.0f,     0.0f }, {  2400.0f,  2400.0f },
        {  4000.0f,  4000.0f }, {  5200.0f,  5200.0f }, {  6000.0f,  6000.0f }
    },
    { /* lane 2: bottom */
        { -5800.0f, -6000.0f }, { -4300.0f, -6000.0f }, { -1600.0f, -6000.0f },
        {  1700.0f, -6000.0f }, {  5800.0f, -5600.0f }, {  6000.0f, -1500.0f },
        {  6000.0f,  1500.0f }, {  6000.0f,  4000.0f }, {  5800.0f,  5800.0f }
    }
})
#ifdef __CUDA_ARCH__
#define D2_SIM_LANE_WP D2_SIM_LANE_WP_DEV
#else
#define D2_SIM_LANE_WP D2_SIM_LANE_WP_HOST
#endif

/* 18 neutral jungle camps: 0..8 Radiant, 9..17 Dire. */
D2_DEFINE_CONST_TABLE(float, D2_SIM_CAMP_POS, [D2_MAX_CAMPS][2], {
    { -4200.0f, -3000.0f }, { -3000.0f, -4200.0f }, { -3200.0f, -2200.0f },
    { -2200.0f, -3200.0f }, { -5000.0f, -3600.0f }, { -3600.0f, -5000.0f },
    { -5200.0f, -4200.0f }, { -4200.0f, -5200.0f }, { -2000.0f, -3800.0f },
    {  4200.0f,  3000.0f }, {  3000.0f,  4200.0f }, {  3200.0f,  2200.0f },
    {  2200.0f,  3200.0f }, {  5000.0f,  3600.0f }, {  3600.0f,  5000.0f },
    {  5200.0f,  4200.0f }, {  4200.0f,  5200.0f }, {  2000.0f,  3800.0f }
})
#ifdef __CUDA_ARCH__
#define D2_SIM_CAMP_POS D2_SIM_CAMP_POS_DEV
#else
#define D2_SIM_CAMP_POS D2_SIM_CAMP_POS_HOST
#endif

/* 24 structures: team*12 + local; local order top/mid/bot T1..T3, T4, T4, Ancient. */
D2_DEFINE_CONST_TABLE(float, D2_SIM_TOWER_POS, [2][12][2], {
    { { -6000.0f,  1500.0f }, { -6000.0f, -1500.0f }, { -6000.0f, -4000.0f },
      { -2400.0f, -2400.0f }, { -4000.0f, -4000.0f }, { -5200.0f, -5200.0f },
      {  1700.0f, -6000.0f }, { -1600.0f, -6000.0f }, { -4300.0f, -6000.0f },
      { -4700.0f, -4200.0f }, { -4200.0f, -4700.0f }, { -5800.0f, -5800.0f } },
    { { -1700.0f,  6000.0f }, {  1600.0f,  6000.0f }, {  4300.0f,  6000.0f },
      {  2400.0f,  2400.0f }, {  4000.0f,  4000.0f }, {  5200.0f,  5200.0f },
      {  6000.0f, -1500.0f }, {  6000.0f,  1500.0f }, {  6000.0f,  4000.0f },
      {  4700.0f,  4200.0f }, {  4200.0f,  4700.0f }, {  5800.0f,  5800.0f } }
})
#ifdef __CUDA_ARCH__
#define D2_SIM_TOWER_POS D2_SIM_TOWER_POS_DEV
#else
#define D2_SIM_TOWER_POS D2_SIM_TOWER_POS_HOST
#endif

DOTA_HD int d2_sim_slot_lane_5v5(int slot) {
    if (slot == 0 || slot == 3) return 2; /* Radiant safe lane = bot */
    if (slot == 1 || slot == 6) return 1; /* mid */
    if (slot == 2 || slot == 4) return 0; /* Radiant off lane = top */
    if (slot == 5 || slot == 8) return 0; /* Dire safe lane = top */
    if (slot == 7 || slot == 9) return 2; /* Dire off lane = bot */
    return 1;
}

DOTA_HD void d2_sim_get_lane_wp(int lane, int idx, float *x, float *y) {
    if (lane < 0 || lane > 2) lane = 1;
    if (idx < 0) idx = 0;
    if (idx > 8) idx = 8;
    *x = D2_SIM_LANE_WP[lane][idx][0];
    *y = D2_SIM_LANE_WP[lane][idx][1];
}

DOTA_HD void d2_sim_setup_hero(D2Hero *h, int slot, int mode, const D2MapData *map,
                               int32_t hero_id) {
    d2_sim_zero(h, (unsigned long)sizeof(D2Hero));
    int team = (slot < 5) ? 0 : 1;
    int32_t hid = hero_id;
    if (!d2_sim_hero_id_valid(hid)) hid = 11;
    float x, y;
    uint8_t lane = 0u;
    if (mode == D2_MODE_1V1_SF) {
        x = (team == 0) ? -1800.0f : 1800.0f;
        y = (team == 0) ? -1800.0f : 1800.0f;
    } else {
        int ln = d2_sim_slot_lane_5v5(slot);
        lane = (uint8_t)ln;
        int start_idx = (team == 0) ? 0 : 8;
        int next_idx = (team == 0) ? 1 : 7;
        float bx, by, nx, ny;
        d2_sim_get_lane_wp(ln, start_idx, &bx, &by);
        d2_sim_get_lane_wp(ln, next_idx, &nx, &ny);
        float dx = nx - bx, dy = ny - by;
        float dl = sqrtf(dx * dx + dy * dy);
        if (dl < 0.001f) { dl = 1.0f; dx = 1.0f; dy = 0.0f; }
        dx /= dl; dy /= dl;
        int k = slot % 5;
        int ord = (slot == 0 || slot == 5) ? 0 : ((slot == 3 || slot == 8) ? 1 :
                  ((slot == 1 || slot == 6) ? 2 : ((slot == 2 || slot == 7) ? 3 : 4)));
        float along = 40.0f + 34.0f * (float)k + 20.0f * (float)ord;
        float lat = ((float)ord - 1.5f) * 95.0f;
        x = bx + dx * along - dy * lat;
        y = by + dy * along + dx * lat;
        if (!d2_sim_walkable(map, x, y)) { x = bx; y = by; }
    }
    d2_sim_find_nearest_walkable(map, x, y, &x, &y);
    h->team = (uint8_t)team;
    h->hero_id = hid;
    h->lane = lane;
    h->alive = 1u;
    h->x = x;
    h->y = y;
    h->z = d2_sim_map_z(map, x, y);
    if (mode == D2_MODE_1V1_SF) {
        h->yaw = (team == 0) ? (0.25f * D2_SIM_PI) : (-0.75f * D2_SIM_PI);
    } else {
        int ni = (team == 0) ? 1 : 7;
        float wx, wy;
        d2_sim_get_lane_wp((int)lane, ni, &wx, &wy);
        h->yaw = atan2f(wy - y, wx - x);
    }
    h->move_speed = (hid == 11) ? D2_SF_MOVE_SPEED : d2_sim_hero_base(hid)->move_speed;
    h->attack_cd = 0.0f;
    h->attack_windup = 0.0f;
    h->attack_target_kind = 0;
    h->attack_target_idx = -1;
    h->cast_windup = 0.0f;
    h->cast_ability = 0;
    h->cd_q = 0.0f;
    h->cd_w = 0.0f;
    h->cd_e = 0.0f;
    h->cd_r = 0.0f;
    h->raze_stack_timer = 0.0f;
    h->raze_stacks = 0;
    h->souls = 0;
    h->level = 1;
    d2_sim_hero_apply_level(h, 1);
    h->xp = 0.0f;
    h->gold = 600.0f;
    h->cs = 0;
    h->denies = 0;
    h->kills = 0;
    h->deaths = 0;
    h->respawn_timer = 0.0f;
    h->salve_timer = 0.0f;
    h->bottle_timer = 0.0f;
    h->items[0] = 0; /* Salve (bought via D2_CMD_BUY_ITEM) */
    h->items[1] = 0; /* Mango */
    h->items[2] = 0; /* Faerie Fire */
    h->items[3] = 0;
    h->items[4] = 0;
    h->items[5] = 0;
    h->skill_points = 1;
    h->moving = 0u;
    h->vis_mask = 0u;
}

DOTA_HD void d2_sim_respawn_hero(D2EnvState *env, const D2MapData *map, int slot) {
    D2Hero *h = &env->heroes[slot];
    float fx = (h->team == 0u) ? map->rad_fountain_x : map->dire_fountain_x;
    float fy = (h->team == 0u) ? map->rad_fountain_y : map->dire_fountain_y;
    d2_sim_find_nearest_walkable(map, fx, fy, &fx, &fy);
    h->x = fx;
    h->y = fy;
    h->z = d2_sim_map_z(map, fx, fy);
    d2_sim_hero_recompute_stats(h);
    h->hp = h->max_hp;
    h->mp = h->max_mp;
    h->alive = 1u;
    h->respawn_timer = 0.0f;
    h->aegis_reincarnate_timer = 0.0f;
    h->tp_channel = 0.0f;
    h->yaw = (h->team == 0u) ? (0.25f * D2_SIM_PI) : (-0.75f * D2_SIM_PI);
    h->moving = 0u;
    h->attack_windup = 0.0f;
    h->attack_target_kind = 0;
    h->attack_target_idx = -1;
    h->cast_windup = 0.0f;
    h->cast_ability = 0;
    h->salve_timer = 0.0f;
    h->bottle_timer = 0.0f;
    h->raze_stacks = 0;
    h->raze_stack_timer = 0.0f;
    h->stun_timer = 0.0f;
    h->slow_timer = 0.0f;
    h->slow_pct = 0.0f;
    h->silence_timer = 0.0f;
    h->bkb_timer = 0.0f;
}

DOTA_HD void d2_sim_spawn_wave(D2EnvState *env, const D2MapData *map) {
    for (int side = 0; side < 2; ++side) {
        float t1x = (side == 0) ? map->rad_mid_t1_x : map->dire_mid_t1_x;
        float t1y = (side == 0) ? map->rad_mid_t1_y : map->dire_mid_t1_y;
        float dirx = (side == 0) ? D2_SIM_LANE_UNIT : -D2_SIM_LANE_UNIT;
        float diry = dirx;
        float perpx = -D2_SIM_LANE_UNIT;
        float perpy = D2_SIM_LANE_UNIT;
        for (int k = 0; k < 4; ++k) {
            int ci = -1;
            for (int i = 0; i < D2_MAX_CREEPS; ++i) {
                if (!env->creeps[i].alive) { ci = i; break; }
            }
            if (ci < 0) continue;
            D2Creep *c = &env->creeps[ci];
            d2_sim_zero(c, (unsigned long)sizeof(D2Creep));
            int is_ranged = (k == 3) ? 1 : 0;
            float along = 170.0f + (float)k * 34.0f;
            float lat = ((float)k - 1.5f) * 95.0f;
            float x = t1x + dirx * along + perpx * lat;
            float y = t1y + diry * along + perpy * lat;
            if (!d2_sim_walkable(map, x, y)) {
                x = t1x + dirx * along;
                y = t1y + diry * along;
            }
            d2_sim_find_nearest_walkable(map, x, y, &x, &y);
            c->x = x;
            c->y = y;
            c->z = d2_sim_map_z(map, x, y);
            c->alive = 1u;
            c->team = (uint8_t)side;
            c->is_ranged = (uint8_t)is_ranged;
            c->aggro_timer = 0.0f;
            c->aggro_hero = -1;
            c->vis_mask = 0u;
            c->attack_cd = 0.0f;
            c->camp_id = 255u;
            c->is_neutral = 0u;
            c->lane = 1u;
            if (is_ranged) {
                c->max_hp = 300.0f;
                c->hp = 300.0f;
                c->dmg = 24.0f;
                c->armor = 0.0f;
                c->attack_range = 500.0f;
            } else {
                c->max_hp = 550.0f;
                c->hp = 550.0f;
                c->dmg = 20.0f;
                c->armor = 2.0f;
                c->attack_range = 110.0f;
            }
        }
    }
}

DOTA_HD void d2_sim_spawn_wave_5v5(D2EnvState *env, const D2MapData *map) {
    for (int side = 0; side < 2; ++side) {
        for (int lane = 0; lane < 3; ++lane) {
            int start_idx = (side == 0) ? 0 : 8;
            int next_idx = (side == 0) ? 1 : 7;
            float bx, by, nx, ny;
            d2_sim_get_lane_wp(lane, start_idx, &bx, &by);
            d2_sim_get_lane_wp(lane, next_idx, &nx, &ny);
            float dirx = nx - bx, diry = ny - by;
            float dl = sqrtf(dirx * dirx + diry * diry);
            if (dl < 0.001f) { dl = 1.0f; dirx = 1.0f; diry = 0.0f; }
            dirx /= dl; diry /= dl;
            float perpx = -diry, perpy = dirx;
            for (int k = 0; k < 4; ++k) {
                int ci = -1;
                for (int i = 0; i < D2_MAX_CREEPS; ++i) {
                    if (!env->creeps[i].alive) { ci = i; break; }
                }
                if (ci < 0) break;
                D2Creep *c = &env->creeps[ci];
                d2_sim_zero(c, (unsigned long)sizeof(D2Creep));
                int is_ranged = (k == 3) ? 1 : 0;
                float along = 40.0f + (float)k * 34.0f;
                float lat = ((float)k - 1.5f) * 95.0f;
                float x = bx + dirx * along + perpx * lat;
                float y = by + diry * along + perpy * lat;
                if (!d2_sim_walkable(map, x, y)) {
                    x = bx + dirx * along;
                    y = by + diry * along;
                    if (!d2_sim_walkable(map, x, y)) { x = bx; y = by; }
                }
                d2_sim_find_nearest_walkable(map, x, y, &x, &y);
                c->x = x;
                c->y = y;
                c->z = d2_sim_map_z(map, x, y);
                c->alive = 1u;
                c->team = (uint8_t)side;
                c->is_ranged = (uint8_t)is_ranged;
                c->lane = (uint8_t)lane;
                c->wp_idx = (uint8_t)((side == 0) ? 1 : 7);
                c->camp_id = 255u;
                c->is_neutral = 0u;
                c->aggro_timer = 0.0f;
                c->aggro_hero = -1;
                c->vis_mask = 0u;
                c->attack_cd = 0.0f;
                if (is_ranged) {
                    c->max_hp = 300.0f;
                    c->hp = 300.0f;
                    c->dmg = 24.0f;
                    c->armor = 0.0f;
                    c->attack_range = 500.0f;
                } else {
                    c->max_hp = 550.0f;
                    c->hp = 550.0f;
                    c->dmg = 20.0f;
                    c->armor = 2.0f;
                    c->attack_range = 110.0f;
                }
                uint8_t mc = env->mega_creeps[side];
                float mult = 1.0f;
                if (mc & 8u) mult = 2.5f;                 /* Mega Creeps: all 3 lanes */
                else if (mc & (uint8_t)(1u << lane)) mult = 1.6f; /* Super Creeps */
                if (mult != 1.0f) {
                    c->max_hp *= mult;
                    c->hp = c->max_hp;
                    c->dmg *= mult;
                }
            }
        }
    }
}

DOTA_HD void d2_sim_init_tower_5v5(D2EnvState *env, const D2MapData *map, int ti) {
    D2Tower *t = &env->towers[ti];
    d2_sim_zero(t, (unsigned long)sizeof(D2Tower));
    int team = ti / 12;
    int local = ti % 12;
    int lane = 3;
    int tier = 5;
    if (local < 9) {
        lane = local / 3;
        tier = (local % 3) + 1;
    } else if (local < 11) {
        lane = 3;
        tier = 4;
    } else {
        lane = 3;
        tier = 5;
    }
    float x = D2_SIM_TOWER_POS[team][local][0];
    float y = D2_SIM_TOWER_POS[team][local][1];
    if (lane == 1 && tier == 1) {
        x = (team == 0) ? map->rad_mid_t1_x : map->dire_mid_t1_x;
        y = (team == 0) ? map->rad_mid_t1_y : map->dire_mid_t1_y;
    }
    t->x = x;
    t->y = y;
    t->z = d2_sim_map_z(map, x, y);
    t->team = (uint8_t)team;
    t->tier = (uint8_t)tier;
    t->lane = (uint8_t)lane;
    t->attack_cd = 0.0f;
    t->target_kind = 0;
    t->target_idx = -1;
    t->alive = 1u;
    if (tier == 1) {
        t->max_hp = 1800.0f; t->hp = 1800.0f; t->dmg = 90.0f; t->armor = 10.0f; t->attack_range = 700.0f;
    } else if (tier == 2) {
        t->max_hp = 2200.0f; t->hp = 2200.0f; t->dmg = 110.0f; t->armor = 14.0f; t->attack_range = 700.0f;
    } else if (tier == 3) {
        t->max_hp = 2600.0f; t->hp = 2600.0f; t->dmg = 130.0f; t->armor = 18.0f; t->attack_range = 700.0f;
    } else if (tier == 4) {
        t->max_hp = 3200.0f; t->hp = 3200.0f; t->dmg = 150.0f; t->armor = 20.0f; t->attack_range = 700.0f;
    } else {
        t->max_hp = 4500.0f; t->hp = 4500.0f; t->dmg = 0.0f; t->armor = 13.0f; t->attack_range = 700.0f;
    }
}

DOTA_HD void d2_sim_init_couriers(D2EnvState *env, const D2MapData *map) {
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Courier *c = &env->couriers[i];
        d2_sim_zero(c, (unsigned long)sizeof(D2Courier));
        c->owner_slot = (uint8_t)i;
        const D2Hero *h = &env->heroes[i];
        c->team = h->team;
        if (h->max_hp <= 0.0f) { c->alive = 0u; continue; }
        float fx = (h->team == 0u) ? map->rad_fountain_x : map->dire_fountain_x;
        float fy = (h->team == 0u) ? map->rad_fountain_y : map->dire_fountain_y;
        d2_sim_find_nearest_walkable(map, fx, fy, &fx, &fy);
        c->x = fx;
        c->y = fy;
        c->z = d2_sim_map_z(map, fx, fy);
        c->max_hp = 60.0f + 10.0f * (float)h->level;
        c->hp = c->max_hp;
        c->move_speed = D2_SIM_COURIER_BASE_MS;
        c->target_x = fx;
        c->target_y = fy;
        c->alive = 1u;
        c->flying = 0u;
        c->state = 0u;
        c->burst_cd = 0.0f;
        c->burst_timer = 0.0f;
        c->respawn_timer = 0.0f;
    }
}

DOTA_HD void d2_sim_init_barracks(D2EnvState *env, const D2MapData *map) {
    for (int i = 0; i < D2_MAX_BARRACKS; ++i) {
        D2Barracks *b = &env->barracks[i];
        d2_sim_zero(b, (unsigned long)sizeof(D2Barracks));
        int team = i / 6;
        int local = i % 6;
        int lane = local / 2;
        int is_ranged = local % 2;
        float tx = D2_SIM_TOWER_POS[team][lane * 3 + 2][0];
        float ty = D2_SIM_TOWER_POS[team][lane * 3 + 2][1];
        float fx = (team == 0) ? map->rad_fountain_x : map->dire_fountain_x;
        float fy = (team == 0) ? map->rad_fountain_y : map->dire_fountain_y;
        float dx = fx - tx, dy = fy - ty;
        float dl = sqrtf(dx * dx + dy * dy);
        if (dl < 1.0f) { dx = 0.0f; dy = 0.0f; dl = 1.0f; }
        dx /= dl; dy /= dl;
        float off = is_ranged ? 360.0f : 240.0f;
        float bx = tx + dx * off;
        float by = ty + dy * off;
        d2_sim_find_nearest_walkable(map, bx, by, &bx, &by);
        b->x = bx;
        b->y = by;
        b->z = d2_sim_map_z(map, bx, by);
        b->team = (uint8_t)team;
        b->lane = (uint8_t)lane;
        b->is_ranged = (uint8_t)is_ranged;
        b->max_hp = is_ranged ? D2_SIM_BARRACKS_RANGED_HP : D2_SIM_BARRACKS_MELEE_HP;
        b->hp = b->max_hp;
        b->armor = is_ranged ? 9.0f : 15.0f;
        b->alive = 1u;
    }
}

DOTA_HD_NOINLINE void d2_sim_reset_env(D2EnvState *env, const D2MapData *map,
                              int mode, uint32_t seed) {
    int32_t saved_lineup[D2_MAX_HEROES];
    for (int i = 0; i < D2_MAX_HEROES; ++i) saved_lineup[i] = env->lineup[i];
    d2_sim_zero(env, (unsigned long)sizeof(D2EnvState));
    for (int i = 0; i < D2_MAX_HEROES; ++i) env->lineup[i] = saved_lineup[i];
    env->rng_state = seed ? seed : 0x9E3779B9u;
    env->mode = (mode == D2_MODE_5V5) ? D2_MODE_5V5 : D2_MODE_1V1_SF;
    env->tick = 0;
    env->game_time = 0.0f;
    env->winner = -1;
    env->next_wave_tick = D2_SIM_TICK_PER_WAVE;
    env->num_heroes = d2_sim_agents_per_env(env->mode);
    env->num_towers = (env->mode == D2_MODE_5V5) ? 24 : 2;
    env->step_reward[0] = 0.0f;
    env->step_reward[1] = 0.0f;
    env->roshan.aegis_carrier = -1;

    if (env->mode == D2_MODE_1V1_SF) {
        int32_t hid0 = (saved_lineup[0] > 0 && d2_sim_hero_id_valid(saved_lineup[0]))
                       ? saved_lineup[0] : 11;
        int32_t hid5 = (saved_lineup[5] > 0 && d2_sim_hero_id_valid(saved_lineup[5]))
                       ? saved_lineup[5] : 11;
        d2_sim_setup_hero(&env->heroes[0], 0, env->mode, map, hid0);
        d2_sim_setup_hero(&env->heroes[5], 5, env->mode, map, hid5);
        for (int ti = 0; ti < 2; ++ti) {
            D2Tower *t = &env->towers[ti];
            d2_sim_zero(t, (unsigned long)sizeof(D2Tower));
            t->x = (ti == 0) ? map->rad_mid_t1_x : map->dire_mid_t1_x;
            t->y = (ti == 0) ? map->rad_mid_t1_y : map->dire_mid_t1_y;
            t->z = d2_sim_map_z(map, t->x, t->y);
            t->max_hp = 1800.0f;
            t->hp = 1800.0f;
            t->dmg = 90.0f;
            t->armor = 10.0f;
            t->attack_range = 700.0f;
            t->attack_cd = 0.0f;
            t->target_kind = 0;
            t->target_idx = -1;
            t->alive = 1u;
            t->team = (uint8_t)ti;
            t->tier = 1u;
        }
        d2_sim_spawn_wave(env, map);
    } else {
        for (int slot = 0; slot < D2_MAX_HEROES; ++slot) {
            int32_t hid = (saved_lineup[slot] > 0 && d2_sim_hero_id_valid(saved_lineup[slot]))
                          ? saved_lineup[slot] : D2_DEFAULT_5V5_LINEUP[slot];
            d2_sim_setup_hero(&env->heroes[slot], slot, env->mode, map, hid);
        }
        for (int ti = 0; ti < 24; ++ti) {
            d2_sim_init_tower_5v5(env, map, ti);
        }
        for (int c = 0; c < D2_MAX_CAMPS; ++c) env->camp_respawn[c] = 60.0f;
        d2_sim_roshan_spawn(env, map);
        env->roshan.aegis_carrier = -1;
        env->roshan.aegis_timer = 0.0f;
        env->roshan.death_count = 0;
        d2_sim_init_barracks(env, map);
        d2_sim_spawn_wave_5v5(env, map);
    }
    d2_sim_init_couriers(env, map);
    env->glyph_cd[0] = env->glyph_cd[1] = 0.0f;
    env->glyph_timer[0] = env->glyph_timer[1] = 0.0f;
    env->mega_creeps[0] = env->mega_creeps[1] = 0u;
    /* Initialize Real Patch 7.42 subsystems (objectives, reliable/unreliable gold, neutral camps). */
    d2_obj_init(&env->real.objectives, env->rng_state ^ 0x517CC1B7u, NULL);
    if (map) {
        env->real.objectives.runes[D2_OBJ_RIVER_TOP].pos.x = map->rune_top_x;
        env->real.objectives.runes[D2_OBJ_RIVER_TOP].pos.y = map->rune_top_y;
        env->real.objectives.runes[D2_OBJ_RIVER_BOTTOM].pos.x = map->rune_bot_x;
        env->real.objectives.runes[D2_OBJ_RIVER_BOTTOM].pos.y = map->rune_bot_y;
    }
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        env->real.lane_rules.unreliable_gold[i] = env->heroes[i].gold;
        env->real.lane_rules.reliable_gold[i] = 0.0f;
    }
    d2_sim_update_vis(env, map);
}

/* ---------------- Abilities / Wards / Actions ---------------- */

DOTA_HD const D2HeroAbilityKit *d2_sim_exact_kit(int32_t hero_id) {
    int n = (int)(sizeof(D2_HERO_KITS_742) / sizeof(D2_HERO_KITS_742[0]));
    for (int i = 0; i < n; ++i) {
        if (D2_HERO_KITS_742[i].hero_id == hero_id) return &D2_HERO_KITS_742[i];
    }
    return NULL;
}

DOTA_HD const D2AbilitySpec *d2_sim_kit_spec(const D2HeroAbilityKit *kit, int ab) {
    if (!kit) return NULL;
    if (ab == 1) return &kit->q;
    if (ab == 2) return &kit->w;
    if (ab == 3) return &kit->e;
    if (ab == 4) return &kit->r;
    return NULL;
}

DOTA_HD int d2_sim_ability_rank(const D2AbilitySpec *s, int level) {
    if (!s) return 0;
    if (level < 1) level = 1;
    if (level > 30) level = 30;
    if (s->is_ultimate) {
        if (level >= 18) return 3;
        if (level >= 12) return 2;
        if (level >= 6) return 1;
        return 0;
    }
    if (level <= 2) return 1;
    if (level <= 4) return 2;
    if (level <= 6) return 3;
    return 4;
}

DOTA_HD void d2_sim_place_ward(D2EnvState *env, int slot, const D2Action *a) {
    D2Hero *h = &env->heroes[slot];
    int wtype = (a->target_idx == 1) ? 1 : 0;
    if (wtype == 1 && h->gold < 50.0f) return;
    int wi = -1;
    for (int i = 0; i < D2_MAX_WARDS; ++i) {
        if (!env->wards[i].active) { wi = i; break; }
    }
    if (wi < 0) return;
    float tx = a->tx;
    float ty = a->ty;
    if (!(tx == tx) || !(ty == ty)) { tx = h->x; ty = h->y; }
    tx = d2_sim_clampf(tx, -D2_MAP_HALF + 16.0f, D2_MAP_HALF - 16.0f);
    ty = d2_sim_clampf(ty, -D2_MAP_HALF + 16.0f, D2_MAP_HALF - 16.0f);
    float dx = tx - h->x;
    float dy = ty - h->y;
    float dist = sqrtf(dx * dx + dy * dy);
    if (dist > 500.0f) {
        float inv = 500.0f / dist;
        tx = h->x + dx * inv;
        ty = h->y + dy * inv;
    }
    if (wtype == 1) h->gold -= 50.0f;
    D2Ward *w = &env->wards[wi];
    w->x = tx;
    w->y = ty;
    w->timer = (wtype == 0) ? 360.0f : 420.0f;
    w->team = h->team;
    w->ward_type = (uint8_t)wtype;
    w->active = 1u;
    w->_pad = 0u;
    if (wtype == 1) {
        for (int j = 0; j < D2_MAX_WARDS; ++j) {
            D2Ward *e = &env->wards[j];
            if (j == wi || !e->active || e->team == w->team) continue;
            float ex = e->x - w->x;
            float ey = e->y - w->y;
            if (ex * ex + ey * ey <= 1000.0f * 1000.0f) {
                e->active = 0u;
                e->timer = 0.0f;
            }
        }
    }
}

/* ---------------- Stage 4 macro helpers: items / level-up / TP / courier / glyph ---------------- */

DOTA_HD int d2_sim_hero_inv_free_slot(const D2Hero *h) {
    if (!h) return -1;
    for (int i = 0; i < 6; ++i) {
        if (h->inv_items[i] == 0) return i;
    }
    return -1;
}

DOTA_HD int d2_sim_hero_stash_free_slot(const D2Hero *h) {
    if (!h) return -1;
    for (int i = 0; i < 6; ++i) {
        if (h->stash_items[i] == 0) return i;
    }
    return -1;
}

DOTA_HD int d2_sim_courier_free_cargo(const D2Courier *c) {
    if (!c) return -1;
    for (int i = 0; i < 6; ++i) {
        if (c->cargo[i] == 0) return i;
    }
    return -1;
}

DOTA_HD int d2_sim_hero_give_item(D2EnvState *env, int slot, int item_id) {
    if (!env || slot < 0 || slot >= D2_MAX_HEROES || item_id <= 0) return 0;
    D2Hero *h = &env->heroes[slot];
    int si = d2_sim_hero_inv_free_slot(h);
    if (si < 0) return 0;
    h->inv_items[si] = item_id;
    h->inv_cd[si] = 0.0f;
    h->inv_charges[si] = 0;
    env->real.inv742[slot].main_slots[si] = item_id;
    env->real.inv742[slot].main_cd[si] = 0.0f;
    env->real.inv742[slot].main_unlock_cd[si] = 0.0f;
    d2_item_ext_apply_passives(h, item_id);
    return 1;
}

DOTA_HD int d2_sim_courier_give_item(D2EnvState *env, int ci, int item_id) {
    if (!env || ci < 0 || ci >= D2_MAX_HEROES || item_id <= 0) return 0;
    D2Courier *c = &env->couriers[ci];
    int si = d2_sim_courier_free_cargo(c);
    if (si < 0) return 0;
    c->cargo[si] = item_id;
    return 1;
}

DOTA_HD int d2_sim_courier_load_stash(D2EnvState *env, int ci) {
    if (!env || ci < 0 || ci >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[ci];
    D2Courier *c = &env->couriers[ci];
    int moved = 0;
    for (int i = 0; i < 6; ++i) {
        if (h->stash_items[i] <= 0) continue;
        int cs = d2_sim_courier_free_cargo(c);
        if (cs < 0) break;
        c->cargo[cs] = h->stash_items[i];
        h->stash_items[i] = 0;
        env->real.inv742[ci].stash[i] = 0;
        ++moved;
    }
    return moved;
}

DOTA_HD int d2_sim_courier_deliver_cargo(D2EnvState *env, int ci) {
    if (!env || ci < 0 || ci >= D2_MAX_HEROES) return 0;
    D2Courier *c = &env->couriers[ci];
    int moved = 0;
    for (int i = 0; i < 6; ++i) {
        if (c->cargo[i] <= 0) continue;
        if (!d2_sim_hero_give_item(env, ci, c->cargo[i])) break;
        c->cargo[i] = 0;
        ++moved;
    }
    return moved;
}

DOTA_HD int d2_sim_try_level_up(D2EnvState *env, int slot, int which) {
    if (!env || slot < 0 || slot >= D2_MAX_HEROES) return 0;
    if (which < 0 || which > 12) return 0;
    D2Hero *h = &env->heroes[slot];
    if (h->max_hp <= 0.0f || !h->alive) return 0;
    if (which >= 5 && which <= 12) {
        /* Talent tree: 5..12 -> tier 0..3 (lvl 10/15/20/25 & 27-30), side 0..1 */
        int tidx = which - 5;
        int tier = tidx / 2;
        int side = tidx % 2;
        if (!d2_talent_learn(&env->real.summons, slot, h, tier, side)) return 0;
        const D2HeroMeta742 *meta = d2_find_hero_meta_742(h->hero_id);
        if (meta) {
            const D2TalentSpec742 *ts = &meta->talents[tidx];
            float v = ts->value;
            if (ts->kind == D2_TALENT_HP_742 || ts->kind == D2_TALENT_HERO_AND_SUMMON_HP_742) {
                h->max_hp += v; h->hp += v;
            } else if (ts->kind == D2_TALENT_MP_742) {
                h->max_mp += v; h->mp += v;
            } else if (ts->kind == D2_TALENT_ARMOR_742) {
                h->armor += v;
            } else if (ts->kind == D2_TALENT_MAGIC_RESISTANCE_742) {
                float add = v > 1.0f ? v * 0.01f : v;
                h->magic_resist = 1.0f - (1.0f - h->magic_resist) * (1.0f - add);
            } else if (ts->kind == D2_TALENT_DAMAGE_742) {
                h->base_dmg += v;
            } else if (ts->kind == D2_TALENT_MOVE_SPEED_742 || ts->kind == D2_TALENT_HERO_AND_SUMMON_MOVE_SPEED_742) {
                h->move_speed += v;
            } else if (ts->kind == D2_TALENT_ATTACK_RANGE_742) {
                h->attack_range += v;
            } else if (ts->kind == D2_TALENT_STRENGTH_742) {
                h->max_hp += v * 22.0f; h->hp += v * 22.0f;
            } else if (ts->kind == D2_TALENT_AGILITY_742) {
                h->armor += v * (1.0f / 6.0f);
            } else if (ts->kind == D2_TALENT_INTELLIGENCE_742) {
                h->max_mp += v * 12.0f; h->mp += v * 12.0f;
            } else if (ts->kind == D2_TALENT_ALL_STATS_742) {
                h->max_hp += v * 22.0f; h->hp += v * 22.0f;
                h->max_mp += v * 12.0f; h->mp += v * 12.0f;
                h->armor += v * (1.0f / 6.0f);
                h->base_dmg += v;
            }
        }
        return 1;
    }
    if (which <= 3) {
        int cur = (int)env->ext.ability_lvl[slot][which];
        int max_rank = (which == 3) ? 3 : 4;
        if (cur >= max_rank) return 0;
        int new_rank = cur + 1;
        int req_level;
        if (which == 3) {
            req_level = (new_rank == 1) ? 6 : ((new_rank == 2) ? 12 : 18);
        } else {
            req_level = 2 * new_rank - 1; /* ranks 1/2/3/4 -> levels 1/3/5/7 */
        }
        if (h->level < req_level) return 0;
        if (h->skill_points <= 0) return 0;
        h->skill_points -= 1;
        env->ext.ability_lvl[slot][which] = (uint8_t)new_rank;
        return 1;
    }
    /* All-Stats level-up: +2 all stats (+44 HP, +24 MP, +0.333 armor, +2 dmg). */
    if (h->skill_points <= 0) return 0;
    h->skill_points -= 1;
    h->stat_bonus_pts += 1;
    h->max_hp += 44.0f;
    h->hp += 44.0f;
    if (h->hp > h->max_hp) h->hp = h->max_hp;
    h->max_mp += 24.0f;
    h->mp += 24.0f;
    if (h->mp > h->max_mp) h->mp = h->max_mp;
    h->armor += 0.333333343f;
    h->base_dmg += 2.0f;
    return 1;
}

DOTA_HD void d2_sim_start_tp_scroll(D2EnvState *env, const D2MapData *map,
                                    int slot, const D2Action *a) {
    if (!env || !map || slot < 0 || slot >= D2_MAX_HEROES) return;
    D2Hero *h = &env->heroes[slot];
    if (!h->alive || h->tp_cd > 0.0f || h->tp_channel > 0.0f) return;
    if (h->stun_timer > 0.0f || h->silence_timer > 0.0f) return;
    D2ModAggStats agg = d2_mod_aggregate(&env->ext.mods[slot]);
    if (agg.state_mask & (D2_STATE_STUNNED | D2_STATE_SILENCED | D2_STATE_HEXED)) return;
    float tx = a->tx, ty = a->ty;
    if (!(tx == tx) || !(ty == ty)) { tx = h->x; ty = h->y; }
    tx = d2_sim_clampf(tx, -D2_MAP_HALF + 16.0f, D2_MAP_HALF - 16.0f);
    ty = d2_sim_clampf(ty, -D2_MAP_HALF + 16.0f, D2_MAP_HALF - 16.0f);
    float best_x = (h->team == 0u) ? map->rad_fountain_x : map->dire_fountain_x;
    float best_y = (h->team == 0u) ? map->rad_fountain_y : map->dire_fountain_y;
    float bdx = tx - best_x, bdy = ty - best_y;
    float best_d2 = bdx * bdx + bdy * bdy;
    for (int ti = 0; ti < env->num_towers; ++ti) {
        const D2Tower *t = &env->towers[ti];
        if (!t->alive || t->team != h->team) continue;
        float dx = tx - t->x, dy = ty - t->y;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) { best_d2 = d2; best_x = t->x; best_y = t->y; }
    }
    float px = best_x, py = best_y;
    if (!d2_sim_walkable(map, px, py)) d2_sim_find_nearest_walkable(map, px, py, &px, &py);
    h->tp_tx = px;
    h->tp_ty = py;
    h->tp_channel = D2_SIM_TP_CHANNEL;
    h->moving = 0u;
    h->attack_target_kind = 0;
    h->attack_target_idx = -1;
    h->attack_windup = 0.0f;
    h->cast_windup = 0.0f;
    h->cast_ability = 0;
}

DOTA_HD void d2_sim_activate_glyph(D2EnvState *env, int slot) {
    if (!env || slot < 0 || slot >= D2_MAX_HEROES) return;
    int team = (int)env->heroes[slot].team;
    if (team < 0 || team > 1) return;
    if (env->glyph_cd[team] > 0.0f || env->glyph_timer[team] > 0.0f) return;
    env->glyph_timer[team] = D2_SIM_GLYPH_DUR;
    env->glyph_cd[team] = D2_SIM_GLYPH_CD;
}

DOTA_HD void d2_sim_courier_command(D2EnvState *env, const D2MapData *map,
                                    int slot, int cmd_idx) {
    if (!env || !map || slot < 0 || slot >= D2_MAX_HEROES) return;
    D2Courier *c = &env->couriers[slot];
    if (!c->alive) return;
    if (cmd_idx == 0) {
        float fx = (c->team == 0u) ? map->rad_fountain_x : map->dire_fountain_x;
        float fy = (c->team == 0u) ? map->rad_fountain_y : map->dire_fountain_y;
        float dx = c->x - fx, dy = c->y - fy;
        if (dx * dx + dy * dy <= 200.0f * 200.0f) d2_sim_courier_load_stash(env, slot);
        c->state = 1u;
    } else if (cmd_idx == 1) {
        c->state = 2u;
    } else if (cmd_idx == 2) {
        if (c->burst_cd <= 0.0f) {
            c->burst_timer = 6.0f;
            c->burst_cd = 120.0f;
        }
    } else if (cmd_idx == 3) {
        c->state = 3u;
        c->target_x = (c->team == 0u) ? D2_SIM_SECRET_RAD_X : D2_SIM_SECRET_DIRE_X;
        c->target_y = (c->team == 0u) ? D2_SIM_SECRET_RAD_Y : D2_SIM_SECRET_DIRE_Y;
    }
}

DOTA_HD void d2_sim_resolve_cast(D2EnvState *env, const D2MapData *map, int slot);

DOTA_HD_NOINLINE void d2_sim_apply_action(D2EnvState *env, const D2MapData *map,
                                 int slot, const D2Action *a) {
    D2Hero *h = &env->heroes[slot];
    if (h->max_hp <= 0.0f) return;
    int cmd = a->cmd;
    if (cmd == D2_CMD_NOOP) return;

    if (cmd == D2_CMD_BUYBACK) {
        if (h->alive) return;
        if (h->buyback_cd > 0.0f) return;
        float cost = 200.0f + (h->gold + (float)h->cs * 40.0f) / 13.0f;
        if (h->gold < cost) return;
        h->gold -= cost;
        h->buyback_cd = 480.0f;
        d2_sim_respawn_hero(env, map, slot);
        return;
    }
    if (cmd == D2_CMD_INTERACT && a->target_idx == 7 && env->mode == D2_MODE_5V5) {
        /* Summon/illusion micro works even while hero is dead or stunned (exact Dota 2 rule!). */
        d2_summon_issue_order(&env->real.summons, slot, D2_CMD_MOVE, a->tx, a->ty, 0, -1);
        return;
    }
    if (!h->alive) return;

    if (cmd == D2_CMD_STOP) {
        h->moving = 0u;
        h->attack_target_kind = 0;
        h->attack_target_idx = -1;
        h->attack_windup = 0.0f;
        h->cast_windup = 0.0f;
        h->cast_ability = 0;
        h->tp_channel = 0.0f;
        return;
    }

    if (h->aegis_reincarnate_timer > 0.0f) return;
    if (h->stun_timer > 0.0f) return;
    D2ModAggStats act_agg = d2_mod_aggregate(&env->ext.mods[slot]);
    if (act_agg.state_mask & (D2_STATE_STUNNED | D2_STATE_HEXED)) return;
    if (h->tp_channel > 0.0f) h->tp_channel = 0.0f; /* non-STOP order cancels TP channel */

    if (cmd == D2_CMD_LEVEL_UP) {
        d2_sim_try_level_up(env, slot, a->target_idx);
        return;
    }
    if (cmd == D2_CMD_TP_SCROLL) {
        d2_sim_start_tp_scroll(env, map, slot, a);
        return;
    }
    if (cmd == D2_CMD_GLYPH) {
        d2_sim_activate_glyph(env, slot);
        return;
    }
    if (cmd == D2_CMD_COURIER) {
        d2_sim_courier_command(env, map, slot, a->target_idx);
        return;
    }

    if (cmd == D2_CMD_MOVE) {
        if (act_agg.state_mask & (D2_STATE_ROOTED | D2_STATE_FEARED)) return;
        h->attack_windup = 0.0f;
        h->attack_target_kind = 0;
        h->attack_target_idx = -1;
        h->cast_windup = 0.0f;
        h->cast_ability = 0;
        float tx = a->tx;
        float ty = a->ty;
        if (!(tx == tx) || !(ty == ty)) return;
        tx = d2_sim_clampf(tx, -D2_MAP_HALF + 16.0f, D2_MAP_HALF - 16.0f);
        ty = d2_sim_clampf(ty, -D2_MAP_HALF + 16.0f, D2_MAP_HALF - 16.0f);
        h->move_tx = tx;
        h->move_ty = ty;
        h->moving = 1u;
        return;
    }

    if (cmd == D2_CMD_ATTACK_HERO || cmd == D2_CMD_ATTACK_CREEP || cmd == D2_CMD_ATTACK_TOWER) {
        if (act_agg.state_mask & (D2_STATE_DISARMED | D2_STATE_HEXED)) return;
        int kind = (cmd == D2_CMD_ATTACK_HERO) ? 1 : ((cmd == D2_CMD_ATTACK_CREEP) ? 2 : 3);
        int idx = a->target_idx;
        int valid = 0;
        if (kind == 1) {
            if (idx >= 0 && idx < D2_MAX_HEROES) {
                D2Hero *t = &env->heroes[idx];
                if (t->max_hp > 0.0f && t->alive && t->team != h->team) valid = 1;
            } else if (idx >= D2_MAX_HEROES && idx < 2 * D2_MAX_HEROES) {
                /* target_idx 10..19 addresses courier 0..9 */
                int ci = idx - D2_MAX_HEROES;
                D2Courier *c = &env->couriers[ci];
                if (c->alive && c->team != h->team) { kind = 5; idx = ci; valid = 1; }
            }
        } else if (kind == 2) {
            if (idx >= 0 && idx < D2_MAX_CREEPS) {
                D2Creep *c = &env->creeps[idx];
                if (c->alive) {
                    if (c->team != h->team) valid = 1;
                    else {
                        /* A-clicking an allied creep inside tower range de-aggros enemy towers (real Dota 2 rule!). */
                        if (env->mode == D2_MODE_5V5) {
                            h->attack_target_kind = 2;
                            h->attack_target_idx = idx;
                            for (int ti = 0; ti < env->num_towers; ++ti) {
                                if (env->towers[ti].alive && env->towers[ti].team != h->team) {
                                    d2_lane_tower_deaggro(env, ti, slot, &env->real.lane_rules);
                                }
                            }
                        }
                        if (c->hp * 2.0f <= c->max_hp) valid = 1; /* deny threshold 50% */
                    }
                }
            }
        } else {
            if (idx >= 24 && idx < 24 + D2_MAX_BARRACKS) {
                int bi = idx - 24;
                D2Barracks *b = &env->barracks[bi];
                if (b->alive && b->team != h->team && !d2_sim_barracks_invulnerable(env, bi)) {
                    kind = 6; idx = bi; valid = 1;
                }
            } else if (idx >= 0 && idx < env->num_towers) {
                D2Tower *t = &env->towers[idx];
                if (t->alive && t->team != h->team && !d2_sim_tower_invulnerable(env, idx)) valid = 1;
            }
        }
        if (!valid) return;
        if (h->attack_windup > 0.0f && h->attack_target_kind == kind &&
            h->attack_target_idx == idx) {
            h->cast_windup = 0.0f;
            h->cast_ability = 0;
            return;
        }
        h->attack_windup = 0.0f;
        h->cast_windup = 0.0f;
        h->cast_ability = 0;
        h->moving = 0u;
        h->attack_target_kind = kind;
        h->attack_target_idx = idx;
        if (kind == 1) {
            if (env->mode == D2_MODE_5V5) {
                d2_lane_trigger_creep_aggro(env, &env->real.lane_rules, slot, a);
            } else {
                /* 1v1 SF legacy creep aggro (500u for 2.3s). */
                D2Hero *th = &env->heroes[idx];
                for (int ci = 0; ci < D2_MAX_CREEPS; ++ci) {
                    D2Creep *c = &env->creeps[ci];
                    if (!c->alive || c->team == h->team) continue;
                    if ((int)th->team != (int)c->team) continue;
                    float dx = c->x - h->x;
                    float dy = c->y - h->y;
                    if (dx * dx + dy * dy <= 500.0f * 500.0f) {
                        c->aggro_hero = slot;
                        c->aggro_timer = 2.3f;
                    }
                }
            }
        }
        return;
    }

    if (cmd == D2_CMD_ATTACK_ROSHAN) {
        if (env->mode != D2_MODE_5V5) return;
        if (!env->roshan.alive || env->roshan.max_hp <= 0.0f) return;
        if (h->attack_windup > 0.0f && h->attack_target_kind == 4 &&
            h->attack_target_idx == 0) {
            h->cast_windup = 0.0f;
            h->cast_ability = 0;
            return;
        }
        h->attack_windup = 0.0f;
        h->cast_windup = 0.0f;
        h->cast_ability = 0;
        h->moving = 0u;
        h->attack_target_kind = 4;
        h->attack_target_idx = 0;
        return;
    }

    if (cmd == D2_CMD_PLACE_WARD) {
        d2_sim_place_ward(env, slot, a);
        return;
    }

    if (cmd >= D2_CMD_CAST_Q && cmd <= D2_CMD_CAST_R) {
        int ab = cmd - D2_CMD_CAST_Q + 1; /* 1=Q 2=W 3=E 4=R */
        if (h->silence_timer > 0.0f) return;
        if (act_agg.state_mask & (D2_STATE_SILENCED | D2_STATE_MUTED | D2_STATE_HEXED)) return;
        if (h->cast_windup > 0.0f) return;
        int is_sf = (h->hero_id == 11 || h->hero_id <= 0);
        if (is_sf) {
            float cost;
            float cd;
            if (ab == 1) { cost = D2_SF_RAZE_MANA; cd = h->cd_q; }
            else if (ab == 2) { cost = D2_SF_RAZE_MANA; cd = h->cd_w; }
            else if (ab == 3) { cost = D2_SF_RAZE_MANA; cd = h->cd_e; }
            else {
                int rr = (int)env->ext.ability_lvl[slot][3];
                if (rr <= 0) rr = d2_sim_sf_requiem_level(h->level);
                if (rr <= 0) return;
                cost = (rr == 1) ? 150.0f : ((rr == 2) ? 175.0f : 200.0f);
                cd = h->cd_r;
            }
            if (cd > 0.0f || h->mp < cost) return;
            h->attack_windup = 0.0f;
            h->attack_target_kind = 0;
            h->attack_target_idx = -1;
            h->moving = 0u;
            h->cast_ability = ab;
            h->cast_windup = (ab == 4) ? D2_SF_REQUIEM_CAST_POINT : 0.55f;
            return;
        }
        const D2HeroAbilityKit *kit = d2_sim_exact_kit(h->hero_id);
        const D2AbilitySpec *spec = d2_sim_kit_spec(kit, ab);
        const D2AbilitySpec742 *spec742 = d2_get_ability_spec_742(h->hero_id, ab - 1);
        int is_passive = 0;
        if (spec && (spec->opcode == D2_OP_PASSIVE || spec->opcode == D2_OP_NONE)) is_passive = 1;
        if (!spec && !spec742) is_passive = 1;
        if (is_passive) return;
        int rank = (int)env->ext.ability_lvl[slot][ab - 1];
        if (rank <= 0) {
            rank = spec ? d2_sim_ability_rank(spec, h->level)
                        : ((ab == 4) ? ((h->level >= 18) ? 3 : (h->level >= 12) ? 2 : (h->level >= 6) ? 1 : 0)
                                     : ((h->level <= 2) ? 1 : (h->level <= 4) ? 2 : (h->level <= 6) ? 3 : 4));
        }
        if (spec742 && rank > (int)spec742->max_level) rank = (int)spec742->max_level;
        if (rank <= 0) return;
        float cost = (spec742 && spec742->mana_cost[rank - 1] > 0.0f) ? spec742->mana_cost[rank - 1]
                   : (spec ? spec->mana[rank - 1] : 0.0f);
        float cp   = (spec742 && spec742->cast_point > 0.0f) ? spec742->cast_point
                   : (spec ? spec->cast_point : 0.0f);
        float cd = (ab == 1) ? h->cd_q : ((ab == 2) ? h->cd_w : ((ab == 3) ? h->cd_e : h->cd_r));
        if (cd > 0.0f || h->mp < cost) return;
        h->attack_windup = 0.0f;
        h->attack_target_kind = 0;
        h->attack_target_idx = a->target_idx; /* cast target slot carried to resolve */
        h->moving = 0u;
        h->cast_ability = ab;
        h->cast_windup = (cp > 0.0f) ? cp : 0.0f;
        float ctx = a->tx;
        float cty = a->ty;
        if (!(ctx == ctx) || !(cty == cty)) { ctx = h->x; cty = h->y; }
        ctx = d2_sim_clampf(ctx, -D2_MAP_HALF + 16.0f, D2_MAP_HALF - 16.0f);
        cty = d2_sim_clampf(cty, -D2_MAP_HALF + 16.0f, D2_MAP_HALF - 16.0f);
        h->move_tx = ctx;
        h->move_ty = cty;
        if (h->cast_windup <= 0.0f) {
            d2_sim_resolve_cast(env, map, slot);
        }
        return;
    }

    if (cmd == D2_CMD_USE_ITEM) {
        int item = a->target_idx;
        /* Consumables from Roshan drops work in every mode (target_idx 6/7). */
        if (item == 6) {
            if (h->has_cheese) {
                h->has_cheese = 0u;
                h->hp += 2500.0f;
                if (h->hp > h->max_hp) h->hp = h->max_hp;
                h->mp += 1500.0f;
                if (h->mp > h->max_mp) h->mp = h->max_mp;
            }
            return;
        }
        if (item == 7) {
            if (h->has_refresher_shard) {
                h->has_refresher_shard = 0u;
                h->cd_q = 0.0f; h->cd_w = 0.0f; h->cd_e = 0.0f; h->cd_r = 0.0f;
                h->tp_cd = 0.0f;
                for (int s = 0; s < 6; ++s) h->inv_cd[s] = 0.0f;
            }
            return;
        }
        int use_ext = (env->mode == D2_MODE_5V5) ||
                      (item >= 0 && item < 6 && h->inv_items[item] > 0);
        if (use_ext) {
            if (item < 0 || item > 5) return;
            int slot_i = item;
            int iid = h->inv_items[slot_i];
            if (iid <= 0) {
                /* Allow targeted item use where target_idx addresses an enemy hero:
                 * fall back to the first filled inventory slot. */
                for (int s = 0; s < 6; ++s) {
                    if (h->inv_items[s] > 0) { slot_i = s; iid = h->inv_items[s]; break; }
                }
            }
            if (iid <= 0) return;
            if (h->inv_cd[slot_i] > 0.0f) return;
            int used = 0;
            if (env->mode == D2_MODE_5V5) {
                D2ConsumableEffect742 cfx = {};
                if (d2_inv742_use_consumable(&env->real.inv742[slot], slot_i,
                                             &h->hp, h->max_hp, &h->mp, h->max_mp, 0, &cfx)) {
                    used = 1;
                    if (cfx.cut_tree && map) {
                        d2_lane_cut_trees_in_radius(map, &env->real.lane_rules, h->x, h->y, 260.0f);
                    }
                    if (cfx.item_id == D2_ITEM742_DUST) {
                        for (int ej = 0; ej < D2_MAX_HEROES; ++ej) {
                            D2Hero *eh = &env->heroes[ej];
                            if (!eh->alive || eh->team == h->team) continue;
                            float d = sqrtf((eh->x - h->x)*(eh->x - h->x) + (eh->y - h->y)*(eh->y - h->y));
                            d2_inv742_apply_dust(&env->real.inv742[ej], &cfx, d);
                        }
                    } else if (cfx.item_id == D2_ITEM742_SMOKE) {
                        for (int aj = 0; aj < D2_MAX_HEROES; ++aj) {
                            D2Hero *ah = &env->heroes[aj];
                            if (!ah->alive || ah->team != h->team) continue;
                            float d = sqrtf((ah->x - h->x)*(ah->x - h->x) + (ah->y - h->y)*(ah->y - h->y));
                            d2_inv742_apply_smoke(&env->real.inv742[aj], &cfx, d);
                        }
                    }
                    h->inv_items[slot_i] = env->real.inv742[slot].main_slots[slot_i];
                    h->inv_cd[slot_i] = env->real.inv742[slot].main_cd[slot_i];
                    h->inv_charges[slot_i] = env->real.inv742[slot].main_charges[slot_i];
                    return;
                }
            }
            const D2ItemExtSpec *isp = (iid < D2_NUM_ITEMS_EXT_742) ? d2_item_ext_spec(iid) : NULL;
            if (!isp || !isp->is_active) return;
            float tx = a->tx, ty = a->ty;
            if (!(tx == tx) || !(ty == ty)) { tx = h->x; ty = h->y; }
            used = d2_item_ext_use(env, &env->ext, map, slot, iid, tx, ty, a->target_idx);
            if (used) {
                if (isp->cooldown > 0.0f) h->inv_cd[slot_i] = isp->cooldown;
                if (h->inv_charges[slot_i] > 0) h->inv_charges[slot_i] -= 1;
                if (env->mode == D2_MODE_5V5) {
                    /* Disjoint on Blink/Manta/Eul; Basic dispel on Manta/BKB/Eul/Lotus/Greaves; 2 Illusions on Manta! */
                    if (iid == D2_ITEM_EXT_BLINK_DAGGER || iid == D2_ITEM_EXT_MANTA_STYLE || iid == D2_ITEM_EXT_EULS_SCEPTER) {
                        d2_combat_disjoint_hero(&env->real.combat, env, slot);
                    }
                    if (iid == D2_ITEM_EXT_MANTA_STYLE || iid == D2_ITEM_EXT_BLACK_KING_BAR ||
                        iid == D2_ITEM_EXT_EULS_SCEPTER || iid == D2_ITEM_EXT_LOTUS_ORB ||
                        iid == D2_ITEM_EXT_GUARDIAN_GREAVES) {
                        d2_combat_dispel(env, slot, 0);
                    }
                    if (iid == D2_ITEM_EXT_MANTA_STYLE) {
                        float dealt = (h->proj_speed > 0.0f) ? 0.28f : 0.33f;
                        float taken = (h->proj_speed > 0.0f) ? 4.0f : 3.5f;
                        d2_summon_spawn_illusion(env, &env->real.summons, slot, slot,
                                                 h->x + 60.0f, h->y, h->z, 20.0f, dealt, taken, 20.0f, 20.0f);
                        d2_summon_spawn_illusion(env, &env->real.summons, slot, slot,
                                                 h->x - 60.0f, h->y, h->z, 20.0f, dealt, taken, 20.0f, 20.0f);
                    }
                }
            }
            return;
        }
        if (item == 0) {
            if (h->items[0] > 0 && h->salve_timer <= 0.0f) {
                h->items[0] -= 1;
                h->salve_timer = 8.0f;
            }
        } else if (item == 1) {
            if (h->items[1] > 0) {
                h->items[1] -= 1;
                h->mp += 100.0f;
                if (h->mp > h->max_mp) h->mp = h->max_mp;
            }
        } else if (item == 2) {
            if (h->items[2] > 0) {
                h->items[2] -= 1;
                h->hp += 85.0f;
                if (h->hp > h->max_hp) h->hp = h->max_hp;
            }
        } else if (item == 3) {
            if (h->items[5] > 0) {
                h->items[5] -= 1;
                h->bottle_timer = 3.0f;
            }
        }
        return;
    }

    if (cmd == D2_CMD_BUY_ITEM) {
        int item = a->target_idx;
        if (env->mode == D2_MODE_1V1_SF) {
            /* Legacy 1v1 quick-buy IDs 0..5 (Salve/Mango/Faerie/Branch/Boots/Bottle). */
            if (item < 0 || item > 5) return;
            float cost;
            if (item == 0) cost = 100.0f;
            else if (item == 1) cost = 65.0f;
            else if (item == 2) cost = 65.0f;
            else if (item == 3) cost = 50.0f;
            else if (item == 4) cost = 500.0f;
            else cost = 675.0f;
            if (h->gold < cost) return;
            if (item == 4 && h->items[4] >= 1) return;
            if (item == 5 && h->items[5] >= 3) return;
            h->gold -= cost;
            if (item == 5) {
                h->items[5] = 3;
            } else if (item == 4) {
                h->items[4] = 1;
                h->move_speed += 45.0f;
            } else {
                h->items[item] += 1;
            }
            return;
        }
        /* 5v5 full Patch 7.42 shop: supports ALL 308 items (1..D2_NUM_ITEMS_742-1),
         * recipe auto-combine, secret shop, stash, backpack, Scepter/Shard flags,
         * and preserves 100% compatibility with legacy 1..66 IDs! */
        if (item < 1 || item >= D2_NUM_ITEMS_742) return;
        int hero_base = d2_sim_at_base_shop(env, map, slot);
        int hero_secret = d2_sim_at_secret_shop(h->x, h->y, 0.0f);
        D2Courier *c = &env->couriers[slot];
        int courier_secret = (c->alive && d2_sim_at_secret_shop(c->x, c->y, 0.0f));
        /* Legacy secret-shop courier delivery path for IDs 1..66 when only courier is at secret shop. */
        if (item < D2_NUM_ITEMS_EXT_742 && d2_item_requires_secret_shop(item) && !hero_secret && courier_secret) {
            const D2ItemExtSpec *sp = d2_item_ext_spec(item);
            if (!sp || h->gold < (float)sp->cost) return;
            if (!d2_sim_courier_give_item(env, slot, item)) return;
            if (!d2_lane_spend_gold(env, &env->real.lane_rules, slot, (float)sp->cost)) h->gold -= (float)sp->cost;
            return;
        }
        /* Keep inv742 and reliable/unreliable gold synced with any direct mutations. */
        D2Inventory742 *inv = &env->real.inv742[slot];
        {
            float sum = env->real.lane_rules.reliable_gold[slot] + env->real.lane_rules.unreliable_gold[slot];
            if (fabsf(h->gold - sum) > 1e-3f) {
                env->real.lane_rules.unreliable_gold[slot] = fmaxf(0.0f, h->gold - env->real.lane_rules.reliable_gold[slot]);
            }
        }
        for (int s = 0; s < 6; ++s) {
            if (inv->main_slots[s] == 0 && h->inv_items[s] > 0) inv->main_slots[s] = h->inv_items[s];
            if (inv->stash[s] == 0 && h->stash_items[s] > 0) inv->stash[s] = h->stash_items[s];
        }
        float gold_before = h->gold;
        if (d2_inv742_buy(inv, &h->gold, item, hero_base, hero_secret, env->game_time)) {
            float spent = gold_before - h->gold;
            if (spent > 0.0f) {
                float first = spent < env->real.lane_rules.unreliable_gold[slot] ? spent : env->real.lane_rules.unreliable_gold[slot];
                env->real.lane_rules.unreliable_gold[slot] -= first;
                env->real.lane_rules.reliable_gold[slot] -= (spent - first);
                if (env->real.lane_rules.reliable_gold[slot] < 0.0f) env->real.lane_rules.reliable_gold[slot] = 0.0f;
            }
            for (int s = 0; s < 6; ++s) {
                int prev_id = h->inv_items[s];
                h->inv_items[s] = inv->main_slots[s];
                h->inv_charges[s] = inv->main_charges[s];
                h->stash_items[s] = inv->stash[s];
                if (h->inv_items[s] > 0 && h->inv_items[s] != prev_id && h->inv_items[s] < D2_NUM_ITEMS_EXT_742) {
                    d2_item_ext_apply_passives(h, h->inv_items[s]);
                }
            }
            /* Track Aghanim's Scepter / Blessing / Shard ownership! */
            if (item == D2_ITEM742_ULTIMATE_SCEPTER || item == D2_ITEM742_ULTIMATE_SCEPTER_2) {
                env->real.summons.has_scepter[slot] = 1u;
            }
            if (item == D2_ITEM742_AGHANIMS_SHARD) {
                env->real.summons.has_shard[slot] = 1u;
                env->real.objectives.has_shard[slot] = 1u;
            }
            if (item == D2_ITEM742_BOTTLE) env->real.objectives.has_bottle[slot] = 1u;
            return;
        }
        return;
    }

    /* ---- Extended Commands 19..23 (Real Patch 7.42 Dota 2 Action Space) ---- */
    if (cmd == D2_CMD_CAST_D || cmd == D2_CMD_CAST_F) {
        int upg = (cmd == D2_CMD_CAST_D) ? D2_UPGRADE_SCEPTER_742 : D2_UPGRADE_SHARD_742;
        if (h->silence_timer > 0.0f || (act_agg.state_mask & (D2_STATE_SILENCED | D2_STATE_HEXED))) return;
        const D2GrantedAbility742 *ga = d2_upgrade_start_cooldown_742(&env->real.summons, slot, h->hero_id, upg, 0, 1);
        if (ga) {
            if (h->mp >= 75.0f) h->mp -= 75.0f;
        }
        return;
    }

    if (cmd == D2_CMD_TOGGLE_ITEM) {
        int slot_i = a->target_idx;
        if (slot_i >= 0 && slot_i < 6) {
            if (env->real.inv742[slot].main_slots[slot_i] == 0 && h->inv_items[slot_i] > 0) {
                env->real.inv742[slot].main_slots[slot_i] = h->inv_items[slot_i];
            }
            d2_inv742_toggle_hp(&env->real.inv742[slot], slot_i, &h->hp);
            if (h->hp > h->max_hp) h->hp = h->max_hp;
        }
        return;
    }

    if (cmd == D2_CMD_SWAP_SLOT) {
        int near_shop = d2_sim_at_base_shop(env, map, slot) || d2_sim_at_secret_shop(h->x, h->y, 0.0f);
        D2Inventory742 *inv = &env->real.inv742[slot];
        if (a->target_idx >= 200) {
            int s = a->target_idx - 200;
            d2_inv742_disassemble(inv, s);
        } else if (a->target_idx >= 100) {
            int s = a->target_idx - 100;
            float before = h->gold;
            if (d2_inv742_sell(inv, &h->gold, s, near_shop, env->game_time)) {
                d2_lane_add_gold(env, &env->real.lane_rules, slot, h->gold - before, 0);
                h->gold = env->real.lane_rules.reliable_gold[slot] + env->real.lane_rules.unreliable_gold[slot];
            }
        } else {
            int sa = (a->target_idx >= 16) ? (a->target_idx / 16) : a->target_idx;
            int sb = (a->target_idx >= 16) ? (a->target_idx % 16) : (int)a->tx;
            d2_inv742_swap(inv, sa, sb, near_shop);
        }
        for (int s = 0; s < 6; ++s) {
            h->inv_items[s] = inv->main_slots[s];
            h->inv_charges[s] = inv->main_charges[s];
        }
        return;
    }

    if (cmd == D2_CMD_INTERACT) {
        if (env->mode != D2_MODE_5V5) return;
        int sub = a->target_idx;
        D2ObjectivesState *obj = &env->real.objectives;
        if (sub == 1 || sub == 0) {
            for (int si = 0; si < D2_OBJ_SITE_COUNT; ++si) {
                if (d2_obj_interact_twin_gate(obj, env, slot, si)) return;
            }
        }
        if (sub == 2 || sub == 0) {
            for (int si = 0; si < D2_OBJ_SITE_COUNT; ++si) {
                if (d2_obj_interact_lotus(obj, env, slot, si)) return;
            }
        }
        if (sub == 3 || sub == 0) {
            for (int wi = 0; wi < D2_OBJ_WATCHER_COUNT; ++wi) {
                if (d2_obj_interact_watcher(obj, env, slot, wi)) return;
            }
        }
        if (sub == 4 || sub == 0) {
            for (int oi = 0; oi < D2_OBJ_SITE_COUNT; ++oi) {
                if (d2_obj_interact_outpost(obj, env, slot, oi)) return;
            }
        }
        if (sub == 5) {
            /* Attack Tormentor directly if in attack range. */
            if (obj->tormentor.alive && h->attack_cd <= 0.0f) {
                float dx = obj->tormentor.pos.x - h->x;
                float dy = obj->tormentor.pos.y - h->y;
                float r = h->attack_range + 120.0f;
                if (dx * dx + dy * dy <= r * r) {
                    float nw[D2_MAX_HEROES];
                    for (int k = 0; k < D2_MAX_HEROES; ++k) {
                        nw[k] = env->heroes[k].gold + (float)env->heroes[k].cs * 40.0f;
                    }
                    D2ObjTormentorHit hit = d2_obj_damage_tormentor(obj, env, slot, h->base_dmg, D2_SIM_DMG_PHYSICAL, nw, NULL);
                    if (hit.reflected_magic_per_hero > 0.0f && hit.reflected_hero_mask) {
                        for (int rk = 0; rk < D2_MAX_HEROES; ++rk) {
                            if (hit.reflected_hero_mask & (1u << rk)) {
                                d2_sim_damage_hero_ex(env, rk, hit.reflected_magic_per_hero, 4, 0, 2, 0, D2_SIM_DMG_MAGICAL);
                            }
                        }
                    }
                    if (hit.shard_recipient >= 0 && hit.shard_recipient < D2_MAX_HEROES) {
                        env->real.summons.has_shard[hit.shard_recipient] = 1u;
                    }
                    h->attack_cd = d2_sim_hero_attack_interval(h);
                }
            }
            return;
        }
        if (sub == 6) {
            /* Craft Neutral Artifact + Enchantment: tier in (int)a->tx, artifact in (int)a->ty */
            int tier = (int)a->tx;
            int art = (int)a->ty;
            if (tier < 1 || tier > 4) tier = (env->game_time >= 3000.0f) ? 4 : ((env->game_time >= 1800.0f) ? 3 : ((env->game_time >= 900.0f) ? 2 : 1));
            int ench = 0;
            for (int id = 1; id < D2_NUM_ITEMS_742; ++id) {
                const D2ItemSpec742 *sp = d2_item742_spec(id);
                if (art <= 0 && (sp->flags & D2_ITEM742_NEUTRAL_ARTIFACT) && sp->neutral_tier == tier) art = id;
                if (ench <= 0 && (sp->flags & D2_ITEM742_NEUTRAL_ENCHANT) && sp->neutral_tier == tier) ench = id;
                if (art > 0 && ench > 0) break;
            }
            d2_inv742_craft_neutral(&env->real.inv742[slot], tier, art, ench, env->game_time);
            return;
        }
        if (sub == 7) {
            /* Issue micro order to all summons/illusions owned by this hero. */
            d2_summon_issue_order(&env->real.summons, slot, D2_CMD_MOVE, a->tx, a->ty, 0, -1);
            return;
        }
        return;
    }
}

/* ---------------- Combat / spells ---------------- */

DOTA_HD void d2_sim_spawn_projectile(D2EnvState *env, float x, float y, float speed, float dmg,
                                     int src_kind, int src_idx, int dst_kind, int dst_idx,
                                     int team, int is_deny, int miss) {
    for (int i = 0; i < D2_MAX_PROJ; ++i) {
        D2Projectile *p = &env->projs[i];
        if (p->active) continue;
        p->x = x;
        p->y = y;
        p->speed = speed;
        p->dmg = dmg;
        p->src_kind = src_kind;
        p->src_idx = src_idx;
        p->dst_kind = dst_kind;
        p->dst_idx = dst_idx;
        p->active = 1u;
        p->team = (uint8_t)team;
        p->is_deny = (uint8_t)is_deny;
        p->highground_miss = (uint8_t)miss;
        return;
    }
}

DOTA_HD void d2_sim_damage_courier(D2EnvState *env, int ci, float dmg, int src_team) {
    if (!env || ci < 0 || ci >= D2_MAX_HEROES) return;
    D2Courier *c = &env->couriers[ci];
    if (!c->alive || c->max_hp <= 0.0f || dmg <= 0.0f) return;
    if (c->team == (uint8_t)src_team) return;
    c->hp -= dmg;
    if (c->hp > 0.0f) return;
    c->hp = 0.0f;
    c->alive = 0u;
    c->state = 0u;
    int owner = (int)c->owner_slot;
    if (owner < 0 || owner >= D2_MAX_HEROES) owner = ci;
    const D2Hero *oh = &env->heroes[owner];
    float kill_gold = 25.0f + 5.0f * (float)oh->level;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *eh = &env->heroes[i];
        if (eh->max_hp <= 0.0f) continue;
        if ((int)eh->team == src_team) eh->gold += kill_gold;
    }
    c->respawn_timer = 50.0f + 7.0f * (float)oh->level;
}

DOTA_HD float d2_sim_apply_hero_attack_procs(D2EnvState *env, int attacker,
                                             int target, float base_dmg) {
    if (!env || attacker < 0 || attacker >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 1.0f;
    D2Hero *ah = &env->heroes[attacker];
    float mult = 1.0f;
    for (int s = 0; s < 6; ++s) {
        int iid = ah->inv_items[s];
        if (iid <= 0) continue;
        mult *= d2_item_ext_on_attack_proc(env, &env->ext, attacker, target, iid, base_dmg);
    }
    return mult;
}

DOTA_HD_NOINLINE void d2_sim_launch_hero_attack(D2EnvState *env, const D2MapData *map, int slot) {
    D2Hero *h = &env->heroes[slot];
    int kind = h->attack_target_kind;
    int idx = h->attack_target_idx;
    if (kind == 0) return;
    float tz = 0.0f;
    int valid = 0;
    int is_deny = 0;
    if (kind == 1) {
        if (idx >= 0 && idx < D2_MAX_HEROES) {
            D2Hero *t = &env->heroes[idx];
            if (t->max_hp > 0.0f && t->alive && t->team != h->team) {
                tz = t->z; valid = 1;
            }
        }
    } else if (kind == 2) {
        if (idx >= 0 && idx < D2_MAX_CREEPS) {
            D2Creep *c = &env->creeps[idx];
            if (c->alive) {
                int ally = (c->team == h->team);
                if (!ally || c->hp * 2.0f <= c->max_hp) {
                    tz = c->z; valid = 1;
                    if (ally) is_deny = 1;
                }
            }
        }
    } else if (kind == 3) {
        if (idx >= 0 && idx < env->num_towers) {
            D2Tower *t = &env->towers[idx];
            if (t->alive && t->team != h->team && !d2_sim_tower_invulnerable(env, idx)) {
                tz = t->z; valid = 1;
            }
        }
    } else if (kind == 4) {
        if (env->roshan.alive && env->roshan.max_hp > 0.0f) {
            tz = d2_sim_map_z(map, env->roshan.x, env->roshan.y);
            valid = 1;
        }
    } else if (kind == 5) {
        if (idx >= 0 && idx < D2_MAX_HEROES) {
            D2Courier *c = &env->couriers[idx];
            if (c->alive && c->team != h->team) { tz = c->z; valid = 1; }
        }
    } else if (kind == 6) {
        if (idx >= 0 && idx < D2_MAX_BARRACKS) {
            D2Barracks *b = &env->barracks[idx];
            if (b->alive && b->team != h->team && !d2_sim_barracks_invulnerable(env, idx)) {
                tz = b->z; valid = 1;
            }
        }
    }
    if (!valid) {
        h->attack_target_kind = 0;
        h->attack_target_idx = -1;
        return;
    }
    /* 7.42 attack roll: 16..22 + floor(AGI) + Necromastery bonus per soul. */
    int roll = (int)(d2_sim_rand01(&env->rng_state) * 7.0f);
    if (roll < 0) roll = 0;
    if (roll > 6) roll = 6;
    float dmg;
    if (h->hero_id == 11 || h->hero_id <= 0) {
        dmg = D2_SF_BASE_DMG_MIN + (float)roll +
              floorf(d2_sim_sf_agi(h->level)) +
              d2_sim_sf_soul_dmg_per_soul(h->level) * (float)h->souls;
    } else {
        dmg = h->base_dmg + ((float)roll - 3.0f);
        if (dmg < 1.0f) dmg = 1.0f;
    }
    const D2HeroBase742 *b = d2_sim_hero_base(h->hero_id);
    int is_melee = (b && !b->is_ranged && h->hero_id != 11 && h->hero_id > 0);
    int has_true_strike = 0;
    if (env->mode == D2_MODE_5V5) {
        for (int s = 0; s < 6; ++s) {
            int iid = h->inv_items[s];
            if (iid == D2_ITEM_EXT_MONKEY_KING_BAR || iid == D2_ITEM_EXT_BLOODTHORN) { has_true_strike = 1; break; }
        }
    }
    int miss = 0;
    if (env->mode == D2_MODE_5V5) {
        float ps_check = is_melee ? 0.0f : ((h->proj_speed > 0.0f) ? h->proj_speed : 1200.0f);
        miss = d2_lane_roll_uphill_miss(&env->rng_state, ps_check, h->z, tz, has_true_strike);
    } else if (!is_melee && h->z < tz - 0.5f) {
        if (d2_sim_rand01(&env->rng_state) < 0.25f) miss = 1;
    }
    if (env->mode == D2_MODE_5V5) {
        dmg += d2_obj_rune_attack_bonus(&env->real.objectives, slot, h->base_dmg);
        d2_obj_on_attack_or_cast(&env->real.objectives, slot);
    }
    if (is_melee) {
        if (kind == 1 && idx >= 0 && idx < D2_MAX_HEROES) {
            D2ModAggStats t_agg = d2_mod_aggregate(&env->ext.mods[idx]);
            if (env->mode == D2_MODE_5V5 &&
                d2_combat_roll_evasion(&env->rng_state, t_agg.evasion, has_true_strike, 0.0f)) {
                /* evaded */
            } else {
                float mult = d2_sim_apply_hero_attack_procs(env, slot, idx, dmg);
                dmg *= mult;
                if (env->mode == D2_MODE_5V5) {
                    float before_hp = env->heroes[idx].hp;
                    d2_combat_on_hero_attack_hit(&env->real.combat, env, slot, idx, dmg);
                    /* Sync any kill accounting if unified attack killed target. */
                    if (env->heroes[idx].hp <= 0.0f && before_hp > 0.0f && env->heroes[idx].alive) {
                        env->heroes[idx].hp = 1.0f;
                        d2_sim_damage_hero(env, idx, 10.0f, 1, slot, (int)h->team, 1);
                    }
                } else {
                    d2_sim_damage_hero(env, idx, dmg, 1, slot, (int)h->team, 1);
                }
            }
        } else if (kind == 2) {
            d2_sim_damage_creep(env, idx, dmg, 1, slot, (int)h->team, is_deny);
        } else if (kind == 3) {
            d2_sim_damage_tower(env, idx, dmg, (int)h->team);
        } else if (kind == 4) {
            d2_sim_damage_roshan(env, dmg, 1, slot, (int)h->team);
        } else if (kind == 5) {
            d2_sim_damage_courier(env, idx, dmg, (int)h->team);
        } else if (kind == 6) {
            d2_sim_damage_barracks(env, idx, dmg, (int)h->team);
        }
    } else {
        float ox = h->x + cosf(h->yaw) * 24.0f;
        float oy = h->y + sinf(h->yaw) * 24.0f;
        float ps = (h->proj_speed > 0.0f) ? h->proj_speed : 1200.0f;
        if (h->hero_id == 11 || h->hero_id <= 0) ps = D2_SF_PROJECTILE_SPEED;
        d2_sim_spawn_projectile(env, ox, oy, ps, dmg, 1, slot, kind, idx,
                                (int)h->team, is_deny, miss);
    }
    /* Full attack cycle = BAT / (AS/100), including the attack point. */
    float interval = d2_sim_hero_attack_interval(h);
    float ap = (h->attack_point > 0.0f) ? h->attack_point : D2_SF_ATTACK_POINT;
    if (h->hero_id == 11 || h->hero_id <= 0) ap = D2_SF_ATTACK_POINT;
    h->attack_cd = interval - ap;
    if (h->attack_cd < 0.0f) h->attack_cd = 0.0f;
}

DOTA_HD void d2_sim_apply_stun(D2Hero *t, float dur, int pierces_bkb) {
    if (!t || !t->alive || t->max_hp <= 0.0f || dur <= 0.0f) return;
    if (t->bkb_timer > 0.0f && !pierces_bkb) return;
    if (dur > t->stun_timer) t->stun_timer = dur;
    t->moving = 0u;
    t->attack_windup = 0.0f;
    t->cast_windup = 0.0f;
    t->cast_ability = 0;
    t->attack_target_kind = 0;
    t->attack_target_idx = -1;
}

DOTA_HD void d2_sim_apply_slow(D2Hero *t, float dur, float pct, int pierces_bkb) {
    if (!t || !t->alive || t->max_hp <= 0.0f || dur <= 0.0f || pct <= 0.0f) return;
    if (t->bkb_timer > 0.0f && !pierces_bkb) return;
    if (pct > 0.8f) pct = 0.8f;
    if (dur >= t->slow_timer) {
        t->slow_timer = dur;
        t->slow_pct = pct;
    } else if (pct > t->slow_pct) {
        t->slow_pct = pct;
    }
}

DOTA_HD void d2_sim_apply_silence(D2Hero *t, float dur, int pierces_bkb) {
    if (!t || !t->alive || t->max_hp <= 0.0f || dur <= 0.0f) return;
    if (t->bkb_timer > 0.0f && !pierces_bkb) return;
    if (dur > t->silence_timer) t->silence_timer = dur;
}

DOTA_HD void d2_sim_ability_damage_hero(D2EnvState *env, int target_slot,
                                        int src_slot, float raw, int dmg_type,
                                        int pierces_bkb) {
    if (target_slot < 0 || target_slot >= D2_MAX_HEROES) return;
    D2Hero *t = &env->heroes[target_slot];
    if (t->max_hp <= 0.0f || !t->alive || raw <= 0.0f) return;
    if (dmg_type == D2_SIM_DMG_PURE && t->bkb_timer > 0.0f && !pierces_bkb) return;
    d2_sim_damage_hero_ex(env, target_slot, raw, 1, src_slot,
                          (int)env->heroes[src_slot].team, 1, dmg_type);
}

DOTA_HD int d2_sim_pick_unit_hero_target(const D2EnvState *env, const D2Hero *h,
                                         float range, int pref_idx) {
    float max_d2 = (range > 0.0f) ? (range + 50.0f) * (range + 50.0f) : 1.0e24f;
    if (pref_idx >= 0 && pref_idx < D2_MAX_HEROES) {
        const D2Hero *t = &env->heroes[pref_idx];
        if (t->max_hp > 0.0f && t->alive && t->team != h->team) {
            float dx = t->x - h->x;
            float dy = t->y - h->y;
            if (dx * dx + dy * dy <= max_d2) return pref_idx;
        }
    }
    int best = -1;
    float best_d2 = max_d2;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *t = &env->heroes[i];
        if (t->max_hp <= 0.0f || !t->alive || t->team == h->team) continue;
        float dx = t->x - h->x;
        float dy = t->y - h->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= max_d2 && (best < 0 || d2 < best_d2)) { best = i; best_d2 = d2; }
    }
    return best;
}

DOTA_HD int d2_sim_pick_unit_creep_target(const D2EnvState *env, const D2Hero *h,
                                          float range, int pref_idx) {
    float max_d2 = (range > 0.0f) ? (range + 50.0f) * (range + 50.0f) : 1.0e24f;
    if (pref_idx >= 0 && pref_idx < D2_MAX_CREEPS) {
        const D2Creep *c = &env->creeps[pref_idx];
        if (c->alive && c->team != h->team) {
            float dx = c->x - h->x;
            float dy = c->y - h->y;
            if (dx * dx + dy * dy <= max_d2) return pref_idx;
        }
    }
    int best = -1;
    float best_d2 = max_d2;
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        const D2Creep *c = &env->creeps[i];
        if (!c->alive || c->team == h->team) continue;
        float dx = c->x - h->x;
        float dy = c->y - h->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= max_d2 && (best < 0 || d2 < best_d2)) { best = i; best_d2 = d2; }
    }
    return best;
}

DOTA_HD int d2_sim_coord_ok(float v) {
    return (v == v) && (v <= 1.0e6f) && (v >= -1.0e6f);
}

DOTA_HD void d2_sim_ability_center(const D2Hero *h, const D2AbilitySpec *spec,
                                   float tx, float ty, float *cx, float *cy) {
    if (spec->range <= 0.0f) {
        *cx = h->x;
        *cy = h->y;
        return;
    }
    if (!d2_sim_coord_ok(tx) || !d2_sim_coord_ok(ty)) {
        *cx = h->x;
        *cy = h->y;
        return;
    }
    float dx = tx - h->x;
    float dy = ty - h->y;
    float dist = sqrtf(dx * dx + dy * dy);
    if (dist < 0.001f) {
        *cx = h->x;
        *cy = h->y;
        return;
    }
    float use = dist;
    if (use > spec->range) use = spec->range;
    float inv = 1.0f / dist;
    *cx = h->x + dx * inv * use;
    *cy = h->y + dy * inv * use;
}

DOTA_HD_NOINLINE void d2_sim_resolve_cast(D2EnvState *env, const D2MapData *map, int slot) {
    D2Hero *h = &env->heroes[slot];
    int ab = h->cast_ability;
    h->cast_ability = 0;
    if (h->hero_id == 11 || h->hero_id <= 0) {
        if (ab >= 1 && ab <= 3) {
            if (h->mp < D2_SF_RAZE_MANA) return;
            h->mp -= D2_SF_RAZE_MANA;
            if (ab == 1) h->cd_q = D2_SF_RAZE_CD;
            else if (ab == 2) h->cd_w = D2_SF_RAZE_CD;
            else h->cd_e = D2_SF_RAZE_CD;
            float dist = (ab == 1) ? 200.0f : ((ab == 2) ? 450.0f : 700.0f);
            float ex = h->x + cosf(h->yaw) * dist;
            float ey = h->y + sinf(h->yaw) * dist;
            int fx = (int)h->team;
            env->raze_fx_x[fx] = ex;
            env->raze_fx_y[fx] = ey;
            env->raze_fx_timer[fx] = 0.5f;

            float base_dmg = d2_sim_sf_raze_damage(h->level);
            float stack_bonus = d2_sim_sf_raze_stack_damage(h->level);
            int er = (int)env->ext.ability_lvl[slot][ab - 1];
            if (er > 0) {
                if (er > 4) er = 4;
                static const float raze_base[4] = { 85.0f, 150.0f, 215.0f, 280.0f };
                static const float raze_sbon[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
                base_dmg = raze_base[er - 1];
                stack_bonus = raze_sbon[er - 1];
            }
            float soul_bonus = D2_SF_RAZE_SOUL_DMG * (float)h->souls;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *t = &env->heroes[i];
                if (t->max_hp <= 0.0f || !t->alive || t->team == h->team) continue;
                float dx = t->x - ex;
                float dy = t->y - ey;
                if (dx * dx + dy * dy <= 250.0f * 250.0f) {
                    float dmg = base_dmg + stack_bonus * (float)t->raze_stacks + soul_bonus;
                    t->raze_stacks += 1;
                    if (t->raze_stacks > D2_SF_RAZE_MAX_STACKS) {
                        t->raze_stacks = D2_SF_RAZE_MAX_STACKS;
                    }
                    t->raze_stack_timer = D2_SF_RAZE_STACK_DURATION;
                    d2_sim_damage_hero_ex(env, i, dmg, 1, slot, (int)h->team, 1,
                                          D2_SIM_DMG_MAGICAL);
                }
            }
            for (int i = 0; i < D2_MAX_CREEPS; ++i) {
                D2Creep *c = &env->creeps[i];
                if (!c->alive || c->team == h->team) continue;
                float dx = c->x - ex;
                float dy = c->y - ey;
                if (dx * dx + dy * dy <= 250.0f * 250.0f) {
                    d2_sim_damage_creep_ex(env, i, base_dmg + soul_bonus, 1, slot,
                                           (int)h->team, 0, D2_SIM_DMG_MAGICAL);
                }
            }
        } else if (ab == 4) {
            int rr = (int)env->ext.ability_lvl[slot][3];
            if (rr <= 0) rr = d2_sim_sf_requiem_level(h->level);
            if (rr <= 0) return;
            if (rr > 3) rr = 3;
            float cost = (rr == 1) ? 150.0f : ((rr == 2) ? 175.0f : 200.0f);
            if (h->mp < cost) return;
            h->mp -= cost;
            h->cd_r = (rr == 1) ? 120.0f : ((rr == 2) ? 110.0f : 100.0f);
            int lines = 1 + h->souls;
            float rdmg = (rr == 1) ? 80.0f : ((rr == 2) ? 120.0f : 160.0f);
            float total = (float)lines * rdmg;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *t = &env->heroes[i];
                if (t->max_hp <= 0.0f || !t->alive || t->team == h->team) continue;
                float dx = t->x - h->x;
                float dy = t->y - h->y;
                if (dx * dx + dy * dy <= 1500.0f * 1500.0f) {
                    d2_sim_damage_hero_ex(env, i, total, 1, slot, (int)h->team, 1,
                                          D2_SIM_DMG_MAGICAL);
                }
            }
            for (int i = 0; i < D2_MAX_CREEPS; ++i) {
                D2Creep *c = &env->creeps[i];
                if (!c->alive || c->team == h->team) continue;
                float dx = c->x - h->x;
                float dy = c->y - h->y;
                if (dx * dx + dy * dy <= 1500.0f * 1500.0f) {
                    d2_sim_damage_creep_ex(env, i, total, 1, slot, (int)h->team, 0,
                                           D2_SIM_DMG_MAGICAL);
                }
            }
        }
        return;
    }

    const D2HeroAbilityKit *kit = d2_sim_exact_kit(h->hero_id);
    const D2AbilitySpec *spec = d2_sim_kit_spec(kit, ab);
    const D2AbilitySpec742 *spec742 = d2_get_ability_spec_742(h->hero_id, ab - 1);
    if (!spec && !spec742) return;
    if (spec && (spec->opcode == D2_OP_PASSIVE || spec->opcode == D2_OP_NONE)) return;
    int rank = (int)env->ext.ability_lvl[slot][ab - 1];
    if (rank <= 0) {
        rank = spec ? d2_sim_ability_rank(spec, h->level)
                    : ((ab == 4) ? ((h->level >= 18) ? 3 : (h->level >= 12) ? 2 : (h->level >= 6) ? 1 : 0)
                                 : ((h->level <= 2) ? 1 : (h->level <= 4) ? 2 : (h->level <= 6) ? 3 : 4));
    }
    if (spec742 && rank > (int)spec742->max_level) rank = (int)spec742->max_level;
    if (rank <= 0) return;
    float cost = (spec742 && spec742->mana_cost[rank - 1] > 0.0f) ? spec742->mana_cost[rank - 1]
               : (spec ? spec->mana[rank - 1] : 0.0f);
    if (h->mp < cost) return;
    /* Non-kit 127-hero registry dispatch runs before mana/cooldown commit so
     * an unhandled passive cannot burn resources. */
    int reg_ok_pre = 0;
    if (!spec && env->mode == D2_MODE_5V5) {
        int reg_tidx = h->attack_target_idx;
        reg_ok_pre = d2_hero_registry_cast(env, &env->ext, map, slot, ab - 1,
                                           h->move_tx, h->move_ty, reg_tidx);
        if (!reg_ok_pre && spec742->target_type == 0u) return;
    }
    h->mp -= cost;
    float cdv = (spec742 && spec742->cooldown[rank - 1] > 0.0f) ? spec742->cooldown[rank - 1]
              : (spec ? spec->cd[rank - 1] : 10.0f);
    if (ab == 1) h->cd_q = cdv;
    else if (ab == 2) h->cd_w = cdv;
    else if (ab == 3) h->cd_e = cdv;
    else h->cd_r = cdv;
    if (reg_ok_pre) {
        h->attack_target_idx = -1;
        return;
    }
    /* Clean-room 127-hero registry cast execution (5v5 live macro engine).
     * Preserve the legacy 742 kit path for the 20 curated kit heroes unless
     * an ability was explicitly leveled through D2_CMD_LEVEL_UP, so existing
     * 1v1/5v5 regression vectors remain bit-consistent. */
    int explicit_ab = (env->ext.ability_lvl[slot][ab - 1] > 0) ? 1 : 0;
    int legacy_kit = (spec != NULL) ? 1 : 0;
    if (env->mode == D2_MODE_5V5 && (!legacy_kit || explicit_ab)) {
        int reg_tidx = h->attack_target_idx;
        int reg_ok = d2_hero_registry_cast(env, &env->ext, map, slot, ab - 1,
                                           h->move_tx, h->move_ty, reg_tidx);
        if (reg_ok) {
            h->attack_target_idx = -1;
            return;
        }
    }
    if (!spec && spec742->target_type == 0u) return;
    float dmg = (spec742 && spec742->damage[rank - 1] > 0.0f) ? spec742->damage[rank - 1]
              : (spec ? spec->dmg[rank - 1] : 0.0f);
    float dur = (spec742 && spec742->duration[rank - 1] > 0.0f) ? spec742->duration[rank - 1]
              : (spec ? spec->dur[rank - 1] : 0.0f);
    int pierce = spec742 ? (int)spec742->pierces_bkb : (spec ? (int)spec->pierces_bkb : 0);
    int dmg_type = (spec742 && spec742->damage_type > 0u)
                 ? ((spec742->damage_type == 1u) ? D2_SIM_DMG_PHYSICAL
                    : (spec742->damage_type == 3u) ? D2_SIM_DMG_PURE : D2_SIM_DMG_MAGICAL)
                 : (spec ? (int)spec->dmg_type : D2_SIM_DMG_MAGICAL);
    if (!spec) {
        /* Exact Patch 7.42 generic execution for all 127 heroes via D2_ABILITY_SPECS_742 */
        float rng = (spec742->cast_range[rank - 1] > 0.0f) ? spec742->cast_range[rank - 1] : 600.0f;
        float rad = (spec742->radius[rank - 1] > 0.0f) ? spec742->radius[rank - 1] : 300.0f;
        if (spec742->target_type == 3u) {
            int target = d2_sim_pick_unit_hero_target(env, h, rng, h->attack_target_idx);
            h->attack_target_idx = -1;
            if (target >= 0 && dmg > 0.0f) {
                d2_sim_ability_damage_hero(env, target, slot, dmg, dmg_type, pierce);
            }
        } else if (dmg > 0.0f) {
            float cx = (spec742->target_type == 1u) ? h->x : h->move_tx;
            float cy = (spec742->target_type == 1u) ? h->y : h->move_ty;
            float r2 = rad * rad;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *t = &env->heroes[i];
                if (t->max_hp <= 0.0f || !t->alive || t->team == h->team) continue;
                float dx = t->x - cx, dy = t->y - cy;
                if (dx * dx + dy * dy <= r2) {
                    d2_sim_ability_damage_hero(env, i, slot, dmg, dmg_type, pierce);
                }
            }
        }
        return;
    }
    int team = (int)h->team;
    float tx = h->move_tx;
    float ty = h->move_ty;
    int pref_idx = h->attack_target_idx;
    h->attack_target_idx = -1;

    if (spec->opcode == D2_OP_BLINK) {
        float range = (spec->range > 0.0f) ? spec->range : 1000.0f;
        float dx = 0.0f, dy = 0.0f, dist = 0.0f;
        if (d2_sim_coord_ok(tx) && d2_sim_coord_ok(ty)) {
            dx = tx - h->x;
            dy = ty - h->y;
            dist = sqrtf(dx * dx + dy * dy);
        }
        float ux, uy, use;
        if (dist < 0.001f) {
            ux = cosf(h->yaw);
            uy = sinf(h->yaw);
            use = range;
        } else {
            float inv = 1.0f / dist;
            ux = dx * inv;
            uy = dy * inv;
            use = (dist > range) ? range : dist;
        }
        int landed = 0;
        for (int trial = 0; trial < 8; ++trial) {
            float scale = 1.0f - 0.125f * (float)trial;
            float px = h->x + ux * use * scale;
            float py = h->y + uy * use * scale;
            px = d2_sim_clampf(px, -D2_MAP_HALF + 16.0f, D2_MAP_HALF - 16.0f);
            py = d2_sim_clampf(py, -D2_MAP_HALF + 16.0f, D2_MAP_HALF - 16.0f);
            if (d2_sim_walkable(map, px, py)) {
                h->x = px;
                h->y = py;
                h->z = d2_sim_map_z(map, px, py);
                landed = 1;
                break;
            }
        }
        if (!landed) {
            float px = h->x + ux * use;
            float py = h->y + uy * use;
            px = d2_sim_clampf(px, -D2_MAP_HALF + 16.0f, D2_MAP_HALF - 16.0f);
            py = d2_sim_clampf(py, -D2_MAP_HALF + 16.0f, D2_MAP_HALF - 16.0f);
            int relocated = d2_sim_find_nearest_walkable(map, px, py, &px, &py);
            if (relocated || d2_sim_walkable(map, px, py)) {
                h->x = px;
                h->y = py;
                h->z = d2_sim_map_z(map, px, py);
            }
        }
        return;
    }

    if (spec->opcode == D2_OP_SELF_BUFF) {
        float buff_dur = (dur > 0.0f) ? dur : 1.0f;
        if (buff_dur > h->bkb_timer) h->bkb_timer = buff_dur;
        return;
    }

    if (spec->opcode == D2_OP_HEAL_AOE) {
        float cx, cy;
        if (tx == 0.0f && ty == 0.0f) {
            cx = h->x;
            cy = h->y;
        } else {
            d2_sim_ability_center(h, spec, tx, ty, &cx, &cy);
        }
        float radius = (spec->radius > 0.0f) ? spec->radius : 500.0f;
        float r2 = radius * radius;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *t = &env->heroes[i];
            if (t->max_hp <= 0.0f || !t->alive || t->team != h->team) continue;
            float dx = t->x - cx;
            float dy = t->y - cy;
            if (dx * dx + dy * dy <= r2) {
                t->hp += dmg;
                if (t->hp > t->max_hp) t->hp = t->max_hp;
            }
        }
        return;
    }

    if (spec->opcode == D2_OP_NUKE_UNIT || spec->opcode == D2_OP_STUN_UNIT ||
        spec->opcode == D2_OP_DOT_UNIT) {
        int target = d2_sim_pick_unit_hero_target(env, h, spec->range, pref_idx);
        if (target >= 0) {
            d2_sim_ability_damage_hero(env, target, slot, dmg, dmg_type, pierce);
            D2Hero *t = &env->heroes[target];
            if (spec->opcode == D2_OP_STUN_UNIT) {
                d2_sim_apply_stun(t, dur, pierce);
            } else if (spec->opcode == D2_OP_DOT_UNIT) {
                d2_sim_apply_slow(t, dur, spec->slow_pct, pierce);
            }
        } else {
            int ci = d2_sim_pick_unit_creep_target(env, h, spec->range, pref_idx);
            if (ci >= 0) {
                d2_sim_damage_creep_ex(env, ci, dmg, 1, slot, team, 0, dmg_type);
            }
        }
        return;
    }

    if (spec->opcode == D2_OP_NUKE_AOE || spec->opcode == D2_OP_STUN_AOE ||
        spec->opcode == D2_OP_SLOW_AOE || spec->opcode == D2_OP_SILENCE_AOE) {
        float cx, cy;
        if (spec->range > 0.0f && tx == 0.0f && ty == 0.0f) {
            int near = d2_sim_pick_unit_hero_target(env, h, spec->range, pref_idx);
            if (near >= 0) {
                const D2Hero *nt = &env->heroes[near];
                float ndx = nt->x - h->x;
                float ndy = nt->y - h->y;
                float ndist = sqrtf(ndx * ndx + ndy * ndy);
                if (ndist > spec->range) {
                    float inv = spec->range / (ndist > 0.0001f ? ndist : 1.0f);
                    cx = h->x + ndx * inv;
                    cy = h->y + ndy * inv;
                } else {
                    cx = nt->x;
                    cy = nt->y;
                }
            } else {
                d2_sim_ability_center(h, spec, tx, ty, &cx, &cy);
            }
        } else {
            d2_sim_ability_center(h, spec, tx, ty, &cx, &cy);
        }
        float radius = (spec->radius > 0.0f) ? spec->radius : 300.0f;
        float r2 = radius * radius;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *t = &env->heroes[i];
            if (t->max_hp <= 0.0f || !t->alive || t->team == h->team) continue;
            float dx = t->x - cx;
            float dy = t->y - cy;
            if (dx * dx + dy * dy <= r2) {
                d2_sim_ability_damage_hero(env, i, slot, dmg, dmg_type, pierce);
                if (spec->opcode == D2_OP_STUN_AOE) {
                    d2_sim_apply_stun(t, dur, pierce);
                } else if (spec->opcode == D2_OP_SLOW_AOE) {
                    d2_sim_apply_slow(t, dur, spec->slow_pct, pierce);
                } else if (spec->opcode == D2_OP_SILENCE_AOE) {
                    d2_sim_apply_silence(t, dur, pierce);
                }
            }
        }
        for (int i = 0; i < D2_MAX_CREEPS; ++i) {
            D2Creep *c = &env->creeps[i];
            if (!c->alive || c->team == h->team) continue;
            float dx = c->x - cx;
            float dy = c->y - cy;
            if (dx * dx + dy * dy <= r2) {
                d2_sim_damage_creep_ex(env, i, dmg, 1, slot, team, 0, dmg_type);
            }
        }
        return;
    }
}

DOTA_HD_NOINLINE void d2_sim_hero_tick_timers(D2EnvState *env, const D2MapData *map, int slot) {
    D2Hero *h = &env->heroes[slot];
    if (h->max_hp <= 0.0f || !h->alive) return;
    if (h->aegis_reincarnate_timer > 0.0f) {
        h->aegis_reincarnate_timer -= D2_DT;
        if (h->aegis_reincarnate_timer <= 0.0f) {
            h->aegis_reincarnate_timer = 0.0f;
            h->alive = 1u;
            h->hp = h->max_hp;
            h->mp = h->max_mp;
        }
        return;
    }
    if (h->attack_cd > 0.0f) {
        h->attack_cd -= D2_DT;
        if (h->attack_cd < 0.0f) h->attack_cd = 0.0f;
    }
    if (h->cd_q > 0.0f) { h->cd_q -= D2_DT; if (h->cd_q < 0.0f) h->cd_q = 0.0f; }
    if (h->cd_w > 0.0f) { h->cd_w -= D2_DT; if (h->cd_w < 0.0f) h->cd_w = 0.0f; }
    if (h->cd_e > 0.0f) { h->cd_e -= D2_DT; if (h->cd_e < 0.0f) h->cd_e = 0.0f; }
    if (h->cd_r > 0.0f) { h->cd_r -= D2_DT; if (h->cd_r < 0.0f) h->cd_r = 0.0f; }
    if (h->tp_cd > 0.0f) { h->tp_cd -= D2_DT; if (h->tp_cd < 0.0f) h->tp_cd = 0.0f; }
    for (int s = 0; s < 6; ++s) {
        if (h->inv_cd[s] > 0.0f) {
            h->inv_cd[s] -= D2_DT;
            if (h->inv_cd[s] < 0.0f) h->inv_cd[s] = 0.0f;
        }
    }
    {
        D2ModAggStats agg = d2_mod_aggregate(&env->ext.mods[slot]);
        h->invis = (agg.state_mask & D2_STATE_INVIS) ? 1u : 0u;
    }
    if (h->raze_stack_timer > 0.0f) {
        h->raze_stack_timer -= D2_DT;
        if (h->raze_stack_timer <= 0.0f) {
            h->raze_stack_timer = 0.0f;
            h->raze_stacks = 0;
        }
    }
    if (h->salve_timer > 0.0f) {
        h->salve_timer -= D2_DT;
        h->hp += 50.0f * D2_DT;
        if (h->hp > h->max_hp) h->hp = h->max_hp;
        if (h->salve_timer < 0.0f) h->salve_timer = 0.0f;
    }
    if (h->bottle_timer > 0.0f) {
        h->bottle_timer -= D2_DT;
        h->hp += 40.0f * D2_DT;
        if (h->hp > h->max_hp) h->hp = h->max_hp;
        h->mp += 15.0f * D2_DT;
        if (h->mp > h->max_mp) h->mp = h->max_mp;
        if (h->bottle_timer < 0.0f) h->bottle_timer = 0.0f;
    }
    /* Passive Patch 7.42 HP & MP regeneration (base + 0.1*STR HP/s, base + 0.05*INT MP/s). */
    if (h->hp > 0.0f && (h->hp < h->max_hp || h->mp < h->max_mp)) {
        const D2HeroBase742 *b = d2_sim_hero_base(h->hero_id);
        const D2HeroInnate742 *inn = d2_find_innate_742(b->hero_id);
        uint16_t iflags = inn ? inn->flags : 0u;
        int l = d2_sim_sf_clamp_level(h->level);
        int bonus = (iflags & D2_INNATE_NO_BONUS_ATTR_LVLS) ? 0 : d2_sim_sf_attr_bonus(l);
        float str = b->base_str + b->str_gain * (float)(l - 1) + (float)bonus;
        float intv = (iflags & D2_INNATE_ZERO_INT) ? 0.0f
                   : (b->base_int + b->int_gain * (float)(l - 1) + (float)bonus);
        if (h->hp < h->max_hp) {
            float hpr = b->base_hp_regen + 0.1f * str;
            if (hpr > 0.0f) {
                h->hp += hpr * D2_DT;
                if (h->hp > h->max_hp) h->hp = h->max_hp;
            }
        }
        if (h->mp < h->max_mp && !(iflags & D2_INNATE_NO_MANA)) {
            float mpr = (iflags & D2_INNATE_STR_TO_MANA)
                      ? (b->base_mp_regen + 0.03f * str)
                      : (b->base_mp_regen + 0.05f * intv);
            if (mpr > 0.0f) {
                h->mp += mpr * D2_DT;
                if (h->mp > h->max_mp) h->mp = h->max_mp;
            }
        }
    }
    if (h->tp_channel > 0.0f) {
        D2ModAggStats agg = d2_mod_aggregate(&env->ext.mods[slot]);
        if (h->stun_timer > 0.0f || h->silence_timer > 0.0f ||
            (agg.state_mask & (D2_STATE_STUNNED | D2_STATE_SILENCED | D2_STATE_HEXED))) {
            h->tp_channel = 0.0f;
        } else {
            h->tp_channel -= D2_DT;
            if (h->tp_channel <= 0.0f) {
                h->tp_channel = 0.0f;
                float nx = h->tp_tx, ny = h->tp_ty;
                if (map && !d2_sim_walkable(map, nx, ny)) {
                    d2_sim_find_nearest_walkable(map, nx, ny, &nx, &ny);
                }
                h->x = nx;
                h->y = ny;
                if (map) h->z = d2_sim_map_z(map, nx, ny);
                h->tp_cd = D2_SIM_TP_CD;
                h->moving = 0u;
            }
        }
        return;
    }
    if (h->stun_timer <= 0.0f) {
        if (h->attack_windup > 0.0f) {
            h->attack_windup -= D2_DT;
            if (h->attack_windup <= 0.0f) {
                h->attack_windup = 0.0f;
                d2_sim_launch_hero_attack(env, map, slot);
            }
        }
        if (h->cast_windup > 0.0f) {
            h->cast_windup -= D2_DT;
            if (h->cast_windup <= 0.0f) {
                h->cast_windup = 0.0f;
                d2_sim_resolve_cast(env, map, slot);
            }
        }
    }
}

DOTA_HD_NOINLINE void d2_sim_hero_order_tick_ex(D2EnvState *env, const D2MapData *map, int slot,
                                       float wp_cache[D2_MAX_HEROES][2],
                                       uint8_t wp_valid[D2_MAX_HEROES]) {
    D2Hero *h = &env->heroes[slot];
    if (h->max_hp <= 0.0f || !h->alive) return;
    if (h->aegis_reincarnate_timer > 0.0f) return;
    if (h->stun_timer > 0.0f) return;
    if (h->tp_channel > 0.0f) return;
    D2ModAggStats hagg = d2_mod_aggregate(&env->ext.mods[slot]);
    if (hagg.state_mask & (D2_STATE_STUNNED | D2_STATE_HEXED)) return;
    if (h->cast_windup > 0.0f || h->attack_windup > 0.0f) return;
    float turn_rate = (h->turn_rate > 0.0f) ? h->turn_rate : D2_SIM_TURN_RATE_RAD_PER_003;
    if (h->hero_id == 11 || h->hero_id <= 0) turn_rate = D2_SIM_TURN_RATE_RAD_PER_003;
    /* Source 2 7.42 empirical per-tick yaw step (verified on 9145684445 .dem across TR 0.6..0.9):
     * TR 0.6 -> 0.380 rad/t, 0.7 -> 0.397, 0.8 -> 0.413, 0.9 -> 0.430 rad/t. */
    float max_turn = 0.28f + 0.1667f * turn_rate;

    if (h->attack_target_kind != 0) {
        if (hagg.state_mask & D2_STATE_DISARMED) return;
        int kind = h->attack_target_kind;
        int idx = h->attack_target_idx;
        float tx = 0.0f, ty = 0.0f;
        int valid = 0;
        if (kind == 1) {
            if (idx >= 0 && idx < D2_MAX_HEROES) {
                D2Hero *t = &env->heroes[idx];
                if (t->max_hp > 0.0f && t->alive && t->team != h->team) {
                    tx = t->x; ty = t->y; valid = 1;
                }
            }
        } else if (kind == 2) {
            if (idx >= 0 && idx < D2_MAX_CREEPS) {
                D2Creep *c = &env->creeps[idx];
                if (c->alive) {
                    int ally = (c->team == h->team);
                    if (!ally || c->hp * 2.0f <= c->max_hp) {
                        tx = c->x; ty = c->y; valid = 1;
                    }
                }
            }
        } else if (kind == 3) {
            if (idx >= 0 && idx < env->num_towers) {
                D2Tower *t = &env->towers[idx];
                if (t->alive && t->team != h->team && !d2_sim_tower_invulnerable(env, idx)) {
                    tx = t->x; ty = t->y; valid = 1;
                }
            }
        } else if (kind == 4) {
            if (env->roshan.alive && env->roshan.max_hp > 0.0f) {
                tx = env->roshan.x; ty = env->roshan.y; valid = 1;
            }
        } else if (kind == 5) {
            if (idx >= 0 && idx < D2_MAX_HEROES) {
                D2Courier *c = &env->couriers[idx];
                if (c->alive && c->team != h->team) { tx = c->x; ty = c->y; valid = 1; }
            }
        } else if (kind == 6) {
            if (idx >= 0 && idx < D2_MAX_BARRACKS) {
                D2Barracks *b = &env->barracks[idx];
                if (b->alive && b->team != h->team && !d2_sim_barracks_invulnerable(env, idx)) {
                    tx = b->x; ty = b->y; valid = 1;
                }
            }
        }
        if (!valid) {
            h->attack_target_kind = 0;
            h->attack_target_idx = -1;
            return;
        }
        float dx = tx - h->x;
        float dy = ty - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float desired = atan2f(dy, dx);
        float ap = (h->attack_point > 0.0f) ? h->attack_point : D2_SF_ATTACK_POINT;
        if (h->hero_id == 11 || h->hero_id <= 0) ap = D2_SF_ATTACK_POINT;
        if (dist <= h->attack_range) {
            float rem = d2_sim_rotate_toward(&h->yaw, desired, max_turn);
            if (d2_sim_absf(rem) <= 0.35f && h->attack_cd <= 0.0f) {
                h->attack_windup = ap;
            }
        } else {
            float rem = d2_sim_rotate_toward(&h->yaw, desired, max_turn);
            if (d2_sim_absf(rem) <= D2_TURN_MOVE_THRESH) {
                float step = d2_sim_hero_mspeed(h) * D2_DT;
                if (step > dist) step = dist;
                d2_sim_move_step_goal(map, &h->x, &h->y, dx, dy, step, tx, ty);
                h->z = d2_sim_map_z(map, h->x, h->y);
            }
        }
        return;
    }

    if (h->moving) {
        if (hagg.state_mask & (D2_STATE_ROOTED | D2_STATE_FEARED)) return;
        float gdx = h->move_tx - h->x;
        float gdy = h->move_ty - h->y;
        float gdist = sqrtf(gdx * gdx + gdy * gdy);
        if (gdist <= 2.0f) {
            h->moving = 0u;
            return;
        }
        float wpx = h->move_tx;
        float wpy = h->move_ty;
        if (wp_valid && wp_valid[slot]) {
            float cwpx = wp_cache[slot][0];
            float cwpy = wp_cache[slot][1];
            float cdx = cwpx - h->x;
            float cdy = cwpy - h->y;
            if (cdx * cdx + cdy * cdy > 24.0f * 24.0f) {
                wpx = cwpx;
                wpy = cwpy;
            } else {
                wp_valid[slot] = 0u;
            }
        }
        if (!(wp_valid && wp_valid[slot])) {
            if (!d2_nav_los_walkable(map, h->x, h->y, wpx, wpy)) {
                d2_nav_next_waypoint(map, h->x, h->y, h->move_tx, h->move_ty, &wpx, &wpy);
            }
            if (wp_valid && wp_cache) {
                wp_cache[slot][0] = wpx;
                wp_cache[slot][1] = wpy;
                wp_valid[slot] = 1u;
            }
        }
        float dx = wpx - h->x;
        float dy = wpy - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist <= 1.0f) {
            dx = gdx; dy = gdy; dist = gdist;
        }
        float desired = atan2f(dy, dx);
        float rem = d2_sim_rotate_toward(&h->yaw, desired, max_turn);
        if (d2_sim_absf(rem) <= D2_TURN_MOVE_THRESH) {
            float step = d2_sim_hero_mspeed(h) * D2_DT;
            if (step >= gdist && wpx == h->move_tx && wpy == h->move_ty &&
                d2_nav_world_walkable(map, h->move_tx, h->move_ty)) {
                h->x = h->move_tx;
                h->y = h->move_ty;
                h->z = d2_sim_map_z(map, h->x, h->y);
                h->moving = 0u;
                return;
            }
            if (step > dist) step = dist;
            d2_sim_move_step_goal(map, &h->x, &h->y, dx, dy, step, wpx, wpy);
            h->z = d2_sim_map_z(map, h->x, h->y);
        }
        return;
    }
}

DOTA_HD void d2_sim_hero_order_tick(D2EnvState *env, const D2MapData *map, int slot) {
    d2_sim_hero_order_tick_ex(env, map, slot, 0, 0);
}

DOTA_HD void d2_sim_neutral_creep_tick(D2EnvState *env, const D2MapData *map, int ci) {
    D2Creep *c = &env->creeps[ci];
    if (c->attack_cd > 0.0f) {
        c->attack_cd -= D2_DT;
        if (c->attack_cd < 0.0f) c->attack_cd = 0.0f;
    }
    int camp = (int)c->camp_id;
    if (camp < 0 || camp >= D2_MAX_CAMPS) camp = 0;
    float ox = D2_SIM_CAMP_POS[camp][0];
    float oy = D2_SIM_CAMP_POS[camp][1];
    float odx = c->x - ox;
    float ody = c->y - oy;
    float od2 = odx * odx + ody * ody;
    if (od2 > 500.0f * 500.0f) {
        float dist = sqrtf(od2);
        float step = 325.0f * D2_DT;
        if (step > dist) step = dist;
        d2_sim_move_step_goal(map, &c->x, &c->y, -odx, -ody, step, ox, oy);
        c->z = d2_sim_map_z(map, c->x, c->y);
        return;
    }
    int hi = -1;
    float best = 300.0f * 300.0f;
    for (int j = 0; j < D2_MAX_HEROES; ++j) {
        D2Hero *h = &env->heroes[j];
        if (h->max_hp <= 0.0f || !h->alive || (int)h->team == (int)c->team) continue;
        float dx = h->x - c->x;
        float dy = h->y - c->y;
        float d2 = dx * dx + dy * dy;
        if (d2 < best) { best = d2; hi = j; }
    }
    if (hi < 0) {
        if (od2 > 40.0f * 40.0f) {
            float dist = sqrtf(od2);
            float step = 220.0f * D2_DT;
            if (step > dist) step = dist;
            d2_sim_move_step_goal(map, &c->x, &c->y, -odx, -ody, step, ox, oy);
            c->z = d2_sim_map_z(map, c->x, c->y);
        }
        return;
    }
    D2Hero *th = &env->heroes[hi];
    float dx = th->x - c->x;
    float dy = th->y - c->y;
    float dist = sqrtf(dx * dx + dy * dy);
    float reach = c->attack_range;
    if (dist <= reach) {
        if (c->attack_cd <= 0.0f) {
            c->attack_cd = c->is_ranged ? 1.5f : 1.0f;
            if (c->is_ranged) {
                int miss = 0;
                if (c->z < th->z - 0.5f) {
                    if (d2_sim_rand01(&env->rng_state) < 0.25f) miss = 1;
                }
                d2_sim_spawn_projectile(env, c->x, c->y, 700.0f, c->dmg,
                                        2, ci, 1, hi, 2, 0, miss);
            } else {
                d2_sim_damage_hero(env, hi, c->dmg, 2, ci, 2, 0);
            }
        }
    } else {
        float step = 250.0f * D2_DT;
        if (step > dist) step = dist;
        d2_sim_move_step_goal(map, &c->x, &c->y, dx, dy, step, th->x, th->y);
        c->z = d2_sim_map_z(map, c->x, c->y);
    }
}

DOTA_HD_NOINLINE void d2_sim_lane_creep_tick(D2EnvState *env, const D2MapData *map, int ci) {
    D2Creep *c = &env->creeps[ci];
    if (c->attack_cd > 0.0f) {
        c->attack_cd -= D2_DT;
        if (c->attack_cd < 0.0f) c->attack_cd = 0.0f;
    }
    if (c->aggro_timer > 0.0f) {
        c->aggro_timer -= D2_DT;
        if (c->aggro_timer <= 0.0f) { c->aggro_timer = 0.0f; c->aggro_hero = -1; }
    }
    if (c->aggro_timer > 0.0f && c->aggro_hero >= 0) {
        if (c->aggro_hero >= D2_MAX_HEROES) { c->aggro_timer = 0.0f; c->aggro_hero = -1; }
        else {
            D2Hero *ah = &env->heroes[c->aggro_hero];
            if (ah->max_hp <= 0.0f || !ah->alive || ah->team == c->team) {
                c->aggro_timer = 0.0f;
                c->aggro_hero = -1;
            }
        }
    }

    int tk = 0;
    int tidx = -1;
    float tx = 0.0f, ty = 0.0f;
    int tower_found = -1;
    int barracks_found = -1;
    int enemy_team = (c->team == 0u) ? 1 : 0;

    if (c->aggro_timer > 0.0f && c->aggro_hero >= 0) {
        D2Hero *ah = &env->heroes[c->aggro_hero];
        tk = 1; tidx = c->aggro_hero; tx = ah->x; ty = ah->y;
    } else {
        float best = 500.0f * 500.0f;
        int bi = -1;
        for (int j = 0; j < D2_MAX_CREEPS; ++j) {
            D2Creep *o = &env->creeps[j];
            if (!o->alive || o->is_neutral || o->team == c->team) continue;
            float dx = o->x - c->x;
            float dy = o->y - c->y;
            float d2 = dx * dx + dy * dy;
            if (d2 < best) { best = d2; bi = j; }
        }
        if (bi >= 0) {
            tk = 2; tidx = bi; tx = env->creeps[bi].x; ty = env->creeps[bi].y;
        } else {
            best = 500.0f * 500.0f;
            int hi = -1;
            for (int j = 0; j < D2_MAX_HEROES; ++j) {
                D2Hero *o = &env->heroes[j];
                if (o->max_hp <= 0.0f || !o->alive || (int)o->team != enemy_team) continue;
                float dx = o->x - c->x;
                float dy = o->y - c->y;
                float d2 = dx * dx + dy * dy;
                if (d2 < best) { best = d2; hi = j; }
            }
            if (hi >= 0) {
                tk = 1; tidx = hi; tx = env->heroes[hi].x; ty = env->heroes[hi].y;
            } else {
                int tbase = enemy_team * 12 + (int)c->lane * 3;
                int lane_t3_alive = 0;
                if (tbase >= 0 && tbase + 2 < env->num_towers) {
                    lane_t3_alive = env->towers[tbase + 2].alive ? 1 : 0;
                }
                if (lane_t3_alive && tbase >= 0 && tbase + 2 < env->num_towers) {
                    for (int k = 0; k < 3; ++k) {
                        int ti = tbase + k;
                        if (env->towers[ti].alive && !d2_sim_tower_invulnerable(env, ti)) {
                            tower_found = ti;
                            break;
                        }
                    }
                }
                if (tower_found < 0) {
                    for (int bi = 0; bi < D2_MAX_BARRACKS; ++bi) {
                        const D2Barracks *b = &env->barracks[bi];
                        if (!b->alive || (int)b->team != enemy_team || (int)b->lane != (int)c->lane) continue;
                        if (d2_sim_barracks_invulnerable(env, bi)) continue;
                        barracks_found = bi;
                        break;
                    }
                }
                if (tower_found < 0 && barracks_found < 0) {
                    int bbase = enemy_team * 12;
                    for (int local = 9; local < 12; ++local) {
                        int ti = bbase + local;
                        if (ti < env->num_towers && env->towers[ti].alive &&
                            !d2_sim_tower_invulnerable(env, ti)) {
                            tower_found = ti;
                            break;
                        }
                    }
                }
                if (tower_found >= 0) {
                    tx = env->towers[tower_found].x;
                    ty = env->towers[tower_found].y;
                    float dx = tx - c->x;
                    float dy = ty - c->y;
                    float reach = c->attack_range + 64.0f;
                    if (dx * dx + dy * dy <= reach * reach) {
                        tk = 3; tidx = tower_found;
                    }
                } else if (barracks_found >= 0) {
                    tx = env->barracks[barracks_found].x;
                    ty = env->barracks[barracks_found].y;
                    float dx = tx - c->x;
                    float dy = ty - c->y;
                    float reach = c->attack_range + 64.0f;
                    if (dx * dx + dy * dy <= reach * reach) {
                        tk = 6; tidx = barracks_found;
                    }
                }
            }
        }
    }

    if (tk != 0) {
        float dx = tx - c->x;
        float dy = ty - c->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float reach = c->attack_range + ((tk == 3 || tk == 6) ? 64.0f : 0.0f);
        if (dist <= reach) {
            if (c->attack_cd <= 0.0f) {
                c->attack_cd = c->is_ranged ? 1.5f : 1.0f;
                float target_z = 0.0f;
                if (tk == 1) target_z = env->heroes[tidx].z;
                else if (tk == 2) target_z = env->creeps[tidx].z;
                else if (tk == 6) target_z = env->barracks[tidx].z;
                else target_z = env->towers[tidx].z;
                int miss = 0;
                if (c->z < target_z - 0.5f) {
                    if (d2_sim_rand01(&env->rng_state) < 0.25f) miss = 1;
                }
                if (c->is_ranged) {
                    d2_sim_spawn_projectile(env, c->x, c->y, 900.0f, c->dmg,
                                            2, ci, tk, tidx, (int)c->team, 0, miss);
                } else if (!miss) {
                    if (tk == 1) {
                        d2_sim_damage_hero(env, tidx, c->dmg, 2, ci, (int)c->team, 0);
                    } else if (tk == 2) {
                        d2_sim_damage_creep(env, tidx, c->dmg, 2, ci, (int)c->team, 0);
                    } else if (tk == 6) {
                        d2_sim_damage_barracks(env, tidx, c->dmg, (int)c->team);
                    } else {
                        d2_sim_damage_tower(env, tidx, c->dmg, (int)c->team);
                    }
                }
            }
        } else {
            float step = 325.0f * D2_DT;
            if (step > dist) step = dist;
            d2_sim_move_step_goal(map, &c->x, &c->y, dx, dy, step, tx, ty);
            c->z = d2_sim_map_z(map, c->x, c->y);
        }
        return;
    }

    int side = (int)c->team;
    int lane = (int)c->lane;
    if (lane < 0 || lane > 2) lane = 1;
    int wpi = (int)c->wp_idx;
    if (wpi < 0) wpi = 0;
    if (wpi > 8) wpi = 8;
    float wx, wy;
    d2_sim_get_lane_wp(lane, wpi, &wx, &wy);
    float mdx = wx - c->x;
    float mdy = wy - c->y;
    float mdist = sqrtf(mdx * mdx + mdy * mdy);
    if (mdist <= 90.0f) {
        if (side == 0 && wpi < 8) { wpi += 1; c->wp_idx = (uint8_t)wpi; }
        else if (side == 1 && wpi > 0) { wpi -= 1; c->wp_idx = (uint8_t)wpi; }
        d2_sim_get_lane_wp(lane, wpi, &wx, &wy);
        mdx = wx - c->x;
        mdy = wy - c->y;
        mdist = sqrtf(mdx * mdx + mdy * mdy);
    }
    int at_end = (side == 0) ? (wpi >= 8) : (wpi <= 0);
    if (at_end && tower_found >= 0) {
        wx = env->towers[tower_found].x;
        wy = env->towers[tower_found].y;
        mdx = wx - c->x;
        mdy = wy - c->y;
        mdist = sqrtf(mdx * mdx + mdy * mdy);
    } else if (at_end && barracks_found >= 0) {
        wx = env->barracks[barracks_found].x;
        wy = env->barracks[barracks_found].y;
        mdx = wx - c->x;
        mdy = wy - c->y;
        mdist = sqrtf(mdx * mdx + mdy * mdy);
    }
    if (mdist > 1.0f) {
        float step = 325.0f * D2_DT;
        if (step > mdist) step = mdist;
        d2_sim_move_step_goal(map, &c->x, &c->y, mdx, mdy, step, wx, wy);
        c->z = d2_sim_map_z(map, c->x, c->y);
    }
}

DOTA_HD_NOINLINE void d2_sim_creeps_tick(D2EnvState *env, const D2MapData *map) {
    for (int ci = 0; ci < D2_MAX_CREEPS; ++ci) {
        D2Creep *c = &env->creeps[ci];
        if (!c->alive) continue;
        if (c->is_neutral) {
            d2_sim_neutral_creep_tick(env, map, ci);
            continue;
        }
        if (env->num_towers > 2) {
            d2_sim_lane_creep_tick(env, map, ci);
            continue;
        }
        if (c->attack_cd > 0.0f) {
            c->attack_cd -= D2_DT;
            if (c->attack_cd < 0.0f) c->attack_cd = 0.0f;
        }
        if (c->aggro_timer > 0.0f) {
            c->aggro_timer -= D2_DT;
            if (c->aggro_timer <= 0.0f) { c->aggro_timer = 0.0f; c->aggro_hero = -1; }
        }
        if (c->aggro_timer > 0.0f && c->aggro_hero >= 0) {
            if (c->aggro_hero >= D2_MAX_HEROES) { c->aggro_timer = 0.0f; c->aggro_hero = -1; }
            else {
                D2Hero *ah = &env->heroes[c->aggro_hero];
                if (ah->max_hp <= 0.0f || !ah->alive || ah->team == c->team) {
                    c->aggro_timer = 0.0f;
                    c->aggro_hero = -1;
                }
            }
        }

        int tk = 0;
        int tidx = -1;
        float tx = 0.0f, ty = 0.0f;
        float tower_x = 0.0f, tower_y = 0.0f;
        int tower_found = -1;

        if (c->aggro_timer > 0.0f && c->aggro_hero >= 0) {
            D2Hero *ah = &env->heroes[c->aggro_hero];
            tk = 1;
            tidx = c->aggro_hero;
            tx = ah->x;
            ty = ah->y;
        } else {
            float best = 500.0f * 500.0f;
            int bi = -1;
            for (int j = 0; j < D2_MAX_CREEPS; ++j) {
                D2Creep *o = &env->creeps[j];
                if (!o->alive || o->team == c->team) continue;
                float dx = o->x - c->x;
                float dy = o->y - c->y;
                float d2 = dx * dx + dy * dy;
                if (d2 < best) { best = d2; bi = j; }
            }
            if (bi >= 0) {
                tk = 2;
                tidx = bi;
                tx = env->creeps[bi].x;
                ty = env->creeps[bi].y;
            } else {
                best = 500.0f * 500.0f;
                int hi = -1;
                for (int j = 0; j < D2_MAX_HEROES; ++j) {
                    D2Hero *o = &env->heroes[j];
                    if (o->max_hp <= 0.0f || !o->alive || o->team == c->team) continue;
                    float dx = o->x - c->x;
                    float dy = o->y - c->y;
                    float d2 = dx * dx + dy * dy;
                    if (d2 < best) { best = d2; hi = j; }
                }
                if (hi >= 0) {
                    tk = 1;
                    tidx = hi;
                    tx = env->heroes[hi].x;
                    ty = env->heroes[hi].y;
                } else {
                    int enemy_team = (c->team == 0u) ? 1 : 0;
                    for (int ti = 0; ti < env->num_towers; ++ti) {
                        D2Tower *t = &env->towers[ti];
                        if (t->alive && (int)t->team == enemy_team) {
                            tower_x = t->x;
                            tower_y = t->y;
                            tower_found = ti;
                            break;
                        }
                    }
                    if (tower_found >= 0) {
                        tx = tower_x;
                        ty = tower_y;
                        float dx = tx - c->x;
                        float dy = ty - c->y;
                        float reach = c->attack_range + 64.0f;
                        if (dx * dx + dy * dy <= reach * reach) {
                            tk = 3;
                            tidx = tower_found;
                        }
                    }
                }
            }
        }

        if (tk != 0) {
            float dx = tx - c->x;
            float dy = ty - c->y;
            float dist = sqrtf(dx * dx + dy * dy);
            float reach = c->attack_range + ((tk == 3) ? 64.0f : 0.0f);
            if (dist <= reach) {
                if (c->attack_cd <= 0.0f) {
                    c->attack_cd = c->is_ranged ? 1.5f : 1.0f;
                    float target_z = 0.0f;
                    if (tk == 1) target_z = env->heroes[tidx].z;
                    else if (tk == 2) target_z = env->creeps[tidx].z;
                    else target_z = env->towers[tidx].z;
                    int miss = 0;
                    if (c->z < target_z - 0.5f) {
                        if (d2_sim_rand01(&env->rng_state) < 0.25f) miss = 1;
                    }
                    if (c->is_ranged) {
                        d2_sim_spawn_projectile(env, c->x, c->y, 900.0f, c->dmg,
                                                2, ci, tk, tidx, (int)c->team, 0, miss);
                    } else if (!miss) {
                        if (tk == 1) {
                            d2_sim_damage_hero(env, tidx, c->dmg, 2, ci, (int)c->team, 0);
                        } else if (tk == 2) {
                            d2_sim_damage_creep(env, tidx, c->dmg, 2, ci, (int)c->team, 0);
                        } else {
                            d2_sim_damage_tower(env, tidx, c->dmg, (int)c->team);
                        }
                    }
                }
            } else {
                float step = 325.0f * D2_DT;
                if (step > dist) step = dist;
                d2_sim_move_step_goal(map, &c->x, &c->y, dx, dy, step, tx, ty);
                c->z = d2_sim_map_z(map, c->x, c->y);
            }
        } else {
            float dx, dy;
            if (tower_found >= 0) {
                dx = tower_x - c->x;
                dy = tower_y - c->y;
            } else {
                dx = (c->team == 0u) ? 1.0f : -1.0f;
                dy = dx;
            }
            float dist = sqrtf(dx * dx + dy * dy);
            if (dist > 1.0f) {
                float step = 325.0f * D2_DT;
                if (step > dist) step = dist;
                float gx = (tower_found >= 0) ? tower_x : c->x + dx;
                float gy = (tower_found >= 0) ? tower_y : c->y + dy;
                d2_sim_move_step_goal(map, &c->x, &c->y, dx, dy, step, gx, gy);
                c->z = d2_sim_map_z(map, c->x, c->y);
            }
        }
    }
}

DOTA_HD_NOINLINE void d2_sim_towers_tick(D2EnvState *env, const D2MapData *map) {
    (void)map;
    for (int ti = 0; ti < env->num_towers; ++ti) {
        D2Tower *t = &env->towers[ti];
        if (t->tier == 5u && t->alive && t->max_hp > 0.0f && t->hp < t->max_hp) {
            t->hp += 12.0f * D2_DT;
            if (t->hp > t->max_hp) t->hp = t->max_hp;
        }
        if (!t->alive) continue;
        if (t->attack_cd > 0.0f) {
            t->attack_cd -= D2_DT;
            if (t->attack_cd < 0.0f) t->attack_cd = 0.0f;
        }
        if (t->dmg <= 0.0f) {
            t->target_kind = 0;
            t->target_idx = -1;
            continue;
        }
        float range2 = t->attack_range * t->attack_range;
        if (env->glyph_timer[(int)t->team] > 0.0f) {
            /* Glyph of Fortification: tower multishot up to 5 simultaneous targets. */
            if (t->attack_cd <= 0.0f) {
                uint8_t used_h[D2_MAX_HEROES];
                uint8_t used_c[D2_MAX_CREEPS];
                for (int i = 0; i < D2_MAX_HEROES; ++i) used_h[i] = 0u;
                for (int i = 0; i < D2_MAX_CREEPS; ++i) used_c[i] = 0u;
                int fired = 0;
                for (int k = 0; k < 5; ++k) {
                    int pick_kind = 0, pick_idx = -1;
                    float pick_d2 = 1e30f;
                    float pick_tz = 0.0f;
                    for (int hj = 0; hj < D2_MAX_HEROES; ++hj) {
                        if (used_h[hj]) continue;
                        const D2Hero *h = &env->heroes[hj];
                        if (h->max_hp <= 0.0f || !h->alive || h->team == t->team) continue;
                        float dx = h->x - t->x, dy = h->y - t->y;
                        float d2 = dx * dx + dy * dy;
                        if (d2 > range2) continue;
                        if (pick_idx < 0 || d2 < pick_d2) {
                            pick_d2 = d2; pick_kind = 1; pick_idx = hj; pick_tz = h->z;
                        }
                    }
                    for (int cj = 0; cj < D2_MAX_CREEPS; ++cj) {
                        if (used_c[cj]) continue;
                        const D2Creep *c = &env->creeps[cj];
                        if (!c->alive || c->is_neutral || c->team == t->team) continue;
                        float dx = c->x - t->x, dy = c->y - t->y;
                        float d2 = dx * dx + dy * dy;
                        if (d2 > range2) continue;
                        if (pick_idx < 0 || d2 < pick_d2) {
                            pick_d2 = d2; pick_kind = 2; pick_idx = cj; pick_tz = c->z;
                        }
                    }
                    if (pick_idx < 0) break;
                    if (pick_kind == 1) used_h[pick_idx] = 1u;
                    else used_c[pick_idx] = 1u;
                    int miss = 0;
                    if (t->z < pick_tz - 0.5f) {
                        if (d2_sim_rand01(&env->rng_state) < 0.25f) miss = 1;
                    }
                    d2_sim_spawn_projectile(env, t->x, t->y, 1000.0f, t->dmg,
                                            3, ti, pick_kind, pick_idx, (int)t->team, 0, miss);
                    if (fired == 0) { t->target_kind = pick_kind; t->target_idx = pick_idx; }
                    ++fired;
                }
                if (fired > 0) t->attack_cd = 0.9f;
            } else {
                t->target_kind = 0;
                t->target_idx = -1;
            }
            continue;
        }
        /* 5v5 exact 5-tier Dota 2 tower priority + target stickiness + ally de-aggro. */
        if (env->mode == D2_MODE_5V5) {
            int picked_kind = d2_lane_select_tower_target(env, ti, &env->real.lane_rules, -1);
            if (picked_kind > 0 && t->target_idx >= 0) {
                if (t->attack_cd <= 0.0f) {
                    float tz = (picked_kind == 1) ? env->heroes[t->target_idx].z : env->creeps[t->target_idx].z;
                    int miss = d2_lane_roll_uphill_miss(&env->rng_state, 1000.0f, t->z, tz, 1);
                    d2_sim_spawn_projectile(env, t->x, t->y, 1000.0f, t->dmg,
                                            3, ti, picked_kind, t->target_idx, (int)t->team, 0, miss);
                    t->attack_cd = 0.9f;
                }
                continue;
            }
        }
        float best_d2 = 0.0f;
        int best_kind = 0;
        int best_idx = -1;
        float best_tz = 0.0f;

        /* Priority 1: closest enemy hero attacking this tower or an allied hero in range. */
        for (int hj = 0; hj < D2_MAX_HEROES; ++hj) {
            D2Hero *h = &env->heroes[hj];
            if (h->max_hp <= 0.0f || !h->alive || h->team == t->team) continue;
            float dx = h->x - t->x;
            float dy = h->y - t->y;
            float d2 = dx * dx + dy * dy;
            if (d2 > range2) continue;
            int threat = 0;
            if (h->attack_target_kind == 3 && h->attack_target_idx == ti) threat = 1;
            else if (h->attack_target_kind == 1) {
                int ts = h->attack_target_idx;
                if (ts >= 0 && ts < D2_MAX_HEROES) {
                    D2Hero *th = &env->heroes[ts];
                    if (th->max_hp > 0.0f && th->alive && th->team == t->team) {
                        float ddx = th->x - t->x;
                        float ddy = th->y - t->y;
                        if (ddx * ddx + ddy * ddy <= range2) threat = 1;
                    }
                }
            }
            if (threat) {
                if (best_idx < 0 || d2 < best_d2) {
                    best_d2 = d2; best_kind = 1; best_idx = hj; best_tz = h->z;
                }
            }
        }
        /* Priority 2: closest enemy unit (hero or creep). */
        if (best_idx < 0) {
            for (int hj = 0; hj < D2_MAX_HEROES; ++hj) {
                D2Hero *h = &env->heroes[hj];
                if (h->max_hp <= 0.0f || !h->alive || h->team == t->team) continue;
                float dx = h->x - t->x;
                float dy = h->y - t->y;
                float d2 = dx * dx + dy * dy;
                if (d2 > range2) continue;
                if (best_idx < 0 || d2 < best_d2) {
                    best_d2 = d2; best_kind = 1; best_idx = hj; best_tz = h->z;
                }
            }
            for (int cj = 0; cj < D2_MAX_CREEPS; ++cj) {
                D2Creep *c = &env->creeps[cj];
                if (!c->alive || c->is_neutral || c->team == t->team) continue;
                float dx = c->x - t->x;
                float dy = c->y - t->y;
                float d2 = dx * dx + dy * dy;
                if (d2 > range2) continue;
                if (best_idx < 0 || d2 < best_d2) {
                    best_d2 = d2; best_kind = 2; best_idx = cj; best_tz = c->z;
                }
            }
            for (int co = 0; co < D2_MAX_HEROES; ++co) {
                D2Courier *c = &env->couriers[co];
                if (!c->alive || c->team == t->team) continue;
                float dx = c->x - t->x;
                float dy = c->y - t->y;
                float d2 = dx * dx + dy * dy;
                if (d2 > range2) continue;
                if (best_idx < 0 || d2 < best_d2) {
                    best_d2 = d2; best_kind = 5; best_idx = co; best_tz = c->z;
                }
            }
        }
        if (best_idx >= 0) {
            t->target_kind = best_kind;
            t->target_idx = best_idx;
            if (t->attack_cd <= 0.0f) {
                int miss = 0;
                if (t->z < best_tz - 0.5f) {
                    if (d2_sim_rand01(&env->rng_state) < 0.25f) miss = 1;
                }
                d2_sim_spawn_projectile(env, t->x, t->y, 1000.0f, t->dmg,
                                        3, ti, best_kind, best_idx, (int)t->team, 0, miss);
                t->attack_cd = 0.9f;
            }
        } else {
            t->target_kind = 0;
            t->target_idx = -1;
        }
    }
}

DOTA_HD_NOINLINE void d2_sim_projectiles_tick(D2EnvState *env, const D2MapData *map) {
    (void)map;
    for (int pi = 0; pi < D2_MAX_PROJ; ++pi) {
        D2Projectile *p = &env->projs[pi];
        if (!p->active) continue;
        float tx = 0.0f, ty = 0.0f;
        int valid = 0;
        if (p->dst_kind == 1) {
            if (p->dst_idx >= 0 && p->dst_idx < D2_MAX_HEROES) {
                D2Hero *t = &env->heroes[p->dst_idx];
                if (t->max_hp > 0.0f && t->alive) { tx = t->x; ty = t->y; valid = 1; }
            }
        } else if (p->dst_kind == 2) {
            if (p->dst_idx >= 0 && p->dst_idx < D2_MAX_CREEPS) {
                D2Creep *c = &env->creeps[p->dst_idx];
                if (c->alive) { tx = c->x; ty = c->y; valid = 1; }
            }
        } else if (p->dst_kind == 3) {
            if (p->dst_idx >= 0 && p->dst_idx < env->num_towers) {
                D2Tower *t = &env->towers[p->dst_idx];
                if (t->alive) { tx = t->x; ty = t->y; valid = 1; }
            }
        } else if (p->dst_kind == 4) {
            if (env->roshan.alive && env->roshan.max_hp > 0.0f) {
                tx = env->roshan.x; ty = env->roshan.y; valid = 1;
            }
        } else if (p->dst_kind == 5) {
            if (p->dst_idx >= 0 && p->dst_idx < D2_MAX_HEROES) {
                D2Courier *c = &env->couriers[p->dst_idx];
                if (c->alive) { tx = c->x; ty = c->y; valid = 1; }
            }
        } else if (p->dst_kind == 6) {
            if (p->dst_idx >= 0 && p->dst_idx < D2_MAX_BARRACKS) {
                D2Barracks *b = &env->barracks[p->dst_idx];
                if (b->alive) { tx = b->x; ty = b->y; valid = 1; }
            }
        }
        if (!valid) { p->active = 0u; continue; }
        float dx = tx - p->x;
        float dy = ty - p->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float step = p->speed * D2_DT;
        if (dist <= step + 16.0f) {
            p->active = 0u;
            if (p->highground_miss) continue;
            if (p->dst_kind == 1 && p->dst_idx >= 0 && p->dst_idx < D2_MAX_HEROES) {
                float hit_dmg = p->dmg;
                if (p->src_kind == 1 && p->src_idx >= 0 && p->src_idx < D2_MAX_HEROES) {
                    hit_dmg *= d2_sim_apply_hero_attack_procs(env, p->src_idx, p->dst_idx, p->dmg);
                    if (env->mode == D2_MODE_5V5) {
                        float before_hp = env->heroes[p->dst_idx].hp;
                        d2_combat_on_hero_attack_hit(&env->real.combat, env, p->src_idx, p->dst_idx, hit_dmg);
                        if (env->heroes[p->dst_idx].hp <= 0.0f && before_hp > 0.0f && env->heroes[p->dst_idx].alive) {
                            env->heroes[p->dst_idx].hp = 1.0f;
                            d2_sim_damage_hero(env, p->dst_idx, 10.0f, 1, p->src_idx, (int)p->team, 1);
                        }
                    } else {
                        d2_sim_damage_hero(env, p->dst_idx, hit_dmg, p->src_kind, p->src_idx,
                                           (int)p->team, 1);
                    }
                } else {
                    d2_sim_damage_hero(env, p->dst_idx, hit_dmg, p->src_kind, p->src_idx,
                                       (int)p->team, 0);
                }
            } else if (p->dst_kind == 2) {
                d2_sim_damage_creep(env, p->dst_idx, p->dmg, p->src_kind, p->src_idx,
                                    (int)p->team, (int)p->is_deny);
            } else if (p->dst_kind == 3) {
                d2_sim_damage_tower(env, p->dst_idx, p->dmg, (int)p->team);
            } else if (p->dst_kind == 4) {
                d2_sim_damage_roshan(env, p->dmg, p->src_kind, p->src_idx, (int)p->team);
            } else if (p->dst_kind == 5) {
                d2_sim_damage_courier(env, p->dst_idx, p->dmg, (int)p->team);
            } else if (p->dst_kind == 6) {
                d2_sim_damage_barracks(env, p->dst_idx, p->dmg, (int)p->team);
            }
        } else {
            float inv = 1.0f / (dist > 0.0001f ? dist : 1.0f);
            p->x += dx * inv * step;
            p->y += dy * inv * step;
        }
    }
}

DOTA_HD_NOINLINE void d2_sim_runes_tick(D2EnvState *env, const D2MapData *map) {
    if (env->mode == D2_MODE_5V5) {
        D2ObjectivesState *obj = &env->real.objectives;
        d2_obj_tick(obj, env);
        /* Auto-pickup active runes within 150u of any alive hero; Illusion Rune spawns 2 real illusions! */
        for (int ri = 0; ri < D2_OBJ_RUNE_COUNT; ++ri) {
            if (obj->runes[ri].type == D2_RUNE_NONE) continue;
            for (int hj = 0; hj < D2_MAX_HEROES; ++hj) {
                D2Hero *h = &env->heroes[hj];
                if (h->max_hp <= 0.0f || !h->alive) continue;
                float dx = h->x - obj->runes[ri].pos.x;
                float dy = h->y - obj->runes[ri].pos.y;
                if (dx * dx + dy * dy <= 150.0f * 150.0f) {
                    int rc = d2_obj_pickup_rune(obj, env, hj, ri, NULL);
                    if (rc) {
                        d2_inv742_refill_bottle(&env->real.inv742[hj], 0, 1);
                        for (int k = 0; k < D2_MAX_HEROES; ++k) {
                            if (env->heroes[k].max_hp > 0.0f) d2_sim_add_xp(&env->heroes[k], 0.0f);
                        }
                        if (rc == D2_RUNE_SPAWN_ILLUSIONS) {
                            d2_summon_spawn_illusion(env, &env->real.summons, hj, hj,
                                                     h->x + 65.0f, h->y, h->z, 75.0f, 0.35f, 2.0f, 20.0f, 20.0f);
                            d2_summon_spawn_illusion(env, &env->real.summons, hj, hj,
                                                     h->x - 65.0f, h->y, h->z, 75.0f, 0.35f, 2.0f, 20.0f, 20.0f);
                        }
                    }
                    break;
                }
            }
        }
        /* Mirror river/bounty runes into legacy env->runes[0..3] for 160-dim obs & viewer compat. */
        static const int mirror_idx[D2_MAX_RUNES] = {
            D2_OBJ_RIVER_TOP, D2_OBJ_RIVER_BOTTOM, D2_OBJ_BOUNTY_RADIANT, D2_OBJ_BOUNTY_DIRE
        };
        for (int m = 0; m < D2_MAX_RUNES; ++m) {
            const D2RuneExt *re = &obj->runes[mirror_idx[m]];
            env->runes[m].x = re->pos.x;
            env->runes[m].y = re->pos.y;
            env->runes[m].active = (re->type != D2_RUNE_NONE) ? 1u : 0u;
            env->runes[m].rune_type = re->type;
        }
        return;
    }
    if (env->tick > 0 && (env->tick % D2_SIM_TICK_PER_RUNE) == 0) {
        int stage = env->tick / D2_SIM_TICK_PER_RUNE;
        float rx = (stage & 1) ? map->rune_top_x : map->rune_bot_x;
        float ry = (stage & 1) ? map->rune_top_y : map->rune_bot_y;
        int type = 1 + ((stage - 1) % 4); /* 1=Water, 2=DD, 3=Haste, 4=Regen */
        int si = -1;
        for (int i = 0; i < D2_MAX_RUNES; ++i) {
            if (!env->runes[i].active) { si = i; break; }
        }
        if (si < 0) si = 0;
        env->runes[si].active = 1u;
        env->runes[si].x = rx;
        env->runes[si].y = ry;
        env->runes[si].rune_type = (uint8_t)type;
    }
    for (int ri = 0; ri < D2_MAX_RUNES; ++ri) {
        D2Rune *r = &env->runes[ri];
        if (!r->active) continue;
        for (int hj = 0; hj < D2_MAX_HEROES; ++hj) {
            D2Hero *h = &env->heroes[hj];
            if (h->max_hp <= 0.0f || !h->alive) continue;
            float dx = h->x - r->x;
            float dy = h->y - r->y;
            if (dx * dx + dy * dy <= 150.0f * 150.0f) {
                if (r->rune_type == 1u) {
                    h->hp += 0.5f * h->max_hp;
                    h->mp += 0.5f * h->max_mp;
                } else if (r->rune_type == 2u) {
                    h->hp += 0.25f * h->max_hp;
                    h->mp += 0.25f * h->max_mp;
                    h->cd_q = 0.0f; h->cd_w = 0.0f; h->cd_e = 0.0f; h->cd_r = 0.0f;
                } else if (r->rune_type == 3u) {
                    h->hp += 0.25f * h->max_hp;
                    h->mp += 0.25f * h->max_mp;
                } else {
                    h->hp += 0.40f * h->max_hp;
                    h->mp += 0.40f * h->max_mp;
                }
                if (h->hp > h->max_hp) h->hp = h->max_hp;
                if (h->mp > h->max_mp) h->mp = h->max_mp;
                r->active = 0u;
                break;
            }
        }
    }
}

DOTA_HD void d2_sim_spawn_camp_creeps(D2EnvState *env, const D2MapData *map, int camp) {
    if (camp < 0 || camp >= D2_MAX_CAMPS) return;
    float ox = D2_SIM_CAMP_POS[camp][0];
    float oy = D2_SIM_CAMP_POS[camp][1];
    for (int k = 0; k < 2; ++k) {
        int ci = -1;
        for (int i = 0; i < D2_MAX_CREEPS; ++i) {
            if (!env->creeps[i].alive) { ci = i; break; }
        }
        if (ci < 0) return;
        D2Creep *c = &env->creeps[ci];
        d2_sim_zero(c, (unsigned long)sizeof(D2Creep));
        float px = ox + ((k == 0) ? -45.0f : 55.0f);
        float py = oy + ((k == 0) ? 25.0f : -35.0f);
        if (!d2_sim_walkable(map, px, py)) { px = ox; py = oy; }
        d2_sim_find_nearest_walkable(map, px, py, &px, &py);
        c->x = px;
        c->y = py;
        c->z = d2_sim_map_z(map, px, py);
        c->alive = 1u;
        c->team = 2u;
        c->is_neutral = 1u;
        c->lane = 3u;
        c->camp_id = (uint8_t)camp;
        c->wp_idx = 0u;
        int tier = camp % 3;
        if (k == 1) {
            c->is_ranged = 1u;
            c->max_hp = 280.0f + 80.0f * (float)tier;
            c->hp = c->max_hp;
            c->dmg = 20.0f + 4.0f * (float)tier;
            c->armor = 0.0f;
            c->attack_range = 450.0f;
        } else {
            c->is_ranged = 0u;
            c->max_hp = 420.0f + 150.0f * (float)tier;
            c->hp = c->max_hp;
            c->dmg = 24.0f + 6.0f * (float)tier;
            c->armor = 2.0f;
            c->attack_range = 120.0f;
        }
        c->attack_cd = 0.0f;
        c->aggro_timer = 0.0f;
        c->aggro_hero = -1;
        c->vis_mask = 0u;
    }
}

DOTA_HD void d2_sim_camps_tick(D2EnvState *env, const D2MapData *map) {
    if (env->mode != D2_MODE_5V5) return;
    for (int camp = 0; camp < D2_MAX_CAMPS; ++camp) {
        int due = (env->tick > 0 && (env->tick % D2_SIM_CAMP_WAVE_TICKS) == 0) ? 1 : 0;
        if (env->camp_respawn[camp] > 0.0f) {
            env->camp_respawn[camp] -= D2_DT;
            if (env->camp_respawn[camp] <= 0.0f) due = 1;
        } else {
            due = 1;
        }
        if (!due) continue;
        /* Exact Patch 7.42 spawnbox check: allows real stacking (up to 4x when pulled out of box)
         * and blocks spawning when any hero, creep, or ward stands inside the camp box! */
        if (d2_lane_should_spawn_camp(env, &env->real.lane_rules, camp)) {
            d2_sim_spawn_camp_creeps(env, map, camp);
            if (env->real.lane_rules.camp_stack_count[camp] < 4u) {
                env->real.lane_rules.camp_stack_count[camp] += 1u;
            }
        }
        env->camp_respawn[camp] = 60.0f;
    }
}

DOTA_HD void d2_sim_wards_tick(D2EnvState *env) {
    for (int i = 0; i < D2_MAX_WARDS; ++i) {
        D2Ward *w = &env->wards[i];
        if (!w->active) continue;
        if (w->timer <= 0.0f) {
            w->timer = 0.0f;
            w->active = 0u;
            continue;
        }
        w->timer -= D2_DT;
        if (w->timer <= 0.0f) {
            w->timer = 0.0f;
            w->active = 0u;
        }
    }
    for (int i = 0; i < D2_MAX_WARDS; ++i) {
        D2Ward *s = &env->wards[i];
        if (!s->active || s->ward_type != 1u) continue;
        for (int j = 0; j < D2_MAX_WARDS; ++j) {
            D2Ward *e = &env->wards[j];
            if (j == i || !e->active || e->team == s->team) continue;
            float dx = e->x - s->x;
            float dy = e->y - s->y;
            if (dx * dx + dy * dy <= 1000.0f * 1000.0f) {
                e->active = 0u;
                e->timer = 0.0f;
            }
        }
    }
}

DOTA_HD void d2_sim_roshan_tick(D2EnvState *env, const D2MapData *map) {
    if (env->mode != D2_MODE_5V5) return;
    D2Roshan *r = &env->roshan;
    if (r->aegis_timer > 0.0f) {
        r->aegis_timer -= D2_DT;
        if (r->aegis_timer < 0.0f) r->aegis_timer = 0.0f;
    }
    if (r->aegis_timer <= 0.0f && r->aegis_carrier >= 0) {
        if (r->aegis_carrier < D2_MAX_HEROES) {
            env->heroes[r->aegis_carrier].has_aegis = 0u;
        }
        r->aegis_timer = 0.0f;
        r->aegis_carrier = -1;
    }
    if (!r->alive) {
        if (r->respawn_timer > 0.0f) {
            r->respawn_timer -= D2_DT;
        }
        if (r->respawn_timer <= 0.0f) {
            r->respawn_timer = 0.0f;
            d2_sim_roshan_spawn(env, map);
        }
        return;
    }
    /* Migrate between the day (Bot-Right) and night (Top-Left) river pits.
     * An engaged/damaged Roshan stays in its current pit. */
    if (r->hp >= r->max_hp - 1e-3f) {
        float px = d2_sim_is_day(env->tick) ? D2_SIM_ROSHAN_DAY_X : D2_SIM_ROSHAN_NIGHT_X;
        float py = d2_sim_is_day(env->tick) ? D2_SIM_ROSHAN_DAY_Y : D2_SIM_ROSHAN_NIGHT_Y;
        if (r->x != px || r->y != py) { r->x = px; r->y = py; }
    }
    if (r->attack_cd > 0.0f) {
        r->attack_cd -= D2_DT;
        if (r->attack_cd < 0.0f) r->attack_cd = 0.0f;
    }
    int hi = -1;
    float best = 300.0f * 300.0f;
    for (int j = 0; j < D2_MAX_HEROES; ++j) {
        D2Hero *h = &env->heroes[j];
        if (h->max_hp <= 0.0f || !h->alive) continue;
        float dx = h->x - r->x;
        float dy = h->y - r->y;
        float d2 = dx * dx + dy * dy;
        if (d2 < best) { best = d2; hi = j; }
    }
    if (hi >= 0 && r->attack_cd <= 0.0f) {
        r->attack_cd = 1.0f;
        d2_sim_damage_hero_ex(env, hi, r->dmg, 4, 0, 2, 0, D2_SIM_DMG_PHYSICAL);
    }
}

/* ---------------- Extended Wave 0 runtime ticks (mods / thinkers / waves) ---------------- */

DOTA_HD void d2_mod_tick(D2EnvState *env, float dt) {
    if (!env) return;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *h = &env->heroes[i];
        if (h->max_hp <= 0.0f) continue;
        float pd = 0.0f, md = 0.0f, pu = 0.0f, hl = 0.0f;
        d2_mod_tick_bank(&env->ext.mods[i], dt, &pd, &md, &pu, &hl);
        if (h->alive) {
            int enemy_team = 1 - (int)h->team;
            if (pd > 0.0f) {
                d2_sim_damage_hero_ex(env, i, pd, 0, -1, enemy_team, 0, D2_SIM_DMG_PHYSICAL);
            }
            if (md > 0.0f && h->alive) {
                d2_sim_damage_hero_ex(env, i, md, 0, -1, enemy_team, 0, D2_SIM_DMG_MAGICAL);
            }
            if (pu > 0.0f && h->alive) {
                d2_sim_damage_hero_ex(env, i, pu, 0, -1, enemy_team, 0, D2_SIM_DMG_PURE);
            }
            if (hl > 0.0f && h->alive) {
                h->hp += hl;
                if (h->hp > h->max_hp) h->hp = h->max_hp;
            }
        }
        D2ModAggStats agg = d2_mod_aggregate(&env->ext.mods[i]);
        h->invis = (agg.state_mask & D2_STATE_INVIS) ? 1u : 0u;
    }
}

DOTA_HD void d2_sim_apply_thinker_mod(D2EnvState *env, int target, int caster,
                                      uint16_t mod_id, float dur, uint32_t state_mask,
                                      float ms_pct, int pierces_bkb) {
    if (!env || target < 0 || target >= D2_MAX_HEROES) return;
    if (mod_id == 0 && state_mask == 0 && ms_pct == 0.0f) return;
    D2Modifier m{};
    m.mod_id = (mod_id != 0) ? mod_id : (uint16_t)(0x7000u + (uint32_t)target + (uint32_t)state_mask);
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    if (pierces_bkb) m.flags |= D2_MOD_FLAG_PIERCES_BKB;
    m.duration = (dur > 0.0f) ? dur : 1.0f;
    m.state_mask = state_mask;
    m.delta_ms_pct = ms_pct;
    d2_hc_apply_mod(env, &env->ext, target, &m);
}

DOTA_HD void d2_sim_thinker_detonate(D2EnvState *env, const D2Thinker *th) {
    if (!env || !th) return;
    float r2 = th->radius * th->radius;
    int simdt = (th->dmg_type == D2_DMG_PHYSICAL) ? D2_SIM_DMG_PHYSICAL
              : (th->dmg_type == D2_DMG_PURE) ? D2_SIM_DMG_PURE : D2_SIM_DMG_MAGICAL;
    if (th->dmg > 0.0f) {
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *h = &env->heroes[i];
            if (h->max_hp <= 0.0f || !h->alive || (int)h->team == (int)th->team) continue;
            float dx = h->x - th->x, dy = h->y - th->y;
            if (dx * dx + dy * dy > r2) continue;
            d2_sim_damage_hero_ex(env, i, th->dmg, 1, (int)th->caster_slot,
                                  (int)th->team, 1, simdt);
        }
        for (int ci = 0; ci < D2_MAX_CREEPS; ++ci) {
            D2Creep *c = &env->creeps[ci];
            if (!c->alive || c->team == th->team) continue;
            float dx = c->x - th->x, dy = c->y - th->y;
            if (dx * dx + dy * dy > r2) continue;
            d2_sim_damage_creep_ex(env, ci, th->dmg, 1, (int)th->caster_slot,
                                   (int)th->team, 0, simdt);
        }
    }
    if (th->apply_mod_id != 0 || th->apply_state_mask != 0 || th->apply_ms_pct != 0.0f) {
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *h = &env->heroes[i];
            if (h->max_hp <= 0.0f || !h->alive || (int)h->team == (int)th->team) continue;
            float dx = h->x - th->x, dy = h->y - th->y;
            if (dx * dx + dy * dy > r2) continue;
            d2_sim_apply_thinker_mod(env, i, (int)th->caster_slot, th->apply_mod_id,
                                     th->apply_mod_dur, th->apply_state_mask,
                                     th->apply_ms_pct, (int)th->pierces_bkb);
        }
    }
}

DOTA_HD void d2_thinkers_tick(D2EnvState *env, const D2MapData *map, float dt) {
    (void)map;
    if (!env) return;
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        D2Thinker *th = &env->ext.thinkers[i];
        if (!th->active) continue;
        if (th->delay > 0.0f) {
            th->delay -= dt;
            if (th->delay > 0.0f) continue;
            th->delay = 0.0f;
        }
        if (th->interval <= 0.0f) {
            d2_sim_thinker_detonate(env, th);
            th->active = 0u;
            continue;
        }
        th->tick_accum += dt;
        int guard = 0;
        while (th->tick_accum + 1e-6f >= th->interval && guard < 16) {
            th->tick_accum -= th->interval;
            d2_sim_thinker_detonate(env, th);
            ++guard;
        }
        if (th->duration > 0.0f) {
            th->duration -= dt;
            if (th->duration <= 0.0f) {
                th->duration = 0.0f;
                th->active = 0u;
            }
        }
    }
}

DOTA_HD void d2_waves_tick(D2EnvState *env, const D2MapData *map, float dt) {
    (void)map;
    if (!env) return;
    for (int wi = 0; wi < D2_MAX_LINEAR_WAVES; ++wi) {
        D2LinearWave *w = &env->ext.waves[wi];
        if (!w->active) continue;
        float speed = sqrtf(w->vx * w->vx + w->vy * w->vy);
        w->x += w->vx * dt;
        w->y += w->vy * dt;
        w->traveled += speed * dt;
        float frac = 1.0f;
        if (w->max_dist > 1e-4f) {
            frac = w->traveled / w->max_dist;
            if (frac > 1.0f) frac = 1.0f;
            if (frac < 0.0f) frac = 0.0f;
        }
        float rad = w->start_radius + (w->end_radius - w->start_radius) * frac;
        if (rad <= 0.0f) rad = 25.0f;
        float r2 = rad * rad;
        int simdt = (w->dmg_type == D2_DMG_PHYSICAL) ? D2_SIM_DMG_PHYSICAL
                  : (w->dmg_type == D2_DMG_PURE) ? D2_SIM_DMG_PURE : D2_SIM_DMG_MAGICAL;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (w->hit_hero_mask & (uint16_t)(1u << i)) continue;
            D2Hero *h = &env->heroes[i];
            if (h->max_hp <= 0.0f || !h->alive || (int)h->team == (int)w->team) continue;
            float dx = h->x - w->x, dy = h->y - w->y;
            if (dx * dx + dy * dy > r2) continue;
            w->hit_hero_mask = (uint16_t)(w->hit_hero_mask | (uint16_t)(1u << i));
            if (w->dmg > 0.0f) {
                d2_sim_damage_hero_ex(env, i, w->dmg, 1, (int)w->caster_slot,
                                      (int)w->team, 1, simdt);
            }
            d2_sim_apply_thinker_mod(env, i, (int)w->caster_slot, w->apply_mod_id,
                                     w->apply_mod_dur, w->apply_state_mask,
                                     w->apply_ms_pct, (int)w->pierces_bkb);
        }
        if (w->dmg > 0.0f) {
            for (int ci = 0; ci < D2_MAX_CREEPS; ++ci) {
                D2Creep *c = &env->creeps[ci];
                if (!c->alive || c->team == w->team) continue;
                float dx = c->x - w->x, dy = c->y - w->y;
                if (dx * dx + dy * dy > r2) continue;
                d2_sim_damage_creep_ex(env, ci, w->dmg, 1, (int)w->caster_slot,
                                       (int)w->team, 0, simdt);
            }
        }
        if (w->traveled >= w->max_dist ||
            d2_sim_absf(w->x) > D2_MAP_HALF + 256.0f ||
            d2_sim_absf(w->y) > D2_MAP_HALF + 256.0f) {
            w->active = 0u;
        }
    }
}

/* ---------------- Couriers / Glyph / Drops ---------------- */

DOTA_HD void d2_sim_couriers_tick(D2EnvState *env, const D2MapData *map) {
    if (!env) return;
    for (int ci = 0; ci < D2_MAX_HEROES; ++ci) {
        D2Courier *c = &env->couriers[ci];
        if (c->owner_slot != (uint8_t)ci) c->owner_slot = (uint8_t)ci;
        D2Hero *oh = &env->heroes[ci];
        if (oh->max_hp <= 0.0f) continue;
        if (!c->alive) {
            if (c->respawn_timer > 0.0f) c->respawn_timer -= D2_DT;
            if (c->respawn_timer <= 0.0f) {
                c->respawn_timer = 0.0f;
                float fx = (c->team == 0u) ? map->rad_fountain_x : map->dire_fountain_x;
                float fy = (c->team == 0u) ? map->rad_fountain_y : map->dire_fountain_y;
                d2_sim_find_nearest_walkable(map, fx, fy, &fx, &fy);
                c->x = fx; c->y = fy; c->z = d2_sim_map_z(map, fx, fy);
                c->target_x = fx; c->target_y = fy;
                c->max_hp = 60.0f + 10.0f * (float)oh->level;
                c->hp = c->max_hp;
                c->alive = 1u;
                c->state = 0u;
            }
            continue;
        }
        if (c->burst_cd > 0.0f) { c->burst_cd -= D2_DT; if (c->burst_cd < 0.0f) c->burst_cd = 0.0f; }
        if (c->burst_timer > 0.0f) { c->burst_timer -= D2_DT; if (c->burst_timer < 0.0f) c->burst_timer = 0.0f; }
        float new_max = 60.0f + 10.0f * (float)oh->level;
        c->max_hp = new_max;
        if (c->hp > c->max_hp) c->hp = c->max_hp;
        if (!c->flying && oh->level >= 4) c->flying = 1u;
        c->move_speed = c->flying ? D2_SIM_COURIER_FLY_MS : D2_SIM_COURIER_BASE_MS;
        float speed = c->move_speed * ((c->burst_timer > 0.0f) ? 1.5f : 1.0f);

        float fx = (c->team == 0u) ? map->rad_fountain_x : map->dire_fountain_x;
        float fy = (c->team == 0u) ? map->rad_fountain_y : map->dire_fountain_y;
        float fdx = fx - c->x, fdy = fy - c->y;
        float fd2 = fdx * fdx + fdy * fdy;
        if (c->state == 1u) {
            /* Deliver: pick up stash at fountain, then fly/walk to owner. */
            int has_cargo = 0;
            for (int k = 0; k < 6; ++k) if (c->cargo[k] > 0) has_cargo = 1;
            int has_stash = 0;
            for (int k = 0; k < 6; ++k) if (oh->stash_items[k] > 0) has_stash = 1;
            if (has_stash && fd2 <= 180.0f * 180.0f) {
                d2_sim_courier_load_stash(env, ci);
                has_cargo = 0;
                for (int k = 0; k < 6; ++k) if (c->cargo[k] > 0) has_cargo = 1;
                has_stash = 0;
                for (int k = 0; k < 6; ++k) if (oh->stash_items[k] > 0) has_stash = 1;
            }
            if (!has_cargo && has_stash) {
                c->target_x = fx; c->target_y = fy;
            } else if (has_cargo) {
                c->target_x = oh->x; c->target_y = oh->y;
                float dx = oh->x - c->x, dy = oh->y - c->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= 160.0f * 160.0f) {
                    d2_sim_courier_deliver_cargo(env, ci);
                    c->state = 2u;
                    c->target_x = fx; c->target_y = fy;
                    continue;
                }
            } else {
                c->state = 2u;
            }
        } else if (c->state == 2u) {
            c->target_x = fx; c->target_y = fy;
            if (fd2 <= 150.0f * 150.0f) {
                c->x = fx; c->y = fy; c->z = d2_sim_map_z(map, fx, fy);
                c->state = 0u;
                continue;
            }
        } else if (c->state == 3u) {
            float tx = c->target_x, ty = c->target_y;
            float dx = tx - c->x, dy = ty - c->y;
            if (dx * dx + dy * dy <= 120.0f * 120.0f) {
                c->state = 0u;
                continue;
            }
        }
        float tx = c->target_x, ty = c->target_y;
        float dx = tx - c->x, dy = ty - c->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > 1.0f && c->state != 0u) {
            float step = speed * D2_DT;
            if (step > dist) step = dist;
            if (c->flying) {
                c->x += (dx / dist) * step;
                c->y += (dy / dist) * step;
                c->x = d2_sim_clampf(c->x, -D2_MAP_HALF + 16.0f, D2_MAP_HALF - 16.0f);
                c->y = d2_sim_clampf(c->y, -D2_MAP_HALF + 16.0f, D2_MAP_HALF - 16.0f);
            } else {
                d2_sim_move_step_goal(map, &c->x, &c->y, dx, dy, step, tx, ty);
            }
            c->z = d2_sim_map_z(map, c->x, c->y);
        }
    }
}

DOTA_HD void d2_sim_drops_tick(D2EnvState *env) {
    if (!env) return;
    for (int i = 0; i < D2_MAX_DROPS; ++i) {
        D2DroppedItem *d = &env->drops[i];
        if (!d->active) continue;
        if (d->timer > 0.0f) {
            d->timer -= D2_DT;
            if (d->timer <= 0.0f) {
                d->timer = 0.0f;
                d->active = 0u;
            }
        }
    }
    d2_sim_pickup_drops(env);
}

DOTA_HD void d2_sim_glyph_tick(D2EnvState *env) {
    if (!env) return;
    for (int t = 0; t < 2; ++t) {
        if (env->glyph_timer[t] > 0.0f) {
            env->glyph_timer[t] -= D2_DT;
            if (env->glyph_timer[t] < 0.0f) env->glyph_timer[t] = 0.0f;
        }
        if (env->glyph_cd[t] > 0.0f) {
            env->glyph_cd[t] -= D2_DT;
            if (env->glyph_cd[t] < 0.0f) env->glyph_cd[t] = 0.0f;
        }
    }
}

DOTA_HD void d2_sim_check_win(D2EnvState *env) {
    if (env->winner >= 0) return;
    int kills[2] = {0, 0};
    float score[2] = {0.0f, 0.0f};
    float cs_tot[2] = {0.0f, 0.0f};
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *h = &env->heroes[i];
        if (h->max_hp <= 0.0f) continue;
        int tm = (int)h->team;
        kills[tm] += h->kills;
        float item_val = (float)h->items[0] * 100.0f + (float)h->items[1] * 65.0f
                       + (float)h->items[2] * 65.0f + (float)h->items[3] * 50.0f
                       + (float)h->items[4] * 500.0f
                       + ((h->items[5] > 0) ? 675.0f : 0.0f);
        score[tm] += h->gold + item_val + (float)h->cs * 50.0f
                   + (float)h->denies * 25.0f + (float)h->souls * 10.0f
                   + (float)h->kills * 100.0f;
        cs_tot[tm] += (float)h->cs;
    }
    if (env->mode == D2_MODE_5V5) {
        int winner = -1;
        if (env->num_towers >= 24) {
            if (!env->towers[23].alive) winner = 0;
            else if (!env->towers[11].alive) winner = 1;
        }
        if (winner < 0 && env->tick >= D2_SIM_TICK_MATCH_END_5V5) {
            if (score[0] > score[1]) winner = 0;
            else if (score[1] > score[0]) winner = 1;
            else if (cs_tot[0] >= cs_tot[1]) winner = 0;
            else winner = 1;
        }
        if (winner >= 0) {
            env->winner = winner;
            d2_sim_add_reward(env, winner, 5.0f);
        }
        return;
    }
    int rad_t_alive = (env->num_towers > 0 && env->towers[0].alive) ? 1 : 0;
    int dire_t_alive = (env->num_towers > 1 && env->towers[1].alive) ? 1 : 0;
    int winner = -1;
    if (!dire_t_alive && rad_t_alive) winner = 0;
    else if (!rad_t_alive && dire_t_alive) winner = 1;
    else if (!rad_t_alive && !dire_t_alive) winner = (kills[0] >= kills[1]) ? 0 : 1;
    else if (kills[0] >= 2 || kills[1] >= 2) {
        if (kills[0] >= 2 && kills[1] >= 2) winner = (kills[0] >= kills[1]) ? 0 : 1;
        else if (kills[0] >= 2) winner = 0;
        else winner = 1;
    } else if (env->tick >= D2_SIM_TICK_MATCH_END) {
        if (score[0] > score[1]) winner = 0;
        else if (score[1] > score[0]) winner = 1;
        else if (cs_tot[0] >= cs_tot[1]) winner = 0;
        else winner = 1;
    }
    if (winner >= 0) {
        env->winner = winner;
        d2_sim_add_reward(env, winner, 5.0f);
    }
}

DOTA_HD_NOINLINE void d2_sim_tick_ex(D2EnvState *env, const D2MapData *map,
                            float wp_cache[D2_MAX_HEROES][2],
                            uint8_t wp_valid[D2_MAX_HEROES]) {
    env->tick += 1;
    env->game_time = (float)env->tick * D2_DT;
    for (int f = 0; f < 2; ++f) {
        if (env->raze_fx_timer[f] > 0.0f) {
            env->raze_fx_timer[f] -= D2_DT;
            if (env->raze_fx_timer[f] < 0.0f) env->raze_fx_timer[f] = 0.0f;
        }
    }
    d2_sim_glyph_tick(env);
    if (env->mode == D2_MODE_5V5) {
        d2_lane_tick(&env->real.lane_rules, env->game_time);
        d2_lane_tick_trees(map, &env->real.lane_rules, env, D2_DT);
        /* Real Dota 2 discrete passive reliable gold (+1g every 19 ticks ~= 95g/min),
         * syncing any direct gold edits (wards/buyback/replays) cleanly first! */
        int passive_tick = (env->tick > 0 && (env->tick % 19) == 0) ? 1 : 0;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *h = &env->heroes[i];
            if (h->max_hp <= 0.0f) continue;
            float sum = env->real.lane_rules.reliable_gold[i] + env->real.lane_rules.unreliable_gold[i];
            if (fabsf(h->gold - sum) > 1e-3f) {
                env->real.lane_rules.unreliable_gold[i] = fmaxf(0.0f, h->gold - env->real.lane_rules.reliable_gold[i]);
            }
            if (passive_tick) d2_lane_add_gold(env, &env->real.lane_rules, i, 1.0f, 1);
            if (h->alive) {
                d2_inv742_tick(&env->real.inv742[i], D2_DT, &h->hp, h->max_hp, &h->mp, h->max_mp, 0);
                /* Break Smoke within 1025u of enemy hero or tower. */
                if (env->real.inv742[i].smoke_active) {
                    float min_d2 = 1e30f;
                    for (int ej = 0; ej < D2_MAX_HEROES; ++ej) {
                        const D2Hero *eh = &env->heroes[ej];
                        if (!eh->alive || eh->team == h->team) continue;
                        float dx = eh->x - h->x, dy = eh->y - h->y;
                        float d2 = dx * dx + dy * dy;
                        if (d2 < min_d2) min_d2 = d2;
                    }
                    for (int ti = 0; ti < env->num_towers; ++ti) {
                        const D2Tower *tw = &env->towers[ti];
                        if (!tw->alive || tw->team == h->team) continue;
                        float dx = tw->x - h->x, dy = tw->y - h->y;
                        float d2 = dx * dx + dy * dy;
                        if (d2 < min_d2) min_d2 = d2;
                    }
                    d2_inv742_break_smoke(&env->real.inv742[i], sqrtf(min_d2));
                }
            }
        }
    }
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *h = &env->heroes[i];
        if (h->max_hp <= 0.0f) continue;
        if (h->stun_timer > 0.0f) {
            h->stun_timer -= D2_DT;
            if (h->stun_timer < 0.0f) h->stun_timer = 0.0f;
        }
        if (h->slow_timer > 0.0f) {
            h->slow_timer -= D2_DT;
            if (h->slow_timer <= 0.0f) { h->slow_timer = 0.0f; h->slow_pct = 0.0f; }
        }
        if (h->silence_timer > 0.0f) {
            h->silence_timer -= D2_DT;
            if (h->silence_timer < 0.0f) h->silence_timer = 0.0f;
        }
        if (h->bkb_timer > 0.0f) {
            h->bkb_timer -= D2_DT;
            if (h->bkb_timer < 0.0f) h->bkb_timer = 0.0f;
        }
        if (h->buyback_cd > 0.0f) {
            h->buyback_cd -= D2_DT;
            if (h->buyback_cd < 0.0f) h->buyback_cd = 0.0f;
        }
    }
    d2_mod_tick(env, D2_DT);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *h = &env->heroes[i];
        if (h->max_hp <= 0.0f) continue;
        if (!h->alive) {
            h->respawn_timer -= D2_DT;
            if (h->respawn_timer <= 0.0f) d2_sim_respawn_hero(env, map, i);
        }
    }
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *h = &env->heroes[i];
        if (h->max_hp <= 0.0f || !h->alive) continue;
        d2_sim_hero_tick_timers(env, map, i);
    }
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *h = &env->heroes[i];
        if (h->max_hp <= 0.0f || !h->alive) continue;
        d2_sim_hero_order_tick_ex(env, map, i, wp_cache, wp_valid);
    }
    d2_thinkers_tick(env, map, D2_DT);
    d2_waves_tick(env, map, D2_DT);
    if (env->mode == D2_MODE_5V5) {
        d2_combat_tick_spell_projs(&env->real.combat, env, D2_DT);
        d2_summon_tick_all(env, &env->real.summons, map, D2_DT);
    }
    d2_sim_creeps_tick(env, map);
    d2_sim_towers_tick(env, map);
    d2_sim_projectiles_tick(env, map);
    d2_sim_runes_tick(env, map);
    d2_sim_camps_tick(env, map);
    if (env->mode == D2_MODE_5V5) {
        d2_sim_wards_tick(env);
        d2_sim_roshan_tick(env, map);
        d2_sim_drops_tick(env);
    } else {
        d2_sim_wards_tick(env);
    }
    d2_sim_couriers_tick(env, map);
    if (env->tick >= env->next_wave_tick) {
        if (env->mode == D2_MODE_5V5) d2_sim_spawn_wave_5v5(env, map);
        else d2_sim_spawn_wave(env, map);
        env->next_wave_tick += D2_SIM_TICK_PER_WAVE;
    }
    d2_sim_check_win(env);
}

DOTA_HD void d2_sim_tick(D2EnvState *env, const D2MapData *map) {
    d2_sim_tick_ex(env, map, 0, 0);
}

/* ---------------- Observation builder (FoW masked, 160 floats per agent) ---------------- */

DOTA_HD_NOINLINE void d2_sim_build_obs(const D2EnvState *env, const D2MapData *map, float *obs_out) {
    if (!obs_out) return;
    int agents = d2_sim_agents_per_env(env->mode);
    int day = d2_sim_is_day(env->tick);
    int kills[2] = {0, 0};
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *h = &env->heroes[i];
        if (h->max_hp <= 0.0f) continue;
        kills[(int)h->team] += h->kills;
    }
    uint8_t hv[2][D2_MAX_HEROES];
    uint8_t cv[2][D2_MAX_CREEPS];
    uint8_t tv[2][D2_MAX_TOWERS];
    for (int t = 0; t < 2; ++t) {
        d2_sim_compute_vis(env, map, t, day, hv[t], cv[t], tv[t]);
    }
    for (int a = 0; a < agents; ++a) {
        float *o = obs_out + a * D2_OBS_DIM;
        for (int k = 0; k < D2_OBS_DIM; ++k) o[k] = 0.0f;
        int slot = d2_sim_agent_to_slot(env->mode, a);
        if (slot < 0) continue;
        const D2Hero *h = &env->heroes[slot];
        int team = (int)h->team;
        int enemy_team = 1 - team;

        /* Self (24) */
        o[0] = h->x * (1.0f / D2_MAP_HALF);
        o[1] = h->y * (1.0f / D2_MAP_HALF);
        o[2] = h->z * (1.0f / 512.0f);
        o[3] = h->yaw * (1.0f / D2_SIM_PI);
        o[4] = (h->max_hp > 0.0f) ? (h->hp / h->max_hp) : 0.0f;
        o[5] = (h->max_mp > 0.0f) ? (h->mp / h->max_mp) : 0.0f;
        o[6] = d2_sim_hero_mspeed(h) * (1.0f / 400.0f);
        o[7] = (h->base_dmg + d2_sim_sf_soul_dmg_per_soul(h->level) * (float)h->souls) * (1.0f / 100.0f);
        o[8] = h->armor * (1.0f / 20.0f);
        o[9] = h->attack_range * (1.0f / 1000.0f);
        o[10] = h->attack_cd * 0.5f;
        o[11] = h->attack_windup * 2.0f;
        o[12] = h->cast_windup * 0.5f;
        o[13] = (float)h->cast_ability * 0.25f;
        o[14] = h->cd_q * 0.1f;
        o[15] = h->cd_w * 0.1f;
        o[16] = h->cd_e * 0.1f;
        o[17] = h->cd_r * (1.0f / 120.0f);
        o[18] = (float)h->raze_stacks * 0.25f;
        o[19] = (float)h->souls * 0.05f;
        o[20] = (float)h->level * (1.0f / 30.0f);
        o[21] = h->gold * 0.001f;
        o[22] = (float)h->cs * 0.01f;
        o[23] = h->alive ? 1.0f : 0.0f;

        /* Enemy hero (20), FoW masked: nearest visible enemy hero. */
        int ebest = -1;
        float ebest_d2 = 0.0f;
        for (int j = 0; j < D2_MAX_HEROES; ++j) {
            const D2Hero *eh = &env->heroes[j];
            if (eh->max_hp <= 0.0f || !eh->alive || (int)eh->team != enemy_team) continue;
            if (!hv[team][j]) continue;
            float dx = eh->x - h->x;
            float dy = eh->y - h->y;
            float d2 = dx * dx + dy * dy;
            if (ebest < 0 || d2 < ebest_d2) { ebest = j; ebest_d2 = d2; }
        }
        if (ebest >= 0) {
            const D2Hero *eh = &env->heroes[ebest];
            float dist = sqrtf(ebest_d2);
            float *eo = o + 24;
            eo[0] = (eh->x - h->x) * (1.0f / 1800.0f);
            eo[1] = (eh->y - h->y) * (1.0f / 1800.0f);
            eo[2] = (eh->z - h->z) * (1.0f / 256.0f);
            eo[3] = dist * (1.0f / 1800.0f);
            eo[4] = (eh->max_hp > 0.0f) ? (eh->hp / eh->max_hp) : 0.0f;
            eo[5] = (eh->max_mp > 0.0f) ? (eh->mp / eh->max_mp) : 0.0f;
            eo[6] = eh->yaw * (1.0f / D2_SIM_PI);
            eo[7] = (eh->base_dmg + d2_sim_sf_soul_dmg_per_soul(eh->level) * (float)eh->souls) * (1.0f / 100.0f);
            eo[8] = eh->armor * (1.0f / 20.0f);
            eo[9] = eh->attack_range * (1.0f / 1000.0f);
            eo[10] = eh->attack_cd * 0.5f;
            eo[11] = eh->attack_windup * 2.0f;
            eo[12] = eh->cast_windup * 0.5f;
            eo[13] = (float)eh->cast_ability * 0.25f;
            eo[14] = eh->cd_q * 0.1f;
            eo[15] = eh->cd_w * 0.1f;
            eo[16] = eh->cd_e * 0.1f;
            eo[17] = (float)eh->raze_stacks * 0.25f;
            eo[18] = (float)eh->souls * 0.05f;
            eo[19] = (float)eh->level * (1.0f / 30.0f);
        }

        /* Towers (10): own team tower [0..4], enemy tower [5..9], enemy FoW masked. */
        int own_ti = -1;
        int enemy_ti = -1;
        for (int ti = 0; ti < env->num_towers; ++ti) {
            if ((int)env->towers[ti].team == team) {
                if (own_ti < 0) own_ti = ti;
            } else if ((int)env->towers[ti].team == enemy_team) {
                if (enemy_ti < 0) enemy_ti = ti;
            }
        }
        if (own_ti >= 0) {
            const D2Tower *t = &env->towers[own_ti];
            o[44] = t->alive ? 1.0f : 0.0f;
            o[45] = (t->max_hp > 0.0f) ? (t->hp / t->max_hp) : 0.0f;
            o[46] = t->x * (1.0f / D2_MAP_HALF);
            o[47] = t->y * (1.0f / D2_MAP_HALF);
            o[48] = t->z * (1.0f / 512.0f);
        }
        if (enemy_ti >= 0) {
            const D2Tower *t = &env->towers[enemy_ti];
            if (t->alive && tv[team][enemy_ti]) {
                o[49] = 1.0f;
                o[50] = (t->max_hp > 0.0f) ? (t->hp / t->max_hp) : 0.0f;
                o[51] = t->x * (1.0f / D2_MAP_HALF);
                o[52] = t->y * (1.0f / D2_MAP_HALF);
                o[53] = t->z * (1.0f / 512.0f);
            }
        }

        /* 12 nearest visible creeps (96 floats, 8 per creep). */
        uint8_t used[D2_MAX_CREEPS];
        for (int i = 0; i < D2_MAX_CREEPS; ++i) used[i] = 0u;
        for (int k = 0; k < 12; ++k) {
            int best = -1;
            float best_d2 = 0.0f;
            for (int ci = 0; ci < D2_MAX_CREEPS; ++ci) {
                if (used[ci]) continue;
                const D2Creep *c = &env->creeps[ci];
                if (!c->alive) continue;
                if (!cv[team][ci]) continue;
                float dx = c->x - h->x;
                float dy = c->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (best < 0 || d2 < best_d2) { best = ci; best_d2 = d2; }
            }
            if (best < 0) break;
            used[best] = 1u;
            const D2Creep *c = &env->creeps[best];
            float *co = o + 54 + k * 8;
            co[0] = 1.0f;
            co[1] = ((int)c->team != team) ? 1.0f : 0.0f;
            co[2] = (c->x - h->x) * (1.0f / 1800.0f);
            co[3] = (c->y - h->y) * (1.0f / 1800.0f);
            co[4] = c->z * (1.0f / 512.0f);
            co[5] = (c->max_hp > 0.0f) ? (c->hp / c->max_hp) : 0.0f;
            co[6] = c->dmg * 0.01f;
            co[7] = c->is_ranged ? 1.0f : 0.0f;
        }

        /* Runes (6): top spot [150..152], bottom spot [153..155], FoW masked. */
        const float rx[2] = { map->rune_top_x, map->rune_bot_x };
        const float ry[2] = { map->rune_top_y, map->rune_bot_y };
        for (int s = 0; s < 2; ++s) {
            int ri_found = -1;
            for (int ri = 0; ri < D2_MAX_RUNES; ++ri) {
                const D2Rune *r = &env->runes[ri];
                if (!r->active) continue;
                float dx = r->x - rx[s];
                float dy = r->y - ry[s];
                if (dx * dx + dy * dy <= 200.0f * 200.0f) { ri_found = ri; break; }
            }
            if (ri_found >= 0) {
                const D2Rune *r = &env->runes[ri_found];
                float rz = d2_sim_map_z(map, r->x, r->y);
                if (d2_sim_team_sees_point(env, map, team, r->x, r->y, rz, day)) {
                    float dx = r->x - h->x;
                    float dy = r->y - h->y;
                    o[150 + s * 3] = 1.0f;
                    o[151 + s * 3] = (float)r->rune_type * 0.25f;
                    o[152 + s * 3] = sqrtf(dx * dx + dy * dy) * (1.0f / D2_MAP_HALF);
                }
            }
        }

        /* Global (4) */
        o[156] = env->game_time * (1.0f / 900.0f);
        o[157] = (float)kills[team] * 0.25f;
        o[158] = (float)kills[enemy_team] * 0.25f;
        if (own_ti >= 0) {
            const D2Tower *t = &env->towers[own_ti];
            o[159] = (t->alive && t->max_hp > 0.0f) ? (t->hp / t->max_hp) : 0.0f;
        }
    }
}

#include "systems/sys_entity_obs.cuh"

/* ---------------- Public single-source entry points ---------------- */

DOTA_HD void d2_sim_step_env_ex(D2EnvState *env, const D2MapData *map,
                                const D2Action *env_actions, int action_repeat,
                                float *obs_out, float *entity_obs_out,
                                float *rew_out, uint8_t *done_out) {
    int agents = d2_sim_agents_per_env(env->mode);
    if (env->winner >= 0) {
        if (rew_out) { for (int a = 0; a < agents; ++a) rew_out[a] = 0.0f; }
        if (obs_out) d2_sim_build_obs(env, map, obs_out);
        if (entity_obs_out) d2_sim_build_entity_obs(env, map, entity_obs_out);
        if (done_out) *done_out = 1u;
        return;
    }
    env->step_reward[0] = 0.0f;
    env->step_reward[1] = 0.0f;
    if (env_actions) {
        for (int a = 0; a < agents; ++a) {
            int slot = d2_sim_agent_to_slot(env->mode, a);
            if (slot >= 0) d2_sim_apply_action(env, map, slot, &env_actions[a]);
        }
    }
    int reps = (action_repeat < 1) ? 1 : action_repeat;
    float wp_cache[D2_MAX_HEROES][2];
    uint8_t wp_valid[D2_MAX_HEROES];
    for (int i = 0; i < D2_MAX_HEROES; ++i) wp_valid[i] = 0u;
    for (int r = 0; r < reps; ++r) {
        d2_sim_tick_ex(env, map, wp_cache, wp_valid);
        if (env->winner >= 0) break;
    }
    if (rew_out) {
        for (int a = 0; a < agents; ++a) {
            int slot = d2_sim_agent_to_slot(env->mode, a);
            int team = (slot >= 0) ? (int)env->heroes[slot].team : 0;
            rew_out[a] = env->step_reward[team];
        }
    }
    env->step_reward[0] = 0.0f;
    env->step_reward[1] = 0.0f;
    d2_sim_update_vis(env, map);
    if (obs_out) d2_sim_build_obs(env, map, obs_out);
    if (entity_obs_out) d2_sim_build_entity_obs(env, map, entity_obs_out);
    if (done_out) *done_out = (env->winner >= 0) ? 1u : 0u;
}

DOTA_HD void d2_sim_step_env(D2EnvState *env, const D2MapData *map,
                             const D2Action *env_actions, int action_repeat,
                             float *obs_out, float *rew_out, uint8_t *done_out) {
    d2_sim_step_env_ex(env, map, env_actions, action_repeat, obs_out, NULL, rew_out, done_out);
}

#endif /* DOTA2_SIM_CUH */
