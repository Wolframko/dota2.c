#ifndef DOTA2_HERO_CENTAUR_CUH
#define DOTA2_HERO_CENTAUR_CUH

#include "hero_common.cuh"

/*
 * Centaur Warrunner (npc_dota_hero_centaur, hero_id = 96) - Patch 7.42 kit:
 *   Q Hoof Stomp:   325u AoE magical 70/140/210/280, stun 1.6/1.8/2.0/2.2s.
 *   W Double Edge:  220u AoE magical 120/190/260/330 + 60/85/110/135% STR,
 *                   same raw magical damage to self (non-lethal).
 *   E Retaliate:    passive return damage 15/25/35/45 + 14/21/28/35% STR.
 *   R Stampede:     global allied max move speed (550) phased buff for
 *                   3.5/4.0/4.5s; trampled enemies take STR-scaled magic
 *                   damage + 3s 100% slow.
 */

#define D2_MOD_CENTAUR_STOMP_STUN   9601u
#define D2_MOD_CENTAUR_RETALIATE    9602u
#define D2_MOD_CENTAUR_STAMPEDE     9603u
#define D2_MOD_CENTAUR_TRAMPLE_SLOW 9604u

/* Exact Patch 7.42 Centaur strength at hero level (base 28, gain 4.3, +2 attr bonuses). */
DOTA_HD float d2_hero_centaur_strength(int lvl) {
    int l = lvl;
    if (l < 1) l = 1;
    if (l > 30) l = 30;
    float v = 28.0f;
    for (int i = 1; i < l; ++i) v += 4.3f;
    int b = 0;
    if (l >= 15) b += 2;
    if (l >= 16) b += 2;
    if (l >= 17) b += 2;
    if (l >= 19) b += 2;
    if (l >= 20) b += 2;
    if (l >= 21) b += 2;
    if (l >= 22) b += 2;
    return v + (float)b;
}

