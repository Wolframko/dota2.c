#ifndef DOTA2_HERO_VISAGE_CUH
#define DOTA2_HERO_VISAGE_CUH

#include "hero_common.cuh"

/*
 * Visage (npc_dota_hero_visage, hero_id = 92) - clean-room Patch 7.42:
 *   Q Grave Chill: 625 range, 5s, steals 40/50/60/70 AS and 12/18/24/30%
 *       move speed as self buff + enemy debuff.
 *   W Soul Assumption: 1000 range, 20 base + 70 per soul charge magic,
 *       3/4/5/6 max charges, 6s charge duration, 4s CD.
 *   E Gravekeeper's Cloak: 4 layers, 8/12/16/20% damage reduction per layer
 *       (max 32/48/64/80%), 40 minimum damage, 4-7s recovery.
 *   R Summon Familiars / Stone Form: 2 familiars (450/600/750 HP,
 *       25/50/75 damage), stone-form 0.55s delayed 375u AoE stun
 *       60/100/140 magic + 0.8/1.0/1.2s stun.
 */

#define D2_MOD_VISAGE_GRAVE_CHILL_BUFF   9201u
#define D2_MOD_VISAGE_GRAVE_CHILL_DEBUFF 9202u
#define D2_MOD_VISAGE_SOUL_ASSUMPTION    9203u
#define D2_MOD_VISAGE_GRAVEKEEPERS_CLOAK 9204u
#define D2_MOD_VISAGE_SUMMON_FAMILIARS   9205u
#define D2_MOD_VISAGE_STONE_STUN         9206u
#define D2_FX_VISAGE_STONE_FORM          9211u

DOTA_HD int d2_hero_visage_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_visage_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_visage_grave_chill_as_bonus(int rank) {
    static const float v[4] = { 40.0f, 50.0f, 60.0f, 70.0f };
    return v[d2_hero_visage_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_visage_grave_chill_ms_pct(int rank) {
    static const float v[4] = { 0.12f, 0.18f, 0.24f, 0.30f };
    return v[d2_hero_visage_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_visage_grave_chill_duration(int rank) {
    (void)rank;
    return 5.0f;
}

DOTA_HD float d2_hero_visage_grave_chill_range(int rank) {
    (void)rank;
    return 625.0f;
}

DOTA_HD float d2_hero_visage_soul_assumption_base_damage(int rank) {
    (void)rank;
    return 20.0f;
}

DOTA_HD float d2_hero_visage_soul_assumption_charge_damage(int rank) {
    (void)rank;
    return 70.0f;
}

DOTA_HD int d2_hero_visage_soul_assumption_max_charges(int rank) {
    static const int v[4] = { 3, 4, 5, 6 };
    return v[d2_hero_visage_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_visage_soul_assumption_stack_duration(int rank) {
    (void)rank;
    return 6.0f;
}

DOTA_HD float d2_hero_visage_soul_assumption_cast_range(int rank) {
    (void)rank;
    return 1000.0f;
}

DOTA_HD float d2_hero_visage_soul_assumption_radius(int rank) {
    (void)rank;
    return 1800.0f;
}

DOTA_HD float d2_hero_visage_soul_assumption_damage(int rank, int charges) {
    int r = d2_hero_visage_clamp4(rank);
    int max_c = d2_hero_visage_soul_assumption_max_charges(r);
    if (charges < 0) charges = 0;
    if (charges > max_c) charges = max_c;
    return d2_hero_visage_soul_assumption_base_damage(r) +
           d2_hero_visage_soul_assumption_charge_damage(r) * (float)charges;
}

DOTA_HD int d2_hero_visage_soul_assumption_charges(const D2HeroExtState *ext,
                                                   int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_VISAGE_SOUL_ASSUMPTION) {
            return (int)m->stacks;
        }
    }
    return 0;
}

DOTA_HD int d2_hero_visage_soul_assumption_add_charge(D2EnvState *env,
                                                      D2HeroExtState *ext,
                                                      int caster, int amount) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (!env->heroes[caster].alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 1);
    if (rank <= 0) return 0;
    int r = d2_hero_visage_clamp4(rank);
    int limit = d2_hero_visage_soul_assumption_max_charges(r);
    D2Modifier *found = 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_VISAGE_SOUL_ASSUMPTION) {
            found = m;
            break;
        }
    }
    if (!found) {
        D2Modifier m{};
        m.mod_id = D2_MOD_VISAGE_SOUL_ASSUMPTION;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.stacks = 0;
        m.max_stacks = (uint8_t)limit;
        d2_hc_apply_mod(env, ext, caster, &m);
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            D2Modifier *cand = &ext->mods[caster].mods[i];
            if (cand->active && cand->mod_id == D2_MOD_VISAGE_SOUL_ASSUMPTION) {
                found = cand;
                break;
            }
        }
        if (!found) return 0;
        found->stacks = 0;
        found->max_stacks = (uint8_t)limit;
    }
    int cur = (int)found->stacks + amount;
    if (cur < 0) cur = 0;
    if (cur > limit) cur = limit;
    found->stacks = (uint8_t)cur;
    found->max_stacks = (uint8_t)limit;
    found->duration = -1.0f;
    found->remaining = -1.0f;
    return cur;
}

