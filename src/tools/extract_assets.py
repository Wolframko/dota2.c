#!/usr/bin/env python3
"""Extract local visual PNG assets from the user's own Dota 2 client.

This tool is clean-room and zero-external-dependency (Python stdlib only). It
reads Source 2 VPK v2 archives and compiled ``.vtex_c`` textures from a locally
installed Dota 2 client and writes PNGs + JSON metadata into a gitignored output
directory (default ``build/assets/``). No Valve assets are bundled or committed.

Usage:
    python3 src/tools/extract_assets.py --client-dir /path/to/dota2-client --out build/assets
    python3 src/tools/extract_assets.py --ssh root@137.74.95.221 \
        --client-dir /srv/dota2-client --out build/assets

With ``--ssh``, the extraction logic runs remotely (where the 700+ VPK archives
live on local disk) and streams the finished PNGs back as a single gzipped tar.

Output layout inside ``--out``:
    map.png
    map_meta.json
    heroes/icons/<short_name>.png      (127 heroes from include/dota2_heroes_742.h)
    heroes/portraits/<short_name>.png  (127 heroes)
    spells/<ability>.png               (SF + 20 OpenAI-Five heroes' abilities)
    items/<item>.png                   (key items, wards, Aegis)
    manifest.json
"""

import argparse
import base64
import io
import json
import re
import shlex
import struct
import subprocess
import sys
import tarfile
import zlib
from pathlib import Path

# ---------------------------------------------------------------------------
# Asset selection (clean-room names from include/dota2_heroes_742.h)
# ---------------------------------------------------------------------------

SF_SPELLS = [
    "nevermore_shadowraze1",
    "nevermore_shadowraze2",
    "nevermore_shadowraze3",
    "nevermore_requiem",
    "nevermore_necromastery",
    "nevermore_dark_lord",
]

# The 20 OpenAI-Five heroes (see include/dota2_abilities_742.h).
OPENAI_FIVE_SPELLS = {
    "antimage": [
        "antimage_mana_break",
        "antimage_blink",
        "antimage_counterspell",
        "antimage_mana_void",
    ],
    "axe": [
        "axe_berserkers_call",
        "axe_battle_hunger",
        "axe_counter_helix",
        "axe_culling_blade",
    ],
    "crystal_maiden": [
        "crystal_maiden_crystal_nova",
        "crystal_maiden_frostbite",
        "crystal_maiden_brilliance_aura",
        "crystal_maiden_freezing_field",
    ],
    "drow_ranger": [
        "drow_ranger_frost_arrows",
        "drow_ranger_wave_of_silence",
        "drow_ranger_multishot",
        "drow_ranger_marksmanship",
    ],
    "earthshaker": [
        "earthshaker_fissure",
        "earthshaker_enchant_totem",
        "earthshaker_aftershock",
        "earthshaker_echo_slam",
    ],
    "juggernaut": [
        "juggernaut_blade_fury",
        "juggernaut_healing_ward",
        "juggernaut_blade_dance",
        "juggernaut_omni_slash",
    ],
    "nevermore": SF_SPELLS,
    "sven": [
        "sven_storm_bolt",
        "sven_great_cleave",
        "sven_warcry",
        "sven_gods_strength",
    ],
    "tiny": [
        "tiny_avalanche",
        "tiny_toss",
        "tiny_tree_grab",
        "tiny_grow",
    ],
    "windrunner": [
        "windrunner_shackleshot",
        "windrunner_powershot",
        "windrunner_windrun",
        "windrunner_focusfire",
    ],
    "zuus": [
        "zuus_arc_lightning",
        "zuus_lightning_bolt",
        "zuus_heavenly_jump",
        "zuus_thundergods_wrath",
    ],
    "lina": [
        "lina_dragon_slave",
        "lina_light_strike_array",
        "lina_fiery_soul",
        "lina_laguna_blade",
    ],
    "lion": [
        "lion_impale",
        "lion_voodoo",
        "lion_mana_drain",
        "lion_finger_of_death",
    ],
    "witch_doctor": [
        "witch_doctor_paralyzing_cask",
        "witch_doctor_voodoo_restoration",
        "witch_doctor_maledict",
        "witch_doctor_death_ward",
    ],
    "lich": [
        "lich_frost_nova",
        "lich_frost_shield",
        "lich_sinister_gaze",
        "lich_chain_frost",
    ],
    "sniper": [
        "sniper_shrapnel",
        "sniper_headshot",
        "sniper_take_aim",
        "sniper_assassinate",
    ],
    "warlock": [
        "warlock_fatal_bonds",
        "warlock_shadow_word",
        "warlock_upheaval",
        "warlock_rain_of_chaos",
    ],
    "queenofpain": [
        "queenofpain_shadow_strike",
        "queenofpain_blink",
        "queenofpain_scream_of_pain",
        "queenofpain_sonic_wave",
    ],
    "phantom_assassin": [
        "phantom_assassin_stifling_dagger",
        "phantom_assassin_phantom_strike",
        "phantom_assassin_blur",
        "phantom_assassin_coup_de_grace",
    ],
    "viper": [
        "viper_poison_attack",
        "viper_nethertoxin",
        "viper_corrosive_skin",
        "viper_viper_strike",
    ],
}

