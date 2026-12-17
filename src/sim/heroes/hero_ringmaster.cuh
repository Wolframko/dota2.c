#ifndef DOTA2_HERO_RINGMASTER_CUH
#define DOTA2_HERO_RINGMASTER_CUH

#include "hero_common.cuh"

/*
 * Ringmaster (npc_dota_hero_ringmaster, hero_id = 131) - clean-room Patch 7.42:
 *   Q Tame the Beasts: 700 range, 1s channel, 450->200u cone, 50/75/100/125
 *       -> 200/300/400/500 magic damage (full channel), 0.6/0.8/1.0/1.2s
 *       fear, 16/14/12/10s CD, 90/105/120/135 mana.
 *   W Escape Act (The Box): 600 ally range, 2/2.4/2.8/3.2s banish
 *       (invulnerable/untargetable) + 0/8/16/24% MS and 50/60/70/80% MR,
 *       38/32/26/20s CD, 120 mana, 0.4s cast point.
 *   E Impalement Arts: 2400 range, 130u-wide magical dagger wave at
 *       1350u/s, 20/40/60/80 impact + 3/4/5/6% max-HP/s bleed for 4s
 *       (1s ticks) + 100% slow for 0.5/0.6/0.7/0.8s, 1s CD, 50 mana,
 *       0.3s cast point, 3 charges.
 *   R Wheel of Wonder: 1400 range, 550u wheel, 500u mesmerize radius,
 *       4s trap, 50/70/90/s magic aura damage (-50% slow) in 0.5s ticks,
 *       then 275/425/575 magic explosion + 2.5/2.75/3.0s stun/taunt,
 *       90/80/70s CD, 150/225/300 mana, 0.2s cast point.
 */

#define D2_MOD_RINGMASTER_TAME_THE_BEASTS_FEAR 13101u
#define D2_MOD_RINGMASTER_TAME_THE_BEASTS      D2_MOD_RINGMASTER_TAME_THE_BEASTS_FEAR
#define D2_MOD_RINGMASTER_TAME_THE_BEASTS_FEAR_MOD 13102u
#define D2_MOD_RINGMASTER_THE_BOX             13103u
#define D2_MOD_RINGMASTER_ESCAPE_ACT          D2_MOD_RINGMASTER_THE_BOX
#define D2_MOD_RINGMASTER_THE_BOX_BUFF        D2_MOD_RINGMASTER_THE_BOX
#define D2_MOD_RINGMASTER_ESCAPE_ACT_BUFF     D2_MOD_RINGMASTER_THE_BOX
#define D2_MOD_RINGMASTER_IMPALEMENT_BLEED    13104u
#define D2_MOD_RINGMASTER_IMPALEMENT_DOT      D2_MOD_RINGMASTER_IMPALEMENT_BLEED
#define D2_MOD_RINGMASTER_IMPALEMENT_SLOW     13105u
#define D2_MOD_RINGMASTER_WHEEL_SLOW          13106u
#define D2_MOD_RINGMASTER_WHEEL_DEBUFF        D2_MOD_RINGMASTER_WHEEL_SLOW
#define D2_MOD_RINGMASTER_WHEEL_STUN          13107u
#define D2_FX_RINGMASTER_TAME_THE_BEASTS      13111u
#define D2_FX_RINGMASTER_IMPALEMENT           13112u
#define D2_FX_RINGMASTER_WHEEL_AURA           13113u
#define D2_FX_RINGMASTER_WHEEL_EXPLOSION      13114u
#define D2_FX_RINGMASTER_WHEEL                D2_FX_RINGMASTER_WHEEL_EXPLOSION

DOTA_HD int d2_hero_ringmaster_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_ringmaster_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

