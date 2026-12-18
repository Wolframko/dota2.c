#ifndef D2_SYS_OBJECTIVES_742_CUH
#define D2_SYS_OBJECTIVES_742_CUH

#include "../../../include/dota2.h"
#include "../dota_modifiers.cuh"

#ifndef D2_REAL_STATE_TYPES_DEFINED
typedef enum {
    D2_RUNE_NONE = 0,
    D2_RUNE_WATER = 1,
    D2_RUNE_BOUNTY = 2,
    D2_RUNE_DOUBLE_DAMAGE = 3,
    D2_RUNE_HASTE = 4,
    D2_RUNE_REGENERATION = 5,
    D2_RUNE_INVISIBILITY = 6,
    D2_RUNE_ARCANE = 7,
    D2_RUNE_SHIELD = 8,
    D2_RUNE_ILLUSION = 9,
    D2_RUNE_WISDOM = 10
} D2RuneType742;

enum {
    D2_OBJ_BOUNTY_RADIANT, D2_OBJ_BOUNTY_DIRE,
    D2_OBJ_BOUNTY_TOP, D2_OBJ_BOUNTY_BOTTOM,
    D2_OBJ_RIVER_TOP, D2_OBJ_RIVER_BOTTOM,
    D2_OBJ_WISDOM_RADIANT, D2_OBJ_WISDOM_DIRE,
    D2_OBJ_RUNE_COUNT
};

enum {
    D2_OBJ_WATCHER_COUNT = 8,
    D2_OBJ_SITE_COUNT = 2,
    D2_RUNE_SPAWN_ILLUSIONS = 11,
    D2_RUNE_ILLUSION_COUNT = 2,
    D2_OBJ_LOTUS_CAP = 6
};

typedef struct { float x, y; } D2ObjPoint;

typedef struct {
    D2ObjPoint pos;
    uint8_t type;
    uint16_t bounty_count;
} D2RuneExt;

typedef struct {
    /* Absolute expiry times, indexed from D2_RUNE_DOUBLE_DAMAGE. */
    float expires_at[D2_RUNE_ILLUSION - D2_RUNE_DOUBLE_DAMAGE + 1];
} D2RuneBuff;

typedef struct {
    D2ObjPoint pos;
    uint8_t lotus_count;
} D2ObjLotusPool;

typedef struct {
    float x, y;
    float active_timer, disabled_timer;
    float transition_at;
    int8_t owner_team;
} D2ObjWatcher;

typedef struct {
    D2ObjPoint pos;
    uint8_t owner_team;
} D2ObjOutpost;

typedef struct {
    D2ObjPoint pos;
    float hp, max_hp;
    float barrier, max_barrier, barrier_regen;
    float armor, mr;
    float respawn_at;
    uint32_t death_count;
    uint8_t alive, side;
} D2ObjTormentor;

typedef enum {
    D2_OBJ_CHANNEL_NONE,
    D2_OBJ_CHANNEL_LOTUS,
    D2_OBJ_CHANNEL_GATE,
    D2_OBJ_CHANNEL_WATCHER_CAPTURE,
    D2_OBJ_CHANNEL_WATCHER_SABOTAGE,
    D2_OBJ_CHANNEL_OUTPOST
} D2ObjChannelKind;

typedef struct {
    float ends_at;
    uint8_t kind, site;
} D2ObjChannel;

typedef struct {
    D2RuneExt runes[D2_OBJ_RUNE_COUNT];
    D2RuneBuff rune_buffs[D2_MAX_HEROES];
    float shield_barrier[D2_MAX_HEROES];
    float reliable_gold[D2_MAX_HEROES]; /* Bounty credits already included in D2Hero::gold. */
    uint8_t has_shard[D2_MAX_HEROES];   /* Shared with inventory when embedded. */
    uint8_t has_bottle[D2_MAX_HEROES];  /* Retains ownership when legacy charges reach zero. */
    D2ObjLotusPool lotus_pools[D2_OBJ_SITE_COUNT];
    D2ObjPoint twin_gates[D2_OBJ_SITE_COUNT];
    float twin_gate_elevation[D2_OBJ_SITE_COUNT];
    D2ObjWatcher watchers[D2_OBJ_WATCHER_COUNT];
    D2ObjOutpost outposts[D2_OBJ_SITE_COUNT];
    D2ObjPoint tormentor_pits[D2_OBJ_SITE_COUNT]; /* 0 = daytime, 1 = nighttime. */
    D2ObjTormentor tormentor;
    D2ObjChannel channels[D2_MAX_HEROES];
    uint32_t lotus_pickups[D2_MAX_HEROES];
    float game_time;
    uint32_t rng_state;
    uint32_t next_river_spawn;
    uint8_t last_power_type, next_power_side;
} D2ObjectivesState;
#endif