# Keep SF first, then the other 19 OpenAI-Five heroes in deterministic order.
SPELL_NAMES = list(SF_SPELLS)
for _hero, _abilities in OPENAI_FIVE_SPELLS.items():
    if _hero == "nevermore":
        continue
    for _ab in _abilities:
        if _ab not in SPELL_NAMES:
            SPELL_NAMES.append(_ab)

ITEM_NAMES = [
    "flask",
    "enchanted_mango",
    "faerie_fire",
    "branches",
    "boots",
    "bottle",
    "ward_observer",
    "ward_sentry",
    "aegis",
    "black_king_bar",
    "blink",
    "magic_wand",
]

# ---------------------------------------------------------------------------
# Source 2 VPK v2 reader
# ---------------------------------------------------------------------------

VPK_SIGNATURE = 0x55AA1234
VPK_EMBEDDED_ARCHIVE = 0x7FFF

# Only these subtrees are needed for the visual asset set; skipping the rest of
# the 400k-entry tree keeps memory use small without changing lookup semantics.
KEEP_PREFIXES = (
    "resource/overviews/",
    "materials/overviews/",
    "panorama/images/heroes/icons/npc_dota_hero_",
    "panorama/images/heroes/npc_dota_hero_",
    "panorama/images/spellicons/",
    "panorama/images/items/",
)


def _cstr(buf, pos):
    end = buf.index(b"\x00", pos)
    return buf[pos:end].decode("utf-8", errors="replace"), end + 1


class VpkReader:
    """Minimal read-only Source 2 VPK v2 reader (directory + split archives)."""

    def __init__(self, path):
        self.path = Path(path)
        self.dir = self.path.parent
        self._entries = {}
        with self.path.open("rb") as f:
            head = f.read(12)
            if len(head) < 12:
                raise ValueError(f"truncated VPK header: {self.path}")
            sig, ver, tree_size = struct.unpack("<III", head)
            if sig != VPK_SIGNATURE:
                raise ValueError(f"bad VPK signature 0x{sig:08x} in {self.path}")
            if ver == 2:
                rest = f.read(16)
                if len(rest) < 16:
                    raise ValueError(f"truncated VPK v2 header: {self.path}")
                _fd, _amd5, _omd5, _sigsz = struct.unpack("<IIII", rest)
                header_size = 28
            elif ver == 1:
                header_size = 12
            else:
                raise ValueError(f"unsupported VPK version {ver} in {self.path}")
            tree = f.read(tree_size)
            if len(tree) != tree_size:
                raise ValueError(f"truncated VPK tree: {self.path}")
        self.data_base = header_size + tree_size
        self._parse_tree(tree)

    def _parse_tree(self, tree):
        pos = 0
        n = len(tree)
        entries = self._entries
        prefixes = KEEP_PREFIXES
        while pos < n:
            ext, pos = _cstr(tree, pos)
            if not ext:
                break
            while True:
                path, pos = _cstr(tree, pos)
                if not path:
                    break
                while True:
                    name, pos = _cstr(tree, pos)
                    if not name:
                        break
                    if pos + 18 > n:
                        raise ValueError("truncated VPK tree entry")
                    crc, preload, arch, offs, length, term = struct.unpack_from(
                        "<IHHIIH", tree, pos
                    )
                    pos += 18
                    if term != 0xFFFF:
                        raise ValueError(f"bad VPK entry terminator 0x{term:04x}")
                    pre = tree[pos : pos + preload]
                    pos += preload
                    full = f"{path}/{name}.{ext}" if path else f"{name}.{ext}"
                    if full.startswith(prefixes):
                        entries[full] = (arch, offs, length, pre, crc)
        self._entries = entries

    def has(self, name):
        return name in self._entries

    def names_with_prefix(self, prefix):
        return [k for k in self._entries if k.startswith(prefix)]

    def read(self, name, verify_crc=True):
        rec = self._entries.get(name)
        if rec is None:
            raise KeyError(f"VPK entry not found: {name}")
        arch, offs, length, pre, crc = rec
        if arch == VPK_EMBEDDED_ARCHIVE:
            archive_path = self.path
            read_pos = self.data_base + offs
        else:
            base = self.path.name
            if base.endswith("_dir.vpk"):
                base = base[: -len("_dir.vpk")]
            elif base.endswith(".vpk"):
                base = base[: -len(".vpk")]
            archive_path = self.dir / f"{base}_{arch:03d}.vpk"
            if not archive_path.is_file():
                raise FileNotFoundError(
                    f"VPK archive missing for {name}: {archive_path}"
                )
            read_pos = offs
        with archive_path.open("rb") as f:
            f.seek(read_pos)
            body = f.read(length)
        if len(body) != length:
            raise ValueError(f"short read for {name} ({len(body)}/{length} bytes)")
        content = pre + body
        if verify_crc:
            calc = zlib.crc32(content) & 0xFFFFFFFF
            if calc != crc:
                raise ValueError(
                    f"CRC mismatch for {name} (calc 0x{calc:08x}, tree 0x{crc:08x})"
                )
        return content


def find_pak_dir(client_dir):
    root = Path(client_dir)
    candidates = [
        root / "game" / "dota" / "pak01_dir.vpk",
        root / "dota" / "pak01_dir.vpk",
        root / "pak01_dir.vpk",
    ]
    for cand in candidates:
        if cand.is_file():
            return cand
    raise FileNotFoundError(
        f"pak01_dir.vpk not found under {root} "
        "(expected game/dota/pak01_dir.vpk from a Dota 2 installation)"
    )


