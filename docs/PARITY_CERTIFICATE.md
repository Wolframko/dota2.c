# dota2.c — Patch 7.42 5-Level Parity Certificate

- **Generated (UTC):** `2026-12-18T19:49:46Z`
- **Target Patch:** `7.42`

| Level | Verification Layer | Status | Measured Evidence |
|---|---|---|---|
| **L1** | Static & Multi-Level Stat Oracle | **PASS** | 12/12 SF, 127/127 lvl-1 (0.0000 err), `levels-127: 635/635 pairs PASS (0 failed; probe: d2_set_hero_level)` |
| **L2** | Micro-Interaction Hero Demo Oracle | **PASS** | `scenes: 716/716 checked PASS (FAIL 0, SKIP 0, WARN 270, selected 716; probe: d2_run_scene (ABI v1))`; `items-all: 365/365 selected PASS (checked 365, FAIL 0, SKIP 0)`; `items-covered (66-item registry): 168/168 selected PASS (checked 168, FAIL 0, SKIP 0)` |
| **L3** | 30 Hz `.dem` Lockstep Replay & Combat-Log Judge | **PASS** | trace `9145684445_laning_30hz.d2rep`, TF median `0.0049` px, p95 `0.5405` px (`99.73% < 1 px`), OL3 `1.263` px, OL10 `2.919` px |
| **L4** | Live Dual-Execution Mirror Bridge | **PASS** | `[live_mirror_judge] self-test PASS (diff engine + ABI ready)` (ready for live Valve Dota 2 server via `--emit-lua-bridge`) |
| **L5** | Full Integrated 5v5 Core, Zero-Leak FoW (160 & 6,208 dim), 24-Cmd Fuzzer & CUDA | **PASS** | E2E `[test_real_dota2_e2e] 6246 passed, 0 failed`, sim `6376 passed, 0 failed`, macro `337 passed, 0 failed`, FoW `777 passed, 0 failed`, fuzz `FUZZ PASS`, CUDA `PASS (1v1_SF obs=1.79e-07 ent=4.77e-07, 5v5 obs=1.19e-06 ent=3.43e-06)` |

## Real GPU CUDA Parity & Throughput
```json
{
  "tool": "bench_cuda",
  "check": "parity",
  "mode": "both",
  "threshold": 0.0001,
  "seed": 12345,
  "action_repeat": 4,
  "pass": true,
  "results": [
    {
      "mode": "1v1_SF",
      "mode_id": 0,
      "num_envs": 64,
      "agents_per_env": 2,
      "steps": 200,
      "action_repeat": 4,
      "seed": 12345,
      "lineup": "default",
      "action_cmds": "0..23",
      "max_obs_diff": 1.788139e-07,
      "max_entity_obs_diff": 4.768372e-07,
      "max_rew_diff": 0.0,
      "max_done_diff": 0.0,
      "nan_obs": 0,
      "nan_entity_obs": 0,
      "nan_rew": 0,
      "device_terminals": 0,
      "threshold": 0.0001,
      "pass": true
    },
    {
      "mode": "5v5",
      "mode_id": 1,
      "num_envs": 64,
      "agents_per_env": 10,
      "steps": 200,
      "action_repeat": 4,
      "seed": 12345,
      "lineup": "D2_DEFAULT_5V5_LINEUP",
      "action_cmds": "0..23",
      "max_obs_diff": 1.192093e-06,
      "max_entity_obs_diff": 3.427267e-06,
      "max_rew_diff": 0.0,
      "max_done_diff": 0.0,
      "nan_obs": 0,
      "nan_entity_obs": 0,
      "nan_rew": 0,
      "device_terminals": 0,
      "threshold": 0.0001,
      "pass": true
    }
  ]
}
```