#ifdef __cplusplus
static_assert(sizeof(D2ObjectivesState) <= 2048, "Objective state exceeds its per-match budget");
#endif

typedef struct {
    D2ObjPoint runes[D2_OBJ_RUNE_COUNT];
    D2ObjPoint lotus_pools[D2_OBJ_SITE_COUNT];
    D2ObjPoint twin_gates[D2_OBJ_SITE_COUNT];
    D2ObjPoint watchers[D2_OBJ_WATCHER_COUNT];
    D2ObjPoint outposts[D2_OBJ_SITE_COUNT];
    D2ObjPoint tormentor_pits[D2_OBJ_SITE_COUNT];
    float twin_gate_elevation[D2_OBJ_SITE_COUNT];
} D2ObjLayout742;

/* Synthetic defaults for Watchers, Outposts and Tormentor pits. A map loader
 * can supply its landmarks to d2_obj_init. */
D2_DEFINE_CONST_TABLE(D2ObjLayout742, D2_OBJ_LAYOUT_742, [1], {{
    {{-3900.0f, -1400.0f}, {3800.0f, 1300.0f},
     {-1640.0f, 984.0f}, {1180.0f, -1220.0f},
     {-1640.0f, 984.0f}, {1180.0f, -1220.0f},
     {-6500.0f, 3900.0f}, {6500.0f, -3900.0f}},
    {{-6450.0f, 4750.0f}, {6450.0f, -4750.0f}},
    {{-6250.0f, 6250.0f}, {6250.0f, -6250.0f}},
    {{-4100.0f, -3100.0f}, {-2400.0f, -3900.0f},
     {4100.0f, 3100.0f}, {2400.0f, 3900.0f},
     {-3350.0f, 1875.0f}, {3350.0f, -1875.0f},
     {-5450.0f, 5200.0f}, {5450.0f, -5200.0f}},
    {{-3050.0f, -4050.0f}, {3050.0f, 4050.0f}},
    {{7000.0f, -6500.0f}, {-7000.0f, 6500.0f}},
    {0.0f, 0.0f}
}})

D2_DEFINE_CONST_TABLE(float, D2_OBJ_POWER_DURATION, [7],
    {35.0f, 22.0f, 30.0f, 45.0f, 50.0f, 75.0f, 75.0f})

DOTA_HD void d2_obj_init(D2ObjectivesState *obj, uint32_t seed, const D2ObjLayout742 *layout) {
#ifdef __CUDA_ARCH__
    if (!layout) layout = &D2_OBJ_LAYOUT_742_DEV[0];
#else
    if (!layout) layout = &D2_OBJ_LAYOUT_742_HOST[0];
#endif
    uint8_t *bytes = (uint8_t *)obj;
    for (size_t i = 0; i < sizeof(*obj); ++i) bytes[i] = 0;

    for (int i = 0; i < D2_OBJ_RUNE_COUNT; ++i) {
        obj->runes[i].pos = layout->runes[i];
        if (i <= D2_OBJ_BOUNTY_BOTTOM) {
            obj->runes[i].type = D2_RUNE_BOUNTY;
            obj->runes[i].bounty_count = 1;
        }
    }
    for (int i = 0; i < D2_OBJ_SITE_COUNT; ++i) {
        obj->lotus_pools[i].pos = layout->lotus_pools[i];
        obj->twin_gates[i] = layout->twin_gates[i];
        obj->twin_gate_elevation[i] = layout->twin_gate_elevation[i];
        obj->outposts[i].pos = layout->outposts[i];
        obj->outposts[i].owner_team = (uint8_t)i;
        obj->tormentor_pits[i] = layout->tormentor_pits[i];
    }
    for (int i = 0; i < D2_OBJ_WATCHER_COUNT; ++i) {
        obj->watchers[i].x = layout->watchers[i].x;
        obj->watchers[i].y = layout->watchers[i].y;
        obj->watchers[i].owner_team = -1;
    }
    obj->tormentor.respawn_at = 1200.0f;
    obj->next_river_spawn = 1;
    obj->rng_state = seed ? seed : 0x6C8E9CF5u;
    obj->next_power_side = (uint8_t)(obj->rng_state & 1u);
}

