#ifndef DOTA2_HERO_LEGION_COMMANDER_CUH
#define DOTA2_HERO_LEGION_COMMANDER_CUH

#include "hero_common.cuh"

/*
 * Legion Commander (npc_dota_hero_legion_commander, hero_id = 104) -
 * clean-room Patch 7.42 kit:
 *   Q Overwhelming Odds: 600u AoE, 40/70/100/130 magic base +
 *       40/70/100/130 per enemy hero + 14/16/18/20 per enemy unit,
 *       -100% MS slow for 0.3s, self +50/75/100/125 AS per hero hit and
 *       +10% MS for 6s, 18s CD, 90/105/120/135 mana, 0.3s cast point.
 *   W Press the Attack: 700 range ally, strong dispel, 5s +24/36/48/60
 *       HP/s regen and +13/16/19/22% MS, BKB immunity buff,
 *       16/15/14/13s CD, 90 mana, 0.2s cast point.
 *   E Moment of Courage: passive 1/7, 1/6, 1/5, 1/4 PRD chance when attacked
 *       to counterattack for 100% damage and lifesteal 55/65/75/85%,
 *       1s buff, 0.3s internal CD.
 *   R Duel: 200 range, 4/4.5/5s BKB-piercing taunt/stun + silence + mute on
 *       target (muted self), winner gains +10/20/30 permanent damage,
 *       60/55/50s CD, 80/100/120 mana, 0.3s cast point.
 */

#define D2_MOD_LC_OVERWHELMING_ODDS      60401u
#define D2_MOD_LC_INTIMIDATE_SLOW        60402u
#define D2_MOD_LC_PRESS_THE_ATTACK       60403u
#define D2_MOD_LC_MOMENT_OF_COURAGE      60404u
#define D2_MOD_LC_MOMENT_PROC_BUFF       60405u
#define D2_MOD_LC_DUEL                   60406u
#define D2_MOD_LC_DUEL_REWARD            60407u

