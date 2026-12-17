/* dota2.c batch-scaling benchmark (CPU backend).
 *
 * Sweeps batch sizes 1..1024 across both game modes (1v1 Shadow Fiend and
 * 5v5) and reports throughput in batch steps/s, env steps/s, simulation
 * ticks/s and simulated game-time per wall-clock day.
 *
 * Output:
 *   default : Markdown table on stdout
 *   --json  : single JSON document on stdout (for MLflow logging)
 *
 * Build:
 *   g++ -O3 -std=c++17 -Wall -Wextra -Werror -pthread \
 *       -Iinclude -Isrc/sim src/tools/bench_scaling.cpp src/sim/dota_cpu.cpp \
 *       -o bench_scaling -lm
 */

#include "dota2.h"

#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <thread>
#include <vector>

namespace {

const int kBatchSizes[] = {1, 4, 16, 64, 256, 512, 1024};
const int kNumBatchSizes = (int)(sizeof(kBatchSizes) / sizeof(kBatchSizes[0]));

struct BenchResult {
    int         mode;
    const char *mode_name;
    int         agents_per_env;
    int         num_envs;
    long long   iterations;
    double      elapsed_sec;
    double      batch_steps_per_sec;
    double      env_steps_per_sec;
    double      ticks_per_sec;
    double      sim_seconds_per_sec;
    double      sim_days_per_day;
    double      sim_years_per_day;
};

D2Action make_action(int cmd, float tx, float ty, int target_idx) {
    D2Action a;
    a.cmd = cmd;
    a.tx = tx;
    a.ty = ty;
    a.target_idx = target_idx;
    return a;
}

int agent_slot(int mode, int agent) {
    if (mode == D2_MODE_1V1_SF) return (agent == 0) ? 0 : 5;
    return agent;
}

int enemy_slot(int slot) {
    return (slot < 5) ? slot + 5 : slot - 5;
}

/* Deterministic pseudo-random policy mix exercising movement, all four
 * ability slots, hero/creep attacks, stop and item purchase. Each env/agent
 * desynchronises its phase so the CPU never sees a single uniform code path. */
void fill_actions(D2Action *acts, int num_envs, int agents, int mode, int step) {
    for (int e = 0; e < num_envs; ++e) {
        for (int a = 0; a < agents; ++a) {
            D2Action *p = acts + (size_t)e * (size_t)agents + (size_t)a;
            *p = make_action(D2_CMD_NOOP, 0.0f, 0.0f, 0);
            int slot = agent_slot(mode, a);
            int enemy = enemy_slot(slot);
            int phase = ((step % 48) + e * 3 + a * 7) % 48;
            if (phase < 18) {
                float ang = (float)((e * 37 + a * 11 + step) % 628) * 0.01f;
                float rx = -900.0f + 1800.0f * (float)((e * 13 + a) % 17) / 17.0f;
                float ry = 900.0f - 1800.0f * (float)((e * 7 + a * 3) % 19) / 19.0f;
                *p = make_action(D2_CMD_MOVE,
                                 rx + 100.0f * (float)std::cos((double)ang),
                                 ry + 100.0f * (float)std::sin((double)ang), 0);
            } else if (phase < 24) {
                *p = make_action(D2_CMD_CAST_Q + ((e + a) % 3), 0.0f, 0.0f, 0);
            } else if (phase < 28) {
                *p = make_action(D2_CMD_ATTACK_HERO, 0.0f, 0.0f, enemy);
            } else if (phase < 32) {
                *p = make_action(D2_CMD_ATTACK_CREEP, 0.0f, 0.0f,
                                 (e * 5 + a * 3) % D2_MAX_CREEPS);
            } else if (phase == 34) {
                *p = make_action(D2_CMD_STOP, 0.0f, 0.0f, 0);
            } else if (phase == 38) {
                *p = make_action(D2_CMD_BUY_ITEM, 0.0f, 0.0f, (e + a) % 6);
            } else if (phase < 44) {
                *p = make_action(D2_CMD_CAST_R, 0.0f, 0.0f, 0);
            }
        }
    }
}

bool run_bench(int mode, const char *mode_name, int num_envs,
               const D2MapData *map, BenchResult *out) {
    uint32_t seed = 20261217u + (uint32_t)num_envs * 2654435761u + (uint32_t)mode * 97u;
    if (seed == 0u) seed = 0x1F123BB5u;

    D2Batch *batch = d2_create_batch(num_envs, mode, map, seed);
    if (!batch) {
        std::fprintf(stderr, "error: d2_create_batch failed (mode=%s envs=%d)\n",
                     mode_name, num_envs);
        return false;
    }
    int agents = d2_batch_agents_per_env(batch);
    if (agents <= 0) {
        std::fprintf(stderr, "error: invalid agents_per_env (mode=%s)\n", mode_name);
        d2_destroy_batch(batch);
        return false;
    }

    std::vector<D2Action> acts((size_t)num_envs * (size_t)agents);
    fill_actions(acts.data(), num_envs, agents, mode, 0);

    int warmup = (num_envs >= 256) ? 6 : ((num_envs >= 32) ? 12 : 64);
    for (int i = 0; i < warmup; ++i) {
        if ((i & 7) == 0) fill_actions(acts.data(), num_envs, agents, mode, i);
        d2_step_batch(batch, acts.data(), D2_ACTION_REPEAT);
    }

    const double budget_sec = (num_envs >= 512) ? 0.30 : 0.40;
    long long iterations = 0;
    double elapsed = 0.0;
    auto t0 = std::chrono::steady_clock::now();
    while (elapsed < budget_sec) {
        if ((iterations & 7) == 0) {
            fill_actions(acts.data(), num_envs, agents, mode,
                         (int)(iterations & 0x7fffffff));
        }
        d2_step_batch(batch, acts.data(), D2_ACTION_REPEAT);
        d2_reset_batch(batch, d2_get_done_ptr(batch));
        ++iterations;
        auto now = std::chrono::steady_clock::now();
        elapsed = std::chrono::duration<double>(now - t0).count();
    }
    auto t1 = std::chrono::steady_clock::now();
    elapsed = std::chrono::duration<double>(t1 - t0).count();
    if (elapsed <= 0.0) elapsed = 1e-9;
    if (iterations < 1) iterations = 1;

    double batch_sps = (double)iterations / elapsed;
    double env_sps = batch_sps * (double)num_envs;
    double tick_sps = env_sps * (double)D2_ACTION_REPEAT;
    double sim_seconds_per_sec = tick_sps * (double)D2_DT;
    /* 86400 simulated seconds per simulated day and 86400 wall seconds per day,
     * so simulated days/day equals simulated seconds/wall second. */
    double sim_days_per_day = sim_seconds_per_sec;
    double sim_years_per_day = sim_days_per_day / 365.0;

    out->mode = mode;
    out->mode_name = mode_name;
    out->agents_per_env = agents;
    out->num_envs = num_envs;
    out->iterations = iterations;
    out->elapsed_sec = elapsed;
    out->batch_steps_per_sec = batch_sps;
    out->env_steps_per_sec = env_sps;
    out->ticks_per_sec = tick_sps;
    out->sim_seconds_per_sec = sim_seconds_per_sec;
    out->sim_days_per_day = sim_days_per_day;
    out->sim_years_per_day = sim_years_per_day;

    d2_destroy_batch(batch);
    return true;
}

void print_markdown(const std::vector<BenchResult> &rows) {
    std::printf("| Mode | Envs | Agents/env | Batch steps/s | Env steps/s | Ticks/s | Sim days/day | Sim years/day |\n");
    std::printf("|---|---:|---:|---:|---:|---:|---:|---:|\n");
    for (size_t i = 0; i < rows.size(); ++i) {
        const BenchResult &r = rows[i];
        std::printf("| %s | %d | %d | %.1f | %.1f | %.1f | %.1f | %.2f |\n",
                    r.mode_name, r.num_envs, r.agents_per_env,
                    r.batch_steps_per_sec, r.env_steps_per_sec,
                    r.ticks_per_sec, r.sim_days_per_day, r.sim_years_per_day);
    }
}

void print_json(const std::vector<BenchResult> &rows) {
    std::printf("{\n");
    std::printf("  \"benchmark\": \"d2_bench_scaling\",\n");
    std::printf("  \"patch\": \"7.42\",\n");
    std::printf("  \"tick_hz\": %.1f,\n", (double)D2_TICK_HZ);
    std::printf("  \"dt\": %.9f,\n", (double)D2_DT);
    std::printf("  \"action_repeat\": %d,\n", D2_ACTION_REPEAT);
    std::printf("  \"obs_dim\": %d,\n", D2_OBS_DIM);
    std::printf("  \"host_threads\": %u,\n", (unsigned)std::thread::hardware_concurrency());
    std::printf("  \"results\": [\n");
    for (size_t i = 0; i < rows.size(); ++i) {
        const BenchResult &r = rows[i];
        std::printf("    {\"mode\": \"%s\", \"mode_id\": %d, \"agents_per_env\": %d, "
                    "\"num_envs\": %d, \"iterations\": %lld, \"elapsed_sec\": %.6f, "
                    "\"batch_steps_per_sec\": %.3f, \"env_steps_per_sec\": %.3f, "
                    "\"ticks_per_sec\": %.3f, \"sim_seconds_per_sec\": %.3f, "
                    "\"sim_days_per_day\": %.3f, \"sim_years_per_day\": %.6f}%s\n",
                    r.mode_name, r.mode, r.agents_per_env, r.num_envs,
                    r.iterations, r.elapsed_sec, r.batch_steps_per_sec,
                    r.env_steps_per_sec, r.ticks_per_sec, r.sim_seconds_per_sec,
                    r.sim_days_per_day, r.sim_years_per_day,
                    (i + 1 < rows.size()) ? "," : "");
    }
    std::printf("  ]\n}\n");
}

void print_usage(const char *argv0) {
    std::fprintf(stderr,
                 "usage: %s [--json]\n"
                 "  Sweeps batch sizes 1,4,16,64,256,512,1024 in 1v1_sf and 5v5 modes.\n"
                 "  Default output is a Markdown table; --json emits JSON for MLflow.\n",
                 argv0);
}

} /* namespace */

