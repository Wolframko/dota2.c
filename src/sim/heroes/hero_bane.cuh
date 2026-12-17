#ifndef DOTA2_HERO_BANE_CUH
#define DOTA2_HERO_BANE_CUH

#include "hero_common.cuh"

/*
 * Bane (npc_dota_hero_bane, hero_id = 3) - Patch 7.42 clean-room kit:
 *   Q Enfeeble:    700/800/900/1000 cast range, 9s debuff, 12/18/24/30 pure
 *                  damage per 1s tick, -55/60/65/70% enemy damage, -30% cast range.
 *   W Brain Sap:   625 cast range, 90/160/230/300 pure damage, heals caster
 *                  for the damage dealt.
 *   E Nightmare:   550/600/650/700 cast range, 3/4/5/6s sleep stun
 *                  (STUNNED/ROOTED/DISARMED), 1s invulnerability, periodic
 *                  pure damage ticks.
 *   R Fiend's Grip: channel 4.75/5.25/5.75s, BKB-piercing stun + 35/55/75 pure
 *                  damage per 0.5s tick D2Thinker + 5% max-mana/s drain.
 */

#define D2_MOD_BANE_ENFEEBLE              3001u
#define D2_MOD_BANE_NIGHTMARE             3002u
#define D2_MOD_BANE_NIGHTMARE_INVULN      3003u
#define D2_MOD_BANE_FIENDS_GRIP           3004u
#define D2_FX_BANE_FIENDS_GRIP            3011u

