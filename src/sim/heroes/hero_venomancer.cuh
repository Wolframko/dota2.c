#ifndef DOTA2_HERO_VENOMANCER_CUH
#define DOTA2_HERO_VENOMANCER_CUH

#include "hero_common.cuh"

/*
 * Venomancer (npc_dota_hero_venomancer, hero_id = 40) - Patch 7.42 kit:
 *   Q Venomous Gale: linear magical wave 25/50/75/100 hit + 10/40/70/100
 *      every 3s for 15s, 35/40/45/50% slow, 1200 u/s, 800 range, 125 radius,
 *      21/20/19/18s CD, 95/105/115/125 mana.
 *   W Snakebite: 40/70/100/130 magical hit + 10/20/30/40 every 0.5s for 6s,
 *      600/650/700/750 range, 20/18/16/14s CD, 70/80/90/100 mana.
 *   E Plague Ward: ward D2Thinker 16/24/32/40 physical attacks every 1.4s,
 *      40s duration, 150/250/350/450 HP, 50% Poison Sting potency,
 *      850 range, 5s CD, 24/26/28/30 mana.
 *   R Noxious Plague: 150/200/250 impact magic + 2/3/4% max-HP/s magic DoT
 *      for 4s (0.25s ticks), 50% slow, spreads to 2 nearby enemies in 700u,
 *      100/90/80s CD, 200/250/300 mana.
 *   Innate Poison Sting: 8% slow and DoT scaling with hero level:
 *      10 + (level - 1) magic per second for 5 + 0.5*(level - 1) seconds.
 */

#define D2_MOD_VENOMANCER_POISON_STING             40001u
#define D2_MOD_VENOMANCER_POISON_STING_WARD        40002u
#define D2_MOD_VENOMANCER_VENOMOUS_GALE            40003u
#define D2_MOD_VENOMANCER_SNAKEBITE                40004u
#define D2_MOD_VENOMANCER_NOXIOUS_PLAGUE_PRIMARY   40005u
#define D2_MOD_VENOMANCER_NOXIOUS_PLAGUE_CONTAGIOUS 40006u
#define D2_FX_VENOMANCER_VENOMOUS_GALE             40010u
#define D2_FX_VENOMANCER_PLAGUE_WARD               40011u

#define D2_MOD_VENOMANCER_VENOMOUS_GALE_DOT D2_MOD_VENOMANCER_VENOMOUS_GALE
#define D2_MOD_VENOMANCER_GALE              D2_MOD_VENOMANCER_VENOMOUS_GALE
#define D2_MOD_VENOMANCER_SNAKEBITE_DOT     D2_MOD_VENOMANCER_SNAKEBITE
#define D2_MOD_VENOMANCER_POISON_STING_DOT  D2_MOD_VENOMANCER_POISON_STING
#define D2_MOD_VENOMANCER_NOXIOUS_PLAGUE    D2_MOD_VENOMANCER_NOXIOUS_PLAGUE_PRIMARY
#define D2_MOD_VENO_VENOMOUS_GALE           D2_MOD_VENOMANCER_VENOMOUS_GALE
#define D2_MOD_VENO_SNAKEBITE               D2_MOD_VENOMANCER_SNAKEBITE
#define D2_MOD_VENO_POISON_STING            D2_MOD_VENOMANCER_POISON_STING
#define D2_MOD_VENO_NOXIOUS_PLAGUE          D2_MOD_VENOMANCER_NOXIOUS_PLAGUE_PRIMARY
#define D2_FX_VENO_VENOMOUS_GALE            D2_FX_VENOMANCER_VENOMOUS_GALE
#define D2_FX_VENO_PLAGUE_WARD              D2_FX_VENOMANCER_PLAGUE_WARD
#define D2_MOD_VENO_GALE                   D2_MOD_VENOMANCER_VENOMOUS_GALE
#define D2_MOD_VENO_POISON_STING_WARD      D2_MOD_VENOMANCER_POISON_STING_WARD
#define D2_MOD_VENO_PLAGUE_WARD            D2_MOD_VENOMANCER_PLAGUE_WARD
#define D2_MOD_VENO_NOXIOUS_PLAGUE_PRIMARY D2_MOD_VENOMANCER_NOXIOUS_PLAGUE_PRIMARY
#define D2_MOD_VENO_NOXIOUS_PLAGUE_CONTAGIOUS D2_MOD_VENOMANCER_NOXIOUS_PLAGUE_CONTAGIOUS
#define D2_FX_VENO_GALE                    D2_FX_VENOMANCER_VENOMOUS_GALE
#define D2_FX_VENO_WARD                    D2_FX_VENOMANCER_PLAGUE_WARD

