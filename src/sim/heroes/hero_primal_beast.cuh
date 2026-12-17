#ifndef DOTA2_HERO_PRIMAL_BEAST_CUH
#define DOTA2_HERO_PRIMAL_BEAST_CUH

#include "hero_common.cuh"

/*
 * Primal Beast (npc_dota_hero_primal_beast, hero_id = 137) - clean-room Patch 7.42 kit:
 *   Q Onslaught: 1200 u/s charge up to 2000u in the aimed direction; enemies
 *       within 190u of the path are knocked back 200u, take 75/170/265/360
 *       physical damage and are stunned 0.7/1.0/1.3/1.6s.
 *   W Trample: 5.5s self buff; periodic 207u AoE magical D2Thinker every step
 *       for 15/30/45/60 + 35% of Primal Beast's attack damage, 140u step.
 *   E Uproar: stacks (max 6, 20s) from 50+ hero damage, each stack +10/20/30/40
 *       attack damage; active roar lasts 7s, grants +2/3/4/5 armor per stack
 *       and slows enemies within 931.5u by 4/6/8/10% per stack for 3s.
 *   R Pulverize: 2.3s channel, 3 periodic 595.125u magical slams (0.75s
 *       interval) for 100/175/250 + 20/40/60 per consecutive hit, 0.2s
 *       ministun; BKB-piercing.
 */

#define D2_MOD_PRIMAL_BEAST_ONSLAUGHT_STUN   13701u
#define D2_MOD_PRIMAL_BEAST_ONSLAUGHT_SELF   13702u
#define D2_MOD_PRIMAL_BEAST_TRAMPLE_SELF     13703u
#define D2_MOD_PRIMAL_BEAST_UPROAR           13704u
#define D2_MOD_PRIMAL_BEAST_UPROAR_ROAR      13705u
#define D2_MOD_PRIMAL_BEAST_UPROAR_SLOW      13706u
#define D2_MOD_PRIMAL_BEAST_PULVERIZE_STUN   13707u
#define D2_MOD_PRIMAL_BEAST_PULVERIZE_SELF   13708u
#define D2_MOD_PRIMAL_BEAST_PULVERIZE_MINISTUN 13709u
#define D2_FX_PRIMAL_BEAST_TRAMPLE           13711u
#define D2_FX_PRIMAL_BEAST_PULVERIZE         13712u

DOTA_HD int d2_hero_primal_beast_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_primal_beast_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

