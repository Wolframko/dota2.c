/*
 * cuda_bench.cu — throughput benchmark and CPU-vs-CUDA parity harness for dota2.c
 *
 * Usage:
 *   bench_cuda                                # 1v1_SF sweep: 1024, 4096, 8192, 16384 envs
 *   bench_cuda --mode 1                       # 5v5 sweep (same env counts)
 *   bench_cuda --mode both                    # both 1v1_SF and 5v5 sweeps
 *   bench_cuda --mode both --json             # machine-readable JSON for MLflow
 *   bench_cuda --parity                       # 1v1_SF parity (64 envs x 200 steps)
 *   bench_cuda --mode 1 --parity              # 5v5 10-hero lineup parity
 *   bench_cuda --mode both --parity           # both parity checks
 *   bench_cuda --steps 200 --warmup 20 --seed 123 --envs 1024,8192
 *
 * Throughput mode measures d2_step_batch_device() driven entirely from the GPU:
 * random actions are generated on-device into the batch action buffer, so there
 * are ZERO host<->device transfers in the timed loop. Timing uses CUDA events
 * recorded on the batch stream.
 *
 * Parity mode runs the DOTA_HD simulation on the host (nvcc host compilation of
 * the same src/sim/dota_sim.cuh) side-by-side with the CUDA backend from the
 * same seed and identical action stream, comparing obs/rew/done every step.
 * Mode 1 exercises the Stage 3 5v5 path: 10 agents/env, d2_set_lineup() with
 * D2_DEFAULT_5V5_LINEUP + d2_reset_batch(), and all action commands 0..14.
 */

#include <cuda_runtime.h>

#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <vector>

#include "dota2.h"
#include "dota2_abilities_742.h"
#include "dota_sim.cuh"

/* CUDA-native extensions implemented in dota_cuda.cu */
extern "C" void d2_step_batch_device(D2Batch *batch, const D2Action *d_actions, int action_repeat);
extern "C" void d2_fill_random_actions_device(D2Batch *batch, uint32_t policy_seed,
                                              uint32_t step_idx);
extern "C" D2Action *d2_get_action_ptr(D2Batch *batch);
extern "C" void d2_batch_synchronize(D2Batch *batch);
extern "C" cudaStream_t d2_batch_get_stream(D2Batch *batch);
extern "C" size_t d2_batch_vram_bytes(const D2Batch *batch);
extern "C" int d2_batch_block_size(const D2Batch *batch);
extern "C" uint32_t d2_seed_for_env(uint32_t base_seed, int env_idx, uint32_t epoch);

/* ------------------------------------------------------------------------- */
/* CUDA error / JSON helpers                                                 */
/* ------------------------------------------------------------------------- */

static void bench_cuda_fail(cudaError_t err, const char *expr, int line) {
    std::fprintf(stderr, "[bench_cuda] CUDA error at line %d in `%s`: %s (%d)\n",
                 line, expr, cudaGetErrorString(err), (int)err);
    std::exit(1);
}

