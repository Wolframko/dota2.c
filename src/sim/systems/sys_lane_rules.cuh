#ifndef D2_SYS_LANE_RULES_CUH
#define D2_SYS_LANE_RULES_CUH

#include "../../include/dota2.h"
#include <math.h>

/* Zero initialization starts a match. Clear creep metadata when reusing a
 * slot. Creep AI publishes its attack target using D2Hero's kind/index codes. */
#ifndef D2_REAL_STATE_TYPES_DEFINED
typedef struct {
    uint8_t target_kind, target_idx;
    uint8_t flags;
} D2LaneCreep;
enum { D2_LANE_SIEGE = 1, D2_LANE_INVULN = 2 };

typedef struct {
    uint64_t tree_cut_mask[32];
    int16_t cut_tree_idx[64];
    float cut_tree_timer[64];
    float hero_aggro_cd[D2_MAX_HEROES];
    float reliable_gold[D2_MAX_HEROES];
    float unreliable_gold[D2_MAX_HEROES];
    float forced_night_timer;
    uint16_t assist_ticks[D2_MAX_HEROES][D2_MAX_HEROES]; /* [attacker][victim] */
    uint8_t kill_streak[D2_MAX_HEROES];
    uint8_t is_night, forced_night;
    uint8_t cut_count;
    uint8_t camp_stack_count[D2_MAX_CAMPS];
    D2LaneCreep creep[D2_MAX_CREEPS];
} D2LaneRulesState;
#endif
static_assert(sizeof(D2LaneRulesState) <= 1200, "Lane state budget exceeded");

DOTA_HD float d2_lane_dist2(float x, float y, float tx, float ty) {
    float dx = tx - x, dy = ty - y;
    return dx * dx + dy * dy;
}

/* Keep integral tick durations on the 30 Hz grid even after 9000 steps. */
DOTA_HD float d2_lane_countdown(float seconds, float dt) {
    if (seconds <= dt) return 0.0f;
    if (dt == D2_DT) {
        float ticks = seconds * D2_TICK_HZ;
        float whole = roundf(ticks);
        if (fabsf(ticks - whole) < 0.001f) return (whole - 1.0f) / D2_TICK_HZ;
    }
    return seconds - dt;
}

DOTA_HD int d2_lane_is_night(const D2LaneRulesState *lr, float game_time) {
    return lr->forced_night_timer > 0.0f || (game_time >= 0 && ((int)(game_time / 300.0f) & 1));
}

DOTA_HD float d2_lane_hero_vision_radius(const D2LaneRulesState *lr, float vis_day, float vis_night) {
    return (lr->is_night || lr->forced_night_timer > 0) ? vis_night : vis_day;
}

/* Once per simulation tick, before processing new orders and damage. */
DOTA_HD void d2_lane_tick(D2LaneRulesState *lr, float game_time) {
    lr->forced_night_timer = d2_lane_countdown(lr->forced_night_timer, D2_DT);
    lr->forced_night = (lr->forced_night_timer > 0);
    lr->is_night = (uint8_t)d2_lane_is_night(lr, game_time);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        lr->hero_aggro_cd[i] = d2_lane_countdown(lr->hero_aggro_cd[i], D2_DT);
        for (int j = 0; j < D2_MAX_HEROES; ++j)
            if (lr->assist_ticks[i][j]) --lr->assist_ticks[i][j];
    }
}

DOTA_HD int d2_lane_trigger_creep_aggro(D2EnvState *env, D2LaneRulesState *lr,
                                         int attacker_slot, const D2Action *order) {
    if ((unsigned)attacker_slot >= D2_MAX_HEROES || order->cmd != D2_CMD_ATTACK_HERO ||
        (unsigned)order->target_idx >= D2_MAX_HEROES || lr->hero_aggro_cd[attacker_slot] > 0) return 0;
    const D2Hero *a = &env->heroes[attacker_slot], *v = &env->heroes[order->target_idx];
    if (!a->alive || !v->alive || a->team == v->team || !(a->vis_mask & (1u << v->team))) return 0;
    int pulled = 0;
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        D2Creep *c = &env->creeps[i];
        if (!c->alive || c->is_neutral || c->team != v->team ||
            d2_lane_dist2(c->x, c->y, a->x, a->y) > 500.0f * 500.0f) continue;
        c->aggro_hero = attacker_slot;
        c->aggro_timer = 2.3f;
        ++pulled;
    }
    lr->hero_aggro_cd[attacker_slot] = 3.0f;
    return pulled;
}

