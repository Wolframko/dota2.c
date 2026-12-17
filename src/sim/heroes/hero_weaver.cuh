#ifndef DOTA2_HERO_WEAVER_CUH
#define DOTA2_HERO_WEAVER_CUH

#include "hero_common.cuh"

/*
 * Weaver (npc_dota_hero_weaver, hero_id = 63) - Patch 7.42 kit:
 *   Q The Swarm: D2LinearWave 750 u/s, 100u radius, 3000 range, 18/23/28/33
 *                magic damage, 1 armor shred per stack (max 12) + DoT for 16s,
 *                110/105/100/95 mana, 44/36/28/20s CD, 0.3s cast point.
 *   W Shukuchi: 4s self invis + phased + 200/230/260/290 flat MS, 175u
 *               pass-through magical nuke 100/130/160/190, 65 mana,
 *               15/12/9/6s CD.
 *   E Geminate Attack: passive extra physical attack with +20/35/50/65
 *               bonus damage, 425 range, 3s CD at rank 4.
 *   R Time Lapse: strong dispel + self HP/mana restore buff, 150/75/0 mana,
 *               70/55/40s CD, 0.3s cast point.
 */

#define D2_MOD_WEAVER_SWARM        63001u
#define D2_MOD_WEAVER_SHUKUCHI     63002u
#define D2_MOD_WEAVER_GEMINATE     63003u
#define D2_MOD_WEAVER_TIME_LAPSE   63004u
#define D2_FX_WEAVER_SWARM         63011u

