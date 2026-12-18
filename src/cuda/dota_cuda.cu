/*
 * dota_cuda.cu — GPU-native CUDA backend for dota2.c
 *
 * Implements the full C ABI from include/dota2.h on top of the DOTA_HD
 * simulation contract in src/sim/dota_sim.cuh:
 *
 *   d2_sim_reset_env(D2EnvState*, const D2MapData*, int mode, uint32_t seed)
 *   d2_sim_build_obs(const D2EnvState*, const D2MapData*, float *obs_out)
 *   d2_sim_step_env(D2EnvState*, const D2MapData*, const D2Action*, int repeat,
 *                   float *obs_out, float *rew_out, uint8_t *done_out)
 *
 * Design:
 *   - One CUDA thread owns one whole environment (D2EnvState, ~8.4 KB).
 *   - The map (D2MapData, ~213 KB) is uploaded once to device global memory
 *     and passed to kernels as `const D2MapData * __restrict__` (read-only,
 *     cached through the read-only/L1 path; never copied into registers).
 *   - Batch buffers are contiguous device arrays:
 *       d_envs    [num_envs]                      D2EnvState
 *       d_obs     [num_envs, agents, D2_OBS_DIM]  float
 *       d_rew     [num_envs, agents]              float
 *       d_done    [num_envs]                      uint8_t
 *       d_actions [num_envs, agents]              D2Action (device staging)
 *   - All work runs on a per-batch non-blocking cudaStream_t. The host-pointer
 *     entry point d2_step_batch() performs an async H2D copy of actions then
 *     synchronizes the stream (because caller-owned host memory may go away).
 *     The zero-copy entry point d2_step_batch_device() launches the step kernel
 *     directly on caller-supplied device actions with NO host<->device copies.
 *   - Auto-reset (enabled by default): if d_done[env] == 1 at the start of a
 *     step, that env is reset from the deterministic per-env seed stream and
 *     then stepped. The step that produced done already returned its terminal
 *     obs/reward/done; auto-reset only happens on the following step.
 *   - The map helpers (synthetic map + .d2map load/save) are implemented here
 *     so libdota2_cuda.so is completely self-contained.
 */

#include <cuda_runtime.h>

#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <new>

#include "dota2.h"
#include "dota_sim.cuh"

#ifndef D2_CUDA_DEFAULT_BLOCK_SIZE
#define D2_CUDA_DEFAULT_BLOCK_SIZE 128
#endif

#define D2_CUDA_MAX_BLOCK_SIZE 256

/* ------------------------------------------------------------------------- */
/* CUDA error checking                                                       */
/* ------------------------------------------------------------------------- */

static int d2_cuda_error_impl(cudaError_t err, const char *expr, const char *file, int line) {
    if (err == cudaSuccess) return 0;
    std::fprintf(stderr, "[dota2.c/cuda] CUDA error at %s:%d in `%s`: %s (%d)\n",
                 file, line, expr, cudaGetErrorString(err), (int)err);
    return -1;
}

