# dota2.c CUDA backend (`libdota2_cuda.so`)

GPU-native implementation of the full C ABI in [`include/dota2.h`](../../include/dota2.h), built on the
single-source `DOTA_HD` simulation functions in `src/sim/dota_sim.cuh`.

Files:

| File | Purpose |
|---|---|
| `src/cuda/dota_cuda.cu` | CUDA batch backend: kernels, full `include/dota2.h` API, self-contained synthetic map + `.d2map` load/save, CUDA-native extensions |
| `src/cuda/cuda_bench.cu` | Throughput sweep (`--mode 0\|1\|both`, `--json`) + CPU-vs-CUDA parity mode (`--parity`, 1v1_SF and 5v5) |
| `src/cuda/README.md` | This document |

All map helpers (`d2_init_synthetic_mid_map`, `d2_load_map`, `d2_save_map`) are compiled into
`libdota2_cuda.so`, so the library is completely self-contained.

## Architecture

- **One CUDA thread per environment.** Each thread owns one `D2EnvState` (Stage 3: **9,592 bytes**)
  from the device array and calls `d2_sim_reset_env` / `d2_sim_build_obs` / `d2_sim_step_env` from
  `src/sim/dota_sim.cuh`.
- **Map uploaded once.** `D2MapData` (213,056 bytes) is allocated once in device global memory per
  batch and passed to kernels as `const D2MapData * __restrict__` (read-only cache path; never
  copied into registers or shared memory).
- **Contiguous device buffers** (`D2Batch`):

| Buffer | Layout | 1v1_SF bytes/env | 5v5 bytes/env | Purpose |
|---|---|---:|---:|---|
| `d_map` | `D2MapData` (once per batch) | — (213,056 shared) | — (213,056 shared) | read-only map in global memory |
| `d_envs` | `[num_envs]` `D2EnvState` | 9,592 | 9,592 | full simulation state |
| `d_obs` | `[num_envs, agents_per_env, D2_OBS_DIM]` float | 1,280 | 6,400 | observations (160 floats/agent) |
| `d_rew` | `[num_envs, agents_per_env]` float | 8 | 40 | per-agent step rewards |
| `d_done` | `[num_envs]` uint8 | 1 | 1 | done flags |
| `d_actions` | `[num_envs, agents_per_env]` `D2Action` (16 B) | 32 | 160 | device action staging buffer |
| `d_epochs` | `[num_envs]` uint32 | 4 | 4 | deterministic per-env reset epoch |
| `d_reset_mask` | `[num_envs]` uint8 | 1 | 1 | staging for `d2_reset_batch` |
| `d_lineup` | `D2_MAX_HEROES` int32 (once per batch) | — (40 shared) | — (40 shared) | 10-slot hero draft staging for `d2_set_lineup` |
| **Per-env subtotal** | | **10,918** | **16,198** | state + obs + rew + done + actions + epochs + reset_mask |
| **Batch total** | | `213,056 + N × 10,918` | `213,056 + N × 16,198` | reported by `d2_batch_vram_bytes()` (excludes the fixed 40 B `d_lineup`) |

`agents_per_env` is `2` for `D2_MODE_1V1_SF` (Radiant slot 0, Dire slot 5) and `10` for `D2_MODE_5V5`.

### Stage 3 `sizeof` and VRAM table

Verified with `g++ -std=c++17` against `include/dota2.h`:

| Struct | Stage 1 bytes | Stage 3 bytes |
|---|---:|---:|
| `D2Hero` | 176 | **228** |
| `D2Creep` | 48 | **52** |
| `D2Tower` | 48 | **48** |
| `D2Projectile` | 36 | **36** |
| `D2Rune` | 12 | **12** |
| `D2Roshan` | — | **48** |
| `D2Ward` | — | **16** |
| `D2Action` | 16 | **16** |
| `D2MapData` (shared once/batch) | 213,056 | **213,056** |
| **`D2EnvState`** | 8,400 | **9,592** |

Exact `d2_batch_vram_bytes()` totals (map + per-env allocations above; MiB = 1,048,576 B):

| Envs | 1v1_SF bytes | 1v1_SF MiB | 5v5 bytes | 5v5 MiB |
|---:|---:|---:|---:|---:|
| 1,024 | 11,393,088 | 10.87 | 16,799,808 | 16.02 |
| 4,096 | 44,933,184 | 42.85 | 66,560,064 | 63.48 |
| 8,192 | 89,653,312 | 85.50 | 132,907,072 | 126.75 |
| 16,384 | 179,093,568 | 170.80 | 265,601,088 | 253.30 |

Even at 16,384 envs with 10 heroes/env, 5v5 state + observations + rewards + actions use ~253 MiB
VRAM; the synthetic/dota map is uploaded once per batch.

- **Per-batch `cudaStream_t`.** Every operation uses the batch's own non-blocking stream. No legacy
  default-stream synchronization, so batches can be overlapped with other streams.
- **Auto-reset (default ON).** When `d_done[env] == 1` at the start of a step, that environment is
  reset from its deterministic seed stream and then stepped. The step that produced `done` already
  returned its terminal obs/reward/done. Disable with `d2_set_auto_reset(batch, 0)` if an external
  trainer manages resets. Auto-reset preserves each env's `lineup[10]` draft.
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
- `d2_set_lineup(batch, hero_ids)` stores a 10-slot `hero_id[10]` draft (from
  `D2_ALL_HEROES_742`) into every environment and synchronizes. The draft is applied on the next
  reset: call `d2_reset_batch(batch, NULL)` to apply it immediately. Zero slots fall back to
  `D2_DEFAULT_5V5_LINEUP` in 5v5 and Shadow Fiend (`hero_id = 11`) in 1v1_SF.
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

