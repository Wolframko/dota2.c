# Tick-by-Tick 30 Hz Replay Parity & Pixel-Perfect Verification

This document defines the `.dem` replay verification harness for **`dota2.c`**: replaying real Dota 2 Patch 7.42 matches at native **30 Hz server tickrate (`action_repeat = 1`)** and validating **pixel-perfect parity** (`< 1.0 px` on the `1024×1024` Dota 2 overview map, where `1 px = 18.5` Dota world units) on every single tick.

---

## 1. End-to-End Verification Pipeline

```mermaid
flowchart LR
  D[Real Patch 7.42 .dem/.dem.zst<br/>30 Hz Source 2 Replay] --> R[tools/replay_extract<br/>Rust source2-demo 0.6.2]
  R --> B[.d2rep v1 Binary Trace<br/>Every 30 Hz tick + Orders + Combat Log]
  B --> V[src/tools/verify_replay_parity.py<br/>d2_load_snapshot + d2_step_1tick]
  S[build/libdota2_cpu.so<br/>dota2.c C/CUDA Engine] --> V
  V --> M[Tick-by-Tick Diff Metrics<br/>Δpos (u & px), Δyaw, ΔHP, ΔMP, Δgold, ΔCS, CombatLog]
  B --> W[Ghost-Overlay Viewer<br/>web/play_server.py + web/index.html]
  S --> W
```

---

## 2. Exact Coordinate & Tick Frame Alignment

- **Tickrate:** `30.0 Hz` (`D2_DT = 1/30 s`). Paused ticks (`m_nTotalPausedTicks`) are excluded so simulation `game_time` advances strictly in sync with server match ticks.
- **World Coordinates:**
  - Source 2 `CBodyComponent`: `wx = m_cellX * 128 + m_vecX - 16384.0`, `wy = m_cellY * 128 + m_vecY - 16384.0`.
  - Overview `1024×1024` pixel projection (`resource/overviews/dota.txt`: `pos_x=-9472`, `pos_y=9472`, `scale=18.5`):
    `px = (wx + 9472.0) / 18.5`, `py = (9472.0 - wy) / 18.5`.
  - **1 pixel = 18.5 Dota world units.** Therefore **pixel-perfect parity** requires:
    - Single-tick step delta error: `< 0.5 u` (`< 0.03 px`)
    - Sustained movement window (100–300 ticks / 3–10 s continuous orders): median `< 9.25 u` (`< 0.5 px`), p95 `< 18.5 u` (`< 1.0 px`)
    - Facing angle (`yaw`): `< 0.05 rad` (`< 3°`) during turn-rate rotation

---

## 3. Verification Modes

### Mode A — Open-Loop Tick-by-Tick Rollout (Strict Physics & Combat Gate)
1. Initialize `dota2.c` to the exact `.d2rep` ground-truth state at tick `T_0` (`d2_load_snapshot`: all 10 heroes' `(x, y, z, yaw, hp, max_hp, mp, max_mp, armor, move_speed, level, xp, gold, cs, denies, alive, cd[4])`, towers, creeps, Roshan).
2. For each tick `t = T_0 .. T_0 + K`:
   - Inject every `CDotaUserMsgSpectatorPlayerUnitOrders` issued at tick `t` (move, attack-target, attack-move, cast point/target/no-target, stop, hold, buyback).
   - Step `dota2.c` by **1 tick (`action_repeat = 1`)**.
   - Record per-hero `Δpos_u`, `Δpos_px = Δpos_u / 18.5`, `Δyaw`, `Δhp`, `Δmp`, `Δgold`, `Δcs`, and combat-log damage instance match.

### Mode B — Teacher-Forced Per-Tick Residual Audit (Pinpoints Exact Divergence Tick)
- Resets hero state to ground truth at tick `t` and steps 1 tick to `t+1` under tick `t`'s order.
- Immediately isolates **exact single-tick physics bugs** (turn-rate threshold `11.5°`, move-speed rounding, GridNav A\* corner cutting, unit hull collision `24u` hero / `16u` creep, cast-point tick quantization, projectile flight speed).

### Mode C — Live Visual Ghost-Overlay Replay Viewer (`https://dota2c.wolframko.dev`)
- Renders **Real `.dem` Ground-Truth Heroes & Creeps (cyan outline ghosts)** overlaid directly onto **`dota2.c` Simulated Heroes & Creeps (solid gold/team icons)** at 30 Hz / 60 FPS interpolation, with live per-tick `Δpx`, `ΔHP`, `ΔMP` HUD, tick scrubber, pause, and `+1 tick` single-stepping.

---

## 4. Clean-Room & Git Policy
- `.dem`, `.dem.zst`, `.dem.bz2`, and extracted `.d2rep` traces live strictly under gitignored `build/replays/`.
- Only clean-room code (`tools/replay_extract/`, `src/tools/verify_replay_parity.py`) and numeric parity reports (`docs/REPLAY_PARITY_REPORT.md`) are committed to git.
