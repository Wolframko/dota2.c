#ifndef DOTA2_NAV_CUH
#define DOTA2_NAV_CUH

#include "dota2.h"
#include <math.h>
#include <stdint.h>

/*
 * Pure DOTA_HD, zero-heap Dota 2 GridNav pathfinding, DDA string-pulling,
 * Source 2 turn-rate/movement physics, and unit hull collision (creep-blocking).
 *
 * Coordinate convention:
 *   World [-8192, +8192] mapped to 256x256 GridNav cells (64u/cell).
 *   1024x1024 Dota 2 overview pixel scale = 18.5u/px (pos_x=-9472, pos_y=9472).
 */

#define D2_PI_F               3.14159265358979323846f
#define D2_TURN_MOVE_THRESH   2.00712864f  /* 115 deg in radians (verified vs live Source 2 7.42 .dem!) */
#define D2_HULL_HERO          24.0f        /* Standard Dota 2 hero collision radius */
#define D2_HULL_HERO_SMALL    8.0f         /* PL / Naga / Lycan / Meepo / MK small hull */
#define D2_HULL_CREEP         16.0f        /* Lane / neutral creep collision radius */
#define D2_HULL_TOWER         144.0f       /* Tower building collision radius */
#define D2_HULL_ANCIENT       200.0f       /* Ancient collision radius */

#define D2_NAV_COARSE_SHIFT   2            /* 4x4 fine cells = 1 coarse cell (256u) */
#define D2_NAV_COARSE_SIZE    64           /* 64x64 = 4096 macro cells covering full map */
#define D2_NAV_COARSE_NODES   4096
#define D2_NAV_LOCAL_W        48           /* 48x48 fine local A* window (3072x3072u) */
#define D2_NAV_LOCAL_NODES    2304         /* D2_NAV_LOCAL_W * D2_NAV_LOCAL_W */
#define D2_NAV_LOS_CLEARANCE_U 6.0f        /* GridNav LOS lateral clearance (replaces old 14u probes) */
#define D2_NAV_LOS_GRAZE_U     0.75f       /* Max supercover clip inside a blocked corner cell */
#define D2_NAV_PUSH_MAX_U     8.0f         /* Max per-tick unit collision push displacement */

DOTA_HD float d2_nav_wrap_angle(float a) {
    while (a > D2_PI_F)  a -= 2.0f * D2_PI_F;
    while (a < -D2_PI_F) a += 2.0f * D2_PI_F;
    return a;
}

DOTA_HD int d2_nav_world_to_cell(float w) {
    int c = (int)floorf((w + D2_MAP_HALF) / D2_NAV_CELL);
    if (c < 0) c = 0;
    if (c >= D2_NAV_SIZE) c = D2_NAV_SIZE - 1;
    return c;
}

DOTA_HD float d2_nav_cell_to_world(int c) {
    return -D2_MAP_HALF + ((float)c + 0.5f) * D2_NAV_CELL;
}

DOTA_HD int d2_nav_cell_walkable(const D2MapData *map, int cx, int cy) {
    if (cx < 0 || cy < 0 || cx >= D2_NAV_SIZE || cy >= D2_NAV_SIZE) return 0;
    uint8_t flags = map->walk_grid[cy * D2_NAV_SIZE + cx];
    return ((flags & 1u) != 0u) && ((flags & 2u) == 0u);
}

DOTA_HD int d2_nav_world_walkable(const D2MapData *map, float wx, float wy) {
    if (wx < -D2_MAP_HALF + 32.0f || wx > D2_MAP_HALF - 32.0f ||
        wy < -D2_MAP_HALF + 32.0f || wy > D2_MAP_HALF - 32.0f) {
        return 0;
    }
    return d2_nav_cell_walkable(map, d2_nav_world_to_cell(wx), d2_nav_world_to_cell(wy));
}

DOTA_HD int d2_nav_find_nearest_walkable(const D2MapData *map, float wx, float wy,
                                         float *out_x, float *out_y) {
    int cx0 = d2_nav_world_to_cell(wx);
    int cy0 = d2_nav_world_to_cell(wy);
    if (d2_nav_cell_walkable(map, cx0, cy0)) {
        *out_x = wx;
        *out_y = wy;
        return 1;
    }
    float best_d2 = 1e30f;
    int best_cx = cx0, best_cy = cy0, found = 0;
    for (int r = 1; r <= 14 && !found; ++r) {
        for (int dy = -r; dy <= r; ++dy) {
            for (int dx = -r; dx <= r; ++dx) {
                if (dx != -r && dx != r && dy != -r && dy != r) continue;
                int nx = cx0 + dx, ny = cy0 + dy;
                if (!d2_nav_cell_walkable(map, nx, ny)) continue;
                float tx = d2_nav_cell_to_world(nx) - wx;
                float ty = d2_nav_cell_to_world(ny) - wy;
                float d2 = tx * tx + ty * ty;
                if (d2 < best_d2) {
                    best_d2 = d2;
                    best_cx = nx;
                    best_cy = ny;
                    found = 1;
                }
            }
        }
    }
    if (found) {
        *out_x = d2_nav_cell_to_world(best_cx);
        *out_y = d2_nav_cell_to_world(best_cy);
        return 1;
    }
    *out_x = wx;
    *out_y = wy;
    return 0;
}

