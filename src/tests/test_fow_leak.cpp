/*
 * Formal automated zero-leak Fog-of-War judge for dota2.c.
 *
 * Exercises the public CPU batch ABI (src/sim/dota_cpu.cpp -> libdota2_cpu.so)
 * and the single-source simulation header (src/sim/dota_sim.cuh) in BOTH
 * 1v1 Shadow Fiend and full 5v5 modes.
 *
 * Invariants verified:
 *   1. Hidden enemy isolation: mutating a fogged enemy's position, HP/MP,
 *      level, gold, inventory, cast windup and movement must leave every
 *      Radiant observation bit-identical (max_abs_diff == 0.0f).
 *   2. Visible enemy detection inside day vision (<1800u clear LOS).
 *   3. Terrain LOS: mid highground blocks low-ground river vision until an
 *      Observer Ward on the highground grants vision; tree cells block LOS.
 *   4. Invisibility + True Sight: an invisible enemy is hidden at 500u and
 *      only becomes visible/revealed after a Sentry Ward within 1000u.
 *   5. Determinism and finite-state check across a 200-step 5v5 match that
 *      issues all 19 action commands (0..18).
 */

#include "dota2.h"
#include "dota_sim.cuh"

#include <math.h>
#include <stdio.h>
#include <string.h>

static int g_pass = 0;
static int g_fail = 0;

#define CHECK(cond) do { \
    if (cond) { ++g_pass; } \
    else { ++g_fail; printf("FAIL %s:%d  %s\n", __FILE__, __LINE__, #cond); } \
} while (0)

#define CHECK_NEAR(a, b, eps) do { \
    float _va = (a); float _vb = (b); \
    if (fabsf(_va - _vb) <= (eps)) { ++g_pass; } \
    else { ++g_fail; printf("FAIL %s:%d  |%s - %s| = %g > %g\n", \
                            __FILE__, __LINE__, #a, #b, fabsf(_va - _vb), (float)(eps)); } \
} while (0)

static D2MapData g_base_map;
static int g_base_ready = 0;

static const D2MapData *base_map(void) {
    if (!g_base_ready) {
        d2_init_synthetic_mid_map(&g_base_map);
        g_base_ready = 1;
    }
    return &g_base_map;
}

/* Highground patch at (450,450) radius 300 cells: Radiant at (0,0) stays in
 * the river (z=0), enemy at (450,450) is on mid highground (z=256). */
static D2MapData make_highground_map(void) {
    D2MapData m = *base_map();
    for (int cy = 0; cy < D2_NAV_SIZE; ++cy) {
        float y = -D2_MAP_HALF + ((float)cy + 0.5f) * D2_NAV_CELL;
        for (int cx = 0; cx < D2_NAV_SIZE; ++cx) {
            float x = -D2_MAP_HALF + ((float)cx + 0.5f) * D2_NAV_CELL;
            float dx = x - 450.0f, dy = y - 450.0f;
            if (dx * dx + dy * dy <= 300.0f * 300.0f) {
                int idx = cy * D2_NAV_SIZE + cx;
                m.elev_grid[idx] = 256;
                m.walk_grid[idx] = (uint8_t)((m.walk_grid[idx] | 1u) & ~2u);
            }
        }
    }
    return m;
}

/* Tree wall between (32,-500) and (32,500) (both low ground z=128). */
static D2MapData make_tree_map(void) {
    D2MapData m = *base_map();
    for (int cy = 126; cy <= 130; ++cy) {
        for (int cx = 126; cx <= 131; ++cx) {
            m.walk_grid[cy * D2_NAV_SIZE + cx] = 2u; /* bit 1 = tree, not walkable */
        }
    }
    return m;
}

static D2Batch *make_batch(int mode, const D2MapData *map, uint32_t seed) {
    D2Batch *b = d2_create_batch(1, mode, map, seed);
    CHECK(b != NULL);
    return b;
}

static D2EnvState *env0(D2Batch *b) {
    D2EnvState *e = d2_get_env_ptr(b, 0);
    CHECK(e != NULL);
    return e;
}

static float *obs_ptr(D2Batch *b) {
    float *p = d2_get_obs_ptr(b);
    CHECK(p != NULL);
    return p;
}

static int agents_for_mode(int mode) {
    return (mode == D2_MODE_1V1_SF) ? 2 : 10;
}

static int radiant_agents_for_mode(int mode) {
    return (mode == D2_MODE_1V1_SF) ? 1 : 5;
}

static void clear_world(D2EnvState *env) {
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        env->creeps[i].alive = 0u;
        env->creeps[i].hp = 0.0f;
        env->creeps[i].vis_mask = 0u;
    }
    for (int i = 0; i < D2_MAX_PROJ; ++i) env->projs[i].active = 0u;
    for (int i = 0; i < D2_MAX_WARDS; ++i) {
        env->wards[i].active = 0u;
        env->wards[i].timer = 0.0f;
    }
    for (int i = 0; i < D2_MAX_DROPS; ++i) env->drops[i].active = 0u;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        env->heroes[i].invis = 0u;
        env->heroes[i].revealed = 0u;
        env->heroes[i].vis_mask = 0u;
    }
    env->next_wave_tick = 100000000;
    env->tick = 0;
    env->game_time = 0.0f;
    env->winner = -1;
    env->glyph_cd[0] = env->glyph_cd[1] = 0.0f;
    env->glyph_timer[0] = env->glyph_timer[1] = 0.0f;
    env->step_reward[0] = env->step_reward[1] = 0.0f;
}

