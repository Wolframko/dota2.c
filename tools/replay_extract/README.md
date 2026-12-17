# replay_extract — 30 Hz tick-by-tick Dota 2 `.demo` trace extractor (`.d2rep` v1)

Standalone Rust tool built on `source2-demo 0.6.2` (`features = ["dota"]`) that reads a Source 2 Dota 2 replay (`.dem`, `.dem.zst`, `.dem.bz2`), extracts every 30 Hz simulation tick in a game-time window, every `CDotaUserMsgSpectatorPlayerUnitOrders` message, and every `CombatLogEntry`, and writes a compact, mmap-friendly binary `.d2rep` file (plus an optional human-readable JSON run summary).

## Build & Run

```bash
cd tools/replay_extract
cargo build --release --offline     # zero warnings
./target/release/replay_extract \
  --input /path/to/9145684445_742.dem.zst \
  --out /path/to/9145684445_laning_30hz.d2rep \
  --start-sec -30.0 \
  --end-sec 240.0 \
  --summary-json /path/to/9145684445_laning_30hz.json
```

CLI flags:

| flag | default | meaning |
|---|---|---|
| `--input` | required | `.dem`, `.dem.zst`, or `.dem.bz2` (magic-byte detected after read) |
| `--out` | required | output `.d2rep` path |
| `--start-sec` | `-30.0` | inclusive lower game-time bound in seconds |
| `--end-sec` | `240.0` | inclusive upper game-time bound in seconds |
| `--summary-json` | none | optional JSON summary with run stats and raw order samples |
| `--match-id` | leading digits of input filename | override `match_id` in the header |

### Timeline reconstruction (30 Hz vs 15 Hz demo snapshots)

`CDemoPacket` command ticks in real Source 2 Dota 2 replays advance by **2 raw ticks** (15 Hz snapshots), while the replay tick counter itself runs at **30 ticks/sec**. The tool:

1. Captures raw snapshots while `m_pGameRules.m_nGameState` is `4` or `5`, using the exact `dota-world` time formula:
   - `raw_time = (tick - max(m_nTotalPausedTicks, 0)) / 30.0`
   - `game_time = raw_time - m_flGameStartTime` (fallbacks: `(raw_time - m_flPreGameStartTime) - 90`, else `-90`)
   - keeps one-second lookbehind/lookahead snapshots only for boundary interpolation.
2. Emits **every raw tick** inside `[--start-sec, --end-sec]` with `tick` incrementing by exactly `1`:
   - snapshot ticks are copied verbatim;
   - intermediate ticks (odd ticks between 15 Hz snapshots) linearly interpolate hero `x, y, z` and `yaw_rad` (shortest arc) and Roshan/creep `x, y` when the same entity is alive in both bracketing snapshots;
   - discrete state (`hp, mp, gold, cs, abilities, cd, alive, ...`, buildings, roshan alive/hp) holds the preceding snapshot's values.
3. `raw_snapshot_ticks + interpolated_ticks == num_ticks`.

