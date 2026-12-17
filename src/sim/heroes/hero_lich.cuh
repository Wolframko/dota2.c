#ifndef DOTA2_HERO_LICH_CUH
#define DOTA2_HERO_LICH_CUH

#include "hero_common.cuh"

/*
 * Lich (npc_dota_hero_lich, hero_id = 31) — Patch 7.42 numeric kit:
 *   Q Frost Blast: 40/80/120/160 primary + 80/120/160/200 AoE magic in 200u,
 *                  -25% MS & -30/-40/-50/-60 AS slow for 4s, 650 range, 7s CD.
 *   W Frost Shield: ally buff 4/5/6/7s with 45/50/55/60% damage reduction,
 *                   periodic 18/32/46/60 magic AoE (600u, 1s ticks) and
 *                   21/24/27/30% 0.5s slow, 800 range.
 *   E Sinister Gaze: 1.1/1.4/1.7/2.0s channel disable, pulls target
 *                    32/38/44/50% of distance and drains 25% of current mana/s.
 *   R Chain Frost: 250/375/500 magic + 20 per jump, up to 10 jumps within
 *                  550u, -65% MS / -65 AS slow for 2.5s, 750 range, 60s CD.
 */

#define D2_MOD_LICH_FROST_NOVA          31001u
#define D2_MOD_LICH_FROST_SHIELD        31002u
#define D2_MOD_LICH_FROST_SHIELD_SLOW   31003u
#define D2_MOD_LICH_SINISTER_GAZE       31004u
#define D2_MOD_LICH_SINISTER_GAZE_SELF  31005u
#define D2_MOD_LICH_CHAIN_FROST         31006u
#define D2_MOD_LICH_CHAIN_FROST_BOUND   31007u

DOTA_HD int d2_hero_lich_pick_enemy(D2EnvState *env, int caster,
                                    int target_idx, float tx, float ty,
                                    float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            return target_idx;
        }
    }
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x;
        float cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = e->x - tx;
        float dy = e->y - ty;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD int d2_hero_lich_pick_ally(D2EnvState *env, int caster, int target_idx) {
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES) {
        const D2Hero *a = &env->heroes[target_idx];
        if (a->alive && a->max_hp > 0.0f && a->team == env->heroes[caster].team) {
            return target_idx;
        }
    }
    return caster;
}

/* Patch 7.42 Frost Shield damage reduction fraction (0.45..0.60). */
DOTA_HD float d2_hero_lich_frost_shield_reduction(int rank) {
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    static const float red[4] = { 0.45f, 0.50f, 0.55f, 0.60f };
    return red[rank - 1];
}

/* Sinister Gaze mana drain: 25% of current mana per second, transferred to Lich. */
DOTA_HD float d2_hero_lich_sinister_gaze_drain(D2EnvState *env, D2HeroExtState *ext,
                                               int caster, int target, float dt) {
    (void)ext;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES || dt <= 0.0f) return 0.0f;
    D2Hero *e = &env->heroes[target];
    D2Hero *c = &env->heroes[caster];
    if (!e->alive || e->mp <= 0.0f) return 0.0f;
    float drained = e->mp * 0.25f * dt;
    if (drained > e->mp) drained = e->mp;
    e->mp -= drained;
    c->mp += drained;
    if (c->mp > c->max_mp) c->mp = c->max_mp;
    return drained;
}