static void place_hero(D2EnvState *env, const D2MapData *map, int slot,
                       float x, float y) {
    D2Hero *h = &env->heroes[slot];
    if (h->max_hp <= 0.0f) return;
    h->alive = 1u;
    h->x = x;
    h->y = y;
    h->z = d2_sim_map_z(map, x, y);
    h->yaw = 0.0f;
    h->hp = h->max_hp;
    h->mp = h->max_mp;
    h->attack_cd = 0.0f;
    h->attack_windup = 0.0f;
    h->attack_target_kind = 0;
    h->attack_target_idx = -1;
    h->cast_windup = 0.0f;
    h->cast_ability = 0;
    h->cd_q = h->cd_w = h->cd_e = h->cd_r = 0.0f;
    h->stun_timer = 0.0f;
    h->slow_timer = 0.0f;
    h->silence_timer = 0.0f;
    h->bkb_timer = 0.0f;
    h->respawn_timer = 0.0f;
    h->buyback_cd = 0.0f;
    h->aegis_reincarnate_timer = 0.0f;
    h->tp_channel = 0.0f;
    h->tp_cd = 0.0f;
    h->moving = 0u;
    h->move_tx = x;
    h->move_ty = y;
    h->raze_stacks = 0;
    h->raze_stack_timer = 0.0f;
    h->salve_timer = 0.0f;
    h->bottle_timer = 0.0f;
    h->invis = 0u;
    h->revealed = 0u;
    h->vis_mask = 0u;
}

static void quiet_prepare(D2EnvState *env, const D2MapData *map, int mode,
                          const float rad[5][2], const float dire[5][2]) {
    clear_world(env);
    int n = (mode == D2_MODE_1V1_SF) ? 1 : 5;
    for (int i = 0; i < n; ++i) {
        place_hero(env, map, i, rad[i][0], rad[i][1]);
        place_hero(env, map, 5 + i, dire[i][0], dire[i][1]);
    }
    d2_sim_update_vis(env, map);
}

static void make_noop_actions(D2Action acts[D2_MAX_HEROES], int agents) {
    for (int a = 0; a < D2_MAX_HEROES; ++a) {
        acts[a].cmd = D2_CMD_NOOP;
        acts[a].tx = 0.0f;
        acts[a].ty = 0.0f;
        acts[a].target_idx = 0;
    }
    (void)agents;
}

enum MutFlags {
    MUT_POS    = 1,
    MUT_VITALS = 2,
    MUT_ACTION = 4,
    MUT_ALL    = 7
};

static void mutate_hidden_enemy(D2EnvState *env, int slot, int flags) {
    D2Hero *h = &env->heroes[slot];
    if (h->max_hp <= 0.0f) return;
    if (flags & MUT_POS) {
        h->x += 420.0f;
        h->y -= 380.0f;
        h->yaw = 2.1f;
    }
    if (flags & MUT_VITALS) {
        static const int new_items[6] = { 1, 5, 26, 34, 49, 66 };
        h->hp = h->max_hp * 0.31f;
        h->mp = h->max_mp * 0.17f;
        h->level = 17;
        h->gold = 4321.0f;
        h->items[0] = 3;
        h->items[1] = 2;
        h->items[2] = 1;
        h->items[4] = 1;
        h->items[5] = 2;
        for (int s = 0; s < 6; ++s) {
            h->inv_items[s] = new_items[s];
            h->inv_cd[s] = 5.0f + (float)s;
            h->inv_charges[s] = 2;
            h->stash_items[s] = new_items[(s + 1) % 6];
        }
    }
    if (flags & MUT_ACTION) {
        h->cast_windup = 0.47f;
        h->cast_ability = 1;
        h->moving = 1u;
        h->move_tx = h->x + 300.0f;
        h->move_ty = h->y + 200.0f;
        h->attack_cd = 0.25f;
    }
}

