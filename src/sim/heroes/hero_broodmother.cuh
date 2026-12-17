#ifndef DOTA2_HERO_BROODMOTHER_CUH
#define DOTA2_HERO_BROODMOTHER_CUH

#include "hero_common.cuh"

/*
 * Broodmother (npc_dota_hero_broodmother, hero_id = 61) - Patch 7.42 kit:
 *   Q Insatiable Hunger: 8/10/12/14s self buff, +40/50/60/70 damage and
 *                       40/60/80/100% lifesteal, 70 mana, 45/40/35/30s CD.
 *   W Spin Web:         1200u web, +10/20/30/40% MS and +2/4/6/8 HP regen/s,
 *                       D2Thinker zone marker, 40 mana, 0.4s cast point.
 *   E Incapacitating Bite: passive +3/6/9/12 attack damage and attack debuff
 *                       -15/-20/-25/-30% MS, 30/40/50/60% miss for 2s.
 *   R Spawn Spiderlings: 900 range magical nuke 220/320/420, -25/-35/-45% MS
 *                       for 4s, 20s spiderling DoT mark, 100 mana, 9/8/7s CD.
 */

#define D2_MOD_BROOD_INSATIABLE_HUNGER  61001u
#define D2_MOD_BROOD_SPIN_WEB           61002u
#define D2_MOD_BROOD_INCAP_BITE         61003u
#define D2_MOD_BROOD_INCAP_BITE_ORB     61004u
#define D2_MOD_BROOD_SPIDERLINGS        61005u
#define D2_MOD_BROOD_SPIDERLINGS_SLOW   61006u
#define D2_FX_BROOD_SPIN_WEB            61011u

DOTA_HD int d2_hero_broodmother_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_broodmother_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_broodmother_insatiable_hunger_damage(int rank) {
    static const float v[4] = { 40.0f, 50.0f, 60.0f, 70.0f };
    return v[d2_hero_broodmother_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_broodmother_insatiable_hunger_lifesteal(int rank) {
    static const float v[4] = { 0.40f, 0.60f, 0.80f, 1.00f };
    return v[d2_hero_broodmother_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_broodmother_insatiable_hunger_duration(int rank) {
    static const float v[4] = { 8.0f, 10.0f, 12.0f, 14.0f };
    return v[d2_hero_broodmother_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_broodmother_insatiable_hunger_active(const D2HeroExtState *ext,
                                                         int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_BROOD_INSATIABLE_HUNGER) return 1;
    }
    return 0;
}

/* Apply lifesteal for damage dealt while Insatiable Hunger is active. */
DOTA_HD float d2_hero_broodmother_insatiable_hunger_lifesteal_heal(
        D2EnvState *env, D2HeroExtState *ext, int caster, float dealt) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES || dealt <= 0.0f) {
        return 0.0f;
    }
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_BROOD_INSATIABLE_HUNGER) {
            float pct = m->dot_dmg; /* lifesteal fraction stored inertly */
            return d2_hc_heal(env, caster, dealt * pct);
        }
    }
    return 0.0f;
}

