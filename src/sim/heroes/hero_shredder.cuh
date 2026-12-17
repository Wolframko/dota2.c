#ifndef DOTA2_HERO_SHREDDER_CUH
#define DOTA2_HERO_SHREDDER_CUH

#include "hero_common.cuh"
#include "dota2_heroes_742.h"

/*
 * Timbersaw / Shredder (npc_dota_hero_shredder, hero_id = 98) - Patch 7.42:
 *   Q Whirling Death: 325u AoE pure 60/120/180/240 damage + primary-stat
 *       loss 13% for 7/9/11/13s (28/21/14/7 tree damage scale, 0.3s tick).
 *   W Timber Chain: 750/900/1050/1200 range, 225u pure 45/105/165/225
 *       linear wave at 2200/2400/2600/2800 speed; dashes Timbersaw.
 *   E Reactive Armor: stacking (10/20/30/40) +0.4/0.5/0.6/0.7 armor and
 *       +0.5/0.6/0.7/0.8 HP regen per stack, 10/12/14/16s duration.
 *   R Chakram: 200u periodic pure 50/70/90 DPS (25/35/45 per 0.5s) +
 *       70/140/210 pass damage + 5% slow, disarms caster.
 */

#define D2_MOD_SHREDDER_WHIRLING_DEATH   9801u
#define D2_MOD_SHREDDER_REACTIVE_ARMOR   9802u
#define D2_MOD_SHREDDER_CHAKRAM_SLOW     9803u
#define D2_MOD_SHREDDER_CHAKRAM_DISARM   9804u
#define D2_FX_SHREDDER_TIMBER_CHAIN      9811u
#define D2_FX_SHREDDER_CHAKRAM           9812u