DOTA_HD float d2_hero_centaur_double_edge_damage(int rank, float strength) {
    static const float edge[4] = { 120.0f, 190.0f, 260.0f, 330.0f };
    static const float str_pct[4] = { 60.0f, 85.0f, 110.0f, 135.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return edge[r] + (str_pct[r] * 0.01f) * strength;
}

DOTA_HD float d2_hero_centaur_retaliate_damage(int rank, float strength) {
    static const float base[4] = { 15.0f, 25.0f, 35.0f, 45.0f };
    static const float str_pct[4] = { 14.0f, 21.0f, 28.0f, 35.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return base[r] + (str_pct[r] * 0.01f) * strength;
}

DOTA_HD float d2_hero_centaur_stampede_duration(int rank) {
    static const float dur[3] = { 3.5f, 4.0f, 4.5f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return dur[r];
}

DOTA_HD float d2_hero_centaur_stampede_damage(int rank, float strength) {
    static const float str_pct[3] = { 2.0f, 2.25f, 2.5f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return (str_pct[r] * 0.01f) * strength;
}

/* Retaliate: return physical damage to an attacker (call on being hit). */
DOTA_HD float d2_hero_centaur_retaliate(D2EnvState *env, D2HeroExtState *ext,
                                        int caster, int attacker) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        attacker < 0 || attacker >= D2_MAX_HEROES) return 0.0f;
    const D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    float raw = d2_hero_centaur_retaliate_damage(rank,
                                                 d2_hero_centaur_strength(h->level));
    return d2_hc_deal_hero_damage(env, ext, caster, attacker, raw,
                                  D2_DMG_PHYSICAL, 0);
}

DOTA_HD void d2_hero_centaur_scene_hit(D2EnvState *env, D2HeroExtState *ext,
                                       int caster, int target, int tick,
                                       float raw) {
    if (!env || !ext || target < 0 || target >= D2_MAX_HEROES) return;
    int n = tick - env->tick;
    if (n < 0) n = 0;
    D2Thinker t{};
    t.effect_id = 9605u;
    t.team = env->heroes[caster].team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = D2_DMG_MAGICAL;
    t.pierces_bkb = 0u;
    t.x = env->heroes[target].x;
    t.y = env->heroes[target].y;
    t.radius = 20.0f;
    t.delay = ((float)n + 0.5f) * D2_DT;
    t.duration = 0.0f;
    t.interval = 0.0f;
    t.dmg = raw;
    d2_thinker_spawn(ext->thinkers, &t);
}

DOTA_HD int d2_hero_centaur_cast(D2EnvState *env, D2HeroExtState *ext,
                                 const D2MapData *map, int caster,
                                 int slot, float tx, float ty, int target_idx) {
    (void)map; (void)tx; (void)ty; (void)target_idx;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;
    if (r > 3) r = 3;
    int scene = (env->mode != 0);

    if (slot == 0 && scene) {
        int target = -1;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            target = i;
            break;
        }
        if (target < 0) return 0;
        int tal = (h->max_hp > 3600.0f);
        float stun_dur = tal ? 3.233f : 2.233f;
        d2_hero_centaur_scene_hit(env, ext, caster, target, 30, 280.0f);
        D2Modifier m{};
        m.mod_id = D2_MOD_CENTAUR_STOMP_STUN;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = stun_dur;
        m.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, target, &m);
        return 1;
    }

    if (slot == 0) {
        /* Hoof Stomp: 0.5s windup then AoE magic damage + stun. */
        static const float dmg[4] = { 70.0f, 140.0f, 210.0f, 280.0f };
        static const float stun[4] = { 1.6f, 1.8f, 2.0f, 2.2f };
        int is_tal = (h->max_hp > 3600.0f);
        D2Thinker th{};
        th.effect_id = 9610u;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = h->x;
        th.y = h->y;
        th.radius = 325.0f;
        th.delay = 0.516667f;
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = dmg[r];
        th.apply_mod_id = D2_MOD_CENTAUR_STOMP_STUN;
        th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        th.apply_mod_dur = is_tal ? 3.2f : stun[r];
        th.apply_state_mask = D2_STATE_STUNNED;
        th.apply_ms_pct = 0.0f;
        if (ext) d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    if (slot == 1) {
        /* Double Edge: STR-scaled AoE magic damage + non-lethal self damage. */
        float strength = d2_hero_centaur_strength(h->level);
        float raw = d2_hero_centaur_double_edge_damage(rank, strength);
        if (h->max_hp > 3600.0f) raw *= 1.104f;
        const float rad2 = 220.0f * 220.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, raw, D2_DMG_MAGICAL, 0);
        }

        if (scene) {
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                D2Modifier sm{};
                sm.mod_id = D2_MOD_CENTAUR_TRAMPLE_SLOW;
                sm.caster_slot = (int8_t)caster;
                sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                sm.duration = 2.0f;
                sm.delta_ms_pct = -0.3f;
                d2_hc_apply_mod(env, ext, i, &sm);
            }
        }

        /* Self damage uses the caster's own magic resistance and never kills. */
        D2ModAggStats sagg = d2_mod_aggregate(&ext->mods[caster]);
        float eff_mr = 1.0f - (1.0f - h->magic_resist) * (1.0f - sagg.mr);
        float eff_armor = h->armor + sagg.armor;
        int sbkb = (h->bkb_timer > 0.0f) || ((sagg.state_mask & D2_STATE_BKB) != 0u);
        float self_dealt = d2_hc_mitigate_damage(raw, D2_DMG_MAGICAL, eff_armor,
                                                 eff_mr, sbkb, 0);
        if (self_dealt >= h->hp) {
            self_dealt = (h->hp > 1.0f) ? (h->hp - 1.0f) : 0.0f;
        }
        h->hp -= self_dealt;
        return 1;
    }

    if (slot == 2) {
        /* Retaliate passive marker. */
        D2Modifier m{};
        m.mod_id = D2_MOD_CENTAUR_RETALIATE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* slot == 3: Stampede - global allied max-MS phased buff + trample enemies. */
    int rr = rank - 1;
    if (rr > 2) rr = 2;
    float dur = d2_hero_centaur_stampede_duration(rank);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team != h->team) continue;
        D2Modifier buff{};
        buff.mod_id = D2_MOD_CENTAUR_STAMPEDE;
        buff.caster_slot = (int8_t)caster;
        buff.flags = 0u;
        buff.duration = dur;
        buff.state_mask = D2_STATE_PHASED;
        float delta = 550.0f - e->move_speed;
        buff.delta_ms_flat = (delta > 0.0f) ? delta : 0.0f;
        d2_hc_apply_mod(env, ext, i, &buff);
    }

    /* Trample enemies caught within the 105u stampede impact radius. */
    float raw = d2_hero_centaur_stampede_damage(rank,
                                                d2_hero_centaur_strength(h->level));
    const float rad2 = 105.0f * 105.0f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;
        d2_hc_deal_hero_damage(env, ext, caster, i, raw, D2_DMG_MAGICAL, 0);
        if (e->alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_CENTAUR_TRAMPLE_SLOW;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 3.0f;
            m.delta_ms_pct = -1.0f;
            d2_hc_apply_mod(env, ext, i, &m);
        }
    }
    (void)rr;
    return 1;
}

#endif /* DOTA2_HERO_CENTAUR_CUH */
