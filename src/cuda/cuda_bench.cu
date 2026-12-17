/*
 * cuda_bench.cu — throughput benchmark and CPU-vs-CUDA parity harness for dota2.c
 *
 * Usage:
 *   bench_cuda                       # throughput sweep: 1024, 4096, 8192, 16384 envs
 *   bench_cuda --parity              # 64 envs x 200 steps host vs device parity check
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
 */

#include <cuda_runtime.h>

#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

#include "dota2.h"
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
/* CUDA error helper                                                         */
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
    a.cmd = (int32_t)(x % 12u);
    a.tx = -D2_MAP_HALF + (2.0f * D2_MAP_HALF) * ((float)(y & 0xFFFFu) / 65535.0f);
    a.ty = -D2_MAP_HALF + (2.0f * D2_MAP_HALF) * ((float)((y >> 16) & 0xFFFFu) / 65535.0f);
    a.target_idx = (int32_t)((x >> 8) % 16u);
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

static int run_parity(const D2MapData &map, uint32_t base_seed) {
    const int num_envs = 64;
    const int agents = 2;
    const int mode = D2_MODE_1V1_SF;
    const int steps = 200;
    const int action_repeat = D2_ACTION_REPEAT;
    const double threshold = 1e-4;

    D2Batch *batch = d2_create_batch(num_envs, mode, &map, base_seed);
    if (!batch) {
        std::fprintf(stderr, "[parity] d2_create_batch failed\n");
        return 1;
    }
    BENCH_CUDA_CHECK(cudaDeviceSynchronize());

    const size_t obs_elems = (size_t)num_envs * (size_t)agents * (size_t)D2_OBS_DIM;
    const size_t rew_elems = (size_t)num_envs * (size_t)agents;

    std::vector<D2EnvState> h_envs((size_t)num_envs);
    std::vector<float> h_obs(obs_elems, 0.0f);
    std::vector<float> h_rew(rew_elems, 0.0f);
    std::vector<uint8_t> h_done((size_t)num_envs, 0);
    std::vector<uint32_t> h_epochs((size_t)num_envs, 0);
    std::vector<D2Action> h_actions(rew_elems);

    std::vector<float> d_obs_host(obs_elems, 0.0f);
    std::vector<float> d_rew_host(rew_elems, 0.0f);
    std::vector<uint8_t> d_done_host((size_t)num_envs, 0);

    auto host_reset = [&](int i) {
        const uint32_t ep = h_epochs[(size_t)i];
        const uint32_t seed = d2_seed_for_env(base_seed, i, ep);
        h_epochs[(size_t)i] = ep + 1u;
        D2EnvState *env = &h_envs[(size_t)i];
        d2_sim_reset_env(env, &map, mode, seed);
        d2_sim_build_obs(env, &map, &h_obs[(size_t)i * (size_t)agents * (size_t)D2_OBS_DIM]);
        for (int a = 0; a < agents; ++a) h_rew[(size_t)i * (size_t)agents + (size_t)a] = 0.0f;
        h_done[(size_t)i] = 0u;
    };

    for (int i = 0; i < num_envs; ++i) host_reset(i);

    D2Action *d_actions = nullptr;
    BENCH_CUDA_CHECK(cudaMalloc((void **)&d_actions, rew_elems * sizeof(D2Action)));

    double max_obs_diff = 0.0;
    double max_rew_diff = 0.0;
    double max_done_diff = 0.0;
    size_t nan_obs = 0, nan_rew = 0;
    unsigned long long device_terminals = 0;

    auto fetch_device_outputs = [&]() {
        d2_batch_synchronize(batch);
        BENCH_CUDA_CHECK(cudaMemcpy(d_obs_host.data(), d2_get_obs_ptr(batch),
                                    obs_elems * sizeof(float), cudaMemcpyDeviceToHost));
        BENCH_CUDA_CHECK(cudaMemcpy(d_rew_host.data(), d2_get_rew_ptr(batch),
                                    rew_elems * sizeof(float), cudaMemcpyDeviceToHost));
        BENCH_CUDA_CHECK(cudaMemcpy(d_done_host.data(), d2_get_done_ptr(batch),
                                    (size_t)num_envs * sizeof(uint8_t), cudaMemcpyDeviceToHost));
    };

    /* Compare initial reset state. */
    fetch_device_outputs();
    compare_floats(h_obs.data(), d_obs_host.data(), obs_elems, &max_obs_diff, &nan_obs);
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
            d2_sim_step_env(env, &map,
                            &h_actions[(size_t)i * (size_t)agents],
                            action_repeat,
                            &h_obs[(size_t)i * (size_t)agents * (size_t)D2_OBS_DIM],
                            &h_rew[(size_t)i * (size_t)agents],
                            &h_done[(size_t)i]);
        }

        compare_floats(h_obs.data(), d_obs_host.data(), obs_elems, &max_obs_diff, &nan_obs);
        compare_floats(h_rew.data(), d_rew_host.data(), rew_elems, &max_rew_diff, &nan_rew);
        for (int i = 0; i < num_envs; ++i) {
            const double d = std::fabs((double)h_done[(size_t)i] - (double)d_done_host[(size_t)i]);
            if (d > max_done_diff) max_done_diff = d;
            if (d_done_host[(size_t)i] != 0u) ++device_terminals;
        }
    }

    BENCH_CUDA_CHECK(cudaFree(d_actions));
    d2_destroy_batch(batch);

    const bool pass = (nan_obs == 0 && nan_rew == 0 &&
                       max_obs_diff < threshold &&
                       max_rew_diff < threshold &&
                       max_done_diff < threshold);

    std::printf("=== CPU vs CUDA parity (1v1_SF, %d envs x %d steps, action_repeat=%d, seed=%u) ===\n",
                num_envs, steps, action_repeat, base_seed);
    std::printf("  max |obs diff|  = %.6e  (threshold %.1e, NaNs=%zu)\n",
                max_obs_diff, threshold, nan_obs);
    std::printf("  max |rew diff|  = %.6e  (threshold %.1e, NaNs=%zu)\n",
                max_rew_diff, threshold, nan_rew);
    std::printf("  max |done diff| = %.6e  (threshold %.1e)\n",
                max_done_diff, threshold);
    std::printf("  device terminal steps observed: %llu\n", device_terminals);
    std::printf("  PARITY: %s\n", pass ? "PASS" : "FAIL");
    return pass ? 0 : 1;
}

