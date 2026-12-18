#!/usr/bin/env python3
"""Catalog of recorded Dota 2 Patch 7.42 Hero Demo oracle scenes.

Scans ``/home/ubuntu/dota2-sandbox/tools/live/out/scenes`` (override with
``--scenes-dir``), parses every recorded ``*.live.json`` (and the one
``lina_ds.sim.json`` oracle scene) into a normalized :class:`SceneSpec`, and
exposes a CLI audit mode:

    python3 src/tools/scene_catalog.py --audit [--json out.json]
    python3 src/tools/scene_catalog.py --audit --scenes-dir PATH

Stdlib only.  No Valve assets or raw scene payloads are copied into git; this
module only reads the local oracle directory at runtime.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Tuple

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
DEFAULT_SCENES_DIR = Path("/home/ubuntu/dota2-sandbox/tools/live/out/scenes")
HEROES_HEADER = REPO_ROOT / "include" / "dota2_heroes_742.h"

KNOWN_VARIANTS = ("base", "tal", "sc", "sh")
STATUS_KINDS = ("stun", "silence", "root", "slow")


class SceneParseError(ValueError):
    """Raised when a recorded scene file cannot be normalized."""


@dataclass(frozen=True)
class DamageEvent:
    t: float
    by: str
    to: str
    ab: Optional[str]
    dmg_type: int  # 1=physical, 2=magical, 4=pure, 0=unknown/other
    value: float


@dataclass(frozen=True)
class ModifierInterval:
    u: str
    name: str
    ab: Optional[str]
    by: Optional[str]
    debuff: int
    t_start: float
    t_end: float
    dur: float
    max_stacks: int


@dataclass(frozen=True)
class StatusInterval:
    u: str
    kind: str  # stun | silence | root | slow
    t_start: float
    t_end: float
    duration: float
    source: str = "modifier"


@dataclass
class OrderEvent:
    t: float
    u: str
    type: str
    ab: Optional[str] = None
    level: int = 0
    castPoint: float = 0.0
    manaCost: float = 0.0
    cdFull: float = 0.0
    target_u: Optional[str] = None
    ready: int = 1
    mana_before: Optional[float] = None


@dataclass
class SceneSpec:
    scene_id: str
    category: str  # "hero" | "item" | "unit"
    hero_name: Optional[str]
    item_name: Optional[str]
    unit_name: Optional[str]
    variant: str  # "base" | "tal" | "sc" | "sh"
    raw_variant: str
    duration_s: float
    source_file: str
    units: Dict[str, Dict[str, Any]]
    orders: List[OrderEvent]
    expected_damages: List[DamageEvent]
    expected_modifiers: List[ModifierInterval]
    expected_statuses: List[StatusInterval]
    expected_mana_cost: Optional[float]
    expected_cd: Optional[float]
    expected_cast_point: Optional[float]
    expected_hp_final: Dict[str, float]
    hero_id: Optional[int] = None
    source_id: Optional[str] = None

    def to_summary(self) -> Dict[str, Any]:
        return {
            "scene_id": self.scene_id,
            "category": self.category,
            "hero_name": self.hero_name,
            "hero_id": self.hero_id,
            "item_name": self.item_name,
            "unit_name": self.unit_name,
            "variant": self.variant,
            "raw_variant": self.raw_variant,
            "duration_s": self.duration_s,
            "source_file": self.source_file,
            "num_units": len(self.units),
            "num_orders": len(self.orders),
            "num_damages": len(self.expected_damages),
            "num_modifiers": len(self.expected_modifiers),
            "num_statuses": len(self.expected_statuses),
            "expected_mana_cost": self.expected_mana_cost,
            "expected_cd": self.expected_cd,
            "expected_cast_point": self.expected_cast_point,
        }


# ---------------------------------------------------------------------------
# Hero table + status helpers
# ---------------------------------------------------------------------------

def load_hero_names(header_path: Path = HEROES_HEADER) -> Dict[str, int]:
    """Return ``short_name -> hero_id`` for all 127 Patch 7.42 heroes."""
    text = header_path.read_text(encoding="utf-8")
    start = text.find("D2_ALL_HEROES_742[D2_ALL_HEROES_742_COUNT]")
    if start < 0:
        start = text.find("D2_ALL_HEROES_742,")
    if start < 0:
        raise SceneParseError(f"D2_ALL_HEROES_742 table not found in {header_path}")
    body = text[text.find("{", start) + 1:]
    pairs = re.findall(r'\{\s*(\d+),\s*"([^"]+)"', body)
    out = {name: int(hid) for hid, name in pairs}
    if len(out) != 127:
        raise SceneParseError(f"expected 127 heroes in {header_path}, found {len(out)}")
    return out


def classify_status_name(name: str, ab: Optional[str] = None) -> Optional[str]:
    """Map a Dota modifier/ability name onto a tracked status kind."""
    n = (name or "").lower()
    a = (ab or "").lower()
    if "stunned" in n or "stun" in n:
        return "stun"
    if "silence" in n:
        return "silence"
    if "rooted" in n or "root" in n:
        return "root"
    if "slow" in n or "shadowraze_debuff" in n:
        return "slow"
    # A handful of 7.42 modifiers imply slow/root without naming it.
    if any(k in n for k in ("frostbite", "entangle", "nature_s_grasp", "chronosphere", "ice_path")):
        return "root"
    if "withering_mist" in n or "frost_arrows" in n or "crippling_fear" in n:
        return "slow"
    if a and ("slow" in a or "entangle" in a or "ice_path" in a):
        return "slow"
    return None


def _float(v: Any, default: float = 0.0) -> float:
    if isinstance(v, (int, float)):
        return float(v)
    return default


def _int(v: Any, default: int = 0) -> int:
    if isinstance(v, bool):
        return int(v)
    if isinstance(v, (int, float)):
        return int(v)
    return default


# ---------------------------------------------------------------------------
# Scene parsing
# ---------------------------------------------------------------------------

def _scene_stem(path: Path) -> str:
    name = path.name
    if name.endswith(".live.json"):
        return name[:-len(".live.json")]
    if name.endswith(".sim.json"):
        return name[:-len(".sim.json")]
    if name.endswith(".json"):
        return name[:-len(".json")]
    return path.stem


def _parse_variant(stem: str, category: str) -> Tuple[str, str]:
    """Return ``(normalized_variant, raw_variant)``."""
    parts = stem.split(".")
    if category == "hero" and len(parts) > 1 and parts[-1] in KNOWN_VARIANTS:
        # e.g. nevermore_shadowraze1.tal -> name "nevermore_shadowraze1"
        return parts[-1], parts[-1]
    if category == "item" and len(parts) > 1 and parts[-1] in ("attack", "cast"):
        return "base", parts[-1]
    return "base", "base"


def _pair_modifiers(events: List[Dict[str, Any]], duration_s: float) -> List[ModifierInterval]:
    """Pair m+/m-/ms events into normalized modifier intervals."""
    open_by_key: Dict[Tuple[str, str], List[Dict[str, Any]]] = {}
    intervals: List[ModifierInterval] = []

    def _emit(rec: Dict[str, Any], t_end: float) -> None:
        declared_dur = _float(rec.get("dur"), -1.0)
        t_start = _float(rec.get("t"), 0.0)
        intervals.append(ModifierInterval(
            u=str(rec.get("u", "?")),
            name=str(rec.get("name", "")),
            ab=rec.get("ab"),
            by=rec.get("by"),
            debuff=_int(rec.get("debuff"), 0),
            t_start=float(t_start),
            t_end=float(t_end),
            dur=float(declared_dur),
            max_stacks=_int(rec.get("stacks"), 0),
        ))

    for e in events:
        k = e.get("k")
        if k == "m+":
            rec = {
                "u": e.get("u", "?"),
                "name": e.get("name", ""),
                "ab": e.get("ab"),
                "by": e.get("by"),
                "debuff": e.get("debuff", 0),
                "dur": e.get("dur", -1),
                "stacks": e.get("stacks", 0),
                "t": e.get("t", 0.0),
            }
            open_by_key.setdefault((rec["u"], rec["name"]), []).append(rec)
        elif k == "ms":
            key = (e.get("u", "?"), e.get("name", ""))
            stack = open_by_key.get(key)
            if stack:
                rec = stack[-1]
                rec["stacks"] = max(_int(rec.get("stacks"), 0), _int(e.get("stacks"), 0))
        elif k == "m-":
            key = (e.get("u", "?"), e.get("name", ""))
            t_end = _float(e.get("t"), duration_s)
            stack = open_by_key.get(key)
            if stack:
                rec = stack.pop()
                _emit(rec, t_end)
            else:
                rec = {
                    "u": key[0],
                    "name": key[1],
                    "ab": None,
                    "by": None,
                    "debuff": 0,
                    "dur": _float(e.get("life"), max(0.0, t_end)),
                    "stacks": 0,
                    "t": max(0.0, t_end - _float(e.get("life"), 0.0)),
                }
                _emit(rec, t_end)

    for stack in open_by_key.values():
        for rec in stack:
            _emit(rec, duration_s)

    intervals.sort(key=lambda m: (m.t_start, m.u, m.name))
    return intervals


def _extract_statuses(
    events: List[Dict[str, Any]],
    modifiers: List[ModifierInterval],
) -> List[StatusInterval]:
    """Combine modifier-derived and snapshot ``st`` transitions."""
    out: List[StatusInterval] = []
    # 1) Modifier-derived statuses (exact durations + slow detection).
    # Only debuffs count as statuses: caster auras / passive intrinsics carry
    # debuff=0 and are not CC/slow applied to a victim.
    for m in modifiers:
        if m.debuff == 0:
            continue
        kind = classify_status_name(m.name, m.ab)
        if kind is None:
            continue
        dur = m.dur if m.dur > 0.0 else max(0.0, m.t_end - m.t_start)
        if dur <= 0.0:
            continue
        out.append(StatusInterval(
            u=m.u,
            kind=kind,
            t_start=m.t_start,
            t_end=m.t_end,
            duration=dur,
            source="modifier",
        ))

    # 2) Snapshot st transitions catch stun/silence/root modifiers whose
    # clean-room/internal names do not contain the status token.
    active: Dict[Tuple[str, str], float] = {}
    for e in events:
        if e.get("k") != "s":
            continue
        d = e.get("d") or {}
        if "st" not in d:
            continue
        u = str(e.get("u", "?"))
        t = _float(e.get("t"), 0.0)
        tokens = {tok.strip() for tok in str(d.get("st") or "").split(",") if tok.strip()}
        for kind in ("stun", "silence", "root"):
            key = (u, kind)
            if kind in tokens and key not in active:
                active[key] = t
            elif kind not in tokens and key in active:
                t0 = active.pop(key)
                out.append(StatusInterval(
                    u=u,
                    kind=kind,
                    t_start=t0,
                    t_end=t,
                    duration=max(0.0, t - t0),
                    source="snapshot",
                ))
    for (u, kind), t0 in active.items():
        # End at last snapshot time if available, else scene end.
        t_end = max((_float(e.get("t"), 0.0) for e in events if e.get("k") == "h"), default=t0)
        out.append(StatusInterval(
            u=u, kind=kind, t_start=t0, t_end=t_end,
            duration=max(0.0, t_end - t0), source="snapshot",
        ))

    # Deduplicate overlapping intervals of the same (u, kind); prefer modifier
    # entries (carry the declared duration).
    out.sort(key=lambda s: (s.u, s.kind, s.t_start, 0 if s.source == "modifier" else 1))
    merged: List[StatusInterval] = []
    for s in out:
        if merged and merged[-1].u == s.u and merged[-1].kind == s.kind and \
                s.t_start <= merged[-1].t_end + 0.25:
            prev = merged[-1]
            if prev.source == "snapshot" and s.source == "modifier":
                merged[-1] = StatusInterval(
                    u=s.u, kind=s.kind, t_start=min(prev.t_start, s.t_start),
                    t_end=max(prev.t_end, s.t_end), duration=s.duration,
                    source="modifier",
                )
            else:
                merged[-1] = StatusInterval(
                    u=prev.u, kind=prev.kind,
                    t_start=min(prev.t_start, s.t_start),
                    t_end=max(prev.t_end, s.t_end),
                    duration=max(prev.duration, s.duration),
                    source=prev.source if prev.source == "modifier" else s.source,
                )
        else:
            merged.append(s)
    return merged


def parse_scene_file(
    path: Path,
    hero_names: Optional[Dict[str, int]] = None,
) -> SceneSpec:
    """Parse one recorded ``*.live.json`` scene into a :class:`SceneSpec`."""
    if hero_names is None:
        hero_names = load_hero_names()
    try:
        with open(path, "r", encoding="utf-8") as f:
            raw = json.load(f)
    except Exception as exc:  # noqa: BLE001 - surfaced as SceneParseError
        raise SceneParseError(f"{path.name}: invalid JSON: {exc}") from exc
    if not isinstance(raw, dict) or not isinstance(raw.get("ev"), list):
        raise SceneParseError(f"{path.name}: missing event list")

    stem = _scene_stem(path)
    fname = path.name
    duration_s = _float(raw.get("duration"), 0.0)
    events: List[Dict[str, Any]] = raw["ev"]
    header_units = raw.get("units") if isinstance(raw.get("units"), dict) else {}

    # --- Category & hero/item/unit name --------------------------------
    category = "hero"
    hero_name: Optional[str] = None
    hero_id: Optional[int] = None
    item_name: Optional[str] = None
    unit_name: Optional[str] = None
    if fname.startswith("item_"):
        category = "item"
        base = stem[len("item_"):]
        parts = base.split(".")
        if parts and parts[-1] in ("attack", "cast"):
            parts = parts[:-1]
        item_name = ".".join(parts)
    elif fname.startswith("unit."):
        category = "unit"
        base = stem[len("unit."):]
        parts = base.split(".")
        if parts and parts[-1] in KNOWN_VARIANTS:
            parts = parts[:-1]
        unit_name = ".".join(parts)
    else:
        caster_info = header_units.get("c") if isinstance(header_units.get("c"), dict) else {}
        caster_name = str(caster_info.get("name") or "")
        if caster_name.startswith("npc_dota_hero_"):
            candidate = caster_name[len("npc_dota_hero_"):]
            if candidate in hero_names:
                hero_name = candidate
                hero_id = hero_names[candidate]
        if hero_name is None:
            # Fallback: match the longest header hero name against filename.
            for candidate in sorted(hero_names, key=len, reverse=True):
                if stem == candidate or stem.startswith(candidate + "_") or stem.startswith(candidate + "."):
                    hero_name = candidate
                    hero_id = hero_names[candidate]
                    break

    variant, raw_variant = _parse_variant(stem, category)

    # --- Units: initial snapshots from the first ``s`` per role --------
    units: Dict[str, Dict[str, Any]] = {}
    for e in events:
        if e.get("k") != "s":
            continue
        role = str(e.get("u", "?"))
        if role in units:
            continue
        d = e.get("d") or {}
        meta = header_units.get(role) if isinstance(header_units.get(role), dict) else {}
        name = str(meta.get("name") or "")
        units[role] = {
            "x": _float(d.get("x"), 0.0),
            "y": _float(d.get("y"), 0.0),
            "maxHp": _float(d.get("maxHp"), 0.0),
            "maxMana": _float(d.get("maxMana"), 0.0),
            "armor": _float(d.get("armor"), 0.0),
            "mrBase": _float(d.get("mrBase"), 0.0),
            "ms": _float(d.get("ms"), 0.0),
            "range": _float(d.get("range"), 0.0),
            "dmg": _float(d.get("dmg"), 0.0),
            "as": _float(d.get("as"), 0.0),
            "alive": bool(_int(d.get("alive"), 0)),
            "is_dummy": bool("target_dummy" in name or "dummy" in name),
            # Extra context needed by the differential runner.
            "name": name,
            "team": _int(meta.get("team"), 0),
            "level": _int(meta.get("level"), 1),
            "hp": _float(d.get("hp"), _float(d.get("maxHp"), 0.0)),
            "mana": _float(d.get("mana"), _float(d.get("maxMana"), 0.0)),
            "st": str(d.get("st") or ""),
        }
    # Fill initial hp/mana from first ``h`` snapshot if present.
    for e in events:
        if e.get("k") != "h":
            continue
        role = str(e.get("u", "?"))
        if role in units and units[role].get("_h_seen") is None:
            units[role]["hp"] = _float(e.get("hp"), units[role]["hp"])
            units[role]["mana"] = _float(e.get("mana"), units[role]["mana"])
            units[role]["_h_seen"] = True
    for u in units.values():
        u.pop("_h_seen", None)

    # --- Orders ---------------------------------------------------------
    orders: List[OrderEvent] = []
    for e in events:
        if e.get("k") != "order":
            continue
        otype = str(e.get("type", ""))
        target_u = e.get("target")
        if target_u is None and otype == "cast" and "t" in header_units:
            # Live cast recordings omit an explicit target token; in the flat
            # Hero Demo arena the target dummy role is always "t".
            target_u = "t"
        orders.append(OrderEvent(
            t=_float(e.get("t"), 0.0),
            u=str(e.get("u", "c")),
            type=otype,
            ab=e.get("ab"),
            level=_int(e.get("level"), 0),
            castPoint=_float(e.get("castPoint"), 0.0),
            manaCost=_float(e.get("manaCost"), 0.0),
            cdFull=_float(e.get("cdFull"), 0.0),
            target_u=str(target_u) if target_u is not None else None,
            ready=_int(e.get("ready"), 1),
            mana_before=_float(e.get("mana"), 0.0) if "mana" in e else None,
        ))

    # --- Damage events --------------------------------------------------
    damages: List[DamageEvent] = []
    for e in events:
        if e.get("k") != "df":
            continue
        by_str = str(e.get("by", "?"))
        # Valve's batch Hero Demo recorder occasionally leaves Clinkz skeleton
        # archers alive across scene resets into the next hero's scenes
        # (crystal_maiden_brilliance_aura / crystal_nova / crystal_clone).
        if hero_name != "clinkz" and "clinkz_skeleton_archer" in by_str:
            continue
        damages.append(DamageEvent(
            t=_float(e.get("t"), 0.0),
            by=by_str,
            to=str(e.get("to", "?")),
            ab=e.get("ab"),
            dmg_type=_int(e.get("type"), 0),
            value=_float(e.get("v"), 0.0),
        ))

    # --- Modifier intervals + status intervals -------------------------
    modifiers = _pair_modifiers(events, duration_s)
    statuses = _extract_statuses(events, modifiers)

    # --- Primary cast expectations + final HP --------------------------
    cast_orders = [o for o in orders if o.type == "cast"]
    first_cast = cast_orders[0] if cast_orders else None
    expected_mana_cost = first_cast.manaCost if first_cast else None
    expected_cd = first_cast.cdFull if first_cast else None
    expected_cast_point = first_cast.castPoint if first_cast else None

    expected_hp_final: Dict[str, float] = {
        role: float(u["hp"]) for role, u in units.items()
    }
    for e in events:
        if e.get("k") == "h":
            role = str(e.get("u", "?"))
            expected_hp_final[role] = _float(e.get("hp"), expected_hp_final.get(role, 0.0))

    return SceneSpec(
        scene_id=stem,
        category=category,
        hero_name=hero_name,
        item_name=item_name,
        unit_name=unit_name,
        variant=variant,
        raw_variant=raw_variant,
        duration_s=duration_s,
        source_file=fname,
        units=units,
        orders=orders,
        expected_damages=damages,
        expected_modifiers=modifiers,
        expected_statuses=statuses,
        expected_mana_cost=expected_mana_cost,
        expected_cd=expected_cd,
        expected_cast_point=expected_cast_point,
        expected_hp_final=expected_hp_final,
        hero_id=hero_id,
        source_id=raw.get("id"),
    )


def scan_scenes(
    scenes_dir: Path = DEFAULT_SCENES_DIR,
    header_path: Path = HEROES_HEADER,
) -> Tuple[List[SceneSpec], List[Tuple[str, str]]]:
    """Parse every ``*.json`` scene in ``scenes_dir``.

    Returns ``(scenes, errors)`` where errors is a list of ``(file, message)``.
    """
    hero_names = load_hero_names(header_path)
    scenes: List[SceneSpec] = []
    errors: List[Tuple[str, str]] = []
    if not scenes_dir.is_dir():
        return scenes, [(str(scenes_dir), "scenes directory not found")]
    # Live recordings plus any standalone .sim.json oracle scene without a
    # corresponding .live.json recording; every file carries an ``ev`` list.
    live_stems = {
        p.name[:-len(".live.json")]
        for p in scenes_dir.glob("*.live.json")
    }
    files = sorted(
        p for p in scenes_dir.glob("*.json")
        if p.name.endswith(".live.json") or (
            p.name.endswith(".sim.json")
            and p.name[:-len(".sim.json")] not in live_stems
        )
    )
    for path in files:
        try:
            scenes.append(parse_scene_file(path, hero_names))
        except Exception as exc:  # noqa: BLE001 - audit reports all parse errors
            errors.append((path.name, str(exc)))
    return scenes, errors


# ---------------------------------------------------------------------------
# Audit / stats
# ---------------------------------------------------------------------------

def catalog_stats(
    scenes: Iterable[SceneSpec],
    errors: List[Tuple[str, str]],
    scenes_dir: Path = DEFAULT_SCENES_DIR,
) -> Dict[str, Any]:
    scenes = list(scenes)
    by_category = {"hero": 0, "item": 0, "unit": 0}
    hero_variants: Dict[str, Dict[str, int]] = {}
    item_variants: Dict[str, int] = {}
    unique_heroes = set()
    unique_items = set()
    unique_units = set()
    total_orders = 0
    total_cast_orders = 0
    total_attack_orders = 0
    total_damages = 0
    total_modifiers = 0
    total_statuses = 0

    for s in scenes:
        by_category[s.category] = by_category.get(s.category, 0) + 1
        if s.category == "hero":
            if s.hero_name:
                unique_heroes.add(s.hero_name)
                hv = hero_variants.setdefault(
                    s.hero_name, {"base": 0, "tal": 0, "sc": 0, "sh": 0}
                )
                hv[s.variant] = hv.get(s.variant, 0) + 1
        elif s.category == "item":
            if s.item_name:
                unique_items.add(s.item_name)
            item_variants[s.raw_variant] = item_variants.get(s.raw_variant, 0) + 1
        elif s.category == "unit":
            if s.unit_name:
                unique_units.add(s.unit_name)
        total_orders += len(s.orders)
        for o in s.orders:
            if o.type == "cast":
                total_cast_orders += 1
            elif o.type == "attack":
                total_attack_orders += 1
        total_damages += len(s.expected_damages)
        total_modifiers += len(s.expected_modifiers)
        total_statuses += len(s.expected_statuses)

    hero_variant_totals = {"base": 0, "tal": 0, "sc": 0, "sh": 0}
    for counts in hero_variants.values():
        for k in hero_variant_totals:
            hero_variant_totals[k] += counts.get(k, 0)

    return {
        "scenes_dir": str(scenes_dir),
        "total_scenes": len(scenes),
        "parse_errors": len(errors),
        "errors": [{"file": f, "error": e} for f, e in errors],
        "by_category": by_category,
        "hero_scenes": by_category.get("hero", 0),
        "item_scenes": by_category.get("item", 0),
        "unit_scenes": by_category.get("unit", 0),
        "unique_heroes_covered": len(unique_heroes),
        "unique_heroes_total": 127,
        "heroes": sorted(unique_heroes),
        "unique_items_covered": len(unique_items),
        "items": sorted(unique_items),
        "unique_units_covered": len(unique_units),
        "hero_variant_totals": hero_variant_totals,
        "hero_variants": {k: hero_variants[k] for k in sorted(hero_variants)},
        "item_variants": item_variants,
        "total_orders": total_orders,
        "total_cast_orders": total_cast_orders,
        "total_attack_orders": total_attack_orders,
        "total_damage_instances": total_damages,
        "total_modifier_intervals": total_modifiers,
        "total_status_intervals": total_statuses,
    }


def print_audit(stats: Dict[str, Any], scenes_dir: Path) -> None:
    cat = stats["by_category"]
    hv = stats["hero_variant_totals"]
    out = [
        "Scene catalog audit",
        f"  scenes dir: {scenes_dir}",
        f"  total scenes: {stats['total_scenes']} ({stats['parse_errors']} parse errors)",
        f"  categories: hero={cat.get('hero', 0)} item={cat.get('item', 0)} unit={cat.get('unit', 0)}",
        f"  unique heroes covered: {stats['unique_heroes_covered']}/{stats['unique_heroes_total']}",
        f"  unique items covered: {stats['unique_items_covered']}",
        f"  hero variants: base={hv.get('base', 0)} tal={hv.get('tal', 0)} "
        f"sc={hv.get('sc', 0)} sh={hv.get('sh', 0)}",
        f"  orders: {stats['total_orders']} "
        f"(casts={stats['total_cast_orders']} attacks={stats['total_attack_orders']})",
        f"  total damage instances: {stats['total_damage_instances']}",
        f"  total modifier intervals: {stats['total_modifier_intervals']}",
        f"  total status intervals (stun/silence/root/slow): {stats['total_status_intervals']}",
    ]
    sys.stdout.write("\n".join(out) + "\n")


def main(argv: Optional[List[str]] = None) -> int:
    ap = argparse.ArgumentParser(description="Audit recorded 7.42 Hero Demo oracle scenes.")
    ap.add_argument("--scenes-dir", default=str(DEFAULT_SCENES_DIR),
                    help="Directory containing *.live.json scene recordings")
    ap.add_argument("--audit", action="store_true",
                    help="Parse all scenes and print catalog summary")
    ap.add_argument("--json", default=None,
                    help="Write machine-readable catalog audit JSON to this path")
    ap.add_argument("--scene", default=None,
                    help="Dump one normalized SceneSpec as JSON (by scene_id)")
    ap.add_argument("--strict", action="store_true",
                    help="Exit non-zero if any scene fails to parse")
    args = ap.parse_args(argv)

    scenes_dir = Path(args.scenes_dir)
    scenes, errors = scan_scenes(scenes_dir)
    stats = catalog_stats(scenes, errors, scenes_dir)

    if args.scene:
        found = next((s for s in scenes if s.scene_id == args.scene or s.source_id == args.scene), None)
        if found is None:
            sys.stderr.write(f"scene not found: {args.scene}\n")
            return 2
        payload = asdict(found)
        sys.stdout.write(json.dumps(payload, indent=2, ensure_ascii=False) + "\n")
        return 0

    if args.json:
        payload = dict(stats)
        payload["scene_summaries"] = [s.to_summary() for s in scenes]
        out_path = Path(args.json)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    if args.audit or not args.json:
        print_audit(stats, scenes_dir)
        if args.json:
            sys.stdout.write(f"  json: {args.json}\n")

    if args.strict and errors:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