int main(int argc, char **argv) {
    bool json = false;
    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "--json") == 0) {
            json = true;
        } else if (std::strcmp(argv[i], "--help") == 0 ||
                   std::strcmp(argv[i], "-h") == 0) {
            print_usage(argv[0]);
            return 0;
        } else {
            std::fprintf(stderr, "error: unknown argument '%s'\n", argv[i]);
            print_usage(argv[0]);
            return 2;
        }
    }

    D2MapData map;
    d2_init_synthetic_mid_map(&map);

    const int modes[2] = {D2_MODE_1V1_SF, D2_MODE_5V5};
    const char *mode_names[2] = {"1v1_sf", "5v5"};

    std::vector<BenchResult> rows;
    rows.reserve((size_t)(2 * kNumBatchSizes));
    for (int m = 0; m < 2; ++m) {
        for (int s = 0; s < kNumBatchSizes; ++s) {
            BenchResult r;
            if (!run_bench(modes[m], mode_names[m], kBatchSizes[s], &map, &r)) {
                return 1;
            }
            rows.push_back(r);
        }
    }

    if (json) {
        print_json(rows);
    } else {
        std::printf("dota2.c CPU batch-scaling benchmark "
                    "(action_repeat=%d, tick=%dHz, obs_dim=%d)\n\n",
                    D2_ACTION_REPEAT, (int)D2_TICK_HZ, D2_OBS_DIM);
        print_markdown(rows);
    }
    return 0;
}
