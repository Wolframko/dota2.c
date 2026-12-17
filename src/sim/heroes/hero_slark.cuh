#ifndef DOTA2_HERO_SLARK_CUH
#define DOTA2_HERO_SLARK_CUH

#include "hero_common.cuh"

/*
 * Slark (npc_dota_hero_slark, hero_id = 93) — Patch 7.42 numeric kit:
 *   Q Dark Pact: 1.5s delay, then 10 pulses over 1s every 0.1s (325 radius)
 *       for 75/150/225/300 total magic damage (7.5/15/22.5/30 per pulse),
 *       self-damage 30% of pulse damage, strong self-dispel each pulse,
 *       6/7/8/9s CD, 65 mana, 0.001s cast point.
 *   W Pounce: leap up to 700u (933.33 u/s), 120 radius latch, leash/root for
 *       2.5/2.75/3/3.25s and steal 1/2/3/4 Essence Shift stacks,
 *       24/20/16/12s CD, 75 mana.
 *   E Essence Shift: passive steal 1 of each attribute per stack, granting
 *       3 Agility per stack for 12.5s, 300 steal radius.
 *   R Shadow Dance: 4/4.25/4.5s invisible, +20/30/40% MS and 60/90/120 HP/s
 *       regen, 50/40/30s CD, 100 mana.
 */

#define D2_MOD_SLARK_DARK_PACT          9301u
#define D2_MOD_SLARK_POUNCE_LEASH       9302u
#define D2_MOD_SLARK_ESSENCE_SHIFT      9303u
#define D2_MOD_SLARK_ESSENCE_SHIFT_BUFF 9304u
#define D2_MOD_SLARK_ESSENCE_SHIFT_DEB  9305u
#define D2_MOD_SLARK_SHADOW_DANCE       9306u
#define D2_FX_SLARK_DARK_PACT           9310u