#define D2_CUDA_CHECK(call)                                                    \
    do {                                                                       \
        if (d2_cuda_error_impl((call), #call, __FILE__, __LINE__) != 0) abort(); \
    } while (0)

#define D2_CUDA_TRY(call) (d2_cuda_error_impl((call), #call, __FILE__, __LINE__) == 0)

#define D2_CUDA_CHECK_SOFT(call)                                               \
    do {                                                                       \
        cudaError_t d2_err__ = (call);                                         \
        if (d2_err__ != cudaSuccess) {                                         \
            std::fprintf(stderr, "[dota2.c/cuda] warning: `%s` at %s:%d: %s\n", \
                         #call, __FILE__, __LINE__, cudaGetErrorString(d2_err__)); \
        }                                                                      \
    } while (0)

/* ------------------------------------------------------------------------- */
/* Deterministic seed derivation (shared with host parity harness)           */
/* ------------------------------------------------------------------------- */

extern "C" __host__ __device__ uint32_t d2_seed_for_env(uint32_t base_seed, int env_idx, uint32_t epoch) {
    uint32_t x = base_seed
               ^ ((uint32_t)(env_idx + 1) * 0x9E3779B1u)
               ^ ((epoch + 1u) * 0x85EBCA6Bu);
    x ^= x >> 16;
    x *= 0x7FEB352Du;
    x ^= x >> 15;
    x *= 0x846CA68Bu;
    x ^= x >> 16;
    return (x != 0u) ? x : 0x6D2B79F5u;
}

/* ------------------------------------------------------------------------- */
/* Self-contained map helpers (synthetic arena + .d2map load/save)           */
/* ------------------------------------------------------------------------- */

static const float D2_SYNTH_RAD_FOUNTAIN_X = -7100.0f;
static const float D2_SYNTH_RAD_FOUNTAIN_Y = -7100.0f;
static const float D2_SYNTH_DIRE_FOUNTAIN_X = 7100.0f;
static const float D2_SYNTH_DIRE_FOUNTAIN_Y = 7100.0f;
static const float D2_SYNTH_RAD_MID_T1_X = -2600.0f;
static const float D2_SYNTH_RAD_MID_T1_Y = -2600.0f;
static const float D2_SYNTH_DIRE_MID_T1_X = 2600.0f;
static const float D2_SYNTH_DIRE_MID_T1_Y = 2600.0f;
static const float D2_SYNTH_RUNE_TOP_X = -1800.0f;
static const float D2_SYNTH_RUNE_TOP_Y = 1800.0f;
static const float D2_SYNTH_RUNE_BOT_X = 1800.0f;
static const float D2_SYNTH_RUNE_BOT_Y = -1800.0f;

static inline float d2_synth_cell_center(int idx) {
    return -D2_MAP_HALF + ((float)idx + 0.5f) * D2_NAV_CELL;
}

static inline int d2_synth_cell_index(float coord) {
    int idx = (int)std::floor((coord + D2_MAP_HALF) / D2_NAV_CELL);
    if (idx < 0) idx = 0;
    if (idx >= D2_NAV_SIZE) idx = D2_NAV_SIZE - 1;
    return idx;
}

static inline uint32_t d2_xorshift32(uint32_t *state) {
    uint32_t x = *state;
    x ^= x << 13;
    x ^= x >> 17;
    x ^= x << 5;
    *state = x;
    return x;
}

extern "C" void d2_init_synthetic_mid_map(D2MapData *map) {
    if (!map) return;
    std::memset(map, 0, sizeof(D2MapData));

    map->magic = D2_MAP_MAGIC;
    map->version = 1u;
    map->nav_size = D2_NAV_SIZE;

    map->rad_fountain_x = D2_SYNTH_RAD_FOUNTAIN_X;
    map->rad_fountain_y = D2_SYNTH_RAD_FOUNTAIN_Y;
    map->dire_fountain_x = D2_SYNTH_DIRE_FOUNTAIN_X;
    map->dire_fountain_y = D2_SYNTH_DIRE_FOUNTAIN_Y;
    map->rad_mid_t1_x = D2_SYNTH_RAD_MID_T1_X;
    map->rad_mid_t1_y = D2_SYNTH_RAD_MID_T1_Y;
    map->dire_mid_t1_x = D2_SYNTH_DIRE_MID_T1_X;
    map->dire_mid_t1_y = D2_SYNTH_DIRE_MID_T1_Y;
    map->rune_top_x = D2_SYNTH_RUNE_TOP_X;
    map->rune_top_y = D2_SYNTH_RUNE_TOP_Y;
    map->rune_bot_x = D2_SYNTH_RUNE_BOT_X;
    map->rune_bot_y = D2_SYNTH_RUNE_BOT_Y;

    /* Base grid: mid lane runs along y = x (Radiant bottom-left -> Dire
     * top-right); the river crosses it along y = -x. Border cells are solid. */
    const float river_half_width = 480.0f;
    const float rad_fx = map->rad_fountain_x;
    const float rad_fy = map->rad_fountain_y;
    const float dire_fx = map->dire_fountain_x;
    const float dire_fy = map->dire_fountain_y;

    for (int iy = 0; iy < D2_NAV_SIZE; ++iy) {
        const float y = d2_synth_cell_center(iy);
        for (int ix = 0; ix < D2_NAV_SIZE; ++ix) {
            const float x = d2_synth_cell_center(ix);
            const int idx = iy * D2_NAV_SIZE + ix;
            const bool interior = (ix >= 2 && ix < D2_NAV_SIZE - 2 &&
                                   iy >= 2 && iy < D2_NAV_SIZE - 2);
            const bool river = interior && (std::fabs(x + y) <= river_half_width);

            float drx = x - rad_fx, dry = y - rad_fy;
            float ddx = x - dire_fx, ddy = y - dire_fy;
            const float r2_rad = drx * drx + dry * dry;
            const float r2_dire = ddx * ddx + ddy * ddy;
            const float r2_center = x * x + y * y;

            int16_t elev;
            if (river) {
                elev = 0;
            } else if (r2_rad <= 2300.0f * 2300.0f || r2_dire <= 2300.0f * 2300.0f) {
                elev = 384;
            } else if (r2_center >= 5000.0f * 5000.0f) {
                elev = 256;
            } else {
                elev = 128;
            }

            uint8_t flags = 0;
            if (interior) flags |= 1u;   /* walkable */
            if (river) flags |= 4u;      /* river */
            map->walk_grid[idx] = flags;
            map->elev_grid[idx] = elev;
        }
    }

    /* Scatter deterministic tree clusters in the side jungles, keeping the
     * mid lane, river, bases and landmark spots clear and walkable. */
    uint32_t rng = 0x9E3779B9u;
    uint32_t num_trees = 0;
    const int max_attempts = D2_MAX_TREES * 256;
    for (int attempt = 0; attempt < max_attempts && num_trees < (uint32_t)D2_MAX_TREES; ++attempt) {
        const uint32_t rx = d2_xorshift32(&rng);
        const uint32_t ry = d2_xorshift32(&rng);
        const int ix = 2 + (int)(rx % (uint32_t)(D2_NAV_SIZE - 4));
        const int iy = 2 + (int)(ry % (uint32_t)(D2_NAV_SIZE - 4));
        const int idx = iy * D2_NAV_SIZE + ix;
        const uint8_t flags = map->walk_grid[idx];
        if ((flags & 1u) == 0u) continue;   /* not walkable / border */
        if ((flags & 2u) != 0u) continue;   /* already a tree */
        if ((flags & 4u) != 0u) continue;   /* river */

        const float x = d2_synth_cell_center(ix);
        const float y = d2_synth_cell_center(iy);

        /* Keep the mid lane corridor and a jungle margin around it clear. */
        if (std::fabs(y - x) < 1500.0f) continue;
        /* Keep the river banks mostly clear. */
        if (std::fabs(x + y) < 900.0f) continue;
        /* Keep fountain bases clear. */
        {
            const float dxr = x - rad_fx, dyr = y - rad_fy;
            const float dxd = x - dire_fx, dyd = y - dire_fy;
            if (dxr * dxr + dyr * dyr < 2600.0f * 2600.0f) continue;
            if (dxd * dxd + dyd * dyd < 2600.0f * 2600.0f) continue;
        }
        /* Do not sit on landmarks (rune spots / towers). */
        {
            const float dx1 = x - map->rune_top_x, dy1 = y - map->rune_top_y;
            const float dx2 = x - map->rune_bot_x, dy2 = y - map->rune_bot_y;
            const float dx3 = x - map->rad_mid_t1_x, dy3 = y - map->rad_mid_t1_y;
            const float dx4 = x - map->dire_mid_t1_x, dy4 = y - map->dire_mid_t1_y;
            if (dx1 * dx1 + dy1 * dy1 < 700.0f * 700.0f) continue;
            if (dx2 * dx2 + dy2 * dy2 < 700.0f * 700.0f) continue;
            if (dx3 * dx3 + dy3 * dy3 < 700.0f * 700.0f) continue;
            if (dx4 * dx4 + dy4 * dy4 < 700.0f * 700.0f) continue;
        }

        map->walk_grid[idx] = (uint8_t)((flags & ~1u) | 2u);
        map->tree_x[num_trees] = x;
        map->tree_y[num_trees] = y;
        ++num_trees;
    }
    map->num_trees = num_trees;

    /* Guarantee landmark cells themselves are walkable (belt and braces). */
    const float landmarks_x[6] = {map->rad_fountain_x, map->dire_fountain_x,
                                  map->rad_mid_t1_x, map->dire_mid_t1_x,
                                  map->rune_top_x, map->rune_bot_x};
    const float landmarks_y[6] = {map->rad_fountain_y, map->dire_fountain_y,
                                  map->rad_mid_t1_y, map->dire_mid_t1_y,
                                  map->rune_top_y, map->rune_bot_y};
    for (int k = 0; k < 6; ++k) {
        const int ix = d2_synth_cell_index(landmarks_x[k]);
        const int iy = d2_synth_cell_index(landmarks_y[k]);
        const int idx = iy * D2_NAV_SIZE + ix;
        map->walk_grid[idx] = (uint8_t)((map->walk_grid[idx] & ~2u) | 1u);
    }
}

static int d2_write_bytes(FILE *f, const void *ptr, size_t n) {
    if (n == 0) return 1;
    return std::fwrite(ptr, 1, n, f) == n;
}

static int d2_read_bytes(FILE *f, void *ptr, size_t n) {
    if (n == 0) return 1;
    return std::fread(ptr, 1, n, f) == n;
}

extern "C" int d2_save_map(const char *path, const D2MapData *map) {
    if (!path || !map) return -1;
    if (map->magic != D2_MAP_MAGIC || map->nav_size != D2_NAV_SIZE ||
        map->num_trees > (uint32_t)D2_MAX_TREES) {
        return -1;
    }

    FILE *f = std::fopen(path, "wb");
    if (!f) return -1;

    const uint32_t header[4] = {map->magic, map->version, map->nav_size, map->num_trees};
    const float landmarks[12] = {
        map->rad_fountain_x, map->rad_fountain_y,
        map->dire_fountain_x, map->dire_fountain_y,
        map->rad_mid_t1_x, map->rad_mid_t1_y,
        map->dire_mid_t1_x, map->dire_mid_t1_y,
        map->rune_top_x, map->rune_top_y,
        map->rune_bot_x, map->rune_bot_y,
    };

    int ok = 1;
    ok = ok && d2_write_bytes(f, header, sizeof(header));
    ok = ok && d2_write_bytes(f, map->walk_grid, sizeof(map->walk_grid));
    ok = ok && d2_write_bytes(f, map->elev_grid, sizeof(map->elev_grid));
    ok = ok && d2_write_bytes(f, map->tree_x, sizeof(map->tree_x));
    ok = ok && d2_write_bytes(f, map->tree_y, sizeof(map->tree_y));
    ok = ok && d2_write_bytes(f, landmarks, sizeof(landmarks));
    if (std::fclose(f) != 0) ok = 0;
    return ok ? 0 : -1;
}

extern "C" int d2_load_map(const char *path, D2MapData *out_map) {
    if (!path || !out_map) return -1;

    FILE *f = std::fopen(path, "rb");
    if (!f) return -1;

    uint32_t header[4];
    if (!d2_read_bytes(f, header, sizeof(header))) {
        std::fclose(f);
        return -1;
    }
    if (header[0] != D2_MAP_MAGIC || header[2] != D2_NAV_SIZE ||
        header[3] > (uint32_t)D2_MAX_TREES) {
        std::fclose(f);
        return -1;
    }

    D2MapData *tmp = new (std::nothrow) D2MapData();
    if (!tmp) {
        std::fclose(f);
        return -1;
    }
    std::memset(tmp, 0, sizeof(D2MapData));
    tmp->magic = header[0];
    tmp->version = header[1];
    tmp->nav_size = header[2];
    tmp->num_trees = header[3];

    float landmarks[12];
    int ok = 1;
    ok = ok && d2_read_bytes(f, tmp->walk_grid, sizeof(tmp->walk_grid));
    ok = ok && d2_read_bytes(f, tmp->elev_grid, sizeof(tmp->elev_grid));
    ok = ok && d2_read_bytes(f, tmp->tree_x, sizeof(tmp->tree_x));
    ok = ok && d2_read_bytes(f, tmp->tree_y, sizeof(tmp->tree_y));
    ok = ok && d2_read_bytes(f, landmarks, sizeof(landmarks));
    if (std::fclose(f) != 0) ok = 0;

    if (ok) {
        tmp->rad_fountain_x = landmarks[0];
        tmp->rad_fountain_y = landmarks[1];
        tmp->dire_fountain_x = landmarks[2];
        tmp->dire_fountain_y = landmarks[3];
        tmp->rad_mid_t1_x = landmarks[4];
        tmp->rad_mid_t1_y = landmarks[5];
        tmp->dire_mid_t1_x = landmarks[6];
        tmp->dire_mid_t1_y = landmarks[7];
        tmp->rune_top_x = landmarks[8];
        tmp->rune_top_y = landmarks[9];
        tmp->rune_bot_x = landmarks[10];
        tmp->rune_bot_y = landmarks[11];
        *out_map = *tmp;
    }
    delete tmp;
    return ok ? 0 : -1;
}

/* ------------------------------------------------------------------------- */
/* Batch structure                                                           */
/* ------------------------------------------------------------------------- */

struct D2Batch {
    int num_envs;
    int agents_per_env;
    int mode;
    int block_size;
    int auto_reset;          /* 1 = standard VectorEnv auto-reset on next step */
    uint32_t base_seed;
    size_t vram_bytes;

    cudaStream_t stream;
    D2MapData *d_map;        /* device copy of map (read-only in kernels) */
    D2EnvState *d_envs;      /* [num_envs] */
    float *d_obs;            /* [num_envs, agents_per_env, D2_OBS_DIM] */
    float *d_entity_obs;     /* optional [num_envs, agents_per_env, D2_ENTITY_OBS_DIM] */
    int entity_obs_enabled;
    float *d_rew;            /* [num_envs, agents_per_env] */
    uint8_t *d_done;         /* [num_envs] */
    D2Action *d_actions;     /* [num_envs, agents_per_env] device staging */
    uint32_t *d_epochs;      /* [num_envs] per-env reset epoch */
    uint8_t *d_reset_mask;   /* [num_envs] staging for d2_reset_batch */
    int32_t lineup[D2_MAX_HEROES];
    int32_t *d_lineup;
};

/* ------------------------------------------------------------------------- */
/* Device kernels                                                            */
/* ------------------------------------------------------------------------- */

static __host__ __device__ inline uint32_t d2_mix32(uint32_t x) {
    x += 0x9E3779B9u;
    x = (x ^ (x >> 16)) * 0x85EBCA6Bu;
    x = (x ^ (x >> 13)) * 0xC2B2AE35u;
    return x ^ (x >> 16);
}

__global__ void d2_kernel_reset_envs(
    D2EnvState * __restrict__ envs,
    const D2MapData * __restrict__ map,
    int num_envs,
    int mode,
    int agents,
    const uint8_t * __restrict__ reset_mask,
    uint32_t * __restrict__ epochs,
    uint32_t base_seed,
    float * __restrict__ obs,
    float * __restrict__ entity_obs,
    float * __restrict__ rew,
    uint8_t * __restrict__ done)
{
    const int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= num_envs) return;
    if (reset_mask != nullptr && reset_mask[i] == 0u) return;

    uint32_t ep = epochs[i];
    const uint32_t seed = d2_seed_for_env(base_seed, i, ep);
    epochs[i] = ep + 1u;

    D2EnvState *env = envs + i;
    d2_sim_reset_env(env, map, mode, seed);

    float *obs_i = obs + (size_t)i * (size_t)agents * (size_t)D2_OBS_DIM;
    d2_sim_build_obs(env, map, obs_i);
    if (entity_obs != nullptr) {
        float *eobs_i = entity_obs + (size_t)i * (size_t)agents * (size_t)D2_ENTITY_OBS_DIM;
        d2_sim_build_entity_obs(env, map, eobs_i);
    }

    float *rew_i = rew + (size_t)i * (size_t)agents;
    for (int a = 0; a < agents; ++a) rew_i[a] = 0.0f;
    done[i] = 0u;
}

__global__ void d2_kernel_build_entity_obs(
    const D2EnvState * __restrict__ envs,
    const D2MapData * __restrict__ map,
    int num_envs,
    int agents,
    float * __restrict__ entity_obs)
{
    const int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= num_envs || entity_obs == nullptr) return;
    float *eobs_i = entity_obs + (size_t)i * (size_t)agents * (size_t)D2_ENTITY_OBS_DIM;
    d2_sim_build_entity_obs(envs + i, map, eobs_i);
}

__global__ void __launch_bounds__(D2_CUDA_MAX_BLOCK_SIZE) d2_kernel_step_envs(
    D2EnvState * __restrict__ envs,
    const D2MapData * __restrict__ map,
    const D2Action * __restrict__ actions,
    int num_envs,
    int mode,
    int agents,
    int action_repeat,
    int auto_reset,
    float * __restrict__ obs,
    float * __restrict__ entity_obs,
    float * __restrict__ rew,
    uint8_t * __restrict__ done,
    uint32_t * __restrict__ epochs,
    uint32_t base_seed)
{
    const int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= num_envs) return;

    D2EnvState *env = envs + i;

    if (auto_reset != 0 && done[i] != 0u) {
        uint32_t ep = epochs[i];
        const uint32_t seed = d2_seed_for_env(base_seed, i, ep);
        epochs[i] = ep + 1u;
        d2_sim_reset_env(env, map, mode, seed);
        done[i] = 0u;
    }

    const D2Action *act_i = actions + (size_t)i * (size_t)agents;
    float *obs_i = obs + (size_t)i * (size_t)agents * (size_t)D2_OBS_DIM;
    float *eobs_i = (entity_obs != nullptr)
        ? (entity_obs + (size_t)i * (size_t)agents * (size_t)D2_ENTITY_OBS_DIM)
        : nullptr;
    float *rew_i = rew + (size_t)i * (size_t)agents;

    d2_sim_step_env_ex(env, map, act_i, action_repeat, obs_i, eobs_i, rew_i, done + i);
}

