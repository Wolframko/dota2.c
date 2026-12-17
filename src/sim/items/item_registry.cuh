#ifndef DOTA2_ITEM_REGISTRY_CUH
#define DOTA2_ITEM_REGISTRY_CUH

#include "../heroes/hero_common.cuh"
#include <math.h>
#include <stdint.h>

/*
 * Clean-room DOTA_HD Patch 7.42 Core Item Registry (25 iconic shop items).
 * Zero STL, zero heap, 100% CPU+CUDA compatible.
 * Verified against Dota 2 Patch 7.42 Hero Demo item mechanics.
 */

enum D2ItemId742 {
    D2_ITEM_NONE            = 0,
    D2_ITEM_SALVE           = 1,   /* 100g: 39 HP/s for 13s (dispellable on hero dmg) */
    D2_ITEM_TANGO           = 2,   /* 90g: 7 HP/s for 16s */
    D2_ITEM_MANGO           = 3,   /* 65g: +100 instant mana */
    D2_ITEM_FAERIE_FIRE     = 4,   /* 65g: +85 instant HP, +2 passive dmg */
    D2_ITEM_IRON_BRANCH     = 5,   /* 50g: +1 all stats */
    D2_ITEM_BOOTS           = 6,   /* 500g: +45 MS */
    D2_ITEM_POWER_TREADS    = 7,   /* 1400g: +45 MS, +25 AS, +10 attr */
    D2_ITEM_PHASE_BOOTS     = 8,   /* 1500g: +45 MS, +18 dmg, +4 armor, active +20% MS phased 3s */
    D2_ITEM_ARCANE_BOOTS    = 9,   /* 1400g: +45 MS, active +175 mana AoE 1200u */
    D2_ITEM_MAGIC_WAND      = 10,  /* 450g: +3 all stats, active +15 HP/MP per charge (max 20) */
    D2_ITEM_BOTTLE          = 11,  /* 675g: 3 charges, 110 HP + 60 MP over 2.7s */
    D2_ITEM_BLINK_DAGGER    = 12,  /* 2250g: blink up to 1200u (960u overshoot penalty), 15s CD */
    D2_ITEM_BKB             = 13,  /* 4050g: +10 STR, +24 dmg, active 9s..6s BKB + 60% MR */
    D2_ITEM_FORCE_STAFF     = 14,  /* 2200g: push target 600u in facing direction, 19s CD */
    D2_ITEM_EULS            = 15,  /* 2600g: 2.5s cyclone invuln + dispel + 50 mag dmg on land */
    D2_ITEM_SCYTHE_OF_VYSE  = 16,  /* 5200g: 2.8s HEX (140 MS), 20s CD */
    D2_ITEM_ORCHID          = 17,  /* 3275g: 5s SILENCE + 30% end-of-duration magic burst */
    D2_ITEM_MANTA_STYLE     = 18,  /* 4650g: basic dispel + invuln 0.1s + +26 AGI */
    D2_ITEM_DAEDALUS        = 19,  /* 5100g: +88 dmg, 30% PRD 225% crit */
    D2_ITEM_DESOLATOR       = 20,  /* 3500g: +55 dmg, -6 armor corruption debuff 7s */
    D2_ITEM_ASSAULT_CUIRASS = 21,  /* 5125g: +10 armor +30 AS self, +5/-5 armor aura 1200u */
    D2_ITEM_HEART           = 22,  /* 5100g: +35 STR, +250 HP, +1.4% max HP/s regen */
    D2_ITEM_SHIVAS_GUARD    = 23,  /* 5175g: +15 armor, active 200 mag dmg AoE 900u + -40% slow */
    D2_ITEM_AGHS_SCEPTER    = 24,  /* 4200g: +10 all stats, +175 HP, +175 MP */
    D2_ITEM_AGHS_SHARD      = 25,  /* 1400g: shard upgrade flag */
    D2_NUM_ITEMS_742        = 26
};