DOTA_HD float d2_hero_slark_dark_pact_total_damage(int rank) {
    static const float v[4] = { 75.0f, 150.0f, 225.0f, 300.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_slark_dark_pact_pulse_damage(int rank) {
    return d2_hero_slark_dark_pact_total_damage(rank) / 10.0f;
}

DOTA_HD float d2_hero_slark_dark_pact_self_pct(void) { return 0.30f; }
DOTA_HD float d2_hero_slark_dark_pact_delay(void) { return 1.5f; }
DOTA_HD float d2_hero_slark_dark_pact_radius(void) { return 325.0f; }

DOTA_HD float d2_hero_slark_pounce_leash_duration(int rank) {
    static const float v[4] = { 2.5f, 2.75f, 3.0f, 3.25f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD int d2_hero_slark_pounce_essence_stacks(int rank) {
    static const int v[4] = { 1, 2, 3, 4 };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_slark_essence_shift_agi_gain(void) { return 3.0f; }
DOTA_HD float d2_hero_slark_essence_shift_stat_loss(void) { return 1.0f; }
DOTA_HD float d2_hero_slark_essence_shift_duration(void) { return 12.5f; }
DOTA_HD float d2_hero_slark_essence_shift_radius(void) { return 300.0f; }

DOTA_HD float d2_hero_slark_shadow_dance_duration(int rank) {
    static const float v[3] = { 4.0f, 4.25f, 4.5f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD float d2_hero_slark_shadow_dance_ms(int rank) {
    static const float v[3] = { 20.0f, 30.0f, 40.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r] * 0.01f;
}

DOTA_HD float d2_hero_slark_shadow_dance_regen(int rank) {
    static const float v[3] = { 60.0f, 90.0f, 120.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

/*
 * Essence Shift: steal `stacks` stacks from enemy `target` to `caster`.
 * Caster gains +3 Agility per stack (+3 AS, +3 damage, +0.5 armor);
 * target loses 1 of each attribute per stack (+armor/AS/damage loss).
 * Returns the number of stacks transferred.
 */
DOTA_HD int d2_hero_slark_essence_shift_steal(D2EnvState *env, D2HeroExtState *ext,
                                              int caster, int target, int stacks) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES || target == caster) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) return 0;
    if (stacks <= 0) return 0;
    float dur = d2_hero_slark_essence_shift_duration();
    float agi = d2_hero_slark_essence_shift_agi_gain();
    float loss = d2_hero_slark_essence_shift_stat_loss();
    for (int s = 0; s < stacks; ++s) {
        D2Modifier buff{};
        buff.mod_id = D2_MOD_SLARK_ESSENCE_SHIFT_BUFF;
        buff.caster_slot = (int8_t)caster;
        buff.flags = 0;
        buff.duration = dur;
        buff.max_stacks = 255;
        buff.delta_armor = agi / 6.0f;
        buff.delta_as = agi;
        buff.delta_dmg = agi;
        d2_hc_apply_mod(env, ext, caster, &buff);

        D2Modifier deb{};
        deb.mod_id = D2_MOD_SLARK_ESSENCE_SHIFT_DEB;
        deb.caster_slot = (int8_t)caster;
        deb.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        deb.duration = dur;
        deb.max_stacks = 255;
        deb.delta_armor = -(loss / 6.0f);
        deb.delta_as = -loss;
        deb.delta_dmg = -loss;
        d2_hc_apply_mod(env, ext, target, &deb);
    }
    return stacks;
}

/* Get current Essence Shift stack count on hero `hero`. */
DOTA_HD int d2_hero_slark_essence_shift_stacks(const D2HeroExtState *ext, int hero) {
    if (!ext || hero < 0 || hero >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && (m->mod_id == D2_MOD_SLARK_ESSENCE_SHIFT_BUFF ||
                          m->mod_id == D2_MOD_SLARK_ESSENCE_SHIFT_DEB)) {
            return (int)m->stacks;
        }
    }
    return 0;
}

/* Strong self-dispel delivered by Dark Pact; clears pending marker. */
DOTA_HD int d2_hero_slark_dark_pact_resolve(D2EnvState *env, D2HeroExtState *ext,
                                            int caster) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_SLARK_DARK_PACT) {
            m->active = 0;
        }
    }
    d2_mod_dispel(&ext->mods[caster], 1, 1);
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
    return 1;
}

/* One Dark Pact self-damage pulse (30% of pulse damage, non-lethal). */
DOTA_HD float d2_hero_slark_dark_pact_self_tick(D2EnvState *env, D2HeroExtState *ext,
                                                int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 0);
    if (rank <= 0) return 0.0f;
    float raw = d2_hero_slark_dark_pact_pulse_damage(rank)
              * d2_hero_slark_dark_pact_self_pct();
    if (raw <= 0.0f) return 0.0f;
    D2ModAggStats agg = ext ? d2_mod_aggregate(&ext->mods[caster]) : D2ModAggStats{};
    float mr = 1.0f - (1.0f - h->magic_resist) * (1.0f - agg.mr);
    int bkb = (h->bkb_timer > 0.0f) || ((agg.state_mask & D2_STATE_BKB) != 0);
    float dealt = d2_hc_mitigate_damage(raw, D2_DMG_MAGICAL, h->armor + agg.armor,
                                        mr, bkb, 0);
    if (dealt > h->hp - 1.0f) dealt = (h->hp > 1.0f) ? (h->hp - 1.0f) : 0.0f;
    h->hp -= dealt;
    return dealt;
}

DOTA_HD int d2_hero_slark_cast(D2EnvState *env, D2HeroExtState *ext,
                               const D2MapData *map, int caster,
                               int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Dark Pact: delayed AoE magic pulses + pending self-dispel marker. */
        if (ext) {
            D2Modifier pending{};
            pending.mod_id = D2_MOD_SLARK_DARK_PACT;
            pending.caster_slot = (int8_t)caster;
            pending.flags = 0;
            pending.duration = d2_hero_slark_dark_pact_delay();
            d2_hc_apply_mod(env, ext, caster, &pending);

            float pulse = d2_hero_slark_dark_pact_pulse_damage(rank);
            float delay = d2_hero_slark_dark_pact_delay() + D2_DT;

            D2Thinker t{};
            t.effect_id = D2_FX_SLARK_DARK_PACT;
            t.team = h->team;
            t.caster_slot = (int8_t)caster;
            t.dmg_type = D2_DMG_MAGICAL;
            t.pierces_bkb = 0;
            t.x = h->x;
            t.y = h->y;
            t.radius = d2_hero_slark_dark_pact_radius();
            t.delay = delay;
            t.duration = 1.0f;
            t.interval = 0.1f;
            t.dmg = pulse;
            t.apply_mod_id = 0u;
            t.apply_mod_dur = 0.0f;
            t.apply_state_mask = 0u;
            t.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &t);

            D2Thinker self{};
            self.effect_id = D2_FX_SLARK_DARK_PACT;
            self.team = (uint8_t)(1 - (int)h->team);
            self.caster_slot = (int8_t)caster;
            self.dmg_type = D2_DMG_MAGICAL;
            self.pierces_bkb = 0;
            self.x = h->x;
            self.y = h->y;
            self.radius = 5.0f;
            self.delay = delay;
            self.duration = 1.0f;
            self.interval = 0.1f;
            self.dmg = pulse * d2_hero_slark_dark_pact_self_pct();
            self.apply_mod_id = 0u;
            self.apply_mod_dur = 0.0f;
            self.apply_state_mask = 0u;
            self.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &self);
        }
        return 1;
    }

    if (slot == 1) {
        /* Pounce: leap forward, latch first enemy hit, leash + Essence Shift. */
        float ux = cosf(h->yaw), uy = sinf(h->yaw);
        float travel = 700.0f;
        if (tx != 0.0f || ty != 0.0f) {
            float dx = tx - h->x, dy = ty - h->y;
            float d = sqrtf(dx * dx + dy * dy);
            if (d > 1e-4f) { ux = dx / d; uy = dy / d; }
            if (d < travel) travel = d;
            if (travel < 1.0f) travel = 1.0f;
        } else if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                   target_idx != caster && env->heroes[target_idx].alive &&
                   env->heroes[target_idx].team != h->team) {
            D2Hero *tt = &env->heroes[target_idx];
            float dx = tt->x - h->x, dy = tt->y - h->y;
            float d = sqrtf(dx * dx + dy * dy);
            if (d > 1e-4f) { ux = dx / d; uy = dy / d; }
            if (d < travel) travel = d;
            if (travel < 1.0f) travel = 1.0f;
        }
        const float pounce_radius = 120.0f;
        float x0 = h->x, y0 = h->y;
        int latch = -1;
        float best_proj = 1e30f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (i == caster) continue;
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float rx = e->x - x0, ry = e->y - y0;
            float proj = rx * ux + ry * uy;
            if (proj < 0.0f || proj > travel + pounce_radius) continue;
            float perp = fabsf(-rx * uy + ry * ux);
            if (perp > pounce_radius) continue;
            if (proj < best_proj) {
                best_proj = proj;
                latch = i;
            }
        }
        float land_x = x0 + ux * travel;
        float land_y = y0 + uy * travel;
        if (latch >= 0) {
            land_x = env->heroes[latch].x;
            land_y = env->heroes[latch].y;
        }
        d2_hc_blink_to(env, map, caster, land_x, land_y, 700.0f);
        if (latch >= 0 && ext) {
            D2Modifier leash{};
            leash.mod_id = D2_MOD_SLARK_POUNCE_LEASH;
            leash.caster_slot = (int8_t)caster;
            leash.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            leash.duration = d2_hero_slark_pounce_leash_duration(rank);
            leash.state_mask = D2_STATE_ROOTED;
            d2_hc_apply_mod(env, ext, latch, &leash);
            d2_hero_slark_essence_shift_steal(env, ext, caster, latch,
                                              d2_hero_slark_pounce_essence_stacks(rank));
        }
        return 1;
    }

    if (slot == 2) {
        /* Essence Shift passive + one attack steal helper when targeted. */
        if (!ext) return 1;
        D2Modifier passive{};
        passive.mod_id = D2_MOD_SLARK_ESSENCE_SHIFT;
        passive.caster_slot = (int8_t)caster;
        passive.flags = 0;
        passive.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &passive);
        int target = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster && env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team != h->team) {
            target = target_idx;
        } else {
            float best = d2_hero_slark_essence_shift_radius();
            float best_d2 = best * best;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best_d2) { best_d2 = d2; target = i; }
            }
        }
        if (target >= 0) {
            d2_hero_slark_essence_shift_steal(env, ext, caster, target, 1);
        }
        return 1;
    }

    /* slot == 3: Shadow Dance — invisibility + MS + HP regen. */
    D2Modifier m{};
    m.mod_id = D2_MOD_SLARK_SHADOW_DANCE;
    m.caster_slot = (int8_t)caster;
    m.flags = 0;
    m.duration = d2_hero_slark_shadow_dance_duration(rank);
    m.tick_interval = 1.0f;
    m.dot_dmg = -d2_hero_slark_shadow_dance_regen(rank);
    m.dot_dmg_type = D2_DMG_PURE;
    m.delta_ms_pct = d2_hero_slark_shadow_dance_ms(rank);
    m.state_mask = D2_STATE_INVIS;
    d2_hc_apply_mod(env, ext, caster, &m);
    return 1;
}

#endif /* DOTA2_HERO_SLARK_CUH */