__global__ void d2_kernel_random_actions(
    D2Action * __restrict__ actions,
    int num_envs,
    int agents,
    uint32_t policy_seed,
    uint32_t step_idx)
{
    const size_t idx = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
    const size_t total = (size_t)num_envs * (size_t)agents;
    if (idx >= total) return;

    const uint32_t env = (uint32_t)(idx / (size_t)agents);
    const uint32_t agent = (uint32_t)(idx % (size_t)agents);

    uint32_t h = d2_mix32(policy_seed ^ (env * 0x9E3779B1u) ^
                          (agent * 0x85EBCA6Bu) ^ ((step_idx + 1u) * 0xC2B2AE35u));
    uint32_t h2 = d2_mix32(h ^ 0xA5A5A5A5u);
    uint32_t h3 = d2_mix32(h2 ^ 0x5A5A5A5Au);

    D2Action act;
    act.cmd = (int32_t)(h % 12u);
    act.tx = -D2_MAP_HALF + (2.0f * D2_MAP_HALF) * ((float)(h2 & 0xFFFFu) / 65535.0f);
    act.ty = -D2_MAP_HALF + (2.0f * D2_MAP_HALF) * ((float)((h2 >> 16) & 0xFFFFu) / 65535.0f);
    act.target_idx = (int32_t)(h3 % 64u);
    actions[idx] = act;
}

