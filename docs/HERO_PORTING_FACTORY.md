# 1:1 Hero-Porting Factory & Swarm Verification Pipeline

This document specifies the scalable engineering pipeline ("Hero-Porting Factory") for bringing **`dota2.c`** from Stage 3 (generic opcode VM across 127 heroes) to **true 1:1 Dota 2 Patch 7.42 parity (`cs2.c`-grade)** across all **127 heroes**, **190+ shop/neutral items**, and **real `.dem` match replays** — using parallel AI coding swarms (OpenCode `deepseek-v4.1-flash`) backed by automated differential live-game oracles and OVH Virtax CoW micro-VMs.

---

## 1. Core Principle: Closed-Loop Differential Verification

Hand-writing 127 heroes sequentially or approximating them with generic opcodes fails for RL: agents exploit simulator bugs that do not transfer to real Dota 2. Instead, every hero, ability, and item is ported through a **closed-loop automated factory**:

```mermaid
flowchart LR
  O[(Live Dota 2 7.42 Oracles<br/>1,495 Hero Scenes + 365 Item Scenes<br/>+ OVH Linux Client build 7037<br/>+ Pro .dem Replays)] --> V[verify_scene_1to1.py<br/>Tick-by-Tick Diff]
  H[src/sim/heroes/hero_X.cuh<br/>Pure POD DOTA_HD] --> B[libdota2_cpu.so<br/>d2_run_scene C API]
  B --> V
  V -->|Exact Diff: hit #k dmg/time,<br/>mana, CD, stun/slow, pos| W[OpenCode Swarm Worker<br/>3-5 heroes / worker]
  W -->|Iterate until 100% PASS| H
  H -->|PR per batch| CI[GitHub Actions CI +<br/>OVH Virtax CoW VMs<br/>60s full test + fuzz + parity]
  CI -->|Green| M[main]
```

**Hard Clean-Room Invariant:** Zero Valve assets, binaries, tooltip strings, or raw VPK/demo payloads are ever committed to git. All live oracle recordings live outside git (or as reduced numeric diff reports). All hero implementations are clean-room `DOTA_HD` C/CUDA.

---

## 2. Pillar 1 — Shared 1:1 Engine Primitives (`src/sim/dota_sim.cuh`)

Before fanning out hero workers, the single-source `DOTA_HD` core provides the exact fixed-size, zero-heap primitives shared by CPU and CUDA:

| Primitive | Fixed POD Budget | Purpose |
|---|---:|---|
| **GridNav A\* + Unit Hull Collision** | 256×256 `dota.gnv` + `hull_radius` (`24u` hero / `16u` creep) | Real pathfinding around cliffs/trees/fountain, true **creep-blocking** and body-blocking |
| **Modifier Pool (`D2Modifier`)** | 16 active slots / hero | Unified buffs, debuffs, DoT periodic thinkers (`interval`), auras, stat deltas (`armor, mr, ms_pct, as, dmg, evasion, status_res`), states (`STUN, SILENCE, ROOT, DISARM, HEX, FEAR, BREAK, BKB, INVULN`) |
| **Linear Waves & Homing Projectiles** | 128 slots / env | Exact travel-time linear waves (Dragon Slave, Requiem lines, Powershot, Earth Spike) + disjointable/homing attack & spell projectiles |
| **Delayed Area Thinkers (`D2Thinker`)** | 32 slots / env | Delayed/channelled AoE spells (Light Strike Array, Acid Spray, Shrapnel, Chronosphere, Upheaval, Ice Path) |
| **PRD RNG (`d2_sim_prd_roll`)** | Per-hero streak counter | True Pseudo-Random Distribution for crits (PA, Jugg, WK), bashes (Slardar, Void, Roshan), and evasion/uphill miss |
| **Summons & Illusions (`D2Summon`)** | 32 slots / env | Manta/CK/TB/Naga illusions (with 7.42 Item Potency: 20% illusion / 35% Manta), Forged Spirits, Wolves, Plague Wards, Warlock Golem |
| **Scene Runner C API (`d2_run_scene`)** | CPU verification entry point | Loads a deterministic scene spec (units, positions, levels, abilities, talents, Scepter/Shard, items, timed orders) and emits a full tick-by-tick combat log (damage instances, mana, CDs, status intervals, stat timelines, positions) |

---

## 3. Pillar 2 — Modular Per-Hero Layout (Zero Merge Conflicts)

Every hero is isolated in its own header so **6–12 parallel swarm workers** can port 20–40 heroes simultaneously with zero file collisions:

```text
src/sim/
  dota_sim.cuh                # Shared primitives, tick loop, modifier/thinker/projectile engines
  dota_scene.cpp              # d2_run_scene() JSON/struct harness for 1:1 live oracle testing
  heroes/
    hero_registry.cuh         # Static dispatch table mapping hero_id -> init/cast/on_attack/on_hit/on_tick/on_death
    hero_nevermore.cuh        # Shadow Fiend (innate + Q/W/E/R + Feast of Souls + Presence + talents/aghs/shard)
    hero_lina.cuh             # Lina
    hero_axe.cuh              # Axe
    ...                       # 1 file per hero (127 total)
  items/
    item_registry.cuh         # Active/passive item hooks (190 shop + 67 neutral)
```

Each `hero_<name>.cuh` exports a small, uniform pure-`DOTA_HD` hook table (`on_spawn`, `on_cast`, `on_attack_land`, `on_take_damage`, `on_tick`, `on_death`) using **only** `D2_ALL_HEROES_742` numeric tables and shared engine primitives (no STL, no heap, no `printf`, 100% `nvcc` compatible).

