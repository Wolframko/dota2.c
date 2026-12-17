#ifndef DOTA2_HERO_ZUUS_CUH
#define DOTA2_HERO_ZUUS_CUH

#include "hero_common.cuh"

/*
 * Zeus (npc_dota_hero_zuus, hero_id = 22) — Patch 7.42 numeric kit:
 *   Q Arc Lightning: 105/130/155/180 magic, 5/7/9/11 jumps within 450u,
 *                    1.6s CD, 85/90/95/100 mana, 0.2s cast point, 800 range.
 *   W Lightning Bolt: 140/220/300/380 magic, 0.35s mini-stun, 5s truesight,
 *                     6s CD, 120/125/130/135 mana, 0.3s cast point, 850 range.
 *   E Heavenly Jump: 375/450/525/600u leap over 0.5s, 25/50/75/100 magic,
 *                    1.4s slow -80% MS and -100 AS, 14s CD, 80 mana.
 *   R Thundergod's Wrath: global all enemy heroes, 275/425/575 magic,
 *                         130s CD, 250/375/500 mana, 0.4s cast point.
 */

#define D2_MOD_ZEUS_LIGHTNING_BOLT 1501u
#define D2_MOD_ZEUS_TRUESIGHT      1502u
#define D2_MOD_ZEUS_HJ_SLOW        1503u

DOTA_HD int d2_hero_zuus_pick_enemy(D2EnvState *env, int caster,
                                     int target_idx, float tx, float ty,
                                     float max_range) {
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != env->heroes[caster].team) {
            return target_idx;
        }
    }
    const D2Hero *h = &env->heroes[caster];
    int best = -1;
    float best_d2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD float d2_hero_zuus_static_field_raw(const D2Hero *t) {
    if (!t) return 0.0f;
    float hp = (t->hp > 0.0f) ? t->hp : t->max_hp;
    return hp * 0.0495f;
}

DOTA_HD int d2_hero_zuus_think_at(D2EnvState *env, D2HeroExtState *ext,
                                  int caster, int team,
                                  float x, float y, float radius,
                                  float at_time, float raw_dmg,
                                  int dmg_type, int pierces_bkb) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return -1;
    float off = at_time - env->game_time;
    int m = (int)(off / D2_DT + 0.5f);
    if (off < 0.0f) m = 0;
    D2Thinker th{};
    th.effect_id = D2_MOD_ZEUS_LIGHTNING_BOLT;
    th.team = (uint8_t)(team != 0 ? 1 : 0);
    th.caster_slot = (int8_t)caster;
    th.dmg_type = (uint8_t)dmg_type;
    th.pierces_bkb = (uint8_t)(pierces_bkb ? 1 : 0);
    th.x = x;
    th.y = y;
    th.radius = radius;
    th.delay = (float)(m + 1) * D2_DT;
    th.duration = 0.0f;
    th.interval = 0.0f;
    th.dmg = raw_dmg;
    th.apply_mod_id = 0u;
    th.apply_mod_dur = 0.0f;
    th.apply_state_mask = 0u;
    th.apply_ms_pct = 0.0f;
    return d2_thinker_spawn(ext->thinkers, &th);
}

