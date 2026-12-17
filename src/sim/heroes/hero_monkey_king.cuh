#ifndef DOTA2_HERO_MONKEY_KING_CUH
#define DOTA2_HERO_MONKEY_KING_CUH

#include "hero_common.cuh"

/*
 * Monkey King (npc_dota_hero_monkey_king, hero_id = 114) - clean-room
 * Patch 7.42 kit:
 *   Q Boundless Strike: 1100u D2LinearWave physical crit 120/130/140/150%
 *       + 25/50/75/100 flat damage, 150u width, 0.75/1.0/1.25/1.5s stun,
 *       24/20/16/12s CD, 85/90/95/100 mana, 0.4s cast point.
 *   W Tree Dance / Primal Spring: leap up to 1000u, 375u landing AoE
 *       140/210/280/350 magical + 20/40/60/80% slow for 3s, 0.9/0.6/0.3/0s
 *       recharge (Tree Dance), 0.2s cast point.
 *   E Jingu Mastery: passive 4-hit counter (5.5/7/8.5/10s), grants 4-charge
 *       35s buff for +30/80/130/180 physical damage and 20/40/60/80%
 *       lifesteal; primal spring point cast also available at 800 range
 *       for 110/200/290/380 magical + 30/40/50/60% slow for 4s.
 *   R Wukong's Command: 625 cast range, 300u periodic physical AoE
 *       D2Thinker for 14s + self +15/20/25 armor, 100/90/80s CD, 100 mana,
 *       1.0s cast point.
 */

#define D2_MOD_MK_BOUNDLESS_STUN         11401u
#define D2_MOD_MK_TREE_DANCE             11402u
#define D2_MOD_MK_PRIMAL_SPRING_SLOW     11403u
#define D2_MOD_MK_JINGU_PASSIVE          11404u
#define D2_MOD_MK_JINGU_COUNTER          11405u
#define D2_MOD_MK_JINGU_BUFF             11406u
#define D2_MOD_MK_WUKONGS_COMMAND        11407u
#define D2_FX_MK_BOUNDLESS_STRIKE        11411u
#define D2_FX_MK_WUKONGS_COMMAND         11412u

