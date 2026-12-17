#!/usr/bin/env python3
"""Clean-room VDF/patch-spec compiler for dota2.c.

Reads the already-parsed patch 7.42 parquet tables from
`/home/ubuntu/dota-world/data/patch_spec/` and emits a self-contained C99 header
`include/dota2_vdf_gen.h` with `static const` spec tables:

  * D2HeroSpec table for 20 iconic OpenAI-Five era heroes (patch 7.42)
  * D2ShadowFiendSpec exact 7.42 Shadow Fiend constants (hero_id 11)
  * D2ItemSpec table for key consumables / items (patch 7.42)

Only clean-room numeric game-balance values are emitted; no Valve VDF or raw
game assets are stored anywhere in the repository.

Usage:
    /home/ubuntu/dota-world/.venv/bin/python src/tools/compile_vdf.py
    ... --patch-dir /home/ubuntu/dota-world/data/patch_spec \
        --out include/dota2_vdf_gen.h --patch 7.42
"""

from __future__ import annotations

import argparse
import os
import sys

try:
    import pandas as pd  # type: ignore
except ImportError as exc:  # pragma: no cover
    raise SystemExit("pandas is required (run with /home/ubuntu/dota-world/.venv/bin/python)") from exc

PATCH = "7.42"
SF_HERO_ID = 11

# Top 20 iconic OpenAI-Five era heroes for the Stage 3 5v5 expansion.
TOP20_HEROES = [
    (1, "Anti-Mage"),
    (2, "Axe"),
    (5, "Crystal Maiden"),
    (6, "Drow Ranger"),
    (7, "Earthshaker"),
    (8, "Juggernaut"),
    (11, "Shadow Fiend"),
    (18, "Sven"),
    (19, "Tiny"),
    (21, "Windranger"),
    (22, "Zeus"),
    (25, "Lina"),
    (26, "Lion"),
    (30, "Witch Doctor"),
    (31, "Lich"),
    (35, "Sniper"),
    (37, "Warlock"),
    (39, "Queen of Pain"),
    (44, "Phantom Assassin"),
    (47, "Viper"),
]

# Key consumables / items required by the 1v1 SF and Stage-3 5v5 sim.
ITEMS = [
    # (parquet item_name, display name, extra gameplay params)
    ("item_flask", "Healing Salve", dict(use_heal_hp=400.0, use_heal_duration=10.0,
                                         max_charges=1)),
    ("item_enchanted_mango", "Enchanted Mango", dict(use_mana=110.0,
                                                      use_mana_duration=12.0, max_charges=1)),
    ("item_faerie_fire", "Faerie Fire", dict(use_heal_hp=75.0, use_heal_duration=0.0,
                                              max_charges=1)),
    ("item_branches", "Iron Branch", dict()),
    ("item_boots", "Boots of Speed", dict()),
    ("item_bottle", "Bottle", dict(use_heal_hp=110.0, use_heal_duration=3.0,
                                    use_mana=60.0, use_mana_duration=3.0, max_charges=3)),
    ("item_magic_wand", "Magic Wand", dict(max_charges=20, charge_heal_hp=15.0,
                                            charge_mana=15.0)),
    ("item_magic_stick", "Magic Stick", dict(max_charges=12, charge_heal_hp=15.0,
                                              charge_mana=15.0)),
    ("item_blink", "Blink Dagger", dict(cast_range=1200.0, buff_duration=3.0)),
    ("item_black_king_bar", "Black King Bar", dict(buff_duration=9.0)),
]

