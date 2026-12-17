# Shadow Fiend 7.42 Oracle Parity

- Oracle source: live dump `/home/ubuntu/dota2-sandbox/tools/live/out/static_live.json`
- Engine library: `/home/ubuntu/dota2.c/build/libdota2_cpu.so`
- Hero: Shadow Fiend (`npc_dota_hero_nevermore`), level 1, 1v1_SF mode
- Static lvl-1 stats: stable across synthetic ticks
- Result: **12 passed, 0 mismatched, 0 skipped**

| Metric | Live 7.42 Oracle | dota2.c | Delta | Status |
|---|---:|---:|---:|:---:|
| Max HP (lvl 1) | 580 | 580 | +0.000 | PASS |
| Max MP (lvl 1) | 267 | 267 | +0.000 | PASS |
| Armor (lvl 1) | 4.167 | 4.167 | -0.000 | PASS |
| Move Speed | 305 | 305 | +0.000 | PASS |
| Attack Range | 525 | 525 | +0.000 | PASS |
| Base Damage (avg) | 44 | 44 | +0.000 | PASS |
| Raze Cooldown (s) | 9 | 9 | +0.000 | PASS |
| Raze Mana Cost | 75 | 75 | +0.000 | PASS |
| Raze Cast Point (s) | 0.55 | 0.567 | +0.017 | PASS |
| Raze Stack Duration (s) | 6 | 5.967 | -0.033 | PASS |
| Raze Damage lvl 1 (post-MR) | 62.05 | 62.05 | -0.000 | PASS |
| Raze Range lvl 1 | 200 | 200 | +0.000 | PASS |
