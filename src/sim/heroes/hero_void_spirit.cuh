#ifndef DOTA2_HERO_VOID_SPIRIT_CUH
#define DOTA2_HERO_VOID_SPIRIT_CUH

#include "hero_common.cuh"

/*
 * Void Spirit (npc_dota_hero_void_spirit, hero_id = 126) — Patch 7.42 kit:
 *   Q Aether Remnant: delayed 0.4s (+ travel 900 u/s) magic impact
 *                     90/140/190/240 in radius 300, 1.0..1.6s pull/stun.
 *   W Dissimilate:   1.1s invulnerable phase shift then 105/185/265/345
 *                    magic AoE radius 275.
 *   E Resonant Pulse: 60/110/160/210 magic AoE radius 500 + 10s physical
 *                    shield (40/60/80/100 base + 50/70/90/110 per hero hit).
 *   R Astral Step:   blink up to 800/900/1000, 1.25s 40/60/80% BKB-piercing
 *                    slow, 1.25s delayed 130/230/330 magic burst radius 170.
 */

#define D2_MOD_VS_AETHER_PULL     1261u
#define D2_MOD_VS_DISSIMILATE     1262u
#define D2_MOD_VS_PULSE_SHIELD    1263u
#define D2_MOD_VS_ASTRAL_SLOW     1264u
#define D2_FX_VS_AETHER_IMPACT    1271u
#define D2_FX_VS_DISSIMILATE_BOOM 1272u
#define D2_FX_VS_ASTRAL_POP       1273u

