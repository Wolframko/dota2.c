#ifndef DOTA2_HERO_LONE_DRUID_CUH
#define DOTA2_HERO_LONE_DRUID_CUH

#include "hero_common.cuh"

/*
 * Lone Druid (npc_dota_hero_lone_druid, hero_id = 80) - Patch 7.42:
 *   Q Summon Spirit Bear: 1500 HP, -1 armor, 25% MR, 310 MS, 1.5 BAT,
 *       120s CD, 100 mana, 0.5s cast point; 20% max-HP backlash unused here.
 *   W Spirit Link: 15/30/45/60 MS (bear 20/40/60/80) + shared
 *       15/30/45/60% lifesteal, permanent link buff.
 *   E Savage Roar: 350u AoE, 1.1/1.4/1.7/2.0s fear/stun, +20% flee MS,
 *       29/26/23/20s CD, 50 mana, 0.1s cast point.
 *   R True Form: 1.933s transform, 25s form: +500/1000/1500 max HP,
 *       +10/15/20 armor, +50/90/130 damage, 225 melee range, 1.5 BAT,
 *       60/55/50s CD, 80 mana.
 */

#define D2_MOD_LD_SPIRIT_BEAR           49501u
#define D2_MOD_LD_SPIRIT_LINK           49502u
#define D2_MOD_LD_SAVAGE_ROAR           49503u
#define D2_MOD_LD_TRUE_FORM             49504u
#define D2_MOD_LD_TRUE_FORM_TRANSFORM   49505u

DOTA_HD int d2_hero_lone_druid_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_lone_druid_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

/* --- Q Summon Spirit Bear --- */
DOTA_HD float d2_hero_lone_druid_spirit_bear_hp(void) {
    return 1500.0f;
}

DOTA_HD float d2_hero_lone_druid_spirit_bear_armor(void) {
    return -1.0f;
}

DOTA_HD float d2_hero_lone_druid_spirit_bear_ms(void) {
    return 310.0f;
}

DOTA_HD float d2_hero_lone_druid_spirit_bear_bat(void) {
    return 1.5f;
}

DOTA_HD float d2_hero_lone_druid_spirit_bear_mr(void) {
    return 0.25f;
}

DOTA_HD float d2_hero_lone_druid_spirit_bear_backlash_pct(void) {
    return 0.20f;
}

DOTA_HD float d2_hero_lone_druid_spirit_bear_cooldown(void) {
    return 120.0f;
}

DOTA_HD float d2_hero_lone_druid_spirit_bear_mana(void) {
    return 100.0f;
}

DOTA_HD int d2_hero_lone_druid_summon_spirit_bear(D2EnvState *env,
                                                   D2HeroExtState *ext,
                                                   int caster) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (!env->heroes[caster].alive) return 0;
    D2Modifier m{};
    m.mod_id = D2_MOD_LD_SPIRIT_BEAR;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_lone_druid_spirit_bear_cooldown();
    m.stacks = 1;
    m.max_stacks = 1;
    return d2_hc_apply_mod(env, ext, caster, &m);
}

DOTA_HD int d2_hero_lone_druid_spirit_bear_active(const D2HeroExtState *ext,
                                                   int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_LD_SPIRIT_BEAR) return 1;
    }
    return 0;
}

