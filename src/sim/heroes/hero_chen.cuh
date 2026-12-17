#ifndef DOTA2_HERO_CHEN_CUH
#define DOTA2_HERO_CHEN_CUH

#include "hero_common.cuh"

/*
 * Chen (npc_dota_hero_chen, hero_id = 66) - Patch 7.42 kit:
 *   Q Penitence: 800 range, 60/120/180/240 pure damage, -12/-18/-24/-30% MS
 *                for 5/6/7/8s, allied +20/40/60/80 AS against target,
 *                80/90/100/110 mana, 20/17/14/11s CD, 0.3s cast point.
 *   W Holy Persuasion: 600 range ally buff +2/4/6/8 armor and +10/20/30/40
 *                damage, 110/130/150/170 mana, 15s CD, 0.3s cast point.
 *   E Divine Favor: 1200 aura/active ally buff +5/10/15/20 armor, +5/10/15/20%
 *                heal amp and 1.5/3/4.5/6 HP/s for 6s, 75 mana,
 *                20/18/16/14s CD, 0.2s cast point.
 *   R Hand of God: global allied heal 200/300/400 + 20/30/40 HP/s for 10s,
 *                200/300/400 mana, 150/130/110s CD, 0.3s cast point.
 */

#define D2_MOD_CHEN_PENITENCE         57901u
#define D2_MOD_CHEN_PENITENCE_SELF    57902u
#define D2_MOD_CHEN_HOLY_PERSUASION   57903u
#define D2_MOD_CHEN_DIVINE_FAVOR      57904u
#define D2_MOD_CHEN_HAND_OF_GOD       57905u

DOTA_HD int d2_hero_chen_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_chen_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD int d2_hero_chen_pick_enemy(const D2EnvState *env, int caster,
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

DOTA_HD int d2_hero_chen_pick_ally(const D2EnvState *env, int caster,
                                   int target_idx) {
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES) {
        const D2Hero *a = &env->heroes[target_idx];
        if (a->alive && a->max_hp > 0.0f &&
            a->team == env->heroes[caster].team) {
            return target_idx;
        }
    }
    return caster;
}

