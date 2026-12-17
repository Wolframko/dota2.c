#ifndef DOTA2_HERO_MAGNATAUR_CUH
#define DOTA2_HERO_MAGNATAUR_CUH

#include "hero_common.cuh"

/*
 * Magnus (npc_dota_hero_magnataur, hero_id = 97) - Patch 7.42 clean-room kit:
 *   Q Shockwave:       D2LinearWave 1200u long x 200u wide at 1200u/s,
 *                      90/160/230/300 magic, pulls 150u, -75% MS for
 *                      0.55/0.7/0.85/1s, 13/12/11/10s CD, 85/90/95/100 mana.
 *   W Empower:         ally (or self with 30% larger bonus) +16/24/32/40%
 *                      base damage and cleave for 30/33/36/39s, 650u cone,
 *                      8s CD, 45/55/65/75 mana.
 *   E Skewer:          dash up to 800/900/1000/1100u at 900u/s (whole 30u
 *                      ticks), carries enemies in 145u, deals 80/160/240/320
 *                      + 6/9/12/15% of final distance magic, -20/30/40/50%
 *                      MS for 3.25s, 22/20/18/16s CD, 80 mana.
 *   R Reverse Polarity: 430u AoE pull to 150u in front, BKB-piercing stun
 *                      2.5/3/3.5s + 100/200/300 magic, 115s CD,
 *                      150/225/300 mana.
 */

#define D2_MOD_MAGNUS_SHOCKWAVE_SLOW   9701u
#define D2_MOD_MAGNUS_SHOCKWAVE_PULL   9702u
#define D2_MOD_MAGNUS_EMPOWER          9703u
#define D2_MOD_MAGNUS_EMPOWER_SELF     9704u
#define D2_MOD_MAGNUS_SKEWER_MOVE      9705u
#define D2_MOD_MAGNUS_SKEWER_IMPACT    9706u
#define D2_MOD_MAGNUS_SKEWER_SLOW      9707u
#define D2_MOD_MAGNUS_RP_STUN          9708u
#define D2_FX_MAGNUS_SHOCKWAVE         9711u

