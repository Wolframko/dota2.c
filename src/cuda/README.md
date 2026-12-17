# dota2.c CUDA backend (`libdota2_cuda.so`)

GPU-native implementation of the full C ABI in [`include/dota2.h`](../../include/dota2.h), built on the
single-source `DOTA_HD` simulation functions in `src/sim/dota_sim.cuh`.

Files:

| File | Purpose |
|---|---|
| `src/cuda/dota_cuda.cu` | CUDA batch backend: kernels, full `include/dota2.h` API, self-contained synthetic map + `.d2map` load/save, CUDA-native extensions |
| `src/cuda/cuda_bench.cu` | Throughput sweep (1024 / 4096 / 8192 / 16384 envs) + CPU-vs-CUDA parity mode (`--parity`) |
| `src/cuda/README.md` | This document |

All map helpers (`d2_init_synthetic_mid_map`, `d2_load_map`, `d2_save_map`) are compiled into
`libdota2_cuda.so`, so the library is completely self-contained.

## Architecture

- **One CUDA thread per environment.** Each thread owns one `D2EnvState` (~8.4 KB) from the device
  array and calls `d2_sim_reset_env` / `d2_sim_build_obs` / `d2_sim_step_env` from `src/sim/dota_sim.cuh`.
- **Map uploaded once.** `D2MapData` (~213 KB) is allocated once in device global memory per batch and
  passed to kernels as `const D2MapData * __restrict__` (read-only cache path; never copied into
  registers or shared memory).
- **Contiguous device buffers** (`D2Batch`):

| Buffer | Layout | Purpose |
|---|---|---|
| `d_map` | `D2MapData` | read-only map in global memory |
| `d_envs` | `[num_envs]` `D2EnvState` | full simulation state |
| `d_obs` | `[num_envs, agents_per_env, D2_OBS_DIM]` float | observations |
| `d_rew` | `[num_envs, agents_per_env]` float | per-agent step rewards |
| `d_done` | `[num_envs]` uint8 | done flags |
| `d_actions` | `[num_envs, agents_per_env]` `D2Action` | device action staging buffer |
| `d_epochs` | `[num_envs]` uint32 | deterministic per-env reset epoch |
| `d_reset_mask` | `[num_envs]` uint8 | staging for `d2_reset_batch` |

`agents_per_env` is `2` for `D2_MODE_1V1_SF` (Radiant slot 0, Dire slot 5) and `10` for `D2_MODE_5V5`.
Memory footprint for `1v1_SF` is roughly `213 KB + num_envs * (8,400 + 1,280 + 32 + 16 + 5) bytes`
(e.g. ~152 MiB for 16,384 envs, including the map and all staging buffers).

- **Per-batch `cudaStream_t`.** Every operation uses the batch's own non-blocking stream. No legacy
  default-stream synchronization, so batches can be overlapped with other streams.
- **Auto-reset (default ON).** When `d_done[env] == 1` at the start of a step, that environment is
  reset from its deterministic seed stream and then stepped. The step that produced `done` already
  returned its terminal obs/reward/done. Disable with `d2_set_auto_reset(batch, 0)` if an external
  trainer manages resets.
- **Deterministic seeds.** Per-environment seeds are derived from `(base_seed, env_idx, epoch)` via
  the exported `d2_seed_for_env()`, so CPU and CUDA produce identical reset streams for the same seed.

## API semantics

All functions from `include/dota2.h` are implemented:

- `d2_batch_is_cuda()` returns `1`; `d2_get_env_ptr()` returns `NULL` (state lives only in VRAM).
- `d2_get_obs_ptr()`, `d2_get_rew_ptr()`, `d2_get_done_ptr()` return **device** pointers.
- `d2_step_batch(batch, actions, repeat)` copies host actions via `cudaMemcpyAsync` and synchronizes
  the stream before returning (safe for caller-owned stack/temporary action arrays).
- `d2_reset_batch(batch, mask)` resets masked envs (or all when `mask == NULL`), rebuilds initial
  observations, clears rewards/done, and synchronizes before returning.
- `action_repeat <= 0` falls back to `D2_ACTION_REPEAT` (4).

### Zero-copy / CUDA-native extensions

These are additional `extern "C"` symbols exported by `libdota2_cuda.so` (declared in `cuda_bench.cu`
or by callers):

```c
/* Step with actions already in GPU memory. ASYNC on the batch stream: no host sync,
 * no H2D/D2H copies. d_actions == NULL uses the internal action buffer. */
void d2_step_batch_device(D2Batch *batch, const D2Action *d_actions, int action_repeat);

/* Device pointer to the batch's internal action buffer. */
D2Action *d2_get_action_ptr(D2Batch *batch);

/* Generate pseudo-random actions on-device into the batch action buffer. Async. */
void d2_fill_random_actions_device(D2Batch *batch, uint32_t policy_seed, uint32_t step_idx);

/* Convenience wrapper: fill random actions on-device + d2_step_batch_device(). */
void d2_step_batch_random_device(D2Batch *batch, uint32_t policy_seed,
                                 uint32_t step_idx, int action_repeat);

void        d2_batch_synchronize(D2Batch *batch);
cudaStream_t d2_batch_get_stream(D2Batch *batch);
void        d2_set_block_size(D2Batch *batch, int block_size);   /* 128 or 256 */
int         d2_batch_block_size(const D2Batch *batch);
void        d2_set_auto_reset(D2Batch *batch, int enabled);
int         d2_batch_auto_reset(const D2Batch *batch);
size_t      d2_batch_vram_bytes(const D2Batch *batch);
uint32_t    d2_seed_for_env(uint32_t base_seed, int env_idx, uint32_t epoch);
```

