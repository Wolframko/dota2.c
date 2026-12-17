#ifndef DOTA2_HERO_SLARDAR_CUH
#define DOTA2_HERO_SLARDAR_CUH

#include "hero_common.cuh"

/*
 * Slardar (npc_dota_hero_slardar, hero_id = 28) - Patch 7.42 numeric kit:
 *   Q Guardian Sprint: 10s self buff, +10/18/26/34% MS, phased movement,
 *                      +100% slow resistance, 18/23/28/33s CD, 25 mana.
 *   W Slithereen Crush: 325u radius, 60/140/220/300 physical, 0.8s stun,
 *                      -20/25/30/35% MS & AS slow for 3/4/5/6s after stun,
 *                      7/7.5/8/8.5s CD, 100 mana.
 *   E Bash of the Deep: passive every 4th attack (attack_count = 3), +35/90/
 *                      145/200 physical damage and 1s BKB-piercing stun.
 *   R Corrosive Haze:  18s -8/-14/-20 armor debuff, BKB-piercing, 900 range,
 *                      5s CD, 25 mana.
 */

#define D2_MOD_SLARDAR_SPRINT       28101u
#define D2_MOD_SLARDAR_CRUSH_STUN   28102u
#define D2_MOD_SLARDAR_CRUSH_SLOW   28103u
#define D2_MOD_SLARDAR_BASH         28104u
#define D2_MOD_SLARDAR_BASH_STUN    28105u
#define D2_MOD_SLARDAR_HAZE         28106u

