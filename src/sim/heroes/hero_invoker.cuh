#ifndef DOTA2_HERO_INVOKER_CUH
#define DOTA2_HERO_INVOKER_CUH

#include "hero_common.cuh"

/*
 * Invoker (npc_dota_hero_invoker, hero_id = 74) — Patch 7.42 numeric kit:
 *   Q EMP / Cold Snap:
 *     EMP: 2.9s delay, 950 cast range, 675 radius, burns up to 100 mana and
 *          deals 60% of the mana burned as magical damage, restores 25% of
 *          mana burned to Invoker.
 *     Cold Snap: 3.0s debuff, 0.8s trigger cooldown, 28 magic damage per
 *          freeze, 0.4s freeze stun, triggers only on >= 10 post-mitigation damage.
 *   W Tornado: D2LinearWave 1000 u/s, 1500u travel, 200u radius, 50 base +
 *          45 Wex magic damage, 1.2s invulnerable lift.
 *   E Sun Strike: 1.7s delay D2Thinker, 175u radius, 175 pure damage,
 *          pierces debuff immunity.
 *   R Chaos Meteor: D2LinearWave 300 u/s, 465u travel, 275u radius, 55 magic
 *          main damage; burn 12 DPS for 3s in 0.5s ticks (6 raw/tick).
 */

#define D2_MOD_INVOKER_COLD_SNAP       7401u
#define D2_MOD_INVOKER_COLD_SNAP_STUN  7402u
#define D2_MOD_INVOKER_TORNADO_LIFT    7403u
#define D2_MOD_INVOKER_METEOR_BURN     7404u
#define D2_FX_INVOKER_EMP              7410u
#define D2_FX_INVOKER_TORNADO          7411u
#define D2_FX_INVOKER_SUN_STRIKE       7412u
#define D2_FX_INVOKER_CHAOS_METEOR     7413u

DOTA_HD float d2_hero_invoker_emp_mana_burn(void) { return 100.0f; }
DOTA_HD float d2_hero_invoker_emp_damage_pct(void) { return 0.60f; }
DOTA_HD float d2_hero_invoker_emp_self_restore_pct(void) { return 0.25f; }
DOTA_HD float d2_hero_invoker_emp_delay(void) { return 2.9f; }
DOTA_HD float d2_hero_invoker_emp_radius(void) { return 675.0f; }
DOTA_HD float d2_hero_invoker_emp_max_damage(void) { return 100.0f * 0.60f; }

DOTA_HD float d2_hero_invoker_cold_snap_duration(void) { return 3.0f; }
DOTA_HD float d2_hero_invoker_cold_snap_freeze_cooldown(void) { return 0.8f; }
DOTA_HD float d2_hero_invoker_cold_snap_freeze_damage(void) { return 28.0f; }
DOTA_HD float d2_hero_invoker_cold_snap_freeze_duration(void) { return 0.4f; }
DOTA_HD float d2_hero_invoker_cold_snap_trigger_damage(void) { return 10.0f; }
DOTA_HD float d2_hero_invoker_tornado_duration(void) { return 1.2f; }
DOTA_HD float d2_hero_invoker_tornado_damage(void) { return 50.0f + 45.0f; }
DOTA_HD float d2_hero_invoker_sun_strike_damage(void) { return 175.0f; }
DOTA_HD float d2_hero_invoker_sun_strike_delay(void) { return 1.7f; }
DOTA_HD float d2_hero_invoker_sun_strike_radius(void) { return 175.0f; }
DOTA_HD float d2_hero_invoker_meteor_main_damage(void) { return 55.0f; }
DOTA_HD float d2_hero_invoker_meteor_burn_dps(void) { return 12.0f; }
DOTA_HD float d2_hero_invoker_meteor_burn_duration(void) { return 3.0f; }
DOTA_HD float d2_hero_invoker_meteor_tick_damage(void) { return 12.0f * 0.5f; }

/*
 * EMP detonation on one enemy: burns up to 100 mana, deals 60% of burned mana
 * as magical damage and restores 25% of burned mana to Invoker.
 * Returns the raw magical damage dealt to the target.
 */
DOTA_HD float d2_hero_invoker_emp_detonate(D2EnvState *env, D2HeroExtState *ext,
                                           int caster, int target) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) return 0.0f;
    float burn = t->mp;
    if (burn < 0.0f) burn = 0.0f;
    if (burn > d2_hero_invoker_emp_mana_burn()) burn = d2_hero_invoker_emp_mana_burn();
    t->mp -= burn;
    float raw = burn * d2_hero_invoker_emp_damage_pct();
    if (raw > 0.0f) {
        d2_hc_deal_hero_damage(env, ext, caster, target, raw, D2_DMG_MAGICAL, 0);
    }
    h->mp += burn * d2_hero_invoker_emp_self_restore_pct();
    if (h->mp > h->max_mp) h->mp = h->max_mp;
    return raw;
}

