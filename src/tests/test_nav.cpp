#include "dota2.h"
#include "dota_nav.cuh"
#include <cstdio>
#include <cstring>
#include <cmath>

static int g_pass = 0, g_fail = 0;
#define CHECK(cond, msg) do { \
    if (cond) { ++g_pass; } \
    else { ++g_fail; std::fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); } \
} while (0)

static float cell_cx(int cx) {
    return -D2_MAP_HALF + ((float)cx + 0.5f) * D2_NAV_CELL;
}

static float cell_cy(int cy) {
    return -D2_MAP_HALF + ((float)cy + 0.5f) * D2_NAV_CELL;
}

static void init_open_test_map(D2MapData *m) {
    std::memset(m, 0, sizeof(*m));
    m->magic = D2_MAP_MAGIC;
    m->version = 1u;
    m->nav_size = (uint32_t)D2_NAV_SIZE;
    for (int i = 0; i < D2_NAV_SIZE * D2_NAV_SIZE; ++i) {
        m->walk_grid[i] = 1u; /* bit 0 walkable */
    }
}

static void set_cell_flags(D2MapData *m, int cx, int cy, uint8_t flags) {
    if (cx < 0 || cy < 0 || cx >= D2_NAV_SIZE || cy >= D2_NAV_SIZE) return;
    m->walk_grid[cy * D2_NAV_SIZE + cx] = flags;
}

static void reset_env(D2EnvState *env) {
    std::memset(env, 0, sizeof(*env));
}

static void add_hero(D2EnvState *env, int slot, float x, float y, int hero_id) {
    D2Hero *h = &env->heroes[slot];
    h->alive = 1u;
    h->max_hp = 600.0f;
    h->hp = 600.0f;
    h->x = x;
    h->y = y;
    h->hero_id = hero_id;
    h->team = (slot < 5) ? 0u : 1u;
}

static void add_creep(D2EnvState *env, int idx, float x, float y) {
    D2Creep *c = &env->creeps[idx];
    c->alive = 1u;
    c->x = x;
    c->y = y;
    c->hp = 300.0f;
    c->max_hp = 300.0f;
    c->team = 0u;
}

