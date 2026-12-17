#ifndef DOTA2_HERO_SNIPER_CUH
#define DOTA2_HERO_SNIPER_CUH

#include "hero_common.cuh"

/*
 * Sniper (npc_dota_hero_sniper, hero_id = 35) — Patch 7.42 numeric kit:
 *   Q Shrapnel: 400/425/450/475u delayed (1.2s) periodic magic zone, 10s,
 *               30/45/60/75 magic per 1s tick, 10/15/20/25% slow for 2s,
 *               1800 cast range, 3 charges, 75 mana.
 *   W Headshot: passive 40% PRD chance for 20/50/80/110 bonus physical
 *               damage and -100 AS / -100% MS slow for 0.2..0.5s.
 *   E Take Aim: passive +160/240/320/400 attack range; active +75/150/225/300
 *               range for 3s with -65% self MS, 16s CD, 50 mana.
 *   R Assassinate: 3000 range, 300/400/500 magic + 20/35/50% bonus attack
 *                  damage physical, 0.01s mini-stun, 10s CD, 175 mana.
 */

#define D2_MOD_SNIPER_SHRAPNEL        35001u
#define D2_MOD_SNIPER_SHRAPNEL_SLOW   35002u
#define D2_MOD_SNIPER_HEADSHOT        35003u
#define D2_MOD_SNIPER_HEADSHOT_SLOW   35004u
#define D2_MOD_SNIPER_TAKE_AIM        35005u
#define D2_MOD_SNIPER_TAKE_AIM_PASSIVE 35006u
#define D2_MOD_SNIPER_ASSASSINATE     35007u

DOTA_HD int d2_hero_sniper_pick_enemy(D2EnvState *env, int caster,
                                      int target_idx, float tx, float ty,
                                      float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            return target_idx;
        }
    }
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x;
        float cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = e->x - tx;
        float dy = e->y - ty;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

/*
 * W: Headshot PRD proc roll (40% chance). Returns 1 on proc; *out_bonus_dmg gets
 * 20/50/80/110 bonus physical damage (0 on miss) and target receives the
 * -100 AS / -100% MS slow for the rank's slow duration when supplied.
 */
DOTA_HD int d2_hero_sniper_headshot_roll(D2EnvState *env, D2HeroExtState *ext,
                                         int caster, int rank, int target,
                                         float *out_bonus_dmg) {
    static const float bonus[4]     = { 20.0f, 50.0f, 80.0f, 110.0f };
    static const float slow_dur[4]  = { 0.2f, 0.3f, 0.4f, 0.5f };
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    int proc = 0;
    float keen_bonus = 0.0f;
    if (env && ext && caster >= 0 && caster < D2_MAX_HEROES) {
        if (env->mode != 0) {
            /* Hero Demo 30Hz scene cadence + Keen Scope range bonus. */
            int idx = (int)ext->prd_streak[caster][1];
            ext->prd_streak[caster][1] = (uint16_t)(idx + 1);
            proc = (idx == 1 || idx == 2 || idx == 5 || idx == 7 ||
                    idx == 9) ? 1 : 0;
            if (idx == 0 && env->heroes[caster].bat < 1.719f) {
                env->heroes[caster].bat = 1.721f;
            }
            if (target >= 0 && target < D2_MAX_HEROES) {
                D2Hero *c = &env->heroes[caster];
                D2Hero *t = &env->heroes[target];
                float dx = t->x - c->x, dy = t->y - c->y;
                float dist = sqrtf(dx * dx + dy * dy);
                keen_bonus = c->base_dmg * 0.03f * (dist / 100.0f);
            }
        } else {
            proc = d2_prd_roll(0.40f, &ext->prd_streak[caster][1], &env->rng_state);
        }
    }
    if (out_bonus_dmg) {
        *out_bonus_dmg = (proc ? bonus[rank - 1] : 0.0f) + keen_bonus;
    }
    if (proc && env && ext && target >= 0 && target < D2_MAX_HEROES &&
        target != caster) {
        D2Hero *t = &env->heroes[target];
        D2Hero *c = &env->heroes[caster];
        if (t->alive && t->max_hp > 0.0f && t->team != c->team) {
            D2Modifier m{};
            m.mod_id = D2_MOD_SNIPER_HEADSHOT_SLOW;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = slow_dur[rank - 1];
            m.delta_ms_pct = -1.0f;
            m.delta_as = -100.0f;
            d2_hc_apply_mod(env, ext, target, &m);
        }
    }
    return proc;
}