DOTA_HD int d2_obj_in_range(float x, float y, D2ObjPoint pos, float radius) {
    float dx = x - pos.x;
    float dy = y - pos.y;
    return dx * dx + dy * dy <= radius * radius;
}

DOTA_HD int d2_obj_valid_team(int team) {
    return team == 0 || team == 1;
}

DOTA_HD int d2_obj_has_hero(const D2EnvState *env, int slot) {
    return slot >= 0 && slot < D2_MAX_HEROES &&
           env->heroes[slot].max_hp > 0.0f && d2_obj_valid_team(env->heroes[slot].team);
}

DOTA_HD void d2_obj_restore(D2Hero *hero, float hp, float mp) {
    hero->hp += hp;
    hero->mp += mp;
    if (hero->hp > hero->max_hp) hero->hp = hero->max_hp;
    if (hero->mp > hero->max_mp) hero->mp = hero->max_mp;
}

/* Inventory consumes one Healing Lotus before calling this effect. */
DOTA_HD void d2_obj_consume_healing_lotus(D2Hero *hero) {
    if (hero->alive) d2_obj_restore(hero, 125.0f, 125.0f);
}

DOTA_HD void d2_obj_refill_bottle(D2ObjectivesState *obj, D2Hero *hero, int slot, int charges) {
    if (hero->items[5] > 0) obj->has_bottle[slot] = 1;
    if (!obj->has_bottle[slot]) return;
    int total = hero->items[5] + charges;
    hero->items[5] = total < 3 ? total : 3;
}

DOTA_HD float d2_obj_power_duration(int type) {
    if (type < D2_RUNE_DOUBLE_DAMAGE || type > D2_RUNE_ILLUSION) return 0.0f;
#ifdef __CUDA_ARCH__
    return D2_OBJ_POWER_DURATION_DEV[type - D2_RUNE_DOUBLE_DAMAGE];
#else
    return D2_OBJ_POWER_DURATION_HOST[type - D2_RUNE_DOUBLE_DAMAGE];
#endif
}

DOTA_HD int d2_obj_rune_active(const D2ObjectivesState *obj, int slot, int type) {
    return slot >= 0 && slot < D2_MAX_HEROES &&
           type >= D2_RUNE_DOUBLE_DAMAGE && type <= D2_RUNE_ILLUSION &&
           obj->rune_buffs[slot].expires_at[type - D2_RUNE_DOUBLE_DAMAGE] > obj->game_time;
}

DOTA_HD float d2_obj_rune_attack_bonus(const D2ObjectivesState *obj, int slot, float base_damage) {
    return d2_obj_rune_active(obj, slot, D2_RUNE_DOUBLE_DAMAGE) ? base_damage * 0.80f : 0.0f;
}

DOTA_HD float d2_obj_rune_spell_amp(const D2ObjectivesState *obj, int slot) {
    return d2_obj_rune_active(obj, slot, D2_RUNE_DOUBLE_DAMAGE) ? 0.15f : 0.0f;
}

/* Pass movement speed after slows. Haste overrides it while active. */
DOTA_HD float d2_obj_rune_move_speed(const D2ObjectivesState *obj, int slot, float speed) {
    return d2_obj_rune_active(obj, slot, D2_RUNE_HASTE) ? 550.0f : speed;
}

DOTA_HD float d2_obj_rune_cooldown_mana_multiplier(const D2ObjectivesState *obj, int slot) {
    return d2_obj_rune_active(obj, slot, D2_RUNE_ARCANE) ? 0.75f : 1.0f;
}

DOTA_HD void d2_obj_on_attack_or_cast(D2ObjectivesState *obj, int slot) {
    if (slot < 0 || slot >= D2_MAX_HEROES) return;
    obj->rune_buffs[slot].expires_at[D2_RUNE_INVISIBILITY - D2_RUNE_DOUBLE_DAMAGE] = 0.0f;
}

/* Called after ordinary damage mitigation. Returns damage remaining for HP. */
DOTA_HD float d2_obj_on_hero_damage(D2ObjectivesState *obj, int slot, float damage,
                                    int from_hero_or_roshan) {
    if (damage <= 0.0f) return 0.0f;
    if (slot < 0 || slot >= D2_MAX_HEROES) return damage;
    if (d2_obj_rune_active(obj, slot, D2_RUNE_INVISIBILITY)) damage *= 0.75f;
    if (d2_obj_rune_active(obj, slot, D2_RUNE_SHIELD)) {
        float *barrier = &obj->shield_barrier[slot];
        float absorbed = damage < *barrier ? damage : *barrier;
        *barrier -= absorbed;
        damage -= absorbed;
    }
    if (damage > 0.0f && from_hero_or_roshan) {
        obj->rune_buffs[slot].expires_at[D2_RUNE_REGENERATION - D2_RUNE_DOUBLE_DAMAGE] = 0.0f;
    }
    return damage;
}