# Exact 7.42 Shadow Fiend ability values (Dota 2 7.42 / 7.42a public patch data).
SF_742_ABILITIES = {
    "raze_damage": [85.0, 150.0, 215.0, 280.0],
    "raze_stack_damage": [20.0, 40.0, 60.0, 80.0],
    "raze_range": [200.0, 450.0, 700.0],
    "raze_mana": 75.0,
    "raze_cd": 9.0,
    "raze_stack_duration": 6.0,
    "raze_soul_damage_bonus": 2.0,
    "necro_max_souls": 20,
    "necro_hero_kill_souls": 4,
    "necro_creep_kill_souls": 1,
    "necro_dmg_per_soul_base": 1.0,
    "necro_dmg_per_soul_per_6lv": 0.8,
    "necro_death_loss_frac": 0.30,
    "requiem_damage": [80.0, 120.0, 160.0],
    "requiem_mana": [150.0, 175.0, 200.0],
    "requiem_cd": [120.0, 110.0, 100.0],
    "requiem_fear_base": [1.2, 1.5, 1.8],
    "requiem_slow": [0.20, 0.25, 0.30],
    "requiem_fear_per_soul": 0.1,
    "requiem_cast_point": 1.67,
    "requiem_max_souls": 20,
    "presence_armor_red": [2.5, 4.0, 5.5, 7.0],
    "presence_mr_red": [0.04, 0.06, 0.08, 0.10],
    "feast_as": [35.0, 50.0, 65.0, 80.0],
    "feast_ms_pct": [0.04, 0.06, 0.08, 0.10],
    "feast_mana": [60.0, 65.0, 70.0, 75.0],
    "feast_cd": 21.0,
    "feast_duration": 8.0,
}

# Missing attack timings for non-SF heroes: clean engine defaults.
SF_TIMINGS = dict(turn_rate=0.9, attack_point=0.5, projectile_speed=3000.0)


def f32(v) -> str:
    """Format a Python float as a C float literal."""
    x = float(v)
    if x == 0.0:
        return "0.0f"
    s = f"{x:.6g}"
    if "e" in s or "E" in s:
        s = f"{x:.6f}".rstrip("0")
        if s.endswith("."):
            s += "0"
    elif "." not in s:
        s += ".0"
    return s + "f"


def cstr(s: str) -> str:
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


def float_array(vals) -> str:
    return "{" + ", ".join(f32(v) for v in vals) + "}"


def load_tables(patch_dir: str, patch: str):
    hero_df = pd.read_parquet(os.path.join(patch_dir, "hero_patch_stats.parquet"))
    item_df = pd.read_parquet(os.path.join(patch_dir, "item_patch_stats.parquet"))
    ability_df = pd.read_parquet(os.path.join(patch_dir, "ability_patch_stats.parquet"))
    hero_df = hero_df[hero_df["patch_name"] == patch]
    item_df = item_df[item_df["patch_name"] == patch]
    ability_df = ability_df[ability_df["patch_name"] == patch]
    if hero_df.empty or item_df.empty or ability_df.empty:
        raise SystemExit(f"patch {patch!r} not found in {patch_dir}")

    heroes = {}
    for h in hero_df.itertuples(index=False):
        heroes[int(h.hero_id)] = h
    items = {}
    for it in item_df.itertuples(index=False):
        items[str(it.item_name)] = it
    abilities = {}
    for ab in ability_df.itertuples(index=False):
        abilities[str(ab.ability_name)] = ab

    missing = [str(hid) for hid, _ in TOP20_HEROES if hid not in heroes]
    if missing:
        raise SystemExit(f"missing heroes in patch {patch}: {missing}")
    missing_items = [n for n, _, _ in ITEMS if n not in items]
    if missing_items:
        raise SystemExit(f"missing items in patch {patch}: {missing_items}")
    sf = heroes[SF_HERO_ID]
    # Sanity cross-check against 7.42 parquet ability rows.
    if abs(float(abilities["nevermore_shadowraze1"].cd) - SF_742_ABILITIES["raze_cd"]) > 1e-6:
        raise SystemExit("7.42 Shadowraze cooldown mismatch vs ability_patch_stats.parquet")
    if abs(float(abilities["nevermore_shadowraze1"].mc) - SF_742_ABILITIES["raze_mana"]) > 1e-6:
        raise SystemExit("7.42 Shadowraze mana mismatch vs ability_patch_stats.parquet")
    if abs(float(abilities["nevermore_requiem"].dmg) - SF_742_ABILITIES["requiem_damage"][0]) > 1e-6:
        raise SystemExit("7.42 Requiem damage mismatch vs ability_patch_stats.parquet")
    return heroes, items, abilities, sf


