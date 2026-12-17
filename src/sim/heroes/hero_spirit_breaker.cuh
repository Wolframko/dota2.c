#ifndef DOTA2_HERO_SPIRIT_BREAKER_CUH
#define DOTA2_HERO_SPIRIT_BREAKER_CUH

#include "hero_common.cuh"

/*
 * Spirit Breaker (npc_dota_hero_spirit_breaker, hero_id = 71) - clean-room
 * Patch 7.42 numeric kit:
 *   Q Charge of Darkness: 0.1s cast point, 22/19/16/13s CD, 80/90/100/110 mana,
 *       dash to target at 275/325/375/425 move speed, 275u bash radius,
 *       1.3/1.6/1.9/2.2s stun, applies Greater Bash nuke + knockback.
 *   W Bulldoze: 7s self buff, +8/12/16/20% MS, +40/50/60/70% status resistance,
 *       22/20/18/16s CD, 30/40/50/60 mana.
 *   E Greater Bash: passive 17% PRD chance, 24/28/32/36 base + 25% of movement
 *       speed as BKB-piercing magical damage, 0.9/1.1/1.3/1.5s stun,
 *       143/152/158/162u knockback over 0.5s, +17% self MS for 3s,
 *       1.2s CD.
 *   R Nether Strike: 700 range BKB-piercing teleport behind target,
 *       150/250/350 bonus magical nuke + Greater Bash stun/nuke,
 *       75/55/35s CD, 125/150/175 mana, 1.0s cast point.
 */

#define D2_MOD_SB_CHARGE 57101u
#define D2_MOD_SB_BULLDOZE 57102u
#define D2_MOD_SB_GREATER_BASH 57103u
#define D2_MOD_SB_BASH_STUN 57104u
#define D2_MOD_SB_BASH_BUFF 57105u