typedef void (*D2ObjGrantXp)(D2Hero *, float);

/* The optional XP hook lets the simulation apply level-ups when it credits XP.
 * With no hook, XP is credited directly. Returns the rune type or an illusion event. */
DOTA_HD_NOINLINE int d2_obj_pickup_rune(D2ObjectivesState *obj, D2EnvState *env, int slot,
                              int rune_index, D2ObjGrantXp grant_xp) {
    if (!d2_obj_has_hero(env, slot) || rune_index < 0 || rune_index >= D2_OBJ_RUNE_COUNT)
        return D2_RUNE_NONE;
    D2Hero *hero = &env->heroes[slot];
    D2RuneExt *rune = &obj->runes[rune_index];
    int type = rune->type;
    if (!hero->alive || type == D2_RUNE_NONE ||
        !d2_obj_in_range(hero->x, hero->y, rune->pos, 150.0f)) return D2_RUNE_NONE;

    if (type == D2_RUNE_BOUNTY) {
        if (--rune->bounty_count == 0) rune->type = D2_RUNE_NONE;
        float gold = 36.0f + 9.0f * (float)(int)(obj->game_time / 180.0f);
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (!d2_obj_has_hero(env, i) || env->heroes[i].team != hero->team) continue;
            env->heroes[i].gold += gold;
            obj->reliable_gold[i] += gold;
        }
        d2_obj_refill_bottle(obj, hero, slot, 3);
    } else if (type == D2_RUNE_WATER) {
        rune->type = D2_RUNE_NONE;
        d2_obj_restore(hero, 40.0f, 80.0f);
        d2_obj_refill_bottle(obj, hero, slot, 2);
    } else if (type == D2_RUNE_WISDOM) {
        rune->type = D2_RUNE_NONE;
        int lowest = -1;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            const D2Hero *ally = &env->heroes[i];
            if (i == slot || !d2_obj_has_hero(env, i) || ally->team != hero->team) continue;
            if (lowest < 0 || ally->level < env->heroes[lowest].level ||
                (ally->level == env->heroes[lowest].level && ally->xp < env->heroes[lowest].xp))
                lowest = i;
        }
        float xp = 280.0f * (float)(int)(obj->game_time / 420.0f);
        if (grant_xp) {
            grant_xp(hero, xp);
            if (lowest >= 0) grant_xp(&env->heroes[lowest], xp);
        } else {
            hero->xp += xp;
            if (lowest >= 0) env->heroes[lowest].xp += xp;
        }
    } else if (type >= D2_RUNE_DOUBLE_DAMAGE && type <= D2_RUNE_ILLUSION) {
        rune->type = D2_RUNE_NONE;
        obj->rune_buffs[slot].expires_at[type - D2_RUNE_DOUBLE_DAMAGE] =
            obj->game_time + d2_obj_power_duration(type);
        if (type == D2_RUNE_SHIELD) obj->shield_barrier[slot] = hero->max_hp * 0.50f;
        if (type == D2_RUNE_ILLUSION) return D2_RUNE_SPAWN_ILLUSIONS;
    } else return D2_RUNE_NONE;
    return type;
}

DOTA_HD void d2_obj_spawn_river_runes(D2ObjectivesState *obj, uint32_t period) {
    if (period <= 2) {
        obj->runes[D2_OBJ_RIVER_TOP].type = D2_RUNE_WATER;
        obj->runes[D2_OBJ_RIVER_BOTTOM].type = D2_RUNE_WATER;
        return;
    }
    int choices = obj->last_power_type == D2_RUNE_NONE ? 7 : 6;
    int type = D2_RUNE_DOUBLE_DAMAGE +
               (int)(d2_mod_xorshift32(&obj->rng_state) % (uint32_t)choices);
    if (obj->last_power_type != D2_RUNE_NONE && type >= obj->last_power_type) ++type;
    obj->runes[D2_OBJ_RIVER_TOP].type = D2_RUNE_NONE;
    obj->runes[D2_OBJ_RIVER_BOTTOM].type = D2_RUNE_NONE;
    obj->runes[D2_OBJ_RIVER_TOP + obj->next_power_side].type = (uint8_t)type;
    obj->last_power_type = (uint8_t)type;
    obj->next_power_side ^= 1u;
}

