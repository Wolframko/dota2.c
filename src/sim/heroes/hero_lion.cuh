#ifndef DOTA2_HERO_LION_CUH
#define DOTA2_HERO_LION_CUH

#include "hero_common.cuh"

/*
 * Lion (npc_dota_hero_lion, hero_id = 26) — Patch 7.42 numeric kit:
 *   Q Earth Spike: 2800u/s D2LinearWave, 140u width, 650+275u length,
 *                  105/170/235/300 magic, 1.3/1.6/1.9/2.2s stun,
 *                  11s CD, 150 mana, 0.3s cast point.
 *   W Hex: 2.0/2.4/2.8/3.2s hex (hex+silence+disarm+mute), target MS set to 120,
 *          12s CD, 200 mana, 650 range.
 *   E Mana Drain: 5s channel, 20/40/60/120 mana/s (0.1s ticks),
 *                 -15/-20/-25/-30% MS slow, 6s CD, 850 range.
 *   R Finger of Death: 570/685/800 magic single-target nuke,
 *                       30s CD, 600 mana, 0.3s cast point, 900 range.
 */

#define D2_MOD_LION_IMPALE     1601u
#define D2_MOD_LION_HEX        1602u
#define D2_MOD_LION_MANA_DRAIN 1603u
#define D2_MOD_LION_FINGER     1604u

DOTA_HD int d2_hero_lion_pick_enemy(D2EnvState *env, int caster,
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

DOTA_HD void d2_hero_lion_aim(D2EnvState *env, int caster, int target_idx,
                               float tx, float ty, float *out_dx, float *out_dy) {
    const D2Hero *h = &env->heroes[caster];
    float dx = tx - h->x, dy = ty - h->y;
    float len = sqrtf(dx * dx + dy * dy);
    if (len < 1.0f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster &&
            env->heroes[target_idx].alive && env->heroes[target_idx].team != h->team) {
            dx = env->heroes[target_idx].x - h->x;
            dy = env->heroes[target_idx].y - h->y;
            len = sqrtf(dx * dx + dy * dy);
        }
    }
    if (len < 1e-4f) {
        *out_dx = cosf(h->yaw);
        *out_dy = sinf(h->yaw);
        return;
    }
    *out_dx = dx / len;
    *out_dy = dy / len;
}

/* Drain one tick of Mana Drain from target to caster. Returns mana drained. */
DOTA_HD float d2_hero_lion_mana_drain_tick(D2EnvState *env, D2HeroExtState *ext,
                                            int caster, int target, float dt) {
    static const float mps[4] = { 20.0f, 40.0f, 60.0f, 120.0f };
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES || dt <= 0.0f) return 0.0f;
    D2Hero *c = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!c->alive || !t->alive || c->team == t->team) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    float want = mps[rank - 1] * dt;
    if (want > t->mp) want = t->mp;
    if (want <= 0.0f) return 0.0f;
    t->mp -= want;
    c->mp += want;
    if (c->mp > c->max_mp) c->mp = c->max_mp;
    return want;
}