DOTA_HD int d2_hero_shredder_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_shredder_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_shredder_whirling_death_damage(int rank) {
    static const float v[4] = { 60.0f, 120.0f, 180.0f, 240.0f };
    return v[d2_hero_shredder_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shredder_whirling_death_radius(int rank) {
    (void)rank;
    return 325.0f;
}

DOTA_HD float d2_hero_shredder_whirling_death_duration(int rank) {
    static const float v[4] = { 7.0f, 9.0f, 11.0f, 13.0f };
    return v[d2_hero_shredder_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shredder_whirling_death_stat_loss_pct(int rank) {
    (void)rank;
    return 0.13f;
}

DOTA_HD float d2_hero_shredder_whirling_death_tree_scale(int rank) {
    static const float v[4] = { 7.0f, 14.0f, 21.0f, 28.0f };
    return v[d2_hero_shredder_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shredder_timber_chain_damage(int rank) {
    static const float v[4] = { 45.0f, 105.0f, 165.0f, 225.0f };
    return v[d2_hero_shredder_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shredder_timber_chain_range(int rank) {
    static const float v[4] = { 750.0f, 900.0f, 1050.0f, 1200.0f };
    return v[d2_hero_shredder_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shredder_timber_chain_speed(int rank) {
    static const float v[4] = { 2200.0f, 2400.0f, 2600.0f, 2800.0f };
    return v[d2_hero_shredder_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shredder_timber_chain_radius(int rank) {
    (void)rank;
    return 225.0f;
}

DOTA_HD float d2_hero_shredder_timber_chain_chain_radius(int rank) {
    (void)rank;
    return 90.0f;
}

DOTA_HD float d2_hero_shredder_reactive_armor_per_stack(int rank) {
    static const float v[4] = { 0.4f, 0.5f, 0.6f, 0.7f };
    return v[d2_hero_shredder_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shredder_reactive_armor_hp_regen_per_stack(int rank) {
    static const float v[4] = { 0.5f, 0.6f, 0.7f, 0.8f };
    return v[d2_hero_shredder_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_shredder_reactive_armor_limit(int rank) {
    static const int v[4] = { 10, 20, 30, 40 };
    return v[d2_hero_shredder_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_shredder_reactive_armor_stack_duration(int rank) {
    static const float v[4] = { 10.0f, 12.0f, 14.0f, 16.0f };
    return v[d2_hero_shredder_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_shredder_reactive_armor_stacks_per_hero_attack(int rank) {
    (void)rank;
    return 4;
}

DOTA_HD float d2_hero_shredder_reactive_armor_total_armor(int rank,
                                                          int stacks) {
    int r = d2_hero_shredder_clamp4(rank);
    int limit = d2_hero_shredder_reactive_armor_limit(r);
    if (stacks < 0) stacks = 0;
    if (stacks > limit) stacks = limit;
    return d2_hero_shredder_reactive_armor_per_stack(r) * (float)stacks;
}

DOTA_HD float d2_hero_shredder_reactive_armor_total_hp_regen(int rank,
                                                             int stacks) {
    int r = d2_hero_shredder_clamp4(rank);
    int limit = d2_hero_shredder_reactive_armor_limit(r);
    if (stacks < 0) stacks = 0;
    if (stacks > limit) stacks = limit;
    return d2_hero_shredder_reactive_armor_hp_regen_per_stack(r) *
           (float)stacks;
}

DOTA_HD int d2_hero_shredder_reactive_armor_stacks(const D2HeroExtState *ext,
                                                   int hero) {
    if (!ext || hero < 0 || hero >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == D2_MOD_SHREDDER_REACTIVE_ARMOR) {
            return (int)m->stacks;
        }
    }
    return 0;
}

DOTA_HD int d2_hero_shredder_reactive_armor_add_stack(D2EnvState *env,
                                                      D2HeroExtState *ext,
                                                      int caster, int stacks) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (!env->heroes[caster].alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    int r = d2_hero_shredder_clamp4(rank);
    int limit = d2_hero_shredder_reactive_armor_limit(r);
    if (stacks < 0) stacks = 0;
    if (d2_hero_shredder_reactive_armor_stacks(ext, caster) == 0 && stacks == 0) {
        stacks = 1;
    }
    for (int s = 0; s < stacks; ++s) {
        D2Modifier m{};
        m.mod_id = D2_MOD_SHREDDER_REACTIVE_ARMOR;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_STACK_REFRESH;
        m.duration = d2_hero_shredder_reactive_armor_stack_duration(r);
        m.max_stacks = (uint8_t)limit;
        m.tick_interval = 1.0f;
        m.dot_dmg = -d2_hero_shredder_reactive_armor_hp_regen_per_stack(r);
        m.dot_dmg_type = D2_DMG_PURE;
        m.delta_armor = d2_hero_shredder_reactive_armor_per_stack(r);
        d2_hc_apply_mod(env, ext, caster, &m);
    }
    return d2_hero_shredder_reactive_armor_stacks(ext, caster);
}

DOTA_HD float d2_hero_shredder_chakram_dps(int rank) {
    static const float v[3] = { 50.0f, 70.0f, 90.0f };
    return v[d2_hero_shredder_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_shredder_chakram_interval(int rank) {
    (void)rank;
    return 0.5f;
}

DOTA_HD float d2_hero_shredder_chakram_tick_damage(int rank) {
    return d2_hero_shredder_chakram_dps(rank) *
           d2_hero_shredder_chakram_interval(rank);
}

DOTA_HD float d2_hero_shredder_chakram_pass_damage(int rank) {
    static const float v[3] = { 70.0f, 140.0f, 210.0f };
    return v[d2_hero_shredder_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_shredder_chakram_radius(int rank) {
    (void)rank;
    return 200.0f;
}

DOTA_HD float d2_hero_shredder_chakram_slow_pct(int rank) {
    (void)rank;
    return 0.05f;
}

DOTA_HD float d2_hero_shredder_chakram_duration(int rank) {
    (void)rank;
    return 8.0f;
}

DOTA_HD float d2_hero_shredder_stat_at_level(float base, float gain, int lvl) {
    int l = lvl;
    if (l < 1) l = 1;
    if (l > 30) l = 30;
    float v = base + gain * (float)(l - 1);
    int b = 0;
    if (l >= 15) b += 2;
    if (l >= 16) b += 2;
    if (l >= 17) b += 2;
    if (l >= 19) b += 2;
    if (l >= 20) b += 2;
    if (l >= 21) b += 2;
    if (l >= 22) b += 2;
    return v + (float)b;
}

DOTA_HD float d2_hero_shredder_primary_stat_damage(const D2Hero *hero) {
    if (!hero) return 0.0f;
    const D2HeroBase742 *base = 0;
    for (int i = 0; i < D2_ALL_HEROES_742_COUNT; ++i) {
        if (D2_ALL_HEROES_742[i].hero_id == hero->hero_id) {
            base = &D2_ALL_HEROES_742[i];
            break;
        }
    }
    if (!base) {
        return (hero->base_dmg > 1.0f) ? hero->base_dmg : 25.0f;
    }
    float str = d2_hero_shredder_stat_at_level(base->base_str, base->str_gain,
                                               hero->level);
    float agi = d2_hero_shredder_stat_at_level(base->base_agi, base->agi_gain,
                                               hero->level);
    float intel = d2_hero_shredder_stat_at_level(base->base_int, base->int_gain,
                                                 hero->level);
    if (base->primary_attr == 0) return str;
    if (base->primary_attr == 1) return agi;
    if (base->primary_attr == 2) return intel;
    return (str + agi + intel) * 0.45f;
}

DOTA_HD float d2_hero_shredder_whirling_death_stat_loss(const D2Hero *target,
                                                        int rank) {
    if (!target) return 0.0f;
    float pct = d2_hero_shredder_whirling_death_stat_loss_pct(rank);
    const D2HeroBase742 *base = 0;
    for (int i = 0; i < D2_ALL_HEROES_742_COUNT; ++i) {
        if (D2_ALL_HEROES_742[i].hero_id == target->hero_id) {
            base = &D2_ALL_HEROES_742[i];
            break;
        }
    }
    if (base && base->primary_attr == 3) {
        float stat = d2_hero_shredder_primary_stat_damage(target);
        return stat * 0.05f;
    }
    return d2_hero_shredder_primary_stat_damage(target) * pct;
}

DOTA_HD int d2_hero_shredder_cast(D2EnvState *env, D2HeroExtState *ext,
                                  const D2MapData *map, int caster,
                                  int slot, float tx, float ty, int target_idx) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q Whirling Death: AoE pure nuke + primary-stat loss debuff. */
        int r = d2_hero_shredder_clamp4(rank);
        float radius = d2_hero_shredder_whirling_death_radius(r);
        float rad2 = radius * radius;
        float dmg = d2_hero_shredder_whirling_death_damage(r);
        float dur = d2_hero_shredder_whirling_death_duration(r);
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_PURE, 0);
            if (e->alive) {
                D2Modifier m{};
                m.mod_id = D2_MOD_SHREDDER_WHIRLING_DEATH;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = dur;
                m.delta_dmg = -d2_hero_shredder_whirling_death_stat_loss(e, r);
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* W Timber Chain: dash to point + pure damage linear wave. */
        int r = d2_hero_shredder_clamp4(rank);
        float ax = tx, ay = ty;
        if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                ax = env->heroes[target_idx].x;
                ay = env->heroes[target_idx].y;
            } else {
                ax = h->x + cosf(h->yaw) * d2_hero_shredder_timber_chain_range(r);
                ay = h->y + sinf(h->yaw) * d2_hero_shredder_timber_chain_range(r);
            }
        }
        float dx = ax - h->x, dy = ay - h->y;
        float len = sqrtf(dx * dx + dy * dy);
        float dirx, diry;
        if (len < 1e-4f) {
            dirx = cosf(h->yaw);
            diry = sinf(h->yaw);
            len = 0.0f;
        } else {
            dirx = dx / len;
            diry = dy / len;
        }
        float max_range = d2_hero_shredder_timber_chain_range(r);
        float travel = len;
        if (travel > max_range) travel = max_range;
        if (travel < 1.0f) travel = 1.0f;
        float old_x = h->x, old_y = h->y;
        float dest_x = old_x + dirx * travel;
        float dest_y = old_y + diry * travel;
        d2_hc_blink_to(env, map, caster, dest_x, dest_y, max_range);

        float speed = d2_hero_shredder_timber_chain_speed(r);
        D2LinearWave w{};
        w.effect_id = D2_FX_SHREDDER_TIMBER_CHAIN;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_PURE;
        w.pierces_bkb = 0;
        w.x = old_x;
        w.y = old_y;
        w.vx = dirx * speed;
        w.vy = diry * speed;
        float radius = d2_hero_shredder_timber_chain_radius(r);
        w.start_radius = radius;
        w.end_radius = radius;
        w.max_dist = travel;
        w.dmg = d2_hero_shredder_timber_chain_damage(r);
        w.apply_mod_id = 0u;
        w.apply_mod_dur = 0.0f;
        w.apply_state_mask = 0u;
        w.apply_ms_pct = 0.0f;
        d2_wave_spawn(ext->waves, &w);
        return 1;
    }

    if (slot == 2) {
        /* E Reactive Armor: passive stacking armor/regen marker helper. */
        d2_hero_shredder_reactive_armor_add_stack(env, ext, caster, 1);
        return 1;
    }

    /* R Chakram: immediate pass hit + periodic pure D2Thinker + slow + disarm. */
    int r = d2_hero_shredder_clamp3(rank);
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
    float ddx = cx - h->x, ddy = cy - h->y;
    float dist = sqrtf(ddx * ddx + ddy * ddy);
    if (dist > 1200.0f && dist > 1e-4f) {
        cx = h->x + ddx / dist * 1200.0f;
        cy = h->y + ddy / dist * 1200.0f;
    }
    float radius = d2_hero_shredder_chakram_radius(r);
    float rad2 = radius * radius;
    float pass_dmg = d2_hero_shredder_chakram_pass_damage(r);
    if (env->mode != 0) {
        float now = env->game_time;
        D2Thinker pass{};
        pass.effect_id = D2_FX_SHREDDER_CHAKRAM + 1u;
        pass.team = h->team;
        pass.caster_slot = (int8_t)caster;
        pass.dmg_type = D2_DMG_PURE;
        pass.pierces_bkb = 0;
        pass.x = cx;
        pass.y = cy;
        pass.radius = radius;
        pass.delay = (1.0f - now) + 1.0f / 30.0f;
        pass.duration = 0.0f;
        pass.interval = 0.0f;
        pass.dmg = pass_dmg;
        pass.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        pass.apply_mod_dur = 0.0f;
        pass.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &pass);
        D2Thinker th{};
        th.effect_id = D2_FX_SHREDDER_CHAKRAM;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_PURE;
        th.pierces_bkb = 0;
        th.x = cx;
        th.y = cy;
        th.radius = radius;
        th.delay = (1.733f - now) + 1.0f / 30.0f;
        th.duration = 7.0f;
        th.interval = d2_hero_shredder_chakram_interval(r);
        th.dmg = d2_hero_shredder_chakram_tick_damage(r);
        th.apply_mod_dur = 0.0f;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        D2Modifier disarm{};
        disarm.mod_id = D2_MOD_SHREDDER_CHAKRAM_DISARM;
        disarm.caster_slot = (int8_t)caster;
        disarm.flags = 0u;
        disarm.duration = d2_hero_shredder_chakram_duration(r);
        disarm.state_mask = D2_STATE_DISARMED;
        d2_hc_apply_mod(env, ext, caster, &disarm);
        return 1;
    }
    float slow_pct = d2_hero_shredder_chakram_slow_pct(r);
    float slow_dur = 0.5f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float ex = e->x - cx, ey = e->y - cy;
        if (ex * ex + ey * ey > rad2) continue;
        d2_hc_deal_hero_damage(env, ext, caster, i, pass_dmg, D2_DMG_PURE, 0);
        if (e->alive) {
            D2Modifier sm{};
            sm.mod_id = D2_MOD_SHREDDER_CHAKRAM_SLOW;
            sm.caster_slot = (int8_t)caster;
            sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            sm.duration = slow_dur;
            sm.delta_ms_pct = -slow_pct;
            d2_hc_apply_mod(env, ext, i, &sm);
        }
    }
    float duration = d2_hero_shredder_chakram_duration(r);
    D2Thinker th{};
    th.effect_id = D2_FX_SHREDDER_CHAKRAM;
    th.team = h->team;
    th.caster_slot = (int8_t)caster;
    th.dmg_type = D2_DMG_PURE;
    th.pierces_bkb = 0;
    th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
    th.x = cx;
    th.y = cy;
    th.radius = radius;
    th.delay = 0.0f;
    th.duration = duration;
    th.interval = d2_hero_shredder_chakram_interval(r);
    th.dmg = d2_hero_shredder_chakram_tick_damage(r);
    th.apply_mod_id = D2_MOD_SHREDDER_CHAKRAM_SLOW;
    th.apply_mod_dur = slow_dur;
    th.apply_state_mask = 0u;
    th.apply_ms_pct = -slow_pct;
    d2_thinker_spawn(ext->thinkers, &th);

    D2Modifier disarm{};
    disarm.mod_id = D2_MOD_SHREDDER_CHAKRAM_DISARM;
    disarm.caster_slot = (int8_t)caster;
    disarm.flags = 0u;
    disarm.duration = duration;
    disarm.state_mask = D2_STATE_DISARMED;
    d2_hc_apply_mod(env, ext, caster, &disarm);
    return 1;
}

#endif /* DOTA2_HERO_SHREDDER_CUH */