DOTA_HD int d2_hero_magnus_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_magnus_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_magnus_shockwave_damage(int rank) {
    static const float dmg[4] = { 90.0f, 160.0f, 230.0f, 300.0f };
    return dmg[d2_hero_magnus_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_magnus_shockwave_slow_duration(int rank) {
    static const float dur[4] = { 0.55f, 0.7f, 0.85f, 1.0f };
    return dur[d2_hero_magnus_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_magnus_empower_bonus_pct(int rank) {
    static const float pct[4] = { 16.0f, 24.0f, 32.0f, 40.0f };
    return pct[d2_hero_magnus_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_magnus_empower_duration(int rank) {
    static const float dur[4] = { 30.0f, 33.0f, 36.0f, 39.0f };
    return dur[d2_hero_magnus_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_magnus_empower_self_multiplier(void) {
    return 1.30f;
}

DOTA_HD float d2_hero_magnus_empower_cleave_pct(int rank) {
    return d2_hero_magnus_empower_bonus_pct(rank);
}

DOTA_HD float d2_hero_magnus_skewer_range(int rank) {
    static const float rng[4] = { 800.0f, 900.0f, 1000.0f, 1100.0f };
    return rng[d2_hero_magnus_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_magnus_skewer_damage(int rank) {
    static const float dmg[4] = { 80.0f, 160.0f, 240.0f, 320.0f };
    return dmg[d2_hero_magnus_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_magnus_skewer_distance_pct(int rank) {
    static const float pct[4] = { 6.0f, 9.0f, 12.0f, 15.0f };
    return pct[d2_hero_magnus_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_magnus_skewer_slow_pct(int rank) {
    static const float slow[4] = { 20.0f, 30.0f, 40.0f, 50.0f };
    return slow[d2_hero_magnus_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_magnus_reverse_polarity_damage(int rank) {
    static const float dmg[3] = { 100.0f, 200.0f, 300.0f };
    return dmg[d2_hero_magnus_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_magnus_reverse_polarity_stun(int rank) {
    static const float dur[3] = { 2.5f, 3.0f, 3.5f };
    return dur[d2_hero_magnus_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_magnus_seg_dist(float px, float py,
                                      float x0, float y0, float x1, float y1) {
    float dx = x1 - x0, dy = y1 - y0;
    float len2 = dx * dx + dy * dy;
    float t = 0.0f;
    if (len2 > 1e-6f) {
        t = ((px - x0) * dx + (py - y0) * dy) / len2;
        if (t < 0.0f) t = 0.0f;
        if (t > 1.0f) t = 1.0f;
    }
    float cx = x0 + dx * t, cy = y0 + dy * t;
    float ex = px - cx, ey = py - cy;
    return sqrtf(ex * ex + ey * ey);
}

DOTA_HD int d2_hero_magnataur_cast(D2EnvState *env, D2HeroExtState *ext,
                                   const D2MapData *map, int caster,
                                   int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Shockwave D2LinearWave magic + pull + slow */
        if (env->mode != 0) {
            float px = tx, py = ty;
            if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
                if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                    env->heroes[target_idx].alive &&
                    env->heroes[target_idx].team != h->team) {
                    px = env->heroes[target_idx].x;
                    py = env->heroes[target_idx].y;
                } else {
                    px = h->x + cosf(h->yaw) * 500.0f;
                    py = h->y + sinf(h->yaw) * 500.0f;
                }
            }
            D2Thinker st{};
            st.effect_id = D2_FX_MAGNUS_SHOCKWAVE;
            st.team = h->team;
            st.caster_slot = (int8_t)caster;
            st.dmg_type = D2_DMG_MAGICAL;
            st.pierces_bkb = 0;
            st.x = px;
            st.y = py;
            st.radius = 180.0f;
            st.delay = 0.216f;
            st.duration = 0.0f;
            st.interval = 0.0f;
            st.dmg = d2_hero_magnus_shockwave_damage(rank);
            d2_thinker_spawn(ext->thinkers, &st);
            return 1;
        }
        float dx = 0.0f, dy = 0.0f;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            dx = env->heroes[target_idx].x - h->x;
            dy = env->heroes[target_idx].y - h->y;
        } else if (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) {
            dx = tx - h->x;
            dy = ty - h->y;
        } else {
            dx = cosf(h->yaw);
            dy = sinf(h->yaw);
        }
        float d = sqrtf(dx * dx + dy * dy);
        if (d < 1e-4f) { dx = 1.0f; dy = 0.0f; d = 1.0f; }
        float ux = dx / d, uy = dy / d;
        float slow_dur = d2_hero_magnus_shockwave_slow_duration(rank);
        float slow_pct = -0.75f;

        if (ext) {
            D2LinearWave w{};
            w.effect_id = D2_FX_MAGNUS_SHOCKWAVE;
            w.team = h->team;
            w.caster_slot = (int8_t)caster;
            w.dmg_type = D2_DMG_MAGICAL;
            w.pierces_bkb = 0;
            w.x = h->x;
            w.y = h->y;
            w.vx = ux * 1200.0f;
            w.vy = uy * 1200.0f;
            w.start_radius = 200.0f;
            w.end_radius = 200.0f;
            w.max_dist = 1200.0f;
            w.dmg = d2_hero_magnus_shockwave_damage(rank);
            w.apply_mod_id = D2_MOD_MAGNUS_SHOCKWAVE_SLOW;
            w.apply_mod_dur = slow_dur;
            w.apply_state_mask = 0u;
            w.apply_ms_pct = slow_pct;
            d2_wave_spawn(ext->waves, &w);
        }

        float ex1 = h->x + ux * 1200.0f;
        float ey1 = h->y + uy * 1200.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float rx = e->x - h->x, ry = e->y - h->y;
            float along = rx * ux + ry * uy;
            if (along < 0.0f || along > 1200.0f) continue;
            float perp = fabsf(rx * uy - ry * ux);
            if (perp > 200.0f) continue;
            if (d2_hero_magnus_seg_dist(e->x, e->y, h->x, h->y, ex1, ey1) > 200.0f) continue;

            float px = e->x - h->x, py = e->y - h->y;
            float pd = sqrtf(px * px + py * py);
            if (pd > 150.0f && pd > 1e-4f) {
                e->x -= px / pd * 150.0f;
                e->y -= py / pd * 150.0f;
            } else {
                e->x = h->x;
                e->y = h->y;
            }
            D2Modifier pull{};
            pull.mod_id = D2_MOD_MAGNUS_SHOCKWAVE_PULL;
            pull.caster_slot = (int8_t)caster;
            pull.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            pull.duration = 0.2f;
            d2_hc_apply_mod(env, ext, i, &pull);

            D2Modifier slow{};
            slow.mod_id = D2_MOD_MAGNUS_SHOCKWAVE_SLOW;
            slow.caster_slot = (int8_t)caster;
            slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            slow.duration = slow_dur;
            slow.delta_ms_pct = slow_pct;
            d2_hc_apply_mod(env, ext, i, &slow);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Empower ally or self bonus base damage + cleave buff */
        int target = caster;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
            D2Hero *a = &env->heroes[target_idx];
            if (a->alive && a->max_hp > 0.0f && a->team == h->team) target = target_idx;
        }
        D2Hero *th = &env->heroes[target];
        float pct = d2_hero_magnus_empower_bonus_pct(rank) * 0.01f;
        int self_cast = (target == caster);
        if (self_cast) pct *= d2_hero_magnus_empower_self_multiplier();
        D2Modifier m{};
        m.mod_id = self_cast ? D2_MOD_MAGNUS_EMPOWER_SELF : D2_MOD_MAGNUS_EMPOWER;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_magnus_empower_duration(rank);
        m.delta_dmg = th->base_dmg * pct;
        d2_hc_apply_mod(env, ext, target, &m);
        return 1;
    }

    if (slot == 2) {
        /* E: Skewer dash + carry + distance-scaled magic + slow */
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x + cosf(h->yaw) * d2_hero_magnus_skewer_range(rank);
                py = h->y + sinf(h->yaw) * d2_hero_magnus_skewer_range(rank);
            }
        }
        float x0 = h->x, y0 = h->y;
        float dx = px - x0, dy = py - y0;
        float d = sqrtf(dx * dx + dy * dy);
        if (d < 1.0f) return 0;
        float ux = dx / d, uy = dy / d;
        float max_d = d2_hero_magnus_skewer_range(rank);
        if (d > max_d) d = max_d;
        const float step = 30.0f; /* 900u/s at 30Hz */
        float total = floorf(d / step + 1e-6f) * step;
        if (total < step) total = step;
        float tx_end = x0 + ux * total;
        float ty_end = y0 + uy * total;
        float travel_time = total / 900.0f;

        int carried[D2_MAX_HEROES];
        float from_x[D2_MAX_HEROES];
        float from_y[D2_MAX_HEROES];
        int n_carry = 0;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            if (d2_hero_magnus_seg_dist(e->x, e->y, x0, y0, tx_end, ty_end) > 145.0f) continue;
            D2Modifier imp{};
            imp.mod_id = D2_MOD_MAGNUS_SKEWER_IMPACT;
            imp.caster_slot = (int8_t)caster;
            imp.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            imp.duration = travel_time;
            imp.state_mask = D2_STATE_STUNNED;
            if (!d2_hc_apply_mod(env, ext, i, &imp)) continue;
            carried[n_carry] = i;
            from_x[n_carry] = e->x;
            from_y[n_carry] = e->y;
            ++n_carry;
        }

        D2Modifier move{};
        move.mod_id = D2_MOD_MAGNUS_SKEWER_MOVE;
        move.caster_slot = (int8_t)caster;
        move.flags = 0u;
        move.duration = travel_time;
        move.state_mask = D2_STATE_STUNNED | D2_STATE_DISARMED;
        d2_hc_apply_mod(env, ext, caster, &move);

        d2_hc_blink_to(env, map, caster, tx_end, ty_end, total);

        float dmg_pct = d2_hero_magnus_skewer_distance_pct(rank) * 0.01f;
        float slow_frac = -d2_hero_magnus_skewer_slow_pct(rank) * 0.01f;
        for (int k = 0; k < n_carry; ++k) {
            int idx = carried[k];
            D2Hero *e = &env->heroes[idx];
            if (!e->alive) continue;
            e->x = from_x[k] + ux * total;
            e->y = from_y[k] + uy * total;
            float ex = e->x - x0, ey = e->y - y0;
            float final_dist = sqrtf(ex * ex + ey * ey);
            float raw = d2_hero_magnus_skewer_damage(rank) + final_dist * dmg_pct;
            d2_hc_deal_hero_damage(env, ext, caster, idx, raw, D2_DMG_MAGICAL, 0);
            if (e->alive) {
                D2Modifier slow{};
                slow.mod_id = D2_MOD_MAGNUS_SKEWER_SLOW;
                slow.caster_slot = (int8_t)caster;
                slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                slow.duration = 3.25f;
                slow.delta_ms_pct = slow_frac;
                d2_hc_apply_mod(env, ext, idx, &slow);
            }
        }
        return 1;
    }

    if (slot == 3) {
        /* R: Reverse Polarity BKB-piercing AoE stun + magic damage */
        float fx = cosf(h->yaw), fy = sinf(h->yaw);
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            float dx = env->heroes[target_idx].x - h->x;
            float dy = env->heroes[target_idx].y - h->y;
            float d = sqrtf(dx * dx + dy * dy);
            if (d > 1e-4f) { fx = dx / d; fy = dy / d; }
        } else if (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) {
            float dx = tx - h->x, dy = ty - h->y;
            float d = sqrtf(dx * dx + dy * dy);
            if (d > 1e-4f) { fx = dx / d; fy = dy / d; }
        }
        float radius = 430.0f;
        float rad2 = radius * radius;
        float dmg = d2_hero_magnus_reverse_polarity_damage(rank);
        float stun = d2_hero_magnus_reverse_polarity_stun(rank);
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
            e->x = h->x + fx * 150.0f;
            e->y = h->y + fy * 150.0f;
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_MAGICAL, 1);
            if (e->alive) {
                D2Modifier st{};
                st.mod_id = D2_MOD_MAGNUS_RP_STUN;
                st.caster_slot = (int8_t)caster;
                st.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
                st.duration = stun;
                st.state_mask = D2_STATE_STUNNED;
                d2_hc_apply_mod(env, ext, i, &st);
            }
        }
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_MAGNATAUR_CUH */
