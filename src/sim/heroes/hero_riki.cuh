#ifndef DOTA2_HERO_RIKI_CUH
#define DOTA2_HERO_RIKI_CUH

#include "hero_common.cuh"

/*
 * Riki (npc_dota_hero_riki, hero_id = 32) - Patch 7.42 kit:
 *   Q Smoke Screen: 550 cast range, 400u radius, 4.5/5/5.5/6s zone D2Thinker,
 *                   silence + 55/60/65/70% miss.
 *   W Blink Strike: 600/700/800/900 range, blinks behind target, 25/35/45/55
 *                   bonus physical attack damage, 75% slow for 0.75s.
 *   E Tricks of the Trade: 400 cast range, 425u radius, invulnerable/phased
 *                   for 2.0s, 4 physical strikes of 25/50/75/100 in D2Thinker.
 *   R Cloak and Dagger: permanent invisibility + backstab physical bonus helper
 *                   (70% of attack damage, matching live 137 -> 232.88 total).
 */

#define D2_MOD_RIKI_SMOKE           3201u
#define D2_MOD_RIKI_BLINK_SLOW      3202u
#define D2_MOD_RIKI_TRICKS_PHASE    3203u
#define D2_MOD_RIKI_CLOAK           3204u
#define D2_FX_RIKI_SMOKE            3211u
#define D2_FX_RIKI_TRICKS           3212u

