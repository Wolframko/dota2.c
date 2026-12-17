#ifndef DOTA2_HERO_LINA_CUH
#define DOTA2_HERO_LINA_CUH

#include "hero_common.cuh"

/*
 * Lina (npc_dota_hero_lina, hero_id = 25) - clean-room Patch 7.42 1:1 kit:
 *   Q Dragon Slave: 65/125/185/245 magical linear wave, speed 1200 u/s,
 *       distance 1075u, initial width 275u tapering to 200u, 11/10/9/8s CD,
 *       90/100/110/120 mana, 0.35s cast point.
 *   W Light Strike Array: 80/125/170/215 magical AoE, 250u radius,
 *       0.5s delay, 1.2/1.6/2.0/2.4s stun, 13/11/9/7s CD,
 *       100/110/120/130 mana, 0.45s cast point.
 *   E Fiery Soul: passive stacking buff, +7/14/21/28 attack speed and
 *       +1/1.5/2/2.5% movement speed per stack, max 7 stacks, 16s duration.
 *   R Laguna Blade: 360/525/690 single-target magical nuke, 70/60/50s CD,
 *       150/300/450 mana, 0.3s cast point.
 */

#define D2_MOD_LINA_LSA_STUN   2501u
#define D2_MOD_LINA_FIERY_SOUL 2502u

/* Add/refresh one Fiery Soul stack on Lina (max 7 stacks, 16s). */
DOTA_HD int d2_hero_lina_fiery_soul_stack(D2EnvState *env, D2HeroExtState *ext,
                                          int caster) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (!env->heroes[caster].alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    static const float as_bonus[4] = { 7.0f, 14.0f, 21.0f, 28.0f };
    static const float ms_bonus[4] = { 1.0f, 1.5f, 2.0f, 2.5f };
    int r = rank - 1;
    D2Modifier m{};
    m.mod_id = D2_MOD_LINA_FIERY_SOUL;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_STACK_REFRESH;
    m.duration = 16.0f;
    m.max_stacks = 7;
    m.delta_as = as_bonus[r];
    m.delta_ms_pct = ms_bonus[r] * 0.01f;
    return d2_hc_apply_mod(env, ext, caster, &m);
}

/* Current Fiery Soul stack count on hero `caster` (0 if inactive). */
DOTA_HD int d2_hero_lina_fiery_soul_stacks(const D2HeroExtState *ext, int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_LINA_FIERY_SOUL) {
            return (int)m->stacks;
        }
    }
    return 0;
}

DOTA_HD int d2_hero_lina_cast(D2EnvState *env, D2HeroExtState *ext,
                              const D2MapData *map, int caster,
                              int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;

    if (slot == 0) {
        /* Dragon Slave: travelling linear magical wave. */
        static const float dmg[4] = { 65.0f, 125.0f, 185.0f, 245.0f };
        float dx = tx - h->x;
        float dy = ty - h->y;
        float ang = (dx * dx + dy * dy > 1e-6f) ? atan2f(dy, dx) : h->yaw;
        D2LinearWave w{};
        w.effect_id = 2500u;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = cosf(ang) * 1200.0f;
        w.vy = sinf(ang) * 1200.0f;
        w.start_radius = 137.5f; /* live initial diameter 275u */
        w.end_radius = 100.0f;   /* live ending diameter 200u */
        w.max_dist = 1075.0f;
        w.dmg = dmg[r];
        if (ext) d2_wave_spawn(ext->waves, &w);
        d2_hero_lina_fiery_soul_stack(env, ext, caster);
        return 1;
    }

    if (slot == 1) {
        /* Light Strike Array: delayed AoE magical damage + stun. */
        static const float dmg[4] = { 80.0f, 125.0f, 170.0f, 215.0f };
        static const float stun[4] = { 1.2f, 1.6f, 2.0f, 2.4f };
        D2Thinker t{};
        t.effect_id = 2501u;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        t.x = tx;
        t.y = ty;
        t.radius = 250.0f;
        t.delay = 0.5f;
        t.duration = 0.0f;
        t.interval = 0.0f;
        t.dmg = dmg[r];
        t.apply_mod_id = D2_MOD_LINA_LSA_STUN;
        t.apply_mod_dur = stun[r];
        t.apply_state_mask = D2_STATE_STUNNED;
        t.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);
        d2_hero_lina_fiery_soul_stack(env, ext, caster);
        return 1;
    }

    if (slot == 2) {
        /* Fiery Soul: passive stacking AS/MS buff helper. */
        return d2_hero_lina_fiery_soul_stack(env, ext, caster);
    }

    /* slot == 3: Laguna Blade single-target magical nuke. */
    static const float dmg[3] = { 360.0f, 525.0f, 690.0f };
    int target = target_idx;
    if (target < 0 || target >= D2_MAX_HEROES || !env->heroes[target].alive ||
        env->heroes[target].team == h->team) {
        float best = 750.0f * 750.0f;
        target = -1;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            float d2 = dx * dx + dy * dy;
            if (d2 <= best) { best = d2; target = i; }
        }
    }
    if (target < 0) return 0;
    d2_hc_deal_hero_damage(env, ext, caster, target, dmg[r], D2_DMG_MAGICAL, 0);
    d2_hero_lina_fiery_soul_stack(env, ext, caster);
    return 1;
}

#endif /* DOTA2_HERO_LINA_CUH */
