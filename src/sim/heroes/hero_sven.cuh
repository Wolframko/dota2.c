#ifndef DOTA2_HERO_SVEN_CUH
#define DOTA2_HERO_SVEN_CUH

#include "hero_common.cuh"

/*
 * Sven (npc_dota_hero_sven, hero_id = 18) - clean-room Patch 7.42 1:1 kit:
 *   Q Storm Hammer: 80/160/240/320 magical AoE nuke, 250/270/290/310u radius
 *       around target, 1.0/1.25/1.5/1.75s stun, 21/18/15/12s CD.
 *   W Great Cleave: passive 60/70/80/90% physical cleave in a 150u ->
 *       270/300/330/360u wide trapezoid extending 400/500/600/700u.
 *   E Warcry: +5/8/11/14 armor and +6/9/12/15% movespeed to nearby allied
 *       heroes within 700u for 8s, 36/32/28/24s CD.
 *   R God's Strength: +110/150/190% base damage for 30s, 110/105/100s CD.
 */

#define D2_MOD_SVEN_STORM_STUN 1801u
#define D2_MOD_SVEN_WARCRY     1802u
#define D2_MOD_SVEN_GODS       1803u

/* Great Cleave helper: armor-mitigated physical cleave to enemies in cone. */
DOTA_HD int d2_hero_sven_great_cleave(D2EnvState *env, D2HeroExtState *ext,
                                      int caster, int primary_target,
                                      float attack_dmg) {
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive || attack_dmg <= 0.0f) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 1);
    if (rank <= 0) return 0;
    static const float pct[4] = { 60.0f, 70.0f, 80.0f, 90.0f };
    static const float dist[4] = { 400.0f, 500.0f, 600.0f, 700.0f };
    static const float end_w[4] = { 270.0f, 300.0f, 330.0f, 360.0f };
    const float start_w = 150.0f;
    float ang = h->yaw;
    if (primary_target >= 0 && primary_target < D2_MAX_HEROES) {
        D2Hero *pt = &env->heroes[primary_target];
        if (pt->alive) {
            float ddx = pt->x - h->x, ddy = pt->y - h->y;
            if (ddx * ddx + ddy * ddy > 1e-6f) ang = atan2f(ddy, ddx);
        }
    }
    float c = cosf(ang), s = sinf(ang);
    float max_d = dist[rank - 1];
    float raw = attack_dmg * pct[rank - 1] * 0.01f;
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        if (i == primary_target) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        float fwd = dx * c + dy * s;
        float lat = fabsf(-dx * s + dy * c);
        if (fwd < 0.0f || fwd > max_d) continue;
        float width = start_w + (end_w[rank - 1] - start_w) * (fwd / max_d);
        if (lat > width * 0.5f) continue;
        ++hits;
        d2_hc_deal_hero_damage(env, ext, caster, i, raw, D2_DMG_PHYSICAL, 0);
    }
    return hits;
}

DOTA_HD int d2_hero_sven_cast(D2EnvState *env, D2HeroExtState *ext,
                              const D2MapData *map, int caster,
                              int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;

    if (slot == 0) {
        /* Storm Hammer: AoE magical damage and stun around target. */
        static const float dmg[4] = { 80.0f, 160.0f, 240.0f, 320.0f };
        static const float aoe[4] = { 250.0f, 270.0f, 290.0f, 310.0f };
        static const float stun[4] = { 1.0f, 1.25f, 1.5f, 1.75f };
        float cx = tx, cy = ty;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive) {
            cx = env->heroes[target_idx].x;
            cy = env->heroes[target_idx].y;
        }
        const float rad2 = aoe[r] * aoe[r];
        D2Modifier stun_m{};
        stun_m.mod_id = D2_MOD_SVEN_STORM_STUN;
        stun_m.caster_slot = (int8_t)caster;
        stun_m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        stun_m.duration = stun[r];
        stun_m.state_mask = D2_STATE_STUNNED;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - cx, dy = e->y - cy;
            if (dx * dx + dy * dy > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg[r], D2_DMG_MAGICAL, 0);
            if (e->alive) d2_hc_apply_mod(env, ext, i, &stun_m);
        }
        return 1;
    }

    if (slot == 1) {
        /* Great Cleave passive helper invocation using base attack damage. */
        d2_hero_sven_great_cleave(env, ext, caster, target_idx, h->base_dmg);
        return 1;
    }

    if (slot == 2) {
        /* Warcry: allied armor + movespeed buff in 700u radius. */
        static const float armor[4] = { 5.0f, 8.0f, 11.0f, 14.0f };
        static const float ms[4] = { 6.0f, 9.0f, 12.0f, 15.0f };
        D2Modifier buff{};
        buff.mod_id = D2_MOD_SVEN_WARCRY;
        buff.caster_slot = (int8_t)caster;
        buff.flags = 0;
        buff.duration = 8.0f;
        buff.delta_armor = armor[r];
        buff.delta_ms_pct = ms[r] * 0.01f;
        const float rad2 = 700.0f * 700.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team != h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy <= rad2) {
                d2_hc_apply_mod(env, ext, i, &buff);
            }
        }
        return 1;
    }

    /* slot == 3: God's Strength self bonus damage buff. */
    static const float pct[3] = { 110.0f, 150.0f, 190.0f };
    D2Modifier buff{};
    buff.mod_id = D2_MOD_SVEN_GODS;
    buff.caster_slot = (int8_t)caster;
    buff.flags = 0;
    buff.duration = 30.0f;
    buff.delta_dmg = h->base_dmg * pct[r] * 0.01f;
    d2_hc_apply_mod(env, ext, caster, &buff);
    return 1;
}

#endif /* DOTA2_HERO_SVEN_CUH */
