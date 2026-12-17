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

static void step1(D2EnvState *env, D2Action a0, D2Action a1,
                  float *rew0, float *rew1, uint8_t *done) {
    D2Action acts[2];
    acts[0] = a0;
    acts[1] = a1;
    float obs[2 * D2_OBS_DIM];
    float rew[2];
    uint8_t dn = 0u;
    d2_sim_step_env(env, test_map(), acts, 1, obs, rew, &dn);
    if (rew0) *rew0 = rew[0];
    if (rew1) *rew1 = rew[1];
    if (done) *done = dn;
}

static void step_repeat(D2EnvState *env, D2Action a0, D2Action a1, int repeat) {
    D2Action acts[2];
    acts[0] = a0;
    acts[1] = a1;
    float obs[2 * D2_OBS_DIM];
    float rew[2];
    uint8_t dn = 0u;
    d2_sim_step_env(env, test_map(), acts, repeat, obs, rew, &dn);
}

static void init_env(D2EnvState *env, uint32_t seed) {
    d2_sim_reset_env(env, test_map(), D2_MODE_1V1_SF, seed);
}

static int obs_all_finite(const float *obs, int n) {
    for (int i = 0; i < n; ++i) {
        float v = obs[i];
        if (v != v) return 0;
        if (v > 1.0e30f || v < -1.0e30f) return 0;
    }
    return 1;
}

static void place_dir_hero(D2EnvState *env, float x, float y, uint8_t team) {
    D2Hero *h = &env->heroes[5];
    h->alive = 1u;
    h->team = team;
    h->max_hp = 560.0f;
    h->max_mp = 320.0f;
    h->x = x;
    h->y = y;
    h->z = d2_sim_map_z(test_map(), x, y);
    h->yaw = 0.0f;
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
    h->raze_stacks = 0;
    h->raze_stack_timer = 0.0f;
    h->respawn_timer = 0.0f;
}

static void place_rad_hero(D2EnvState *env, float x, float y, float yaw) {
    D2Hero *h = &env->heroes[0];
    h->alive = 1u;
    h->team = 0u;
    h->max_hp = 560.0f;
    h->max_mp = 320.0f;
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
    h->souls = 0;
    h->raze_stacks = 0;
    h->raze_stack_timer = 0.0f;
    h->respawn_timer = 0.0f;
    h->level = 1;
}

static void test_map_and_transfer(void) {
    const D2MapData *m = test_map();
    CHECK(m->magic == D2_MAP_MAGIC);
    CHECK(m->nav_size == (uint32_t)D2_NAV_SIZE);
    CHECK(m->num_trees > 500u && m->num_trees <= (uint32_t)D2_MAX_TREES);
    CHECK(m->rad_mid_t1_x < 0.0f && m->dire_mid_t1_x > 0.0f);
    CHECK(d2_sim_map_z(m, 0.0f, 0.0f) == 0.0f);                 /* river */
    CHECK(d2_sim_map_z(m, m->rad_mid_t1_x, m->rad_mid_t1_y) == 256.0f);
    CHECK(d2_sim_map_z(m, m->dire_mid_t1_x, m->dire_mid_t1_y) == 256.0f);
    CHECK(d2_sim_walkable(m, 0.0f, 0.0f) != 0);
    CHECK(d2_sim_walkable(m, -1800.0f, -1800.0f) != 0);

    const char *path = "/tmp/dota2_test_map.d2map";
    CHECK(d2_save_map(path, m) == 0);
    D2MapData loaded;
    CHECK(d2_load_map(path, &loaded) == 0);
    CHECK(memcmp(&loaded, m, sizeof(D2MapData)) == 0);
    remove(path);
    CHECK(d2_load_map("/tmp/does_not_exist_d2.d2map", &loaded) != 0);
}

static void test_determinism(void) {
    D2Batch *a = d2_create_batch(8, D2_MODE_1V1_SF, test_map(), 424242u);
    D2Batch *b = d2_create_batch(8, D2_MODE_1V1_SF, test_map(), 424242u);
    CHECK(a != NULL && b != NULL);
    if (!a || !b) { if (a) d2_destroy_batch(a); if (b) d2_destroy_batch(b); return; }
    int agents = d2_batch_agents_per_env(a);
    CHECK(agents == 2);
    CHECK(memcmp(d2_get_obs_ptr(a), d2_get_obs_ptr(b),
                 (size_t)8 * 2 * D2_OBS_DIM * sizeof(float)) == 0);
    D2Action acts[8 * 2];
    for (int step = 0; step < 25; ++step) {
        for (int e = 0; e < 8; ++e) {
            D2Action *pa = &acts[e * 2];
            pa[0] = mk_action(D2_CMD_NOOP, 0.0f, 0.0f, 0);
            pa[1] = mk_action(D2_CMD_NOOP, 0.0f, 0.0f, 0);
            if (step % 6 == 0) {
                pa[0] = mk_action(D2_CMD_MOVE, -1500.0f + (float)e * 40.0f, -1500.0f, 0);
            } else if (step % 6 == 2) {
                pa[0] = mk_action(D2_CMD_CAST_Q, 0.0f, 0.0f, 0);
            } else if (step % 7 == 3) {
                pa[1] = mk_action(D2_CMD_MOVE, 1200.0f, 1400.0f, 0);
            } else if (step % 9 == 4) {
                pa[0] = mk_action(D2_CMD_MOVE, -100.0f, -200.0f, 0);
                pa[1] = mk_action(D2_CMD_ATTACK_HERO, 0.0f, 0.0f, 0);
            }
        }
        d2_step_batch(a, acts, 4);
        d2_step_batch(b, acts, 4);
        size_t nobs = (size_t)8 * 2 * D2_OBS_DIM;
        CHECK(memcmp(d2_get_obs_ptr(a), d2_get_obs_ptr(b), nobs * sizeof(float)) == 0);
        CHECK(memcmp(d2_get_rew_ptr(a), d2_get_rew_ptr(b), 8 * 2 * sizeof(float)) == 0);
        CHECK(memcmp(d2_get_done_ptr(a), d2_get_done_ptr(b), 8) == 0);
    }
    for (int e = 0; e < 8; ++e) {
        CHECK(memcmp(d2_get_env_ptr(a, e), d2_get_env_ptr(b, e), sizeof(D2EnvState)) == 0);
    }
    float obs_saved[2 * D2_OBS_DIM];
    memcpy(obs_saved, d2_get_obs_ptr(a), sizeof(obs_saved));
    d2_reset_batch(a, NULL);
    for (int step = 0; step < 25; ++step) {
        for (int e = 0; e < 8; ++e) {
            D2Action *pa = &acts[e * 2];
            pa[0] = mk_action(D2_CMD_NOOP, 0.0f, 0.0f, 0);
            pa[1] = mk_action(D2_CMD_NOOP, 0.0f, 0.0f, 0);
            if (step % 6 == 0) {
                pa[0] = mk_action(D2_CMD_MOVE, -1500.0f + (float)e * 40.0f, -1500.0f, 0);
            } else if (step % 6 == 2) {
                pa[0] = mk_action(D2_CMD_CAST_Q, 0.0f, 0.0f, 0);
            } else if (step % 7 == 3) {
                pa[1] = mk_action(D2_CMD_MOVE, 1200.0f, 1400.0f, 0);
            } else if (step % 9 == 4) {
                pa[0] = mk_action(D2_CMD_MOVE, -100.0f, -200.0f, 0);
                pa[1] = mk_action(D2_CMD_ATTACK_HERO, 0.0f, 0.0f, 0);
            }
        }
        d2_step_batch(a, acts, 4);
    }
    CHECK(memcmp(obs_saved, d2_get_obs_ptr(a), sizeof(obs_saved)) == 0);
    d2_destroy_batch(a);
    d2_destroy_batch(b);
}