DOTA_HD int d2_obj_watcher_sees_point(const D2ObjectivesState *obj, int team, float px, float py) {
    if (!d2_obj_valid_team(team)) return 0;
    for (int i = 0; i < D2_OBJ_WATCHER_COUNT; ++i) {
        const D2ObjWatcher *watcher = &obj->watchers[i];
        D2ObjPoint pos = {watcher->x, watcher->y};
        if (watcher->owner_team == team && watcher->active_timer > 0.0f &&
            d2_obj_in_range(px, py, pos, 800.0f)) return 1;
    }
    return 0;
}

DOTA_HD int d2_obj_outpost_sees_point(const D2ObjectivesState *obj, int team, float px, float py) {
    if (!d2_obj_valid_team(team)) return 0;
    for (int i = 0; i < D2_OBJ_SITE_COUNT; ++i) {
        const D2ObjOutpost *outpost = &obj->outposts[i];
        if (outpost->owner_team == team && d2_obj_in_range(px, py, outpost->pos, 700.0f)) return 1;
    }
    return 0;
}

DOTA_HD int d2_obj_outpost_tp_target(const D2ObjectivesState *obj, int team, int site,
                                     float *x, float *y) {
    if (!d2_obj_valid_team(team) || site < 0 || site >= D2_OBJ_SITE_COUNT ||
        obj->outposts[site].owner_team != team) return 0;
    *x = obj->outposts[site].pos.x;
    *y = obj->outposts[site].pos.y;
    return 1;
}

DOTA_HD int d2_obj_enemy_t2_down(const D2EnvState *env, int team) {
    for (int i = 0; i < env->num_towers; ++i) {
        const D2Tower *tower = &env->towers[i];
        if (tower->tier == 2 && tower->team == (team ^ 1) && !tower->alive) return 1;
    }
    return 0;
}

DOTA_HD int d2_obj_channel_eligible(const D2ObjectivesState *obj, const D2EnvState *env,
                                     int slot, int site, int kind) {
    if (!d2_obj_has_hero(env, slot)) return 0;
    const D2Hero *hero = &env->heroes[slot];
    if (!hero->alive || hero->stun_timer > 0.0f || hero->silence_timer > 0.0f) return 0;
    D2ModAggStats mods = d2_mod_aggregate(&env->ext.mods[slot]);
    if (mods.state_mask & (D2_STATE_STUNNED | D2_STATE_SILENCED | D2_STATE_HEXED)) return 0;
    switch (kind) {
    case D2_OBJ_CHANNEL_LOTUS:
        return obj->lotus_pools[site].lotus_count > 0 &&
               d2_obj_in_range(hero->x, hero->y, obj->lotus_pools[site].pos, 250.0f);
    case D2_OBJ_CHANNEL_GATE:
        return hero->mp >= 75.0f && d2_obj_in_range(hero->x, hero->y, obj->twin_gates[site], 300.0f);
    case D2_OBJ_CHANNEL_WATCHER_CAPTURE:
    case D2_OBJ_CHANNEL_WATCHER_SABOTAGE: {
        const D2ObjWatcher *watcher = &obj->watchers[site];
        D2ObjPoint pos = {watcher->x, watcher->y};
        int capturable = watcher->owner_team == -1 && watcher->disabled_timer <= 0.0f;
        int sabotagable = watcher->active_timer > 0.0f && watcher->owner_team != hero->team;
        return (kind == D2_OBJ_CHANNEL_WATCHER_CAPTURE ? capturable : sabotagable) &&
               d2_obj_in_range(hero->x, hero->y, pos, 250.0f);
    }
    case D2_OBJ_CHANNEL_OUTPOST:
        return obj->outposts[site].owner_team != hero->team &&
               d2_obj_in_range(hero->x, hero->y, obj->outposts[site].pos, 250.0f) &&
               d2_obj_enemy_t2_down(env, hero->team);
    default:
        return 0;
    }
}

DOTA_HD void d2_obj_stop_hero(D2Hero *hero) {
    hero->moving = 0;
    hero->move_tx = hero->x;
    hero->move_ty = hero->y;
    hero->attack_target_kind = 0;
    hero->attack_target_idx = -1;
    hero->attack_windup = 0.0f;
    hero->cast_ability = 0;
    hero->cast_windup = 0.0f;
}

