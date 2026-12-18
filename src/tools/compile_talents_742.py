#!/usr/bin/env python3
"""Compile numeric Patch 7.42 hero, talent, upgrade and summon data."""

import argparse
import json
import math
import re
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GAMEDATA = Path("/home/ubuntu/dota2-sandbox/data/gamedata.json")

STAT_KINDS = {
    "agility": "AGILITY", "all_stats": "ALL_STATS", "armor": "ARMOR",
    "attack_base_damage": "BASE_DAMAGE", "attack_damage": "DAMAGE",
    "attack_range": "ATTACK_RANGE", "attack_speed": "ATTACK_SPEED",
    "cast_range": "CAST_RANGE", "cleave": "CLEAVE", "evasion": "EVASION",
    "hp": "HP", "hp_regen": "HP_REGEN", "intelligence": "INTELLIGENCE",
    "lifesteal": "LIFESTEAL", "magic_resistance": "MAGIC_RESISTANCE",
    "mana_reduction": "MANA_REDUCTION", "movement_speed": "MOVE_SPEED",
    "mp": "MP", "mp_regen": "MP_REGEN", "night_vision": "NIGHT_VISION",
    "spell_aoe": "SPELL_AOE", "spell_lifesteal": "SPELL_LIFESTEAL",
    "strength": "STRENGTH",
}
DIRECT_TALENTS = {
    "special_bonus_unique_beastmaster_5": ("HERO_AND_SUMMON_MOVE_SPEED", "bonus_ms"),
    "special_bonus_unique_beastmaster_6": ("HERO_AND_SUMMON_HP", "bonus_hp"),
    "special_bonus_unique_faceless_void_4": ("BACKTRACK", "dodge_chance_pct"),
}
# These boolean talents are implemented by ability scripts, with no numeric KV link.
SCRIPTED_TALENTS = {
    "special_bonus_unique_bounty_hunter_8": ("bounty_hunter_track", "shared_vision"),
    "special_bonus_unique_shadow_shaman_7": ("shadow_shaman_voodoo", "break"),
    "special_bonus_unique_tiny_5": ("tiny_toss", "no_target"),
    "special_bonus_unique_undying_3": ("undying_tombstone", "on_death"),
}

# Representative base (first-rank where applicable) unit templates.
SUMMONS = (
    ("TREANT", "npc_dota_furion_treant"),
    ("EIDOLON", "npc_dota_eidolon"),
    ("LYCAN_WOLF", "npc_dota_lycan_wolf1"),
    ("SPIDERLING", "npc_dota_broodmother_spiderling"),
    ("WARLOCK_GOLEM", "npc_dota_warlock_golem"),
    ("VISAGE_FAMILIAR", "npc_dota_visage_familiar1"),
    ("BEASTMASTER_BOAR", "npc_dota_beastmaster_boar"),
    ("BEASTMASTER_HAWK", "npc_dota_beastmaster_hawk"),
    ("SERPENT_WARD", "npc_dota_shadow_shaman_ward_1"),
    ("PLAGUE_WARD", "npc_dota_venomancer_plague_ward"),
    ("UNDYING_ZOMBIE", "npc_dota_unit_undying_zombie"),
    ("SPIRIT_BEAR", "npc_dota_lone_druid_bear1"),
    ("FORGED_SPIRIT", "npc_dota_invoker_forged_spirit"),
    ("DEATH_WARD", "npc_dota_witch_doctor_death_ward"),
    ("HEALING_WARD", "npc_dota_juggernaut_healing_ward"),
    ("TOMBSTONE", "npc_dota_unit_tombstone1"),
)


def float_c(value):
    value = float(value)
    if not math.isfinite(value):
        raise ValueError(f"non-finite number: {value}")
    return f"{value!r}f"


def values(entry):
    return entry["v"] if isinstance(entry, dict) else entry


def ranks(numbers):
    if not 1 <= len(numbers) <= 4:
        raise ValueError(f"expected one to four ranks: {numbers}")
    return "{ " + ", ".join(float_c(numbers[min(i, len(numbers) - 1)]) for i in range(4)) + " }"


