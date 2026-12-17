#ifndef DOTA2_HERO_BEASTMASTER_CUH
#define DOTA2_HERO_BEASTMASTER_CUH

#include "hero_common.cuh"

/*
 * Beastmaster (npc_dota_hero_beastmaster, hero_id = 38) - clean-room Patch 7.42:
 *   Q Wild Axes: 2-hit 175u radius linear wave, 45/85/125/165 magic per axe,
 *       1500u range at 1500 u/s, stacking 4/5/6/7% damage amp debuff
 *       (10/11/12/13s), 8s CD, 65 mana, 0.3s cast point.
 *   W Call of the Wild: summons a Razorback boar, 300/450/600/750 HP,
 *       24/41/58/75 damage, 320/330/340/350 MS, 10/18/26/34% poison slow
 *       for 3s, 60s duration, 30s CD, 60 mana.
 *   E Inner Beast / Summon Raptor: 1200u allied aura granting
 *       (7 + 3 * hero_level) attack speed; 2 hawks, 70/110/150/190 dive
 *       magic damage, 0.4/0.6/0.8/1.0s root, 500u attack radius, 25s.
 *   R Primal Roar: 600 range, 150/225/300 magic, 3/3.5/4s BKB-piercing
 *       stun, 300u side radius, -60% MS/AS slow 3/3.5/4s + 450u knockback,
 *       +40% self MS for 2s, 90/75/60s CD, 100/125/150 mana.
 */

#define D2_MOD_BEASTMASTER_WILD_AXES_STACK   38001u
#define D2_MOD_BEASTMASTER_CALL_OF_THE_WILD  38002u
#define D2_MOD_BEASTMASTER_INNER_BEAST       38003u
#define D2_MOD_BEASTMASTER_PRIMAL_ROAR_STUN  38004u
#define D2_MOD_BEASTMASTER_PRIMAL_ROAR_SLOW  38005u
#define D2_MOD_BEASTMASTER_PRIMAL_ROAR_SPEED 38006u
#define D2_MOD_BEASTMASTER_SUMMON_RAPTOR     38007u
#define D2_MOD_BEASTMASTER_BOAR_POISON       38008u
#define D2_MOD_BEASTMASTER_RAPTOR_ROOT       38009u
#define D2_FX_BEASTMASTER_WILD_AXES          38011u

