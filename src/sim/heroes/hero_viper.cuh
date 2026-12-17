#ifndef DOTA2_HERO_VIPER_CUH
#define DOTA2_HERO_VIPER_CUH

#include "hero_common.cuh"

/*
 * Viper (npc_dota_hero_viper, hero_id = 47) — Patch 7.42 numeric kit:
 *   Q Poison Attack: stacking (max 6, 4s) attack poison, 4/8/12/16 magic DPS
 *                    per stack, -4/6/8/10% magic resistance and -3/6/9/12% MS
 *                    per stack, 600 cast range, 20 mana.
 *   W Nethertoxin:   periodic AoE D2Thinker (400u, 0.5s ticks) ramping from
 *                    15/25/35/45 to 35/65/95/125 DPS over 4s (6.5..8s duration),
 *                    applies BREAK + -30/40/50/60 AS, 900 range, 14s CD.
 *   E Corrosive Skin: passive +10/15/20/25% MR; retaliatory DoT helper deals
 *                    10/15/20/25 magic/s for 4s and -9/18/27/36 AS to attackers.
 *   R Viper Strike:  750 range BKB-piercing 6s debuff, 70/110/150 magic per 1s
 *                    tick, -60/70/80% MS and -100/140/180 AS, BREAK state.
 */

#define D2_MOD_VIPER_POISON_ATTACK       47001u
#define D2_MOD_VIPER_NETHERTOXIN         47002u
#define D2_MOD_VIPER_CORROSIVE_SKIN      47003u
#define D2_MOD_VIPER_CORROSIVE_SKIN_DOT  47004u
#define D2_MOD_VIPER_VIPER_STRIKE        47005u

DOTA_HD int d2_hero_viper_pick_enemy(D2EnvState *env, int caster,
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

/* W Nethertoxin per-0.5s-tick raw magic damage at 0-based tick index. */
DOTA_HD float d2_hero_viper_nethertoxin_tick_damage(int rank, int tick) {
    static const float min_dps[4] = { 15.0f, 25.0f, 35.0f, 45.0f };
    static const float max_dps[4] = { 35.0f, 65.0f, 95.0f, 125.0f };
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    if (tick < 0) tick = 0;
    float lo = min_dps[rank - 1] * 0.5f;
    float hi = max_dps[rank - 1] * 0.5f;
    float f = (float)tick / 8.0f; /* 4s ramp / 0.5s ticks */
    if (f > 1.0f) f = 1.0f;
    return lo + (hi - lo) * f;
}

DOTA_HD float d2_hero_viper_corrosive_skin_mr(int rank) {
    static const float mr[4] = { 0.10f, 0.15f, 0.20f, 0.25f };
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    return mr[rank - 1];
}

/* E Corrosive Skin retaliatory DoT on an enemy that attacked Viper. */
DOTA_HD int d2_hero_viper_corrosive_skin_retaliate(D2EnvState *env,
                                                   D2HeroExtState *ext,
                                                   int caster, int attacker,
                                                   int rank) {
    static const float dmg[4]      = { 10.0f, 15.0f, 20.0f, 25.0f };
    static const float as_slow[4]  = { 9.0f, 18.0f, 27.0f, 36.0f };
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        attacker < 0 || attacker >= D2_MAX_HEROES || attacker == caster) return 0;
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    D2Hero *c = &env->heroes[caster];
    D2Hero *a = &env->heroes[attacker];
    if (!c->alive || !a->alive || a->max_hp <= 0.0f || a->team == c->team) return 0;
    float lim2 = 1200.0f * 1200.0f;
    float dx = c->x - a->x, dy = c->y - a->y;
    if (dx * dx + dy * dy > lim2) return 0;

    D2Modifier m{};
    m.mod_id = D2_MOD_VIPER_CORROSIVE_SKIN_DOT;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    m.duration = 4.0f;
    m.tick_interval = 1.0f;
    m.dot_dmg = dmg[rank - 1];
    m.dot_dmg_type = D2_DMG_MAGICAL;
    m.delta_as = -as_slow[rank - 1];
    return d2_hc_apply_mod(env, ext, attacker, &m) ? 1 : 0;
}