DOTA_HD int d2_obj_start_channel(D2ObjectivesState *obj, D2EnvState *env, int slot,
                                 int site, int kind, float duration) {
    if (slot < 0 || slot >= D2_MAX_HEROES || obj->channels[slot].kind != D2_OBJ_CHANNEL_NONE ||
        !d2_obj_channel_eligible(obj, env, slot, site, kind)) return 0;
    D2ObjChannel *channel = &obj->channels[slot];
    channel->ends_at = obj->game_time + duration;
    channel->kind = (uint8_t)kind;
    channel->site = (uint8_t)site;
    d2_obj_stop_hero(&env->heroes[slot]);
    return 1;
}

/* Start one lotus collection. Drain completed pickups for inventory with
 * d2_obj_take_lotus_pickups. */
DOTA_HD int d2_obj_interact_lotus(D2ObjectivesState *obj, D2EnvState *env, int slot, int site) {
    return site >= 0 && site < D2_OBJ_SITE_COUNT &&
           d2_obj_start_channel(obj, env, slot, site, D2_OBJ_CHANNEL_LOTUS, 1.0f);
}

DOTA_HD uint32_t d2_obj_take_lotus_pickups(D2ObjectivesState *obj, int slot) {
    if (slot < 0 || slot >= D2_MAX_HEROES) return 0;
    uint32_t count = obj->lotus_pickups[slot];
    obj->lotus_pickups[slot] = 0;
    return count;
}

DOTA_HD int d2_obj_interact_twin_gate(D2ObjectivesState *obj, D2EnvState *env, int slot, int site) {
    return site >= 0 && site < D2_OBJ_SITE_COUNT &&
           d2_obj_start_channel(obj, env, slot, site, D2_OBJ_CHANNEL_GATE, 3.0f);
}

DOTA_HD int d2_obj_interact_watcher(D2ObjectivesState *obj, D2EnvState *env, int slot, int site) {
    if (site < 0 || site >= D2_OBJ_WATCHER_COUNT) return 0;
    int kind = obj->watchers[site].owner_team == -1 ?
        D2_OBJ_CHANNEL_WATCHER_CAPTURE : D2_OBJ_CHANNEL_WATCHER_SABOTAGE;
    return d2_obj_start_channel(obj, env, slot, site, kind, 1.5f);
}

DOTA_HD int d2_obj_interact_outpost(D2ObjectivesState *obj, D2EnvState *env, int slot, int site) {
    return site >= 0 && site < D2_OBJ_SITE_COUNT &&
           d2_obj_start_channel(obj, env, slot, site, D2_OBJ_CHANNEL_OUTPOST, 4.0f);
}

DOTA_HD void d2_obj_interrupt_channel(D2ObjectivesState *obj, int slot) {
    if (slot >= 0 && slot < D2_MAX_HEROES) obj->channels[slot].kind = D2_OBJ_CHANNEL_NONE;
}

DOTA_HD void d2_obj_complete_channel(D2ObjectivesState *obj, D2Hero *hero, int slot) {
    D2ObjChannel *channel = &obj->channels[slot];
    int site = channel->site;
    switch (channel->kind) {
    case D2_OBJ_CHANNEL_LOTUS:
        --obj->lotus_pools[site].lotus_count;
        ++obj->lotus_pickups[slot];
        break;
    case D2_OBJ_CHANNEL_GATE:
        hero->mp -= 75.0f;
        hero->x = obj->twin_gates[site ^ 1].x;
        hero->y = obj->twin_gates[site ^ 1].y;
        hero->z = obj->twin_gate_elevation[site ^ 1];
        hero->tp_channel = 0.0f;
        d2_obj_stop_hero(hero);
        break;
    case D2_OBJ_CHANNEL_WATCHER_CAPTURE:
        obj->watchers[site].owner_team = (int8_t)hero->team;
        obj->watchers[site].active_timer = 420.0f;
        obj->watchers[site].transition_at = obj->game_time + 420.0f;
        break;
    case D2_OBJ_CHANNEL_WATCHER_SABOTAGE:
        obj->watchers[site].owner_team = -1;
        obj->watchers[site].active_timer = 0.0f;
        obj->watchers[site].disabled_timer = 120.0f;
        obj->watchers[site].transition_at = obj->game_time + 120.0f;
        break;
    case D2_OBJ_CHANNEL_OUTPOST:
        obj->outposts[site].owner_team = hero->team;
        break;
    default:
        break;
    }
    channel->kind = D2_OBJ_CHANNEL_NONE;
}

