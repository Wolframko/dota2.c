# dota2.c — Agent Guide

Clean-room, GPU-native **C/C++/CUDA Dota 2 simulation engine** (`libdota2_cpu.so` + `libdota2_cuda.so`) built for millions of steps/sec RL self-play and exact replay parity.

## Core Invariants
1. **Zero Valve assets in git:** Never commit `.vpk`, `.gnv`, textures, models, or raw Valve VDF files. Offline tools in `src/tools/` compile user-supplied Dota 2 files (e.g., from `/srv/dota2-client` on OVH `137.74.95.221`) into `.d2map` binaries excluded via `.gitignore`. Zero-VPK synthetic arena works out of the box for `make test`.
2. **Single-source CPU + CUDA physics (`DOTA_HD`):** All simulation logic lives in `src/sim/` using `DOTA_HD` (`__host__ __device__` under `nvcc`, `static inline` under `gcc`/`clang`) so CPU and CUDA execution are bit-for-bit identical.
3. **Single ABI contract:** `include/dota2.h` is the source of truth for state structs, observation layout, action space, and C API.
4. **Colab ephemerality & MLflow:** Any RL training logs every step/eval to local MLflow (`http://127.0.0.1:18930/api/2.0/mlflow`) and automatically uploads best checkpoints to Hugging Face (`wolframko/dota-world-model`).