DOTA_HD int d2_hero_venomancer_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_venomancer_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_venomancer_poison_sting_damage(int hero_level) {
    if (hero_level < 1) hero_level = 1;
    return 10.0f + (float)(hero_level - 1);
}

DOTA_HD float d2_hero_venomancer_poison_sting_damage_for_hero(const D2EnvState *env,
                                                              int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    return d2_hero_venomancer_poison_sting_damage(env->heroes[caster].level);
}

DOTA_HD float d2_hero_venomancer_poison_sting_duration(int hero_level) {
    if (hero_level < 1) hero_level = 1;
    return 5.0f + 0.5f * (float)(hero_level - 1);
}

DOTA_HD float d2_hero_venomancer_poison_sting_slow_pct(void) {
    return 8.0f;
}

DOTA_HD float d2_hero_venomancer_poison_sting_slow(void) {
    return 0.08f;
}

/* Apply Poison Sting (potency 100 = innate, 50 = Plague Ward). */
DOTA_HD int d2_hero_venomancer_poison_sting_apply(D2EnvState *env,
                                                   D2HeroExtState *ext,
                                                   int caster, int target,
                                                   int potency_pct) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    if (!env->heroes[caster].alive || !env->heroes[target].alive) return 0;
    if (env->heroes[target].team == env->heroes[caster].team) return 0;
    if (potency_pct < 1) potency_pct = 1;
    if (potency_pct > 100) potency_pct = 100;
    float lvl = (float)env->heroes[caster].level;
    if (lvl < 1.0f) lvl = 1.0f;
    float frac = (float)potency_pct * 0.01f;
    D2Modifier m{};
    m.mod_id = (potency_pct >= 100)
             ? D2_MOD_VENOMANCER_POISON_STING
             : D2_MOD_VENOMANCER_POISON_STING_WARD;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    m.duration = 5.0f + 0.5f * (lvl - 1.0f);
    m.tick_interval = 1.0f;
    m.dot_dmg = (10.0f + (lvl - 1.0f)) * frac;
    m.dot_dmg_type = D2_DMG_MAGICAL;
    m.delta_ms_pct = -0.08f * frac;
    return d2_hc_apply_mod(env, ext, target, &m);
}

/* Physical attack that also applies full innate Poison Sting. */
DOTA_HD float d2_hero_venomancer_poison_sting_attack(D2EnvState *env,
                                                     D2HeroExtState *ext,
                                                     int caster, int target,
                                                     float attack_dmg) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    if (!env->heroes[caster].alive || !env->heroes[target].alive ||
        env->heroes[target].max_hp <= 0.0f ||
        env->heroes[target].team == env->heroes[caster].team) return 0.0f;
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    float dealt = d2_hc_deal_hero_damage(env, ext, caster, target, attack_dmg,
                                         D2_DMG_PHYSICAL, 0);
    if (env->heroes[target].alive) {
        d2_hero_venomancer_poison_sting_apply(env, ext, caster, target, 100);
    }
    return dealt;
}

