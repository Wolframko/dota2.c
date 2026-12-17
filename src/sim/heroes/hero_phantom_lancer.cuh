#ifndef DOTA2_HERO_PHANTOM_LANCER_CUH
#define DOTA2_HERO_PHANTOM_LANCER_CUH

#include "hero_common.cuh"

/*
 * Phantom Lancer (npc_dota_hero_phantom_lancer, hero_id = 12) — Patch 7.42:
 *   Q Spirit Lance: 100/160/220/280 magic damage, -14/21/28/35% MS slow for
 *       3s, cast range 600/650/700/750, 1000 projectile speed, 7/8/9/10s CD.
 *   W Doppelganger: self dispel + 1s invulnerable/invisible blink up to 575u,
 *       22/18/14/10s CD, 70 mana, 0.1s cast point.
 *   E Phantom Rush: gap-close up to 600/675/750/825u, +800 MS, 20/30/40/50%
 *       evasion and bonus agility; 15/11/7/3s CD.
 *   R Juxtapose: passive 40/45/50% PRD proc to create an illusion (max
 *       6/8/10 illusions, 7s duration, 15% outgoing damage).
 */

#define D2_MOD_PL_SPIRIT_LANCE          1201u
#define D2_MOD_PL_DOPPELGANGER          1202u
#define D2_MOD_PL_PHANTOM_RUSH          1203u
#define D2_MOD_PL_JUXTAPOSE             1204u
#define D2_MOD_PL_JUXTAPOSE_ILLUSION    1205u

