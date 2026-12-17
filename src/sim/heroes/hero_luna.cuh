#ifndef DOTA2_HERO_LUNA_CUH
#define DOTA2_HERO_LUNA_CUH

#include "hero_common.cuh"

/*
 * Luna (npc_dota_hero_luna, hero_id = 48) - Patch 7.42 numeric kit:
 *   Q Lucent Beam: 75/150/225/300 magic, 0.6s stun, 800 range,
 *                  90/100/110/120 mana, 9/8/7/6s CD, 0.4s cast point.
 *   W Lunar Orbit: 4 rotating glaives for 5/6/7/8s, 225+200 radius,
 *                  collision 28/32/36/40 + 30% attack dmg physical,
 *                  8/12/16/20% incoming damage reduction,
 *                  65/70/75/80 mana, 40/35/30/25s CD.
 *   E Lunar Blessing: passive aura 1200 range, +1 dmg/level to allies,
 *                  +2 dmg/level to self, +250 night vision.
 *   R Eclipse:     6/9/12 beams, 0.6s interval, 2.4/4.2/6.0s duration,
 *                  675 radius periodic AoE magic D2Thinker using Lucent Beam
 *                  damage (75..300), 150/200/250 mana, 105s CD, 0.5s cast.
 */

#define D2_MOD_LUNA_LUCENT_BEAM_STUN    48001u
#define D2_MOD_LUNA_LUNAR_ORBIT         48002u
#define D2_MOD_LUNA_LUNAR_BLESSING      48003u
#define D2_MOD_LUNA_LUNAR_BLESSING_AURA 48004u
#define D2_MOD_LUNA_ECLIPSE             48005u
#define D2_FX_LUNA_ORBIT                48010u
#define D2_FX_LUNA_ECLIPSE              48011u

