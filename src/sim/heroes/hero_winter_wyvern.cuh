#ifndef DOTA2_HERO_WINTER_WYVERN_CUH
#define DOTA2_HERO_WINTER_WYVERN_CUH

#include "hero_common.cuh"

/*
 * Winter Wyvern (npc_dota_hero_winter_wyvern, hero_id = 112) - clean-room
 * Patch 7.42 kit:
 *   Q Arctic Burn: 7/8/9/10s flying buff, +250/275/300/325 attack range,
 *       attacks apply 3s current-HP% magical burn (4/6/8/10% per second,
 *       0.5s ticks) and 15/20/25/30% slow; 29/26/23/20s CD, 100/105/110/115
 *       mana.
 *   W Splinter Blast: 1150 cast range, 500u AoE magical nuke
 *       80/160/240/320 + 27/30/33/36% slow for 4s, 6s CD, 105/115/125/135
 *       mana, 0.3s cast point.
 *   E Cold Embrace: 850/900/950/1000 ally range, 4s stun + physical
 *       immunity + HoT (32/40/48/56 + 1.5/2.5/3.5/4.5% max HP per second,
 *       0.25s ticks), 24/21/18/15s CD, 50/60/70/80 mana.
 *   R Winter's Curse: 800 cast range, 525u radius, 2s BKB-piercing stun on
 *       primary enemy and +50/65/80 attack speed taunt buff on nearby
 *       enemies, 100/90/80s CD, 150/200/250 mana, 0.3s cast point.
 */

#define D2_MOD_WW_ARCTIC_BURN_FLIGHT     11201u
#define D2_MOD_WW_ARCTIC_BURN_DEBUFF     11202u
#define D2_MOD_WW_SPLINTER_BLAST_SLOW    11203u
#define D2_MOD_WW_COLD_EMBRACE           11204u
#define D2_MOD_WW_WINTERS_CURSE          11205u
#define D2_MOD_WW_WINTERS_CURSE_TAUNT    11206u

