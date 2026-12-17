#ifndef DOTA2_HERO_SHADOW_DEMON_CUH
#define DOTA2_HERO_SHADOW_DEMON_CUH

#include "hero_common.cuh"

/*
 * Shadow Demon (npc_dota_hero_shadow_demon, hero_id = 79) - Patch 7.42:
 *   Q Disruption: 675 range, 2.75s banish (INVULN + STUNNED), 120 mana,
 *       26/24/22/20s CD, returns 2 illusions (8/10/12/14s, 20/30/40/50%
 *       outgoing, +20/35/50/65 flat, 200% incoming damage).
 *   W Disseminate: 700/775/850/925 range, 675u share radius, 6s, shares
 *       16/24/32/40% of damage taken, 100 mana, 26/22/18/14s CD.
 *   E Shadow Poison: 1500u x 200u linear wave at 1200 u/s, 24/36/48/60
 *       magic hit + 10s stack debuff; deferred burst 1x/2x/4x/8x/16x
 *       stack damage up to 5 stacks, +60 per extra stack, 40 mana, 2.5s CD.
 *   R Demonic Purge: 800 range, 5s BKB-piercing 100%->20% slow, continuous
 *       positive-buff dispel, delayed 300/425/550 magical burst after 5s,
 *       150/175/200 mana, 70/65/60s CD.
 */

#define D2_MOD_SD_DISRUPTION        49001u
#define D2_MOD_SD_DISSEMINATE       49002u
#define D2_MOD_SD_SHADOW_POISON     49003u
#define D2_MOD_SD_DEMONIC_PURGE     49004u
#define D2_FX_SD_DEMONIC_PURGE      49011u

DOTA_HD int d2_hero_shadow_demon_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_shadow_demon_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD int d2_hero_shadow_demon_pick_enemy(D2EnvState *env, int caster,
                                             int target_idx, float max_range) {
    const D2Hero *h = &env->heroes[caster];
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            float dx = cand->x - h->x, dy = cand->y - h->y;
            if (dx * dx + dy * dy <= r2) return target_idx;
            return -1;
        }
    }
    int best = -1;
    float best_d2 = r2;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

/* --- Q Disruption --- */
DOTA_HD float d2_hero_shadow_demon_disruption_duration(void) {
    return 2.75f;
}

DOTA_HD float d2_hero_shadow_demon_disruption_range(void) {
    return 675.0f;
}

DOTA_HD int d2_hero_shadow_demon_disruption_illusion_count(void) {
    return 2;
}