static void apply_invis(D2EnvState *env, int slot, float duration) {
    D2Modifier m;
    memset(&m, 0, sizeof(m));
    m.mod_id = 777u;
    m.caster_slot = (int8_t)slot;
    m.stacks = 1;
    m.max_stacks = 1;
    m.duration = duration;
    m.remaining = duration;
    m.state_mask = D2_STATE_INVIS;
    int ok = d2_mod_apply(&env->ext.mods[slot], &m, 0, 0.0f);
    CHECK(ok == 1);
    env->heroes[slot].invis = 1u;
}

/* Largest absolute difference across all Radiant agent observations. */
static float max_radiant_obs_diff(D2Batch *A, D2Batch *B, int mode) {
    const float *oa = d2_get_obs_ptr(A);
    const float *ob = d2_get_obs_ptr(B);
    int rad_agents = radiant_agents_for_mode(mode);
    float maxd = 0.0f;
    for (int a = 0; a < rad_agents; ++a) {
        for (int k = 0; k < D2_OBS_DIM; ++k) {
            float va = oa[a * D2_OBS_DIM + k];
            float vb = ob[a * D2_OBS_DIM + k];
            if (!isfinite(va) || !isfinite(vb)) return 1e30f;
            float d = fabsf(va - vb);
            if (d > maxd) maxd = d;
        }
    }
    return maxd;
}

static int radiant_enemy_block_all_zero(D2Batch *batch, int mode) {
    const float *o = d2_get_obs_ptr(batch);
    int rad_agents = radiant_agents_for_mode(mode);
    for (int a = 0; a < rad_agents; ++a) {
        for (int k = 24; k < 44; ++k) {
            if (o[a * D2_OBS_DIM + k] != 0.0f) return 0;
        }
    }
    return 1;
}

static D2Action place_ward_action(int slot, float tx, float ty, int wtype) {
    D2Action a;
    a.cmd = D2_CMD_PLACE_WARD;
    a.tx = tx;
    a.ty = ty;
    a.target_idx = wtype;
    (void)slot;
    return a;
}

/* ------------------------------------------------------------------------- */

static void test_hidden_far(int mode) {
    static const float rad[5][2] = {
        { -900.0f, -900.0f }, { -1600.0f, -500.0f }, { -500.0f, -1600.0f },
        { -2800.0f, -1200.0f }, { -1200.0f, -2800.0f }
    };
    static const float dire[5][2] = {
        { 4200.0f, 4200.0f }, { 4600.0f, 4400.0f }, { 4400.0f, 4800.0f },
        { 5000.0f, 4600.0f }, { 4600.0f, 5000.0f }
    };
    const int kinds[4] = { MUT_POS, MUT_VITALS, MUT_ACTION, MUT_ALL };
    const int n_kinds = (int)(sizeof(kinds) / sizeof(kinds[0]));
    int agents = agents_for_mode(mode);
    int n_enemy = (mode == D2_MODE_1V1_SF) ? 1 : 5;
    (void)agents;

    for (int ki = 0; ki < n_kinds; ++ki) {
        int flags = kinds[ki];
        uint32_t seed = 0xF0A100u + (uint32_t)(mode * 17 + flags * 3);
        const D2MapData *map = base_map();
        D2Batch *A = make_batch(mode, map, seed);
        D2Batch *B = make_batch(mode, map, seed);
        D2EnvState *ea = env0(A);
        D2EnvState *eb = env0(B);
        quiet_prepare(ea, map, mode, rad, dire);
        quiet_prepare(eb, map, mode, rad, dire);

        /* Confirm enemy team is fully fogged before mutation. */
        for (int i = 0; i < n_enemy; ++i) {
            CHECK((ea->heroes[5 + i].vis_mask & 1u) == 0u);
            CHECK((eb->heroes[5 + i].vis_mask & 1u) == 0u);
        }

        for (int i = 0; i < n_enemy; ++i) mutate_hidden_enemy(eb, 5 + i, flags);

        D2Action acts_a[D2_MAX_HEROES], acts_b[D2_MAX_HEROES];
        make_noop_actions(acts_a, agents_for_mode(mode));
        make_noop_actions(acts_b, agents_for_mode(mode));
        d2_step_batch(A, acts_a, D2_ACTION_REPEAT);
        d2_step_batch(B, acts_b, D2_ACTION_REPEAT);

        ea = env0(A);
        eb = env0(B);
        for (int i = 0; i < n_enemy; ++i) {
            CHECK((ea->heroes[5 + i].vis_mask & 1u) == 0u);
            CHECK((eb->heroes[5 + i].vis_mask & 1u) == 0u);
        }

        float diff = max_radiant_obs_diff(A, B, mode);
        CHECK(diff == 0.0f);
        if (diff != 0.0f) {
            printf("  hidden_far mode=%d flags=%d max_abs_diff=%g\n", mode, flags, diff);
        }
        CHECK(radiant_enemy_block_all_zero(A, mode));
        CHECK(radiant_enemy_block_all_zero(B, mode));

        /* Prove the mutation really stuck (and that it was not a no-op step). */
        if (flags & MUT_VITALS) {
            CHECK(eb->heroes[5].gold == 4321.0f);
            CHECK(eb->heroes[5].gold != ea->heroes[5].gold);
        }
        if (flags & MUT_ACTION) {
            CHECK(eb->heroes[5].cast_windup > 0.0f || eb->heroes[5].moving != 0u);
        }
        if (flags & MUT_POS) {
            CHECK(fabsf(eb->heroes[5].x - ea->heroes[5].x) > 300.0f);
        }

        d2_destroy_batch(A);
        d2_destroy_batch(B);
    }
}

