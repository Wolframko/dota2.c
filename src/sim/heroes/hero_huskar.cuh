#ifndef DOTA2_HERO_HUSKAR_CUH
#define DOTA2_HERO_HUSKAR_CUH

#include "hero_common.cuh"

/*
 * Huskar (npc_dota_hero_huskar, hero_id = 59) - Patch 7.42 clean-room kit:
 *   Q Inner Fire:   500u AoE, 110/180/250/320 magic, 1.5/2/2.5/3s disarm
 *                   (7.42 live state is silence), knockback to 400u (min 25),
 *                   17/15/13/11s CD, 0 mana, 75/100/125/150 health cost as
 *                   magical self damage (Blood Magic), 0.35s cast point.
 *   W Burning Spear: +4/8/12/16 + 0.5% target max HP magic burn per second
 *                   per spear for 9s, stacking, 450 cast range, 2% max HP
 *                   self cost per attack, 0 mana.
 *   E Berserker's Blood: passive missing-HP scaling up to +170/220/270/320 AS,
 *                   +15/20/25/30% magic resist, +25/40/55/70% of STR as HP regen
 *                   (full bonus at <=10% HP), 0 mana.
 *   R Life Break:   leap up to 550 range (lands 55u from hero centre), deals
 *                   32/38/44% of target's current HP as BKB-piercing magic,
 *                   self costs 32/38/44% current HP as magic, -60% MS and
 *                   -60/-100/-140 AS for 3/4/5s, 16/14/12s CD, 0 mana.
 */

#define D2_MOD_HUSKAR_INNER_FIRE_KNOCKBACK 5901u
#define D2_MOD_HUSKAR_INNER_FIRE_DISARM    5902u
#define D2_MOD_HUSKAR_BURNING_SPEAR_SELF   5903u
#define D2_MOD_HUSKAR_BURNING_SPEAR_DEBUFF 5904u
#define D2_MOD_HUSKAR_BERSERKERS_BLOOD     5905u
#define D2_MOD_HUSKAR_LIFE_BREAK_SLOW      5906u
#define D2_MOD_HUSKAR_LIFE_BREAK_CHARGE    5907u
#define D2_MOD_HUSKAR_BLOOD_MAGIC          5908u