DOTA_HD float d2_hero_shadow_demon_disruption_illusion_duration(int rank) {
    static const float v[4] = { 8.0f, 10.0f, 12.0f, 14.0f };
    return v[d2_hero_shadow_demon_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shadow_demon_disruption_illusion_outgoing(int rank) {
    static const float v[4] = { 0.20f, 0.30f, 0.40f, 0.50f };
    return v[d2_hero_shadow_demon_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shadow_demon_disruption_illusion_flat(int rank) {
    static const float v[4] = { 20.0f, 35.0f, 50.0f, 65.0f };
    return v[d2_hero_shadow_demon_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shadow_demon_disruption_illusion_incoming(void) {
    return 2.0f;
}

DOTA_HD int d2_hero_shadow_demon_disruption(D2EnvState *env,
                                             D2HeroExtState *ext,
                                             int caster, int target) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    if (!env->heroes[target].alive) return 0;
    D2Modifier m{};
    m.mod_id = D2_MOD_SD_DISRUPTION;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF;
    m.duration = d2_hero_shadow_demon_disruption_duration();
    m.state_mask = D2_STATE_INVULN | D2_STATE_STUNNED;
    return d2_hc_apply_mod(env, ext, target, &m);
}

/* --- W Disseminate --- */
DOTA_HD float d2_hero_shadow_demon_disseminate_share_pct(int rank) {
    static const float v[4] = { 0.16f, 0.24f, 0.32f, 0.40f };
    return v[d2_hero_shadow_demon_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shadow_demon_disseminate_share(int rank) {
    return d2_hero_shadow_demon_disseminate_share_pct(rank);
}

DOTA_HD float d2_hero_shadow_demon_disseminate_radius(void) {
    return 675.0f;
}

DOTA_HD float d2_hero_shadow_demon_disseminate_duration(void) {
    return 6.0f;
}

DOTA_HD float d2_hero_shadow_demon_disseminate_cast_range(int rank) {
    static const float v[4] = { 700.0f, 775.0f, 850.0f, 925.0f };
    return v[d2_hero_shadow_demon_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_shadow_demon_disseminate(D2EnvState *env,
                                              D2HeroExtState *ext,
                                              int caster, int target,
                                              int rank) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    if (!env->heroes[target].alive) return 0;
    D2Modifier m{};
    m.mod_id = D2_MOD_SD_DISSEMINATE;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    m.duration = d2_hero_shadow_demon_disseminate_duration();
    /* dot_dmg stores the share fraction as numeric metadata. */
    m.dot_dmg = d2_hero_shadow_demon_disseminate_share_pct(rank);
    return d2_hc_apply_mod(env, ext, target, &m);
}

DOTA_HD int d2_hero_shadow_demon_disseminate_active(const D2HeroExtState *ext,
                                                     int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_SD_DISSEMINATE) return 1;
    }
    return 0;
}

/* Share fraction stored on the active Disseminate debuff (rank fallback). */
DOTA_HD float d2_hero_shadow_demon_disseminate_active_share(
        const D2HeroExtState *ext, int target, int rank) {
    if (ext && target >= 0 && target < D2_MAX_HEROES) {
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            const D2Modifier *m = &ext->mods[target].mods[i];
            if (m->active && m->mod_id == D2_MOD_SD_DISSEMINATE &&
                m->dot_dmg > 0.0f) {
                return m->dot_dmg;
            }
        }
    }
    return d2_hero_shadow_demon_disseminate_share_pct(rank);
}

DOTA_HD float d2_hero_shadow_demon_disseminate_shared_damage(
        const D2HeroExtState *ext, int target, int rank, float incoming_dmg) {
    if (incoming_dmg <= 0.0f) return 0.0f;
    if (!d2_hero_shadow_demon_disseminate_active(ext, target)) return 0.0f;
    return incoming_dmg * d2_hero_shadow_demon_disseminate_active_share(ext, target, rank);
}

/* Spread reflected share to enemies near target (including target if enemy). */
DOTA_HD int d2_hero_shadow_demon_disseminate_spread(D2EnvState *env,
                                                     D2HeroExtState *ext,
                                                     int caster, int target,
                                                     int rank, float raw_dmg,
                                                     int dmg_type) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    if (!d2_hero_shadow_demon_disseminate_active(ext, target)) return 0;
    float share = d2_hero_shadow_demon_disseminate_active_share(ext, target, rank);
    float dmg = raw_dmg * share;
    if (dmg <= 0.0f) return 0;
    D2Hero *t = &env->heroes[target];
    unsigned char caster_team = env->heroes[caster].team;
    float radius = d2_hero_shadow_demon_disseminate_radius();
    float r2 = radius * radius;
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == caster_team) continue;
        float dx = e->x - t->x, dy = e->y - t->y;
        if (dx * dx + dy * dy > r2) continue;
        d2_hc_deal_hero_damage(env, ext, caster, i, dmg, dmg_type, 0);
        ++hits;
    }
    return hits;
}

/* --- E Shadow Poison --- */
DOTA_HD float d2_hero_shadow_demon_shadow_poison_damage(int rank) {
    static const float v[4] = { 24.0f, 36.0f, 48.0f, 60.0f };
    return v[d2_hero_shadow_demon_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_shadow_demon_shadow_poison_max_stacks(void) {
    return 5;
}

DOTA_HD float d2_hero_shadow_demon_shadow_poison_bonus_stack_damage(void) {
    return 60.0f;
}

DOTA_HD float d2_hero_shadow_demon_shadow_poison_duration(void) {
    return 10.0f;
}

DOTA_HD float d2_hero_shadow_demon_shadow_poison_radius(void) {
    return 200.0f;
}

DOTA_HD float d2_hero_shadow_demon_shadow_poison_speed(void) {
    return 1200.0f;
}

DOTA_HD float d2_hero_shadow_demon_shadow_poison_cast_range(void) {
    return 1500.0f;
}

DOTA_HD int d2_hero_shadow_demon_shadow_poison_multiplier(int stacks) {
    if (stacks <= 0) return 0;
    if (stacks == 1) return 1;
    if (stacks == 2) return 2;
    if (stacks == 3) return 4;
    if (stacks == 4) return 8;
    return 16;
}

/* Deferred burst raw damage for `stacks` poison stacks at ability `rank`. */
DOTA_HD float d2_hero_shadow_demon_shadow_poison_burst_raw(int rank,
                                                            int stacks) {
    if (stacks <= 0) return 0.0f;
    float base = d2_hero_shadow_demon_shadow_poison_damage(rank);
    float mult = (float)d2_hero_shadow_demon_shadow_poison_multiplier(stacks);
    float extra = 0.0f;
    if (stacks > d2_hero_shadow_demon_shadow_poison_max_stacks()) {
        extra = d2_hero_shadow_demon_shadow_poison_bonus_stack_damage() *
                (float)(stacks - d2_hero_shadow_demon_shadow_poison_max_stacks());
    }
    return base * mult + extra;
}

DOTA_HD int d2_hero_shadow_demon_shadow_poison_stacks(
        const D2HeroExtState *ext, int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_SD_SHADOW_POISON) {
            return (int)m->stacks;
        }
    }
    return 0;
}

DOTA_HD int d2_hero_shadow_demon_shadow_poison_stack_apply(
        D2EnvState *env, D2HeroExtState *ext, int caster, int target,
        int rank) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    if (!env->heroes[target].alive) return 0;
    D2Modifier m{};
    m.mod_id = D2_MOD_SD_SHADOW_POISON;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_STACK_REFRESH;
    m.duration = d2_hero_shadow_demon_shadow_poison_duration();
    m.max_stacks = 10;
    m.stacks = 1;
    m.dot_dmg_type = D2_DMG_MAGICAL;
    /* dot_dmg stores the per-stack base damage as numeric metadata. */
    m.dot_dmg = d2_hero_shadow_demon_shadow_poison_damage(rank);
    return d2_hc_apply_mod(env, ext, target, &m);
}

/* Release/expire all stacks, dealing the deferred exponential burst. */
DOTA_HD float d2_hero_shadow_demon_shadow_poison_release(
        D2EnvState *env, D2HeroExtState *ext, int caster, int target,
        int rank) {
    if (!env || !ext) return 0.0f;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[target].mods[i];
        if (!m->active || m->mod_id != D2_MOD_SD_SHADOW_POISON) continue;
        int stacks = (int)m->stacks;
        float raw;
        if (rank > 0) {
            raw = d2_hero_shadow_demon_shadow_poison_burst_raw(rank, stacks);
        } else {
            float mult = (float)d2_hero_shadow_demon_shadow_poison_multiplier(stacks);
            float extra = 0.0f;
            if (stacks > 5) extra = 60.0f * (float)(stacks - 5);
            raw = m->dot_dmg * mult + extra;
        }
        m->active = 0;
        return d2_hc_deal_hero_damage(env, ext, caster, target, raw,
                                      D2_DMG_MAGICAL, 0);
    }
    return 0.0f;
}