static void test_visible_enemy(int mode) {
    static const float rad[5][2] = {
        { -600.0f, -600.0f }, { -7400.0f, -7400.0f }, { -7600.0f, -7400.0f },
        { -7400.0f, -7600.0f }, { -7600.0f, -7600.0f }
    };
    static const float dire[5][2] = {
        { 600.0f, 600.0f }, { 7400.0f, 7400.0f }, { 7600.0f, 7400.0f },
        { 7400.0f, 7600.0f }, { 7600.0f, 7600.0f }
    };
    const D2MapData *map = base_map();
    D2Batch *b = make_batch(mode, map, 0xF0A201u + (uint32_t)mode);
    D2EnvState *e = env0(b);
    quiet_prepare(e, map, mode, rad, dire);
    CHECK((e->heroes[5].vis_mask & 1u) != 0u);
    D2Action acts[D2_MAX_HEROES];
    make_noop_actions(acts, agents_for_mode(mode));
    d2_step_batch(b, acts, D2_ACTION_REPEAT);
    e = env0(b);
    CHECK((e->heroes[5].vis_mask & 1u) != 0u);
    const float *o = obs_ptr(b);
    CHECK(o[24 + 4] > 1e-4f);  /* enemy hp_frac visible in Radiant obs */
    CHECK(o[24 + 3] > 0.0f);   /* enemy distance */
    CHECK(!radiant_enemy_block_all_zero(b, mode));
    d2_destroy_batch(b);
}

static void test_highground_los(int mode) {
    D2MapData hg = make_highground_map();
    static const float rad[5][2] = {
        { 0.0f, 0.0f }, { -7400.0f, -7400.0f }, { -7600.0f, -7400.0f },
        { -7400.0f, -7600.0f }, { -7600.0f, -7600.0f }
    };
    static const float dire[5][2] = {
        { 450.0f, 450.0f }, { 7400.0f, 7400.0f }, { 7600.0f, 7400.0f },
        { 7400.0f, 7600.0f }, { 7600.0f, 7600.0f }
    };
    uint32_t seed = 0xF0A301u + (uint32_t)mode;
    D2Batch *A = make_batch(mode, &hg, seed);
    D2Batch *B = make_batch(mode, &hg, seed);
    D2EnvState *ea = env0(A);
    D2EnvState *eb = env0(B);
    quiet_prepare(ea, &hg, mode, rad, dire);
    quiet_prepare(eb, &hg, mode, rad, dire);

    CHECK_NEAR(ea->heroes[0].z, 0.0f, 0.5f);
    CHECK_NEAR(ea->heroes[5].z, 256.0f, 0.5f);
    CHECK((ea->heroes[5].vis_mask & 1u) == 0u);
    CHECK((eb->heroes[5].vis_mask & 1u) == 0u);

    /* Mutate hidden highground enemy in B at another highground point. */
    mutate_hidden_enemy(eb, 5, MUT_VITALS | MUT_ACTION);
    eb->heroes[5].x = 480.0f;
    eb->heroes[5].y = 420.0f;
    eb->heroes[5].z = d2_sim_map_z(&hg, 480.0f, 420.0f);
    CHECK_NEAR(eb->heroes[5].z, 256.0f, 0.5f);

    D2Action acts_a[D2_MAX_HEROES], acts_b[D2_MAX_HEROES];
    make_noop_actions(acts_a, agents_for_mode(mode));
    make_noop_actions(acts_b, agents_for_mode(mode));
    d2_step_batch(A, acts_a, D2_ACTION_REPEAT);
    d2_step_batch(B, acts_b, D2_ACTION_REPEAT);

    ea = env0(A);
    eb = env0(B);
    CHECK((ea->heroes[5].vis_mask & 1u) == 0u);
    CHECK((eb->heroes[5].vis_mask & 1u) == 0u);
    float diff = max_radiant_obs_diff(A, B, mode);
    CHECK(diff == 0.0f);
    CHECK(radiant_enemy_block_all_zero(A, mode));
    CHECK(radiant_enemy_block_all_zero(B, mode));

    /* Place an Observer Ward on the highground (Radiant is 636u away, the
     * command clamps placement to 500u -> lands on the highground patch). */
    D2Action ward = place_ward_action(0, 450.0f, 450.0f, 0);
    make_noop_actions(acts_a, agents_for_mode(mode));
    make_noop_actions(acts_b, agents_for_mode(mode));
    acts_a[0] = ward;
    acts_b[0] = ward;
    d2_step_batch(A, acts_a, D2_ACTION_REPEAT);
    d2_step_batch(B, acts_b, D2_ACTION_REPEAT);

    ea = env0(A);
    eb = env0(B);
    CHECK(ea->wards[0].active == 1u);
    CHECK(ea->wards[0].ward_type == 0u);
    CHECK((ea->heroes[5].vis_mask & 1u) != 0u);
    CHECK((eb->heroes[5].vis_mask & 1u) != 0u);
    const float *oa = obs_ptr(A);
    const float *ob = obs_ptr(B);
    CHECK(oa[24 + 4] > 1e-4f);       /* now visible in Radiant obs */
    CHECK(ob[24 + 4] > 1e-4f);
    CHECK(fabsf(oa[24 + 4] - ob[24 + 4]) > 0.1f); /* B's mutated HP is visible */
    d2_destroy_batch(A);
    d2_destroy_batch(B);
}

