#ifndef DOTA2_HERO_ORACLE_CUH
#define DOTA2_HERO_ORACLE_CUH

#include "hero_common.cuh"

/*
 * Oracle (npc_dota_hero_oracle, hero_id = 111) - clean-room Patch 7.42 kit:
 *   Q Fortune's End: 350u AoE magical nuke 100/160/220/280, basic dispel
 *       of enemy buffs, roots for 2.75s, 850 cast range, 18/14/10/6s CD,
 *       80 mana.
 *   W Fate's Edict: 700 cast range, 3.5/4/4.5/5s disarm + 100% magic
 *       resistance, 14/12/10/8s CD, 70 mana, 0.3s cast point.
 *   E Purifying Flames: 850 cast range, 90/180/270/360 instant magical
 *       damage + 10s HoT of 15/25/35/45 HP/s, 2.5s CD, 60/65/70/75 mana,
 *       0.1s cast point.
 *   R False Promise: 800/850/900 range strong dispel + invulnerable
 *       delayed-damage / 2x-heal buff for 7/8.5/10s, 400u radius,
 *       110/85/60s CD, 125/175/225 mana, 0.3s cast point.
 */

#define D2_MOD_ORACLE_FORTUNES_END_ROOT   11101u
#define D2_MOD_ORACLE_FATES_EDICT         11102u
#define D2_MOD_ORACLE_PURIFYING_FLAMES    11103u
#define D2_MOD_ORACLE_FALSE_PROMISE       11104u