On `9145684445_742.dem.zst` (`-30..240s`): **8102 ticks** `[25078..33179]` (`-30.0000s .. 239.99994s`), 4051 raw snapshots + 4051 interpolated ticks, tick diff is strictly `{1}`, hero `Δpos/(move_speed/30)` median = **1.000** (pooled p10=0.942, p90=1.240 across 61,667 moving hero-ticks; Bounty Hunter's median 1.139 reflects boots/effective speed above `m_iMoveSpeed`).

## Coordinate frames

- Hero / building / creep / Roshan world position:
  - `x = CBodyComponent.m_cellX * 128.0 + CBodyComponent.m_vecX - 16384.0`
  - `y = CBodyComponent.m_cellY * 128.0 + CBodyComponent.m_vecY - 16384.0`
  - `z = CBodyComponent.m_cellZ * 128.0 + CBodyComponent.m_vecZ` (0.0 if missing; Source 2 vertical baseline is `16384` + terrain elevation)
  - `yaw_rad = (CBodyComponent.m_angRotation[1]).to_radians()` normalized to `[-PI, PI]`
- Hero/building/creep `(x, y)` are centered Dota world units in roughly `[-8500, +8500]`.
- **`CDotaUserMsgSpectatorPlayerUnitOrders.position` is already centered around 0** in the same frame as hero `(x, y)` — verified raw sample bounds `x ∈ [-7565.242, 7894.592]`, `y ∈ [-7492.346, 7498.404]`, `z ∈ [-0.000122, 384.00006]` (n=12,117 positioned orders). It is **not** shifted by `+16384`.
  - Normalization applied: `(target_x, target_y, target_z) = (raw_x + 0, raw_y + 0, raw_z + 0)`; header records `order_pos_mode: "centered"`, `order_pos_shift: [0,0,0]`.
  - If `position` is absent, `target_x = target_y = target_z = 0.0`.
  - Hero `z` uses the explicit Source 2 height formula above (`~16384 + terrain`), while order `target_z` is the raw message `position.z` terrain elevation (`~0..384`); `x/y` share the exact same centered frame.

## `.d2rep` v1 binary format

All multi-byte values are **little-endian**. `sizeof` values are compile-time asserted; all records are `#[repr(C)]` + `bytemuck::Pod` (no implicit padding).

```
byte 0            4   magic  "D2RP" (44 32 52 50)
byte 4            4   u32 version = 1
byte 8            4   u32 header_json_len
byte 12     header_json_len   UTF-8 JSON header (trailing spaces pad so byte 12+header_json_len is 8-byte aligned)
= ticks_offset     ...   ticks section      : num_ticks       * 1448 bytes (TickRecord[])
= creeps_offset    ...   creeps section     : num_creeps      * 24   bytes (CreepRecord[])
= orders_offset    ...   orders section     : num_orders      * 36   bytes (OrderRecord[])
= combat_log_offset ...  combat_log section : num_combat_events * 24 bytes (CombatLogRecord[])
= file_size_bytes  EOF
```

`ticks_offset == 12 + header_json_len`, `creeps_offset == ticks_offset + num_ticks*1448`, `orders_offset == creeps_offset + num_creeps*24`, `combat_log_offset == orders_offset + num_orders*36`, `file_size_bytes == combat_log_offset + num_combat_events*24`. All offsets in the JSON header are absolute file offsets.

### Header JSON schema

```json
{
  "match_id": 9145684445,
  "tick_rate": 30.0,
  "start_tick": 25078,
  "end_tick": 33179,
  "start_sec": -30.0,          // requested CLI window lower bound
  "end_sec": 240.0,            // requested CLI window upper bound
  "first_game_time_sec": -30.0,
  "last_game_time_sec": 239.99994,
  "num_ticks": 8102,
  "num_creeps": 730768,
  "num_orders": 15895,
  "num_combat_events": 4755,
  "raw_snapshot_ticks": 4051,
  "interpolated_ticks": 4051,
  "ticks_offset": 5680,
  "creeps_offset": 11737376,
  "orders_offset": 29275808,
  "combat_log_offset": 29848028,
  "file_size_bytes": 29962148,
  "struct_sizes": {
    "tick_record": 1448, "hero_tick": 112, "building_state": 12,
    "roshan_state": 20, "creep_record": 24, "order_record": 36,
    "combat_log_record": 24
  },
  "heroes": [
    {"slot": 0, "team": 2, "hero_id": 39, "npc_name": "npc_dota_hero_queenofpain", "ent_index": 1336}
    // 10 entries, slots 0..4 team 2 (Radiant), slots 5..9 team 3 (Dire)
  ],
  "order_pos_mode": "centered",
  "order_pos_shift": [0.0, 0.0, 0.0],
  "strings": [""]              // index 0 = empty; all *_name_id fields index this array
}
```

`hero_id` is Valve's `m_vecPlayerTeamData.{slot:04}.m_nSelectedHeroID` (1..155). `ent_index` is `m_hSelectedHero & 0x3FFF` (`0xFFFFFFFF` if never observed).

### `TickRecord` — 1448 bytes (`Pod`, align 8)

Hero records are resolved via `CDOTA_PlayerResource.m_hSelectedHero` (lower 14 bits = entity index); gold/networth/cs/denies/kills/deaths from `CDOTA_DataRadiant`/`CDOTA_DataDire.m_vecDataTeam.{local_slot:04}`.

| offset | size | type | field | notes |
|---:|---:|---|---|---|
| 0 | 4 | `u32` | `tick` | raw replay tick (increments by 1) |
| 4 | 4 | `f32` | `game_time_sec` | game-time seconds from formula above |
| 8 | 1 | `u8` | `game_state` | `m_pGameRules.m_nGameState` (4 or 5) |
| 9 | 3 | — | `_pad0` | zero |
| 12 | 4 | `u32` | `creep_offset` | starting **index** into creeps section |
| 16 | 2 | `u16` | `creep_count` | active creeps captured this tick (`<= 96`) |
| 18 | 2 | — | `_pad1` | zero |
| 20 | 20 | struct | `roshan` | `RoshanState` below |
| 40 | 1120 | `[HeroTick;10]` | `heroes` | slot 0..9; each 112 bytes |
| 1160 | 288 | `[BuildingState;24]` | `buildings` | dota2.c tower indices 0..23; each 12 bytes |
| **1448** | | | | |

#### `HeroTick` — 112 bytes (align 8)

| off | size | type | field | source |
|---:|---:|---|---|---|
| 0 | 4 | `f32` | `x` | world centered x |
| 4 | 4 | `f32` | `y` | world centered y |
| 8 | 4 | `f32` | `z` | world z (`cellZ*128 + vecZ`) |
| 12 | 4 | `f32` | `yaw_rad` | normalized `[-PI, PI]` |
| 16 | 4 | `f32` | `hp` | `m_iHealth` |
| 20 | 4 | `f32` | `max_hp` | `m_iMaxHealth` (min 1) |
| 24 | 4 | `f32` | `mp` | `m_flMana` |
| 28 | 4 | `f32` | `max_mp` | `m_flMaxMana` |
| 32 | 4 | `f32` | `armor` | `m_flPhysicalArmorValue` |
| 36 | 4 | `f32` | `move_speed` | `m_iMoveSpeed` |
| 40 | 4 | `u32` | `level` | `m_iCurrentLevel` |
| 44 | 4 | `u32` | `xp` | `m_iCurrentXP` |
| 48 | 4 | `i32` | `gold` | `m_iReliableGold + m_iUnreliableGold` |
| 52 | 4 | `i32` | `net_worth` | `m_iNetWorth` |
| 56 | 4 | `u32` | `cs` | `m_iLastHitCount` |
| 60 | 4 | `u32` | `denies` | `m_iDenyCount` |
| 64 | 4 | `u32` | `kills` | `m_vecPlayerTeamData.{slot}.m_iKills` |
| 68 | 4 | `u32` | `deaths` | `m_vecPlayerTeamData.{slot}.m_iDeaths` |
| 72 | 1 | `u8` | `alive` | `1` if `m_lifeState == 0` else `0` |
| 73 | 3 | — | `_pad0` | zero |
| 76 | 4 | `i32` | `respawn_sec` | `m_vecPlayerTeamData.{slot}.m_iRespawnSeconds` |
| 80 | 8 | `u64` | `unit_state64` | `m_nUnitState64` |
| 88 | 16 | `[f32;4]` | `cd` | remaining cooldown seconds for ability slots 0..3 (`m_fCooldown`; if value >360 and > raw_time, subtract raw_time; clamp >=0) |
| 104 | 4 | `[u8;4]` | `ability_lvl` | `m_iLevel` clamped 0..20 for ability slots 0..3 |
| 108 | 4 | — | `_pad1` | zero |

#### `BuildingState` — 12 bytes

| off | size | type | field |
|---:|---:|---|---|
| 0 | 4 | `f32` | `hp` (`m_iHealth`) |
| 4 | 4 | `f32` | `max_hp` (`m_iMaxHealth`, min 1) |
| 8 | 1 | `u8` | `alive` (`m_lifeState == 0`) |
| 9 | 3 | — | `_pad` |

24 structures in dota2.c tower indices (Radiant base `0`, Dire base `12`):

| local | dota2.c index | structure |
|---:|---|---|
| 0,1,2 | `base+0..2` | T1/T2/T3 top |
| 3,4,5 | `base+3..5` | T1/T2/T3 mid |
| 6,7,8 | `base+6..8` | T1/T2/T3 bot |
| 9 | `base+9` | T4a (top) |
| 10 | `base+10` | T4b (bot) |
| 11 | `base+11` | Ancient / Fort |

For `9145684445_742` all 24 map slots are populated (`buildings[0..23].alive == 1` at tick 0); Barracks/Rax are intentionally excluded per the 24-structure contract.

#### `RoshanState` — 20 bytes

| off | size | type | field |
|---:|---:|---|---|
| 0 | 1 | `u8` | `alive` (`CDOTA_Unit_Roshan`, `m_lifeState == 0`) |
| 1 | 3 | — | `_pad` |
| 4 | 4 | `f32` | `x` |
| 8 | 4 | `f32` | `y` |
| 12 | 4 | `f32` | `hp` |
| 16 | 4 | `f32` | `max_hp` |

#### `CreepRecord` — 24 bytes

| off | size | type | field | notes |
|---:|---:|---|---|---|
| 0 | 4 | `u32` | `ent_index` | entity index |
| 4 | 1 | `u8` | `team` | `m_iTeamNum` (lane: 2/3, neutral: 4) |
| 5 | 1 | `u8` | `is_neutral` | class `CDOTA_BaseNPC_Creep_Neutral` |
| 6 | 1 | `u8` | `is_ranged` | `m_iAttackCapabilities & 2` (DOTA_UNIT_CAP_RANGED_ATTACK), siege class, or `m_bIsRanged` |
| 7 | 1 | — | `_pad` | zero |
| 8 | 4 | `f32` | `x` | centered world x |
| 12 | 4 | `f32` | `y` | centered world y |
| 16 | 4 | `f32` | `hp` | `m_iHealth` |
| 20 | 4 | `f32` | `max_hp` | `m_iMaxHealth` |

Active (`m_lifeState == 0`) `CDOTA_BaseNPC_Creep_Lane` / `CDOTA_BaseNPC_Creep_Siege` / `CDOTA_BaseNPC_Creep_Neutral` entities only. Selection per tick: all lane creeps first (ascending `ent_index`), then neutrals (ascending `ent_index`) up to **96 total**; excess active creeps are dropped (summary reports `creeps_truncated`, `max_creeps_per_tick`). On the sample: 730,768 creep rows across 8,102 ticks (10 min, median 96 max; 47.5 avg lane, 42.6 avg neutral in sampled ticks; ranged fraction 30.4%).

### `OrderRecord` — 36 bytes

One record per `CDotaUserMsgSpectatorPlayerUnitOrders` message whose `ctx.tick()` is inside the window.

| off | size | type | field | notes |
|---:|---:|---|---|---|
| 0 | 4 | `u32` | `tick` | message tick |
| 4 | 4 | `i32` | `order_type` | `msg.order_type.unwrap_or(0)` |
| 8 | 4 | `f32` | `target_x` | normalized order position x (same frame as hero x/y) |
| 12 | 4 | `f32` | `target_y` | normalized order position y |
| 16 | 4 | `f32` | `target_z` | raw order position z |
| 20 | 4 | `i32` | `target_ent` | raw `msg.target_index.unwrap_or(0)` |
| 24 | 4 | `i32` | `ability_ent` | raw `msg.ability_id` (Source 2 ability entity index) or `-1` |
| 28 | 2 | `u16` | `ability_name_id` | resolved ability/entity name in header `strings`; `0` = empty/unresolved |
| 30 | 1 | `i8` | `slot` | issuing hero slot `0..9`, or `-1` if not a hero (courier/shop/etc.) |
| 31 | 1 | `i8` | `target_slot` | hero slot if `target_ent` is a hero entity, else `-1` |
| 32 | 1 | `i8` | `ability_slot` | `0..5` if `ability_ent` matches hero's `m_vecAbilities`/`m_hAbilities` slot, else `-1` |
| 33 | 1 | `u8` | `queue` | `msg.queue.unwrap_or(false) as u8` |
| 34 | 2 | — | `_pad` | zero |

Resolution details:
- `slot`: first `msg.entindex`, then first matching `msg.units` entry, mapped through hero entity index (`& 0x3FFF` fallback).
- Ability name comes from `resolve_entity_name` (`EntityNames` string-table lookup, class-name fallback). Items/courier abilities are named when resolvable but have `ability_slot == -1` (not in hero `m_vecAbilities`/`m_hAbilities`).
- On the sample: 15,895 orders, all with `tick ∈ [25078, 33178]`, 12,117 with a position; `slot >= 0` for 15,655 (240 courier/shop orders have `-1`), `target_slot >= 0` for 792, `ability_ent >= 0` for 405, `ability_slot >= 0` for 158, `ability_name_id != 0` for 383.

### `CombatLogRecord` — 24 bytes

One record per `CombatLogEntry` flushed inside the window (all types, including `OTHER`).

| off | size | type | field | notes |
|---:|---:|---|---|---|
| 0 | 4 | `u32` | `tick` | combat-log tick |
| 4 | 4 | `i32` | `value` | raw `CMsgDotaCombatLogEntry.value` (`u32` bitcast to `i32`) |
| 8 | 4 | `i32` | `health_after` | raw `health` (`i32`) or 0 |
| 12 | 2 | `u16` | `attacker_name_id` | `strings` id, 0 empty |
| 14 | 2 | `u16` | `target_name_id` | `strings` id, 0 empty |
| 16 | 2 | `u16` | `inflictor_name_id` | `strings` id, 0 empty |
| 18 | 1 | `u8` | `cl_type` | mapping below |
| 19 | 1 | `i8` | `attacker_slot` | hero slot from exact `npc_name` match, else `-1` |
| 20 | 1 | `i8` | `target_slot` | hero slot from exact `npc_name` match, else `-1` |
| 21 | 1 | `u8` | `damage_type` | raw `damage_type` clamped to 0..255, 0 if missing |
| 22 | 2 | — | `_pad` | zero |

`cl_type` mapping (`DotaCombatlogTypes`):

| `cl_type` | meaning | Source 2 enum(s) |
|---:|---|---|
| 0 | OTHER | all other / invalid types |
| 1 | DAMAGE | `DotaCombatlogDamage` |
| 2 | HEAL | `DotaCombatlogHeal` |
| 3 | MODIFIER_ADD | `DotaCombatlogModifierAdd` |
| 4 | MODIFIER_REMOVE | `DotaCombatlogModifierRemove` |
| 5 | DEATH | `DotaCombatlogDeath` |
| 6 | ABILITY | `DotaCombatlogAbility`, `DotaCombatlogAbilityTrigger` |
| 7 | ITEM | `DotaCombatlogItem` |
| 8 | GOLD | `DotaCombatlogGold` |
| 9 | XP | `DotaCombatlogXp` |

On the sample: 4,755 combat-log records; counts by `cl_type` = `[289, 2061, 518, 449, 444, 212, 190, 79, 201, 312]`; 3,424 have `attacker_slot >= 0`, 2,707 have `target_slot >= 0`.

## Verified sample run (`9145684445_742.dem.zst`, `-30..240s`)

- Output: `build/replays/9145684445_laning_30hz.d2rep` — 29,962,148 bytes, 8,102 ticks [25078..33179], 730,768 creeps, 15,895 orders, 4,755 combat-log records, 150 strings.
- 10 heroes (slots 0..9): QoP 39, Tiny 19, Bristleback 99, Bounty Hunter 62, Warlock 37 | Void Spirit 126, Sand King 16, Tidehunter 29, Windranger 21, Techies 105.
- All 24 buildings alive at tick 0; Roshan alive at `(-3194.28, 2394.625) hp 6000/6000`.
- Hero movement: per-30 Hz-tick displacement ratio vs `move_speed/30` median `1.000`; e.g. QoP ticks 25078→25080: `(-1402.719, 827.344) → (-1411.875, 819.469) → (-1421.031, 811.594)` = ~9.67 u/tick (`move_speed=290`, `290/30=9.667`).
- Order frame: raw order `position` bounds `[-7565.24, +7894.59] x [-7492.35, +7498.40]`, hero x/y bounds `[-7410.56, +7303.22] x [-7451.59, +7194.09]`; sample move orders (e.g., tick 25082 slot 0 target `(-1007.9, 1020.0)` hero `(-1439.4, 795.9)` → `d=486.2` → `d+30ticks=195.9`) confirm orders and hero positions share the exact centered coordinate frame.