static void test_tree_los(int mode) {
    D2MapData tm = make_tree_map();
    static const float rad[5][2] = {
        { 32.0f, -500.0f }, { -7400.0f, -7400.0f }, { -7600.0f, -7400.0f },
        { -7400.0f, -7600.0f }, { -7600.0f, -7600.0f }
    };
    static const float dire[5][2] = {
        { 32.0f, 500.0f }, { 7400.0f, 7400.0f }, { 7600.0f, 7400.0f },
        { 7400.0f, 7600.0f }, { 7600.0f, 7600.0f }
    };
    CHECK(d2_sim_los_clear(&tm, 32.0f, -500.0f, 32.0f, 500.0f) == 0);

    uint32_t seed = 0xF0A401u + (uint32_t)mode;
    D2Batch *A = make_batch(mode, &tm, seed);
    D2Batch *B = make_batch(mode, &tm, seed);
    D2EnvState *ea = env0(A);
    D2EnvState *eb = env0(B);
    quiet_prepare(ea, &tm, mode, rad, dire);
    quiet_prepare(eb, &tm, mode, rad, dire);
    CHECK((ea->heroes[5].vis_mask & 1u) == 0u);

    mutate_hidden_enemy(eb, 5, MUT_VITALS | MUT_ACTION);
    eb->heroes[5].x = 32.0f;
    eb->heroes[5].y = 560.0f;
    eb->heroes[5].z = d2_sim_map_z(&tm, 32.0f, 560.0f);

    D2Action acts_a[D2_MAX_HEROES], acts_b[D2_MAX_HEROES];
    make_noop_actions(acts_a, agents_for_mode(mode));
    make_noop_actions(acts_b, agents_for_mode(mode));
    d2_step_batch(A, acts_a, D2_ACTION_REPEAT);
    d2_step_batch(B, acts_b, D2_ACTION_REPEAT);

    ea = env0(A);
    eb = env0(B);
    CHECK((ea->heroes[5].vis_mask & 1u) == 0u);
    CHECK((eb->heroes[5].vis_mask & 1u) == 0u);
    float diff = max_radiant_obs_diff(A, B, mode);
    CHECK(diff == 0.0f);
    CHECK(radiant_enemy_block_all_zero(A, mode));
    CHECK(radiant_enemy_block_all_zero(B, mode));
    d2_destroy_batch(A);
    d2_destroy_batch(B);

    /* Control: identical positions without the tree wall are visible. */
    const D2MapData *clean = base_map();
    D2Batch *C = make_batch(mode, clean, seed);
    D2EnvState *ec = env0(C);
    quiet_prepare(ec, clean, mode, rad, dire);
    CHECK((ec->heroes[5].vis_mask & 1u) != 0u);
    D2Action acts_c[D2_MAX_HEROES];
    make_noop_actions(acts_c, agents_for_mode(mode));
    d2_step_batch(C, acts_c, D2_ACTION_REPEAT);
    ec = env0(C);
    CHECK((ec->heroes[5].vis_mask & 1u) != 0u);
    const float *oc = obs_ptr(C);
    CHECK(oc[24 + 4] > 1e-4f);
    d2_destroy_batch(C);
}