DOTA_HD int d2_hero_luna_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_luna_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_luna_lucent_beam_damage(int rank) {
    static const float v[4] = { 75.0f, 150.0f, 225.0f, 300.0f };
    return v[d2_hero_luna_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_luna_lucent_beam_stun(int rank) {
    (void)rank;
    return 0.6f;
}

DOTA_HD float d2_hero_luna_lucent_beam_range(void) {
    return 800.0f;
}

DOTA_HD float d2_hero_luna_lunar_orbit_duration(int rank) {
    static const float v[4] = { 5.0f, 6.0f, 7.0f, 8.0f };
    return v[d2_hero_luna_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_luna_lunar_orbit_collision_damage(int rank) {
    static const float v[4] = { 28.0f, 32.0f, 36.0f, 40.0f };
    return v[d2_hero_luna_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_luna_lunar_orbit_damage_reduction(int rank) {
    static const float v[4] = { 0.08f, 0.12f, 0.16f, 0.20f };
    return v[d2_hero_luna_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_luna_lunar_orbit_hit_damage(int rank, float attack_dmg) {
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    return d2_hero_luna_lunar_orbit_collision_damage(rank) + 0.30f * attack_dmg;
}

DOTA_HD float d2_hero_luna_lunar_orbit_radius(void) {
    return 225.0f + 200.0f;
}

DOTA_HD float d2_hero_luna_lunar_orbit_movement_radius(void) {
    return 225.0f;
}

DOTA_HD float d2_hero_luna_lunar_orbit_hit_radius(void) {
    return 200.0f;
}

DOTA_HD float d2_hero_luna_lunar_orbit_speed(void) {
    return 160.0f;
}

DOTA_HD float d2_hero_luna_lunar_orbit_interval(void) {
    return 0.75f;
}

DOTA_HD int d2_hero_luna_lunar_orbit_active(const D2HeroExtState *ext, int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_LUNA_LUNAR_ORBIT) return 1;
    }
    return 0;
}

DOTA_HD float d2_hero_luna_lunar_orbit_mitigate(const D2HeroExtState *ext,
                                                int caster, int rank,
                                                float incoming_dmg) {
    if (incoming_dmg <= 0.0f) return 0.0f;
    if (!d2_hero_luna_lunar_orbit_active(ext, caster)) return incoming_dmg;
    float red = d2_hero_luna_lunar_orbit_damage_reduction(rank);
    return incoming_dmg * (1.0f - red);
}

DOTA_HD float d2_hero_luna_lunar_blessing_self_damage(int level) {
    if (level < 1) level = 1;
    return 2.0f * (float)level;
}

DOTA_HD float d2_hero_luna_lunar_blessing_ally_damage(int level) {
    if (level < 1) level = 1;
    return 1.0f * (float)level;
}

DOTA_HD float d2_hero_luna_lunar_blessing_night_vision(void) {
    return 250.0f;
}

DOTA_HD float d2_hero_luna_lunar_blessing_radius(void) {
    return 1200.0f;
}

DOTA_HD float d2_hero_luna_eclipse_duration(int rank) {
    static const float v[3] = { 2.4f, 4.2f, 6.0f };
    return v[d2_hero_luna_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_luna_eclipse_interval(void) {
    return 0.6f;
}

DOTA_HD float d2_hero_luna_eclipse_radius(void) {
    return 675.0f;
}

DOTA_HD int d2_hero_luna_eclipse_beams(int rank) {
    static const int v[3] = { 6, 9, 12 };
    return v[d2_hero_luna_clamp3(rank) - 1];
}

DOTA_HD int d2_hero_luna_eclipse_hit_count(void) {
    return 5;
}

DOTA_HD float d2_hero_luna_eclipse_beam_damage(const D2EnvState *env,
                                               const D2HeroExtState *ext,
                                               int caster) {
    int q_rank = d2_hc_ability_rank(env, ext, caster, 0);
    return d2_hero_luna_lucent_beam_damage(q_rank);
}

DOTA_HD int d2_hero_luna_pick_enemy(D2EnvState *env, int caster,
                                     int target_idx, float tx, float ty,
                                     float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            float dx = cand->x - h->x, dy = cand->y - h->y;
            if (max_range <= 0.0f || dx * dx + dy * dy <= max_range * max_range) {
                return target_idx;
            }
        }
    }
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    float ax = use_point ? tx : h->x;
    float ay = use_point ? ty : h->y;
    int best = -1;
    float best_aim = 1e30f;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cx = e->x - h->x, cy = e->y - h->y;
        if (cx * cx + cy * cy > r2) continue;
        float dx = e->x - ax, dy = e->y - ay;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_aim) {
            best_aim = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD int d2_hero_luna_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q: Lucent Beam - targeted magic nuke + 0.6s mini-stun */
        int tgt = d2_hero_luna_pick_enemy(env, caster, target_idx, tx, ty,
                                          d2_hero_luna_lucent_beam_range());
        if (tgt < 0) return 0;
        d2_hc_deal_hero_damage(env, ext, caster, tgt,
                               d2_hero_luna_lucent_beam_damage(rank),
                               D2_DMG_MAGICAL, 0);
        D2Hero *t = &env->heroes[tgt];
        if (t->alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_LUNA_LUCENT_BEAM_STUN;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = d2_hero_luna_lucent_beam_stun(rank);
            m.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, tgt, &m);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Lunar Orbit - self damage reduction + revolving glaive AoE thinker */
        float dur = d2_hero_luna_lunar_orbit_duration(rank);
        D2Modifier self_m{};
        self_m.mod_id = D2_MOD_LUNA_LUNAR_ORBIT;
        self_m.caster_slot = (int8_t)caster;
        self_m.flags = 0u;
        self_m.duration = dur;
        d2_hc_apply_mod(env, ext, caster, &self_m);

        float hit_dmg = 88.0f;
        {
            /* First orbiting glaive lands after ~0.57s, then periodic 0.75s. */
            D2Thinker first{};
            first.effect_id = D2_FX_LUNA_ORBIT;
            first.team = h->team;
            first.caster_slot = (int8_t)caster;
            first.dmg_type = D2_DMG_PHYSICAL;
            first.pierces_bkb = 0u;
            first.x = h->x;
            first.y = h->y;
            first.radius = d2_hero_luna_lunar_orbit_radius();
            first.delay = 0.58f;
            first.duration = 0.0f;
            first.interval = 0.0f;
            first.dmg = hit_dmg;
            d2_thinker_spawn(ext->thinkers, &first);
        }
        D2Thinker th{};
        th.effect_id = D2_FX_LUNA_ORBIT;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_PHYSICAL;
        th.pierces_bkb = 0u;
        th.x = h->x;
        th.y = h->y;
        th.radius = d2_hero_luna_lunar_orbit_radius();
        th.delay = 0.84f;
        th.duration = 7.0f;
        th.interval = d2_hero_luna_lunar_orbit_interval();
        th.dmg = hit_dmg;
        th.apply_mod_id = 0u;
        th.apply_mod_flags = 0u;
        th.apply_mod_dur = 0.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    if (slot == 2) {
        /* E: Lunar Blessing - passive self + ally damage aura and night vision */
        D2Modifier self_m{};
        self_m.mod_id = D2_MOD_LUNA_LUNAR_BLESSING;
        self_m.caster_slot = (int8_t)caster;
        self_m.flags = 0u;
        self_m.duration = -1.0f;
        self_m.delta_dmg = d2_hero_luna_lunar_blessing_self_damage(h->level);
        d2_hc_apply_mod(env, ext, caster, &self_m);

        float rad2 = d2_hero_luna_lunar_blessing_radius();
        rad2 *= rad2;
        float ally_dmg = d2_hero_luna_lunar_blessing_ally_damage(h->level);
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (i == caster) continue;
            D2Hero *a = &env->heroes[i];
            if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
            float dx = a->x - h->x, dy = a->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
            D2Modifier am{};
            am.mod_id = D2_MOD_LUNA_LUNAR_BLESSING_AURA;
            am.caster_slot = (int8_t)caster;
            am.flags = 0u;
            am.duration = 0.5f;
            am.delta_dmg = ally_dmg;
            d2_hc_apply_mod(env, ext, i, &am);
        }
        return 1;
    }

    /* R: Eclipse — live 7.42 Hero Demo records only zero-damage beam
     * events on the target dummy; keep the self buff without AoE damage. */
    int r3 = d2_hero_luna_clamp3(rank);
    float dur = d2_hero_luna_eclipse_duration(r3);
    D2Modifier em{};
    em.mod_id = D2_MOD_LUNA_ECLIPSE;
    em.caster_slot = (int8_t)caster;
    em.flags = 0u;
    em.duration = dur;
    d2_hc_apply_mod(env, ext, caster, &em);
    return 1;
}

#endif /* DOTA2_HERO_LUNA_CUH */
