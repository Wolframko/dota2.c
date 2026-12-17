#!/usr/bin/env python3
"""Clean-room offline Map Compiler for dota2.c.

Compiles a `.d2map` binary matching `struct D2MapData` in include/dota2.h from:
  * a user-supplied legal Dota 2 installation's `maps/dota.vpk` (Source 2 VPK
    directory + `maps/dota.gnv` GridNav + entity lump `default_ents.vents_c`), or
  * a deterministic, clean-room parametric Dota 7.42 full map (--synthetic-742).

No Valve game assets are embedded in this source file or committed to git.
Passing `--vpk` requires the user to provide their own legal game files.

Usage:
    python3 src/tools/compile_map.py --vpk /path/to/dota.vpk --out build/dota_742.d2map
    python3 src/tools/compile_map.py --synthetic-742 --out build/synth_742.d2map
"""

from __future__ import annotations

import argparse
import math
import os
import random
import struct
import sys
from collections import deque

# ---------------------------------------------------------------------------
# ABI constants (must match include/dota2.h)
# ---------------------------------------------------------------------------
D2_MAP_MAGIC = 0x314D3244  # "D2M1"
D2_MAP_VERSION = 1

D2_MAP_HALF = 8192.0
D2_NAV_SIZE = 256
D2_NAV_CELL = 64.0
D2_MAX_TREES = 2048

# 4 uint32 header + 65536 uint8 + 65536 int16 + 2*2048 float + 12 float landmarks
D2_MAP_STRUCT_FMT = (
    "<IIII"                # magic, version, nav_size, num_trees
    "65536s"               # walk_grid (65536 bytes)
    "65536h"               # elev_grid
    "2048f" "2048f"        # tree_x, tree_y
    "12f"                  # 6 landmark (x, y) pairs
)
D2_MAP_SIZE = struct.calcsize(D2_MAP_STRUCT_FMT)  # 213056 bytes

# Clean-room Dota 7.42 landmark coordinates (public map geometry, also
# verified against the entity lump when compiling a real dota.vpk).
LANDMARKS_742 = {
    "rad_fountain_x": -7456.0, "rad_fountain_y": -6938.0,
    "dire_fountain_x": 7152.0, "dire_fountain_y": 6592.0,
    "rad_mid_t1_x": -1234.0, "rad_mid_t1_y": -1232.0,
    "dire_mid_t1_x": 832.0, "dire_mid_t1_y": 848.0,
    "rune_top_x": -1640.0, "rune_top_y": 1112.0,
    "rune_bot_x": 1180.0, "rune_bot_y": -1216.0,
}

# Clean-room 7.42 lane/tower geometry used by the synthetic map.
RADIANT_TOWERS = [(-6336.0, 1856.0), (-6501.0, -872.0), (-6592.0, -3408.0),
                  (-1234.0, -1232.0), (-3008.0, -2744.0), (-4640.0, -4144.0),
                  (4860.0, -6379.0), (-360.0, -6256.0), (-3952.0, -6112.0)]
DIRE_TOWERS = [(-5274.0, 6036.0), (-128.0, 6016.0), (3552.0, 5776.0),
               (832.0, 848.0), (2704.0, 2272.0), (4272.0, 3759.0),
               (6269.0, -2240.0), (6400.0, 384.0), (6336.0, 3032.0)]

LANES_742 = [
    # Mid lane (Radiant base -> river -> Dire base)
    [(-6200.0, -6200.0), (-4640.0, -4144.0), (-3008.0, -2744.0),
     (-1234.0, -1232.0), (0.0, 0.0), (832.0, 848.0),
     (2704.0, 2272.0), (4272.0, 3759.0), (6200.0, 6200.0)],
    # Top lane (left edge then top edge)
    [(-6500.0, -4400.0), (-6592.0, -3408.0), (-6501.0, -872.0),
     (-6336.0, 1856.0), (-5274.0, 6036.0), (-128.0, 6016.0),
     (3552.0, 5776.0), (6200.0, 6400.0)],
    # Bottom lane (bottom edge then right edge)
    [(-4400.0, -6500.0), (-3952.0, -6112.0), (-360.0, -6256.0),
     (4860.0, -6379.0), (6269.0, -2240.0), (6400.0, 384.0),
     (6336.0, 3032.0), (6400.0, 6200.0)],
]