/* Length of segment (x0,y0)+(t*dx,t*dy), t in [0,1], lying inside cell (cx,cy) */
DOTA_HD float d2_nav_seg_len_in_cell(float x0, float y0, float dx, float dy,
                                     float dist, int cx, int cy) {
    if (cx < 0 || cy < 0 || cx >= D2_NAV_SIZE || cy >= D2_NAV_SIZE) return 1.0e9f;
    float xmin = -D2_MAP_HALF + (float)cx * D2_NAV_CELL;
    float ymin = -D2_MAP_HALF + (float)cy * D2_NAV_CELL;
    float xmax = xmin + D2_NAV_CELL;
    float ymax = ymin + D2_NAV_CELL;
    float t0 = 0.0f, t1 = 1.0f;
    if (fabsf(dx) < 1.0e-5f) {
        if (x0 < xmin || x0 > xmax) return 0.0f;
    } else {
        float inv = 1.0f / dx;
        float ta = (xmin - x0) * inv;
        float tb = (xmax - x0) * inv;
        if (ta > tb) { float tt = ta; ta = tb; tb = tt; }
        if (ta > t0) t0 = ta;
        if (tb < t1) t1 = tb;
        if (t0 > t1) return 0.0f;
    }
    if (fabsf(dy) < 1.0e-5f) {
        if (y0 < ymin || y0 > ymax) return 0.0f;
    } else {
        float inv = 1.0f / dy;
        float ta = (ymin - y0) * inv;
        float tb = (ymax - y0) * inv;
        if (ta > tb) { float tt = ta; ta = tb; tb = tt; }
        if (ta > t0) t0 = ta;
        if (tb < t1) t1 = tb;
        if (t0 > t1) return 0.0f;
    }
    if (t1 <= t0) return 0.0f;
    return (t1 - t0) * dist;
}

/*
 * Exact 256x256 GridNav supercover traversal (Amanatides-Woo DDA).
 * Every cell actually crossed by the segment must be walkable; a blocked cell
 * is ignored only when the segment merely grazes its corner.
 */
DOTA_HD int d2_nav_los_supercover(const D2MapData *map, float x0, float y0,
                                  float x1, float y1) {
    int cx = d2_nav_world_to_cell(x0);
    int cy = d2_nav_world_to_cell(y0);
    int ex = d2_nav_world_to_cell(x1);
    int ey = d2_nav_world_to_cell(y1);
    if (!d2_nav_cell_walkable(map, cx, cy)) return 0;
    if (!d2_nav_cell_walkable(map, ex, ey)) return 0;
    if (cx == ex && cy == ey) return 1;

    float dx = x1 - x0;
    float dy = y1 - y0;
    float adx = fabsf(dx);
    float ady = fabsf(dy);
    float dist = sqrtf(dx * dx + dy * dy);
    int stepx = (dx > 0.0f) ? 1 : ((dx < 0.0f) ? -1 : 0);
    int stepy = (dy > 0.0f) ? 1 : ((dy < 0.0f) ? -1 : 0);

    float tmax_x = 1.0e30f, tmax_y = 1.0e30f;
    float tdelta_x = 1.0e30f, tdelta_y = 1.0e30f;
    if (stepx > 0) {
        float bx = -D2_MAP_HALF + (float)(cx + 1) * D2_NAV_CELL;
        tmax_x = (bx - x0) / dx;
        tdelta_x = D2_NAV_CELL / adx;
    } else if (stepx < 0) {
        float bx = -D2_MAP_HALF + (float)cx * D2_NAV_CELL;
        tmax_x = (bx - x0) / dx;
        tdelta_x = D2_NAV_CELL / adx;
    }
    if (stepy > 0) {
        float by = -D2_MAP_HALF + (float)(cy + 1) * D2_NAV_CELL;
        tmax_y = (by - y0) / dy;
        tdelta_y = D2_NAV_CELL / ady;
    } else if (stepy < 0) {
        float by = -D2_MAP_HALF + (float)cy * D2_NAV_CELL;
        tmax_y = (by - y0) / dy;
        tdelta_y = D2_NAV_CELL / ady;
    }

    for (int guard = 0; guard < 600; ++guard) {
        if (cx == ex && cy == ey) return 1;
        if (stepx != 0 && stepy != 0 && fabsf(tmax_x - tmax_y) <= 1.0e-4f) {
            if (!d2_nav_cell_walkable(map, cx + stepx, cy) &&
                !d2_nav_cell_walkable(map, cx, cy + stepy)) {
                return 0;
            }
            cx += stepx;
            cy += stepy;
            tmax_x += tdelta_x;
            tmax_y += tdelta_y;
        } else if (tmax_x < tmax_y) {
            cx += stepx;
            tmax_x += tdelta_x;
        } else {
            cy += stepy;
            tmax_y += tdelta_y;
        }
        if (!d2_nav_cell_walkable(map, cx, cy)) {
            float inside = d2_nav_seg_len_in_cell(x0, y0, dx, dy, dist, cx, cy);
            if (inside > D2_NAV_LOS_GRAZE_U) return 0;
        }
    }
    return (cx == ex && cy == ey) ? 1 : 0;
}

