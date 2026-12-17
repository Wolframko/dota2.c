#ifndef DOTA2_HERO_DARK_WILLOW_CUH
#define DOTA2_HERO_DARK_WILLOW_CUH

#include "hero_common.cuh"

/*
 * Dark Willow (npc_dota_hero_dark_willow, hero_id = 119) - clean-room
 * Patch 7.42 kit:
 *   Q Bramble Maze: 1000/1100/1200/1300 cast range, 500u, 0.3s arm,
 *       12s D2Thinker dealing 50/55/60/65 magical per second (1s ticks)
 *       and rooting 1/1.5/2/2.5s, 22s CD, 100/120/140/160 mana.
 *   W Shadow Realm: 5s untargetable/invulnerable buff (0.3s fade), charges
 *       bonus magical attack damage up to 120/200/280/360 over 3s,
 *       21/19/17/15s CD, 80/90/100/110 mana.
 *   E Cursed Crown: 700 cast range, 360u delayed AoE stun D2Thinker after
 *       4s for 1.5/1.8/2.1/2.4s, 17/15/13/11s CD, 80/90/100/110 mana.
 *   R Bedlam / Terrorize: 5.5s periodic magical D2Thinker centered on
 *       Dark Willow, 300u radius, 70/110/150 damage every 0.25s; also
 *       AoE fear/silence/disarm 450/500/550 radius for 2.8/3.0/3.2s;
 *       30s CD, 100/150/200 mana.
 */

#define D2_MOD_DW_BRAMBLE_ROOT           11901u
#define D2_MOD_DW_SHADOW_REALM           11902u
#define D2_MOD_DW_CURSED_CROWN           11903u
#define D2_MOD_DW_CURSED_CROWN_STUN      11904u
#define D2_MOD_DW_BEDLAM                 11905u
#define D2_MOD_DW_TERRORIZE              11906u
#define D2_FX_DW_BRAMBLE_MAZE            11911u
#define D2_FX_DW_CURSED_CROWN            11912u
#define D2_FX_DW_BEDLAM                  11913u

