#include "dota2.h"
#include "dota_sim.cuh"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

static int g_pass = 0;
static int g_fail = 0;

#define CHECK(cond) do { \
    if (cond) { ++g_pass; } \
    else { ++g_fail; printf("FAIL %s:%d  %s\n", __FILE__, __LINE__, #cond); } \
} while (0)

#define CHECK_NEAR(a, b, eps) do { \
    float _va = (a); float _vb = (b); \
    if (fabsf(_va - _vb) <= (eps)) { ++g_pass; } \
    else { ++g_fail; printf("FAIL %s:%d  |%s - %s| = %g > %g\n", \
                            __FILE__, __LINE__, #a, #b, fabsf(_va - _vb), (float)(eps)); } \
} while (0)

static D2MapData g_map;
static int g_map_ready = 0;

static const D2MapData *test_map(void) {
    if (!g_map_ready) {
        d2_init_synthetic_mid_map(&g_map);
        g_map_ready = 1;
    }
    return &g_map;
}

static D2Action mk_action(int cmd, float tx, float ty, int ti) {
    D2Action a;
    a.cmd = cmd;
    a.tx = tx;
    a.ty = ty;
    a.target_idx = ti;
    return a;
}

static void clear_creeps(D2EnvState *env) {
    for (int i = 0; i < D2_MAX_CREEPS; ++i) env->creeps[i].alive = 0u;
}

static void clear_projectiles(D2EnvState *env) {
    for (int i = 0; i < D2_MAX_PROJ; ++i) env->projs[i].active = 0u;
}

static void init_env5(D2EnvState *env, const int32_t *lineup, uint32_t seed) {
    memset(env, 0, sizeof(*env));
    if (lineup) {
        for (int k = 0; k < D2_MAX_HEROES; ++k) env->lineup[k] = lineup[k];
    }
    d2_sim_reset_env(env, test_map(), D2_MODE_5V5, seed);
}

static void step5_n(D2EnvState *env, int ticks) {
    for (int i = 0; i < ticks; ++i) {
        d2_sim_step_env(env, test_map(), NULL, 1, NULL, NULL, NULL);
    }
}

static void act5_one(D2EnvState *env, int slot, D2Action a, int ticks) {
    D2Action acts[D2_MAX_HEROES];
    for (int i = 0; i < D2_MAX_HEROES; ++i) acts[i] = mk_action(D2_CMD_NOOP, 0.0f, 0.0f, 0);
    acts[slot] = a;
    d2_sim_step_env(env, test_map(), acts, 1, NULL, NULL, NULL);
    step5_n(env, ticks);
}

static void place_slot(D2EnvState *env, int slot, float x, float y, float yaw) {
    D2Hero *h = &env->heroes[slot];
    h->alive = 1u;
    h->x = x;
    h->y = y;
    h->z = d2_sim_map_z(test_map(), x, y);
    h->yaw = yaw;
    h->hp = h->max_hp;
    h->mp = h->max_mp;
    h->attack_cd = 0.0f;
    h->attack_windup = 0.0f;
    h->cast_windup = 0.0f;
    h->cast_ability = 0;
    h->attack_target_kind = 0;
    h->attack_target_idx = -1;
    h->moving = 0u;
    h->cd_q = h->cd_w = h->cd_e = h->cd_r = 0.0f;
    h->stun_timer = 0.0f;
    h->slow_timer = 0.0f;
    h->slow_pct = 0.0f;
    h->silence_timer = 0.0f;
    h->bkb_timer = 0.0f;
    h->respawn_timer = 0.0f;
    h->aegis_reincarnate_timer = 0.0f;
    h->tp_channel = 0.0f;
    h->tp_cd = 0.0f;
}

static const D2MapData *M;
#define MREF (M ? M : (M = test_map()))

static void test_level_up_and_xp(void) {
    D2EnvState env;
    init_env5(&env, NULL, 4201u);
    clear_creeps(&env);
    CHECK(env.heroes[0].level == 1);
    CHECK(env.heroes[0].skill_points == 1);

    /* Patch 7.42 exact XP table (sum to level 30 == 66600). */
    CHECK_NEAR(d2_sim_xp_to_next(1), 250.0f, 1e-4f);
    CHECK_NEAR(d2_sim_xp_to_next(4), 800.0f, 1e-4f);
    CHECK_NEAR(d2_sim_xp_to_next(10), 1300.0f, 1e-4f);
    CHECK_NEAR(d2_sim_xp_to_next(22), 2600.0f, 1e-4f);
    CHECK_NEAR(d2_sim_xp_to_next(29), 8000.0f, 1e-4f);
    float total_xp = 0.0f;
    for (int l = 1; l < 30; ++l) total_xp += d2_sim_xp_to_next(l);
    CHECK_NEAR(total_xp, 66600.0f, 1e-2f);

    /* Rank 1 Q at level 1 costs the initial skill point. */
    act5_one(&env, 0, mk_action(D2_CMD_LEVEL_UP, 0.0f, 0.0f, 0), 1);
    CHECK(env.ext.ability_lvl[0][0] == 1);
    CHECK(env.heroes[0].skill_points == 0);
    /* Rank 2 Q requires level 3. */
    env.heroes[0].skill_points = 5;
    act5_one(&env, 0, mk_action(D2_CMD_LEVEL_UP, 0.0f, 0.0f, 0), 1);
    CHECK(env.ext.ability_lvl[0][0] == 1);
    env.heroes[0].level = 3;
    act5_one(&env, 0, mk_action(D2_CMD_LEVEL_UP, 0.0f, 0.0f, 0), 1);
    CHECK(env.ext.ability_lvl[0][0] == 2);
    env.heroes[0].level = 5;
    act5_one(&env, 0, mk_action(D2_CMD_LEVEL_UP, 0.0f, 0.0f, 0), 1);
    CHECK(env.ext.ability_lvl[0][0] == 3);
    env.heroes[0].level = 7;
    act5_one(&env, 0, mk_action(D2_CMD_LEVEL_UP, 0.0f, 0.0f, 0), 1);
    CHECK(env.ext.ability_lvl[0][0] == 4);
    act5_one(&env, 0, mk_action(D2_CMD_LEVEL_UP, 0.0f, 0.0f, 0), 1);
    CHECK(env.ext.ability_lvl[0][0] == 4); /* max rank 4 */

    /* Ultimate rank gates at 6/12/18. */
    env.heroes[1].skill_points = 5;
    env.heroes[1].level = 5;
    act5_one(&env, 1, mk_action(D2_CMD_LEVEL_UP, 0.0f, 0.0f, 3), 1);
    CHECK(env.ext.ability_lvl[1][3] == 0);
    env.heroes[1].level = 6;
    act5_one(&env, 1, mk_action(D2_CMD_LEVEL_UP, 0.0f, 0.0f, 3), 1);
    CHECK(env.ext.ability_lvl[1][3] == 1);
    env.heroes[1].level = 12;
    act5_one(&env, 1, mk_action(D2_CMD_LEVEL_UP, 0.0f, 0.0f, 3), 1);
    CHECK(env.ext.ability_lvl[1][3] == 2);
    env.heroes[1].level = 18;
    act5_one(&env, 1, mk_action(D2_CMD_LEVEL_UP, 0.0f, 0.0f, 3), 1);
    CHECK(env.ext.ability_lvl[1][3] == 3);
    act5_one(&env, 1, mk_action(D2_CMD_LEVEL_UP, 0.0f, 0.0f, 3), 1);
    CHECK(env.ext.ability_lvl[1][3] == 3);

    /* All-stats level-up: +2 all stats per point. */
    float hp0 = env.heroes[2].max_hp;
    float mp0 = env.heroes[2].max_mp;
    float arm0 = env.heroes[2].armor;
    float dmg0 = env.heroes[2].base_dmg;
    env.heroes[2].skill_points = 1;
    act5_one(&env, 2, mk_action(D2_CMD_LEVEL_UP, 0.0f, 0.0f, 4), 1);
    CHECK(env.heroes[2].stat_bonus_pts == 1);
    CHECK_NEAR(env.heroes[2].max_hp, hp0 + 44.0f, 1e-3f);
    CHECK_NEAR(env.heroes[2].max_mp, mp0 + 24.0f, 1e-3f);
    CHECK_NEAR(env.heroes[2].armor, arm0 + 0.333333343f, 1e-4f);
    CHECK_NEAR(env.heroes[2].base_dmg, dmg0 + 2.0f, 1e-4f);
    env.heroes[2].skill_points = 0;
    act5_one(&env, 2, mk_action(D2_CMD_LEVEL_UP, 0.0f, 0.0f, 4), 1);
    CHECK(env.heroes[2].stat_bonus_pts == 1);

    /* XP threshold crossing levels up, grants a skill point and recomputes stats. */
    D2Hero *h = &env.heroes[3];
    int lvl0 = h->level;
    int sp0 = h->skill_points;
    float maxhp0 = h->max_hp;
    h->xp = 0.0f;
    d2_sim_add_xp(h, 249.0f);
    CHECK(h->level == lvl0);
    d2_sim_add_xp(h, 1.0f);
    CHECK(h->level == lvl0 + 1);
    CHECK(h->skill_points == sp0 + 1);
    CHECK(h->max_hp > maxhp0);
    float need2 = d2_sim_xp_to_next(h->level);
    h->xp = 0.0f;
    d2_sim_add_xp(h, need2 + 10.0f);
    CHECK(h->level == lvl0 + 2);
    CHECK_NEAR(h->xp, 10.0f, 1e-3f);
}

static void test_shops_items_use_procs(void) {
    D2EnvState env;
    init_env5(&env, NULL, 4301u);
    clear_creeps(&env);
    const D2MapData *m = MREF;
    /* Base shop purchase applies passives immediately. */
    place_slot(&env, 0, m->rad_fountain_x, m->rad_fountain_y, 0.0f);
    env.heroes[0].gold = 5000.0f;
    float hp0 = env.heroes[0].max_hp;
    float ms0 = env.heroes[0].move_speed;
    float dmg0 = env.heroes[0].base_dmg;
    act5_one(&env, 0, mk_action(D2_CMD_BUY_ITEM, 0.0f, 0.0f, D2_ITEM_EXT_POWER_TREADS), 0);
    CHECK_NEAR(env.heroes[0].gold, 5000.0f - 1400.0f, 0.01f);
    CHECK(env.heroes[0].inv_items[0] == D2_ITEM_EXT_POWER_TREADS);
    CHECK_NEAR(env.heroes[0].max_hp, hp0 + 200.0f, 1e-3f);
    CHECK_NEAR(env.heroes[0].move_speed, ms0 + 55.0f, 1e-3f);
    CHECK_NEAR(env.heroes[0].base_dmg, dmg0 + 15.0f, 1e-3f);

    /* Active Magic Wand use sets per-slot cooldown and blocks re-use. */
    env.heroes[0].gold = 2000.0f;
    act5_one(&env, 0, mk_action(D2_CMD_BUY_ITEM, 0.0f, 0.0f, D2_ITEM_EXT_MAGIC_WAND), 0);
    int wand_slot = -1;
    for (int s = 0; s < 6; ++s) {
        if (env.heroes[0].inv_items[s] == D2_ITEM_EXT_MAGIC_WAND) wand_slot = s;
    }
    CHECK(wand_slot >= 0);
    env.heroes[0].hp = 100.0f;
    env.heroes[0].mp = 10.0f;
    float hp_before = env.heroes[0].hp;
    float mp_before = env.heroes[0].mp;
    if (wand_slot >= 0) {
        act5_one(&env, 0, mk_action(D2_CMD_USE_ITEM, 0.0f, 0.0f, wand_slot), 0);
        CHECK_NEAR(env.heroes[0].hp, hp_before + 15.0f, 0.5f);
        CHECK_NEAR(env.heroes[0].mp, mp_before + 15.0f, 0.5f);
        CHECK(env.heroes[0].inv_cd[wand_slot] > 14.0f);
        float hp_after = env.heroes[0].hp;
        act5_one(&env, 0, mk_action(D2_CMD_USE_ITEM, 0.0f, 0.0f, wand_slot), 0);
        CHECK_NEAR(env.heroes[0].hp, hp_after, 1.0f);
    }

    /* Blink Dagger active teleports and starts cooldown. */
    env.heroes[0].gold = 5000.0f;
    act5_one(&env, 0, mk_action(D2_CMD_BUY_ITEM, 0.0f, 0.0f, D2_ITEM_EXT_BLINK_DAGGER), 0);
    int blink_slot = -1;
    for (int s = 0; s < 6; ++s) {
        if (env.heroes[0].inv_items[s] == D2_ITEM_EXT_BLINK_DAGGER) blink_slot = s;
    }
    CHECK(blink_slot >= 0);
    place_slot(&env, 0, 0.0f, 0.0f, 0.0f);
    if (blink_slot >= 0) {
        act5_one(&env, 0, mk_action(D2_CMD_USE_ITEM, 800.0f, 0.0f, blink_slot), 0);
        CHECK_NEAR(env.heroes[0].x, 800.0f, 8.0f);
        CHECK(env.heroes[0].inv_cd[blink_slot] > 14.0f);
    }

    /* Buying away from base stashes, courier deliver moves it into inventory. */
    init_env5(&env, NULL, 4302u);
    clear_creeps(&env);
    place_slot(&env, 0, m->rad_fountain_x, m->rad_fountain_y + 1400.0f, 0.0f);
    env.heroes[0].gold = 2000.0f;
    float stash_hp = env.heroes[0].max_hp;
    act5_one(&env, 0, mk_action(D2_CMD_BUY_ITEM, 0.0f, 0.0f, D2_ITEM_EXT_BRACER), 0);
    CHECK(env.heroes[0].stash_items[0] == D2_ITEM_EXT_BRACER);
    CHECK_NEAR(env.heroes[0].gold, 2000.0f - 505.0f, 0.01f);
    CHECK_NEAR(env.heroes[0].max_hp, stash_hp, 1e-3f);
    act5_one(&env, 0, mk_action(D2_CMD_COURIER, 0.0f, 0.0f, 0), 0);
    CHECK(env.couriers[0].cargo[0] == D2_ITEM_EXT_BRACER || env.couriers[0].cargo[1] == D2_ITEM_EXT_BRACER || env.couriers[0].cargo[2] == D2_ITEM_EXT_BRACER);
    CHECK(env.heroes[0].stash_items[0] == 0);
    step5_n(&env, 400);
    int has_bracer = 0;
    for (int s = 0; s < 6; ++s) if (env.heroes[0].inv_items[s] == D2_ITEM_EXT_BRACER) has_bracer = 1;
    CHECK(has_bracer);
    CHECK(env.heroes[0].max_hp > stash_hp + 100.0f);

    /* Secret-shop gating: Heart cannot be bought at mid, only near secret shop. */
    init_env5(&env, NULL, 4303u);
    clear_creeps(&env);
    place_slot(&env, 0, 0.0f, 0.0f, 0.0f);
    env.heroes[0].gold = 10000.0f;
    act5_one(&env, 0, mk_action(D2_CMD_BUY_ITEM, 0.0f, 0.0f, D2_ITEM_EXT_HEART_OF_TARRASQUE), 0);
    CHECK_NEAR(env.heroes[0].gold, 10000.0f, 0.01f);
    CHECK(env.heroes[0].inv_items[0] == 0);
    CHECK(d2_item_requires_secret_shop(D2_ITEM_EXT_HEART_OF_TARRASQUE) == 1);
    CHECK(d2_item_requires_secret_shop(D2_ITEM_EXT_POWER_TREADS) == 0);
    place_slot(&env, 0, -4700.0f, 1250.0f, 0.0f);
    float hp_before_heart = env.heroes[0].max_hp;
    act5_one(&env, 0, mk_action(D2_CMD_BUY_ITEM, 0.0f, 0.0f, D2_ITEM_EXT_HEART_OF_TARRASQUE), 0);
    CHECK_NEAR(env.heroes[0].gold, 10000.0f - 5300.0f, 0.01f);
    CHECK(env.heroes[0].inv_items[0] == D2_ITEM_EXT_HEART_OF_TARRASQUE);
    CHECK_NEAR(env.heroes[0].max_hp, hp_before_heart + 800.0f, 1e-3f);

    /* Courier near secret shop buys secret item straight into cargo. */
    init_env5(&env, NULL, 4304u);
    clear_creeps(&env);
    place_slot(&env, 0, 0.0f, 0.0f, 0.0f);
    env.heroes[0].gold = 10000.0f;
    env.couriers[0].x = D2_SIM_SECRET_RAD_X;
    env.couriers[0].y = D2_SIM_SECRET_RAD_Y;
    act5_one(&env, 0, mk_action(D2_CMD_BUY_ITEM, 0.0f, 0.0f, D2_ITEM_EXT_BUTTERFLY), 0);
    CHECK_NEAR(env.heroes[0].gold, 10000.0f - 5000.0f, 0.01f);
    CHECK(env.couriers[0].cargo[0] == D2_ITEM_EXT_BUTTERFLY);
    CHECK(env.heroes[0].inv_items[0] == 0);
    /* Deliver cargo to owner standing nearby. */
    place_slot(&env, 0, D2_SIM_SECRET_RAD_X + 50.0f, D2_SIM_SECRET_RAD_Y, 0.0f);
    act5_one(&env, 0, mk_action(D2_CMD_COURIER, 0.0f, 0.0f, 0), 2);
    int has_bf = 0;
    for (int s = 0; s < 6; ++s) if (env.heroes[0].inv_items[s] == D2_ITEM_EXT_BUTTERFLY) has_bf = 1;
    CHECK(has_bf);

    /* Cheese and Refresher Shard consumables. */
    init_env5(&env, NULL, 4305u);
    clear_creeps(&env);
    place_slot(&env, 0, 0.0f, 0.0f, 0.0f);
    env.heroes[0].max_hp = 5000.0f;
    env.heroes[0].hp = 100.0f;
    env.heroes[0].max_mp = 4000.0f;
    env.heroes[0].mp = 10.0f;
    env.heroes[0].has_cheese = 1u;
    act5_one(&env, 0, mk_action(D2_CMD_USE_ITEM, 0.0f, 0.0f, 6), 0);
    CHECK_NEAR(env.heroes[0].hp, 2600.0f, 0.5f);
    CHECK_NEAR(env.heroes[0].mp, 1510.0f, 0.5f);
    CHECK(env.heroes[0].has_cheese == 0u);
    env.heroes[0].cd_q = 10.0f; env.heroes[0].cd_w = 5.0f;
    env.heroes[0].tp_cd = 20.0f; env.heroes[0].inv_cd[0] = 7.0f;
    env.heroes[0].has_refresher_shard = 1u;
    act5_one(&env, 0, mk_action(D2_CMD_USE_ITEM, 0.0f, 0.0f, 7), 0);
    CHECK(env.heroes[0].has_refresher_shard == 0u);
    CHECK(env.heroes[0].cd_q == 0.0f && env.heroes[0].cd_w == 0.0f);
    CHECK(env.heroes[0].tp_cd == 0.0f && env.heroes[0].inv_cd[0] == 0.0f);

    /* On-attack proc: Desolator applies corruption modifier to target hero. */
    init_env5(&env, NULL, 4306u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_slot(&env, 0, 0.0f, 0.0f, 0.0f);
    place_slot(&env, 5, 90.0f, 0.0f, 3.14159265f);
    env.heroes[5].max_hp = 5000.0f;
    env.heroes[5].hp = 5000.0f;
    env.heroes[0].inv_items[0] = D2_ITEM_EXT_DESOLATOR;
    D2Action atk = mk_action(D2_CMD_ATTACK_HERO, 0.0f, 0.0f, 5);
    act5_one(&env, 0, atk, 40);
    int found_desol = 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        if (env.ext.mods[5].mods[i].active &&
            env.ext.mods[5].mods[i].mod_id == D2_EXT_MOD_ID(D2_ITEM_EXT_DESOLATOR)) {
            found_desol = 1;
        }
    }
    CHECK(found_desol);
    CHECK(env.heroes[5].hp < 5000.0f);
}

static void test_couriers(void) {
    D2EnvState env;
    init_env5(&env, NULL, 4401u);
    clear_creeps(&env);
    const D2MapData *m = MREF;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Courier *c = &env.couriers[i];
        CHECK(c->alive == 1u);
        CHECK(c->owner_slot == (uint8_t)i);
        CHECK(c->team == env.heroes[i].team);
        CHECK_NEAR(c->max_hp, 60.0f + 10.0f * (float)env.heroes[i].level, 0.01f);
        CHECK_NEAR(c->move_speed, 305.0f, 0.01f);
        CHECK(c->flying == 0u);
        float fx = (env.heroes[i].team == 0u) ? m->rad_fountain_x : m->dire_fountain_x;
        float fy = (env.heroes[i].team == 0u) ? m->rad_fountain_y : m->dire_fountain_y;
        CHECK_NEAR(c->x, fx, 80.0f);
        CHECK_NEAR(c->y, fy, 80.0f);
    }
    /* Flying upgrade at owner level 4. */
    env.heroes[0].level = 4;
    step5_n(&env, 1);
    CHECK(env.couriers[0].flying == 1u);
    CHECK_NEAR(env.couriers[0].move_speed, 390.0f, 0.01f);
    CHECK_NEAR(env.couriers[0].max_hp, 100.0f, 0.01f);

    /* Speed burst: 6s active, 120s cooldown. */
    act5_one(&env, 1, mk_action(D2_CMD_COURIER, 0.0f, 0.0f, 2), 1);
    CHECK(env.couriers[1].burst_timer > 5.5f);
    CHECK(env.couriers[1].burst_cd > 115.0f);
    float cd_after = env.couriers[1].burst_cd;
    act5_one(&env, 1, mk_action(D2_CMD_COURIER, 0.0f, 0.0f, 2), 1);
    CHECK(env.couriers[1].burst_cd < cd_after);
    CHECK(env.couriers[1].burst_timer < 6.0f);

    /* Enemy courier kill grants 25+5*owner level gold to each enemy hero and respawns. */
    float gold0 = env.heroes[5].gold;
    float gold1 = env.heroes[6].gold;
    env.heroes[1].level = 2;
    d2_sim_damage_courier(&env, 1, 10000.0f, 1);
    CHECK(env.couriers[1].alive == 0u);
    CHECK_NEAR(env.couriers[1].respawn_timer, 50.0f + 7.0f * 2.0f, 0.01f);
    CHECK_NEAR(env.heroes[5].gold, gold0 + 35.0f, 0.01f);
    CHECK_NEAR(env.heroes[6].gold, gold1 + 35.0f, 0.01f);
    env.couriers[1].respawn_timer = 0.05f;
    step5_n(&env, 3);
    CHECK(env.couriers[1].alive == 1u);
    CHECK_NEAR(env.couriers[1].hp, env.couriers[1].max_hp, 0.01f);

    /* Go secret shop: courier moves to the team's secret shop. */
    init_env5(&env, NULL, 4402u);
    clear_creeps(&env);
    act5_one(&env, 2, mk_action(D2_CMD_COURIER, 0.0f, 0.0f, 3), 0);
    D2Courier *c2 = &env.couriers[2];
    CHECK(c2->state == 3u);
    CHECK_NEAR(c2->target_x, D2_SIM_SECRET_RAD_X, 0.01f);
    CHECK_NEAR(c2->target_y, D2_SIM_SECRET_RAD_Y, 0.01f);
    step5_n(&env, 1100);
    float dx = c2->x - D2_SIM_SECRET_RAD_X;
    float dy = c2->y - D2_SIM_SECRET_RAD_Y;
    CHECK(sqrtf(dx * dx + dy * dy) <= 140.0f);
    CHECK(c2->state == 0u);

    /* Return to fountain. */
    act5_one(&env, 2, mk_action(D2_CMD_COURIER, 0.0f, 0.0f, 1), 0);
    CHECK(c2->state == 2u);
    step5_n(&env, 1100);
    CHECK(c2->state == 0u);
    const D2MapData *m2 = MREF;
    CHECK_NEAR(c2->x, m2->rad_fountain_x, 80.0f);
    CHECK_NEAR(c2->y, m2->rad_fountain_y, 80.0f);
}

static void test_barracks_and_mega_creeps(void) {
    D2EnvState env;
    init_env5(&env, NULL, 4501u);
    clear_creeps(&env);
    int melee = 0, ranged = 0;
    for (int i = 0; i < D2_MAX_BARRACKS; ++i) {
        const D2Barracks *b = &env.barracks[i];
        CHECK(b->alive == 1u);
        if (b->is_ranged) { ++ranged; CHECK_NEAR(b->max_hp, 1300.0f, 0.01f); CHECK_NEAR(b->armor, 9.0f, 0.01f); }
        else { ++melee; CHECK_NEAR(b->max_hp, 2200.0f, 0.01f); CHECK_NEAR(b->armor, 15.0f, 0.01f); }
        int t3 = (int)b->team * 12 + (int)b->lane * 3 + 2;
        float dx = b->x - env.towers[t3].x, dy = b->y - env.towers[t3].y;
        CHECK(dx * dx + dy * dy <= 600.0f * 600.0f);
    }
    CHECK(melee == 6 && ranged == 6);
    CHECK(env.mega_creeps[0] == 0u && env.mega_creeps[1] == 0u);

    /* Invulnerable while lane T3 is alive. */
    int bi0 = 0; /* Radiant top melee */
    CHECK(env.barracks[bi0].team == 0u && env.barracks[bi0].lane == 0u && env.barracks[bi0].is_ranged == 0u);
    float bhp = env.barracks[bi0].hp;
    d2_sim_damage_barracks(&env, bi0, 10000.0f, 1);
    CHECK(env.barracks[bi0].alive == 1u);
    CHECK_NEAR(env.barracks[bi0].hp, bhp, 0.01f);

    /* Destroy Radiant top T1/T2/T3, then the barracks becomes vulnerable. */
    env.towers[0].hp = 1.0f;
    d2_sim_damage_tower(&env, 0, 99999.0f, 1);
    env.towers[1].hp = 1.0f;
    d2_sim_damage_tower(&env, 1, 99999.0f, 1);
    env.towers[2].hp = 1.0f;
    d2_sim_damage_tower(&env, 2, 99999.0f, 1);
    CHECK(env.towers[2].alive == 0u);
    d2_sim_damage_barracks(&env, bi0, 99999.0f, 1);
    CHECK(env.barracks[bi0].alive == 0u);
    CHECK((env.mega_creeps[1] & (1u << 0)) != 0u);
    CHECK((env.mega_creeps[1] & 8u) == 0u);

    /* Super creeps: 1.6x HP/damage on that lane only. */
    clear_creeps(&env);
    env.next_wave_tick = env.tick + 1;
    step5_n(&env, 1);
    int dire_super = 0, dire_bot_normal = 0;
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        const D2Creep *c = &env.creeps[i];
        if (!c->alive || c->is_neutral || c->team != 1u || c->is_ranged) continue;
        if (c->lane == 0u) { dire_super = 1; CHECK_NEAR(c->max_hp, 550.0f * 1.6f, 0.5f); CHECK_NEAR(c->dmg, 20.0f * 1.6f, 0.1f); }
        if (c->lane == 2u) { dire_bot_normal = 1; CHECK_NEAR(c->max_hp, 550.0f, 0.5f); }
    }
    CHECK(dire_super && dire_bot_normal);

    /* Destroy all 6 Radiant barracks -> Mega Creeps (2.5x) on all lanes. */
    for (int i = 0; i < 6; ++i) {
        if (env.barracks[i].alive) {
            env.towers[i / 2 * 3 + 2].alive = 0u;
            d2_sim_damage_barracks(&env, i, 99999.0f, 1);
        }
    }
    CHECK((env.mega_creeps[1] & 8u) != 0u);
    CHECK((env.mega_creeps[1] & 0x0Fu) == 0x0Fu);
    clear_creeps(&env);
    env.next_wave_tick = env.tick + 1;
    step5_n(&env, 1);
    int dire_mega = 0;
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        const D2Creep *c = &env.creeps[i];
        if (!c->alive || c->is_neutral || c->team != 1u || c->is_ranged) continue;
        if (fabsf(c->max_hp - 550.0f * 2.5f) <= 0.5f) dire_mega = 1;
        CHECK_NEAR(c->max_hp, 550.0f * 2.5f, 0.5f);
        CHECK_NEAR(c->dmg, 20.0f * 2.5f, 0.1f);
    }
    CHECK(dire_mega);

    /* D2_CMD_ATTACK_TOWER target_idx 24..35 targets barracks. */
    D2EnvState env2;
    init_env5(&env2, NULL, 4502u);
    clear_creeps(&env2);
    env2.towers[2].alive = 0u; /* Radiant top T3 */
    int bidx = 0;
    float bx = env2.barracks[bidx].x, by = env2.barracks[bidx].y;
    place_slot(&env2, 5, bx + 80.0f, by, 3.14159265f);
    float b2hp = env2.barracks[bidx].hp;
    D2Action atk = mk_action(D2_CMD_ATTACK_TOWER, 0.0f, 0.0f, 24 + bidx);
    act5_one(&env2, 5, atk, 90);
    CHECK(env2.barracks[bidx].hp < b2hp);
}

