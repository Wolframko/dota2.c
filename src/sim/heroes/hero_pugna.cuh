#ifndef DOTA2_HERO_PUGNA_CUH
#define DOTA2_HERO_PUGNA_CUH

#include "hero_common.cuh"

/*
 * Pugna (npc_dota_hero_pugna, hero_id = 45) - Patch 7.42 kit:
 *   Q Nether Blast: 600 cast range, 400u radius, 0.8s delayed D2Thinker,
 *                   95/170/245/320 magic damage.
 *   W Decrepify:    550/600/650/700 cast range, 3.5s ethereal + disarmed,
 *                   -45/50/55/60% MS and -16/24/32/40% MR (magic amp).
 *   E Nether Ward:  175 cast range, 1400u aura, 21/24/27/30s ward;
 *                   50/70/90/110 base + 1.0/1.2/1.4/1.6 x mana spent magic zap.
 *   R Life Drain:   700 cast range, 10s channel, 150/250/350 magic DPS in
 *                   0.25s ticks D2Thinker + 100% self heal.
 */

#define D2_MOD_PUGNA_DECREPIFY       4501u
#define D2_MOD_PUGNA_NETHER_WARD     4502u
#define D2_MOD_PUGNA_LIFE_DRAIN      4503u
#define D2_MOD_PUGNA_LIFE_DRAIN_HEAL 4504u
#define D2_FX_PUGNA_NETHER_BLAST     4511u
#define D2_FX_PUGNA_LIFE_DRAIN       4512u