DOTA_HD int d2_hero_monkey_king_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_monkey_king_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_monkey_king_boundless_crit_mult(int rank) {
    static const float v[4] = { 1.2f, 1.3f, 1.4f, 1.5f };
    return v[d2_hero_monkey_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_monkey_king_boundless_flat_damage(int rank) {
    static const float v[4] = { 25.0f, 50.0f, 75.0f, 100.0f };
    return v[d2_hero_monkey_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_monkey_king_boundless_damage(int rank,
                                                   float attack_dmg) {
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    return attack_dmg * d2_hero_monkey_king_boundless_crit_mult(rank) +
           d2_hero_monkey_king_boundless_flat_damage(rank);
}

DOTA_HD float d2_hero_monkey_king_boundless_stun(int rank) {
    static const float v[4] = { 0.75f, 1.0f, 1.25f, 1.5f };
    return v[d2_hero_monkey_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_monkey_king_boundless_range(void) {
    return 1100.0f;
}

DOTA_HD float d2_hero_monkey_king_boundless_radius(void) {
    return 150.0f;
}

DOTA_HD float d2_hero_monkey_king_tree_dance_range(void) {
    return 1000.0f;
}

DOTA_HD float d2_hero_monkey_king_tree_dance_damage(int rank) {
    static const float v[4] = { 140.0f, 210.0f, 280.0f, 350.0f };
    return v[d2_hero_monkey_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_monkey_king_tree_dance_slow_pct(int rank) {
    static const float v[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
    return v[d2_hero_monkey_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_monkey_king_tree_dance_radius(void) {
    return 375.0f;
}

DOTA_HD float d2_hero_monkey_king_tree_dance_duration(void) {
    return 3.0f;
}

DOTA_HD float d2_hero_monkey_king_primal_spring_damage(int rank) {
    static const float v[4] = { 110.0f, 200.0f, 290.0f, 380.0f };
    return v[d2_hero_monkey_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_monkey_king_primal_spring_slow_pct(int rank) {
    static const float v[4] = { 30.0f, 40.0f, 50.0f, 60.0f };
    return v[d2_hero_monkey_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_monkey_king_primal_spring_duration(void) {
    return 4.0f;
}

DOTA_HD float d2_hero_monkey_king_primal_spring_radius(void) {
    return 375.0f;
}

DOTA_HD float d2_hero_monkey_king_primal_spring_range(void) {
    return 800.0f;
}

DOTA_HD int d2_hero_monkey_king_jingu_required_hits(void) {
    return 4;
}

DOTA_HD float d2_hero_monkey_king_jingu_bonus_damage(int rank) {
    static const float v[4] = { 30.0f, 80.0f, 130.0f, 180.0f };
    return v[d2_hero_monkey_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_monkey_king_jingu_lifesteal_pct(int rank) {
    static const float v[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
    return v[d2_hero_monkey_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_monkey_king_jingu_counter_duration(int rank) {
    static const float v[4] = { 5.5f, 7.0f, 8.5f, 10.0f };
    return v[d2_hero_monkey_king_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_monkey_king_jingu_buff_duration(void) {
    return 35.0f;
}

DOTA_HD int d2_hero_monkey_king_jingu_buff_stacks(const D2HeroExtState *ext,
                                                  int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_MK_JINGU_BUFF) {
            return (int)m->stacks;
        }
    }
    return 0;
}

DOTA_HD float d2_hero_monkey_king_wukongs_command_bonus_armor(int rank) {
    static const float v[3] = { 15.0f, 20.0f, 25.0f };
    return v[d2_hero_monkey_king_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_monkey_king_wukongs_command_duration(void) {
    return 14.0f;
}

DOTA_HD float d2_hero_monkey_king_wukongs_command_radius(void) {
    return 300.0f;
}

DOTA_HD float d2_hero_monkey_king_wukongs_command_interval(void) {
    return 0.25f;
}

DOTA_HD float d2_hero_monkey_king_wukongs_command_range(void) {
    return 625.0f;
}

/*
 * Jingu Mastery attack helper: normal attacks build a 4-hit counter on the
 * target; the 4th hit grants a 4-charge 35s buff. Charged attacks add flat
 * bonus physical damage and heal for the lifesteal percentage of damage dealt.
 * Returns post-mitigation physical damage dealt by this hit.
 */
DOTA_HD float d2_hero_monkey_king_jingu_attack(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, int target,
                                               float attack_dmg) {
    if (!env || !ext) return 0.0f;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) {
        return 0.0f;
    }
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    int r = d2_hero_monkey_king_clamp4(rank);
    float base = attack_dmg > 0.0f ? attack_dmg : h->base_dmg;

    int buff_idx = -1;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_MK_JINGU_BUFF) {
            buff_idx = i;
            break;
        }
    }
    if (buff_idx >= 0) {
        float raw = base + d2_hero_monkey_king_jingu_bonus_damage(r);
        float dealt = d2_hc_deal_hero_damage(env, ext, caster, target, raw,
                                             D2_DMG_PHYSICAL, 0);
        if (dealt > 0.0f) {
            float heal = dealt * d2_hero_monkey_king_jingu_lifesteal_pct(r) * 0.01f;
            d2_hc_heal(env, caster, heal);
        }
        D2Modifier *bm = &ext->mods[caster].mods[buff_idx];
        if (bm->stacks > 1) {
            bm->stacks = (uint8_t)(bm->stacks - 1u);
        } else {
            bm->stacks = 0;
            bm->active = 0;
        }
        return dealt;
    }

    int counter_idx = -1;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_MK_JINGU_COUNTER &&
            m->caster_slot == (int8_t)caster) {
            counter_idx = i;
            break;
        }
    }
    float counter_dur = d2_hero_monkey_king_jingu_counter_duration(r);
    int stacks = 0;
    if (counter_idx < 0) {
        D2Modifier c{};
        c.mod_id = D2_MOD_MK_JINGU_COUNTER;
        c.caster_slot = (int8_t)caster;
        c.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        c.duration = counter_dur;
        c.max_stacks = (uint8_t)d2_hero_monkey_king_jingu_required_hits();
        d2_hc_apply_mod(env, ext, target, &c);
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            D2Modifier *m = &ext->mods[target].mods[i];
            if (m->active && m->mod_id == D2_MOD_MK_JINGU_COUNTER &&
                m->caster_slot == (int8_t)caster) {
                counter_idx = i;
                break;
            }
        }
        if (counter_idx >= 0) {
            stacks = (int)ext->mods[target].mods[counter_idx].stacks;
        }
    } else {
        D2Modifier *cm = &ext->mods[target].mods[counter_idx];
        if (cm->stacks < (uint8_t)d2_hero_monkey_king_jingu_required_hits()) {
            cm->stacks = (uint8_t)(cm->stacks + 1u);
        }
        cm->remaining = counter_dur;
        cm->duration = counter_dur;
        stacks = (int)cm->stacks;
    }

    float dealt = d2_hc_deal_hero_damage(env, ext, caster, target, base,
                                         D2_DMG_PHYSICAL, 0);
    if (stacks >= d2_hero_monkey_king_jingu_required_hits()) {
        if (counter_idx >= 0) {
            ext->mods[target].mods[counter_idx].active = 0;
        }
        D2Modifier b{};
        b.mod_id = D2_MOD_MK_JINGU_BUFF;
        b.caster_slot = (int8_t)caster;
        b.flags = 0u;
        b.duration = d2_hero_monkey_king_jingu_buff_duration();
        b.stacks = (uint8_t)d2_hero_monkey_king_jingu_required_hits();
        b.max_stacks = (uint8_t)d2_hero_monkey_king_jingu_required_hits();
        d2_hc_apply_mod(env, ext, caster, &b);
    }
    return dealt;
}

DOTA_HD int d2_hero_monkey_king_cast(D2EnvState *env, D2HeroExtState *ext,
                                     const D2MapData *map, int caster,
                                     int slot, float tx, float ty,
                                     int target_idx) {
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r4 = d2_hero_monkey_king_clamp4(rank);
    int r3 = d2_hero_monkey_king_clamp3(rank);

    if (slot == 0) {
        /* Q Boundless Strike: linear physical crit wave + stun. */
        float ax = tx, ay = ty;
        if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f &&
            target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            ax = env->heroes[target_idx].x;
            ay = env->heroes[target_idx].y;
        }
        float dx = ax - h->x, dy = ay - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        float ux, uy;
        if (d < 1e-4f) {
            ux = cosf(h->yaw);
            uy = sinf(h->yaw);
        } else {
            ux = dx / d;
            uy = dy / d;
        }
        D2ModAggStats agg = ext ? d2_mod_aggregate(&ext->mods[caster])
                                : D2ModAggStats{};
        float atk = h->base_dmg + agg.dmg;
        float raw = d2_hero_monkey_king_boundless_damage(r4, atk);
        D2LinearWave w{};
        w.effect_id = D2_FX_MK_BOUNDLESS_STRIKE;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_PHYSICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        float wspeed = (env->mode != 0) ? 5500.0f : 2200.0f;
        w.vx = ux * wspeed;
        w.vy = uy * wspeed;
        w.start_radius = d2_hero_monkey_king_boundless_radius();
        w.end_radius = d2_hero_monkey_king_boundless_radius();
        w.max_dist = d2_hero_monkey_king_boundless_range();
        w.dmg = raw;
        w.apply_mod_id = D2_MOD_MK_BOUNDLESS_STUN;
        w.apply_mod_dur = d2_hero_monkey_king_boundless_stun(r4);
        w.apply_state_mask = D2_STATE_STUNNED;
        w.apply_ms_pct = 0.0f;
        if (ext) d2_wave_spawn(ext->waves, &w);
        if (env->mode != 0 && ext && target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive && env->heroes[target_idx].team != h->team) {
            /* Aghs Shard spring slow (0.033s live window). */
            D2Modifier sm{};
            sm.mod_id = D2_MOD_MK_PRIMAL_SPRING_SLOW;
            sm.caster_slot = (int8_t)caster;
            sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            sm.duration = 0.033f;
            sm.delta_ms_pct = -0.30f;
            d2_hc_apply_mod(env, ext, target_idx, &sm);
        }
        return 1;
    }

    if (slot == 1) {
        /* W Tree Dance / Primal Spring: leap + point AoE magical nuke + slow. */
        float ax = tx, ay = ty;
        if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f &&
            target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            ax = env->heroes[target_idx].x;
            ay = env->heroes[target_idx].y;
        }
        float max_range = d2_hero_monkey_king_tree_dance_range();
        d2_hc_blink_to(env, map, caster, ax, ay, max_range);
        float cx = h->x, cy = h->y;
        D2Modifier td{};
        td.mod_id = D2_MOD_MK_TREE_DANCE;
        td.caster_slot = (int8_t)caster;
        td.flags = 0u;
        td.duration = d2_hero_monkey_king_tree_dance_duration();
        td.state_mask = D2_STATE_PHASED;
        d2_hc_apply_mod(env, ext, caster, &td);

        float radius = d2_hero_monkey_king_tree_dance_radius();
        float rad2 = radius * radius;
        float dmg = d2_hero_monkey_king_tree_dance_damage(r4);
        float slow = d2_hero_monkey_king_tree_dance_slow_pct(r4) * 0.01f;
        float dur = d2_hero_monkey_king_tree_dance_duration();
        for (int i = 0; env->mode == 0 && i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                e->team == h->team) continue;
            float ex = e->x - cx, ey = e->y - cy;
            if (ex * ex + ey * ey > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_MAGICAL, 0);
            if (!e->alive) continue;
            D2Modifier sm{};
            sm.mod_id = D2_MOD_MK_PRIMAL_SPRING_SLOW;
            sm.caster_slot = (int8_t)caster;
            sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            sm.duration = dur;
            sm.delta_ms_pct = -slow;
            d2_hc_apply_mod(env, ext, i, &sm);
        }
        return 1;
    }

    if (slot == 2) {
        /* E Jingu Mastery passive marker; point cast also performs Primal Spring. */
        D2Modifier passive{};
        passive.mod_id = D2_MOD_MK_JINGU_PASSIVE;
        passive.caster_slot = (int8_t)caster;
        passive.flags = 0u;
        passive.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &passive);

        int has_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
        if (has_point && env->mode == 0) {
            float max_range = d2_hero_monkey_king_primal_spring_range();
            d2_hc_blink_to(env, map, caster, tx, ty, max_range);
            float cx = h->x, cy = h->y;
            float radius = d2_hero_monkey_king_primal_spring_radius();
            float rad2 = radius * radius;
            float dmg = d2_hero_monkey_king_primal_spring_damage(r4);
            float slow = d2_hero_monkey_king_primal_spring_slow_pct(r4) * 0.01f;
            float dur = d2_hero_monkey_king_primal_spring_duration();
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                    e->team == h->team) continue;
                float ex = e->x - cx, ey = e->y - cy;
                if (ex * ex + ey * ey > rad2) continue;
                d2_hc_deal_hero_damage(env, ext, caster, i, dmg,
                                       D2_DMG_MAGICAL, 0);
                if (!e->alive) continue;
                D2Modifier sm{};
                sm.mod_id = D2_MOD_MK_PRIMAL_SPRING_SLOW;
                sm.caster_slot = (int8_t)caster;
                sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                sm.duration = dur;
                sm.delta_ms_pct = -slow;
                d2_hc_apply_mod(env, ext, i, &sm);
            }
        }
        return 1;
    }

    /* slot == 3: Wukong's Command periodic physical AoE + bonus armor. */
    float cx = tx, cy = ty;
    if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f) {
        cx = h->x;
        cy = h->y;
    }
    float dx = cx - h->x, dy = cy - h->y;
    float d = sqrtf(dx * dx + dy * dy);
    float range = d2_hero_monkey_king_wukongs_command_range();
    if (d > range && d > 1e-4f) {
        cx = h->x + (dx / d) * range;
        cy = h->y + (dy / d) * range;
    }
    float dur = d2_hero_monkey_king_wukongs_command_duration();
    D2ModAggStats agg = ext ? d2_mod_aggregate(&ext->mods[caster])
                            : D2ModAggStats{};
    float atk = h->base_dmg + agg.dmg;

    D2Thinker t{};
    t.effect_id = D2_FX_MK_WUKONGS_COMMAND;
    t.team = h->team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = D2_DMG_PHYSICAL;
    t.pierces_bkb = 0;
    t.x = cx;
    t.y = cy;
    t.radius = d2_hero_monkey_king_wukongs_command_radius();
    t.delay = 0.0f;
    t.duration = dur;
    t.interval = d2_hero_monkey_king_wukongs_command_interval();
    t.dmg = atk;
    t.apply_mod_id = 0u;
    t.apply_mod_flags = 0u;
    t.apply_mod_dur = 0.0f;
    t.apply_state_mask = 0u;
    t.apply_ms_pct = 0.0f;
    if (ext) d2_thinker_spawn(ext->thinkers, &t);

    D2Modifier armor{};
    armor.mod_id = D2_MOD_MK_WUKONGS_COMMAND;
    armor.caster_slot = (int8_t)caster;
    armor.flags = 0u;
    armor.duration = dur;
    armor.delta_armor = d2_hero_monkey_king_wukongs_command_bonus_armor(r3);
    d2_hc_apply_mod(env, ext, caster, &armor);
    return 1;
}

#endif /* DOTA2_HERO_MONKEY_KING_CUH */