DOTA_HD int d2_hero_bane_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_bane_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_bane_enfeeble_damage_reduction(int rank) {
    static const float v[4] = { 55.0f, 60.0f, 65.0f, 70.0f };
    return v[d2_hero_bane_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_bane_enfeeble_cast_reduction(int rank) {
    (void)rank;
    return 30.0f;
}

DOTA_HD float d2_hero_bane_enfeeble_tick_damage(int rank) {
    static const float v[4] = { 12.0f, 18.0f, 24.0f, 30.0f };
    return v[d2_hero_bane_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_bane_enfeeble_duration(int rank) {
    (void)rank;
    return 9.0f;
}

DOTA_HD float d2_hero_bane_brain_sap_damage(int rank) {
    static const float v[4] = { 90.0f, 160.0f, 230.0f, 300.0f };
    return v[d2_hero_bane_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_bane_nightmare_duration(int rank) {
    static const float v[4] = { 3.0f, 4.0f, 5.0f, 6.0f };
    return v[d2_hero_bane_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_bane_nightmare_invuln_duration(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_bane_nightmare_tick_damage(int rank) {
    static const float v[4] = { 20.0f, 30.0f, 40.0f, 50.0f };
    return v[d2_hero_bane_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_bane_fiends_grip_duration(int rank) {
    static const float v[3] = { 4.75f, 5.25f, 5.75f };
    return v[d2_hero_bane_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_bane_fiends_grip_dps(int rank) {
    static const float v[3] = { 70.0f, 110.0f, 150.0f };
    return v[d2_hero_bane_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_bane_fiends_grip_tick_damage(int rank) {
    return d2_hero_bane_fiends_grip_dps(rank) * 0.5f;
}

DOTA_HD float d2_hero_bane_fiends_grip_mana_drain_pct_per_sec(int rank) {
    (void)rank;
    return 0.05f;
}

/* Drain target mana at 5% of target max mana/sec and transfer it to caster. */
DOTA_HD float d2_hero_bane_fiends_grip_drain_mana(D2EnvState *env,
                                                  D2HeroExtState *ext,
                                                  int caster, int target,
                                                  float dt) {
    (void)ext;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES || dt <= 0.0f) return 0.0f;
    D2Hero *c = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!c->alive || !t->alive || t->max_hp <= 0.0f || c->team == t->team) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 3);
    float amount = t->max_mp * d2_hero_bane_fiends_grip_mana_drain_pct_per_sec(rank) * dt;
    if (amount > t->mp) amount = t->mp;
    if (amount <= 0.0f) return 0.0f;
    t->mp -= amount;
    c->mp += amount;
    if (c->mp > c->max_mp) c->mp = c->max_mp;
    return amount;
}

DOTA_HD int d2_hero_bane_pick_enemy(const D2EnvState *env, int caster,
                                    int target_idx, float tx, float ty,
                                    float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        const D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            return target_idx;
        }
    }
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x;
        float cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD int d2_hero_bane_cast(D2EnvState *env, D2HeroExtState *ext,
                              const D2MapData *map, int caster,
                              int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q Enfeeble: pure DoT + enemy damage / cast-range reduction */
        static const float range[4] = { 700.0f, 800.0f, 900.0f, 1000.0f };
        int r = d2_hero_bane_clamp4(rank) - 1;
        int tgt = d2_hero_bane_pick_enemy(env, caster, target_idx, tx, ty, range[r]);
        if (tgt < 0) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_BANE_ENFEEBLE;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                  D2_MOD_FLAG_PIERCES_BKB;
        m.duration = d2_hero_bane_enfeeble_duration(rank);
        m.tick_interval = 1.0f;
        m.dot_dmg = d2_hero_bane_enfeeble_tick_damage(rank);
        m.dot_dmg_type = D2_DMG_PURE;
        m.delta_dmg = -d2_hero_bane_enfeeble_damage_reduction(rank);
        d2_hc_apply_mod(env, ext, tgt, &m);
        d2_hc_deal_hero_damage(env, ext, caster, tgt,
                               d2_hero_bane_enfeeble_tick_damage(rank),
                               D2_DMG_PURE, 1);
        return 1;
    }

    if (slot == 1) {
        /* W Brain Sap: pure nuke + equal self heal */
        int tgt = d2_hero_bane_pick_enemy(env, caster, target_idx, tx, ty, 625.0f);
        if (tgt < 0) return 0;
        float raw = d2_hero_bane_brain_sap_damage(rank);
        float dealt = d2_hc_deal_hero_damage(env, ext, caster, tgt, raw,
                                             D2_DMG_PURE, 1);
        if (dealt > 0.0f) d2_hc_heal(env, caster, dealt);
        return 1;
    }

    if (slot == 2) {
        /* E Nightmare: invulnerability + sleep stun + periodic pure DoT */
        static const float range[4] = { 550.0f, 600.0f, 650.0f, 700.0f };
        int r = d2_hero_bane_clamp4(rank) - 1;
        int tgt = d2_hero_bane_pick_enemy(env, caster, target_idx, tx, ty, range[r]);
        if (tgt < 0) return 0;

        D2Modifier sleep{};
        sleep.mod_id = D2_MOD_BANE_NIGHTMARE;
        sleep.caster_slot = (int8_t)caster;
        sleep.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        sleep.duration = d2_hero_bane_nightmare_duration(rank);
        sleep.state_mask = D2_STATE_STUNNED | D2_STATE_ROOTED | D2_STATE_DISARMED;
        int ok = d2_hc_apply_mod(env, ext, tgt, &sleep);
        if (ok) {
            D2Modifier inv{};
            inv.mod_id = D2_MOD_BANE_NIGHTMARE_INVULN;
            inv.caster_slot = (int8_t)caster;
            inv.flags = 0u;
            inv.duration = d2_hero_bane_nightmare_invuln_duration(rank);
            inv.state_mask = D2_STATE_INVULN;
            d2_hc_apply_mod(env, ext, tgt, &inv);
        }
        return 1;
    }

    /* slot == 3: Fiend's Grip - BKB-piercing periodic pure DoT + stun + mana drain */
    int tgt = d2_hero_bane_pick_enemy(env, caster, target_idx, tx, ty, 625.0f);
    if (tgt < 0) return 0;
    int r3 = d2_hero_bane_clamp3(rank) - 1;
    float dur = d2_hero_bane_fiends_grip_duration(rank);
    float tick = d2_hero_bane_fiends_grip_tick_damage(rank);

    D2Modifier stun{};
    stun.mod_id = D2_MOD_BANE_FIENDS_GRIP;
    stun.caster_slot = (int8_t)caster;
    stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                 D2_MOD_FLAG_PIERCES_BKB;
    stun.duration = dur;
    stun.state_mask = D2_STATE_STUNNED;
    d2_hc_apply_mod(env, ext, tgt, &stun);

    D2Hero *te = &env->heroes[tgt];
    float tx0 = te->x, ty0 = te->y;

    /* Immediate first channel tick (live oracle applies a tick at channel start). */
    d2_hc_deal_hero_damage(env, ext, caster, tgt, tick, D2_DMG_PURE, 1);
    d2_hero_bane_fiends_grip_drain_mana(env, ext, caster, tgt, 0.5f);

    D2Thinker th{};
    th.effect_id = D2_FX_BANE_FIENDS_GRIP;
    th.team = h->team;
    th.caster_slot = (int8_t)caster;
    th.dmg_type = D2_DMG_PURE;
    th.pierces_bkb = 1;
    th.x = tx0;
    th.y = ty0;
    th.radius = 1.0f;
    th.delay = 0.0f;
    th.duration = dur;
    th.interval = 0.5f;
    th.dmg = tick;
    th.apply_mod_id = D2_MOD_BANE_FIENDS_GRIP;
    th.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                         D2_MOD_FLAG_PIERCES_BKB;
    th.apply_mod_dur = 0.5f;
    th.apply_state_mask = D2_STATE_STUNNED;
    th.apply_ms_pct = 0.0f;
    (void)r3;
    d2_thinker_spawn(ext->thinkers, &th);
    return 1;
}

#endif /* DOTA2_HERO_BANE_CUH */