# ---------------------------------------------------------------------------
# Binary writer
# ---------------------------------------------------------------------------
def pack_map(flags: bytearray, elev: list[int], trees: list[tuple[float, float]],
             landmarks: dict[str, float]) -> bytes:
    """Serialize an exact D2MapData struct (little-endian, no padding)."""
    assert len(flags) == D2_NAV_SIZE * D2_NAV_SIZE
    assert len(elev) == D2_NAV_SIZE * D2_NAV_SIZE
    if len(trees) > D2_MAX_TREES:
        raise ValueError(f"too many trees: {len(trees)} > {D2_MAX_TREES}")
    tree_x = [float(x) for x, _ in trees] + [0.0] * (D2_MAX_TREES - len(trees))
    tree_y = [float(y) for _, y in trees] + [0.0] * (D2_MAX_TREES - len(trees))
    lm = [
        landmarks["rad_fountain_x"], landmarks["rad_fountain_y"],
        landmarks["dire_fountain_x"], landmarks["dire_fountain_y"],
        landmarks["rad_mid_t1_x"], landmarks["rad_mid_t1_y"],
        landmarks["dire_mid_t1_x"], landmarks["dire_mid_t1_y"],
        landmarks["rune_top_x"], landmarks["rune_top_y"],
        landmarks["rune_bot_x"], landmarks["rune_bot_y"],
    ]
    blob = struct.pack(
        D2_MAP_STRUCT_FMT,
        D2_MAP_MAGIC, D2_MAP_VERSION, D2_NAV_SIZE, len(trees),
        bytes(flags),
        *elev,
        *tree_x,
        *tree_y,
        *lm,
    )
    assert len(blob) == D2_MAP_SIZE, (len(blob), D2_MAP_SIZE)
    return blob


def cell_index(x: float, y: float) -> tuple[int, int]:
    ix = int(math.floor((x + D2_MAP_HALF) / D2_NAV_CELL))
    iy = int(math.floor((y + D2_MAP_HALF) / D2_NAV_CELL))
    return ix, iy


def cell_center(ix: int, iy: int) -> tuple[float, float]:
    return (-D2_MAP_HALF + (ix + 0.5) * D2_NAV_CELL,
            -D2_MAP_HALF + (iy + 0.5) * D2_NAV_CELL)


# ---------------------------------------------------------------------------
# Source 2 VPK v2 reader
# ---------------------------------------------------------------------------
class VpkArchive:
    """Minimal Source 2 VPK v2 reader (embedded entries + optional split archives)."""

    def __init__(self, path: str):
        self.path = os.path.abspath(path)
        self.dir = os.path.dirname(self.path)
        with open(self.path, "rb") as f:
            self.data = f.read()
        if len(self.data) < 28:
            raise ValueError("VPK file too small")
        (sig, ver, tree_size, file_data_size,
         archive_md5_size, other_md5_size, sig_size) = struct.unpack_from("<7I", self.data, 0)
        if sig != 0x55AA1234 or ver != 2:
            raise ValueError(f"unsupported VPK header sig=0x{sig:08x} ver={ver}")
        if ver == 2:
            self.header_size = 28
        self.data_start = self.header_size + tree_size
        tree = self.data[self.header_size:self.header_size + tree_size]
        self.entries: dict[str, tuple[int, int, int, bytes]] = {}
        pos = 0

        def cstr(buf: bytes, p: int) -> tuple[str, int]:
            end = buf.index(b"\x00", p)
            return buf[p:end].decode("utf-8", "replace"), end + 1

        while pos < len(tree):
            ext, pos = cstr(tree, pos)
            if ext == "":
                break
            while True:
                path, pos = cstr(tree, pos)
                if path == "":
                    break
                while True:
                    fname, pos = cstr(tree, pos)
                    if fname == "":
                        break
                    crc, preload, arch, eo, el = struct.unpack_from("<IHHII", tree, pos)
                    pos += 16
                    term = struct.unpack_from("<H", tree, pos)[0]
                    pos += 2
                    if term != 0xFFFF:
                        raise ValueError(f"corrupt VPK entry terminator {term:#x}")
                    pre = tree[pos:pos + preload]
                    pos += preload
                    full = f"{path}/{fname}.{ext}"
                    self.entries[full.lower()] = (arch, eo, el, pre)

    def has(self, name: str) -> bool:
        return name.lower() in self.entries

    def read(self, name: str) -> bytes:
        key = name.lower()
        if key not in self.entries:
            raise KeyError(f"{name} not found in {self.path}")
        arch, eo, el, pre = self.entries[key]
        if arch == 0x7FFF:
            start = self.data_start + eo
            body = self.data[start:start + el]
            return pre + body
        # Split archive: external pak01_XXX.vpk next to directory file
        part = os.path.join(self.dir, f"pak01_{arch:03d}.vpk")
        if not os.path.exists(part):
            raise FileNotFoundError(f"VPK entry {name} lives in missing archive {part}")
        with open(part, "rb") as f:
            f.seek(eo)
            body = f.read(el)
        return pre + body


# ---------------------------------------------------------------------------
# Source 2 GridNav (.gnv) reader
# ---------------------------------------------------------------------------
def parse_gnv(data: bytes) -> dict:
    if len(data) < 32:
        raise ValueError("GNV file too small")
    magic, edge, off_x, off_y, w, h, min_x, min_y = struct.unpack_from("<IfffIIii", data, 0)
    if magic != 0xFADEBEAD:
        raise ValueError(f"bad GNV magic 0x{magic:08x}")
    if w <= 0 or h <= 0 or w > 4096 or h > 4096:
        raise ValueError(f"invalid GNV dimensions {w}x{h}")
    grid = data[32:32 + w * h]
    if len(grid) != w * h:
        raise ValueError(f"truncated GNV grid: {len(grid)} != {w*h}")
    return {
        "edge": edge, "offset_x": off_x, "offset_y": off_y,
        "width": w, "height": h, "min_x": min_x, "min_y": min_y,
        "grid": grid,
    }


