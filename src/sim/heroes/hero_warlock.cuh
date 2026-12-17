#ifndef DOTA2_HERO_WARLOCK_CUH
#define DOTA2_HERO_WARLOCK_CUH

#include "hero_common.cuh"

/*
 * Warlock (npc_dota_hero_warlock, hero_id = 37) — Patch 7.42 kit:
 *   Q Fatal Bonds: links up to 6 enemies within 700u of primary target for
 *                  18s; 15/18/21/24% shared damage.
 *   W Shadow Word: 10s, 0.5s ticks, 15/25/35/45 damage/heal per second
 *                  (i.e. 7.5/12.5/17.5/22.5 per tick), AoE radius 250.
 *   E Upheaval:    channel 10/12/14/16s AoE radius 575..650, 1s ticks,
 *                  starts at 10 dmg/s scaling +10/s capped at 35/60/85/110,
 *                  slow +11/14/17/20%/s capped at 55/70/85/100%.
 *   R Chaotic Offering: 0.5s delayed AoE radius 600, 0.8s BKB-piercing
 *                  stun, 200/300/400 magic damage, summons infernal golems.
 */

#define D2_MOD_WARLOCK_FATAL_BONDS   3701u
#define D2_MOD_WARLOCK_SHADOW_WORD   3702u
#define D2_MOD_WARLOCK_UPHEAVAL      3703u
#define D2_MOD_WARLOCK_RAIN_STUN     3704u
#define D2_FX_WARLOCK_UPHEAVAL       3711u
#define D2_FX_WARLOCK_RAIN_OF_CHAOS  3712u

DOTA_HD float d2_hero_warlock_fatal_bonds_share(int rank) {
    const float v[4] = { 0.15f, 0.18f, 0.21f, 0.24f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_warlock_upheaval_damage(int rank, int tick_index) {
    const float max_dmg[4] = { 35.0f, 60.0f, 85.0f, 110.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    if (tick_index < 1) tick_index = 1;
    float d = 10.0f * (float)tick_index;
    if (d > max_dmg[r]) d = max_dmg[r];
    return d;
}

DOTA_HD float d2_hero_warlock_upheaval_slow(int rank, int tick_index) {
    const float per_sec[4] = { 11.0f, 14.0f, 17.0f, 20.0f };
    const float max_slow[4] = { 55.0f, 70.0f, 85.0f, 100.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    if (tick_index < 1) tick_index = 1;
    float s = per_sec[r] * (float)tick_index;
    if (s > max_slow[r]) s = max_slow[r];
    return s / 100.0f;
}

DOTA_HD int d2_hero_warlock_cast(D2EnvState *env, D2HeroExtState *ext,
                                 const D2MapData *map, int caster,
                                 int slot, float tx, float ty, int target_idx) {
    (void)map;
    D2Hero *h = &env->heroes[caster];
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;

    if (slot == 0) {
        /* Q: Fatal Bonds */
        int primary = target_idx;
        if (primary < 0 || primary >= D2_MAX_HEROES || !env->heroes[primary].alive ||
            env->heroes[primary].team == h->team) {
            primary = -1;
            float best = 1e30f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - tx, dy = e->y - ty;
                float d = dx * dx + dy * dy;
                if (d < best) { best = d; primary = i; }
            }
        }
        if (primary < 0) return 0;
        D2Hero *p = &env->heroes[primary];
        const float search2 = 700.0f * 700.0f;
        int linked = 0;
        for (int i = 0; i < D2_MAX_HEROES && linked < 6; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - p->x, dy = e->y - p->y;
            if (i != primary && dx * dx + dy * dy > search2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_WARLOCK_FATAL_BONDS;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 18.0f;
            d2_hc_apply_mod(env, ext, i, &m);
            ++linked;
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Shadow Word */
        const float dps[4] = { 15.0f, 25.0f, 35.0f, 45.0f };
        int tgt = target_idx;
        if (tgt < 0 || tgt >= D2_MAX_HEROES || !env->heroes[tgt].alive) {
            tgt = -1;
            float best = 1e30f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f) continue;
                float dx = e->x - tx, dy = e->y - ty;
                float d = dx * dx + dy * dy;
                if (d < best) { best = d; tgt = i; }
            }
        }
        if (tgt < 0) return 0;
        int is_ally = (env->heroes[tgt].team == h->team);
        float per_tick = dps[r] * 0.5f;
        D2Modifier m{};
        m.mod_id = D2_MOD_WARLOCK_SHADOW_WORD;
        m.caster_slot = (int8_t)caster;
        m.duration = 10.0f;
        m.tick_interval = 0.5f;
        if (is_ally) {
            m.flags = 0u;
            m.dot_dmg = -per_tick;
        } else {
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.dot_dmg = per_tick;
            m.dot_dmg_type = D2_DMG_MAGICAL;
        }
        d2_hc_apply_mod(env, ext, tgt, &m);
        return 1;
    }

    if (slot == 2) {
        /* E: Upheaval — channelled AoE slow/damage thinker */
        const float aoe[4] = { 575.0f, 600.0f, 625.0f, 650.0f };
        const float channel[4] = { 10.0f, 12.0f, 14.0f, 16.0f };
        const float slow_ps[4] = { 0.11f, 0.14f, 0.17f, 0.20f };
        D2Thinker t{};
        t.effect_id = D2_FX_WARLOCK_UPHEAVAL;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = tx;
        t.y = ty;
        t.radius = aoe[r];
        t.delay = 0.0f;
        t.duration = channel[r];
        t.interval = 1.0f;
        t.dmg = 10.0f;
        t.apply_mod_id = D2_MOD_WARLOCK_UPHEAVAL;
        t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        t.apply_mod_dur = 1.0f;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = -slow_ps[r];
        if (ext) d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 3) {
        /* R: Chaotic Offering — delayed BKB-piercing AoE stun + magic damage */
        const float dmg[3] = { 200.0f, 300.0f, 400.0f };
        D2Thinker t{};
        t.effect_id = D2_FX_WARLOCK_RAIN_OF_CHAOS;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 1;
        t.x = tx;
        t.y = ty;
        t.radius = 600.0f;
        t.delay = 0.5f;
        t.duration = 0.0f;
        t.interval = 0.0f;
        t.dmg = dmg[r];
        t.apply_mod_id = D2_MOD_WARLOCK_RAIN_STUN;
        t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
        t.apply_mod_dur = 0.8f;
        t.apply_state_mask = D2_STATE_STUNNED;
        t.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_WARLOCK_CUH */