DOTA_HD int d2_hero_zuus_cast(D2EnvState *env, D2HeroExtState *ext,
                               const D2MapData *map, int caster,
                               int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Arc Lightning: chain magic nuke up to jump_count enemy heroes */
        static const float arc_dmg[4] = { 105.0f, 130.0f, 155.0f, 180.0f };
        static const int jump_count[4] = { 5, 7, 9, 11 };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        int first = d2_hero_zuus_pick_enemy(env, caster, target_idx, tx, ty, 800.0f);
        if (first < 0) return 0;
        uint32_t hit_mask = 0u;
        int cur = first;
        int max_hits = jump_count[r];
        for (int hit = 0; hit < max_hits; ++hit) {
            if (cur < 0) break;
            hit_mask |= (1u << (uint32_t)cur);
            if (ext) {
                float at = env->game_time + 1.0f * D2_DT;
                D2Hero *te = &env->heroes[cur];
                d2_hero_zuus_think_at(env, ext, caster, h->team,
                                      te->x, te->y, 50.0f, at,
                                      d2_hero_zuus_static_field_raw(te),
                                      D2_DMG_MAGICAL, 0);
                d2_hero_zuus_think_at(env, ext, caster, h->team,
                                      te->x, te->y, 50.0f, at,
                                      arc_dmg[r], D2_DMG_MAGICAL, 0);
            }
            int next = -1;
            float best_d2 = 450.0f * 450.0f;
            const D2Hero *ch = &env->heroes[cur];
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (hit_mask & (1u << (uint32_t)i)) continue;
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - ch->x, dy = e->y - ch->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best_d2) {
                    best_d2 = d2;
                    next = i;
                }
            }
            cur = next;
        }
        return 1;
    }

    if (slot == 1) {
        /* Lightning Bolt: single-target magic nuke + 0.35s ministun + truesight */
        static const float bolt_dmg[4] = { 140.0f, 220.0f, 300.0f, 380.0f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        int t = d2_hero_zuus_pick_enemy(env, caster, target_idx, tx, ty, 850.0f);
        if (t < 0) return 0;
        if (ext) {
            D2Hero *te = &env->heroes[t];
            float at = env->game_time + 1.0f * D2_DT;
            d2_hero_zuus_think_at(env, ext, caster, h->team,
                                  te->x, te->y, 50.0f, at,
                                  d2_hero_zuus_static_field_raw(te),
                                  D2_DMG_MAGICAL, 0);
            d2_hero_zuus_think_at(env, ext, caster, h->team,
                                  te->x, te->y, 50.0f, at,
                                  bolt_dmg[r], D2_DMG_MAGICAL, 0);
        }
        D2Hero *te = &env->heroes[t];
        if (te->alive) {
            D2Modifier stun{};
            stun.mod_id = D2_MOD_ZEUS_LIGHTNING_BOLT;
            stun.caster_slot = (int8_t)caster;
            stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            stun.duration = 0.35f;
            stun.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, t, &stun);

            D2Modifier ts{};
            ts.mod_id = D2_MOD_ZEUS_TRUESIGHT;
            ts.caster_slot = (int8_t)caster;
            ts.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            ts.duration = 5.0f;
            d2_hc_apply_mod(env, ext, t, &ts);
        }
        return 1;
    }

    if (slot == 2) {
        /* Heavenly Jump: leap + cone/path magic nuke + slow */
        static const float hj_dmg[4] = { 25.0f, 50.0f, 75.0f, 100.0f };
        static const float hop_dist[4] = { 375.0f, 450.0f, 525.0f, 600.0f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        float ox = h->x, oy = h->y;
        float dest_x = tx, dest_y = ty;
        if (fabsf(dest_x) < 1e-4f && fabsf(dest_y) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster &&
                env->heroes[target_idx].alive && env->heroes[target_idx].team != h->team) {
                dest_x = env->heroes[target_idx].x;
                dest_y = env->heroes[target_idx].y;
            } else {
                dest_x = h->x + cosf(h->yaw) * hop_dist[r];
                dest_y = h->y + sinf(h->yaw) * hop_dist[r];
            }
        }
        d2_hc_blink_to(env, map, caster, dest_x, dest_y, hop_dist[r]);
        float nx = h->x, ny = h->y;
        float segx = nx - ox, segy = ny - oy;
        float seg_len2 = segx * segx + segy * segy;
        const float hit_radius = 200.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float px = e->x - ox, py = e->y - oy;
            float t = 0.5f;
            if (seg_len2 > 1e-4f) {
                t = (px * segx + py * segy) / seg_len2;
                if (t < 0.0f) t = 0.0f;
                if (t > 1.0f) t = 1.0f;
            }
            float cx = ox + segx * t, cy = oy + segy * t;
            float dx = e->x - cx, dy = e->y - cy;
            if (dx * dx + dy * dy > hit_radius * hit_radius) continue;
            if (ext) {
                float at = env->game_time + 4.0f * D2_DT;
                d2_hero_zuus_think_at(env, ext, caster, h->team,
                                      e->x, e->y, 50.0f, at,
                                      d2_hero_zuus_static_field_raw(e),
                                      D2_DMG_MAGICAL, 0);
                d2_hero_zuus_think_at(env, ext, caster, h->team,
                                      e->x, e->y, 50.0f, at,
                                      hj_dmg[r], D2_DMG_MAGICAL, 0);
            }
            if (e->alive) {
                D2Modifier slow{};
                slow.mod_id = D2_MOD_ZEUS_HJ_SLOW;
                slow.caster_slot = (int8_t)caster;
                slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                slow.duration = 1.4f;
                slow.delta_ms_pct = -0.80f;
                slow.delta_as = -100.0f;
                d2_hc_apply_mod(env, ext, i, &slow);
            }
        }
        return 1;
    }

    if (slot == 3) {
        /* Thundergod's Wrath: global magic nuke to all enemy heroes + truesight */
        static const float wrath_dmg[3] = { 275.0f, 425.0f, 575.0f };
        if (rank > 3) rank = 3;
        int r = rank - 1;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            if (ext) {
                float at = env->game_time + 2.0f * D2_DT;
                d2_hero_zuus_think_at(env, ext, caster, h->team,
                                      e->x, e->y, 50.0f, at,
                                      d2_hero_zuus_static_field_raw(e),
                                      D2_DMG_MAGICAL, 0);
                d2_hero_zuus_think_at(env, ext, caster, h->team,
                                      e->x, e->y, 50.0f, at,
                                      wrath_dmg[r], D2_DMG_MAGICAL, 0);
            }
            if (e->alive) {
                D2Modifier ts{};
                ts.mod_id = D2_MOD_ZEUS_TRUESIGHT;
                ts.caster_slot = (int8_t)caster;
                ts.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                ts.duration = 3.0f;
                d2_hc_apply_mod(env, ext, i, &ts);
            }
        }
        (void)tx; (void)ty; (void)target_idx;
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_ZUUS_CUH */