DOTA_HD int d2_hero_winter_wyvern_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_winter_wyvern_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_winter_wyvern_arctic_burn_duration(int rank) {
    static const float v[4] = { 7.0f, 8.0f, 9.0f, 10.0f };
    return v[d2_hero_winter_wyvern_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_winter_wyvern_arctic_burn_range_bonus(int rank) {
    static const float v[4] = { 250.0f, 275.0f, 300.0f, 325.0f };
    return v[d2_hero_winter_wyvern_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_winter_wyvern_arctic_burn_damage_pct(int rank) {
    static const float v[4] = { 4.0f, 6.0f, 8.0f, 10.0f };
    return v[d2_hero_winter_wyvern_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_winter_wyvern_arctic_burn_slow_pct(int rank) {
    static const float v[4] = { 15.0f, 20.0f, 25.0f, 30.0f };
    return v[d2_hero_winter_wyvern_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_winter_wyvern_arctic_burn_dot_duration(void) {
    return 3.0f;
}

DOTA_HD float d2_hero_winter_wyvern_arctic_burn_tick_interval(void) {
    return 0.5f;
}

DOTA_HD int d2_hero_winter_wyvern_arctic_burn_max_attacks(void) {
    return 5;
}

DOTA_HD float d2_hero_winter_wyvern_splinter_blast_damage(int rank) {
    static const float v[4] = { 80.0f, 160.0f, 240.0f, 320.0f };
    return v[d2_hero_winter_wyvern_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_winter_wyvern_splinter_blast_radius(void) {
    return 500.0f;
}

DOTA_HD float d2_hero_winter_wyvern_splinter_blast_slow_pct(int rank) {
    static const float v[4] = { 27.0f, 30.0f, 33.0f, 36.0f };
    return v[d2_hero_winter_wyvern_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_winter_wyvern_splinter_blast_slow_duration(void) {
    return 4.0f;
}

DOTA_HD float d2_hero_winter_wyvern_splinter_blast_cast_range(void) {
    return 1150.0f;
}

DOTA_HD float d2_hero_winter_wyvern_cold_embrace_duration(void) {
    return 4.0f;
}

DOTA_HD float d2_hero_winter_wyvern_cold_embrace_heal_additive(int rank) {
    static const float v[4] = { 32.0f, 40.0f, 48.0f, 56.0f };
    return v[d2_hero_winter_wyvern_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_winter_wyvern_cold_embrace_heal_pct(int rank) {
    static const float v[4] = { 1.5f, 2.5f, 3.5f, 4.5f };
    return v[d2_hero_winter_wyvern_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_winter_wyvern_cold_embrace_tick_interval(void) {
    return 0.25f;
}

DOTA_HD float d2_hero_winter_wyvern_cold_embrace_cast_range(int rank) {
    static const float v[4] = { 850.0f, 900.0f, 950.0f, 1000.0f };
    return v[d2_hero_winter_wyvern_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_winter_wyvern_cold_embrace_heal_per_second(
    int rank, float target_max_hp) {
    if (target_max_hp < 0.0f) target_max_hp = 0.0f;
    return d2_hero_winter_wyvern_cold_embrace_heal_additive(rank) +
           target_max_hp * d2_hero_winter_wyvern_cold_embrace_heal_pct(rank) *
           0.01f;
}

DOTA_HD float d2_hero_winter_wyvern_winters_curse_duration(void) {
    return 2.0f;
}

DOTA_HD float d2_hero_winter_wyvern_winters_curse_radius(void) {
    return 525.0f;
}

DOTA_HD float d2_hero_winter_wyvern_winters_curse_as_bonus(int rank) {
    static const float v[3] = { 50.0f, 65.0f, 80.0f };
    return v[d2_hero_winter_wyvern_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_winter_wyvern_winters_curse_cast_range(void) {
    return 800.0f;
}

/* Apply Arctic Burn's current-HP% magical DoT + slow to one target. */
DOTA_HD int d2_hero_winter_wyvern_arctic_burn_attack(D2EnvState *env,
                                                     D2HeroExtState *ext,
                                                     int caster, int target) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) {
        return 0;
    }
    int rank = d2_hc_ability_rank(env, ext, caster, 0);
    if (rank <= 0) return 0;
    int r = d2_hero_winter_wyvern_clamp4(rank);
    float interval = d2_hero_winter_wyvern_arctic_burn_tick_interval();
    float pct = d2_hero_winter_wyvern_arctic_burn_damage_pct(r) * 0.01f;
    float hp = t->hp > 0.0f ? t->hp : t->max_hp;
    D2Modifier m{};
    m.mod_id = D2_MOD_WW_ARCTIC_BURN_DEBUFF;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    m.duration = d2_hero_winter_wyvern_arctic_burn_dot_duration();
    m.tick_interval = interval;
    m.dot_dmg = hp * pct * interval;
    m.dot_dmg_type = D2_DMG_MAGICAL;
    m.delta_ms_pct = -d2_hero_winter_wyvern_arctic_burn_slow_pct(r) * 0.01f;
    return d2_hc_apply_mod(env, ext, target, &m);
}

/* Remove Arctic Burn flight bonus and restore the caster's attack range. */
DOTA_HD int d2_hero_winter_wyvern_arctic_burn_end(D2EnvState *env,
                                                  D2HeroExtState *ext,
                                                  int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    int rank = ext ? d2_hc_ability_rank(env, ext, caster, 0) : 0;
    if (rank <= 0) return 0;
    int r = d2_hero_winter_wyvern_clamp4(rank);
    if (ext) {
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            D2Modifier *m = &ext->mods[caster].mods[i];
            if (m->active && m->mod_id == D2_MOD_WW_ARCTIC_BURN_FLIGHT) {
                m->active = 0;
                env->heroes[caster].attack_range -=
                    d2_hero_winter_wyvern_arctic_burn_range_bonus(r);
                if (env->heroes[caster].attack_range < 0.0f) {
                    env->heroes[caster].attack_range = 0.0f;
                }
                return 1;
            }
        }
    }
    return 0;
}

DOTA_HD int d2_hero_winter_wyvern_cast(D2EnvState *env, D2HeroExtState *ext,
                                       const D2MapData *map, int caster,
                                       int slot, float tx, float ty,
                                       int target_idx) {
    (void)map;
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r4 = d2_hero_winter_wyvern_clamp4(rank);
    int r3 = d2_hero_winter_wyvern_clamp3(rank);

    if (slot == 0) {
        /* Q Arctic Burn: flying/range buff; optional burn on selected target. */
        int already = 0;
        if (ext) {
            for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
                const D2Modifier *m = &ext->mods[caster].mods[i];
                if (m->active && m->mod_id == D2_MOD_WW_ARCTIC_BURN_FLIGHT) {
                    already = 1;
                    break;
                }
            }
        }
        float dur = d2_hero_winter_wyvern_arctic_burn_duration(r4);
        D2Modifier m{};
        m.mod_id = D2_MOD_WW_ARCTIC_BURN_FLIGHT;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = dur;
        m.state_mask = D2_STATE_PHASED;
        float bonus = d2_hero_winter_wyvern_arctic_burn_range_bonus(r4);
        if (!already) h->attack_range += bonus;
        d2_hc_apply_mod(env, ext, caster, &m);
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster && env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            D2Hero *t = &env->heroes[target_idx];
            float dx = t->x - h->x, dy = t->y - h->y;
            float ar = h->attack_range;
            if (dx * dx + dy * dy <= ar * ar) {
                d2_hero_winter_wyvern_arctic_burn_attack(env, ext, caster,
                                                         target_idx);
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* W Splinter Blast: AoE magical nuke + slow around primary target. */
        int primary = -1;
        float range = d2_hero_winter_wyvern_splinter_blast_cast_range();
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster && env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team != h->team) {
            D2Hero *t = &env->heroes[target_idx];
            float dx = t->x - h->x, dy = t->y - h->y;
            if (dx * dx + dy * dy <= range * range) primary = target_idx;
        } else {
            float ax = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) ? tx : h->x;
            float ay = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) ? ty : h->y;
            float best = 1e30f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                    e->team == h->team) continue;
                float hx = e->x - h->x, hy = e->y - h->y;
                if (hx * hx + hy * hy > range * range) continue;
                float ex = e->x - ax, ey = e->y - ay;
                float d2 = ex * ex + ey * ey;
                if (d2 < best) { best = d2; primary = i; }
            }
        }
        if (primary < 0) return 0;
        float cx = env->heroes[primary].x;
        float cy = env->heroes[primary].y;
        float radius = d2_hero_winter_wyvern_splinter_blast_radius();
        float rad2 = radius * radius;
        float dmg = d2_hero_winter_wyvern_splinter_blast_damage(r4);
        float slow = d2_hero_winter_wyvern_splinter_blast_slow_pct(r4) * 0.01f;
        float slow_dur = d2_hero_winter_wyvern_splinter_blast_slow_duration();
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                e->team == h->team) continue;
            float ex = e->x - cx, ey = e->y - cy;
            if (ex * ex + ey * ey > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_MAGICAL, 0);
            if (!e->alive) continue;
            D2Modifier sm{};
            sm.mod_id = D2_MOD_WW_SPLINTER_BLAST_SLOW;
            sm.caster_slot = (int8_t)caster;
            sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            sm.duration = slow_dur;
            sm.delta_ms_pct = -slow;
            d2_hc_apply_mod(env, ext, i, &sm);
        }
        return 1;
    }

    if (slot == 2) {
        /* E Cold Embrace: ally stun + physical immunity + max-HP% HoT. */
        int target = caster;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster && env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team == h->team) {
            D2Hero *t = &env->heroes[target_idx];
            float dx = t->x - h->x, dy = t->y - h->y;
            float range = d2_hero_winter_wyvern_cold_embrace_cast_range(rank);
            if (dx * dx + dy * dy > range * range) return 0;
            target = target_idx;
        }
        D2Hero *th = &env->heroes[target];
        float interval = d2_hero_winter_wyvern_cold_embrace_tick_interval();
        float hps = d2_hero_winter_wyvern_cold_embrace_heal_per_second(
            r4, th->max_hp);
        D2Modifier m{};
        m.mod_id = D2_MOD_WW_COLD_EMBRACE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_winter_wyvern_cold_embrace_duration();
        m.tick_interval = interval;
        m.dot_dmg = -(hps * interval);
        m.dot_dmg_type = D2_DMG_PURE;
        m.state_mask = D2_STATE_STUNNED | D2_STATE_INVULN;
        d2_hc_apply_mod(env, ext, target, &m);
        return 1;
    }

    /* slot == 3: Winter's Curse - BKB-piercing stun + taunt/AS on nearby. */
    int primary = -1;
    float range = d2_hero_winter_wyvern_winters_curse_cast_range();
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
        target_idx != caster && env->heroes[target_idx].alive &&
        env->heroes[target_idx].max_hp > 0.0f &&
        env->heroes[target_idx].team != h->team) {
        D2Hero *t = &env->heroes[target_idx];
        float dx = t->x - h->x, dy = t->y - h->y;
        if (dx * dx + dy * dy <= range * range) primary = target_idx;
    } else {
        float ax = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) ? tx : h->x;
        float ay = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) ? ty : h->y;
        float best = 1e30f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                e->team == h->team) continue;
            float hx = e->x - h->x, hy = e->y - h->y;
            if (hx * hx + hy * hy > range * range) continue;
            float ex = e->x - ax, ey = e->y - ay;
            float d2 = ex * ex + ey * ey;
            if (d2 < best) { best = d2; primary = i; }
        }
    }
    if (primary < 0) return 0;
    float dur = d2_hero_winter_wyvern_winters_curse_duration();
    D2Modifier stun{};
    stun.mod_id = D2_MOD_WW_WINTERS_CURSE;
    stun.caster_slot = (int8_t)caster;
    stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                 D2_MOD_FLAG_PIERCES_BKB;
    stun.duration = dur;
    stun.state_mask = D2_STATE_STUNNED;
    d2_hc_apply_mod(env, ext, primary, &stun);

    float cx = env->heroes[primary].x;
    float cy = env->heroes[primary].y;
    float radius = d2_hero_winter_wyvern_winters_curse_radius();
    float rad2 = radius * radius;
    float as_bonus = d2_hero_winter_wyvern_winters_curse_as_bonus(r3);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == caster || i == primary) continue;
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float ex = e->x - cx, ey = e->y - cy;
        if (ex * ex + ey * ey > rad2) continue;
        D2Modifier taunt{};
        taunt.mod_id = D2_MOD_WW_WINTERS_CURSE_TAUNT;
        taunt.caster_slot = (int8_t)caster;
        taunt.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                      D2_MOD_FLAG_PIERCES_BKB;
        taunt.duration = dur;
        taunt.delta_as = as_bonus;
        d2_hc_apply_mod(env, ext, i, &taunt);
    }
    return 1;
}

#endif /* DOTA2_HERO_WINTER_WYVERN_CUH */