/* Cold Snap freeze trigger: 28 magic damage + 0.4s stun. */
DOTA_HD float d2_hero_invoker_cold_snap_trigger(D2EnvState *env, D2HeroExtState *ext,
                                                int caster, int target) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    D2Hero *t = &env->heroes[target];
    if (!t->alive || t->max_hp <= 0.0f || t->team == env->heroes[caster].team) return 0.0f;
    float dealt = d2_hc_deal_hero_damage(env, ext, caster, target,
                                         d2_hero_invoker_cold_snap_freeze_damage(),
                                         D2_DMG_MAGICAL, 0);
    if (t->alive) {
        D2Modifier stun{};
        stun.mod_id = D2_MOD_INVOKER_COLD_SNAP_STUN;
        stun.caster_slot = (int8_t)caster;
        stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        stun.duration = d2_hero_invoker_cold_snap_freeze_duration();
        stun.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, target, &stun);
    }
    return dealt;
}

DOTA_HD int d2_hero_invoker_cast(D2EnvState *env, D2HeroExtState *ext,
                                 const D2MapData *map, int caster,
                                 int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (env->mode != 0 && ext && ext->ability_lvl[caster][slot] > 0) {
        /* Patch 7.42 Hero Demo slot mapping: Q Quas / W Wex / E Exort /
         * R Invoke. Attribute orbs and Invoke deal no direct damage. */
        if (slot < 3) {
            static const uint16_t orb_mod[3] = { 7421u, 7422u, 7423u };
            D2Modifier om{};
            om.mod_id = orb_mod[slot];
            om.caster_slot = (int8_t)caster;
            om.flags = 0u;
            om.duration = -1.0f;
            om.stacks = 1;
            om.max_stacks = 1;
            if (slot == 1) om.delta_as = 8.0f;
            if (slot == 2) om.delta_dmg = 16.0f;
            d2_hc_apply_mod(env, ext, caster, &om);
        }
        return 1;
    }
    if (slot == 0) {
        /* EMP delayed AoE thinker + Cold Snap on the selected enemy target. */
        float px = tx, py = ty;
        int target = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster && env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team != h->team) {
            target = target_idx;
        }
        if (px == 0.0f && py == 0.0f) {
            if (target >= 0) {
                px = env->heroes[target].x;
                py = env->heroes[target].y;
            } else {
                px = h->x;
                py = h->y;
            }
        }
        D2Thinker t{};
        t.effect_id = D2_FX_INVOKER_EMP;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = px;
        t.y = py;
        t.radius = d2_hero_invoker_emp_radius();
        t.delay = d2_hero_invoker_emp_delay();
        t.duration = 0.0f;
        t.interval = 0.0f;
        t.dmg = d2_hero_invoker_emp_max_damage();
        t.apply_mod_id = 0u;
        t.apply_mod_dur = 0.0f;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);

        if (target >= 0 && ext) {
            D2Modifier cs{};
            cs.mod_id = D2_MOD_INVOKER_COLD_SNAP;
            cs.caster_slot = (int8_t)caster;
            cs.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            cs.duration = d2_hero_invoker_cold_snap_duration();
            cs.tick_interval = d2_hero_invoker_cold_snap_freeze_cooldown();
            cs.dot_dmg = d2_hero_invoker_cold_snap_freeze_damage();
            cs.dot_dmg_type = D2_DMG_MAGICAL;
            d2_hc_apply_mod(env, ext, target, &cs);

            D2Modifier freeze{};
            freeze.mod_id = D2_MOD_INVOKER_COLD_SNAP_STUN;
            freeze.caster_slot = (int8_t)caster;
            freeze.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            freeze.duration = d2_hero_invoker_cold_snap_freeze_duration();
            freeze.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, target, &freeze);
        }
        return 1;
    }

    if (slot == 1) {
        /* Tornado: linear magical wave + invulnerable lift. */
        float dx = tx - h->x;
        float dy = ty - h->y;
        if (dx * dx + dy * dy < 1e-6f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                target_idx != caster && env->heroes[target_idx].alive) {
                dx = env->heroes[target_idx].x - h->x;
                dy = env->heroes[target_idx].y - h->y;
            } else {
                dx = cosf(h->yaw);
                dy = sinf(h->yaw);
            }
        }
        float dist = sqrtf(dx * dx + dy * dy);
        float ux = 1.0f, uy = 0.0f;
        if (dist > 1e-4f) { ux = dx / dist; uy = dy / dist; }
        D2LinearWave w{};
        w.effect_id = D2_FX_INVOKER_TORNADO;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = ux * 1000.0f;
        w.vy = uy * 1000.0f;
        w.start_radius = 200.0f;
        w.end_radius = 200.0f;
        w.max_dist = 1500.0f;
        w.dmg = d2_hero_invoker_tornado_damage();
        w.apply_mod_id = D2_MOD_INVOKER_TORNADO_LIFT;
        w.apply_mod_dur = d2_hero_invoker_tornado_duration();
        w.apply_state_mask = (uint32_t)(D2_STATE_STUNNED | D2_STATE_INVULN);
        w.apply_ms_pct = 0.0f;
        if (ext) d2_wave_spawn(ext->waves, &w);
        return 1;
    }

    if (slot == 2) {
        /* Sun Strike: delayed pure damage, pierces debuff immunity. */
        float px = tx, py = ty;
        if (px == 0.0f && py == 0.0f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                target_idx != caster && env->heroes[target_idx].alive) {
                px = env->heroes[target_idx].x;
                py = env->heroes[target_idx].y;
            } else {
                px = h->x;
                py = h->y;
            }
        }
        D2Thinker t{};
        t.effect_id = D2_FX_INVOKER_SUN_STRIKE;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_PURE;
        t.pierces_bkb = 1;
        t.x = px;
        t.y = py;
        t.radius = d2_hero_invoker_sun_strike_radius();
        t.delay = d2_hero_invoker_sun_strike_delay();
        t.duration = 0.0f;
        t.interval = 0.0f;
        t.dmg = d2_hero_invoker_sun_strike_damage();
        t.apply_mod_id = 0u;
        t.apply_mod_dur = 0.0f;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    /* slot == 3: Chaos Meteor — linear wave + burn DoT on enemies in path. */
    float dx = tx - h->x;
    float dy = ty - h->y;
    if (dx * dx + dy * dy < 1e-6f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster && env->heroes[target_idx].alive) {
            dx = env->heroes[target_idx].x - h->x;
            dy = env->heroes[target_idx].y - h->y;
        } else {
            dx = cosf(h->yaw);
            dy = sinf(h->yaw);
        }
    }
    float dist = sqrtf(dx * dx + dy * dy);
    float ux = 1.0f, uy = 0.0f;
    if (dist > 1e-4f) { ux = dx / dist; uy = dy / dist; }
    D2LinearWave w{};
    w.effect_id = D2_FX_INVOKER_CHAOS_METEOR;
    w.team = h->team;
    w.caster_slot = (int8_t)caster;
    w.dmg_type = D2_DMG_MAGICAL;
    w.pierces_bkb = 0;
    w.x = h->x;
    w.y = h->y;
    w.vx = ux * 300.0f;
    w.vy = uy * 300.0f;
    w.start_radius = 275.0f;
    w.end_radius = 275.0f;
    w.max_dist = 465.0f;
    w.dmg = d2_hero_invoker_meteor_main_damage();
    w.apply_mod_id = D2_MOD_INVOKER_METEOR_BURN;
    w.apply_mod_dur = d2_hero_invoker_meteor_burn_duration();
    w.apply_state_mask = 0u;
    w.apply_ms_pct = 0.0f;
    if (ext) d2_wave_spawn(ext->waves, &w);

    if (ext) {
        const float rad2 = 275.0f * 275.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - h->x, ey = e->y - h->y;
            float fwd = ex * ux + ey * uy;
            if (fwd < -275.0f || fwd > 465.0f + 275.0f) continue;
            float lat = fabsf(-ex * uy + ey * ux);
            if (lat > 275.0f || lat * lat > rad2) continue;
            D2Modifier burn{};
            burn.mod_id = D2_MOD_INVOKER_METEOR_BURN;
            burn.caster_slot = (int8_t)caster;
            burn.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            burn.duration = d2_hero_invoker_meteor_burn_duration();
            burn.tick_interval = 0.5f;
            burn.dot_dmg = d2_hero_invoker_meteor_tick_damage();
            burn.dot_dmg_type = D2_DMG_MAGICAL;
            d2_hc_apply_mod(env, ext, i, &burn);
        }
    }
    return 1;
}

#endif /* DOTA2_HERO_INVOKER_CUH */