---

## 4. Pillar 3 — Automated 1:1 Scene Oracle (`src/tools/verify_scene_1to1.py`)

### Oracle Data Sources (Already Available Locally / On OVH)
1. **Recorded Live Dota 2 Patch 7.42 Hero Demo Scenes** (`/home/ubuntu/dota2-sandbox/tools/live/out/`):
   - **1,495 hero ability scenes** (base, talents, Scepter, Shard) in `scenes/*.live.json`
   - **365 item scenes**
   - **95,687 resolved `GetSpecialValueFor` values** (`values_live.json`)
   - **127 heroes × levels 1–30 exact stats** (`static_live.json`)
2. **OVH Bare-Metal Linux Dota 2 Client** (`root@137.74.95.221:/srv/dota2-client`, build `7037`):
   - Direct VPK verifier (`src/tools/ovh_live_oracle.py --verify-vpk`)
   - Linux Hero Demo Lua scene probe (`simlab_dota2c_probe.lua`) for map/highground/turn-rate/tower/Roshan scenes that flat-arena dumps do not cover.
3. **Pro `.dem` Match Replays** (`/home/ubuntu/dota-world/`):
   - End-to-end replay parity gate: feed real mid-lane player orders from pro `.dem` matches into `dota2.c` and measure `(x, y)`, HP, mana, gold, CS, and tower HP error against real match frames.

### Tight Pass Criteria per Scene
- **Exact match required:** damage instance count, post-reduction damage magnitude (`≤ 0.5` HP or `≤ 0.5%`), mana cost (`floor`), cooldown, cast point (`± 1 tick @ 30 Hz`), status durations (`stun/silence/root/slow/hex/bkb`), and hero stat timelines (`HP, MP, armor, MR, MS, AS, dmg`).
- **Statistical match (chance procs):** crit/bash/uphill-miss magnitude exact on proc hits; proc frequency verified over 60s scenes.

---

## 5. Pillar 4 — Swarm Execution & Virtax VM CI Flow

### Worker Assignment Loop (6–8 Parallel OpenCode `deepseek-v4.1-flash` Workers)
1. Coordinator assigns each worker a disjoint batch of **3–5 heroes** (`src/sim/heroes/hero_<a..e>.cuh`).
2. Inside its turn, each worker runs an autonomous tight inner loop:
   ```bash
   # 1. Implement hero hooks in src/sim/heroes/hero_<name>.cuh
   # 2. Compile with -Wall -Wextra -Werror + CUDA stub syntax check
   # 3. Run 1:1 live oracle diff against all recorded scenes of that hero
   python3 src/tools/verify_scene_1to1.py --hero <name> --strict
   # 4. Run 5v5 adversarial fuzzer with that hero forced into lineup
   ./build/fuzz_sim --mode 1 --hero <hero_id> --envs 64 --steps 500
   ```
3. Worker iterates until **100% of its hero's live scenes PASS** (or documents an explicit missing engine primitive in `docs/ENGINE_GAPS.md` instead of hacking around it).
4. Coordinator opens one clean PR per worker batch, forks **parallel 2-vCPU OVH Virtax CoW VMs** (boot `< 1.0s` from `dsk_119ae31e5e053cc3a1c3`) + GitHub Actions CI, auto-merges green PRs, and logs wave coverage + throughput regressions to local MLflow (`experiment_id=7`).

### Staged Rollout Waves

| Wave | Scope | Exit Gate |
|---|---|---|
| **Wave 0 — Factory Foundation** | Engine primitives (A\*, hull collision, modifier/thinker/wave pools, PRD) + `d2_run_scene()` + `verify_scene_1to1.py` + `hero_registry.cuh` | 100% existing 6,746 tests green; `nevermore` passes **100% of SF live scenes**; `dota_742.d2map` zero stuck units |
| **Wave 1 — OpenAI Five 17-Hero Core** | Shadow Fiend, Anti-Mage, Axe, CM, Drow, Earthshaker, Juggernaut, Sven, Tiny, Windranger, Zeus, Lina, Lion, Witch Doctor, Lich, Sniper, Queen of Pain (+ core mid/early items) | **17/17 heroes 1:1 live-scene PASS** + **`.dem` 1v1 mid replay parity** + GPU PPO 1v1 SF training benchmark |
| **Wave 2 — Remaining 17 Live-Innate Heroes** | Close the 17 level-1 innate stat diffs from `ORACLE_PARITY_127.md` (DK Dragon Blood, Ursa Maul, Jakiro Double Trouble, Morphling, Centaur, Kez, etc.) | **`verify_oracle.py --all-127 --strict` → 127/127 PASS against live Hero Demo dump** |
| **Waves 3–6 — Full 127-Hero + 190-Item Roster** | 4 parallel swarm waves (~25–30 heroes + ~50 items per wave) | **127/127 heroes** & **190 items** live-scene verified, 1M-tick 5v5 fuzz soak `0 NaN`, CPU↔CUDA parity `< 1e-4`, throughput logged to MLflow |

---

## 6. Throughput & GPU Discipline

Every wave is gated on **zero performance regression** (within 10% of baseline) logged to MLflow (`dota2-c-sim`):
- Keep hot tick branchless where possible; store ability/hero numeric parameters in flat `const` tables (`D2_ALL_HEROES_742`, ability tables).
- Keep `D2EnvState` compact POD so **16,384 parallel 5v5 matches fit in < 1 GiB VRAM** on 24 GB (G4/RTX) and 80 GB (H100) GPUs.
- Verify `cuda_bench --mode both --parity` on GPU after each wave so CPU and CUDA never drift.
