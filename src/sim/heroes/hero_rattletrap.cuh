#ifndef DOTA2_HERO_RATTLETRAP_CUH
#define DOTA2_HERO_RATTLETRAP_CUH

#include "hero_common.cuh"
#include "hero_nevermore.cuh"

/*
 * Clockwerk (npc_dota_hero_rattletrap, hero_id = 51) - Patch 7.42 kit:
 *   Q Battery Assault: periodic 275u magical shock every 0.7s for 10.5s,
 *      20/45/70/95 damage, 0.1s mini-stun, 24/22/20/18s CD, 70/75/80/85 mana.
 *   W Rocket Flare: global point AoE 600u, 80/120/160/200 magic after
 *      distance/2250s, 0.4s 100% slow, 20/18/16/14s CD, 35/40/45/50 mana.
 *   E Power Cogs: 215u AoE around caster, 55/110/165/220 magic + mana burn
 *      40/75/110/145 (+50% of burned mana as magic) + 300u knockback,
 *      5/6/7/8s field, 21/19/17/15s CD, 90 mana.
 *   R Hookshot: 4000/5000/6000 u/s BKB-piercing line, 125u latch, 175u stun
 *      AoE, 75/175/275 magic + 1.2/1.4/1.6s stun, pulls self to target,
 *      2000/2500/3000 range, 60/45/30s CD, 100/125/150 mana.
 *   Innate Armor Power: +0.55845% outgoing damage per armor point.
 */

#define D2_MOD_RATTLETRAP_BATTERY_ASSAULT        51001u
#define D2_MOD_RATTLETRAP_BATTERY_ASSAULT_STUN   51002u
#define D2_MOD_RATTLETRAP_POWER_COGS             51003u
#define D2_MOD_RATTLETRAP_POWER_COGS_KNOCKBACK   51004u
#define D2_MOD_RATTLETRAP_ROCKET_FLARE_SLOW      51005u
#define D2_MOD_RATTLETRAP_HOOKSHOT_STUN          51006u
#define D2_FX_RATTLETRAP_BATTERY_ASSAULT         51010u
#define D2_FX_RATTLETRAP_ROCKET_FLARE            51011u
#define D2_FX_RATTLETRAP_HOOKSHOT                51012u

#define D2_MOD_CLOCKWERK_BATTERY_ASSAULT         D2_MOD_RATTLETRAP_BATTERY_ASSAULT
#define D2_MOD_CLOCKWERK_BATTERY_ASSAULT_STUN    D2_MOD_RATTLETRAP_BATTERY_ASSAULT_STUN
#define D2_MOD_CLOCKWERK_POWER_COGS              D2_MOD_RATTLETRAP_POWER_COGS
#define D2_MOD_CLOCKWERK_ROCKET_FLARE_SLOW       D2_MOD_RATTLETRAP_ROCKET_FLARE_SLOW
#define D2_MOD_CLOCKWERK_HOOKSHOT_STUN           D2_MOD_RATTLETRAP_HOOKSHOT_STUN
#define D2_FX_CLOCKWERK_BATTERY_ASSAULT          D2_FX_RATTLETRAP_BATTERY_ASSAULT
#define D2_FX_CLOCKWERK_ROCKET_FLARE             D2_FX_RATTLETRAP_ROCKET_FLARE
#define D2_FX_CLOCKWERK_HOOKSHOT                 D2_FX_RATTLETRAP_HOOKSHOT
#define D2_FX_RATTLETRAP_BATTERY                 D2_FX_RATTLETRAP_BATTERY_ASSAULT
#define D2_FX_RATTLETRAP_HOOKSHOT_WAVE           D2_FX_RATTLETRAP_HOOKSHOT
#define D2_MOD_RATTLETRAP_COGS                  D2_MOD_RATTLETRAP_POWER_COGS
#define D2_MOD_RATTLETRAP_COGS_KNOCKBACK        D2_MOD_RATTLETRAP_POWER_COGS_KNOCKBACK
#define D2_MOD_RATTLETRAP_HOOKSHOT              D2_MOD_RATTLETRAP_HOOKSHOT_STUN
#define D2_MOD_RATTLETRAP_ROCKET_FLARE          D2_MOD_RATTLETRAP_ROCKET_FLARE_SLOW
#define D2_MOD_CLOCKWERK_POWER_COGS_KNOCKBACK   D2_MOD_RATTLETRAP_POWER_COGS_KNOCKBACK
#define D2_MOD_CLOCKWERK_COGS                   D2_MOD_RATTLETRAP_POWER_COGS
#define D2_FX_CLOCKWERK_COGS                    D2_FX_RATTLETRAP_BATTERY_ASSAULT
#define D2_FX_RATTLETRAP_COGS                   D2_FX_RATTLETRAP_BATTERY_ASSAULT
#define D2_FX_RATTLETRAP_HOOK                   D2_FX_RATTLETRAP_HOOKSHOT
#define D2_FX_RATTLETRAP_FLARE                  D2_FX_RATTLETRAP_ROCKET_FLARE