DOTA_HD_NOINLINE void d2_obj_advance(D2ObjectivesState *obj, D2EnvState *env, float now) {
    float previous = obj->game_time;
    obj->game_time = now;

    int bounty_periods = (int)(now / 180.0f) - (int)(previous / 180.0f);
    if (bounty_periods > 0) {
        for (int i = 0; i < D2_OBJ_SITE_COUNT; ++i) {
            D2RuneExt *rune = &obj->runes[D2_OBJ_BOUNTY_RADIANT + i];
            rune->type = D2_RUNE_BOUNTY;
            int bounties = rune->bounty_count + bounty_periods;
            rune->bounty_count = (uint16_t)(bounties < UINT16_MAX ? bounties : UINT16_MAX);
            int count = obj->lotus_pools[i].lotus_count + bounty_periods;
            obj->lotus_pools[i].lotus_count = (uint8_t)(count < D2_OBJ_LOTUS_CAP ? count : D2_OBJ_LOTUS_CAP);
        }
    }
    uint32_t river_period = (uint32_t)(now / 120.0f);
    while (obj->next_river_spawn <= river_period) {
        d2_obj_spawn_river_runes(obj, obj->next_river_spawn++);
    }
    if ((int)(now / 420.0f) > (int)(previous / 420.0f)) {
        obj->runes[D2_OBJ_WISDOM_RADIANT].type = D2_RUNE_WISDOM;
        obj->runes[D2_OBJ_WISDOM_DIRE].type = D2_RUNE_WISDOM;
    }

    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *hero = &env->heroes[i];
        D2RuneBuff *buff = &obj->rune_buffs[i];
        if (!hero->alive) {
            uint8_t *bytes = (uint8_t *)buff;
            for (size_t j = 0; j < sizeof(*buff); ++j) bytes[j] = 0;
        } else {
            float regen_end = buff->expires_at[D2_RUNE_REGENERATION - D2_RUNE_DOUBLE_DAMAGE];
            float regen_time = (now < regen_end ? now : regen_end) - previous;
            if (regen_time > 0.0f)
                d2_obj_restore(hero, hero->max_hp * 0.06f * regen_time,
                               hero->max_mp * 0.06f * regen_time);
        }
        if (buff->expires_at[D2_RUNE_SHIELD - D2_RUNE_DOUBLE_DAMAGE] <= now)
            obj->shield_barrier[i] = 0.0f;
        if (hero->items[5] > 0) obj->has_bottle[i] = 1;
    }
    for (int i = 0; i < D2_OBJ_WATCHER_COUNT; ++i) {
        D2ObjWatcher *watcher = &obj->watchers[i];
        float remaining = watcher->transition_at - now;
        if (remaining <= 0.0f) {
            watcher->owner_team = -1;
            watcher->active_timer = 0.0f;
            watcher->disabled_timer = 0.0f;
        } else if (watcher->owner_team >= 0) {
            watcher->active_timer = remaining;
        } else {
            watcher->disabled_timer = remaining;
        }
    }

    D2ObjTormentor *tormentor = &obj->tormentor;
    if (tormentor->alive) {
        tormentor->barrier += tormentor->barrier_regen * (now - previous);
        if (tormentor->barrier > tormentor->max_barrier) tormentor->barrier = tormentor->max_barrier;
    } else if (now >= tormentor->respawn_at) {
        tormentor->alive = 1;
        tormentor->hp = tormentor->max_hp = 1.0f;
        tormentor->max_barrier = tormentor->barrier = 2500.0f + 200.0f * tormentor->death_count;
        tormentor->barrier_regen = 100.0f + 100.0f * tormentor->death_count;
        tormentor->armor = 20.0f;
        tormentor->mr = 0.55f;
    }
    if (tormentor->alive) {
        tormentor->side = (uint8_t)((uint32_t)(now / 300.0f) & 1u);
        tormentor->pos = obj->tormentor_pits[tormentor->side];
    }
}

/* Tick after updating hero status. Completing channels in timestamp order
 * keeps resource counts and cooldowns consistent when advancing several ticks. */