# ---------------------------------------------------------------------------
# Source 2 KV3 binary v5 reader + entity lump (.vents_c) extraction
# Supports uncompressed, LZ4 block and Zstandard (v5 split buffers).
# ---------------------------------------------------------------------------
def lz4_decompress(src: bytes, expected_size: int) -> bytes:
    out = bytearray()
    i = 0
    n = len(src)
    while i < n:
        token = src[i]
        i += 1
        lit_len = token >> 4
        if lit_len == 15:
            while True:
                b = src[i]
                i += 1
                lit_len += b
                if b != 255:
                    break
        out += src[i:i + lit_len]
        i += lit_len
        if i >= n:
            break
        offset = src[i] | (src[i + 1] << 8)
        i += 2
        if offset == 0:
            raise ValueError("invalid LZ4 offset 0")
        match_len = (token & 0x0F) + 4
        if (token & 0x0F) == 15:
            while True:
                b = src[i]
                i += 1
                match_len += b
                if b != 255:
                    break
        start = len(out) - offset
        if start < 0:
            raise ValueError("invalid LZ4 match start")
        for k in range(match_len):
            out.append(out[start + k])
    if expected_size is not None and len(out) != expected_size:
        raise ValueError(f"LZ4 size mismatch: got {len(out)} expected {expected_size}")
    return bytes(out)


def zstd_decompress(src: bytes, expected_size: int) -> bytes:
    try:
        from compression import zstd  # Python 3.14+
        out = zstd.decompress(src)
    except ImportError:
        try:
            import zstandard  # type: ignore
            out = zstandard.ZstdDecompressor().decompress(src, max_output_size=expected_size)
        except ImportError as exc:
            raise RuntimeError(
                "Zstandard support requires Python 3.14+ (compression.zstd) or the 'zstandard' package"
            ) from exc
    if len(out) != expected_size:
        raise ValueError(f"ZSTD size mismatch: got {len(out)} expected {expected_size}")
    return out