/* ------------------------------------------------------------------------- */
/* Internal launch helpers                                                   */
/* ------------------------------------------------------------------------- */

static inline int d2_grid_size(int num_envs, int block_size) {
    return (num_envs + block_size - 1) / block_size;
}

static void d2_launch_reset(D2Batch *b, const uint8_t *d_mask) {
    const int block = b->block_size;
    const int grid = d2_grid_size(b->num_envs, block);
    float *d_eobs = b->entity_obs_enabled ? b->d_entity_obs : nullptr;
    d2_kernel_reset_envs<<<grid, block, 0, b->stream>>>(
        b->d_envs, b->d_map, b->num_envs, b->mode, b->agents_per_env,
        d_mask, b->d_epochs, b->base_seed,
        b->d_obs, d_eobs, b->d_rew, b->d_done);
    D2_CUDA_CHECK(cudaGetLastError());
}

static void d2_launch_step(D2Batch *b, const D2Action *d_actions, int action_repeat) {
    const int block = b->block_size;
    const int grid = d2_grid_size(b->num_envs, block);
    float *d_eobs = b->entity_obs_enabled ? b->d_entity_obs : nullptr;
    d2_kernel_step_envs<<<grid, block, 0, b->stream>>>(
        b->d_envs, b->d_map, d_actions,
        b->num_envs, b->mode, b->agents_per_env, action_repeat, b->auto_reset,
        b->d_obs, d_eobs, b->d_rew, b->d_done, b->d_epochs, b->base_seed);
    D2_CUDA_CHECK(cudaGetLastError());
}