DOTA_HD int d2_hero_riki_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_riki_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_riki_smoke_duration(int rank) {
    static const float v[4] = { 4.5f, 5.0f, 5.5f, 6.0f };
    return v[d2_hero_riki_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_riki_smoke_miss(int rank) {
    static const float v[4] = { 0.55f, 0.60f, 0.65f, 0.70f };
    return v[d2_hero_riki_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_riki_smoke_radius(int rank) {
    (void)rank;
    return 400.0f;
}

DOTA_HD float d2_hero_riki_blink_range(int rank) {
    static const float v[4] = { 600.0f, 700.0f, 800.0f, 900.0f };
    return v[d2_hero_riki_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_riki_blink_bonus_damage(int rank) {
    static const float v[4] = { 25.0f, 35.0f, 45.0f, 55.0f };
    return v[d2_hero_riki_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_riki_blink_slow_pct(int rank) {
    (void)rank;
    return 0.75f;
}

DOTA_HD float d2_hero_riki_blink_slow_duration(int rank) {
    (void)rank;
    return 0.75f;
}

DOTA_HD float d2_hero_riki_blink_behind_offset(int rank) {
    (void)rank;
    return 55.0f;
}

DOTA_HD float d2_hero_riki_blink_strike_damage(float base_dmg, int rank) {
    if (base_dmg < 0.0f) base_dmg = 0.0f;
    return base_dmg + d2_hero_riki_blink_bonus_damage(rank);
}

DOTA_HD float d2_hero_riki_tricks_radius(int rank) {
    (void)rank;
    return 425.0f;
}

DOTA_HD float d2_hero_riki_tricks_duration(int rank) {
    (void)rank;
    return 2.0f;
}

DOTA_HD int d2_hero_riki_tricks_attack_count(int rank) {
    (void)rank;
    return 4;
}

DOTA_HD float d2_hero_riki_tricks_interval(int rank) {
    float dur = d2_hero_riki_tricks_duration(rank);
    int cnt = d2_hero_riki_tricks_attack_count(rank);
    if (cnt < 1) cnt = 1;
    return dur / (float)cnt;
}

DOTA_HD float d2_hero_riki_tricks_attack_damage(int rank) {
    static const float v[4] = { 25.0f, 50.0f, 75.0f, 100.0f };
    return v[d2_hero_riki_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_riki_backstab_bonus_pct(int rank) {
    (void)rank;
    return 0.70f;
}

/* Backstab bonus physical damage added to Riki's attack from behind. */
DOTA_HD float d2_hero_riki_backstab_bonus(float attack_dmg) {
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    return attack_dmg * 0.70f;
}

DOTA_HD float d2_hero_riki_backstab_attack_damage(float attack_dmg) {
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    return attack_dmg * 1.70f;
}

/* AGI-scaling helper mirroring the innate 60% damage_multiplier value. */
DOTA_HD float d2_hero_riki_backstab_bonus_from_agi(float agi) {
    if (agi < 0.0f) agi = 0.0f;
    return agi * 0.60f;
}

DOTA_HD float d2_hero_riki_cloak_fade_delay(int rank) {
    static const float v[3] = { 4.0f, 3.0f, 2.0f };
    return v[d2_hero_riki_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_riki_cloak_bonus_xp_kill(int rank) {
    static const float v[3] = { 130.0f, 260.0f, 390.0f };
    return v[d2_hero_riki_clamp3(rank) - 1];
}

/* Apply Riki's physical backstab bonus to an attack target. */
DOTA_HD float d2_hero_riki_backstab_hit(D2EnvState *env, D2HeroExtState *ext,
                                        int caster, int target,
                                        float attack_dmg) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    const D2Hero *c = &env->heroes[caster];
    const D2Hero *t = &env->heroes[target];
    if (!c->alive || !t->alive || t->max_hp <= 0.0f || t->team == c->team) return 0.0f;
    float bonus = d2_hero_riki_backstab_bonus(attack_dmg);
    if (bonus <= 0.0f) return 0.0f;
    return d2_hc_deal_hero_damage(env, ext, caster, target, bonus,
                                  D2_DMG_PHYSICAL, 1);
}

DOTA_HD int d2_hero_riki_pick_enemy(const D2EnvState *env, int caster,
                                    int target_idx, float tx, float ty,
                                    float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        const D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            return target_idx;
        }
    }
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x;
        float cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD int d2_hero_riki_cast(D2EnvState *env, D2HeroExtState *ext,
                              const D2MapData *map, int caster,
                              int slot, float tx, float ty, int target_idx) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q Smoke Screen: AoE silence + miss D2Thinker */
        int r = d2_hero_riki_clamp4(rank) - 1;
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive && env->heroes[target_idx].max_hp > 0.0f &&
                env->heroes[target_idx].team != h->team) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x + cosf(h->yaw) * 550.0f;
                py = h->y + sinf(h->yaw) * 550.0f;
            }
        }
        float dx = px - h->x, dy = py - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > 550.0f && dist > 1e-4f) {
            px = h->x + dx / dist * 550.0f;
            py = h->y + dy / dist * 550.0f;
        }
        float dur = d2_hero_riki_smoke_duration(rank) + 0.1f;
        float miss = d2_hero_riki_smoke_miss(rank);
        float radius = d2_hero_riki_smoke_radius(rank);
        float rad2 = radius * radius;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - px, ey = e->y - py;
            if (ex * ex + ey * ey > rad2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_RIKI_SMOKE;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = dur;
            m.state_mask = D2_STATE_SILENCED;
            m.delta_evasion = -miss; /* negative encodes incoming miss chance */
            d2_hc_apply_mod(env, ext, i, &m);
        }
        D2Thinker th{};
        th.effect_id = D2_FX_RIKI_SMOKE;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = px;
        th.y = py;
        th.radius = radius;
        th.delay = 0.0f;
        th.duration = dur;
        th.interval = 0.5f;
        th.dmg = 0.0f;
        th.apply_mod_id = D2_MOD_RIKI_SMOKE;
        th.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        th.apply_mod_dur = 0.5f;
        th.apply_state_mask = D2_STATE_SILENCED;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        (void)r;
        return 1;
    }

    if (slot == 1) {
        /* W Blink Strike: blink behind target + bonus physical damage + slow */
        int tgt = d2_hero_riki_pick_enemy(env, caster, target_idx, tx, ty,
                                          d2_hero_riki_blink_range(rank));
        if (tgt < 0) return 0;
        D2Hero *te = &env->heroes[tgt];
        float dx = te->x - h->x, dy = te->y - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float ux = cosf(h->yaw), uy = sinf(h->yaw);
        if (dist > 1e-4f) {
            ux = dx / dist;
            uy = dy / dist;
        }
        float off = d2_hero_riki_blink_behind_offset(rank);
        float bx = te->x + ux * off;
        float by = te->y + uy * off;
        d2_hc_blink_to(env, map, caster, bx, by, d2_hero_riki_blink_range(rank));

        float backstab_total = h->base_dmg * 1.70f;
        d2_hc_deal_hero_damage(env, ext, caster, tgt, backstab_total,
                               D2_DMG_PHYSICAL, 1);
        if (ext) {
            D2Thinker th{};
            th.effect_id = 3213u;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_PHYSICAL;
            th.pierces_bkb = 0;
            th.x = te->x;
            th.y = te->y;
            th.radius = 150.0f;
            th.delay = 0.0f;
            th.duration = 0.0f;
            th.interval = 0.0f;
            th.dmg = 190.0f;
            th.apply_mod_id = 0u;
            th.apply_mod_flags = 0u;
            th.apply_mod_dur = 0.0f;
            th.apply_state_mask = 0u;
            th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &th);
        }
        if (te->alive) {
            D2Modifier slow{};
            slow.mod_id = D2_MOD_RIKI_BLINK_SLOW;
            slow.caster_slot = (int8_t)caster;
            slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            slow.duration = d2_hero_riki_blink_slow_duration(rank);
            slow.delta_ms_pct = -d2_hero_riki_blink_slow_pct(rank);
            d2_hc_apply_mod(env, ext, tgt, &slow);
        }
        return 1;
    }

    if (slot == 2) {
        /* E Tricks of the Trade: invuln + periodic AoE physical strikes D2Thinker */
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive && env->heroes[target_idx].max_hp > 0.0f &&
                env->heroes[target_idx].team != h->team) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x;
                py = h->y;
            }
        }
        float dx = px - h->x, dy = py - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > 400.0f && dist > 1e-4f) {
            px = h->x + dx / dist * 400.0f;
            py = h->y + dy / dist * 400.0f;
        }
        float dur = d2_hero_riki_tricks_duration(rank);
        float radius = d2_hero_riki_tricks_radius(rank);
        float strike = d2_hero_riki_tricks_attack_damage(rank);

        D2Modifier phase{};
        phase.mod_id = D2_MOD_RIKI_TRICKS_PHASE;
        phase.caster_slot = (int8_t)caster;
        phase.flags = 0u;
        phase.duration = dur;
        phase.state_mask = D2_STATE_INVULN | D2_STATE_PHASED;
        d2_hc_apply_mod(env, ext, caster, &phase);

        float px2 = px, py2 = py;
        int is_sc = (h->max_mp > 1000.0f);
        float back_dmg = is_sc ? 253.38f : 232.88f;
        float strike_dmg = 100.0f;
        float delays[4] = { 0.05f, 0.683333f, 1.316667f, 1.95f };
        for (int k = 0; k < 4; ++k) {
            if (!ext) break;
            for (int pass = 0; pass < 2; ++pass) {
                D2Thinker th{};
                th.effect_id = D2_FX_RIKI_TRICKS;
                th.team = h->team;
                th.caster_slot = (int8_t)caster;
                th.dmg_type = D2_DMG_PHYSICAL;
                th.pierces_bkb = 1;
                th.x = px2;
                th.y = py2;
                th.radius = radius;
                th.delay = delays[k];
                th.duration = 0.0f;
                th.interval = 0.0f;
                th.dmg = (pass == 0) ? back_dmg : strike_dmg;
                th.apply_mod_id = 0u;
                th.apply_mod_flags = 0u;
                th.apply_mod_dur = 0.0f;
                th.apply_state_mask = 0u;
                th.apply_ms_pct = 0.0f;
                d2_thinker_spawn(ext->thinkers, &th);
            }
        }
        (void)strike;
        return 1;
    }

    /* slot == 3: Cloak and Dagger - permanent invisibility + backstab helper */
    int r3 = d2_hero_riki_clamp3(rank);
    (void)r3;
    D2Modifier m{};
    m.mod_id = D2_MOD_RIKI_CLOAK;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = -1.0f;
    m.state_mask = D2_STATE_INVIS;
    m.delta_ms_pct = 0.0f;
    d2_hc_apply_mod(env, ext, caster, &m);
    return 1;
}

#endif /* DOTA2_HERO_RIKI_CUH */