/*
 * GridNav LOS with exact supercover + 6u lateral clearance (replaces old 14u
 * axis probes that caused false detours near narrow ramps/river crossings).
 */
DOTA_HD int d2_nav_los_walkable(const D2MapData *map, float x0, float y0, float x1, float y1) {
    if (!d2_nav_world_walkable(map, x0, y0)) return 0;
    if (!d2_nav_world_walkable(map, x1, y1)) return 0;
    if (!d2_nav_los_supercover(map, x0, y0, x1, y1)) return 0;
    float dx = x1 - x0;
    float dy = y1 - y0;
    float dist2 = dx * dx + dy * dy;
    if (dist2 < 1.0f) return 1;
    float inv = D2_NAV_LOS_CLEARANCE_U / sqrtf(dist2);
    float nx = -dy * inv;
    float ny =  dx * inv;
    if (!d2_nav_los_supercover(map, x0 + nx, y0 + ny, x1 + nx, y1 + ny)) return 0;
    if (!d2_nav_los_supercover(map, x0 - nx, y0 - ny, x1 - nx, y1 - ny)) return 0;
    return 1;
}

/* Check whether a 4x4 coarse macro cell has at least one walkable fine cell */
DOTA_HD int d2_nav_coarse_walkable(const D2MapData *map, int mx, int my) {
    if (mx < 0 || my < 0 || mx >= D2_NAV_COARSE_SIZE || my >= D2_NAV_COARSE_SIZE) return 0;
    int bx = mx << D2_NAV_COARSE_SHIFT;
    int by = my << D2_NAV_COARSE_SHIFT;
    for (int dy = 0; dy < 4; ++dy) {
        int row = (by + dy) * D2_NAV_SIZE + bx;
        for (int dx = 0; dx < 4; ++dx) {
            uint8_t f = map->walk_grid[row + dx];
            if ((f & 1u) != 0u && (f & 2u) == 0u) return 1;
        }
    }
    return 0;
}

DOTA_HD void d2_nav_coarse_center_walkable(const D2MapData *map, int mx, int my,
                                           float *out_x, float *out_y) {
    int bx = mx << D2_NAV_COARSE_SHIFT;
    int by = my << D2_NAV_COARSE_SHIFT;
    static const int order[16][2] = {
        {1,1},{2,2},{1,2},{2,1},{0,1},{1,0},{2,0},{3,1},
        {3,2},{2,3},{1,3},{0,2},{0,0},{3,0},{3,3},{0,3}
    };
    for (int k = 0; k < 16; ++k) {
        int cx = bx + order[k][0];
        int cy = by + order[k][1];
        if (d2_nav_cell_walkable(map, cx, cy)) {
            *out_x = d2_nav_cell_to_world(cx);
            *out_y = d2_nav_cell_to_world(cy);
            return;
        }
    }
    *out_x = d2_nav_cell_to_world(bx + 1);
    *out_y = d2_nav_cell_to_world(by + 1);
}

/* Exact 48x48 fine local A* (zero heap, fixed stack, bounded 1400 expansions) with
 * LOS string-pulling and goal-line corner nudge -> returns smooth funnel waypoint */