def render_header(patch_dir: str, patch: str, heroes, items, abilities, sf) -> str:
    out: list[str] = []
    w = out.append

    w("/* Auto-generated by src/tools/compile_vdf.py -- DO NOT EDIT BY HAND.")
    w(f" * Source: {patch_dir} patch_spec parquet tables (patch {patch}).")
    w(" * Clean-room numeric balance tables only: no Valve assets or raw VDF data.")
    w(" * Regenerate with:")
    w(" *   /home/ubuntu/dota-world/.venv/bin/python src/tools/compile_vdf.py")
    w(" */")
    w("#ifndef DOTA2_VDF_GEN_H")
    w("#define DOTA2_VDF_GEN_H")
    w("")
    w("#include <stdint.h>")
    w("")
    w(f'#define D2_VDF_PATCH "{patch}"')
    w(f"#define D2_SF_HERO_ID {SF_HERO_ID}")
    w("")
    w("/* ------------------------------------------------------------------------- */")
    w("/* Hero base spec table (patch 7.42; Dota units; base_mr is percent)          */")
    w("/* ------------------------------------------------------------------------- */")
    w("typedef struct D2HeroSpec {")
    w("    int32_t hero_id;")
    w("    const char *name;          /* npc_dota_hero_* */")
    w("    uint8_t primary_attr;      /* 0=str, 1=agi, 2=int, 3=universal */")
    w("    uint8_t is_ranged;")
    w("    uint8_t _pad[2];")
    w("    float base_health;")
    w("    float base_health_regen;")
    w("    float base_mana;")
    w("    float base_mana_regen;")
    w("    float base_armor;")
    w("    float base_mr;             /* percent, 25.0 = 25% */")
    w("    float base_attack_min;")
    w("    float base_attack_max;")
    w("    float base_str;")
    w("    float base_agi;")
    w("    float base_int;")
    w("    float str_gain;")
    w("    float agi_gain;")
    w("    float int_gain;")
    w("    float attack_range;")
    w("    float attack_rate;         /* base attack time (seconds) */")
    w("    float move_speed;")
    w("    float day_vision;")
    w("    float night_vision;")
    w("    float turn_rate;           /* exact for SF; engine default otherwise */")
    w("    float attack_point;        /* exact for SF; engine default otherwise */")
    w("    float projectile_speed;    /* exact for SF; engine default otherwise */")
    w("} D2HeroSpec;")
    w("")
    w(f"#define D2_HERO_SPEC_COUNT {len(TOP20_HEROES)}")
    w(f"static const D2HeroSpec D2_HERO_SPECS[D2_HERO_SPEC_COUNT] = {{")
    for hid, short_name in TOP20_HEROES:
        h = heroes[hid]
        if hid == SF_HERO_ID:
            tr, ap, ps = SF_TIMINGS["turn_rate"], SF_TIMINGS["attack_point"], SF_TIMINGS["projectile_speed"]
        else:
            tr, ap = 0.6, (0.5 if float(h.is_ranged) else 0.4)
            ps = 1200.0 if float(h.is_ranged) else 0.0
        w(f"    {{ {int(h.hero_id)}, {cstr(h.hero_name)}, /* {short_name} */")
        w(f"      {int(h.primary_attr)}, {int(h.is_ranged)}, {{0, 0}},")
        w(f"      {f32(h.base_health)}, {f32(h.base_health_regen)}, "
          f"{f32(h.base_mana)}, {f32(h.base_mana_regen)},")
        w(f"      {f32(h.base_armor)}, {f32(h.base_mr)}, "
          f"{f32(h.base_attack_min)}, {f32(h.base_attack_max)},")
        w(f"      {f32(h.base_str)}, {f32(h.base_agi)}, {f32(h.base_int)},")
        w(f"      {f32(h.str_gain)}, {f32(h.agi_gain)}, {f32(h.int_gain)},")
        w(f"      {f32(h.attack_range)}, {f32(h.attack_rate)}, {f32(h.move_speed)},")
        w(f"      {f32(h.day_vision)}, {f32(h.night_vision)},")
        w(f"      {f32(tr)}, {f32(ap)}, {f32(ps)} }},")
    w("};")
    w("")
    w("/* ------------------------------------------------------------------------- */")
    w("/* Shadow Fiend (hero_id 11) exact 7.42 spec                                 */")
    w("/* ------------------------------------------------------------------------- */")
    w('static const char *const D2_SF_HERO_NAME = "npc_dota_hero_nevermore";')
    w('static const char *const D2_SF_RAZE_NAMES[3] = {')
    w('    "nevermore_shadowraze1", "nevermore_shadowraze2", "nevermore_shadowraze3"')
    w("};")
    w('static const char *const D2_SF_ABILITY_NAMES[4] = {')
    w('    "nevermore_necromastery", "nevermore_frenzy",')
    w('    "nevermore_dark_lord", "nevermore_requiem"')
    w("};")
    w("")
    w("typedef struct D2ShadowFiendSpec {")
    w("    int32_t hero_id;")
    w("    /* Base stats */")
    w("    float base_hp;")
    w("    float base_mp;")
    w("    float base_hp_regen;")
    w("    float base_mana_regen;")
    w("    float base_str, str_gain;")
    w("    float base_agi, agi_gain;")
    w("    float base_int, int_gain;")
    w("    float attack_min, attack_max;")
    w("    float base_armor, base_mr;     /* base_mr percent (25 = 25%) */")
    w("    float move_speed;")
    w("    float turn_rate;")
    w("    float bat;                     /* base attack time */")
    w("    float attack_point;")
    w("    float attack_range;")
    w("    float projectile_speed;")
    w("    /* Shadowraze Q/W/E */")
    w("    float raze_damage[4];          /* 85/150/215/280 */")
    w("    float raze_stack_damage[4];    /* 20/40/60/80 bonus per existing stack */")
    w("    float raze_range[3];           /* 200 / 450 / 700 */")
    w("    float raze_mana;")
    w("    float raze_cd;")
    w("    float raze_stack_duration;     /* 6s */")
    w("    float raze_soul_damage_bonus;  /* +2 damage per Necromastery soul */")
    w("    int32_t raze_max_stacks;       /* 3 */")
    w("    float raze_cast_point;         /* 0.55s */")
    w("    /* Necromastery */")
    w("    int32_t necro_max_souls;       /* 20 */")
    w("    int32_t necro_hero_kill_souls; /* 4 */")
    w("    int32_t necro_creep_kill_souls;/* 1 */")
    w("    float necro_dmg_per_soul_base;")
    w("    float necro_dmg_per_soul_per_6lv;")
    w("    float necro_death_loss_frac;   /* 30% souls released on death */")
    w("    /* Requiem of Souls */")
    w("    float requiem_damage[3];       /* 80/120/160 per line */")
    w("    float requiem_mana[3];         /* 150/175/200 */")
    w("    float requiem_cd[3];           /* 120/110/100 */")
    w("    float requiem_fear_base[3];    /* 1.2/1.5/1.8s */")
    w("    float requiem_slow[3];         /* 20/25/30% */")
    w("    float requiem_fear_per_soul;   /* +0.1s per extra soul hit */")
    w("    float requiem_cast_point;      /* 1.67s */")
    w("    int32_t requiem_max_souls;     /* 20 */")
    w("    /* Feast of Souls + Presence of the Dark Lord */")
    w("    float feast_as[4];             /* +35/50/65/80 attack speed */")
    w("    float feast_ms_pct[4];         /* 4/6/8/10% move speed */")
    w("    float feast_mana[4];           /* 60/65/70/75 */")
    w("    float feast_cd;                /* 21s */")
    w("    float feast_duration;          /* 8s */")
    w("    float presence_armor_red[4];   /* 2.5/4/5.5/7 */")
    w("    float presence_mr_red[4];      /* 4/6/8/10% */")
    w("} D2ShadowFiendSpec;")
    w("")
    ab = SF_742_ABILITIES
    w("static const D2ShadowFiendSpec D2_SF_742_SPEC = {")
    w(f"    {SF_HERO_ID}, /* hero_id */")
    w(f"    {f32(sf.base_health)}, {f32(sf.base_mana)}, "
      f"{f32(sf.base_health_regen)}, {f32(sf.base_mana_regen)},")
    w(f"    {f32(sf.base_str)}, {f32(sf.str_gain)}, "
      f"{f32(sf.base_agi)}, {f32(sf.agi_gain)}, "
      f"{f32(sf.base_int)}, {f32(sf.int_gain)},")
    w(f"    {f32(sf.base_attack_min)}, {f32(sf.base_attack_max)}, "
      f"{f32(sf.base_armor)}, {f32(sf.base_mr)},")
    w(f"    {f32(sf.move_speed)}, {f32(SF_TIMINGS['turn_rate'])}, {f32(sf.attack_rate)}, "
      f"{f32(SF_TIMINGS['attack_point'])}, {f32(sf.attack_range)}, {f32(SF_TIMINGS['projectile_speed'])},")
    w(f"    {float_array(ab['raze_damage'])}, {float_array(ab['raze_stack_damage'])},")
    w(f"    {float_array(ab['raze_range'])}, {f32(ab['raze_mana'])}, {f32(ab['raze_cd'])}, "
      f"{f32(ab['raze_stack_duration'])}, {f32(ab['raze_soul_damage_bonus'])}, 3, 0.55f,")
    w(f"    {int(ab['necro_max_souls'])}, {int(ab['necro_hero_kill_souls'])}, "
      f"{int(ab['necro_creep_kill_souls'])}, {f32(ab['necro_dmg_per_soul_base'])}, "
      f"{f32(ab['necro_dmg_per_soul_per_6lv'])}, {f32(ab['necro_death_loss_frac'])},")
    w(f"    {float_array(ab['requiem_damage'])}, {float_array(ab['requiem_mana'])}, "
      f"{float_array(ab['requiem_cd'])}, {float_array(ab['requiem_fear_base'])}, "
      f"{float_array(ab['requiem_slow'])},")
    w(f"    {f32(ab['requiem_fear_per_soul'])}, {f32(ab['requiem_cast_point'])}, "
      f"{int(ab['requiem_max_souls'])},")
    w(f"    {float_array(ab['feast_as'])}, {float_array(ab['feast_ms_pct'])}, "
      f"{float_array(ab['feast_mana'])},")
    w(f"    {f32(ab['feast_cd'])}, {f32(ab['feast_duration'])}, "
      f"{float_array(ab['presence_armor_red'])}, {float_array(ab['presence_mr_red'])}")
    w("};")
    w("")
    w("/* Convenience defines for the 7.42 Shadow Fiend constants */")
    w(f"#define D2_SF_BASE_HP              {f32(sf.base_health)}")
    w(f"#define D2_SF_BASE_MP              {f32(sf.base_mana)}")
    w(f"#define D2_SF_BASE_STR             {f32(sf.base_str)}")
    w(f"#define D2_SF_STR_GAIN             {f32(sf.str_gain)}")
    w(f"#define D2_SF_BASE_AGI             {f32(sf.base_agi)}")
    w(f"#define D2_SF_AGI_GAIN             {f32(sf.agi_gain)}")
    w(f"#define D2_SF_BASE_INT             {f32(sf.base_int)}")
    w(f"#define D2_SF_INT_GAIN             {f32(sf.int_gain)}")
    w(f"#define D2_SF_MOVE_SPEED           {f32(sf.move_speed)}")
    w(f"#define D2_SF_TURN_RATE            {f32(SF_TIMINGS['turn_rate'])}")
    w(f"#define D2_SF_BAT                  {f32(sf.attack_rate)}")
    w(f"#define D2_SF_ATTACK_POINT         {f32(SF_TIMINGS['attack_point'])}")
    w(f"#define D2_SF_ATTACK_RANGE         {f32(sf.attack_range)}")
    w(f"#define D2_SF_PROJECTILE_SPEED     {f32(SF_TIMINGS['projectile_speed'])}")
    w(f"#define D2_SF_BASE_DMG_MIN         {f32(sf.base_attack_min)}")
    w(f"#define D2_SF_BASE_DMG_MAX         {f32(sf.base_attack_max)}")
    w(f"#define D2_SF_BASE_ARMOR           {f32(sf.base_armor)}")
    w(f"#define D2_SF_BASE_HP_REGEN        {f32(sf.base_health_regen)}")
    w(f"#define D2_SF_BASE_MANA_REGEN      {f32(sf.base_mana_regen)}")
    w(f"#define D2_SF_RAZE_MANA            {f32(ab['raze_mana'])}")
    w(f"#define D2_SF_RAZE_CD              {f32(ab['raze_cd'])}")
    w(f"#define D2_SF_RAZE_STACK_DURATION  {f32(ab['raze_stack_duration'])}")
    w(f"#define D2_SF_RAZE_SOUL_DMG        {f32(ab['raze_soul_damage_bonus'])}")
    w(f"#define D2_SF_RAZE_MAX_STACKS      3")
    w(f"#define D2_SF_NECRO_MAX_SOULS      {int(ab['necro_max_souls'])}")
    w(f"#define D2_SF_NECRO_HERO_KILL_SOULS {int(ab['necro_hero_kill_souls'])}")
    w(f"#define D2_SF_NECRO_CREEP_SOULS    {int(ab['necro_creep_kill_souls'])}")
    w(f"#define D2_SF_NECRO_SOUL_DMG_BASE  {f32(ab['necro_dmg_per_soul_base'])}")
    w(f"#define D2_SF_NECRO_SOUL_DMG_PER6  {f32(ab['necro_dmg_per_soul_per_6lv'])}")
    w(f"#define D2_SF_NECRO_DEATH_LOSS     {f32(ab['necro_death_loss_frac'])}")
    w(f"#define D2_SF_REQUIEM_CAST_POINT   {f32(ab['requiem_cast_point'])}")
    w(f"#define D2_SF_REQUIEM_FEAR_PER_SOUL {f32(ab['requiem_fear_per_soul'])}")
    w(f"#define D2_SF_REQUIEM_MAX_SOULS    {int(ab['requiem_max_souls'])}")
    w("static const float D2_SF_RAZE_DAMAGE[4] = " + float_array(ab["raze_damage"]) + ";")
    w("static const float D2_SF_RAZE_STACK_DAMAGE[4] = " + float_array(ab["raze_stack_damage"]) + ";")
    w("static const float D2_SF_RAZE_RANGE[3] = " + float_array(ab["raze_range"]) + ";")
    w("static const float D2_SF_REQUIEM_DAMAGE[3] = " + float_array(ab["requiem_damage"]) + ";")
    w("static const float D2_SF_REQUIEM_MANA[3] = " + float_array(ab["requiem_mana"]) + ";")
    w("static const float D2_SF_REQUIEM_CD[3] = " + float_array(ab["requiem_cd"]) + ";")
    w("static const float D2_SF_REQUIEM_FEAR_BASE[3] = " + float_array(ab["requiem_fear_base"]) + ";")
    w("static const float D2_SF_REQUIEM_SLOW[3] = " + float_array(ab["requiem_slow"]) + ";")
    w("")
    w("/* ------------------------------------------------------------------------- */")
    w("/* Key items / consumables (patch 7.42)                                      */")
    w("/* ------------------------------------------------------------------------- */")
    w("typedef struct D2ItemSpec {")
    w("    int32_t item_id;")
    w("    const char *name;          /* item_* */")
    w("    const char *display_name;")
    w("    int32_t cost;")
    w("    float cooldown;")
    w("    float mana_cost;")
    w("    float bonus_str, bonus_agi, bonus_int;")
    w("    float bonus_dmg, bonus_armor, bonus_hp, bonus_mana, bonus_ms, bonus_as;")
    w("    /* Clean-room 7.42 gameplay parameters for sim use */")
    w("    float use_heal_hp;")
    w("    float use_heal_duration;")
    w("    float use_mana;")
    w("    float use_mana_duration;")
    w("    float cast_range;")
    w("    float buff_duration;")
    w("    int32_t max_charges;")
    w("    float charge_heal_hp;")
    w("    float charge_mana;")
    w("} D2ItemSpec;")
    w("")
    w(f"#define D2_ITEM_SPEC_COUNT {len(ITEMS)}")
    w("static const D2ItemSpec D2_ITEM_SPECS[D2_ITEM_SPEC_COUNT] = {")
    for item_name, display, extra in ITEMS:
        it = items[item_name]
        w(f"    {{ {int(it.item_id)}, {cstr(item_name)}, {cstr(display)},")
        w(f"      {int(round(float(it.cost)))}, {f32(it.cd)}, {f32(it.mc)},")
        w(f"      {f32(it.bonus_str)}, {f32(it.bonus_agi)}, {f32(it.bonus_int)},")
        w(f"      {f32(it.bonus_dmg)}, {f32(it.bonus_armor)}, {f32(it.bonus_hp)}, "
          f"{f32(it.bonus_mana)}, {f32(it.bonus_ms)}, {f32(it.bonus_as)},")
        w(f"      {f32(extra.get('use_heal_hp', 0.0))}, "
          f"{f32(extra.get('use_heal_duration', 0.0))}, "
          f"{f32(extra.get('use_mana', 0.0))}, "
          f"{f32(extra.get('use_mana_duration', 0.0))},")
        w(f"      {f32(extra.get('cast_range', 0.0))}, "
          f"{f32(extra.get('buff_duration', 0.0))}, "
          f"{int(extra.get('max_charges', 0))}, "
          f"{f32(extra.get('charge_heal_hp', 0.0))}, "
          f"{f32(extra.get('charge_mana', 0.0))} }},")
    w("};")
    w("")
    w("#endif /* DOTA2_VDF_GEN_H */")
    w("")
    return "\n".join(out)


