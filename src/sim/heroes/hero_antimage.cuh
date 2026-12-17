#ifndef DOTA2_HERO_ANTIMAGE_CUH
#define DOTA2_HERO_ANTIMAGE_CUH

#include "hero_common.cuh"

/*
 * Anti-Mage (npc_dota_hero_antimage, hero_id = 1) - clean-room Patch 7.42:
 *   Q Mana Break: passive attack burn 25/30/35/40 + 1.8/2.7/3.6/4.5% max mana,
 *       deals 65% of burned mana as bonus physical damage.
 *   W Blink: instant teleport up to 875/950/1025/1100u, 10.5/9/7.5/6s CD,
 *       60/55/50/45 mana, 0.4s cast point.
 *   E Counterspell: passive 14/21/28/35% magic resistance; active anti-magic
 *       shell lasts 1.3s (15/11/7/3s CD, 50 mana).
 *   R Mana Void: 1 magical damage per point of primary target's missing mana
 *       to all enemies in 400/450/500u AoE, 0.3s mini-stun on primary target.
 */

#define D2_MOD_AM_COUNTERSPELL         101u
#define D2_MOD_AM_COUNTERSPELL_PASSIVE 102u
#define D2_MOD_AM_MANA_VOID_STUN       103u

/* Burn mana from `target` with Mana Break; returns burned mana amount. */
DOTA_HD float d2_hero_antimage_mana_break_burn(D2EnvState *env, D2HeroExtState *ext,
                                               int caster, int target) {
    if (!env) return 0.0f;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    if (target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    D2Hero *h = &env->heroes[caster];
    D2Hero *th = &env->heroes[target];
    if (!h->alive || !th->alive || th->max_hp <= 0.0f || th->team == h->team) {
        return 0.0f;
    }
    int rank = d2_hc_ability_rank(env, ext, caster, 0);
    if (rank <= 0) return 0.0f;
    static const float mana_flat[4] = { 25.0f, 30.0f, 35.0f, 40.0f };
    static const float mana_pct[4] = { 1.8f, 2.7f, 3.6f, 4.5f };
    int r = rank - 1;
    float burn = mana_flat[r] + th->max_mp * mana_pct[r] * 0.01f;
    if (burn > th->mp) burn = th->mp;
    if (burn < 0.0f) burn = 0.0f;
    th->mp -= burn;
    return burn;
}

/* Mana Break attack hit: burns mana and deals physical bonus damage. */
DOTA_HD float d2_hero_antimage_mana_break_hit(D2EnvState *env, D2HeroExtState *ext,
                                              int caster, int target,
                                              float attack_dmg) {
    if (!env) return 0.0f;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    if (target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    D2Hero *h = &env->heroes[caster];
    D2Hero *th = &env->heroes[target];
    if (!h->alive || !th->alive || th->max_hp <= 0.0f || th->team == h->team) {
        return 0.0f;
    }
    int rank = d2_hc_ability_rank(env, ext, caster, 0);
    if (rank <= 0) return 0.0f;
    static const float mana_flat[4] = { 25.0f, 30.0f, 35.0f, 40.0f };
    static const float mana_pct[4] = { 1.8f, 2.7f, 3.6f, 4.5f };
    int r = rank - 1;
    /* Aghanim's Scepter raises Mana Break's max-mana burn from 4.5% to 6%. */
    float pct = (h->max_hp > 1900.0f) ? 6.0f : mana_pct[r];
    float burn = mana_flat[r] + th->max_mp * pct * 0.01f;
    if (burn > th->mp) burn = th->mp;
    if (burn < 0.0f) burn = 0.0f;
    th->mp -= burn;
    float raw = (attack_dmg > 0.0f ? attack_dmg : 0.0f) + burn * 0.65f;
    if (raw <= 0.0f) return 0.0f;
    float dealt = d2_hc_deal_hero_damage(env, ext, caster, target, raw,
                                         D2_DMG_PHYSICAL, 0);
    /* Persecutor innate: every 10th attack (7th with Scepter) slows 0.75s. */
    int trigger = (h->max_hp > 1900.0f) ? 7 : 10;
    D2Modifier cnt{};
    cnt.mod_id = 198u;
    cnt.caster_slot = (int8_t)caster;
    cnt.flags = 0u;
    cnt.duration = -1.0f;
    cnt.stacks = 1;
    cnt.max_stacks = 255;
    d2_hc_apply_mod(env, ext, caster, &cnt);
    int stacks = 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *cm = &ext->mods[caster].mods[i];
        if (cm->active && cm->mod_id == 198u) { stacks = (int)cm->stacks; break; }
    }
    if (stacks == trigger && th->alive) {
        D2Modifier slow{};
        slow.mod_id = 199u;
        slow.caster_slot = (int8_t)caster;
        slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        slow.duration = 0.75f;
        slow.delta_ms_pct = -0.25f;
        d2_hc_apply_mod(env, ext, target, &slow);
    }
    return dealt;
}

/* Apply permanent passive Counterspell magic resistance buff. */
DOTA_HD int d2_hero_antimage_counterspell_passive(D2EnvState *env,
                                                  D2HeroExtState *ext,
                                                  int caster) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (!env->heroes[caster].alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    static const float mr_pct[4] = { 14.0f, 21.0f, 28.0f, 35.0f };
    D2Modifier m{};
    m.mod_id = D2_MOD_AM_COUNTERSPELL_PASSIVE;
    m.caster_slot = (int8_t)caster;
    m.flags = 0;
    m.duration = -1.0f;
    m.delta_mr = mr_pct[rank - 1] * 0.01f;
    return d2_hc_apply_mod(env, ext, caster, &m);
}

DOTA_HD int d2_hero_antimage_cast(D2EnvState *env, D2HeroExtState *ext,
                                  const D2MapData *map, int caster,
                                  int slot, float tx, float ty, int target_idx) {
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;

    if (slot == 0) {
        /* Mana Break passive helper invocation (bonus burn damage only). */
        int target = target_idx;
        if (target < 0 || target >= D2_MAX_HEROES || !env->heroes[target].alive ||
            env->heroes[target].team == h->team) {
            return 0;
        }
        d2_hero_antimage_mana_break_hit(env, ext, caster, target, 0.0f);
        return 1;
    }

    if (slot == 1) {
        /* Blink. */
        static const float max_dist[4] = { 875.0f, 950.0f, 1025.0f, 1100.0f };
        d2_hc_blink_to(env, map, caster, tx, ty, max_dist[r]);
        return 1;
    }

    if (slot == 2) {
        /* Active anti-magic shell with rank-scaled magic resistance. */
        static const float mr_pct[4] = { 14.0f, 21.0f, 28.0f, 35.0f };
        D2Modifier m{};
        m.mod_id = D2_MOD_AM_COUNTERSPELL;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = 1.3f;
        m.delta_mr = mr_pct[r] * 0.01f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* slot == 3: Mana Void. */
    static const float radius[3] = { 400.0f, 450.0f, 500.0f };
    int target = target_idx;
    if (target < 0 || target >= D2_MAX_HEROES || !env->heroes[target].alive ||
        env->heroes[target].max_hp <= 0.0f ||
        env->heroes[target].team == h->team) {
        float best = 600.0f * 600.0f;
        target = -1;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            float d2 = dx * dx + dy * dy;
            if (d2 <= best) { best = d2; target = i; }
        }
    }
    if (target < 0) return 0;
    D2Hero *th = &env->heroes[target];
    float missing = th->max_mp - th->mp;
    if (missing < 0.0f) missing = 0.0f;
    float raw = missing * 1.0f; /* mana_void_damage_per_mana = 1 */
    float cx = th->x, cy = th->y;
    const float rad2 = radius[r] * radius[r];
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - cx, dy = e->y - cy;
        if (dx * dx + dy * dy > rad2) continue;
        if (raw > 0.0f) {
            d2_hc_deal_hero_damage(env, ext, caster, i, raw, D2_DMG_MAGICAL, 0);
        }
    }
    if (th->alive) {
        D2Modifier stun{};
        stun.mod_id = D2_MOD_AM_MANA_VOID_STUN;
        stun.caster_slot = (int8_t)caster;
        stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        stun.duration = 0.3f;
        stun.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, target, &stun);
    }
    return 1;
}

#endif /* DOTA2_HERO_ANTIMAGE_CUH */
