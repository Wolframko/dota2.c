# OVH Linux Client Live Oracle (Stage 3)

Clean-room verification tooling for the user's legally installed Linux Dota 2
client on OVH (`root@137.74.95.221:/srv/dota2-client`) and for local checkouts
via `--client-dir PATH`.

Tool: [`src/tools/ovh_live_oracle.py`](../src/tools/ovh_live_oracle.py)
Target header: [`include/dota2_heroes_742.h`](../include/dota2_heroes_742.h)

The tool is pure Python standard library (zero external dependencies) and never
copies Valve assets into the repository. It implements a VPK v2 reader and a
KeyValues reader in-process, reads the client files remotely over SSH (or
locally), and returns only compact numeric hero records and verification
counters.

## Quick start

```bash
# 1. Syntax check
python3 -m py_compile src/tools/ovh_live_oracle.py

# 2. Verify the OVH Linux client build, VPK integrity and 127-hero table
python3 src/tools/ovh_live_oracle.py \
    --ssh root@137.74.95.221 \
    --client-dir /srv/dota2-client \
    --verify-vpk

# 3. Same check against a local client root (e.g. a mounted copy)
python3 src/tools/ovh_live_oracle.py \
    --client-dir /path/to/dota2-client \
    --verify-vpk

# 4. Strict CI gate: exit non-zero unless all 127 heroes match every field
python3 src/tools/ovh_live_oracle.py \
    --ssh root@137.74.95.221 --client-dir /srv/dota2-client \
    --verify-vpk --strict

# 5. Generate the clean Hero Demo Lua scene probe locally
python3 src/tools/ovh_live_oracle.py \
    --emit-lua-probe /tmp/simlab_dota2c_probe.lua
```

`--verify-vpk` exits `0` when the client files are readable, all integrity
checks pass, and the 127-hero roster was extracted; hero-table mismatches are
reported explicitly and only fail the process with `--strict`.

## Client layout handled

`--client-dir` may point at the client root (`/srv/dota2-client`) or directly at
`game/dota`. The tool expects:

| Path | Purpose |
|---|---|
| `game/dota/steam.inf` | Build number (`ClientVersion`/`ServerVersion`), `SourceRevision`, `VersionDate`/`VersionTime`, `ProductName`, `appID` |
| `game/dota/maps/dota.vpk` | Standalone map VPK (all entries embedded, archive index `0x7fff`) |
| `game/dota/pak01_dir.vpk` | Multipart directory VPK (`pak01_000.vpk` … `pak01_725.vpk`) |
| `game/dota/pak01_NNN.vpk` | Numbered data archives referenced by `pak01_dir.vpk` |
| `scripts/npc/npc_heroes.txt` (inside VPK) | Hero roster entry point; in client build 7037 it contains `#base` directives to `scripts/npc/heroes/npc_dota_hero_*.txt` |

For SSH mode the script itself is piped to `python3 - --extract-json` over
`ssh -o BatchMode=yes`; the remote helper performs all VPK reads on the OVH
host and prints one numeric JSON document to stdout. No raw VPK/VDF data is
transferred or stored.

## What `--verify-vpk` verifies

### `steam.inf`

Parsed key/value lines (`ClientVersion`, `ServerVersion`, `ProductName`,
`appID`, `ServerAppID`, `CustomGameServerAppID`, `ToolsAppID`, `SourceRevision`,
`VersionDate`, `VersionTime`).

### `maps/dota.vpk` integrity

- VPK v2 header signature (`0x55AA1234`), version, section sizes and exact file
  size (`header + tree + file-data + archive-MD5 + other-MD5 + signature`).
- Tree parse ends exactly at `treeSize`; all 1,042 entries are embedded
  (`archive_index = 0x7fff`), terminators are valid, and every `offset+length`
  lies inside the file-data section.
- Cryptographic trailers:
  - tree MD5 == `OtherMD5[0:16]`
  - archive-hash section MD5 == `OtherMD5[16:32]`
  - whole-file MD5 over `header + tree + data + archive-hashes + first 32 bytes
    of OtherMD5` == `OtherMD5[32:48]`
- CRC32 of every embedded entry (preload bytes + data) matches the CRC32 stored
  in the VPK tree (`1042/1042` on the OVH client).

### `pak01_dir.vpk` integrity

- Same VPK v2 header/layout/tree/MD5 checks as above.
- All referenced archive files exist (726 in build 7037) and are at least as
  large as the maximum `offset+length` referenced by the tree.