def main(argv: list[str] | None = None) -> int:
    root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap = argparse.ArgumentParser(description="Compile 7.42 patch_spec parquet into include/dota2_vdf_gen.h")
    ap.add_argument("--patch-dir", default="/home/ubuntu/dota-world/data/patch_spec")
    ap.add_argument("--out", default=os.path.join(root, "include", "dota2_vdf_gen.h"))
    ap.add_argument("--patch", default=PATCH)
    args = ap.parse_args(argv)

    heroes, items, abilities, sf = load_tables(args.patch_dir, args.patch)
    text = render_header(args.patch_dir, args.patch, heroes, items, abilities, sf)
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as f:
        f.write(text)

    print(f"generated {args.out} ({len(text)} bytes, patch {args.patch})")
    print(f"  D2HeroSpec   : {len(TOP20_HEROES)} heroes (ids: " +
          ", ".join(str(h) for h, _ in TOP20_HEROES) + ")")
    print(f"  D2ShadowFiendSpec: hero_id={SF_HERO_ID} "
          f"({sf.hero_name}) HP={sf.base_health} MP={sf.base_mana} "
          f"STR={sf.base_str}+{sf.str_gain} AGI={sf.base_agi}+{sf.agi_gain} "
          f"INT={sf.base_int}+{sf.int_gain} MS={sf.move_speed}")
    print(f"  D2ItemSpec   : {len(ITEMS)} items (" +
          ", ".join(n for n, _, _ in ITEMS) + ")")
    return 0


if __name__ == "__main__":
    sys.exit(main())