DOTA_HD int d2_lane_roll_uphill_miss(uint32_t *rng_state, float proj_speed,
                                     float src_z, float dst_z, int has_true_strike) {
    if (!(proj_speed > 0 && src_z + 32.0f < dst_z) || has_true_strike) return 0;
    *rng_state = *rng_state * 1664525u + 1013904223u;
    return *rng_state < 0x40000000u;
}

/* Towers retain a valid lock even if an enemy enters a higher priority tier. */
DOTA_HD int d2_lane_tower_valid(const D2EnvState *env, const D2Tower *t,
                                const D2LaneRulesState *lr, int kind, int idx) {
    float range2 = t->attack_range * t->attack_range;
    if (kind == 2 && (unsigned)idx < D2_MAX_CREEPS) {
        const D2Creep *c = &env->creeps[idx];
        return c->alive && !c->is_neutral && c->team != t->team &&
               !(lr && (lr->creep[idx].flags & D2_LANE_INVULN)) &&
               d2_lane_dist2(t->x, t->y, c->x, c->y) <= range2;
    }
    if (kind != 1 || (unsigned)idx >= D2_MAX_HEROES) return 0;
    const D2Hero *h = &env->heroes[idx];
    if (!h->alive || h->team == t->team || h->aegis_reincarnate_timer > 0 ||
        d2_lane_dist2(t->x, t->y, h->x, h->y) > range2) return 0;
    for (int m = 0; m < D2_MAX_MODS_PER_HERO; ++m) {
        const D2Modifier *mod = &env->ext.mods[idx].mods[m];
        if (mod->active && (mod->state_mask & D2_STATE_INVULN)) return 0;
    }
    return 1;
}

DOTA_HD int d2_lane_tower_priority(const D2EnvState *env, int ti, int kind, int idx,
                                   int is_hero, int siege) {
    int team = env->towers[ti].team;
    if (kind == 3 && idx == ti) return 2;
    if (siege) return 6;
    if (kind == 1 && (unsigned)idx < D2_MAX_HEROES && env->heroes[idx].alive &&
        env->heroes[idx].team == team) return 1;
    if ((kind == 2 && (unsigned)idx < D2_MAX_CREEPS && env->creeps[idx].alive &&
         env->creeps[idx].team == team) ||
        (kind == 3 && (unsigned)idx < D2_MAX_TOWERS && env->towers[idx].alive &&
         env->towers[idx].team == team) ||
        (kind == 5 && (unsigned)idx < D2_MAX_HEROES && env->couriers[idx].alive &&
         env->couriers[idx].team == team) ||
        (kind == 6 && (unsigned)idx < D2_MAX_BARRACKS && env->barracks[idx].alive &&
         env->barracks[idx].team == team)) return 3;
    return is_hero ? 5 : 4;
}

DOTA_HD_NOINLINE int d2_lane_select_tower_target(D2EnvState *env, int ti,
                                         const D2LaneRulesState *lr = 0, int exclude_hero = -1) {
    if ((unsigned)ti >= D2_MAX_TOWERS) return 0;
    D2Tower *t = &env->towers[ti];
    int valid = t->alive && d2_lane_tower_valid(env, t, lr, t->target_kind, t->target_idx);
    if (valid && !(t->target_kind == 1 && t->target_idx == exclude_hero)) return t->target_kind;
    if (!valid) { t->target_kind = 0; t->target_idx = -1; }
    if (!t->alive) return 0;
    int best = 7;
    float nearest = 0;
    for (int n = 0; n < D2_MAX_HEROES + D2_MAX_CREEPS; ++n) {
        int hero = n < D2_MAX_HEROES;
        int idx = hero ? n : n - D2_MAX_HEROES;
        if ((hero && idx == exclude_hero) || !d2_lane_tower_valid(env, t, lr, hero ? 1 : 2, idx)) continue;
        int kind, target, siege = 0;
        float dist2;
        if (hero) {
            const D2Hero *h = &env->heroes[idx];
            kind = h->attack_target_kind;
            target = h->attack_target_idx;
            dist2 = d2_lane_dist2(t->x, t->y, h->x, h->y);
        } else {
            const D2Creep *c = &env->creeps[idx];
            kind = lr ? lr->creep[idx].target_kind : 0;
            target = lr ? lr->creep[idx].target_idx : 0;
            siege = lr && (lr->creep[idx].flags & D2_LANE_SIEGE);
            if (c->aggro_timer > 0) { kind = 1; target = c->aggro_hero; }
            dist2 = d2_lane_dist2(t->x, t->y, c->x, c->y);
        }
        int priority = d2_lane_tower_priority(env, ti, kind, target, hero, siege);
        if (priority < best || (priority == best && dist2 < nearest)) {
            best = priority;
            nearest = dist2;
            t->target_kind = hero ? 1 : 2;
            t->target_idx = idx;
        }
    }
    return t->target_kind;
}

