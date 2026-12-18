# Real Dota 2 (Patch 7.42) — Honest Gap Specification & Closure Tracker

> **Purpose:** Brutally honest engineering inventory of everything missing between `dota2.c` (post-PR #53 baseline `37cb26b`) and a true **1:1 Patch 7.42 Dota 2 RL environment** at OpenAI Five fidelity — with exact mechanics, data structures, files, and quantitative acceptance gates.

---

## Baseline Audit (Commit `37cb26b`)

### Already Verified 1:1 / Near-1:1
- **127/127 Hero Base Stats (Patch 7.42):** `127/127` level-1 exact (`0.0000` error), `634/635` multi-level (`1/5/10/20/30`), including innates (Universal `0.45`, Ogre `0` INT, Medusa `0` STR HP, Huskar no mana, Invoker no `+2` attr levels).
- **Map Geometry & Vision:** Real 7.42 `256x256` `GridNav` (`64u/cell`), terrain elevation, trees, FoW + highground vision + Observer/Sentry True Sight (`0.0f` FoW leak verified).
- **Single-Tick 30 Hz Kinematics:** Teacher-forced `.dem` replay parity median `0.0042 px` laning (`0.0209 px` pooled).
- **Isolated Hero Demo Oracle:** `671/717` (`93.6%`) base scenes, `107/113` (`94.7%`) 66-item covered scenes.
- **Macro Skeleton:** 24 towers, 12 barracks (Super/Mega creeps), Roshan (day/night + Aegis/Cheese/Refresher), 10 couriers + burst, Glyph, TP Scroll, 18 camps, levels 1–30.

### Critical Gaps Blocking True 1:1 Dota 2 Fidelity

| # | Gap Category | What Is Missing Today | Target 1:1 Patch 7.42 Implementation | Owner Module | Status |
|---|---|---|---|---|---|
| **G1** | **Scene vs 5v5 Sim Split** | `dota_scene.cpp` had homing spell projectiles, attack passives/orbs/crits, full status bits, and Shard/Scepter slots not unified into `dota_sim.cuh`. | Extracted shared `DOTA_HD` combat engine (`sys_combat_unified.cuh`) called by `dota_sim.cuh` and compatible with `dota_scene.cpp`: 32 homing spell projectiles + Blink/Manta/Eul disjoint, 23 hero attack passives/crits/orbs/bashes/cleaves/lifesteal, phys/magic/all barriers, Status Resistance, Basic/Strong dispels, D/F extra slots. | `src/sim/systems/sys_combat_unified.cuh`, `src/sim/dota_sim.cuh`, `src/sim/dota_scene.cpp` | **DONE** (`test_sys_combat_unified` 164/164, `test_real_dota2_e2e` 6,246/6,246) |
| **G2** | **Items, Recipes, Backpack, Consumables & Neutral Crafting** | Previously 66 items, no recipe assembly, no 3-slot backpack, no Tango/Bottle/Dust/Smoke/Grenade/Lotus/toggles, no Neutral Artifacts/Enchantments, no sell/disassemble. | Auto-compiled **308 Patch 7.42 items** (191 shop, 35 non-shop, 48 Neutral Artifacts, 34 Enchantments) + **120 recipes** from `gamedata.json` into `include/dota2_items_742.h` (preserving all 66 legacy IDs). Full auto-combine across inv+stash+courier, off-shop stash routing, 3-slot backpack + 6s unlock CD, consumables, Power Treads/Armlet toggle (`cmd 21`), slot swap/sell/disassemble (`cmd 22`), Tier 1–4 neutral crafting. | `src/tools/compile_items_742.py`, `include/dota2_items_742.h`, `src/sim/systems/sys_items_742.cuh` | **DONE** (`test_sys_items_742` 3,247/3,247, `test_real_dota2_e2e` PASS) |
| **G3** | **Lane Physics, Aggro, Vision, Destructible Trees, Uphill Miss & Economy** | Previously no 500u creep aggro, simplified tower priority, non-uniform uphill miss, fixed vision, static trees, timer-only neutral camps, simplified gold/creeps. | Exact 500u creep aggro (2.3s dur / 3.0s CD); 5-tier tower priority + ally-creep de-aggro; 25% uphill miss (`src.z + 32 < dst.z`, bypassed by True Strike); 5:00/5:00 Day/Night cycle + per-hero `vis_day`/`vis_night`; 2048-bit destructible tree mask + 300s regrow updating GridNav & LOS; 18 camp spawnboxes for stack/pull/ward-block; reliable/unreliable gold + discrete `+1g/19 ticks` passive gold + comeback kill/assist + Siege/Flagbearer creeps. | `src/sim/systems/sys_lane_rules.cuh` | **DONE** (`test_sys_lane_rules` 123/123, `test_sim` 6,376/6,376) |
| **G4** | **Patch 7.42 Map Objectives** | Previously only basic mid river runes. | Full 7.42 objective state & tick engine (`D2ObjectivesState`, 940 B): Bounty/Water/7 Power (incl. Illusion Rune spawning 2 real illusions)/Wisdom runes, 2 Lotus Pools (Great/Greater combine), 2 Twin Gates (3.0s channel, 75 mana, cross-map TP), 8 Watchers (1.5s capture, 800u vision, 7m dur), Tormentor (20:00 spawn, 2500 HP + 2500 barrier + reflected AoE + lowest-NW Shard), 2 Outposts. | `src/sim/systems/sys_objectives_742.cuh` | **DONE** (`test_sys_objectives_742` 534/534, `test_real_dota2_e2e` PASS) |
| **G5** | **Summons, Illusions, Clones + Talents & Scepter/Shard** | Previously no managed summon/illusion/clone pool, no 10/15/20/25 Talent Tree, no Scepter/Shard runtime upgrades or D/F abilities in 5v5. | First-class `D2Summon[32]` pool in `D2EnvState` (illusions with dealt/taken multipliers, hero clones, combat summons, wards/eggs) with auto-assist & micro control; compiled all `127 x 8 = 1,016` Patch 7.42 talents + 16 summon templates + 2,106 modifiers + 104 Scepter/Shard granted abilities + per-hero `vis_day`/`vis_night` into `include/dota2_talents_742.h`; real talent choices + Scepter/Shard D/F casts (`cmd 19/20`). | `src/tools/compile_talents_742.py`, `include/dota2_talents_742.h`, `src/sim/systems/sys_summons_talents.cuh` | **DONE** (`test_sys_summons_talents` 6/6 suites, `test_real_dota2_e2e` PASS) |
| **G6** | **Entity-Centric OpenAI Five Obs & Full Action Space** | Previously flat `160`-float obs and 19 commands. | Preserved `160`-float obs AND added zero-copy Entity-Centric Observation (`d2_enable_entity_obs` / `d2_get_entity_obs_ptr`: `64` global + `128 x 48` FoW-masked entities = `6,208` floats) + **24 commands (`0..23`)** + `OpenAIFiveNet` (2.84M-param entity-attention policy with pointer target head & verified bitwise FoW masking) + upgraded live 2D client (`web/play_server.py`, `web/index.html`) rendering summons, Twin Gates, Lotus Pools, Watchers, Tormentor, Day/Night & cut trees. | `include/dota2_entity_obs.h`, `src/sim/systems/sys_entity_obs.cuh`, `rl/openai_five_net.py`, `rl/env_wrapper.py`, `web/play_server.py`, `web/index.html` | **DONE** (`0.0f` FoW leak on 160 & 6,208 dim; Entity-PPO CUDA smoke PASS) |
| **G7** | **Combat-Log Replay Parity, 5-Level Proof Pyramid & Strict 5v5 CPU↔CUDA Parity** | Previously 5v5 CPU↔CUDA parity drifted to `1.85` under `--use_fast_math`, and replay judge lacked combat-log/macro windows & unified proof certificate. | Enforced IEEE `--fmad=false` + `DOTA_HD_NOINLINE` on `dota_cuda.cu`; upgraded `cuda_bench.cu` to verify ALL 24 cmds (`0..23`) AND BOTH 160-dim & 6,208-dim Entity Obs on real NVIDIA GPU: **`1v1_SF` `obs=1.79e-7, ent=4.77e-7, rew=0.0`**; **`5v5` `obs=1.19e-6, ent=3.43e-6, rew=0.0`** (`0` NaNs, `PASS`); upgraded `verify_replay_parity.py` with Combat-Log/Macro audit; built `live_mirror_judge.py` (Level 4) & `parity_certificate.py` (`docs/PARITY_CERTIFICATE.md`). | `src/tools/build_cuda.py`, `src/cuda/cuda_bench.cu`, `src/tools/verify_replay_parity.py`, `src/tools/live_mirror_judge.py`, `src/tools/parity_certificate.py` | **DONE** (All 5 Proof Levels `L1–L5` PASS + MLflow logged) |

---

## Acceptance Criteria for Goal Completion

1. **Zero-Warning Build (CPU & CUDA):** All C/C++/CUDA headers and test binaries compile cleanly with `-O3 -std=c++17 -Wall -Wextra -Werror` and real `nvcc` on Colab GPU.
2. **All Standalone & Integrated Tests 100% PASS:**
   - `test_sys_items_742`, `test_sys_lane_rules`, `test_sys_objectives_742`, `test_sys_summons_talents`
   - `test_sim`, `test_full_dota2_macro`, `test_fow_leak` (flat 160 AND entity 6,208 `0.0f` leak), `test_nav`, `test_items_ext`, `fuzz_sim --all-modes` (all 24 commands)
3. **Hero Demo & Oracle Parity:**
   - `verify_oracle.py --strict` (12/12 SF) & `--all-127 --strict` (127/127, `0.0000` err)
   - `verify_scene_1to1.py --all-base` `>= 94%`, `--items-covered` `>= 94%`, `--levels-127` `>= 99.8%`
4. **30 Hz `.dem` Replay Parity + Combat-Log Audit:**
   - Teacher-forced median `< 0.05 px`, full combat-log/macro audit report regenerated with zero crashes and tracked deltas.
5. **Real GPU Validation (Colab L4 / G4 / H100):**
   - CPU↔CUDA parity `< 1e-4` for BOTH `1v1_SF` AND `5v5` (`0` NaNs)
   - Real CUDA throughput benchmark + `OpenAIFiveNet` entity-obs zero-copy CUDA PPO smoke
   - All results logged to MLflow (`experiment_id=7`, `dota2-c-sim`).
6. **Live Playable Web Client (`https://dota2c.wolframko.dev`):**
   - Upgraded to live-render summons/illusions, runes, Twin Gates, Lotus Pools, Watchers, Tormentor, Day/Night lighting, backpack/neutral slot, and talents at 30 Hz.
7. **Clean-Room Git Hygiene:**
   - Zero Valve binaries/assets/lore committed, all changes committed & PR-verified cleanly on GitHub `Wolframko/dota2.c`.
