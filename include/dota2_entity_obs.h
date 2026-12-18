#ifndef DOTA2_ENTITY_OBS_H
#define DOTA2_ENTITY_OBS_H

#define D2_ENTITY_MAX       128
#define D2_ENTITY_FEAT      48
#define D2_GLOBAL_FEAT      64
#define D2_ENTITY_OBS_DIM   (D2_GLOBAL_FEAT + D2_ENTITY_MAX * D2_ENTITY_FEAT)

/* A hero observation stores globals first, then 128 consecutive entity rows. */
enum D2EntityType {
    D2_ENTITY_EMPTY             = 0,
    D2_ENTITY_HERO              = 1,
    D2_ENTITY_LANE_CREEP        = 2,
    D2_ENTITY_NEUTRAL_CREEP     = 3,
    D2_ENTITY_TOWER             = 4,
    D2_ENTITY_BARRACKS          = 5,
    D2_ENTITY_SUMMON_ILLUSION   = 6,
    D2_ENTITY_COURIER           = 7,
    D2_ENTITY_ROSHAN            = 8,
    D2_ENTITY_TORMENTOR         = 9,
    D2_ENTITY_RUNE              = 10,
    D2_ENTITY_WARD              = 11,
    D2_ENTITY_WATCHER           = 12,
    D2_ENTITY_LOTUS_POOL        = 13,
    D2_ENTITY_TWIN_GATE         = 14,
    D2_ENTITY_SPELL_ZONE_OR_PROJ = 15
};

enum D2EntityFeature {
    D2_EF_VALID            = 0,  /* 1 if active and visible, 0 if empty or FoW-masked */
    D2_EF_TYPE             = 1,  /* D2EntityType */
    D2_EF_IS_RANGED        = 2,
    D2_EF_ILLUSION_CLONE   = 3,  /* D2EntityIllusionCloneFlags stored as a float */
    D2_EF_SUBTYPE          = 4,  /* tier, rune type, or ward type */
    D2_EF_IS_SELF          = 5,
    D2_EF_IS_ALLY          = 6,
    D2_EF_IS_ENEMY         = 7,
    D2_EF_DX              = 8,  /* (entity.x - hero.x) / 8192 */
    D2_EF_DY              = 9,  /* (entity.y - hero.y) / 8192 */
    D2_EF_DZ              = 10, /* (entity.z - hero.z) / 8192 */
    D2_EF_DIST            = 11, /* distance / 8192 */
    D2_EF_COS_YAW         = 12,
    D2_EF_SIN_YAW         = 13,
    D2_EF_HP_FRAC         = 14, /* hp / max_hp */
    D2_EF_MAX_HP          = 15, /* max_hp / 4000 */
    D2_EF_MP_FRAC         = 16, /* mp / max_mp */
    D2_EF_MAX_MP          = 17, /* max_mp / 2000 */
    D2_EF_ARMOR           = 18, /* armor / 30 */
    D2_EF_MR              = 19, /* fractional magic resistance */
    D2_EF_MS              = 20, /* movement speed / 550 */
    D2_EF_DMG             = 21, /* damage / 300 */
    D2_EF_ATTACK_RANGE    = 22, /* attack_range / 1000 */
    D2_EF_ATTACK_CD       = 23, /* attack_cd / 2 */
    D2_EF_LEVEL           = 24, /* level / 30 */
    D2_EF_HERO_ID         = 25, /* hero_id / 140 */
    D2_EF_CD_Q            = 26, /* cd_q / 30 */
    D2_EF_CD_W            = 27, /* cd_w / 30 */
    D2_EF_CD_E            = 28, /* cd_e / 30 */
    D2_EF_CD_R            = 29, /* cd_r / 120 */
    D2_EF_STUNNED         = 30,
    D2_EF_SILENCED        = 31,
    D2_EF_ROOTED          = 32,
    D2_EF_DISARMED        = 33,
    D2_EF_HEXED           = 34,
    D2_EF_BROKEN          = 35,
    D2_EF_BKB             = 36,
    D2_EF_INVIS_REVEALED  = 37, /* D2EntityVisibilityFlags stored as a float */
    D2_EF_ITEM_0          = 38, /* inv[0] / 256 */
    D2_EF_ITEM_1          = 39, /* inv[1] / 256 */
    D2_EF_ITEM_2          = 40, /* inv[2] / 256 */
    D2_EF_ITEM_3          = 41, /* inv[3] / 256 */
    D2_EF_ITEM_4          = 42, /* inv[4] / 256 */
    D2_EF_ITEM_5          = 43, /* inv[5] / 256 */
    D2_EF_AEGIS           = 44,
    D2_EF_HAS_SCEPTER     = 45,
    D2_EF_HAS_SHARD       = 46,
    D2_EF_LIFETIME_OR_TIMER = 47 /* lifetime or timer / 300 */
};

enum D2EntityIllusionCloneFlags {
    D2_ENTITY_FLAG_ILLUSION = 1,
    D2_ENTITY_FLAG_CLONE    = 2
};

enum D2EntityVisibilityFlags {
    D2_ENTITY_FLAG_INVIS    = 1,
    D2_ENTITY_FLAG_REVEALED = 2
};

#ifndef D2_NUM_CMD_FULL
#define D2_NUM_CMD_FULL 24
#endif
#ifndef D2_CMD_CAST_D
#define D2_CMD_CAST_D 19
#endif
#ifndef D2_CMD_CAST_F
#define D2_CMD_CAST_F 20
#endif
#ifndef D2_CMD_TOGGLE_ITEM
#define D2_CMD_TOGGLE_ITEM 21
#endif
#ifndef D2_CMD_SWAP_SLOT
#define D2_CMD_SWAP_SLOT 22
#endif
#ifndef D2_CMD_INTERACT
#define D2_CMD_INTERACT 23
#endif

#endif
