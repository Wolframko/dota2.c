#ifndef DOTA2_SCENE_H
#define DOTA2_SCENE_H

#include "dota2.h"
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Normative C POD ABI for d2_run_scene() — 1:1 Patch 7.42 Hero Demo differential oracle.
 * Byte-exact mirror of src/tools/verify_scene_1to1.py (abi_version = 1).
 */

#define D2_SCENE_ABI_VERSION    1
#define D2_SCENE_MAX_UNITS      8
#define D2_SCENE_MAX_ORDERS     16
#define D2_SCENE_MAX_DAMAGES    256
#define D2_SCENE_MAX_MODIFIERS  64
#define D2_SCENE_NAME_LEN       64

/* Patch 7.42 shard / scepter / extra-slot ability IDs (D2SceneOrder.extra_ability_id). */
typedef enum {
    D2_SCENE_EXTRA_NONE = 0,
    D2_SCENE_EXTRA_BEASTMASTER_SUMMON_THUNDERHIDE = 1,
    D2_SCENE_EXTRA_BROODMOTHER_STICKY_SNARE = 2,
    D2_SCENE_EXTRA_CLINKZ_BURNING_BARRAGE = 3,
    D2_SCENE_EXTRA_CRYSTAL_MAIDEN_CRYSTAL_CLONE = 4,
    D2_SCENE_EXTRA_DARK_WILLOW_BEDLAM = 5,
    D2_SCENE_EXTRA_DISRUPTOR_KINETIC_FENCE = 6,
    D2_SCENE_EXTRA_DRAGON_KNIGHT_FIREBALL = 7,
    D2_SCENE_EXTRA_EARTH_SPIRIT_PETRIFY = 8,
    D2_SCENE_EXTRA_ENCHANTRESS_BUNNY_HOP = 9,
    D2_SCENE_EXTRA_ENCHANTRESS_LITTLE_FRIENDS = 10,
    D2_SCENE_EXTRA_HOODWINK_DECOY = 11,
    D2_SCENE_EXTRA_HOODWINK_HUNTERS_BOOMERANG = 12,
    D2_SCENE_EXTRA_KEEPER_OF_THE_LIGHT_WILL_O_WISP = 13,
    D2_SCENE_EXTRA_KUNKKA_TIDAL_WAVE = 14,
    D2_SCENE_EXTRA_LONE_DRUID_SPIRIT_BEAR = 15,
    D2_SCENE_EXTRA_MAGNATAUR_HORN_TOSS = 16,
    D2_SCENE_EXTRA_MEEPO_FLING_RELEASE = 17,
    D2_SCENE_EXTRA_MEEPO_PETRIFY = 18,
    D2_SCENE_EXTRA_MUERTA_SPECTRAL_SLUG = 19,
    D2_SCENE_EXTRA_NYX_ASSASSIN_BURROW = 20,
    D2_SCENE_EXTRA_OGRE_MAGI_UNREFINED_FIREBLAST = 21,
    D2_SCENE_EXTRA_ORACLE_RAIN_OF_DESTINY = 22,
    D2_SCENE_EXTRA_PHANTOM_ASSASSIN_FAN_OF_KNIVES = 23,
    D2_SCENE_EXTRA_PRIMAL_BEAST_ROCK_THROW = 24,
    D2_SCENE_EXTRA_SHADOW_DEMON_DEMONIC_CLEANSE = 25,
    D2_SCENE_EXTRA_SHADOW_SHAMAN_URNACONDA = 26,
    D2_SCENE_EXTRA_SNIPER_CONCUSSIVE_GRENADE = 27,
    D2_SCENE_EXTRA_TERRORBLADE_DEMON_ZEAL = 28,
    D2_SCENE_EXTRA_TERRORBLADE_TERROR_WAVE = 29,
    D2_SCENE_EXTRA_TINKER_WARP_GRENADE = 30,
    D2_SCENE_EXTRA_TINY_TREE_CHANNEL = 31,
    D2_SCENE_EXTRA_TUSK_WALRUS_KICK = 32,
    D2_SCENE_EXTRA_UNDYING_BITE = 33,
    D2_SCENE_EXTRA_VIPER_NOSE_DIVE = 34
} D2SceneExtraAbility;