# ---------------------------------------------------------------------------
# Source 2 resource / VTEX decoding
# ---------------------------------------------------------------------------

PNG_SIG = b"\x89PNG\r\n\x1a\n"

# VTexFormat enum (ValveResourceFormat)
FMT_DXT1 = 1
FMT_DXT5 = 2
FMT_I8 = 3
FMT_RGBA8888 = 4
FMT_PNG_RGBA8888 = 16
FMT_PNG_DXT5 = 18
FMT_BC7 = 20
FMT_ATI2N = 21
FMT_BGRA8888 = 28

BLOCK_FORMATS_8 = {FMT_DXT1, 27}  # DXT1 / ATI1N
BLOCK_FORMATS_16 = {FMT_DXT5, FMT_BC7, FMT_ATI2N}


def parse_vtex(raw):
    """Parse Source 2 resource header + VTEX DATA block metadata."""
    if len(raw) < 16:
        raise ValueError("resource file too small")
    file_size, header_version, version, block_offset, block_count = struct.unpack_from(
        "<IHHII", raw, 0
    )
    if header_version != 12:
        raise ValueError(f"unsupported resource header version {header_version}")
    pos = 16 + block_offset - 8
    data_block = None
    edit_info = bytearray()
    for _ in range(block_count):
        if pos + 12 > len(raw):
            raise ValueError("truncated resource block table")
        btype = raw[pos : pos + 4]
        field_pos = pos + 4
        rel_off, size = struct.unpack_from("<II", raw, field_pos)
        off = field_pos + rel_off
        if off + size > len(raw):
            raise ValueError(f"block {btype!r} outside resource")
        if btype == b"DATA":
            data_block = (off, size)
        elif btype in (b"REDI", b"RED2"):
            edit_info += raw[off : off + size]
        pos = field_pos + 8
    if data_block is None:
        raise ValueError("resource has no DATA block")
    off, size = data_block
    tex_version, flags = struct.unpack_from("<HH", raw, off)
    if tex_version != 1:
        raise ValueError(f"unsupported VTEX version {tex_version}")
    width, height, depth = struct.unpack_from("<HHH", raw, off + 20)
    fmt, num_mips = struct.unpack_from("<BB", raw, off + 26)
    extra_data_offset, extra_count = struct.unpack_from("<II", raw, off + 32)
    extra = {}
    cur = off + 40 + extra_data_offset - 8
    for _ in range(extra_count):
        if cur + 12 > len(raw):
            break
        etype, erel, esize = struct.unpack_from("<III", raw, cur)
        eoff = cur + 4 + erel
        extra[etype] = raw[eoff : eoff + esize]
        cur += 12
    payload_offset = off + size
    ycocg = b"YCoCg" in edit_info or b"YCoCg Conversion" in raw[:off]
    return {
        "width": width,
        "height": height,
        "depth": depth,
        "format": fmt,
        "num_mips": num_mips,
        "flags": flags,
        "extra": extra,
        "payload_offset": payload_offset,
        "ycocg": ycocg,
    }


def display_dimensions(info):
    w, h = info["width"], info["height"]
    metadata = info["extra"].get(3)  # VTexExtraData.METADATA
    dw = dh = 0
    if metadata and len(metadata) >= 6:
        dw, dh = struct.unpack_from("<HH", metadata, 2)
    actual_w = dw if (0 < dw <= w and (dw != 1 or w == 4)) else w
    actual_h = dh if (0 < dh <= h and (dh != 1 or h == 4)) else h
    return actual_w, actual_h