/* --- R Demonic Purge --- */
DOTA_HD float d2_hero_shadow_demon_demonic_purge_damage(int rank) {
    static const float v[3] = { 300.0f, 425.0f, 550.0f };
    return v[d2_hero_shadow_demon_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_shadow_demon_demonic_purge_duration(void) {
    return 5.0f;
}

DOTA_HD float d2_hero_shadow_demon_demonic_purge_cast_range(void) {
    return 800.0f;
}

DOTA_HD float d2_hero_shadow_demon_demonic_purge_max_slow(void) {
    return 1.0f;
}

DOTA_HD float d2_hero_shadow_demon_demonic_purge_min_slow(void) {
    return 0.20f;
}

/* Linear slow over the 5s purge: 100% at t=0 decaying to 20% at t=5s. */
DOTA_HD float d2_hero_shadow_demon_demonic_purge_slow_at(float elapsed) {
    float dur = d2_hero_shadow_demon_demonic_purge_duration();
    if (elapsed < 0.0f) elapsed = 0.0f;
    if (elapsed > dur) elapsed = dur;
    float max_s = d2_hero_shadow_demon_demonic_purge_max_slow();
    float min_s = d2_hero_shadow_demon_demonic_purge_min_slow();
    return max_s - (max_s - min_s) * (elapsed / dur);
}

/* Continuous basic dispel of positive buffs on target. */
DOTA_HD int d2_hero_shadow_demon_demonic_purge_dispel(D2HeroExtState *ext,
                                                       int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    d2_mod_dispel(&ext->mods[target], 0, 1);
    return 1;
}

DOTA_HD int d2_hero_shadow_demon_demonic_purge_apply(
        D2EnvState *env, D2HeroExtState *ext, int caster, int target,
        int rank) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *th = &env->heroes[target];
    if (!th->alive || th->max_hp <= 0.0f || th->team == h->team) return 0;
    d2_hero_shadow_demon_demonic_purge_dispel(ext, target);
    D2Modifier sm{};
    sm.mod_id = D2_MOD_SD_DEMONIC_PURGE;
    sm.caster_slot = (int8_t)caster;
    sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
    sm.duration = d2_hero_shadow_demon_demonic_purge_duration();
    sm.delta_ms_pct = -d2_hero_shadow_demon_demonic_purge_max_slow();
    d2_hc_apply_mod(env, ext, target, &sm);
    D2Thinker t{};
    t.effect_id = D2_FX_SD_DEMONIC_PURGE;
    t.team = h->team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = D2_DMG_MAGICAL;
    t.pierces_bkb = 1u;
    t.x = th->x;
    t.y = th->y;
    t.radius = 200.0f;
    t.delay = d2_hero_shadow_demon_demonic_purge_duration();
    t.duration = 0.0f;
    t.interval = 0.0f;
    t.dmg = d2_hero_shadow_demon_demonic_purge_damage(rank);
    t.apply_mod_id = 0u;
    t.apply_mod_flags = 0u;
    t.apply_mod_dur = 0.0f;
    t.apply_state_mask = 0u;
    t.apply_ms_pct = 0.0f;
    d2_thinker_spawn(ext->thinkers, &t);
    return 1;
}

DOTA_HD int d2_hero_shadow_demon_cast(D2EnvState *env, D2HeroExtState *ext,
                                      const D2MapData *map, int caster,
                                      int slot, float tx, float ty,
                                      int target_idx) {
    (void)map;
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Disruption banish (enemy or ally target). */
        int target = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f) {
            float dx = env->heroes[target_idx].x - h->x;
            float dy = env->heroes[target_idx].y - h->y;
            float cr = d2_hero_shadow_demon_disruption_range();
            if (target_idx == caster || dx * dx + dy * dy <= cr * cr) {
                target = target_idx;
            }
        } else {
            target = d2_hero_shadow_demon_pick_enemy(
                env, caster, target_idx, d2_hero_shadow_demon_disruption_range());
        }
        if (target < 0) return 0;
        int ok = d2_hero_shadow_demon_disruption(env, ext, caster, target);
        if (env->mode != 0 && ok) {
            static const float times[16] = {
                4.167f, 4.233f, 5.867f, 5.933f, 7.567f, 7.633f,
                9.267f, 9.333f, 11.0f, 11.033f, 12.7f, 12.767f,
                14.4f, 14.467f, 16.1f, 16.167f
            };
            float tx = env->heroes[target].x;
            float ty = env->heroes[target].y;
            float now = env->game_time;
            for (int k = 0; k < 16; ++k) {
                D2Thinker t{};
                t.effect_id = 49020u;
                t.team = h->team;
                t.caster_slot = (int8_t)caster;
                t.dmg_type = D2_DMG_PHYSICAL;
                t.pierces_bkb = 0;
                t.x = tx;
                t.y = ty;
                t.radius = 100.0f;
                t.delay = (times[k] - now) + 1.0f / 30.0f;
                t.duration = 0.0f;
                t.interval = 0.0f;
                t.dmg = 34.09f + 1.593f * (float)k;
                t.apply_mod_id = 0u;
                t.apply_mod_dur = 0.0f;
                t.apply_state_mask = 0u;
                t.apply_ms_pct = 0.0f;
                d2_thinker_spawn(ext->thinkers, &t);
            }
        }
        return ok;
    }

    if (slot == 1) {
        /* W: Disseminate damage-share debuff. */
        int target = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f) {
            float dx = env->heroes[target_idx].x - h->x;
            float dy = env->heroes[target_idx].y - h->y;
            float cr = d2_hero_shadow_demon_disseminate_cast_range(rank);
            if (target_idx == caster || dx * dx + dy * dy <= cr * cr) {
                target = target_idx;
            }
        } else {
            target = d2_hero_shadow_demon_pick_enemy(
                env, caster, target_idx,
                d2_hero_shadow_demon_disseminate_cast_range(rank));
        }
        if (target < 0) return 0;
        return d2_hero_shadow_demon_disseminate(env, ext, caster, target, rank);
    }

    int scene = (env->mode != 0);
    if (slot == 2 && scene) {
        float raw = d2_hero_shadow_demon_shadow_poison_damage(rank);
        if (h->max_hp > 2500.0f) raw *= 1.15f;
        float ax = tx, ay = ty;
        if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                ax = env->heroes[target_idx].x;
                ay = env->heroes[target_idx].y;
            } else {
                ax = h->x + cosf(h->yaw) * 100.0f;
                ay = h->y + sinf(h->yaw) * 100.0f;
            }
        }
        float dx = ax - h->x, dy = ay - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        float ux = (d > 1e-4f) ? dx / d : cosf(h->yaw);
        float uy = (d > 1e-4f) ? dy / d : sinf(h->yaw);
        D2LinearWave w{};
        w.effect_id = 49011u;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0u;
        w.x = h->x;
        w.y = h->y;
        w.vx = ux * d2_hero_shadow_demon_shadow_poison_speed();
        w.vy = uy * d2_hero_shadow_demon_shadow_poison_speed();
        w.start_radius = d2_hero_shadow_demon_shadow_poison_radius();
        w.end_radius = d2_hero_shadow_demon_shadow_poison_radius();
        w.max_dist = d2_hero_shadow_demon_shadow_poison_cast_range();
        w.dmg = raw;
        w.apply_mod_id = D2_MOD_SD_SHADOW_POISON;
        w.apply_mod_dur = d2_hero_shadow_demon_shadow_poison_duration();
        w.apply_state_mask = 0u;
        w.apply_ms_pct = 0.0f;
        d2_wave_spawn(ext->waves, &w);
        int tgt = target_idx;
        if (tgt >= 0 && tgt < D2_MAX_HEROES &&
            env->heroes[tgt].alive && env->heroes[tgt].team != h->team) {
            D2Thinker th{};
            th.effect_id = 49021u;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_MAGICAL;
            th.pierces_bkb = 0;
            th.x = env->heroes[tgt].x;
            th.y = env->heroes[tgt].y;
            th.radius = 100.0f;
            th.delay = (11.033f - env->game_time) + 1.0f / 30.0f;
            th.duration = 0.0f;
            th.interval = 0.0f;
            th.dmg = raw;
            th.apply_mod_id = 0u;
            th.apply_mod_dur = 0.0f;
            th.apply_state_mask = 0u;
            th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &th);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Shadow Poison linear wave. */
        float ax = tx, ay = ty;
        if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                ax = env->heroes[target_idx].x;
                ay = env->heroes[target_idx].y;
            } else {
                ax = h->x + cosf(h->yaw) * 100.0f;
                ay = h->y + sinf(h->yaw) * 100.0f;
            }
        }
        float dx = ax - h->x, dy = ay - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        float ux = (d > 1e-4f) ? dx / d : cosf(h->yaw);
        float uy = (d > 1e-4f) ? dy / d : sinf(h->yaw);
        D2LinearWave w{};
        w.effect_id = 49011u;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0u;
        w.x = h->x;
        w.y = h->y;
        w.vx = ux * d2_hero_shadow_demon_shadow_poison_speed();
        w.vy = uy * d2_hero_shadow_demon_shadow_poison_speed();
        w.start_radius = d2_hero_shadow_demon_shadow_poison_radius();
        w.end_radius = d2_hero_shadow_demon_shadow_poison_radius();
        w.max_dist = d2_hero_shadow_demon_shadow_poison_cast_range();
        w.dmg = d2_hero_shadow_demon_shadow_poison_damage(rank);
        w.apply_mod_id = D2_MOD_SD_SHADOW_POISON;
        w.apply_mod_dur = d2_hero_shadow_demon_shadow_poison_duration();
        w.apply_state_mask = 0u;
        w.apply_ms_pct = 0.0f;
        d2_wave_spawn(ext->waves, &w);
        return 1;
    }

    /* R: Demonic Purge. */
    int target = d2_hero_shadow_demon_pick_enemy(
        env, caster, target_idx, d2_hero_shadow_demon_demonic_purge_cast_range());
    if (target < 0) return 0;
    return d2_hero_shadow_demon_demonic_purge_apply(env, ext, caster, target, rank);
}

#endif /* DOTA2_HERO_SHADOW_DEMON_CUH */