/* --- W Spirit Link --- */
DOTA_HD float d2_hero_lone_druid_spirit_link_ms(int rank) {
    static const float v[4] = { 15.0f, 30.0f, 45.0f, 60.0f };
    return v[d2_hero_lone_druid_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_lone_druid_spirit_link_ms_bear(int rank) {
    static const float v[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
    return v[d2_hero_lone_druid_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_lone_druid_spirit_link_lifesteal(int rank) {
    static const float v[4] = { 0.15f, 0.30f, 0.45f, 0.60f };
    return v[d2_hero_lone_druid_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_lone_druid_spirit_link_lifesteal_pct(int rank) {
    return d2_hero_lone_druid_spirit_link_lifesteal(rank);
}

DOTA_HD float d2_hero_lone_druid_spirit_link_attack_speed(int rank) {
    /* Shared link bonus attack speed follows the same rank table. */
    return d2_hero_lone_druid_spirit_link_ms(rank);
}

DOTA_HD float d2_hero_lone_druid_spirit_link_duration(void) {
    return 20.0f;
}

DOTA_HD float d2_hero_lone_druid_spirit_link_active_bonus(void) {
    return 0.35f;
}

DOTA_HD int d2_hero_lone_druid_spirit_link_apply(D2EnvState *env,
                                                  D2HeroExtState *ext,
                                                  int caster, int target,
                                                  int rank) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    if (!env->heroes[target].alive) return 0;
    if (env->heroes[target].team != env->heroes[caster].team) return 0;
    int r = d2_hero_lone_druid_clamp4(rank);
    D2Modifier m{};
    m.mod_id = D2_MOD_LD_SPIRIT_LINK;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = -1.0f;
    m.delta_ms_flat = d2_hero_lone_druid_spirit_link_ms(r);
    m.delta_as = d2_hero_lone_druid_spirit_link_attack_speed(r);
    /* dot_dmg stores shared lifesteal fraction as numeric metadata. */
    m.dot_dmg = d2_hero_lone_druid_spirit_link_lifesteal(r);
    return d2_hc_apply_mod(env, ext, target, &m);
}

DOTA_HD int d2_hero_lone_druid_spirit_link_active(const D2HeroExtState *ext,
                                                   int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_LD_SPIRIT_LINK) return 1;
    }
    return 0;
}

/* Heal linked hero for a fraction of damage dealt (shared lifesteal). */
DOTA_HD float d2_hero_lone_druid_spirit_link_lifesteal_heal(
        D2EnvState *env, D2HeroExtState *ext, int target, int rank,
        float damage_dealt) {
    if (!env || !ext || damage_dealt <= 0.0f) return 0.0f;
    if (target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    if (!d2_hero_lone_druid_spirit_link_active(ext, target)) return 0.0f;
    float pct = d2_hero_lone_druid_spirit_link_lifesteal(rank);
    return d2_hc_heal(env, target, damage_dealt * pct);
}

/* --- E Savage Roar --- */
DOTA_HD float d2_hero_lone_druid_savage_roar_radius(void) {
    return 350.0f;
}

DOTA_HD float d2_hero_lone_druid_savage_roar_duration(int rank) {
    static const float v[4] = { 1.1f, 1.4f, 1.7f, 2.0f };
    return v[d2_hero_lone_druid_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_lone_druid_savage_roar_bonus_speed(void) {
    return 0.20f;
}

DOTA_HD float d2_hero_lone_druid_savage_roar_shard_radius(void) {
    return 700.0f;
}

DOTA_HD float d2_hero_lone_druid_savage_roar_shard_duration(void) {
    return 4.0f;
}

DOTA_HD float d2_hero_lone_druid_savage_roar_shard_ms_pct(void) {
    return 0.10f;
}

DOTA_HD float d2_hero_lone_druid_savage_roar_shard_as(void) {
    return 40.0f;
}

/* --- R True Form --- */
DOTA_HD float d2_hero_lone_druid_true_form_bonus_hp(int rank) {
    static const float v[3] = { 500.0f, 1000.0f, 1500.0f };
    return v[d2_hero_lone_druid_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_lone_druid_true_form_bonus_armor(int rank) {
    static const float v[3] = { 10.0f, 15.0f, 20.0f };
    return v[d2_hero_lone_druid_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_lone_druid_true_form_bonus_damage(int rank) {
    static const float v[3] = { 50.0f, 90.0f, 130.0f };
    return v[d2_hero_lone_druid_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_lone_druid_true_form_duration(void) {
    return 25.0f;
}

DOTA_HD float d2_hero_lone_druid_true_form_transform_time(void) {
    return 1.933f;
}

DOTA_HD float d2_hero_lone_druid_true_form_bat(void) {
    return 1.5f;
}

DOTA_HD float d2_hero_lone_druid_true_form_attack_range(void) {
    return 225.0f;
}

DOTA_HD float d2_hero_lone_druid_true_form_cooldown(int rank) {
    static const float v[3] = { 60.0f, 55.0f, 50.0f };
    return v[d2_hero_lone_druid_clamp3(rank) - 1];
}

DOTA_HD int d2_hero_lone_druid_true_form_active(const D2HeroExtState *ext,
                                                 int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_LD_TRUE_FORM) return 1;
    }
    return 0;
}

DOTA_HD int d2_hero_lone_druid_true_form_apply(D2EnvState *env,
                                                D2HeroExtState *ext,
                                                int caster, int rank) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int r = d2_hero_lone_druid_clamp3(rank);
    int was_active = d2_hero_lone_druid_true_form_active(ext, caster);
    if (!was_active) {
        float bonus_hp = d2_hero_lone_druid_true_form_bonus_hp(r);
        h->max_hp += bonus_hp;
        h->hp += bonus_hp;
        h->attack_range = d2_hero_lone_druid_true_form_attack_range();
        h->proj_speed = 0.0f;
        h->bat = d2_hero_lone_druid_true_form_bat();
    }
    D2Modifier tr{};
    tr.mod_id = D2_MOD_LD_TRUE_FORM_TRANSFORM;
    tr.caster_slot = (int8_t)caster;
    tr.flags = 0u;
    tr.duration = d2_hero_lone_druid_true_form_transform_time();
    tr.state_mask = D2_STATE_STUNNED;
    d2_hc_apply_mod(env, ext, caster, &tr);

    D2Modifier m{};
    m.mod_id = D2_MOD_LD_TRUE_FORM;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_lone_druid_true_form_duration();
    m.stacks = 1;
    m.max_stacks = 1;
    m.delta_armor = d2_hero_lone_druid_true_form_bonus_armor(r);
    m.delta_dmg = d2_hero_lone_druid_true_form_bonus_damage(r);
    m.dot_dmg = d2_hero_lone_druid_true_form_bonus_hp(r);
    return d2_hc_apply_mod(env, ext, caster, &m);
}

DOTA_HD int d2_hero_lone_druid_cast(D2EnvState *env, D2HeroExtState *ext,
                                    const D2MapData *map, int caster,
                                    int slot, float tx, float ty,
                                    int target_idx) {
    (void)map;
    (void)tx;
    (void)ty;
    (void)target_idx;
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Entangle - root target; Scepter adds periodic magic damage. */
        int tgt = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
            D2Hero *cand = &env->heroes[target_idx];
            if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) tgt = target_idx;
        }
        if (tgt < 0) {
            float best = 1e30f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 < best) { best = d2; tgt = i; }
            }
        }
        if (tgt < 0) return 0;
        int is_sc = (h->max_hp > 2600.0f);
        D2Modifier root{};
        root.mod_id = 49506u;
        root.caster_slot = (int8_t)caster;
        root.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        root.duration = is_sc ? 2.4f : 10.0f;
        root.state_mask = D2_STATE_ROOTED;
        d2_hc_apply_mod(env, ext, tgt, &root);
        if (is_sc && ext) {
            D2Thinker th{};
            th.effect_id = 49510u;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_MAGICAL;
            th.pierces_bkb = 0;
            th.x = env->heroes[tgt].x;
            th.y = env->heroes[tgt].y;
            th.radius = 120.0f;
            th.delay = 0.0f;
            th.duration = 2.45f;
            th.interval = 0.2f;
            th.dmg = 18.0f;
            th.apply_mod_id = 0u;
            th.apply_mod_flags = 0u;
            th.apply_mod_dur = 0.0f;
            th.apply_state_mask = 0u;
            th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &th);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Spirit Link buff applied to Lone Druid and allied heroes. */
        int applied = 0;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *ally = &env->heroes[i];
            if (!ally->alive || ally->max_hp <= 0.0f || ally->team != h->team) continue;
            if (d2_hero_lone_druid_spirit_link_apply(env, ext, caster, i, rank)) {
                ++applied;
            }
        }
        return applied > 0 ? 1 : 0;
    }

    if (slot == 2) {
        /* E: Savage Roar - AoE fear/stun + +20% flee movement speed. */
        float radius = d2_hero_lone_druid_savage_roar_radius();
        float r2 = radius * radius;
        float dur = d2_hero_lone_druid_savage_roar_duration(rank);
        float bonus = d2_hero_lone_druid_savage_roar_bonus_speed();
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > r2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_LD_SAVAGE_ROAR;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = dur;
            m.state_mask = D2_STATE_FEARED | D2_STATE_STUNNED |
                           D2_STATE_SILENCED | D2_STATE_DISARMED;
            m.delta_ms_pct = bonus;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }

    /* R: True Form - bonus max HP, armor, damage, melee range/BAT. */
    return d2_hero_lone_druid_true_form_apply(env, ext, caster, rank);
}

#endif /* DOTA2_HERO_LONE_DRUID_CUH */