def mip_size(fmt, width, height):
    if fmt in BLOCK_FORMATS_8:
        return ((width + 3) // 4) * ((height + 3) // 4) * 8
    if fmt in BLOCK_FORMATS_16:
        return ((width + 3) // 4) * ((height + 3) // 4) * 16
    if fmt in (FMT_RGBA8888, FMT_BGRA8888):
        return width * height * 4
    if fmt == FMT_I8:
        return width * height
    raise ValueError(f"unsupported VTexFormat {fmt} for mip size calculation")


def _r5(value):
    return (value * 255) // 31


def _g6(value):
    return (value * 255) // 63


def decode_bc1(data, block_w, block_h, out_w, out_h):
    out = bytearray(out_w * out_h * 4)
    pos = 0
    n = len(data)
    for by in range(block_h):
        y0 = by * 4
        for bx in range(block_w):
            if pos + 8 > n:
                raise ValueError("truncated BC1 block data")
            c0, c1, idx = struct.unpack_from("<HHI", data, pos)
            pos += 8
            r0, g0, b0 = _r5((c0 >> 11) & 31), _g6((c0 >> 5) & 63), _r5(c0 & 31)
            r1, g1, b1 = _r5((c1 >> 11) & 31), _g6((c1 >> 5) & 63), _r5(c1 & 31)
            if c0 > c1:
                cols = (
                    (r0, g0, b0, 255),
                    (r1, g1, b1, 255),
                    ((2 * r0 + r1) // 3, (2 * g0 + g1) // 3, (2 * b0 + b1) // 3, 255),
                    ((r0 + 2 * r1) // 3, (g0 + 2 * g1) // 3, (b0 + 2 * b1) // 3, 255),
                )
            else:
                cols = (
                    (r0, g0, b0, 255),
                    (r1, g1, b1, 255),
                    ((r0 + r1) // 2, (g0 + g1) // 2, (b0 + b1) // 2, 255),
                    (0, 0, 0, 0),
                )
            x0 = bx * 4
            for py in range(4):
                y = y0 + py
                if y >= out_h:
                    break
                row = y * out_w * 4
                for px in range(4):
                    x = x0 + px
                    if x >= out_w:
                        continue
                    pidx = (idx >> (2 * (py * 4 + px))) & 3
                    r, g, b, a = cols[pidx]
                    o = row + x * 4
                    out[o] = r
                    out[o + 1] = g
                    out[o + 2] = b
                    out[o + 3] = a
    return bytes(out)


def decode_bc3(data, block_w, block_h, out_w, out_h):
    """Decode BC3/DXT5 blocks to RGBA bytes cropped to (out_w, out_h)."""
    out = bytearray(out_w * out_h * 4)
    pos = 0
    n = len(data)
    for by in range(block_h):
        y0 = by * 4
        for bx in range(block_w):
            if pos + 16 > n:
                raise ValueError("truncated BC3 block data")
            a0 = data[pos]
            a1 = data[pos + 1]
            abits = int.from_bytes(data[pos + 2 : pos + 8], "little")
            c0, c1 = struct.unpack_from("<HH", data, pos + 8)
            cidx = int.from_bytes(data[pos + 12 : pos + 16], "little")
            pos += 16
            if a0 > a1:
                al = (
                    a0,
                    a1,
                    (6 * a0 + 1 * a1) // 7,
                    (5 * a0 + 2 * a1) // 7,
                    (4 * a0 + 3 * a1) // 7,
                    (3 * a0 + 4 * a1) // 7,
                    (2 * a0 + 5 * a1) // 7,
                    (1 * a0 + 6 * a1) // 7,
                )
            else:
                al = (
                    a0,
                    a1,
                    (4 * a0 + 1 * a1) // 5,
                    (3 * a0 + 2 * a1) // 5,
                    (2 * a0 + 3 * a1) // 5,
                    (1 * a0 + 4 * a1) // 5,
                    0,
                    255,
                )
            r0 = _r5((c0 >> 11) & 31)
            g0 = _g6((c0 >> 5) & 63)
            b0 = _r5(c0 & 31)
            r1 = _r5((c1 >> 11) & 31)
            g1 = _g6((c1 >> 5) & 63)
            b1 = _r5(c1 & 31)
            if c0 > c1:
                cols = (
                    (r0, g0, b0),
                    (r1, g1, b1),
                    ((2 * r0 + r1) // 3, (2 * g0 + g1) // 3, (2 * b0 + b1) // 3),
                    ((r0 + 2 * r1) // 3, (g0 + 2 * g1) // 3, (b0 + 2 * b1) // 3),
                )
            else:
                cols = (
                    (r0, g0, b0),
                    (r1, g1, b1),
                    ((r0 + r1) // 2, (g0 + g1) // 2, (b0 + b1) // 2),
                    (0, 0, 0),
                )
            x0 = bx * 4
            for py in range(4):
                y = y0 + py
                if y >= out_h:
                    break
                row = y * out_w * 4
                for px in range(4):
                    x = x0 + px
                    if x >= out_w:
                        continue
                    pi = py * 4 + px
                    r, g, b = cols[(cidx >> (2 * pi)) & 3]
                    o = row + x * 4
                    out[o] = r
                    out[o + 1] = g
                    out[o + 2] = b
                    out[o + 3] = al[(abits >> (3 * pi)) & 7]
    return bytes(out)


def _ycocg_scale_lut():
    return [8.0 / (b + 8) for b in range(256)]


_YCACG_INV = _ycocg_scale_lut()


def apply_ycocg(rgba):
    """Undo Valve's YCoCg-DXT5 transform on BC3-decoded RGBA pixels.

    Channels after BC3 decode are R=Co+128, G=Cg+128, B=scale, A=Y.
    Mirrors ValveResourceFormat Decode_YCoCg for raw (non-sRGB) panoramas:
      scale = B * 255/8 + 1
      R = Y + (Co - Cg) * 255 / scale
      G = Y + Cg * 255 / scale
      B = Y - (Co + Cg) * 255 / scale
    """
    out = bytearray(len(rgba))
    inv = _YCACG_INV
    for i in range(0, len(rgba), 4):
        r = rgba[i]
        g = rgba[i + 1]
        b = rgba[i + 2]
        a = rgba[i + 3]
        f = inv[b]
        ro = a + (r - g) * f
        go = a + (g - 128) * f
        bo = a - (r + g - 256) * f
        out[i] = 0 if ro <= 0.0 else (255 if ro >= 255.0 else int(ro + 0.5))
        out[i + 1] = 0 if go <= 0.0 else (255 if go >= 255.0 else int(go + 0.5))
        out[i + 2] = 0 if bo <= 0.0 else (255 if bo >= 255.0 else int(bo + 0.5))
        out[i + 3] = 255
    return bytes(out)


def _crop_rgba(px, w, h, out_w, out_h):
    if out_w == w and out_h == h:
        return bytes(px)
    out = bytearray(out_w * out_h * 4)
    for y in range(min(out_h, h)):
        row = px[y * w * 4 : (y * w + min(out_w, w)) * 4]
        out[y * out_w * 4 : y * out_w * 4 + len(row)] = row
    return bytes(out)


def extract_embedded_png(payload):
    if not payload.startswith(PNG_SIG):
        raise ValueError("payload does not start with PNG signature")
    pos = 8
    n = len(payload)
    while pos + 8 <= n:
        length, ctype = struct.unpack_from(">I4s", payload, pos)
        end = pos + 12 + length
        if end > n:
            raise ValueError("truncated embedded PNG chunk")
        if ctype == b"IEND":
            return bytes(payload[:end])
        pos = end
    raise ValueError("embedded PNG has no IEND chunk")


def parse_png_dims(png):
    if len(png) < 24 or not png.startswith(PNG_SIG) or png[12:16] != b"IHDR":
        raise ValueError("not a valid PNG")
    width, height = struct.unpack_from(">II", png, 16)
    return width, height


def encode_png(width, height, rgba):
    if width <= 0 or height <= 0:
        raise ValueError("PNG dimensions must be positive")
    if len(rgba) != width * height * 4:
        raise ValueError("RGBA buffer size mismatch")
    stride = width * 4
    raw = b"".join(
        b"\x00" + rgba[y * stride : (y + 1) * stride] for y in range(height)
    )

    def chunk(tag, data):
        body = tag + data
        return struct.pack(">I", len(data)) + body + struct.pack(
            ">I", zlib.crc32(body) & 0xFFFFFFFF
        )

    return (
        PNG_SIG
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(raw, 6))
        + chunk(b"IEND", b"")
    )


def vtex_to_png(raw, what=""):
    """Decode a .vtex_c resource to PNG bytes.

    Returns (png_bytes, width, height, info_dict, rgba_or_None).
    """
    info = parse_vtex(raw)
    fmt = info["format"]
    w, h = info["width"], info["height"]
    out_w, out_h = display_dimensions(info)
    payload = raw[info["payload_offset"] :]
    if fmt in (FMT_PNG_RGBA8888, FMT_PNG_DXT5) or payload[:8] == PNG_SIG:
        png = extract_embedded_png(payload)
        pw, ph = parse_png_dims(png)
        if pw != w or ph != h:
            out_w, out_h = pw, ph
        return png, pw, ph, {"format": fmt, "decoder": "embedded-png"}, None

    if fmt == FMT_BC7:
        raise ValueError(f"BC7 texture not supported ({what})")
    if fmt not in (
        FMT_DXT1,
        FMT_DXT5,
        FMT_RGBA8888,
        FMT_BGRA8888,
        FMT_I8,
    ):
        raise ValueError(f"unsupported VTexFormat {fmt} ({what})")

    # Source 2 stores the mip chain smallest-first; mip 0 lives after mip 1..N-1.
    mip_skip = 0
    for level in range(info["num_mips"] - 1, 0, -1):
        mw = max(1, w >> level)
        mh = max(1, h >> level)
        try:
            mip_skip += mip_size(fmt, mw, mh)
        except ValueError:
            mip_skip = 0
            break
    data = payload[mip_skip:]
    need = mip_size(fmt, w, h)
    if len(data) < need:
        raise ValueError(
            f"truncated texture payload ({len(data)} < {need}) ({what})"
        )
    data = data[:need]

    decoder = None
    if fmt == FMT_DXT5:
        bw = (w + 3) // 4
        bh = (h + 3) // 4
        rgba = decode_bc3(data, bw, bh, out_w, out_h)
        if info["ycocg"]:
            rgba = apply_ycocg(rgba)
            decoder = "bc3-ycocg"
        else:
            decoder = "bc3"
    elif fmt == FMT_DXT1:
        bw = (w + 3) // 4
        bh = (h + 3) // 4
        rgba = decode_bc1(data, bw, bh, out_w, out_h)
        decoder = "bc1"
    elif fmt == FMT_BGRA8888:
        px = bytearray(data)
        px[0::4], px[2::4] = px[2::4], px[0::4]
        rgba = _crop_rgba(px, w, h, out_w, out_h)
        decoder = "bgra8888"
    elif fmt == FMT_RGBA8888:
        rgba = _crop_rgba(data, w, h, out_w, out_h)
        decoder = "rgba8888"
    else:  # FMT_I8
        gray = _crop_rgba(
            bytearray(b for v in data for b in (v, v, v, 255)), w, h, out_w, out_h
        )
        rgba = gray
        decoder = "i8"

    if len(rgba) != out_w * out_h * 4:
        raise ValueError(f"decoded pixel buffer mismatch ({what})")
    png = encode_png(out_w, out_h, rgba)
    return png, out_w, out_h, {"format": fmt, "decoder": decoder}, rgba


# ---------------------------------------------------------------------------
# Extraction
# ---------------------------------------------------------------------------


def parse_heroes_header(path):
    text = Path(path).read_text(encoding="utf-8")
    names = re.findall(r'^\s*\{\s*\d+,\s*"([a-z0-9_]+)"', text, re.M)
    if not names:
        raise ValueError(f"no hero short names found in {path}")
    # de-duplicate while preserving order
    seen = set()
    ordered = []
    for name in names:
        if name not in seen:
            seen.add(name)
            ordered.append(name)
    return ordered


def choose_map_entry(vpk):
    if vpk.has("materials/overviews/dota_psd.vtex_c"):
        return "materials/overviews/dota_psd.vtex_c"
    fallback = sorted(
        vpk.names_with_prefix("materials/overviews/dota_737_psd_"),
        key=lambda k: vpk._entries[k][2],
        reverse=True,
    )
    if fallback:
        return fallback[0]
    any_psd = sorted(
        [
            k
            for k in vpk.names_with_prefix("materials/overviews/")
            if "_psd" in k and k.endswith(".vtex_c")
        ],
        key=lambda k: vpk._entries[k][2],
        reverse=True,
    )
    if any_psd:
        return any_psd[0]
    raise FileNotFoundError("no overview map texture found in VPK")


def parse_overview_txt(text):
    values = {}
    for key in ("pos_x", "pos_y", "scale"):
        m = re.search(rf"\b{key}\s+([-+]?\d+(?:\.\d+)?)", text)
        if not m:
            raise ValueError(f"overview txt missing {key}")
        values[key] = float(m.group(1))
    return values


def _region_avg(rgba, width, height, fx0, fy0, fx1, fy1):
    x0, x1 = int(width * fx0), int(width * fx1)
    y0, y1 = int(height * fy0), int(height * fy1)
    step = max(1, min(width, height) // 256)
    sums = [0.0, 0.0, 0.0, 0.0]
    n = 0
    for y in range(y0, y1, step):
        row = y * width * 4
        for x in range(x0, x1, step):
            o = row + x * 4
            sums[0] += rgba[o]
            sums[1] += rgba[o + 1]
            sums[2] += rgba[o + 2]
            sums[3] += rgba[o + 3]
            n += 1
    if not n:
        return (0.0, 0.0, 0.0, 0.0)
    return tuple(v / n for v in sums)


def build_assets(client_dir, config, log=None):
    """Extract all required PNG assets + metadata; returns {relpath: bytes}."""
    if log is None:
        log = lambda msg: print(msg, file=sys.stderr)  # noqa: E731
    client_dir = Path(client_dir)
    vpk_path = find_pak_dir(client_dir)
    log(f"scanning {vpk_path} ...")
    vpk = VpkReader(vpk_path)

    assets = {}
    missing = []

    # --- Map overview -------------------------------------------------------
    overview_txt = vpk.read("resource/overviews/dota.txt").decode(
        "utf-8", errors="replace"
    )
    map_cal = parse_overview_txt(overview_txt)
    map_entry = choose_map_entry(vpk)
    map_png, map_w, map_h, map_info, map_rgba = vtex_to_png(
        vpk.read(map_entry), map_entry
    )
    if map_rgba is not None:
        radiant = _region_avg(map_rgba, map_w, map_h, 0.125, 0.75, 0.375, 0.88)
        dire = _region_avg(map_rgba, map_w, map_h, 0.625, 0.125, 0.875, 0.293)
        # Radiant bottom-left must be greenish (G dominant), Dire top-right is
        # dark/grey-brown and darker than Radiant. This catches R/B swaps.
        if not (radiant[1] > radiant[0] and radiant[1] > radiant[2]):
            raise ValueError(
                "map channel order check failed: Radiant region is not green "
                f"RGB=({radiant[0]:.1f},{radiant[1]:.1f},{radiant[2]:.1f})"
            )
        dire_luma = 0.299 * dire[0] + 0.587 * dire[1] + 0.114 * dire[2]
        rad_luma = 0.299 * radiant[0] + 0.587 * radiant[1] + 0.114 * radiant[2]
        if dire_luma > rad_luma + 15.0:
            raise ValueError(
                "map orientation/color check failed: Dire region is not darker "
                f"(Radiant {radiant[:3]}, Dire {dire[:3]})"
            )
        log(
            "map decoded: %dx%d (%s) Radiant RGB=(%.1f,%.1f,%.1f) "
            "Dire RGB=(%.1f,%.1f,%.1f)"
            % (
                map_w,
                map_h,
                map_info["decoder"],
                radiant[0],
                radiant[1],
                radiant[2],
                dire[0],
                dire[1],
                dire[2],
            )
        )
    assets["map.png"] = map_png
    map_meta = {
        "width": map_w,
        "height": map_h,
        "pos_x": map_cal["pos_x"],
        "pos_y": map_cal["pos_y"],
        "scale": map_cal["scale"],
        "source": map_entry,
    }
    assets["map_meta.json"] = (
        json.dumps(map_meta, indent=2) + "\n"
    ).encode("utf-8")

    # --- Heroes -------------------------------------------------------------
    hero_icons = []
    hero_portraits = []
    for name in config["heroes"]:
        icon_path = f"panorama/images/heroes/icons/npc_dota_hero_{name}_png.vtex_c"
        port_path = f"panorama/images/heroes/npc_dota_hero_{name}_png.vtex_c"
        if not vpk.has(icon_path):
            missing.append(icon_path)
        else:
            png, w, h, _info, _ = vtex_to_png(vpk.read(icon_path), icon_path)
            assets[f"heroes/icons/{name}.png"] = png
            hero_icons.append(name)
        if not vpk.has(port_path):
            missing.append(port_path)
        else:
            png, w, h, _info, _ = vtex_to_png(vpk.read(port_path), port_path)
            assets[f"heroes/portraits/{name}.png"] = png
            hero_portraits.append(name)
    log(f"heroes: {len(hero_icons)} icons, {len(hero_portraits)} portraits")

    # --- Spells -------------------------------------------------------------
    spell_list = []
    for ability in config["spells"]:
        path = f"panorama/images/spellicons/{ability}_png.vtex_c"
        if not vpk.has(path):
            missing.append(path)
            continue
        png, w, h, _info, _ = vtex_to_png(vpk.read(path), path)
        assets[f"spells/{ability}.png"] = png
        spell_list.append(ability)
    log(f"spells: {len(spell_list)} icons")

    # --- Items --------------------------------------------------------------
    item_list = []
    for item in config["items"]:
        path = f"panorama/images/items/{item}_png.vtex_c"
        if not vpk.has(path):
            missing.append(path)
            continue
        png, w, h, _info, _ = vtex_to_png(vpk.read(path), path)
        assets[f"items/{item}.png"] = png
        item_list.append(item)
    log(f"items: {len(item_list)} icons")

    if missing:
        raise RuntimeError(
            "missing required assets in the Dota 2 VPK:\n  "
            + "\n  ".join(missing)
        )

    manifest = {
        "generated_by": "src/tools/extract_assets.py",
        "client_dir": str(client_dir),
        "map": {"file": "map.png", **map_meta},
        "counts": {
            "heroes_icons": len(hero_icons),
            "heroes_portraits": len(hero_portraits),
            "spells": len(spell_list),
            "items": len(item_list),
            "png_total": 1
            + len(hero_icons)
            + len(hero_portraits)
            + len(spell_list)
            + len(item_list),
        },
        "heroes": {"icons": hero_icons, "portraits": hero_portraits},
        "spells": spell_list,
        "items": item_list,
    }
    assets["manifest.json"] = (
        json.dumps(manifest, indent=2) + "\n"
    ).encode("utf-8")
    return assets


# ---------------------------------------------------------------------------
# Local verification / summary
# ---------------------------------------------------------------------------


def _decode_our_png_rgba(png):
    """Decode a PNG written by encode_png (RGBA8, filter 0 rows)."""
    width, height = parse_png_dims(png)
    pos = 8
    idat = bytearray()
    while pos + 8 <= len(png):
        length, ctype = struct.unpack_from(">I4s", png, pos)
        data = png[pos + 8 : pos + 8 + length]
        if ctype == b"IDAT":
            idat += data
        pos += 12 + length
    raw = zlib.decompress(bytes(idat))
    stride = width * 4
    out = bytearray(width * height * 4)
    p = 0
    for y in range(height):
        if raw[p] != 0:
            raise ValueError("unexpected PNG filter in extracted map")
        p += 1
        out[y * stride : (y + 1) * stride] = raw[p : p + stride]
        p += stride
    return width, height, bytes(out)


def verify_png_file(path):
    data = Path(path).read_bytes()
    if not data.startswith(PNG_SIG):
        raise ValueError(f"{path}: missing PNG signature")
    width, height = parse_png_dims(data)
    if width <= 0 or height <= 0:
        raise ValueError(f"{path}: invalid dimensions {width}x{height}")
    if data.find(b"IEND") < 0:
        raise ValueError(f"{path}: missing IEND chunk")
    return width, height


def verify_output(out_dir, config):
    out = Path(out_dir)
    report = {}
    map_path = out / "map.png"
    map_w, map_h = verify_png_file(map_path)
    meta = json.loads((out / "map_meta.json").read_text())
    manifest = json.loads((out / "manifest.json").read_text())
    if int(meta.get("width", 0)) != map_w or int(meta.get("height", 0)) != map_h:
        raise ValueError("map_meta.json dimensions do not match map.png")
    map_w2, map_h2, map_px = _decode_our_png_rgba(map_path.read_bytes())
    radiant = _region_avg(map_px, map_w2, map_h2, 0.125, 0.75, 0.375, 0.88)
    dire = _region_avg(map_px, map_w2, map_h2, 0.625, 0.125, 0.875, 0.293)
    if not (radiant[1] > radiant[0] and radiant[1] > radiant[2]):
        raise ValueError(
            f"map.png Radiant region not green: RGB=({radiant[0]:.1f},{radiant[1]:.1f},{radiant[2]:.1f})"
        )
    report["map"] = {
        "width": map_w,
        "height": map_h,
        "radiant_rgb": tuple(round(v, 1) for v in radiant[:3]),
        "dire_rgb": tuple(round(v, 1) for v in dire[:3]),
    }

    counts = {"heroes_icons": 0, "heroes_portraits": 0, "spells": 0, "items": 0}
    for name in config["heroes"]:
        verify_png_file(out / "heroes" / "icons" / f"{name}.png")
        counts["heroes_icons"] += 1
        verify_png_file(out / "heroes" / "portraits" / f"{name}.png")
        counts["heroes_portraits"] += 1
    for ability in config["spells"]:
        verify_png_file(out / "spells" / f"{ability}.png")
        counts["spells"] += 1
    for item in config["items"]:
        verify_png_file(out / "items" / f"{item}.png")
        counts["items"] += 1

    if manifest.get("counts", {}).get("heroes_icons") != counts["heroes_icons"]:
        raise ValueError("manifest hero icon count mismatch")
    if manifest.get("counts", {}).get("heroes_portraits") != counts["heroes_portraits"]:
        raise ValueError("manifest hero portrait count mismatch")
    if manifest.get("counts", {}).get("spells") != counts["spells"]:
        raise ValueError("manifest spell count mismatch")
    if manifest.get("counts", {}).get("items") != counts["items"]:
        raise ValueError("manifest item count mismatch")
    report["counts"] = counts
    report["png_total"] = (
        1
        + counts["heroes_icons"]
        + counts["heroes_portraits"]
        + counts["spells"]
        + counts["items"]
    )
    return report


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------


def repo_root():
    return Path(__file__).resolve().parents[2]


def write_assets(out_dir, assets):
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    for rel in sorted(assets):
        dest = out / rel
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(assets[rel])


def unpack_tar_gz(data, out_dir):
    out = Path(out_dir)
    out.mkdir(parents=True, exist_ok=True)
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as tf:
        for member in tf.getmembers():
            if not member.isfile():
                continue
            name = member.name.lstrip("./")
            p = Path(name)
            if not name or p.is_absolute() or ".." in p.parts:
                raise ValueError(f"unsafe path in archive: {member.name}")
            f = tf.extractfile(member)
            if f is None:
                continue
            dest = out / p
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(f.read())


def print_report(out_dir, report):
    counts = report["counts"]
    mp = report["map"]
    print(f"Extracted into {Path(out_dir).resolve()}:")
    print(
        f"  map.png                 {mp['width']}x{mp['height']} "
        f"Radiant RGB={mp['radiant_rgb']} Dire RGB={mp['dire_rgb']}"
    )
    print(f"  heroes/icons            {counts['heroes_icons']}/127 PNG")
    print(f"  heroes/portraits        {counts['heroes_portraits']}/127 PNG")
    print(f"  spells                  {counts['spells']}/82 PNG")
    print(f"  items                   {counts['items']}/12 PNG")
    print(f"  total PNG files         {report['png_total']}")
    print("  map_meta.json + manifest.json OK")


def main(argv=None):
    ap = argparse.ArgumentParser(
        description="Extract local Dota 2 PNG assets from the user's own client"
    )
    ap.add_argument(
        "--client-dir",
        required=True,
        help="path to a Dota 2 client install (contains game/dota/pak01_dir.vpk)",
    )
    ap.add_argument(
        "--ssh",
        help="optional SSH target (e.g. root@137.74.95.221); extract remotely "
        "there and stream the finished assets back as tar.gz",
    )
    ap.add_argument(
        "--out",
        default="build/assets",
        help="output directory (default: build/assets)",
    )
    ap.add_argument(
        "--heroes-header",
        help="path to include/dota2_heroes_742.h (default: repo include/)",
    )
    ap.add_argument("--worker", action="store_true", help=argparse.SUPPRESS)
    ap.add_argument("--config-b64", help=argparse.SUPPRESS)
    args = ap.parse_args(argv)

    if args.worker:
        if not args.config_b64:
            raise SystemExit("worker mode requires --config-b64")
        config = json.loads(base64.b64decode(args.config_b64).decode("utf-8"))
        assets = build_assets(args.client_dir, config)
        with tarfile.open(fileobj=sys.stdout.buffer, mode="w|gz") as tf:
            for rel in sorted(assets):
                blob = assets[rel]
                info = tarfile.TarInfo(rel)
                info.size = len(blob)
                info.mode = 0o644
                info.mtime = 0
                tf.addfile(info, io.BytesIO(blob))
        return 0

    header = (
        Path(args.heroes_header)
        if args.heroes_header
        else repo_root() / "include" / "dota2_heroes_742.h"
    )
    heroes = parse_heroes_header(header)
    config = {"heroes": heroes, "spells": SPELL_NAMES, "items": ITEM_NAMES}

    if args.ssh:
        config_b64 = base64.b64encode(json.dumps(config).encode("utf-8")).decode(
            "ascii"
        )
        source = Path(__file__).read_text(encoding="utf-8")
        remote_cmd = (
            "python3 - --worker --client-dir "
            + shlex.quote(args.client_dir)
            + " --config-b64 "
            + config_b64
        )
        cmd = [
            "ssh",
            "-o",
            "BatchMode=yes",
            "-o",
            "ConnectTimeout=15",
            args.ssh,
            remote_cmd,
        ]
        proc = subprocess.run(
            cmd, input=source.encode("utf-8"), stdout=subprocess.PIPE, stderr=subprocess.PIPE
        )
        if proc.stderr:
            sys.stderr.write(proc.stderr.decode("utf-8", errors="replace"))
        if proc.returncode != 0:
            raise SystemExit(
                f"remote extraction on {args.ssh} failed (exit {proc.returncode})"
            )
        unpack_tar_gz(proc.stdout, args.out)
    else:
        assets = build_assets(args.client_dir, config)
        write_assets(args.out, assets)

    report = verify_output(args.out, config)
    print_report(args.out, report)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
