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
        for (int k = 0; k < 2; ++k) {
            D2LinearWave w{};
            w.effect_id = D2_FX_BEASTMASTER_WILD_AXES;
            w.team = h->team;
            w.caster_slot = (int8_t)caster;
            w.dmg_type = D2_DMG_MAGICAL;
            w.pierces_bkb = 0u;
            w.x = h->x;
            w.y = h->y;
            w.vx = ux * d2_hero_beastmaster_wild_axes_speed();
            w.vy = uy * d2_hero_beastmaster_wild_axes_speed();
            w.start_radius = d2_hero_beastmaster_wild_axes_radius();
            w.end_radius = d2_hero_beastmaster_wild_axes_radius();
            w.max_dist = d2_hero_beastmaster_wild_axes_range();
            w.dmg = d2_hero_beastmaster_wild_axes_damage(rank);
            w.apply_mod_id = D2_MOD_BEASTMASTER_WILD_AXES_STACK;
            w.apply_mod_dur = durability[r];
            w.apply_state_mask = 0u;
            w.apply_ms_pct = 0.0f;
            d2_wave_spawn(ext->waves, &w);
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
        /* W: Call of the Wild - boar summon marker (burst helper exported) */
        return d2_hero_beastmaster_call_of_the_wild(env, ext, caster, rank);
    }

    if (slot == 2) {
        /* E: Inner Beast allied aura (+ raptor summon marker) */
        d2_hero_beastmaster_inner_beast_aura(env, ext, caster);
        d2_hero_beastmaster_summon_raptor(env, ext, caster, rank);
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