DOTA_HD int d2_hero_dark_willow_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_dark_willow_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_dark_willow_bramble_damage(int rank) {
    static const float v[4] = { 50.0f, 55.0f, 60.0f, 65.0f };
    return v[d2_hero_dark_willow_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dark_willow_bramble_radius(void) {
    return 500.0f;
}

DOTA_HD float d2_hero_dark_willow_bramble_delay(void) {
    return 0.3f;
}

DOTA_HD float d2_hero_dark_willow_bramble_duration(void) {
    return 12.0f;
}

DOTA_HD float d2_hero_dark_willow_bramble_interval(void) {
    return 1.0f;
}

DOTA_HD float d2_hero_dark_willow_bramble_root_duration(int rank) {
    static const float v[4] = { 1.0f, 1.5f, 2.0f, 2.5f };
    return v[d2_hero_dark_willow_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dark_willow_bramble_cast_range(int rank) {
    static const float v[4] = { 1000.0f, 1100.0f, 1200.0f, 1300.0f };
    return v[d2_hero_dark_willow_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dark_willow_shadow_realm_duration(void) {
    return 5.0f;
}

DOTA_HD float d2_hero_dark_willow_shadow_realm_fade_time(void) {
    return 0.3f;
}

DOTA_HD float d2_hero_dark_willow_shadow_realm_max_charge_time(void) {
    return 3.0f;
}

DOTA_HD float d2_hero_dark_willow_shadow_realm_damage(int rank) {
    static const float v[4] = { 120.0f, 200.0f, 280.0f, 360.0f };
    return v[d2_hero_dark_willow_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dark_willow_shadow_realm_bonus(int rank,
                                                     float elapsed) {
    float fade = d2_hero_dark_willow_shadow_realm_fade_time();
    float max_t = d2_hero_dark_willow_shadow_realm_max_charge_time();
    if (elapsed <= fade) return 0.0f;
    float charge = (elapsed - fade) / (max_t > fade ? (max_t - fade) : 1.0f);
    if (charge > 1.0f) charge = 1.0f;
    if (charge < 0.0f) charge = 0.0f;
    return d2_hero_dark_willow_shadow_realm_damage(rank) * charge;
}

DOTA_HD float d2_hero_dark_willow_cursed_crown_delay(void) {
    return 4.0f;
}

DOTA_HD float d2_hero_dark_willow_cursed_crown_radius(void) {
    return 360.0f;
}

DOTA_HD float d2_hero_dark_willow_cursed_crown_stun(int rank) {
    static const float v[4] = { 1.5f, 1.8f, 2.1f, 2.4f };
    return v[d2_hero_dark_willow_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_dark_willow_cursed_crown_cast_range(void) {
    return 700.0f;
}

DOTA_HD float d2_hero_dark_willow_bedlam_damage(int rank) {
    static const float v[3] = { 70.0f, 110.0f, 150.0f };
    return v[d2_hero_dark_willow_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_dark_willow_bedlam_radius(void) {
    return 300.0f;
}

DOTA_HD float d2_hero_dark_willow_bedlam_duration(void) {
    return 5.5f;
}

DOTA_HD float d2_hero_dark_willow_bedlam_interval(void) {
    return 0.25f;
}

DOTA_HD float d2_hero_dark_willow_terrorize_radius(int rank) {
    static const float v[3] = { 450.0f, 500.0f, 550.0f };
    return v[d2_hero_dark_willow_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_dark_willow_terrorize_duration(int rank) {
    static const float v[3] = { 2.8f, 3.0f, 3.2f };
    return v[d2_hero_dark_willow_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_dark_willow_terrorize_cast_range(void) {
    return 1200.0f;
}

DOTA_HD int d2_hero_dark_willow_shadow_realm_active(
    const D2HeroExtState *ext, int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_DW_SHADOW_REALM) return 1;
    }
    return 0;
}

/* Charged magical attack proc while Shadow Realm is active. */
DOTA_HD float d2_hero_dark_willow_shadow_realm_attack(
    D2EnvState *env, D2HeroExtState *ext, int caster, int target,
    float elapsed) {
    if (!env || !ext) return 0.0f;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) {
        return 0.0f;
    }
    if (!d2_hero_dark_willow_shadow_realm_active(ext, caster)) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 1);
    if (rank <= 0) return 0.0f;
    float bonus = d2_hero_dark_willow_shadow_realm_bonus(rank, elapsed);
    if (bonus <= 0.0f) return 0.0f;
    return d2_hc_deal_hero_damage(env, ext, caster, target, bonus,
                                  D2_DMG_MAGICAL, 0);
}

DOTA_HD int d2_hero_dark_willow_cast(D2EnvState *env, D2HeroExtState *ext,
                                     const D2MapData *map, int caster,
                                     int slot, float tx, float ty,
                                     int target_idx) {
    (void)map;
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r4 = d2_hero_dark_willow_clamp4(rank);
    int r3 = d2_hero_dark_willow_clamp3(rank);

    if (slot == 0) {
        /* Q Bramble Maze: point AoE magical DoT + root thinker. */
        float cx = tx, cy = ty;
        if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f &&
            target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive) {
            cx = env->heroes[target_idx].x;
            cy = env->heroes[target_idx].y;
        }
        float dx = cx - h->x, dy = cy - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        float range = d2_hero_dark_willow_bramble_cast_range(r4);
        if (d > range && d > 1e-4f) {
            cx = h->x + (dx / d) * range;
            cy = h->y + (dy / d) * range;
        }
        D2Thinker t{};
        t.effect_id = D2_FX_DW_BRAMBLE_MAZE;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = cx;
        t.y = cy;
        t.radius = d2_hero_dark_willow_bramble_radius();
        t.delay = d2_hero_dark_willow_bramble_delay();
        t.duration = d2_hero_dark_willow_bramble_duration();
        t.interval = d2_hero_dark_willow_bramble_interval();
        t.dmg = d2_hero_dark_willow_bramble_damage(r4);
        t.apply_mod_id = D2_MOD_DW_BRAMBLE_ROOT;
        t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        t.apply_mod_dur = d2_hero_dark_willow_bramble_root_duration(r4);
        t.apply_state_mask = D2_STATE_ROOTED;
        t.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 1) {
        /* W Shadow Realm: untargetable/invulnerable + charged magic attack. */
        D2Modifier m{};
        m.mod_id = D2_MOD_DW_SHADOW_REALM;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_dark_willow_shadow_realm_duration();
        m.state_mask = D2_STATE_INVULN | D2_STATE_INVIS | D2_STATE_PHASED;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 2) {
        /* E Cursed Crown: 4s delayed AoE stun thinker on target. */
        float range = d2_hero_dark_willow_cursed_crown_cast_range();
        int target = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster && env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team != h->team) {
            D2Hero *t = &env->heroes[target_idx];
            float dx = t->x - h->x, dy = t->y - h->y;
            if (dx * dx + dy * dy <= range * range) target = target_idx;
        } else {
            float ax = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) ? tx : h->x;
            float ay = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) ? ty : h->y;
            float best = 1e30f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                    e->team == h->team) continue;
                float hx = e->x - h->x, hy = e->y - h->y;
                if (hx * hx + hy * hy > range * range) continue;
                float ex = e->x - ax, ey = e->y - ay;
                float d2 = ex * ex + ey * ey;
                if (d2 < best) { best = d2; target = i; }
            }
        }
        if (target < 0) return 0;
        float cx = env->heroes[target].x;
        float cy = env->heroes[target].y;
        float delay = d2_hero_dark_willow_cursed_crown_delay();

        D2Modifier mark{};
        mark.mod_id = D2_MOD_DW_CURSED_CROWN;
        mark.caster_slot = (int8_t)caster;
        mark.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        mark.duration = delay;
        d2_hc_apply_mod(env, ext, target, &mark);

        D2Thinker t{};
        t.effect_id = D2_FX_DW_CURSED_CROWN;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = cx;
        t.y = cy;
        t.radius = d2_hero_dark_willow_cursed_crown_radius();
        t.delay = delay;
        t.duration = 0.0f;
        t.interval = 0.0f;
        t.dmg = 0.0f;
        t.apply_mod_id = D2_MOD_DW_CURSED_CROWN_STUN;
        t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        t.apply_mod_dur = d2_hero_dark_willow_cursed_crown_stun(r4);
        t.apply_state_mask = D2_STATE_STUNNED;
        t.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    /* slot == 3: Bedlam periodic D2Thinker + Terrorize AoE fear/silence. */
    float bdur = d2_hero_dark_willow_bedlam_duration();
    D2Modifier self_m{};
    self_m.mod_id = D2_MOD_DW_BEDLAM;
    self_m.caster_slot = (int8_t)caster;
    self_m.flags = 0u;
    self_m.duration = bdur;
    d2_hc_apply_mod(env, ext, caster, &self_m);

    D2Thinker t{};
    t.effect_id = D2_FX_DW_BEDLAM;
    t.team = h->team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = D2_DMG_MAGICAL;
    t.pierces_bkb = 0;
    t.x = h->x;
    t.y = h->y;
    t.radius = d2_hero_dark_willow_bedlam_radius();
    t.delay = 0.0f;
    t.duration = bdur;
    t.interval = d2_hero_dark_willow_bedlam_interval();
    t.dmg = d2_hero_dark_willow_bedlam_damage(r3);
    t.apply_mod_id = 0u;
    t.apply_mod_flags = 0u;
    t.apply_mod_dur = 0.0f;
    t.apply_state_mask = 0u;
    t.apply_ms_pct = 0.0f;
    if (ext) d2_thinker_spawn(ext->thinkers, &t);

    float cx = tx, cy = ty;
    if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f) {
        cx = h->x;
        cy = h->y;
    }
    float dx = cx - h->x, dy = cy - h->y;
    float d = sqrtf(dx * dx + dy * dy);
    float range = d2_hero_dark_willow_terrorize_cast_range();
    if (d > range && d > 1e-4f) {
        cx = h->x + (dx / d) * range;
        cy = h->y + (dy / d) * range;
    }
    float radius = d2_hero_dark_willow_terrorize_radius(r3);
    float rad2 = radius * radius;
    float tdur = d2_hero_dark_willow_terrorize_duration(r3);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f ||
            e->team == h->team) continue;
        float ex = e->x - cx, ey = e->y - cy;
        if (ex * ex + ey * ey > rad2) continue;
        D2Modifier fear{};
        fear.mod_id = D2_MOD_DW_TERRORIZE;
        fear.caster_slot = (int8_t)caster;
        fear.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        fear.duration = tdur;
        fear.state_mask = D2_STATE_FEARED | D2_STATE_SILENCED |
                          D2_STATE_DISARMED;
        d2_hc_apply_mod(env, ext, i, &fear);
    }
    return 1;
}

#endif /* DOTA2_HERO_DARK_WILLOW_CUH */