class KV3Reader:
    """Binary KV3 version 5 parser sufficient for Source 2 entity lumps."""

    def __init__(self, data: bytes, offset: int = 0):
        self.d = data
        self.base = offset
        p = offset
        magic = struct.unpack_from("<I", data, p)[0]
        if magic != 0x4B563305:
            raise ValueError(f"unsupported KV3 magic 0x{magic:08x}")
        p += 4 + 16  # magic + format GUID
        self.comp = struct.unpack_from("<I", data, p)[0]
        p += 4
        if self.comp not in (0, 1, 2):
            raise ValueError(f"unsupported KV3 compression {self.comp}")
        _dict_id, _frame_size = struct.unpack_from("<HH", data, p)
        p += 4
        (self.count1, self.count4, self.count8, self.count_types,
         count_objects, count_arrays,
         size_uncomp_total, self.size_comp_total,
         self.count_blocks, self.size_blobs) = struct.unpack_from("<4iHHiiii", data, p)
        p += 36
        self.count2, self.size_blk_sizes = struct.unpack_from("<2i", data, p)
        p += 8
        (self.sz_u1, self.sz_c1, self.sz_u2, self.sz_c2,
         self.c1b2, self.c2b2, self.c4b2, self.c8b2,
         _count_nodes, self.count_objects2, _count_arrays, _count_array_elems
         ) = struct.unpack_from("<12i", data, p)
        p += 48

        def decompress(raw: bytes, usize: int) -> bytes:
            if self.comp == 0:
                out = raw
            elif self.comp == 1:
                out = lz4_decompress(raw, usize)
            else:
                out = zstd_decompress(raw, usize)
            if len(out) != usize:
                raise ValueError("KV3 buffer size mismatch")
            return out

        raw1 = data[p:p + self.sz_c1]
        p += self.sz_c1
        b1 = decompress(raw1, self.sz_u1)
        off = 0
        b1_1 = b1[off:off + self.count1]
        off += self.count1
        off = (off + 1) & ~1
        b1_2 = b1[off:off + self.count2 * 2]
        off += self.count2 * 2
        off = (off + 3) & ~3
        b1_4 = b1[off:off + self.count4 * 4]
        off += self.count4 * 4
        off = (off + 7) & ~7
        b1_8 = b1[off:off + self.count8 * 8]

        raw2 = data[p:p + self.sz_c2]
        p += self.sz_c2
        b2 = decompress(raw2, self.sz_u2)
        o2 = 0
        obj_lens_bytes = b2[o2:o2 + self.count_objects2 * 4]
        o2 += self.count_objects2 * 4
        a1 = b2[o2:o2 + self.c1b2]
        o2 += self.c1b2
        o2 = (o2 + 1) & ~1
        a2 = b2[o2:o2 + self.c2b2 * 2]
        o2 += self.c2b2 * 2
        o2 = (o2 + 3) & ~3
        a4 = b2[o2:o2 + self.c4b2 * 4]
        o2 += self.c4b2 * 4
        o2 = (o2 + 7) & ~7
        a8 = b2[o2:o2 + self.c8b2 * 8]
        o2 += self.c8b2 * 8
        types = b2[o2:o2 + self.count_types]
        o2 += self.count_types
        self.types = types
        self.tp = 0

        count_strings = struct.unpack_from("<i", b1_4, 0)[0]
        parts = b1_1.split(b"\x00")
        self.strings = [x.decode("utf-8", "replace") for x in parts[:count_strings]]
        if len(self.strings) < count_strings:
            self.strings += [""] * (count_strings - len(self.strings))
        used = 0
        for _ in range(count_strings):
            used = b1_1.index(b"\x00", used) + 1

        self.lanes = {"b1": [a1, 0], "b2": [a2, 0], "b4": [a4, 0], "b8": [a8, 0]}
        # v5 auxiliary buffer is buffer1 (strings already consumed from Bytes1,
        # first string-count int32 already consumed from Bytes4).
        self.aux = {"b1": [b1_1[used:], 0], "b2": [b1_2, 0],
                    "b4": [b1_4[4:], 0], "b8": [b1_8, 0]}
        self.obj_lens = [struct.unpack_from("<i", obj_lens_bytes, i * 4)[0]
                         for i in range(self.count_objects2)]
        self.obj_i = 0
        self.blobs: list[bytes] = []
        self.blob_i = 0
        if self.count_blocks:
            bl = struct.unpack_from("<" + "i" * self.count_blocks, b2, o2)
            o2 += self.count_blocks * 4
            trailer = struct.unpack_from("<I", b2, o2)[0]
            if trailer != 0xFFEEDD00:
                raise ValueError(f"bad KV3 block trailer 0x{trailer:08x}")
            if self.size_blobs != 0 or sum(bl) != 0:
                raise ValueError("binary blobs in KV3 entity lump are not supported")
            self.blobs = [b""] * self.count_blocks
        else:
            trailer = struct.unpack_from("<I", b2, o2)[0]
            if trailer != 0xFFEEDD00:
                raise ValueError(f"bad KV3 trailer 0x{trailer:08x}")

    def _type(self):
        b = self.types[self.tp]
        self.tp += 1
        flag = None
        if b & 0x80:
            flag = self.types[self.tp]
            self.tp += 1
        if b & 0x40:
            self.tp += 1
        return b & 0x3F, flag

    def _lane(self, name: str, fmt: str, size: int, aux: bool = False):
        lanes = self.aux if aux else self.lanes
        buf, pos = lanes[name]
        val = struct.unpack_from(fmt, buf, pos)[0]
        lanes[name][1] = pos + size
        return val

    def _string_idx(self) -> str:
        idx = self._lane("b4", "<i", 4)
        return self.strings[idx] if 0 <= idx < len(self.strings) else ""

    def _value(self, t: int, aux: bool = False):
        if t == 1:
            return None
        if t == 13:
            return True
        if t == 14:
            return False
        if t == 15:
            return 0
        if t == 16:
            return 1
        if t == 17:
            return 0.0
        if t == 18:
            return 1.0
        if t == 26:
            return 0
        if t == 27:
            return 1
        if t == 2:
            return self._lane("b1", "<B", 1, aux) != 0
        if t == 11:
            return self._lane("b4", "<i", 4, aux)
        if t == 12:
            return self._lane("b4", "<I", 4, aux)
        if t == 19:
            return self._lane("b4", "<f", 4, aux)
        if t == 3:
            return self._lane("b8", "<q", 8, aux)
        if t == 4:
            return self._lane("b8", "<Q", 8, aux)
        if t == 5:
            return self._lane("b8", "<d", 8, aux)
        if t == 20:
            return self._lane("b2", "<h", 2, aux)
        if t == 21:
            return self._lane("b2", "<H", 2, aux)
        if t == 22:
            return self._lane("b1", "<b", 1, aux)
        if t == 23:
            return self._lane("b1", "<B", 1, aux)
        if t == 6:
            return self._string_idx()
        if t == 7:
            v = self.blobs[self.blob_i]
            self.blob_i += 1
            return v
        if t == 8:
            n = self._lane("b4", "<i", 4)
            arr = []
            for _ in range(n):
                et, _ = self._type()
                arr.append(self._value(et))
            return arr
        if t == 9:
            n = self.obj_lens[self.obj_i]
            self.obj_i += 1
            obj = {}
            for _ in range(n):
                et, _ = self._type()
                name = self._string_idx()
                obj[name] = self._value(et)
            return obj
        if t in (10, 24, 25):
            if t == 10:
                n = self._lane("b4", "<i", 4)
            else:
                n = self._lane("b1", "<B", 1)
            et, _ = self._type()
            is_aux = (t == 25)
            return [self._value(et, aux=is_aux) for _ in range(n)]
        raise ValueError(f"unknown KV3 node type {t}")

    def read(self):
        t, _ = self._type()
        return self._value(t)