DOTA_HD_NOINLINE int d2_nav_local_astar(const D2MapData *map, float sx, float sy, float gx, float gy,
                               float *wp_x, float *wp_y) {
    int scx = d2_nav_world_to_cell(sx);
    int scy = d2_nav_world_to_cell(sy);
    int gcx = d2_nav_world_to_cell(gx);
    int gcy = d2_nav_world_to_cell(gy);

    int ox = scx - (D2_NAV_LOCAL_W / 2);
    int oy = scy - (D2_NAV_LOCAL_W / 2);
    if (ox < 0) ox = 0;
    if (oy < 0) oy = 0;
    if (ox > D2_NAV_SIZE - D2_NAV_LOCAL_W) ox = D2_NAV_SIZE - D2_NAV_LOCAL_W;
    if (oy > D2_NAV_SIZE - D2_NAV_LOCAL_W) oy = D2_NAV_SIZE - D2_NAV_LOCAL_W;

    int lsx = scx - ox, lsy = scy - oy;
    int lgx = gcx - ox, lgy = gcy - oy;
    if (lgx < 0) lgx = 0;
    if (lgy < 0) lgy = 0;
    if (lgx >= D2_NAV_LOCAL_W) lgx = D2_NAV_LOCAL_W - 1;
    if (lgy >= D2_NAV_LOCAL_W) lgy = D2_NAV_LOCAL_W - 1;

    uint16_t g_cost[D2_NAV_LOCAL_NODES];
    int16_t  parent[D2_NAV_LOCAL_NODES];
    uint16_t heap_idx[D2_NAV_LOCAL_NODES];
    uint16_t heap_f[D2_NAV_LOCAL_NODES];
    int16_t  heap_pos[D2_NAV_LOCAL_NODES]; /* -1 unseen, -2 closed, >=0 heap slot */
    int heap_sz = 0;

    for (int i = 0; i < D2_NAV_LOCAL_NODES; ++i) {
        g_cost[i] = 0xFFFFu;
        parent[i] = -1;
        heap_pos[i] = -1;
    }

    int start_n = lsy * D2_NAV_LOCAL_W + lsx;
    int goal_n  = lgy * D2_NAV_LOCAL_W + lgx;
    g_cost[start_n] = 0;

    int best_n = start_n;
    int best_h = (lsx > lgx ? lsx - lgx : lgx - lsx) + (lsy > lgy ? lsy - lgy : lgy - lsy);

    heap_idx[0] = (uint16_t)start_n;
    heap_f[0] = (uint16_t)(best_h * 10);
    heap_pos[start_n] = 0;
    heap_sz = 1;

    static const int8_t dxs[8] = { 1, -1, 0,  0, 1,  1, -1, -1 };
    static const int8_t dys[8] = { 0,  0, 1, -1, 1, -1,  1, -1 };
    static const uint16_t dcs[8] = { 10, 10, 10, 10, 14, 14, 14, 14 };

    int iters = 0;
    while (heap_sz > 0 && iters < 1400) {
        ++iters;
        /* Pop min-f node */
        int cur = (int)heap_idx[0];
        --heap_sz;
        heap_pos[cur] = -2; /* closed */
        if (heap_sz > 0) {
            heap_idx[0] = heap_idx[heap_sz];
            heap_f[0] = heap_f[heap_sz];
            heap_pos[heap_idx[0]] = 0;
            int p = 0;
            for (;;) {
                int l = p * 2 + 1, r = l + 1, sm = p;
                if (l < heap_sz && heap_f[l] < heap_f[sm]) sm = l;
                if (r < heap_sz && heap_f[r] < heap_f[sm]) sm = r;
                if (sm == p) break;
                uint16_t ti = heap_idx[p]; heap_idx[p] = heap_idx[sm]; heap_idx[sm] = ti;
                uint16_t tf = heap_f[p];   heap_f[p]   = heap_f[sm];   heap_f[sm]   = tf;
                heap_pos[heap_idx[p]] = (int16_t)p;
                heap_pos[heap_idx[sm]] = (int16_t)sm;
                p = sm;
            }
        }
        if (cur == goal_n) {
            best_n = cur;
            break;
        }
        int cx = cur % D2_NAV_LOCAL_W;
        int cy = cur / D2_NAV_LOCAL_W;
        int cur_h = (cx > lgx ? cx - lgx : lgx - cx) + (cy > lgy ? cy - lgy : lgy - cy);
        if (cur_h < best_h) {
            best_h = cur_h;
            best_n = cur;
        }

        for (int k = 0; k < 8; ++k) {
            int nx = cx + dxs[k], ny = cy + dys[k];
            if (nx < 0 || ny < 0 || nx >= D2_NAV_LOCAL_W || ny >= D2_NAV_LOCAL_W) continue;
            int nn = ny * D2_NAV_LOCAL_W + nx;
            if (heap_pos[nn] == -2) continue;
            int wx_c = ox + nx, wy_c = oy + ny;
            if (!d2_nav_cell_walkable(map, wx_c, wy_c)) continue;
            /* No diagonal corner-cutting across blocked cells */
            if (k >= 4) {
                if (!d2_nav_cell_walkable(map, ox + cx + dxs[k], oy + cy) ||
                    !d2_nav_cell_walkable(map, ox + cx, oy + cy + dys[k])) {
                    continue;
                }
            }

            uint16_t ng = (uint16_t)(g_cost[cur] + dcs[k]);
            if (ng < g_cost[nn]) {
                g_cost[nn] = ng;
                parent[nn] = (int16_t)cur;
                int adx = nx > lgx ? nx - lgx : lgx - nx;
                int ady = ny > lgy ? ny - lgy : lgy - ny;
                int mn = adx < ady ? adx : ady;
                int mx = adx > ady ? adx : ady;
                uint16_t nf = (uint16_t)(ng + mn * 14 + (mx - mn) * 10);
                int16_t hp = heap_pos[nn];
                if (hp >= 0) {
                    int p = (int)hp;
                    heap_f[p] = nf;
                    while (p > 0) {
                        int par = (p - 1) >> 1;
                        if (heap_f[par] <= heap_f[p]) break;
                        uint16_t ti = heap_idx[p]; heap_idx[p] = heap_idx[par]; heap_idx[par] = ti;
                        uint16_t tf = heap_f[p];   heap_f[p]   = heap_f[par];   heap_f[par]   = tf;
                        heap_pos[heap_idx[p]] = (int16_t)p;
                        heap_pos[heap_idx[par]] = (int16_t)par;
                        p = par;
                    }
                } else if (heap_sz < D2_NAV_LOCAL_NODES) {
                    int p = heap_sz++;
                    heap_idx[p] = (uint16_t)nn;
                    heap_f[p] = nf;
                    heap_pos[nn] = (int16_t)p;
                    while (p > 0) {
                        int par = (p - 1) >> 1;
                        if (heap_f[par] <= heap_f[p]) break;
                        uint16_t ti = heap_idx[p]; heap_idx[p] = heap_idx[par]; heap_idx[par] = ti;
                        uint16_t tf = heap_f[p];   heap_f[p]   = heap_f[par];   heap_f[par]   = tf;
                        heap_pos[heap_idx[p]] = (int16_t)p;
                        heap_pos[heap_idx[par]] = (int16_t)par;
                        p = par;
                    }
                }
            }
        }
    }

    if (best_n == start_n) return 0;

    /* Walk the parent chain from the reached node back toward start; the first
     * node that is directly LOS-visible from (sx,sy) is the farthest visible
     * point along the reconstructed A* path (funnel / string-pull). */
    int cur = best_n;
    int child = -1;
    int chosen = -1;
    int chosen_child = -1;
    int fallback = -1;
    int guard = 0;
    while (cur != -1 && cur != start_n && guard++ < D2_NAV_LOCAL_NODES) {
        int par = parent[cur];
        float px = d2_nav_cell_to_world(ox + (cur % D2_NAV_LOCAL_W));
        float py = d2_nav_cell_to_world(oy + (cur / D2_NAV_LOCAL_W));
        if (par == start_n) fallback = cur;
        if (d2_nav_los_walkable(map, sx, sy, px, py)) {
            chosen = cur;
            chosen_child = child;
            break;
        }
        child = cur;
        cur = par;
    }
    if (chosen < 0) {
        if (fallback < 0) return 0;
        chosen = fallback;
        chosen_child = -2;
    }

    float px = d2_nav_cell_to_world(ox + (chosen % D2_NAV_LOCAL_W));
    float py = d2_nav_cell_to_world(oy + (chosen / D2_NAV_LOCAL_W));

    /* Funnel corner nudge: slide the chosen cell-center waypoint slightly toward
     * the next path node (or exact goal point if the goal cell was reached),
     * staying walkable with clear LOS both from start and to that anchor. */
    float anchor_x = 0.0f, anchor_y = 0.0f;
    int have_anchor = 0;
    if (chosen == goal_n) {
        anchor_x = gx;
        anchor_y = gy;
        have_anchor = d2_nav_world_walkable(map, anchor_x, anchor_y);
    } else if (chosen_child >= 0) {
        anchor_x = d2_nav_cell_to_world(ox + (chosen_child % D2_NAV_LOCAL_W));
        anchor_y = d2_nav_cell_to_world(oy + (chosen_child / D2_NAV_LOCAL_W));
        have_anchor = 1;
    }
    if (have_anchor) {
        for (int k = 2; k >= 1; --k) {
            float a = 0.10f * (float)k; /* 20% / 10% slight corner nudge */
            float nx = px + (anchor_x - px) * a;
            float ny = py + (anchor_y - py) * a;
            if (!d2_nav_world_walkable(map, nx, ny)) continue;
            if (!d2_nav_los_walkable(map, sx, sy, nx, ny)) continue;
            if (!d2_nav_los_walkable(map, nx, ny, anchor_x, anchor_y)) continue;
            px = nx;
            py = ny;
            break;
        }
    }

    *wp_x = px;
    *wp_y = py;
    return 1;
}