static void test_movement_and_turn(void) {
    D2EnvState env;
    init_env(&env, 1001u);
    clear_creeps(&env);
    place_rad_hero(&env, -1800.0f, -1800.0f, 0.25f * D2_SIM_PI);
    clear_projectiles(&env);
    /* Point straight down (-y): desired yaw = -pi/2, delta ~ -2.356 rad. */
    float x0 = env.heroes[0].x, y0 = env.heroes[0].y, yaw0 = env.heroes[0].yaw;
    step1(&env, mk_action(D2_CMD_MOVE, x0, y0 - 500.0f, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    float yaw1 = env.heroes[0].yaw;
    float max_turn = D2_SIM_TURN_RATE_RAD_PER_003 * (D2_DT / 0.03f);
    float turned = fabsf(d2_sim_wrap_pi(yaw1 - yaw0));
    CHECK(turned > 0.5f);
    CHECK(turned <= max_turn + 1e-4f);
    CHECK_NEAR(env.heroes[0].x, x0, 0.01f);
    CHECK_NEAR(env.heroes[0].y, y0, 0.01f);
    /* Keep issuing MOVE; after ~20 ticks it should have walked and turned. */
    for (int i = 0; i < 25; ++i) {
        step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
              NULL, NULL, NULL);
    }
    CHECK(env.heroes[0].y < y0 - 60.0f);
    CHECK(fabsf(d2_sim_wrap_pi(env.heroes[0].yaw - (-0.5f * D2_SIM_PI))) < 0.15f);
    /* STOP halts movement. */
    step1(&env, mk_action(D2_CMD_STOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    float sx = env.heroes[0].x, sy = env.heroes[0].y;
    for (int i = 0; i < 15; ++i) {
        step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
              NULL, NULL, NULL);
    }
    CHECK_NEAR(env.heroes[0].x, sx, 0.01f);
    CHECK_NEAR(env.heroes[0].y, sy, 0.01f);
    CHECK(env.heroes[0].moving == 0u);
}

static void test_fow_and_elevation(void) {
    D2EnvState env;
    init_env(&env, 2002u);
    clear_creeps(&env);
    clear_projectiles(&env);
    const D2MapData *m = test_map();
    /* Radiant hero on low ground near Dire highground; Dire hero on highground. */
    place_rad_hero(&env, 1050.0f, 1050.0f, 0.0f);
    place_dir_hero(&env, 2150.0f, 2150.0f, 1u);
    env.heroes[0].hp = env.heroes[0].max_hp;
    env.heroes[5].hp = env.heroes[5].max_hp;
    CHECK(d2_sim_map_z(m, 1050.0f, 1050.0f) == 128.0f);
    CHECK(d2_sim_map_z(m, 2150.0f, 2150.0f) == 256.0f);
    step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    /* Radiant cannot see uphill Dire hero; Dire sees downhill Radiant hero. */
    CHECK((env.heroes[5].vis_mask & 1u) == 0u);
    CHECK((env.heroes[5].vis_mask & 2u) != 0u);
    CHECK((env.heroes[0].vis_mask & 1u) != 0u);
    CHECK((env.heroes[0].vis_mask & 2u) != 0u);
    float obs[2 * D2_OBS_DIM];
    d2_sim_build_obs(&env, m, obs);
    for (int k = 24; k < 44; ++k) CHECK(obs[k] == 0.0f);
    int nz = 0;
    for (int k = 24; k < 44; ++k) if (obs[D2_OBS_DIM + k] != 0.0f) ++nz;
    CHECK(nz >= 5);

    /* Move Radiant hero onto the highground: now it sees the Dire hero. */
    place_rad_hero(&env, 1900.0f, 1900.0f, 0.0f);
    step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK((env.heroes[5].vis_mask & 1u) != 0u);
    d2_sim_build_obs(&env, m, obs);
    nz = 0;
    for (int k = 24; k < 44; ++k) if (obs[k] != 0.0f) ++nz;
    CHECK(nz >= 5);

    /* Day/night vision radius: 1200u separation visible by day, hidden at night. */
    init_env(&env, 2003u);
    clear_creeps(&env);
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    place_dir_hero(&env, 0.0f, 1200.0f, 1u);
    env.tick = 100; /* day */
    step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK((env.heroes[5].vis_mask & 1u) != 0u);
    env.tick = 10000; /* night (phase >= 9000) */
    step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK((env.heroes[5].vis_mask & 1u) == 0u);

    /* Tree line-of-sight blocking using a carved tree cell between both heroes. */
    D2MapData custom = *m;
    int cx = (int)floorf((32.0f + D2_MAP_HALF) / D2_NAV_CELL);
    int cy = (int)floorf((32.0f + D2_MAP_HALF) / D2_NAV_CELL);
    int cidx = cy * D2_NAV_SIZE + cx;
    custom.walk_grid[cidx] = 2u; /* tree */
    init_env(&env, 2004u);
    clear_creeps(&env);
    place_rad_hero(&env, 32.0f, -200.0f, 0.0f);
    place_dir_hero(&env, 32.0f, 200.0f, 1u);
    env.tick = 100;
    d2_sim_update_vis(&env, &custom);
    CHECK((env.heroes[5].vis_mask & 1u) == 0u);
    custom.walk_grid[cidx] = 1u; /* open lane */
    d2_sim_update_vis(&env, &custom);
    CHECK((env.heroes[5].vis_mask & 1u) != 0u);
}

static void test_uphill_miss_and_attack_mechanics(void) {
    D2EnvState env;
    init_env(&env, 3003u);
    clear_creeps(&env);
    clear_projectiles(&env);
    /* Direct launch distribution check: 25% uphill miss when attacker z < target z. */
    place_rad_hero(&env, 1000.0f, 1000.0f, D2_SIM_PI * 0.25f);
    place_dir_hero(&env, 1500.0f, 1500.0f, 1u);
    env.heroes[5].max_hp = 100000.0f;
    env.heroes[5].hp = 100000.0f;
    env.heroes[0].attack_target_kind = 1;
    env.heroes[0].attack_target_idx = 5;
    CHECK(env.heroes[0].z < env.heroes[5].z);
    int misses = 0;
    const int trials = 2000;
    for (int i = 0; i < trials; ++i) {
        clear_projectiles(&env);
        env.heroes[0].attack_cd = 0.0f;
        env.heroes[0].attack_windup = 0.0f;
        d2_sim_launch_hero_attack(&env, test_map(), 0);
        int found = 0;
        for (int p = 0; p < D2_MAX_PROJ; ++p) {
            if (env.projs[p].active) {
                if (env.projs[p].highground_miss) ++misses;
                found++;
            }
        }
        CHECK(found == 1);
        if (found != 1) break;
    }
    float ratio = (float)misses / (float)trials;
    CHECK(ratio > 0.20f && ratio < 0.30f);

    /* Same elevation: zero uphill misses. */
    env.heroes[5].x = 1200.0f;
    env.heroes[5].y = 1200.0f;
    env.heroes[5].z = d2_sim_map_z(test_map(), 1200.0f, 1200.0f);
    int equal_misses = 0;
    for (int i = 0; i < 500; ++i) {
        clear_projectiles(&env);
        env.heroes[0].attack_cd = 0.0f;
        d2_sim_launch_hero_attack(&env, test_map(), 0);
        for (int p = 0; p < D2_MAX_PROJ; ++p) {
            if (env.projs[p].active && env.projs[p].highground_miss) ++equal_misses;
        }
    }
    CHECK(equal_misses == 0);

    /* End-to-end attack windup 0.5s + projectile 1200u/s, damage = base + 2*souls. */
    init_env(&env, 3004u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    place_dir_hero(&env, 300.0f, 0.0f, 1u);
    env.heroes[5].max_hp = 5000.0f;
    env.heroes[5].hp = 5000.0f;
    env.heroes[0].souls = 5;
    step1(&env, mk_action(D2_CMD_ATTACK_HERO, 0, 0, 5), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK(env.heroes[0].attack_windup > 0.4f);
    /* Should not damage yet during windup. */
    CHECK_NEAR(env.heroes[5].hp, 5000.0f, 0.01f);
    int ticks = 0;
    while (env.heroes[5].hp >= 5000.0f - 0.01f && ticks < 120) {
        step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
              NULL, NULL, NULL);
        ++ticks;
    }
    CHECK(ticks >= 20 && ticks <= 40);
    CHECK_NEAR(env.heroes[5].hp, 5000.0f - (42.0f + 2.0f * 5.0f), 0.01f);

    /* STOP cancels attack windup cleanly: no projectile, no damage. */
    init_env(&env, 3005u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    place_dir_hero(&env, 300.0f, 0.0f, 1u);
    env.heroes[5].max_hp = 5000.0f;
    env.heroes[5].hp = 5000.0f;
    step1(&env, mk_action(D2_CMD_ATTACK_HERO, 0, 0, 5), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK(env.heroes[0].attack_windup > 0.2f);
    step1(&env, mk_action(D2_CMD_STOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK(env.heroes[0].attack_windup == 0.0f);
    int active_proj = 0;
    for (int p = 0; p < D2_MAX_PROJ; ++p) if (env.projs[p].active) ++active_proj;
    CHECK(active_proj == 0);
    for (int i = 0; i < 80; ++i) {
        step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
              NULL, NULL, NULL);
    }
    CHECK_NEAR(env.heroes[5].hp, 5000.0f, 0.01f);
}

static void cast_and_settle(D2EnvState *env, int cmd, int ticks) {
    step1(env, mk_action(cmd, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0), NULL, NULL, NULL);
    step_repeat(env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0), ticks);
}

static void test_shadowraze_stacks_and_stop(void) {
    D2EnvState env;
    init_env(&env, 4004u);
    clear_creeps(&env);
    clear_projectiles(&env);
    const D2MapData *m = test_map();
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    place_dir_hero(&env, 450.0f, 0.0f, 1u);
    env.heroes[0].mp = 1000.0f;
    env.heroes[0].max_mp = 1000.0f;
    env.heroes[5].max_hp = 20000.0f;
    env.heroes[5].hp = 20000.0f;
    env.heroes[5].raze_stacks = 0;
    env.heroes[5].raze_stack_timer = 0.0f;

    /* Q: endpoint 200 along yaw=0; target at (450,0) is 250u from endpoint. */
    cast_and_settle(&env, D2_CMD_CAST_Q, 30);
    CHECK_NEAR(env.heroes[5].hp, 20000.0f - 90.0f, 0.05f);
    CHECK_NEAR(env.heroes[0].mp, 925.0f, 0.05f);
    CHECK(env.heroes[0].cd_q > 7.5f && env.heroes[0].cd_q <= 9.0f);
    CHECK(env.heroes[5].raze_stacks == 1);
    CHECK(env.heroes[5].raze_stack_timer > 6.0f && env.heroes[5].raze_stack_timer <= 7.0f);
    CHECK_NEAR(env.raze_fx_x[0], 200.0f, 1.0f);
    CHECK_NEAR(env.raze_fx_y[0], 0.0f, 1.0f);

    /* W: endpoint 450 (on target); base 90 + 50 * 1 existing stack = 140. */
    cast_and_settle(&env, D2_CMD_CAST_W, 30);
    CHECK_NEAR(env.heroes[5].hp, 20000.0f - 90.0f - 140.0f, 0.05f);
    CHECK(env.heroes[5].raze_stacks == 2);
    CHECK_NEAR(env.heroes[0].mp, 850.0f, 0.05f);

    /* E: endpoint 700; target at 450 is exactly 250u away; 90 + 50*2 = 190. */
    cast_and_settle(&env, D2_CMD_CAST_E, 30);
    CHECK_NEAR(env.heroes[5].hp, 20000.0f - 90.0f - 140.0f - 190.0f, 0.05f);
    CHECK(env.heroes[5].raze_stacks == 3);
    CHECK_NEAR(env.heroes[0].mp, 775.0f, 0.05f);
    CHECK_NEAR(env.raze_fx_x[0], 700.0f, 1.0f);

    /* Cooldown gating: immediate recast of Q is ignored. */
    float hp_before = env.heroes[5].hp;
    step1(&env, mk_action(D2_CMD_CAST_Q, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK(env.heroes[0].cast_windup == 0.0f);
    step_repeat(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0), 30);
    CHECK_NEAR(env.heroes[5].hp, hp_before, 0.01f);

    /* Stack debuff expires after 7 s. */
    env.heroes[0].x = -3000.0f;
    env.heroes[0].y = -3000.0f;
    env.heroes[5].x = 3000.0f;
    env.heroes[5].y = 3000.0f;
    step_repeat(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0), 240);
    CHECK(env.heroes[5].raze_stacks == 0);
    CHECK(env.heroes[5].raze_stack_timer == 0.0f);

    /* Level-scaled base damage: level 4 -> 300. */
    init_env(&env, 4005u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    place_dir_hero(&env, 450.0f, 0.0f, 1u);
    env.heroes[0].level = 4;
    env.heroes[0].mp = 500.0f;
    env.heroes[0].max_mp = 500.0f;
    env.heroes[5].max_hp = 5000.0f;
    env.heroes[5].hp = 5000.0f;
    cast_and_settle(&env, D2_CMD_CAST_Q, 30);
    CHECK_NEAR(env.heroes[5].hp, 5000.0f - 300.0f, 0.05f);

    /* STOP cancels cast windup (fake-raze): no mana, no cooldown, no damage. */
    env.heroes[0].cd_q = 0.0f;
    env.heroes[0].mp = 500.0f;
    env.heroes[5].raze_stacks = 0;
    env.heroes[5].hp = 5000.0f;
    step1(&env, mk_action(D2_CMD_CAST_Q, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK(env.heroes[0].cast_windup > 0.4f);
    CHECK(env.heroes[0].cast_ability == 1);
    step1(&env, mk_action(D2_CMD_STOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK(env.heroes[0].cast_windup == 0.0f);
    CHECK(env.heroes[0].cast_ability == 0);
    step_repeat(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0), 40);
    CHECK_NEAR(env.heroes[0].mp, 500.0f, 0.01f);
    CHECK_NEAR(env.heroes[0].cd_q, 0.0f, 0.01f);
    CHECK_NEAR(env.heroes[5].hp, 5000.0f, 0.01f);
    CHECK(env.heroes[5].raze_stacks == 0);
    CHECK((m->magic & 0xFFFFu) == 0x3244u);
}

static void test_requiem(void) {
    D2EnvState env;
    init_env(&env, 4100u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    place_dir_hero(&env, 400.0f, 0.0f, 1u);
    env.heroes[0].mp = 500.0f;
    env.heroes[0].max_mp = 500.0f;
    env.heroes[5].max_hp = 10000.0f;
    env.heroes[5].hp = 10000.0f;
    env.heroes[0].souls = 0;
    cast_and_settle(&env, D2_CMD_CAST_R, 60);
    float dmg0 = 10000.0f - env.heroes[5].hp;
    CHECK(dmg0 > 20.0f);
    CHECK_NEAR(env.heroes[0].mp, 350.0f, 0.05f);
    CHECK(env.heroes[0].cd_r > 100.0f);
    /* More souls -> proportionally more lines/damage. */
    init_env(&env, 4101u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    place_dir_hero(&env, 400.0f, 0.0f, 1u);
    env.heroes[0].mp = 500.0f;
    env.heroes[0].max_mp = 500.0f;
    env.heroes[5].max_hp = 10000.0f;
    env.heroes[5].hp = 10000.0f;
    env.heroes[0].souls = 10;
    cast_and_settle(&env, D2_CMD_CAST_R, 60);
    float dmg10 = 10000.0f - env.heroes[5].hp;
    CHECK(dmg10 > dmg0 * 3.0f);
}

static void test_creeps_cs_deny_souls(void) {
    D2EnvState env;
    const D2MapData *m = test_map();
    /* Wave spawn: 4 creeps per side at reset. */
    init_env(&env, 5001u);
    int alive = 0;
    for (int i = 0; i < D2_MAX_CREEPS; ++i) if (env.creeps[i].alive) ++alive;
    CHECK(alive == 8);
    CHECK(env.next_wave_tick == 900);
    clear_creeps(&env);
    env.next_wave_tick = 5;
    step_repeat(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0), 4);
    alive = 0;
    for (int i = 0; i < D2_MAX_CREEPS; ++i) if (env.creeps[i].alive) ++alive;
    CHECK(alive == 0);
    step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    alive = 0;
    for (int i = 0; i < D2_MAX_CREEPS; ++i) if (env.creeps[i].alive) ++alive;
    CHECK(alive == 8);
    CHECK(env.next_wave_tick == 905);

    /* Last-hit CS: +1 cs, +1 soul, +40 gold, +0.08 reward, full XP. */
    init_env(&env, 5002u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    place_dir_hero(&env, 5000.0f, 5000.0f, 1u);
    env.heroes[0].gold = 0.0f;
    env.heroes[0].cs = 0;
    env.heroes[0].souls = 0;
    env.heroes[0].xp = 0.0f;
    D2Creep *c = &env.creeps[0];
    d2_sim_zero(c, (unsigned long)sizeof(D2Creep));
    c->alive = 1u; c->team = 1u; c->x = 250.0f; c->y = 0.0f;
    c->z = d2_sim_map_z(m, 250.0f, 0.0f);
    c->max_hp = 550.0f; c->hp = 1.0f; c->dmg = 0.0f; c->armor = 2.0f;
    c->attack_range = 110.0f; c->aggro_hero = -1;
    step1(&env, mk_action(D2_CMD_ATTACK_CREEP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    float last_rew0 = 0.0f, last_rew1 = 0.0f;
    int ticks = 0;
    while (env.heroes[0].cs == 0 && ticks < 100) {
        step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
              &last_rew0, &last_rew1, NULL);
        ++ticks;
    }
    CHECK(env.heroes[0].cs == 1);
    CHECK(env.heroes[0].souls == 1);
    CHECK_NEAR(env.heroes[0].gold, 40.0f, 0.01f);
    CHECK_NEAR(env.heroes[0].xp, 35.0f, 0.01f);
    CHECK_NEAR(last_rew0, 0.08f, 1e-4f);
    CHECK_NEAR(last_rew1, -0.08f, 1e-4f);
    CHECK_NEAR(last_rew0 + last_rew1, 0.0f, 1e-6f);
    CHECK(c->alive == 0u);
    CHECK(ticks > 10 && ticks < 80);

    /* Deny: +1 deny, +1 soul, +0.06 reward, enemy gets 50% XP. */
    init_env(&env, 5003u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    place_dir_hero(&env, 400.0f, 0.0f, 1u);
    env.heroes[5].xp = 0.0f;
    env.heroes[5].level = 1;
    env.heroes[0].gold = 0.0f;
    env.heroes[0].cs = 0;
    env.heroes[0].denies = 0;
    env.heroes[0].souls = 0;
    c = &env.creeps[0];
    d2_sim_zero(c, (unsigned long)sizeof(D2Creep));
    c->alive = 1u; c->team = 0u; c->x = 250.0f; c->y = 0.0f;
    c->z = d2_sim_map_z(m, 250.0f, 0.0f);
    c->max_hp = 550.0f; c->hp = 30.0f; c->dmg = 0.0f;
    c->attack_range = 110.0f; c->aggro_hero = -1;
    step1(&env, mk_action(D2_CMD_ATTACK_CREEP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    last_rew0 = 0.0f; last_rew1 = 0.0f;
    ticks = 0;
    while (env.heroes[0].denies == 0 && ticks < 100) {
        step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
              &last_rew0, &last_rew1, NULL);
        ++ticks;
    }
    CHECK(env.heroes[0].denies == 1);
    CHECK(env.heroes[0].souls == 1);
    CHECK(env.heroes[0].cs == 0);
    CHECK_NEAR(env.heroes[0].gold, 0.0f, 0.01f);
    CHECK_NEAR(last_rew0, 0.06f, 1e-4f);
    CHECK_NEAR(last_rew1, -0.06f, 1e-4f);
    CHECK_NEAR(env.heroes[5].xp, 17.5f, 0.02f);

    /* Cannot deny an allied creep above 50% HP. */
    c->alive = 1u; c->hp = 400.0f;
    env.heroes[0].attack_target_kind = 0;
    env.heroes[0].attack_windup = 0.0f;
    env.heroes[0].attack_cd = 0.0f;
    step1(&env, mk_action(D2_CMD_ATTACK_CREEP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK(env.heroes[0].attack_target_kind == 0);
    step_repeat(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0), 60);
    CHECK(c->alive == 1u);
    CHECK(env.heroes[0].denies == 1);

    /* Soul cap 20 and halving on death. */
    env.heroes[0].souls = 20;
    c->alive = 1u; c->hp = 1.0f; c->dmg = 0.0f;
    env.heroes[0].attack_target_kind = 0;
    env.heroes[0].attack_windup = 0.0f;
    env.heroes[0].attack_cd = 0.0f;
    step1(&env, mk_action(D2_CMD_ATTACK_CREEP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    ticks = 0;
    while (c->alive && ticks < 100) {
        step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
              NULL, NULL, NULL);
        ++ticks;
    }
    CHECK(c->alive == 0u);
    CHECK(env.heroes[0].souls == 20);
    d2_sim_damage_hero(&env, 0, 1000.0f, 1, 5, 1, 1);
    CHECK(env.heroes[0].souls == 10);

    /* 500u creep aggro for 2.3s on right-clicking an enemy hero. */
    init_env(&env, 5004u);
    clear_creeps(&env);
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    place_dir_hero(&env, 300.0f, 0.0f, 1u);
    c = &env.creeps[0];
    d2_sim_zero(c, (unsigned long)sizeof(D2Creep));
    c->alive = 1u; c->team = 1u; c->x = 360.0f; c->y = 0.0f;
    c->z = d2_sim_map_z(m, 360.0f, 0.0f);
    c->max_hp = 550.0f; c->hp = 550.0f; c->dmg = 20.0f;
    c->attack_range = 110.0f; c->aggro_hero = -1; c->attack_cd = 0.0f;
    step1(&env, mk_action(D2_CMD_ATTACK_HERO, 0, 0, 5), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK(c->aggro_hero == 0);
    CHECK(c->aggro_timer > 2.2f && c->aggro_timer <= 2.3f + 0.001f);
    /* After 2.3s aggro expires and creep stops targeting the hero. */
    step_repeat(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0), 80);
    CHECK(c->aggro_timer == 0.0f);
    CHECK(c->aggro_hero == -1);
}

static void test_tower_and_win_conditions(void) {
    D2EnvState env;
    const D2MapData *m = test_map();

    /* Tower damage, reward, and targeting priority. */
    init_env(&env, 6001u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_rad_hero(&env, 2150.0f, 2150.0f, D2_SIM_PI * 0.25f);
    CHECK(env.towers[1].alive == 1u && env.towers[1].team == 1u);
    CHECK_NEAR(env.towers[1].max_hp, 1800.0f, 0.01f);
    CHECK_NEAR(env.towers[1].attack_range, 700.0f, 0.01f);
    CHECK_NEAR(env.towers[1].dmg, 90.0f, 0.01f);
    env.heroes[0].hp = env.heroes[0].max_hp;
    step1(&env, mk_action(D2_CMD_ATTACK_TOWER, 0, 0, 1), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    float rew0 = 0.0f, rew1 = 0.0f;
    int ticks = 0;
    while (env.towers[1].hp >= 1800.0f - 0.01f && ticks < 120) {
        step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
              &rew0, &rew1, NULL);
        ++ticks;
    }
    CHECK(ticks < 120);
    CHECK_NEAR(env.towers[1].hp, 1800.0f - 42.0f, 0.05f);
    CHECK_NEAR(rew0, 42.0f * 0.001f, 1e-4f);
    CHECK_NEAR(rew1, -42.0f * 0.001f, 1e-4f);
    CHECK(env.towers[1].target_kind == 1 && env.towers[1].target_idx == 0);
    /* Tower keeps shooting the diving hero. */
    step_repeat(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0), 60);
    CHECK(env.heroes[0].hp < 560.0f);

    /* Destroying enemy mid T1 ends the match with +5 / -5 reward. */
    init_env(&env, 6002u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_rad_hero(&env, 2150.0f, 2150.0f, D2_SIM_PI * 0.25f);
    env.towers[1].hp = 1.0f;
    step1(&env, mk_action(D2_CMD_ATTACK_TOWER, 0, 0, 1), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    ticks = 0;
    uint8_t done = 0u;
    while (env.winner < 0 && ticks < 150) {
        step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
              &rew0, &rew1, &done);
        ++ticks;
    }
    CHECK(env.winner == 0);
    CHECK(done == 1u);
    CHECK(env.towers[1].alive == 0u);
    CHECK_NEAR(rew0, 5.0f + 0.001f, 1e-3f);
    CHECK_NEAR(rew1, -5.0f - 0.001f, 1e-3f);
    CHECK_NEAR(rew0 + rew1, 0.0f, 1e-5f);
    /* Stepping a finished env returns done=1 and zero reward. */
    step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          &rew0, &rew1, &done);
    CHECK(done == 1u);
    CHECK(rew0 == 0.0f && rew1 == 0.0f);

    /* Two hero kills end the match; kill/death rewards are +1.5 / -1.5. */
    init_env(&env, 6003u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    place_dir_hero(&env, 300.0f, 0.0f, 1u);
    env.heroes[5].max_hp = 560.0f;
    env.heroes[5].hp = 10.0f;
    env.heroes[5].souls = 20;
    step1(&env, mk_action(D2_CMD_ATTACK_HERO, 0, 0, 5), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    ticks = 0;
    rew0 = 0.0f; rew1 = 0.0f;
    while (env.heroes[5].alive && ticks < 120) {
        step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
              &rew0, &rew1, NULL);
        ++ticks;
    }
    CHECK(env.heroes[5].alive == 0u);
    CHECK(env.heroes[0].kills == 1);
    CHECK(env.heroes[5].deaths == 1);
    CHECK(env.heroes[5].souls == 10);
    CHECK(env.heroes[5].respawn_timer > 0.0f);
    CHECK(env.winner < 0);
    CHECK_NEAR(rew0, 1.5f + 10.0f * 0.0005f, 1e-4f);
    CHECK_NEAR(rew1, -(1.5f + 10.0f * 0.0005f), 1e-4f);
    /* Second kill -> win. */
    env.heroes[5].alive = 1u;
    env.heroes[5].hp = 10.0f;
    env.heroes[5].x = 300.0f;
    env.heroes[5].y = 0.0f;
    env.heroes[5].z = d2_sim_map_z(m, 300.0f, 0.0f);
    env.heroes[5].respawn_timer = 0.0f;
    env.heroes[0].attack_cd = 0.0f;
    env.heroes[0].attack_windup = 0.0f;
    env.heroes[0].attack_target_kind = 0;
    step1(&env, mk_action(D2_CMD_ATTACK_HERO, 0, 0, 5), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    ticks = 0;
    done = 0u;
    while (env.winner < 0 && ticks < 200) {
        step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
              &rew0, &rew1, &done);
        ++ticks;
    }
    CHECK(env.heroes[0].kills == 2);
    CHECK(env.winner == 0);
    CHECK(done == 1u);
    CHECK_NEAR(rew0, 6.5f + 10.0f * 0.0005f, 1e-3f);
    CHECK_NEAR(rew1, -(6.5f + 10.0f * 0.0005f), 1e-3f);
    CHECK_NEAR(rew0 + rew1, 0.0f, 1e-5f);

    /* 15-minute tiebreaker: net worth + CS decides. */
    init_env(&env, 6004u);
    clear_creeps(&env);
    place_rad_hero(&env, -1800.0f, -1800.0f, 0.0f);
    place_dir_hero(&env, 1800.0f, 1800.0f, 1u);
    env.tick = D2_SIM_TICK_MATCH_END - 1;
    env.game_time = (float)env.tick * D2_DT;
    env.next_wave_tick = 1000000;
    env.heroes[0].gold = 900.0f;
    env.heroes[5].gold = 100.0f;
    step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          &rew0, &rew1, &done);
    CHECK(env.winner == 0);
    CHECK(done == 1u);
    CHECK_NEAR(rew0, 5.0f, 1e-4f);
    CHECK_NEAR(rew1, -5.0f, 1e-4f);
}

static void test_items_and_runes(void) {
    D2EnvState env;
    const D2MapData *m = test_map();
    init_env(&env, 7001u);
    clear_creeps(&env);
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    env.heroes[0].max_mp = 320.0f;
    env.heroes[0].mp = 100.0f;
    env.heroes[0].items[1] = 2;
    step1(&env, mk_action(D2_CMD_USE_ITEM, 0, 0, 1), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK_NEAR(env.heroes[0].mp, 200.0f, 0.01f);
    CHECK(env.heroes[0].items[1] == 1);
    env.heroes[0].hp = 200.0f;
    env.heroes[0].items[0] = 1;
    step1(&env, mk_action(D2_CMD_USE_ITEM, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK(env.heroes[0].items[0] == 0);
    CHECK(env.heroes[0].salve_timer > 7.0f);
    step_repeat(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0), 30);
    CHECK(env.heroes[0].hp > 240.0f);
    env.heroes[0].gold = 600.0f;
    step1(&env, mk_action(D2_CMD_BUY_ITEM, 0, 0, 4), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK_NEAR(env.heroes[0].gold, 100.0f, 0.01f);
    CHECK(env.heroes[0].items[4] == 1);
    step1(&env, mk_action(D2_CMD_BUY_ITEM, 0, 0, 5), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK_NEAR(env.heroes[0].gold, 100.0f, 0.01f); /* insufficient gold */
    CHECK(env.heroes[0].items[5] == 0);
    env.heroes[0].gold = 1000.0f;
    step1(&env, mk_action(D2_CMD_BUY_ITEM, 0, 0, 5), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK(env.heroes[0].items[5] == 3);
    CHECK_NEAR(env.heroes[0].gold, 325.0f, 0.01f);
    float obs[2 * D2_OBS_DIM];
    d2_sim_build_obs(&env, m, obs);
    CHECK_NEAR(obs[6], (315.0f + 45.0f) / 400.0f, 1e-4f);

    /* Rune spawn at 2:00 at top (Water) and pickup restores HP/MP. */
    init_env(&env, 7002u);
    clear_creeps(&env);
    place_rad_hero(&env, m->rune_top_x, m->rune_top_y, 0.0f);
    env.heroes[0].hp = 100.0f;
    env.heroes[0].mp = 10.0f;
    env.tick = D2_SIM_TICK_PER_RUNE - 1;
    env.game_time = (float)env.tick * D2_DT;
    env.next_wave_tick = 1000000;
    step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK_NEAR(env.heroes[0].hp, 100.0f + 0.5f * 560.0f, 0.1f);
    CHECK_NEAR(env.heroes[0].mp, 10.0f + 0.5f * 320.0f, 0.1f);
    int active = 0;
    for (int i = 0; i < D2_MAX_RUNES; ++i) if (env.runes[i].active) ++active;
    CHECK(active == 0); /* picked up immediately */
    /* Next spawn 4:00 at bottom is a Power rune (type 2). */
    env.heroes[0].x = 0.0f;
    env.heroes[0].y = 0.0f;
    env.tick = 2 * D2_SIM_TICK_PER_RUNE - 1;
    step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    active = 0;
    int type = 0;
    float rx = 0.0f, ry = 0.0f;
    for (int i = 0; i < D2_MAX_RUNES; ++i) {
        if (env.runes[i].active) {
            ++active;
            type = (int)env.runes[i].rune_type;
            rx = env.runes[i].x;
            ry = env.runes[i].y;
        }
    }
    CHECK(active == 1);
    CHECK(type == 2);
    CHECK_NEAR(rx, m->rune_bot_x, 0.01f);
    CHECK_NEAR(ry, m->rune_bot_y, 0.01f);
}

static void test_batches_and_5v5(void) {
    D2Batch *b1 = d2_create_batch(1, D2_MODE_1V1_SF, test_map(), 991u);
    D2Batch *b64 = d2_create_batch(64, D2_MODE_1V1_SF, test_map(), 991u);
    CHECK(b1 != NULL && b64 != NULL);
    if (b1 && b64) {
        CHECK(d2_batch_is_cuda(b1) == 0);
        CHECK(d2_batch_num_envs(b64) == 64);
        CHECK(d2_batch_agents_per_env(b64) == 2);
        CHECK(d2_get_obs_ptr(b64) != NULL && d2_get_rew_ptr(b64) != NULL && d2_get_done_ptr(b64) != NULL);
        CHECK(d2_get_env_ptr(b64, 64) == NULL);
        float *obs1 = d2_get_obs_ptr(b1);
        float *obs64 = d2_get_obs_ptr(b64);
        CHECK(memcmp(obs1, obs64, (size_t)2 * D2_OBS_DIM * sizeof(float)) == 0);
        D2Action acts[64 * 2];
        for (int e = 0; e < 64; ++e) {
            acts[e * 2 + 0] = mk_action(D2_CMD_MOVE, -100.0f + (float)e, 300.0f, 0);
            acts[e * 2 + 1] = mk_action(D2_CMD_CAST_W, 0.0f, 0.0f, 0);
        }
        D2Action a1[2];
        a1[0] = acts[0];
        a1[1] = acts[1];
        for (int step = 0; step < 20; ++step) {
            d2_step_batch(b64, acts, 4);
            d2_step_batch(b1, a1, 4);
        }
        CHECK(memcmp(d2_get_obs_ptr(b1), d2_get_obs_ptr(b64),
                     (size_t)2 * D2_OBS_DIM * sizeof(float)) == 0);
        float *obs = d2_get_obs_ptr(b64);
        float *rew = d2_get_rew_ptr(b64);
        uint8_t *done = d2_get_done_ptr(b64);
        CHECK(obs_all_finite(obs, 64 * 2 * D2_OBS_DIM));
        for (int e = 0; e < 64; ++e) {
            CHECK(rew[e * 2] == rew[e * 2] && rew[e * 2 + 1] == rew[e * 2 + 1]);
            CHECK(fabsf(rew[e * 2] + rew[e * 2 + 1]) < 1e-4f);
            CHECK(done[e] <= 1u);
        }
    }
    if (b1) d2_destroy_batch(b1);
    if (b64) d2_destroy_batch(b64);

    /* 5v5 mode: 10 agents per env, all obs finite, team rewards zero-sum. */
    D2Batch *b5 = d2_create_batch(2, D2_MODE_5V5, test_map(), 1212u);
    CHECK(b5 != NULL);
    if (b5) {
        CHECK(d2_batch_agents_per_env(b5) == 10);
        D2Action acts5[2 * 10];
        for (int i = 0; i < 20; ++i) acts5[i] = mk_action(D2_CMD_NOOP, 0, 0, 0);
        acts5[0] = mk_action(D2_CMD_MOVE, 0.0f, 0.0f, 0);
        acts5[10] = mk_action(D2_CMD_MOVE, 0.0f, 0.0f, 0);
        for (int step = 0; step < 30; ++step) {
            d2_step_batch(b5, acts5, 4);
            float *rew = d2_get_rew_ptr(b5);
            CHECK(fabsf(rew[0] + rew[5]) < 1e-5f);
            CHECK(fabsf(rew[10] + rew[15]) < 1e-5f);
            for (int a = 1; a < 5; ++a) CHECK(fabsf(rew[a] - rew[0]) < 1e-6f);
            for (int a = 6; a < 10; ++a) CHECK(fabsf(rew[a] - rew[5]) < 1e-6f);
        }
        CHECK(obs_all_finite(d2_get_obs_ptr(b5), 2 * 10 * D2_OBS_DIM));
        D2EnvState *e5 = d2_get_env_ptr(b5, 0);
        CHECK(e5->mode == D2_MODE_5V5);
        CHECK(e5->num_heroes == 10);
        for (int i = 0; i < D2_MAX_HEROES; ++i) CHECK(e5->heroes[i].max_hp > 0.0f);
        d2_destroy_batch(b5);
    }
}

static void test_obs_finiteness_and_fow_masking(void) {
    D2EnvState env;
    init_env(&env, 8001u);
    D2Action acts[2];
    float obs[2 * D2_OBS_DIM];
    float rew[2];
    uint8_t done = 0u;
    for (int step = 0; step < 400; ++step) {
        acts[0] = mk_action(D2_CMD_NOOP, 0, 0, 0);
        acts[1] = mk_action(D2_CMD_NOOP, 0, 0, 0);
        if (step % 23 == 0) acts[0] = mk_action(D2_CMD_MOVE, 0.0f, 0.0f, 0);
        if (step % 17 == 3) acts[0] = mk_action(D2_CMD_MOVE, 1500.0f, -500.0f, 0);
        if (step % 31 == 5) acts[0] = mk_action(D2_CMD_CAST_Q, 0, 0, 0);
        if (step % 37 == 7) acts[0] = mk_action(D2_CMD_ATTACK_HERO, 0, 0, 5);
        if (step % 19 == 2) acts[1] = mk_action(D2_CMD_MOVE, -900.0f, 1300.0f, 0);
        if (step % 29 == 4) acts[1] = mk_action(D2_CMD_CAST_E, 0, 0, 0);
        if (step % 41 == 6) acts[1] = mk_action(D2_CMD_ATTACK_CREEP, 0, 0, 0);
        if (step % 53 == 8) acts[0] = mk_action(D2_CMD_USE_ITEM, 0, 0, 1);
        if (step % 61 == 9) acts[1] = mk_action(D2_CMD_BUY_ITEM, 0, 0, 0);
        if (step % 47 == 11) acts[0] = mk_action(D2_CMD_STOP, 0, 0, 0);
        d2_sim_step_env(&env, test_map(), acts, D2_ACTION_REPEAT, obs, rew, &done);
        CHECK_NEAR(rew[0] + rew[1], 0.0f, 1e-4f);
        if (!obs_all_finite(obs, 2 * D2_OBS_DIM) ||
            !(rew[0] == rew[0]) || !(rew[1] == rew[1]) || done > 1u) {
            CHECK(0);
            break;
        }
    }
    CHECK(1);
    /* FoW strict masking: hidden enemy hero block must be all zeros. */
    D2EnvState env2;
    init_env(&env2, 8002u);
    clear_creeps(&env2);
    place_rad_hero(&env2, 1050.0f, 1050.0f, 0.0f);
    place_dir_hero(&env2, 2150.0f, 2150.0f, 1u);
    step1(&env2, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    d2_sim_build_obs(&env2, test_map(), obs);
    int nonzero = 0;
    for (int k = 24; k < 44; ++k) if (obs[k] != 0.0f) ++nonzero;
    CHECK(nonzero == 0);
}

int main(void) {
    test_map_and_transfer();
    test_determinism();
    test_movement_and_turn();
    test_fow_and_elevation();
    test_uphill_miss_and_attack_mechanics();
    test_shadowraze_stacks_and_stop();
    test_requiem();
    test_creeps_cs_deny_souls();
    test_tower_and_win_conditions();
    test_items_and_runes();
    test_batches_and_5v5();
    test_obs_finiteness_and_fow_masking();
    printf("\n%d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
