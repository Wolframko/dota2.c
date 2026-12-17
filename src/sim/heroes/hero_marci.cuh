#ifndef DOTA2_HERO_MARCI_CUH
#define DOTA2_HERO_MARCI_CUH

#include "hero_common.cuh"

/*
 * Marci (npc_dota_hero_marci, hero_id = 136) - clean-room Patch 7.42 kit:
 *   Q Dispose: grabs an ally or enemy within 175u and throws it 250u behind
 *       Marci over 0.5s; enemies in the 300u landing area take 60/150/240/330
 *       magical damage and are slowed 20/30/40/50% for 3s, primary stunned 0.5s.
 *   W Rebound: leaps up to 450/550/650/750u (1700 u/s); target ally gains
 *       +25% movement speed for 4s, enemies in 300u landing area take
 *       75/150/225/300 magical damage and are stunned 0.8/1.1/1.4/1.7s.
 *   E Bodyguard: passive grants Marci bonus attack damage (12/18/24/30%)
 *       and lifesteal (12/18/24/30%); casting on an ally shares 75% of the
 *       bonus, a 120/180/240/300 all-damage barrier and 7s bodyguard for both.
 *   R Unleash: 16s self buff, +15% MS and +700/925/1150 attack speed with
 *       5-charge flurry; pulses deal 50/100/150 magical damage in 800u and
 *       slow 30% MS / 60/80/100% attack speed for 2s.
 */

#define D2_MOD_MARCI_GRAPPLE_STUN        13601u
#define D2_MOD_MARCI_GRAPPLE_SLOW        13602u
#define D2_MOD_MARCI_COMPANION_MS        13603u
#define D2_MOD_MARCI_COMPANION_STUN      13604u
#define D2_MOD_MARCI_BODYGUARD_SELF      13605u
#define D2_MOD_MARCI_BODYGUARDED         13606u
#define D2_MOD_MARCI_UNLEASH             13607u
#define D2_MOD_MARCI_UNLEASH_FLURRY      13608u
#define D2_MOD_MARCI_UNLEASH_PULSE_SLOW  13609u

DOTA_HD int d2_hero_marci_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_marci_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