def field_id(field):
    result = 2166136261
    for byte in field.encode("ascii"):
        result = ((result ^ byte) * 16777619) & 0xffffffff
    return result


def table(lines, type_name, name, rows):
    lines.append(f"D2_DEFINE_CONST_TABLE({type_name}, {name}, [{len(rows)}], {{")
    lines.extend(f"    {row}," for row in rows)
    lines.extend(("});", "", f"DOTA_HD const {type_name} *{name.lower()}_table(void) {{",
                  "#if defined(__CUDA_ARCH__)", f"    return {name}_DEV;",
                  "#else", f"    return {name}_HOST;", "#endif", "}", ""))


def compile_data(data):
    heroes = sorted(((key, hero) for key, hero in data["heroes"].items() if hero["enabled"]),
                    key=lambda pair: pair[1]["id"])
    if len(heroes) != 127 or len({h["id"] for _, h in heroes}) != len(heroes):
        raise ValueError("expected 127 enabled heroes with distinct IDs")

    abilities = data["abilities"]
    owned = defaultdict(dict)
    for name, ability in abilities.items():
        owned[ability.get("hero")][name] = ability

    fields = {}
    modifiers, grants, hero_rows, unit_rows = [], [], [], []

    def add_modifier(ability, field, modifier):
        op, percent, numbers = modifier
        op_kind = {"+": "ADD", "=": "SET", "x": "MULTIPLY"}[op]
        if percent and op != "=":
            op_kind = "PERCENT"
        key = field_id(field) if field else 0
        if field and (key == 0 or fields.setdefault(key, field) != field):
            raise ValueError(f"field ID collision: {field}")
        modifiers.append(f"{{ {key}u, {ability['id']}, D2_VALUE_{op_kind}_742, {ranks(numbers)} }}")

    for hero_name, hero in heroes:
        slots = {name: index for index, name in enumerate(hero["abilities"])}
        hero_abilities = dict(owned[hero_name])
        hero_abilities.update((name, abilities[name]) for name in slots)
        links = defaultdict(list)
        for name, ability in hero_abilities.items():
            for field, entry in ability["vals"].items():
                if isinstance(entry, dict):
                    for talent, mod in entry.get("t", {}).items():
                        links[talent].append((name, field, mod))

        talent_rows = []
        if len(hero["talents"]) != 8 or len(set(hero["talents"])) != 8:
            raise ValueError(f"{hero_name}: expected eight distinct talents")
        # The source lists each tier in right, left order.
        for name in hero["talents"]:
            talent = abilities[name]
            start = len(modifiers)
            target_slot = -1
            stat_match = re.fullmatch(r"special_bonus_(.+)_\d+", name)
            stat = STAT_KINDS.get(stat_match[1]) if stat_match else None
            if stat:
                kind, value = stat, values(talent["vals"]["value"])[0]
            elif name in DIRECT_TALENTS:
                kind, field = DIRECT_TALENTS[name]
                value = values(talent["vals"][field])[0]
            else:
                linked = links[name]
                if not linked:
                    ability_name, field = SCRIPTED_TALENTS[name]
                    linked = [(ability_name, field, ("=", 0, [1]))]
                primary_fields = re.findall(r"\{s:bonus_([^}]+)\}", talent.get("dname", ""))
                linked.sort(key=lambda row: (
                    primary_fields.index(row[1]) if row[1] in primary_fields else len(primary_fields),
                    slots.get(row[0], 127),
                ))
                primary, _, mod = linked[0]
                target_slot = slots.get(primary, -1)
                kind, value = "ABILITY", mod[2][0]
                for ability_name, field, modifier in linked:
                    add_modifier(abilities[ability_name], field, modifier)
            talent_rows.append(f"{{ {float_c(value)}, {start}, D2_TALENT_{kind}_742, "
                               f"{target_slot}, {len(modifiers) - start} }}")

        upgrades = []
        for suffix in ("c", "h"):
            first_effect, first_grant = len(modifiers), len(grants)
            candidates = []
            for name, ability in hero_abilities.items():
                if ability.get("hasS" + suffix):
                    add_modifier(ability, None, ("=", 0, [1]))
                for field, entry in ability["vals"].items():
                    if isinstance(entry, dict) and "s" + suffix in entry:
                        add_modifier(ability, field, entry["s" + suffix])
                if ability.get("byS" + suffix):
                    candidates.append((name, ability))
            candidates.sort(key=lambda row: slots.get(row[0], 127))
            for _, ability in candidates:
                behavior = ability["behavior"]
                castable = int(any(flag in behavior for flag in (
                    "NO_TARGET", "UNIT_TARGET", "POINT", "TOGGLE", "VECTOR_TARGETING",
                )))
                cooldowns = ranks(values(ability["vals"].get("AbilityCooldown", [0])))
                grants.append(f"{{ {ability['id']}, {castable}, {cooldowns} }}")
            upgrades.append((first_effect, len(modifiers) - first_effect,
                             first_grant, len(grants) - first_grant))

        # The simulator's fixed 1200 baseline for Luna includes an allowance for
        # Lunar Blessing. In the dump, the 800 base excludes the level-scaled bonus.
        night = 1200 if hero["id"] == 48 else hero["visNight"]
        flags = ", ".join(str(int(bool(effect_count or grant_count)))
                          for _, effect_count, _, grant_count in upgrades)
        spans = ", ".join("{ " + ", ".join(map(str, span)) + " }" for span in upgrades)
        hero_rows.append(f"{{ {hero['id']}, {hero['visDay']}, {night}, {hero['hull']}, "
                         f"{flags}, {{\n        " + ",\n        ".join(talent_rows)
                         + f"\n    }}, {{ {spans} }} }}")

    for kind, name in SUMMONS:
        unit = data["units"][name]
        attack = unit["atk"] != "none"
        ranged = unit["atk"] == "ranged"
        stats = (unit["hp"], unit["mana"], (unit["dmgMin"] + unit["dmgMax"]) / 2 if attack else 0,
                 unit["armor"], unit["mr"] / 100, unit["ms"], unit["range"], unit["bat"],
                 unit["projSpeed"] if ranged else 0, sum(unit.get("gold", [0, 0])) / 2,
                 unit.get("xp", 0))
        ward = int(kind.endswith("_WARD") or kind == "TOMBSTONE")
        flying = int(kind in ("BEASTMASTER_HAWK", "VISAGE_FAMILIAR"))
        unit_rows.append("{ " + ", ".join(map(float_c, stats)) + ", "
                         + f"{unit['visDay']}, {unit['visNight']}, {unit['hull']}, {ward}, {flying} }}")

    lines = [
        "/* Generated by src/tools/compile_talents_742.py. */",
        "#ifndef DOTA2_TALENTS_742_H", "#define DOTA2_TALENTS_742_H", "",
        '#include "dota2.h"', "",
        "#define D2_HERO_META_742_COUNT 127", "#define D2_TALENTS_PER_HERO_742 8",
        "#define D2_SUMMON_TEMPLATE_742_COUNT 16", "",
        "enum D2TalentKind742 {", "    D2_TALENT_NONE_742 = 0,",
    ]
    for kind in (*STAT_KINDS.values(), *(x[0] for x in DIRECT_TALENTS.values()), "ABILITY", "KIND_COUNT"):
        lines.append(f"    D2_TALENT_{kind}_742,")
    lines.extend(("};", "", "enum D2SummonKind742 {",
                  "    D2_SUMMON_ILLUSION_742 = 0,", "    D2_SUMMON_CLONE_742 = -1,"))
    for idx, (kind, _) in enumerate(SUMMONS, 1):
        lines.append(f"    D2_SUMMON_{kind}_742 = {idx},")
    lines.extend("""};

enum D2ValueOp742 {
    D2_VALUE_ADD_742 = 0, D2_VALUE_SET_742, D2_VALUE_MULTIPLY_742, D2_VALUE_PERCENT_742,
};

typedef struct D2TalentSpec742 {
    float value;
    uint16_t first_modifier;
    uint8_t kind;
    int8_t target_slot; /* zero-based source ability slot, or -1 for an unlisted ability or stat */
    uint8_t modifier_count;
} D2TalentSpec742;

typedef struct D2AbilityModifier742 {
    uint32_t field_id; /* FNV-1a of the KV field, zero for a scripted upgrade flag */
    uint16_t ability_id;
    uint8_t op;
    float value[4];
} D2AbilityModifier742;

typedef struct D2GrantedAbility742 {
    uint16_t ability_id;
    uint8_t castable;
    float cooldown[4];
} D2GrantedAbility742;

typedef struct D2UpgradeSpec742 {
    uint16_t first_modifier, modifier_count;
    uint16_t first_grant, grant_count;
} D2UpgradeSpec742;

typedef struct D2HeroMeta742 {
    uint16_t hero_id, vis_day, vis_night, hull_radius;
    uint8_t has_scepter_ability, has_shard_ability;
    D2TalentSpec742 talents[D2_TALENTS_PER_HERO_742]; /* index = tier * 2 + side */
    D2UpgradeSpec742 upgrades[2]; /* Scepter, Shard */
} D2HeroMeta742;

typedef struct D2SummonTemplate742 {
    float hp, mp, dmg, armor, mr, move_speed, attack_range, bat, proj_speed;
    float bounty_gold, bounty_xp;
    uint16_t vis_day, vis_night, hull_radius;
    uint8_t is_ward_unit, flying;
} D2SummonTemplate742;
""".splitlines())
    if len(modifiers) >= 65536 or len(grants) >= 65536:
        raise ValueError("descriptor offsets exceed uint16_t")
    table(lines, "D2HeroMeta742", "D2_HERO_META_742", hero_rows)
    table(lines, "D2SummonTemplate742", "D2_SUMMON_TEMPLATES_742", unit_rows)
    table(lines, "D2AbilityModifier742", "D2_ABILITY_MODIFIERS_742", modifiers)
    table(lines, "D2GrantedAbility742", "D2_GRANTED_ABILITIES_742", grants)
    lines.extend("""DOTA_HD const D2HeroMeta742 *d2_find_hero_meta_742(int hero_id) {
    const D2HeroMeta742 *heroes = d2_hero_meta_742_table();
    int low = 0, high = D2_HERO_META_742_COUNT;
    while (low < high) {
        int mid = low + (high - low) / 2;
        int id = heroes[mid].hero_id;
        if (id == hero_id) return &heroes[mid];
        if (id < hero_id) low = mid + 1;
        else high = mid;
    }
    return 0;
}

DOTA_HD const D2SummonTemplate742 *d2_summon_template_742(int kind) {
    if (kind < 1 || kind > D2_SUMMON_TEMPLATE_742_COUNT) return 0;
    return &d2_summon_templates_742_table()[kind - 1];
}

DOTA_HD uint32_t d2_ability_field_id_742(const char *field) {
    uint32_t hash = 2166136261u;
    for (; *field; ++field) hash = (hash ^ (uint8_t)*field) * 16777619u;
    return hash;
}

#endif
""".splitlines())
    print(f"{len(heroes)} heroes, {len(heroes) * 8} talents, {len(unit_rows)} summon templates, "
          f"{len(modifiers)} modifier records, {len(grants)} granted ability records")
    return "\n".join(lines) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gamedata", type=Path, default=GAMEDATA)
    parser.add_argument("--output", type=Path, default=ROOT / "include/dota2_talents_742.h")
    args = parser.parse_args()
    data = json.loads(args.gamedata.read_text(encoding="utf-8"))
    args.output.write_text(compile_data(data), encoding="ascii")


if __name__ == "__main__":
    main()