static void test_invisibility_true_sight(int mode) {
    static const float rad[5][2] = {
        { -600.0f, -600.0f }, { -7400.0f, -7400.0f }, { -7600.0f, -7400.0f },
        { -7400.0f, -7600.0f }, { -7600.0f, -7600.0f }
    };
    static const float dire[5][2] = {
        { -300.0f, -300.0f }, { 7400.0f, 7400.0f }, { 7600.0f, 7400.0f },
        { 7400.0f, 7600.0f }, { 7600.0f, 7600.0f }
    };
    const D2MapData *map = base_map();
    uint32_t seed = 0xF0A501u + (uint32_t)mode;
    D2Batch *A = make_batch(mode, map, seed);
    D2Batch *B = make_batch(mode, map, seed);
    D2EnvState *ea = env0(A);
    D2EnvState *eb = env0(B);
    quiet_prepare(ea, map, mode, rad, dire);
    quiet_prepare(eb, map, mode, rad, dire);

    /* Enemy within 500u (dist = 424u) but invisible. */
    apply_invis(ea, 5, 120.0f);
    apply_invis(eb, 5, 120.0f);
    ea->heroes[0].gold = 500.0f;
    eb->heroes[0].gold = 500.0f;
    d2_sim_update_vis(ea, map);
    d2_sim_update_vis(eb, map);
    CHECK((ea->heroes[5].vis_mask & 1u) == 0u);
    CHECK((eb->heroes[5].vis_mask & 1u) == 0u);
    CHECK(ea->heroes[5].revealed == 0u);

    /* Hidden invisible enemy mutation in B must not leak. */
    mutate_hidden_enemy(eb, 5, MUT_ALL);

    D2Action acts_a[D2_MAX_HEROES], acts_b[D2_MAX_HEROES];
    make_noop_actions(acts_a, agents_for_mode(mode));
    make_noop_actions(acts_b, agents_for_mode(mode));
    d2_step_batch(A, acts_a, D2_ACTION_REPEAT);
    d2_step_batch(B, acts_b, D2_ACTION_REPEAT);

    ea = env0(A);
    eb = env0(B);
    CHECK(ea->heroes[5].invis == 1u);
    CHECK(eb->heroes[5].invis == 1u);
    CHECK((ea->heroes[5].vis_mask & 1u) == 0u);
    CHECK((eb->heroes[5].vis_mask & 1u) == 0u);
    CHECK(ea->heroes[5].revealed == 0u);
    CHECK(eb->heroes[5].revealed == 0u);
    float diff = max_radiant_obs_diff(A, B, mode);
    CHECK(diff == 0.0f);
    CHECK(radiant_enemy_block_all_zero(A, mode));
    CHECK(radiant_enemy_block_all_zero(B, mode));

    /* Sentry Ward (target_idx=1) within 1000u reveals the invisible enemy. */
    D2Action sentry = place_ward_action(0, -300.0f, -300.0f, 1);
    make_noop_actions(acts_a, agents_for_mode(mode));
    make_noop_actions(acts_b, agents_for_mode(mode));
    acts_a[0] = sentry;
    acts_b[0] = sentry;
    d2_step_batch(A, acts_a, D2_ACTION_REPEAT);
    d2_step_batch(B, acts_b, D2_ACTION_REPEAT);

    ea = env0(A);
    eb = env0(B);
    CHECK(ea->wards[0].active == 1u);
    CHECK(ea->wards[0].ward_type == 1u);
    CHECK(ea->heroes[5].revealed == 1u);
    CHECK(eb->heroes[5].revealed == 1u);
    CHECK((ea->heroes[5].vis_mask & 1u) != 0u);
    CHECK((eb->heroes[5].vis_mask & 1u) != 0u);
    const float *oa = obs_ptr(A);
    const float *ob = obs_ptr(B);
    CHECK(oa[24 + 4] > 1e-4f);
    CHECK(ob[24 + 4] > 1e-4f);
    CHECK(fabsf(oa[24 + 4] - ob[24 + 4]) > 0.1f);
    d2_destroy_batch(A);
    d2_destroy_batch(B);
}

/* ------------------------------------------------------------------------- */

static int obs_all_finite(const float *obs, int n) {
    for (int i = 0; i < n; ++i) {
        if (!isfinite(obs[i])) return 0;
    }
    return 1;
}