/* Q Dispose (marci_grapple) */
DOTA_HD float d2_hero_marci_grapple_damage(int rank) {
    static const float v[4] = { 60.0f, 150.0f, 240.0f, 330.0f };
    return v[d2_hero_marci_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_marci_grapple_slow_pct(int rank) {
    static const float v[4] = { 0.20f, 0.30f, 0.40f, 0.50f };
    return v[d2_hero_marci_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_marci_grapple_radius(void) { return 300.0f; }
DOTA_HD float d2_hero_marci_grapple_cast_range(void) { return 175.0f; }
DOTA_HD float d2_hero_marci_grapple_air_duration(void) { return 0.5f; }
DOTA_HD float d2_hero_marci_grapple_air_height(void) { return 150.0f; }
DOTA_HD float d2_hero_marci_grapple_throw_distance(void) { return 250.0f; }
DOTA_HD float d2_hero_marci_grapple_slow_duration(void) { return 3.0f; }
DOTA_HD float d2_hero_marci_grapple_pull_offset(void) { return 75.0f; }
DOTA_HD float d2_hero_marci_grapple_pull_angle(void) { return 230.0f; }

/* W Rebound (marci_companion_run) */
DOTA_HD float d2_hero_marci_companion_run_damage(int rank) {
    static const float v[4] = { 75.0f, 150.0f, 225.0f, 300.0f };
    return v[d2_hero_marci_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_marci_companion_run_stun(int rank) {
    static const float v[4] = { 0.8f, 1.1f, 1.4f, 1.7f };
    return v[d2_hero_marci_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_marci_companion_run_range(int rank) {
    static const float v[4] = { 450.0f, 550.0f, 650.0f, 750.0f };
    return v[d2_hero_marci_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_marci_companion_run_radius(void) { return 300.0f; }
DOTA_HD float d2_hero_marci_companion_run_ally_ms_pct(void) { return 0.25f; }
DOTA_HD float d2_hero_marci_companion_run_ally_duration(void) { return 4.0f; }
DOTA_HD float d2_hero_marci_companion_run_move_speed(void) { return 1700.0f; }
DOTA_HD float d2_hero_marci_companion_run_impact_offset(void) { return 64.0f; }

/* E Bodyguard (marci_bodyguard) */
DOTA_HD float d2_hero_marci_bodyguard_bonus_damage_pct(int rank) {
    static const float v[4] = { 0.12f, 0.18f, 0.24f, 0.30f };
    return v[d2_hero_marci_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_marci_bodyguard_bonus_damage(int rank,
                                                   float base_attack_dmg) {
    if (base_attack_dmg <= 0.0f) return 0.0f;
    return base_attack_dmg * d2_hero_marci_bodyguard_bonus_damage_pct(rank);
}

DOTA_HD float d2_hero_marci_bodyguard_lifesteal_pct(int rank) {
    static const float v[4] = { 0.12f, 0.18f, 0.24f, 0.30f };
    return v[d2_hero_marci_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_marci_bodyguard_duration(void) { return 7.0f; }
DOTA_HD float d2_hero_marci_bodyguard_partner_pct(void) { return 0.75f; }
DOTA_HD float d2_hero_marci_bodyguard_creep_lifesteal_reduction_pct(void) {
    return 0.40f;
}
DOTA_HD float d2_hero_marci_bodyguard_attack_range_buffer(void) {
    return 125.0f;
}
DOTA_HD float d2_hero_marci_bodyguard_counter_cooldown(void) {
    return 0.45f;
}
DOTA_HD float d2_hero_marci_bodyguard_shared_barrier(int rank) {
    static const float v[4] = { 120.0f, 180.0f, 240.0f, 300.0f };
    return v[d2_hero_marci_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_marci_bodyguard_barrier_replenish_pct(void) {
    return 0.30f;
}

DOTA_HD float d2_hero_marci_bodyguard_lifesteal_heal(D2EnvState *env,
                                                      int caster,
                                                      float dealt_dmg,
                                                      int rank) {
    if (!env || dealt_dmg <= 0.0f) return 0.0f;
    return d2_hc_heal(env, caster, dealt_dmg *
                      d2_hero_marci_bodyguard_lifesteal_pct(rank));
}

/* R Unleash (marci_unleash) */
DOTA_HD float d2_hero_marci_unleash_duration(void) { return 16.0f; }
DOTA_HD float d2_hero_marci_unleash_bonus_ms_pct(void) { return 0.15f; }
DOTA_HD float d2_hero_marci_unleash_flurry_as(int rank) {
    static const float v[3] = { 700.0f, 925.0f, 1150.0f };
    return v[d2_hero_marci_clamp3(rank) - 1];
}
DOTA_HD int d2_hero_marci_unleash_charges_per_flurry(void) { return 5; }
DOTA_HD float d2_hero_marci_unleash_time_between_flurries(void) {
    return 1.5f;
}
DOTA_HD float d2_hero_marci_unleash_pulse_damage(int rank) {
    static const float v[3] = { 50.0f, 100.0f, 150.0f };
    return v[d2_hero_marci_clamp3(rank) - 1];
}
DOTA_HD float d2_hero_marci_unleash_pulse_radius(void) { return 800.0f; }
DOTA_HD float d2_hero_marci_unleash_pulse_move_slow_pct(void) {
    return 0.30f;
}
DOTA_HD float d2_hero_marci_unleash_pulse_attack_slow_pct(int rank) {
    static const float v[3] = { 0.60f, 0.80f, 1.00f };
    return v[d2_hero_marci_clamp3(rank) - 1];
}
DOTA_HD float d2_hero_marci_unleash_pulse_debuff_duration(void) {
    return 2.0f;
}

/* Unleash flurry completion pulse: 800u AoE magic nuke + MS/AS slow for 2s. */
DOTA_HD int d2_hero_marci_unleash_pulse(D2EnvState *env, D2HeroExtState *ext,
                                        int caster, int rank,
                                        float x, float y) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    const D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int r = d2_hero_marci_clamp3(rank);
    float rad = d2_hero_marci_unleash_pulse_radius();
    float rad2 = rad * rad;
    float dmg = d2_hero_marci_unleash_pulse_damage(r);
    float ms_slow = d2_hero_marci_unleash_pulse_move_slow_pct();
    float as_slow = d2_hero_marci_unleash_pulse_attack_slow_pct(r) * 100.0f;
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - x, dy = e->y - y;
        if (dx * dx + dy * dy > rad2) continue;
        d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_MAGICAL, 0);
        D2Modifier slow{};
        slow.mod_id = D2_MOD_MARCI_UNLEASH_PULSE_SLOW;
        slow.caster_slot = (int8_t)caster;
        slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        slow.duration = d2_hero_marci_unleash_pulse_debuff_duration();
        slow.delta_ms_pct = -ms_slow;
        slow.delta_as = -as_slow;
        d2_hc_apply_mod(env, ext, i, &slow);
        ++hits;
    }
    return hits;
}

DOTA_HD int d2_hero_marci_cast(D2EnvState *env, D2HeroExtState *ext,
                               const D2MapData *map, int caster,
                               int slot, float tx, float ty, int target_idx) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q Dispose (marci_grapple): throw target 250u behind Marci. */
        int r = d2_hero_marci_clamp4(rank);
        int target = -1;
        float max_r = d2_hero_marci_grapple_cast_range();
        float max_r2 = max_r * max_r;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster) {
            D2Hero *cand = &env->heroes[target_idx];
            if (cand->alive && cand->max_hp > 0.0f) {
                float dx = cand->x - h->x, dy = cand->y - h->y;
                if (dx * dx + dy * dy <= max_r2) target = target_idx;
                else return 0;
            }
        }
        if (target < 0) {
            float best = max_r2;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (i == caster) continue;
                D2Hero *cand = &env->heroes[i];
                if (!cand->alive || cand->max_hp <= 0.0f) continue;
                float dx = cand->x - h->x, dy = cand->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; target = i; }
            }
        }
        if (target < 0) return 0;
        D2Hero *th = &env->heroes[target];
        float dx = th->x - h->x, dy = th->y - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float ux, uy;
        if (dist > 1e-4f) {
            ux = dx / dist; uy = dy / dist;
        } else {
            ux = cosf(h->yaw); uy = sinf(h->yaw);
        }
        float behind = d2_hero_marci_grapple_throw_distance();
        float lx = h->x - ux * behind;
        float ly = h->y - uy * behind;
        int enemy = (th->team != h->team);
        th->x = lx;
        th->y = ly;
        if (enemy) {
            D2Modifier stun{};
            stun.mod_id = D2_MOD_MARCI_GRAPPLE_STUN;
            stun.caster_slot = (int8_t)caster;
            stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            stun.duration = d2_hero_marci_grapple_air_duration();
            stun.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, target, &stun);

            float rad = d2_hero_marci_grapple_radius();
            float rad2 = rad * rad;
            float dmg = d2_hero_marci_grapple_damage(r);
            float slow_pct = d2_hero_marci_grapple_slow_pct(r);
            if (env->mode != 0) {
                /* Patch 7.42: landing damage lands after the 0.5s throw. */
                D2Thinker th{};
                th.effect_id = 13612u;
                th.team = h->team;
                th.caster_slot = (int8_t)caster;
                th.dmg_type = D2_DMG_MAGICAL;
                th.pierces_bkb = 0;
                th.x = lx;
                th.y = ly;
                th.radius = rad;
                th.delay = 16.0f / 30.0f;
                th.duration = 0.0f;
                th.interval = 0.0f;
                th.dmg = dmg;
                th.apply_mod_id = D2_MOD_MARCI_GRAPPLE_SLOW;
                th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
                th.apply_mod_dur = d2_hero_marci_grapple_slow_duration();
                th.apply_state_mask = 0u;
                th.apply_ms_pct = -slow_pct;
                d2_thinker_spawn(ext->thinkers, &th);
            } else {
                for (int i = 0; i < D2_MAX_HEROES; ++i) {
                    D2Hero *e = &env->heroes[i];
                    if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                    float ex = e->x - lx, ey = e->y - ly;
                    if (ex * ex + ey * ey > rad2) continue;
                    d2_hc_deal_hero_damage(env, ext, caster, i, dmg,
                                           D2_DMG_MAGICAL, 0);
                    D2Modifier slow{};
                    slow.mod_id = D2_MOD_MARCI_GRAPPLE_SLOW;
                    slow.caster_slot = (int8_t)caster;
                    slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                    slow.duration = d2_hero_marci_grapple_slow_duration();
                    slow.delta_ms_pct = -slow_pct;
                    d2_hc_apply_mod(env, ext, i, &slow);
                }
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* W Rebound (marci_companion_run): leap, ally MS buff, landing nuke+stun. */
        int r = d2_hero_marci_clamp4(rank);
        float range = d2_hero_marci_companion_run_range(r);
        int ally = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster) {
            D2Hero *cand = &env->heroes[target_idx];
            if (cand->alive && cand->max_hp > 0.0f && cand->team == h->team) {
                float dx = cand->x - h->x, dy = cand->y - h->y;
                if (dx * dx + dy * dy <= range * range) ally = target_idx;
                else return 0;
            }
        }
        if (ally < 0) {
            float best = range * range;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (i == caster) continue;
                D2Hero *cand = &env->heroes[i];
                if (!cand->alive || cand->max_hp <= 0.0f || cand->team != h->team) continue;
                float dx = cand->x - h->x, dy = cand->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; ally = i; }
            }
        }
        bool has_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
        float lx = h->x, ly = h->y;
        if (ally >= 0) {
            D2Hero *a = &env->heroes[ally];
            D2Modifier ms{};
            ms.mod_id = D2_MOD_MARCI_COMPANION_MS;
            ms.caster_slot = (int8_t)caster;
            ms.flags = 0u;
            ms.duration = d2_hero_marci_companion_run_ally_duration();
            ms.delta_ms_pct = d2_hero_marci_companion_run_ally_ms_pct();
            d2_hc_apply_mod(env, ext, ally, &ms);
            if (has_point) { lx = tx; ly = ty; }
            else { lx = a->x; ly = a->y; }
        } else if (has_point) {
            lx = tx; ly = ty;
        } else {
            return 0;
        }
        float dx = lx - h->x, dy = ly - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        if (d > range && d > 1e-4f) {
            lx = h->x + (dx / d) * range;
            ly = h->y + (dy / d) * range;
        }
        d2_hc_blink_to(env, map, caster, lx, ly, range);
        float rad = d2_hero_marci_companion_run_radius();
        float rad2 = rad * rad;
        float dmg = d2_hero_marci_companion_run_damage(r);
        float stun_dur = d2_hero_marci_companion_run_stun(r);
        if (env->mode != 0) {
            /* Live Hero Demo landing animation self-stun (0.7s). */
            D2Modifier stun{};
            stun.mod_id = D2_MOD_MARCI_COMPANION_STUN;
            stun.caster_slot = (int8_t)caster;
            stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            stun.duration = 0.7f;
            stun.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, caster, &stun);
            return 1;
        }
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - lx, ey = e->y - ly;
            if (ex * ex + ey * ey > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg,
                                   D2_DMG_MAGICAL, 0);
            D2Modifier stun{};
            stun.mod_id = D2_MOD_MARCI_COMPANION_STUN;
            stun.caster_slot = (int8_t)caster;
            stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            stun.duration = stun_dur;
            stun.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, i, &stun);
        }
        return 1;
    }

    if (slot == 2) {
        /* E Bodyguard (marci_bodyguard): passive self + shared ally buff. */
        int r = d2_hero_marci_clamp4(rank);
        float bonus_self = d2_hero_marci_bodyguard_bonus_damage(r, h->base_dmg);
        D2Modifier self{};
        self.mod_id = D2_MOD_MARCI_BODYGUARD_SELF;
        self.caster_slot = (int8_t)caster;
        self.flags = 0u;
        self.duration = -1.0f;
        self.delta_dmg = bonus_self;
        d2_hc_apply_mod(env, ext, caster, &self);

        int partner = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster) {
            D2Hero *cand = &env->heroes[target_idx];
            if (cand->alive && cand->max_hp > 0.0f && cand->team == h->team) {
                partner = target_idx;
            }
        }
        if (partner < 0) {
            float best = 600.0f * 600.0f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (i == caster) continue;
                D2Hero *cand = &env->heroes[i];
                if (!cand->alive || cand->max_hp <= 0.0f || cand->team != h->team) continue;
                float dx = cand->x - h->x, dy = cand->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; partner = i; }
            }
        }
        D2Modifier bg{};
        bg.mod_id = D2_MOD_MARCI_BODYGUARDED;
        bg.caster_slot = (int8_t)caster;
        bg.flags = 0u;
        bg.duration = d2_hero_marci_bodyguard_duration();
        bg.delta_dmg = 0.0f;
        d2_hc_apply_mod(env, ext, caster, &bg);
        if (partner >= 0) {
            D2Modifier pb = bg;
            pb.delta_dmg = bonus_self * d2_hero_marci_bodyguard_partner_pct();
            d2_hc_apply_mod(env, ext, partner, &pb);
        }
        return 1;
    }

    /* slot == 3: R Unleash (marci_unleash) self flurry buff. */
    int r = d2_hero_marci_clamp3(rank);
    D2Modifier ub{};
    ub.mod_id = D2_MOD_MARCI_UNLEASH;
    ub.caster_slot = (int8_t)caster;
    ub.flags = 0u;
    ub.duration = d2_hero_marci_unleash_duration();
    ub.delta_as = d2_hero_marci_unleash_flurry_as(r);
    ub.delta_ms_pct = d2_hero_marci_unleash_bonus_ms_pct();
    d2_hc_apply_mod(env, ext, caster, &ub);

    D2Modifier fl{};
    fl.mod_id = D2_MOD_MARCI_UNLEASH_FLURRY;
    fl.caster_slot = (int8_t)caster;
    fl.flags = 0u;
    fl.duration = -1.0f;
    fl.stacks = (uint8_t)d2_hero_marci_unleash_charges_per_flurry();
    fl.max_stacks = (uint8_t)d2_hero_marci_unleash_charges_per_flurry();
    d2_hc_apply_mod(env, ext, caster, &fl);
    return 1;
}

#endif /* DOTA2_HERO_MARCI_CUH */