/* Call after recording the A-click as the hero's current attack order. */
DOTA_HD int d2_lane_tower_deaggro(D2EnvState *env, int ti, int hero_slot,
                                   const D2LaneRulesState *lr = 0) {
    if ((unsigned)ti >= D2_MAX_TOWERS || (unsigned)hero_slot >= D2_MAX_HEROES) return 0;
    const D2Tower *t = &env->towers[ti];
    const D2Hero *h = &env->heroes[hero_slot];
    if (!t->alive || !h->alive || t->target_kind != 1 || t->target_idx != hero_slot ||
        h->attack_target_kind != 2 || (unsigned)h->attack_target_idx >= D2_MAX_CREEPS) return 0;
    const D2Creep *c = &env->creeps[h->attack_target_idx];
    if (!c->alive || c->is_neutral || c->team != h->team ||
        d2_lane_dist2(t->x, t->y, c->x, c->y) > t->attack_range * t->attack_range) return 0;
    d2_lane_select_tower_target(env, ti, lr, hero_slot);
    return t->target_kind && (t->target_kind != 1 || t->target_idx != hero_slot);
}

DOTA_HD int d2_lane_tree_is_alive(const D2MapData *map, const D2LaneRulesState *lr, int idx) {
    return (unsigned)idx < map->num_trees && (unsigned)idx < D2_MAX_TREES &&
           !(lr->tree_cut_mask[idx >> 6] & (1ull << (idx & 63)));
}

/* A full pool rejects the cut. No stump can be left without a regrow timer. */
DOTA_HD int d2_lane_cut_tree(const D2MapData *map, D2LaneRulesState *lr, int idx) {
    if (lr->cut_count >= 64 || !d2_lane_tree_is_alive(map, lr, idx)) return 0;
    int slot = lr->cut_count++;
    lr->tree_cut_mask[idx >> 6] |= 1ull << (idx & 63);
    lr->cut_tree_idx[slot] = (int16_t)idx;
    lr->cut_tree_timer[slot] = 300.0f;
    return 1;
}

DOTA_HD int d2_lane_cut_trees_in_radius(const D2MapData *map, D2LaneRulesState *lr,
                                         float x, float y, float radius) {
    if (radius < 0) return 0;
    int count = 0;
    for (unsigned i = 0; i < map->num_trees && i < D2_MAX_TREES && lr->cut_count < 64; ++i)
        if (d2_lane_dist2(x, y, map->tree_x[i], map->tree_y[i]) <= radius * radius)
            count += d2_lane_cut_tree(map, lr, (int)i);
    return count;
}

DOTA_HD void d2_lane_tick_trees(const D2MapData *map, D2LaneRulesState *lr,
                                 const D2EnvState *env, float dt = D2_DT) {
    for (int i = lr->cut_count - 1; i >= 0; --i) {
        lr->cut_tree_timer[i] = d2_lane_countdown(lr->cut_tree_timer[i], dt);
        if (lr->cut_tree_timer[i] > 0) continue;
        int idx = lr->cut_tree_idx[i];
        int occupied = 0;
        for (int j = 0; j < D2_MAX_HEROES; ++j) {
            const D2Hero *h = &env->heroes[j];
            if (h->alive && d2_lane_dist2(h->x, h->y, map->tree_x[idx], map->tree_y[idx]) <= 64*64) {
                occupied = 1;
                break;
            }
        }
        if (occupied) continue;
        lr->tree_cut_mask[idx >> 6] &= ~(1ull << (idx & 63));
        int last = --lr->cut_count;
        lr->cut_tree_idx[i] = lr->cut_tree_idx[last];
        lr->cut_tree_timer[i] = lr->cut_tree_timer[last];
        lr->cut_tree_idx[last] = -1;
        lr->cut_tree_timer[last] = 0;
    }
}