typedef struct {
    int32_t role;             /* 0=caster ("c"), 1=target ("t"), 2=extra */
    int32_t team;             /* 0=Radiant, 1=Dire */
    int32_t level;
    int32_t hero_id;          /* D2_ALL_HEROES_742 id, or 0 for target dummy */
    int32_t is_dummy;
    float   x, y;
    float   max_hp, max_mana, hp, mana;
    float   armor;
    float   magic_resist;     /* fractional: live mrBase / 100.0 */
    float   move_speed;
    float   attack_range;
    float   base_damage;
    float   attack_speed;
    int32_t equipped_item_id; /* 1..66 D2_ITEM_EXT_* or 0 */
} D2SceneUnit;

typedef struct {
    float   t;                /* order timestamp (s) */
    int32_t kind;             /* 0=cast, 1=attack, 2=move */
    int32_t unit;             /* unit slot 0..7 */
    int32_t target;           /* target unit slot or -1 */
    int32_t ability_slot;     /* 1=Q, 2=W, 3=E, 4=R, 0=unknown */
    int32_t ability_level;
    float   cast_point;
    float   mana_cost;
    float   cooldown;
    char    ability[D2_SCENE_NAME_LEN];
    int32_t item_id;          /* 1..66 D2_ITEM_EXT_* for kind==2 item casts */
    uint16_t extra_ability_id;/* D2SceneExtraAbility for shard/scepter/extra-slot casts */
    uint16_t _pad;
} D2SceneOrder;

typedef struct {
    uint32_t     struct_size; /* sizeof(D2SceneRequest) */
    int32_t      abi_version; /* D2_SCENE_ABI_VERSION (1) */
    int32_t      hero_id;
    int32_t      variant;     /* 0=base, 1=tal, 2=sc, 3=sh */
    float        duration_s;
    int32_t      num_units;
    int32_t      num_orders;
    char         hero_name[D2_SCENE_NAME_LEN];
    D2SceneUnit  units[D2_SCENE_MAX_UNITS];
    D2SceneOrder orders[D2_SCENE_MAX_ORDERS];
    uint32_t     rng_seed;    /* 0 = default 0xD25CE0E1u; non-zero pins PRD PRNG */
} D2SceneRequest;

typedef struct {
    float   t;
    int32_t by_unit;
    int32_t to_unit;
    int32_t dmg_type;         /* 1=phys, 2=mag, 4=pure */
    float   value;            /* post-reduction damage */
    char    ability[D2_SCENE_NAME_LEN];
} D2SceneDamageResult;

typedef struct {
    float   t_start;
    float   t_end;
    int32_t unit;
    int32_t debuff;
    float   dur;
    int32_t max_stacks;
    char    name[D2_SCENE_NAME_LEN];
    char    ability[D2_SCENE_NAME_LEN];
} D2SceneModifierResult;

typedef struct {
    float   t;                /* order timestamp */
    int32_t unit;
    float   mana_cost;
    float   cooldown;
    float   cast_point;
    float   mana_before;
    float   mana_after;
} D2SceneCastResult;

typedef struct {
    uint32_t              struct_size; /* sizeof(D2SceneResult) */
    int32_t               abi_version; /* D2_SCENE_ABI_VERSION (1) */
    int32_t               ok;          /* 0 = success */
    int32_t               num_damages;
    int32_t               num_modifiers;
    int32_t               num_casts;
    float                 final_hp[D2_SCENE_MAX_UNITS];
    float                 final_mana[D2_SCENE_MAX_UNITS];
    D2SceneDamageResult   damages[D2_SCENE_MAX_DAMAGES];
    D2SceneModifierResult modifiers[D2_SCENE_MAX_MODIFIERS];
    D2SceneCastResult     casts[D2_SCENE_MAX_ORDERS];
} D2SceneResult;

/* Execute a deterministic 30 Hz Hero Demo verification scene */
int  d2_run_scene(const D2SceneRequest *req, D2SceneResult *out);

/* Recompute exact Patch 7.42 derived stats for hero slot at target level 1..30 */
void d2_set_hero_level(D2EnvState *env, int slot, int level);

/* Step a single environment by 1 tick (30 Hz) for tick-by-tick .dem replay parity */
void d2_step_env_1tick(D2EnvState *env, const D2MapData *map, const D2Action *actions);

#ifdef __cplusplus
}
#endif

#endif /* DOTA2_SCENE_H */