static void test_roshan_aegis_drops(void) {
    D2EnvState env;
    init_env5(&env, NULL, 4601u);
    clear_creeps(&env);
    /* Roshan migrates between day/night pits. */
    step5_n(&env, 1);
    CHECK(d2_sim_absf(env.roshan.x - 2900.0f) < 1.0f);
    CHECK(d2_sim_absf(env.roshan.y + 2500.0f) < 1.0f);
    env.tick = D2_SIM_TICK_PER_DAY + 50;
    env.game_time = (float)env.tick * D2_DT;
    step5_n(&env, 1);
    CHECK(d2_sim_absf(env.roshan.x + 2700.0f) < 1.0f);
    CHECK(d2_sim_absf(env.roshan.y - 2200.0f) < 1.0f);
    env.tick = D2_SIM_TICK_PER_CYCLE + 50;
    env.game_time = (float)env.tick * D2_DT;
    step5_n(&env, 1);
    CHECK(d2_sim_absf(env.roshan.x - 2900.0f) < 1.0f);
    CHECK(d2_sim_absf(env.roshan.y + 2500.0f) < 1.0f);

    /* Kill Roshan far from heroes: Aegis drops on ground, no auto-pickup. */
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        place_slot(&env, i, -7000.0f + (float)i * 20.0f, -7000.0f, 0.0f);
    }
    env.roshan.hp = 1.0f;
    d2_sim_damage_roshan(&env, 99999.0f, 1, 0, 0);
    CHECK(env.roshan.alive == 0u);
    CHECK(env.roshan.death_count == 1);
    CHECK(env.roshan.respawn_timer >= 480.0f && env.roshan.respawn_timer <= 660.0f);
    int active_drops = 0, kind_aegis = 0;
    float drop_x = 0.0f, drop_y = 0.0f;
    for (int i = 0; i < D2_MAX_DROPS; ++i) {
        if (!env.drops[i].active) continue;
        ++active_drops;
        if (env.drops[i].item_kind == 1) { kind_aegis = 1; drop_x = env.drops[i].x; drop_y = env.drops[i].y; }
    }
    CHECK(active_drops == 1 && kind_aegis == 1);
    CHECK(env.heroes[0].has_aegis == 0u);
    /* Walk hero into 160u to pick it up. */
    place_slot(&env, 0, drop_x, drop_y, 0.0f);
    step5_n(&env, 1);
    CHECK(env.heroes[0].has_aegis == 1u);
    CHECK(env.roshan.aegis_carrier == 0);
    CHECK(env.roshan.aegis_timer > 295.0f && env.roshan.aegis_timer <= 300.0f);

    /* Aegis carrier: 5s invulnerable/immobile reincarnation in place. */
    float px = env.heroes[0].x, py = env.heroes[0].y;
    env.heroes[0].hp = 10.0f;
    env.heroes[0].mp = 5.0f;
    d2_sim_damage_hero_ex(&env, 0, 99999.0f, 1, 5, 1, 1, D2_SIM_DMG_PURE);
    CHECK(env.heroes[0].has_aegis == 0u);
    CHECK(env.heroes[0].aegis_reincarnate_timer > 4.9f && env.heroes[0].aegis_reincarnate_timer <= 5.0f);
    CHECK(env.heroes[0].alive == 1u);
    CHECK_NEAR(env.heroes[0].hp, env.heroes[0].max_hp, 0.01f);
    CHECK_NEAR(env.heroes[0].mp, env.heroes[0].max_mp, 0.01f);
    float hp_before = env.heroes[0].hp;
    d2_sim_damage_hero_ex(&env, 0, 99999.0f, 1, 5, 1, 1, D2_SIM_DMG_PURE);
    CHECK_NEAR(env.heroes[0].hp, hp_before, 0.01f);
    /* Immobile/blocked during reincarnation. */
    act5_one(&env, 0, mk_action(D2_CMD_MOVE, 0.0f, 0.0f, 0), 5);
    CHECK_NEAR(env.heroes[0].x, px, 0.01f);
    CHECK_NEAR(env.heroes[0].y, py, 0.01f);
    step5_n(&env, 150);
    CHECK_NEAR(env.heroes[0].aegis_reincarnate_timer, 0.0f, 1e-4f);
    CHECK(env.heroes[0].alive == 1u);
    CHECK_NEAR(env.heroes[0].hp, env.heroes[0].max_hp, 0.01f);
    CHECK_NEAR(env.heroes[0].x, px, 0.01f);
    CHECK_NEAR(env.heroes[0].y, py, 0.01f);

    /* 2nd Roshan death drops Cheese, 3rd drops Refresher Shard. */
    D2EnvState env2;
    init_env5(&env2, NULL, 4602u);
    clear_creeps(&env2);
    for (int i = 0; i < D2_MAX_HEROES; ++i) place_slot(&env2, i, -7000.0f, -7000.0f + (float)i * 10.0f, 0.0f);
    env2.roshan.hp = 1.0f;
    d2_sim_damage_roshan(&env2, 99999.0f, 1, 0, 0);
    for (int i = 0; i < D2_MAX_DROPS; ++i) if (env2.drops[i].active) env2.drops[i].active = 0u;
    env2.roshan.alive = 1u;
    env2.roshan.max_hp = 1000.0f;
    env2.roshan.hp = 1.0f;
    d2_sim_damage_roshan(&env2, 99999.0f, 1, 0, 0);
    CHECK(env2.roshan.death_count == 2);
    int has_cheese_drop = 0, has_aegis_drop = 0;
    for (int i = 0; i < D2_MAX_DROPS; ++i) {
        if (!env2.drops[i].active) continue;
        if (env2.drops[i].item_kind == 1) has_aegis_drop = 1;
        if (env2.drops[i].item_kind == 2) has_cheese_drop = 1;
    }
    CHECK(has_aegis_drop && has_cheese_drop);
    for (int i = 0; i < D2_MAX_DROPS; ++i) if (env2.drops[i].active) env2.drops[i].active = 0u;
    env2.roshan.alive = 1u;
    env2.roshan.max_hp = 1000.0f;
    env2.roshan.hp = 1.0f;
    d2_sim_damage_roshan(&env2, 99999.0f, 1, 0, 0);
    CHECK(env2.roshan.death_count == 3);
    int has_shard_drop = 0;
    for (int i = 0; i < D2_MAX_DROPS; ++i) {
        if (env2.drops[i].active && env2.drops[i].item_kind == 3) has_shard_drop = 1;
    }
    CHECK(has_shard_drop);
}