DOTA_HD int d2_hero_lion_think_at(D2EnvState *env, D2HeroExtState *ext,
                                  int caster, int target, float at_time,
                                  float raw_dmg, int dmg_type) {
    if (!env || !ext || target < 0 || target >= D2_MAX_HEROES ||
        caster < 0 || caster >= D2_MAX_HEROES) return -1;
    float off = at_time - env->game_time;
    int m = (int)(off / D2_DT + 0.5f);
    if (off < 0.0f) m = 0;
    D2Thinker th{};
    th.effect_id = D2_MOD_LION_IMPALE;
    th.team = env->heroes[caster].team;
    th.caster_slot = (int8_t)caster;
    th.dmg_type = (uint8_t)dmg_type;
    th.pierces_bkb = 0;
    th.x = env->heroes[target].x;
    th.y = env->heroes[target].y;
    th.radius = 50.0f;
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

DOTA_HD int d2_hero_lion_cast(D2EnvState *env, D2HeroExtState *ext,
                               const D2MapData *map, int caster,
                               int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Earth Spike: D2LinearWave magic damage + stun */
        static const float imp_dmg[4] = { 105.0f, 170.0f, 235.0f, 300.0f };
        static const float imp_stun[4] = { 1.3f, 1.6f, 1.9f, 2.2f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        float dirx, diry;
        d2_hero_lion_aim(env, caster, target_idx, tx, ty, &dirx, &diry);
        D2LinearWave w{};
        w.effect_id = D2_MOD_LION_IMPALE;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = dirx * 2800.0f;
        w.vy = diry * 2800.0f;
        w.start_radius = 70.0f;
        w.end_radius = 70.0f;
        w.max_dist = 650.0f + 275.0f;
        w.dmg = 0.0f;
        w.apply_mod_id = D2_MOD_LION_IMPALE;
        w.apply_mod_dur = imp_stun[r];
        w.apply_state_mask = D2_STATE_STUNNED;
        w.apply_ms_pct = 0.0f;
        if (!ext) return 0;
        int tgt = d2_hero_lion_pick_enemy(env, caster, target_idx, tx, ty, 1000.0f);
        if (tgt >= 0) {
            d2_hero_lion_think_at(env, ext, caster, tgt,
                                  env->game_time + 19.0f * D2_DT,
                                  imp_dmg[r], D2_DMG_MAGICAL);
        }
        return d2_wave_spawn(ext->waves, &w) >= 0 ? 1 : 0;
    }

    if (slot == 1) {
        /* Hex: hex+silence+disarm+mute state, target MS set to 120 */
        static const float hex_dur[4] = { 2.0f, 2.4f, 2.8f, 3.2f };
        if (rank > 4) rank = 4;
        int t = d2_hero_lion_pick_enemy(env, caster, target_idx, tx, ty, 650.0f);
        if (t < 0) return 0;
        D2Hero *te = &env->heroes[t];
        float base_ms = te->move_speed;
        D2Modifier m{};
        m.mod_id = D2_MOD_LION_HEX;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = hex_dur[rank - 1];
        m.state_mask = D2_STATE_HEXED | D2_STATE_SILENCED |
                       D2_STATE_DISARMED | D2_STATE_MUTED;
        if (base_ms > 120.0f) {
            m.delta_ms_flat = 120.0f - base_ms;
        }
        int ok = d2_hc_apply_mod(env, ext, t, &m);
        if (ok && base_ms > 120.0f && ext) {
            D2ModAggStats agg = d2_mod_aggregate(&ext->mods[t]);
            float eff_dur = m.duration * (1.0f - agg.status_res);
            if (eff_dur > te->slow_timer) {
                te->slow_timer = eff_dur;
                te->slow_pct = 1.0f - 120.0f / base_ms;
            }
        }
        return ok ? 1 : 0;
    }

    if (slot == 2) {
        /* Mana Drain: slow modifier + 0.1s mana-drain tick (helper continues) */
        static const float slow_pct[4] = { 0.15f, 0.20f, 0.25f, 0.30f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        int t = d2_hero_lion_pick_enemy(env, caster, target_idx, tx, ty, 850.0f);
        if (t < 0) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_LION_MANA_DRAIN;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = 5.0f;
        m.tick_interval = 0.1f;
        m.dot_dmg = 0.0f;
        m.delta_ms_pct = -slow_pct[r];
        int ok = d2_hc_apply_mod(env, ext, t, &m);
        if (ok) d2_hero_lion_mana_drain_tick(env, ext, caster, t, 0.1f);
        return ok ? 1 : 0;
    }

    if (slot == 3) {
        /* Finger of Death: high single-target magic nuke */
        static const float finger_dmg[3] = { 570.0f, 685.0f, 800.0f };
        if (rank > 3) rank = 3;
        int r = rank - 1;
        int t = d2_hero_lion_pick_enemy(env, caster, target_idx, tx, ty, 900.0f);
        if (t < 0) return 0;
        d2_hero_lion_think_at(env, ext, caster, t,
                              env->game_time + 9.0f * D2_DT,
                              finger_dmg[r], D2_DMG_MAGICAL);
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_LION_CUH */
