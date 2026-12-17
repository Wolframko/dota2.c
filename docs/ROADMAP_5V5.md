# 5v5 Roadmap — Engineering Blueprint

Status: Stage 1 (1v1 Shadow Fiend) is complete. This document specifies the
memory budget, CUDA divergence strategy and phased rollout for the full 5v5
engine over all 127 Patch 7.42 heroes.

Core invariants stay unchanged: single-source `DOTA_HD` simulation in
`src/sim/`, `include/dota2.h` as the ABI contract, bit-exact CPU/CUDA parity,
and **zero Valve assets or tooltip strings in git** (numeric balance only,
including the generated `include/dota2_heroes_742.h`).

---

## 1. State memory budget

### 1.1 Current 1v1 state (measured, `sizeof` on x86-64 C99)

| Struct | Bytes |
|---|---:|
| `D2Hero` | 176 |
| `D2Creep` | 48 |
| `D2Tower` | 48 |
| `D2Projectile` | 36 |
| `D2Rune` | 12 |
| `D2Action` | 16 |
| **`D2EnvState`** | **8,400** (8.20 KiB) |
| `D2MapData` (shared once/batch) | 213,056 |

Per-env batch footprint today: state 8,400 B + obs `2 × 160 × 4 = 1,280 B` +
reward 8 B + done 1 B = **9,689 B (~9.46 KiB)**.

### 1.2 Proposed 5v5 `D2EnvState5v5` (POD, fixed-size)

The existing `D2Hero` already carries the 6-slot consumable array and the
current limits (`D2_MAX_HEROES=10`, `D2_MAX_CREEPS=64`, `D2_MAX_TOWERS=24`)
were sized for 5v5; Stage 2 grows the per-entity records to hold real ability
runtime, items, buffs and neutral/Roshan state.

| Component | Count × bytes | Bytes |
|---|---:|---:|
| Header / scalars / team gold, timers | 128 | 128 |
| `D2Hero5v5` (176 base + 48 ability runtime + 24 net inventory delta + 96 modifiers + 24 talents/aghs/buyback) | 10 × 368 | 3,680 |
| Lane creeps (lane id, waypoint, siege flag) | 64 × 56 | 3,584 |
| Neutral creeps (camp id, level, respawn timer) | 64 × 56 | 3,584 |
| Towers (22 = 11 per side: T1–T4 + shrines) | 22 × 64 | 1,408 |
| Roshan | 1 × 160 | 160 |
| Projectiles | 128 × 40 | 5,120 |
| Runes (6 types in 7.42) | 6 × 16 | 96 |
| Wards (observer/sentry) | 24 × 24 | 576 |
| Summons / illusions | 32 × 96 | 3,072 |
| Couriers | 2 × 64 | 128 |
| FX / misc timers | 256 | 256 |
| **`D2EnvState5v5`** | | **21,792** (21.28 KiB) |

5v5 observation: `D2_OBS_DIM_5V5 = 512` floats/agent (self + 9 allies + 9
enemies + lane/tower/creep/neutral/rune global features, FoW-masked), i.e.
`10 × 512 × 4 = 20,480 B` per env. Rewards 40 B + done 1 B.

**Total per 5v5 env: 42,313 B (~41.3 KiB)** (state + obs + rew + done).

### 1.3 VRAM fit (state + obs + rew + done only)

| Envs | 1v1 now | 5v5 total | 5v5 GiB | % of 24 GB (RTX 4090 / G4-class) | % of 80 GB (H100) |
|---:|---:|---:|---:|---:|---:|
| 4,096 | 39.7 MB | 173.3 MB | 0.16 | 0.72% | 0.22% |
| 8,192 | 79.4 MB | 346.6 MB | 0.32 | 1.44% | 0.43% |
| 16,384 | 158.7 MB | 693.3 MB | 0.65 | 2.89% | 0.87% |
| 32,768 | 317.5 MB | 1.39 GB | 1.29 | 5.78% | 1.73% |
| 65,536 | 635.0 MB | 2.77 GB | 2.58 | 11.55% | 3.47% |

Even double-buffered observations (ping-pong for async policy inference) add
only 20,480 B/env: 16,384 envs ≈ **0.96 GiB**. `D2MapData` stays 208 KiB per
batch, independent of env count.

