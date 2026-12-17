# dota2.c

Clean-room, single-source **C / C++ / CUDA** Dota 2 simulation engine & self-play RL environment — built to run **thousands of parallel Dota 2 matches simultaneously on a single GPU** (and >1,000,000 ticks/sec on a 4-core CPU).

Zero Valve assets or binaries are included in this repository. Map geometry (`.d2map`) can be compiled locally from a user's legally installed Dota 2 client (`dota.vpk` → `dota.gnv` + Source 2 entity lump) or generated synthetically (`--synthetic-742`).

## Architecture

- **Single-source physics (`DOTA_HD`)**: [`include/dota2.h`](include/dota2.h) + [`src/sim/dota_sim.cuh`](src/sim/dota_sim.cuh) compile identically under `g++` (CPU) and `nvcc` (CUDA Hopper/Blackwell), with zero STL/heap allocations inside the step loop.
- **CPU backend**: [`src/sim/dota_cpu.cpp`](src/sim/dota_cpu.cpp) — 72 KB shared library (`libdota2_cpu.so`), multithreaded stepping, **3,189 unit tests** ([`src/tests/test_sim.cpp`](src/tests/test_sim.cpp)).
- **Zero-copy CUDA backend**: [`src/cuda/dota_cuda.cu`](src/cuda/dota_cuda.cu) + [`src/cuda/cuda_bench.cu`](src/cuda/cuda_bench.cu) — 1 thread per environment, contiguous device tensors, stream-isolated `d2_step_batch_device`, host/GPU parity verification.
- **Offline Source 2 VPK & 7.42 VDF compilers**: [`src/tools/compile_map.py`](src/tools/compile_map.py) parses VPK v2, `maps/dota.gnv`, and KV3 v5 Zstd entity lumps (`ent_dota_tree`, towers, fountains, rune spawners) into byte-exact 213,056-byte `D2MapData` files. [`src/tools/compile_vdf.py`](src/tools/compile_vdf.py) generates [`include/dota2_vdf_gen.h`](include/dota2_vdf_gen.h).
- **2D playable client & Self-Play PPO**: [`web/play_server.py`](web/play_server.py) + [`web/index.html`](web/index.html) (live 30 Hz HTML5 Canvas 1v1 client) and [`rl/env_wrapper.py`](rl/env_wrapper.py) + [`rl/train_ppo_sf.py`](rl/train_ppo_sf.py) (zero-copy PyTorch/CuPy PPO with self-play league, MLflow logging, and Hugging Face checkpoint backup).

## Quick Start

```bash
# Build CPU library, tests, and benchmark
make cpu test bench
./build/test_sim
./build/bench_cpu

# Compile map (synthetic or from your local Dota 2 client)
python3 src/tools/compile_map.py --synthetic-742 --out build/dota_742.d2map
# python3 src/tools/compile_map.py --vpk /path/to/dota/maps/dota.vpk --out build/dota_742.d2map

# Play 1v1 SF in the browser
python3 web/play_server.py --port 8080 --map build/dota_742.d2map

# On CUDA GPU (Hopper sm_90 / Blackwell sm_120)
make cuda
./build/bench_cuda --parity
python3 rl/train_ppo_sf.py --device cuda --num-envs 4096
```

## Benchmarks (Stage 1 — 1v1 Mid Shadow Fiend, 30 Hz, `action_repeat=4`)

| Hardware | Batch (`envs`) | Env-steps / sec | Sim ticks / sec | Dota years / day |
|---|---:|---:|---:|---:|
| 4-core ARM CPU (`antoch`) | 512 | 275,641 | 1,102,564 | 100.7 |
| Python `Dota2VecEnv` + 2× scripted bots (real 7.42 VPK map) | 8 | 36,053 | 144,212 | 13.2 |