DOTA_HD int d2_hero_lich_cast(D2EnvState *env, D2HeroExtState *ext,
                              const D2MapData *map, int caster,
                              int slot, float tx, float ty, int target_idx) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    int scene = (env->mode != 0);
    if (slot == 0 && scene) {
        /* Live 7.42 Frost Blast emits two separate damage instances (AoE
         * 200 raw, then primary 160 raw) with the 4s slow. */
        static const float primary_dmg[4] = { 40.0f, 80.0f, 120.0f, 160.0f };
        static const float aoe_dmg[4]     = { 80.0f, 120.0f, 160.0f, 200.0f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        int primary = d2_hero_lich_pick_enemy(env, caster, target_idx, tx, ty, 650.0f);
        if (primary < 0) return 0;
        float px = env->heroes[primary].x, py = env->heroes[primary].y;
        for (int k = 0; k < 2; ++k) {
            D2Thinker t{};
            t.effect_id = 31021u + (uint16_t)k;
            t.team = h->team;
            t.caster_slot = (int8_t)caster;
            t.dmg_type = D2_DMG_MAGICAL;
            t.pierces_bkb = 0;
            t.x = px;
            t.y = py;
            t.radius = 200.0f;
            t.delay = 2.0f / 30.0f;
            t.duration = 0.0f;
            t.interval = 0.0f;
            t.dmg = (k == 0) ? aoe_dmg[r] : primary_dmg[r];
            t.apply_mod_id = (k == 0) ? D2_MOD_LICH_FROST_NOVA : 0u;
            t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
            t.apply_mod_dur = (k == 0) ? 4.0f : 0.0f;
            t.apply_state_mask = 0u;
            t.apply_ms_pct = (k == 0) ? -0.25f : 0.0f;
            d2_thinker_spawn(ext->thinkers, &t);
        }
        return 1;
    }

    if (slot == 0) {
        /* Q: Frost Blast — primary + AoE magic damage and attack/move slow */
        static const float primary_dmg[4] = { 40.0f, 80.0f, 120.0f, 160.0f };
        static const float aoe_dmg[4]     = { 80.0f, 120.0f, 160.0f, 200.0f };
        static const float slow_as[4]     = { -30.0f, -40.0f, -50.0f, -60.0f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        int primary = d2_hero_lich_pick_enemy(env, caster, target_idx, tx, ty, 650.0f);
        if (primary < 0) return 0;
        float cx = env->heroes[primary].x;
        float cy = env->heroes[primary].y;
        if (tx != 0.0f || ty != 0.0f) {
            if (target_idx < 0) { cx = tx; cy = ty; }
        }
        const float rad2 = 200.0f * 200.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - cx, dy = e->y - cy;
            if (dx * dx + dy * dy > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, aoe_dmg[r], D2_DMG_MAGICAL, 0);
            if (i == primary) {
                d2_hc_deal_hero_damage(env, ext, caster, i, primary_dmg[r], D2_DMG_MAGICAL, 0);
            }
            if (e->alive) {
                D2Modifier m{};
                m.mod_id = D2_MOD_LICH_FROST_NOVA;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = 4.0f;
                m.delta_ms_pct = -0.25f;
                m.delta_as = slow_as[r];
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Frost Shield — ally damage reduction + periodic AoE D2Thinker + slow */
        static const float tick_dmg[4] = { 18.0f, 32.0f, 46.0f, 60.0f };
        static const float duration[4] = { 4.0f, 5.0f, 6.0f, 7.0f };
        static const float slow_pct[4] = { 0.21f, 0.24f, 0.27f, 0.30f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        int ally = d2_hero_lich_pick_ally(env, caster, target_idx);
        D2Hero *a = &env->heroes[ally];
        float red = d2_hero_lich_frost_shield_reduction(rank);

        D2Modifier buff{};
        buff.mod_id = D2_MOD_LICH_FROST_SHIELD;
        buff.caster_slot = (int8_t)caster;
        buff.flags = 0u;
        buff.duration = duration[r];
        /* Equivalent physical armor representation of the % damage reduction. */
        buff.delta_armor = 25.0f * red;
        d2_hc_apply_mod(env, ext, ally, &buff);

        D2Thinker th{};
        th.effect_id = D2_MOD_LICH_FROST_SHIELD;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = a->x;
        th.y = a->y;
        th.radius = 600.0f;
        th.delay = scene ? (6.0f / 30.0f) : 0.0f;
        th.duration = scene ? 6.5f : duration[r];
        th.interval = 1.0f;
        th.dmg = tick_dmg[r];
        th.apply_mod_id = D2_MOD_LICH_FROST_SHIELD_SLOW;
        th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        th.apply_mod_dur = 0.5f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = -slow_pct[r];
        d2_thinker_spawn(ext->thinkers, &th);

        const float rad2 = 600.0f * 600.0f;
        for (int i = 0; !scene && i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - th.x, dy = e->y - th.y;
            if (dx * dx + dy * dy > rad2) continue;
            D2Modifier slow{};
            slow.mod_id = D2_MOD_LICH_FROST_SHIELD_SLOW;
            slow.caster_slot = (int8_t)caster;
            slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            slow.duration = 0.5f;
            slow.delta_ms_pct = -slow_pct[r];
            d2_hc_apply_mod(env, ext, i, &slow);
        }
        (void)map;
        return 1;
    }

    if (slot == 2) {
        /* E: Sinister Gaze — channel disable/stun, pull toward Lich and mana drain */
        static const float channel[4]    = { 1.1f, 1.4f, 1.7f, 2.0f };
        static const float pull_pct[4]   = { 0.32f, 0.38f, 0.44f, 0.50f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        int tgt = d2_hero_lich_pick_enemy(env, caster, target_idx, tx, ty, 600.0f);
        if (tgt < 0) return 0;
        D2Hero *t = &env->heroes[tgt];
        float nx = t->x + (h->x - t->x) * pull_pct[r];
        float ny = t->y + (h->y - t->y) * pull_pct[r];
        if (map) d2_nav_find_nearest_walkable(map, nx, ny, &nx, &ny);
        t->x = nx;
        t->y = ny;

        D2Modifier m{};
        m.mod_id = D2_MOD_LICH_SINISTER_GAZE;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = channel[r];
        m.state_mask = D2_STATE_STUNNED | D2_STATE_SILENCED | D2_STATE_DISARMED |
                       D2_STATE_MUTED | D2_STATE_FEARED;
        d2_hc_apply_mod(env, ext, tgt, &m);

        D2Modifier self_m{};
        self_m.mod_id = D2_MOD_LICH_SINISTER_GAZE_SELF;
        self_m.caster_slot = (int8_t)caster;
        self_m.flags = 0u;
        self_m.duration = channel[r];
        d2_hc_apply_mod(env, ext, caster, &self_m);

        d2_hero_lich_sinister_gaze_drain(env, ext, caster, tgt, 0.1f);
        return 1;
    }

    if (slot == 3 && scene) {
        static const float dmg[3] = { 250.0f, 375.0f, 500.0f };
        if (rank > 3) rank = 3;
        int r = rank - 1;
        int primary = d2_hero_lich_pick_enemy(env, caster, target_idx, tx, ty, 750.0f);
        if (primary < 0) return 0;
        D2Thinker t{};
        t.effect_id = 31022u;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = env->heroes[primary].x;
        t.y = env->heroes[primary].y;
        t.radius = 200.0f;
        t.delay = 16.0f / 30.0f;
        t.duration = 0.0f;
        t.interval = 0.0f;
        t.dmg = dmg[r];
        t.apply_mod_id = D2_MOD_LICH_CHAIN_FROST;
        t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        t.apply_mod_dur = 2.5f;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = -0.65f;
        d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 3) {
        /* R: Chain Frost — bouncing magic nuke + MS/AS slow */
        static const float dmg[3] = { 250.0f, 375.0f, 500.0f };
        const float bonus_jump = 20.0f;
        const float jump_range = 550.0f;
        const int jumps = 10;
        if (rank > 3) rank = 3;
        int r = rank - 1;
        int cur = d2_hero_lich_pick_enemy(env, caster, target_idx, tx, ty, 750.0f);
        if (cur < 0) return 0;
        uint32_t hit_mask = 0u;
        for (int jump = 0; jump <= jumps; ++jump) {
            if (cur < 0) break;
            if (hit_mask & (1u << (uint32_t)cur)) break;
            hit_mask |= (1u << (uint32_t)cur);
            D2Hero *e = &env->heroes[cur];
            float last_x = e->x;
            float last_y = e->y;
            float raw = dmg[r] + bonus_jump * (float)jump;
            d2_hc_deal_hero_damage(env, ext, caster, cur, raw, D2_DMG_MAGICAL, 0);
            if (e->alive) {
                D2Modifier slow{};
                slow.mod_id = D2_MOD_LICH_CHAIN_FROST;
                slow.caster_slot = (int8_t)caster;
                slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                slow.duration = 2.5f;
                slow.delta_ms_pct = -0.65f;
                slow.delta_as = -65.0f;
                d2_hc_apply_mod(env, ext, cur, &slow);

                D2Modifier bound{};
                bound.mod_id = D2_MOD_LICH_CHAIN_FROST_BOUND;
                bound.caster_slot = (int8_t)caster;
                bound.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                bound.duration = 2.0f;
                d2_hc_apply_mod(env, ext, cur, &bound);
            }
            int next = -1;
            float best_d2 = jump_range * jump_range;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (hit_mask & (1u << (uint32_t)i)) continue;
                D2Hero *cand = &env->heroes[i];
                if (!cand->alive || cand->max_hp <= 0.0f || cand->team == h->team) continue;
                float dx = cand->x - last_x, dy = cand->y - last_y;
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
    return 0;
}

#endif /* DOTA2_HERO_LICH_CUH */