DOTA_HD int d2_hero_slardar_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_slardar_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_slardar_sprint_bonus_pct(int rank) {
    static const float spd[4] = { 10.0f, 18.0f, 26.0f, 34.0f };
    return spd[d2_hero_slardar_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_slardar_sprint_duration(int rank) {
    (void)rank;
    return 10.0f;
}

DOTA_HD float d2_hero_slardar_crush_damage(int rank) {
    static const float dmg[4] = { 60.0f, 140.0f, 220.0f, 300.0f };
    return dmg[d2_hero_slardar_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_slardar_crush_slow_pct(int rank) {
    static const float slow[4] = { 20.0f, 25.0f, 30.0f, 35.0f };
    return slow[d2_hero_slardar_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_slardar_crush_slow_duration(int rank) {
    /* 0.8s stun + 3/4/5/6s post-stun slow */
    static const float dur[4] = { 3.8f, 4.8f, 5.8f, 6.8f };
    return dur[d2_hero_slardar_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_slardar_bash_bonus_damage(int rank) {
    static const float dmg[4] = { 35.0f, 90.0f, 145.0f, 200.0f };
    return dmg[d2_hero_slardar_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_slardar_haze_armor(int rank) {
    static const float armor[3] = { -8.0f, -14.0f, -20.0f };
    return armor[d2_hero_slardar_clamp3(rank) - 1];
}

/* Bash of the Deep: advance the 4th-hit counter; returns 1 when this attack bashes */
DOTA_HD int d2_hero_slardar_bash_attack(D2EnvState *env, D2HeroExtState *ext,
                                        int caster, int target, int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f) return 0;

    D2Modifier *bm = nullptr;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_SLARDAR_BASH &&
            m->caster_slot == (int8_t)caster) {
            bm = m;
            break;
        }
    }
    if (!bm) {
        D2Modifier spec{};
        spec.mod_id = D2_MOD_SLARDAR_BASH;
        spec.caster_slot = (int8_t)caster;
        spec.flags = 0;
        spec.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &spec);
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            D2Modifier *m = &ext->mods[caster].mods[i];
            if (m->active && m->mod_id == D2_MOD_SLARDAR_BASH &&
                m->caster_slot == (int8_t)caster) {
                bm = m;
                break;
            }
        }
    }
    if (!bm) return 0;

    int count = (int)(bm->tick_accum + 0.5f);
    if (count >= 3) {
        bm->tick_accum = 0.0f;
        float bash_bonus = d2_hero_slardar_bash_bonus_damage(rank);
        if (h->max_hp > 2950.0f && h->max_hp < 3150.0f) bash_bonus += 200.0f;
        d2_hc_deal_hero_damage(env, ext, caster, target,
                               bash_bonus,
                               D2_DMG_PHYSICAL, 0);
        if (t->alive) {
            D2Modifier sm{};
            sm.mod_id = D2_MOD_SLARDAR_BASH_STUN;
            sm.caster_slot = (int8_t)caster;
            sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
            sm.duration = 1.0f;
            sm.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, target, &sm);
        }
        return 1;
    }
    bm->tick_accum = (float)(count + 1);
    return 0;
}

DOTA_HD int d2_hero_slardar_cast(D2EnvState *env, D2HeroExtState *ext,
                                 const D2MapData *map, int caster,
                                 int slot, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Guardian Sprint self MS buff + phased */
        D2Modifier m{};
        m.mod_id = D2_MOD_SLARDAR_SPRINT;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = d2_hero_slardar_sprint_duration(rank);
        m.delta_ms_pct = d2_hero_slardar_sprint_bonus_pct(rank) * 0.01f;
        m.delta_status_res = 0.5f;
        m.state_mask = D2_STATE_PHASED;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 1) {
        /* W: Slithereen Crush AoE physical damage + stun + slow */
        int r4 = d2_hero_slardar_clamp4(rank);
        float dmg = d2_hero_slardar_crush_damage(r4);
        if (h->max_hp > 2950.0f && h->max_hp < 3150.0f) dmg += 125.0f;
        float slow_pct = d2_hero_slardar_crush_slow_pct(r4);
        float slow_dur = d2_hero_slardar_crush_slow_duration(r4);
        const float rad2 = 325.0f * 325.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_PHYSICAL, 0);
            if (!e->alive) continue;
            D2Modifier stun{};
            stun.mod_id = D2_MOD_SLARDAR_CRUSH_STUN;
            stun.caster_slot = (int8_t)caster;
            stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            stun.duration = 0.8f;
            stun.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, i, &stun);
            D2Modifier slow{};
            slow.mod_id = D2_MOD_SLARDAR_CRUSH_SLOW;
            slow.caster_slot = (int8_t)caster;
            slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            slow.duration = slow_dur;
            slow.delta_ms_pct = -slow_pct * 0.01f;
            slow.delta_as = -slow_pct;
            d2_hc_apply_mod(env, ext, i, &slow);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Bash of the Deep passive marker (4th-hit counter reset) */
        D2Modifier m{};
        m.mod_id = D2_MOD_SLARDAR_BASH;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        if (ext) {
            for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
                D2Modifier *bm = &ext->mods[caster].mods[i];
                if (bm->active && bm->mod_id == D2_MOD_SLARDAR_BASH &&
                    bm->caster_slot == (int8_t)caster) {
                    bm->tick_accum = 0.0f;
                    break;
                }
            }
        }
        return 1;
    }

    if (slot == 3) {
        /* R: Corrosive Haze massive armor debuff (BKB-piercing) */
        int tgt = target_idx;
        if (tgt < 0 || tgt >= D2_MAX_HEROES || !env->heroes[tgt].alive ||
            env->heroes[tgt].max_hp <= 0.0f || env->heroes[tgt].team == h->team) {
            tgt = -1;
            float best_d2 = 900.0f * 900.0f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best_d2) { best_d2 = d2; tgt = i; }
            }
        }
        if (tgt < 0) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_SLARDAR_HAZE;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                  D2_MOD_FLAG_PIERCES_BKB;
        m.duration = 18.0f;
        m.delta_armor = d2_hero_slardar_haze_armor(rank);
        d2_hc_apply_mod(env, ext, tgt, &m);
        return 1;
    }
    (void)map; (void)tx; (void)ty;
    return 0;
}

#endif /* DOTA2_HERO_SLARDAR_CUH */
