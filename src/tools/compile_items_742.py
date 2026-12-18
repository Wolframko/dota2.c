#!/usr/bin/env python3
"""Compile numeric 7.42 item data. Only internal identifiers and numbers are emitted."""
import argparse
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LEGACY = ROOT / "src/sim/items/item_registry_ext.cuh"
RENAMES = dict(boots_of_travel="travel_boots", euls_scepter="cyclone", pipe_of_insight="pipe",
               ghost_scepter="ghost", blink_dagger="blink", shadow_blade="invis_sword",
               manta_style="manta", linkens_sphere="sphere", gleipnir="gungir", battle_fury="bfury",
               daedalus="greater_crit", eye_of_skadi="skadi", heart_of_tarrasque="heart",
               assault_cuirass="assault", scythe_of_vyse="sheepstick", orchid_malevolence="orchid",
               refresher_orb="refresher")
ALIASES = dict(RENAMES, bkb="black_king_bar", salve="flask", mango="enchanted_mango",
               iron_branch="branches", band_of_elvenskin="boots_of_elves", robe_of_the_magi="robe",
               healing_lotus="famango", great_healing_lotus="great_famango",
               greater_healing_lotus="greater_famango", smoke="smoke_of_deceit")
FLAGS = ("SECRET_SHOP CONSUMABLE NEUTRAL_ARTIFACT NEUTRAL_ENCHANT HAS_ACTIVE TOGGLEABLE "
         "CHARGES DISASSEMBLABLE DISJOINTABLE NO_BUY").split()
# These properties aren't exported by the abilities dump.
SPLIT = set(("arcane_boots echo_sabre vanguard sange_and_yasha kaya_and_sange yasha_and_kaya "
             "pers mask_of_madness radiance dragon_lance harpoon").split())
DISJOINTABLE = {"nullifier", "ethereal_blade", "rod_of_atos", "blood_grenade", "crippling_crossbow", "brick"}
STATS = ("str agi int_ hp mp hp_regen mp_regen armor mr dmg as ms_flat ms_pct evasion lifesteal "
         "spell_amp cast_range_bonus spell_lifesteal primary_stat primary_stat_universal "
         "attack_range night_vision knockback_resist manacost_reduction health_restoration "
         "bat_reduce intelligence_pct base_attack_damage status_resistance bonus_gpm debuff_amp "
         "bonus_potency hp_pct hp_regen_pct magic_damage incoming_damage cooldown_reduction "
         "mp_pct cast_speed vision_reduce mana_reduction_pct").split()
TOKENS = dict(zip(("str agi int health mana hp_regen mana_regen armor %spell_resist damage attack "
                   "move_speed %move_speed %evasion %lifesteal spell_amp cast_range %spell_lifesteal "
                   "primary_attribute attack_range").split(), STATS[:19] + ["attack_range"]))
ENCHANT = dict(bonus_damage="dmg", attack_speed="as", bonus_night_vision="night_vision",
               mana="mp", max_health="hp_pct", max_health_regen="hp_regen_pct", max_mana="mp_pct")


def value(item, key, level):
    values = item["vals"].get(key, [0])
    if isinstance(values, dict):
        values = values["v"]
    return values[min(level, len(values)) - 1]


def stats(name, item, level):
    result = dict.fromkeys(STATS, 0)
    tokens = item.get("tokens", {})
    for key, token in tokens.items():
        if token == "all":
            for attr in ("str", "agi", "int_"):
                result[attr] += value(item, key, level)
        elif token in TOKENS:
            result[TOKENS[token]] += value(item, key, level)
    if item.get("enchant"):
        # A repeated enhancement can have a different level at every tier.
        for key in item["vals"]:
            if key in tokens and tokens[key] in TOKENS:
                continue
            field = ENCHANT.get(key, key)
            if field in result:
                result[field] = value(item, key, level)
        result["hp_regen"] -= value(item, "hp_regen_reduce", level)
    result["spell_amp"] = value(item, "spell_amp", level)
    if name == "possessed_mask":
        result["lifesteal"] = value(item, "lifesteal", level)
    if name == "helm_of_the_hivemind":
        result["cast_range_bonus"] = value(item, "bonus_cast_range", level)
    if "bonus_movement_speed_ranged" in item["vals"]:
        result["ms_flat"] = value(item, "bonus_movement_speed_ranged", level)
    if "movement_speed_percent_bonus" in item["vals"]:
        result["ms_pct"] = value(item, "movement_speed_percent_bonus", level)
    for field, key in (("ms_flat", "bonus_movement_speed_melee"), ("attack_range", "bonus_attack_range_melee")):
        if field == "attack_range" and "base_attack_range_melee" in item["vals"]:
            key = "base_attack_range_melee"
        result[field + "_melee"] = value(item, key, level) if key in item["vals"] else result[field]
    return result