/* Intersect the sight segment with live tree disks of half a nav cell. */
DOTA_HD int d2_lane_los_blocked_by_live_trees(const D2MapData *map, const D2LaneRulesState *lr,
                                               float x0, float y0, float x1, float y1) {
    float dx = x1 - x0, dy = y1 - y0;
    float length2 = dx * dx + dy * dy;
    if (length2 == 0) return 0;
    float inv = 1.0f / length2;
    float radius = D2_NAV_CELL * 0.5f;
    for (unsigned i = 0; i < map->num_trees && i < D2_MAX_TREES; ++i) {
        if (!d2_lane_tree_is_alive(map, lr, (int)i)) continue;
        float x = map->tree_x[i] - x0, y = map->tree_y[i] - y0;
        float t = (x * dx + y * dy) * inv;
        t = t < 0 ? 0 : (t > 1 ? 1 : t);
        if (d2_lane_dist2(x, y, t * dx, t * dy) <= radius * radius) return 1;
    }
    return 0;
}

typedef struct { float min_x, min_y, max_x, max_y; } D2CampBox;
/* D2_SIM_CAMP_POS centers. Approximate each box by an eight-cell square. */
#define D2_LANE_BOX(x, y) { (x)-256.0f, (y)-256.0f, (x)+256.0f, (y)+256.0f }
D2_DEFINE_CONST_TABLE(D2CampBox, D2_LANE_CAMP_BOXES, [D2_MAX_CAMPS], {
    D2_LANE_BOX(-4200,-3000), D2_LANE_BOX(-3000,-4200), D2_LANE_BOX(-3200,-2200),
    D2_LANE_BOX(-2200,-3200), D2_LANE_BOX(-5000,-3600), D2_LANE_BOX(-3600,-5000),
    D2_LANE_BOX(-5200,-4200), D2_LANE_BOX(-4200,-5200), D2_LANE_BOX(-2000,-3800),
    D2_LANE_BOX( 4200, 3000), D2_LANE_BOX( 3000, 4200), D2_LANE_BOX( 3200, 2200),
    D2_LANE_BOX( 2200, 3200), D2_LANE_BOX( 5000, 3600), D2_LANE_BOX( 3600, 5000),
    D2_LANE_BOX( 5200, 4200), D2_LANE_BOX( 4200, 5200), D2_LANE_BOX( 2000, 3800)
})
#undef D2_LANE_BOX
#ifdef __CUDA_ARCH__
#define D2_LANE_CAMP_BOXES D2_LANE_CAMP_BOXES_DEV
#else
#define D2_LANE_CAMP_BOXES D2_LANE_CAMP_BOXES_HOST
#endif

DOTA_HD int d2_lane_in_box(const D2CampBox *box, float x, float y) {
    return x >= box->min_x && x <= box->max_x && y >= box->min_y && y <= box->max_y;
}

DOTA_HD int d2_lane_camp_box_blocked(const D2EnvState *env, int camp) {
    if ((unsigned)camp >= D2_MAX_CAMPS) return 1;
    const D2CampBox *box = &D2_LANE_CAMP_BOXES[camp];
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *h = &env->heroes[i];
        if (h->alive && d2_lane_in_box(box, h->x, h->y)) return 1;
    }
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        const D2Creep *c = &env->creeps[i];
        if (c->alive && d2_lane_in_box(box, c->x, c->y)) return 1;
    }
    for (int i = 0; i < D2_MAX_WARDS; ++i) {
        const D2Ward *w = &env->wards[i];
        if (w->active && d2_lane_in_box(box, w->x, w->y)) return 1;
    }
    return 0;
}

/* At the minute boundary. The spawner increments only on success and
 * decrements when the last neutral of a stack dies. */
DOTA_HD int d2_lane_should_spawn_camp(const D2EnvState *env, const D2LaneRulesState *lr, int camp) {
    return (unsigned)camp < D2_MAX_CAMPS && lr->camp_stack_count[camp] < 4 &&
           !d2_lane_camp_box_blocked(env, camp);
}

