#ifndef DOTA2_HERO_AXE_CUH
#define DOTA2_HERO_AXE_CUH

#include "hero_common.cuh"

/*
 * Axe (npc_dota_hero_axe, hero_id = 2) - clean-room Patch 7.42 1:1 kit:
 *   Q Berserker's Call: 315u BKB-piercing AoE taunt/stun, duration
 *       2.1/2.4/2.7/3.0s, self +12/13/14/15 armor for the duration.
 *   W Battle Hunger: 12s pure DoT, 12/16/20/24 damage per second
 *       (0.5s ticks), 16/19/22/25% slow, initial tick on cast.
 *   E Counter Helix: passive 275u AoE pure damage spin, 100/120/140/160,
 *       BKB-piercing.
 *   R Culling Blade: 275/375/475 pure BKB-piercing strike; kills targets at
 *       or below threshold, resets Axe cooldowns, and grants nearby allies
 *       +10/15/20 armor and +25% movespeed for 6s.
 */

#define D2_MOD_AXE_CALL_TAUNT 201u
#define D2_MOD_AXE_CALL_ARMOR 202u
#define D2_MOD_AXE_HUNGER     203u
#define D2_MOD_AXE_CULL_BUFF  204u

/* Counter Helix spin: deal pure damage to enemy heroes within 275u of Axe. */
DOTA_HD int d2_hero_axe_counter_helix(D2EnvState *env, D2HeroExtState *ext,
                                      int caster) {
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    static const float dmg[4] = { 100.0f, 120.0f, 140.0f, 160.0f };
    const float rad2 = 275.0f * 275.0f;
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;
        ++hits;
        d2_hc_deal_hero_damage(env, ext, caster, i, dmg[rank - 1], D2_DMG_PURE, 1);
    }
    return hits;
}

DOTA_HD int d2_hero_axe_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Berserker's Call: BKB-piercing taunt/stun around Axe + armor buff. */
        static const float armor_bonus[4] = { 12.0f, 13.0f, 14.0f, 15.0f };
        static const float dur[4] = { 2.1f, 2.4f, 2.7f, 3.0f };
        const float rad2 = 315.0f * 315.0f;
        D2Modifier taunt{};
        taunt.mod_id = D2_MOD_AXE_CALL_TAUNT;
        taunt.caster_slot = (int8_t)caster;
        taunt.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
        taunt.duration = dur[r];
        taunt.state_mask = D2_STATE_STUNNED; /* taunt forces attacking Axe */
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy <= rad2) {
                d2_hc_apply_mod(env, ext, i, &taunt);
            }
        }
        D2Modifier buff{};
        buff.mod_id = D2_MOD_AXE_CALL_ARMOR;
        buff.caster_slot = (int8_t)caster;
        buff.flags = 0;
        buff.duration = dur[r];
        buff.delta_armor = armor_bonus[r];
        d2_hc_apply_mod(env, ext, caster, &buff);
        return 1;
    }

    if (slot == 1) {
        /* Battle Hunger: initial pure tick + periodic pure DoT + slow. */
        static const float dps[4] = { 12.0f, 16.0f, 20.0f, 24.0f };
        static const float slow[4] = { 16.0f, 19.0f, 22.0f, 25.0f };
        int target = target_idx;
        if (target < 0 || target >= D2_MAX_HEROES || !env->heroes[target].alive ||
            env->heroes[target].team == h->team) {
            float best = 700.0f * 700.0f;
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
        float tick_dmg = dps[r] * 0.5f;
        d2_hc_deal_hero_damage(env, ext, caster, target, tick_dmg, D2_DMG_PURE, 0);
        if (env->heroes[target].alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_AXE_HUNGER;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 12.0f;
            m.tick_interval = 0.5f;
            m.dot_dmg = tick_dmg;
            m.dot_dmg_type = D2_DMG_PURE;
            m.delta_ms_pct = -slow[r] * 0.01f;
            d2_hc_apply_mod(env, ext, target, &m);
        }
        return 1;
    }

    if (slot == 2) {
        /* Counter Helix passive helper invocation. */
        d2_hero_axe_counter_helix(env, ext, caster);
        return 1;
    }

    /* slot == 3: Culling Blade. */
    static const float dmg[3] = { 275.0f, 375.0f, 475.0f };
    static const float armor_bonus[3] = { 10.0f, 15.0f, 20.0f };
    int target = target_idx;
    if (target < 0 || target >= D2_MAX_HEROES || !env->heroes[target].alive ||
        env->heroes[target].max_hp <= 0.0f || env->heroes[target].team == h->team) {
        return 0;
    }
    D2Hero *th = &env->heroes[target];
    D2ModAggStats tagg = ext ? d2_mod_aggregate(&ext->mods[target]) : D2ModAggStats{};
    if (tagg.state_mask & D2_STATE_INVULN) return 0;

    int killed = 0;
    if (th->hp <= dmg[r]) {
        th->hp = 0.0f;
        th->alive = 0;
        th->deaths += 1;
        th->respawn_timer = 12.0f + 2.0f * (float)th->level;
        h->kills += 1;
        killed = 1;
    } else {
        d2_hc_deal_hero_damage(env, ext, caster, target, dmg[r], D2_DMG_PURE, 1);
        if (!th->alive || th->hp <= 0.0f) killed = 1;
    }

    if (killed) {
        /* Refresh all Axe cooldowns and buff nearby allied heroes. */
        h->cd_q = 0.0f;
        h->cd_w = 0.0f;
        h->cd_e = 0.0f;
        h->cd_r = 0.0f;
        D2Modifier buff{};
        buff.mod_id = D2_MOD_AXE_CULL_BUFF;
        buff.caster_slot = (int8_t)caster;
        buff.flags = 0;
        buff.duration = 6.0f;
        buff.delta_armor = armor_bonus[r];
        buff.delta_ms_pct = 0.25f;
        const float rad2 = 900.0f * 900.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team != h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy <= rad2) {
                d2_hc_apply_mod(env, ext, i, &buff);
            }
        }
    }
    (void)tx; (void)ty;
    return 1;
}

#endif /* DOTA2_HERO_AXE_CUH */
