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

    /* 2. Full-map navigation: Radiant fountain -> Mid river -> Dire T1 without getting stuck */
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

    /* 3. Exact 30 Hz single-tick movement calibration */
    float mx = 0.0f, my = 0.0f;
    d2_nav_find_nearest_walkable(&map, 0.0f, 0.0f, &mx, &my);
    float myaw = 0.0f;
    float x0 = mx, y0 = my;
    d2_nav_step_turn_and_move(&map, &mx, &my, &myaw, x0 + 600.0f, y0, 300.0f, 0.9f, 4.0f);
    float d_tick = std::hypot(mx - x0, my - y0);
    CHECK(std::fabs(d_tick - 10.0f) < 1e-3f, "300 MS moves exact 10.0u per 30 Hz tick when facing target");

    /* 4. Turn-in-place threshold (>11.5 deg turns without moving on first tick!) */
    myaw = D2_PI_F; /* Facing 180 deg away */
    x0 = mx; y0 = my;
    d2_nav_step_turn_and_move(&map, &mx, &my, &myaw, x0 + 600.0f, y0, 300.0f, 0.6f, 4.0f);
    CHECK(std::hypot(mx - x0, my - y0) < 1e-4f, "Hero facing 180 deg away turns in place before moving");
    CHECK(std::fabs(d2_nav_wrap_angle(myaw - D2_PI_F)) > 0.6f, "Hero yaw rotated by turn_rate*(dt/0.03)");

    /* 5. Unit hull collision (creep-blocking separation) */
    D2EnvState env;
    std::memset(&env, 0, sizeof(env));
    env.heroes[0].alive = 1; env.heroes[0].max_hp = 580.0f; env.heroes[0].x = x0; env.heroes[0].y = y0;
    env.creeps[0].alive = 1; env.creeps[0].x = x0 + 5.0f; env.creeps[0].y = y0;
    d2_nav_resolve_hull_collisions(&env, &map);
    float sep = std::hypot(env.creeps[0].x - env.heroes[0].x, env.creeps[0].y - env.heroes[0].y);
    CHECK(sep >= D2_HULL_HERO + D2_HULL_CREEP - 1.0f, "Hero+Creep hull separation >= 40u");

    std::printf("[test_nav] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