DOTA_HD float d2_hero_chen_penitence_damage(int rank) {
    static const float v[4] = { 60.0f, 120.0f, 180.0f, 240.0f };
    return v[d2_hero_chen_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chen_penitence_duration(int rank) {
    static const float v[4] = { 5.0f, 6.0f, 7.0f, 8.0f };
    return v[d2_hero_chen_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chen_penitence_slow_pct(int rank) {
    static const float v[4] = { 0.12f, 0.18f, 0.24f, 0.30f };
    return v[d2_hero_chen_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chen_penitence_bonus_attack_speed(int rank) {
    static const float v[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
    return v[d2_hero_chen_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chen_penitence_range(void) {
    return 800.0f;
}

DOTA_HD float d2_hero_chen_holy_persuasion_bonus_armor(int rank) {
    static const float v[4] = { 2.0f, 4.0f, 6.0f, 8.0f };
    return v[d2_hero_chen_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chen_holy_persuasion_bonus_damage(int rank) {
    static const float v[4] = { 10.0f, 20.0f, 30.0f, 40.0f };
    return v[d2_hero_chen_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_chen_holy_persuasion_max_units(int rank) {
    static const int v[4] = { 1, 2, 3, 4 };
    return v[d2_hero_chen_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chen_divine_favor_bonus_armor(int rank) {
    static const float v[4] = { 5.0f, 10.0f, 15.0f, 20.0f };
    return v[d2_hero_chen_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chen_divine_favor_heal_amp_pct(int rank) {
    static const float v[4] = { 0.05f, 0.10f, 0.15f, 0.20f };
    return v[d2_hero_chen_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chen_divine_favor_heal_rate(int rank) {
    static const float v[4] = { 1.5f, 3.0f, 4.5f, 6.0f };
    return v[d2_hero_chen_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_chen_divine_favor_duration(void) {
    return 6.0f;
}

DOTA_HD float d2_hero_chen_divine_favor_aura_radius(void) {
    return 1200.0f;
}

DOTA_HD float d2_hero_chen_divine_favor_heal_amp(const D2HeroExtState *ext,
                                                  int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_CHEN_DIVINE_FAVOR) {
            int rank = (int)(m->delta_armor / 5.0f + 0.5f);
            if (rank < 1) rank = 1;
            if (rank > 4) rank = 4;
            return d2_hero_chen_divine_favor_heal_amp_pct(rank);
        }
    }
    return 0.0f;
}

/* Heal helper applying Divine Favor heal amplification when active. */
DOTA_HD float d2_hero_chen_divine_favor_heal(D2EnvState *env,
                                              D2HeroExtState *ext,
                                              int target, float base_heal) {
    if (!env || base_heal <= 0.0f) return 0.0f;
    float amp = d2_hero_chen_divine_favor_heal_amp(ext, target);
    return d2_hc_heal(env, target, base_heal * (1.0f + amp));
}

DOTA_HD float d2_hero_chen_hand_of_god_heal(int rank) {
    static const float v[3] = { 200.0f, 300.0f, 400.0f };
    return v[d2_hero_chen_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_chen_hand_of_god_heal_per_second(int rank) {
    static const float v[3] = { 20.0f, 30.0f, 40.0f };
    return v[d2_hero_chen_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_chen_hand_of_god_hot_duration(void) {
    return 10.0f;
}

/* Apply Divine Favor armor/HoT buff to allies around caster (aura radius). */
DOTA_HD int d2_hero_chen_divine_favor_aura_apply(D2EnvState *env,
                                                  D2HeroExtState *ext,
                                                  int caster, int rank) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (!env->heroes[caster].alive) return 0;
    int rk = d2_hero_chen_clamp4(rank);
    float rad = d2_hero_chen_divine_favor_aura_radius();
    float rad2 = rad * rad;
    int n = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *a = &env->heroes[i];
        if (!a->alive || a->max_hp <= 0.0f ||
            a->team != env->heroes[caster].team) {
            continue;
        }
        float dx = a->x - env->heroes[caster].x;
        float dy = a->y - env->heroes[caster].y;
        if (dx * dx + dy * dy > rad2) continue;
        D2Modifier m{};
        m.mod_id = D2_MOD_CHEN_DIVINE_FAVOR;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_chen_divine_favor_duration();
        m.tick_interval = 1.0f;
        m.dot_dmg = -d2_hero_chen_divine_favor_heal_rate(rk);
        m.dot_dmg_type = D2_DMG_MAGICAL;
        m.delta_armor = d2_hero_chen_divine_favor_bonus_armor(rk);
        if (d2_hc_apply_mod(env, ext, i, &m)) ++n;
    }
    return n;
}

DOTA_HD int d2_hero_chen_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q: Penitence pure damage + target slow + allied AS buff. */
        int rk = d2_hero_chen_clamp4(rank);
        int tgt = d2_hero_chen_pick_enemy(env, caster, target_idx, tx, ty,
                                          d2_hero_chen_penitence_range());
        if (tgt < 0) return 0;
        d2_hc_deal_hero_damage(env, ext, caster, tgt,
                               d2_hero_chen_penitence_damage(rk),
                               D2_DMG_PURE, 0);
        D2Hero *t = &env->heroes[tgt];
        if (!t->alive) return 1;
        float dur = d2_hero_chen_penitence_duration(rk);

        D2Modifier debuff{};
        debuff.mod_id = D2_MOD_CHEN_PENITENCE;
        debuff.caster_slot = (int8_t)caster;
        debuff.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        debuff.duration = dur;
        debuff.delta_ms_pct = -d2_hero_chen_penitence_slow_pct(rk);
        d2_hc_apply_mod(env, ext, tgt, &debuff);

        /* Allied attackers within 800u of the marked target gain AS. */
        float r2 = d2_hero_chen_penitence_range() *
                   d2_hero_chen_penitence_range();
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *a = &env->heroes[i];
            if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
            float dx = a->x - t->x, dy = a->y - t->y;
            if (dx * dx + dy * dy > r2) continue;
            D2Modifier buff{};
            buff.mod_id = D2_MOD_CHEN_PENITENCE_SELF;
            buff.caster_slot = (int8_t)caster;
            buff.flags = 0u;
            buff.duration = dur;
            buff.delta_as = d2_hero_chen_penitence_bonus_attack_speed(rk);
            d2_hc_apply_mod(env, ext, i, &buff);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Holy Persuasion ally armor/damage buff. */
        int rk = d2_hero_chen_clamp4(rank);
        int ally = d2_hero_chen_pick_ally(env, caster, target_idx);
        D2Modifier m{};
        m.mod_id = D2_MOD_CHEN_HOLY_PERSUASION;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.delta_armor = d2_hero_chen_holy_persuasion_bonus_armor(rk);
        m.delta_dmg = d2_hero_chen_holy_persuasion_bonus_damage(rk);
        return d2_hc_apply_mod(env, ext, ally, &m);
    }

    if (slot == 2) {
        /* E: Divine Favor active/aura ally armor + heal amp + HoT. */
        int rk = d2_hero_chen_clamp4(rank);
        int n = d2_hero_chen_divine_favor_aura_apply(env, ext, caster, rk);
        int ally = d2_hero_chen_pick_ally(env, caster, target_idx);
        if (ally != caster) {
            D2Modifier m{};
            m.mod_id = D2_MOD_CHEN_DIVINE_FAVOR;
            m.caster_slot = (int8_t)caster;
            m.flags = 0u;
            m.duration = d2_hero_chen_divine_favor_duration();
            m.tick_interval = 1.0f;
            m.dot_dmg = -d2_hero_chen_divine_favor_heal_rate(rk);
            m.dot_dmg_type = D2_DMG_MAGICAL;
            m.delta_armor = d2_hero_chen_divine_favor_bonus_armor(rk);
            if (d2_hc_apply_mod(env, ext, ally, &m)) ++n;
        }
        (void)n;
        return 1;
    }

    /* R: Hand of God global allied hero heal + HoT. */
    int rk = d2_hero_chen_clamp3(rank);
    float instant = d2_hero_chen_hand_of_god_heal(rk);
    float hps = d2_hero_chen_hand_of_god_heal_per_second(rk);
    float dur = d2_hero_chen_hand_of_god_hot_duration();
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *a = &env->heroes[i];
        if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
        d2_hc_heal(env, i, instant);
        D2Modifier hot{};
        hot.mod_id = D2_MOD_CHEN_HAND_OF_GOD;
        hot.caster_slot = (int8_t)caster;
        hot.flags = 0u;
        hot.duration = dur;
        hot.tick_interval = 1.0f;
        hot.dot_dmg = -hps;
        hot.dot_dmg_type = D2_DMG_MAGICAL;
        d2_hc_apply_mod(env, ext, i, &hot);
    }
    return 1;
}

#endif /* DOTA2_HERO_CHEN_CUH */