/* ---------------- Q Tame the Beasts ---------------- */
DOTA_HD float d2_hero_ringmaster_tame_the_beasts_damage_min(int rank) {
    static const float v[4] = { 50.0f, 75.0f, 100.0f, 125.0f };
    return v[d2_hero_ringmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ringmaster_tame_the_beasts_damage_max(int rank) {
    static const float v[4] = { 180.0f, 280.0f, 380.0f, 480.0f };
    return v[d2_hero_ringmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ringmaster_tame_the_beasts_max_multiplier(int rank) {
    (void)rank;
    return 4.0f;
}

DOTA_HD float d2_hero_ringmaster_tame_the_beasts_damage(int rank) {
    return d2_hero_ringmaster_tame_the_beasts_damage_min(rank) *
           d2_hero_ringmaster_tame_the_beasts_max_multiplier(rank);
}

DOTA_HD float d2_hero_ringmaster_tame_the_beasts_start_width(int rank) {
    (void)rank;
    return 450.0f;
}

DOTA_HD float d2_hero_ringmaster_tame_the_beasts_end_width(int rank) {
    (void)rank;
    return 200.0f;
}

DOTA_HD float d2_hero_ringmaster_tame_the_beasts_radius(int rank) {
    return d2_hero_ringmaster_tame_the_beasts_start_width(rank);
}

DOTA_HD float d2_hero_ringmaster_tame_the_beasts_fear_min(int rank) {
    static const float v[4] = { 0.1f, 0.2f, 0.3f, 0.4f };
    return v[d2_hero_ringmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ringmaster_tame_the_beasts_fear_max(int rank) {
    static const float v[4] = { 0.6f, 0.8f, 1.0f, 1.2f };
    return v[d2_hero_ringmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ringmaster_tame_the_beasts_fear_duration(int rank) {
    return d2_hero_ringmaster_tame_the_beasts_fear_max(rank);
}

DOTA_HD float d2_hero_ringmaster_tame_the_beasts_crack_duration(int rank) {
    (void)rank;
    return 0.2f;
}

DOTA_HD float d2_hero_ringmaster_tame_the_beasts_cast_range(int rank) {
    (void)rank;
    return 700.0f;
}

DOTA_HD float d2_hero_ringmaster_tame_the_beasts_channel_time(int rank) {
    (void)rank;
    return 1.0f;
}

/* ---------------- W Escape Act / The Box ---------------- */
DOTA_HD float d2_hero_ringmaster_the_box_duration(int rank) {
    static const float v[4] = { 2.0f, 2.4f, 2.8f, 3.2f };
    return v[d2_hero_ringmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ringmaster_the_box_move_speed_pct(int rank) {
    static const float v[4] = { 0.0f, 0.08f, 0.16f, 0.24f };
    return v[d2_hero_ringmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ringmaster_the_box_move_speed(int rank) {
    return d2_hero_ringmaster_the_box_move_speed_pct(rank) * 100.0f;
}

DOTA_HD float d2_hero_ringmaster_the_box_magic_resist(int rank) {
    static const float v[4] = { 0.50f, 0.60f, 0.70f, 0.80f };
    return v[d2_hero_ringmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ringmaster_the_box_slow_resist(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_ringmaster_the_box_leash_radius(int rank) {
    (void)rank;
    return 500.0f;
}

DOTA_HD float d2_hero_ringmaster_the_box_cast_range(int rank) {
    (void)rank;
    return 600.0f;
}

DOTA_HD float d2_hero_ringmaster_the_box_transform_time(int rank) {
    (void)rank;
    return 0.5f;
}

DOTA_HD float d2_hero_ringmaster_the_box_leap_distance(int rank) {
    (void)rank;
    return 250.0f;
}

DOTA_HD float d2_hero_ringmaster_escape_act_duration(int rank) {
    return d2_hero_ringmaster_the_box_duration(rank);
}

DOTA_HD float d2_hero_ringmaster_escape_act_move_speed_pct(int rank) {
    return d2_hero_ringmaster_the_box_move_speed_pct(rank);
}

DOTA_HD float d2_hero_ringmaster_escape_act_magic_resist(int rank) {
    return d2_hero_ringmaster_the_box_magic_resist(rank);
}

DOTA_HD float d2_hero_ringmaster_escape_act_cast_range(int rank) {
    return d2_hero_ringmaster_the_box_cast_range(rank);
}

DOTA_HD float d2_hero_ringmaster_escape_act_leash_radius(int rank) {
    return d2_hero_ringmaster_the_box_leash_radius(rank);
}

/* ---------------- E Impalement Arts ---------------- */
DOTA_HD float d2_hero_ringmaster_impalement_impact_damage(int rank) {
    static const float v[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
    return v[d2_hero_ringmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ringmaster_impalement_damage(int rank) {
    return d2_hero_ringmaster_impalement_impact_damage(rank);
}

DOTA_HD float d2_hero_ringmaster_impalement_bleed_pct(int rank) {
    static const float v[4] = { 0.03f, 0.04f, 0.05f, 0.06f };
    return v[d2_hero_ringmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ringmaster_impalement_bleed_health_pct(int rank) {
    return d2_hero_ringmaster_impalement_bleed_pct(rank);
}

DOTA_HD float d2_hero_ringmaster_impalement_bleed_damage(int rank,
                                                         float target_max_hp) {
    if (target_max_hp <= 0.0f) return 0.0f;
    return target_max_hp * d2_hero_ringmaster_impalement_bleed_pct(rank);
}

DOTA_HD float d2_hero_ringmaster_impalement_bleed_creep_dps(int rank) {
    static const float v[4] = { 60.0f, 75.0f, 90.0f, 105.0f };
    return v[d2_hero_ringmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ringmaster_impalement_bleed_creep_damage(int rank) {
    return d2_hero_ringmaster_impalement_bleed_creep_dps(rank);
}

DOTA_HD float d2_hero_ringmaster_impalement_bleed_duration(int rank) {
    (void)rank;
    return 4.0f;
}

DOTA_HD float d2_hero_ringmaster_impalement_tick_interval(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_ringmaster_impalement_slow_pct(int rank) {
    (void)rank;
    return 1.0f;
}

DOTA_HD float d2_hero_ringmaster_impalement_slow_duration(int rank) {
    static const float v[4] = { 0.5f, 0.6f, 0.7f, 0.8f };
    return v[d2_hero_ringmaster_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_ringmaster_impalement_speed(int rank) {
    (void)rank;
    return 1350.0f;
}

DOTA_HD float d2_hero_ringmaster_impalement_width(int rank) {
    (void)rank;
    return 130.0f;
}

DOTA_HD float d2_hero_ringmaster_impalement_cast_range(int rank) {
    (void)rank;
    return 2400.0f;
}

DOTA_HD int d2_hero_ringmaster_impalement_charges(int rank) {
    (void)rank;
    return 3;
}

/* ---------------- R Wheel of Wonder ---------------- */
DOTA_HD float d2_hero_ringmaster_wheel_explosion_damage(int rank) {
    static const float v[3] = { 275.0f, 425.0f, 575.0f };
    return v[d2_hero_ringmaster_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_ringmaster_wheel_stun_duration(int rank) {
    static const float v[3] = { 2.5f, 2.75f, 3.0f };
    return v[d2_hero_ringmaster_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_ringmaster_wheel_stun(int rank) {
    return d2_hero_ringmaster_wheel_stun_duration(rank);
}

DOTA_HD float d2_hero_ringmaster_wheel_trap_duration(int rank) {
    (void)rank;
    return 4.0f;
}

DOTA_HD float d2_hero_ringmaster_wheel_aura_damage(int rank) {
    static const float v[3] = { 50.0f, 70.0f, 90.0f };
    return v[d2_hero_ringmaster_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_ringmaster_wheel_aura_slow_pct(int rank) {
    (void)rank;
    return 0.50f;
}

DOTA_HD float d2_hero_ringmaster_wheel_aura_tick_interval(int rank) {
    (void)rank;
    return 0.5f;
}

DOTA_HD float d2_hero_ringmaster_wheel_aura_tick_damage(int rank) {
    return d2_hero_ringmaster_wheel_aura_damage(rank) *
           d2_hero_ringmaster_wheel_aura_tick_interval(rank);
}

DOTA_HD float d2_hero_ringmaster_wheel_mesmerize_radius(int rank) {
    (void)rank;
    return 500.0f;
}

DOTA_HD float d2_hero_ringmaster_wheel_cast_range(int rank) {
    (void)rank;
    return 1400.0f;
}

DOTA_HD float d2_hero_ringmaster_wheel_min_range(int rank) {
    (void)rank;
    return 700.0f;
}

DOTA_HD float d2_hero_ringmaster_wheel_projectile_speed(int rank) {
    (void)rank;
    return 1200.0f;
}

DOTA_HD float d2_hero_ringmaster_wheel_knockback_distance(int rank) {
    (void)rank;
    return 100.0f;
}

DOTA_HD float d2_hero_ringmaster_wheel_knockback_duration(int rank) {
    (void)rank;
    return 0.35f;
}

DOTA_HD int d2_hero_ringmaster_think_at(D2EnvState *env, D2HeroExtState *ext,
                                       int caster, int team,
                                       float x, float y, float radius,
                                       float at_time, float raw_dmg,
                                       int dmg_type, int pierces_bkb) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return -1;
    float off = at_time - env->game_time;
    int m = (int)(off / D2_DT + 0.5f);
    if (off < 0.0f) m = 0;
    D2Thinker th{};
    th.effect_id = D2_FX_RINGMASTER_WHEEL_AURA;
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

DOTA_HD int d2_hero_ringmaster_cast(D2EnvState *env, D2HeroExtState *ext,
                                    const D2MapData *map, int caster,
                                    int slot, float tx, float ty,
                                    int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Tame the Beasts channeled point AoE magic nuke + fear/stun. */
        int r = d2_hero_ringmaster_clamp4(rank);
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x + cosf(h->yaw) * 300.0f;
                py = h->y + sinf(h->yaw) * 300.0f;
            }
        }
        float dx = px - h->x, dy = py - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float range = d2_hero_ringmaster_tame_the_beasts_cast_range(r);
        if (dist > range && dist > 1e-4f) {
            px = h->x + dx / dist * range;
            py = h->y + dy / dist * range;
        }
        float channel = d2_hero_ringmaster_tame_the_beasts_channel_time(r);

        D2Modifier channel_marker{};
        channel_marker.mod_id = D2_MOD_RINGMASTER_TAME_THE_BEASTS_FEAR_MOD;
        channel_marker.caster_slot = (int8_t)caster;
        channel_marker.flags = 0u;
        channel_marker.duration = channel;
        d2_hc_apply_mod(env, ext, caster, &channel_marker);

        D2Thinker th{};
        th.effect_id = D2_FX_RINGMASTER_TAME_THE_BEASTS;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0u;
        th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                       D2_MOD_FLAG_DISPELLABLE);
        th.x = px;
        th.y = py;
        th.radius = d2_hero_ringmaster_tame_the_beasts_radius(r);
        th.delay = channel + 7.0f * D2_DT;
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = d2_hero_ringmaster_tame_the_beasts_damage(r);
        th.apply_mod_id = D2_MOD_RINGMASTER_TAME_THE_BEASTS_FEAR;
        th.apply_mod_dur = d2_hero_ringmaster_tame_the_beasts_fear_max(r);
        th.apply_state_mask = D2_STATE_FEARED | D2_STATE_STUNNED |
                              D2_STATE_SILENCED | D2_STATE_DISARMED |
                              D2_STATE_MUTED;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    if (slot == 1) {
        /* W: Escape Act banish/invulnerability + movement speed buff. */
        int r = d2_hero_ringmaster_clamp4(rank);
        int recipient = caster;
        float range = d2_hero_ringmaster_the_box_cast_range(r);
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster && env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team == h->team) {
            D2Hero *t = &env->heroes[target_idx];
            float dx = t->x - h->x, dy = t->y - h->y;
            if (dx * dx + dy * dy <= range * range) recipient = target_idx;
        }
        if (recipient == caster) {
            float best = range * range;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (i == caster) continue;
                D2Hero *a = &env->heroes[i];
                if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
                float dx = a->x - h->x, dy = a->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; recipient = i; }
            }
        }
        D2Modifier m{};
        m.mod_id = D2_MOD_RINGMASTER_THE_BOX;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_ringmaster_the_box_duration(r);
        m.delta_ms_pct = d2_hero_ringmaster_the_box_move_speed_pct(r);
        m.delta_mr = d2_hero_ringmaster_the_box_magic_resist(r);
        m.delta_status_res = d2_hero_ringmaster_the_box_slow_resist(r);
        m.state_mask = D2_STATE_INVULN | D2_STATE_PHASED |
                       D2_STATE_MUTED | D2_STATE_SILENCED |
                       D2_STATE_DISARMED;
        d2_hc_apply_mod(env, ext, recipient, &m);
        return 1;
    }

    if (slot == 2) {
        /* E: Impalement Arts magical dagger wave + max-HP% bleed DoT + slow. */
        int r = d2_hero_ringmaster_clamp4(rank);
        float px = tx, py = ty;
        if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x + cosf(h->yaw) * 600.0f;
                py = h->y + sinf(h->yaw) * 600.0f;
            }
        }
        float dx = px - h->x, dy = py - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float range = d2_hero_ringmaster_impalement_cast_range(r);
        if (dist > range && dist > 1e-4f) {
            px = h->x + dx / dist * range;
            py = h->y + dy / dist * range;
            dist = range;
        }
        float ux, uy;
        if (dist < 1e-4f) {
            ux = cosf(h->yaw);
            uy = sinf(h->yaw);
            dist = range;
        } else {
            ux = (px - h->x) / dist;
            uy = (py - h->y) / dist;
        }
        float width = d2_hero_ringmaster_impalement_width(r);
        float slow_dur = d2_hero_ringmaster_impalement_slow_duration(r);
        float bleed_dur = d2_hero_ringmaster_impalement_bleed_duration(r);

        D2LinearWave w{};
        w.effect_id = D2_FX_RINGMASTER_IMPALEMENT;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0u;
        w.x = h->x;
        w.y = h->y;
        w.vx = ux * d2_hero_ringmaster_impalement_speed(r);
        w.vy = uy * d2_hero_ringmaster_impalement_speed(r);
        w.start_radius = width;
        w.end_radius = width;
        w.max_dist = dist;
        w.dmg = d2_hero_ringmaster_impalement_impact_damage(r);
        w.apply_mod_id = D2_MOD_RINGMASTER_IMPALEMENT_SLOW;
        w.apply_mod_dur = slow_dur;
        w.apply_state_mask = 0u;
        w.apply_ms_pct = -d2_hero_ringmaster_impalement_slow_pct(r);
        d2_wave_spawn(ext->waves, &w);

        float half_w = width * 0.5f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                e->team == h->team) continue;
            float ex = e->x - h->x, ey = e->y - h->y;
            float along = ex * ux + ey * uy;
            float perp = fabsf(ex * (-uy) + ey * ux);
            if (along < 0.0f || along > dist || perp > half_w) continue;
            D2Modifier slow{};
            slow.mod_id = D2_MOD_RINGMASTER_IMPALEMENT_SLOW;
            slow.caster_slot = (int8_t)caster;
            slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            slow.duration = slow_dur;
            slow.delta_ms_pct = -d2_hero_ringmaster_impalement_slow_pct(r);
            d2_hc_apply_mod(env, ext, i, &slow);

            float bleed_dmg =
                d2_hero_ringmaster_impalement_bleed_damage(r, e->max_hp);
            for (int k = 0; k < 4; ++k) {
                d2_hero_ringmaster_think_at(
                    env, ext, caster, h->team, e->x, e->y, 50.0f,
                    env->game_time + (37.0f + 30.0f * (float)k) * D2_DT,
                    bleed_dmg, D2_DMG_MAGICAL, 0);
            }
            (void)bleed_dur;
        }
        return 1;
    }

    /* slot == 3: Wheel of Wonder delayed aura thinker + explosion stun thinker. */
    int r = d2_hero_ringmaster_clamp3(rank);
    float px = tx, py = ty;
    if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            px = env->heroes[target_idx].x;
            py = env->heroes[target_idx].y;
        } else {
            px = h->x + cosf(h->yaw) * 700.0f;
            py = h->y + sinf(h->yaw) * 700.0f;
        }
    }
    float dx = px - h->x, dy = py - h->y;
    float dist = sqrtf(dx * dx + dy * dy);
    float cast_range = d2_hero_ringmaster_wheel_cast_range(r);
    if (dist > cast_range && dist > 1e-4f) {
        px = h->x + dx / dist * cast_range;
        py = h->y + dy / dist * cast_range;
        dist = cast_range;
    }
    float radius = d2_hero_ringmaster_wheel_mesmerize_radius(r);
    float rad2 = radius * radius;
    float aura_raw = d2_hero_ringmaster_wheel_aura_tick_damage(r);
    float expl_raw = d2_hero_ringmaster_wheel_explosion_damage(r);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f ||
            e->team == h->team) continue;
        float ex = e->x - px, ey = e->y - py;
        if (ex * ex + ey * ey > rad2) continue;
        for (int k = 0; k < 7; ++k) {
            d2_hero_ringmaster_think_at(
                env, ext, caster, h->team, e->x, e->y, 50.0f,
                env->game_time + (32.0f + 15.0f * (float)k) * D2_DT,
                aura_raw, D2_DMG_MAGICAL, 0);
        }
        d2_hero_ringmaster_think_at(
            env, ext, caster, h->team, e->x, e->y, 50.0f,
            env->game_time + 137.0f * D2_DT,
            expl_raw, D2_DMG_MAGICAL, 0);
        d2_hero_ringmaster_think_at(
            env, ext, caster, h->team, e->x, e->y, 50.0f,
            env->game_time + 137.0f * D2_DT,
            aura_raw, D2_DMG_MAGICAL, 0);
    }
    return 1;
}

#endif /* DOTA2_HERO_RINGMASTER_CUH */