static int d2_resolve_block_size(void) {
    const char *env = std::getenv("D2_CUDA_BLOCK");
    if (env && env[0] != '\0') {
        const int v = std::atoi(env);
        if (v == 128 || v == 256) return v;
        std::fprintf(stderr, "[dota2.c/cuda] ignoring D2_CUDA_BLOCK=%s (allowed: 128 or 256)\n", env);
    }
    return D2_CUDA_DEFAULT_BLOCK_SIZE;
}

/* ------------------------------------------------------------------------- */
/* Public C API (include/dota2.h)                                            */
/* ------------------------------------------------------------------------- */

extern "C" D2Batch *d2_create_batch(int num_envs, int mode, const D2MapData *map, uint32_t seed) {
    if (num_envs <= 0) return nullptr;
    if (mode != D2_MODE_1V1_SF && mode != D2_MODE_5V5) return nullptr;

    const int agents = (mode == D2_MODE_5V5) ? D2_MAX_HEROES : 2;

    D2Batch *b = new (std::nothrow) D2Batch();
    if (!b) return nullptr;

    b->num_envs = num_envs;
    b->agents_per_env = agents;
    b->mode = mode;
    b->block_size = d2_resolve_block_size();
    b->auto_reset = 1;
    b->base_seed = seed;
    b->vram_bytes = 0;
    b->stream = nullptr;
    b->d_map = nullptr;
    b->d_envs = nullptr;
    b->d_obs = nullptr;
    b->d_entity_obs = nullptr;
    b->entity_obs_enabled = 0;
    b->d_rew = nullptr;
    b->d_done = nullptr;
    b->d_actions = nullptr;
    b->d_epochs = nullptr;
    b->d_reset_mask = nullptr;
    b->d_lineup = nullptr;
    for (int k = 0; k < D2_MAX_HEROES; ++k) b->lineup[k] = 0;

    D2MapData *local_map = nullptr;
    const D2MapData *src_map = map;
    if (!src_map) {
        local_map = new (std::nothrow) D2MapData();
        if (!local_map) {
            delete b;
            return nullptr;
        }
        d2_init_synthetic_mid_map(local_map);
        src_map = local_map;
    }

    const size_t n_envs = (size_t)num_envs;
    const size_t n_agents = (size_t)agents;
    const size_t obs_elems = n_envs * n_agents * (size_t)D2_OBS_DIM;

    bool ok = true;
    ok = ok && D2_CUDA_TRY(cudaStreamCreateWithFlags(&b->stream, cudaStreamNonBlocking));
    if (ok) ok = D2_CUDA_TRY(cudaMalloc((void **)&b->d_map, sizeof(D2MapData)));
    if (ok) ok = D2_CUDA_TRY(cudaMalloc((void **)&b->d_envs, n_envs * sizeof(D2EnvState)));
    if (ok) ok = D2_CUDA_TRY(cudaMalloc((void **)&b->d_obs, obs_elems * sizeof(float)));
    if (ok) ok = D2_CUDA_TRY(cudaMalloc((void **)&b->d_rew, n_envs * n_agents * sizeof(float)));
    if (ok) ok = D2_CUDA_TRY(cudaMalloc((void **)&b->d_done, n_envs * sizeof(uint8_t)));
    if (ok) ok = D2_CUDA_TRY(cudaMalloc((void **)&b->d_actions, n_envs * n_agents * sizeof(D2Action)));
    if (ok) ok = D2_CUDA_TRY(cudaMalloc((void **)&b->d_epochs, n_envs * sizeof(uint32_t)));
    if (ok) ok = D2_CUDA_TRY(cudaMalloc((void **)&b->d_reset_mask, n_envs * sizeof(uint8_t)));
    if (ok) ok = D2_CUDA_TRY(cudaMalloc((void **)&b->d_lineup, (size_t)D2_MAX_HEROES * sizeof(int32_t)));
    if (ok) ok = D2_CUDA_TRY(cudaMemsetAsync(b->d_lineup, 0, (size_t)D2_MAX_HEROES * sizeof(int32_t), b->stream));

    if (ok) {
        ok = D2_CUDA_TRY(cudaMemcpyAsync(b->d_map, src_map, sizeof(D2MapData),
                                         cudaMemcpyHostToDevice, b->stream));
    }
    if (ok) ok = D2_CUDA_TRY(cudaMemsetAsync(b->d_epochs, 0, n_envs * sizeof(uint32_t), b->stream));

    if (ok) {
        d2_launch_reset(b, nullptr); /* resets all envs, builds initial obs, clears rew/done */
    }
    if (ok) ok = D2_CUDA_TRY(cudaStreamSynchronize(b->stream));

    if (!ok) {
        if (b->stream) {
            (void)cudaStreamSynchronize(b->stream);
            (void)cudaStreamDestroy(b->stream);
        }
        if (b->d_map) (void)cudaFree(b->d_map);
        if (b->d_envs) (void)cudaFree(b->d_envs);
        if (b->d_obs) (void)cudaFree(b->d_obs);
        if (b->d_rew) (void)cudaFree(b->d_rew);
        if (b->d_done) (void)cudaFree(b->d_done);
        if (b->d_actions) (void)cudaFree(b->d_actions);
        if (b->d_epochs) (void)cudaFree(b->d_epochs);
        if (b->d_reset_mask) (void)cudaFree(b->d_reset_mask);
        if (b->d_lineup) (void)cudaFree(b->d_lineup);
        delete local_map;
        delete b;
        return nullptr;
    }

    delete local_map;

    b->vram_bytes = sizeof(D2MapData)
                  + n_envs * sizeof(D2EnvState)
                  + obs_elems * sizeof(float)
                  + n_envs * n_agents * sizeof(float)
                  + n_envs * sizeof(uint8_t)          /* done */
                  + n_envs * n_agents * sizeof(D2Action)
                  + n_envs * sizeof(uint32_t)         /* epochs */
                  + n_envs * sizeof(uint8_t);         /* reset mask */
    return b;
}