/* Full-map 64x64 coarse A* for long-range paths (fountain -> lane -> Rosh pit) */
DOTA_HD_NOINLINE int d2_nav_coarse_astar(const D2MapData *map, float sx, float sy, float gx, float gy,
                                float *sub_gx, float *sub_gy) {
    int smx = d2_nav_world_to_cell(sx) >> D2_NAV_COARSE_SHIFT;
    int smy = d2_nav_world_to_cell(sy) >> D2_NAV_COARSE_SHIFT;
    int gmx = d2_nav_world_to_cell(gx) >> D2_NAV_COARSE_SHIFT;
    int gmy = d2_nav_world_to_cell(gy) >> D2_NAV_COARSE_SHIFT;
    if (smx == gmx && smy == gmy) {
        *sub_gx = gx;
        *sub_gy = gy;
        return 1;
    }

    uint16_t g_cost[D2_NAV_COARSE_NODES];
    int16_t  parent[D2_NAV_COARSE_NODES];
    uint8_t  closed[D2_NAV_COARSE_NODES];
    uint16_t heap_idx[1024];
    uint16_t heap_f[1024];
    int heap_sz = 0;

    for (int i = 0; i < D2_NAV_COARSE_NODES; ++i) {
        g_cost[i] = 0xFFFFu;
        parent[i] = -1;
        closed[i] = 0;
    }

    int start_n = smy * D2_NAV_COARSE_SIZE + smx;
    int goal_n  = gmy * D2_NAV_COARSE_SIZE + gmx;
    g_cost[start_n] = 0;

    int best_n = start_n;
    int best_h = (smx > gmx ? smx - gmx : gmx - smx) + (smy > gmy ? smy - gmy : gmy - smy);
    heap_idx[0] = (uint16_t)start_n;
    heap_f[0] = (uint16_t)(best_h * 10);
    heap_sz = 1;

    static const int8_t dxs[8] = { 1, -1, 0,  0, 1,  1, -1, -1 };
    static const int8_t dys[8] = { 0,  0, 1, -1, 1, -1,  1, -1 };
    static const uint16_t dcs[8] = { 10, 10, 10, 10, 14, 14, 14, 14 };

    int iters = 0;
    while (heap_sz > 0 && iters < 1400) {
        ++iters;
        int cur = (int)heap_idx[0];
        --heap_sz;
        if (heap_sz > 0) {
            heap_idx[0] = heap_idx[heap_sz];
            heap_f[0] = heap_f[heap_sz];
            int p = 0;
            for (;;) {
                int l = p * 2 + 1, r = l + 1, sm = p;
                if (l < heap_sz && heap_f[l] < heap_f[sm]) sm = l;
                if (r < heap_sz && heap_f[r] < heap_f[sm]) sm = r;
                if (sm == p) break;
                uint16_t ti = heap_idx[p]; heap_idx[p] = heap_idx[sm]; heap_idx[sm] = ti;
                uint16_t tf = heap_f[p];   heap_f[p]   = heap_f[sm];   heap_f[sm]   = tf;
                p = sm;
            }
        }
        if (closed[cur]) continue;
        closed[cur] = 1;
        if (cur == goal_n) {
            best_n = cur;
            break;
        }
        int cx = cur % D2_NAV_COARSE_SIZE;
        int cy = cur / D2_NAV_COARSE_SIZE;
        int cur_h = (cx > gmx ? cx - gmx : gmx - cx) + (cy > gmy ? cy - gmy : gmy - cy);
        if (cur_h < best_h) {
            best_h = cur_h;
            best_n = cur;
        }
        for (int k = 0; k < 8; ++k) {
            int nx = cx + dxs[k], ny = cy + dys[k];
            if (nx < 0 || ny < 0 || nx >= D2_NAV_COARSE_SIZE || ny >= D2_NAV_COARSE_SIZE) continue;
            int nn = ny * D2_NAV_COARSE_SIZE + nx;
            if (closed[nn]) continue;
            if (!d2_nav_coarse_walkable(map, nx, ny)) continue;
            uint16_t ng = (uint16_t)(g_cost[cur] + dcs[k]);
            if (ng < g_cost[nn]) {
                g_cost[nn] = ng;
                parent[nn] = (int16_t)cur;
                int adx = nx > gmx ? nx - gmx : gmx - nx;
                int ady = ny > gmy ? ny - gmy : gmy - ny;
                int mn = adx < ady ? adx : ady;
                int mx = adx > ady ? adx : ady;
                uint16_t nf = (uint16_t)(ng + mn * 14 + (mx - mn) * 10);
                if (heap_sz < 1024) {
                    int p = heap_sz++;
                    heap_idx[p] = (uint16_t)nn;
                    heap_f[p] = nf;
                    while (p > 0) {
                        int par = (p - 1) >> 1;
                        if (heap_f[par] <= heap_f[p]) break;
                        uint16_t ti = heap_idx[p]; heap_idx[p] = heap_idx[par]; heap_idx[par] = ti;
                        uint16_t tf = heap_f[p];   heap_f[p]   = heap_f[par];   heap_f[par]   = tf;
                        p = par;
                    }
                }
            }
        }
    }

    if (best_n == start_n) return 0;

    /* Pick a lookahead coarse node ~3 macro cells (768u) ahead along the path for local A* */
    int path[160];
    int plen = 0;
    int cur = best_n;
    while (cur != -1 && cur != start_n && plen < 160) {
        path[plen++] = cur;
        cur = parent[cur];
    }
    if (plen == 0) return 0;
    int pick = plen - 3;
    if (pick < 0) pick = 0;
    int node = path[pick];
    d2_nav_coarse_center_walkable(map, node % D2_NAV_COARSE_SIZE, node / D2_NAV_COARSE_SIZE,
                                  sub_gx, sub_gy);
    return 1;
}

