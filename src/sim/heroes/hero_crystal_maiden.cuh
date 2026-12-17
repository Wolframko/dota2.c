#ifndef DOTA2_HERO_CRYSTAL_MAIDEN_CUH
#define DOTA2_HERO_CRYSTAL_MAIDEN_CUH

#include "hero_common.cuh"

/*
 * Crystal Maiden (npc_dota_hero_crystal_maiden, hero_id = 5) — Patch 7.42 numeric kit:
 *   Q Crystal Nova: 425u AoE, 110/160/210/260 magic, 4s slow -20/-30/-40/-50% MS
 *                   and -30/-45/-60/-75 AS, 8s CD, 175 mana, 0.3s cast point, 700 range.
 *   W Frostbite: 3s max duration (1.5/2/2.5/3), 100 magic DPS on 0.25s ticks (25/tick),
 *                root + disarm, 6s CD, 155 mana, 0.3s cast point, 600 range.
 *   E Arcane Aura: passive mana regen 0.4/0.6/0.8/1.0, +20/40/60/80% mana regen amp,
 *                  proximity bonus factor 3.0 within 1200u.
 *   R Freezing Field: 10s channel, 0.1s explosion interval, 810u radius, 100 explosions,
 *                     130/190/250 magic per explosion, 1s slow -40% MS and
 *                     -80/-120/-160 AS, self armor buff while channeling.
 */

#define D2_MOD_CM_NOVA          1201u
#define D2_MOD_CM_FROSTBITE     1202u
#define D2_MOD_CM_ARCANE_AURA   1203u
#define D2_MOD_CM_FF_SLOW       1204u
#define D2_MOD_CM_FF_ARMOR      1205u

#define D2_CM_FF_ARMOR_BONUS    10.0f

DOTA_HD int d2_hero_crystal_maiden_pick_enemy(D2EnvState *env, int caster,
                                               int target_idx, float tx, float ty,
                                               float max_range) {
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != env->heroes[caster].team) {
            return target_idx;
        }
    }
    const D2Hero *h = &env->heroes[caster];
    int best = -1;
    float best_d2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD void d2_hero_crystal_maiden_center(D2EnvState *env, int caster,
                                             int target_idx, float tx, float ty,
                                             float *out_x, float *out_y) {
    const D2Hero *h = &env->heroes[caster];
    if (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) {
        *out_x = tx;
        *out_y = ty;
        return;
    }
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
        env->heroes[target_idx].alive && env->heroes[target_idx].team != h->team) {
        *out_x = env->heroes[target_idx].x;
        *out_y = env->heroes[target_idx].y;
        return;
    }
    *out_x = h->x;
    *out_y = h->y;
}

DOTA_HD float d2_hero_crystal_maiden_arcane_aura_bonus(const D2EnvState *env, int caster,
                                                        int rank) {
    static const float base_regen[4] = { 0.4f, 0.6f, 0.8f, 1.0f };
    static const float regen_amp_pct[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    const D2Hero *h = &env->heroes[caster];
    int nearby_ally = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == caster) continue;
        const D2Hero *a = &env->heroes[i];
        if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
        float dx = a->x - h->x, dy = a->y - h->y;
        if (dx * dx + dy * dy <= 1200.0f * 1200.0f) {
            nearby_ally = 1;
            break;
        }
    }
    float flat = base_regen[rank - 1];
    if (nearby_ally) flat += base_regen[rank - 1] * 3.0f;
    return flat * (1.0f + regen_amp_pct[rank - 1] * 0.01f);
}

DOTA_HD float d2_hero_crystal_maiden_arcane_aura_tick(D2EnvState *env, D2HeroExtState *ext,
                                                       int caster, float dt) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    D2Hero *c = &env->heroes[caster];
    if (!c->alive) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    float bonus = d2_hero_crystal_maiden_arcane_aura_bonus(env, caster, rank);
    float total = 0.0f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *a = &env->heroes[i];
        if (!a->alive || a->max_hp <= 0.0f || a->team != c->team) continue;
        if (i != caster) {
            float dx = a->x - c->x, dy = a->y - c->y;
            if (dx * dx + dy * dy > 1200.0f * 1200.0f) continue;
        }
        D2Modifier aura{};
        aura.mod_id = D2_MOD_CM_ARCANE_AURA;
        aura.caster_slot = (int8_t)caster;
        aura.flags = 0;
        aura.duration = 0.25f;
        d2_hc_apply_mod(env, ext, i, &aura);
        if (dt > 0.0f) {
            float before = a->mp;
            a->mp += bonus * dt;
            if (a->mp > a->max_mp) a->mp = a->max_mp;
            total += a->mp - before;
        }
    }
    return total;
}