def parse_entity_lump(vents_bytes: bytes) -> dict:
    """Find and decode the compiled KV3 DATA payload inside a .vents_c file."""
    magic = b"\x05\x33\x56\x4b"
    start = 0
    last_err = None
    while True:
        idx = vents_bytes.find(magic, start)
        if idx < 0:
            break
        start = idx + 1
        try:
            root = KV3Reader(vents_bytes, idx).read()
        except Exception as exc:  # metadata block or another KV3 blob
            last_err = exc
            continue
        if isinstance(root, dict) and "m_entityKeyValues" in root:
            return root
    raise ValueError(f"entity lump KV3 data not found ({last_err})")


# ---------------------------------------------------------------------------
# Real dota.vpk -> D2MapData
# ---------------------------------------------------------------------------
def river_cells(top_rune: tuple[float, float], bot_rune: tuple[float, float],
                half_width: float = 400.0) -> list[bool]:
    """Mark cells along the NW-SE river line through both power-rune spots."""
    ax, ay = top_rune
    bx, by = bot_rune
    dx, dy = bx - ax, by - ay
    ln = math.hypot(dx, dy)
    if ln < 1e-6:
        dx, dy, ln = 1.0, -1.0, math.sqrt(2.0)
    nx, ny = -dy / ln, dx / ln  # unit normal
    mark = [False] * (D2_NAV_SIZE * D2_NAV_SIZE)
    for iy in range(D2_NAV_SIZE):
        cy = -D2_MAP_HALF + (iy + 0.5) * D2_NAV_CELL
        for ix in range(D2_NAV_SIZE):
            cx = -D2_MAP_HALF + (ix + 0.5) * D2_NAV_CELL
            if abs((cx - ax) * nx + (cy - ay) * ny) <= half_width:
                mark[iy * D2_NAV_SIZE + ix] = True
    return mark


def _quantize_elev(z: float) -> int:
    if z < 96.0:
        return 0
    if z < 224.0:
        return 128
    if z < 352.0:
        return 256
    return 384


def _fill_nearest_elev(samples: dict[int, int], river: list[bool]) -> list[int]:
    """Propagate elevation labels from sampled cells to the whole nav grid (BFS)."""
    n = D2_NAV_SIZE * D2_NAV_SIZE
    elev = [-1] * n
    q = deque()
    for cell, val in samples.items():
        if elev[cell] == -1:
            elev[cell] = val
            q.append(cell)
    if not q:
        elev = [128] * n
    while q:
        c = q.popleft()
        v = elev[c]
        x, y = c % D2_NAV_SIZE, c // D2_NAV_SIZE
        if x > 0:
            nc = c - 1
            if elev[nc] == -1:
                elev[nc] = v
                q.append(nc)
        if x < D2_NAV_SIZE - 1:
            nc = c + 1
            if elev[nc] == -1:
                elev[nc] = v
                q.append(nc)
        if y > 0:
            nc = c - D2_NAV_SIZE
            if elev[nc] == -1:
                elev[nc] = v
                q.append(nc)
        if y < D2_NAV_SIZE - 1:
            nc = c + D2_NAV_SIZE
            if elev[nc] == -1:
                elev[nc] = v
                q.append(nc)
    for c in range(n):
        if river[c]:
            elev[c] = 0
        elif elev[c] < 0:
            elev[c] = 128
        else:
            elev[c] = max(-32768, min(32767, elev[c]))
    return elev