int main() {
    D2MapData map;
    std::memset(&map, 0, sizeof(map));
    bool loaded_real = (d2_load_map("build/dota_742.d2map", &map) == 0);
    if (!loaded_real) {
        d2_init_synthetic_mid_map(&map);
        std::printf("[test_nav] Using synthetic map\n");
    } else {
        std::printf("[test_nav] Loaded real build/dota_742.d2map (%u trees)\n", map.num_trees);
    }

    /* 1. Nearest walkable from Radiant/Dire fountain centers */
    float rx = 0, ry = 0, dx = 0, dy = 0;
    CHECK(d2_nav_find_nearest_walkable(&map, map.rad_fountain_x, map.rad_fountain_y, &rx, &ry) == 1,
          "Radiant fountain finds nearest walkable");
    CHECK(d2_nav_world_walkable(&map, rx, ry) == 1, "Radiant walkable spawn is walkable");
    CHECK(d2_nav_find_nearest_walkable(&map, map.dire_fountain_x, map.dire_fountain_y, &dx, &dy) == 1,
          "Dire fountain finds nearest walkable");
    CHECK(d2_nav_world_walkable(&map, dx, dy) == 1, "Dire walkable spawn is walkable");

    /* 2. Full-map navigation: Radiant fountain -> Mid T1 without getting stuck */
    float hx = rx, hy = ry, hyaw = 0.785f;
    float gx = map.rad_mid_t1_x, gy = map.rad_mid_t1_y;
    d2_nav_find_nearest_walkable(&map, gx, gy, &gx, &gy);
    int reached = 0;
    for (int tick = 0; tick < 1200; ++tick) {
        float wpx = gx, wpy = gy;
        d2_nav_next_waypoint(&map, hx, hy, gx, gy, &wpx, &wpy);
        if (d2_nav_step_turn_and_move(&map, &hx, &hy, &hyaw, wpx, wpy, 305.0f, 0.9f, 20.0f)) {
            float drem = std::hypot(gx - hx, gy - hy);
            if (drem < 128.0f) { reached = 1; break; }
        }
        if (std::hypot(gx - hx, gy - hy) < 128.0f) { reached = 1; break; }
    }
    std::printf("[test_nav] Rad fountain -> Mid T1 final dist = %.1fu (reached=%d)\n",
                std::hypot(gx - hx, gy - hy), reached);
    CHECK(reached == 1, "Hero navigates from Radiant fountain to Radiant Mid T1 on real GridNav");

    /* 3. Long-range fountain-to-fountain pathing (multi-screen coarse + fine A*) */
    float fx = rx, fy = ry, fyaw = 0.785f;
    float ff_dx = dx, ff_dy = dy;
    int ff_reached = 0;
    int ff_waypoints = 0;
    int ff_walkable = 1;
    float last_wx = 1.0e9f, last_wy = 1.0e9f;
    for (int tick = 0; tick < 5000; ++tick) {
        float wpx = ff_dx, wpy = ff_dy;
        int ok = d2_nav_next_waypoint(&map, fx, fy, ff_dx, ff_dy, &wpx, &wpy);
        if (tick == 0) {
            CHECK(ok == 1, "next_waypoint succeeds from Radiant fountain toward Dire fountain");
        }
        if (std::fabs(wpx - last_wx) > 1.0e-3f || std::fabs(wpy - last_wy) > 1.0e-3f) {
            ++ff_waypoints;
            last_wx = wpx;
            last_wy = wpy;
            if (!d2_nav_world_walkable(&map, wpx, wpy)) ff_walkable = 0;
        }
        d2_nav_step_turn_and_move(&map, &fx, &fy, &fyaw, wpx, wpy, 350.0f, 1.0f, 16.0f);
        if (!d2_nav_world_walkable(&map, fx, fy)) ff_walkable = 0;
        if (std::hypot(ff_dx - fx, ff_dy - fy) < 80.0f) {
            ff_reached = 1;
            break;
        }
    }
    std::printf("[test_nav] Fountain -> Fountain final dist = %.1fu waypoints=%d reached=%d\n",
                std::hypot(ff_dx - fx, ff_dy - fy), ff_waypoints, ff_reached);
    CHECK(ff_reached == 1, "Hero completes long-range Radiant fountain -> Dire fountain path");
    CHECK(ff_walkable == 1, "Long-range path never places hero or waypoint in blocked cell");
    CHECK(ff_waypoints >= 1, "Long-range path emits waypoint legs");

    /* Long off-axis across-map path (coarse 64x64 A* -> 48x48 fine A* -> funnel). */
    float cm_dx = map.rune_top_x, cm_dy = map.rune_top_y;
    d2_nav_find_nearest_walkable(&map, cm_dx, cm_dy, &cm_dx, &cm_dy);
    float cmx = rx, cmy = ry, cmyaw = 0.785f;
    int cm_reached = 0;
    int cm_waypoints = 0;
    int cm_walkable = 1;
    float cm_lwx = 1.0e9f, cm_lwy = 1.0e9f;
    for (int tick = 0; tick < 4000; ++tick) {
        float wpx = cm_dx, wpy = cm_dy;
        d2_nav_next_waypoint(&map, cmx, cmy, cm_dx, cm_dy, &wpx, &wpy);
        if (std::fabs(wpx - cm_lwx) > 1.0e-3f || std::fabs(wpy - cm_lwy) > 1.0e-3f) {
            ++cm_waypoints;
            cm_lwx = wpx;
            cm_lwy = wpy;
            if (!d2_nav_world_walkable(&map, wpx, wpy)) cm_walkable = 0;
        }
        d2_nav_step_turn_and_move(&map, &cmx, &cmy, &cmyaw, wpx, wpy, 350.0f, 1.0f, 16.0f);
        if (!d2_nav_world_walkable(&map, cmx, cmy)) cm_walkable = 0;
        if (std::hypot(cm_dx - cmx, cm_dy - cmy) < 80.0f) {
            cm_reached = 1;
            break;
        }
    }
    std::printf("[test_nav] Rad fountain -> Rune top final dist = %.1fu waypoints=%d reached=%d\n",
                std::hypot(cm_dx - cmx, cm_dy - cmy), cm_waypoints, cm_reached);
    CHECK(cm_reached == 1, "Hero completes long off-axis Radiant fountain -> Rune top path");
    CHECK(cm_walkable == 1, "Off-axis coarse/fine path stays on walkable cells");
    CHECK(cm_waypoints > 2, "Off-axis long path emits multiple coarse + fine waypoint legs");

    /* 4. Tight supercover LOS: narrow 1-cell ramp/river corridor must not false-detour */
    static D2MapData tmap;
    init_open_test_map(&tmap);
    /* Horizontal 64u-wide corridor at row 127 (river flags on part of it). */
    for (int cx = 0; cx < D2_NAV_SIZE; ++cx) {
        for (int cy = 0; cy < D2_NAV_SIZE; ++cy) {
            if (cy == 127) {
                uint8_t f = 1u;
                if (cx >= 80 && cx <= 110) f |= 4u; /* walkable river cells */
                set_cell_flags(&tmap, cx, cy, f);
            } else {
                set_cell_flags(&tmap, cx, cy, 0u);
            }
        }
    }
    float x_a = cell_cx(40), x_b = cell_cx(140);
    float y_in = cell_cy(127);
    /* 8u from the blocked neighbor row: old +/-14u axis probes rejected this, exact
     * supercover + 6u clearance keeps it walkable. */
    CHECK(d2_nav_los_walkable(&tmap, x_a, y_in - 24.0f, x_b, y_in - 24.0f) == 1,
          "Straight line 8u from blocked neighbor along narrow river/ramp corridor passes LOS");
    CHECK(d2_nav_los_walkable(&tmap, x_a, y_in - 24.0f, x_b, y_in - 10.0f) == 1,
          "Slight diagonal along narrow river/ramp corridor passes LOS");
    /* 2u from blocked neighbor violates the 6u clearance and must be rejected. */
    CHECK(d2_nav_los_walkable(&tmap, x_a, y_in - 30.0f, x_b, y_in - 30.0f) == 0,
          "Line 2u from blocked wall is rejected by 6u LOS clearance");

    /* Real/synthetic map river crossings along mid and rune-to-rune remain straight-walkable */
    float rtx = map.rune_top_x, rty = map.rune_top_y;
    float rbx = map.rune_bot_x, rby = map.rune_bot_y;
    d2_nav_find_nearest_walkable(&map, rtx, rty, &rtx, &rty);
    d2_nav_find_nearest_walkable(&map, rbx, rby, &rbx, &rby);
    CHECK(d2_nav_los_walkable(&map, rtx, rty, rbx, rby) == 1,
          "Straight rune-top -> rune-bot river crossing is walkable");
    float rmx = map.rad_mid_t1_x, rmy = map.rad_mid_t1_y;
    float dmx = map.dire_mid_t1_x, dmy = map.dire_mid_t1_y;
    d2_nav_find_nearest_walkable(&map, rmx, rmy, &rmx, &rmy);
    d2_nav_find_nearest_walkable(&map, dmx, dmy, &dmx, &dmy);
    CHECK(d2_nav_los_walkable(&map, rmx, rmy, dmx, dmy) == 1,
          "Straight Radiant-mid -> Dire-mid river crossing is walkable");

    /* 5. Tree-obstacle funnel smoothing: 48x48 local A* + LOS string-pull + corner nudge */
    init_open_test_map(&tmap);
    /* Vertical tree wall at cx=71 with a gap at cy=129..131. */
    for (int cy = 100; cy <= 150; ++cy) {
        if (cy >= 129 && cy <= 131) continue;
        set_cell_flags(&tmap, 71, cy, 2u); /* tree, blocked */
    }
    float tsx = cell_cx(60), tsy = cell_cy(125);
    float tgx = cell_cx(82), tgy = cell_cy(125);
    CHECK(d2_nav_los_walkable(&tmap, tsx, tsy, tgx, tgy) == 0,
          "Straight line through tree wall is blocked");
    float wp1x = tgx, wp1y = tgy;
    int astar_ok = d2_nav_local_astar(&tmap, tsx, tsy, tgx, tgy, &wp1x, &wp1y);
    CHECK(astar_ok == 1, "Local 48x48 A* finds waypoint around tree wall");
    CHECK(d2_nav_world_walkable(&tmap, wp1x, wp1y) == 1,
          "Local A* waypoint is on a walkable cell");
    CHECK(d2_nav_los_walkable(&tmap, tsx, tsy, wp1x, wp1y) == 1,
          "Local A* waypoint is directly LOS-visible from start (string-pulled)");
    CHECK(std::hypot(wp1x - tsx, wp1y - tsy) > 64.0f,
          "Local A* waypoint advances more than one cell (not zig-zag cell stepping)");
    CHECK(std::hypot(tgx - wp1x, tgy - wp1y) < std::hypot(tgx - tsx, tgy - tsy),
          "Local A* waypoint makes progress toward goal");

    /* Simulate full traversal through funnel: reaches goal, stays walkable, smooth legs. */
    float fhx = tsx, fhy = tsy, fhyaw = 0.0f;
    int funnel_reached = 0;
    int funnel_walkable = 1;
    int funnel_wp_changes = 0;
    float fl_wx = 1.0e9f, fl_wy = 1.0e9f;
    for (int tick = 0; tick < 800; ++tick) {
        float wpx = tgx, wpy = tgy;
        d2_nav_next_waypoint(&tmap, fhx, fhy, tgx, tgy, &wpx, &wpy);
        if (std::fabs(wpx - fl_wx) > 1.0e-3f || std::fabs(wpy - fl_wy) > 1.0e-3f) {
            ++funnel_wp_changes;
            fl_wx = wpx;
            fl_wy = wpy;
            if (!d2_nav_world_walkable(&tmap, wpx, wpy)) funnel_walkable = 0;
        }
        d2_nav_step_turn_and_move(&tmap, &fhx, &fhy, &fhyaw, wpx, wpy, 320.0f, 1.2f, 8.0f);
        if (!d2_nav_world_walkable(&tmap, fhx, fhy)) funnel_walkable = 0;
        if (std::hypot(tgx - fhx, tgy - fhy) < 40.0f) {
            funnel_reached = 1;
            break;
        }
    }
    std::printf("[test_nav] Tree-wall funnel final dist = %.1fu wp_changes=%d reached=%d\n",
                std::hypot(tgx - fhx, tgy - fhy), funnel_wp_changes, funnel_reached);
    CHECK(funnel_reached == 1, "Hero traverses tree-wall gap using funnel-smoothed waypoints");
    CHECK(funnel_walkable == 1, "Funnel-smoothed traversal never enters a blocked cell");
    CHECK(funnel_wp_changes <= 40, "Funnel smoothing avoids excessive waypoint zig-zag re-issues");

    /* 6. Exact 30 Hz single-tick movement calibration */
    float mx = 0.0f, my = 0.0f;
    d2_nav_find_nearest_walkable(&map, 0.0f, 0.0f, &mx, &my);
    float myaw = 0.0f;
    float x0 = mx, y0 = my;
    d2_nav_step_turn_and_move(&map, &mx, &my, &myaw, x0 + 600.0f, y0, 300.0f, 0.9f, 4.0f);
    float d_tick = std::hypot(mx - x0, my - y0);
    CHECK(std::fabs(d_tick - 10.0f) < 1e-3f, "300 MS moves exact 10.0u per 30 Hz tick when facing target");

    /* 7. Turn-in-place threshold (>11.5 deg turns without moving on first tick!) */
    myaw = D2_PI_F; /* Facing 180 deg away */
    x0 = mx; y0 = my;
    d2_nav_step_turn_and_move(&map, &mx, &my, &myaw, x0 + 600.0f, y0, 300.0f, 0.6f, 4.0f);
    CHECK(std::hypot(mx - x0, my - y0) < 1e-4f, "Hero facing 180 deg away turns in place before moving");
    CHECK(std::fabs(d2_nav_wrap_angle(myaw - D2_PI_F)) > 0.6f, "Hero yaw rotated by turn_rate*(dt/0.03)");

    /* 8. Hull radii & Source 2 NPC collision push-apart */
    CHECK(std::fabs(d2_nav_hero_hull_radius(12) - D2_HULL_HERO_SMALL) < 1e-5f, "PL (12) uses small 8u hull");
    CHECK(std::fabs(d2_nav_hero_hull_radius(77) - D2_HULL_HERO_SMALL) < 1e-5f, "Lycan (77) uses small 8u hull");
    CHECK(std::fabs(d2_nav_hero_hull_radius(82) - D2_HULL_HERO_SMALL) < 1e-5f, "Meepo (82) uses small 8u hull");
    CHECK(std::fabs(d2_nav_hero_hull_radius(89) - D2_HULL_HERO_SMALL) < 1e-5f, "Naga (89) uses small 8u hull");
    CHECK(std::fabs(d2_nav_hero_hull_radius(114) - D2_HULL_HERO_SMALL) < 1e-5f, "MK (114) uses small 8u hull");
    CHECK(std::fabs(d2_nav_hero_hull_radius(11) - D2_HULL_HERO) < 1e-5f, "Shadow Fiend (11) uses standard 24u hull");
    CHECK(std::fabs(d2_nav_hero_hull_radius(39) - D2_HULL_HERO) < 1e-5f, "QoP (39) uses standard 24u hull");

    init_open_test_map(&tmap);
    D2EnvState env;

    /* Hero vs Hero: capped <=8u/tick, separates to 48u, stays walkable. */
    reset_env(&env);
    add_hero(&env, 0, 0.0f, 0.0f, 11);
    add_hero(&env, 1, 5.0f, 0.0f, 39);
    float hh_max_step = 0.0f;
    int hh_walkable = 1;
    for (int k = 0; k < 12; ++k) {
        float ax0 = env.heroes[0].x, ay0 = env.heroes[0].y;
        float bx0 = env.heroes[1].x, by0 = env.heroes[1].y;
        d2_nav_resolve_unit_collisions(&env, &tmap);
        float sa = std::hypot(env.heroes[0].x - ax0, env.heroes[0].y - ay0);
        float sb = std::hypot(env.heroes[1].x - bx0, env.heroes[1].y - by0);
        if (sa > hh_max_step) hh_max_step = sa;
        if (sb > hh_max_step) hh_max_step = sb;
        if (!d2_nav_world_walkable(&tmap, env.heroes[0].x, env.heroes[0].y) ||
            !d2_nav_world_walkable(&tmap, env.heroes[1].x, env.heroes[1].y)) hh_walkable = 0;
    }
    float hh_sep = std::hypot(env.heroes[1].x - env.heroes[0].x, env.heroes[1].y - env.heroes[0].y);
    CHECK(hh_max_step <= 8.0f + 1e-3f, "Hero-hero collision push capped at <=8u per tick");
    CHECK(hh_sep >= 2.0f * D2_HULL_HERO - 0.5f, "Standard hero-hero hull separates to >=48u");
    CHECK(hh_walkable == 1, "Hero-hero separation stays on walkable cells");

    /* Small-hull hero (PL 8u) vs standard hero: separates at 32u, not 48u. */
    reset_env(&env);
    add_hero(&env, 0, 0.0f, 0.0f, 12);
    add_hero(&env, 1, 10.0f, 0.0f, 11);
    float sh_max_step = 0.0f;
    for (int k = 0; k < 12; ++k) {
        float ax0 = env.heroes[0].x, ay0 = env.heroes[0].y;
        float bx0 = env.heroes[1].x, by0 = env.heroes[1].y;
        d2_nav_resolve_unit_collisions(&env, &tmap);
        float sa = std::hypot(env.heroes[0].x - ax0, env.heroes[0].y - ay0);
        float sb = std::hypot(env.heroes[1].x - bx0, env.heroes[1].y - by0);
        if (sa > sh_max_step) sh_max_step = sa;
        if (sb > sh_max_step) sh_max_step = sb;
    }
    float sh_sep = std::hypot(env.heroes[1].x - env.heroes[0].x, env.heroes[1].y - env.heroes[0].y);
    CHECK(sh_max_step <= 8.0f + 1e-3f, "Small-hull hero collision push capped at <=8u per tick");
    CHECK(sh_sep >= D2_HULL_HERO_SMALL + D2_HULL_HERO - 0.5f,
          "Small-hull + standard hero separates to >=32u");
    CHECK(sh_sep < 2.0f * D2_HULL_HERO - 4.0f,
          "Small-hull hero does not use the standard 48u hero radius");

    /* Hero vs Creep: soft separation, 25/75 split, capped <=8u/tick, >=40u final. */
    reset_env(&env);
    add_hero(&env, 0, 0.0f, 0.0f, 11);
    add_creep(&env, 0, 5.0f, 0.0f);
    float hc_max_step = 0.0f;
    int hc_walkable = 1;
    for (int k = 0; k < 12; ++k) {
        float h0x = env.heroes[0].x, h0y = env.heroes[0].y;
        float c0x = env.creeps[0].x, c0y = env.creeps[0].y;
        d2_nav_resolve_unit_collisions(&env, &tmap);
        float sh = std::hypot(env.heroes[0].x - h0x, env.heroes[0].y - h0y);
        float sc = std::hypot(env.creeps[0].x - c0x, env.creeps[0].y - c0y);
        if (sh > hc_max_step) hc_max_step = sh;
        if (sc > hc_max_step) hc_max_step = sc;
        if (!d2_nav_world_walkable(&tmap, env.heroes[0].x, env.heroes[0].y) ||
            !d2_nav_world_walkable(&tmap, env.creeps[0].x, env.creeps[0].y)) hc_walkable = 0;
    }
    float hc_sep = std::hypot(env.creeps[0].x - env.heroes[0].x, env.creeps[0].y - env.heroes[0].y);
    CHECK(hc_max_step <= 8.0f + 1e-3f, "Hero-creep collision push capped at <=8u per tick");
    CHECK(hc_sep >= D2_HULL_HERO + D2_HULL_CREEP - 0.5f, "Hero+Creep hull separation >= 40u");
    CHECK(hc_walkable == 1, "Hero-creep separation stays on walkable cells");

    /* Creep vs Creep separation */
    reset_env(&env);
    add_creep(&env, 0, 0.0f, 0.0f);
    add_creep(&env, 1, 3.0f, 0.0f);
    float cc_max_step = 0.0f;
    for (int k = 0; k < 10; ++k) {
        float a0x = env.creeps[0].x, a0y = env.creeps[0].y;
        float b0x = env.creeps[1].x, b0y = env.creeps[1].y;
        d2_nav_resolve_unit_collisions(&env, &tmap);
        float sa = std::hypot(env.creeps[0].x - a0x, env.creeps[0].y - a0y);
        float sb = std::hypot(env.creeps[1].x - b0x, env.creeps[1].y - b0y);
        if (sa > cc_max_step) cc_max_step = sa;
        if (sb > cc_max_step) cc_max_step = sb;
    }
    float cc_sep = std::hypot(env.creeps[1].x - env.creeps[0].x, env.creeps[1].y - env.creeps[0].y);
    CHECK(cc_max_step <= 8.0f + 1e-3f, "Creep-creep collision push capped at <=8u per tick");
    CHECK(cc_sep >= 2.0f * D2_HULL_CREEP - 0.5f, "Creep-creep hull separation >= 32u");

    /* Hero vs Tower: tower immovable, hero pushed out smoothly to 168u, capped <=8u/tick. */
    reset_env(&env);
    add_hero(&env, 0, 0.0f, 0.0f, 11);
    env.num_towers = 1;
    env.towers[0].alive = 1u;
    env.towers[0].x = 0.0f;
    env.towers[0].y = 0.0f;
    env.towers[0].tier = 1u;
    float ht_max_step = 0.0f;
    int ht_walkable = 1;
    for (int k = 0; k < 25; ++k) {
        float h0x = env.heroes[0].x, h0y = env.heroes[0].y;
        d2_nav_resolve_unit_collisions(&env, &tmap);
        float sh = std::hypot(env.heroes[0].x - h0x, env.heroes[0].y - h0y);
        if (sh > ht_max_step) ht_max_step = sh;
        if (!d2_nav_world_walkable(&tmap, env.heroes[0].x, env.heroes[0].y)) ht_walkable = 0;
    }
    float ht_dist = std::hypot(env.heroes[0].x, env.heroes[0].y);
    CHECK(ht_max_step <= 8.0f + 1e-3f, "Hero-tower collision push capped at <=8u per tick");
    CHECK(ht_dist >= D2_HULL_HERO + D2_HULL_TOWER - 0.5f, "Hero-tower hull separation >= 168u");
    CHECK(ht_walkable == 1, "Hero-tower separation stays on walkable cells");

    /* Small-hull hero vs tower uses 8u + 144u = 152u */
    reset_env(&env);
    add_hero(&env, 0, 0.0f, 0.0f, 12);
    env.num_towers = 1;
    env.towers[0].alive = 1u;
    env.towers[0].x = 0.0f;
    env.towers[0].y = 0.0f;
    env.towers[0].tier = 1u;
    for (int k = 0; k < 25; ++k) d2_nav_resolve_unit_collisions(&env, &tmap);
    float hts_dist = std::hypot(env.heroes[0].x, env.heroes[0].y);
    CHECK(hts_dist >= D2_HULL_HERO_SMALL + D2_HULL_TOWER - 0.5f &&
          hts_dist < D2_HULL_HERO + D2_HULL_TOWER - 4.0f,
          "Small-hull hero vs tower separates at >=152u (not 168u)");

    /* Collision push never enters blocked cells: wall at x >= 0 (cell cx>=128). */
    init_open_test_map(&tmap);
    for (int cy = 0; cy < D2_NAV_SIZE; ++cy) {
        for (int cx = 128; cx < D2_NAV_SIZE; ++cx) {
            set_cell_flags(&tmap, cx, cy, 0u);
        }
    }
    reset_env(&env);
    add_hero(&env, 0, -5.0f, 0.0f, 11); /* 5u left of blocked wall boundary x=0 */
    add_creep(&env, 0, -25.0f, 0.0f);
    int wall_ok = 1;
    float wall_max_step = 0.0f;
    for (int k = 0; k < 15; ++k) {
        float h0x = env.heroes[0].x, h0y = env.heroes[0].y;
        d2_nav_resolve_unit_collisions(&env, &tmap);
        float sh = std::hypot(env.heroes[0].x - h0x, env.heroes[0].y - h0y);
        if (sh > wall_max_step) wall_max_step = sh;
        if (!d2_nav_world_walkable(&tmap, env.heroes[0].x, env.heroes[0].y) ||
            !d2_nav_world_walkable(&tmap, env.creeps[0].x, env.creeps[0].y)) {
            wall_ok = 0;
        }
        if (d2_nav_world_to_cell(env.heroes[0].x) >= 128) wall_ok = 0;
        if (d2_nav_world_to_cell(env.creeps[0].x) >= 128) wall_ok = 0;
    }
    CHECK(wall_ok == 1, "Collision separation never pushes a unit into a blocked cell");
    CHECK(wall_max_step <= 8.0f + 1e-3f, "Blocked-wall collision push remains capped at <=8u");

    /* Legacy wrapper resolves via the new unit collision entry point. */
    reset_env(&env);
    add_hero(&env, 0, 0.0f, 0.0f, 11);
    add_creep(&env, 0, 5.0f, 0.0f);
    d2_nav_resolve_hull_collisions(&env, &tmap);
    float legacy_sep = std::hypot(env.creeps[0].x - env.heroes[0].x,
                                  env.creeps[0].y - env.heroes[0].y);
    CHECK(legacy_sep > 5.0f, "Legacy hull collision wrapper performs soft separation");

    std::printf("[test_nav] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