/* Seed the two balances on reset. D2Hero.gold mirrors their sum. */
DOTA_HD void d2_lane_add_gold(D2EnvState *env, D2LaneRulesState *lr, int slot, float gold, int reliable) {
    if ((unsigned)slot >= D2_MAX_HEROES || gold <= 0) return;
    if (reliable) lr->reliable_gold[slot] += gold;
    else lr->unreliable_gold[slot] += gold;
    env->heroes[slot].gold = lr->reliable_gold[slot] + lr->unreliable_gold[slot];
}

DOTA_HD int d2_lane_spend_gold(D2EnvState *env, D2LaneRulesState *lr, int slot, float cost) {
    if ((unsigned)slot >= D2_MAX_HEROES || cost < 0 ||
        cost > lr->unreliable_gold[slot] + lr->reliable_gold[slot]) return 0;
    float first = fminf(cost, lr->unreliable_gold[slot]);
    lr->unreliable_gold[slot] -= first;
    lr->reliable_gold[slot] -= cost - first;
    env->heroes[slot].gold = lr->reliable_gold[slot] + lr->unreliable_gold[slot];
    return 1;
}

DOTA_HD float d2_lane_apply_death_gold_loss(D2EnvState *env, D2LaneRulesState *lr,
                                             int slot, float networth) {
    if ((unsigned)slot >= D2_MAX_HEROES || networth <= 0) return 0;
    float loss = fminf(lr->unreliable_gold[slot], floorf(networth / 40.0f));
    d2_lane_spend_gold(env, lr, slot, loss);
    return loss;
}

DOTA_HD void d2_lane_record_assist(D2LaneRulesState *lr, int attacker, int victim) {
    if ((unsigned)attacker < D2_MAX_HEROES && (unsigned)victim < D2_MAX_HEROES && attacker != victim)
        lr->assist_ticks[attacker][victim] = 600;
}

/* Supply pre-death net worth and cumulative XP (D2Hero.xp is level-local).
 * Process level-ups for the returned recipient mask after awarding XP. */
DOTA_HD uint16_t d2_lane_award_kill_assist(D2EnvState *env, D2LaneRulesState *lr, int killer,
                                            int victim, float victim_networth, float victim_xp) {
    if ((unsigned)killer >= D2_MAX_HEROES || (unsigned)victim >= D2_MAX_HEROES) return 0;
    const D2Hero *v = &env->heroes[victim];
    int team = env->heroes[killer].team;
    if (team == v->team) return 0;
    int streak = lr->kill_streak[victim];
    if (streak > 10) streak = 10;
    int shutdown = streak >= 3 ? 5 * streak * (streak + 1) : 0;
    d2_lane_add_gold(env, lr, killer, 125.0f + 8.0f * v->level + shutdown, 1);
    if (lr->kill_streak[killer] < 255) ++lr->kill_streak[killer];
    lr->kill_streak[victim] = 0;

    uint16_t recipients = 0;
    int count = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *h = &env->heroes[i];
        int participated = i == killer || lr->assist_ticks[i][victim];
        lr->assist_ticks[i][victim] = 0;
        if (participated && h->alive && h->team == team &&
            d2_lane_dist2(h->x, h->y, v->x, v->y) <= 1500.0f * 1500.0f) {
            recipients |= (uint16_t)(1u << i);
            ++count;
        }
    }
    if (!count) return 0;
    float gold = floorf(15.0f + (50.0f + 0.037f * victim_networth) / count);
    float xp = (100.0f + 0.13f * fminf(victim_xp, 36600.0f)) / count;
    if (streak >= 3) xp += (1.25f * streak * streak - 2.5f * streak + 10.0f) * v->level;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (!(recipients & (1u << i))) continue;
        d2_lane_add_gold(env, lr, i, gold, 0);
        env->heroes[i].xp += xp;
    }
    return recipients;
}

typedef struct {
    int melee, ranged, siege, flagbearer; /* flagbearer replaces one of melee */
} D2LaneWave;

DOTA_HD D2LaneWave d2_lane_wave_composition(int wave) {
    /* Zero-based wave number. Wave 0 spawns at 0:00, wave 10 at 5:00. */
    D2LaneWave w = {};
    if (wave < 0) return w;
    w.melee = 3 + (wave >= 30) + (wave >= 60) + (wave >= 90);
    w.ranged = 1 + (wave >= 80);
    w.siege = wave >= 10 && wave % 10 == 0;
    w.flagbearer = wave >= 4 && wave % 2 == 0;
    return w;
}

#endif /* D2_SYS_LANE_RULES_CUH */