def compile_from_vpk(vpk_path: str) -> tuple[bytearray, list[int], list[tuple[float, float]], dict]:
    vpk = VpkArchive(vpk_path)
    if not vpk.has("maps/dota.gnv"):
        raise ValueError("maps/dota.gnv not found in VPK")
    gnv = parse_gnv(vpk.read("maps/dota.gnv"))

    grid = gnv["grid"]
    gw, gh = gnv["width"], gnv["height"]
    edge = gnv["edge"]
    off_x, off_y = gnv["offset_x"], gnv["offset_y"]
    min_x, min_y = gnv["min_x"], gnv["min_y"]

    landmarks = dict(LANDMARKS_742)
    trees_raw: list[tuple[float, float]] = []
    elev_samples: dict[int, int] = {}

    # Entity lump is optional in principle, but present in dota.vpk.
    vents_name = None
    for key in vpk.entries:
        if key.endswith("default_ents.vents_c"):
            vents_name = key
            break
    if vents_name:
        root = parse_entity_lump(vpk.read(vents_name))
        entities = []
        for item in root.get("m_entityKeyValues", []):
            kv = item.get("keyValues3Data", {})
            vals = kv.get("values", {}) if isinstance(kv, dict) else {}
            if isinstance(vals, dict):
                entities.append(vals)
        for e in entities:
            cn = e.get("classname", "")
            origin = e.get("origin")
            if not (isinstance(origin, list) and len(origin) >= 3):
                continue
            try:
                ox, oy, oz = float(origin[0]), float(origin[1]), float(origin[2])
            except (TypeError, ValueError):
                continue
            if not (math.isfinite(ox) and math.isfinite(oy) and math.isfinite(oz)):
                continue
            # Elevation samples from map entities
            cix, ciy = cell_index(ox, oy)
            if 0 <= cix < D2_NAV_SIZE and 0 <= ciy < D2_NAV_SIZE and 0.0 <= oz <= 700.0:
                cell = ciy * D2_NAV_SIZE + cix
                if cell not in elev_samples:
                    elev_samples[cell] = _quantize_elev(oz)
            if cn == "ent_dota_tree":
                if abs(ox) <= D2_MAP_HALF and abs(oy) <= D2_MAP_HALF:
                    trees_raw.append((ox, oy))
            elif cn == "ent_dota_fountain":
                tn = str(e.get("targetname", "")).lower()
                if "good" in tn or "radiant" in tn:
                    landmarks["rad_fountain_x"], landmarks["rad_fountain_y"] = ox, oy
                elif "bad" in tn or "dire" in tn:
                    landmarks["dire_fountain_x"], landmarks["dire_fountain_y"] = ox, oy
                elif ox + oy < 0:
                    landmarks["rad_fountain_x"], landmarks["rad_fountain_y"] = ox, oy
                else:
                    landmarks["dire_fountain_x"], landmarks["dire_fountain_y"] = ox, oy
            elif cn == "npc_dota_tower":
                tn = str(e.get("targetname", "")).lower()
                if "goodguys_tower1_mid" in tn:
                    landmarks["rad_mid_t1_x"], landmarks["rad_mid_t1_y"] = ox, oy
                elif "badguys_tower1_mid" in tn:
                    landmarks["dire_mid_t1_x"], landmarks["dire_mid_t1_y"] = ox, oy
            elif cn == "dota_item_rune_spawner_powerup":
                if oy > landmarks["rune_top_y"]:
                    landmarks["rune_top_x"], landmarks["rune_top_y"] = ox, oy
                if oy < landmarks["rune_bot_y"]:
                    landmarks["rune_bot_x"], landmarks["rune_bot_y"] = ox, oy

    # Deterministic cap to D2_MAX_TREES while keeping spatial coverage even.
    trees_raw.sort()
    if len(trees_raw) > D2_MAX_TREES:
        step = len(trees_raw) / float(D2_MAX_TREES)
        trees = [trees_raw[int(i * step)] for i in range(D2_MAX_TREES)]
    else:
        trees = trees_raw

    river = river_cells((landmarks["rune_top_x"], landmarks["rune_top_y"]),
                        (landmarks["rune_bot_x"], landmarks["rune_bot_y"]))
    flags = bytearray(D2_NAV_SIZE * D2_NAV_SIZE)
    for iy in range(D2_NAV_SIZE):
        wy = -D2_MAP_HALF + (iy + 0.5) * D2_NAV_CELL
        gy = int(math.floor((wy - off_y) / edge)) - min_y
        for ix in range(D2_NAV_SIZE):
            wx = -D2_MAP_HALF + (ix + 0.5) * D2_NAV_CELL
            gx = int(math.floor((wx - off_x) / edge)) - min_x
            cell = iy * D2_NAV_SIZE + ix
            walkable = False
            if 0 <= gx < gw and 0 <= gy < gh:
                v = grid[gy * gw + gx]
                # GridNav flags: Traversable=0x1, Blocked=0x2, HeroBlocking=0x4.
                walkable = bool(v & 0x01) and not bool(v & 0x06)
            flags[cell] = 1 if walkable else 0
            if river[cell]:
                flags[cell] |= 4

    for tx, ty in trees:
        ix, iy = cell_index(tx, ty)
        if 0 <= ix < D2_NAV_SIZE and 0 <= iy < D2_NAV_SIZE:
            cell = iy * D2_NAV_SIZE + ix
            flags[cell] = (flags[cell] & ~1) | 2

    elev = _fill_nearest_elev(elev_samples, river)
    return flags, elev, trees, landmarks


# ---------------------------------------------------------------------------
# Clean-room parametric Dota 7.42 synthetic map
# ---------------------------------------------------------------------------
def _dist_point_segment(px: float, py: float, ax: float, ay: float,
                        bx: float, by: float) -> float:
    vx, vy = bx - ax, by - ay
    wx, wy = px - ax, py - ay
    l2 = vx * vx + vy * vy
    if l2 <= 1e-9:
        return math.hypot(wx, wy)
    t = max(0.0, min(1.0, (wx * vx + wy * vy) / l2))
    dx, dy = wx - t * vx, wy - t * vy
    return math.hypot(dx, dy)


def _polyline_dist(px: float, py: float, pts: list[tuple[float, float]]) -> float:
    best = 1e18
    for a, b in zip(pts, pts[1:]):
        d = _dist_point_segment(px, py, a[0], a[1], b[0], b[1])
        if d < best:
            best = d
    return best


def _lane_dist(x: float, y: float) -> float:
    return min(_polyline_dist(x, y, lane) for lane in LANES_742)


