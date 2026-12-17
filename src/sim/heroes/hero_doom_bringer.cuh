#ifndef DOTA2_HERO_DOOM_BRINGER_CUH
#define DOTA2_HERO_DOOM_BRINGER_CUH

#include "hero_common.cuh"

/*
 * Doom (npc_dota_hero_doom_bringer, hero_id = 69) - Patch 7.42 kit:
 *   Q Devour: 300 range, self buff +3/4/5/6 armor and +4/6/8/10 HP regen/s
 *             for 20s, 66 mana, 66s CD, 0.3s cast point.
 *   W Scorched Earth: 666u D2Thinker 20/30/40/50 magic DPS (1s ticks),
 *             10/12/14/16s, self +7/8/9/10% MS and +6.66 HP regen/s,
 *             60/70/80/90 mana, 45/42/39/36s CD.
 *   E Infernal Blade: 200 range 0.66s mini-stun + 4s magical burn totaling
 *             18/34/50/66 + 0.5/1.75/3/4.25% target max HP, 35 mana,
 *             13/10/7/4s CD.
 *   R Doom: 400 range, BKB-piercing pure DoT 22/44/66 per second for
 *             12/14/16s, silences and mutes target, 150/200/250 mana,
 *             140/130/120s CD, 0.5s cast point.
 */

#define D2_MOD_DOOM_DEVOUR                57801u
#define D2_MOD_DOOM_SCORCHED_EARTH        57802u
#define D2_MOD_DOOM_INFERNAL_BLADE        57803u
#define D2_MOD_DOOM_INFERNAL_BLADE_DOT    57804u
#define D2_MOD_DOOM_DOOM                  57805u
#define D2_FX_DOOM_SCORCHED_EARTH         57811u

