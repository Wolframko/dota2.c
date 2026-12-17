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
    float rew[D2_MAX_HEROES];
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
    float rew[D2_MAX_HEROES];
    uint8_t dn = 0u;
    d2_sim_step_env(env, test_map(), acts, repeat, obs, rew, &dn);
}

static void init_env(D2EnvState *env, uint32_t seed) {
    memset(env, 0, sizeof(*env));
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
    h->max_hp = 580.0f;
    h->max_mp = 267.0f;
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
    h->max_hp = 580.0f;
    h->max_mp = 267.0f;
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
    place_rad_hero(&env, -1800.0f, -1800.0f, 0.5f * D2_SIM_PI);
    clear_projectiles(&env);
    /* Point straight down (-y) from facing straight up (+y): delta = pi (180° > 115° move cone). */
    float x0 = env.heroes[0].x, y0 = env.heroes[0].y, yaw0 = env.heroes[0].yaw;
    step1(&env, mk_action(D2_CMD_MOVE, x0, y0 - 500.0f, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    float yaw1 = env.heroes[0].yaw;
    float max_turn = 0.28f + 0.1667f * D2_SIM_TURN_RATE_RAD_PER_003;
    float turned = fabsf(d2_sim_wrap_pi(yaw1 - yaw0));
    CHECK(turned > 0.35f);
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
    CHECK(ticks >= 12 && ticks <= 40);
    /* 7.42 roll = 16..22 + floor(AGI)=25, + 1.0/soul * 5 = 46..52 raw;
     * lvl-1 target armor 25/6 gives exact 0.8 physical multiplier. */
    float hp_loss = 5000.0f - env.heroes[5].hp;
    CHECK(hp_loss >= 46.0f * 0.8f - 0.05f && hp_loss <= 52.0f * 0.8f + 0.05f);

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

    const float magic_mult = 1.0f - 0.27f; /* lvl-1 target SF MR = 27% */
    /* Q: endpoint 200 along yaw=0; target at (450,0) is 250u from endpoint (includes 7.42 passive regen). */
    cast_and_settle(&env, D2_CMD_CAST_Q, 30);
    CHECK_NEAR(env.heroes[5].hp, 20000.0f - 85.0f * magic_mult, 2.0f);
    CHECK_NEAR(env.heroes[0].mp, 925.0f, 1.0f);
    CHECK(env.heroes[0].cd_q > 7.5f && env.heroes[0].cd_q <= 9.0f);
    CHECK(env.heroes[5].raze_stacks == 1);
    CHECK(env.heroes[5].raze_stack_timer > 5.0f && env.heroes[5].raze_stack_timer <= 6.0f);
    CHECK_NEAR(env.raze_fx_x[0], 200.0f, 1.0f);
    CHECK_NEAR(env.raze_fx_y[0], 0.0f, 1.0f);

    /* W: endpoint 450 (on target); base 85 + 20 * 1 existing stack = 105. */
    cast_and_settle(&env, D2_CMD_CAST_W, 30);
    CHECK_NEAR(env.heroes[5].hp, 20000.0f - (85.0f + 105.0f) * magic_mult, 5.0f);
    CHECK(env.heroes[5].raze_stacks == 2);
    CHECK_NEAR(env.heroes[0].mp, 850.0f, 2.5f);

    /* E: endpoint 700; target at 450 is exactly 250u away; 85 + 20*2 = 125. */
    cast_and_settle(&env, D2_CMD_CAST_E, 30);
    CHECK_NEAR(env.heroes[5].hp, 20000.0f - (85.0f + 105.0f + 125.0f) * magic_mult, 8.0f);
    CHECK(env.heroes[5].raze_stacks == 3);
    CHECK_NEAR(env.heroes[0].mp, 775.0f, 4.0f);
    CHECK_NEAR(env.raze_fx_x[0], 700.0f, 1.0f);

    /* Cooldown gating: immediate recast of Q is ignored (HP only ticks up from passive regen). */
    float hp_before = env.heroes[5].hp;
    step1(&env, mk_action(D2_CMD_CAST_Q, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK(env.heroes[0].cast_windup == 0.0f);
    step_repeat(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0), 30);
    CHECK(env.heroes[5].hp >= hp_before && env.heroes[5].hp < hp_before + 5.0f);

    /* Stack debuff expires after 6 s. */
    env.heroes[0].x = -3000.0f;
    env.heroes[0].y = -3000.0f;
    env.heroes[5].x = 3000.0f;
    env.heroes[5].y = 3000.0f;
    step_repeat(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0), 240);
    CHECK(env.heroes[5].raze_stacks == 0);
    CHECK(env.heroes[5].raze_stack_timer == 0.0f);

    /* Level-scaled base damage: level 4 -> raze rank 2 base 150. */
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
    CHECK_NEAR(env.heroes[5].hp, 5000.0f - 150.0f * magic_mult, 2.0f);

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
    env.heroes[0].level = 6; /* Requiem rank 1 unlocks at lvl 6 */
    env.heroes[0].mp = 500.0f;
    env.heroes[0].max_mp = 500.0f;
    env.heroes[5].max_hp = 10000.0f;
    env.heroes[5].hp = 10000.0f;
    env.heroes[0].souls = 0;
    step1(&env, mk_action(D2_CMD_CAST_R, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK(env.heroes[0].cast_windup > 0.0f);
    CHECK(env.heroes[0].cast_ability == 4);
    float cd_on_resolve = -1.0f;
    for (int i = 0; i < 120 && env.heroes[0].cast_ability != 0; ++i) {
        step1(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
              NULL, NULL, NULL);
        if (env.heroes[0].cast_ability == 0) cd_on_resolve = env.heroes[0].cd_r;
    }
    CHECK(env.heroes[0].cast_ability == 0);
    /* lvl 6 Requiem: exact 120 s cooldown and 150 mana even with 0 souls. */
    CHECK_NEAR(cd_on_resolve, 120.0f, 1e-3f);
    CHECK_NEAR(env.heroes[0].mp, 350.0f, 0.05f);
    step_repeat(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0), 60);
    float dmg0 = 10000.0f - env.heroes[5].hp;
    CHECK_NEAR(dmg0, 80.0f * (1.0f - 0.27f), 5.0f); /* 1 line * 80 dmg * (1-27% MR) minus 2s passive regen */
    CHECK(env.heroes[0].cd_r > 100.0f);
    /* More souls -> proportionally more lines/damage. */
    init_env(&env, 4101u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    place_dir_hero(&env, 400.0f, 0.0f, 1u);
    env.heroes[0].level = 6;
    env.heroes[0].mp = 500.0f;
    env.heroes[0].max_mp = 500.0f;
    env.heroes[5].max_hp = 10000.0f;
    env.heroes[5].hp = 10000.0f;
    env.heroes[0].souls = 10;
    cast_and_settle(&env, D2_CMD_CAST_R, 60);
    float dmg10 = 10000.0f - env.heroes[5].hp;
    CHECK_NEAR(dmg10, 11.0f * 80.0f * (1.0f - 0.27f), 2.0f);
    CHECK(dmg10 > dmg0 * 3.0f);
    /* Requiem stays locked below level 6: no mana, cast, or cooldown. */
    init_env(&env, 4102u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    env.heroes[0].level = 5;
    env.heroes[0].mp = 500.0f;
    env.heroes[0].max_mp = 500.0f;
    step1(&env, mk_action(D2_CMD_CAST_R, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK(env.heroes[0].cast_windup == 0.0f && env.heroes[0].cast_ability == 0);
    CHECK_NEAR(env.heroes[0].mp, 500.0f, 1e-4f);
    CHECK_NEAR(env.heroes[0].cd_r, 0.0f, 1e-4f);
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
    CHECK(env.heroes[0].souls == 14); /* lose 30% of 20 on death */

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
    /* Tower armor 10 -> 0.625 physical multiplier; lvl-1 roll 41..47. */
    float tower_dealt = 1800.0f - env.towers[1].hp;
    CHECK(tower_dealt >= 41.0f * 0.625f - 0.05f && tower_dealt <= 47.0f * 0.625f + 0.05f);
    CHECK_NEAR(rew0, tower_dealt * 0.001f, 1e-4f);
    CHECK_NEAR(rew1, -tower_dealt * 0.001f, 1e-4f);
    CHECK(env.towers[1].target_kind == 1 && env.towers[1].target_idx == 0);
    /* Tower keeps shooting the diving hero. */
    step_repeat(&env, mk_action(D2_CMD_NOOP, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0), 60);
    CHECK(env.heroes[0].hp < 580.0f);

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
    env.heroes[5].max_hp = 580.0f;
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
    CHECK(env.heroes[5].souls == 14);
    CHECK(env.heroes[0].souls == 4); /* Necromastery +4 souls per hero kill */
    CHECK(env.heroes[5].respawn_timer > 0.0f);
    CHECK(env.winner < 0);
    CHECK_NEAR(rew0, 1.5f + 10.0f * 0.0005f, 2e-3f);
    CHECK_NEAR(rew1, -(1.5f + 10.0f * 0.0005f), 2e-3f);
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
    CHECK_NEAR(env.heroes[0].mp, 200.0f, 0.1f);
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
    CHECK_NEAR(obs[6], (305.0f + 45.0f) / 400.0f, 1e-4f);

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
    CHECK_NEAR(env.heroes[0].hp, 100.0f + 0.5f * 580.0f, 0.1f);
    CHECK_NEAR(env.heroes[0].mp, 10.0f + 0.5f * 267.0f, 0.1f);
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

static void init_env5(D2EnvState *env, const int32_t lineup[D2_MAX_HEROES], uint32_t seed) {
    memset(env, 0, sizeof(*env));
    if (lineup) {
        for (int k = 0; k < D2_MAX_HEROES; ++k) env->lineup[k] = lineup[k];
    }
    d2_sim_reset_env(env, test_map(), D2_MODE_5V5, seed);
}

static void step5_noop(D2EnvState *env, int ticks) {
    for (int i = 0; i < ticks; ++i) {
        d2_sim_step_env(env, test_map(), NULL, 1, NULL, NULL, NULL);
    }
}

static void cast5_once(D2EnvState *env, int slot, int cmd, float tx, float ty, int tidx, int ticks) {
    D2Action acts[D2_MAX_HEROES];
    for (int i = 0; i < D2_MAX_HEROES; ++i) acts[i] = mk_action(D2_CMD_NOOP, 0.0f, 0.0f, 0);
    acts[slot] = mk_action(cmd, tx, ty, tidx);
    d2_sim_step_env(env, test_map(), acts, 1, NULL, NULL, NULL);
    step5_noop(env, ticks);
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
    h->buyback_cd = 0.0f;
    h->has_aegis = 0u;
    h->raze_stacks = 0;
    h->raze_stack_timer = 0.0f;
    h->respawn_timer = 0.0f;
}

static int finite_val(float v) {
    return (v == v) && (v <= 1.0e30f) && (v >= -1.0e30f);
}

static void test_all_127_heroes_742_spawn(void) {
    const D2MapData *m = test_map();
    int universal = 0;
    for (int idx = 0; idx < D2_ALL_HEROES_742_COUNT; ++idx) {
        const D2HeroBase742 *b = &D2_ALL_HEROES_742[idx];
        D2EnvState env;
        memset(&env, 0, sizeof(env));
        env.lineup[0] = b->hero_id;
        d2_sim_reset_env(&env, m, D2_MODE_1V1_SF, 9000u + (uint32_t)idx);
        const D2Hero *h = &env.heroes[0];
        CHECK(h->hero_id == b->hero_id);
        CHECK(env.heroes[5].hero_id == 11);
        CHECK(env.lineup[0] == b->hero_id);
        CHECK(finite_val(h->max_hp) && finite_val(h->max_mp) && finite_val(h->armor));
        CHECK(finite_val(h->base_dmg) && finite_val(h->magic_resist) && finite_val(h->move_speed));
        CHECK(finite_val(h->bat) && finite_val(h->attack_point) && finite_val(h->turn_rate));
        const D2HeroInnate742 *inn = d2_find_innate_742(b->hero_id);
        uint16_t iflags = inn ? inn->flags : 0u;
        double s_d = (double)b->base_str;
        double a_d = (double)b->base_agi + (inn ? (double)inn->pct_agi_bonus * (double)b->base_agi : 0.0);
        double i_d = (iflags & D2_INNATE_ZERO_INT) ? 0.0 : (double)b->base_int;
        float exp_hp = (float)((double)b->base_hp + 20.0 * floor(s_d + 1e-6));
        float exp_mp = (iflags & D2_INNATE_NO_MANA) ? 0.0f
                     : (iflags & D2_INNATE_STR_TO_MANA) ? (float)((double)b->base_mp + 6.0 * floor(s_d + 1e-6))
                                                        : (float)((double)b->base_mp + 12.0 * floor(i_d + 1e-6));
        float exp_armor = (float)((double)b->base_armor
                        + (a_d / 6.0) * (1.0 + (inn ? (double)inn->armor_from_agi_pct : 0.0))
                        + (inn ? (double)inn->flat_armor : 0.0));
        float exp_mr = (float)(((double)b->base_mr + 0.125 * i_d) / 100.0);
        float exp_ms = (float)((double)b->move_speed * (1.0 + (inn ? (double)inn->pct_ms_base : 0.0))
                     + (inn ? ((double)inn->flat_ms + (double)inn->ms_per_agi * a_d + (double)inn->ms_from_str_pct * s_d) : 0.0)
                     + ((inn && inn->int_per_ms > 0.0f) ? ceil(i_d / (double)inn->int_per_ms - 1e-9) : 0.0));
        float exp_rng = (float)((double)b->attack_range
                      + (inn ? ((double)inn->flat_range + (double)inn->range_per_agi * a_d) : 0.0));
        double sum_f = floor((double)((float)s_d + (float)a_d + (float)i_d));
        double attr_dmg = 0.0;
        if (b->primary_attr == 0u) attr_dmg = floor(s_d + 1e-9);
        else if (b->primary_attr == 1u) attr_dmg = floor(a_d + 1e-9);
        else if (b->primary_attr == 2u) attr_dmg = floor(i_d + 1e-9);
        else {
            ++universal;
            attr_dmg = floor(0.45 * (1.0 + (inn ? (double)inn->attr_dmg_pct_bonus : 0.0)) * sum_f + 1e-9);
        }
        double dmin = (double)b->base_dmg_min + attr_dmg + (inn ? (double)inn->flat_dmg : 0.0);
        double dmax = (double)b->base_dmg_max + attr_dmg + (inn ? (double)inn->flat_dmg : 0.0);
        if (inn && inn->base_dmg_agi_pct != 0.0f) {
            double add = ceil(a_d * (double)inn->base_dmg_agi_pct - 1e-9);
            double swap = ceil(((double)b->base_dmg_min + a_d + add + 0.5 * ((double)b->base_dmg_max - (double)b->base_dmg_min)) * (double)inn->base_dmg_swap_pct - 1e-9);
            dmin += add + swap; dmax += add + swap;
        }
        double raw = 0.5 * (dmin + dmax);
        if (inn) {
            if (inn->pct_dmg_mult != 0.0f) raw *= (1.0 + (double)inn->pct_dmg_mult);
            if (inn->dmg_per_str_base != 0.0f) raw += floor(s_d * (double)inn->dmg_per_str_base + 1e-9);
            if (inn->dmg_per_hp_pct != 0.0f) raw += (double)exp_hp * (double)inn->dmg_per_hp_pct;
        }
        float exp_dmg = (inn && inn->dmg_round == 1u) ? (float)ceil(raw - 1e-9) : (float)floor(raw + 1e-9);
        CHECK_NEAR(h->max_hp, exp_hp, 1e-3f);
        CHECK_NEAR(h->max_mp, exp_mp, 1e-3f);
        CHECK_NEAR(h->armor, exp_armor, 1e-4f);
        CHECK_NEAR(h->magic_resist, exp_mr, 1e-5f);
        CHECK_NEAR(h->base_dmg, exp_dmg, 1e-3f);
        CHECK_NEAR(h->move_speed, exp_ms, 1e-3f);
        CHECK_NEAR(h->attack_range, exp_rng, 1e-3f);
        CHECK_NEAR(h->bat, b->bat, 1e-4f);
        CHECK_NEAR(h->attack_point, b->attack_point, 1e-4f);
        CHECK_NEAR(h->turn_rate, b->turn_rate, 1e-4f);
        if (b->hero_id == 11) CHECK_NEAR(h->proj_speed, 3000.0f, 1e-3f);
        else CHECK_NEAR(h->proj_speed, b->proj_speed, 1e-4f);

        d2_sim_hero_apply_level(&env.heroes[0], 15);
        int b15 = (iflags & D2_INNATE_NO_BONUS_ATTR_LVLS) ? 0 : 2;
        double str15 = (double)b->base_str + 14.0 * (double)b->str_gain + (double)b15;
        double int15 = (iflags & D2_INNATE_ZERO_INT) ? 0.0 : ((double)b->base_int + 14.0 * (double)b->int_gain + (double)b15);
        float exp_hp15 = (float)((double)b->base_hp + 20.0 * floor(str15 + 1e-6)
                       + (inn ? (double)inn->hp_per_even_lvl * 7.0 : 0.0));
        float exp_mp15 = (iflags & D2_INNATE_NO_MANA) ? 0.0f
                       : (iflags & D2_INNATE_STR_TO_MANA) ? (float)((double)b->base_mp + 6.0 * floor(str15 + 1e-6))
                                                          : (float)((double)b->base_mp + 12.0 * floor(int15 + 1e-6));
        CHECK_NEAR(env.heroes[0].max_hp, exp_hp15, 1e-2f);
        CHECK_NEAR(env.heroes[0].max_mp, exp_mp15, 1e-2f);
        CHECK_NEAR(env.heroes[0].magic_resist, (float)(((double)b->base_mr + 0.125 * int15) / 100.0), 1e-5f);
        CHECK(env.heroes[0].base_dmg > 10.0f && env.heroes[0].base_dmg < 400.0f);
    }
    CHECK(universal > 0);

    /* Lineup survives repeated resets and drives both 1v1 slots. */
    D2EnvState env;
    memset(&env, 0, sizeof(env));
    env.lineup[0] = 39;
    env.lineup[5] = 5;
    d2_sim_reset_env(&env, m, D2_MODE_1V1_SF, 9100u);
    CHECK(env.heroes[0].hero_id == 39 && env.heroes[5].hero_id == 5);
    d2_sim_reset_env(&env, m, D2_MODE_1V1_SF, 9100u);
    CHECK(env.heroes[0].hero_id == 39 && env.heroes[5].hero_id == 5);
    CHECK(env.lineup[0] == 39 && env.lineup[5] == 5);
}

static void test_5v5_3lanes_towers_ancient(void) {
    const D2MapData *m = test_map();
    D2EnvState env;
    init_env5(&env, NULL, 111u);
    CHECK(env.mode == D2_MODE_5V5);
    CHECK(env.num_heroes == 10);
    CHECK(env.num_towers == 24);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        CHECK(env.heroes[i].hero_id == D2_DEFAULT_5V5_LINEUP[i]);
    }
    const int exp_lane[10] = { 2, 1, 0, 2, 0, 0, 1, 2, 0, 2 };
    for (int i = 0; i < D2_MAX_HEROES; ++i) CHECK(env.heroes[i].lane == (uint8_t)exp_lane[i]);

    for (int team = 0; team < 2; ++team) {
        int base = team * 12;
        for (int lane = 0; lane < 3; ++lane) {
            for (int tier = 1; tier <= 3; ++tier) {
                const D2Tower *t = &env.towers[base + lane * 3 + (tier - 1)];
                CHECK(t->alive == 1u && (int)t->team == team);
                CHECK(t->lane == (uint8_t)lane && t->tier == (uint8_t)tier);
            }
        }
        CHECK(env.towers[base + 9].tier == 4u && env.towers[base + 9].lane == 3u);
        CHECK(env.towers[base + 10].tier == 4u && env.towers[base + 10].lane == 3u);
        CHECK(env.towers[base + 11].tier == 5u && env.towers[base + 11].lane == 3u);
        CHECK_NEAR(env.towers[base + 11].max_hp, 4500.0f, 0.01f);
        CHECK_NEAR(env.towers[base + 11].hp, 4500.0f, 0.01f);
        CHECK_NEAR(env.towers[base + 11].armor, 13.0f, 0.01f);
        CHECK_NEAR(env.towers[base + 11].dmg, 0.0f, 0.01f);
    }
    CHECK(env.towers[11].team == 0u && env.towers[23].team == 1u);

    int lane_cnt[3] = {0, 0, 0};
    int alive_creeps = 0;
    int first_idx[3] = {-1, -1, -1};
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        const D2Creep *c = &env.creeps[i];
        if (!c->alive) continue;
        ++alive_creeps;
        CHECK(c->is_neutral == 0u);
        CHECK(c->lane <= 2u);
        lane_cnt[c->lane]++;
        if (first_idx[c->lane] < 0) first_idx[c->lane] = i;
    }
    CHECK(alive_creeps == 24);
    CHECK(lane_cnt[0] == 8 && lane_cnt[1] == 8 && lane_cnt[2] == 8);
    float sx[3], sy[3];
    for (int l = 0; l < 3; ++l) {
        CHECK(first_idx[l] >= 0);
        sx[l] = env.creeps[first_idx[l]].x;
        sy[l] = env.creeps[first_idx[l]].y;
    }
    step5_noop(&env, 60);
    for (int l = 0; l < 3; ++l) {
        const D2Creep *c = &env.creeps[first_idx[l]];
        CHECK(c->alive == 1u);
        float dx = c->x - sx[l];
        float dy = c->y - sy[l];
        CHECK(dx * dx + dy * dy > 100.0f * 100.0f);
    }
    /* Wave respawn at 30 s on all 3 lanes. */
    clear_creeps(&env);
    env.tick = 899;
    env.game_time = (float)env.tick * D2_DT;
    env.next_wave_tick = 900;
    step5_noop(&env, 1);
    alive_creeps = 0;
    lane_cnt[0] = lane_cnt[1] = lane_cnt[2] = 0;
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        if (!env.creeps[i].alive) continue;
        ++alive_creeps;
        lane_cnt[env.creeps[i].lane]++;
    }
    CHECK(alive_creeps == 24);
    CHECK(lane_cnt[0] == 8 && lane_cnt[1] == 8 && lane_cnt[2] == 8);

    /* Tier invulnerability cascade: T1 -> T2 -> T3 -> T4 -> Ancient. */
    init_env5(&env, NULL, 112u);
    clear_creeps(&env);
    env.next_wave_tick = 1000000;
    float hp_t2 = env.towers[13].hp;
    d2_sim_damage_tower(&env, 13, 500.0f, 0);
    CHECK_NEAR(env.towers[13].hp, hp_t2, 0.01f);
    float hp_t3 = env.towers[14].hp;
    d2_sim_damage_tower(&env, 14, 500.0f, 0);
    CHECK_NEAR(env.towers[14].hp, hp_t3, 0.01f);
    float hp_t4 = env.towers[21].hp;
    d2_sim_damage_tower(&env, 21, 1000.0f, 0);
    CHECK_NEAR(env.towers[21].hp, hp_t4, 0.01f);
    float hp_anc = env.towers[23].hp;
    d2_sim_damage_tower(&env, 23, 1000.0f, 0);
    CHECK_NEAR(env.towers[23].hp, hp_anc, 0.01f);

    d2_sim_damage_tower(&env, 12, 100000.0f, 0);
    CHECK(env.towers[12].alive == 0u);
    hp_t2 = env.towers[13].hp;
    d2_sim_damage_tower(&env, 13, 500.0f, 0);
    CHECK(env.towers[13].hp < hp_t2);
    d2_sim_damage_tower(&env, 13, 100000.0f, 0);
    CHECK(env.towers[13].alive == 0u);
    hp_t3 = env.towers[14].hp;
    d2_sim_damage_tower(&env, 14, 500.0f, 0);
    CHECK(env.towers[14].hp < hp_t3);
    float hp_t4b = env.towers[21].hp;
    d2_sim_damage_tower(&env, 21, 1000.0f, 0);
    CHECK_NEAR(env.towers[21].hp, hp_t4b, 0.01f);
    d2_sim_damage_tower(&env, 14, 100000.0f, 0);
    CHECK(env.towers[14].alive == 0u);
    hp_t4 = env.towers[21].hp;
    d2_sim_damage_tower(&env, 21, 1000.0f, 0);
    CHECK(env.towers[21].hp < hp_t4);
    float hp_anc2 = env.towers[23].hp;
    d2_sim_damage_tower(&env, 23, 1000.0f, 0);
    CHECK_NEAR(env.towers[23].hp, hp_anc2, 0.01f);
    d2_sim_damage_tower(&env, 21, 100000.0f, 0);
    d2_sim_damage_tower(&env, 22, 100000.0f, 0);
    CHECK(env.towers[21].alive == 0u && env.towers[22].alive == 0u);
    hp_anc2 = env.towers[23].hp;
    d2_sim_damage_tower(&env, 23, 1000.0f, 0);
    CHECK(env.towers[23].hp < hp_anc2);
    /* Ancient regen 12/s. */
    float anc_hp = env.towers[23].hp;
    step5_noop(&env, 30);
    CHECK(env.towers[23].hp > anc_hp);

    /* Dire Ancient destroyed -> Radiant wins. */
    init_env5(&env, NULL, 113u);
    clear_creeps(&env);
    env.next_wave_tick = 1000000;
    env.towers[21].alive = 0u;
    env.towers[22].alive = 0u;
    env.towers[23].hp = 1.0f;
    d2_sim_damage_tower(&env, 23, 1000.0f, 0);
    CHECK(env.towers[23].alive == 0u);
    d2_sim_check_win(&env);
    CHECK(env.winner == 0);
    /* Radiant Ancient destroyed -> Dire wins. */
    init_env5(&env, NULL, 114u);
    clear_creeps(&env);
    env.next_wave_tick = 1000000;
    env.towers[9].alive = 0u;
    env.towers[10].alive = 0u;
    env.towers[11].hp = 1.0f;
    d2_sim_damage_tower(&env, 11, 1000.0f, 1);
    CHECK(env.towers[11].alive == 0u);
    d2_sim_check_win(&env);
    CHECK(env.winner == 1);
    /* 45-min tiebreaker. */
    init_env5(&env, NULL, 115u);
    clear_creeps(&env);
    env.next_wave_tick = 1000000;
    env.tick = D2_SIM_TICK_MATCH_END_5V5 - 1;
    env.game_time = (float)env.tick * D2_DT;
    env.heroes[0].gold = 900.0f;
    env.heroes[5].gold = 100.0f;
    step5_noop(&env, 1);
    CHECK(env.winner == 0);
    (void)m;
}

static void test_5v5_abilities_cc_buyback(void) {
    const D2MapData *m = test_map();
    const int32_t lu[D2_MAX_HEROES] = { 39, 5, 6, 8, 1, 11, 2, 7, 25, 30 };
    D2EnvState env;

    /* QoP Shadow Strike (DOT_UNIT): exact Patch 7.42 damage, slow, mana, cooldown. */
    init_env5(&env, lu, 201u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_slot(&env, 0, -1000.0f, -1000.0f, 0.0f);
    place_slot(&env, 5, -700.0f, -1000.0f, D2_SIM_PI);
    env.heroes[0].mp = env.heroes[0].max_mp = 1000.0f;
    env.heroes[5].max_hp = 5000.0f;
    env.heroes[5].hp = 5000.0f;
    cast5_once(&env, 0, D2_CMD_CAST_Q, -700.0f, -1000.0f, 5, 20);
    CHECK_NEAR(env.heroes[0].mp, 900.0f, 1.0f);
    CHECK(env.heroes[0].cd_q > 10.0f);
    CHECK_NEAR(env.heroes[5].hp, 5000.0f - 50.0f * 0.73f, 2.0f);
    CHECK(env.heroes[5].slow_timer > 10.0f && env.heroes[5].slow_timer <= 16.0f);
    CHECK_NEAR(env.heroes[5].slow_pct, 0.35f, 1e-4f);
    CHECK_NEAR(d2_sim_hero_mspeed(&env.heroes[5]), 305.0f * 0.65f, 0.05f);

    /* CM Frostbite stun blocks movement, attack and cast. */
    init_env5(&env, lu, 202u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_slot(&env, 1, -1000.0f, -800.0f, 0.0f);
    place_slot(&env, 5, -700.0f, -800.0f, D2_SIM_PI);
    env.heroes[1].mp = env.heroes[1].max_mp = 1000.0f;
    env.heroes[5].max_hp = 5000.0f;
    env.heroes[5].hp = 5000.0f;
    cast5_once(&env, 1, D2_CMD_CAST_W, -700.0f, -800.0f, 5, 15);
    CHECK(env.heroes[5].stun_timer > 0.5f);
    CHECK(env.heroes[1].mp < 1000.0f);
    CHECK_NEAR(env.heroes[5].hp, 5000.0f - 100.0f * 0.73f, 2.0f);
    float sx = env.heroes[5].x, sy = env.heroes[5].y;
    float mp_before = env.heroes[5].mp;
    D2Action acts[D2_MAX_HEROES];
    for (int i = 0; i < D2_MAX_HEROES; ++i) acts[i] = mk_action(D2_CMD_NOOP, 0, 0, 0);
    acts[5] = mk_action(D2_CMD_MOVE, 0.0f, 0.0f, 0);
    d2_sim_step_env(&env, m, acts, 1, NULL, NULL, NULL);
    acts[5] = mk_action(D2_CMD_CAST_Q, 0.0f, 0.0f, 0);
    d2_sim_step_env(&env, m, acts, 1, NULL, NULL, NULL);
    CHECK_NEAR(env.heroes[5].x, sx, 0.01f);
    CHECK_NEAR(env.heroes[5].y, sy, 0.01f);
    CHECK(env.heroes[5].moving == 0u);
    CHECK(env.heroes[5].cast_windup == 0.0f && env.heroes[5].cast_ability == 0);
    CHECK_NEAR(env.heroes[5].mp, mp_before, 0.01f);

    /* Drow Gust (SILENCE_AOE): blocks cast but not movement. */
    init_env5(&env, lu, 203u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_slot(&env, 2, -1000.0f, -600.0f, 0.0f);
    place_slot(&env, 5, -700.0f, -600.0f, 0.0f);
    env.heroes[2].mp = env.heroes[2].max_mp = 1000.0f;
    env.heroes[5].max_hp = 5000.0f;
    env.heroes[5].hp = 5000.0f;
    env.heroes[5].mp = env.heroes[5].max_mp;
    cast5_once(&env, 2, D2_CMD_CAST_W, -700.0f, -600.0f, 0, 20);
    CHECK(env.heroes[5].silence_timer > 1.5f);
    CHECK_NEAR(env.heroes[5].hp, 5000.0f - 60.0f * 0.73f, 2.0f);
    mp_before = env.heroes[5].mp;
    acts[5] = mk_action(D2_CMD_CAST_Q, 0.0f, 0.0f, 0);
    d2_sim_step_env(&env, m, acts, 1, NULL, NULL, NULL);
    CHECK(env.heroes[5].cast_windup == 0.0f && env.heroes[5].cast_ability == 0);
    CHECK_NEAR(env.heroes[5].mp, mp_before, 0.01f);
    sx = env.heroes[5].x;
    acts[5] = mk_action(D2_CMD_MOVE, -600.0f, -600.0f, 0);
    for (int i = 0; i < 15; ++i) {
        acts[5] = (i == 0) ? mk_action(D2_CMD_MOVE, -600.0f, -600.0f, 0)
                           : mk_action(D2_CMD_NOOP, 0, 0, 0);
        d2_sim_step_env(&env, m, acts, 1, NULL, NULL, NULL);
    }
    CHECK(env.heroes[5].x > sx + 10.0f);

    /* BKB blocks non-piercing stun/slow/silence & pure damage. */
    init_env5(&env, lu, 204u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_slot(&env, 1, -1000.0f, -400.0f, 0.0f);
    place_slot(&env, 5, -700.0f, -400.0f, 0.0f);
    env.heroes[1].mp = env.heroes[1].max_mp = 1000.0f;
    env.heroes[5].max_hp = 5000.0f;
    env.heroes[5].hp = 5000.0f;
    env.heroes[5].bkb_timer = 5.0f;
    cast5_once(&env, 1, D2_CMD_CAST_W, -700.0f, -400.0f, 5, 15);
    CHECK(env.heroes[5].stun_timer == 0.0f);
    CHECK(env.heroes[5].hp < 5000.0f);
    env.heroes[5].hp = 5000.0f;
    env.heroes[5].bkb_timer = 5.0f;
    d2_sim_ability_damage_hero(&env, 5, 0, 100.0f, D2_SIM_DMG_PURE, 0);
    CHECK_NEAR(env.heroes[5].hp, 5000.0f, 0.01f);
    d2_sim_ability_damage_hero(&env, 5, 0, 100.0f, D2_SIM_DMG_PURE, 1);
    CHECK_NEAR(env.heroes[5].hp, 4900.0f, 0.01f);

    /* SELF_BUFF (Anti-Mage Counterspell) grants BKB timer; passive Q no-op. */
    init_env5(&env, lu, 205u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_slot(&env, 4, -1000.0f, -200.0f, 0.0f);
    env.heroes[4].mp = env.heroes[4].max_mp = 1000.0f;
    float mp0 = env.heroes[4].mp;
    cast5_once(&env, 4, D2_CMD_CAST_E, 0.0f, 0.0f, 0, 5);
    CHECK(env.heroes[4].bkb_timer > 0.5f);
    CHECK_NEAR(env.heroes[4].mp, mp0 - 50.0f, 0.5f);
    CHECK(env.heroes[4].cd_e > 0.0f);
    mp0 = env.heroes[4].mp;
    cast5_once(&env, 4, D2_CMD_CAST_Q, 0.0f, 0.0f, 0, 5);
    CHECK(env.heroes[4].mp >= mp0 && env.heroes[4].mp < mp0 + 0.5f);
    CHECK_NEAR(env.heroes[4].cd_q, 0.0f, 0.01f);

    /* Blink (QoP W): teleports clamped within range to walkable point. */
    init_env5(&env, lu, 206u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_slot(&env, 0, -1000.0f, -1000.0f, 0.0f);
    env.heroes[0].mp = env.heroes[0].max_mp = 1000.0f;
    cast5_once(&env, 0, D2_CMD_CAST_W, -200.0f, -1000.0f, 0, 20);
    CHECK_NEAR(env.heroes[0].x, -200.0f, 1.0f);
    CHECK_NEAR(env.heroes[0].y, -1000.0f, 1.0f);
    CHECK(env.heroes[0].cd_w > 10.0f);
    CHECK_NEAR(env.heroes[0].mp, 1000.0f - 65.0f, 1.0f);
    place_slot(&env, 0, -1000.0f, -1200.0f, 0.0f);
    env.heroes[0].mp = 1000.0f;
    cast5_once(&env, 0, D2_CMD_CAST_W, 5000.0f, -1200.0f, 0, 20);
    CHECK_NEAR(env.heroes[0].x, 150.0f, 1.0f);
    CHECK_NEAR(env.heroes[0].y, -1200.0f, 1.0f);

    /* Heal AoE (Juggernaut Healing Ward). */
    init_env5(&env, lu, 207u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_slot(&env, 3, -1000.0f, 0.0f, 0.0f);
    place_slot(&env, 0, -800.0f, 0.0f, 0.0f);
    env.heroes[3].mp = env.heroes[3].max_mp = 1000.0f;
    env.heroes[0].hp = 100.0f;
    env.heroes[3].hp = 100.0f;
    cast5_once(&env, 3, D2_CMD_CAST_W, -1000.0f, 0.0f, 0, 15);
    CHECK_NEAR(env.heroes[0].hp, 260.0f, 2.0f);
    CHECK_NEAR(env.heroes[3].hp, 260.0f, 2.0f);
    CHECK_NEAR(env.heroes[3].mp, 1000.0f - 120.0f, 0.5f);
    CHECK(env.heroes[3].cd_w > 55.0f);

    /* Buyback: deducts 200 + (gold + cs*40)/13, respawns, 480s CD. */
    init_env5(&env, lu, 208u);
    clear_creeps(&env);
    env.next_wave_tick = 1000000;
    d2_sim_damage_hero_ex(&env, 5, 100000.0f, 1, 0, 0, 1, D2_SIM_DMG_PHYSICAL);
    CHECK(env.heroes[5].alive == 0u);
    env.heroes[5].gold = 1000.0f;
    env.heroes[5].cs = 10;
    env.heroes[5].buyback_cd = 0.0f;
    float exp_cost = 200.0f + (1000.0f + 10.0f * 40.0f) / 13.0f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) acts[i] = mk_action(D2_CMD_NOOP, 0, 0, 0);
    acts[5] = mk_action(D2_CMD_BUYBACK, 0.0f, 0.0f, 0);
    d2_sim_step_env(&env, m, acts, 1, NULL, NULL, NULL);
    CHECK(env.heroes[5].alive == 1u);
    CHECK_NEAR(env.heroes[5].hp, env.heroes[5].max_hp, 0.01f);
    CHECK_NEAR(env.heroes[5].mp, env.heroes[5].max_mp, 0.01f);
    CHECK_NEAR(env.heroes[5].gold, 1000.0f - exp_cost, 0.1f);
    CHECK(env.heroes[5].buyback_cd > 470.0f);
    CHECK_NEAR(env.heroes[5].x, m->dire_fountain_x, 1.0f);
    CHECK_NEAR(env.heroes[5].y, m->dire_fountain_y, 1.0f);
    /* Cooldown blocks immediate second buyback. */
    d2_sim_damage_hero_ex(&env, 5, 100000.0f, 1, 0, 0, 1, D2_SIM_DMG_PHYSICAL);
    env.heroes[5].gold = 5000.0f;
    d2_sim_step_env(&env, m, acts, 1, NULL, NULL, NULL);
    CHECK(env.heroes[5].alive == 0u);
    /* Insufficient gold blocks buyback. */
    init_env5(&env, lu, 209u);
    clear_creeps(&env);
    d2_sim_damage_hero_ex(&env, 5, 100000.0f, 1, 0, 0, 1, D2_SIM_DMG_PHYSICAL);
    env.heroes[5].gold = 10.0f;
    env.heroes[5].buyback_cd = 0.0f;
    d2_sim_step_env(&env, m, acts, 1, NULL, NULL, NULL);
    CHECK(env.heroes[5].alive == 0u);
}

static void test_roshan_aegis_neutrals_wards(void) {
    const D2MapData *m = test_map();
    D2EnvState env;

    init_env5(&env, NULL, 301u);
    clear_creeps(&env);
    env.next_wave_tick = 1000000;
    CHECK(env.roshan.alive == 1u);
    CHECK_NEAR(env.roshan.x, -2400.0f, 0.01f);
    CHECK_NEAR(env.roshan.y, 1800.0f, 0.01f);
    CHECK_NEAR(env.roshan.max_hp, 6000.0f, 0.1f);
    CHECK_NEAR(env.roshan.dmg, 75.0f, 0.1f);
    CHECK_NEAR(env.roshan.armor, 30.0f, 0.01f);
    CHECK(env.roshan.aegis_carrier == -1);
    /* 7.42 per-minute Roshan scaling. */
    env.game_time = 600.0f;
    d2_sim_roshan_spawn(&env, m);
    CHECK_NEAR(env.roshan.max_hp, 6000.0f + 130.0f * 10.0f, 0.1f);
    CHECK_NEAR(env.roshan.dmg, 75.0f + 7.0f * 10.0f, 0.1f);
    CHECK_NEAR(env.roshan.armor, 30.0f + 0.4f * 10.0f, 0.01f);

    /* Kill Roshan with hero attack -> +300 gold and Aegis. */
    init_env5(&env, NULL, 302u);
    clear_creeps(&env);
    clear_projectiles(&env);
    env.next_wave_tick = 1000000;
    place_slot(&env, 0, -2400.0f, 1700.0f, D2_SIM_PI * 0.5f);
    env.heroes[0].gold = 600.0f;
    env.roshan.hp = 1.0f;
    D2Action acts[D2_MAX_HEROES];
    for (int i = 0; i < D2_MAX_HEROES; ++i) acts[i] = mk_action(D2_CMD_NOOP, 0, 0, 0);
    acts[0] = mk_action(D2_CMD_ATTACK_ROSHAN, 0.0f, 0.0f, 0);
    int ticks = 0;
    while (env.roshan.alive && ticks < 120) {
        d2_sim_step_env(&env, m, acts, 1, NULL, NULL, NULL);
        for (int i = 1; i < D2_MAX_HEROES; ++i) acts[i] = mk_action(D2_CMD_NOOP, 0, 0, 0);
        ++ticks;
    }
    CHECK(env.roshan.alive == 0u);
    CHECK(env.roshan.death_count == 1);
    CHECK(env.roshan.respawn_timer >= 480.0f && env.roshan.respawn_timer <= 660.0f);
    CHECK_NEAR(env.heroes[0].gold, 900.0f, 0.1f);
    CHECK(env.heroes[0].has_aegis == 1u);
    CHECK(env.roshan.aegis_carrier == 0);
    CHECK(env.roshan.aegis_timer > 295.0f && env.roshan.aegis_timer <= 300.0f);

    /* Aegis auto-revives at death spot with full HP/MP. */
    float dx = env.heroes[0].x, dy = env.heroes[0].y;
    env.heroes[0].hp = 10.0f;
    env.heroes[0].mp = 5.0f;
    d2_sim_damage_hero_ex(&env, 0, 1000.0f, 1, 5, 1, 1, D2_SIM_DMG_PURE);
    CHECK(env.heroes[0].alive == 1u);
    CHECK_NEAR(env.heroes[0].hp, env.heroes[0].max_hp, 0.01f);
    CHECK_NEAR(env.heroes[0].mp, env.heroes[0].max_mp, 0.01f);
    CHECK(env.heroes[0].has_aegis == 0u);
    CHECK(env.roshan.aegis_carrier == -1);
    CHECK_NEAR(env.roshan.aegis_timer, 0.0f, 1e-4f);
    CHECK_NEAR(env.heroes[0].x, dx, 0.01f);
    CHECK_NEAR(env.heroes[0].y, dy, 0.01f);

    /* 18 neutral camps spawn at 60 s, 2 creeps each, respawn next minute. */
    init_env5(&env, NULL, 303u);
    clear_creeps(&env);
    clear_projectiles(&env);
    env.next_wave_tick = 1000000;
    env.tick = 1799;
    env.game_time = (float)env.tick * D2_DT;
    step5_noop(&env, 1);
    int neutral_total = 0;
    int camp_living[D2_MAX_CAMPS];
    for (int c = 0; c < D2_MAX_CAMPS; ++c) camp_living[c] = 0;
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        const D2Creep *c = &env.creeps[i];
        if (!c->alive || !c->is_neutral) continue;
        ++neutral_total;
        CHECK(c->team == 2u && c->lane == 3u);
        CHECK(c->camp_id < D2_MAX_CAMPS);
        camp_living[c->camp_id]++;
    }
    CHECK(neutral_total == 36);
    for (int c = 0; c < D2_MAX_CAMPS; ++c) CHECK(camp_living[c] == 2);
    int camp0_ci = -1;
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        if (env.creeps[i].alive && env.creeps[i].is_neutral && env.creeps[i].camp_id == 0) {
            camp0_ci = i;
            break;
        }
    }
    CHECK(camp0_ci >= 0);
    if (camp0_ci >= 0) {
        d2_sim_damage_creep_ex(&env, camp0_ci, 100000.0f, 1, 0, 0, 0, D2_SIM_DMG_PURE);
        CHECK(env.creeps[camp0_ci].alive == 0u);
    }
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        if (env.creeps[i].alive && env.creeps[i].is_neutral && env.creeps[i].camp_id == 0) {
            d2_sim_damage_creep_ex(&env, i, 100000.0f, 1, 0, 0, 0, D2_SIM_DMG_PURE);
        }
    }
    int camp0_alive = 0;
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        if (env.creeps[i].alive && env.creeps[i].is_neutral && env.creeps[i].camp_id == 0) ++camp0_alive;
    }
    CHECK(camp0_alive == 0);
    env.tick = 3599;
    env.game_time = (float)env.tick * D2_DT;
    step5_noop(&env, 1);
    camp0_alive = 0;
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        if (env.creeps[i].alive && env.creeps[i].is_neutral && env.creeps[i].camp_id == 0) ++camp0_alive;
    }
    CHECK(camp0_alive == 2);
    /* Neutral attacks nearest hero within 300u. */
    int ni = -1;
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        if (env.creeps[i].alive && env.creeps[i].is_neutral && env.creeps[i].camp_id == 0) { ni = i; break; }
    }
    CHECK(ni >= 0);
    if (ni >= 0) {
        place_slot(&env, 2, env.creeps[ni].x + 40.0f, env.creeps[ni].y, 0.0f);
        float hp0 = env.heroes[2].hp;
        step5_noop(&env, 60);
        CHECK(env.heroes[2].hp < hp0);
    }

    /* Observer ward: placed within 500u, free, 360s, grants 1600u FoW vision. */
    init_env5(&env, NULL, 304u);
    clear_creeps(&env);
    clear_projectiles(&env);
    env.next_wave_tick = 1000000;
    place_slot(&env, 0, -600.0f, -600.0f, 0.0f);
    for (int i = 1; i < 5; ++i) place_slot(&env, i, -7600.0f + (float)i * 20.0f, -7600.0f, 0.0f);
    env.heroes[0].gold = 600.0f;
    cast5_once(&env, 0, D2_CMD_PLACE_WARD, -300.0f, -300.0f, 0, 1);
    int owi = -1;
    for (int i = 0; i < D2_MAX_WARDS; ++i) {
        if (env.wards[i].active) { owi = i; break; }
    }
    CHECK(owi >= 0);
    if (owi >= 0) {
        CHECK(env.wards[owi].ward_type == 0u && env.wards[owi].team == 0u);
        CHECK(env.wards[owi].timer > 355.0f && env.wards[owi].timer <= 360.0f);
        CHECK_NEAR(env.wards[owi].x, -300.0f, 1.0f);
        CHECK_NEAR(env.wards[owi].y, -300.0f, 1.0f);
    }
    CHECK_NEAR(env.heroes[0].gold, 600.0f, 0.01f);
    /* Clamping to 500u from the hero. */
    place_slot(&env, 1, -4000.0f, -4000.0f, 0.0f);
    cast5_once(&env, 1, D2_CMD_PLACE_WARD, 4000.0f, -4000.0f, 0, 1);
    int cwi = -1;
    for (int i = 0; i < D2_MAX_WARDS; ++i) {
        if (env.wards[i].active && i != owi) { cwi = i; break; }
    }
    CHECK(cwi >= 0);
    if (cwi >= 0) {
        float ddx = env.wards[cwi].x - env.heroes[1].x;
        float ddy = env.wards[cwi].y - env.heroes[1].y;
        CHECK_NEAR(sqrtf(ddx * ddx + ddy * ddy), 500.0f, 1.0f);
    }
    /* Observer reveals Dire hero in FoW from 1600u away. */
    place_slot(&env, 0, -3000.0f, -3000.0f, 0.0f);
    place_slot(&env, 5, 800.0f, 800.0f, 0.0f);
    for (int i = 6; i < 10; ++i) place_slot(&env, i, 7600.0f - (float)i * 20.0f, 7600.0f, 0.0f);
    env.tick = 1;
    d2_sim_update_vis(&env, m);
    if (owi >= 0) {
        CHECK(env.heroes[5].vis_mask & 1u);
        env.wards[owi].active = 0u;
        d2_sim_update_vis(&env, m);
        CHECK((env.heroes[5].vis_mask & 1u) == 0u);
    }

    /* Sentry ward: 50 gold, 420s, destroys enemy ward within 1000u. */
    init_env5(&env, NULL, 305u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_slot(&env, 0, -500.0f, -500.0f, 0.0f);
    place_slot(&env, 5, -500.0f, -500.0f, 0.0f);
    env.heroes[0].gold = 600.0f;
    cast5_once(&env, 5, D2_CMD_PLACE_WARD, -450.0f, -500.0f, 0, 1);
    int ewi = -1;
    for (int i = 0; i < D2_MAX_WARDS; ++i) {
        if (env.wards[i].active && env.wards[i].team == 1u) { ewi = i; break; }
    }
    CHECK(ewi >= 0);
    cast5_once(&env, 0, D2_CMD_PLACE_WARD, -500.0f, -450.0f, 1, 1);
    int swi = -1;
    for (int i = 0; i < D2_MAX_WARDS; ++i) {
        if (env.wards[i].active && env.wards[i].team == 0u && env.wards[i].ward_type == 1u) {
            swi = i;
            break;
        }
    }
    CHECK(swi >= 0);
    CHECK_NEAR(env.heroes[0].gold, 550.0f, 0.01f);
    if (swi >= 0) {
        CHECK(env.wards[swi].timer > 415.0f && env.wards[swi].timer <= 420.0f);
        if (ewi >= 0) CHECK(env.wards[ewi].active == 0u);
    }
}

static void test_walkable_spawn_and_wallslide(void) {
    /* Blocked fountain cell: respawn snaps to nearest walkable cell. */
    D2MapData custom = *test_map();
    float fx = custom.rad_fountain_x;
    float fy = custom.rad_fountain_y;
    int fcell = d2_sim_cell_index(&custom, fx, fy);
    custom.walk_grid[fcell] = 0u;
    CHECK(!d2_sim_walkable(&custom, fx, fy));
    float near_x = 0.0f, near_y = 0.0f;
    CHECK(d2_sim_find_nearest_walkable(&custom, fx, fy, &near_x, &near_y) == 1);
    CHECK(d2_sim_walkable(&custom, near_x, near_y));
    CHECK(fabsf(near_x - fx) <= D2_NAV_CELL * 1.5f);
    CHECK(fabsf(near_y - fy) <= D2_NAV_CELL * 1.5f);
    float keep_x = near_x, keep_y = near_y;
    CHECK(d2_sim_find_nearest_walkable(&custom, near_x, near_y, &keep_x, &keep_y) == 0);
    CHECK_NEAR(keep_x, near_x, 1e-5f);
    CHECK_NEAR(keep_y, near_y, 1e-5f);

    D2EnvState env;
    memset(&env, 0, sizeof(env));
    d2_sim_reset_env(&env, &custom, D2_MODE_1V1_SF, 7001u);
    clear_creeps(&env);
    clear_projectiles(&env);
    env.heroes[0].alive = 0u;
    env.heroes[0].hp = 0.0f;
    env.heroes[0].moving = 0u;
    env.heroes[0].respawn_timer = 0.01f;
    D2Action noops[2];
    noops[0] = mk_action(D2_CMD_NOOP, 0.0f, 0.0f, 0);
    noops[1] = mk_action(D2_CMD_NOOP, 0.0f, 0.0f, 0);
    d2_sim_step_env(&env, &custom, noops, 2, NULL, NULL, NULL);
    CHECK(env.heroes[0].alive == 1u);
    CHECK(d2_sim_walkable(&custom, env.heroes[0].x, env.heroes[0].y));
    CHECK_NEAR(env.heroes[0].x, near_x, 1e-3f);
    CHECK_NEAR(env.heroes[0].y, near_y, 1e-3f);
    CHECK(!(env.heroes[0].x == fx && env.heroes[0].y == fy));

    /* Tree wall across the mid diagonal: hero glides around, not stuck. */
    D2MapData wall = *test_map();
    for (int cy = 0; cy < D2_NAV_SIZE; ++cy) {
        for (int cx = 0; cx < D2_NAV_SIZE; ++cx) {
            float wx = -D2_MAP_HALF + ((float)cx + 0.5f) * D2_NAV_CELL;
            float wy = -D2_MAP_HALF + ((float)cy + 0.5f) * D2_NAV_CELL;
            if (d2_sim_absf(wx + wy) <= 64.0f &&
                d2_sim_absf(wx - wy) <= 260.0f) {
                wall.walk_grid[cy * D2_NAV_SIZE + cx] = 2u; /* tree */
            }
        }
    }
    CHECK(!d2_sim_walkable(&wall, 0.0f, 0.0f));
    CHECK(d2_sim_walkable(&wall, -600.0f, -600.0f));
    CHECK(d2_sim_walkable(&wall, 600.0f, 600.0f));
    memset(&env, 0, sizeof(env));
    d2_sim_reset_env(&env, &wall, D2_MODE_1V1_SF, 7002u);
    clear_creeps(&env);
    clear_projectiles(&env);
    env.next_wave_tick = 100000000;
    place_rad_hero(&env, -600.0f, -600.0f, 0.25f * D2_SIM_PI);
    env.heroes[0].z = d2_sim_map_z(&wall, -600.0f, -600.0f);
    D2Action move_acts[2];
    move_acts[0] = mk_action(D2_CMD_MOVE, 600.0f, 600.0f, 0);
    move_acts[1] = mk_action(D2_CMD_NOOP, 0.0f, 0.0f, 0);
    d2_sim_step_env(&env, &wall, move_acts, 1, NULL, NULL, NULL);
    int stopped = 0;
    int wall_ticks = 0;
    for (; wall_ticks < 1200; ++wall_ticks) {
        d2_sim_step_env(&env, &wall, noops, 1, NULL, NULL, NULL);
        if (env.heroes[0].moving == 0u) { stopped = 1; break; }
    }
    CHECK(stopped == 1);
    float ex = 600.0f - env.heroes[0].x;
    float ey = 600.0f - env.heroes[0].y;
    CHECK(ex * ex + ey * ey <= 16.0f * 16.0f);
    CHECK(env.heroes[0].x > 300.0f && env.heroes[0].y > 300.0f);
    CHECK(d2_sim_walkable(&wall, env.heroes[0].x, env.heroes[0].y));
    CHECK(wall_ticks > 100 && wall_ticks < 1200);

    /* A unit caught inside blocked terrain nudges out instead of freezing. */
    place_rad_hero(&env, 0.0f, 0.0f, 0.25f * D2_SIM_PI);
    env.heroes[0].moving = 0u;
    move_acts[0] = mk_action(D2_CMD_MOVE, 600.0f, 600.0f, 0);
    d2_sim_step_env(&env, &wall, move_acts, 1, NULL, NULL, NULL);
    for (int i = 0; i < 20; ++i) {
        d2_sim_step_env(&env, &wall, noops, 1, NULL, NULL, NULL);
    }
    CHECK(d2_sim_walkable(&wall, env.heroes[0].x, env.heroes[0].y));

    /* Blink into a wide blocked band must still land on a walkable cell. */
    D2MapData blink_map = *test_map();
    for (int cy = 126; cy <= 130; ++cy) {
        for (int cx = 128; cx <= 145; ++cx) {
            blink_map.walk_grid[cy * D2_NAV_SIZE + cx] = 2u;
        }
    }
    CHECK(d2_sim_walkable(&blink_map, -32.0f, 32.0f));
    CHECK(!d2_sim_walkable(&blink_map, 500.0f, 32.0f));
    const int32_t lu[D2_MAX_HEROES] = { 39, 5, 6, 8, 1, 11, 2, 7, 25, 30 };
    D2EnvState benv;
    memset(&benv, 0, sizeof(benv));
    for (int k = 0; k < D2_MAX_HEROES; ++k) benv.lineup[k] = lu[k];
    d2_sim_reset_env(&benv, &blink_map, D2_MODE_5V5, 7003u);
    clear_creeps(&benv);
    clear_projectiles(&benv);
    benv.next_wave_tick = 100000000;
    place_slot(&benv, 0, -32.0f, 32.0f, 0.0f);
    benv.heroes[0].max_mp = 500.0f;
    benv.heroes[0].mp = 500.0f;
    D2Action acts10[D2_MAX_HEROES];
    for (int i = 0; i < D2_MAX_HEROES; ++i) acts10[i] = mk_action(D2_CMD_NOOP, 0.0f, 0.0f, 0);
    acts10[0] = mk_action(D2_CMD_CAST_W, 2000.0f, 32.0f, 0);
    d2_sim_step_env(&benv, &blink_map, acts10, 1, NULL, NULL, NULL);
    acts10[0] = mk_action(D2_CMD_NOOP, 0.0f, 0.0f, 0);
    for (int i = 0; i < 30; ++i) {
        d2_sim_step_env(&benv, &blink_map, acts10, 1, NULL, NULL, NULL);
    }
    CHECK(benv.heroes[0].cd_w > 10.0f);
    CHECK(benv.heroes[0].x > 900.0f);
    CHECK(d2_sim_walkable(&blink_map, benv.heroes[0].x, benv.heroes[0].y));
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

static void test_sf_742_live_parity(void) {
    const D2MapData *m = test_map();
    D2EnvState env;
    init_env(&env, 7420u);
    D2Hero *h = &env.heroes[0];
    CHECK_NEAR(h->max_hp, 580.0f, 1e-4f);
    CHECK_NEAR(h->hp, 580.0f, 1e-4f);
    CHECK_NEAR(h->max_mp, 267.0f, 1e-4f);
    CHECK_NEAR(h->mp, 267.0f, 1e-4f);
    CHECK_NEAR(h->armor, 25.0f / 6.0f, 1e-4f);
    CHECK_NEAR(h->base_dmg, 44.0f, 1e-4f);
    CHECK_NEAR(h->move_speed, 305.0f, 1e-4f);
    CHECK_NEAR(h->attack_range, 525.0f, 1e-4f);
    CHECK_NEAR(d2_sim_sf_hp_regen(1), 2.15f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_mp_regen(1), 1.10f, 1e-5f);
    CHECK_NEAR(d2_sim_hero_magic_resist(h), 0.27f, 1e-6f);
    CHECK_NEAR(d2_sim_hero_attack_interval(h), 1.28f, 1e-5f);

    /* Live 7.42 per-level stats (attribute bonus levels 15/16/17/19/20/21/22). */
    const int lvls[5] = {1, 6, 15, 20, 30};
    const float exp_hp[5] = {580.0f, 840.0f, 1360.0f, 1800.0f, 2420.0f};
    const float exp_mp[5] = {267.0f, 399.0f, 651.0f, 879.0f, 1191.0f};
    const float exp_armor[5] = {4.1666667f, 7.1666667f, 12.9f, 17.2333333f, 23.9f};
    const float exp_mr[5] = {0.27f, 0.28375f, 0.311f, 0.33475f, 0.36725f};
    const float exp_as[5] = {125.0f, 143.0f, 177.4f, 203.4f, 243.4f};
    const float exp_spa[5] = {1.28f, 1.11888f, 0.901917f, 0.786627f, 0.657354f};
    const float exp_dmg[5] = {44.0f, 61.0f, 96.0f, 122.0f, 162.0f};
    for (int i = 0; i < 5; ++i) {
        int l = lvls[i];
        d2_sim_sf_apply_level(h, l);
        CHECK(h->level == l);
        CHECK_NEAR(h->max_hp, exp_hp[i], 0.01f);
        CHECK_NEAR(h->hp, exp_hp[i], 0.01f);
        CHECK_NEAR(h->max_mp, exp_mp[i], 0.01f);
        CHECK_NEAR(h->mp, exp_mp[i], 0.01f);
        CHECK_NEAR(h->armor, exp_armor[i], 1e-4f);
        CHECK_NEAR(d2_sim_hero_magic_resist(h), exp_mr[i], 1e-5f);
        CHECK_NEAR(d2_sim_sf_attack_speed(l), exp_as[i], 1e-3f);
        CHECK_NEAR(d2_sim_sf_attack_interval(l), exp_spa[i], 1e-5f);
        CHECK_NEAR(d2_sim_hero_attack_interval(h), exp_spa[i], 1e-5f);
        CHECK_NEAR(h->base_dmg, exp_dmg[i], 1e-4f);
        CHECK_NEAR(h->attack_range, 525.0f, 1e-4f);
    }
    CHECK_NEAR(d2_sim_sf_str(15), 58.8f, 1e-4f);
    CHECK_NEAR(d2_sim_sf_agi(15), 77.4f, 1e-4f);
    CHECK_NEAR(d2_sim_sf_int(15), 48.8f, 1e-4f);
    CHECK_NEAR(d2_sim_sf_hp_regen(30), 11.38f, 1e-2f);
    CHECK_NEAR(d2_sim_sf_mp_regen(30), 4.99f, 1e-2f);

    /* Exact physical armor and magical resistance multipliers. */
    init_env(&env, 7421u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    place_dir_hero(&env, 300.0f, 0.0f, 1u);
    d2_sim_sf_apply_level(&env.heroes[0], 1);
    d2_sim_sf_apply_level(&env.heroes[5], 1);
    env.heroes[5].max_hp = 100000.0f;
    env.heroes[5].hp = 100000.0f;
    CHECK_NEAR(d2_sim_armor_multiplier(0.0f), 1.0f, 1e-6f);
    CHECK_NEAR(d2_sim_armor_multiplier(25.0f / 6.0f), 0.8f, 1e-5f);
    CHECK_NEAR(d2_sim_armor_multiplier(-25.0f / 6.0f), 1.0f - (-0.25f) / 1.25f, 1e-5f);

    float hp_before = env.heroes[5].hp;
    d2_sim_damage_hero_ex(&env, 5, 100.0f, 1, 0, 0, 1, D2_SIM_DMG_PHYSICAL);
    CHECK_NEAR(hp_before - env.heroes[5].hp, 80.0f, 0.05f);
    hp_before = env.heroes[5].hp;
    d2_sim_damage_hero_ex(&env, 5, 100.0f, 1, 0, 0, 1, D2_SIM_DMG_MAGICAL);
    CHECK_NEAR(hp_before - env.heroes[5].hp, 73.0f, 0.05f);

    /* Presence of the Dark Lord: -3/-4/-5/-6 enemy armor aura in 1200 radius. */
    CHECK_NEAR(d2_sim_sf_presence_armor_reduction(1), 0.0f, 1e-6f);
    CHECK_NEAR(d2_sim_sf_presence_armor_reduction(3), 0.0f, 1e-6f);
    CHECK_NEAR(d2_sim_sf_presence_armor_reduction(4), 3.0f, 1e-6f);
    CHECK_NEAR(d2_sim_sf_presence_armor_reduction(10), 4.0f, 1e-6f);
    CHECK_NEAR(d2_sim_sf_presence_armor_reduction(15), 4.0f, 1e-6f);
    CHECK_NEAR(d2_sim_sf_presence_armor_reduction(20), 5.0f, 1e-6f);
    CHECK_NEAR(d2_sim_sf_presence_armor_reduction(30), 6.0f, 1e-6f);

    d2_sim_sf_apply_level(&env.heroes[0], 4);
    float eff_armor = 25.0f / 6.0f - 3.0f;
    CHECK_NEAR(d2_sim_effective_hero_armor(&env, 5), eff_armor, 1e-4f);
    float exp_presence_mult = 1.0f - (0.06f * eff_armor) / (1.0f + 0.06f * eff_armor);
    hp_before = env.heroes[5].hp;
    d2_sim_damage_hero_ex(&env, 5, 100.0f, 1, 0, 0, 1, D2_SIM_DMG_PHYSICAL);
    CHECK_NEAR(hp_before - env.heroes[5].hp, 100.0f * exp_presence_mult, 0.05f);

    /* Aura radius boundary: 1199u applies, 1201u does not. */
    env.heroes[5].x = 1199.0f;
    env.heroes[5].y = 0.0f;
    CHECK_NEAR(d2_sim_effective_hero_armor(&env, 5), eff_armor, 1e-4f);
    env.heroes[5].x = 1201.0f;
    env.heroes[5].y = 0.0f;
    CHECK_NEAR(d2_sim_effective_hero_armor(&env, 5), 25.0f / 6.0f, 1e-4f);

    /* Shadowraze scaling, soul bonus, stack bonus, and stacking slow. */
    CHECK(d2_sim_sf_raze_level(1) == 1 && d2_sim_sf_raze_level(2) == 1);
    CHECK(d2_sim_sf_raze_level(3) == 2 && d2_sim_sf_raze_level(4) == 2);
    CHECK(d2_sim_sf_raze_level(5) == 3 && d2_sim_sf_raze_level(6) == 3);
    CHECK(d2_sim_sf_raze_level(7) == 4 && d2_sim_sf_raze_level(30) == 4);
    CHECK_NEAR(d2_sim_sf_raze_damage(1), 85.0f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_raze_damage(3), 150.0f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_raze_damage(5), 215.0f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_raze_damage(7), 280.0f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_raze_stack_damage(1), 20.0f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_raze_stack_damage(3), 40.0f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_raze_stack_damage(5), 60.0f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_raze_stack_damage(7), 80.0f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_raze_slow_pct(1), 0.12f, 1e-6f);
    CHECK_NEAR(d2_sim_sf_raze_slow_pct(3), 0.15f, 1e-6f);
    CHECK_NEAR(d2_sim_sf_raze_slow_pct(5), 0.18f, 1e-6f);
    CHECK_NEAR(d2_sim_sf_raze_slow_pct(7), 0.21f, 1e-6f);
    CHECK_NEAR(d2_sim_sf_soul_dmg_per_soul(1), 1.0f, 1e-6f);
    CHECK_NEAR(d2_sim_sf_soul_dmg_per_soul(6), 1.8f, 1e-6f);
    CHECK_NEAR(d2_sim_sf_soul_dmg_per_soul(12), 2.6f, 1e-6f);
    CHECK_NEAR(d2_sim_sf_soul_dmg_per_soul(18), 3.4f, 1e-6f);
    CHECK_NEAR(d2_sim_sf_soul_dmg_per_soul(30), 5.0f, 1e-6f);

    init_env(&env, 7422u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    place_dir_hero(&env, 450.0f, 0.0f, 1u);
    d2_sim_sf_apply_level(&env.heroes[0], 1);
    d2_sim_sf_apply_level(&env.heroes[5], 1);
    env.heroes[0].mp = 1000.0f;
    env.heroes[0].max_mp = 1000.0f;
    env.heroes[0].souls = 5;
    env.heroes[5].max_hp = 20000.0f;
    env.heroes[5].hp = 20000.0f;
    env.heroes[5].raze_stacks = 0;
    env.heroes[5].raze_stack_timer = 0.0f;
    CHECK_NEAR(d2_sim_hero_mspeed(&env.heroes[5]), 305.0f, 1e-4f);

    const float mr1 = 1.0f - 0.27f;
    cast_and_settle(&env, D2_CMD_CAST_W, 30);
    CHECK_NEAR(env.heroes[5].hp, 20000.0f - (85.0f + 2.0f * 5.0f) * mr1, 2.0f);
    CHECK(env.heroes[5].raze_stacks == 1);
    CHECK(env.heroes[5].raze_stack_timer > 5.0f && env.heroes[5].raze_stack_timer <= 6.0f);
    CHECK_NEAR(d2_sim_hero_mspeed(&env.heroes[5]), 305.0f * (1.0f - 0.12f), 1e-3f);

    env.heroes[0].cd_w = 0.0f;
    cast_and_settle(&env, D2_CMD_CAST_W, 30);
    CHECK_NEAR(env.heroes[5].hp, 20000.0f - ((85.0f + 10.0f) + (85.0f + 20.0f + 10.0f)) * mr1, 5.0f);
    CHECK(env.heroes[5].raze_stacks == 2);
    CHECK_NEAR(d2_sim_hero_mspeed(&env.heroes[5]), 305.0f * (1.0f - 0.24f), 1e-3f);

    D2Hero tmp = env.heroes[5];
    tmp.level = 7;
    tmp.raze_stacks = 2;
    tmp.raze_stack_timer = 6.0f;
    CHECK_NEAR(d2_sim_hero_mspeed(&tmp), 305.0f * (1.0f - 0.42f), 1e-3f);

    /* Raze stack cap (3) and 6s debuff expiry. */
    env.heroes[5].raze_stacks = 3;
    env.heroes[5].raze_stack_timer = 6.0f;
    env.heroes[5].hp = 20000.0f;
    env.heroes[0].cd_w = 0.0f;
    cast_and_settle(&env, D2_CMD_CAST_W, 30);
    CHECK_NEAR(env.heroes[5].hp, 20000.0f - (85.0f + 20.0f * 3.0f + 10.0f) * mr1, 2.0f);
    CHECK(env.heroes[5].raze_stacks == 3);

    /* Requiem rank thresholds, mana, cooldown, and lvl-6 gate. */
    CHECK(d2_sim_sf_requiem_level(1) == 0 && d2_sim_sf_requiem_level(5) == 0);
    CHECK(d2_sim_sf_requiem_level(6) == 1 && d2_sim_sf_requiem_level(12) == 2 &&
          d2_sim_sf_requiem_level(18) == 3);
    CHECK_NEAR(d2_sim_sf_requiem_damage(6), 80.0f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_requiem_damage(12), 120.0f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_requiem_damage(18), 160.0f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_requiem_mana(6), 150.0f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_requiem_mana(12), 175.0f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_requiem_mana(18), 200.0f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_requiem_cd(6), 120.0f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_requiem_cd(12), 110.0f, 1e-5f);
    CHECK_NEAR(d2_sim_sf_requiem_cd(18), 100.0f, 1e-5f);

    init_env(&env, 7423u);
    clear_creeps(&env);
    clear_projectiles(&env);
    place_rad_hero(&env, 0.0f, 0.0f, 0.0f);
    env.heroes[0].mp = 300.0f;
    env.heroes[0].max_mp = 300.0f;
    step1(&env, mk_action(D2_CMD_CAST_R, 0, 0, 0), mk_action(D2_CMD_NOOP, 0, 0, 0),
          NULL, NULL, NULL);
    CHECK(env.heroes[0].cast_windup == 0.0f);
    CHECK(env.heroes[0].cast_ability == 0);
    CHECK_NEAR(env.heroes[0].mp, 300.0f, 1e-4f);
    CHECK((m->magic & 0xFFFFu) == 0x3244u);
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
    test_sf_742_live_parity();
    test_all_127_heroes_742_spawn();
    test_5v5_3lanes_towers_ancient();
    test_5v5_abilities_cc_buyback();
    test_roshan_aegis_neutrals_wards();
    test_walkable_spawn_and_wallslide();
    printf("\n%d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