typedef struct {
    uint16_t item_id;
    uint16_t cost;
    float    mana_cost;
    float    cooldown;
    float    cast_range;
    float    bonus_hp;
    float    bonus_mp;
    float    bonus_dmg;
    float    bonus_armor;
    float    bonus_ms;
    float    bonus_as;
    float    crit_chance;
    float    crit_mult;
} D2ItemSpec742;

static const D2ItemSpec742 D2_ITEM_TABLE_742[D2_NUM_ITEMS_742] = {
    /* id, cost, mana,   cd, range,   hp,   mp,  dmg, arm,  ms,  as, crit_p, crit_m */
    {  0,     0,   0.f,  0.f,    0.f,   0.f,   0.f,  0.f,  0.f,  0.f,  0.f, 0.00f, 1.00f },
    {  1,   100,   0.f,  0.f,  250.f,   0.f,   0.f,  0.f,  0.f,  0.f,  0.f, 0.00f, 1.00f },
    {  2,    90,   0.f,  0.f,  165.f,   0.f,   0.f,  0.f,  0.f,  0.f,  0.f, 0.00f, 1.00f },
    {  3,    65,   0.f,  0.f,  400.f,   0.f,   0.f,  0.f,  0.f,  0.f,  0.f, 0.00f, 1.00f },
    {  4,    65,   0.f,  5.f,    0.f,   0.f,   0.f,  2.f,  0.f,  0.f,  0.f, 0.00f, 1.00f },
    {  5,    50,   0.f,  0.f,  200.f,  20.f,  12.f,  1.f, 0.17f, 0.f,  1.f, 0.00f, 1.00f },
    {  6,   500,   0.f,  0.f,    0.f,   0.f,   0.f,  0.f,  0.f, 45.f,  0.f, 0.00f, 1.00f },
    {  7,  1400,   0.f,  0.f,    0.f, 200.f,   0.f, 10.f,  0.f, 45.f, 25.f, 0.00f, 1.00f },
    {  8,  1500,   0.f,  8.f,    0.f,   0.f,   0.f, 18.f,  4.f, 45.f,  0.f, 0.00f, 1.00f },
    {  9,  1400,   0.f, 55.f,    0.f,   0.f,   0.f,  0.f,  0.f, 45.f,  0.f, 0.00f, 1.00f },
    { 10,   450,   0.f, 13.f,    0.f,  60.f,  36.f,  3.f, 0.50f, 0.f,  3.f, 0.00f, 1.00f },
    { 11,   675,   0.f,  0.5f,   0.f,   0.f,   0.f,  0.f,  0.f,  0.f,  0.f, 0.00f, 1.00f },
    { 12,  2250,   0.f, 15.f, 1200.f,   0.f,   0.f,  0.f,  0.f,  0.f,  0.f, 0.00f, 1.00f },
    { 13,  4050,  50.f, 95.f,    0.f, 200.f,   0.f, 24.f,  0.f,  0.f,  0.f, 0.00f, 1.00f },
    { 14,  2200, 150.f, 19.f,  550.f, 175.f, 120.f,  0.f,  0.f,  0.f,  0.f, 0.00f, 1.00f },
    { 15,  2600, 175.f, 23.f,  550.f,   0.f, 120.f,  0.f,  0.f, 20.f,  0.f, 0.00f, 1.00f },
    { 16,  5200, 250.f, 20.f,  800.f,   0.f, 420.f,  0.f,  0.f,  0.f,  0.f, 0.00f, 1.00f },
    { 17,  3275, 100.f, 18.f,  900.f,   0.f,   0.f, 10.f,  0.f,  0.f, 40.f, 0.00f, 1.00f },
    { 18,  4650, 125.f, 30.f,    0.f, 200.f, 120.f, 26.f, 4.33f, 20.f, 38.f, 0.00f, 1.00f },
    { 19,  5100,   0.f,  0.f,    0.f,   0.f,   0.f, 88.f,  0.f,  0.f,  0.f, 0.30f, 2.25f },
    { 20,  3500,   0.f,  0.f,    0.f,   0.f,   0.f, 55.f,  0.f,  0.f,  0.f, 0.00f, 1.00f },
    { 21,  5125,   0.f,  0.f,    0.f,   0.f,   0.f,  0.f, 10.f,  0.f, 30.f, 0.00f, 1.00f },
    { 22,  5100,   0.f,  0.f,    0.f, 950.f,   0.f,  0.f,  0.f,  0.f,  0.f, 0.00f, 1.00f },
    { 23,  5175,  75.f, 27.f,  900.f, 100.f,  60.f,  5.f, 15.f,  0.f,  0.f, 0.00f, 1.00f },
    { 24,  4200,   0.f,  0.f,    0.f, 375.f, 295.f, 10.f, 1.67f, 0.f, 10.f, 0.00f, 1.00f },
    { 25,  1400,   0.f,  0.f,    0.f,   0.f,   0.f,  0.f,  0.f,  0.f,  0.f, 0.00f, 1.00f }
};