extern "C" void d2_destroy_batch(D2Batch *batch) {
    if (!batch) return;
    if (batch->stream) {
        D2_CUDA_CHECK_SOFT(cudaStreamSynchronize(batch->stream));
        D2_CUDA_CHECK_SOFT(cudaStreamDestroy(batch->stream));
    }
    if (batch->d_map) D2_CUDA_CHECK_SOFT(cudaFree(batch->d_map));
    if (batch->d_envs) D2_CUDA_CHECK_SOFT(cudaFree(batch->d_envs));
    if (batch->d_obs) D2_CUDA_CHECK_SOFT(cudaFree(batch->d_obs));
    if (batch->d_entity_obs) D2_CUDA_CHECK_SOFT(cudaFree(batch->d_entity_obs));
    if (batch->d_rew) D2_CUDA_CHECK_SOFT(cudaFree(batch->d_rew));
    if (batch->d_done) D2_CUDA_CHECK_SOFT(cudaFree(batch->d_done));
    if (batch->d_actions) D2_CUDA_CHECK_SOFT(cudaFree(batch->d_actions));
    if (batch->d_epochs) D2_CUDA_CHECK_SOFT(cudaFree(batch->d_epochs));
    if (batch->d_reset_mask) D2_CUDA_CHECK_SOFT(cudaFree(batch->d_reset_mask));
    if (batch->d_lineup) D2_CUDA_CHECK_SOFT(cudaFree(batch->d_lineup));
    delete batch;
}