DOTA_HD int d2_hero_huskar_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_huskar_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_huskar_inner_fire_damage(int rank) {
    static const float dmg[4] = { 110.0f, 180.0f, 250.0f, 320.0f };
    return dmg[d2_hero_huskar_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_huskar_inner_fire_health_cost(int rank) {
    static const float cost[4] = { 75.0f, 100.0f, 125.0f, 150.0f };
    return cost[d2_hero_huskar_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_huskar_inner_fire_disarm_duration(int rank) {
    static const float dur[4] = { 1.5f, 2.0f, 2.5f, 3.0f };
    return dur[d2_hero_huskar_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_huskar_inner_fire_radius(int rank) {
    (void)rank;
    return 500.0f;
}

DOTA_HD float d2_hero_huskar_inner_fire_knockback_distance(int rank) {
    (void)rank;
    return 400.0f;
}

DOTA_HD float d2_hero_huskar_inner_fire_min_knockback(int rank) {
    (void)rank;
    return 25.0f;
}

DOTA_HD float d2_hero_huskar_inner_fire_knockback_duration(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_huskar_burning_spear_burn_damage(int rank) {
    static const float dmg[4] = { 4.0f, 8.0f, 12.0f, 16.0f };
    return dmg[d2_hero_huskar_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_huskar_burning_spear_max_hp_pct(int rank) {
    (void)rank;
    return 0.5f; /* 0.5% of target max HP per second per spear */
}

DOTA_HD float d2_hero_huskar_burning_spear_duration(int rank) {
    (void)rank;
    return 9.0f;
}

DOTA_HD float d2_hero_huskar_burning_spear_health_cost_pct(int rank) {
    (void)rank;
    return 2.0f; /* 2% of Huskar's max HP per attack */
}

DOTA_HD float d2_hero_huskar_burning_spear_tick_damage(int rank,
                                                       float target_max_hp) {
    if (target_max_hp < 0.0f) target_max_hp = 0.0f;
    return d2_hero_huskar_burning_spear_burn_damage(rank) +
           target_max_hp * d2_hero_huskar_burning_spear_max_hp_pct(rank) * 0.01f;
}

DOTA_HD float d2_hero_huskar_berserkers_blood_max_attack_speed(int rank) {
    static const float as[4] = { 170.0f, 220.0f, 270.0f, 320.0f };
    return as[d2_hero_huskar_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_huskar_berserkers_blood_max_health_regen_pct(int rank) {
    static const float regen[4] = { 25.0f, 40.0f, 55.0f, 70.0f };
    return regen[d2_hero_huskar_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_huskar_berserkers_blood_max_magic_resist_pct(int rank) {
    static const float mr[4] = { 15.0f, 20.0f, 25.0f, 30.0f };
    return mr[d2_hero_huskar_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_huskar_berserkers_blood_k(float hp, float max_hp) {
    if (max_hp <= 0.0f) return 0.0f;
    float k = (1.0f - hp / max_hp) / 0.90f; /* full value at <= 10% HP */
    if (k < 0.0f) k = 0.0f;
    if (k > 1.0f) k = 1.0f;
    return k;
}

DOTA_HD float d2_hero_huskar_berserkers_blood_attack_speed(int rank,
                                                           float hp,
                                                           float max_hp) {
    return d2_hero_huskar_berserkers_blood_max_attack_speed(rank) *
           d2_hero_huskar_berserkers_blood_k(hp, max_hp);
}

DOTA_HD float d2_hero_huskar_berserkers_blood_mr_pct(int rank, float hp,
                                                     float max_hp) {
    return d2_hero_huskar_berserkers_blood_max_magic_resist_pct(rank) *
           d2_hero_huskar_berserkers_blood_k(hp, max_hp);
}

DOTA_HD float d2_hero_huskar_berserkers_blood_mr_bonus(int rank, float hp,
                                                       float max_hp) {
    return d2_hero_huskar_berserkers_blood_mr_pct(rank, hp, max_hp) * 0.01f;
}

DOTA_HD float d2_hero_huskar_berserkers_blood_hp_regen_bonus(int rank,
                                                             float hp,
                                                             float max_hp,
                                                             float strength) {
    return strength *
           d2_hero_huskar_berserkers_blood_max_health_regen_pct(rank) *
           0.01f * d2_hero_huskar_berserkers_blood_k(hp, max_hp);
}

DOTA_HD float d2_hero_huskar_life_break_health_damage_pct(int rank) {
    static const float pct[3] = { 32.0f, 38.0f, 44.0f };
    return pct[d2_hero_huskar_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_huskar_life_break_health_cost_pct(int rank) {
    static const float pct[3] = { 32.0f, 38.0f, 44.0f };
    return pct[d2_hero_huskar_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_huskar_life_break_slow_ms_pct(int rank) {
    (void)rank;
    return 60.0f;
}

DOTA_HD float d2_hero_huskar_life_break_slow_as(int rank) {
    static const float as[3] = { 60.0f, 100.0f, 140.0f };
    return as[d2_hero_huskar_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_huskar_life_break_duration(int rank) {
    static const float dur[3] = { 3.0f, 4.0f, 5.0f };
    return dur[d2_hero_huskar_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_huskar_life_break_charge_speed(void) {
    return 1200.0f;
}

DOTA_HD float d2_hero_huskar_blood_magic_mana_cost(int rank) {
    (void)rank;
    return 0.0f;
}

/* Non-lethal magical self cost (Blood Magic: health costs are magical damage). */
DOTA_HD float d2_hero_huskar_self_magical_cost(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, float raw_cost) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES || raw_cost <= 0.0f) {
        return 0.0f;
    }
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0.0f;
    D2ModAggStats agg = ext ? d2_mod_aggregate(&ext->mods[caster])
                            : D2ModAggStats{};
    float eff_mr = 1.0f - (1.0f - h->magic_resist) * (1.0f - agg.mr);
    if (eff_mr < 0.0f) eff_mr = 0.0f;
    if (eff_mr > 0.99f) eff_mr = 0.99f;
    int bkb = (h->bkb_timer > 0.0f) ||
              ((agg.state_mask & D2_STATE_BKB) != 0u);
    float dealt = d2_hc_mitigate_damage(raw_cost, D2_DMG_MAGICAL, 0.0f,
                                        eff_mr, bkb, 0);
    if (dealt >= h->hp) dealt = (h->hp > 1.0f) ? (h->hp - 1.0f) : 0.0f;
    h->hp -= dealt;
    return dealt;
}

DOTA_HD int d2_hero_huskar_pick_enemy(D2EnvState *env, int caster,
                                       int target_idx, float tx, float ty,
                                       float max_range) {
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f &&
            cand->team != env->heroes[caster].team) {
            return target_idx;
        }
    }
    const D2Hero *h = &env->heroes[caster];
    int best = -1;
    float best_d2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f ||
            e->team == h->team) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

DOTA_HD int d2_hero_huskar_think_at(D2EnvState *env, D2HeroExtState *ext,
                                    int caster, int team,
                                    float x, float y, float radius,
                                    float at_time, float raw_dmg,
                                    int dmg_type, int pierces_bkb) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return -1;
    float off = at_time - env->game_time;
    int m = (int)(off / D2_DT + 0.5f);
    if (off < 0.0f) m = 0;
    D2Thinker th{};
    th.effect_id = D2_MOD_HUSKAR_LIFE_BREAK_SLOW;
    th.team = (uint8_t)(team != 0 ? 1 : 0);
    th.caster_slot = (int8_t)caster;
    th.dmg_type = (uint8_t)dmg_type;
    th.pierces_bkb = (uint8_t)(pierces_bkb ? 1 : 0);
    th.x = x;
    th.y = y;
    th.radius = radius;
    th.delay = (float)(m + 1) * D2_DT;
    th.duration = 0.0f;
    th.interval = 0.0f;
    th.dmg = raw_dmg;
    th.apply_mod_id = 0u;
    th.apply_mod_dur = 0.0f;
    th.apply_state_mask = 0u;
    th.apply_ms_pct = 0.0f;
    return d2_thinker_spawn(ext->thinkers, &th);
}

DOTA_HD int d2_hero_huskar_cast(D2EnvState *env, D2HeroExtState *ext,
                                const D2MapData *map, int caster,
                                int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Inner Fire - health cost, AoE magic, knockback, silence/disarm. */
        float cost_raw = d2_hero_huskar_inner_fire_health_cost(rank);
        d2_hero_huskar_self_magical_cost(env, ext, caster, cost_raw);
        float radius = d2_hero_huskar_inner_fire_radius(rank);
        float rad2 = radius * radius;
        float dmg = d2_hero_huskar_inner_fire_damage(rank);
        float disarm_dur = d2_hero_huskar_inner_fire_disarm_duration(rank);
        float kb_dist = d2_hero_huskar_inner_fire_knockback_distance(rank);
        float kb_min = d2_hero_huskar_inner_fire_min_knockback(rank);
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            float d2 = dx * dx + dy * dy;
            if (d2 > rad2) continue;
            if (ext) {
                d2_hero_huskar_think_at(env, ext, caster, h->team,
                                        e->x, e->y, 500.0f,
                                        env->game_time, dmg,
                                        D2_DMG_MAGICAL, 0);
            }
            if (!e->alive) continue;
            D2Modifier kb{};
            kb.mod_id = D2_MOD_HUSKAR_INNER_FIRE_KNOCKBACK;
            kb.caster_slot = (int8_t)caster;
            kb.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            kb.duration = d2_hero_huskar_inner_fire_knockback_duration(rank);
            d2_hc_apply_mod(env, ext, i, &kb);
            float d = sqrtf(d2);
            float ux, uy;
            if (d > 1e-4f) { ux = dx / d; uy = dy / d; }
            else { ux = cosf(h->yaw); uy = sinf(h->yaw); }
            float amount = kb_dist - d;
            if (amount < kb_min) amount = kb_min;
            float nx = e->x + ux * amount;
            float ny = e->y + uy * amount;
            if (map) d2_nav_find_nearest_walkable(map, nx, ny, &nx, &ny);
            e->x = nx;
            e->y = ny;
            D2Modifier dis{};
            dis.mod_id = D2_MOD_HUSKAR_INNER_FIRE_DISARM;
            dis.caster_slot = (int8_t)caster;
            dis.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            dis.duration = disarm_dur;
            dis.state_mask = D2_STATE_SILENCED | D2_STATE_DISARMED;
            d2_hc_apply_mod(env, ext, i, &dis);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Burning Spear - stacking magic burn DoT with HP cost per spear. */
        D2Modifier self_marker{};
        self_marker.mod_id = D2_MOD_HUSKAR_BURNING_SPEAR_SELF;
        self_marker.caster_slot = (int8_t)caster;
        self_marker.flags = 0u;
        self_marker.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &self_marker);
        int target = d2_hero_huskar_pick_enemy(env, caster, target_idx,
                                               tx, ty, 450.0f);
        if (target < 0) return 1;
        float cost_raw = h->max_hp *
                         d2_hero_huskar_burning_spear_health_cost_pct(rank) *
                         0.01f;
        d2_hero_huskar_self_magical_cost(env, ext, caster, cost_raw);
        D2Hero *te = &env->heroes[target];
        if (!te->alive) return 1;
        D2Modifier m{};
        m.mod_id = D2_MOD_HUSKAR_BURNING_SPEAR_DEBUFF;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_STACK_REFRESH;
        m.duration = d2_hero_huskar_burning_spear_duration(rank);
        m.tick_interval = 1.0f;
        m.dot_dmg_type = D2_DMG_MAGICAL;
        m.dot_dmg = d2_hero_huskar_burning_spear_tick_damage(rank,
                                                              te->max_hp);
        m.max_stacks = 255;
        d2_hc_apply_mod(env, ext, target, &m);
        return 1;
    }

    if (slot == 2) {
        /* E: Berserker's Blood passive marker + current missing-HP scaling. */
        float as_bonus = d2_hero_huskar_berserkers_blood_attack_speed(
            rank, h->hp, h->max_hp);
        float mr_bonus = d2_hero_huskar_berserkers_blood_mr_bonus(
            rank, h->hp, h->max_hp);
        D2Modifier m{};
        m.mod_id = D2_MOD_HUSKAR_BERSERKERS_BLOOD;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.delta_as = as_bonus;
        m.delta_mr = mr_bonus;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* slot == 3: Life Break - leap, % current-HP magic nuke, heavy slow, HP cost. */
    int target = d2_hero_huskar_pick_enemy(env, caster, target_idx,
                                           tx, ty, 550.0f);
    if (target < 0) return 0;
    D2Hero *te = &env->heroes[target];
    float dx = te->x - h->x, dy = te->y - h->y;
    float d = sqrtf(dx * dx + dy * dy);
    if (d > 55.0f) {
        float inv = 1.0f / d;
        float ux = dx * inv, uy = dy * inv;
        float px = te->x - ux * 55.0f;
        float py = te->y - uy * 55.0f;
        d2_hc_blink_to(env, map, caster, px, py, 550.0f);
    }
    float raw = te->hp *
                d2_hero_huskar_life_break_health_damage_pct(rank) * 0.01f;
    float cost_raw = h->hp *
                     d2_hero_huskar_life_break_health_cost_pct(rank) * 0.01f;
    if (ext) {
        float at = env->game_time + 13.0f * D2_DT;
        d2_hero_huskar_think_at(env, ext, caster, h->team,
                                te->x, te->y, 50.0f, at, raw,
                                D2_DMG_MAGICAL, 1);
        d2_hero_huskar_think_at(env, ext, caster, 1 - (int)h->team,
                                h->x, h->y, 5.0f, at, cost_raw,
                                D2_DMG_MAGICAL, 0);
    }
    if (te->alive) {
        D2Modifier slow{};
        slow.mod_id = D2_MOD_HUSKAR_LIFE_BREAK_SLOW;
        slow.caster_slot = (int8_t)caster;
        slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                     D2_MOD_FLAG_PIERCES_BKB;
        slow.duration = d2_hero_huskar_life_break_duration(rank);
        slow.delta_ms_pct =
            -d2_hero_huskar_life_break_slow_ms_pct(rank) * 0.01f;
        slow.delta_as = -d2_hero_huskar_life_break_slow_as(rank);
        d2_hc_apply_mod(env, ext, target, &slow);
    }
    return 1;
}

#endif /* DOTA2_HERO_HUSKAR_CUH */