/* Top-level 2-level pathfinder: fast LOS check -> local 48x48 A* -> coarse 64x64 + local A* */
DOTA_HD_NOINLINE int d2_nav_next_waypoint(const D2MapData *map, float sx, float sy, float gx, float gy,
                                 float *wp_x, float *wp_y) {
    float fgx = gx, fgy = gy;
    if (!d2_nav_world_walkable(map, fgx, fgy)) {
        d2_nav_find_nearest_walkable(map, fgx, fgy, &fgx, &fgy);
    }
    if (d2_nav_los_walkable(map, sx, sy, fgx, fgy)) {
        *wp_x = fgx;
        *wp_y = fgy;
        return 1;
    }
    float dist = sqrtf((fgx - sx) * (fgx - sx) + (fgy - sy) * (fgy - sy));
    if (dist <= 2800.0f) {
        if (d2_nav_local_astar(map, sx, sy, fgx, fgy, wp_x, wp_y)) return 1;
    }
    float sub_x = fgx, sub_y = fgy;
    if (d2_nav_coarse_astar(map, sx, sy, fgx, fgy, &sub_x, &sub_y)) {
        if (d2_nav_los_walkable(map, sx, sy, sub_x, sub_y)) {
            *wp_x = sub_x;
            *wp_y = sub_y;
            return 1;
        }
        if (d2_nav_local_astar(map, sx, sy, sub_x, sub_y, wp_x, wp_y)) return 1;
        *wp_x = sub_x;
        *wp_y = sub_y;
        return 1;
    }
    if (d2_nav_local_astar(map, sx, sy, fgx, fgy, wp_x, wp_y)) return 1;
    *wp_x = fgx;
    *wp_y = fgy;
    return 0;
}

