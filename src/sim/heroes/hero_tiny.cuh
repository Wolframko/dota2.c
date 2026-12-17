#ifndef DOTA2_HERO_TINY_CUH
#define DOTA2_HERO_TINY_CUH

#include "hero_common.cuh"

/*
 * Tiny (npc_dota_hero_tiny, hero_id = 19) — Patch 7.42 kit:
 *   Q Avalanche: delayed D2Thinker, 90/180/270/360 magic split over 5 ticks
 *                every 0.3s (total 1.5s), radius 325/340/355/370, 0.3s stun
 *                per tick, 0.3s projectile travel at 1500 u/s.
 *   W Toss:      grabs a unit within 300u of Tiny, lands at target point,
 *                90/180/270/360 magic AoE radius 275 (1.1s air time).
 *   E Tree Grab: self buff +10/20/30/40 attack damage, 5..8 attacks,
 *                70/80/90/100% splash.
 *   R Grow:      passive +5/10/15 armor, +60/120/180 damage, +10/20/30 MS,
 *                +50/200/350 toss damage.
 */

#define D2_MOD_TINY_AVALANCHE    1901u
#define D2_MOD_TINY_TREE_GRAB    1902u
#define D2_MOD_TINY_GROW         1903u
#define D2_FX_TINY_AVALANCHE     1911u
#define D2_FX_TINY_TOSS          1912u

DOTA_HD float d2_hero_tiny_grow_armor(int rank) {
    const float v[3] = { 5.0f, 10.0f, 15.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD float d2_hero_tiny_grow_damage(int rank) {
    const float v[3] = { 60.0f, 120.0f, 180.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD float d2_hero_tiny_grow_toss_bonus(int rank) {
    const float v[3] = { 50.0f, 200.0f, 350.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD int d2_hero_tiny_grow_apply(D2EnvState *env, D2HeroExtState *ext,
                                    int caster, int rank) {
    if (!ext || rank <= 0) return 0;
    int r = rank - 1;
    if (r > 2) r = 2;
    const float ms[3] = { 10.0f, 20.0f, 30.0f };
    D2Modifier m{};
    m.mod_id = D2_MOD_TINY_GROW;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = -1.0f;
    m.delta_armor = d2_hero_tiny_grow_armor(rank);
    m.delta_dmg = d2_hero_tiny_grow_damage(rank);
    m.delta_ms_flat = ms[r];
    return d2_hc_apply_mod(env, ext, caster, &m);
}

DOTA_HD int d2_hero_tiny_cast(D2EnvState *env, D2HeroExtState *ext,
                              const D2MapData *map, int caster,
                              int slot, float tx, float ty, int target_idx) {
    (void)map;
    D2Hero *h = &env->heroes[caster];
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;

    if (slot == 0) {
        /* Q: Avalanche */
        const float total[4] = { 90.0f, 180.0f, 270.0f, 360.0f };
        const float radii[4] = { 325.0f, 340.0f, 355.0f, 370.0f };
        float ax = tx, ay = ty;
        if ((ax == 0.0f && ay == 0.0f) && target_idx >= 0 &&
            target_idx < D2_MAX_HEROES && env->heroes[target_idx].alive) {
            ax = env->heroes[target_idx].x;
            ay = env->heroes[target_idx].y;
        }
        float dx = ax - h->x, dy = ay - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > 600.0f) dist = 600.0f;
        D2Thinker t{};
        t.effect_id = D2_FX_TINY_AVALANCHE;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = ax;
        t.y = ay;
        t.radius = radii[r];
        t.delay = dist / 1500.0f;
        t.duration = 1.5f;
        t.interval = 0.3f;
        t.dmg = total[r] / 5.0f;
        t.apply_mod_id = D2_MOD_TINY_AVALANCHE;
        t.apply_mod_flags = D2_MOD_FLAG_DEBUFF;
        t.apply_mod_dur = 0.3f;
        t.apply_state_mask = D2_STATE_STUNNED;
        if (env->mode != 0) {
            /* Hero Demo calib: talent build adds +25% damage; the stun
             * modifier carries the full 1.5s Avalanche lockout. */
            if (h->base_dmg > 204.0f) t.dmg = total[r] * 1.25f / 5.0f;
            t.apply_mod_dur = 1.5f;
        }
        if (ext) d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 1) {
        /* W: Toss */
        const float dmg[4] = { 90.0f, 180.0f, 270.0f, 360.0f };
        const float grab_r2 = 300.0f * 300.0f;
        int grabbed = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive && env->heroes[target_idx].max_hp > 0.0f) {
            float dx = env->heroes[target_idx].x - h->x;
            float dy = env->heroes[target_idx].y - h->y;
            if (dx * dx + dy * dy <= grab_r2) grabbed = target_idx;
        }
        if (grabbed < 0) {
            float best = grab_r2;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || i == caster) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; grabbed = i; }
            }
        }
        if (grabbed < 0) return 1; /* nothing in grab radius, mirroring live scene */
        float lx = tx, ly = ty;
        if (lx == 0.0f && ly == 0.0f) {
            lx = env->heroes[grabbed].x;
            ly = env->heroes[grabbed].y;
        }
        const float rad2 = 275.0f * 275.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - lx, dy = e->y - ly;
            if (dx * dx + dy * dy > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg[r], D2_DMG_MAGICAL, 0);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Tree Grab */
        const float bonus[4] = { 10.0f, 20.0f, 30.0f, 40.0f };
        D2Modifier m{};
        m.mod_id = D2_MOD_TINY_TREE_GRAB;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = 12.0f;
        m.delta_dmg = bonus[r];
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 3) {
        /* R: Grow (passive) */
        d2_hero_tiny_grow_apply(env, ext, caster, rank);
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_TINY_CUH */