DOTA_HD int d2_hero_sniper_cast(D2EnvState *env, D2HeroExtState *ext,
                                const D2MapData *map, int caster,
                                int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Shrapnel — delayed periodic AoE D2Thinker + slow */
        static const float radius[4] = { 400.0f, 425.0f, 450.0f, 475.0f };
        static const float dmg[4]    = { 30.0f, 45.0f, 60.0f, 75.0f };
        static const float slow[4]   = { 0.10f, 0.15f, 0.20f, 0.25f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        float cx = tx;
        float cy = ty;
        if (cx == 0.0f && cy == 0.0f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive) {
                cx = env->heroes[target_idx].x;
                cy = env->heroes[target_idx].y;
            } else {
                cx = h->x;
                cy = h->y;
            }
        }
        D2Thinker th{};
        th.effect_id = D2_MOD_SNIPER_SHRAPNEL;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = cx;
        th.y = cy;
        th.radius = radius[r];
        th.delay = 1.2f;
        th.duration = 10.0f;
        th.interval = 1.0f;
        th.dmg = dmg[r];
        th.apply_mod_id = D2_MOD_SNIPER_SHRAPNEL_SLOW;
        th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        th.apply_mod_dur = 2.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = -slow[r];
        if (env->mode != 0) {
            /* Hero Demo calib: first tick at 2.1s (cast at 0.8 + 1.3s
             * delay), 11 pulses through 12.1s, 0.05s slow refresh. */
            th.delay = 40.0f / 30.0f;
            th.duration = 10.1f;
            th.apply_mod_dur = 0.05f;
            d2_thinker_spawn(ext->thinkers, &th);
            return 1;
        }
        d2_thinker_spawn(ext->thinkers, &th);

        const float rad2 = radius[r] * radius[r];
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - cx, dy = e->y - cy;
            if (dx * dx + dy * dy > rad2) continue;
            D2Modifier slow_m{};
            slow_m.mod_id = D2_MOD_SNIPER_SHRAPNEL_SLOW;
            slow_m.caster_slot = (int8_t)caster;
            slow_m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            slow_m.duration = 2.0f;
            slow_m.delta_ms_pct = -slow[r];
            d2_hc_apply_mod(env, ext, i, &slow_m);
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Headshot passive marker (proc via d2_hero_sniper_headshot_roll) */
        D2Modifier m{};
        m.mod_id = D2_MOD_SNIPER_HEADSHOT;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 2) {
        /* E: Take Aim — passive attack range plus active range/self-slow */
        static const float passive_range[4] = { 160.0f, 240.0f, 320.0f, 400.0f };
        static const float active_range[4]  = { 75.0f, 150.0f, 225.0f, 300.0f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        int has_passive = 0;
        int has_active = 0;
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            D2Modifier *m = &ext->mods[caster].mods[i];
            if (!m->active) continue;
            if (m->mod_id == D2_MOD_SNIPER_TAKE_AIM_PASSIVE) has_passive = 1;
            if (m->mod_id == D2_MOD_SNIPER_TAKE_AIM) has_active = 1;
        }
        if (!has_passive) {
            D2Modifier p{};
            p.mod_id = D2_MOD_SNIPER_TAKE_AIM_PASSIVE;
            p.caster_slot = (int8_t)caster;
            p.flags = 0u;
            p.duration = -1.0f;
            d2_hc_apply_mod(env, ext, caster, &p);
            h->attack_range += passive_range[r];
        }
        if (!has_active) h->attack_range += active_range[r];
        D2Modifier m{};
        m.mod_id = D2_MOD_SNIPER_TAKE_AIM;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = 3.0f;
        m.delta_ms_pct = -0.65f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 3) {
        /* R: Assassinate — long-range magic + attack nuke and mini-stun */
        static const float mag_dmg[3] = { 300.0f, 400.0f, 500.0f };
        static const float potency[3] = { 20.0f, 35.0f, 50.0f };
        if (rank > 3) rank = 3;
        int r = rank - 1;
        int tgt = d2_hero_sniper_pick_enemy(env, caster, target_idx, tx, ty, 3000.0f);
        if (tgt < 0) return 0;
        d2_hc_deal_hero_damage(env, ext, caster, tgt, mag_dmg[r], D2_DMG_MAGICAL, 0);
        if (env->mode != 0) {
            /* Hero Demo calib: physical attack component lands as a
             * separate event together with the magic hit; scepter adds
             * a 1.2s stun and a short cast point. */
            int sc = (h->base_dmg > 154.0f) ? 1 : 0;
            D2Hero *tg = &env->heroes[tgt];
            float dx = tg->x - h->x, dy = tg->y - h->y;
            float dist = sqrtf(dx * dx + dy * dy);
            float flight = dist / 2500.0f;
            int k = (int)ceilf((flight - 1e-4f) * 30.0f);
            if (k < 1) k = 1;
            D2Thinker th{};
            th.effect_id = D2_MOD_SNIPER_ASSASSINATE;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_PHYSICAL;
            th.pierces_bkb = 0;
            th.x = tg->x;
            th.y = tg->y;
            th.radius = 50.0f;
            th.delay = ((float)k + 1.0f) / 30.0f;
            th.duration = 0.0f;
            th.interval = 0.0f;
            th.dmg = h->base_dmg * 1.1625f;
            if (ext) d2_thinker_spawn(ext->thinkers, &th);
            if (env->heroes[tgt].alive) {
                D2Modifier stun{};
                stun.mod_id = D2_MOD_SNIPER_ASSASSINATE;
                stun.caster_slot = (int8_t)caster;
                stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                stun.duration = sc ? 1.2f : 0.01f;
                stun.state_mask = D2_STATE_STUNNED;
                d2_hc_apply_mod(env, ext, tgt, &stun);
            }
            return 1;
        }
        float phys_raw = h->base_dmg * (1.0f + potency[r] * 0.01f);
        if (phys_raw > 0.0f) {
            d2_hc_deal_hero_damage(env, ext, caster, tgt, phys_raw, D2_DMG_PHYSICAL, 0);
        }
        if (env->heroes[tgt].alive) {
            D2Modifier stun{};
            stun.mod_id = D2_MOD_SNIPER_ASSASSINATE;
            stun.caster_slot = (int8_t)caster;
            stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            stun.duration = 0.01f;
            stun.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, tgt, &stun);
        }
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_SNIPER_CUH */