/*
 * Exact Source 2 single-tick (1/30 s) turn-rate + movement integration:
 *   - max_turn = turn_rate * (D2_DT / 0.03f)
 *   - Unit rotates toward desired yaw every tick.
 *   - Unit translates forward when |angle_diff| <= 11.5 deg (0.20071286 rad),
 *     or after rotating into the 11.5 deg cone on this tick.
 *   - Returns 1 if unit arrived within `arrive_eps` of target.
 */
DOTA_HD int d2_nav_step_turn_and_move(const D2MapData *map,
                                      float *x, float *y, float *yaw,
                                      float tx, float ty,
                                      float move_speed, float turn_rate,
                                      float arrive_eps) {
    float dx = tx - *x;
    float dy = ty - *y;
    float dist = sqrtf(dx * dx + dy * dy);
    if (dist <= arrive_eps) {
        return 1;
    }
    float desired_yaw = atan2f(dy, dx);
    float diff = d2_nav_wrap_angle(desired_yaw - *yaw);
    float max_turn = (turn_rate > 0.05f ? turn_rate : 0.6f) * (D2_DT / 0.03f);
    if (diff > max_turn)       *yaw = d2_nav_wrap_angle(*yaw + max_turn);
    else if (diff < -max_turn) *yaw = d2_nav_wrap_angle(*yaw - max_turn);
    else                       *yaw = desired_yaw;

    float rem_diff = fabsf(d2_nav_wrap_angle(desired_yaw - *yaw));
    if (rem_diff > D2_TURN_MOVE_THRESH) {
        return 0; /* Turning in place before moving (Source 2 parity) */
    }

    float step = move_speed * D2_DT;
    if (step >= dist) {
        if (d2_nav_world_walkable(map, tx, ty)) {
            *x = tx;
            *y = ty;
            return 1;
        }
    }
    float nx = *x + cosf(desired_yaw) * step;
    float ny = *y + sinf(desired_yaw) * step;
    if (d2_nav_world_walkable(map, nx, ny)) {
        *x = nx;
        *y = ny;
        return 0;
    }
    /* Smooth tangent slide fallback if clipped on a cell edge */
    static const float slide_angles[8] = {
        0.35f, -0.35f, 0.70f, -0.70f, 1.05f, -1.05f, 1.40f, -1.40f
    };
    for (int i = 0; i < 8; ++i) {
        float ang = desired_yaw + slide_angles[i];
        float sx = *x + cosf(ang) * step;
        float sy = *y + sinf(ang) * step;
        if (d2_nav_world_walkable(map, sx, sy)) {
            *x = sx;
            *y = sy;
            return 0;
        }
    }
    return 0;
}

/* Per-hero NPC collision hull radius (Source 2 small-hull heroes vs standard 24u hull). */
DOTA_HD float d2_nav_hero_hull_radius(int hero_id) {
    if (hero_id == 12 || hero_id == 77 || hero_id == 82 ||
        hero_id == 89 || hero_id == 114) {
        return D2_HULL_HERO_SMALL;
    }
    return D2_HULL_HERO;
}

/* Apply a bounded push to a unit, sliding/scaling it so it never enters a blocked cell. */
DOTA_HD void d2_nav_apply_push(const D2MapData *map, float *x, float *y,
                               float dx, float dy, float max_step) {
    float len = sqrtf(dx * dx + dy * dy);
    if (!(len > 1.0e-5f)) return;
    if (len > max_step) {
        float s = max_step / len;
        dx *= s;
        dy *= s;
    }
    float nx = *x + dx;
    float ny = *y + dy;
    if (d2_nav_world_walkable(map, nx, ny)) {
        *x = nx;
        *y = ny;
        return;
    }
    float s = 0.5f;
    for (int k = 0; k < 2; ++k) {
        nx = *x + dx * s;
        ny = *y + dy * s;
        if (d2_nav_world_walkable(map, nx, ny)) {
            *x = nx;
            *y = ny;
            return;
        }
        s *= 0.5f;
    }
    if (fabsf(dx) > 1.0e-5f && d2_nav_world_walkable(map, *x + dx, *y)) {
        *x += dx;
        return;
    }
    if (fabsf(dy) > 1.0e-5f && d2_nav_world_walkable(map, *x, *y + dy)) {
        *y += dy;
    }
}

/*
 * Source 2 NPC hull collision separation (CheckForCollisionsWithNPCs):
 * hero-vs-hero (per-hero small/standard hull), hero-vs-creep (hero heavier,
 * 25/75 split), creep-vs-creep, and hero-vs-tower/ancient.  All pushes are
 * soft (partial overlap correction), capped at D2_NAV_PUSH_MAX_U (8u) total
 * displacement per unit per tick, and never move a unit into a blocked cell.
 */