static void test_glyph_and_tp(void) {
    D2EnvState env;
    init_env5(&env, NULL, 4701u);
    clear_creeps(&env);
    clear_projectiles(&env);
    /* Five Dire heroes in range of Radiant top T1. */
    for (int k = 0; k < 5; ++k) {
        place_slot(&env, 5 + k, env.towers[0].x + 120.0f + (float)k * 30.0f, env.towers[0].y + 80.0f, 3.14f);
        env.heroes[5 + k].max_hp = 5000.0f;
        env.heroes[5 + k].hp = 5000.0f;
    }
    act5_one(&env, 0, mk_action(D2_CMD_GLYPH, 0.0f, 0.0f, 0), 0);
    CHECK(env.glyph_timer[0] > 6.5f);
    CHECK(env.glyph_cd[0] > 290.0f);
    CHECK(env.glyph_timer[1] == 0.0f);

    /* Towers, barracks, and lane creeps take 0 damage during Glyph. */
    float thp = env.towers[0].hp;
    d2_sim_damage_tower(&env, 0, 1000.0f, 1);
    CHECK_NEAR(env.towers[0].hp, thp, 0.01f);
    env.towers[2].alive = 0u;
    float bhp = env.barracks[0].hp;
    d2_sim_damage_barracks(&env, 0, 1000.0f, 1);
    CHECK_NEAR(env.barracks[0].hp, bhp, 0.01f);
    D2Creep *lc = &env.creeps[0];
    d2_sim_zero(lc, (unsigned long)sizeof(D2Creep));
    lc->alive = 1u; lc->team = 0u; lc->lane = 0u; lc->max_hp = 550.0f; lc->hp = 550.0f;
    lc->x = env.towers[0].x + 100.0f; lc->y = env.towers[0].y;
    d2_sim_damage_creep(&env, 0, 100.0f, 1, 5, 1, 0);
    CHECK_NEAR(lc->hp, 550.0f, 0.01f);

    /* Glyph multishot: tower fires at up to 5 enemy heroes simultaneously. */
    clear_projectiles(&env);
    env.towers[0].attack_cd = 0.0f;
    step5_n(&env, 45);
    int hit_count = 0;
    for (int k = 0; k < 5; ++k) {
        if (env.heroes[5 + k].hp < 5000.0f) ++hit_count;
    }
    CHECK(hit_count >= 4);
    /* Second activation blocked by cooldown. */
    env.glyph_timer[0] = 0.0f;
    act5_one(&env, 0, mk_action(D2_CMD_GLYPH, 0.0f, 0.0f, 0), 0);
    CHECK(env.glyph_timer[0] == 0.0f);
    /* Destroying a T1/T2/T3 resets the defending team's glyph cooldown to 0. */
    env.glyph_cd[0] = 200.0f;
    env.towers[0].hp = 1.0f;
    d2_sim_damage_tower(&env, 0, 99999.0f, 1);
    CHECK(env.towers[0].alive == 0u);
    CHECK_NEAR(env.glyph_cd[0], 0.0f, 1e-4f);

    /* Town Portal Scroll: 3s channel to nearest allied tower/fountain, 80s CD. */
    D2EnvState env2;
    init_env5(&env2, NULL, 4702u);
    clear_creeps(&env2);
    env2.next_wave_tick = 1000000;
    place_slot(&env2, 0, -1000.0f, -1000.0f, 0.0f);
    float tx = env2.towers[0].x, ty = env2.towers[0].y;
    act5_one(&env2, 0, mk_action(D2_CMD_TP_SCROLL, tx, ty, 0), 0);
    CHECK(env2.heroes[0].tp_channel > 2.9f);
    CHECK_NEAR(env2.heroes[0].tp_tx, tx, 2.0f);
    CHECK_NEAR(env2.heroes[0].tp_ty, ty, 2.0f);
    step5_n(&env2, 100);
    CHECK_NEAR(env2.heroes[0].tp_channel, 0.0f, 1e-4f);
    CHECK_NEAR(env2.heroes[0].x, tx, 3.0f);
    CHECK_NEAR(env2.heroes[0].y, ty, 3.0f);
    CHECK(env2.heroes[0].tp_cd > 79.0f && env2.heroes[0].tp_cd <= 80.0f);
    /* Cooldown blocks another TP. */
    act5_one(&env2, 0, mk_action(D2_CMD_TP_SCROLL, tx, ty, 0), 0);
    CHECK(env2.heroes[0].tp_channel == 0.0f);

    /* STOP cancels channel without teleporting. */
    D2EnvState env3;
    init_env5(&env3, NULL, 4703u);
    clear_creeps(&env3);
    env3.next_wave_tick = 1000000;
    place_slot(&env3, 0, -1000.0f, -1000.0f, 0.0f);
    act5_one(&env3, 0, mk_action(D2_CMD_TP_SCROLL, tx, ty, 0), 5);
    CHECK(env3.heroes[0].tp_channel > 2.5f);
    act5_one(&env3, 0, mk_action(D2_CMD_STOP, 0.0f, 0.0f, 0), 0);
    CHECK(env3.heroes[0].tp_channel == 0.0f);
    step5_n(&env3, 100);
    CHECK_NEAR(env3.heroes[0].x, -1000.0f, 0.1f);
    CHECK_NEAR(env3.heroes[0].y, -1000.0f, 0.1f);

    /* Stun and silence cancel channel. */
    D2EnvState env4;
    init_env5(&env4, NULL, 4704u);
    clear_creeps(&env4);
    env4.next_wave_tick = 1000000;
    place_slot(&env4, 0, -1000.0f, -1000.0f, 0.0f);
    act5_one(&env4, 0, mk_action(D2_CMD_TP_SCROLL, tx, ty, 0), 5);
    env4.heroes[0].stun_timer = 0.5f;
    step5_n(&env4, 1);
    CHECK(env4.heroes[0].tp_channel == 0.0f);
    env4.heroes[0].stun_timer = 0.0f;
    env4.heroes[0].tp_cd = 0.0f;
    act5_one(&env4, 0, mk_action(D2_CMD_TP_SCROLL, tx, ty, 0), 5);
    env4.heroes[0].silence_timer = 0.5f;
    step5_n(&env4, 1);
    CHECK(env4.heroes[0].tp_channel == 0.0f);
}