DOTA_HD int d2_hero_pugna_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_pugna_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_pugna_nether_blast_damage(int rank) {
    static const float v[4] = { 95.0f, 170.0f, 245.0f, 320.0f };
    return v[d2_hero_pugna_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_pugna_nether_blast_radius(int rank) {
    (void)rank;
    return 400.0f;
}

DOTA_HD float d2_hero_pugna_nether_blast_delay(int rank) {
    (void)rank;
    return 0.8f;
}

DOTA_HD float d2_hero_pugna_decrepify_duration(int rank) {
    (void)rank;
    return 3.5f;
}

DOTA_HD float d2_hero_pugna_decrepify_slow_pct(int rank) {
    static const float v[4] = { 0.45f, 0.50f, 0.55f, 0.60f };
    return v[d2_hero_pugna_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_pugna_decrepify_spell_damage_amp(int rank) {
    static const float v[4] = { 0.16f, 0.24f, 0.32f, 0.40f };
    return v[d2_hero_pugna_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_pugna_decrepify_mr_delta(int rank) {
    return -d2_hero_pugna_decrepify_spell_damage_amp(rank);
}

DOTA_HD float d2_hero_pugna_nether_ward_radius(int rank) {
    (void)rank;
    return 1400.0f;
}

DOTA_HD float d2_hero_pugna_nether_ward_base_damage(int rank) {
    static const float v[4] = { 50.0f, 70.0f, 90.0f, 110.0f };
    return v[d2_hero_pugna_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_pugna_nether_ward_mana_multiplier(int rank) {
    static const float v[4] = { 1.0f, 1.2f, 1.4f, 1.6f };
    return v[d2_hero_pugna_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_pugna_nether_ward_attacks_to_destroy(int rank) {
    static const int v[4] = { 3, 4, 5, 6 };
    return v[d2_hero_pugna_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_pugna_nether_ward_duration(int rank) {
    static const float v[4] = { 21.0f, 24.0f, 27.0f, 30.0f };
    return v[d2_hero_pugna_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_pugna_nether_ward_zap_damage(int rank, float mana_spent) {
    if (mana_spent < 0.0f) mana_spent = 0.0f;
    return d2_hero_pugna_nether_ward_base_damage(rank)
         + d2_hero_pugna_nether_ward_mana_multiplier(rank) * mana_spent;
}

DOTA_HD float d2_hero_pugna_nether_ward_damage(int rank, float mana_spent) {
    return d2_hero_pugna_nether_ward_zap_damage(rank, mana_spent);
}

/* Trigger the Nether Ward zap on an enemy carrying the ward aura. */
DOTA_HD float d2_hero_pugna_nether_ward_mana_burn(D2EnvState *env,
                                                  D2HeroExtState *ext,
                                                  int caster, int target,
                                                  float mana_spent) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    D2Hero *c = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!c->alive || !t->alive || t->max_hp <= 0.0f || t->team == c->team) return 0.0f;
    int has_aura = 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_PUGNA_NETHER_WARD &&
            m->caster_slot == (int8_t)caster) {
            has_aura = 1;
            break;
        }
    }
    if (!has_aura) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    float raw = d2_hero_pugna_nether_ward_zap_damage(rank, mana_spent);
    if (raw <= 0.0f) return 0.0f;
    return d2_hc_deal_hero_damage(env, ext, caster, target, raw,
                                  D2_DMG_MAGICAL, 0);
}

DOTA_HD float d2_hero_pugna_life_drain_dps(int rank) {
    static const float v[3] = { 150.0f, 250.0f, 350.0f };
    return v[d2_hero_pugna_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_pugna_life_drain_duration(int rank) {
    (void)rank;
    return 10.0f;
}

DOTA_HD float d2_hero_pugna_life_drain_tick_interval(int rank) {
    (void)rank;
    return 0.25f;
}

DOTA_HD float d2_hero_pugna_life_drain_tick_damage(int rank) {
    return d2_hero_pugna_life_drain_dps(rank) * 0.25f;
}

DOTA_HD float d2_hero_pugna_life_drain_heal_pct(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD int d2_hero_pugna_pick_enemy(const D2EnvState *env, int caster,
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

DOTA_HD int d2_hero_pugna_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q Nether Blast: delayed AoE magic D2Thinker */
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive && env->heroes[target_idx].max_hp > 0.0f &&
                env->heroes[target_idx].team != h->team) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x + cosf(h->yaw) * 600.0f;
                py = h->y + sinf(h->yaw) * 600.0f;
            }
        }
        float dx = px - h->x, dy = py - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > 600.0f && dist > 1e-4f) {
            px = h->x + dx / dist * 600.0f;
            py = h->y + dy / dist * 600.0f;
        }
        D2Thinker th{};
        th.effect_id = D2_FX_PUGNA_NETHER_BLAST;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = px;
        th.y = py;
        th.radius = d2_hero_pugna_nether_blast_radius(rank);
        th.delay = d2_hero_pugna_nether_blast_delay(rank);
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = d2_hero_pugna_nether_blast_damage(rank);
        th.apply_mod_id = 0u;
        th.apply_mod_flags = 0u;
        th.apply_mod_dur = 0.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    if (slot == 1) {
        /* W Decrepify: ethereal disarmed + -MR + MS slow */
        int tgt = d2_hero_pugna_pick_enemy(env, caster, target_idx, tx, ty, 700.0f);
        if (tgt < 0) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_PUGNA_DECREPIFY;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = d2_hero_pugna_decrepify_duration(rank);
        m.state_mask = D2_STATE_DISARMED | D2_STATE_PHASED;
        m.delta_ms_pct = -d2_hero_pugna_decrepify_slow_pct(rank);
        m.delta_mr = d2_hero_pugna_decrepify_mr_delta(rank);
        d2_hc_apply_mod(env, ext, tgt, &m);
        return 1;
    }

    if (slot == 2) {
        /* E Nether Ward: placed ward aura + mana-spent zap helper */
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive && env->heroes[target_idx].max_hp > 0.0f &&
                env->heroes[target_idx].team != h->team) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x;
                py = h->y;
            }
        }
        float dx = px - h->x, dy = py - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > 175.0f && dist > 1e-4f) {
            px = h->x + dx / dist * 175.0f;
            py = h->y + dy / dist * 175.0f;
        }
        float radius = d2_hero_pugna_nether_ward_radius(rank);
        float rad2 = radius * radius;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - px, ey = e->y - py;
            if (ex * ex + ey * ey > rad2) continue;
            D2Modifier aura{};
            aura.mod_id = D2_MOD_PUGNA_NETHER_WARD;
            aura.caster_slot = (int8_t)caster;
            aura.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            aura.duration = 0.5f;
            d2_hc_apply_mod(env, ext, i, &aura);
        }
        return 1;
    }

    /* slot == 3: Life Drain - periodic magic drain + self heal D2Thinker */
    int tgt = d2_hero_pugna_pick_enemy(env, caster, target_idx, tx, ty, 700.0f);
    if (tgt < 0) return 0;
    D2Hero *te = &env->heroes[tgt];
    float dur = d2_hero_pugna_life_drain_duration(rank);
    float interval = d2_hero_pugna_life_drain_tick_interval(rank);
    float tick = d2_hero_pugna_life_drain_tick_damage(rank);
    float tx0 = te->x, ty0 = te->y;

    D2Modifier drain{};
    drain.mod_id = D2_MOD_PUGNA_LIFE_DRAIN;
    drain.caster_slot = (int8_t)caster;
    drain.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    drain.duration = dur;
    drain.tick_interval = interval;
    d2_hc_apply_mod(env, ext, tgt, &drain);

    D2Modifier heal{};
    heal.mod_id = D2_MOD_PUGNA_LIFE_DRAIN_HEAL;
    heal.caster_slot = (int8_t)caster;
    heal.flags = 0u;
    heal.duration = dur;
    heal.tick_interval = interval;
    heal.dot_dmg = -tick * d2_hero_pugna_life_drain_heal_pct(rank);
    heal.dot_dmg_type = D2_DMG_MAGICAL;
    d2_hc_apply_mod(env, ext, caster, &heal);

    D2Thinker th{};
    th.effect_id = D2_FX_PUGNA_LIFE_DRAIN;
    th.team = h->team;
    th.caster_slot = (int8_t)caster;
    th.dmg_type = D2_DMG_MAGICAL;
    th.pierces_bkb = 0;
    th.x = tx0;
    th.y = ty0;
    th.radius = 1.0f;
    th.delay = 10.0f * D2_DT;
    th.duration = 9.6f;
    th.interval = interval;
    th.dmg = tick;
    th.apply_mod_id = D2_MOD_PUGNA_LIFE_DRAIN;
    th.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    th.apply_mod_dur = interval;
    th.apply_state_mask = 0u;
    th.apply_ms_pct = 0.0f;
    d2_thinker_spawn(ext->thinkers, &th);
    return 1;
}

#endif /* DOTA2_HERO_PUGNA_CUH */
