# Local Dota 2 Visual Assets

`src/tools/extract_assets.py` extracts visual PNG assets directly from a user's own
locally installed Dota 2 client. The tool is pure Python (stdlib only) and does not
bundle, download, or commit any Valve assets. Everything it produces goes into the
gitignored `build/assets/` directory; never add extracted assets to git.

## Usage

Extract locally (client path contains `game/dota/pak01_dir.vpk`):

```bash
python3 src/tools/extract_assets.py \
  --client-dir /path/to/dota2-client \
  --out build/assets
```

Extract remotely over SSH (recommended for the OVH client; the worker runs on the
host where the ~726 `pak01_*.vpk` archives are on local disk and streams the finished
PNGs back as a single gzipped tar, avoiding downloading VPK files):

```bash
python3 src/tools/extract_assets.py \
  --ssh root@137.74.95.221 \
  --client-dir /srv/dota2-client \
  --out build/assets
```

The remote run takes about 6 seconds and downloads only the finished PNGs (~6.4 MB
gzipped tar). `--heroes-header PATH` overrides the default
`include/dota2_heroes_742.h` hero list.

## Output Layout

All output paths are relative to `--out` (default `build/assets/`):

| Path | Contents |
|---|---|
| `map.png` | 1024×1024 Dota 2 7.42 overview map RGBA PNG |
| `map_meta.json` | `width`, `height`, `pos_x`, `pos_y`, `scale`, `source` |
| `heroes/icons/<short_name>.png` | 127 hero icons (32×32; `muerta` is 32×31) |
| `heroes/portraits/<short_name>.png` | 127 hero portraits (128×72) |
| `spells/<ability>.png` | 82 spell icons (128×128): 6 Shadow Fiend spells + 4 abilities for each OpenAI-Five hero (SF shared) |
| `items/<item>.png` | 12 item icons (88×64, `branches`/`flask` 87×64, `faerie_fire` 88×62): `flask`, `enchanted_mango`, `faerie_fire`, `branches`, `boots`, `bottle`, `ward_observer`, `ward_sentry`, `aegis`, `black_king_bar`, `blink`, `magic_wand` |
| `manifest.json` | counts, extracted hero/spell/item lists, and map metadata |

Total: 349 PNGs (1 map + 127 icons + 127 portraits + 82 spells + 12 items).

## Map Coordinate Mapping

`resource/overviews/dota.txt` from the VPK supplies `pos_x = -9472`, `pos_y = 9472`,
and `scale = 18.5` for the 1024×1024 overview image (`9472 - (-9472) = 18944 =
1024 × 18.5`). World coordinates map to image pixels as:

```
pixel_x = (world_x - pos_x) / scale
pixel_y = (pos_y - world_y) / scale
```

`map.png` is decoded from the map material's `vtex_c` (`materials/overviews/dota_psd.vtex_c`,
falling back to the largest `materials/overviews/dota_737_psd_*.vtex_c` if absent).
The source is `BGRA8888`, so red and blue are swapped into RGBA; the extractor asserts
the bottom-left Radiant region is green-dominant and darker-Dire orientation before
accepting the image.

## Source 2 Decoding Notes

- **VPK v2:** reads `pak01_dir.vpk`'s tree (including preload bytes and CRC32 check)
  and fetches file payloads from the matching `pak01_NNN.vpk` split archive.
- **Resource header v12:** reads `DATA`/`REDI`/`RED2` block descriptors (relative
  offsets from the descriptor field position).
- **VTEX `DATA` block (texture version 1):** fields at `+20` width/height/depth (u16),
  `+26` `VTexFormat` (u8), `+27` mip count, extra-data table at `+32`. Mip chain is
  stored smallest-first; mip 0 is selected by skipping smaller levels. Display-rect
  metadata (`VTexExtraData.METADATA = 3`) crops padded textures when present.
- **Formats decoded:**
  - `16` `PNG_RGBA8888` / `18` `PNG_DXT5`: embedded PNG payload is copied byte-exact.
  - `28` `BGRA8888`: raw pixels with R/B swapped to RGBA.
  - `2` `DXT5` (BC3): pure-Python BC3 decoder. If the `REDI`/`RED2` edit-info blocks
    contain the `YCoCg Conversion` compiler marker, the decoded channels
    (`R=Co+128, G=Cg+128, B=scale, A=Y`) are converted back to RGB with Valve's
    raw-panorama YCoCg inverse (`R1 = 8/(B+8)`, `R = Y + (Co-Cg)·R1`, `G = Y + Cg·R1`,
    `B = Y - (Co+Cg)·R1`, alpha = 255). Without this step Dota's DXT5 panoramas would
    have swapped/incorrect hues.
  - `1` `DXT1` (BC1), `4` `RGBA8888`, `3` `I8` are also supported for completeness.
- **Hero list:** short names are parsed from `include/dota2_heroes_742.h`; portrait
  and icon paths are `panorama/images/heroes/npc_dota_hero_<name>_png.vtex_c` and
  `panorama/images/heroes/icons/npc_dota_hero_<name>_png.vtex_c`.

## Verification

```bash
python3 -m py_compile src/tools/extract_assets.py
python3 src/tools/extract_assets.py --ssh root@137.74.95.221 \
  --client-dir /srv/dota2-client --out build/assets
```

The extractor validates every written PNG (signature, non-empty IHDR dimensions,
IEND), checks `manifest.json` counts, and re-checks the map's Radiant/Dire color
ordering. Expected output:

```
Extracted into .../build/assets:
  map.png                 1024x1024 Radiant RGB=(128.5, 149.2, 81.4) Dire RGB=(90.5, 102.9, 108.2)
  heroes/icons            127/127 PNG
  heroes/portraits        127/127 PNG
  spells                  82/82 PNG
  items                   12/12 PNG
  total PNG files         349
  map_meta.json + manifest.json OK
```