__global__ void d2_kernel_set_lineup(
    D2EnvState * __restrict__ envs,
    const int32_t * __restrict__ lineup,
    int num_envs)
{
    const int i = blockIdx.x * blockDim.x + threadIdx.x;
    if (i >= num_envs) return;
    for (int k = 0; k < D2_MAX_HEROES; ++k) {
        envs[i].lineup[k] = lineup[k];
    }
}

extern "C" void d2_set_lineup(D2Batch *batch, const int32_t hero_ids[D2_MAX_HEROES]) {
    if (!batch || !hero_ids) return;
    for (int k = 0; k < D2_MAX_HEROES; ++k) batch->lineup[k] = hero_ids[k];
    if (!batch->d_lineup) return;
    D2_CUDA_CHECK(cudaMemcpyAsync(batch->d_lineup, batch->lineup,
                                  (size_t)D2_MAX_HEROES * sizeof(int32_t),
                                  cudaMemcpyHostToDevice, batch->stream));
    const int block = batch->block_size;
    const int grid = d2_grid_size(batch->num_envs, block);
    d2_kernel_set_lineup<<<grid, block, 0, batch->stream>>>(batch->d_envs, batch->d_lineup, batch->num_envs);
    D2_CUDA_CHECK(cudaGetLastError());
    D2_CUDA_CHECK(cudaStreamSynchronize(batch->stream));
}

extern "C" void d2_reset_batch(D2Batch *batch, const uint8_t *reset_mask) {
    if (!batch) return;
    const size_t n_envs = (size_t)batch->num_envs;
    const uint8_t *d_mask = nullptr;
    if (reset_mask) {
        D2_CUDA_CHECK(cudaMemcpyAsync(batch->d_reset_mask, reset_mask, n_envs * sizeof(uint8_t),
                                      cudaMemcpyHostToDevice, batch->stream));
        d_mask = batch->d_reset_mask;
    }
    d2_launch_reset(batch, d_mask);
    /* Synchronize so caller-owned reset_mask and output buffers are safe/ready. */
    D2_CUDA_CHECK(cudaStreamSynchronize(batch->stream));
}

extern "C" void d2_step_batch(D2Batch *batch, const D2Action *actions, int action_repeat) {
    if (!batch || !actions) return;
    if (action_repeat <= 0) action_repeat = D2_ACTION_REPEAT;

    const size_t bytes = (size_t)batch->num_envs * (size_t)batch->agents_per_env * sizeof(D2Action);
    D2_CUDA_CHECK(cudaMemcpyAsync(batch->d_actions, actions, bytes,
                                  cudaMemcpyHostToDevice, batch->stream));
    d2_launch_step(batch, batch->d_actions, action_repeat);
    /* Synchronize so caller-owned actions can be reused/freed and outputs are ready. */
    D2_CUDA_CHECK(cudaStreamSynchronize(batch->stream));
}

extern "C" int d2_batch_is_cuda(const D2Batch *batch) {
    return batch ? 1 : 0;
}

extern "C" int d2_batch_num_envs(const D2Batch *batch) {
    return batch ? batch->num_envs : 0;
}

extern "C" int d2_batch_agents_per_env(const D2Batch *batch) {
    return batch ? batch->agents_per_env : 0;
}

extern "C" float *d2_get_obs_ptr(D2Batch *batch) {
    return batch ? batch->d_obs : nullptr;
}

