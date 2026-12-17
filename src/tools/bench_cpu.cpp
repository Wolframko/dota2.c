#include "dota2.h"

#include <chrono>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

static D2Action make_action(int cmd, float tx, float ty, int ti) {
    D2Action a;
    a.cmd = cmd;
    a.tx = tx;
    a.ty = ty;
    a.target_idx = ti;
    return a;
}

static void fill_actions(D2Action *acts, int num_envs, int step) {
    for (int e = 0; e < num_envs; ++e) {
        D2Action *p = acts + (size_t)e * 2u;
        p[0] = make_action(D2_CMD_NOOP, 0.0f, 0.0f, 0);
        p[1] = make_action(D2_CMD_NOOP, 0.0f, 0.0f, 0);
    }
    int phase = step % 40;
    for (int e = 0; e < num_envs; ++e) {
        D2Action *p = acts + (size_t)e * 2u;
        int ephase = (phase + e) % 40;
        if (ephase < 16) {
            float ang = (float)((e * 37 + step) % 628) * 0.01f;
            float rx = -900.0f + 1800.0f * (float)((e * 13) % 17) / 17.0f;
            float ry = 900.0f - 1800.0f * (float)((e * 7) % 19) / 19.0f;
            p[0] = make_action(D2_CMD_MOVE, rx + 100.0f * (float)cosf(ang),
                               ry + 100.0f * (float)sinf(ang), 0);
            p[1] = make_action(D2_CMD_MOVE, -rx, -ry, 0);
        } else if (ephase < 20) {
            p[0] = make_action(D2_CMD_CAST_Q + (e % 3), 0.0f, 0.0f, 0);
        } else if (ephase < 24) {
            int target = 5 - (e % 2) * 5;
            if (target == 5) p[0] = make_action(D2_CMD_ATTACK_HERO, 0, 0, 5);
            else p[1] = make_action(D2_CMD_ATTACK_HERO, 0, 0, 0);
        } else if (ephase < 28) {
            p[0] = make_action(D2_CMD_CAST_R, 0.0f, 0.0f, 0);
        } else if (ephase == 30) {
            p[0] = make_action(D2_CMD_STOP, 0.0f, 0.0f, 0);
            p[1] = make_action(D2_CMD_STOP, 0.0f, 0.0f, 0);
        } else if (ephase == 33) {
            p[0] = make_action(D2_CMD_BUY_ITEM, 0.0f, 0.0f, 0);
            p[1] = make_action(D2_CMD_BUY_ITEM, 0.0f, 0.0f, 0);
        } else if (ephase == 36) {
            p[0] = make_action(D2_CMD_ATTACK_CREEP, 0.0f, 0.0f, 0);
        }
    }
}

static void run_bench(int num_envs, const D2MapData *map) {
    D2Batch *batch = d2_create_batch(num_envs, D2_MODE_1V1_SF, map, 20261217u + (uint32_t)num_envs);
    if (!batch) {
        printf("envs=%4d  allocation failed\n", num_envs);
        return;
    }
    D2Action *acts = (D2Action *)calloc((size_t)num_envs * 2u, sizeof(D2Action));
    if (!acts) {
        d2_destroy_batch(batch);
        printf("envs=%4d  actions allocation failed\n", num_envs);
        return;
    }

    fill_actions(acts, num_envs, 0);
    int warmup = (num_envs >= 256) ? 20 : ((num_envs >= 32) ? 50 : 500);
    for (int i = 0; i < warmup; ++i) {
        if ((i & 7) == 0) fill_actions(acts, num_envs, i);
        d2_step_batch(batch, acts, D2_ACTION_REPEAT);
    }

    int iters = 0;
    int target_iters = (num_envs == 1) ? 200000 : ((num_envs < 128) ? 5000 : 1500);
    auto t0 = std::chrono::steady_clock::now();
    double elapsed = 0.0;
    while (iters < target_iters && elapsed < 0.75) {
        if ((iters & 7) == 0) fill_actions(acts, num_envs, iters);
        d2_step_batch(batch, acts, D2_ACTION_REPEAT);
        d2_reset_batch(batch, d2_get_done_ptr(batch));
        ++iters;
        if ((iters & 63) == 0) {
            auto now = std::chrono::steady_clock::now();
            elapsed = std::chrono::duration<double>(now - t0).count();
        }
    }
    auto t1 = std::chrono::steady_clock::now();
    elapsed = std::chrono::duration<double>(t1 - t0).count();
    if (elapsed <= 0.0) elapsed = 1e-9;

    double batch_steps_per_sec = (double)iters / elapsed;
    double env_steps_per_sec = batch_steps_per_sec * (double)num_envs;
    double ticks_per_sec = env_steps_per_sec * (double)D2_ACTION_REPEAT;
    double sim_seconds_per_sec = ticks_per_sec * (double)D2_DT;
    double sim_days_per_day = sim_seconds_per_sec; /* 86400 sim s per sim day, 86400 wall s */
    double sim_years_per_day = sim_days_per_day / 365.0;

    printf("envs=%4d | batch_steps/s=%10.1f | env_steps/s=%12.1f | ticks/s=%12.1f | sim_days/day=%10.1f | sim_years/day=%8.1f\n",
           num_envs, batch_steps_per_sec, env_steps_per_sec, ticks_per_sec,
           sim_days_per_day, sim_years_per_day);

    free(acts);
    d2_destroy_batch(batch);
}

int main(void) {
    D2MapData map;
    d2_init_synthetic_mid_map(&map);
    printf("dota2.c CPU benchmark (action_repeat=%d, tick=%dHz)\n",
           D2_ACTION_REPEAT, (int)D2_TICK_HZ);
    run_bench(1, &map);
    run_bench(64, &map);
    run_bench(512, &map);
    return 0;
}