**PyTorch interop:** a GPU policy can write `[num_envs, agents]` `D2Action` structs
(`int32 cmd, float tx, float ty, int32 target_idx` = 16 bytes) into a CUDA tensor, pass its
`data_ptr()` to `d2_step_batch_device()`, then read observations directly from `d2_get_obs_ptr()`
(zero-copy on the same device). Because the step is asynchronous on the batch stream, call
`d2_batch_synchronize(batch)` or synchronize via `d2_batch_get_stream(batch)` before consuming outputs
from another stream.

## Block size and kernel tuning

- Default block size is **128** threads/block (register-pressure-friendly for the inlined simulation
  kernel; compact `__launch_bounds__(256)` allows both 128 and 256).
- Select **256** at runtime with `D2_CUDA_BLOCK=256` before `d2_create_batch()`, or per batch via
  `d2_set_block_size(batch, 256)`. Allowed values are `128` and `256`.
- On Hopper (`sm_90`, H100) and Blackwell (`sm_120`), test both on the target GPU: `128` generally
  wins when per-thread register counts limit occupancy; `256` can reduce block-scheduling overhead
  when register usage is low. The benchmark prints the active block size per row.

## Building on a GPU host

`nvcc` is not present on CPU-only dev machines; build on the GPU host (e.g. Colab H100 / RTX 50xx):

```bash
# H100 / H200 (Hopper sm_90)
make cuda CUDA_ARCH=sm_90
# Blackwell (default in Makefile)
make cuda CUDA_ARCH=sm_120
# Other: sm_80 (A100), sm_89 (L4/L40S), etc.

# Produces build/libdota2_cuda.so and build/bench_cuda
```

The Makefile `cuda` target compiles `dota_cuda.cu` into `build/libdota2_cuda.so` and links
`cuda_bench.cu` + `dota_cuda.cu` into `build/bench_cuda`.

## Benchmark

```bash
./build/bench_cuda                 # 1024, 4096, 8192, 16384 envs (1v1_SF)
./build/bench_cuda --steps 200 --warmup 20 --seed 123 --envs 1024,8192
```

- Actions are generated on-device each step (`d2_fill_random_actions_device`), then stepped through
  `d2_step_batch_device(batch, d2_get_action_ptr(batch), 4)` — **zero host↔device copies** in the
  timed loop.
- Timing uses CUDA events on the batch stream; each size is warmed up before measurement.
- Printed columns:
  - `Env-steps/s` = `num_envs * measured_steps / elapsed_seconds`
  - `Ticks/s` = `Env-steps/s * action_repeat` (simulation ticks at 30 Hz)
  - `VRAM MB` = total batch allocation (map + env states + obs/rew/done/actions/epochs/mask, MiB)
  - `Dota years/day` = aggregate simulated Dota game time across all parallel envs per wall-clock
    day: `Env-steps/s * action_repeat / D2_TICK_HZ` game-seconds per wall-second, converted with
    `365.25 days/year`. (A single env advances `action_repeat / 30` game-seconds per env-step.)

## Parity check (`--parity`)

```bash
./build/bench_cuda --parity
```

Runs 64 parallel `1v1_SF` environments for 200 steps from the same seed and identical action stream
on both the host (calling the same `DOTA_HD` functions from `src/sim/dota_sim.cuh` compiled for host
by `nvcc`) and the CUDA batch, including auto-reset semantics. After the initial reset and every
step it compares all `obs` floats, `rew` floats and `done` bytes, reporting the maximum absolute
difference. Exit code is `0` only if all max abs diffs are `< 1e-4` with no NaNs; prints
`PARITY: PASS` or `PARITY: FAIL`.

## Map format and synthetic arena

- `d2_init_synthetic_mid_map()` builds a deterministic 256×256 mid arena: mid lane along `y = x`,
  river along `y = -x`, Radiant base at `(-7100, -7100)`, Dire base at `(7100, 7100)`, mid towers at
  `(±2600, ±2600)`, rune spots at `(-1800, 1800)` / `(1800, -1800)`, and 2,048 scattered trees in
  the side jungles. All landmark cells are walkable.
- `d2_save_map()` / `d2_load_map()` serialize header
  `{magic, version, nav_size, num_trees}` followed by `walk_grid[65536]`, `elev_grid[65536]`,
  `tree_x[2048]`, `tree_y[2048]` and 12 landmark floats (byte layout matches the raw `D2MapData`
  struct, 213,056 bytes). Return `0` on success, `-1` on error.