DOTA_HD int d2_hero_legion_commander_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_legion_commander_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_legion_commander_overwhelming_odds_damage(int rank) {
    static const float v[4] = { 40.0f, 70.0f, 100.0f, 130.0f };
    return v[d2_hero_legion_commander_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_legion_commander_overwhelming_odds_per_hero(int rank) {
    return d2_hero_legion_commander_overwhelming_odds_damage(rank);
}

DOTA_HD float d2_hero_legion_commander_overwhelming_odds_per_unit(int rank) {
    static const float v[4] = { 14.0f, 16.0f, 18.0f, 20.0f };
    return v[d2_hero_legion_commander_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_legion_commander_overwhelming_odds_total_damage(
    int rank, int enemy_heroes, int enemy_units) {
    if (enemy_heroes < 0) enemy_heroes = 0;
    if (enemy_units < 0) enemy_units = 0;
    int r4 = d2_hero_legion_commander_clamp4(rank);
    return d2_hero_legion_commander_overwhelming_odds_damage(r4)
         + d2_hero_legion_commander_overwhelming_odds_per_hero(r4)
           * (float)enemy_heroes
         + d2_hero_legion_commander_overwhelming_odds_per_unit(r4)
           * (float)enemy_units;
}

DOTA_HD float d2_hero_legion_commander_overwhelming_odds_as_bonus(int rank) {
    static const float v[4] = { 50.0f, 75.0f, 100.0f, 125.0f };
    return v[d2_hero_legion_commander_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_legion_commander_overwhelming_odds_slow_duration(void) {
    return 0.3f;
}

DOTA_HD float d2_hero_legion_commander_overwhelming_odds_duration(void) {
    return 6.0f;
}

DOTA_HD float d2_hero_legion_commander_overwhelming_odds_radius(void) {
    return 600.0f;
}

DOTA_HD float d2_hero_legion_commander_press_the_attack_duration(void) {
    return 5.0f;
}

DOTA_HD float d2_hero_legion_commander_press_the_attack_hp_regen(int rank) {
    static const float v[4] = { 24.0f, 36.0f, 48.0f, 60.0f };
    return v[d2_hero_legion_commander_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_legion_commander_press_the_attack_ms_pct(int rank) {
    static const float v[4] = { 13.0f, 16.0f, 19.0f, 22.0f };
    return v[d2_hero_legion_commander_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_legion_commander_press_the_attack_range(void) {
    return 700.0f;
}

DOTA_HD int d2_hero_legion_commander_moment_trigger_attacks(int rank) {
    static const int v[4] = { 7, 6, 5, 4 };
    return v[d2_hero_legion_commander_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_legion_commander_moment_chance(int rank) {
    return 1.0f / (float)d2_hero_legion_commander_moment_trigger_attacks(rank);
}

DOTA_HD float d2_hero_legion_commander_moment_lifesteal_pct(int rank) {
    static const float v[4] = { 55.0f, 65.0f, 75.0f, 85.0f };
    return v[d2_hero_legion_commander_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_legion_commander_moment_secondary_damage_pct(void) {
    return 1.0f;
}

DOTA_HD float d2_hero_legion_commander_moment_buff_duration(void) {
    return 1.0f;
}

DOTA_HD float d2_hero_legion_commander_duel_duration(int rank) {
    static const float v[3] = { 4.0f, 4.5f, 5.0f };
    return v[d2_hero_legion_commander_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_legion_commander_duel_reward_damage(int rank) {
    static const float v[3] = { 10.0f, 20.0f, 30.0f };
    return v[d2_hero_legion_commander_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_legion_commander_duel_range(void) {
    return 200.0f;
}

DOTA_HD void d2_hero_legion_commander_strong_dispel(D2HeroExtState *ext,
                                                    D2Hero *h, int target) {
    if (!ext || !h || target < 0 || target >= D2_MAX_HEROES) return;
    d2_mod_dispel(&ext->mods[target], 1, 1);
    float stun = 0.0f, sil = 0.0f;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (!m->active) continue;
        float rem = m->remaining < 0.0f ? m->duration : m->remaining;
        if ((m->state_mask & D2_STATE_STUNNED) != 0u && rem > stun) stun = rem;
        if ((m->state_mask & D2_STATE_SILENCED) != 0u && rem > sil) sil = rem;
    }
    h->stun_timer = stun;
    h->silence_timer = sil;
}

DOTA_HD int d2_hero_legion_commander_pick_enemy(D2EnvState *env, int caster,
                                                int target_idx, float tx,
                                                float ty, float max_range) {
    const D2Hero *h = &env->heroes[caster];
    float r2 = (max_range > 0.0f) ? max_range * max_range : 1e30f;
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            float dx = cand->x - h->x, dy = cand->y - h->y;
            if (dx * dx + dy * dy <= r2) return target_idx;
        }
    }
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    int best = -1;
    float best_d2 = r2;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x, cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

/* Moment of Courage: PRD counterattack when caster is attacked. */
DOTA_HD int d2_hero_legion_commander_moment_of_courage_attack(
    D2EnvState *env, D2HeroExtState *ext, int caster, int attacker,
    float attack_dmg) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (attacker < 0 || attacker >= D2_MAX_HEROES || attacker == caster) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *a = &env->heroes[attacker];
    if (!h->alive || !a->alive || a->max_hp <= 0.0f || a->team == h->team) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    rank = d2_hero_legion_commander_clamp4(rank);
    float chance = d2_hero_legion_commander_moment_chance(rank);
    if (!d2_prd_roll(chance, &ext->prd_streak[caster][2], &env->rng_state)) {
        return 0;
    }
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    float raw = attack_dmg
              * d2_hero_legion_commander_moment_secondary_damage_pct();
    float dealt = d2_hc_deal_hero_damage(env, ext, caster, attacker, raw,
                                         D2_DMG_PHYSICAL, 0);
    float heal = dealt
               * d2_hero_legion_commander_moment_lifesteal_pct(rank) * 0.01f;
    if (heal > 0.0f) d2_hc_heal(env, caster, heal);

    D2Modifier buff{};
    buff.mod_id = D2_MOD_LC_MOMENT_PROC_BUFF;
    buff.caster_slot = (int8_t)caster;
    buff.flags = 0u;
    buff.duration = d2_hero_legion_commander_moment_buff_duration();
    d2_hc_apply_mod(env, ext, caster, &buff);
    return 1;
}

/* Resolve Duel: clears duel links and rewards permanent damage if caster won. */
DOTA_HD float d2_hero_legion_commander_duel_win(D2EnvState *env,
                                                D2HeroExtState *ext,
                                                int caster, int winner_slot) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        for (int k = 0; k < D2_MAX_MODS_PER_HERO; ++k) {
            D2Modifier *m = &ext->mods[i].mods[k];
            if (m->active && m->mod_id == D2_MOD_LC_DUEL) m->active = 0;
        }
    }
    if (winner_slot != caster) return 0.0f;
    if (!env->heroes[caster].alive) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 3);
    if (rank <= 0) return 0.0f;
    rank = d2_hero_legion_commander_clamp3(rank);
    float reward = d2_hero_legion_commander_duel_reward_damage(rank);
    D2Modifier m{};
    m.mod_id = D2_MOD_LC_DUEL_REWARD;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = -1.0f;
    m.stacks = 1;
    m.max_stacks = 255;
    m.delta_dmg = reward;
    d2_hc_apply_mod(env, ext, caster, &m);
    return reward;
}

DOTA_HD int d2_hero_legion_commander_cast(D2EnvState *env,
                                          D2HeroExtState *ext,
                                          const D2MapData *map, int caster,
                                          int slot, float tx, float ty,
                                          int target_idx) {
    (void)map;
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Overwhelming Odds - AoE magic scaling with nearby units. */
        if (!ext) return 0;
        int r4 = d2_hero_legion_commander_clamp4(rank);
        float rad = d2_hero_legion_commander_overwhelming_odds_radius();
        float r2 = rad * rad;
        int enemy_heroes = 0;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy <= r2) ++enemy_heroes;
        }
        int enemy_units = 0;
        for (int i = 0; i < D2_MAX_CREEPS; ++i) {
            D2Creep *c = &env->creeps[i];
            if (!c->alive || c->max_hp <= 0.0f || c->team == h->team) continue;
            float dx = c->x - h->x, dy = c->y - h->y;
            if (dx * dx + dy * dy <= r2) ++enemy_units;
        }
        float raw = d2_hero_legion_commander_overwhelming_odds_total_damage(
            r4, enemy_heroes, enemy_units);
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > r2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, raw, D2_DMG_MAGICAL, 0);
            if (e->alive) {
                D2Modifier slow{};
                slow.mod_id = D2_MOD_LC_INTIMIDATE_SLOW;
                slow.caster_slot = (int8_t)caster;
                slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                slow.duration =
                    d2_hero_legion_commander_overwhelming_odds_slow_duration();
                slow.delta_ms_pct = -1.0f;
                d2_hc_apply_mod(env, ext, i, &slow);
            }
        }
        D2Modifier buff{};
        buff.mod_id = D2_MOD_LC_OVERWHELMING_ODDS;
        buff.caster_slot = (int8_t)caster;
        buff.flags = 0u;
        buff.duration = d2_hero_legion_commander_overwhelming_odds_duration();
        buff.delta_as = d2_hero_legion_commander_overwhelming_odds_as_bonus(r4)
                      * (float)enemy_heroes;
        buff.delta_ms_pct = 0.10f;
        d2_hc_apply_mod(env, ext, caster, &buff);
        return 1;
    }

    if (slot == 1) {
        /* W: Press the Attack - strong dispel + HoT + MS/BKB buff. */
        if (!ext) return 0;
        int r4 = d2_hero_legion_commander_clamp4(rank);
        int tgt = caster;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster) {
            D2Hero *a = &env->heroes[target_idx];
            if (a->alive && a->max_hp > 0.0f && a->team == h->team) {
                float dx = a->x - h->x, dy = a->y - h->y;
                float cr =
                    d2_hero_legion_commander_press_the_attack_range();
                if (dx * dx + dy * dy <= cr * cr) tgt = target_idx;
            }
        }
        D2Hero *a = &env->heroes[tgt];
        d2_hero_legion_commander_strong_dispel(ext, a, tgt);
        D2Modifier m{};
        m.mod_id = D2_MOD_LC_PRESS_THE_ATTACK;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_legion_commander_press_the_attack_duration();
        m.tick_interval = 1.0f;
        m.dot_dmg = -d2_hero_legion_commander_press_the_attack_hp_regen(r4);
        m.dot_dmg_type = D2_DMG_PURE;
        m.delta_ms_pct =
            d2_hero_legion_commander_press_the_attack_ms_pct(r4) * 0.01f;
        m.state_mask = D2_STATE_BKB;
        return d2_hc_apply_mod(env, ext, tgt, &m);
    }

    if (slot == 2) {
        /* E: Moment of Courage passive marker (procs via attack helper). */
        if (!ext) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_LC_MOMENT_OF_COURAGE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.stacks = 1;
        m.max_stacks = 1;
        return d2_hc_apply_mod(env, ext, caster, &m);
    }

    /* slot == 3: Duel - BKB-piercing taunt/stun + silence + mute. */
    if (!ext) return 0;
    int r3 = d2_hero_legion_commander_clamp3(rank);
    int tgt = d2_hero_legion_commander_pick_enemy(
        env, caster, target_idx, tx, ty,
        d2_hero_legion_commander_duel_range());
    if (tgt < 0) return 0;
    float dur = d2_hero_legion_commander_duel_duration(r3);
    D2Modifier duel{};
    duel.mod_id = D2_MOD_LC_DUEL;
    duel.caster_slot = (int8_t)caster;
    duel.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                 D2_MOD_FLAG_PIERCES_BKB;
    duel.duration = dur;
    duel.state_mask = D2_STATE_STUNNED | D2_STATE_SILENCED | D2_STATE_MUTED;
    int ok = d2_hc_apply_mod(env, ext, tgt, &duel);

    D2Modifier self_duel{};
    self_duel.mod_id = D2_MOD_LC_DUEL;
    self_duel.caster_slot = (int8_t)caster;
    self_duel.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
    self_duel.duration = dur;
    self_duel.state_mask = D2_STATE_MUTED;
    d2_hc_apply_mod(env, ext, caster, &self_duel);
    return ok;
}

#endif /* DOTA2_HERO_LEGION_COMMANDER_CUH */