DOTA_HD float d2_hero_pl_spirit_lance_damage(int rank) {
    static const float v[4] = { 100.0f, 160.0f, 220.0f, 280.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_pl_spirit_lance_slow_pct(int rank) {
    static const float v[4] = { 14.0f, 21.0f, 28.0f, 35.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r] * 0.01f;
}

DOTA_HD float d2_hero_pl_spirit_lance_range(int rank) {
    static const float v[4] = { 600.0f, 650.0f, 700.0f, 750.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_pl_doppelganger_range(void) { return 575.0f; }
DOTA_HD float d2_hero_pl_doppelganger_phase_duration(void) { return 1.0f; }

DOTA_HD float d2_hero_pl_phantom_rush_distance(int rank) {
    static const float v[4] = { 600.0f, 675.0f, 750.0f, 825.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_pl_phantom_rush_bonus_speed(void) { return 800.0f; }

DOTA_HD float d2_hero_pl_phantom_rush_evasion(int rank) {
    static const float v[4] = { 0.20f, 0.30f, 0.40f, 0.50f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_pl_phantom_rush_agility(int rank) {
    static const float v[4] = { 6.0f, 12.0f, 18.0f, 24.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_pl_juxtapose_proc_chance(int rank) {
    static const float v[3] = { 0.40f, 0.45f, 0.50f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD int d2_hero_pl_juxtapose_max_illusions(int rank) {
    static const int v[3] = { 6, 8, 10 };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD float d2_hero_pl_juxtapose_illusion_outgoing_pct(void) { return 0.15f; }
DOTA_HD float d2_hero_pl_juxtapose_illusion_duration(void) { return 7.0f; }

/* Apply Phantom Rush self buff (+800 MS, AGI, evasion). */
DOTA_HD int d2_hero_pl_phantom_rush_buff(D2EnvState *env, D2HeroExtState *ext,
                                         int caster) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    float agi = d2_hero_pl_phantom_rush_agility(rank);
    D2Modifier m{};
    m.mod_id = D2_MOD_PL_PHANTOM_RUSH;
    m.caster_slot = (int8_t)caster;
    m.flags = 0;
    m.duration = 5.0f;
    m.delta_ms_flat = d2_hero_pl_phantom_rush_bonus_speed();
    m.delta_as = agi;
    m.delta_dmg = agi;
    m.delta_armor = agi / 6.0f;
    m.delta_evasion = d2_hero_pl_phantom_rush_evasion(rank);
    return d2_hc_apply_mod(env, ext, caster, &m);
}

/* Gap-close toward enemy target_idx (if valid) and apply Phantom Rush buff. */
DOTA_HD int d2_hero_pl_phantom_rush(D2EnvState *env, D2HeroExtState *ext,
                                    const D2MapData *map, int caster, int target_idx) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *t = &env->heroes[target_idx];
        if (t->alive && t->max_hp > 0.0f && t->team != h->team) {
            d2_hc_blink_to(env, map, caster, t->x, t->y,
                           d2_hero_pl_phantom_rush_distance(rank));
        }
    }
    d2_hero_pl_phantom_rush_buff(env, ext, caster);
    return 1;
}

/*
 * Juxtapose PRD roll: rolls proc_chance_pct with persistent PRD streak in
 * ext->prd_streak[caster][3]. On proc creates/extends one illusion stack
 * (capped at max_illusions, 7s duration). Returns 1 on proc.
 */
DOTA_HD int d2_hero_pl_juxtapose_proc(D2EnvState *env, D2HeroExtState *ext,
                                      int caster) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 3);
    if (rank <= 0) return 0;
    if (rank > 3) rank = 3;
    float p = d2_hero_pl_juxtapose_proc_chance(rank);
    int hit = d2_prd_roll(p, &ext->prd_streak[caster][3], &env->rng_state);
    if (!hit) return 0;
    D2Modifier ill{};
    ill.mod_id = D2_MOD_PL_JUXTAPOSE_ILLUSION;
    ill.caster_slot = (int8_t)caster;
    ill.flags = 0;
    ill.duration = d2_hero_pl_juxtapose_illusion_duration();
    ill.max_stacks = (uint8_t)d2_hero_pl_juxtapose_max_illusions(rank);
    d2_hc_apply_mod(env, ext, caster, &ill);
    return 1;
}

DOTA_HD int d2_hero_pl_juxtapose_illusion_count(const D2HeroExtState *ext, int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_PL_JUXTAPOSE_ILLUSION) return (int)m->stacks;
    }
    return 0;
}

DOTA_HD int d2_hero_phantom_lancer_cast(D2EnvState *env, D2HeroExtState *ext,
                                        const D2MapData *map, int caster,
                                        int slot, float tx, float ty, int target_idx) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Spirit Lance: targeted magic nuke + MS slow. */
        float cr = d2_hero_pl_spirit_lance_range(rank);
        int target = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
            D2Hero *t = &env->heroes[target_idx];
            if (t->alive && t->max_hp > 0.0f && t->team != h->team) {
                float dx = t->x - h->x, dy = t->y - h->y;
                if (dx * dx + dy * dy <= cr * cr) target = target_idx;
            }
        }
        if (target < 0) {
            float best = cr * cr;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; target = i; }
            }
        }
        if (target < 0) return 0;
        d2_hc_deal_hero_damage(env, ext, caster, target,
                               d2_hero_pl_spirit_lance_damage(rank), D2_DMG_MAGICAL, 0);
        if (env->heroes[target].alive) {
            D2Modifier slow{};
            slow.mod_id = D2_MOD_PL_SPIRIT_LANCE;
            slow.caster_slot = (int8_t)caster;
            slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            slow.duration = 3.0f;
            slow.delta_ms_pct = -d2_hero_pl_spirit_lance_slow_pct(rank);
            d2_hc_apply_mod(env, ext, target, &slow);
        }
        return 1;
    }

    if (slot == 1) {
        /* Doppelganger: self dispel + invulnerable blink. */
        int removed = 0;
        int before_active[D2_MAX_MODS_PER_HERO];
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            before_active[i] = ext->mods[caster].mods[i].active;
        }
        d2_mod_dispel(&ext->mods[caster], 1, 1);
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            if (before_active[i] && !ext->mods[caster].mods[i].active) removed = 1;
        }
        if (removed) {
            int keep_stun = 0, keep_sil = 0, keep_slow = 0;
            for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
                const D2Modifier *m = &ext->mods[caster].mods[i];
                if (!m->active) continue;
                if (m->state_mask & (D2_STATE_STUNNED | D2_STATE_HEXED)) keep_stun = 1;
                if (m->state_mask & D2_STATE_SILENCED) keep_sil = 1;
                if (m->delta_ms_pct < 0.0f) keep_slow = 1;
            }
            if (!keep_stun) h->stun_timer = 0.0f;
            if (!keep_sil) h->silence_timer = 0.0f;
            if (!keep_slow) { h->slow_timer = 0.0f; h->slow_pct = 0.0f; }
        }
        float px = tx, py = ty;
        if (px == 0.0f && py == 0.0f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                target_idx != caster && env->heroes[target_idx].alive) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x + cosf(h->yaw) * d2_hero_pl_doppelganger_range();
                py = h->y + sinf(h->yaw) * d2_hero_pl_doppelganger_range();
            }
        }
        d2_hc_blink_to(env, map, caster, px, py, d2_hero_pl_doppelganger_range());
        D2Modifier phase{};
        phase.mod_id = D2_MOD_PL_DOPPELGANGER;
        phase.caster_slot = (int8_t)caster;
        phase.flags = 0;
        phase.duration = d2_hero_pl_doppelganger_phase_duration();
        phase.state_mask = (uint32_t)(D2_STATE_INVULN | D2_STATE_INVIS);
        d2_hc_apply_mod(env, ext, caster, &phase);
        return 1;
    }

    if (slot == 2) {
        /* Phantom Rush: gap-close + MS/AGI/evasion buff. */
        return d2_hero_pl_phantom_rush(env, ext, map, caster, target_idx);
    }

    /* slot == 3: Juxtapose passive marker + PRD proc on selected attack target. */
    D2Modifier passive{};
    passive.mod_id = D2_MOD_PL_JUXTAPOSE;
    passive.caster_slot = (int8_t)caster;
    passive.flags = 0;
    passive.duration = -1.0f;
    d2_hc_apply_mod(env, ext, caster, &passive);
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
        target_idx != caster && env->heroes[target_idx].alive &&
        env->heroes[target_idx].max_hp > 0.0f &&
        env->heroes[target_idx].team != h->team) {
        d2_hero_pl_juxtapose_proc(env, ext, caster);
    }
    return 1;
}

#endif /* DOTA2_HERO_PHANTOM_LANCER_CUH */
