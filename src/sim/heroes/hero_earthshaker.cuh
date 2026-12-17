#ifndef DOTA2_HERO_EARTHSHAKER_CUH
#define DOTA2_HERO_EARTHSHAKER_CUH

#include "hero_common.cuh"

/*
 * Earthshaker (npc_dota_hero_earthshaker, hero_id = 7) - Patch 7.42 1:1 kit:
 *   Q Fissure: 100/160/220/280 magical line wave, 225u radius, up to 1600u,
 *       1.0/1.2/1.4/1.6s stun, 18/17/16/15s CD, triggers Aftershock.
 *   W Enchant Totem: +100/200/300/400% base damage self buff for 14s,
 *       triggers Aftershock.
 *   E Aftershock: passive - any Q/W/R cast deals 65/90/115/140 magical damage
 *       and stuns for 1.0/1.1/1.2/1.3s in a 350u radius.
 *   R Echo Slam: 100/140/180 initial magical damage in 700u, each enemy hit
 *       emits echo(s) of 60/80/100 damage to other enemies within 700u
 *       (heroes emit two echoes), triggers Aftershock.
 */

#define D2_MOD_ES_FISSURE_STUN   701u
#define D2_MOD_ES_ENCHANT_TOTEM  702u
#define D2_MOD_ES_AFTERSHOCK_STUN 703u

/* Aftershock: AoE magical damage + stun around Earthshaker. */
DOTA_HD int d2_hero_earthshaker_aftershock(D2EnvState *env, D2HeroExtState *ext,
                                           int caster) {
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    static const float dmg[4] = { 65.0f, 90.0f, 115.0f, 140.0f };
    static const float stun[4] = { 1.0f, 1.1f, 1.2f, 1.3f };
    const float rad2 = 350.0f * 350.0f;
    D2Modifier stun_m{};
    stun_m.mod_id = D2_MOD_ES_AFTERSHOCK_STUN;
    stun_m.caster_slot = (int8_t)caster;
    stun_m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    stun_m.duration = stun[rank - 1];
    stun_m.state_mask = D2_STATE_STUNNED;
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;
        ++hits;
        d2_hc_deal_hero_damage(env, ext, caster, i, dmg[rank - 1],
                               D2_DMG_MAGICAL, 0);
        if (e->alive) d2_hc_apply_mod(env, ext, i, &stun_m);
    }
    return hits;
}

DOTA_HD int d2_hero_earthshaker_cast(D2EnvState *env, D2HeroExtState *ext,
                                     const D2MapData *map, int caster,
                                     int slot, float tx, float ty,
                                     int target_idx) {
    (void)map;
    (void)target_idx;
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;

    if (slot == 0) {
        /* Fissure: instant linear hit along the cast direction (1600u, 225u
         * half-width) with magical damage + stun, matching live 7.42. */
        static const float dmg[4] = { 100.0f, 160.0f, 220.0f, 280.0f };
        static const float stun[4] = { 1.0f, 1.2f, 1.4f, 1.6f };
        float dx = tx - h->x;
        float dy = ty - h->y;
        float ang = (dx * dx + dy * dy > 1e-6f) ? atan2f(dy, dx) : h->yaw;
        float ux = cosf(ang), uy = sinf(ang);
        float raw_dmg = dmg[r];
        /* Earthshaker's +25 base damage talent also adds +75 Fissure damage. */
        if (h->base_dmg > 190.0f) raw_dmg += 75.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - h->x, ey = e->y - h->y;
            float along = ex * ux + ey * uy;
            if (along < -225.0f || along > 1600.0f + 225.0f) continue;
            float lat = fabsf(-ex * uy + ey * ux);
            if (lat > 225.0f) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, raw_dmg,
                                   D2_DMG_MAGICAL, 0);
            if (e->alive) {
                D2Modifier sm{};
                sm.mod_id = D2_MOD_ES_FISSURE_STUN;
                sm.caster_slot = (int8_t)caster;
                sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                sm.duration = stun[r];
                sm.state_mask = D2_STATE_STUNNED;
                d2_hc_apply_mod(env, ext, i, &sm);
            }
        }
        (void)r;
        return 1;
    }

    if (slot == 1) {
        /* Enchant Totem: bonus damage based on base damage, 14s duration. */
        static const float pct[4] = { 100.0f, 200.0f, 300.0f, 400.0f };
        D2Modifier m{};
        m.mod_id = D2_MOD_ES_ENCHANT_TOTEM;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = 14.0f;
        m.delta_dmg = h->base_dmg * pct[r] * 0.01f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 2) {
        /* Aftershock passive helper invocation. */
        d2_hero_earthshaker_aftershock(env, ext, caster);
        return 1;
    }

    /* slot == 3: Echo Slam. */
    static const float initial[3] = { 100.0f, 140.0f, 180.0f };
    static const float echo[3] = { 60.0f, 80.0f, 100.0f };
    const float rad2 = 700.0f * 700.0f;
    int hit[D2_MAX_HEROES];
    for (int i = 0; i < D2_MAX_HEROES; ++i) hit[i] = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;
        hit[i] = 1;
        d2_hc_deal_hero_damage(env, ext, caster, i, initial[r],
                               D2_DMG_MAGICAL, 0);
    }
    for (int s = 0; s < D2_MAX_HEROES; ++s) {
        if (!hit[s]) continue;
        D2Hero *src = &env->heroes[s];
        int echoes = 2; /* every hero unit in D2Hero releases two echoes */
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (i == s) continue;
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - src->x, dy = e->y - src->y;
            if (dx * dx + dy * dy > rad2) continue;
            for (int k = 0; k < echoes; ++k) {
                if (!e->alive) break;
                d2_hc_deal_hero_damage(env, ext, caster, i, echo[r],
                                       D2_DMG_MAGICAL, 0);
            }
        }
    }
    return 1;
}

#endif /* DOTA2_HERO_EARTHSHAKER_CUH */