DOTA_HD int d2_hero_viper_cast(D2EnvState *env, D2HeroExtState *ext,
                               const D2MapData *map, int caster,
                               int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Poison Attack is an attack modifier; casting alone deals no
         * periodic damage (live 7.42 demo casts without an attack follow-up). */
        static const float mr_red[4] = { 0.04f, 0.06f, 0.08f, 0.10f };
        static const float ms_sl[4] = { 0.03f, 0.06f, 0.09f, 0.12f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        int tgt = d2_hero_viper_pick_enemy(env, caster, target_idx, tx, ty, 600.0f);
        if (tgt < 0) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_VIPER_POISON_ATTACK;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                  D2_MOD_FLAG_STACK_REFRESH;
        m.duration = 4.0f;
        m.tick_interval = 0.0f;
        m.dot_dmg = 0.0f;
        m.dot_dmg_type = D2_DMG_MAGICAL;
        m.max_stacks = 6;
        m.delta_ms_pct = -ms_sl[r];
        m.delta_mr = -mr_red[r];
        d2_hc_apply_mod(env, ext, tgt, &m);
        return 1;
    }

    if (slot == 1) {
        /* W: Nethertoxin — periodic AoE magic D2Thinker + BREAK state */
        if (rank > 4) rank = 4;
        int r = rank - 1;
        float cx = tx;
        float cy = ty;
        if (cx == 0.0f && cy == 0.0f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive) {
                cx = env->heroes[target_idx].x;
                cy = env->heroes[target_idx].y;
            } else {
                cx = h->x;
                cy = h->y;
            }
        }
        float dx = cx - h->x, dy = cy - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > 900.0f && dist > 1e-4f) {
            cx = h->x + dx / dist * 900.0f;
            cy = h->y + dy / dist * 900.0f;
            dist = 900.0f;
        }
        /* 17 live pulses over 8s ramping 15/25/35/45 -> 35/65/95/125 DPS. */
        for (int k = 0; k < 17; ++k) {
            D2Thinker th{};
            th.effect_id = D2_MOD_VIPER_NETHERTOXIN;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_MAGICAL;
            th.pierces_bkb = 0;
            th.x = cx;
            th.y = cy;
            th.radius = 400.0f;
            th.delay = 0.75f + 0.5f * (float)k;
            th.duration = 0.0f;
            th.interval = 0.0f;
            th.dmg = d2_hero_viper_nethertoxin_tick_damage(rank, k);
            th.apply_mod_id = D2_MOD_VIPER_NETHERTOXIN;
            th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
            th.apply_mod_dur = 0.5f;
            th.apply_state_mask = D2_STATE_BROKEN;
            th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &th);
        }

        const float rad2 = 400.0f * 400.0f;
        static const float as_slow[4] = { 30.0f, 40.0f, 50.0f, 60.0f };
        static const float duration[4] = { 6.5f, 7.0f, 7.5f, 8.0f };
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - cx, ey = e->y - cy;
            if (ex * ex + ey * ey > rad2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_VIPER_NETHERTOXIN;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = duration[r];
            m.state_mask = D2_STATE_BROKEN;
            m.delta_as = -as_slow[r];
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Corrosive Skin passive MR buff (retaliation via helper) */
        if (rank > 4) rank = 4;
        D2Modifier m{};
        m.mod_id = D2_MOD_VIPER_CORROSIVE_SKIN;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.delta_mr = d2_hero_viper_corrosive_skin_mr(rank);
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 3) {
        /* R: Viper Strike — BKB-piercing periodic magic DoT + slow/break */
        static const float dmg[3]      = { 70.0f, 110.0f, 150.0f };
        static const float slow_pct[3] = { 0.60f, 0.70f, 0.80f };
        if (rank > 3) rank = 3;
        int r = rank - 1;
        int tgt = d2_hero_viper_pick_enemy(env, caster, target_idx, tx, ty, 750.0f);
        if (tgt < 0) return 0;
        D2Hero *te = &env->heroes[tgt];
        float px = te->x, py = te->y;
        /* Live 7.42: lands ~0.33s after cast, then 6 magic ticks 1s apart. */
        for (int k = 0; k < 6; ++k) {
            D2Thinker th{};
            th.effect_id = D2_MOD_VIPER_VIPER_STRIKE;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_MAGICAL;
            th.pierces_bkb = 1;
            th.x = px;
            th.y = py;
            th.radius = 200.0f;
            th.delay = 0.35f + 1.0f * (float)k;
            th.duration = 0.0f;
            th.interval = 0.0f;
            th.dmg = dmg[r];
            if (k == 0) {
                th.apply_mod_id = D2_MOD_VIPER_VIPER_STRIKE;
                th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                               D2_MOD_FLAG_DISPELLABLE |
                                               D2_MOD_FLAG_PIERCES_BKB);
                th.apply_mod_dur = 6.0f;
                th.apply_state_mask = D2_STATE_BROKEN;
                th.apply_ms_pct = -slow_pct[r];
            }
            d2_thinker_spawn(ext->thinkers, &th);
        }
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_VIPER_CUH */