- VPK v2 archive-hash records (28 bytes each: `ArchiveIndex u16`,
  `HashType u16` where `0 = MD5`, `1 = Blake3`, `Offset u32`, `Length u32`,
  16-byte digest; legacy `ArchiveIndex=0, HashType=0x8000` is remapped to the
  embedded `0x7fff` MD5 case) are structurally range-checked against archive
  sizes (`0` violations). MD5-typed chunks are sampled and verified against the
  actual archive bytes (`16/16` sampled chunks from both used and MD5-typed
  archives). Blake3-typed chunks are counted and range-checked but are not
  recomputed because the tool is zero-dependency; the directory tree, archive
  hash section and whole file are still protected by the three MD5 trailers.
- CRC32 of every required NPC file actually read is verified against the VPK
  tree (`131/131` files: `npc_heroes.txt` + 130 `#base` hero files; 3,093,760
  bytes).

### Hero table extraction

- `scripts/npc/npc_heroes.txt` is parsed as KeyValues; its `#base` directives
  are resolved relative to `scripts/npc/` inside the VPK and all referenced
  hero files are merged. `npc_dota_hero_base` provides defaults inherited by
  every hero block, which hero files override.
- Enabled hero blocks with a `HeroID` are extracted (128 entries in build
  7037). `npc_dota_hero_target_dummy` is disabled (`Enabled 0`), and
  `npc_dota_hero_bex` (id 150) is excluded by the same `NON_ROSTER_742_NPCS`
  rule used by `src/tools/compile_vdf.py`, leaving the 127-hero roster.
- Extracted fields (22 numeric fields + identity):
  - identity: `hero_id`, `short_name`, `primary_attr` (`STRENGTH=0`,
    `AGILITY=1`, `INTELLECT/INTELLIGENCE=2`, `ALL/UNIVERSAL=3`), `is_ranged`
  - `StatusHealth`, `StatusHealthRegen`, `StatusMana`, `StatusManaRegen`,
    `ArmorPhysical`, `MagicalResistance`, `AttackDamageMin`, `AttackDamageMax`,
    `AttributeBaseStrength`, `AttributeBaseAgility`,
    `AttributeBaseIntelligence`, `AttributeStrengthGain`,
    `AttributeAgilityGain`, `AttributeIntelligenceGain`, `AttackRange`,
    `AttackRate`, `MovementSpeed`, `MovementTurnRate`, `AttackAnimationPoint`,
    `ProjectileSpeed`, `VisionDaytimeRange`, `VisionNighttimeRange`.
- Cross-check compares each field to `include/dota2_heroes_742.h` with
  tolerance `1e-4 + 1e-6 * |header|`, reports exact and semantic match counts,
  and lists every mismatch with header vs client values.

## Verification results against OVH (`137.74.95.221`)

Captured 2026-12-17 with:

```bash
python3 src/tools/ovh_live_oracle.py \
    --ssh root@137.74.95.221 --client-dir /srv/dota2-client --verify-vpk
```

### Client build

| Field | Value |
|---|---|
| `ClientVersion` / `ServerVersion` | **7037** |
| `SourceRevision` | 11349266 |
| `VersionDate` / `VersionTime` | Dec 16 2026 / 14:56:15 |
| `ProductName` | dota2_workshop |
| `appID` | 570 |

### VPK integrity

| Check | Result |
|---|---|
| `maps/dota.vpk` | **PASS** — 28,605,615 B, VPK v2, 1,042 entries |
| `dota.vpk` layout / tree parse | True / True |
| `dota.vpk` tree / archive-MD5-section / whole-file MD5 | True / True / True |
| `dota.vpk` embedded bounds / embedded CRC32 | True / **1,042/1,042** |
| `pak01_dir.vpk` | **PASS** — 24,080,032 B, VPK v2, 401,172 entries |
| `pak01_dir.vpk` layout / tree parse | True / True |
| `pak01_dir.vpk` tree / archive-MD5-section / whole-file MD5 | True / True / True |
| `pak01_dir.vpk` referenced archives | **726/726** present |
| Archive-hash records | 73,562 total: 37,827 MD5-typed, 35,735 Blake3-typed, 0 range violations |
| Sampled MD5 archive chunks | **16/16** match |
| Required NPC files CRC32 | **131/131** (3,093,760 bytes) |
| Roster extraction | 129 hero blocks (128 enabled) → **127** roster heroes (excluded `target_dummy`, `bex`) |

### Hero table cross-check (`include/dota2_heroes_742.h`)

- Header: Patch **7.42**, 127 heroes, 22 numeric fields/hero; roster IDs match
  the VPK extraction (`127/127` IDs/names/attributes/ranged).
- **VPK hero match: 108/127 exact, 118/127 semantic.**
- The 10 semantic-only differences are the melee `projectile_speed` convention:
  `antimage`, `earthshaker`, `juggernaut`, `pudge`, `sven`, `slardar`,
  `beastmaster`, `slark`, `marci`, `largo` have `proj_speed = 0` in the header
  (generated from the Nov 18 snapshot) while the client's
  `npc_dota_hero_base` inherits `ProjectileSpeed = 900` for every melee hero.
  Melee heroes have no projectile, so this field is treated as don't-care in
  the semantic count (the exact count still counts them as mismatches).