DOTA_HD int d2_hero_oracle_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_oracle_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_oracle_fortunes_end_damage(int rank) {
    static const float v[4] = { 100.0f, 160.0f, 220.0f, 280.0f };
    return v[d2_hero_oracle_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_oracle_fortunes_end_radius(void) {
    return 350.0f;
}

DOTA_HD float d2_hero_oracle_fortunes_end_cast_range(void) {
    return 850.0f;
}

DOTA_HD float d2_hero_oracle_fortunes_end_root_duration(void) {
    return 2.75f;
}

DOTA_HD float d2_hero_oracle_fates_edict_duration(int rank) {
    static const float v[4] = { 3.5f, 4.0f, 4.5f, 5.0f };
    return v[d2_hero_oracle_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_oracle_fates_edict_magic_resist(void) {
    return 1.0f;
}

DOTA_HD float d2_hero_oracle_fates_edict_cast_range(void) {
    return 700.0f;
}

DOTA_HD float d2_hero_oracle_purifying_flames_damage(int rank) {
    static const float v[4] = { 90.0f, 180.0f, 270.0f, 360.0f };
    return v[d2_hero_oracle_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_oracle_purifying_flames_heal_per_second(int rank) {
    static const float v[4] = { 15.0f, 25.0f, 35.0f, 45.0f };
    return v[d2_hero_oracle_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_oracle_purifying_flames_duration(void) {
    return 10.0f;
}

DOTA_HD float d2_hero_oracle_purifying_flames_cast_range(void) {
    return 850.0f;
}

DOTA_HD float d2_hero_oracle_false_promise_duration(int rank) {
    static const float v[3] = { 7.0f, 8.5f, 10.0f };
    return v[d2_hero_oracle_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_oracle_false_promise_cast_range(int rank) {
    static const float v[3] = { 800.0f, 850.0f, 900.0f };
    return v[d2_hero_oracle_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_oracle_false_promise_heal_amp_pct(void) {
    return 100.0f;
}

DOTA_HD float d2_hero_oracle_false_promise_radius(void) {
    return 400.0f;
}

DOTA_HD int d2_hero_oracle_false_promise_active(const D2HeroExtState *ext,
                                                int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_ORACLE_FALSE_PROMISE) return 1;
    }
    return 0;
}

/* Heal helper: doubles incoming healing while False Promise is active. */
DOTA_HD float d2_hero_oracle_false_promise_heal(D2EnvState *env,
                                                D2HeroExtState *ext,
                                                int target, float raw_heal) {
    if (!env || raw_heal <= 0.0f) return 0.0f;
    float mult = 1.0f;
    if (d2_hero_oracle_false_promise_active(ext, target)) {
        mult += d2_hero_oracle_false_promise_heal_amp_pct() * 0.01f;
    }
    return d2_hc_heal(env, target, raw_heal * mult);
}

/* End False Promise and apply the delayed damage as pure HP loss. */
DOTA_HD float d2_hero_oracle_false_promise_resolve_damage(
    D2EnvState *env, D2HeroExtState *ext, int caster, int target,
    float delayed_dmg) {
    if (!env || target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    if (ext) {
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            D2Modifier *m = &ext->mods[target].mods[i];
            if (m->active && m->mod_id == D2_MOD_ORACLE_FALSE_PROMISE) {
                m->active = 0;
            }
        }
    }
    return d2_hc_deal_hero_damage(env, ext, caster, target, delayed_dmg,
                                  D2_DMG_PURE, 1);
}

DOTA_HD int d2_hero_oracle_think_at(D2EnvState *env, D2HeroExtState *ext,
                                    int caster, int target, float at_time,
                                    float raw_dmg) {
    if (!env || !ext || target < 0 || target >= D2_MAX_HEROES ||
        caster < 0 || caster >= D2_MAX_HEROES) return -1;
    float off = at_time - env->game_time;
    int m = (int)(off / D2_DT + 0.5f);
    if (off < 0.0f) m = 0;
    D2Thinker th{};
    th.effect_id = D2_MOD_ORACLE_PURIFYING_FLAMES;
    th.team = env->heroes[caster].team;
    th.caster_slot = (int8_t)caster;
    th.dmg_type = D2_DMG_MAGICAL;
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

DOTA_HD int d2_hero_oracle_cast(D2EnvState *env, D2HeroExtState *ext,
                                const D2MapData *map, int caster,
                                int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r4 = d2_hero_oracle_clamp4(rank);
    int r3 = d2_hero_oracle_clamp3(rank);

    if (slot == 0) {
        /* Q Fortune's End: AoE magical nuke + basic dispel + root. */
        float cx = tx, cy = ty;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            cx = env->heroes[target_idx].x;
            cy = env->heroes[target_idx].y;
        }
        if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f) {
            cx = h->x;
            cy = h->y;
        }
        float dx = cx - h->x, dy = cy - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        float range = d2_hero_oracle_fortunes_end_cast_range();
        if (d > range && d > 1e-4f) {
            cx = h->x + (dx / d) * range;
            cy = h->y + (dy / d) * range;
        }
        float radius = d2_hero_oracle_fortunes_end_radius();
        float rad2 = radius * radius;
        float dmg = d2_hero_oracle_fortunes_end_damage(r4);
        float root_dur = d2_hero_oracle_fortunes_end_root_duration();
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                e->team == h->team) continue;
            float ex = e->x - cx, ey = e->y - cy;
            if (ex * ex + ey * ey > rad2) continue;
            if (ext) d2_mod_dispel(&ext->mods[i], 0, 0);
            d2_hero_oracle_think_at(env, ext, caster, i,
                                    env->game_time + 87.0f * D2_DT, dmg);
            if (!e->alive) continue;
            D2Modifier root{};
            root.mod_id = D2_MOD_ORACLE_FORTUNES_END_ROOT;
            root.caster_slot = (int8_t)caster;
            root.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            root.duration = root_dur;
            root.state_mask = D2_STATE_ROOTED;
            d2_hc_apply_mod(env, ext, i, &root);
        }
        return 1;
    }

    if (slot == 1) {
        /* W Fate's Edict: disarm + 100% magic resistance buff/debuff. */
        int target = caster;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster && env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f) {
            D2Hero *t = &env->heroes[target_idx];
            float dx = t->x - h->x, dy = t->y - h->y;
            float range = d2_hero_oracle_fates_edict_cast_range();
            if (dx * dx + dy * dy > range * range) return 0;
            target = target_idx;
        }
        D2Hero *th = &env->heroes[target];
        D2Modifier m{};
        m.mod_id = D2_MOD_ORACLE_FATES_EDICT;
        m.caster_slot = (int8_t)caster;
        m.flags = (th->team == h->team) ? 0u
                 : (D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        m.duration = d2_hero_oracle_fates_edict_duration(r4);
        m.delta_mr = d2_hero_oracle_fates_edict_magic_resist();
        m.state_mask = D2_STATE_DISARMED;
        d2_hc_apply_mod(env, ext, target, &m);
        return 1;
    }

    if (slot == 2) {
        /* E Purifying Flames: instant magical nuke + 10s HoT. */
        int target = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f) {
            target = target_idx;
        } else {
            float cx = tx, cy = ty;
            if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f) {
                cx = h->x + cosf(h->yaw) * 300.0f;
                cy = h->y + sinf(h->yaw) * 300.0f;
            }
            float best = 1e30f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f) continue;
                float ex = e->x - cx, ey = e->y - cy;
                float d2 = ex * ex + ey * ey;
                if (d2 < best) { best = d2; target = i; }
            }
        }
        if (target < 0) return 0;
        D2Hero *th = &env->heroes[target];
        if (target != caster) {
            float dx = th->x - h->x, dy = th->y - h->y;
            float range = d2_hero_oracle_purifying_flames_cast_range();
            if (dx * dx + dy * dy > range * range) return 0;
        }
        d2_hc_deal_hero_damage(env, ext, caster, target,
                               d2_hero_oracle_purifying_flames_damage(r4),
                               D2_DMG_MAGICAL, 0);
        if (th->alive) {
            D2Modifier hot{};
            hot.mod_id = D2_MOD_ORACLE_PURIFYING_FLAMES;
            hot.caster_slot = (int8_t)caster;
            hot.flags = 0u;
            hot.duration = d2_hero_oracle_purifying_flames_duration();
            hot.tick_interval = 1.0f;
            hot.dot_dmg = -d2_hero_oracle_purifying_flames_heal_per_second(r4);
            hot.dot_dmg_type = D2_DMG_PURE;
            d2_hc_apply_mod(env, ext, target, &hot);
        }
        return 1;
    }

    /* slot == 3: False Promise - strong dispel + delayed damage / 2x heal. */
    int target = caster;
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
        target_idx != caster && env->heroes[target_idx].alive &&
        env->heroes[target_idx].team == h->team) {
        D2Hero *t = &env->heroes[target_idx];
        float dx = t->x - h->x, dy = t->y - h->y;
        float range = d2_hero_oracle_false_promise_cast_range(r3);
        if (dx * dx + dy * dy > range * range) return 0;
        target = target_idx;
    }
    D2Hero *th = &env->heroes[target];
    if (ext) d2_mod_dispel(&ext->mods[target], 1, 1);
    th->stun_timer = 0.0f;
    th->silence_timer = 0.0f;
    th->slow_timer = 0.0f;
    th->slow_pct = 0.0f;

    D2Modifier m{};
    m.mod_id = D2_MOD_ORACLE_FALSE_PROMISE;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_oracle_false_promise_duration(r3);
    m.state_mask = D2_STATE_INVULN;
    d2_hc_apply_mod(env, ext, target, &m);
    return 1;
}

#endif /* DOTA2_HERO_ORACLE_CUH */