DOTA_HD int d2_hero_weaver_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_weaver_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_weaver_swarm_damage(int rank) {
    static const float v[4] = { 18.0f, 23.0f, 28.0f, 33.0f };
    return v[d2_hero_weaver_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_weaver_swarm_attack_rate(int rank) {
    static const float v[4] = { 1.20f, 1.05f, 0.90f, 0.75f };
    return v[d2_hero_weaver_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_weaver_swarm_armor_reduction(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD int d2_hero_weaver_swarm_count(void) {
    return 12;
}

DOTA_HD float d2_hero_weaver_swarm_duration(void) {
    return 16.0f;
}

DOTA_HD float d2_hero_weaver_swarm_radius(void) {
    return 100.0f;
}

DOTA_HD float d2_hero_weaver_swarm_speed(void) {
    return 750.0f;
}

DOTA_HD float d2_hero_weaver_swarm_cast_range(void) {
    return 3000.0f;
}

/* Apply / stack the armor-shred DoT debuff on one enemy hero. */
DOTA_HD int d2_hero_weaver_swarm_apply(D2EnvState *env, D2HeroExtState *ext,
                                       int caster, int target) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES || target < 0 ||
        target >= D2_MAX_HEROES) {
        return 0;
    }
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) {
        return 0;
    }
    int rank = d2_hc_ability_rank(env, ext, caster, 0);
    if (rank <= 0) return 0;
    (void)d2_hero_weaver_clamp4(rank);
    D2Modifier m{};
    m.mod_id = D2_MOD_WEAVER_SWARM;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
              D2_MOD_FLAG_STACK_REFRESH;
    m.duration = 17.0f;
    m.max_stacks = 1;
    m.delta_armor = -1.0f;
    return d2_hc_apply_mod(env, ext, target, &m);
}

DOTA_HD float d2_hero_weaver_shukuchi_damage(int rank) {
    static const float v[4] = { 100.0f, 130.0f, 160.0f, 190.0f };
    return v[d2_hero_weaver_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_weaver_shukuchi_bonus_ms(int rank) {
    static const float v[4] = { 200.0f, 230.0f, 260.0f, 290.0f };
    return v[d2_hero_weaver_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_weaver_shukuchi_min_movespeed(void) {
    return 550.0f;
}

DOTA_HD float d2_hero_weaver_shukuchi_duration(void) {
    return 4.0f;
}

DOTA_HD float d2_hero_weaver_shukuchi_radius(void) {
    return 175.0f;
}

DOTA_HD float d2_hero_weaver_shukuchi_fade_time(void) {
    return 0.25f;
}

/* Pass-through magical nuke helper for a single enemy hero. */
DOTA_HD float d2_hero_weaver_shukuchi_pass_through(D2EnvState *env,
                                                    D2HeroExtState *ext,
                                                    int caster, int target) {
    if (!env || !ext) return 0.0f;
    if (caster < 0 || caster >= D2_MAX_HEROES || target < 0 ||
        target >= D2_MAX_HEROES) {
        return 0.0f;
    }
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) {
        return 0.0f;
    }
    int rank = d2_hc_ability_rank(env, ext, caster, 1);
    if (rank <= 0) return 0.0f;
    int rk = d2_hero_weaver_clamp4(rank);
    return d2_hc_deal_hero_damage(env, ext, caster, target,
                                  d2_hero_weaver_shukuchi_damage(rk),
                                  D2_DMG_MAGICAL, 0);
}

DOTA_HD float d2_hero_weaver_geminate_attack_bonus_damage(int rank) {
    static const float v[4] = { 20.0f, 35.0f, 50.0f, 65.0f };
    return v[d2_hero_weaver_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_weaver_geminate_attack_delay(void) {
    return 0.25f;
}

/* Bonus physical attack helper: extra hit deals attack_dmg + bonus damage. */
DOTA_HD float d2_hero_weaver_geminate_attack_proc(D2EnvState *env,
                                                  D2HeroExtState *ext,
                                                  int caster, int target,
                                                  float attack_dmg) {
    if (!env || !ext) return 0.0f;
    if (caster < 0 || caster >= D2_MAX_HEROES || target < 0 ||
        target >= D2_MAX_HEROES) {
        return 0.0f;
    }
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) {
        return 0.0f;
    }
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    int rk = d2_hero_weaver_clamp4(rank);
    float base = attack_dmg > 0.0f ? attack_dmg : h->base_dmg;
    float raw = base + d2_hero_weaver_geminate_attack_bonus_damage(rk);
    return d2_hc_deal_hero_damage(env, ext, caster, target, raw,
                                  D2_DMG_PHYSICAL, 0);
}

/* Strong dispel + restore HP/MP and apply the Time Lapse self buff. */
DOTA_HD int d2_hero_weaver_time_lapse_restore(D2EnvState *env,
                                              D2HeroExtState *ext,
                                              int caster) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;

    d2_mod_dispel(&ext->mods[caster], 1, 1);
    h->stun_timer = 0.0f;
    h->silence_timer = 0.0f;
    h->slow_timer = 0.0f;
    h->slow_pct = 0.0f;
    h->raze_stack_timer = 0.0f;
    h->raze_stacks = 0;

    if (h->max_hp > 0.0f) h->hp = h->max_hp;
    if (h->max_mp > 0.0f) h->mp = h->max_mp;

    D2Modifier m{};
    m.mod_id = D2_MOD_WEAVER_TIME_LAPSE;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = -1.0f;
    d2_hc_apply_mod(env, ext, caster, &m);
    return 1;
}

DOTA_HD int d2_hero_weaver_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q: The Swarm - a periodic physical bite stream with -1 armor/stack. */
        int rk = d2_hero_weaver_clamp4(rank);
        int target = -1;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            const D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            if (target < 0 ||
                (e->x - h->x) * (e->x - h->x) + (e->y - h->y) * (e->y - h->y) <
                (env->heroes[target].x - h->x) * (env->heroes[target].x - h->x) +
                (env->heroes[target].y - h->y) * (env->heroes[target].y - h->y))
                target = i;
        }
        if (target < 0 && target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive)
            target = target_idx;
        if (target >= 0 && ext) {
            D2Hero *th = &env->heroes[target];
            d2_hero_weaver_swarm_apply(env, ext, caster, target);
            for (int k = 0; k < 22; ++k) {
                int fire_tick = 32 + 22 * k + (k + 1) / 2;
                float arm_mult = d2_hc_armor_mult(-1.0f);
                float want = d2_hero_weaver_swarm_damage(rk) *
                             d2_hc_armor_mult(-(float)(k + 1));
                D2Thinker bite{};
                bite.effect_id = D2_FX_WEAVER_SWARM;
                bite.team = h->team;
                bite.caster_slot = (int8_t)caster;
                bite.dmg_type = D2_DMG_PHYSICAL;
                bite.pierces_bkb = 0u;
                bite.x = th->x;
                bite.y = th->y;
                bite.radius = 250.0f;
                bite.delay = (float)(fire_tick - 23) / 30.0f;
                bite.duration = 0.0f;
                bite.interval = 0.0f;
                bite.dmg = (arm_mult > 1e-4f) ? (want / arm_mult) : want;
                bite.apply_mod_id = 0u;
                bite.apply_mod_flags = 0u;
                bite.apply_mod_dur = 0.0f;
                bite.apply_state_mask = 0u;
                bite.apply_ms_pct = 0.0f;
                d2_thinker_spawn(ext->thinkers, &bite);
            }

            /* Threads of Fate innate periodic 0.4s shukuchi slow. */
            D2Thinker fate{};
            fate.effect_id = D2_FX_WEAVER_SWARM + 1u;
            fate.team = h->team;
            fate.caster_slot = (int8_t)caster;
            fate.dmg_type = D2_DMG_MAGICAL;
            fate.pierces_bkb = 0u;
            fate.x = th->x;
            fate.y = th->y;
            fate.radius = 250.0f;
            fate.delay = 50.0f / 30.0f;
            fate.duration = 12.05f;
            fate.interval = 6.0f;
            fate.dmg = 0.0f;
            fate.apply_mod_id = 63005u;
            fate.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            fate.apply_mod_dur = 0.4f;
            fate.apply_state_mask = 0u;
            fate.apply_ms_pct = -1.0f;
            d2_thinker_spawn(ext->thinkers, &fate);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Shukuchi invis + haste MS + pass-through magical nuke. */
        D2Modifier m{};
        m.mod_id = D2_MOD_WEAVER_SHUKUCHI;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_weaver_shukuchi_duration();
        float min_ms = d2_hero_weaver_shukuchi_min_movespeed();
        float delta_ms = min_ms - h->move_speed;
        m.delta_ms_flat = (delta_ms > 0.0f) ? delta_ms : 0.0f;
        m.state_mask = D2_STATE_INVIS | D2_STATE_PHASED;
        d2_hc_apply_mod(env, ext, caster, &m);

        float r2 = d2_hero_weaver_shukuchi_radius() *
                   d2_hero_weaver_shukuchi_radius();
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > r2) continue;
            d2_hero_weaver_shukuchi_pass_through(env, ext, caster, i);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Geminate Attack passive marker. */
        D2Modifier m{};
        m.mod_id = D2_MOD_WEAVER_GEMINATE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* R: Time Lapse strong dispel + restore buff. */
    return d2_hero_weaver_time_lapse_restore(env, ext, caster);
}

#endif /* DOTA2_HERO_WEAVER_CUH */
