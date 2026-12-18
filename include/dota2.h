#ifndef DOTA2_C_H
#define DOTA2_C_H

#include <stdint.h>
#include <stddef.h>

#ifdef __CUDACC__
#define DOTA_HD __host__ __device__ static inline
#define DOTA_HD_NOINLINE __host__ __device__ __noinline__ static
#else
#define DOTA_HD static inline
#define DOTA_HD_NOINLINE static inline
#endif

#ifndef D2_DEFINE_CONST_TABLE
#if defined(__CUDACC__)
#define D2_DEFINE_CONST_TABLE(type, name, dims, ...) \
    static const type name##_HOST dims = __VA_ARGS__; \
    __device__ static const type name##_DEV dims = __VA_ARGS__;
#else
#define D2_DEFINE_CONST_TABLE(type, name, dims, ...) \
    static const type name##_HOST dims = __VA_ARGS__;
#endif
#endif

#ifdef __cplusplus
extern "C" {
#endif

/* ---------------- Global Engine Constants (5v5-ready, 1v1 SF first milestone) ---------------- */
#define D2_TICK_HZ          30.0f
#define D2_DT               (1.0f / 30.0f)
#define D2_ACTION_REPEAT    4          /* 7.5 Hz agent decision rate (OpenAI Five parity) */
#define D2_MAP_HALF         8192.0f    /* Dota 2 world coordinates [-8192, +8192] */
#define D2_NAV_SIZE         256        /* 256x256 NavGrid -> 64u per cell (exact Valve GridNav!) */
#define D2_NAV_CELL         64.0f

#define D2_MAX_HEROES       10         /* 0..4 Radiant, 5..9 Dire (in 1v1: slot 0 vs slot 5) */
#define D2_MAX_CREEPS       64
#define D2_MAX_TOWERS       24
#define D2_MAX_PROJ         64
#define D2_MAX_RUNES        4
#define D2_MAX_TREES        2048
#define D2_MAX_WARDS        16         /* Observer (1600u vision) & Sentry (1000u true sight) */
#define D2_MAX_CAMPS        18         /* 9 Radiant + 9 Dire neutral jungle camps */
#define D2_MAX_BARRACKS     12         /* 2 teams x 3 lanes x (melee + ranged) */
#define D2_MAX_DROPS        8          /* Roshan drops: Aegis, Cheese, Refresher Shard */

#include "dota2_ext.h"
#include "dota2_entity_obs.h"

/* Game modes */
#define D2_MODE_1V1_SF      0
#define D2_MODE_5V5         1

/* Action commands (discrete command + continuous aim/move target) */
enum D2CmdType {
    D2_CMD_NOOP         = 0,
    D2_CMD_MOVE         = 1,   /* move towards (tx, ty) */
    D2_CMD_STOP         = 2,   /* cancel attack/cast/move (critical for SF CS & fake-raze!) */
    D2_CMD_ATTACK_HERO  = 3,   /* attack target hero slot (target_idx) */
    D2_CMD_ATTACK_CREEP = 4,   /* attack target creep slot (target_idx) */
    D2_CMD_ATTACK_TOWER = 5,   /* attack target tower slot (target_idx) */
    D2_CMD_CAST_Q       = 6,   /* SF Shadowraze Near (200u) */
    D2_CMD_CAST_W       = 7,   /* SF Shadowraze Mid  (450u) */
    D2_CMD_CAST_E       = 8,   /* SF Shadowraze Far  (700u) */
    D2_CMD_CAST_R       = 9,   /* SF Requiem of Souls */
    D2_CMD_USE_ITEM     = 10,  /* target_idx: 0=Salve, 1=Mango, 2=FaerieFire, 3=Bottle/Stick, 5=BKB */
    D2_CMD_BUY_ITEM     = 11,  /* target_idx: 0=Salve, 1=Mango, 2=Faerie, 3=Branch, 4=Boots, 5=Bottle */
    D2_CMD_BUYBACK      = 12,  /* instant respawn at fountain if dead & buyback ready */
    D2_CMD_PLACE_WARD   = 13,  /* target_idx: 0=Observer, 1=Sentry at (tx, ty) */
    D2_CMD_ATTACK_ROSHAN = 14, /* attack Roshan inside Roshan pit */
    D2_CMD_LEVEL_UP    = 15,   /* target_idx: 0=Q, 1=W, 2=E, 3=R, 4=all-stats */
    D2_CMD_TP_SCROLL   = 16,   /* channel 3.0s to nearest allied alive tower/fountain near (tx, ty) */
    D2_CMD_GLYPH       = 17,   /* activate team Glyph of Fortification (300s CD, 7s active) */
    D2_CMD_COURIER     = 18,   /* target_idx: 0=deliver, 1=return, 2=speed burst, 3=go secret shop */
    D2_CMD_CAST_D_CMD  = 19,   /* Scepter / innate 5th ability (matches D2_CMD_CAST_D) */
    D2_CMD_CAST_F_CMD  = 20,   /* Shard / innate 6th ability (matches D2_CMD_CAST_F) */
    D2_CMD_TOGGLE_ITEM_CMD = 21, /* Power Treads / Armlet toggle (matches D2_CMD_TOGGLE_ITEM) */
    D2_CMD_SWAP_SLOT_CMD   = 22, /* main<->backpack swap / sell / disassemble (D2_CMD_SWAP_SLOT) */
    D2_CMD_INTERACT_CMD    = 23, /* Twin Gate/Lotus/Watcher/Outpost/Tormentor/Neutral/Summons (D2_CMD_INTERACT) */
};

/* Compact per-hero action passed at 7.5 Hz */
typedef struct {
    int32_t cmd;          /* D2CmdType */
    float   tx;           /* world X target (or dir X) */
    float   ty;           /* world Y target (or dir Y) */
    int32_t target_idx;   /* unit/item slot index */
} D2Action;

/* Static map representation (.d2map binary file, compiled offline from user's dota.vpk or synthetic) */
#define D2_MAP_MAGIC 0x314D3244u  /* "D2M1" */
typedef struct {
    uint32_t magic;
    uint32_t version;
    uint32_t nav_size;                              /* 256 */
    uint32_t num_trees;
    /* Per-cell flags: bit 0 = walkable, bit 1 = tree, bit 2 = river */
    uint8_t  walk_grid[D2_NAV_SIZE * D2_NAV_SIZE];
    /* Quantized terrain elevation in Dota units (e.g. 0=river, 128=low, 256=mid HG, 384=base HG) */
    int16_t  elev_grid[D2_NAV_SIZE * D2_NAV_SIZE];
    float    tree_x[D2_MAX_TREES];
    float    tree_y[D2_MAX_TREES];
    /* Key landmarks (mid towers, fountains, rune spots) */
    float    rad_fountain_x, rad_fountain_y;
    float    dire_fountain_x, dire_fountain_y;
    float    rad_mid_t1_x, rad_mid_t1_y;
    float    dire_mid_t1_x, dire_mid_t1_y;
    float    rune_top_x, rune_top_y;
    float    rune_bot_x, rune_bot_y;
} D2MapData;

typedef struct {
    float    x, y, z;          /* world coords + terrain elevation */
    float    yaw;              /* facing angle in radians [-pi, pi] */
    float    hp, max_hp;
    float    mp, max_mp;
    float    move_speed;
    float    base_dmg;
    float    armor;
    float    attack_range;
    float    attack_cd;        /* seconds until next attack can start */
    float    attack_windup;    /* >0 while in attack animation towards attack_point */
    int32_t  attack_target_kind; /* 0=none, 1=hero, 2=creep, 3=tower */
    int32_t  attack_target_idx;
    float    cast_windup;      /* >0 during spell cast point (SF raze 0.55s, req 1.67s) */
    int32_t  cast_ability;     /* 0=none, 1=Q, 2=W, 3=E, 4=R */
    float    cd_q, cd_w, cd_e, cd_r;
    float    raze_stack_timer; /* enemy debuff timer (7s) */
    int32_t  raze_stacks;      /* debuff stacks on THIS hero */
    int32_t  souls;            /* SF Necromastery souls (0..20, +2 dmg each) */
    int32_t  level;
    float    xp;
    float    gold;
    int32_t  cs;
    int32_t  denies;
    int32_t  kills;
    int32_t  deaths;
    float    respawn_timer;
    float    salve_timer;      /* active Healing Salve remaining duration */
    float    bottle_timer;     /* active Bottle regen timer */
    int32_t  items[6];         /* counts: [salve, mango, faerie, branch, boots, bottle_charges] */
    float    move_tx, move_ty;
    uint8_t  moving;
    uint8_t  alive;
    uint8_t  team;             /* 0 = Radiant, 1 = Dire */
    uint8_t  vis_mask;         /* bit 0 = Radiant sees, bit 1 = Dire sees */
    /* Stage 3: 5v5 / 127-hero runtime fields */
    int32_t  hero_id;          /* Dota hero_id from D2_ALL_HEROES_742 (default 11 = Shadow Fiend) */
    float    stun_timer;       /* >0 while stunned (blocks move/attack/cast) */
    float    slow_timer;       /* >0 while slowed by non-raze spell */
    float    slow_pct;         /* fractional slow [0..0.8] */
    float    silence_timer;    /* >0 while silenced (blocks cast) */
    float    bkb_timer;        /* >0 while debuff immune (blocks non-piercing stuns/slows/silences) */
    float    buyback_cd;       /* seconds until buyback available (480s CD) */
    float    magic_resist;     /* fractional MR (e.g. 0.27 = 27%) */
    float    attack_point;     /* hero attack windup duration (s) */
    float    bat;              /* base attack time (s) */
    float    proj_speed;       /* projectile speed (0 = melee) */
    float    turn_rate;        /* rad per 0.03s */
    uint8_t  lane;             /* 0=top, 1=mid, 2=bot */
    uint8_t  has_aegis;        /* 1 if carrying Aegis of the Immortal */
    uint8_t  _pad_s3[2];
    /* Stage 4: Full 1:1 macro core inventory, level-up, TP, Aegis/Cheese/Shard */
    int32_t  inv_items[6];     /* 6-slot inventory using extended item IDs 1..66 (0=empty) */
    float    inv_cd[6];        /* per-slot active item cooldowns */
    int32_t  inv_charges[6];   /* charges for Bottle/Wand/BKB uses/etc */
    int32_t  stash_items[6];   /* 6-slot fountain stash when buying away from shop */
    int32_t  skill_points;     /* earned +1 per level-up, starts at 1 at level 1 */
    float    tp_cd;            /* Town Portal Scroll cooldown (80s) */
    float    tp_channel;       /* >0 while channeling TP (3.0s) */
    float    tp_tx;
    float    tp_ty;
    float    aegis_reincarnate_timer; /* >0 during 5.0s Aegis resurrection in place */
    int32_t  stat_bonus_pts;   /* bonus +2 all stats per all-stats level-up */
    uint8_t  has_cheese;
    uint8_t  has_refresher_shard;
    uint8_t  invis;
    uint8_t  revealed;
} D2Hero;

typedef struct {
    float    x, y, z;
    float    hp, max_hp;
    float    dmg;
    float    armor;
    float    attack_range;
    float    attack_cd;
    float    aggro_timer;
    int32_t  aggro_hero;       /* -1 if none, else hero slot drawing creep aggro */
    uint8_t  alive;
    uint8_t  team;             /* 0=Radiant, 1=Dire */
    uint8_t  is_ranged;        /* 0=melee, 1=ranged */
    uint8_t  vis_mask;
    uint8_t  lane;             /* 0=top, 1=mid, 2=bot, 3=neutral */
    uint8_t  wp_idx;           /* lane waypoint index */
    uint8_t  camp_id;          /* 0..17 for neutral creeps, 255 for lane creeps */
    uint8_t  is_neutral;       /* 0=lane creep, 1=neutral creep */
} D2Creep;

typedef struct {
    float    x, y, z;
    float    hp, max_hp;
    float    dmg;
    float    armor;
    float    attack_range;
    float    attack_cd;
    int32_t  target_kind;      /* 0=none, 1=hero, 2=creep */
    int32_t  target_idx;
    uint8_t  alive;
    uint8_t  team;
    uint8_t  tier;             /* 1, 2, 3, 4 = towers, 5 = Ancient */
    uint8_t  lane;             /* 0=top, 1=mid, 2=bot, 3=base (T4/Ancient) */
} D2Tower;

typedef struct {
    float    x, y;
    float    speed;
    float    dmg;
    int32_t  src_kind;         /* 1=hero, 2=creep, 3=tower */
    int32_t  src_idx;
    int32_t  dst_kind;         /* 1=hero, 2=creep, 3=tower */
    int32_t  dst_idx;
    uint8_t  active;
    uint8_t  team;
    uint8_t  is_deny;
    uint8_t  highground_miss;  /* pre-rolled on launch */
} D2Projectile;

typedef struct {
    float    x, y;
    uint8_t  active;
    uint8_t  rune_type;        /* 1=Water, 2=DD, 3=Haste, 4=Regen */
    uint8_t  _pad[2];
} D2Rune;

typedef struct {
    float    x, y;
    float    hp, max_hp;
    float    dmg;
    float    armor;
    float    attack_cd;
    float    respawn_timer;
    int32_t  death_count;
    int32_t  aegis_carrier;    /* hero slot 0..9 or -1 */
    float    aegis_timer;      /* 300s expiry */
    uint8_t  alive;
    uint8_t  _pad[3];
} D2Roshan;

typedef struct {
    float    x, y;
    float    timer;            /* remaining lifetime (360s observer, 420s sentry) */
    uint8_t  team;             /* 0=Radiant, 1=Dire */
    uint8_t  ward_type;        /* 0=Observer (1600u vision), 1=Sentry (1000u true sight) */
    uint8_t  active;
    uint8_t  _pad;
} D2Ward;

typedef struct {
    float    x, y, z;
    float    hp, max_hp;
    float    move_speed;
    float    respawn_timer;
    float    burst_cd;
    float    burst_timer;
    float    target_x, target_y;
    int32_t  cargo[6];
    uint8_t  alive;
    uint8_t  team;
    uint8_t  flying;
    uint8_t  state;            /* 0=idle fountain, 1=deliver, 2=return, 3=go secret shop */
    uint8_t  owner_slot;
    uint8_t  _pad[3];
} D2Courier;

typedef struct {
    float    x, y, z;
    float    hp, max_hp;
    float    armor;
    uint8_t  alive;
    uint8_t  team;
    uint8_t  lane;
    uint8_t  is_ranged;
} D2Barracks;

typedef struct {
    float    x, y;
    float    timer;
    int32_t  item_kind;        /* 1=Aegis, 2=Cheese, 3=Refresher Shard */
    uint8_t  active;
    uint8_t  _pad[3];
} D2DroppedItem;

#include "dota2_real_state.h"

/* Fixed-size observation tensor per active hero in 1v1 / 5v5:
 *   Self (24) + Enemy Hero (20, FoW-masked!) + 2 Towers (10) + 12 nearest Creeps (12*8=96) + 2 Runes (6) + Global (4) = 160 floats */
#define D2_OBS_DIM          160

/* Complete single-match simulation state (contiguous, GPU-friendly, ~16 KB/env -> 4096 envs = 64 MB VRAM!) */
typedef struct {
    uint32_t     rng_state;
    int32_t      tick;
    float        game_time;
    int32_t      mode;             /* D2_MODE_1V1_SF or D2_MODE_5V5 */
    int32_t      next_wave_tick;
    int32_t      winner;           /* -1=ongoing, 0=Radiant, 1=Dire */
    int32_t      num_heroes;
    int32_t      num_towers;
    D2Hero       heroes[D2_MAX_HEROES];
    D2Creep      creeps[D2_MAX_CREEPS];
    D2Tower      towers[D2_MAX_TOWERS];
    D2Projectile projs[D2_MAX_PROJ];
    D2Rune       runes[D2_MAX_RUNES];
    /* Dense RL shaping accumulators per team (cleared each agent step) */
    float        step_reward[2];
    /* Last raze VFX circles for 2D visualizer [hero_idx 0/1 -> x, y, timer] */
    float        raze_fx_x[2];
    float        raze_fx_y[2];
    float        raze_fx_timer[2];
    /* Stage 3: Roshan, Wards, Neutral camp respawn timers, and 5v5 hero lineup */
    D2Roshan     roshan;
    D2Ward       wards[D2_MAX_WARDS];
    float        camp_respawn[D2_MAX_CAMPS];
    int32_t      lineup[D2_MAX_HEROES]; /* 0 = default lineup, else hero_id per slot */
    /* Stage 4: 10 couriers, 12 barracks, Roshan drops, Glyph, Mega Creeps, ext banks */
    D2Courier    couriers[D2_MAX_HEROES];
    D2Barracks   barracks[D2_MAX_BARRACKS];
    D2DroppedItem drops[D2_MAX_DROPS];
    float        glyph_cd[2];
    float        glyph_timer[2];
    uint8_t      mega_creeps[2];       /* bitmask per lane + bit 3 = all 6 mega creeps */
    uint8_t      _pad_m[2];
    D2HeroExtState ext;
    D2RealDotaState real;
} D2EnvState;

/* Opaque batch handle (CPU or CUDA backend) */
typedef struct D2Batch D2Batch;

/* ---------------- Public C API (exported by libdota2_cpu.so & libdota2_cuda.so) ---------------- */
void     d2_init_synthetic_mid_map(D2MapData *map);
int      d2_load_map(const char *path, D2MapData *out_map);
int      d2_save_map(const char *path, const D2MapData *map);

D2Batch *d2_create_batch(int num_envs, int mode, const D2MapData *map, uint32_t seed);
void     d2_destroy_batch(D2Batch *batch);
void     d2_reset_batch(D2Batch *batch, const uint8_t *reset_mask); /* NULL = reset all */
/* Configure 10-slot hero_id draft (from D2_ALL_HEROES_742) applied on next reset. */
void     d2_set_lineup(D2Batch *batch, const int32_t hero_ids[D2_MAX_HEROES]);

/* Step all environments by `action_repeat` ticks (default D2_ACTION_REPEAT=4 -> 7.5 Hz).
 * actions layout: [num_envs * 2] for 1v1_SF (Radiant slot 0, Dire slot 5), or [num_envs * 10] for 5v5. */
void     d2_step_batch(D2Batch *batch, const D2Action *actions, int action_repeat);

/* Zero-copy pointers into batch buffers (host pointers on CPU, device pointers on CUDA!) */
int      d2_batch_is_cuda(const D2Batch *batch);
int      d2_batch_num_envs(const D2Batch *batch);
int      d2_batch_agents_per_env(const D2Batch *batch);
float   *d2_get_obs_ptr(D2Batch *batch);      /* [num_envs, agents_per_env, D2_OBS_DIM] */
void     d2_enable_entity_obs(D2Batch *batch, int enabled);
float   *d2_get_entity_obs_ptr(D2Batch *batch); /* [num_envs, agents_per_env, D2_ENTITY_OBS_DIM] (NULL if disabled) */
float   *d2_get_rew_ptr(D2Batch *batch);      /* [num_envs, agents_per_env] */
uint8_t *d2_get_done_ptr(D2Batch *batch);     /* [num_envs] */
D2EnvState *d2_get_env_ptr(D2Batch *batch, int env_idx); /* CPU inspection / web client */

#ifdef __cplusplus
}
#endif

#endif /* DOTA2_C_H */