static int env_heroes_finite(const D2EnvState *env) {
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *h = &env->heroes[i];
        if (h->max_hp <= 0.0f) continue;
        const float vals[] = {
            h->x, h->y, h->z, h->yaw, h->hp, h->max_hp, h->mp, h->max_mp,
            h->move_speed, h->base_dmg, h->armor, h->attack_range,
            h->attack_cd, h->attack_windup, h->cast_windup,
            h->cd_q, h->cd_w, h->cd_e, h->cd_r, h->gold, h->xp,
            h->respawn_timer, h->tp_cd, h->tp_channel, h->tp_tx, h->tp_ty,
            h->aegis_reincarnate_timer, h->stun_timer, h->slow_timer,
            h->silence_timer, h->bkb_timer, h->buyback_cd
        };
        for (size_t k = 0; k < sizeof(vals) / sizeof(vals[0]); ++k) {
            if (!isfinite(vals[k])) return 0;
        }
        for (int s = 0; s < 6; ++s) {
            if (!isfinite(h->inv_cd[s])) return 0;
        }
    }
    for (int i = 0; i < D2_MAX_TOWERS; ++i) {
        const D2Tower *t = &env->towers[i];
        if (!isfinite(t->x) || !isfinite(t->y) || !isfinite(t->hp)) return 0;
    }
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        const D2Creep *c = &env->creeps[i];
        if (!isfinite(c->x) || !isfinite(c->y) || !isfinite(c->hp)) return 0;
    }
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Courier *c = &env->couriers[i];
        if (!isfinite(c->x) || !isfinite(c->y) || !isfinite(c->hp) ||
            !isfinite(c->burst_cd) || !isfinite(c->burst_timer)) return 0;
    }
    for (int i = 0; i < D2_MAX_PROJ; ++i) {
        const D2Projectile *p = &env->projs[i];
        if (!isfinite(p->x) || !isfinite(p->y) || !isfinite(p->dmg)) return 0;
    }
    for (int i = 0; i < D2_MAX_WARDS; ++i) {
        const D2Ward *w = &env->wards[i];
        if (!isfinite(w->x) || !isfinite(w->y) || !isfinite(w->timer)) return 0;
    }
    if (!isfinite(env->roshan.x) || !isfinite(env->roshan.y) ||
        !isfinite(env->roshan.hp) || !isfinite(env->game_time)) return 0;
    if (!isfinite(env->step_reward[0]) || !isfinite(env->step_reward[1])) return 0;
    return 1;
}

static D2Action make_cmd_action(int cmd, int step, int agent) {
    D2Action a;
    a.cmd = cmd;
    a.tx = (float)(((step * 37 + agent * 101) % 2000) - 1000);
    a.ty = (float)(((step * 53 + agent * 71) % 2000) - 1000);
    a.target_idx = 0;
    switch (cmd) {
        case D2_CMD_ATTACK_HERO:
            a.target_idx = (agent < 5) ? (5 + (step % 5)) : (step % 5);
            break;
        case D2_CMD_ATTACK_CREEP:
            a.target_idx = step % D2_MAX_CREEPS;
            break;
        case D2_CMD_ATTACK_TOWER:
            a.target_idx = step % 36; /* 0..23 towers, 24..35 barracks */
            break;
        case D2_CMD_CAST_Q:
        case D2_CMD_CAST_W:
        case D2_CMD_CAST_E:
        case D2_CMD_CAST_R:
            a.tx = 0.0f;
            a.ty = 0.0f;
            a.target_idx = (agent < 5) ? 5 : 0;
            break;
        case D2_CMD_USE_ITEM:
            a.target_idx = step % 8;
            break;
        case D2_CMD_BUY_ITEM:
            a.target_idx = 1 + (step % 66);
            break;
        case D2_CMD_PLACE_WARD:
            a.target_idx = step % 2;
            a.tx = 0.0f;
            a.ty = 0.0f;
            break;
        case D2_CMD_LEVEL_UP:
            a.target_idx = step % 5;
            break;
        case D2_CMD_TP_SCROLL:
            a.tx = (agent < 5) ? -6600.0f : 6600.0f;
            a.ty = (agent < 5) ? -6600.0f : 6600.0f;
            a.target_idx = 0;
            break;
        case D2_CMD_COURIER:
            a.target_idx = step % 4;
            break;
        default:
            a.target_idx = 0;
            break;
    }
    return a;
}