/* ------------------------------------------------------------------------- */
/* Throughput benchmark: device-generated actions, zero H2D, CUDA events     */
/* ------------------------------------------------------------------------- */

static void run_bench(const D2MapData &map, uint32_t base_seed, int steps, int warmup,
                      const std::vector<int> &env_sizes) {
    int device = 0;
    BENCH_CUDA_CHECK(cudaGetDevice(&device));
    cudaDeviceProp prop;
    std::memset(&prop, 0, sizeof(prop));
    BENCH_CUDA_CHECK(cudaGetDeviceProperties(&prop, device));

    const char *env_block = std::getenv("D2_CUDA_BLOCK");
    std::printf("=== dota2.c CUDA benchmark (1v1_SF, action_repeat=%d) ===\n", D2_ACTION_REPEAT);
    std::printf("GPU: %s | sm_%d%d | %d SMs | %.2f GiB global | block=%s\n",
                prop.name, prop.major, prop.minor, prop.multiProcessorCount,
                (double)prop.totalGlobalMem / (1024.0 * 1024.0 * 1024.0),
                env_block ? env_block : "default(128)");
    std::printf("%6s | %5s | %5s | %9s | %14s | %14s | %8s | %16s\n",
                "Envs", "Steps", "Blk", "Time(s)", "Env-steps/s", "Ticks/s", "VRAM MB", "Dota years/day");
    std::printf("-------+-------+-------+-----------+----------------+----------------+----------+-----------------\n");

    const uint32_t policy_seed = base_seed ^ 0xC0FFEE11u;

    for (size_t idx = 0; idx < env_sizes.size(); ++idx) {
        const int num_envs = env_sizes[idx];
        if (num_envs <= 0) continue;

        D2Batch *batch = d2_create_batch(num_envs, D2_MODE_1V1_SF, &map, base_seed);
        if (!batch) {
            std::fprintf(stderr, "[bench] failed to create batch with %d envs\n", num_envs);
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
        const double vram_mb = (double)d2_batch_vram_bytes(batch) / (1024.0 * 1024.0);

        /* Aggregate simulated game time across all parallel envs:
         * game_seconds/wall_second = env_steps/s * action_repeat / D2_TICK_HZ.
         * Convert wall-day output to Dota years (365.25 days). */
        const double game_sec_per_wall_sec = env_steps_per_sec * (double)D2_ACTION_REPEAT / (double)D2_TICK_HZ;
        const double dota_years_per_day = game_sec_per_wall_sec * 86400.0 / (365.25 * 86400.0);

        std::printf("%6d | %5d | %5d | %9.3f | %14.1f | %14.1f | %8.1f | %16.2f\n",
                    num_envs, steps, block, elapsed_s,
                    env_steps_per_sec, ticks_per_sec, vram_mb, dota_years_per_day);
        std::fflush(stdout);

        BENCH_CUDA_CHECK(cudaEventDestroy(ev_start));
        BENCH_CUDA_CHECK(cudaEventDestroy(ev_stop));
        d2_destroy_batch(batch);
    }
}

/* ------------------------------------------------------------------------- */
/* CLI                                                                       */
/* ------------------------------------------------------------------------- */

static void print_usage(const char *argv0) {
    std::printf("Usage: %s [--parity] [--steps N] [--warmup N] [--seed U] [--envs N,N,...]\n"
                "  --parity      run 64-env x 200-step CPU-vs-CUDA parity check and exit\n"
                "  --steps N     measured steps per env count in benchmark (default 100)\n"
                "  --warmup N    warmup steps per env count (default 10)\n"
                "  --seed U      base environment seed (default 12345)\n"
                "  --envs LIST   comma-separated env counts (default 1024,4096,8192,16384)\n",
                argv0);
}

int main(int argc, char **argv) {
    bool parity = false;
    int bench_steps = 100;
    int warmup = 10;
    uint32_t seed = 12345u;
    std::vector<int> env_sizes;
    env_sizes.push_back(1024);
    env_sizes.push_back(4096);
    env_sizes.push_back(8192);
    env_sizes.push_back(16384);

    for (int i = 1; i < argc; ++i) {
        if (std::strcmp(argv[i], "--parity") == 0) {
            parity = true;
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
        rc = run_parity(*map, seed);
    } else {
        run_bench(*map, seed, bench_steps, warmup, env_sizes);
    }

    delete map;
    return rc;
}