DOTA_HD int d2_hero_doom_bringer_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_doom_bringer_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD int d2_hero_doom_bringer_pick_enemy(const D2EnvState *env, int caster,
                                            int target_idx, float tx, float ty,
                                            float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        const D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            return target_idx;
        }
    }
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    float ax = use_point ? tx : h->x;
    float ay = use_point ? ty : h->y;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    int best = -1;
    float best_d2 = 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) {
            continue;
        }
        float cdx = e->x - h->x, cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = e->x - ax, dy = e->y - ay;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD float d2_hero_doom_bringer_devour_bonus_armor(int rank) {
    static const float v[4] = { 3.0f, 4.0f, 5.0f, 6.0f };
    return v[d2_hero_doom_bringer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_doom_bringer_devour_hp_regen(int rank) {
    static const float v[4] = { 4.0f, 6.0f, 8.0f, 10.0f };
    return v[d2_hero_doom_bringer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_doom_bringer_devour_duration(void) {
    return 20.0f;
}

DOTA_HD float d2_hero_doom_bringer_scorched_earth_dps(int rank) {
    static const float v[4] = { 20.0f, 30.0f, 40.0f, 50.0f };
    return v[d2_hero_doom_bringer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_doom_bringer_scorched_earth_duration(int rank) {
    static const float v[4] = { 10.0f, 12.0f, 14.0f, 16.0f };
    return v[d2_hero_doom_bringer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_doom_bringer_scorched_earth_ms_pct(int rank) {
    static const float v[4] = { 0.07f, 0.08f, 0.09f, 0.10f };
    return v[d2_hero_doom_bringer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_doom_bringer_scorched_earth_radius(void) {
    return 666.0f;
}

DOTA_HD float d2_hero_doom_bringer_scorched_earth_regen(void) {
    return 6.66f;
}

DOTA_HD float d2_hero_doom_bringer_infernal_blade_burn_damage(int rank) {
    static const float v[4] = { 18.0f, 34.0f, 50.0f, 66.0f };
    return v[d2_hero_doom_bringer_clamp4(rank) - 1];
}

/* Fraction of target max HP burned by Infernal Blade (0.5/1.75/3/4.25%). */
DOTA_HD float d2_hero_doom_bringer_infernal_blade_burn_pct(int rank) {
    static const float v[4] = { 0.005f, 0.0175f, 0.030f, 0.0425f };
    return v[d2_hero_doom_bringer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_doom_bringer_infernal_blade_burn_duration(void) {
    return 4.0f;
}

DOTA_HD float d2_hero_doom_bringer_infernal_blade_ministun(void) {
    return 0.66f;
}

DOTA_HD float d2_hero_doom_bringer_infernal_blade_cast_range(void) {
    return 200.0f;
}

DOTA_HD float d2_hero_doom_bringer_infernal_blade_burn_total(int rank,
                                                              float max_hp) {
    if (max_hp < 0.0f) max_hp = 0.0f;
    int rk = d2_hero_doom_bringer_clamp4(rank);
    return d2_hero_doom_bringer_infernal_blade_burn_damage(rk) +
           d2_hero_doom_bringer_infernal_blade_burn_pct(rk) * max_hp;
}

DOTA_HD float d2_hero_doom_bringer_doom_dps(int rank) {
    static const float v[3] = { 22.0f, 44.0f, 66.0f };
    return v[d2_hero_doom_bringer_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_doom_bringer_doom_duration(int rank) {
    static const float v[3] = { 12.0f, 14.0f, 16.0f };
    return v[d2_hero_doom_bringer_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_doom_bringer_doom_cast_range(void) {
    return 400.0f;
}

DOTA_HD int d2_hero_doom_bringer_cast(D2EnvState *env, D2HeroExtState *ext,
                                      const D2MapData *map, int caster,
                                      int slot, float tx, float ty,
                                      int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Devour bonus armor/HP regen self buff. */
        int rk = d2_hero_doom_bringer_clamp4(rank);
        D2Modifier m{};
        m.mod_id = D2_MOD_DOOM_DEVOUR;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_doom_bringer_devour_duration();
        m.tick_interval = 1.0f;
        m.dot_dmg = -d2_hero_doom_bringer_devour_hp_regen(rk);
        m.dot_dmg_type = D2_DMG_MAGICAL;
        m.delta_armor = d2_hero_doom_bringer_devour_bonus_armor(rk);
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 1) {
        /* W: Scorched Earth periodic AoE D2Thinker + self MS/regen buff. */
        int rk = d2_hero_doom_bringer_clamp4(rank);
        float dur = d2_hero_doom_bringer_scorched_earth_duration(rk);
        D2Modifier m{};
        m.mod_id = D2_MOD_DOOM_SCORCHED_EARTH;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = dur;
        m.tick_interval = 1.0f;
        m.dot_dmg = -d2_hero_doom_bringer_scorched_earth_regen();
        m.dot_dmg_type = D2_DMG_MAGICAL;
        m.delta_ms_pct = d2_hero_doom_bringer_scorched_earth_ms_pct(rk);
        d2_hc_apply_mod(env, ext, caster, &m);

        D2Thinker t{};
        t.effect_id = D2_FX_DOOM_SCORCHED_EARTH;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = h->x;
        t.y = h->y;
        t.radius = d2_hero_doom_bringer_scorched_earth_radius();
        t.delay = 0.0f;
        t.duration = dur;
        t.interval = 1.0f;
        t.dmg = d2_hero_doom_bringer_scorched_earth_dps(rk);
        t.apply_mod_id = 0u;
        t.apply_mod_flags = 0u;
        t.apply_mod_dur = 0.0f;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 2) {
        /* E: Infernal Blade mini-stun + max-HP% magical DoT. */
        int rk = d2_hero_doom_bringer_clamp4(rank);
        int tgt = d2_hero_doom_bringer_pick_enemy(
                env, caster, target_idx, tx, ty,
                d2_hero_doom_bringer_infernal_blade_cast_range());
        if (tgt < 0) return 0;
        D2Hero *t = &env->heroes[tgt];

        D2Modifier stun{};
        stun.mod_id = D2_MOD_DOOM_INFERNAL_BLADE;
        stun.caster_slot = (int8_t)caster;
        stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        stun.duration = d2_hero_doom_bringer_infernal_blade_ministun();
        stun.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, tgt, &stun);

        float total = d2_hero_doom_bringer_infernal_blade_burn_total(rk,
                                                                     t->max_hp);
        float dur = d2_hero_doom_bringer_infernal_blade_burn_duration();
        D2Modifier burn{};
        burn.mod_id = D2_MOD_DOOM_INFERNAL_BLADE_DOT;
        burn.caster_slot = (int8_t)caster;
        burn.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        burn.duration = dur;
        burn.tick_interval = 1.0f;
        burn.dot_dmg = total / dur;
        burn.dot_dmg_type = D2_DMG_MAGICAL;
        d2_hc_apply_mod(env, ext, tgt, &burn);
        return 1;
    }

    /* R: Doom BKB-piercing pure DoT + silence + mute. */
    int rk = d2_hero_doom_bringer_clamp3(rank);
    int tgt = d2_hero_doom_bringer_pick_enemy(
            env, caster, target_idx, tx, ty,
            d2_hero_doom_bringer_doom_cast_range());
    if (tgt < 0) return 0;
    D2Modifier m{};
    m.mod_id = D2_MOD_DOOM_DOOM;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
    m.duration = d2_hero_doom_bringer_doom_duration(rk);
    m.tick_interval = 1.0f;
    m.dot_dmg = d2_hero_doom_bringer_doom_dps(rk);
    m.dot_dmg_type = D2_DMG_PURE;
    m.state_mask = D2_STATE_SILENCED | D2_STATE_MUTED;
    d2_hc_apply_mod(env, ext, tgt, &m);
    return 1;
}

#endif /* DOTA2_HERO_DOOM_BRINGER_CUH */