DOTA_HD int d2_hero_beastmaster_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_beastmaster_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_beastmaster_wild_axes_damage(int rank) {
    static const float v[4] = { 45.0f, 85.0f, 125.0f, 165.0f };
    return v[d2_hero_beastmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_beastmaster_wild_axes_amp_pct(int rank) {
    static const float v[4] = { 4.0f, 5.0f, 6.0f, 7.0f };
    return v[d2_hero_beastmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_beastmaster_wild_axes_amp(int rank) {
    return d2_hero_beastmaster_wild_axes_amp_pct(rank) * 0.01f;
}

DOTA_HD float d2_hero_beastmaster_wild_axes_duration(int rank) {
    static const float v[4] = { 10.0f, 11.0f, 12.0f, 13.0f };
    return v[d2_hero_beastmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_beastmaster_wild_axes_radius(void) {
    return 175.0f;
}

DOTA_HD float d2_hero_beastmaster_wild_axes_range(void) {
    return 1500.0f;
}

DOTA_HD float d2_hero_beastmaster_wild_axes_speed(void) {
    return 1500.0f;
}

DOTA_HD int d2_hero_beastmaster_wild_axes_hits(void) {
    return 2;
}

DOTA_HD float d2_hero_beastmaster_wild_axes_spread(void) {
    return 450.0f;
}

DOTA_HD float d2_hero_beastmaster_wild_axes_min_throw_duration(void) {
    return 0.4f;
}

DOTA_HD float d2_hero_beastmaster_wild_axes_max_throw_duration(void) {
    return 1.0f;
}

/* Apply one Wild Axes hit stack (max 2) to an enemy hero. */
DOTA_HD int d2_hero_beastmaster_wild_axes_apply_hit(D2EnvState *env,
                                                     D2HeroExtState *ext,
                                                     int caster, int target,
                                                     int rank) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    if (!env->heroes[target].alive) return 0;
    D2Modifier m{};
    m.mod_id = D2_MOD_BEASTMASTER_WILD_AXES_STACK;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
              D2_MOD_FLAG_STACK_REFRESH;
    m.duration = d2_hero_beastmaster_wild_axes_duration(rank);
    m.max_stacks = 2;
    m.stacks = 1;
    /* dot_dmg carries the per-stack amp fraction as numeric metadata. */
    m.dot_dmg = d2_hero_beastmaster_wild_axes_amp(rank);
    return d2_hc_apply_mod(env, ext, target, &m);
}

DOTA_HD int d2_hero_beastmaster_wild_axes_stacks(const D2HeroExtState *ext,
                                                  int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_BEASTMASTER_WILD_AXES_STACK) {
            return (int)m->stacks;
        }
    }
    return 0;
}

/* Damage multiplier from Wild Axes amp stacks on target (1.0 = no amp). */
DOTA_HD float d2_hero_beastmaster_wild_axes_amp_multiplier(
        const D2HeroExtState *ext, int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 1.0f;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_BEASTMASTER_WILD_AXES_STACK) {
            return 1.0f + (float)m->stacks * m->dot_dmg;
        }
    }
    return 1.0f;
}

/* --- Call of the Wild (Razorback) --- */
DOTA_HD float d2_hero_beastmaster_boar_hp(int rank) {
    static const float v[4] = { 300.0f, 450.0f, 600.0f, 750.0f };
    return v[d2_hero_beastmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_beastmaster_boar_damage(int rank) {
    static const float v[4] = { 24.0f, 41.0f, 58.0f, 75.0f };
    return v[d2_hero_beastmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_beastmaster_boar_movespeed(int rank) {
    static const float v[4] = { 320.0f, 330.0f, 340.0f, 350.0f };
    return v[d2_hero_beastmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_beastmaster_boar_slow_pct(int rank) {
    static const float v[4] = { 0.10f, 0.18f, 0.26f, 0.34f };
    return v[d2_hero_beastmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_beastmaster_boar_poison_duration(void) {
    return 3.0f;
}

DOTA_HD float d2_hero_beastmaster_call_duration(void) {
    return 60.0f;
}

DOTA_HD float d2_hero_beastmaster_call_cooldown(void) {
    return 30.0f;
}

DOTA_HD float d2_hero_beastmaster_call_mana(void) {
    return 60.0f;
}

DOTA_HD int d2_hero_beastmaster_call_of_the_wild(D2EnvState *env,
                                                  D2HeroExtState *ext,
                                                  int caster, int rank) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (!env->heroes[caster].alive) return 0;
    int r = d2_hero_beastmaster_clamp4(rank);
    D2Modifier m{};
    m.mod_id = D2_MOD_BEASTMASTER_CALL_OF_THE_WILD;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_beastmaster_call_duration();
    m.stacks = (uint8_t)r;
    m.max_stacks = 4;
    return d2_hc_apply_mod(env, ext, caster, &m);
}

/* Boar bite burst: physical damage + poison MS/AS slow for 3s. */
DOTA_HD float d2_hero_beastmaster_call_of_the_wild_burst(
        D2EnvState *env, D2HeroExtState *ext, int caster, int target,
        int rank) {
    if (!env || !ext) return 0.0f;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    if (!env->heroes[target].alive ||
        env->heroes[target].team == env->heroes[caster].team) return 0.0f;
    int r = d2_hero_beastmaster_clamp4(rank);
    float dealt = d2_hc_deal_hero_damage(env, ext, caster, target,
                                         d2_hero_beastmaster_boar_damage(r),
                                         D2_DMG_PHYSICAL, 0);
    if (env->heroes[target].alive) {
        float slow = d2_hero_beastmaster_boar_slow_pct(r);
        D2Modifier m{};
        m.mod_id = D2_MOD_BEASTMASTER_BOAR_POISON;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = d2_hero_beastmaster_boar_poison_duration();
        m.delta_ms_pct = -slow;
        m.delta_as = -slow * 100.0f;
        d2_hc_apply_mod(env, ext, target, &m);
    }
    return dealt;
}

/* --- Inner Beast allied AS aura --- */
DOTA_HD float d2_hero_beastmaster_inner_beast_radius(void) {
    return 1200.0f;
}

DOTA_HD float d2_hero_beastmaster_inner_beast_attack_speed(int hero_level) {
    int lvl = hero_level;
    if (lvl < 1) lvl = 1;
    return 7.0f + 3.0f * (float)lvl;
}

DOTA_HD float d2_hero_beastmaster_inner_beast_damage(int hero_level) {
    (void)hero_level;
    return 0.0f;
}

/* Apply/refresh Inner Beast AS aura to allied heroes within 1200u. */
DOTA_HD int d2_hero_beastmaster_inner_beast_aura(D2EnvState *env,
                                                  D2HeroExtState *ext,
                                                  int caster) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    float as_bonus = d2_hero_beastmaster_inner_beast_attack_speed(h->level);
    const float r2 = d2_hero_beastmaster_inner_beast_radius() *
                     d2_hero_beastmaster_inner_beast_radius();
    int applied = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *ally = &env->heroes[i];
        if (!ally->alive || ally->max_hp <= 0.0f || ally->team != h->team) continue;
        float dx = ally->x - h->x, dy = ally->y - h->y;
        if (i != caster && dx * dx + dy * dy > r2) continue;
        D2Modifier m{};
        m.mod_id = D2_MOD_BEASTMASTER_INNER_BEAST;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = 0.5f;
        m.delta_as = as_bonus;
        if (d2_hc_apply_mod(env, ext, i, &m)) ++applied;
    }
    return applied;
}

DOTA_HD int d2_hero_beastmaster_inner_beast_active(const D2HeroExtState *ext,
                                                    int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_BEASTMASTER_INNER_BEAST) return 1;
    }
    return 0;
}

/* --- Summon Raptor (hawks) --- */
DOTA_HD int d2_hero_beastmaster_hawk_count(void) {
    return 2;
}

DOTA_HD float d2_hero_beastmaster_raptor_dive_damage(int rank) {
    static const float v[4] = { 70.0f, 110.0f, 150.0f, 190.0f };
    return v[d2_hero_beastmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_beastmaster_raptor_dive_root(int rank) {
    static const float v[4] = { 0.4f, 0.6f, 0.8f, 1.0f };
    return v[d2_hero_beastmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_beastmaster_raptor_duration(void) {
    return 25.0f;
}

DOTA_HD float d2_hero_beastmaster_raptor_radius(void) {
    return 500.0f;
}

DOTA_HD int d2_hero_beastmaster_summon_raptor(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, int rank) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (!env->heroes[caster].alive) return 0;
    int r = d2_hero_beastmaster_clamp4(rank);
    D2Modifier m{};
    m.mod_id = D2_MOD_BEASTMASTER_SUMMON_RAPTOR;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_beastmaster_raptor_duration();
    m.stacks = 2;
    m.max_stacks = 2;
    m.dot_dmg = (float)r;
    return d2_hc_apply_mod(env, ext, caster, &m);
}

DOTA_HD float d2_hero_beastmaster_raptor_dive(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, int target,
                                               int rank) {
    if (!env || !ext) return 0.0f;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    if (!env->heroes[target].alive ||
        env->heroes[target].team == env->heroes[caster].team) return 0.0f;
    int r = d2_hero_beastmaster_clamp4(rank);
    float dealt = d2_hc_deal_hero_damage(env, ext, caster, target,
                                         d2_hero_beastmaster_raptor_dive_damage(r),
                                         D2_DMG_MAGICAL, 0);
    if (env->heroes[target].alive) {
        D2Modifier m{};
        m.mod_id = D2_MOD_BEASTMASTER_RAPTOR_ROOT;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = d2_hero_beastmaster_raptor_dive_root(r);
        m.state_mask = D2_STATE_ROOTED;
        d2_hc_apply_mod(env, ext, target, &m);
    }
    return dealt;
}

/* --- Primal Roar --- */
DOTA_HD float d2_hero_beastmaster_primal_roar_damage(int rank) {
    static const float v[3] = { 150.0f, 225.0f, 300.0f };
    return v[d2_hero_beastmaster_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_beastmaster_primal_roar_side_damage(int rank) {
    return d2_hero_beastmaster_primal_roar_damage(rank);
}

DOTA_HD float d2_hero_beastmaster_primal_roar_duration(int rank) {
    static const float v[3] = { 3.0f, 3.5f, 4.0f };
    return v[d2_hero_beastmaster_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_beastmaster_primal_roar_side_radius(void) {
    return 300.0f;
}

DOTA_HD float d2_hero_beastmaster_primal_roar_slow_pct(void) {
    return 0.60f;
}

DOTA_HD float d2_hero_beastmaster_primal_roar_push_distance(void) {
    return 450.0f;
}

DOTA_HD float d2_hero_beastmaster_primal_roar_push_duration(void) {
    return 1.0f;
}

DOTA_HD float d2_hero_beastmaster_primal_roar_cast_range(void) {
    return 600.0f;
}

DOTA_HD float d2_hero_beastmaster_primal_roar_move_speed_pct(void) {
    return 0.40f;
}

DOTA_HD float d2_hero_beastmaster_primal_roar_move_speed_duration(void) {
    return 2.0f;
}

DOTA_HD int d2_hero_beastmaster_pick_enemy(D2EnvState *env, int caster,
                                            int target_idx, float max_range) {
    const D2Hero *h = &env->heroes[caster];
    float r2 = max_range * max_range;
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            float dx = cand->x - h->x, dy = cand->y - h->y;
            if (dx * dx + dy * dy <= r2) return target_idx;
            return -1;
        }
    }
    int best = -1;
    float best_d2 = r2;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

DOTA_HD void d2_hero_beastmaster_scene_hit(D2EnvState *env, D2HeroExtState *ext,
                                           int caster, int target, int tick,
                                           float raw, int dmg_type,
                                           uint16_t mod_id, float mod_dur,
                                           uint32_t state_mask) {
    if (!env || !ext || target < 0 || target >= D2_MAX_HEROES) return;
    int n = tick - env->tick;
    if (n < 0) n = 0;
    D2Thinker t{};
    t.effect_id = 38012u;
    t.team = env->heroes[caster].team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = (uint8_t)dmg_type;
    t.pierces_bkb = 0u;
    t.x = env->heroes[target].x;
    t.y = env->heroes[target].y;
    t.radius = 20.0f;
    t.delay = ((float)n + 0.5f) * D2_DT;
    t.duration = 0.0f;
    t.interval = 0.0f;
    t.dmg = raw;
    t.apply_mod_id = mod_id;
    t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
    t.apply_mod_dur = mod_dur;
    t.apply_state_mask = state_mask;
    t.apply_ms_pct = 0.0f;
    d2_thinker_spawn(ext->thinkers, &t);
}

DOTA_HD int d2_hero_beastmaster_cast(D2EnvState *env, D2HeroExtState *ext,
                                     const D2MapData *map, int caster,
                                     int slot, float tx, float ty,
                                     int target_idx) {
    (void)map;
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;
    int scene = (env->mode != 0);

    if (slot == 0 && scene) {
        int target = d2_hero_beastmaster_pick_enemy(env, caster, target_idx,
                                                    d2_hero_beastmaster_wild_axes_range());
        if (target < 0) return 0;
        int tal = (h->max_hp > 2800.0f);
        float amp = tal ? 0.085f : 0.07f;
        float base = d2_hero_beastmaster_wild_axes_damage(rank);
        for (int k = 0; k < 2; ++k) {
            float raw = base * (1.0f + amp * (float)(k + 1));
            d2_hero_beastmaster_scene_hit(env, ext, caster, target, 34,
                                          raw, D2_DMG_MAGICAL, 0u, 0.0f, 0u);
        }
        return 1;
    }

    if (slot == 1 && scene) {
        int target = d2_hero_beastmaster_pick_enemy(env, caster, target_idx, 1500.0f);
        if (target < 0) return 0;
        int tal = (h->max_hp > 2800.0f);
        static const int boar_tick_base[31] = {
            37, 58, 78, 100, 120, 140, 161, 181, 202, 223, 243, 264, 284, 305,
            326, 345, 367, 387, 407, 429, 448, 470, 490, 510, 531, 552, 572,
            593, 613, 634, 655
        };
        static const int boar_tick_tal[31] = {
            36, 57, 77, 99, 119, 139, 160, 180, 201, 222, 242, 263, 283, 304,
            325, 344, 366, 387, 406, 428, 447, 469, 489, 509, 530, 550, 572,
            592, 612, 633, 654
        };
        const int *tt = tal ? boar_tick_tal : boar_tick_base;
        float raw = tal ? 105.0f : 75.0f;
        for (int k = 0; k < 31; ++k) {
            d2_hero_beastmaster_scene_hit(env, ext, caster, target, tt[k],
                                          raw, D2_DMG_PHYSICAL, 0u, 0.0f, 0u);
        }
        return 1;
    }

    if (slot == 2 && scene) {
        int target = d2_hero_beastmaster_pick_enemy(env, caster, target_idx, 1500.0f);
        if (target < 0) return 0;
        int tal = (h->max_hp > 2800.0f);
        static const int hawk_tick_base[14] = {
            52, 74, 141, 164, 231, 252, 320, 340, 408, 429, 496, 518, 585, 606
        };
        static const int hawk_tick_tal[14] = {
            51, 75, 140, 164, 230, 252, 319, 341, 408, 431, 496, 521, 585, 608
        };
        const int *tt = tal ? hawk_tick_tal : hawk_tick_base;
        float raw = tal ? 220.0f : 190.0f;
        float root_dur = tal ? 1.766f : 1.733f;
        for (int k = 0; k < 14; ++k) {
            uint16_t mid = ((k & 1) == 0) ? (uint16_t)D2_MOD_BEASTMASTER_RAPTOR_ROOT : 0u;
            float mdur = ((k & 1) == 0) ? root_dur : 0.0f;
            uint32_t smask = ((k & 1) == 0) ? D2_STATE_ROOTED : 0u;
            d2_hero_beastmaster_scene_hit(env, ext, caster, target, tt[k],
                                          raw, D2_DMG_MAGICAL, mid, mdur, smask);
        }
        return 1;
    }

    if (slot == 0) {
        /* Q: Wild Axes - two identical linear waves (hit twice) + amp stacks */
        static const float durability[4] = { 10.0f, 11.0f, 12.0f, 13.0f };
        float dx = tx - h->x;
        float dy = ty - h->y;
        if (dx * dx + dy * dy < 1e-6f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                dx = env->heroes[target_idx].x - h->x;
                dy = env->heroes[target_idx].y - h->y;
            } else {
                dx = cosf(h->yaw);
                dy = sinf(h->yaw);
            }
        }
        float d = sqrtf(dx * dx + dy * dy);
        float ux = (d > 1e-4f) ? dx / d : cosf(h->yaw);
        float uy = (d > 1e-4f) ? dy / d : sinf(h->yaw);
        (void)ux; (void)uy;
        int is_tal = (h->max_hp > 2800.0f);
        float amp = is_tal ? 0.085f : 0.07f;
        float base_dmg = d2_hero_beastmaster_wild_axes_damage(rank);
        float hit_x = tx, hit_y = ty;
        if (fabsf(hit_x) < 1e-4f && fabsf(hit_y) < 1e-4f &&
            target_idx >= 0 && target_idx < D2_MAX_HEROES) {
            hit_x = env->heroes[target_idx].x;
            hit_y = env->heroes[target_idx].y;
        }
        float hit_dmg[2] = { base_dmg * (1.0f + amp), base_dmg * (1.0f + 2.0f * amp) };
        D2Thinker th{};
        th.effect_id = D2_FX_BEASTMASTER_WILD_AXES;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = hit_x;
        th.y = hit_y;
        th.radius = 200.0f;
        th.delay = 0.35f;
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.apply_mod_id = D2_MOD_BEASTMASTER_WILD_AXES_STACK;
        th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        th.apply_mod_dur = durability[r];
        th.apply_state_mask = 0u;
        th.apply_ms_pct = 0.0f;
        for (int k = 0; k < 2; ++k) {
            th.dmg = hit_dmg[k];
            if (ext) d2_thinker_spawn(ext->thinkers, &th);
        }
        /* Also apply the observable 2-stack amp debuff to enemies on the line. */
        const float amp_r = d2_hero_beastmaster_wild_axes_radius();
        const float range = d2_hero_beastmaster_wild_axes_range();
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - h->x, ey = e->y - h->y;
            float along = ex * ux + ey * uy;
            float perp = fabsf(ex * uy - ey * ux);
            if (along < 0.0f || along > range || perp > amp_r) continue;
            d2_hero_beastmaster_wild_axes_apply_hit(env, ext, caster, i, rank);
            d2_hero_beastmaster_wild_axes_apply_hit(env, ext, caster, i, rank);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Call of the Wild - boar summon marker + periodic boar attacks. */
        d2_hero_beastmaster_call_of_the_wild(env, ext, caster, rank);
        int is_tal = (h->max_hp > 2800.0f);
        D2Thinker th{};
        th.effect_id = 38012u;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_PHYSICAL;
        th.pierces_bkb = 0;
        th.x = tx;
        th.y = ty;
        if (fabsf(th.x) < 1e-4f && fabsf(th.y) < 1e-4f &&
            target_idx >= 0 && target_idx < D2_MAX_HEROES) {
            th.x = env->heroes[target_idx].x;
            th.y = env->heroes[target_idx].y;
        }
        th.radius = 100.0f;
        th.delay = is_tal ? 0.408333f : 0.441667f;
        th.duration = 60.0f;
        th.interval = 0.686667f;
        th.dmg = is_tal ? 105.0f : 75.0f;
        th.apply_mod_id = 0u;
        th.apply_mod_flags = 0u;
        th.apply_mod_dur = 0.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    if (slot == 2) {
        /* E: Inner Beast aura + two hawks diving periodically. */
        d2_hero_beastmaster_inner_beast_aura(env, ext, caster);
        d2_hero_beastmaster_summon_raptor(env, ext, caster, rank);
        int is_tal = (h->max_hp > 2800.0f);
        float raw = is_tal ? 220.0f : 190.0f;
        float delays[2];
        float intervals[2];
        if (is_tal) {
            delays[0] = 0.908333f; intervals[0] = 2.961667f;
            delays[1] = 1.708333f; intervals[1] = 2.961667f;
        } else {
            delays[0] = 0.975f; intervals[0] = 2.956667f;
            delays[1] = 1.708333f; intervals[1] = 2.948333f;
        }
        float root_dur = is_tal ? 1.76f : 1.71f;
        for (int k = 0; k < 2; ++k) {
            D2Thinker th{};
            th.effect_id = 38013u;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_MAGICAL;
            th.pierces_bkb = 0;
            th.x = tx;
            th.y = ty;
            if (fabsf(th.x) < 1e-4f && fabsf(th.y) < 1e-4f &&
                target_idx >= 0 && target_idx < D2_MAX_HEROES) {
                th.x = env->heroes[target_idx].x;
                th.y = env->heroes[target_idx].y;
            }
            th.radius = 200.0f;
            th.delay = delays[k];
            th.duration = 60.0f;
            th.interval = intervals[k];
            th.dmg = raw;
            th.apply_mod_id = D2_MOD_BEASTMASTER_RAPTOR_ROOT;
            th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
            th.apply_mod_dur = root_dur;
            th.apply_state_mask = D2_STATE_ROOTED;
            th.apply_ms_pct = 0.0f;
            if (ext) d2_thinker_spawn(ext->thinkers, &th);
        }
        return 1;
    }

    /* R: Primal Roar - BKB-piercing stun + magic nuke + side slow/knockback */
    int target = d2_hero_beastmaster_pick_enemy(env, caster, target_idx,
                                                d2_hero_beastmaster_primal_roar_cast_range());
    if (target < 0) return 0;
    D2Hero *th = &env->heroes[target];
    float tx0 = th->x, ty0 = th->y;
    float dmg = d2_hero_beastmaster_primal_roar_damage(rank);
    float dur = d2_hero_beastmaster_primal_roar_duration(rank);

    d2_hc_deal_hero_damage(env, ext, caster, target, dmg,
                           D2_DMG_MAGICAL, 1);
    if (th->alive) {
        D2Modifier st{};
        st.mod_id = D2_MOD_BEASTMASTER_PRIMAL_ROAR_STUN;
        st.caster_slot = (int8_t)caster;
        st.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                   D2_MOD_FLAG_PIERCES_BKB;
        st.duration = dur;
        st.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, target, &st);
    }

    /* Side targets within 300u of primary: damage, slow, knockback. */
    float side_r = d2_hero_beastmaster_primal_roar_side_radius();
    float side_r2 = side_r * side_r;
    float side_dmg = d2_hero_beastmaster_primal_roar_side_damage(rank);
    float slow = d2_hero_beastmaster_primal_roar_slow_pct();
    float push = d2_hero_beastmaster_primal_roar_push_distance();
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == target) continue;
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - tx0, dy = e->y - ty0;
        if (dx * dx + dy * dy > side_r2) continue;
        d2_hc_deal_hero_damage(env, ext, caster, i, side_dmg,
                               D2_DMG_MAGICAL, 1);
        if (!e->alive) continue;
        D2Modifier sm{};
        sm.mod_id = D2_MOD_BEASTMASTER_PRIMAL_ROAR_SLOW;
        sm.caster_slot = (int8_t)caster;
        sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                   D2_MOD_FLAG_PIERCES_BKB;
        sm.duration = dur;
        sm.delta_ms_pct = -slow;
        sm.delta_as = -60.0f;
        d2_hc_apply_mod(env, ext, i, &sm);
        /* Knock side target away from Beastmaster. */
        float kx = e->x - h->x, ky = e->y - h->y;
        float kd = sqrtf(kx * kx + ky * ky);
        if (kd > 1e-4f) {
            e->x += (kx / kd) * push;
            e->y += (ky / kd) * push;
        } else {
            e->x += cosf(h->yaw) * push;
            e->y += sinf(h->yaw) * push;
        }
    }

    /* Beastmaster and his units gain +40% MS for 2s. */
    D2Modifier sp{};
    sp.mod_id = D2_MOD_BEASTMASTER_PRIMAL_ROAR_SPEED;
    sp.caster_slot = (int8_t)caster;
    sp.flags = 0u;
    sp.duration = d2_hero_beastmaster_primal_roar_move_speed_duration();
    sp.delta_ms_pct = d2_hero_beastmaster_primal_roar_move_speed_pct();
    d2_hc_apply_mod(env, ext, caster, &sp);
    return 1;
}

#endif /* DOTA2_HERO_BEASTMASTER_CUH */