#define BENCH_CUDA_CHECK(call)                                                \
    do {                                                                      \
        cudaError_t bench_err__ = (call);                                     \
        if (bench_err__ != cudaSuccess) {                                     \
            bench_cuda_fail(bench_err__, #call, __LINE__);                    \
        }                                                                     \
    } while (0)

static const char *mode_name(int mode) {
    return (mode == D2_MODE_5V5) ? "5v5" : "1v1_SF";
}

static void json_print_string(FILE *out, const char *s) {
    std::fputc('"', out);
    for (const unsigned char *p = (const unsigned char *)s; p && *p; ++p) {
        switch (*p) {
            case '"':  std::fputs("\\\"", out); break;
            case '\\': std::fputs("\\\\", out); break;
            case '\b': std::fputs("\\b", out); break;
            case '\f': std::fputs("\\f", out); break;
            case '\n': std::fputs("\\n", out); break;
            case '\r': std::fputs("\\r", out); break;
            case '\t': std::fputs("\\t", out); break;
            default:
                if (*p < 0x20u) {
                    std::fprintf(out, "\\u%04x", (unsigned int)*p);
                } else {
                    std::fputc((int)*p, out);
                }
                break;
        }
    }
    std::fputc('"', out);
}

static void format_timestamp_utc(char *buf, size_t buf_size) {
    const std::time_t now = std::time(nullptr);
    std::tm tmv;
    std::memset(&tmv, 0, sizeof(tmv));
#if defined(_WIN32)
    gmtime_s(&tmv, &now);
#else
    gmtime_r(&now, &tmv);
#endif
    if (std::strftime(buf, buf_size, "%Y-%m-%dT%H:%M:%SZ", &tmv) == 0 && buf_size > 0) {
        buf[0] = '\0';
    }
}

struct GpuInfo {
    char name[256];
    int major;
    int minor;
    int sms;
    double global_mem_gib;
};

static GpuInfo query_gpu_info(void) {
    GpuInfo info;
    std::memset(&info, 0, sizeof(info));
    int device = 0;
    BENCH_CUDA_CHECK(cudaGetDevice(&device));
    cudaDeviceProp prop;
    std::memset(&prop, 0, sizeof(prop));
    BENCH_CUDA_CHECK(cudaGetDeviceProperties(&prop, device));
    std::snprintf(info.name, sizeof(info.name), "%s", prop.name);
    info.major = prop.major;
    info.minor = prop.minor;
    info.sms = prop.multiProcessorCount;
    info.global_mem_gib = (double)prop.totalGlobalMem / (1024.0 * 1024.0 * 1024.0);
    return info;
}

/* ------------------------------------------------------------------------- */
/* Host parity action generator (deterministic, shared by host & device)     */
/* ------------------------------------------------------------------------- */

static inline uint32_t bench_mix32(uint32_t x) {
    x += 0x9E3779B9u;
    x = (x ^ (x >> 16)) * 0x85EBCA6Bu;
    x = (x ^ (x >> 13)) * 0xC2B2AE35u;
    return x ^ (x >> 16);
}

static D2Action parity_make_action(uint32_t seed, uint32_t step, int env, int agent) {
    uint32_t x = seed
               ^ ((uint32_t)(env + 1) * 0x9E3779B1u)
               ^ ((uint32_t)(agent + 1) * 0x85EBCA6Bu)
               ^ ((step + 1u) * 0xC2B2AE35u);
    x ^= x >> 16;
    x *= 0x7FEB352Du;
    x ^= x >> 15;
    x *= 0x846CA68Bu;
    x ^= x >> 16;

    uint32_t y = bench_mix32(x ^ 0x5A5A5A5Au);

    D2Action a;
    /* Cover the full Real Dota 2 command set 0..23 (NOOP .. SELL/DISASSEMBLE). */
    a.cmd = (int32_t)(x % (uint32_t)D2_NUM_CMD_FULL);
    a.tx = -D2_MAP_HALF + (2.0f * D2_MAP_HALF) * ((float)(y & 0xFFFFu) / 65535.0f);
    a.ty = -D2_MAP_HALF + (2.0f * D2_MAP_HALF) * ((float)((y >> 16) & 0xFFFFu) / 65535.0f);
    if (a.cmd == D2_CMD_USE_ITEM) {
        a.target_idx = (int32_t)(y % 9u);       /* main 0..5, neutral/consumables */
    } else if (a.cmd == D2_CMD_BUY_ITEM) {
        a.target_idx = (int32_t)(1u + (y % 66u)); /* 1..66 core + 308-item shop */
    } else if (a.cmd == D2_CMD_PLACE_WARD) {
        a.target_idx = (int32_t)(y % 2u);       /* observer, sentry */
    } else if (a.cmd == D2_CMD_LEVEL_UP) {
        a.target_idx = (int32_t)(y % 13u);      /* Q/W/E/R/stats + 8 talents (5..12) */
    } else if (a.cmd == D2_CMD_COURIER) {
        a.target_idx = (int32_t)(y % 4u);
    } else if (a.cmd == D2_CMD_TOGGLE_ITEM_CMD) {
        a.target_idx = (int32_t)(y % 6u);
    } else if (a.cmd == D2_CMD_SWAP_SLOT_CMD) {
        a.target_idx = (int32_t)(y % 9u);
    } else if (a.cmd == D2_CMD_INTERACT_CMD) {
        a.target_idx = (int32_t)(y % 16u);
    } else {
        a.target_idx = (int32_t)(y % 64u);      /* hero/creep/tower/objective index */
    }
    return a;
}

static void compare_floats(const float *ref, const float *got, size_t n,
                           double *max_diff, size_t *nan_count) {
    for (size_t i = 0; i < n; ++i) {
        const float a = ref[i];
        const float b = got[i];
        if (std::isnan(a) || std::isnan(b)) {
            ++(*nan_count);
            continue;
        }
        const double d = std::fabs((double)a - (double)b);
        if (d > *max_diff) *max_diff = d;
    }
}

/* ------------------------------------------------------------------------- */
/* Parity check: host reference vs CUDA batch                                */
/* ------------------------------------------------------------------------- */

struct ParityResult {
    int mode;
    int num_envs;
    int agents;
    int steps;
    int action_repeat;
    uint32_t seed;
    double max_obs_diff;
    double max_entity_obs_diff;
    double max_rew_diff;
    double max_done_diff;
    size_t nan_obs;
    size_t nan_entity_obs;
    size_t nan_rew;
    unsigned long long device_terminals;
    double threshold;
    bool pass;
};

static ParityResult run_parity(const D2MapData &map, uint32_t base_seed, int mode) {
    ParityResult res;
    std::memset(&res, 0, sizeof(res));
    res.mode = mode;
    res.num_envs = 64;
    res.agents = d2_sim_agents_per_env(mode);
    res.steps = 200;
    res.action_repeat = D2_ACTION_REPEAT;
    res.seed = base_seed;
    res.threshold = 1e-4;

    const int num_envs = res.num_envs;
    const int agents = res.agents;
    const int steps = res.steps;
    const int action_repeat = res.action_repeat;
    const double threshold = res.threshold;
    const bool is_5v5 = (mode == D2_MODE_5V5);

    D2Batch *batch = d2_create_batch(num_envs, mode, &map, base_seed);
    if (!batch) {
        std::fprintf(stderr, "[parity] d2_create_batch failed (mode=%s, envs=%d)\n",
                     mode_name(mode), num_envs);
        res.pass = false;
        return res;
    }
    /* Explicitly program the lineup and reset all envs through the public
     * d2_set_lineup + d2_reset_batch path so the draft is deterministic in
     * both modes (5v5 uses D2_DEFAULT_5V5_LINEUP; 1v1 uses zeros -> SF). */
    int32_t parity_lineup[D2_MAX_HEROES];
    for (int k = 0; k < D2_MAX_HEROES; ++k) {
        parity_lineup[k] = is_5v5 ? D2_DEFAULT_5V5_LINEUP[k] : 0;
    }
    d2_set_lineup(batch, parity_lineup);
    d2_reset_batch(batch, nullptr);
    d2_enable_entity_obs(batch, 1);
    BENCH_CUDA_CHECK(cudaDeviceSynchronize());

    const size_t obs_elems = (size_t)num_envs * (size_t)agents * (size_t)D2_OBS_DIM;
    const size_t eobs_elems = (size_t)num_envs * (size_t)agents * (size_t)D2_ENTITY_OBS_DIM;
    const size_t rew_elems = (size_t)num_envs * (size_t)agents;

    std::vector<D2EnvState> h_envs((size_t)num_envs);
    std::memset(h_envs.data(), 0, h_envs.size() * sizeof(D2EnvState));
    std::vector<float> h_obs(obs_elems, 0.0f);
    std::vector<float> h_eobs(eobs_elems, 0.0f);
    std::vector<float> h_rew(rew_elems, 0.0f);
    std::vector<uint8_t> h_done((size_t)num_envs, 0);
    std::vector<uint32_t> h_epochs((size_t)num_envs, 0);
    std::vector<D2Action> h_actions(rew_elems);

    std::vector<float> d_obs_host(obs_elems, 0.0f);
    std::vector<float> d_eobs_host(eobs_elems, 0.0f);
    std::vector<float> d_rew_host(rew_elems, 0.0f);
    std::vector<uint8_t> d_done_host((size_t)num_envs, 0);

    for (int i = 0; i < num_envs; ++i) {
        for (int k = 0; k < D2_MAX_HEROES; ++k) {
            h_envs[(size_t)i].lineup[k] = parity_lineup[k];
        }
    }

    auto host_reset = [&](int i) {
        const uint32_t ep = h_epochs[(size_t)i];
        const uint32_t seed = d2_seed_for_env(base_seed, i, ep);
        h_epochs[(size_t)i] = ep + 1u;
        D2EnvState *env = &h_envs[(size_t)i];
        d2_sim_reset_env(env, &map, mode, seed);
        d2_sim_build_obs(env, &map, &h_obs[(size_t)i * (size_t)agents * (size_t)D2_OBS_DIM]);
        d2_sim_build_entity_obs(env, &map, &h_eobs[(size_t)i * (size_t)agents * (size_t)D2_ENTITY_OBS_DIM]);
        for (int a = 0; a < agents; ++a) h_rew[(size_t)i * (size_t)agents + (size_t)a] = 0.0f;
        h_done[(size_t)i] = 0u;
    };

    for (int i = 0; i < num_envs; ++i) {
        /* d2_create_batch resets once from epoch 0; the public lineup reset
         * above resets a second time from epoch 1. Mirror both host resets. */
        host_reset(i);
        host_reset(i);
    }

    D2Action *d_actions = nullptr;
    BENCH_CUDA_CHECK(cudaMalloc((void **)&d_actions, rew_elems * sizeof(D2Action)));

    double max_obs_diff = 0.0;
    double max_entity_obs_diff = 0.0;
    double max_rew_diff = 0.0;
    double max_done_diff = 0.0;
    size_t nan_obs = 0, nan_entity_obs = 0, nan_rew = 0;
    unsigned long long device_terminals = 0;

    auto fetch_device_outputs = [&]() {
        d2_batch_synchronize(batch);
        BENCH_CUDA_CHECK(cudaMemcpy(d_obs_host.data(), d2_get_obs_ptr(batch),
                                    obs_elems * sizeof(float), cudaMemcpyDeviceToHost));
        BENCH_CUDA_CHECK(cudaMemcpy(d_eobs_host.data(), d2_get_entity_obs_ptr(batch),
                                    eobs_elems * sizeof(float), cudaMemcpyDeviceToHost));
        BENCH_CUDA_CHECK(cudaMemcpy(d_rew_host.data(), d2_get_rew_ptr(batch),
                                    rew_elems * sizeof(float), cudaMemcpyDeviceToHost));
        BENCH_CUDA_CHECK(cudaMemcpy(d_done_host.data(), d2_get_done_ptr(batch),
                                    (size_t)num_envs * sizeof(uint8_t), cudaMemcpyDeviceToHost));
    };

    /* Compare initial reset state. */
    fetch_device_outputs();
    compare_floats(h_obs.data(), d_obs_host.data(), obs_elems, &max_obs_diff, &nan_obs);
    compare_floats(h_eobs.data(), d_eobs_host.data(), eobs_elems, &max_entity_obs_diff, &nan_entity_obs);
    compare_floats(h_rew.data(), d_rew_host.data(), rew_elems, &max_rew_diff, &nan_rew);
    for (int i = 0; i < num_envs; ++i) {
        const double d = std::fabs((double)h_done[(size_t)i] - (double)d_done_host[(size_t)i]);
        if (d > max_done_diff) max_done_diff = d;
    }

    for (int step = 0; step < steps; ++step) {
        for (int i = 0; i < num_envs; ++i) {
            for (int a = 0; a < agents; ++a) {
                h_actions[(size_t)i * (size_t)agents + (size_t)a] =
                    parity_make_action(base_seed, (uint32_t)step, i, a);
            }
        }

        BENCH_CUDA_CHECK(cudaMemcpy(d_actions, h_actions.data(), rew_elems * sizeof(D2Action),
                                    cudaMemcpyHostToDevice));
        d2_step_batch_device(batch, d_actions, action_repeat);
        fetch_device_outputs();

        for (int i = 0; i < num_envs; ++i) {
            if (h_done[(size_t)i] != 0u) host_reset(i);
            D2EnvState *env = &h_envs[(size_t)i];
            d2_sim_step_env_ex(env, &map,
                               &h_actions[(size_t)i * (size_t)agents],
                               action_repeat,
                               &h_obs[(size_t)i * (size_t)agents * (size_t)D2_OBS_DIM],
                               &h_eobs[(size_t)i * (size_t)agents * (size_t)D2_ENTITY_OBS_DIM],
                               &h_rew[(size_t)i * (size_t)agents],
                               &h_done[(size_t)i]);
        }

        compare_floats(h_obs.data(), d_obs_host.data(), obs_elems, &max_obs_diff, &nan_obs);
        compare_floats(h_eobs.data(), d_eobs_host.data(), eobs_elems, &max_entity_obs_diff, &nan_entity_obs);
        compare_floats(h_rew.data(), d_rew_host.data(), rew_elems, &max_rew_diff, &nan_rew);
        for (int i = 0; i < num_envs; ++i) {
            const double d = std::fabs((double)h_done[(size_t)i] - (double)d_done_host[(size_t)i]);
            if (d > max_done_diff) max_done_diff = d;
            if (d_done_host[(size_t)i] != 0u) ++device_terminals;
        }
    }

    BENCH_CUDA_CHECK(cudaFree(d_actions));
    d2_destroy_batch(batch);

    res.max_obs_diff = max_obs_diff;
    res.max_entity_obs_diff = max_entity_obs_diff;
    res.max_rew_diff = max_rew_diff;
    res.max_done_diff = max_done_diff;
    res.nan_obs = nan_obs;
    res.nan_entity_obs = nan_entity_obs;
    res.nan_rew = nan_rew;
    res.device_terminals = device_terminals;
    res.pass = (nan_obs == 0 && nan_entity_obs == 0 && nan_rew == 0 &&
                max_obs_diff < threshold &&
                max_entity_obs_diff < threshold &&
                max_rew_diff < threshold &&
                max_done_diff < threshold);
    return res;
}

static void print_parity_human(const ParityResult &r) {
    std::printf("=== CPU vs CUDA parity (%s, %d envs x %d steps, action_repeat=%d, seed=%u) ===\n",
                mode_name(r.mode), r.num_envs, r.steps, r.action_repeat, r.seed);
    if (r.mode == D2_MODE_5V5) {
        std::printf("  lineup: D2_DEFAULT_5V5_LINEUP (%d agents/env), cmds 0..14\n",
                    r.agents);
    } else {
        std::printf("  lineup: default Shadow Fiend (1v1 slots 0/5), agents/env: %d, cmds 0..14\n",
                    r.agents);
    }
    std::printf("  max |obs diff|  = %.6e  (threshold %.1e, NaNs=%zu)\n",
                r.max_obs_diff, r.threshold, r.nan_obs);
    std::printf("  max |rew diff|  = %.6e  (threshold %.1e, NaNs=%zu)\n",
                r.max_rew_diff, r.threshold, r.nan_rew);
    std::printf("  max |done diff| = %.6e  (threshold %.1e)\n",
                r.max_done_diff, r.threshold);
    std::printf("  device terminal steps observed: %llu\n", r.device_terminals);
    std::printf("  PARITY: %s\n", r.pass ? "PASS" : "FAIL");
}

/* ------------------------------------------------------------------------- */
/* Throughput benchmark: device-generated actions, zero H2D, CUDA events     */
/* ------------------------------------------------------------------------- */

struct BenchRow {
    int mode;
    int num_envs;
    int steps;
    int block;
    double elapsed_s;
    double env_steps_per_sec;
    double ticks_per_sec;
    size_t vram_bytes;
    double vram_mb;
    double dota_years_per_day;
};

static void run_bench(const D2MapData &map, uint32_t base_seed, int steps, int warmup,
                      const std::vector<int> &modes, const std::vector<int> &env_sizes,
                      bool json_output, std::vector<BenchRow> &rows) {
    const GpuInfo gpu = query_gpu_info();
    const char *env_block = std::getenv("D2_CUDA_BLOCK");

    if (!json_output) {
        std::printf("GPU: %s | sm_%d%d | %d SMs | %.2f GiB global | block=%s\n",
                    gpu.name, gpu.major, gpu.minor, gpu.sms, gpu.global_mem_gib,
                    env_block ? env_block : "default(128)");
    }

    const uint32_t policy_seed = base_seed ^ 0xC0FFEE11u;

    for (size_t mi = 0; mi < modes.size(); ++mi) {
        const int mode = modes[mi];
        if (!json_output) {
            std::printf("=== dota2.c CUDA benchmark (%s, action_repeat=%d) ===\n",
                        mode_name(mode), D2_ACTION_REPEAT);
            std::printf("%6s | %5s | %5s | %9s | %14s | %14s | %8s | %16s\n",
                        "Envs", "Steps", "Blk", "Time(s)", "Env-steps/s", "Ticks/s",
                        "VRAM MB", "Dota years/day");
            std::printf("-------+-------+-------+-----------+----------------+----------------+----------+-----------------\n");
        }

        for (size_t idx = 0; idx < env_sizes.size(); ++idx) {
            const int num_envs = env_sizes[idx];
            if (num_envs <= 0) continue;

            D2Batch *batch = d2_create_batch(num_envs, mode, &map, base_seed);
            if (!batch) {
                std::fprintf(stderr, "[bench] failed to create batch (%s, %d envs)\n",
                             mode_name(mode), num_envs);
                continue;
            }
            const int block = d2_batch_block_size(batch);

            /* Warmup: device-side action generation + zero-copy device step. */
            for (int s = 0; s < warmup; ++s) {
                d2_fill_random_actions_device(batch, policy_seed, (uint32_t)s);
                d2_step_batch_device(batch, d2_get_action_ptr(batch), D2_ACTION_REPEAT);
            }
            d2_batch_synchronize(batch);

            cudaEvent_t ev_start = nullptr;
            cudaEvent_t ev_stop = nullptr;
            BENCH_CUDA_CHECK(cudaEventCreate(&ev_start));
            BENCH_CUDA_CHECK(cudaEventCreate(&ev_stop));

            cudaStream_t stream = d2_batch_get_stream(batch);
            BENCH_CUDA_CHECK(cudaEventRecord(ev_start, stream));
            for (int s = 0; s < steps; ++s) {
                /* Actions generated on GPU into the batch action buffer; step runs
                 * directly on device actions via d2_step_batch_device (no H2D). */
                d2_fill_random_actions_device(batch, policy_seed, (uint32_t)(warmup + s));
                d2_step_batch_device(batch, d2_get_action_ptr(batch), D2_ACTION_REPEAT);
            }
            BENCH_CUDA_CHECK(cudaEventRecord(ev_stop, stream));
            BENCH_CUDA_CHECK(cudaEventSynchronize(ev_stop));

            float elapsed_ms = 0.0f;
            BENCH_CUDA_CHECK(cudaEventElapsedTime(&elapsed_ms, ev_start, ev_stop));
            const double elapsed_s = (double)elapsed_ms / 1000.0;
            const double env_steps = (double)num_envs * (double)steps;
            const double env_steps_per_sec = (elapsed_s > 0.0) ? (env_steps / elapsed_s) : 0.0;
            const double ticks_per_sec = env_steps_per_sec * (double)D2_ACTION_REPEAT;
            const size_t vram_bytes = d2_batch_vram_bytes(batch);
            const double vram_mb = (double)vram_bytes / (1024.0 * 1024.0);

            /* Aggregate simulated game time across all parallel envs:
             * game_seconds/wall_second = env_steps/s * action_repeat / D2_TICK_HZ.
             * Convert wall-day output to Dota years (365.25 days). */
            const double game_sec_per_wall_sec =
                env_steps_per_sec * (double)D2_ACTION_REPEAT / (double)D2_TICK_HZ;
            const double dota_years_per_day =
                game_sec_per_wall_sec * 86400.0 / (365.25 * 86400.0);

            BenchRow row;
            row.mode = mode;
            row.num_envs = num_envs;
            row.steps = steps;
            row.block = block;
            row.elapsed_s = elapsed_s;
            row.env_steps_per_sec = env_steps_per_sec;
            row.ticks_per_sec = ticks_per_sec;
            row.vram_bytes = vram_bytes;
            row.vram_mb = vram_mb;
            row.dota_years_per_day = dota_years_per_day;
            rows.push_back(row);

            if (!json_output) {
                std::printf("%6d | %5d | %5d | %9.3f | %14.1f | %14.1f | %8.1f | %16.2f\n",
                            num_envs, steps, block, elapsed_s,
                            env_steps_per_sec, ticks_per_sec, vram_mb, dota_years_per_day);
                std::fflush(stdout);
            }

            BENCH_CUDA_CHECK(cudaEventDestroy(ev_start));
            BENCH_CUDA_CHECK(cudaEventDestroy(ev_stop));
            d2_destroy_batch(batch);
        }
    }
}

/* ------------------------------------------------------------------------- */
/* CLI                                                                       */
/* ------------------------------------------------------------------------- */

static void print_usage(const char *argv0) {
    std::printf("Usage: %s [--parity] [--mode 0|1|both] [--json]\n"
                "          [--steps N] [--warmup N] [--seed U] [--envs N,N,...]\n"
                "  --parity      run 64-env x 200-step CPU-vs-CUDA parity check and exit\n"
                "  --mode M      0 = 1v1_SF (default), 1 = 5v5 (10-hero lineup), both = both\n"
                "  --json        emit machine-readable JSON to stdout (for MLflow); human\n"
                "                tables are suppressed\n"
                "  --steps N     measured steps per env count in benchmark (default 100)\n"
                "  --warmup N    warmup steps per env count (default 10)\n"
                "  --seed U      base environment seed (default 12345)\n"
                "  --envs LIST   comma-separated env counts (default 1024,4096,8192,16384)\n",
                argv0);
}

static bool parse_mode_arg(const char *s, std::vector<int> &modes) {
    if (std::strcmp(s, "0") == 0) {
        modes.clear();
        modes.push_back(D2_MODE_1V1_SF);
        return true;
    }
    if (std::strcmp(s, "1") == 0) {
        modes.clear();
        modes.push_back(D2_MODE_5V5);
        return true;
    }
    if (std::strcmp(s, "both") == 0) {
        modes.clear();
        modes.push_back(D2_MODE_1V1_SF);
        modes.push_back(D2_MODE_5V5);
        return true;
    }
    return false;
}

static const char *modes_label(const std::vector<int> &modes) {
    if (modes.size() == 1) return mode_name(modes[0]);
    return "both";
}

int main(int argc, char **argv) {
    bool parity = false;
    bool json_output = false;
    int bench_steps = 100;
    int warmup = 10;
    uint32_t seed = 12345u;
    std::vector<int> env_sizes;
    env_sizes.push_back(1024);
    env_sizes.push_back(4096);
    env_sizes.push_back(8192);
    env_sizes.push_back(16384);
    std::vector<int> modes;
    modes.push_back(D2_MODE_1V1_SF); /* default mode 0: 1v1_SF */

    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "--parity") == 0) {
            parity = true;
        } else if (std::strcmp(argv[i], "--json") == 0) {
            json_output = true;
        } else if (std::strcmp(argv[i], "--mode") == 0) {
            if (i + 1 >= argc) {
                std::fprintf(stderr, "--mode requires 0, 1, or both\n");
                return 2;
            }
            if (!parse_mode_arg(argv[++i], modes)) {
                std::fprintf(stderr, "Invalid --mode value: %s (expected 0, 1, or both)\n",
                             argv[i]);
                return 2;
            }
        } else if (std::strcmp(argv[i], "--steps") == 0 && i + 1 < argc) {
            bench_steps = std::atoi(argv[++i]);
        } else if (std::strcmp(argv[i], "--warmup") == 0 && i + 1 < argc) {
            warmup = std::atoi(argv[++i]);
        } else if (std::strcmp(argv[i], "--seed") == 0 && i + 1 < argc) {
            seed = (uint32_t)std::strtoul(argv[++i], nullptr, 10);
        } else if (std::strcmp(argv[i], "--envs") == 0 && i + 1 < argc) {
            std::vector<int> parsed;
            const char *p = argv[++i];
            while (*p != '\0') {
                char *end = nullptr;
                const long v = std::strtol(p, &end, 10);
                if (end == p) break;
                if (v > 0) parsed.push_back((int)v);
                if (*end == ',') {
                    p = end + 1;
                } else {
                    p = end;
                }
            }
            if (!parsed.empty()) env_sizes = parsed;
        } else if (std::strcmp(argv[i], "--help") == 0 || std::strcmp(argv[i], "-h") == 0) {
            print_usage(argv[0]);
            return 0;
        } else {
            std::fprintf(stderr, "Unknown or incomplete argument: %s\n", argv[i]);
            print_usage(argv[0]);
            return 2;
        }
    }

    if (bench_steps <= 0) {
        std::fprintf(stderr, "--steps must be > 0\n");
        return 2;
    }
    if (warmup < 0) warmup = 0;

    D2MapData *map = new D2MapData();
    d2_init_synthetic_mid_map(map);

    int rc = 0;
    if (parity) {
        std::vector<ParityResult> results;
        bool all_pass = true;
        for (size_t i = 0; i < modes.size(); ++i) {
            ParityResult r = run_parity(*map, seed, modes[i]);
            results.push_back(r);
            all_pass = all_pass && r.pass;
            if (!json_output) print_parity_human(r);
        }
        if (json_output) {
            std::printf("{\"tool\":\"bench_cuda\",\"check\":\"parity\",\"mode\":");
            json_print_string(stdout, modes_label(modes));
            std::printf(",\"threshold\":%.1e,\"seed\":%u,\"action_repeat\":%d,\"pass\":%s,\"results\":[",
                        results.empty() ? 1e-4 : results[0].threshold,
                        seed, D2_ACTION_REPEAT, all_pass ? "true" : "false");
            for (size_t i = 0; i < results.size(); ++i) {
                const ParityResult &r = results[i];
                if (i > 0) std::printf(",");
                std::printf("{\"mode\":");
                json_print_string(stdout, mode_name(r.mode));
                std::printf(",\"mode_id\":%d,\"num_envs\":%d,\"agents_per_env\":%d,"
                            "\"steps\":%d,\"action_repeat\":%d,\"seed\":%u,"
                            "\"lineup\":",
                            r.mode, r.num_envs, r.agents, r.steps, r.action_repeat, r.seed);
                json_print_string(stdout,
                                  r.mode == D2_MODE_5V5 ? "D2_DEFAULT_5V5_LINEUP" : "default");
                std::printf(",\"action_cmds\":\"0..23\",\"max_obs_diff\":%.6e,"
                            "\"max_entity_obs_diff\":%.6e,"
                            "\"max_rew_diff\":%.6e,\"max_done_diff\":%.6e,"
                            "\"nan_obs\":%zu,\"nan_entity_obs\":%zu,\"nan_rew\":%zu,"
                            "\"device_terminals\":%llu,\"threshold\":%.1e,\"pass\":%s}",
                            r.max_obs_diff, r.max_entity_obs_diff, r.max_rew_diff, r.max_done_diff,
                            r.nan_obs, r.nan_entity_obs, r.nan_rew, r.device_terminals, r.threshold,
                            r.pass ? "true" : "false");
            }
            std::printf("]}\n");
        }
        rc = all_pass ? 0 : 1;
    } else {
        std::vector<BenchRow> rows;
        run_bench(*map, seed, bench_steps, warmup, modes, env_sizes, json_output, rows);
        if (json_output) {
            const GpuInfo gpu = query_gpu_info();
            char timestamp[32];
            format_timestamp_utc(timestamp, sizeof(timestamp));
            const char *env_block = std::getenv("D2_CUDA_BLOCK");
            std::printf("{\"tool\":\"bench_cuda\",\"mode\":");
            json_print_string(stdout, modes_label(modes));
            std::printf(",\"timestamp_utc\":");
            json_print_string(stdout, timestamp);
            std::printf(",\"action_repeat\":%d,\"tick_hz\":%.1f,"
                        "\"steps\":%d,\"warmup\":%d,\"seed\":%u,"
                        "\"gpu\":{\"name\":",
                        D2_ACTION_REPEAT, (double)D2_TICK_HZ, bench_steps, warmup, seed);
            json_print_string(stdout, gpu.name);
            std::printf(",\"sm\":\"%d%d\",\"sms\":%d,\"global_mem_gib\":%.2f,"
                        "\"block_env\":",
                        gpu.major, gpu.minor, gpu.sms, gpu.global_mem_gib);
            if (env_block && env_block[0] != '\0') {
                json_print_string(stdout, env_block);
            } else {
                json_print_string(stdout, "default");
            }
            std::printf("},\"results\":[");
            for (size_t i = 0; i < rows.size(); ++i) {
                const BenchRow &r = rows[i];
                if (i > 0) std::printf(",");
                std::printf("{\"mode\":");
                json_print_string(stdout, mode_name(r.mode));
                std::printf(",\"mode_id\":%d,\"num_envs\":%d,\"steps\":%d,"
                            "\"block\":%d,\"elapsed_s\":%.6f,"
                            "\"env_steps_per_sec\":%.3f,\"ticks_per_sec\":%.3f,"
                            "\"vram_bytes\":%llu,\"vram_mb\":%.3f,"
                            "\"dota_years_per_day\":%.4f}",
                            r.mode, r.num_envs, r.steps, r.block, r.elapsed_s,
                            r.env_steps_per_sec, r.ticks_per_sec,
                            (unsigned long long)r.vram_bytes, r.vram_mb,
                            r.dota_years_per_day);
            }
            std::printf("]}\n");
        }
    }

    delete map;
    return rc;
}