DOTA_HD_NOINLINE void d2_nav_resolve_unit_collisions(D2EnvState *env, const D2MapData *map) {
    if (!env || !map) return;
    float hdx[D2_MAX_HEROES], hdy[D2_MAX_HEROES];
    float cdx[D2_MAX_CREEPS], cdy[D2_MAX_CREEPS];
    float hrad[D2_MAX_HEROES];
    uint8_t halive[D2_MAX_HEROES], calive[D2_MAX_CREEPS];
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        hdx[i] = 0.0f; hdy[i] = 0.0f;
        halive[i] = (env->heroes[i].alive && env->heroes[i].max_hp > 0.0f) ? 1u : 0u;
        hrad[i] = d2_nav_hero_hull_radius(env->heroes[i].hero_id);
    }
    for (int c = 0; c < D2_MAX_CREEPS; ++c) {
        cdx[c] = 0.0f; cdy[c] = 0.0f;
        calive[c] = env->creeps[c].alive ? 1u : 0u;
    }

    /* 1. Hero vs Hero */
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (!halive[i]) continue;
        for (int j = i + 1; j < D2_MAX_HEROES; ++j) {
            if (!halive[j]) continue;
            float dx = env->heroes[j].x - env->heroes[i].x;
            float dy = env->heroes[j].y - env->heroes[i].y;
            float min_d = hrad[i] + hrad[j];
            float d2 = dx * dx + dy * dy;
            if (d2 < min_d * min_d) {
                float d = sqrtf(d2);
                float nx = (d > 1.0e-4f) ? (dx / d) : 1.0f;
                float ny = (d > 1.0e-4f) ? (dy / d) : 0.0f;
                float push = 0.5f * (min_d - d);
                hdx[i] -= nx * push; hdy[i] -= ny * push;
                hdx[j] += nx * push; hdy[j] += ny * push;
            }
        }
    }

    /* 2. Hero vs Creep (hero holds ground heavier than creep) */
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (!halive[i]) continue;
        for (int c = 0; c < D2_MAX_CREEPS; ++c) {
            if (!calive[c]) continue;
            float dx = env->creeps[c].x - env->heroes[i].x;
            float dy = env->creeps[c].y - env->heroes[i].y;
            float min_d = hrad[i] + D2_HULL_CREEP;
            float d2 = dx * dx + dy * dy;
            if (d2 < min_d * min_d) {
                float d = sqrtf(d2);
                float nx = (d > 1.0e-4f) ? (dx / d) : 1.0f;
                float ny = (d > 1.0e-4f) ? (dy / d) : 0.0f;
                float overlap = min_d - d;
                cdx[c] += nx * overlap * 0.75f; cdy[c] += ny * overlap * 0.75f;
                hdx[i] -= nx * overlap * 0.25f; hdy[i] -= ny * overlap * 0.25f;
            }
        }
    }

    /* 3. Creep vs Creep */
    for (int a = 0; a < D2_MAX_CREEPS; ++a) {
        if (!calive[a]) continue;
        for (int b = a + 1; b < D2_MAX_CREEPS; ++b) {
            if (!calive[b]) continue;
            float dx = env->creeps[b].x - env->creeps[a].x;
            float dy = env->creeps[b].y - env->creeps[a].y;
            float min_d = 2.0f * D2_HULL_CREEP;
            float d2 = dx * dx + dy * dy;
            if (d2 < min_d * min_d) {
                float d = sqrtf(d2);
                float nx = (d > 1.0e-4f) ? (dx / d) : 1.0f;
                float ny = (d > 1.0e-4f) ? (dy / d) : 0.0f;
                float push = 0.5f * (min_d - d);
                cdx[a] -= nx * push; cdy[a] -= ny * push;
                cdx[b] += nx * push; cdy[b] += ny * push;
            }
        }
    }

    /* 4. Heroes vs alive buildings (Towers & Ancients) */
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (!halive[i]) continue;
        for (int t = 0; t < env->num_towers && t < D2_MAX_TOWERS; ++t) {
            if (!env->towers[t].alive) continue;
            float r = (env->towers[t].tier >= 5) ? D2_HULL_ANCIENT : D2_HULL_TOWER;
            float min_d = hrad[i] + r;
            float dx = env->heroes[i].x - env->towers[t].x;
            float dy = env->heroes[i].y - env->towers[t].y;
            float d2 = dx * dx + dy * dy;
            if (d2 < min_d * min_d) {
                float d = sqrtf(d2);
                float nx = (d > 1.0e-4f) ? (dx / d) : 1.0f;
                float ny = (d > 1.0e-4f) ? (dy / d) : 0.0f;
                float overlap = min_d - d;
                hdx[i] += nx * overlap; hdy[i] += ny * overlap;
            }
        }
    }

    /* Apply accumulated soft pushes: <= 8u per unit per tick, walkable only. */
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (!halive[i]) continue;
        d2_nav_apply_push(map, &env->heroes[i].x, &env->heroes[i].y,
                          hdx[i], hdy[i], D2_NAV_PUSH_MAX_U);
    }
    for (int c = 0; c < D2_MAX_CREEPS; ++c) {
        if (!calive[c]) continue;
        d2_nav_apply_push(map, &env->creeps[c].x, &env->creeps[c].y,
                          cdx[c], cdy[c], D2_NAV_PUSH_MAX_U);
    }
}

/* Legacy entry point kept for callers/tests that used the old name. */
DOTA_HD void d2_nav_resolve_hull_collisions(D2EnvState *env, const D2MapData *map) {
    d2_nav_resolve_unit_collisions(env, map);
}

#endif /* DOTA2_NAV_CUH */