DOTA_HD float d2_hero_broodmother_spin_web_move_speed_pct(int rank) {
    static const float v[4] = { 0.10f, 0.20f, 0.30f, 0.40f };
    return v[d2_hero_broodmother_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_broodmother_spin_web_regen(int rank) {
    static const float v[4] = { 2.0f, 4.0f, 6.0f, 8.0f };
    return v[d2_hero_broodmother_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_broodmother_spin_web_radius(void) {
    return 1200.0f;
}

DOTA_HD int d2_hero_broodmother_spin_web_apply(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (!env->heroes[caster].alive) return 0;
    int rk = d2_hero_broodmother_clamp4(rank);
    D2Modifier m{};
    m.mod_id = D2_MOD_BROOD_SPIN_WEB;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = -1.0f;
    m.tick_interval = 1.0f;
    m.dot_dmg = -d2_hero_broodmother_spin_web_regen(rk);
    m.dot_dmg_type = D2_DMG_MAGICAL;
    m.delta_ms_pct = d2_hero_broodmother_spin_web_move_speed_pct(rk);
    return d2_hc_apply_mod(env, ext, caster, &m);
}

DOTA_HD float d2_hero_broodmother_incapacitating_bite_attack_damage(int rank) {
    /* Live 7.42 attack damage bonus lands near +7 at rank 4. */
    static const float v[4] = { 2.0f, 4.0f, 6.0f, 7.0f };
    return v[d2_hero_broodmother_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_broodmother_incapacitating_bite_slow_pct(int rank) {
    static const float v[4] = { 0.15f, 0.20f, 0.25f, 0.30f };
    return v[d2_hero_broodmother_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_broodmother_incapacitating_bite_miss_chance(int rank) {
    static const float v[4] = { 0.30f, 0.40f, 0.50f, 0.60f };
    return v[d2_hero_broodmother_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_broodmother_incapacitating_bite_duration(void) {
    return 2.0f;
}

DOTA_HD int d2_hero_broodmother_incapacitating_bite_passive(D2EnvState *env,
                                                            D2HeroExtState *ext,
                                                            int caster, int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (!env->heroes[caster].alive) return 0;
    int rk = d2_hero_broodmother_clamp4(rank);
    D2Modifier m{};
    m.mod_id = D2_MOD_BROOD_INCAP_BITE;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = -1.0f;
    m.delta_dmg = d2_hero_broodmother_incapacitating_bite_attack_damage(rk);
    return d2_hc_apply_mod(env, ext, caster, &m);
}

/* Attack helper: apply Incapacitating Bite slow/miss debuff to enemy hero. */
DOTA_HD int d2_hero_broodmother_incapacitating_bite_apply(D2EnvState *env,
                                                          D2HeroExtState *ext,
                                                          int caster, int target) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES || target < 0 ||
        target >= D2_MAX_HEROES) {
        return 0;
    }
    if (!env->heroes[caster].alive) return 0;
    D2Hero *t = &env->heroes[target];
    if (!t->alive || t->max_hp <= 0.0f || t->team == env->heroes[caster].team) {
        return 0;
    }
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    int rk = d2_hero_broodmother_clamp4(rank);
    D2Modifier m{};
    m.mod_id = D2_MOD_BROOD_INCAP_BITE_ORB;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    m.duration = d2_hero_broodmother_incapacitating_bite_duration();
    m.delta_ms_pct = -d2_hero_broodmother_incapacitating_bite_slow_pct(rk);
    /* Negative evasion encodes outgoing attack miss chance (30..60%). */
    m.delta_evasion = -d2_hero_broodmother_incapacitating_bite_miss_chance(rk);
    return d2_hc_apply_mod(env, ext, target, &m);
}

DOTA_HD float d2_hero_broodmother_spawn_spiderlings_damage(int rank) {
    static const float v[3] = { 220.0f, 320.0f, 420.0f };
    return v[d2_hero_broodmother_clamp3(rank) - 1];
}

DOTA_HD int d2_hero_broodmother_spawn_spiderlings_count(int rank) {
    static const int v[3] = { 4, 5, 6 };
    return v[d2_hero_broodmother_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_broodmother_spawn_spiderlings_slow_pct(int rank) {
    static const float v[3] = { 0.25f, 0.35f, 0.45f };
    return v[d2_hero_broodmother_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_broodmother_spawn_spiderlings_slow_duration(void) {
    return 4.0f;
}

DOTA_HD float d2_hero_broodmother_spawn_spiderlings_buff_duration(void) {
    return 20.0f;
}

DOTA_HD float d2_hero_broodmother_spawn_spiderlings_range(void) {
    return 900.0f;
}

DOTA_HD float d2_hero_broodmother_spawn_spiderlings_spiderling_damage(int rank) {
    static const float v[3] = { 18.5f, 24.5f, 30.5f };
    return v[d2_hero_broodmother_clamp3(rank) - 1];
}

DOTA_HD int d2_hero_broodmother_pick_enemy(const D2EnvState *env, int caster,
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

DOTA_HD float d2_hero_broodmother_spawn_spiderlings_apply(D2EnvState *env,
                                                          D2HeroExtState *ext,
                                                          int caster, int target,
                                                          int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) {
        return 0.0f;
    }
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) {
        return 0.0f;
    }
    int rk = d2_hero_broodmother_clamp3(rank);
    int scene = (env->mode != 0);
    float dealt = 0.0f;
    if (!scene) {
        dealt = d2_hc_deal_hero_damage(env, ext, caster, target,
                                       d2_hero_broodmother_spawn_spiderlings_damage(rk),
                                       D2_DMG_MAGICAL, 0);
        if (!t->alive) return dealt;
    } else {
        float tx = t->x, ty = t->y;
        D2Thinker th{};
        th.effect_id = 61012u;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = tx;
        th.y = ty;
        th.radius = 225.0f;
        th.delay = 13.0f / 30.0f;
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = d2_hero_broodmother_spawn_spiderlings_damage(rk);
        th.apply_mod_id = 0u;
        th.apply_mod_dur = 0.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
    }

    D2Modifier slow{};
    slow.mod_id = D2_MOD_BROOD_SPIDERLINGS_SLOW;
    slow.caster_slot = (int8_t)caster;
    slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    slow.duration = d2_hero_broodmother_spawn_spiderlings_slow_duration();
    slow.delta_ms_pct = -d2_hero_broodmother_spawn_spiderlings_slow_pct(rk);
    d2_hc_apply_mod(env, ext, target, &slow);

    float count = (float)d2_hero_broodmother_spawn_spiderlings_count(rk);
    float spider_dmg = d2_hero_broodmother_spawn_spiderlings_spiderling_damage(rk);
    D2Modifier mark{};
    mark.mod_id = D2_MOD_BROOD_SPIDERLINGS;
    mark.caster_slot = (int8_t)caster;
    mark.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    mark.duration = d2_hero_broodmother_spawn_spiderlings_buff_duration();
    mark.tick_interval = 1.0f;
    mark.dot_dmg = scene ? 0.0f : (count * spider_dmg * 0.5f);
    mark.dot_dmg_type = D2_DMG_MAGICAL;
    d2_hc_apply_mod(env, ext, target, &mark);
    return dealt;
}

DOTA_HD int d2_hero_broodmother_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q: Insatiable Hunger self buff. */
        int rk = d2_hero_broodmother_clamp4(rank);
        D2Modifier m{};
        m.mod_id = D2_MOD_BROOD_INSATIABLE_HUNGER;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_broodmother_insatiable_hunger_duration(rk);
        m.delta_dmg = d2_hero_broodmother_insatiable_hunger_damage(rk);
        m.dot_dmg = d2_hero_broodmother_insatiable_hunger_lifesteal(rk);
        m.dot_dmg_type = D2_DMG_MAGICAL;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 1) {
        /* W: Spin Web zone D2Thinker + self MS/regen buff. */
        int rk = d2_hero_broodmother_clamp4(rank);
        float wx = tx, wy = ty;
        if (fabsf(wx) < 1e-4f && fabsf(wy) < 1e-4f) {
            wx = h->x;
            wy = h->y;
        }
        d2_hero_broodmother_spin_web_apply(env, ext, caster, rk);
        D2Thinker t{};
        t.effect_id = D2_FX_BROOD_SPIN_WEB;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = wx;
        t.y = wy;
        t.radius = d2_hero_broodmother_spin_web_radius();
        t.delay = 0.0f;
        t.duration = 3600.0f;
        t.interval = 1.0f;
        t.dmg = 0.0f;
        t.apply_mod_id = D2_MOD_BROOD_SPIN_WEB;
        t.apply_mod_flags = 0u;
        t.apply_mod_dur = 0.0f; /* marker only; self buff applied above */
        t.apply_state_mask = 0u;
        t.apply_ms_pct = d2_hero_broodmother_spin_web_move_speed_pct(rk);
        d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 2) {
        /* E: Incapacitating Bite passive marker. */
        return d2_hero_broodmother_incapacitating_bite_passive(env, ext, caster, rank);
    }

    /* R: Spawn Spiderlings magical nuke + slow + spiderling DoT. */
    int tgt = d2_hero_broodmother_pick_enemy(env, caster, target_idx, tx, ty,
                                             d2_hero_broodmother_spawn_spiderlings_range());
    if (tgt < 0) return 0;
    d2_hero_broodmother_spawn_spiderlings_apply(env, ext, caster, tgt, rank);
    return 1;
}

#endif /* DOTA2_HERO_BROODMOTHER_CUH */