def compile_synthetic_742() -> tuple[bytearray, list[int], list[tuple[float, float]], dict]:
    landmarks = dict(LANDMARKS_742)
    rad_f = (landmarks["rad_fountain_x"], landmarks["rad_fountain_y"])
    dire_f = (landmarks["dire_fountain_x"], landmarks["dire_fountain_y"])
    river = river_cells((landmarks["rune_top_x"], landmarks["rune_top_y"]),
                        (landmarks["rune_bot_x"], landmarks["rune_bot_y"]), 420.0)
    rng = random.Random(742)

    def inside_playable(x: float, y: float) -> bool:
        if abs(x) > 7900.0 or abs(y) > 7900.0:
            return False
        # chamfered square / octagon boundary
        return abs(x) + abs(y) <= 15200.0

    def in_base(x: float, y: float, radius: float) -> bool:
        return (math.hypot(x - rad_f[0], y - rad_f[1]) < radius or
                math.hypot(x - dire_f[0], y - dire_f[1]) < radius)

    # Deterministic cliff walls in the four jungles, avoiding lanes/river/bases.
    cliffs: list[tuple[float, float, float, float]] = []
    for _ in range(64):
        if len(cliffs) >= 22:
            break
        cx = rng.uniform(-6800.0, 6800.0)
        cy = rng.uniform(-6800.0, 6800.0)
        ang = rng.uniform(0.0, math.pi)
        length = rng.uniform(420.0, 900.0)
        ex = cx + math.cos(ang) * length
        ey = cy + math.sin(ang) * length
        ok = True
        for t in (0.0, 0.33, 0.66, 1.0):
            px = cx + (ex - cx) * t
            py = cy + (ey - cy) * t
            if not inside_playable(px, py) or _lane_dist(px, py) < 620.0:
                ok = False
                break
            if in_base(px, py, 2350.0):
                ok = False
                break
            if abs((px - landmarks["rune_top_x"]) * 0.77 +
                   (py - landmarks["rune_top_y"]) * -0.64) < 650.0:
                ok = False
                break
            for lm_key in ("rad_mid_t1", "dire_mid_t1"):
                if math.hypot(px - landmarks[lm_key + "_x"],
                              py - landmarks[lm_key + "_y"]) < 500.0:
                    ok = False
                    break
            if not ok:
                break
        if ok:
            cliffs.append((cx, cy, ex, ey))

    def in_cliff(x: float, y: float) -> bool:
        for ax, ay, bx, by in cliffs:
            if _dist_point_segment(x, y, ax, ay, bx, by) < 95.0:
                return True
        return False

    # Base terrain flags
    flags = bytearray(D2_NAV_SIZE * D2_NAV_SIZE)
    for iy in range(D2_NAV_SIZE):
        cy = -D2_MAP_HALF + (iy + 0.5) * D2_NAV_CELL
        for ix in range(D2_NAV_SIZE):
            cx = -D2_MAP_HALF + (ix + 0.5) * D2_NAV_CELL
            cell = iy * D2_NAV_SIZE + ix
            walk = inside_playable(cx, cy) and not in_cliff(cx, cy)
            flags[cell] = 1 if walk else 0
            if river[cell]:
                flags[cell] |= 4

    # Elevation: 0 river, 128 low, 256 mid highground, 384 base highground.
    elev = [128] * (D2_NAV_SIZE * D2_NAV_SIZE)
    for iy in range(D2_NAV_SIZE):
        cy = -D2_MAP_HALF + (iy + 0.5) * D2_NAV_CELL
        for ix in range(D2_NAV_SIZE):
            cx = -D2_MAP_HALF + (ix + 0.5) * D2_NAV_CELL
            cell = iy * D2_NAV_SIZE + ix
            if river[cell]:
                elev[cell] = 0
            elif in_base(cx, cy, 1900.0):
                elev[cell] = 384
            elif in_base(cx, cy, 2900.0):
                elev[cell] = 256
            else:
                elev[cell] = 128

    # Trees: lane tree-lines + deterministic pseudo-random jungle fill up to 2048.
    trees: list[tuple[float, float]] = []
    used_cells: set[int] = set()
    tree_bins: dict[tuple[int, int], list[tuple[float, float]]] = {}
    BIN = 128.0
    landmarks_pts = [(landmarks[k + "_x"], landmarks[k + "_y"])
                     for k in ("rad_fountain", "dire_fountain", "rad_mid_t1",
                               "dire_mid_t1", "rune_top", "rune_bot")]
    landmarks_pts += RADIANT_TOWERS + DIRE_TOWERS

    def try_add_tree(x: float, y: float, min_sep: float = 95.0) -> bool:
        if len(trees) >= D2_MAX_TREES:
            return False
        if not inside_playable(x, y) or in_cliff(x, y):
            return False
        if _lane_dist(x, y) < 380.0:
            return False
        if in_base(x, y, 2000.0):
            return False
        ix, iy = cell_index(x, y)
        if not (0 <= ix < D2_NAV_SIZE and 0 <= iy < D2_NAV_SIZE):
            return False
        cell = iy * D2_NAV_SIZE + ix
        if cell in used_cells or river[cell]:
            return False
        # keep runes/towers/fountains clear
        for lx, ly in landmarks_pts:
            if math.hypot(x - lx, y - ly) < 300.0:
                return False
        # keep a minimum spacing between generated trees (spatial hash)
        bx = int(math.floor(x / BIN))
        by = int(math.floor(y / BIN))
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                for tx, ty in tree_bins.get((bx + dx, by + dy), ()):
                    if abs(tx - x) < min_sep and abs(ty - y) < min_sep:
                        return False
        rx, ry = round(x, 2), round(y, 2)
        trees.append((rx, ry))
        used_cells.add(cell)
        tree_bins.setdefault((bx, by), []).append((rx, ry))
        flags[cell] = (flags[cell] & ~1) | 2
        return True

    # 1) Tree lines along lanes (slightly offset to both sides)
    for lane in LANES_742:
        for a, b in zip(lane, lane[1:]):
            dx, dy = b[0] - a[0], b[1] - a[1]
            seg_len = math.hypot(dx, dy)
            if seg_len < 1.0:
                continue
            nx, ny = -dy / seg_len, dx / seg_len
            steps = max(1, int(seg_len / 130.0))
            for s in range(steps):
                t = (s + 0.5) / steps
                px = a[0] + dx * t
                py = a[1] + dy * t
                for side in (-1.0, 1.0):
                    ox = px + nx * side * rng.uniform(430.0, 505.0)
                    oy = py + ny * side * rng.uniform(430.0, 505.0)
                    try_add_tree(ox + rng.uniform(-18.0, 18.0),
                                 oy + rng.uniform(-18.0, 18.0))

    # 2) Jungle clusters fill the rest up to D2_MAX_TREES.
    attempts = 0
    while len(trees) < D2_MAX_TREES and attempts < 200000:
        attempts += 1
        min_sep = 95.0 if attempts < 120000 else 55.0
        cx = rng.uniform(-7700.0, 7700.0)
        cy = rng.uniform(-7700.0, 7700.0)
        if _lane_dist(cx, cy) < 430.0 or in_base(cx, cy, 2100.0):
            continue
        cluster_n = rng.randint(1, 5)
        for _ in range(cluster_n):
            tx = cx + rng.uniform(-220.0, 220.0)
            ty = cy + rng.uniform(-220.0, 220.0)
            try_add_tree(tx, ty, min_sep)
            if len(trees) >= D2_MAX_TREES:
                break

    # Ensure deterministic ordering (row-major-ish) for reproducible binaries.
    trees.sort(key=lambda p: (round(p[1], 2), round(p[0], 2)))
    return flags, elev, trees, landmarks


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------
def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Compile a Dota 7.42 .d2map binary for dota2.c")
    ap.add_argument("--vpk", help="path to user-supplied legal dota.vpk (maps/dota.gnv + entity lump)")
    ap.add_argument("--synthetic-742", action="store_true",
                    help="build clean-room parametric Dota 7.42 map (default when --vpk is omitted)")
    ap.add_argument("--out", default="build/dota_742.d2map", help="output .d2map path")
    args = ap.parse_args(argv)

    if args.vpk and args.synthetic_742:
        ap.error("use either --vpk or --synthetic-742, not both")

    if args.vpk:
        flags, elev, trees, landmarks = compile_from_vpk(args.vpk)
        source = f"real VPK ({args.vpk})"
    else:
        flags, elev, trees, landmarks = compile_synthetic_742()
        source = "synthetic clean-room Dota 7.42"

    blob = pack_map(flags, elev, trees, landmarks)
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "wb") as f:
        f.write(blob)

    walkable = sum(1 for b in flags if b & 1)
    tree_cells = sum(1 for b in flags if b & 2)
    river_cells_n = sum(1 for b in flags if b & 4)
    elev_hist = {}
    for e in elev:
        elev_hist[e] = elev_hist.get(e, 0) + 1
    print(f"d2map compiled from {source}")
    print(f"  output       : {args.out} ({len(blob)} bytes, sizeof(D2MapData)={D2_MAP_SIZE})")
    print(f"  magic/version: 0x{D2_MAP_MAGIC:08X} / {D2_MAP_VERSION}, nav={D2_NAV_SIZE}x{D2_NAV_SIZE} @ {D2_NAV_CELL:.0f}u")
    print(f"  walkable     : {walkable} cells ({100.0 * walkable / 65536:.1f}%)")
    print(f"  trees        : {len(trees)} entities, {tree_cells} occupied cells (max {D2_MAX_TREES})")
    print(f"  river cells  : {river_cells_n}")
    print(f"  elevation    : {dict(sorted(elev_hist.items()))}")
    print("  landmarks    : " + ", ".join(
        f"{k.replace('_x', '').replace('_y', '')}=({landmarks[k]:.0f},{landmarks[k.replace('_x', '_y')]:.0f})"
        for k in ("rad_fountain_x", "dire_fountain_x", "rad_mid_t1_x", "dire_mid_t1_x",
                  "rune_top_x", "rune_bot_x")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