DOTA_HD float d2_hero_visage_gravekeepers_cloak_per_layer(int rank) {
    static const float v[4] = { 0.08f, 0.12f, 0.16f, 0.20f };
    return v[d2_hero_visage_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_visage_gravekeepers_cloak_max_layers(int rank) {
    (void)rank;
    return 4;
}

DOTA_HD float d2_hero_visage_gravekeepers_cloak_max_reduction(int rank) {
    int r = d2_hero_visage_clamp4(rank);
    return d2_hero_visage_gravekeepers_cloak_per_layer(r) *
           (float)d2_hero_visage_gravekeepers_cloak_max_layers(r);
}

DOTA_HD float d2_hero_visage_gravekeepers_cloak_damage_reduction(int rank,
                                                                 int layers) {
    int max_l = d2_hero_visage_gravekeepers_cloak_max_layers(rank);
    if (layers < 0) layers = 0;
    if (layers > max_l) layers = max_l;
    return d2_hero_visage_gravekeepers_cloak_per_layer(rank) * (float)layers;
}

DOTA_HD float d2_hero_visage_gravekeepers_cloak_mitigate(int rank, int layers,
                                                         float raw_dmg) {
    if (raw_dmg <= 0.0f) return 0.0f;
    float red = d2_hero_visage_gravekeepers_cloak_damage_reduction(rank, layers);
    return raw_dmg * (1.0f - red);
}

DOTA_HD int d2_hero_visage_gravekeepers_cloak_layers(const D2HeroExtState *ext,
                                                     int hero) {
    if (!ext || hero < 0 || hero >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == D2_MOD_VISAGE_GRAVEKEEPERS_CLOAK) {
            return (int)m->stacks;
        }
    }
    return 0;
}

DOTA_HD float d2_hero_visage_gravekeepers_cloak_mitigate_current(
    const D2EnvState *env, const D2HeroExtState *ext, int caster,
    int target, float raw_dmg) {
    if (!env || !ext || raw_dmg <= 0.0f) return raw_dmg;
    if (caster < 0 || caster >= D2_MAX_HEROES) return raw_dmg;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return raw_dmg;
    int layers = d2_hero_visage_gravekeepers_cloak_layers(ext, target);
    return d2_hero_visage_gravekeepers_cloak_mitigate(rank, layers, raw_dmg);
}

DOTA_HD int d2_hero_visage_gravekeepers_cloak_recovery_time(int rank) {
    static const int v[4] = { 7, 6, 5, 4 };
    return v[d2_hero_visage_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_visage_gravekeepers_cloak_minimum_damage(int rank) {
    (void)rank;
    return 40.0f;
}

DOTA_HD int d2_hero_visage_summon_familiars_count(int rank) {
    (void)rank;
    return 2;
}

DOTA_HD float d2_hero_visage_summon_familiars_hp(int rank) {
    static const float v[3] = { 450.0f, 600.0f, 750.0f };
    return v[d2_hero_visage_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_visage_summon_familiars_damage(int rank) {
    static const float v[3] = { 25.0f, 50.0f, 75.0f };
    return v[d2_hero_visage_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_visage_summon_familiars_armor(int rank) {
    static const float v[3] = { 2.0f, 3.0f, 4.0f };
    return v[d2_hero_visage_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_visage_summon_familiars_stone_delay(int rank) {
    (void)rank;
    return 0.55f;
}

DOTA_HD float d2_hero_visage_summon_familiars_stone_radius(int rank) {
    (void)rank;
    return 375.0f;
}

DOTA_HD float d2_hero_visage_summon_familiars_stone_damage(int rank) {
    static const float v[3] = { 60.0f, 100.0f, 140.0f };
    return v[d2_hero_visage_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_visage_summon_familiars_stone_stun(int rank) {
    static const float v[3] = { 0.8f, 1.0f, 1.2f };
    return v[d2_hero_visage_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_visage_summon_familiars_stone_duration(int rank) {
    (void)rank;
    return 6.0f;
}

DOTA_HD float d2_hero_visage_summon_familiars_stone_hp_regen(int rank) {
    static const float v[3] = { 150.0f, 175.0f, 200.0f };
    return v[d2_hero_visage_clamp3(rank) - 1];
}

DOTA_HD int d2_hero_visage_pick_enemy(const D2EnvState *env, int caster,
                                      int target_idx, float tx, float ty,
                                      float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        const D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            float dx = cand->x - h->x, dy = cand->y - h->y;
            if (max_range <= 0.0f || dx * dx + dy * dy <= max_range * max_range) {
                return target_idx;
            }
        }
    }
    float px = tx, py = ty;
    if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
        px = h->x;
        py = h->y;
    }
    int best = -1;
    float best_d2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x, cdy = e->y - h->y;
        if (max_range > 0.0f && cdx * cdx + cdy * cdy > max_range * max_range) continue;
        float dx = e->x - px, dy = e->y - py;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD int d2_hero_visage_cast(D2EnvState *env, D2HeroExtState *ext,
                                const D2MapData *map, int caster,
                                int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q Grave Chill: MS/AS steal buff + debuff. */
        int r = d2_hero_visage_clamp4(rank);
        int target = d2_hero_visage_pick_enemy(env, caster, target_idx, tx, ty,
                                               d2_hero_visage_grave_chill_range(r));
        if (target < 0) return 0;
        float dur = d2_hero_visage_grave_chill_duration(r);
        float as_b = d2_hero_visage_grave_chill_as_bonus(r);
        float ms_p = d2_hero_visage_grave_chill_ms_pct(r);
        D2Modifier buff{};
        buff.mod_id = D2_MOD_VISAGE_GRAVE_CHILL_BUFF;
        buff.caster_slot = (int8_t)caster;
        buff.flags = 0u;
        buff.duration = dur;
        buff.delta_as = as_b;
        buff.delta_ms_pct = ms_p;
        d2_hc_apply_mod(env, ext, caster, &buff);

        D2Modifier debuff{};
        debuff.mod_id = D2_MOD_VISAGE_GRAVE_CHILL_DEBUFF;
        debuff.caster_slot = (int8_t)caster;
        debuff.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        debuff.duration = dur;
        debuff.delta_as = -as_b;
        debuff.delta_ms_pct = -ms_p;
        d2_hc_apply_mod(env, ext, target, &debuff);
        return 1;
    }

    if (slot == 1) {
        /* W Soul Assumption: charge-scaled magic nuke, consumes charges. */
        int r = d2_hero_visage_clamp4(rank);
        int target = d2_hero_visage_pick_enemy(env, caster, target_idx, tx, ty,
                                               d2_hero_visage_soul_assumption_cast_range(r));
        if (target < 0) return 0;
        D2Modifier *marker = 0;
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            D2Modifier *m = &ext->mods[caster].mods[i];
            if (m->active && m->mod_id == D2_MOD_VISAGE_SOUL_ASSUMPTION) {
                marker = m;
                break;
            }
        }
        int charges = marker ? (int)marker->stacks : 0;
        if (!marker) {
            D2Modifier m{};
            m.mod_id = D2_MOD_VISAGE_SOUL_ASSUMPTION;
            m.caster_slot = (int8_t)caster;
            m.flags = 0u;
            m.duration = -1.0f;
            m.stacks = 0;
            m.max_stacks = (uint8_t)d2_hero_visage_soul_assumption_max_charges(r);
            d2_hc_apply_mod(env, ext, caster, &m);
            for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
                D2Modifier *cand = &ext->mods[caster].mods[i];
                if (cand->active && cand->mod_id == D2_MOD_VISAGE_SOUL_ASSUMPTION) {
                    marker = cand;
                    break;
                }
            }
            if (marker) {
                marker->stacks = 0;
                marker->max_stacks = (uint8_t)d2_hero_visage_soul_assumption_max_charges(r);
            }
        }
        float raw = d2_hero_visage_soul_assumption_damage(r, charges);
        d2_hc_deal_hero_damage(env, ext, caster, target, raw, D2_DMG_MAGICAL, 0);
        if (marker) {
            marker->stacks = 0;
            marker->duration = -1.0f;
            marker->remaining = -1.0f;
        }
        return 1;
    }

    if (slot == 2) {
        /* E Gravekeeper's Cloak: passive 4-layer damage reduction marker. */
        int r = d2_hero_visage_clamp4(rank);
        int layers = d2_hero_visage_gravekeepers_cloak_max_layers(r);
        D2Modifier m{};
        m.mod_id = D2_MOD_VISAGE_GRAVEKEEPERS_CLOAK;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.stacks = (uint8_t)layers;
        m.max_stacks = (uint8_t)layers;
        m.delta_armor = 0.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* R Summon Familiars: 2 familiars + stone-form delayed AoE stun burst. */
    int r = d2_hero_visage_clamp3(rank);
    int count = d2_hero_visage_summon_familiars_count(r);
    D2Modifier fam{};
    fam.mod_id = D2_MOD_VISAGE_SUMMON_FAMILIARS;
    fam.caster_slot = (int8_t)caster;
    fam.flags = 0u;
    fam.duration = -1.0f;
    fam.stacks = (uint8_t)count;
    fam.max_stacks = (uint8_t)count;
    d2_hc_apply_mod(env, ext, caster, &fam);

    float cx = tx, cy = ty;
    if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            cx = env->heroes[target_idx].x;
            cy = env->heroes[target_idx].y;
        } else {
            cx = h->x;
            cy = h->y;
        }
    }
    D2Thinker th{};
    th.effect_id = D2_FX_VISAGE_STONE_FORM;
    th.team = h->team;
    th.caster_slot = (int8_t)caster;
    th.dmg_type = D2_DMG_MAGICAL;
    th.pierces_bkb = 0;
    th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
    th.x = cx;
    th.y = cy;
    th.radius = d2_hero_visage_summon_familiars_stone_radius(r);
    th.delay = d2_hero_visage_summon_familiars_stone_delay(r);
    th.duration = 0.0f;
    th.interval = 0.0f;
    th.dmg = d2_hero_visage_summon_familiars_stone_damage(r);
    th.apply_mod_id = D2_MOD_VISAGE_STONE_STUN;
    th.apply_mod_dur = d2_hero_visage_summon_familiars_stone_stun(r);
    th.apply_state_mask = D2_STATE_STUNNED;
    th.apply_ms_pct = 0.0f;
    d2_thinker_spawn(ext->thinkers, &th);
    return 1;
}

#endif /* DOTA2_HERO_VISAGE_CUH */
