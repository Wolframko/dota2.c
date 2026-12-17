#!/usr/bin/env python3
"""Clean-room live Dota 2 client oracle for dota2.c (Stage 3).

Targets a legally installed Linux Dota 2 client, either on the OVH host
(``--ssh root@137.74.95.221 --client-dir /srv/dota2-client``) or locally
(``--client-dir PATH``).

``--verify-vpk``:
  1. Reads ``game/dota/steam.inf`` (ClientVersion/ServerVersion build and
     VersionDate/VersionTime).
  2. Verifies ``maps/dota.vpk`` and ``pak01_dir.vpk`` presence and structural
     integrity with a pure-stdlib VPK v2 reader (header layout, tree MD5,
     archive-MD5-section MD5, embedded entry CRC32s, referenced archive bounds,
     sampled archive-chunk MD5s, and CRC32 of every required NPC file read).
  3. Parses ``scripts/npc/npc_heroes.txt`` (following its ``#base`` include
     directives) directly from ``pak01_dir.vpk`` using a pure-Python KeyValues
     reader, and extracts numeric base stats for the 127 Patch 7.42 heroes.
  4. Cross-checks every numeric field against ``include/dota2_heroes_742.h``.

``--emit-lua-probe PATH``:
  Writes a clean temporary Linux Hero Demo Lua scene probe
  (``simlab_dota2c_probe.lua``) for live map/terrain, highground, turn-rate,
  tower and Roshan verification scenes under Linux
  (``-console -condebug -novid +dota_demo_hero``).

Zero Valve assets are copied, written or stored by this repository: the remote
helper only emits compact numeric JSON (stable ``npc_dota_hero_*`` names,
hero ids and numeric balance fields); no raw VDF text, VPK payloads, models,
textures or tooltip strings leave the client host.

Usage:
    python3 src/tools/ovh_live_oracle.py --verify-vpk
    python3 src/tools/ovh_live_oracle.py --ssh root@137.74.95.221 \
        --client-dir /srv/dota2-client --verify-vpk
    python3 src/tools/ovh_live_oracle.py --emit-lua-probe \
        /tmp/simlab_dota2c_probe.lua
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import re
import shlex
import struct
import subprocess
import sys
import zlib
from pathlib import Path
from typing import Dict, Iterable, List, Optional, Sequence, Set, Tuple

try:
    SCRIPT_PATH: Optional[Path] = Path(__file__).resolve()
    REPO_ROOT: Path = SCRIPT_PATH.parent.parent.parent
except NameError:  # executed via `python3 -` over SSH stdin
    SCRIPT_PATH = None
    REPO_ROOT = Path.cwd()

DEFAULT_CLIENT_DIR = "/srv/dota2-client"
DEFAULT_SSH = "root@137.74.95.221"
VPK_SIGNATURE = 0x55AA1234
VPK_EMBEDDED_ARCHIVE = 0x7FFF

# Roster exclusions documented in src/tools/compile_vdf.py (NON_ROSTER_742_NPCS):
# target_dummy is disabled ("Enabled" "0"); Bex (id 150) is enabled in
# npc_heroes but excluded from the 127-hero playable roster header.
NON_ROSTER_HERO_NPCS = {
    "npc_dota_hero_target_dummy",
    "npc_dota_hero_bex",
}

PRIMARY_ATTR_MAP = {
    "DOTA_ATTRIBUTE_STRENGTH": 0,
    "DOTA_ATTRIBUTE_AGILITY": 1,
    "DOTA_ATTRIBUTE_INTELLIGENCE": 2,
    "DOTA_ATTRIBUTE_INTELLECT": 2,
    "DOTA_ATTRIBUTE_UNIVERSAL": 3,
    "DOTA_ATTRIBUTE_ALL": 3,
}

# Header field order of D2HeroBase742 (after hero_id/short_name/attr/ranged).
HERO_NUMERIC_FIELDS: List[str] = [
    "base_hp",
    "base_hp_regen",
    "base_mp",
    "base_mp_regen",
    "base_armor",
    "base_mr",
    "base_dmg_min",
    "base_dmg_max",
    "base_str",
    "base_agi",
    "base_int",
    "str_gain",
    "agi_gain",
    "int_gain",
    "attack_range",
    "bat",
    "move_speed",
    "turn_rate",
    "attack_point",
    "proj_speed",
    "day_vision",
    "night_vision",
]

# npc_heroes.txt key -> normalized field name.
NPC_FIELD_KEYS: Dict[str, str] = {
    "StatusHealth": "base_hp",
    "StatusHealthRegen": "base_hp_regen",
    "StatusMana": "base_mp",
    "StatusManaRegen": "base_mp_regen",
    "ArmorPhysical": "base_armor",
    "MagicalResistance": "base_mr",
    "AttackDamageMin": "base_dmg_min",
    "AttackDamageMax": "base_dmg_max",
    "AttributeBaseStrength": "base_str",
    "AttributeBaseAgility": "base_agi",
    "AttributeBaseIntelligence": "base_int",
    "AttributeStrengthGain": "str_gain",
    "AttributeAgilityGain": "agi_gain",
    "AttributeIntelligenceGain": "int_gain",
    "AttackRange": "attack_range",
    "AttackRate": "bat",
    "MovementSpeed": "move_speed",
    "MovementTurnRate": "turn_rate",
    "AttackAnimationPoint": "attack_point",
    "ProjectileSpeed": "proj_speed",
    "VisionDaytimeRange": "day_vision",
    "VisionNighttimeRange": "night_vision",
}


class VpkError(Exception):
    pass


def _cstr(buf: bytes, pos: int) -> Tuple[str, int]:
    end = buf.index(b"\x00", pos)
    return buf[pos:end].decode("utf-8", errors="replace"), end + 1


# ---------------------------------------------------------------------------
# Pure-Python VPK v2 reader
# ---------------------------------------------------------------------------


class VpkArchive:
    """Minimal read-only VPK (version 1/2) directory inspector.

    For multipart VPKs (pak01_dir.vpk) file contents live in pak01_NNN.vpk
    archives referenced by archive_index; archive_index 0x7fff means the data
    is embedded in the directory VPK after the tree (used by standalone
    maps/dota.vpk).
    """

    def __init__(
        self,
        path: Path,
        keep_all: bool = False,
        keep_prefixes: Sequence[str] = (),
    ) -> None:
        self.path = Path(path)
        self.keep_all = keep_all
        self.keep_prefixes = tuple(keep_prefixes)
        self.size = self.path.stat().st_size
        self.version = 0
        self.header_size = 0
        self.tree_size = 0
        self.file_data_section_size = 0
        self.archive_md5_size = 0
        self.other_md5_size = 0
        self.signature_size = 0
        self.layout_expected_size = 0
        self.layout_ok = False
        self.tree = b""
        self.archive_md5_bytes = b""
        self.other_md5 = b""
        self.tree_md5_ok: Optional[bool] = None
        self.archive_md5_section_md5_ok: Optional[bool] = None
        self.whole_file_md5_ok: Optional[bool] = None
        self.entries: Dict[str, Tuple[int, int, int, bytes, int]] = {}
        self.entries_list: List[Tuple[str, Tuple[int, int, int, bytes, int]]] = []
        self.entry_count = 0
        self.embedded_entry_count = 0
        self.embedded_bounds_ok = True
        self.tree_parse_ok = False
        self.tree_parse_error: Optional[str] = None
        self.archive_max_end: Dict[int, int] = {}
        self.data_base = 0
        self.verified_crc_reads = 0
        self._load()

    def _load(self) -> None:
        with self.path.open("rb") as f:
            head = f.read(12)
            if len(head) < 12:
                raise VpkError(f"{self.path}: truncated VPK header")
            sig, ver = struct.unpack_from("<II", head, 0)
            if sig != VPK_SIGNATURE:
                raise VpkError(
                    f"{self.path}: bad VPK signature 0x{sig:08x} (expected 0x{VPK_SIGNATURE:08x})"
                )
            self.version = int(ver)
            if ver == 2:
                (self.tree_size,) = struct.unpack_from("<I", head, 8)
                rest = f.read(16)
                if len(rest) < 16:
                    raise VpkError(f"{self.path}: truncated VPK v2 header")
                (
                    self.file_data_section_size,
                    self.archive_md5_size,
                    self.other_md5_size,
                    self.signature_size,
                ) = struct.unpack("<IIII", rest)
                self.header_size = 28
            elif ver == 1:
                (self.tree_size,) = struct.unpack_from("<I", head, 8)
                self.file_data_section_size = 0
                self.archive_md5_size = 0
                self.other_md5_size = 0
                self.signature_size = 0
                self.header_size = 12
            else:
                raise VpkError(f"{self.path}: unsupported VPK version {ver}")

            self.layout_expected_size = (
                self.header_size
                + self.tree_size
                + self.file_data_section_size
                + self.archive_md5_size
                + self.other_md5_size
                + self.signature_size
            )
            self.layout_ok = self.layout_expected_size == self.size
            self.data_base = self.header_size + self.tree_size

            f.seek(self.header_size)
            self.tree = f.read(self.tree_size)
            if len(self.tree) != self.tree_size:
                raise VpkError(f"{self.path}: truncated VPK tree")

            f.seek(self.data_base + self.file_data_section_size)
            self.archive_md5_bytes = f.read(self.archive_md5_size)
            if len(self.archive_md5_bytes) != self.archive_md5_size:
                raise VpkError(f"{self.path}: truncated VPK archive MD5 section")
            self.other_md5 = f.read(self.other_md5_size)
            if len(self.other_md5) != self.other_md5_size:
                raise VpkError(f"{self.path}: truncated VPK other-MD5 section")

        if self.version == 2 and len(self.other_md5) >= 32:
            self.tree_md5_ok = (
                hashlib.md5(self.tree).digest() == self.other_md5[0:16]
            )
            self.archive_md5_section_md5_ok = (
                hashlib.md5(self.archive_md5_bytes).digest() == self.other_md5[16:32]
            )
            if len(self.other_md5) >= 48:
                # Whole-file MD5 covers header + tree + data + archive hash
                # section + the first 32 bytes of the OtherMD5 section.
                whole_len = min(
                    self.header_size
                    + self.tree_size
                    + self.file_data_section_size
                    + self.archive_md5_size
                    + 32,
                    self.size,
                )
                h = hashlib.md5()
                with self.path.open("rb") as f:
                    remaining = whole_len
                    while remaining > 0:
                        chunk = f.read(min(1024 * 1024, remaining))
                        if not chunk:
                            break
                        h.update(chunk)
                        remaining -= len(chunk)
                self.whole_file_md5_ok = (
                    remaining == 0 and h.digest() == self.other_md5[32:48]
                )

        self._parse_tree()

    def _parse_tree(self) -> None:
        tree = self.tree
        n = len(tree)
        pos = 0
        keep_all = self.keep_all
        prefixes = self.keep_prefixes
        try:
            while pos < n:
                ext, pos = _cstr(tree, pos)
                if ext == "":
                    break
                while True:
                    path, pos = _cstr(tree, pos)
                    if path == "":
                        break
                    while True:
                        name, pos = _cstr(tree, pos)
                        if name == "":
                            break
                        if pos + 18 > n:
                            raise VpkError("truncated VPK tree entry")
                        crc, preload, arch, offs, length, term = struct.unpack_from(
                            "<IHHIIH", tree, pos
                        )
                        pos += 18
                        if term != 0xFFFF:
                            raise VpkError(f"bad VPK entry terminator 0x{term:04x}")
                        if pos + preload > n:
                            raise VpkError("truncated VPK preload bytes")
                        pre = tree[pos : pos + preload]
                        pos += preload

                        self.entry_count += 1
                        full = f"{path}/{name}.{ext}" if path else f"{name}.{ext}"
                        rec = (int(arch), int(offs), int(length), pre, int(crc))
                        if keep_all or (prefixes and full.startswith(prefixes)):
                            self.entries[full] = rec
                            if keep_all:
                                self.entries_list.append((full, rec))

                        if arch == VPK_EMBEDDED_ARCHIVE:
                            self.embedded_entry_count += 1
                            if self.file_data_section_size > 0:
                                if offs + length > self.file_data_section_size:
                                    self.embedded_bounds_ok = False
                        else:
                            end = offs + length
                            prev = self.archive_max_end.get(arch, 0)
                            if end > prev:
                                self.archive_max_end[int(arch)] = end
            self.tree_parse_ok = pos == n and pos == self.tree_size
            if not self.tree_parse_ok:
                self.tree_parse_error = f"tree parse ended at {pos}/{n} bytes"
        except Exception as exc:  # noqa: BLE001 - report structured parse error
            self.tree_parse_ok = False
            self.tree_parse_error = str(exc)

    def lookup(self, full_path: str) -> Optional[Tuple[int, int, int, bytes, int]]:
        norm = full_path.replace("\\", "/")
        rec = self.entries.get(norm)
        if rec is not None:
            return rec
        low = norm.lower()
        for key, value in self.entries.items():
            if key.lower() == low:
                return value
        return None

    def read_entry(self, full_path: str, verify_crc: bool = True) -> bytes:
        rec = self.lookup(full_path)
        if rec is None:
            raise VpkError(f"{self.path}: entry not found: {full_path}")
        arch, offs, length, pre, crc = rec
        if arch == VPK_EMBEDDED_ARCHIVE:
            with self.path.open("rb") as f:
                f.seek(self.data_base + offs)
                data = f.read(length)
        else:
            archive_path = self.path.parent / f"pak01_{arch:03d}.vpk"
            if not archive_path.is_file():
                raise VpkError(
                    f"{self.path}: archive pak01_{arch:03d}.vpk missing for {full_path}"
                )
            with archive_path.open("rb") as f:
                f.seek(offs)
                data = f.read(length)
        if len(data) != length:
            raise VpkError(
                f"{self.path}: short read for {full_path} ({len(data)}/{length} bytes)"
            )
        content = pre + data
        if verify_crc:
            calc = zlib.crc32(content) & 0xFFFFFFFF
            if calc != crc:
                raise VpkError(
                    f"{self.path}: CRC mismatch for {full_path} "
                    f"(calc 0x{calc:08x}, tree 0x{crc:08x})"
                )
            self.verified_crc_reads += 1
        return content

    def archive_name(self, arch: int) -> str:
        return f"pak01_{arch:03d}.vpk"

    def verify_referenced_archives(self) -> Dict[str, object]:
        missing: List[int] = []
        too_small: List[int] = []
        present = 0
        sibling_files = {p.name for p in self.path.parent.glob("pak01_*.vpk")}
        for arch, max_end in sorted(self.archive_max_end.items()):
            name = self.archive_name(arch)
            if name not in sibling_files:
                missing.append(arch)
                continue
            size = (self.path.parent / name).stat().st_size
            if size < max_end:
                too_small.append(arch)
                continue
            present += 1
        return {
            "referenced": len(self.archive_max_end),
            "present": present,
            "missing": missing,
            "too_small": too_small,
        }

    def verify_all_embedded_crc(self) -> Dict[str, object]:
        ok = 0
        total = 0
        bad: List[str] = []
        if not self.entries_list:
            return {"ok": 0, "total": 0, "bad": []}
        with self.path.open("rb") as f:
            for full, (arch, offs, length, pre, crc) in self.entries_list:
                if arch != VPK_EMBEDDED_ARCHIVE:
                    continue
                total += 1
                f.seek(self.data_base + offs)
                data = f.read(length)
                if len(data) != length:
                    bad.append(full)
                    continue
                calc = zlib.crc32(data, zlib.crc32(pre)) & 0xFFFFFFFF
                if calc == crc:
                    ok += 1
                else:
                    bad.append(full)
        return {"ok": ok, "total": total, "bad": bad[:10]}

    def verify_archive_md5_samples(
        self, archives: Iterable[int], max_per_archive: int = 2
    ) -> Dict[str, object]:
        """Verify sampled VPK v2 per-chunk archive hashes.

        VPK v2 archive-hash records are 28 bytes: ArchiveIndex u16, HashType
        u16 (0 = MD5, 1 = Blake3), Offset u32, Length u32, checksum[16]. Only
        hash_type 0 (MD5) chunks can be verified with the Python standard
        library; Blake3 chunks are structurally range-checked and counted.
        """
        if self.version != 2 or not self.archive_md5_size:
            return {
                "checked": 0,
                "ok": 0,
                "entries": 0,
                "md5_entries": 0,
                "blake3_entries": 0,
                "range_violations": 0,
                "details": [],
            }
        if self.archive_md5_size % 28 != 0:
            return {
                "checked": 0,
                "ok": 0,
                "entries": 0,
                "md5_entries": 0,
                "blake3_entries": 0,
                "range_violations": 1,
                "details": [{"error": "archive_md5_size not divisible by 28"}],
            }
        targets: Set[int] = set()
        for a in archives:
            if a != VPK_EMBEDDED_ARCHIVE:
                targets.add(int(a))
        raw = self.archive_md5_bytes
        by_arch: Dict[int, List[Tuple[int, int, bytes]]] = {}
        md5_archives: List[int] = []
        seen_md5_arch: Set[int] = set()
        entries_count = 0
        md5_entries = 0
        blake3_entries = 0
        range_violations = 0
        archive_sizes: Dict[int, int] = {}
        for i in range(0, len(raw), 28):
            entries_count += 1
            arch_idx, hash_type = struct.unpack_from("<HH", raw, i)
            off, cnt = struct.unpack_from("<II", raw, i + 4)
            digest = raw[i + 12 : i + 28]
            if arch_idx == 0 and hash_type == 0x8000:
                # Legacy quirk: archive 0 + hash type 0x8000 means embedded
                # file data section (0x7fff) hashed with MD5.
                arch_idx, hash_type = VPK_EMBEDDED_ARCHIVE, 0
            if hash_type == 0:
                md5_entries += 1
            elif hash_type == 1:
                blake3_entries += 1
            if arch_idx == VPK_EMBEDDED_ARCHIVE:
                max_size = self.file_data_section_size
            else:
                if arch_idx not in archive_sizes:
                    ap = self.path.parent / self.archive_name(arch_idx)
                    archive_sizes[arch_idx] = ap.stat().st_size if ap.is_file() else -1
                max_size = archive_sizes[arch_idx]
            if max_size < 0 or off + cnt > max_size:
                range_violations += 1
            if hash_type != 0:
                continue
            if arch_idx in targets:
                by_arch.setdefault(arch_idx, []).append((off, cnt, digest))
            if arch_idx != VPK_EMBEDDED_ARCHIVE and arch_idx not in seen_md5_arch:
                seen_md5_arch.add(arch_idx)
                md5_archives.append(arch_idx)
        # If the requested (used) archives only carry Blake3 chunk hashes,
        # include a few archives that do have MD5 entries so the sample still
        # exercises real archive-chunk verification.
        if not by_arch:
            for arch_idx in md5_archives[:8]:
                by_arch[arch_idx] = []
        if by_arch:
            # Populate picks for md5_archives extras on demand.
            for arch_idx in list(by_arch.keys()):
                if by_arch[arch_idx]:
                    continue
                with_md5: List[Tuple[int, int, bytes]] = []
                for i in range(0, len(raw), 28):
                    ai, ht = struct.unpack_from("<HH", raw, i)
                    if ht == 0 and ai == arch_idx:
                        off, cnt = struct.unpack_from("<II", raw, i + 4)
                        with_md5.append((off, cnt, raw[i + 12 : i + 28]))
                with_md5.sort(key=lambda c: c[0])
                picks = with_md5[:1]
                if max_per_archive > 1 and len(with_md5) > 1:
                    picks.append(with_md5[-1])
                by_arch[arch_idx] = picks

        checked = 0
        ok_count = 0
        details: List[Dict[str, object]] = []
        for arch in sorted(by_arch):
            chunks = sorted(by_arch[arch], key=lambda c: c[0])
            picks = chunks[:1]
            if max_per_archive > 1 and len(chunks) > 1:
                picks.append(chunks[-1])
            archive_path = self.path.parent / self.archive_name(arch)
            if not archive_path.is_file():
                for off, cnt, digest in picks:
                    checked += 1
                    details.append(
                        {
                            "archive": arch,
                            "offset": off,
                            "count": cnt,
                            "ok": False,
                            "error": "archive missing",
                        }
                    )
                continue
            with archive_path.open("rb") as f:
                for off, cnt, digest in picks:
                    f.seek(off)
                    data = f.read(cnt)
                    good = len(data) == cnt and hashlib.md5(data).digest() == digest
                    checked += 1
                    if good:
                        ok_count += 1
                    details.append(
                        {"archive": arch, "offset": off, "count": cnt, "ok": good}
                    )
        return {
            "checked": checked,
            "ok": ok_count,
            "entries": entries_count,
            "md5_entries": md5_entries,
            "blake3_entries": blake3_entries,
            "range_violations": range_violations,
            "details": details,
        }


# ---------------------------------------------------------------------------
# Pure-Python KeyValues parser + hero extraction
# ---------------------------------------------------------------------------


_KV_TOKEN_RE = re.compile(
    r"""
    (?P<ws>\s+)
  | (?P<linecomment>//[^\n]*)
  | (?P<blockcomment>/\*.*?\*/)
  | (?P<brace>[{}])
  | (?P<string>"(?:\\.|[^"\\])*")
  | (?P<cond>\[[^\]]*\])
  | (?P<atom>[^\s{}"]+)
    """,
    re.VERBOSE | re.DOTALL,
)


def _unquote(s: str) -> str:
    body = s[1:-1]
    out: List[str] = []
    i = 0
    n = len(body)
    while i < n:
        ch = body[i]
        if ch == "\\" and i + 1 < n:
            nxt = body[i + 1]
            mapping = {"n": "\n", "r": "\r", "t": "\t", "\\": "\\", '"': '"'}
            out.append(mapping.get(nxt, nxt))
            i += 2
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def parse_keyvalues(text: str) -> Dict[str, object]:
    """Parse Valve KeyValues text into nested dicts (pure Python, no deps)."""
    tokens: List[str] = []
    pos = 0
    n = len(text)
    while pos < n:
        m = _KV_TOKEN_RE.match(text, pos)
        if not m:
            pos += 1
            continue
        pos = m.end()
        kind = m.lastgroup
        if kind in ("ws", "linecomment", "blockcomment", "cond"):
            continue
        val = m.group(kind)
        if kind == "brace":
            tokens.append(val)
        elif kind == "string":
            tokens.append(_unquote(val))
        else:
            tokens.append(val)

    idx = 0

    def parse_block(stop_at_brace: bool) -> Dict[str, object]:
        nonlocal idx
        out: Dict[str, object] = {}
        while idx < len(tokens):
            key = tokens[idx]
            idx += 1
            if key == "}":
                return out
            if key == "{":
                # Malformed stray block; skip until its closing brace.
                parse_block(True)
                continue
            if idx < len(tokens) and tokens[idx] == "{":
                idx += 1
                out[key] = parse_block(True)
            else:
                value = tokens[idx] if idx < len(tokens) else ""
                if idx < len(tokens):
                    idx += 1
                out[key] = value
        return out

    return parse_block(False)


def _extract_bases(text: str) -> List[str]:
    return re.findall(r'^[ \t]*#(?:base|include)[ \t]+"([^"]+)"', text, re.M)


def _parse_float(raw: object, field: str, npc: str) -> float:
    try:
        return float(str(raw).strip())
    except (TypeError, ValueError) as exc:
        raise ValueError(f"{npc}: non-numeric {field}={raw!r}") from exc


def parse_npc_heroes_from_vpk(
    vpk: VpkArchive,
) -> Tuple[
    Dict[str, Dict[str, object]],
    Dict[str, object],
    Dict[str, object],
]:
    """Parse scripts/npc/npc_heroes.txt (+ #base includes) from pak01_dir.vpk."""
    base_dir = "scripts/npc"
    visited: Set[str] = set()
    hero_blocks: Dict[str, Dict[str, object]] = {}
    base_block: Dict[str, object] = {}
    files_read: List[str] = []
    archives_used: Set[int] = set()
    bytes_read = 0
    crc_ok = 0

    def resolve(ref: str, current: str) -> str:
        ref = ref.replace("\\", "/")
        if ref.startswith("/"):
            return ref.lstrip("/")
        cur_dir = current.rsplit("/", 1)[0] if "/" in current else ""
        normalized = posixpath_normpath(f"{cur_dir}/{ref}" if cur_dir else ref)
        return normalized

    def process_file(path: str, depth: int = 0) -> None:
        nonlocal base_block, bytes_read, crc_ok
        if path in visited or depth > 8:
            return
        visited.add(path)
        rec = vpk.lookup(path)
        if rec is None:
            raise VpkError(f"required NPC file missing from VPK: {path}")
        data = vpk.read_entry(path, verify_crc=True)
        crc_ok += 1
        bytes_read += len(data)
        files_read.append(path)
        if rec[0] != VPK_EMBEDDED_ARCHIVE:
            archives_used.add(rec[0])
        text = data.decode("latin-1")
        for ref in _extract_bases(text):
            process_file(resolve(ref, path), depth + 1)

        kv = parse_keyvalues(text)
        root = kv.get("DOTAHeroes")
        if not isinstance(root, dict):
            return
        for name, block in root.items():
            if not isinstance(block, dict):
                continue
            if name == "npc_dota_hero_base":
                base_block.update(block)
            else:
                merged = hero_blocks.setdefault(name, {})
                merged.update(block)

    process_file("scripts/npc/npc_heroes.txt")

    stats = {
        "npc_heroes_files": len(files_read),
        "npc_heroes_bytes": bytes_read,
        "npc_heroes_crc_ok": crc_ok,
        "archives_used": sorted(archives_used),
    }
    return hero_blocks, base_block, stats


def posixpath_normpath(path: str) -> str:
    parts: List[str] = []
    for part in path.split("/"):
        if part in ("", "."):
            continue
        if part == "..":
            if parts:
                parts.pop()
            continue
        parts.append(part)
    return "/".join(parts)


def extract_hero_records(
    hero_blocks: Dict[str, Dict[str, object]],
    base_block: Dict[str, object],
) -> Tuple[List[Dict[str, object]], Dict[str, object]]:
    parsed_heroes: List[Dict[str, object]] = []
    skipped: List[str] = []
    all_enabled = 0
    for npc_name in sorted(hero_blocks):
        block = hero_blocks[npc_name]
        merged: Dict[str, object] = dict(base_block)
        merged.update(block)
        enabled_raw = merged.get("Enabled", "0")
        try:
            enabled = int(float(str(enabled_raw).strip())) != 0
        except ValueError:
            enabled = False
        hero_id_raw = merged.get("HeroID")
        if not enabled or hero_id_raw is None:
            skipped.append(npc_name)
            continue
        all_enabled += 1
        if npc_name in NON_ROSTER_HERO_NPCS:
            skipped.append(npc_name)
            continue
        hero_id = int(float(str(hero_id_raw).strip()))
        attr_raw = str(merged.get("AttributePrimary", "")).strip().upper()
        if attr_raw not in PRIMARY_ATTR_MAP:
            raise ValueError(f"{npc_name}: unknown AttributePrimary {attr_raw!r}")
        atk_raw = str(merged.get("AttackCapabilities", "")).strip().upper()
        is_ranged = 1 if "RANGED" in atk_raw else 0
        rec: Dict[str, object] = {
            "hero_id": hero_id,
            "npc_name": npc_name,
            "short_name": (
                npc_name[len("npc_dota_hero_") :]
                if npc_name.startswith("npc_dota_hero_")
                else npc_name
            ),
            "primary_attr": PRIMARY_ATTR_MAP[attr_raw],
            "is_ranged": is_ranged,
        }
        for npc_key, field in NPC_FIELD_KEYS.items():
            if npc_key not in merged:
                raise ValueError(f"{npc_name}: missing numeric field {npc_key!r}")
            rec[field] = _parse_float(merged[npc_key], npc_key, npc_name)
        parsed_heroes.append(rec)
    parsed_heroes.sort(key=lambda r: int(r["hero_id"]))
    ids = [int(r["hero_id"]) for r in parsed_heroes]
    if len(ids) != len(set(ids)):
        raise ValueError("duplicate hero_id values in npc_heroes table")
    meta = {
        "enabled_hero_entries": all_enabled,
        "roster_heroes": len(parsed_heroes),
        "skipped_npcs": skipped,
    }
    return parsed_heroes, meta


# ---------------------------------------------------------------------------
# Client extraction (runs locally or inside the remote SSH helper)
# ---------------------------------------------------------------------------


def _parse_steam_inf(text: str) -> Dict[str, str]:
    out: Dict[str, str] = {}
    for line in text.splitlines():
        line = line.strip()
        if not line or line.startswith("#") or line.startswith("//"):
            continue
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        out[key.strip()] = value.strip()
    return out


def extract_client_data(client_dir: str) -> Dict[str, object]:
    errors: List[str] = []
    root = Path(client_dir)
    if (root / "game" / "dota").is_dir():
        dota_dir = root / "game" / "dota"
    elif (root / "steam.inf").is_file() or (root / "pak01_dir.vpk").is_file():
        dota_dir = root
    else:
        dota_dir = root / "game" / "dota"
        errors.append(f"Dota 2 game/dota directory not found under {client_dir}")

    result: Dict[str, object] = {
        "ok": False,
        "client_dir": str(root),
        "dota_dir": str(dota_dir),
        "steam_inf": None,
        "steam_inf_path": str(dota_dir / "steam.inf"),
        "dota_map_vpk": None,
        "pak01_dir_vpk": None,
        "npc_heroes": None,
        "heroes": [],
        "errors": errors,
    }

    # 1. steam.inf
    steam_path = dota_dir / "steam.inf"
    if steam_path.is_file():
        try:
            result["steam_inf"] = _parse_steam_inf(
                steam_path.read_text(encoding="utf-8", errors="replace")
            )
        except OSError as exc:
            errors.append(f"cannot read {steam_path}: {exc}")
    else:
        errors.append(f"missing steam.inf: {steam_path}")

    # 2a. maps/dota.vpk (standalone embedded VPK)
    map_vpk_path = dota_dir / "maps" / "dota.vpk"
    map_summary: Dict[str, object] = {"path": str(map_vpk_path), "ok": False}
    if not map_vpk_path.is_file():
        map_summary["error"] = "missing"
        errors.append(f"missing maps/dota.vpk: {map_vpk_path}")
    else:
        try:
            mvpk = VpkArchive(map_vpk_path, keep_all=True)
            crc_info = mvpk.verify_all_embedded_crc()
            all_embedded = mvpk.embedded_entry_count == mvpk.entry_count
            ok = bool(
                mvpk.layout_ok
                and mvpk.tree_parse_ok
                and mvpk.tree_md5_ok
                and mvpk.archive_md5_section_md5_ok
                and mvpk.whole_file_md5_ok
                and mvpk.embedded_bounds_ok
                and all_embedded
                and crc_info["total"] > 0
                and crc_info["ok"] == crc_info["total"]
            )
            map_summary = {
                "path": str(map_vpk_path),
                "ok": ok,
                "size": mvpk.size,
                "version": mvpk.version,
                "entries": mvpk.entry_count,
                "file_data_section_size": mvpk.file_data_section_size,
                "layout_ok": mvpk.layout_ok,
                "tree_parse_ok": mvpk.tree_parse_ok,
                "tree_parse_error": mvpk.tree_parse_error,
                "tree_md5_ok": mvpk.tree_md5_ok,
                "archive_md5_section_md5_ok": mvpk.archive_md5_section_md5_ok,
                "whole_file_md5_ok": mvpk.whole_file_md5_ok,
                "embedded_bounds_ok": mvpk.embedded_bounds_ok,
                "all_entries_embedded": all_embedded,
                "embedded_crc_ok": crc_info["ok"],
                "embedded_crc_total": crc_info["total"],
                "embedded_crc_bad": crc_info["bad"],
            }
            if not ok:
                errors.append(f"maps/dota.vpk integrity check failed: {map_vpk_path}")
        except Exception as exc:  # noqa: BLE001
            map_summary["error"] = str(exc)
            errors.append(f"maps/dota.vpk check failed: {exc}")
    result["dota_map_vpk"] = map_summary

    # 2b. pak01_dir.vpk (multipart dir VPK)
    pak_path = dota_dir / "pak01_dir.vpk"
    pak_summary: Dict[str, object] = {"path": str(pak_path), "ok": False}
    if not pak_path.is_file():
        pak_summary["error"] = "missing"
        errors.append(f"missing pak01_dir.vpk: {pak_path}")
    else:
        try:
            pvpk = VpkArchive(
                pak_path, keep_all=False, keep_prefixes=("scripts/npc/",)
            )
            arch_info = pvpk.verify_referenced_archives()
            hero_parse_error: Optional[str] = None
            hero_blocks: Dict[str, Dict[str, object]] = {}
            base_block: Dict[str, object] = {}
            npc_stats: Dict[str, object] = {}
            try:
                hero_blocks, base_block, npc_stats = parse_npc_heroes_from_vpk(pvpk)
            except Exception as exc:  # noqa: BLE001
                hero_parse_error = str(exc)
                errors.append(f"npc_heroes parse failed: {exc}")

            archives_for_sample = list(npc_stats.get("archives_used", []))[:8]
            if not archives_for_sample and 0 in pvpk.archive_max_end:
                archives_for_sample = [0]
            sample_info = pvpk.verify_archive_md5_samples(
                archives_for_sample, max_per_archive=2
            )
            required_crc_ok = int(npc_stats.get("npc_heroes_crc_ok", 0))
            required_files = int(npc_stats.get("npc_heroes_files", 0))
            sample_ok = bool(
                sample_info["checked"] > 0
                and sample_info["ok"] == sample_info["checked"]
                and sample_info["range_violations"] == 0
            )
            ok = bool(
                pvpk.layout_ok
                and pvpk.tree_parse_ok
                and pvpk.tree_md5_ok
                and pvpk.archive_md5_section_md5_ok
                and pvpk.whole_file_md5_ok
                and not arch_info["missing"]
                and not arch_info["too_small"]
                and hero_parse_error is None
                and required_files > 0
                and required_crc_ok == required_files
                and sample_ok
            )
            pak_summary = {
                "path": str(pak_path),
                "ok": ok,
                "size": pvpk.size,
                "version": pvpk.version,
                "entries": pvpk.entry_count,
                "layout_ok": pvpk.layout_ok,
                "tree_parse_ok": pvpk.tree_parse_ok,
                "tree_parse_error": pvpk.tree_parse_error,
                "tree_md5_ok": pvpk.tree_md5_ok,
                "archive_md5_section_md5_ok": pvpk.archive_md5_section_md5_ok,
                "whole_file_md5_ok": pvpk.whole_file_md5_ok,
                "archives_referenced": arch_info["referenced"],
                "archives_present": arch_info["present"],
                "archives_missing": arch_info["missing"],
                "archives_too_small": arch_info["too_small"],
                "required_npc_files": required_files,
                "required_npc_crc_ok": required_crc_ok,
                "required_npc_bytes": npc_stats.get("npc_heroes_bytes", 0),
                "archive_hash_entries": sample_info["entries"],
                "archive_hash_md5_entries": sample_info["md5_entries"],
                "archive_hash_blake3_entries": sample_info["blake3_entries"],
                "archive_hash_range_violations": sample_info["range_violations"],
                "sample_archive_chunks_checked": sample_info["checked"],
                "sample_archive_chunks_ok": sample_info["ok"],
                "sample_archive_chunk_details": sample_info["details"],
            }
            if not ok:
                errors.append(f"pak01_dir.vpk integrity check failed: {pak_path}")

            if hero_parse_error is None and hero_blocks:
                try:
                    records, hero_meta = extract_hero_records(hero_blocks, base_block)
                    result["heroes"] = records
                    result["npc_heroes"] = {
                        "parsed": True,
                        "hero_blocks": len(hero_blocks),
                        **npc_stats,
                        **hero_meta,
                    }
                except Exception as exc:  # noqa: BLE001
                    hero_parse_error = str(exc)
                    errors.append(f"hero extraction failed: {exc}")
                    result["npc_heroes"] = {
                        "parsed": False,
                        "error": hero_parse_error,
                    }
            else:
                result["npc_heroes"] = {
                    "parsed": False,
                    "error": hero_parse_error or "no hero blocks found",
                }
        except Exception as exc:  # noqa: BLE001
            pak_summary["error"] = str(exc)
            errors.append(f"pak01_dir.vpk check failed: {exc}")
            result["npc_heroes"] = {"parsed": False, "error": str(exc)}
    result["pak01_dir_vpk"] = pak_summary

    result["ok"] = len(errors) == 0
    return result


# ---------------------------------------------------------------------------
# Header parser + cross-check
# ---------------------------------------------------------------------------


def parse_heroes_header(path: Path) -> Tuple[str, List[Dict[str, object]]]:
    text = path.read_text(encoding="utf-8")
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    patch_m = re.search(r'#define\s+D2_HEROES_742_PATCH\s+"([^"]+)"', text)
    patch = patch_m.group(1) if patch_m else "unknown"
    count_m = re.search(r"#define\s+D2_ALL_HEROES_742_COUNT\s+(\d+)", text)
    expected_count = int(count_m.group(1)) if count_m else -1
    start = text.find("D2_ALL_HEROES_742[D2_ALL_HEROES_742_COUNT] = {")
    if start < 0:
        start = text.find("D2_ALL_HEROES_742[")
    if start < 0:
        raise ValueError(f"cannot locate D2_ALL_HEROES_742 array in {path}")
    body_start = text.find("{", start)
    # Walk braces to find the matching closing brace of the outer array.
    depth = 0
    end = -1
    for i in range(body_start, len(text)):
        ch = text[i]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                end = i
                break
    if end < 0:
        raise ValueError(f"unterminated D2_ALL_HEROES_742 array in {path}")
    body = text[body_start + 1 : end]

    entries: List[Dict[str, object]] = []
    entry_re = re.compile(
        r'\{\s*(\d+)\s*,\s*"([^"]+)"\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*\{[^}]*\}\s*,([^}]*)\}',
        re.S,
    )
    for m in entry_re.finditer(body):
        hero_id = int(m.group(1))
        short_name = m.group(2)
        attr = int(m.group(3))
        ranged = int(m.group(4))
        nums_raw = [x.strip() for x in m.group(5).split(",") if x.strip()]
        nums: List[float] = []
        for token in nums_raw:
            token = token.rstrip("fF")
            nums.append(float(token))
        if len(nums) != len(HERO_NUMERIC_FIELDS):
            raise ValueError(
                f"{short_name} ({hero_id}): expected {len(HERO_NUMERIC_FIELDS)} numeric "
                f"fields, got {len(nums)}"
            )
        rec: Dict[str, object] = {
            "hero_id": hero_id,
            "short_name": short_name,
            "primary_attr": attr,
            "is_ranged": ranged,
        }
        for field, value in zip(HERO_NUMERIC_FIELDS, nums):
            rec[field] = value
        entries.append(rec)
    entries.sort(key=lambda r: int(r["hero_id"]))
    if expected_count >= 0 and len(entries) != expected_count:
        raise ValueError(
            f"{path}: parsed {len(entries)} entries but header declares {expected_count}"
        )
    return patch, entries


def _values_match(header_val: float, client_val: float) -> bool:
    return abs(header_val - client_val) <= 1e-4 + 1e-6 * abs(header_val)


def cross_check_heroes(
    header_heroes: List[Dict[str, object]],
    client_heroes: List[Dict[str, object]],
) -> Dict[str, object]:
    header_by_id = {int(r["hero_id"]): r for r in header_heroes}
    client_by_id = {int(r["hero_id"]): r for r in client_heroes}
    only_header = sorted(set(header_by_id) - set(client_by_id))
    only_client = sorted(set(client_by_id) - set(header_by_id))

    exact_matches = 0
    semantic_matches = 0
    melee_proj_heroes: List[str] = []
    mismatches: List[Dict[str, object]] = []
    field_mismatch_counts: Dict[str, int] = {}

    for hero_id in sorted(header_by_id):
        h = header_by_id[hero_id]
        c = client_by_id.get(hero_id)
        if c is None:
            mismatches.append(
                {
                    "hero_id": hero_id,
                    "short_name": h["short_name"],
                    "missing_in_client": True,
                    "diffs": [],
                }
            )
            continue
        diffs: List[Dict[str, object]] = []
        melee_proj_only = True
        for field in ("short_name", "primary_attr", "is_ranged"):
            if h[field] != c[field]:
                diffs.append(
                    {
                        "field": field,
                        "header": h[field],
                        "client": c[field],
                    }
                )
                field_mismatch_counts[field] = field_mismatch_counts.get(field, 0) + 1
                melee_proj_only = False

        is_melee = int(h["is_ranged"]) == 0 and int(c["is_ranged"]) == 0
        melee_proj_hit = False
        for field in HERO_NUMERIC_FIELDS:
            hv = float(h[field])
            cv = float(c[field])
            if not _values_match(hv, cv):
                diffs.append({"field": field, "header": hv, "client": cv})
                field_mismatch_counts[field] = field_mismatch_counts.get(field, 0) + 1
                if field == "proj_speed" and is_melee:
                    melee_proj_hit = True
                else:
                    melee_proj_only = False

        if not diffs:
            exact_matches += 1
            semantic_matches += 1
        else:
            if melee_proj_only and melee_proj_hit:
                semantic_matches += 1
                melee_proj_heroes.append(str(h["short_name"]))
                # Keep only in the melee-proj bucket, not the base-stat mismatch list.
            else:
                mismatches.append(
                    {
                        "hero_id": hero_id,
                        "short_name": h["short_name"],
                        "missing_in_client": False,
                        "diffs": diffs,
                    }
                )

    # Heroes present in client roster but missing from header are mismatches too.
    for hero_id in only_client:
        c = client_by_id[hero_id]
        mismatches.append(
            {
                "hero_id": hero_id,
                "short_name": c["short_name"],
                "missing_in_header": True,
                "diffs": [],
            }
        )

    total = len(header_heroes)
    base_mismatch_field_count = 0
    for item in mismatches:
        if item.get("missing_in_client") or item.get("missing_in_header"):
            continue
        hid = int(item["hero_id"])
        h = header_by_id.get(hid)
        c = client_by_id.get(hid)
        is_melee = (
            h is not None
            and c is not None
            and int(h["is_ranged"]) == 0
            and int(c["is_ranged"]) == 0
        )
        for d in item["diffs"]:
            if d["field"] == "proj_speed" and is_melee:
                continue
            base_mismatch_field_count += 1
    return {
        "header_count": total,
        "client_roster_count": len(client_heroes),
        "roster_ids_match": len(only_header) == 0 and len(only_client) == 0,
        "only_header_ids": only_header,
        "only_client_ids": only_client,
        "exact_matches": exact_matches,
        "semantic_matches": semantic_matches,
        "melee_proj_speed_only_heroes": melee_proj_heroes,
        "base_stat_mismatch_heroes": len(mismatches),
        "base_stat_mismatch_fields": base_mismatch_field_count,
        "field_mismatch_counts": field_mismatch_counts,
        "mismatches": mismatches,
    }


# ---------------------------------------------------------------------------
# Local / SSH orchestration
# ---------------------------------------------------------------------------


def fetch_client_data_ssh(
    ssh_target: str, client_dir: str, timeout_s: int = 120
) -> Dict[str, object]:
    if SCRIPT_PATH is None:
        raise RuntimeError("remote helper requires the script to be a local file")
    script_text = SCRIPT_PATH.read_text(encoding="utf-8")
    remote_cmd = (
        f"python3 - --extract-json --client-dir {shlex.quote(client_dir)}"
    )
    cmd = [
        "ssh",
        "-o",
        "BatchMode=yes",
        "-o",
        "ConnectTimeout=20",
        ssh_target,
        remote_cmd,
    ]
    try:
        proc = subprocess.run(
            cmd,
            input=script_text,
            text=True,
            capture_output=True,
            timeout=timeout_s,
            check=False,
        )
    except FileNotFoundError as exc:
        raise RuntimeError("ssh client not found in PATH") from exc
    except subprocess.TimeoutExpired as exc:
        raise RuntimeError(f"SSH extraction timed out after {timeout_s}s") from exc
    if proc.returncode != 0:
        raise RuntimeError(
            f"remote extraction failed on {ssh_target} (exit {proc.returncode}):\n"
            f"{proc.stderr.strip()}"
        )
    try:
        return json.loads(proc.stdout)
    except json.JSONDecodeError as exc:
        raise RuntimeError(
            f"invalid JSON from remote helper: {exc}\nstdout={proc.stdout[:500]!r}\n"
            f"stderr={proc.stderr[:500]!r}"
        ) from exc


# ---------------------------------------------------------------------------
# Verification report
# ---------------------------------------------------------------------------


def print_verify_report(
    data: Dict[str, object],
    header_path: Path,
    target_label: str,
) -> Tuple[int, Dict[str, object]]:
    ok = bool(data.get("ok"))
    errors = list(data.get("errors", []))
    steam = data.get("steam_inf") or {}
    print("=== OVH live oracle: steam.inf + VPK + 7.42 hero table verification ===")
    print(f"Target: {target_label}")

    print("\n[steam.inf]")
    if steam:
        print(
            "  Client build: ClientVersion={cv}  ServerVersion={sv}  "
            "SourceRevision={sr}".format(
                cv=steam.get("ClientVersion", "?"),
                sv=steam.get("ServerVersion", "?"),
                sr=steam.get("SourceRevision", "?"),
            )
        )
        print(
            "  Version date: {vd} {vt}".format(
                vd=steam.get("VersionDate", "?"), vt=steam.get("VersionTime", "?")
            )
        )
        print(
            "  Product: ProductName={pn}  appID={appid}".format(
                pn=steam.get("ProductName", "?"), appid=steam.get("appID", "?")
            )
        )
    else:
        print("  MISSING / unreadable")

    map_info = data.get("dota_map_vpk") or {}
    print("\n[maps/dota.vpk]")
    if map_info.get("size") is not None:
        status = "OK" if map_info.get("ok") else "FAIL"
        print(
            f"  {status}: size={map_info.get('size')} B, VPK v{map_info.get('version')}, "
            f"entries={map_info.get('entries')}"
        )
        print(
            "  layout={lo} tree_parse={tp} tree_md5={tm} archive_md5_section_md5={am} "
            "whole_file_md5={wf} embedded_bounds={eb} embedded_crc={ec}/{et}".format(
                lo=map_info.get("layout_ok"),
                tp=map_info.get("tree_parse_ok"),
                tm=map_info.get("tree_md5_ok"),
                am=map_info.get("archive_md5_section_md5_ok"),
                wf=map_info.get("whole_file_md5_ok"),
                eb=map_info.get("embedded_bounds_ok"),
                ec=map_info.get("embedded_crc_ok"),
                et=map_info.get("embedded_crc_total"),
            )
        )
    else:
        print(f"  MISSING / invalid: {map_info.get('error', 'unknown')}")

    pak_info = data.get("pak01_dir_vpk") or {}
    print("\n[pak01_dir.vpk]")
    if pak_info.get("size") is not None:
        status = "OK" if pak_info.get("ok") else "FAIL"
        print(
            f"  {status}: size={pak_info.get('size')} B, VPK v{pak_info.get('version')}, "
            f"entries={pak_info.get('entries')}"
        )
        print(
            "  layout={lo} tree_parse={tp} tree_md5={tm} archive_md5_section_md5={am} "
            "whole_file_md5={wf}".format(
                lo=pak_info.get("layout_ok"),
                tp=pak_info.get("tree_parse_ok"),
                tm=pak_info.get("tree_md5_ok"),
                am=pak_info.get("archive_md5_section_md5_ok"),
                wf=pak_info.get("whole_file_md5_ok"),
            )
        )
        print(
            "  archives present={ap}/{ar}  required NPC files CRC={rc}/{rf} "
            "({rb} bytes)  sampled MD5 archive chunks={sc}/{st} "
            "(hash records: {he} total, {hm} MD5-typed, {hb} Blake3-typed; "
            "range violations={rv})".format(
                ap=pak_info.get("archives_present"),
                ar=pak_info.get("archives_referenced"),
                rc=pak_info.get("required_npc_crc_ok"),
                rf=pak_info.get("required_npc_files"),
                rb=pak_info.get("required_npc_bytes"),
                sc=pak_info.get("sample_archive_chunks_ok"),
                st=pak_info.get("sample_archive_chunks_checked"),
                he=pak_info.get("archive_hash_entries"),
                hm=pak_info.get("archive_hash_md5_entries"),
                hb=pak_info.get("archive_hash_blake3_entries"),
                rv=pak_info.get("archive_hash_range_violations"),
            )
        )
    else:
        print(f"  MISSING / invalid: {pak_info.get('error', 'unknown')}")

    npc_info = data.get("npc_heroes") or {}
    print("\n[scripts/npc/npc_heroes.txt from VPK]")
    if npc_info.get("parsed"):
        print(
            "  parsed hero blocks={hb}, enabled entries={ee}, roster heroes={rh} "
            "(excluded: {sk})".format(
                hb=npc_info.get("hero_blocks"),
                ee=npc_info.get("enabled_hero_entries"),
                rh=npc_info.get("roster_heroes"),
                sk=", ".join(npc_info.get("skipped_npcs", [])) or "none",
            )
        )
        print(
            "  NPC files read={nf} ({nb} bytes), CRC verified={nc}".format(
                nf=npc_info.get("npc_heroes_files"),
                nb=npc_info.get("npc_heroes_bytes"),
                nc=npc_info.get("npc_heroes_crc_ok"),
            )
        )
    else:
        print(f"  FAIL: {npc_info.get('error', 'unknown')}")

    client_heroes = data.get("heroes") or []
    header_heroes: List[Dict[str, object]] = []
    header_patch = "?"
    header_error: Optional[str] = None
    if header_path.is_file():
        try:
            header_patch, header_heroes = parse_heroes_header(header_path)
        except Exception as exc:  # noqa: BLE001
            header_error = str(exc)
    else:
        header_error = f"missing header: {header_path}"

    comparison: Dict[str, object] = {}
    parity_ok = False
    print(f"\n[cross-check vs {header_path}]")
    if header_error is not None:
        print(f"  FAIL: {header_error}")
        errors.append(header_error)
    else:
        print(
            f"  header patch={header_patch}, heroes={len(header_heroes)}, "
            f"numeric fields/hero={len(HERO_NUMERIC_FIELDS)}"
        )
        if client_heroes:
            comparison = cross_check_heroes(header_heroes, client_heroes)
            total = int(comparison["header_count"])
            exact = int(comparison["exact_matches"])
            semantic = int(comparison["semantic_matches"])
            print(f"  roster ids match: {comparison['roster_ids_match']}")
            print(f"  VPK hero match: {exact}/{total} exact, {semantic}/{total} semantic")
            print(
                "  field mismatches: {fc}".format(
                    fc=comparison["field_mismatch_counts"] or "none"
                )
            )
            melee_only = comparison["melee_proj_speed_only_heroes"]
            if melee_only:
                print(
                    f"  melee projectile_speed convention only ({len(melee_only)} heroes; "
                    "header stores 0 while client base inherits 900; melee has no projectile): "
                    + ", ".join(str(x) for x in melee_only)
                )
            mismatches = comparison["mismatches"]
            if mismatches:
                print(
                    f"  base-stat mismatches: {len(mismatches)} heroes, "
                    f"{comparison['base_stat_mismatch_fields']} field diffs"
                )
                for item in mismatches:
                    if item.get("missing_in_client"):
                        print(f"    {item['short_name']} ({item['hero_id']}): missing in client")
                        continue
                    if item.get("missing_in_header"):
                        print(f"    {item['short_name']} ({item['hero_id']}): missing in header")
                        continue
                    parts: List[str] = []
                    for d in item["diffs"]:
                        hv = d["header"]
                        cv = d["client"]
                        if isinstance(hv, float) or isinstance(cv, float):
                            parts.append(
                                f"{d['field']}: header={float(hv):g} client={float(cv):g}"
                            )
                        else:
                            parts.append(f"{d['field']}: header={hv} client={cv}")
                    print(f"    {item['short_name']} ({item['hero_id']}): " + " | ".join(parts))
            else:
                print("  no base-stat mismatches")
            parity_ok = bool(
                comparison["roster_ids_match"]
                and exact == len(header_heroes)
                and semantic == len(header_heroes)
                and len(client_heroes) == len(header_heroes)
            )
        else:
            print("  FAIL: no hero records extracted from client")

    print("\n[summary]")
    print(
        "  integrity: {state}; exact VPK match: {exact}/{total}; "
        "semantic VPK match: {semantic}/{total}".format(
            state="PASS" if ok else "FAIL",
            exact=comparison.get("exact_matches", 0),
            semantic=comparison.get("semantic_matches", 0),
            total=comparison.get("header_count", len(header_heroes) or 0),
        )
    )
    if errors:
        print("  errors:")
        for e in errors:
            print(f"    - {e}")

    exit_code = 0 if (ok and not header_error and client_heroes) else 1
    summary = {
        "ok": ok,
        "errors": errors,
        "steam_inf": steam,
        "comparison": comparison,
        "parity_ok": parity_ok,
        "exit_code": exit_code,
    }
    return exit_code, summary


# ---------------------------------------------------------------------------
# Lua Hero Demo scene probe
# ---------------------------------------------------------------------------


LUA_PROBE = r'''--[[
  simlab_dota2c_probe.lua - clean-room live Dota 2 scene probe for dota2.c
  Generated by: python3 src/tools/ovh_live_oracle.py --emit-lua-probe PATH

  Collects numeric live-client facts for Stage 3 verification scenes:
    map        terrain coordinates, ground height, walkability, tree proximity
    highground diagonal ground-height steps (low ground vs high ground)
    turn_rate  hero yaw delta per 0.03 s tick while turning
    tower      tower positions, HP, armor, attack range, attack damage
    roshan     Roshan position, HP, armor, magic resist, attack damage

  Every fact is printed as one JSON line prefixed with "SIMLAB_DOTA2C ".
  Run the Linux Hero Demo client with:
    cd /srv/dota2-client/game && ./dota.sh -console -condebug -novid \
        +dota_demo_hero -demo_hero_name npc_dota_hero_nevermore
  -condebug writes console output to game/dota/console.log; filter lines
  starting with "SIMLAB_DOTA2C " to reduce to numeric fact JSON offline.

  Optional command-line scene selector:
    -simlab_probe_scene all|map|highground|turn_rate|tower|roshan

  Zero Valve assets: this probe only queries entities and prints numbers.
]]

if SIMLAB_DOTA2C_PROBE then
    return SIMLAB_DOTA2C_PROBE
end

local PROBE = {}
SIMLAB_DOTA2C_PROBE = PROBE

PROBE.prefix = "SIMLAB_DOTA2C "
PROBE.active = false
PROBE.hero = nil
PROBE.turn_ticks = 0
PROBE.turn_max_delta = 0
PROBE.turn_prev_yaw = nil

local function json_escape(s)
    s = tostring(s)
    s = s:gsub("\\", "\\\\")
    s = s:gsub('"', '\\"')
    s = s:gsub("\n", "\\n")
    s = s:gsub("\r", "\\r")
    s = s:gsub("\t", "\\t")
    return s
end

local function is_array(t)
    local n = 0
    for k, _ in pairs(t) do
        if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then
            return false
        end
        if k > n then n = k end
    end
    return n > 0
end

local function to_json(v)
    local tv = type(v)
    if tv == "nil" then
        return "null"
    elseif tv == "boolean" then
        return v and "true" or "false"
    elseif tv == "number" then
        if v ~= v or v == math.huge or v == -math.huge then
            return "null"
        end
        return string.format("%.6f", v)
    elseif tv == "string" then
        return '"' .. json_escape(v) .. '"'
    elseif tv == "table" then
        local out = {}
        if is_array(v) then
            for i = 1, #v do
                out[#out + 1] = to_json(v[i])
            end
            return "[" .. table.concat(out, ",") .. "]"
        end
        local keys = {}
        for k, _ in pairs(v) do
            keys[#keys + 1] = tostring(k)
        end
        table.sort(keys)
        for _, k in ipairs(keys) do
            out[#out + 1] = '"' .. json_escape(k) .. '":' .. to_json(v[k])
        end
        return "{" .. table.concat(out, ",") .. "}"
    end
    return '"' .. json_escape(tostring(v)) .. '"'
end

local function emit(scene, payload)
    payload = payload or {}
    payload.scene = scene
    payload.probe = "simlab_dota2c"
    print(PROBE.prefix .. to_json(payload))
end

local function safe(fn, ...)
    local r = { pcall(fn, ...) }
    if not r[1] then
        return nil
    end
    return unpack(r, 2)
end

local function atan2(y, x)
    if math.atan2 then
        return math.atan2(y, x)
    end
    if x > 0 then
        return math.atan(y / x)
    elseif x < 0 then
        if y >= 0 then
            return math.atan(y / x) + math.pi
        end
        return math.atan(y / x) - math.pi
    elseif y > 0 then
        return math.pi * 0.5
    elseif y < 0 then
        return -math.pi * 0.5
    end
    return 0
end

local function pos_record(v)
    if not v then
        return nil
    end
    return { x = v.x, y = v.y, z = v.z }
end

local function cli_option(name, default)
    if GlobalSys and GlobalSys.CommandLineStr then
        local v = safe(function()
            return GlobalSys:CommandLineStr(name, default)
        end)
        if v and v ~= "" then
            return v
        end
    end
    return default
end

function PROBE:GetHero()
    if self.hero and (not self.hero.IsNull or not self.hero:IsNull()) then
        return self.hero
    end
    local h = nil
    if PlayerResource and PlayerResource.GetSelectedHeroEntity then
        h = safe(function()
            return PlayerResource:GetSelectedHeroEntity(0)
        end)
    end
    if not h and PlayerResource and PlayerResource.GetPlayer then
        local p = safe(function()
            return PlayerResource:GetPlayer(0)
        end)
        if p and p.GetAssignedHero then
            h = safe(function()
                return p:GetAssignedHero()
            end)
        end
    end
    if h then
        self.hero = h
    end
    return h
end

function PROBE:GroundInfo(label, x, y)
    local h = self:GetHero()
    local z = 0
    if GetGroundPosition then
        local gp = safe(function()
            return GetGroundPosition(Vector(x, y, 0), h)
        end)
        if gp then
            z = gp.z
        end
    end
    local traversable = nil
    if GridNav and GridNav.IsTraversable then
        local r = safe(function()
            return GridNav:IsTraversable(Vector(x, y, z))
        end)
        if r ~= nil then
            traversable = r and true or false
        end
    end
    local near_tree = nil
    if GridNav and GridNav.IsNearTree then
        local r = safe(function()
            return GridNav:IsNearTree(Vector(x, y, z))
        end)
        if r ~= nil then
            near_tree = r and true or false
        end
    end
    return {
        point = label,
        x = x,
        y = y,
        z = z,
        traversable = traversable,
        near_tree = near_tree,
    }
end

function PROBE:RunMapScene()
    local h = self:GetHero()
    emit("map_hero", {
        hero = h and safe(function() return h:GetUnitName() end) or nil,
        pos = h and pos_record(safe(function() return h:GetAbsOrigin() end)) or nil,
    })
    local points = {
        { "radiant_fountain", -6600, -6600 },
        { "radiant_mid_t1", -2400, -2400 },
        { "mid_low", -1200, -1200 },
        { "mid_center", 0, 0 },
        { "river_top", -900, 900 },
        { "rune_top", -900, 900 },
        { "dire_mid_t1", 2400, 2400 },
        { "dire_fountain", 6600, 6600 },
        { "highground_radiant", -3000, -3000 },
        { "highground_dire", 3000, 3000 },
    }
    for _, pt in ipairs(points) do
        emit("map_sample", self:GroundInfo(pt[1], pt[2], pt[3]))
    end
end

function PROBE:RunHighgroundScene()
    local pairs_list = {
        { "radiant_ramp", -2400, -2400, -3200, -3200 },
        { "dire_ramp", 2400, 2400, 3200, 3200 },
    }
    for _, p in ipairs(pairs_list) do
        local low = self:GroundInfo(p[1] .. "_low", p[2], p[3])
        local high = self:GroundInfo(p[1] .. "_high", p[4], p[5])
        emit("highground", {
            pair = p[1],
            low = low,
            high = high,
            delta_z = high.z - low.z,
        })
    end
end

function PROBE:RunTowerScene()
    local towers = safe(function()
        return Entities:FindAllByClassname("npc_dota_tower")
    end)
    if not towers or #towers == 0 then
        towers = safe(function()
            return Entities:FindAllByClassname("npc_dota_building")
        end) or {}
    end
    emit("tower_scene", { found = #towers })
    for i, tower in ipairs(towers) do
        if i > 32 then
            break
        end
        emit("tower", {
            index = i,
            name = safe(function() return tower:GetUnitName() end),
            team = safe(function() return tower:GetTeamNumber() end),
            hp = safe(function() return tower:GetHealth() end),
            max_hp = safe(function() return tower:GetMaxHealth() end),
            armor = safe(function() return tower:GetPhysicalArmorValue(false) end),
            attack_range = safe(function() return tower:GetAttackRange() end),
            attack_damage = safe(function() return tower:GetAttackDamage() end),
            alive = safe(function() return tower:IsAlive() end),
            pos = pos_record(safe(function() return tower:GetAbsOrigin() end)),
        })
    end
end

function PROBE:RunRoshanScene()
    local boss = safe(function()
        return Entities:FindByName(nil, "npc_dota_roshan")
    end)
    if not boss then
        local list = safe(function()
            return Entities:FindAllByClassname("npc_dota_roshan")
        end) or {}
        boss = list[1]
    end
    if not boss then
        emit("roshan", { found = false })
        return
    end
    emit("roshan", {
        found = true,
        name = safe(function() return boss:GetUnitName() end),
        team = safe(function() return boss:GetTeamNumber() end),
        hp = safe(function() return boss:GetHealth() end),
        max_hp = safe(function() return boss:GetMaxHealth() end),
        armor = safe(function() return boss:GetPhysicalArmorValue(false) end),
        magic_resist = safe(function() return boss:GetMagicalArmorValue() end),
        attack_damage = safe(function() return boss:GetAttackDamage() end),
        alive = safe(function() return boss:IsAlive() end),
        pos = pos_record(safe(function() return boss:GetAbsOrigin() end)),
    })
end

function PROBE:StartTurnRateScene()
    local h = self:GetHero()
    if not h then
        emit("turn_rate", { error = "no_hero" })
        emit("done", { requested_scene = "turn_rate" })
        return
    end
    local origin = h:GetAbsOrigin()
    local target = Vector(origin.x + 900, origin.y, origin.z)
    local moved = safe(function()
        h:MoveToPosition(target)
        return true
    end)
    if not moved then
        safe(function()
            ExecuteOrderFromTable({
                UnitIndex = h:entindex(),
                OrderType = DOTA_UNIT_ORDER_MOVE_TO_POSITION,
                Position = target,
                Queue = false,
            })
        end)
    end
    self.turn_ticks = 0
    self.turn_max_delta = 0
    self.turn_prev_yaw = nil
    local fwd = safe(function()
        return h:GetForwardVector()
    end)
    if fwd then
        self.turn_prev_yaw = atan2(fwd.y, fwd.x)
    end

    if GameRules and GameRules.GetGameModeEntity then
        local gm = GameRules:GetGameModeEntity()
        safe(function()
            gm:SetContextThink("SimLabDota2CProbeTurn", function()
                return PROBE:TurnRateThink()
            end, 0.03)
        end)
    end
end

function PROBE:TurnRateThink()
    local h = self:GetHero()
    if not h then
        return nil
    end
    local fwd = safe(function()
        return h:GetForwardVector()
    end)
    if not fwd then
        return nil
    end
    local yaw = atan2(fwd.y, fwd.x)
    if self.turn_prev_yaw then
        local d = yaw - self.turn_prev_yaw
        while d > math.pi do
            d = d - 2 * math.pi
        end
        while d < -math.pi do
            d = d + 2 * math.pi
        end
        local ad = math.abs(d)
        if ad > self.turn_max_delta then
            self.turn_max_delta = ad
        end
    end
    self.turn_prev_yaw = yaw
    self.turn_ticks = self.turn_ticks + 1
    if self.turn_ticks >= 20 then
        emit("turn_rate", {
            hero = safe(function() return h:GetUnitName() end),
            ticks = self.turn_ticks,
            tick_dt = 0.03,
            max_delta_rad_per_003 = self.turn_max_delta,
            final_yaw = yaw,
            origin = pos_record(h:GetAbsOrigin()),
        })
        emit("done", { requested_scene = "turn_rate" })
        return nil
    end
    return 0.03
end

function PROBE:Start()
    if self.active then
        return
    end
    self.active = true
    self.scene = cli_option("-simlab_probe_scene", "all")
    emit("start", { requested_scene = self.scene })
    if self.scene == "all" or self.scene == "map" then
        self:RunMapScene()
    end
    if self.scene == "all" or self.scene == "highground" then
        self:RunHighgroundScene()
    end
    if self.scene == "all" or self.scene == "tower" then
        self:RunTowerScene()
    end
    if self.scene == "all" or self.scene == "roshan" then
        self:RunRoshanScene()
    end
    if self.scene == "all" or self.scene == "turn_rate" then
        self:StartTurnRateScene()
    else
        emit("done", { requested_scene = self.scene })
    end
end

function PROBE:MaybeStart()
    if self.active then
        return nil
    end
    local state = safe(function()
        return GameRules:GetGameState()
    end)
    if state == nil or state == DOTA_GAMERULES_STATE_GAME_IN_RUNNING then
        self:Start()
        return nil
    end
    return 0.25
end

local function install_boot()
    if GameRules and GameRules.GetGameModeEntity then
        local gm = GameRules:GetGameModeEntity()
        safe(function()
            gm:SetContextThink("SimLabDota2CProbeBoot", function()
                return PROBE:MaybeStart()
            end, 0.5)
        end)
    end
end

install_boot()

function Activate()
    install_boot()
    return PROBE
end

return PROBE
'''


def emit_lua_probe(path: Path) -> None:
    path = path.expanduser()
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(LUA_PROBE, encoding="utf-8")
    print(
        f"Wrote clean Linux Hero Demo Lua probe: {path} "
        f"({len(LUA_PROBE.encode('utf-8'))} bytes)\n"
        "Run with: ./dota.sh -console -condebug -novid +dota_demo_hero "
        "-demo_hero_name npc_dota_hero_nevermore\n"
        "Optional: -simlab_probe_scene all|map|highground|turn_rate|tower|roshan"
    )


# ---------------------------------------------------------------------------
# CLI
# ---------------------------------------------------------------------------


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(
        description=(
            "Clean-room OVH Dota 2 Linux client oracle: verify steam.inf + VPK "
            "integrity, extract 7.42 numeric hero base stats and cross-check "
            "include/dota2_heroes_742.h, or emit a Hero Demo Lua scene probe."
        )
    )
    p.add_argument(
        "--verify-vpk",
        action="store_true",
        help="verify steam.inf, maps/dota.vpk, pak01_dir.vpk and 127-hero stats vs header",
    )
    p.add_argument(
        "--emit-lua-probe",
        metavar="PATH",
        help="write simlab_dota2c_probe.lua to PATH",
    )
    p.add_argument(
        "--ssh",
        metavar="USER@HOST",
        default=None,
        help=(
            "run extraction remotely over SSH (e.g. root@137.74.95.221); "
            f"default target when omitted is local access only"
        ),
    )
    p.add_argument(
        "--client-dir",
        default=DEFAULT_CLIENT_DIR,
        help=f"Dota 2 client root (default: {DEFAULT_CLIENT_DIR})",
    )
    p.add_argument(
        "--header",
        default=None,
        help="path to dota2_heroes_742.h (default: include/dota2_heroes_742.h)",
    )
    p.add_argument(
        "--strict",
        action="store_true",
        help="exit non-zero unless VPK hero table matches all 127 header heroes exactly",
    )
    # Internal mode used when piped over SSH stdin.
    p.add_argument("--extract-json", action="store_true", help=argparse.SUPPRESS)
    return p


def default_header_path() -> Path:
    if SCRIPT_PATH is not None:
        return SCRIPT_PATH.parent.parent.parent / "include" / "dota2_heroes_742.h"
    return REPO_ROOT / "include" / "dota2_heroes_742.h"


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)

    if args.extract_json:
        result = extract_client_data(args.client_dir)
        sys.stdout.write(json.dumps(result, separators=(",", ":"), allow_nan=False))
        sys.stdout.write("\n")
        # Exit 0 whenever structured JSON was produced; integrity status is in
        # the payload so the local side can render the full report.
        return 0

    if not args.verify_vpk and not args.emit_lua_probe:
        parser.print_help()
        return 2

    exit_code = 0

    if args.verify_vpk:
        target_label = (
            f"{args.ssh}:{args.client_dir}" if args.ssh else args.client_dir
        )
        try:
            if args.ssh:
                data = fetch_client_data_ssh(args.ssh, args.client_dir)
            else:
                data = extract_client_data(args.client_dir)
        except Exception as exc:  # noqa: BLE001
            print(f"ERROR: {exc}", file=sys.stderr)
            return 1
        header_path = (
            Path(args.header).expanduser()
            if args.header
            else default_header_path()
        )
        rc, summary = print_verify_report(data, header_path, target_label)
        exit_code = max(exit_code, rc)
        if args.strict and summary.get("comparison"):
            comp = summary["comparison"]
            if not (
                comp.get("semantic_matches") == comp.get("header_count")
                and comp.get("exact_matches") == comp.get("header_count")
            ):
                print(
                    "STRICT: VPK hero table does not match header 127/127 exactly",
                    file=sys.stderr,
                )
                exit_code = 1

    if args.emit_lua_probe:
        emit_lua_probe(Path(args.emit_lua_probe))

    return exit_code


if __name__ == "__main__":
    raise SystemExit(main())