DOTA_HD_NOINLINE void d2_obj_tick(D2ObjectivesState *obj, D2EnvState *env) {
    float now = env->game_time;
    if (now < obj->game_time) return;
    for (;;) {
        float next = now;
        for (int slot = 0; slot < D2_MAX_HEROES; ++slot) {
            D2ObjChannel *channel = &obj->channels[slot];
            if (channel->kind == D2_OBJ_CHANNEL_NONE) continue;
            const D2Hero *hero = &env->heroes[slot];
            if (hero->moving || !d2_obj_channel_eligible(obj, env, slot, channel->site, channel->kind)) {
                channel->kind = D2_OBJ_CHANNEL_NONE;
            } else if (channel->ends_at < next) {
                next = channel->ends_at;
            }
        }
        d2_obj_advance(obj, env, next);
        for (int slot = 0; slot < D2_MAX_HEROES; ++slot) {
            D2ObjChannel *channel = &obj->channels[slot];
            if (channel->kind == D2_OBJ_CHANNEL_NONE || channel->ends_at > next) continue;
            if (d2_obj_channel_eligible(obj, env, slot, channel->site, channel->kind))
                d2_obj_complete_channel(obj, &env->heroes[slot], slot);
            else
                channel->kind = D2_OBJ_CHANNEL_NONE;
        }
        if (next == now) return;
    }
}

typedef struct {
    float reflected_magic_per_hero;
    uint16_t reflected_hero_mask;
    uint8_t killed;
    int8_t shard_recipient;
} D2ObjTormentorHit;

typedef void (*D2ObjDealMagicDamage)(D2EnvState *, int, float);

DOTA_HD int d2_obj_tormentor_reward(D2ObjectivesState *obj, D2EnvState *env, int attacker,
                                    const float net_worth[D2_MAX_HEROES]) {
    int team = env->heroes[attacker].team;
    env->heroes[attacker].gold += 250.0f;
    int eligible = -1;
    int allies_with_shard = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (!d2_obj_has_hero(env, i) || env->heroes[i].team != team) continue;
        if (obj->has_shard[i]) {
            ++allies_with_shard;
        } else if (eligible < 0 || net_worth[i] < net_worth[eligible]) {
            eligible = i;
        }
    }
    if (eligible >= 0) {
        obj->has_shard[eligible] = 1;
    } else if (allies_with_shard == 5) {
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (d2_obj_has_hero(env, i) && env->heroes[i].team == team) env->heroes[i].gold += 280.0f;
        }
    }
    return eligible;
}

/* The optional combat hook receives raw magical damage once per recipient.
 * Without the hook, the returned packet can be dispatched by the caller.
 * Player net worth is supplied by the economy, including dead allies. */
DOTA_HD_NOINLINE D2ObjTormentorHit d2_obj_damage_tormentor(D2ObjectivesState *obj, D2EnvState *env,
                                                int attacker, float raw_damage, int damage_type,
                                                const float net_worth[D2_MAX_HEROES],
                                                D2ObjDealMagicDamage reflect) {
    D2ObjTormentorHit hit = {0.0f, 0, 0, -1};
    D2ObjTormentor *tormentor = &obj->tormentor;
    if (!tormentor->alive || raw_damage <= 0.0f || !d2_obj_has_hero(env, attacker)) return hit;

    int targets = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *hero = &env->heroes[i];
        if (d2_obj_has_hero(env, i) && hero->alive &&
            d2_obj_in_range(hero->x, hero->y, tormentor->pos, 1200.0f)) {
            hit.reflected_hero_mask |= (uint16_t)(1u << i);
            ++targets;
        }
    }
    if (targets > 0)
        hit.reflected_magic_per_hero = (0.90f + 0.10f * tormentor->death_count) * raw_damage / targets;

    float damage = raw_damage;
    if (damage_type == D2_DMG_PHYSICAL) damage /= 1.0f + 0.06f * tormentor->armor;
    if (damage_type == D2_DMG_MAGICAL) damage *= 1.0f - tormentor->mr;
    float blocked = damage < tormentor->barrier ? damage : tormentor->barrier;
    tormentor->barrier -= blocked;
    tormentor->hp -= damage - blocked;
    if (tormentor->hp <= 0.0f) {
        tormentor->hp = 0.0f;
        tormentor->alive = 0;
        tormentor->respawn_at = obj->game_time + 600.0f;
        ++tormentor->death_count;
        hit.killed = 1;
        hit.shard_recipient = (int8_t)d2_obj_tormentor_reward(obj, env, attacker, net_worth);
    }
    if (reflect) {
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (hit.reflected_hero_mask & (1u << i)) reflect(env, i, hit.reflected_magic_per_hero);
        }
    }
    return hit;
}

#endif