**Conclusion:** at 16,384 envs the batch state is under 3% of a 24 GB card and
under 1% of an 80 GB H100. Memory is not the 5v5 scaling bottleneck; the
remaining ~23 GB / ~79 GB is available for policy/critic weights, Adam state
and activations. 4,096–16,384 envs fit comfortably on both classes, and
32,768–65,536 envs are viable on H100-class memory if compute allows.

---

## 2. CUDA branch / warp divergence on heterogeneous heroes

A warp of 32 lanes each stepping one environment will see up to 10 different
heroes per env, each with a different ability implementation. A naive
`switch (hero_id)` or `switch (ability_id)` inside the tick kernel serialises
divergent paths (up to 10× instruction issue waste per warp).

Mitigation stack, in order of impact:

1. **AoS → SoA split for the hot tick.** Keep `D2EnvState5v5` contiguous for
   snapshot/copy, but upload to a structure-of-arrays batch layout
   (`x[envs]`, `y[envs]`, `hp[envs]`, ... per entity stream) so every lane's
   access is coalesced. Entity slots are indexed `(env, slot)`; the hero loop
   runs `for slot in 0..9` outside the kernel or as a uniform loop bound.
2. **Data-driven ability opcode VM (no per-hero code branches).** Compile each
   ability level into a fixed-width micro-op stream:
   `struct D2Op { uint8_t op; uint8_t dst; uint8_t src; uint8_t flags; float imm; }`
   (8 bytes). Examples: `OP_DAMAGE_PROJECTILE`, `OP_APPLY_MODIFIER`,
   `OP_BLINK`, `OP_SUMMON`, `OP_HEAL`, `OP_SET_COOLDOWN`. Hero identity and
   ability identity disappear from the execution path; only opcode handlers
   branch, and all lanes in a segment execute the same opcode at the same
   program step. Per-hero balance values become table lookups in
   `D2_ALL_HEROES_742` / ability tables, not control flow.
3. **Opcode instance batching.** Each tick, generate ability-cast instances
   `(env, caster_slot, ability_id, level, target)` into a compact work queue.
   Segmented radix-sort (CUB `DeviceSegmentedRadixSort`) by `ability_id` and
   then by micro-op index, so warps are filled with identical opcodes. At
   ≤10 casts/env × 16k envs this is ≤160k small records (~2.5 MB), sorted in
   well under a millisecond on H100. Handle overflow deterministically by
   draining the queue in fixed-size passes within the tick.
4. **Warp compaction for rare branches.** Inside an opcode handler, use
   `unsigned mask = __ballot_sync(0xffffffffu, active)` and compact surviving
   lanes with `__fns`/`__shfl_sync` before calling expensive helpers (damage
   resolution with evasion, summon spawn, Roshan aggro). Idle lanes exit the
   inner loop early instead of predicated-stalling to the max trip count.
5. **Lineup bucketing (optional, for self-play).** Meta self-play repeats a
   small set of lineups. Sort env indices by team composition once at reset
   (and on re-bucket); envs in the same warp then share the same 10-hero mix,
   making even the fallback per-hero paths near-uniform. This is an
   optimisation only — correctness must not depend on bucket order.
6. **Branchless inner math.** Damage/armor/MR formulas, level scaling and
   modifier expiry use predicated selects, not `if` chains. Avoid
   `div`/`sqrt` in inner loops; precompute reciprocals into the ability tables.

Instrumentation gate: Nsight Compute issue-slot utilisation
(`smsp__thread_inst_executed_per_inst_executed`) target ≥ 0.75 on a
heterogeneous 20-hero lineup, measured before/after stages 2 and 3. Log the
metric with each benchmark run in MLflow.

---

## 3. Phased rollout

### Stage 1 — 1v1 Shadow Fiend (done)

- Single-source `DOTA_HD` 1v1 SF mirror match, CPU + CUDA bit-exact.
- `D2EnvState` 8,400 B, `D2_OBS_DIM=160`, action repeat 4 (7.5 Hz decisions).
- `D2_SF_742_SPEC` matches 7.42 SF numbers; `src/tools/bench_cpu.cpp` and
  `src/tools/bench_scaling.cpp` measure throughput. Reference run on the
  4-core ARM dev host: 1v1 at 1024 envs ≈ 280k env steps/s (≈102 sim
  years/day); 5v5 scaffold at 1024 envs ≈ 154k env steps/s.