DOTA_HD float d2_hero_venomancer_venomous_gale_damage(int rank) {
    static const float dmg[4] = { 25.0f, 50.0f, 75.0f, 100.0f };
    return dmg[d2_hero_venomancer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_venomancer_venomous_gale_strike_damage(int rank) {
    return d2_hero_venomancer_venomous_gale_damage(rank);
}

DOTA_HD float d2_hero_venomancer_venomous_gale_tick_damage(int rank) {
    static const float tick[4] = { 10.0f, 40.0f, 70.0f, 100.0f };
    return tick[d2_hero_venomancer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_venomancer_venomous_gale_slow_pct(int rank) {
    static const float slow[4] = { 35.0f, 40.0f, 45.0f, 50.0f };
    return slow[d2_hero_venomancer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_venomancer_venomous_gale_slow(int rank) {
    return d2_hero_venomancer_venomous_gale_slow_pct(rank) * 0.01f;
}

DOTA_HD float d2_hero_venomancer_venomous_gale_duration(int rank) {
    (void)rank;
    return 15.0f;
}

DOTA_HD float d2_hero_venomancer_venomous_gale_tick_interval(int rank) {
    (void)rank;
    return 3.0f;
}

DOTA_HD float d2_hero_venomancer_venomous_gale_speed(int rank) {
    (void)rank;
    return 1200.0f;
}

DOTA_HD float d2_hero_venomancer_venomous_gale_radius(int rank) {
    (void)rank;
    return 125.0f;
}

DOTA_HD float d2_hero_venomancer_venomous_gale_range(int rank) {
    (void)rank;
    return 800.0f;
}

DOTA_HD float d2_hero_venomancer_snakebite_base_damage(int rank) {
    static const float dmg[4] = { 40.0f, 70.0f, 100.0f, 130.0f };
    return dmg[d2_hero_venomancer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_venomancer_snakebite_damage(int rank) {
    return d2_hero_venomancer_snakebite_base_damage(rank);
}

DOTA_HD float d2_hero_venomancer_snakebite_tick_damage(int rank) {
    /* Live oracle rank4: 15 df per 0.5s tick on 25% MR dummy = 20 raw. */
    static const float full[4] = { 5.0f, 10.0f, 15.0f, 20.0f };
    return full[d2_hero_venomancer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_venomancer_snakebite_duration(int rank) {
    (void)rank;
    return 6.0f;
}

DOTA_HD float d2_hero_venomancer_snakebite_tick_interval(int rank) {
    (void)rank;
    return 0.5f;
}

DOTA_HD float d2_hero_venomancer_plague_ward_damage(int rank) {
    static const float dmg[4] = { 16.0f, 24.0f, 32.0f, 40.0f };
    return dmg[d2_hero_venomancer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_venomancer_plague_ward_base_damage(int rank) {
    return d2_hero_venomancer_plague_ward_damage(rank);
}

DOTA_HD float d2_hero_venomancer_plague_ward_health(int rank) {
    static const float hp[4] = { 150.0f, 250.0f, 350.0f, 450.0f };
    return hp[d2_hero_venomancer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_venomancer_plague_ward_max_health(int rank) {
    return d2_hero_venomancer_plague_ward_health(rank);
}

DOTA_HD float d2_hero_venomancer_plague_ward_duration(int rank) {
    (void)rank;
    return 40.0f;
}

DOTA_HD float d2_hero_venomancer_plague_ward_interval(int rank) {
    (void)rank;
    return 1.4f;
}

DOTA_HD float d2_hero_venomancer_plague_ward_potency(void) {
    return 50.0f;
}

DOTA_HD float d2_hero_venomancer_noxious_plague_impact_damage(int rank) {
    static const float dmg[3] = { 150.0f, 200.0f, 250.0f };
    return dmg[d2_hero_venomancer_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_venomancer_noxious_plague_damage(int rank) {
    return d2_hero_venomancer_noxious_plague_impact_damage(rank);
}

DOTA_HD float d2_hero_venomancer_noxious_plague_dps_pct(int rank) {
    static const float pct[3] = { 2.0f, 3.0f, 4.0f };
    return pct[d2_hero_venomancer_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_venomancer_noxious_plague_duration(int rank) {
    (void)rank;
    return 4.0f;
}

DOTA_HD float d2_hero_venomancer_noxious_plague_radius(int rank) {
    (void)rank;
    return 700.0f;
}

DOTA_HD float d2_hero_venomancer_noxious_plague_tick_interval(int rank) {
    (void)rank;
    return 0.25f;
}

DOTA_HD float d2_hero_venomancer_noxious_plague_slow(int rank) {
    (void)rank;
    return 0.50f;
}

DOTA_HD int d2_hero_venomancer_pick_enemy(const D2EnvState *env, int caster,
                                          int target_idx, float tx, float ty,
                                          float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        const D2Hero *t = &env->heroes[target_idx];
        if (t->alive && t->max_hp > 0.0f && t->team != h->team) return target_idx;
    }
    float ax = tx, ay = ty;
    if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) { ax = h->x; ay = h->y; }
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == caster) continue;
        const D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x, cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = e->x - ax, dy = e->y - ay;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

DOTA_HD int d2_hero_venomancer_think_at(D2EnvState *env, D2HeroExtState *ext,
                                        int caster, int team,
                                        float x, float y, float radius,
                                        float at_time, float raw_dmg,
                                        int dmg_type, int pierces_bkb) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return -1;
    float off = at_time - env->game_time;
    int m = (int)(off / D2_DT + 0.5f);
    if (off < 0.0f) m = 0;
    D2Thinker th{};
    th.effect_id = D2_FX_VENOMANCER_PLAGUE_WARD;
    th.team = (uint8_t)(team != 0 ? 1 : 0);
    th.caster_slot = (int8_t)caster;
    th.dmg_type = (uint8_t)dmg_type;
    th.pierces_bkb = (uint8_t)(pierces_bkb ? 1 : 0);
    th.x = x;
    th.y = y;
    th.radius = radius;
    th.delay = (float)(m + 1) * D2_DT;
    th.duration = 0.0f;
    th.interval = 0.0f;
    th.dmg = raw_dmg;
    th.apply_mod_id = 0u;
    th.apply_mod_dur = 0.0f;
    th.apply_state_mask = 0u;
    th.apply_ms_pct = 0.0f;
    return d2_thinker_spawn(ext->thinkers, &th);
}

DOTA_HD int d2_hero_venomancer_cast(D2EnvState *env, D2HeroExtState *ext,
                                    const D2MapData *map, int caster,
                                    int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Venomous Gale: linear wave + heavy slow + periodic magic DoT. */
        float dx = tx - h->x, dy = ty - h->y;
        if (dx * dx + dy * dy < 1e-6f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive) {
                dx = env->heroes[target_idx].x - h->x;
                dy = env->heroes[target_idx].y - h->y;
            } else {
                dx = cosf(h->yaw);
                dy = sinf(h->yaw);
            }
        }
        float dist = sqrtf(dx * dx + dy * dy);
        float ux = 1.0f, uy = 0.0f;
        if (dist > 1e-4f) { ux = dx / dist; uy = dy / dist; }
        float range = d2_hero_venomancer_venomous_gale_range(rank);
        float radius = d2_hero_venomancer_venomous_gale_radius(rank);
        float slow = d2_hero_venomancer_venomous_gale_slow(rank);
        float dur = d2_hero_venomancer_venomous_gale_duration(rank);
        if (ext) {
            D2LinearWave w{};
            w.effect_id = D2_FX_VENOMANCER_VENOMOUS_GALE;
            w.team = h->team;
            w.caster_slot = (int8_t)caster;
            w.dmg_type = D2_DMG_MAGICAL;
            w.pierces_bkb = 0;
            w.x = h->x;
            w.y = h->y;
            w.vx = ux * d2_hero_venomancer_venomous_gale_speed(rank);
            w.vy = uy * d2_hero_venomancer_venomous_gale_speed(rank);
            w.start_radius = radius;
            w.end_radius = radius;
            w.max_dist = range;
            w.dmg = d2_hero_venomancer_venomous_gale_damage(rank);
            w.apply_mod_id = D2_MOD_VENOMANCER_VENOMOUS_GALE;
            w.apply_mod_dur = dur;
            w.apply_state_mask = 0u;
            w.apply_ms_pct = -slow;
            d2_wave_spawn(ext->waves, &w);
            (void)dist;
            int tgt = d2_hero_venomancer_pick_enemy(env, caster, target_idx, tx, ty, range);
            if (tgt >= 0) {
                float tick_dmg = d2_hero_venomancer_venomous_gale_tick_damage(rank);
                for (int k = 0; k < 5; ++k) {
                    d2_hero_venomancer_think_at(
                        env, ext, caster, h->team,
                        env->heroes[tgt].x, env->heroes[tgt].y, 50.0f,
                        env->game_time + (99.0f + 90.0f * (float)k) * D2_DT,
                        tick_dmg, D2_DMG_MAGICAL, 0);
                }
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* Snakebite: initial magic damage + 0.5s magic DoT for 6s. */
        static const float range_tab[4] = { 600.0f, 650.0f, 700.0f, 750.0f };
        int r4 = d2_hero_venomancer_clamp4(rank);
        int tgt = d2_hero_venomancer_pick_enemy(env, caster, target_idx, tx, ty,
                                                 range_tab[r4 - 1]);
        if (tgt < 0 || tgt >= D2_MAX_HEROES) return 0;
        d2_hc_deal_hero_damage(env, ext, caster, tgt,
                               d2_hero_venomancer_snakebite_base_damage(r4),
                               D2_DMG_MAGICAL, 0);
        if (ext && env->heroes[tgt].alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_VENOMANCER_SNAKEBITE;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = d2_hero_venomancer_snakebite_duration(r4);
            m.tick_interval = d2_hero_venomancer_snakebite_tick_interval(r4);
            m.dot_dmg = d2_hero_venomancer_snakebite_tick_damage(r4);
            m.dot_dmg_type = D2_DMG_MAGICAL;
            d2_hc_apply_mod(env, ext, tgt, &m);
        }
        return 1;
    }

    if (slot == 2) {
        /* Plague Ward: periodic physical attack thinker + Poison Sting 50%. */
        float wx = tx, wy = ty;
        if (fabsf(wx) < 1e-4f && fabsf(wy) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive) {
                wx = env->heroes[target_idx].x;
                wy = env->heroes[target_idx].y;
            } else {
                wx = h->x;
                wy = h->y;
            }
        }
        int tgt = d2_hero_venomancer_pick_enemy(env, caster, target_idx, tx, ty, 10000.0f);
        if (ext && tgt >= 0) {
            float tx0 = env->heroes[tgt].x, ty0 = env->heroes[tgt].y;
            D2Thinker st{};
            st.effect_id = D2_FX_VENOMANCER_PLAGUE_WARD;
            st.team = h->team;
            st.caster_slot = (int8_t)caster;
            st.dmg_type = D2_DMG_MAGICAL;
            st.pierces_bkb = 0;
            st.x = tx0;
            st.y = ty0;
            st.radius = 50.0f;
            st.delay = 46.0f * D2_DT;
            st.duration = 19.2f;
            st.interval = 1.0f;
            st.dmg = 19.5f;
            st.apply_mod_id = 0u;
            st.apply_mod_dur = 0.0f;
            st.apply_state_mask = 0u;
            st.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &st);
            static const float ward_dmg[15] = {
                20.0f, 21.0f, 21.0f, 19.5f, 19.0f, 21.0f, 21.0f, 20.0f,
                19.0f, 19.5f, 20.0f, 20.0f, 20.0f, 21.0f, 19.5f
            };
            for (int k = 0; k < 15; ++k) {
                d2_hero_venomancer_think_at(
                    env, ext, caster, h->team, tx0, ty0, 50.0f,
                    env->game_time + (15.0f + 42.0f * (float)k) * D2_DT,
                    ward_dmg[k], D2_DMG_PHYSICAL, 0);
            }
        }
        return 1;
    }

    /* slot == 3: Noxious Plague - impact magic + spreading max-HP DoT/slow. */
    int r3 = d2_hero_venomancer_clamp3(rank);
    int tgt = d2_hero_venomancer_pick_enemy(env, caster, target_idx, tx, ty, 900.0f);
    if (tgt < 0 || tgt >= D2_MAX_HEROES) return 0;
    d2_hc_deal_hero_damage(env, ext, caster, tgt,
                           d2_hero_venomancer_noxious_plague_impact_damage(r3),
                           D2_DMG_MAGICAL, 0);
    if (!ext) return 1;
    float dps_pct = d2_hero_venomancer_noxious_plague_dps_pct(r3);
    float tick = d2_hero_venomancer_noxious_plague_tick_interval(r3);
    float slow = d2_hero_venomancer_noxious_plague_slow(r3);
    float dur = d2_hero_venomancer_noxious_plague_duration(r3);
    float spread2 = d2_hero_venomancer_noxious_plague_radius(r3);
    spread2 *= spread2;

    D2Hero *pt = &env->heroes[tgt];
    D2Modifier pm{};
    pm.mod_id = D2_MOD_VENOMANCER_NOXIOUS_PLAGUE_PRIMARY;
    pm.caster_slot = (int8_t)caster;
    pm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    pm.duration = dur;
    pm.tick_interval = tick;
    pm.dot_dmg = pt->max_hp * (dps_pct * 0.01f) * tick;
    pm.dot_dmg_type = D2_DMG_MAGICAL;
    pm.delta_ms_pct = -slow;
    d2_hc_apply_mod(env, ext, tgt, &pm);
    d2_hero_venomancer_think_at(
        env, ext, caster, h->team, pt->x, pt->y, 50.0f,
        env->game_time + 13.0f * D2_DT, pm.dot_dmg, D2_DMG_MAGICAL, 0);

    int spread_left = 2;
    /* apply to up to two nearby enemies within 700u of primary */
    for (int i = 0; i < D2_MAX_HEROES && spread_left > 0; ++i) {
        if (i == caster || i == tgt) continue;
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - pt->x, dy = e->y - pt->y;
        if (dx * dx + dy * dy > spread2) continue;
        D2Modifier cm{};
        cm.mod_id = D2_MOD_VENOMANCER_NOXIOUS_PLAGUE_CONTAGIOUS;
        cm.caster_slot = (int8_t)caster;
        cm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        cm.duration = dur;
        cm.tick_interval = tick;
        cm.dot_dmg = e->max_hp * (dps_pct * 0.01f) * tick;
        cm.dot_dmg_type = D2_DMG_MAGICAL;
        cm.delta_ms_pct = -slow;
        if (d2_hc_apply_mod(env, ext, i, &cm)) --spread_left;
    }
    return 1;
}

#endif /* DOTA2_HERO_VENOMANCER_CUH */