def array(values, count):
    if len(values) > count:
        raise ValueError(values)
    return "{" + ", ".join(map(str, values + [0] * (count - len(values)))) + "}"


def num(x):
    if not isinstance(x, (int, float)):
        raise ValueError(x)
    return str(x) if isinstance(x, int) else f"{x}f"


def generate(data):
    items = {k[5:]: v for k, v in data["abilities"].items() if v.get("item") == 1}
    legacy = {int(i): RENAMES.get(k.lower(), k.lower()) for k, i in
              re.findall(r"D2_ITEM_EXT_(\w+)\s*=\s*(\d+)", LEGACY.read_text())}
    names = [legacy[i] for i in range(1, 67)]
    ordinary = {k for k, v in items.items() if not any(v.get(f) for f in
                ("recipe", "obsolete", "artifact", "enchant")) and not k.startswith("recipe_")}
    if not set(names) <= ordinary:
        raise ValueError(set(names) - ordinary)
    names += sorted(ordinary - set(names), key=lambda k: (bool(items[k].get("noBuy")), items[k]["id"], k))
    purchasable = sum(not items[k].get("noBuy") for k in names)
    entries = [(k, k, 0, 0, items[k].get("baseLevel", 1)) for k in names]
    artifacts, enchants = [], []
    for tier in range(1, 5):
        t = data["neutral"]["tiers"][str(tier)]
        m, s = map(int, t["start"].split(":"))
        start = 60 * m + s
        for key in t["artifacts"]:
            artifacts.append((key[5:], key[5:], tier, start, 1))
        for key, meta in t["enchants"].items():
            enchants.append((f"{key[5:]}_t{tier}", key[5:], tier, start, meta["level"]))
    entries += artifacts + enchants
    ids = {entry[0]: i for i, entry in enumerate(entries, 1)}
    if len(ids) != len(entries) or any(not re.fullmatch("[a-z0-9_]+", k) for k in ids):
        raise ValueError("duplicate or invalid item identifier")
    lines = ['''/* Generated by compile_items_742.py */
#ifndef DOTA2_ITEMS_742_H
#define DOTA2_ITEMS_742_H
#include <stdint.h>
#ifndef DOTA_HD
#ifdef __CUDACC__
#define DOTA_HD __host__ __device__ static inline
#else
#define DOTA_HD static inline
#endif
#endif
#ifndef D2_DEFINE_CONST_TABLE
#ifdef __CUDACC__
#define D2_DEFINE_CONST_TABLE(type, name, dims, ...) \\
    static const type name##_HOST dims = __VA_ARGS__; \\
    __device__ static const type name##_DEV dims = __VA_ARGS__;
#else
#define D2_DEFINE_CONST_TABLE(type, name, dims, ...) \\
    static const type name##_HOST dims = __VA_ARGS__;
#endif
#endif

enum D2Item742Id {
    D2_ITEM742_NONE = 0,''']
    lines += [f"    D2_ITEM742_{k.upper()} = {i}," for k, i in ids.items()]
    lines += [f"    D2_ITEM742_{k.upper()} = {ids[v]}," for k, v in ALIASES.items()]
    lines += [f"    D2_NUM_SHOP_ITEMS_742 = {purchasable},",
              f"    D2_NUM_NEUTRAL_ARTIFACTS_742 = {len(artifacts)},",
              f"    D2_NUM_NEUTRAL_ENCHANTS_742 = {len(enchants)},",
              f"    D2_NUM_ITEMS_742 = {1 + len(entries)}", "};\n", "enum D2Item742Flag {"]
    lines += [f"    D2_ITEM742_{k} = {1 << i}," for i, k in enumerate(FLAGS)]
    fields = "\n".join("    float " + ", ".join(STATS[i:i+6]) + ";" for i in range(0, len(STATS), 6))
    lines += ["};\n", "typedef struct {", fields, "} D2ItemStatTotals742;\n", """typedef struct {
    int32_t id, dota_id, cost, recipe_cost;
    uint16_t flags, min_time_sec;
    uint8_t neutral_tier, comp_count;
    uint16_t comps[4], alt_comps[2][3];
    uint16_t max_charges, initial_charges;
    float cd, mana_cost, cast_range;""", fields, """    float ms_flat_melee, attack_range_melee;
} D2ItemSpec742;

D2_DEFINE_CONST_TABLE(D2ItemSpec742, D2_ITEMS_742, [D2_NUM_ITEMS_742], {"""]
    zeros = [0]*8 + [array([], 4), "{{0,0,0},{0,0,0}}"] + [0]*(7+len(STATS))
    lines.append("    {" + ", ".join(map(str, zeros)) + "},")
    auto, recipes = [], 0
    for label, k, tier, start, level in entries:
        item = items[k]
        parts, fee = [], item.get("recipeCost", 0)
        for comp in item.get("comps", []):
            if comp.startswith("item_recipe_"):
                fee += items[comp[5:]]["cost"]
            else:
                parts.append(comp[5:])
        if parts:
            recipes += 1
            if not fee:
                if len(parts) < 2:
                    raise ValueError(f"automatic recipe must reduce slot count: {k}")
                auto.append(ids[label])
            if not item.get("noBuy") and fee + sum(items[p]["cost"] for p in parts) != item["cost"]:
                raise ValueError(f"inconsistent cost: {k}")
        alts = item.get("compAlts", []) if k == "power_treads" else []
        alt_ids = [array([ids[c[5:]] for c in alt], 3) for alt in alts]
        alt_ids += [array([], 3)] * (2 - len(alt_ids))
        initial = item.get("charges", value(item, "charges_tooltip", level))
        maximum = max(initial, value(item, "max_charges", level), value(item, "AbilityCharges", level))
        behavior = set(item["behavior"])
        quality = item.get("quality", "")
        bits = [quality == "secret_shop", "consumable" in quality or k == "bottle",
                item.get("artifact"), item.get("enchant"),
                behavior & {"POINT", "UNIT_TARGET", "NO_TARGET", "TOGGLE"},
                "TOGGLE" in behavior or k == "power_treads", maximum, k in SPLIT,
                k in DISJOINTABLE, item.get("noBuy") or tier]
        mask = sum(1 << i for i, enabled in enumerate(bits) if enabled)
        row = [ids[label], item["id"], item["cost"], fee, mask, start, tier, len(parts),
               array([ids[p] for p in parts], 4), "{" + ", ".join(alt_ids) + "}", maximum, initial]
        row.extend(num(value(item, x, level)) for x in ("AbilityCooldown", "AbilityManaCost", "AbilityCastRange"))
        row.extend(map(num, stats(k, item, level).values()))
        lines.append("    {" + ", ".join(map(str, row)) + "},")
    lines += ["})\n", f"enum {{ D2_NUM_AUTO_RECIPES_742 = {len(auto)} }};",
              "D2_DEFINE_CONST_TABLE(uint16_t, D2_AUTO_RECIPES_742, [D2_NUM_AUTO_RECIPES_742], "
              + array(auto, len(auto)) + ")", """
DOTA_HD const D2ItemSpec742 *d2_item742_spec(int id) {
    if (id < 0 || id >= D2_NUM_ITEMS_742) id = 0;
#ifdef __CUDA_ARCH__
    return &D2_ITEMS_742_DEV[id];
#else
    return &D2_ITEMS_742_HOST[id];
#endif
}

DOTA_HD int d2_item742_from_ext_id(int id) { return id > 0 && id <= 66 ? id : 0; }
DOTA_HD int d2_item742_to_ext_id(int id) { return d2_item742_from_ext_id(id); }

DOTA_HD void d2_item742_add_stats(const D2ItemSpec742 *s, int melee, D2ItemStatTotals742 *out) {"""]
    for field in STATS:
        expr = f"s->{field}"
        if field in ("ms_flat", "attack_range"):
            expr = f"melee ? {expr}_melee : {expr}"
        lines.append(f"    out->{field} += {expr};")
    lines += ["}", "#endif", ""]
    print(f"{len(entries)} items: {purchasable} shop, {len(names)-purchasable} non-shop, "
          f"{len(artifacts)} artifacts, {len(enchants)} tiered enchants; {recipes} recipes ({len(auto)} free)")
    return "\n".join(lines)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gamedata", type=Path, default="/home/ubuntu/dota2-sandbox/data/gamedata.json")
    parser.add_argument("--out", type=Path, default=ROOT / "include/dota2_items_742.h")
    args = parser.parse_args()
    args.out.write_text(generate(json.loads(args.gamedata.read_text())))