DOTA_HD int d2_hero_crystal_maiden_cast(D2EnvState *env, D2HeroExtState *ext,
                                         const D2MapData *map, int caster,
                                         int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Crystal Nova */
        static const float nova_dmg[4] = { 110.0f, 160.0f, 210.0f, 260.0f };
        static const float nova_ms[4] = { -0.20f, -0.30f, -0.40f, -0.50f };
        static const float nova_as[4] = { -30.0f, -45.0f, -60.0f, -75.0f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        float cx, cy;
        d2_hero_crystal_maiden_center(env, caster, target_idx, tx, ty, &cx, &cy);
        const float rad2 = 425.0f * 425.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - cx, dy = e->y - cy;
            if (dx * dx + dy * dy > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, nova_dmg[r], D2_DMG_MAGICAL, 0);
            if (e->alive) {
                D2Modifier m{};
                m.mod_id = D2_MOD_CM_NOVA;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = 4.0f;
                m.delta_ms_pct = nova_ms[r];
                m.delta_as = nova_as[r];
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* Frostbite: root + disarm, periodic 100 magic DPS (12 live ticks). */
        static const float fb_dur[4] = { 1.5f, 2.0f, 2.5f, 3.0f };
        if (rank > 4) rank = 4;
        int t = d2_hero_crystal_maiden_pick_enemy(env, caster, target_idx, tx, ty, 600.0f);
        if (t < 0) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_CM_FROSTBITE;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = fb_dur[rank - 1];
        m.tick_interval = 0.0f;
        m.dot_dmg = 0.0f;
        m.dot_dmg_type = D2_DMG_MAGICAL;
        m.state_mask = D2_STATE_ROOTED | D2_STATE_DISARMED;
        int applied = d2_hc_apply_mod(env, ext, t, &m) ? 1 : 0;
        if (applied) {
            D2Hero *te = &env->heroes[t];
            float px = te->x, py = te->y;
            for (int k = 0; k < 12; ++k) {
                D2Thinker th{};
                th.effect_id = D2_MOD_CM_FROSTBITE;
                th.team = h->team;
                th.caster_slot = (int8_t)caster;
                th.dmg_type = D2_DMG_MAGICAL;
                th.pierces_bkb = 0;
                th.x = px;
                th.y = py;
                th.radius = 100.0f;
                th.delay = 0.31f + 0.25f * (float)k;
                th.duration = 0.0f;
                th.interval = 0.0f;
                th.dmg = 25.0f;
                d2_thinker_spawn(ext->thinkers, &th);
            }
        }
        return applied;
    }

    if (slot == 2) {
        /* Arcane Aura passive: apply aura marker/refresh (mana regen tick via helper) */
        if (!ext) return 0;
        d2_hero_crystal_maiden_arcane_aura_tick(env, ext, caster, 0.0f);
        return 1;
    }

    if (slot == 3) {
        /* Freezing Field: periodic AoE D2Thinker + self armor buff + slow */
        static const float ff_dmg[3] = { 130.0f, 190.0f, 250.0f };
        static const float ff_as[3] = { -80.0f, -120.0f, -160.0f };
        if (rank > 3) rank = 3;
        int r = rank - 1;
        D2Thinker th{};
        th.effect_id = D2_MOD_CM_FF_SLOW;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = h->x;
        th.y = h->y;
        th.radius = 810.0f;
        th.delay = 0.0f;
        th.duration = 10.0f;
        th.interval = 0.1f;
        th.dmg = ff_dmg[r];
        th.apply_mod_id = D2_MOD_CM_FF_SLOW;
        th.apply_mod_dur = 1.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = -0.40f;
        if (ext) d2_thinker_spawn(ext->thinkers, &th);

        D2Modifier buff{};
        buff.mod_id = D2_MOD_CM_FF_ARMOR;
        buff.caster_slot = (int8_t)caster;
        buff.flags = 0;
        buff.duration = 10.0f;
        buff.delta_armor = D2_CM_FF_ARMOR_BONUS;
        d2_hc_apply_mod(env, ext, caster, &buff);

        /* Initial slow pulse so targets inside the field are slowed immediately. */
        const float rad2 = 810.0f * 810.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
            D2Modifier slow{};
            slow.mod_id = D2_MOD_CM_FF_SLOW;
            slow.caster_slot = (int8_t)caster;
            slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            slow.duration = 1.0f;
            slow.delta_ms_pct = -0.40f;
            slow.delta_as = ff_as[r];
            d2_hc_apply_mod(env, ext, i, &slow);
        }
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_CRYSTAL_MAIDEN_CUH */