DOTA_HD int d2_hero_spirit_breaker_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_spirit_breaker_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_spirit_breaker_charge_stun(int rank) {
    static const float v[4] = { 1.3f, 1.6f, 1.9f, 2.2f };
    return v[d2_hero_spirit_breaker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_spirit_breaker_charge_speed(int rank) {
    static const float v[4] = { 275.0f, 325.0f, 375.0f, 425.0f };
    return v[d2_hero_spirit_breaker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_spirit_breaker_charge_radius(void) {
    return 275.0f;
}

DOTA_HD float d2_hero_spirit_breaker_bulldoze_ms_pct(int rank) {
    static const float v[4] = { 8.0f, 12.0f, 16.0f, 20.0f };
    return v[d2_hero_spirit_breaker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_spirit_breaker_bulldoze_status_res_pct(int rank) {
    static const float v[4] = { 40.0f, 50.0f, 60.0f, 70.0f };
    return v[d2_hero_spirit_breaker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_spirit_breaker_bulldoze_duration(void) {
    return 7.0f;
}

DOTA_HD float d2_hero_spirit_breaker_greater_bash_chance(void) {
    return 0.17f;
}

DOTA_HD float d2_hero_spirit_breaker_greater_bash_base_damage(int rank) {
    static const float v[4] = { 24.0f, 28.0f, 32.0f, 36.0f };
    return v[d2_hero_spirit_breaker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_spirit_breaker_greater_bash_stun(int rank) {
    static const float v[4] = { 0.9f, 1.1f, 1.3f, 1.5f };
    return v[d2_hero_spirit_breaker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_spirit_breaker_greater_bash_knockback(int rank) {
    static const float v[4] = { 143.0f, 152.0f, 158.0f, 162.0f };
    return v[d2_hero_spirit_breaker_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_spirit_breaker_greater_bash_knockback_duration(void) {
    return 0.5f;
}

DOTA_HD float d2_hero_spirit_breaker_greater_bash_ms_pct(void) {
    return 0.17f;
}

DOTA_HD float d2_hero_spirit_breaker_greater_bash_ms_duration(void) {
    return 3.0f;
}

/* Greater Bash magical nuke: base damage + 25% of Spirit Breaker's MS. */
DOTA_HD float d2_hero_spirit_breaker_greater_bash_damage(int rank,
                                                         float move_speed) {
    if (move_speed < 0.0f) move_speed = 0.0f;
    return d2_hero_spirit_breaker_greater_bash_base_damage(rank)
         + move_speed * 0.25f;
}

DOTA_HD float d2_hero_spirit_breaker_nether_strike_damage(int rank) {
    static const float v[3] = { 150.0f, 250.0f, 350.0f };
    return v[d2_hero_spirit_breaker_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_spirit_breaker_nether_strike_range(void) {
    return 700.0f;
}

/*
 * Apply a guaranteed Greater Bash to `target`: MS-scaled magical nuke,
 * BKB-piercing stun, knockback away from caster, and self +17% MS buff.
 * `bash_rank` scales the base nuke/knockback; `stun_override > 0` replaces
 * the Greater Bash stun duration (used by Charge of Darkness).
 */
DOTA_HD int d2_hero_spirit_breaker_apply_greater_bash(D2EnvState *env,
                                                      D2HeroExtState *ext,
                                                      int caster, int target,
                                                      int bash_rank,
                                                      float stun_override) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES || target == caster) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f) return 0;
    bash_rank = d2_hero_spirit_breaker_clamp4(bash_rank);
    float raw = d2_hero_spirit_breaker_greater_bash_damage(bash_rank,
                                                            h->move_speed);
    d2_hc_deal_hero_damage(env, ext, caster, target, raw,
                           D2_DMG_MAGICAL, 1);
    float stun_dur = (stun_override > 0.0f)
                        ? stun_override
                        : d2_hero_spirit_breaker_greater_bash_stun(bash_rank);
    if (t->alive && ext) {
        D2Modifier st{};
        st.mod_id = D2_MOD_SB_BASH_STUN;
        st.caster_slot = (int8_t)caster;
        st.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
        st.duration = stun_dur;
        st.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, target, &st);
    }
    if (t->alive) {
        /* Knock the target away from Spirit Breaker. */
        float dx = t->x - h->x;
        float dy = t->y - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        float nx, ny;
        if (d > 1e-4f) {
            nx = dx / d;
            ny = dy / d;
        } else {
            nx = cosf(h->yaw);
            ny = sinf(h->yaw);
        }
        float kb = d2_hero_spirit_breaker_greater_bash_knockback(bash_rank);
        t->x += nx * kb;
        t->y += ny * kb;
    }
    if (h->alive && ext) {
        D2Modifier buff{};
        buff.mod_id = D2_MOD_SB_BASH_BUFF;
        buff.caster_slot = (int8_t)caster;
        buff.flags = 0u;
        buff.duration = d2_hero_spirit_breaker_greater_bash_ms_duration();
        buff.delta_ms_pct = d2_hero_spirit_breaker_greater_bash_ms_pct();
        d2_hc_apply_mod(env, ext, caster, &buff);
    }
    return 1;
}

/* E Greater Bash PRD attack roll (17%, persistent streak in slot 2). */
DOTA_HD int d2_hero_spirit_breaker_greater_bash_attack(D2EnvState *env,
                                                       D2HeroExtState *ext,
                                                       int caster,
                                                       int target) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES || target == caster) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    rank = d2_hero_spirit_breaker_clamp4(rank);
    if (!d2_prd_roll(d2_hero_spirit_breaker_greater_bash_chance(),
                     &ext->prd_streak[caster][2], &env->rng_state)) {
        return 0;
    }
    return d2_hero_spirit_breaker_apply_greater_bash(
        env, ext, caster, target, rank,
        d2_hero_spirit_breaker_greater_bash_stun(rank));
}

DOTA_HD int d2_hero_spirit_breaker_pick_enemy(D2EnvState *env, int caster,
                                              int target_idx, float tx,
                                              float ty, float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            if (max_range <= 0.0f) return target_idx;
            float dx = cand->x - h->x, dy = cand->y - h->y;
            if (dx * dx + dy * dy <= max_range * max_range) return target_idx;
        }
    }
    int best = -1;
    float best_d2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    (void)tx; (void)ty;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

DOTA_HD int d2_hero_spirit_breaker_cast(D2EnvState *env, D2HeroExtState *ext,
                                        const D2MapData *map, int caster,
                                        int slot, float tx, float ty,
                                        int target_idx) {
    (void)tx; (void)ty;
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Charge of Darkness - rush to target and force Greater Bash. */
        int tgt = d2_hero_spirit_breaker_pick_enemy(env, caster, target_idx,
                                                    0.0f, 0.0f, 0.0f);
        if (tgt < 0) return 0;
        D2Hero *t = &env->heroes[tgt];
        int r4 = d2_hero_spirit_breaker_clamp4(rank);
        d2_hc_blink_to(env, map, caster, t->x, t->y, 6000.0f);
        int bash_rank = d2_hc_ability_rank(env, ext, caster, 2);
        if (bash_rank <= 0) bash_rank = 1;
        bash_rank = d2_hero_spirit_breaker_clamp4(bash_rank);
        (void)bash_rank;
        if (ext) {
            D2Modifier rush{};
            rush.mod_id = D2_MOD_SB_CHARGE;
            rush.caster_slot = (int8_t)caster;
            rush.flags = 0u;
            rush.duration = 1.0f;
            rush.delta_ms_pct = d2_hero_spirit_breaker_greater_bash_ms_pct();
            d2_hc_apply_mod(env, ext, caster, &rush);
            /* Live 7.42 Hero Demo: Charge applies the stun only (no nuke). */
            D2Modifier st{};
            st.mod_id = D2_MOD_SB_BASH_STUN;
            st.caster_slot = (int8_t)caster;
            st.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
            st.duration = d2_hero_spirit_breaker_charge_stun(r4);
            st.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, tgt, &st);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Bulldoze - self MS + status resistance buff. */
        int r4 = d2_hero_spirit_breaker_clamp4(rank);
        if (!ext) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_SB_BULLDOZE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_spirit_breaker_bulldoze_duration();
        m.delta_ms_pct = d2_hero_spirit_breaker_bulldoze_ms_pct(r4) * 0.01f;
        m.delta_status_res = d2_hero_spirit_breaker_bulldoze_status_res_pct(r4) * 0.01f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 2) {
        /* E: Greater Bash passive marker (procs via attack helper). */
        int r4 = d2_hero_spirit_breaker_clamp4(rank);
        if (!ext) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_SB_GREATER_BASH;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.stacks = 1;
        m.max_stacks = 1;
        d2_hc_apply_mod(env, ext, caster, &m);
        (void)r4;
        return 1;
    }

    /* slot == 3: Nether Strike - teleport behind target + Greater Bash + nuke. */
    int r3 = d2_hero_spirit_breaker_clamp3(rank);
    int tgt = d2_hero_spirit_breaker_pick_enemy(
        env, caster, target_idx, 0.0f, 0.0f,
        d2_hero_spirit_breaker_nether_strike_range());
    if (tgt < 0) return 0;
    D2Hero *t = &env->heroes[tgt];
    float dx = t->x - h->x;
    float dy = t->y - h->y;
    float d = sqrtf(dx * dx + dy * dy);
    float nx, ny;
    if (d > 1e-4f) {
        nx = dx / d;
        ny = dy / d;
    } else {
        nx = cosf(h->yaw);
        ny = sinf(h->yaw);
    }
    /* Land just behind the target relative to the approach direction. */
    float bx = t->x + nx * 80.0f;
    float by = t->y + ny * 80.0f;
    d2_hc_blink_to(env, map, caster, bx, by, 700.0f);
    d2_hc_deal_hero_damage(env, ext, caster, tgt,
                           d2_hero_spirit_breaker_nether_strike_damage(r3),
                           D2_DMG_MAGICAL, 1);
    (void)t;
    return 1;
}

#endif /* DOTA2_HERO_SPIRIT_BREAKER_CUH */
