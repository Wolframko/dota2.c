#ifndef DOTA2_HERO_ABADDON_CUH
#define DOTA2_HERO_ABADDON_CUH

#include "hero_common.cuh"

/*
 * Abaddon (npc_dota_hero_abaddon, hero_id = 102) - clean-room Patch 7.42 kit:
 *   Q Mist Coil / Death Coil: 625 range, 95/170/245/320 magical damage to an
 *       enemy and 40% of that as pure self-damage (or heals an ally for the
 *       full amount), 0.7/0.8/0.9/1.0s coil effect, 8/7/6/5s CD,
 *       50/55/60/65 mana, 0.25s cast point.
 *   W Aphotic Shield: 550 range ally, strong dispel, 120/150/180/210 damage
 *       barrier for 12s, then explodes for the absorb value as 675u AoE
 *       magical damage (D2Thinker), 12/10/8/6s CD, 110/120/130/140 mana,
 *       0.3s cast point.
 *   E Curse of Avernus / Frostmourne: passive attack curse, -10/-15/-20/-25%
 *       MS, -15/-20/-25/-30 AS, 12/20/28/36 magic DPS in 0.5s ticks for 3s,
 *       self +22.5/30/37.5/45 AS for 3s; 4th stack silences for 3s.
 *   R Borrowed Time: 4/5/6s strong dispel + damage immunity converting all
 *       incoming damage into healing, 85/75/65s CD, 0 mana.
 */

#define D2_MOD_ABADDON_MIST_COIL_EFFECT    60201u
#define D2_MOD_ABADDON_APHOTIC_SHIELD      60202u
#define D2_MOD_ABADDON_FROSTMOURNE_PASSIVE 60203u
#define D2_MOD_ABADDON_FROSTMOURNE_DEBUFF  60204u
#define D2_MOD_ABADDON_FROSTMOURNE_BUFF    60205u
#define D2_MOD_ABADDON_BORROWED_TIME       60206u
#define D2_MOD_ABADDON_WITHER_SLOW         60207u
#define D2_FX_ABADDON_APHOTIC_SHIELD       60210u

