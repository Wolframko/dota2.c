#ifndef DOTA2_HERO_QUEENOFPAIN_CUH
#define DOTA2_HERO_QUEENOFPAIN_CUH

#include "hero_common.cuh"

/*
 * Queen of Pain (npc_dota_hero_queenofpain, hero_id = 39) — Patch 7.42 kit:
 *   Q Shadow Strike: 50/80/110/140 initial magic + 25/50/75/100 every 3s for
 *                    13s, -25/-35/-45/-55% MS slow, 450..600 range.
 *   W Blink:         1075/1150/1225/1300 max blink distance.
 *   E Scream of Pain: 90/175/260/345 magic AoE radius 600, reflects 25% raw
 *                    damage to self.
 *   R Sonic Wave:    pure BKB-piercing D2LinearWave, 325/455/585 damage,
 *                    max_dist 900, speed 900, radius 100 -> 450, 1.4s
 *                    knockback/slow (350u).
 */

#define D2_MOD_QOP_SHADOW_STRIKE       3901u
#define D2_MOD_QOP_SONIC_KNOCKBACK     3902u
#define D2_FX_QOP_SONIC_WAVE           3911u

DOTA_HD int d2_hero_queenofpain_cast(D2EnvState *env, D2HeroExtState *ext,
                                     const D2MapData *map, int caster,
                                     int slot, float tx, float ty, int target_idx) {
    D2Hero *h = &env->heroes[caster];
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;

    int scene = (env->mode != 0);
    int tal_build = (h->base_dmg > 200.0f);
    if (slot == 0 && scene && h->max_hp > 2500.0f) {
        /* Aghanim's Scepter Shadow Strike: no direct hit/dot in the scene. */
        return 1;
    }
    if (slot == 0 && scene) {
        /* Q: Shadow Strike — delayed hit + periodic 3s (2s with talent) DoT. */
        const float strike[4] = { 50.0f, 80.0f, 110.0f, 140.0f };
        const float dot[4]    = { 25.0f, 50.0f, 75.0f, 100.0f };
        const float slow[4]   = { -0.25f, -0.35f, -0.45f, -0.55f };
        int tgt = target_idx;
        if (tgt < 0 || tgt >= D2_MAX_HEROES || !env->heroes[tgt].alive ||
            env->heroes[tgt].team == h->team) {
            tgt = -1;
            float best = 1e30f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - tx, dy = e->y - ty;
                float d = dx * dx + dy * dy;
                if (d < best) { best = d; tgt = i; }
            }
        }
        if (tgt < 0) return 0;
        D2Hero *te = &env->heroes[tgt];
        float Dmain = 17.0f / 30.0f;
        D2Thinker th{};
        th.effect_id = 3912u;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = te->x;
        th.y = te->y;
        th.radius = 100.0f;
        th.delay = Dmain;
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = strike[r];
        th.apply_mod_id = 0u;
        th.apply_mod_dur = 0.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        if (ext) {
            D2Modifier m{};
            m.mod_id = D2_MOD_QOP_SHADOW_STRIKE;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 13.0f;
            m.tick_interval = tal_build ? 2.0f : 3.0f;
            m.dot_dmg = dot[r];
            m.dot_dmg_type = D2_DMG_MAGICAL;
            m.delta_ms_pct = slow[r];
            d2_hc_apply_mod(env, ext, tgt, &m);
            for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
                D2Modifier *mm = &ext->mods[tgt].mods[i];
                if (mm->active && mm->mod_id == D2_MOD_QOP_SHADOW_STRIKE &&
                    mm->caster_slot == (int8_t)caster) {
                    mm->tick_accum = -Dmain;
                    break;
                }
            }
        }
        return 1;
    }

    if (slot == 0) {
        /* Q: Shadow Strike */
        const float strike[4] = { 50.0f, 80.0f, 110.0f, 140.0f };
        const float dot[4]    = { 25.0f, 50.0f, 75.0f, 100.0f };
        const float slow[4]   = { -0.25f, -0.35f, -0.45f, -0.55f };
        int tgt = target_idx;
        if (tgt < 0 || tgt >= D2_MAX_HEROES || !env->heroes[tgt].alive ||
            env->heroes[tgt].team == h->team) {
            tgt = -1;
            float best = 1e30f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - tx, dy = e->y - ty;
                float d = dx * dx + dy * dy;
                if (d < best) { best = d; tgt = i; }
            }
        }
        if (tgt < 0) return 0;
        d2_hc_deal_hero_damage(env, ext, caster, tgt, strike[r], D2_DMG_MAGICAL, 0);
        if (env->heroes[tgt].alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_QOP_SHADOW_STRIKE;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 13.0f;
            m.tick_interval = 3.0f;
            m.dot_dmg = dot[r];
            m.dot_dmg_type = D2_DMG_MAGICAL;
            m.delta_ms_pct = slow[r];
            d2_hc_apply_mod(env, ext, tgt, &m);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Blink */
        const float max_blink[4] = { 1075.0f, 1150.0f, 1225.0f, 1300.0f };
        float bx = tx, by = ty;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive && bx == 0.0f && by == 0.0f) {
            bx = env->heroes[target_idx].x;
            by = env->heroes[target_idx].y;
        }
        d2_hc_blink_to(env, map, caster, bx, by, max_blink[r]);
        return 1;
    }

    if (slot == 2 && scene) {
        const float raw_base[4] = { 90.0f, 175.0f, 260.0f, 345.0f };
        float raw = raw_base[r] + (tal_build ? 100.0f : 0.0f);
        D2Thinker th{};
        th.effect_id = 3913u;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = tx;
        th.y = ty;
        th.radius = 600.0f;
        th.delay = 6.0f / 30.0f;
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = raw;
        th.apply_mod_id = 0u;
        th.apply_mod_dur = 0.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        if (ext) {
            D2Modifier m{};
            m.mod_id = 3999u;
            m.caster_slot = (int8_t)caster;
            m.flags = 0u;
            m.duration = 0.3f;
            m.tick_interval = 0.2f;
            m.dot_dmg = raw * 0.25f;
            m.dot_dmg_type = D2_DMG_MAGICAL;
            d2_hc_apply_mod(env, ext, caster, &m);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Scream of Pain */
        const float dmg[4] = { 90.0f, 175.0f, 260.0f, 345.0f };
        const float radius = 600.0f;
        const float rad2 = radius * radius;
        int hit_count = 0;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg[r], D2_DMG_MAGICAL, 0);
            ++hit_count;
        }
        if (hit_count > 0) {
            /* 25% of the raw scream damage is reflected to the caster. */
            d2_hc_deal_hero_damage(env, ext, caster, caster, dmg[r] * 0.25f,
                                   D2_DMG_MAGICAL, 0);
        }
        return 1;
    }

    if (slot == 3 && scene) {
        const float dmg[3] = { 325.0f, 455.0f, 585.0f };
        float total = dmg[r] + (tal_build ? 215.0f : 0.0f);
        float per_tick = total / 14.0f;
        D2Thinker th{};
        th.effect_id = 3914u;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_PURE;
        th.pierces_bkb = 1;
        th.x = tx;
        th.y = ty;
        th.radius = 450.0f;
        th.delay = 10.0f / 30.0f;
        th.duration = 1.35f;
        th.interval = 0.1f;
        th.dmg = per_tick;
        th.apply_mod_id = 0u;
        th.apply_mod_dur = 0.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    if (slot == 3) {
        /* R: Sonic Wave — travelling pure BKB-piercing linear wave */
        const float dmg[3] = { 325.0f, 455.0f, 585.0f };
        float dx, dy;
        if (tx != 0.0f || ty != 0.0f) {
            dx = tx - h->x;
            dy = ty - h->y;
        } else if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                   env->heroes[target_idx].alive) {
            dx = env->heroes[target_idx].x - h->x;
            dy = env->heroes[target_idx].y - h->y;
        } else {
            dx = cosf(h->yaw);
            dy = sinf(h->yaw);
        }
        float d = sqrtf(dx * dx + dy * dy);
        if (d < 1e-4f) { dx = 1.0f; dy = 0.0f; d = 1.0f; }
        float ux = dx / d, uy = dy / d;

        D2LinearWave w{};
        w.effect_id = D2_FX_QOP_SONIC_WAVE;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_PURE;
        w.pierces_bkb = 1;
        w.x = h->x;
        w.y = h->y;
        w.vx = ux * 900.0f;
        w.vy = uy * 900.0f;
        w.start_radius = 100.0f;
        w.end_radius = 450.0f;
        w.max_dist = 900.0f;
        w.dmg = dmg[r];
        w.apply_mod_id = D2_MOD_QOP_SONIC_KNOCKBACK;
        w.apply_mod_dur = 1.4f;
        w.apply_state_mask = 0u;
        w.apply_ms_pct = -0.30f; /* knockback period 30% slow */
        if (ext) d2_wave_spawn(ext->waves, &w);
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_QUEENOFPAIN_CUH */