`nvcc` is not present on CPU-only dev machines; build on the GPU host (e.g., Colab H100 / RTX 50xx):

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
./build/bench_cuda                        # default --mode 0: 1024,4096,8192,16384 envs (1v1_SF)
./build/bench_cuda --mode 1               # 5v5 (10 agents/env, default 5v5 lineup)
./build/bench_cuda --mode both            # both 1v1_SF and 5v5 sweeps
./build/bench_cuda --mode both --json     # machine-readable JSON for MLflow
./build/bench_cuda --steps 200 --warmup 20 --seed 123 --envs 1024,8192
```

- Actions are generated on-device each step (`d2_fill_random_actions_device`), then stepped through
  `d2_step_batch_device(batch, d2_get_action_ptr(batch), 4)` — **zero host↔device copies** in the
  timed loop.
- Timing uses CUDA events on the batch stream; each size is warmed up before measurement.
- Printed columns (one table per selected mode):
  - `Env-steps/s` = `num_envs * measured_steps / elapsed_seconds`
  - `Ticks/s` = `Env-steps/s * action_repeat` (simulation ticks at 30 Hz)
  - `VRAM MB` = total batch allocation (map + env states + obs/rew/done/actions/epochs/mask, MiB)
  - `Dota years/day` = aggregate simulated Dota game time across all parallel envs per wall-clock
    day: `Env-steps/s * action_repeat / D2_TICK_HZ` game-seconds per wall-second, converted with
    `365.25 days/year`. (A single env advances `action_repeat / 30` game-seconds per env-step.)
- `--json` suppresses the human tables and prints one JSON object to stdout:
  `tool`, `mode`, `timestamp_utc`, `action_repeat`, `tick_hz`, `steps`, `warmup`, `seed`,
  `gpu {name, sm, sms, global_mem_gib, block_env}`, and `results[]` rows with
  `{mode, mode_id, num_envs, steps, block, elapsed_s, env_steps_per_sec, ticks_per_sec,
  vram_bytes, vram_mb, dota_years_per_day}`. Suitable for logging directly to MLflow.

## Parity check (`--parity`)

```bash
./build/bench_cuda --parity                   # 1v1_SF parity (default)
./build/bench_cuda --mode 1 --parity          # 5v5 10-hero parity
./build/bench_cuda --mode both --parity       # both checks (JSON with --json)
```

Runs 64 parallel environments for 200 steps from the same seed and identical action stream on both
the host (calling the same `DOTA_HD` functions from `src/sim/dota_sim.cuh` compiled for host by
`nvcc`) and the CUDA batch, including auto-reset semantics. The action generator covers commands
`0..14` (`NOOP` through `ATTACK_ROSHAN`) with deterministic mode-appropriate targets.

- **`1v1_SF`** (2 agents/env): Radiant slot 0 vs Dire slot 5, default Shadow Fiend (`hero_id = 11`).
- **`5v5`** (10 agents/env): calls `d2_set_lineup(batch, D2_DEFAULT_5V5_LINEUP)` followed by
  `d2_reset_batch(batch, NULL)` on the CUDA batch, and mirrors both reset epochs plus the same
  10-hero draft on the host reference (`Anti-Mage, Shadow Fiend, Earthshaker, Crystal Maiden, Lina`
  vs `Juggernaut, Queen of Pain, Axe, Lion, Witch Doctor`). Both modes explicitly set the lineup
  (`zeros` for 1v1, `D2_DEFAULT_5V5_LINEUP` for 5v5) and reset through the public
  `d2_set_lineup` + `d2_reset_batch` path so the draft and epoch seeds are deterministic.

After the initial reset and every step it compares all `obs` floats, `rew` floats and `done` bytes,
reporting the maximum absolute difference. Exit code is `0` only if all selected modes have all max
abs diffs `< 1e-4` with no NaNs; prints `PARITY: PASS` or `PARITY: FAIL`. With `--json`, output is a
single JSON object with `"check":"parity"`, `"pass"`, and per-mode `results[]`
(`max_obs_diff`, `max_rew_diff`, `max_done_diff`, `nan_obs`, `nan_rew`, `device_terminals`).

## Syntax-checking without nvcc

`cuda_bench.cu` can be checked on a CPU-only machine with a minimal CUDA runtime stub header placed
earlier on the include path:

```bash
g++ -std=c++17 -O2 -Wall -Wextra -fsyntax-only -x c++ \
    -I/path/to/cuda_stub -Iinclude -Isrc/sim src/cuda/cuda_bench.cu
```

This compiles against the real `include/dota2.h` and `src/sim/dota_sim.cuh` and validates all host
and parity code paths (the stub only declares the small subset of `cuda_runtime.h` used by
`cuda_bench.cu`).

## Map format and synthetic arena

- `d2_init_synthetic_mid_map()` builds a deterministic 256×256 mid arena: mid lane along `y = x`,
  river along `y = -x`, Radiant base at `(-7100, -7100)`, Dire base at `(7100, 7100)`, mid towers at
  `(±2600, ±2600)`, rune spots at `(-1800, 1800)` / `(1800, -1800)`, and 2,048 scattered trees in
  the side jungles. All landmark cells are walkable.
- `d2_save_map()` / `d2_load_map()` serialize header
  `{magic, version, nav_size, num_trees}` followed by `walk_grid[65536]`, `elev_grid[65536]`,
  `tree_x[2048]`, `tree_y[2048]` and 12 landmark floats (byte layout matches the raw `D2MapData`
  struct, 213,056 bytes). Return `0` on success, `-1` on error.