extern "C" void d2_enable_entity_obs(D2Batch *batch, int enabled) {
    if (!batch) return;
    if (!enabled) {
        batch->entity_obs_enabled = 0;
        return;
    }
    if (!batch->d_entity_obs) {
        const size_t bytes = (size_t)batch->num_envs * (size_t)batch->agents_per_env *
                             (size_t)D2_ENTITY_OBS_DIM * sizeof(float);
        if (!D2_CUDA_TRY(cudaMalloc((void **)&batch->d_entity_obs, bytes))) return;
        batch->vram_bytes += bytes;
    }
    batch->entity_obs_enabled = 1;
    const int block = batch->block_size;
    const int grid = d2_grid_size(batch->num_envs, block);
    d2_kernel_build_entity_obs<<<grid, block, 0, batch->stream>>>(
        batch->d_envs, batch->d_map, batch->num_envs, batch->agents_per_env, batch->d_entity_obs);
    D2_CUDA_CHECK(cudaGetLastError());
    D2_CUDA_CHECK(cudaStreamSynchronize(batch->stream));
}

extern "C" float *d2_get_entity_obs_ptr(D2Batch *batch) {
    return (batch && batch->entity_obs_enabled) ? batch->d_entity_obs : nullptr;
}

extern "C" float *d2_get_rew_ptr(D2Batch *batch) {
    return batch ? batch->d_rew : nullptr;
}

extern "C" uint8_t *d2_get_done_ptr(D2Batch *batch) {
    return batch ? batch->d_done : nullptr;
}

extern "C" D2EnvState *d2_get_env_ptr(D2Batch *batch, int env_idx) {
    (void)batch;
    (void)env_idx;
    return nullptr; /* environment state lives only in VRAM on the CUDA backend */
}

/* ------------------------------------------------------------------------- */
/* Zero-copy / CUDA-native extensions                                        */
/* ------------------------------------------------------------------------- */

/* Step with actions already resident in GPU memory (e.g. PyTorch CUDA tensor
 * or batch->d_actions). Asynchronous on the batch stream: NO host sync and NO
 * H2D/D2H copies. If d_actions == NULL, uses the internal d_actions buffer. */
extern "C" void d2_step_batch_device(D2Batch *batch, const D2Action *d_actions, int action_repeat) {
    if (!batch) return;
    if (action_repeat <= 0) action_repeat = D2_ACTION_REPEAT;
    const D2Action *acts = (d_actions != nullptr) ? d_actions : batch->d_actions;
    d2_launch_step(batch, acts, action_repeat);
}

/* Device pointer to the batch's internal action buffer (so callers can fill it
 * from their own CUDA kernel / torch tensor copy). */
extern "C" D2Action *d2_get_action_ptr(D2Batch *batch) {
    return batch ? batch->d_actions : nullptr;
}

/* Fill the internal action buffer with pseudo-random actions, fully on device
 * (zero host<->device copies). Async on the batch stream. */
extern "C" void d2_fill_random_actions_device(D2Batch *batch, uint32_t policy_seed,
                                              uint32_t step_idx) {
    if (!batch) return;
    const size_t total = (size_t)batch->num_envs * (size_t)batch->agents_per_env;
    const int block = 256;
    const int grid = (int)((total + (size_t)block - 1) / (size_t)block);
    d2_kernel_random_actions<<<grid, block, 0, batch->stream>>>(
        batch->d_actions, batch->num_envs, batch->agents_per_env, policy_seed, step_idx);
    D2_CUDA_CHECK(cudaGetLastError());
}

/* Convenience: device-generated random actions + d2_step_batch_device path. */
extern "C" void d2_step_batch_random_device(D2Batch *batch, uint32_t policy_seed,
                                            uint32_t step_idx, int action_repeat) {
    if (!batch) return;
    d2_fill_random_actions_device(batch, policy_seed, step_idx);
    d2_step_batch_device(batch, batch->d_actions, action_repeat);
}

extern "C" void d2_batch_synchronize(D2Batch *batch) {
    if (!batch || !batch->stream) return;
    D2_CUDA_CHECK(cudaStreamSynchronize(batch->stream));
}

extern "C" cudaStream_t d2_batch_get_stream(D2Batch *batch) {
    return batch ? batch->stream : nullptr;
}

extern "C" void d2_set_block_size(D2Batch *batch, int block_size) {
    if (!batch) return;
    if (block_size == 128 || block_size == 256) {
        batch->block_size = block_size;
    } else {
        std::fprintf(stderr, "[dota2.c/cuda] d2_set_block_size: ignored %d (allowed: 128 or 256)\n",
                     block_size);
    }
}

extern "C" int d2_batch_block_size(const D2Batch *batch) {
    return batch ? batch->block_size : 0;
}

extern "C" void d2_set_auto_reset(D2Batch *batch, int enabled) {
    if (!batch) return;
    batch->auto_reset = enabled ? 1 : 0;
}

extern "C" int d2_batch_auto_reset(const D2Batch *batch) {
    return batch ? batch->auto_reset : 0;
}

extern "C" size_t d2_batch_vram_bytes(const D2Batch *batch) {
    return batch ? batch->vram_bytes : 0;
}