DOTA_HD float d2_hero_vs_resonant_pulse_absorb(int rank, int heroes_hit) {
    const float base[4] = { 40.0f, 60.0f, 80.0f, 100.0f };
    const float per[4]  = { 50.0f, 70.0f, 90.0f, 110.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    if (heroes_hit < 0) heroes_hit = 0;
    return base[r] + per[r] * (float)heroes_hit;
}

DOTA_HD int d2_hero_void_spirit_cast(D2EnvState *env, D2HeroExtState *ext,
                                     const D2MapData *map, int caster,
                                     int slot, float tx, float ty, int target_idx) {
    D2Hero *h = &env->heroes[caster];
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;

    if (slot == 0) {
        /* Q: Aether Remnant */
        const float dmg[4] = { 90.0f, 140.0f, 190.0f, 240.0f };
        const float pull_dur[4] = { 1.0f, 1.2f, 1.4f, 1.6f };
        float ax = tx, ay = ty;
        if ((ax == 0.0f && ay == 0.0f) && target_idx >= 0 &&
            target_idx < D2_MAX_HEROES && env->heroes[target_idx].alive) {
            ax = env->heroes[target_idx].x;
            ay = env->heroes[target_idx].y;
        }
        float dx = ax - h->x, dy = ay - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > 850.0f && dist > 1e-4f) {
            ax = h->x + dx / dist * 850.0f;
            ay = h->y + dy / dist * 850.0f;
            dist = 850.0f;
        }
        D2Thinker t{};
        t.effect_id = D2_FX_VS_AETHER_IMPACT;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = ax;
        t.y = ay;
        t.radius = 300.0f;
        t.delay = 0.4f + dist / 900.0f;
        t.duration = 0.0f;
        t.interval = 0.0f;
        t.dmg = dmg[r];
        t.apply_mod_id = D2_MOD_VS_AETHER_PULL;
        t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        t.apply_mod_dur = pull_dur[r];
        t.apply_state_mask = D2_STATE_STUNNED;
        t.apply_ms_pct = 0.0f;
        int dummy_only = 1;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (i != caster && env->heroes[i].alive &&
                env->heroes[i].team != h->team && env->heroes[i].hero_id != 0) {
                dummy_only = 0;
                break;
            }
        }
        if (ext && !dummy_only) d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 1) {
        /* W: Dissimilate */
        const float dmg[4] = { 105.0f, 185.0f, 265.0f, 345.0f };
        D2Modifier m{};
        m.mod_id = D2_MOD_VS_DISSIMILATE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = 1.1f;
        m.state_mask = D2_STATE_INVULN | D2_STATE_ROOTED | D2_STATE_SILENCED |
                       D2_STATE_DISARMED | D2_STATE_MUTED | D2_STATE_PHASED;
        d2_hc_apply_mod(env, ext, caster, &m);

        D2Thinker t{};
        t.effect_id = D2_FX_VS_DISSIMILATE_BOOM;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = h->x;
        t.y = h->y;
        t.radius = 275.0f;
        t.delay = 35.0f / 30.0f;
        t.duration = 0.0f;
        t.interval = 0.0f;
        t.dmg = dmg[r];
        t.apply_mod_id = 1265u;
        t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        t.apply_mod_dur = 2.0f;
        t.apply_state_mask = D2_STATE_ROOTED;
        t.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 2) {
        /* E: Resonant Pulse - 0.067s travel then magic hit + silence. */
        const float dmg[4] = { 60.0f, 110.0f, 160.0f, 210.0f };
        if (ext) {
            D2Thinker t{};
            t.effect_id = 1274u;
            t.team = h->team;
            t.caster_slot = (int8_t)caster;
            t.dmg_type = D2_DMG_MAGICAL;
            t.pierces_bkb = 0u;
            t.x = h->x;
            t.y = h->y;
            t.radius = 500.0f;
            t.delay = 2.0f / 30.0f;
            t.duration = 0.0f;
            t.interval = 0.0f;
            t.dmg = dmg[r];
            t.apply_mod_id = 1266u;
            t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            t.apply_mod_dur = 1.75f;
            t.apply_state_mask = D2_STATE_SILENCED;
            t.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &t);
        }
        D2Modifier m{};
        m.mod_id = D2_MOD_VS_PULSE_SHIELD;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = 10.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 3) {
        /* R: Astral Step */
        const float max_travel[3] = { 800.0f, 900.0f, 1000.0f };
        const float slow[3] = { 0.40f, 0.60f, 0.80f };
        const float pop_dmg[3] = { 130.0f, 230.0f, 330.0f };
        float ax = tx, ay = ty;
        if ((ax == 0.0f && ay == 0.0f) && target_idx >= 0 &&
            target_idx < D2_MAX_HEROES && env->heroes[target_idx].alive) {
            ax = env->heroes[target_idx].x;
            ay = env->heroes[target_idx].y;
        }
        float dx = ax - h->x, dy = ay - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (dist > 1e-4f && dist < 200.0f) {
            /* minimum travel distance 200u */
            ax = h->x + dx / dist * 200.0f;
            ay = h->y + dy / dist * 200.0f;
        }
        d2_hc_blink_to(env, map, caster, ax, ay, max_travel[r]);

        int tgt = target_idx;
        if (tgt < 0 || tgt >= D2_MAX_HEROES || !env->heroes[tgt].alive ||
            env->heroes[tgt].team == h->team) tgt = -1;
        const float rad2 = 170.0f * 170.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - h->x, ey = e->y - h->y;
            if (ex * ex + ey * ey > rad2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_VS_ASTRAL_SLOW;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
            m.duration = 1.25f;
            m.delta_ms_pct = -slow[r];
            d2_hc_apply_mod(env, ext, i, &m);
        }

        if (ext && tgt >= 0) {
            D2Thinker strike{};
            strike.effect_id = D2_FX_VS_ASTRAL_POP + 1u;
            strike.team = h->team;
            strike.caster_slot = (int8_t)caster;
            strike.dmg_type = D2_DMG_PHYSICAL;
            strike.pierces_bkb = 0u;
            strike.x = env->heroes[tgt].x;
            strike.y = env->heroes[tgt].y;
            strike.radius = 250.0f;
            strike.delay = 2.0f / 30.0f;
            strike.duration = 0.0f;
            strike.interval = 0.0f;
            strike.dmg = 197.0f;
            strike.apply_mod_id = 0u;
            strike.apply_mod_flags = 0u;
            strike.apply_mod_dur = 0.0f;
            strike.apply_state_mask = 0u;
            strike.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &strike);
        }
        D2Thinker t{};
        t.effect_id = D2_FX_VS_ASTRAL_POP;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 1;
        t.x = h->x;
        t.y = h->y;
        t.radius = 170.0f;
        t.delay = 40.0f / 30.0f;
        t.duration = 0.0f;
        t.interval = 0.0f;
        t.dmg = pop_dmg[r];
        t.apply_mod_id = 0u;
        t.apply_mod_flags = 0u;
        t.apply_mod_dur = 0.0f;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_VOID_SPIRIT_CUH */