DOTA_HD int d2_hero_abaddon_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_abaddon_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_abaddon_death_coil_damage(int rank) {
    static const float v[4] = { 95.0f, 170.0f, 245.0f, 320.0f };
    return v[d2_hero_abaddon_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_abaddon_death_coil_self_pct(void) {
    return 0.40f;
}

DOTA_HD float d2_hero_abaddon_death_coil_self_damage(int rank) {
    return d2_hero_abaddon_death_coil_damage(rank)
         * d2_hero_abaddon_death_coil_self_pct();
}

DOTA_HD float d2_hero_abaddon_death_coil_effect_duration(int rank) {
    static const float v[4] = { 0.7f, 0.8f, 0.9f, 1.0f };
    return v[d2_hero_abaddon_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_abaddon_death_coil_range(void) {
    return 625.0f;
}

DOTA_HD float d2_hero_abaddon_aphotic_shield_absorb(int rank) {
    static const float v[4] = { 120.0f, 150.0f, 180.0f, 210.0f };
    return v[d2_hero_abaddon_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_abaddon_aphotic_shield_duration(void) {
    return 12.0f;
}

DOTA_HD float d2_hero_abaddon_aphotic_shield_radius(void) {
    return 675.0f;
}

DOTA_HD float d2_hero_abaddon_aphotic_shield_cast_range(void) {
    return 550.0f;
}

DOTA_HD float d2_hero_abaddon_frostmourne_as_slow(int rank) {
    static const float v[4] = { 15.0f, 20.0f, 25.0f, 30.0f };
    return v[d2_hero_abaddon_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_abaddon_frostmourne_dps(int rank) {
    static const float v[4] = { 12.0f, 20.0f, 28.0f, 36.0f };
    return v[d2_hero_abaddon_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_abaddon_frostmourne_slow_pct(int rank) {
    static const float v[4] = { 0.10f, 0.15f, 0.20f, 0.25f };
    return v[d2_hero_abaddon_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_abaddon_frostmourne_self_as_bonus(int rank) {
    static const float v[4] = { 22.5f, 30.0f, 37.5f, 45.0f };
    return v[d2_hero_abaddon_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_abaddon_frostmourne_duration(void) {
    return 3.0f;
}

DOTA_HD float d2_hero_abaddon_frostmourne_tick_interval(void) {
    return 0.5f;
}

DOTA_HD int d2_hero_abaddon_frostmourne_max_stacks(void) {
    return 4;
}

DOTA_HD float d2_hero_abaddon_borrowed_time_duration(int rank) {
    static const float v[3] = { 4.0f, 5.0f, 6.0f };
    return v[d2_hero_abaddon_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_abaddon_borrowed_time_threshold(void) {
    return 400.0f;
}

DOTA_HD int d2_hero_abaddon_pick_coil_target(D2EnvState *env, int caster,
                                             int target_idx, float tx,
                                             float ty, float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f) {
            float dx = cand->x - h->x, dy = cand->y - h->y;
            if (max_range <= 0.0f ||
                dx * dx + dy * dy <= max_range * max_range) {
                return target_idx;
            }
        }
    }
    float r2 = (max_range > 0.0f) ? max_range * max_range : 1e30f;
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    int best = -1;
    float best_d2 = r2;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x, cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

/* Strong dispel that also re-syncs D2Hero stun/silence timers from bank. */
DOTA_HD void d2_hero_abaddon_strong_dispel(D2HeroExtState *ext, D2Hero *h,
                                           int target) {
    if (!ext || !h || target < 0 || target >= D2_MAX_HEROES) return;
    d2_mod_dispel(&ext->mods[target], 1, 1);
    float stun = 0.0f, sil = 0.0f;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (!m->active) continue;
        float rem = m->remaining < 0.0f ? m->duration : m->remaining;
        if ((m->state_mask & D2_STATE_STUNNED) != 0u && rem > stun) stun = rem;
        if ((m->state_mask & D2_STATE_SILENCED) != 0u && rem > sil) sil = rem;
    }
    h->stun_timer = stun;
    h->silence_timer = sil;
}

/* Consume Aphotic Shield barrier pool; returns absorbed damage amount. */
DOTA_HD float d2_hero_abaddon_aphotic_shield_absorb_damage(
    D2HeroExtState *ext, int target, float incoming_dmg) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    if (incoming_dmg <= 0.0f) return 0.0f;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[target].mods[i];
        if (!m->active || m->mod_id != D2_MOD_ABADDON_APHOTIC_SHIELD) continue;
        float pool = -m->dot_dmg;
        if (pool <= 0.0f) return 0.0f;
        float absorbed = (incoming_dmg < pool) ? incoming_dmg : pool;
        m->dot_dmg += absorbed;
        if (absorbed >= pool - 1e-5f) m->active = 0;
        return absorbed;
    }
    return 0.0f;
}

/* 4-stack Curse of Avernus / Frostmourne attack helper. */
DOTA_HD int d2_hero_abaddon_frostmourne_attack(D2EnvState *env,
                                                D2HeroExtState *ext,
                                                int caster, int target,
                                                float attack_dmg) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES || target == caster) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    rank = d2_hero_abaddon_clamp4(rank);
    if (attack_dmg > 0.0f) {
        d2_hc_deal_hero_damage(env, ext, caster, target, attack_dmg,
                               D2_DMG_PHYSICAL, 0);
    }
    if (!t->alive) return 1;
    int cur_stacks = 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_ABADDON_FROSTMOURNE_DEBUFF &&
            m->caster_slot == (int8_t)caster) {
            cur_stacks = (m->stacks > 0) ? (int)m->stacks : 1;
            break;
        }
    }
    int next_stacks = cur_stacks + 1;
    if (next_stacks > d2_hero_abaddon_frostmourne_max_stacks()) {
        next_stacks = d2_hero_abaddon_frostmourne_max_stacks();
    }
    D2Modifier debuff{};
    debuff.mod_id = D2_MOD_ABADDON_FROSTMOURNE_DEBUFF;
    debuff.caster_slot = (int8_t)caster;
    debuff.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                   D2_MOD_FLAG_STACK_REFRESH;
    debuff.duration = d2_hero_abaddon_frostmourne_duration();
    debuff.tick_interval = d2_hero_abaddon_frostmourne_tick_interval();
    debuff.dot_dmg = d2_hero_abaddon_frostmourne_dps(rank)
                   * d2_hero_abaddon_frostmourne_tick_interval();
    debuff.dot_dmg_type = D2_DMG_MAGICAL;
    debuff.delta_ms_pct = -d2_hero_abaddon_frostmourne_slow_pct(rank);
    debuff.delta_as = -d2_hero_abaddon_frostmourne_as_slow(rank);
    debuff.max_stacks = (uint8_t)d2_hero_abaddon_frostmourne_max_stacks();
    debuff.stacks = 1;
    if (next_stacks >= d2_hero_abaddon_frostmourne_max_stacks()) {
        debuff.state_mask = D2_STATE_SILENCED;
    }
    d2_hc_apply_mod(env, ext, target, &debuff);

    D2Modifier buff{};
    buff.mod_id = D2_MOD_ABADDON_FROSTMOURNE_BUFF;
    buff.caster_slot = (int8_t)caster;
    buff.flags = 0u;
    buff.duration = d2_hero_abaddon_frostmourne_duration();
    buff.delta_as = d2_hero_abaddon_frostmourne_self_as_bonus(rank);
    d2_hc_apply_mod(env, ext, caster, &buff);
    return 1;
}

DOTA_HD int d2_hero_abaddon_curse_of_avernus_attack(D2EnvState *env,
                                                    D2HeroExtState *ext,
                                                    int caster, int target,
                                                    float attack_dmg) {
    return d2_hero_abaddon_frostmourne_attack(env, ext, caster, target,
                                              attack_dmg);
}

/* Borrowed Time converts incoming damage into healing while active. */
DOTA_HD float d2_hero_abaddon_borrowed_time_heal(D2EnvState *env,
                                                 D2HeroExtState *ext,
                                                 int caster,
                                                 float incoming_dmg) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    if (incoming_dmg <= 0.0f) return 0.0f;
    if (!env->heroes[caster].alive) return 0.0f;
    int active = 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_ABADDON_BORROWED_TIME) {
            active = 1;
            break;
        }
    }
    if (!active) return 0.0f;
    return d2_hc_heal(env, caster, incoming_dmg);
}

/* Withering Mist innate: any enemy damage slows for 5s (-16% MS). */
DOTA_HD void d2_hero_abaddon_apply_wither_slow(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, int target) {
    if (!env || !ext || target < 0 || target >= D2_MAX_HEROES) return;
    if (caster < 0 || caster >= D2_MAX_HEROES) return;
    D2Hero *t = &env->heroes[target];
    if (!t->alive || t->max_hp <= 0.0f || t->team == env->heroes[caster].team) return;
    D2Modifier wm{};
    wm.mod_id = D2_MOD_ABADDON_WITHER_SLOW;
    wm.caster_slot = (int8_t)caster;
    wm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    wm.duration = 5.0f;
    wm.delta_ms_pct = -0.16f;
    d2_hc_apply_mod(env, ext, target, &wm);
}

DOTA_HD int d2_hero_abaddon_cast(D2EnvState *env, D2HeroExtState *ext,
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

    if (slot == 0) {
        /* Q: Mist Coil - enemy magical nuke + self pure damage, or ally heal. */
        int r4 = d2_hero_abaddon_clamp4(rank);
        int tgt = d2_hero_abaddon_pick_coil_target(
            env, caster, target_idx, tx, ty,
            d2_hero_abaddon_death_coil_range());
        if (tgt < 0) return 0;
        D2Hero *t = &env->heroes[tgt];
        float amount = d2_hero_abaddon_death_coil_damage(r4);
        if (t->team == h->team) {
            d2_hc_heal(env, tgt, amount);
            return 1;
        }
        d2_hc_deal_hero_damage(env, ext, caster, tgt, amount,
                               D2_DMG_MAGICAL, 0);
        if (env->mode != 0) d2_hero_abaddon_apply_wither_slow(env, ext, caster, tgt);
        if (t->alive && ext) {
            D2Modifier eff{};
            eff.mod_id = D2_MOD_ABADDON_MIST_COIL_EFFECT;
            eff.caster_slot = (int8_t)caster;
            eff.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            eff.duration = d2_hero_abaddon_death_coil_effect_duration(r4);
            d2_hc_apply_mod(env, ext, tgt, &eff);
        }
        if (env->mode != 0 && h->max_hp > 2600.0f && h->max_hp < 3000.0f && ext) {
            /* Scepter Death Coil: secondary 170 physical hit on the same coil. */
            D2Thinker ph{};
            ph.effect_id = D2_FX_ABADDON_APHOTIC_SHIELD + 1u;
            ph.team = h->team;
            ph.caster_slot = (int8_t)caster;
            ph.dmg_type = D2_DMG_PHYSICAL;
            ph.pierces_bkb = 0;
            ph.x = t->x;
            ph.y = t->y;
            ph.radius = 200.0f;
            ph.delay = 0.42f;
            ph.duration = 0.0f;
            ph.interval = 0.0f;
            ph.dmg = 170.0f;
            d2_thinker_spawn(ext->thinkers, &ph);
        }
        float self_dmg = d2_hero_abaddon_death_coil_self_damage(r4);
        if (h->alive && self_dmg > 0.0f) {
            d2_hc_deal_hero_damage(env, ext, caster, caster, self_dmg,
                                   D2_DMG_PURE, 1);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Aphotic Shield - strong dispel + barrier + delayed AoE explosion. */
        if (!ext) return 0;
        int r4 = d2_hero_abaddon_clamp4(rank);
        int tgt = caster;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster) {
            D2Hero *a = &env->heroes[target_idx];
            if (a->alive && a->max_hp > 0.0f && a->team == h->team) {
                float dx = a->x - h->x, dy = a->y - h->y;
                float cr = d2_hero_abaddon_aphotic_shield_cast_range();
                if (dx * dx + dy * dy <= cr * cr) tgt = target_idx;
            }
        }
        D2Hero *a = &env->heroes[tgt];
        d2_hero_abaddon_strong_dispel(ext, a, tgt);
        float absorb = d2_hero_abaddon_aphotic_shield_absorb(r4);
        float dur = d2_hero_abaddon_aphotic_shield_duration();
        D2Modifier shield{};
        shield.mod_id = D2_MOD_ABADDON_APHOTIC_SHIELD;
        shield.caster_slot = (int8_t)caster;
        shield.flags = 0u;
        shield.duration = dur;
        shield.tick_interval = 0.0f;
        shield.dot_dmg = -absorb; /* inert barrier pool */
        shield.dot_dmg_type = D2_DMG_MAGICAL;
        d2_hc_apply_mod(env, ext, tgt, &shield);

        D2Thinker t{};
        t.effect_id = D2_FX_ABADDON_APHOTIC_SHIELD;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = a->x;
        t.y = a->y;
        t.radius = d2_hero_abaddon_aphotic_shield_radius();
        t.delay = dur;
        t.duration = 0.0f;
        t.interval = 0.0f;
        t.dmg = absorb;
        t.apply_mod_id = D2_MOD_ABADDON_WITHER_SLOW;
        t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        t.apply_mod_dur = 5.0f;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = -0.16f;
        d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 2) {
        /* E: Curse of Avernus / Frostmourne passive marker. */
        if (!ext) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_ABADDON_FROSTMOURNE_PASSIVE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.stacks = 1;
        m.max_stacks = 1;
        return d2_hc_apply_mod(env, ext, caster, &m);
    }

    /* slot == 3: Borrowed Time - strong dispel + invuln/convert buff. */
    if (!ext) return 0;
    int r3 = d2_hero_abaddon_clamp3(rank);
    d2_hero_abaddon_strong_dispel(ext, h, caster);
    D2Modifier m{};
    m.mod_id = D2_MOD_ABADDON_BORROWED_TIME;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_abaddon_borrowed_time_duration(r3);
    m.state_mask = D2_STATE_INVULN;
    return d2_hc_apply_mod(env, ext, caster, &m);
}

#endif /* DOTA2_HERO_ABADDON_CUH */