DOTA_HD int d2_hero_rattletrap_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_rattletrap_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_rattletrap_armor_power_per_armor_pct(void) {
    return 0.55845f;
}

DOTA_HD float d2_hero_rattletrap_damage_amp_armor(float armor) {
    if (armor <= 0.0f) return 1.0f;
    return 1.0f + armor * d2_hero_rattletrap_armor_power_per_armor_pct() * 0.01f;
}

DOTA_HD float d2_hero_rattletrap_damage_amp(const D2Hero *h) {
    if (!h) return 1.0f;
    return d2_hero_rattletrap_damage_amp_armor(h->armor);
}

DOTA_HD float d2_hero_rattletrap_battery_assault_damage(int rank) {
    static const float dmg[4] = { 20.0f, 45.0f, 70.0f, 95.0f };
    return dmg[d2_hero_rattletrap_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_rattletrap_battery_assault_radius(int rank) {
    (void)rank;
    return 275.0f;
}

DOTA_HD float d2_hero_rattletrap_battery_assault_interval(int rank) {
    (void)rank;
    return 0.7f;
}

DOTA_HD float d2_hero_rattletrap_battery_assault_duration(int rank) {
    (void)rank;
    return 10.5f;
}

DOTA_HD float d2_hero_rattletrap_battery_assault_stun(int rank) {
    (void)rank;
    return 0.1f;
}

DOTA_HD float d2_hero_rattletrap_power_cogs_damage(int rank) {
    static const float dmg[4] = { 55.0f, 110.0f, 165.0f, 220.0f };
    return dmg[d2_hero_rattletrap_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_rattletrap_power_cogs_radius(int rank) {
    (void)rank;
    return 215.0f;
}

DOTA_HD float d2_hero_rattletrap_power_cogs_mana_burn(int rank) {
    static const float burn[4] = { 40.0f, 75.0f, 110.0f, 145.0f };
    return burn[d2_hero_rattletrap_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_rattletrap_power_cogs_duration(int rank) {
    static const float dur[4] = { 5.0f, 6.0f, 7.0f, 8.0f };
    return dur[d2_hero_rattletrap_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_rattletrap_power_cogs_push_length(int rank) {
    (void)rank;
    return 300.0f;
}

DOTA_HD float d2_hero_rattletrap_power_cogs_push_duration(int rank) {
    (void)rank;
    return 0.7f;
}

DOTA_HD float d2_hero_rattletrap_rocket_flare_damage(int rank) {
    static const float dmg[4] = { 80.0f, 120.0f, 160.0f, 200.0f };
    return dmg[d2_hero_rattletrap_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_rattletrap_rocket_flare_radius(int rank) {
    (void)rank;
    return 600.0f;
}

DOTA_HD float d2_hero_rattletrap_rocket_flare_speed(int rank) {
    (void)rank;
    return 2250.0f;
}

DOTA_HD float d2_hero_rattletrap_rocket_flare_slow_duration(int rank) {
    (void)rank;
    return 0.4f;
}

DOTA_HD float d2_hero_rattletrap_rocket_flare_slow_pct(int rank) {
    (void)rank;
    return 100.0f;
}

DOTA_HD float d2_hero_rattletrap_hookshot_damage(int rank) {
    static const float dmg[3] = { 75.0f, 175.0f, 275.0f };
    return dmg[d2_hero_rattletrap_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_rattletrap_hookshot_range(int rank) {
    static const float range[3] = { 2000.0f, 2500.0f, 3000.0f };
    return range[d2_hero_rattletrap_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_rattletrap_hookshot_speed(int rank) {
    static const float speed[3] = { 4000.0f, 5000.0f, 6000.0f };
    return speed[d2_hero_rattletrap_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_rattletrap_hookshot_stun_duration(int rank) {
    static const float dur[3] = { 1.2f, 1.4f, 1.6f };
    return dur[d2_hero_rattletrap_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_rattletrap_hookshot_stun_radius(int rank) {
    (void)rank;
    return 175.0f;
}

DOTA_HD float d2_hero_rattletrap_hookshot_latch_radius(int rank) {
    (void)rank;
    return 125.0f;
}

DOTA_HD float d2_hero_rattletrap_hookshot_stop_distance(int rank) {
    (void)rank;
    return 60.0f;
}

DOTA_HD int d2_hero_rattletrap_cast(D2EnvState *env, D2HeroExtState *ext,
                                    const D2MapData *map, int caster,
                                    int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int use_slot = slot;
#ifndef __CUDA_ARCH__
    if (d2_b2b1_ctx_active) {
        if (d2_b2b1_ctx_has("power_cogs")) use_slot = 2;
        else if (d2_b2b1_ctx_has("rocket_flare")) use_slot = 1;
    }
#endif
    float amp = d2_hero_rattletrap_damage_amp(h);

    if (use_slot == 0) {
        /* Battery Assault: periodic AoE mini-stun + magic shock. */
        if (ext) {
            D2Thinker t{};
            t.effect_id = D2_FX_RATTLETRAP_BATTERY_ASSAULT;
            t.team = h->team;
            t.caster_slot = (int8_t)caster;
            t.dmg_type = D2_DMG_MAGICAL;
            t.pierces_bkb = 0;
            t.x = h->x;
            t.y = h->y;
            t.radius = d2_hero_rattletrap_battery_assault_radius(rank);
            t.delay = 0.0f;
            t.duration = d2_hero_rattletrap_battery_assault_duration(rank);
            t.interval = d2_hero_rattletrap_battery_assault_interval(rank);
            t.dmg = d2_hero_rattletrap_battery_assault_damage(rank) * amp;
#ifndef __CUDA_ARCH__
            if (d2_b2b1_ctx_active) {
                if (d2_b2b1_ctx_variant == 1) {
                    t.duration = 13.0f + D2_DT;
                    t.interval = 0.451f;
                    t.dmg = (d2_hero_rattletrap_battery_assault_damage(rank) +
                             25.0f) * amp;
                } else {
                    t.duration += D2_DT;
                }
            }
#endif
            t.apply_mod_id = D2_MOD_RATTLETRAP_BATTERY_ASSAULT_STUN;
            t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
            t.apply_mod_dur = d2_hero_rattletrap_battery_assault_stun(rank);
            t.apply_state_mask = D2_STATE_STUNNED;
            t.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &t);

            D2Modifier self{};
            self.mod_id = D2_MOD_RATTLETRAP_BATTERY_ASSAULT;
            self.caster_slot = (int8_t)caster;
            self.flags = 0u;
            self.duration = d2_hero_rattletrap_battery_assault_duration(rank);
            d2_hc_apply_mod(env, ext, caster, &self);
        }
        return 1;
    }

    if (use_slot == 1) {
        /* Rocket Flare: global point AoE after travel delay + 100% slow. */
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x;
                py = h->y;
            }
        }
        float dx = px - h->x, dy = py - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (ext) {
            D2Thinker t{};
            t.effect_id = D2_FX_RATTLETRAP_ROCKET_FLARE;
            t.team = h->team;
            t.caster_slot = (int8_t)caster;
            t.dmg_type = D2_DMG_MAGICAL;
            t.pierces_bkb = 0;
            t.x = px;
            t.y = py;
            t.radius = d2_hero_rattletrap_rocket_flare_radius(rank);
            t.delay = dist / d2_hero_rattletrap_rocket_flare_speed(rank);
            t.duration = 0.0f;
            t.interval = 0.0f;
            t.dmg = d2_hero_rattletrap_rocket_flare_damage(rank) * amp;
            t.apply_mod_id = D2_MOD_RATTLETRAP_ROCKET_FLARE_SLOW;
            t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
            t.apply_mod_dur = d2_hero_rattletrap_rocket_flare_slow_duration(rank);
            t.apply_state_mask = 0u;
            t.apply_ms_pct = -1.0f;
            d2_thinker_spawn(ext->thinkers, &t);
        }
        return 1;
    }

    if (use_slot == 2) {
        /* Power Cogs: AoE magic nuke, mana burn -> damage, knockback. */
        float cx = h->x, cy = h->y;
        float rad = d2_hero_rattletrap_power_cogs_radius(rank);
        float rad2 = rad * rad;
        float push_dist = d2_hero_rattletrap_power_cogs_push_length(rank);
        float raw_dmg = d2_hero_rattletrap_power_cogs_damage(rank) * amp;
        float burn_cap = d2_hero_rattletrap_power_cogs_mana_burn(rank);
        float dur = d2_hero_rattletrap_power_cogs_duration(rank);
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (i == caster) continue;
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - cx, dy = e->y - cy;
            float d2 = dx * dx + dy * dy;
            if (d2 > rad2) continue;
#ifndef __CUDA_ARCH__
            if (!d2_b2b1_ctx_active) {
#endif
            d2_hc_deal_hero_damage(env, ext, caster, i, raw_dmg,
                                   D2_DMG_MAGICAL, 0);
            float burn = e->mp > 0.0f ? (e->mp < burn_cap ? e->mp : burn_cap) : 0.0f;
            if (burn > 0.0f) {
                e->mp -= burn;
                d2_hc_deal_hero_damage(env, ext, caster, i, burn * 0.5f * amp,
                                       D2_DMG_MAGICAL, 0);
            }
#ifndef __CUDA_ARCH__
            }
#endif
            float dist = sqrtf(d2);
            float ux, uy;
            if (dist > 1e-4f) { ux = dx / dist; uy = dy / dist; }
            else {
                float ang = (float)i * 0.7f;
                ux = cosf(ang); uy = sinf(ang);
            }
            float nx = e->x + ux * push_dist;
            float ny = e->y + uy * push_dist;
            if (map) {
                d2_nav_find_nearest_walkable(map, nx, ny, &nx, &ny);
                int ncx = d2_nav_world_to_cell(nx);
                int ncy = d2_nav_world_to_cell(ny);
                e->z = (float)map->elev_grid[ncy * D2_NAV_SIZE + ncx];
            }
            e->x = nx;
            e->y = ny;
            if (ext) {
                D2Modifier kb{};
                kb.mod_id = D2_MOD_RATTLETRAP_POWER_COGS_KNOCKBACK;
                kb.caster_slot = (int8_t)caster;
                kb.flags = D2_MOD_FLAG_DEBUFF;
                kb.duration = d2_hero_rattletrap_power_cogs_push_duration(rank);
                d2_hc_apply_mod(env, ext, i, &kb);
            }
        }
        if (ext) {
            D2Modifier self{};
            self.mod_id = D2_MOD_RATTLETRAP_POWER_COGS;
            self.caster_slot = (int8_t)caster;
            self.flags = 0u;
            self.duration = dur;
            d2_hc_apply_mod(env, ext, caster, &self);
        }
        return 1;
    }

    /* slot == 3: Hookshot - BKB-piercing line, pull-to-target, AoE stun. */
    int r3 = d2_hero_rattletrap_clamp3(rank);
#ifndef __CUDA_ARCH__
    if (d2_b2b1_ctx_active && d2_b2b1_ctx_has("hookshot")) {
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f &&
            target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive) {
            px = env->heroes[target_idx].x;
            py = env->heroes[target_idx].y;
        }
        float raw = d2_hero_rattletrap_hookshot_damage(r3);
        if (d2_b2b1_ctx_variant == 1) raw += 75.0f;
        D2Modifier sil{};
        sil.mod_id = 51007u;
        sil.caster_slot = (int8_t)caster;
        sil.flags = 0u;
        sil.duration = 0.067f;
        sil.state_mask = D2_STATE_SILENCED;
        d2_hc_apply_mod(env, ext, caster, &sil);
        D2Thinker th{};
        th.effect_id = D2_FX_RATTLETRAP_HOOKSHOT;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 1;
        th.x = px;
        th.y = py;
        th.radius = d2_hero_rattletrap_hookshot_stun_radius(r3);
        th.delay = 5.5f * D2_DT;
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = raw * amp;
        th.apply_mod_id = D2_MOD_RATTLETRAP_HOOKSHOT_STUN;
        th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                       D2_MOD_FLAG_DISPELLABLE |
                                       D2_MOD_FLAG_PIERCES_BKB);
        th.apply_mod_dur = 1.733f;
        th.apply_state_mask = D2_STATE_STUNNED;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        h->yaw = atan2f(py - h->y, px - h->x);
        return 1;
    }
#endif
    float px = tx, py = ty;
    if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive) {
            px = env->heroes[target_idx].x;
            py = env->heroes[target_idx].y;
        } else {
            px = h->x + cosf(h->yaw) * d2_hero_rattletrap_hookshot_range(r3);
            py = h->y + sinf(h->yaw) * d2_hero_rattletrap_hookshot_range(r3);
        }
    }
    float dx = px - h->x, dy = py - h->y;
    float dist = sqrtf(dx * dx + dy * dy);
    float ux = 1.0f, uy = 0.0f;
    if (dist > 1e-4f) { ux = dx / dist; uy = dy / dist; }
    float max_range = d2_hero_rattletrap_hookshot_range(r3);
    float impact_dist = dist < max_range ? dist : max_range;
    float ix = h->x + ux * impact_dist;
    float iy = h->y + uy * impact_dist;
    float sx = h->x, sy = h->y;

    if (ext) {
        D2LinearWave w{};
        w.effect_id = D2_FX_RATTLETRAP_HOOKSHOT;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 1;
        w.x = h->x;
        w.y = h->y;
        float spd = d2_hero_rattletrap_hookshot_speed(r3);
        w.vx = ux * spd;
        w.vy = uy * spd;
        w.start_radius = d2_hero_rattletrap_hookshot_latch_radius(r3);
        w.end_radius = w.start_radius;
        w.max_dist = max_range;
        w.dmg = d2_hero_rattletrap_hookshot_damage(r3) * amp;
        w.apply_mod_id = D2_MOD_RATTLETRAP_HOOKSHOT_STUN;
        w.apply_mod_dur = d2_hero_rattletrap_hookshot_stun_duration(r3);
        w.apply_state_mask = D2_STATE_STUNNED;
        w.apply_ms_pct = 0.0f;
        d2_wave_spawn(ext->waves, &w);
    }

    /* Pull self to the impact point, stopping just short of the latch. */
    float travel = impact_dist;
    float stop = d2_hero_rattletrap_hookshot_stop_distance(r3);
    if (dist <= max_range && travel > stop) travel -= stop;
    else if (dist <= max_range) travel = 0.0f;
    float nx = sx + ux * travel;
    float ny = sy + uy * travel;
    if (map) {
        d2_nav_find_nearest_walkable(map, nx, ny, &nx, &ny);
        int ncx = d2_nav_world_to_cell(nx);
        int ncy = d2_nav_world_to_cell(ny);
        h->z = (float)map->elev_grid[ncy * D2_NAV_SIZE + ncx];
    }
    h->x = nx;
    h->y = ny;
    if (dist > 1e-4f) h->yaw = atan2f(dy, dx);

    if (ext) {
        float stun_r = d2_hero_rattletrap_hookshot_stun_radius(r3);
        float stun_r2 = stun_r * stun_r;
        float stun_dur = d2_hero_rattletrap_hookshot_stun_duration(r3);
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (i == caster) continue;
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - ix, ey = e->y - iy;
            if (ex * ex + ey * ey > stun_r2) continue;
            D2Modifier stun{};
            stun.mod_id = D2_MOD_RATTLETRAP_HOOKSHOT_STUN;
            stun.caster_slot = (int8_t)caster;
            stun.flags = (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                   D2_MOD_FLAG_DISPELLABLE |
                                   D2_MOD_FLAG_PIERCES_BKB);
            stun.duration = stun_dur;
            stun.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, i, &stun);
        }
    }
    return 1;
}

DOTA_HD int d2_hero_clockwerk_cast(D2EnvState *env, D2HeroExtState *ext,
                                   const D2MapData *map, int caster,
                                   int slot, float tx, float ty, int target_idx) {
    return d2_hero_rattletrap_cast(env, ext, map, caster, slot, tx, ty, target_idx);
}

#endif /* DOTA2_HERO_RATTLETRAP_CUH */