### Stage 2 — 7.42 parity + 5v5 3-lane macro + 20 heroes (next)

Deliverables:
- **Roster data:** `include/dota2_heroes_742.h` (`D2HeroBase742
  D2_ALL_HEROES_742[127]`, generated by `compile_vdf.py --all-127` from
  `gamedata.json`, patch_spec fallback). Wire it into hero setup; verify the 20
  `TOP20_HEROES` against the existing `D2HeroSpec` table.
- **Map & macro:** 3 lanes (top/mid/bottom) with waypoints, creep waves of
  3 melee + 1 ranged per lane at 0:00 and every 30 s, 22 towers across T1–T4
  plus shrines, fountains, 6 rune types, Roshan pit, 2×9 neutral camps with
  respawn timers, lane assignment for 5 heroes/side (2-1-2).
- **20 heroes:** all four basic abilities for the `TOP20_HEROES` list compiled
  into the opcode VM, 6-slot inventory (10 clean-room items from `compile_vdf.py`),
  shared XP/gold, last-hit/deny, buyback, respawn, wards.
- **Observation/action ABI:** `D2_OBS_DIM_5V5=512`, 10-agent action layout
  (already `D2_MAX_HEROES=10`), `D2_MODE_5V5` reset/spawn path.
- Exit gates: CPU/CUDA state-hash equality for all 20 heroes (≤1e-5 float
  delta, exact integer fields); 1M-step soak with no NaN; deterministic replay
  from seed+action log; 5v5 throughput ≥ 150k env steps/s at 1024 envs CPU
  reference and ≥ 1M on GPU; memory measured within 5% of §1.2.

### Stage 3 — 127 heroes verified against live Dota 2 Hero Demo oracle

- **Oracle:** OVH Linux client at `137.74.95.221` (`/srv/dota2-client`).
  Drive scripted Hero Demo / demo-mode matches per hero (`-console`,
  `dota_launch_custom_game` or demo hero command), capture combat log +
  `dota_gamestats` / entity snapshots, and reduce them offline to numeric fact
  JSON checked into the repo (no raw VPK/demo payloads).
- **Verification matrix:** 127 heroes × 4 abilities (plus ultimates/talents):
  base stats vs `D2_ALL_HEROES_742`, then per-ability damage, mana, cooldown,
  cast point, range and level scaling vs the oracle. Tolerances: exact for
  integer base stats and timings; ≤0.5% relative for derived damage/armor.
- **CI gate:** regenerated header diff must be empty; oracle comparison report
  per hero must be 127/127 pass. Any mismatch files an issue with the hero id
  and field, never an inline "known difference".
- **Rollout:** enable heroes in waves (20 → 60 → 127) behind the roster count;
  each wave requires full CPU/CUDA parity, soak test, throughput regression
  within 10% (logged to MLflow), and oracle pass. Final step re-runs the
  scaling benchmark on 4096/8192/16384 envs for the MLflow report.

---

## 4. Risks and mitigations

| Risk | Mitigation |
|---|---|
| Divergent ability code tanks GPU utilisation | Opcode VM + segmented sort + compaction (§2); gate on Nsight issue-slot metric |
| 5v5 state growth blows VRAM budget | Fixed POD structs, 42.3 KiB/env measured plan; table in §1.3; no per-env heap |
| CPU/CUDA parity drift on float ordering | Single `DOTA_HD` source; same opcode order and RNG stream; hash-gated CI |
| Oracle flakiness / Steam updates on OVH | Pin client build in oracle metadata; retry harness; commit reduced numeric facts, not live captures |
| Valve asset leakage | Numeric-only generated headers; `.gitignore` for `.d2map`/VPK/demo artifacts; CI grep for tooltip strings |
| Hero roster drift across patches | Generator asserts 127 enabled patch 7.42 heroes; `NON_ROSTER_742_NPCS` documents exclusions (`target_dummy`, `bex`) |