static void test_ext_tick_and_fow_invis(void) {
    D2EnvState env;
    init_env5(&env, NULL, 4801u);
    clear_creeps(&env);
    clear_projectiles(&env);
    env.next_wave_tick = 1000000;

    /* Modifier bank tick: DoT deals damage and expires. */
    place_slot(&env, 5, 500.0f, 500.0f, 0.0f);
    env.heroes[5].max_hp = 5000.0f;
    env.heroes[5].hp = 5000.0f;
    env.heroes[5].magic_resist = 0.0f;
    {
        D2Modifier m{};
        m.mod_id = 777u;
        m.active = 1;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.caster_slot = 0;
        m.stacks = 1; m.max_stacks = 1;
        m.dot_dmg_type = D2_DMG_MAGICAL;
        m.remaining = 1.0f; m.duration = 1.0f;
        m.tick_interval = 0.5f; m.tick_accum = 0.0f;
        m.dot_dmg = 50.0f;
        int ok = d2_mod_apply(&env.ext.mods[5], &m, 0, 0.0f);
        CHECK(ok == 1);
    }
    step5_n(&env, 35);
    CHECK(env.heroes[5].hp < 5000.0f - 50.0f);
    int still_active = 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        if (env.ext.mods[5].mods[i].active && env.ext.mods[5].mods[i].mod_id == 777u) still_active = 1;
    }
    CHECK(still_active == 0);

    /* Thinker tick: delayed AoE damage detonates once. */
    place_slot(&env, 5, 800.0f, 800.0f, 0.0f);
    env.heroes[5].hp = 5000.0f;
    env.heroes[5].max_hp = 5000.0f;
    env.heroes[5].magic_resist = 0.0f;
    {
        D2Thinker th{};
        th.effect_id = 888u;
        th.team = 0u;
        th.caster_slot = 0;
        th.dmg_type = D2_DMG_MAGICAL;
        th.x = 800.0f; th.y = 800.0f; th.radius = 250.0f;
        th.delay = 0.2f; th.duration = 0.0f; th.interval = 0.0f;
        th.dmg = 150.0f;
        int idx = d2_thinker_spawn(env.ext.thinkers, &th);
        CHECK(idx >= 0);
    }
    step5_n(&env, 10);
    CHECK(env.heroes[5].hp < 4950.0f);
    step5_n(&env, 5);
    int think_active = 0;
    for (int i = 0; i < D2_MAX_THINKERS; ++i) if (env.ext.thinkers[i].effect_id == 888u && env.ext.thinkers[i].active) think_active = 1;
    CHECK(think_active == 0);

    /* Linear wave tick: travels, hits hero once, sets hit bitmask. */
    init_env5(&env, NULL, 4802u);
    clear_creeps(&env);
    clear_projectiles(&env);
    env.next_wave_tick = 1000000;
    place_slot(&env, 0, 0.0f, 0.0f, 0.0f);
    place_slot(&env, 5, 500.0f, 0.0f, 3.14f);
    env.heroes[5].max_hp = 5000.0f;
    env.heroes[5].hp = 5000.0f;
    env.heroes[5].magic_resist = 0.0f;
    {
        D2LinearWave w{};
        w.effect_id = 999u;
        w.team = 0u;
        w.caster_slot = 0;
        w.dmg_type = D2_DMG_MAGICAL;
        w.x = 0.0f; w.y = 0.0f;
        w.vx = 900.0f; w.vy = 0.0f;
        w.start_radius = 100.0f; w.end_radius = 100.0f;
        w.max_dist = 900.0f;
        w.dmg = 120.0f;
        int idx = d2_wave_spawn(env.ext.waves, &w);
        CHECK(idx >= 0);
    }
    step5_n(&env, 25);
    CHECK(env.heroes[5].hp < 4950.0f);
    int wave_hit = 0, wave_active_after = 0;
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i) {
        if (env.ext.waves[i].effect_id != 999u) continue;
        if (env.ext.waves[i].hit_hero_mask & (1u << 5)) wave_hit = 1;
        if (env.ext.waves[i].active) wave_active_after = 1;
    }
    CHECK(wave_hit);
    step5_n(&env, 40);
    wave_active_after = 0;
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i) {
        if (env.ext.waves[i].effect_id == 999u && env.ext.waves[i].active) wave_active_after = 1;
    }
    CHECK(wave_active_after == 0);

    /* 127-hero registry cast + ext tick: Kunkka Torrent (non-kit hero). */
    const int32_t lu_kunkka[D2_MAX_HEROES] = { 23, 11, 7, 5, 25, 8, 39, 2, 26, 30 };
    D2EnvState envk;
    init_env5(&envk, lu_kunkka, 4803u);
    clear_creeps(&envk);
    clear_projectiles(&envk);
    envk.next_wave_tick = 1000000;
    place_slot(&envk, 0, 0.0f, 0.0f, 0.0f);
    place_slot(&envk, 5, 500.0f, 0.0f, 3.14f);
    envk.heroes[0].mp = envk.heroes[0].max_mp = 2000.0f;
    envk.heroes[5].max_hp = 5000.0f;
    envk.heroes[5].hp = 5000.0f;
    envk.heroes[5].magic_resist = 0.0f;
    act5_one(&envk, 0, mk_action(D2_CMD_CAST_Q, 500.0f, 0.0f, 5), 20);
    int thinkers_spawned = 0;
    for (int i = 0; i < D2_MAX_THINKERS; ++i) if (envk.ext.thinkers[i].active) ++thinkers_spawned;
    CHECK(thinkers_spawned >= 1);
    CHECK(envk.heroes[0].cd_q > 0.0f);
    CHECK(envk.heroes[0].mp < 2000.0f);
    step5_n(&envk, 90);
    CHECK(envk.heroes[5].hp < 5000.0f);

    /* FOW invisibility: hidden from enemy unless sentry (1000u) or tower (700u). */
    D2EnvState envf;
    init_env5(&envf, NULL, 4804u);
    clear_creeps(&envf);
    clear_projectiles(&envf);
    envf.next_wave_tick = 1000000;
    place_slot(&envf, 0, 0.0f, 0.0f, 0.0f);
    place_slot(&envf, 5, 0.0f, 1000.0f, 3.14f);
    for (int i = 1; i < 5; ++i) place_slot(&envf, i, -7500.0f, -7500.0f, 0.0f);
    for (int i = 6; i < 10; ++i) place_slot(&envf, i, 7500.0f, 7500.0f, 0.0f);
    envf.tick = 1;
    envf.heroes[0].invis = 1u;
    envf.heroes[0].revealed = 0u;
    d2_sim_update_fow(&envf, MREF);
    CHECK(envf.heroes[0].revealed == 0u);
    CHECK((envf.heroes[0].vis_mask & 2u) == 0u); /* Dire cannot see invisible Radiant hero */
    /* Enemy sentry within 1000u reveals. */
    envf.wards[0].active = 1u;
    envf.wards[0].team = 1u;
    envf.wards[0].ward_type = 1u; /* sentry */
    envf.wards[0].x = 0.0f;
    envf.wards[0].y = 1000.0f;
    envf.wards[0].timer = 100.0f;
    d2_sim_update_fow(&envf, MREF);
    CHECK(envf.heroes[0].revealed == 1u);
    CHECK((envf.heroes[0].vis_mask & 2u) != 0u);
    envf.wards[0].active = 0u;
    /* Enemy tower within 700u reveals. */
    envf.heroes[0].x = envf.towers[12].x + 300.0f;
    envf.heroes[0].y = envf.towers[12].y;
    d2_sim_update_fow(&envf, MREF);
    CHECK(envf.heroes[0].revealed == 1u);
    CHECK((envf.heroes[0].vis_mask & 2u) != 0u);
}

int main(void) {
    printf("sizeof(D2Hero)=%zu sizeof(D2EnvState)=%zu sizeof(D2HeroExtState)=%zu\n",
           sizeof(D2Hero), sizeof(D2EnvState), sizeof(D2HeroExtState));
    test_level_up_and_xp();
    test_shops_items_use_procs();
    test_couriers();
    test_barracks_and_mega_creeps();
    test_roshan_aegis_drops();
    test_glyph_and_tp();
    test_ext_tick_and_fow_invis();
    printf("\n%d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