- **Base-stat mismatches: 9 heroes / 12 fields** vs the header's Nov 18 2026
  build-6983 snapshot (`include/dota2_heroes_742.h` was generated from
  `gamedata.json` with that older build). The OVH client is build **7037**
  (Dec 16 2026), so these are live balance updates captured by the oracle:

| Hero (id) | Field | Header (build 6983 snapshot) | OVH client (build 7037) |
|---|---|---:|---:|
| lina (25) | `base_str` | 20 | 21 |
| lina (25) | `agi_gain` | 2.4 | 2.6 |
| riki (32) | `base_agi` | 30 | 26 |
| skeleton_king (42) | `agi_gain` | 1.7 | 1.5 |
| skeleton_king (42) | `proj_speed` | 0 | 900 |
| dazzle (50) | `base_int` | 25 | 23 |
| omniknight (57) | `agi_gain` | 1.7 | 1.5 |
| meepo (82) | `agi_gain` | 2.1 | 2.0 |
| meepo (82) | `move_speed` | 310 | 305 |
| visage (92) | `int_gain` | 2.9 | 2.6 |
| bristleback (99) | `base_int` | 14 | 15 |
| kez (145) | `base_int` | 20 | 18 |
| kez (145) | `int_gain` | 1.7 | 1.9 |

This PR owns only the oracle tool and documentation, so
`include/dota2_heroes_742.h` was not edited here; refresh the generated header
from the build-7037 VPK numeric dump (or `compile_vdf.py --all-127`) as the
follow-up data update, then rerun with `--strict` to enforce `127/127` exact.

## Clean Hero Demo Lua scene probe

`--emit-lua-probe PATH` writes a clean-room, temporary Linux Hero Demo probe
script, `simlab_dota2c_probe.lua` (our own Lua code; zero Valve assets). It logs
one JSON line per numeric fact prefixed with `SIMLAB_DOTA2C `:

| Scene | Facts collected |
|---|---|
| `map` | Hero position; ground height `z`, `GridNav:IsTraversable`, `GridNav:IsNearTree` at fountain/mid/river/highground sample points |
| `highground` | Low/high ground heights and `delta_z` on Radiant and Dire ramps |
| `turn_rate` | Hero yaw delta per 0.03 s tick while turning (20-tick sample, max delta rad/0.03 s) |
| `tower` | Up to 32 `npc_dota_tower`/`npc_dota_building` entities: team, position, HP, max HP, physical armor, attack range, attack damage, alive |
| `roshan` | `npc_dota_roshan` found flag, position, HP, max HP, armor, magic resist, attack damage, alive |

Workflow:

```bash
# Generate locally (temporary path; do not commit)
python3 src/tools/ovh_live_oracle.py --emit-lua-probe /tmp/simlab_dota2c_probe.lua

# On the OVH Linux client: make the probe loadable by a temporary clean addon
# or the built-in hero_demo scripts/vscripts folder, then launch Hero Demo:
cd /srv/dota2-client/game
./dota.sh -console -condebug -novid +dota_demo_hero \
    -demo_hero_name npc_dota_hero_nevermore \
    -simlab_probe_scene all

# -condebug writes console output to game/dota/console.log; filter numeric lines
grep '^SIMLAB_DOTA2C ' /srv/dota2-client/game/dota/console.log \
    > /tmp/ovh_probe_facts.jsonl
```

`-simlab_probe_scene` accepts `all`, `map`, `highground`, `turn_rate`, `tower`,
or `roshan`. Reduce the captured JSONL offline into numeric fact JSON checked
into the repository (never commit the raw console log, VPK, or any client
asset).

## Zero-asset compliance rules

1. **No Valve assets in git.** Never commit `.vpk`, `.gnv`, textures, models,
   demos, raw VDF/KeyValues files, raw `console.log` captures, tooltip strings,
   or copies of client scripts. Only clean numeric facts and stable
   `npc_dota_hero_*` identifiers extracted by this tool may be committed.
2. **Remote reads stay remote.** In `--ssh` mode the VPK reader runs on the OVH
   host and emits only compact numeric JSON; no raw client payload is written
   to the repository.
3. **No raw payload in output.** `--verify-vpk` prints only build metadata,
   integrity counters, hero identifiers and numeric stats/mismatches.
4. **Temporary probe is ours and temporary.** `simlab_dota2c_probe.lua` is
   clean-room Lua generated by this tool; write it to `/tmp` or the client host
   and do not check it in.
5. **Generated headers stay numeric-only.** Updating `include/dota2_heroes_742.h`
   from oracle results must keep the existing `D2HeroBase742` numeric-only
   schema (`compile_vdf.py --all-127` invariant).