static void test_all_commands_determinism_finite(void) {
    const D2MapData *map = base_map();
    const uint32_t seed = 0xF0A600u;
    const int mode = D2_MODE_5V5;
    const int agents = 10;
    const int steps = 200;
    D2Batch *A = make_batch(mode, map, seed);
    D2Batch *B = make_batch(mode, map, seed);
    D2EnvState *ea = env0(A);
    D2EnvState *eb = env0(B);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        ea->heroes[i].gold = 20000.0f;
        ea->heroes[i].skill_points = 20;
        eb->heroes[i].gold = 20000.0f;
        eb->heroes[i].skill_points = 20;
    }

    int seen_cmd[19];
    for (int i = 0; i < 19; ++i) seen_cmd[i] = 0;
    int saw_levelup = 0, saw_buy = 0, saw_courier = 0;
    int saw_glyph = 0, saw_tp = 0, saw_ward = 0;
    int all_obs_finite = 1;
    int all_det_obs = 1;
    int all_det_rew = 1;
    int all_env_finite = 1;

    for (int step = 0; step < steps; ++step) {
        D2Action acts_a[D2_MAX_HEROES], acts_b[D2_MAX_HEROES];
        for (int a = 0; a < agents; ++a) {
            int cmd = (step + a) % 19;
            seen_cmd[cmd] = 1;
            acts_a[a] = make_cmd_action(cmd, step, a);
            acts_b[a] = acts_a[a];
        }
        d2_step_batch(A, acts_a, D2_ACTION_REPEAT);
        d2_step_batch(B, acts_b, D2_ACTION_REPEAT);

        const float *oa = d2_get_obs_ptr(A);
        const float *ob = d2_get_obs_ptr(B);
        const int n_obs = agents * D2_OBS_DIM;
        if (!obs_all_finite(oa, n_obs) || !obs_all_finite(ob, n_obs)) all_obs_finite = 0;
        if (memcmp(oa, ob, (size_t)n_obs * sizeof(float)) != 0) all_det_obs = 0;
        const float *ra = d2_get_rew_ptr(A);
        const float *rb = d2_get_rew_ptr(B);
        if (memcmp(ra, rb, (size_t)agents * sizeof(float)) != 0) all_det_rew = 0;

        ea = env0(A);
        eb = env0(B);
        if (!env_heroes_finite(ea) || !env_heroes_finite(eb)) all_env_finite = 0;

        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (ea->heroes[i].skill_points < 20 ||
                ea->ext.ability_lvl[i][0] > 0 || ea->ext.ability_lvl[i][1] > 0 ||
                ea->ext.ability_lvl[i][2] > 0 || ea->ext.ability_lvl[i][3] > 0 ||
                ea->heroes[i].stat_bonus_pts > 0) {
                saw_levelup = 1;
            }
            for (int s = 0; s < 6; ++s) {
                if (ea->heroes[i].inv_items[s] > 0 || ea->heroes[i].stash_items[s] > 0)
                    saw_buy = 1;
            }
            const D2Courier *c = &ea->couriers[i];
            if (c->state != 0u || c->burst_cd > 0.0f || c->burst_timer > 0.0f) saw_courier = 1;
            for (int s = 0; s < 6; ++s) {
                if (c->cargo[s] > 0) saw_courier = 1;
            }
            if (ea->heroes[i].tp_channel > 0.0f || ea->heroes[i].tp_cd > 0.0f) saw_tp = 1;
        }
        if (ea->glyph_cd[0] > 0.0f || ea->glyph_cd[1] > 0.0f ||
            ea->glyph_timer[0] > 0.0f || ea->glyph_timer[1] > 0.0f) saw_glyph = 1;
        for (int i = 0; i < D2_MAX_WARDS; ++i) {
            if (ea->wards[i].active) { saw_ward = 1; break; }
        }
    }

    int all_19_seen = 1;
    for (int i = 0; i < 19; ++i) {
        if (!seen_cmd[i]) all_19_seen = 0;
    }
    CHECK(all_19_seen);
    CHECK(all_obs_finite);
    CHECK(all_env_finite);
    CHECK(all_det_obs);
    CHECK(all_det_rew);
    CHECK(saw_levelup);
    CHECK(saw_buy);
    CHECK(saw_courier);
    CHECK(saw_glyph);
    CHECK(saw_tp);
    CHECK(saw_ward);
    (void)eb;
    (void)0;

    d2_destroy_batch(A);
    d2_destroy_batch(B);
}

int main(void) {
    printf("sizeof(D2Hero)=%zu sizeof(D2EnvState)=%zu\n",
           sizeof(D2Hero), sizeof(D2EnvState));

    const int modes[2] = { D2_MODE_1V1_SF, D2_MODE_5V5 };
    for (int mi = 0; mi < 2; ++mi) {
        int mode = modes[mi];
        const char *name = (mode == D2_MODE_1V1_SF) ? "1v1" : "5v5";
        printf("[fow] mode=%s hidden-far isolation\n", name);
        test_hidden_far(mode);
        printf("[fow] mode=%s visible enemy detection\n", name);
        test_visible_enemy(mode);
        printf("[fow] mode=%s highground LOS + observer ward\n", name);
        test_highground_los(mode);
        printf("[fow] mode=%s tree LOS blocking\n", name);
        test_tree_los(mode);
        printf("[fow] mode=%s invisibility + sentry true sight\n", name);
        test_invisibility_true_sight(mode);
    }
    printf("[fow] 200-step 5v5 all-19-commands determinism + NaN/Inf check\n");
    test_all_commands_determinism_finite();

    printf("\n%d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