/* Q Onslaught */
DOTA_HD float d2_hero_primal_beast_onslaught_damage(int rank) {
    static const float v[4] = { 75.0f, 170.0f, 265.0f, 360.0f };
    return v[d2_hero_primal_beast_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_primal_beast_onslaught_stun(int rank) {
    static const float v[4] = { 0.7f, 1.0f, 1.3f, 1.6f };
    return v[d2_hero_primal_beast_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_primal_beast_onslaught_speed(void) { return 1200.0f; }
DOTA_HD float d2_hero_primal_beast_onslaught_max_distance(void) { return 2000.0f; }
DOTA_HD float d2_hero_primal_beast_onslaught_knockback_radius(void) { return 190.0f; }
DOTA_HD float d2_hero_primal_beast_onslaught_knockback_distance(void) { return 200.0f; }
DOTA_HD float d2_hero_primal_beast_onslaught_knockback_duration(void) { return 0.2f; }
DOTA_HD float d2_hero_primal_beast_onslaught_chargeup_time(void) { return 2.2f; }
DOTA_HD float d2_hero_primal_beast_onslaught_max_charge_time(void) { return 1.7f; }

/* W Trample */
DOTA_HD float d2_hero_primal_beast_trample_base_damage(int rank) {
    static const float v[4] = { 15.0f, 30.0f, 45.0f, 60.0f };
    return v[d2_hero_primal_beast_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_primal_beast_trample_attack_pct(int rank) {
    (void)rank;
    return 0.35f;
}
DOTA_HD float d2_hero_primal_beast_trample_damage(int rank,
                                                   float attack_damage) {
    if (attack_damage < 0.0f) attack_damage = 0.0f;
    return d2_hero_primal_beast_trample_base_damage(rank)
         + d2_hero_primal_beast_trample_attack_pct(rank) * attack_damage;
}
DOTA_HD float d2_hero_primal_beast_trample_radius(int rank) {
    (void)rank;
    return 207.0f;
}
DOTA_HD float d2_hero_primal_beast_trample_duration(void) { return 5.5f; }
DOTA_HD float d2_hero_primal_beast_trample_step_distance(void) { return 140.0f; }
DOTA_HD float d2_hero_primal_beast_trample_interval(void) { return 0.5f; }

/* E Uproar */
DOTA_HD float d2_hero_primal_beast_uproar_bonus_damage_per_stack(int rank) {
    static const float v[4] = { 10.0f, 20.0f, 30.0f, 40.0f };
    return v[d2_hero_primal_beast_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_primal_beast_uproar_move_slow_per_stack_pct(int rank) {
    static const float v[4] = { 0.04f, 0.06f, 0.08f, 0.10f };
    return v[d2_hero_primal_beast_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_primal_beast_uproar_bonus_armor_per_stack(int rank) {
    static const float v[4] = { 2.0f, 3.0f, 4.0f, 5.0f };
    return v[d2_hero_primal_beast_clamp4(rank) - 1];
}
DOTA_HD int d2_hero_primal_beast_uproar_stack_limit(void) { return 6; }
DOTA_HD float d2_hero_primal_beast_uproar_stack_duration(void) { return 20.0f; }
DOTA_HD float d2_hero_primal_beast_uproar_roar_duration(void) { return 7.0f; }
DOTA_HD float d2_hero_primal_beast_uproar_slow_duration(void) { return 3.0f; }
DOTA_HD float d2_hero_primal_beast_uproar_radius(void) { return 931.5f; }
DOTA_HD float d2_hero_primal_beast_uproar_damage_limit(void) { return 50.0f; }

DOTA_HD int d2_hero_primal_beast_uproar_stacks(const D2HeroExtState *ext,
                                               int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_PRIMAL_BEAST_UPROAR) {
            return (int)m->stacks;
        }
    }
    return 0;
}

DOTA_HD int d2_hero_primal_beast_uproar_add_stack(D2EnvState *env,
                                                  D2HeroExtState *ext,
                                                  int caster, int count) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (!env->heroes[caster].alive || count <= 0) {
        return d2_hero_primal_beast_uproar_stacks(ext, caster);
    }
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) rank = 1;
    rank = d2_hero_primal_beast_clamp4(rank);
    int limit = d2_hero_primal_beast_uproar_stack_limit();
    for (int n = 0; n < count; ++n) {
        if (d2_hero_primal_beast_uproar_stacks(ext, caster) >= limit) break;
        D2Modifier m{};
        m.mod_id = D2_MOD_PRIMAL_BEAST_UPROAR;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_STACK_REFRESH;
        m.duration = d2_hero_primal_beast_uproar_stack_duration();
        m.max_stacks = (uint8_t)limit;
        m.delta_dmg = d2_hero_primal_beast_uproar_bonus_damage_per_stack(rank);
        d2_hc_apply_mod(env, ext, caster, &m);
    }
    return d2_hero_primal_beast_uproar_stacks(ext, caster);
}

DOTA_HD int d2_hero_primal_beast_uproar_on_hero_damage(D2EnvState *env,
                                                       D2HeroExtState *ext,
                                                       int caster,
                                                       float raw_damage) {
    if (raw_damage < d2_hero_primal_beast_uproar_damage_limit()) return 0;
    return d2_hero_primal_beast_uproar_add_stack(env, ext, caster, 1);
}

/* R Pulverize */
DOTA_HD float d2_hero_primal_beast_pulverize_damage(int rank) {
    static const float v[3] = { 100.0f, 175.0f, 250.0f };
    return v[d2_hero_primal_beast_clamp3(rank) - 1];
}
DOTA_HD float d2_hero_primal_beast_pulverize_bonus_per_hit(int rank) {
    static const float v[3] = { 20.0f, 40.0f, 60.0f };
    return v[d2_hero_primal_beast_clamp3(rank) - 1];
}
DOTA_HD float d2_hero_primal_beast_pulverize_slam_damage(int rank,
                                                          int slam_index) {
    if (slam_index < 0) slam_index = 0;
    return d2_hero_primal_beast_pulverize_damage(rank)
         + d2_hero_primal_beast_pulverize_bonus_per_hit(rank) * (float)slam_index;
}
DOTA_HD float d2_hero_primal_beast_pulverize_interval(void) { return 0.75f; }
DOTA_HD float d2_hero_primal_beast_pulverize_channel_time(void) { return 2.3f; }
DOTA_HD float d2_hero_primal_beast_pulverize_ministun(void) { return 0.2f; }
DOTA_HD float d2_hero_primal_beast_pulverize_radius(int rank) {
    (void)rank;
    return 595.125f;
}
DOTA_HD float d2_hero_primal_beast_pulverize_cast_range(void) { return 200.0f; }
DOTA_HD int d2_hero_primal_beast_pulverize_slams(void) { return 3; }

DOTA_HD int d2_hero_primal_beast_cast(D2EnvState *env, D2HeroExtState *ext,
                                      const D2MapData *map, int caster,
                                      int slot, float tx, float ty,
                                      int target_idx) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q Onslaught: charge along aimed direction, knock back + stun hit enemies. */
        int r = d2_hero_primal_beast_clamp4(rank);
        float dx = 0.0f, dy = 0.0f;
        if (fabsf(tx - h->x) > 1e-4f || fabsf(ty - h->y) > 1e-4f) {
            dx = tx - h->x; dy = ty - h->y;
        } else if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                   target_idx != caster && env->heroes[target_idx].alive &&
                   env->heroes[target_idx].team != h->team) {
            dx = env->heroes[target_idx].x - h->x;
            dy = env->heroes[target_idx].y - h->y;
        } else if (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f) {
            dx = tx; dy = ty;
        } else {
            dx = cosf(h->yaw); dy = sinf(h->yaw);
        }
        float d = sqrtf(dx * dx + dy * dy);
        if (d < 1e-4f) { dx = cosf(h->yaw); dy = sinf(h->yaw); d = 1.0f; }
        float ux = dx / d, uy = dy / d;
        float sx = h->x, sy = h->y;
        float max_dist = d2_hero_primal_beast_onslaught_max_distance();
        float knock_r = d2_hero_primal_beast_onslaught_knockback_radius();
        float knock_d = d2_hero_primal_beast_onslaught_knockback_distance();
        float dmg = d2_hero_primal_beast_onslaught_damage(r);
        float stun_dur = d2_hero_primal_beast_onslaught_stun(r);
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float rx = e->x - sx, ry = e->y - sy;
            float proj = rx * ux + ry * uy;
            if (proj < 0.0f || proj > max_dist) continue;
            float perp = fabsf(rx * uy - ry * ux);
            if (perp > knock_r) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg,
                                   D2_DMG_PHYSICAL, 0);
            D2Modifier stun{};
            stun.mod_id = D2_MOD_PRIMAL_BEAST_ONSLAUGHT_STUN;
            stun.caster_slot = (int8_t)caster;
            stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            stun.duration = stun_dur;
            stun.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, i, &stun);
            e->x += ux * knock_d;
            e->y += uy * knock_d;
        }
        d2_hc_blink_to(env, map, caster, sx + ux * max_dist,
                       sy + uy * max_dist, max_dist);
        D2Modifier self{};
        self.mod_id = D2_MOD_PRIMAL_BEAST_ONSLAUGHT_SELF;
        self.caster_slot = (int8_t)caster;
        self.flags = 0u;
        self.duration = d2_hero_primal_beast_onslaught_chargeup_time();
        self.state_mask = D2_STATE_DISARMED;
        d2_hc_apply_mod(env, ext, caster, &self);
        return 1;
    }

    if (slot == 1) {
        /* W Trample: periodic AoE magical D2Thinker based on attack damage. */
        int r = d2_hero_primal_beast_clamp4(rank);
        D2ModAggStats agg = d2_mod_aggregate(&ext->mods[caster]);
        float atk = h->base_dmg + agg.dmg;
        float raw = d2_hero_primal_beast_trample_damage(r, atk);
        D2Thinker t{};
        t.effect_id = D2_FX_PRIMAL_BEAST_TRAMPLE;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = h->x;
        t.y = h->y;
        t.radius = d2_hero_primal_beast_trample_radius(r);
        t.delay = 0.0f;
        t.duration = d2_hero_primal_beast_trample_duration();
        t.interval = d2_hero_primal_beast_trample_interval();
        t.dmg = raw;
        d2_thinker_spawn(ext->thinkers, &t);
        D2Modifier self{};
        self.mod_id = D2_MOD_PRIMAL_BEAST_TRAMPLE_SELF;
        self.caster_slot = (int8_t)caster;
        self.flags = 0u;
        self.duration = d2_hero_primal_beast_trample_duration();
        self.state_mask = D2_STATE_DISARMED;
        d2_hc_apply_mod(env, ext, caster, &self);
        return 1;
    }

    if (slot == 2) {
        /* E Uproar: active roar grants armor per stack and slows nearby enemies. */
        int r = d2_hero_primal_beast_clamp4(rank);
        int stacks = d2_hero_primal_beast_uproar_stacks(ext, caster);
        int limit = d2_hero_primal_beast_uproar_stack_limit();
        if (stacks < 0) stacks = 0;
        if (stacks > limit) stacks = limit;
        D2Modifier roar{};
        roar.mod_id = D2_MOD_PRIMAL_BEAST_UPROAR_ROAR;
        roar.caster_slot = (int8_t)caster;
        roar.flags = 0u;
        roar.duration = d2_hero_primal_beast_uproar_roar_duration();
        roar.delta_armor = d2_hero_primal_beast_uproar_bonus_armor_per_stack(r)
                         * (float)stacks;
        d2_hc_apply_mod(env, ext, caster, &roar);
        if (stacks > 0) {
            float rad = d2_hero_primal_beast_uproar_radius();
            float rad2 = rad * rad;
            float slow_pct = d2_hero_primal_beast_uproar_move_slow_per_stack_pct(r)
                           * (float)stacks;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                if (dx * dx + dy * dy > rad2) continue;
                D2Modifier slow{};
                slow.mod_id = D2_MOD_PRIMAL_BEAST_UPROAR_SLOW;
                slow.caster_slot = (int8_t)caster;
                slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                slow.duration = d2_hero_primal_beast_uproar_slow_duration();
                slow.delta_ms_pct = -slow_pct;
                d2_hc_apply_mod(env, ext, i, &slow);
            }
        }
        return 1;
    }

    /* slot == 3: R Pulverize: BKB-piercing channel slam D2Thinker + stun. */
    int r = d2_hero_primal_beast_clamp3(rank);
    int target = -1;
    float cast_range = d2_hero_primal_beast_pulverize_cast_range();
    float cr2 = cast_range * cast_range;
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
        target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            float dx = cand->x - h->x, dy = cand->y - h->y;
            if (dx * dx + dy * dy <= cr2) target = target_idx;
            else return 0;
        }
    }
    if (target < 0) {
        float best = cr2;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (i == caster) continue;
            D2Hero *cand = &env->heroes[i];
            if (!cand->alive || cand->max_hp <= 0.0f || cand->team == h->team) continue;
            float dx = cand->x - h->x, dy = cand->y - h->y;
            float d2 = dx * dx + dy * dy;
            if (d2 <= best) { best = d2; target = i; }
        }
    }
    if (target < 0) return 0;
    D2Hero *th = &env->heroes[target];
    float channel = d2_hero_primal_beast_pulverize_channel_time();
    D2Modifier grip{};
    grip.mod_id = D2_MOD_PRIMAL_BEAST_PULVERIZE_STUN;
    grip.caster_slot = (int8_t)caster;
    grip.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                 D2_MOD_FLAG_PIERCES_BKB;
    grip.duration = channel;
    grip.state_mask = D2_STATE_STUNNED;
    d2_hc_apply_mod(env, ext, target, &grip);
    D2Modifier self{};
    self.mod_id = D2_MOD_PRIMAL_BEAST_PULVERIZE_SELF;
    self.caster_slot = (int8_t)caster;
    self.flags = 0u;
    self.duration = channel;
    self.state_mask = D2_STATE_DISARMED;
    d2_hc_apply_mod(env, ext, caster, &self);

    D2Thinker t{};
    t.effect_id = D2_FX_PRIMAL_BEAST_PULVERIZE;
    t.team = h->team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = D2_DMG_MAGICAL;
    t.pierces_bkb = 1;
    t.x = th->x;
    t.y = th->y;
    t.radius = d2_hero_primal_beast_pulverize_radius(r);
    t.delay = 0.0f;
    t.duration = channel;
    t.interval = d2_hero_primal_beast_pulverize_interval();
    t.dmg = d2_hero_primal_beast_pulverize_damage(r);
    t.apply_mod_id = D2_MOD_PRIMAL_BEAST_PULVERIZE_MINISTUN;
    t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                                  D2_MOD_FLAG_PIERCES_BKB);
    t.apply_mod_dur = d2_hero_primal_beast_pulverize_ministun();
    t.apply_state_mask = D2_STATE_STUNNED;
    t.apply_ms_pct = 0.0f;
    d2_thinker_spawn(ext->thinkers, &t);
    return 1;
}

#endif /* DOTA2_HERO_PRIMAL_BEAST_CUH */