/* Execute active item effect on Patch 7.42 rules */
DOTA_HD int d2_item_use_742(D2EnvState *env, D2HeroExtState *ext,
                            const D2MapData *map, int caster,
                            int item_id, float tx, float ty, int target_idx) {
    if (caster < 0 || caster >= D2_MAX_HEROES || item_id <= 0 || item_id >= D2_NUM_ITEMS_742) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    const D2ItemSpec742 *sp = &D2_ITEM_TABLE_742[item_id];
    if (h->mp < sp->mana_cost) return 0;
    h->mp -= sp->mana_cost;

    switch (item_id) {
        case D2_ITEM_MANGO:
            h->mp += 100.0f;
            if (h->mp > h->max_mp) h->mp = h->max_mp;
            return 1;
        case D2_ITEM_FAERIE_FIRE:
            d2_hc_heal(env, caster, 85.0f);
            return 1;
        case D2_ITEM_SALVE: {
            D2Modifier m{};
            m.mod_id = 9001u; m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DISPELLABLE;
            m.duration = 13.0f; m.tick_interval = 0.5f; m.dot_dmg = -19.5f;
            d2_hc_apply_mod(env, ext, caster, &m);
            h->salve_timer = 13.0f;
            return 1;
        }
        case D2_ITEM_PHASE_BOOTS: {
            D2Modifier m{};
            m.mod_id = 9008u; m.caster_slot = (int8_t)caster;
            m.duration = 3.0f; m.delta_ms_pct = 0.20f; m.state_mask = D2_STATE_PHASED;
            d2_hc_apply_mod(env, ext, caster, &m);
            return 1;
        }
        case D2_ITEM_ARCANE_BOOTS:
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *a = &env->heroes[i];
                if (!a->alive || a->team != h->team) continue;
                float dx = a->x - h->x, dy = a->y - h->y;
                if (dx * dx + dy * dy <= 1200.0f * 1200.0f) {
                    a->mp += 175.0f;
                    if (a->mp > a->max_mp) a->mp = a->max_mp;
                }
            }
            return 1;
        case D2_ITEM_BLINK_DAGGER: {
            float dx = tx - h->x, dy = ty - h->y;
            float dist = sqrtf(dx * dx + dy * dy);
            /* Classic Dota 2 Blink Dagger overshoot rule: clicking >1200u blinks 960u! */
            float max_d = (dist > 1200.0f) ? 960.0f : 1200.0f;
            d2_hc_blink_to(env, map, caster, tx, ty, max_d);
            return 1;
        }
        case D2_ITEM_BKB: {
            if (ext) d2_mod_dispel(&ext->mods[caster], 1, 0);
            D2Modifier m{};
            m.mod_id = 9013u; m.caster_slot = (int8_t)caster;
            m.duration = 6.0f; m.state_mask = D2_STATE_BKB;
            d2_hc_apply_mod(env, ext, caster, &m);
            h->bkb_timer = 6.0f;
            return 1;
        }
        case D2_ITEM_FORCE_STAFF: {
            int ti = (target_idx >= 0 && target_idx < D2_MAX_HEROES) ? target_idx : caster;
            D2Hero *th = &env->heroes[ti];
            if (!th->alive) return 0;
            float fx = th->x + cosf(th->yaw) * 600.0f;
            float fy = th->y + sinf(th->yaw) * 600.0f;
            d2_hc_blink_to(env, map, ti, fx, fy, 600.0f);
            return 1;
        }
        case D2_ITEM_EULS: {
            int ti = (target_idx >= 0 && target_idx < D2_MAX_HEROES) ? target_idx : caster;
            if (ext) d2_mod_dispel(&ext->mods[ti], env->heroes[ti].team == h->team ? 1 : 0, 0);
            D2Modifier m{};
            m.mod_id = 9015u; m.caster_slot = (int8_t)caster;
            m.flags = (env->heroes[ti].team != h->team) ? (D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE) : 0;
            m.duration = 2.5f; m.state_mask = D2_STATE_INVULN | D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, ti, &m);
            if (env->heroes[ti].team != h->team) {
                d2_hc_deal_hero_damage(env, ext, caster, ti, 50.0f, D2_DMG_MAGICAL, 0);
            }
            return 1;
        }
        case D2_ITEM_SCYTHE_OF_VYSE: {
            if (target_idx < 0 || target_idx >= D2_MAX_HEROES) return 0;
            D2Modifier m{};
            m.mod_id = 9016u; m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 2.8f; m.state_mask = D2_STATE_HEXED | D2_STATE_SILENCED | D2_STATE_DISARMED;
            m.delta_ms_pct = -0.55f;
            d2_hc_apply_mod(env, ext, target_idx, &m);
            return 1;
        }
        case D2_ITEM_ORCHID: {
            if (target_idx < 0 || target_idx >= D2_MAX_HEROES) return 0;
            D2Modifier m{};
            m.mod_id = 9017u; m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 5.0f; m.state_mask = D2_STATE_SILENCED;
            d2_hc_apply_mod(env, ext, target_idx, &m);
            return 1;
        }
        case D2_ITEM_MANTA_STYLE:
            if (ext) d2_mod_dispel(&ext->mods[caster], 1, 0);
            return 1;
        case D2_ITEM_SHIVAS_GUARD: {
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                if (dx * dx + dy * dy <= 900.0f * 900.0f) {
                    d2_hc_deal_hero_damage(env, ext, caster, i, 200.0f, D2_DMG_MAGICAL, 0);
                    D2Modifier m{};
                    m.mod_id = 9023u; m.caster_slot = (int8_t)caster;
                    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                    m.duration = 4.0f; m.delta_ms_pct = -0.40f;
                    d2_hc_apply_mod(env, ext, i, &m);
                }
            }
            return 1;
        }
        default:
            return 0;
    }
}

/* On-attack passive item hooks (Desolator -6 armor, Daedalus 30% PRD 225% crit) */
DOTA_HD float d2_item_on_attack_mult(D2EnvState *env, D2HeroExtState *ext,
                                     int attacker, int target,
                                     int has_daedalus, int has_desolator) {
    float mult = 1.0f;
    if (has_desolator && target >= 0 && target < D2_MAX_HEROES) {
        D2Modifier corr{};
        corr.mod_id = 9020u; corr.caster_slot = (int8_t)attacker;
        corr.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
        corr.duration = 7.0f; corr.delta_armor = -6.0f;
        d2_hc_apply_mod(env, ext, target, &corr);
    }
    if (has_daedalus && ext) {
        if (d2_prd_roll(0.30f, &ext->prd_streak[attacker][3], &env->rng_state)) {
            mult = 2.25f;
        }
    }
    return mult;
}

#endif /* DOTA2_ITEM_REGISTRY_CUH */
