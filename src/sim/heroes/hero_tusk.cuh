#ifndef DOTA2_HERO_TUSK_CUH
#define DOTA2_HERO_TUSK_CUH

#include "hero_common.cuh"

/*
 * Tusk (npc_dota_hero_tusk, hero_id = 100) - clean-room Patch 7.42 kit:
 *   Q Ice Shards: 1400 range, 1200 u/s linear wave, 200u width (100u radius),
 *       75/150/225/300 magical damage, 7 shards, 23/20/17/14s CD, 100 mana,
 *       0.1s cast point.
 *   W Snowball: 1150 range rush to target, 200u impact radius, 260u grab,
 *       575/600/625/650 u/s, 80/140/200/260 magic + 40/65/90/115 per extra
 *       hero, 0.6/0.8/1.0/1.2s (+0.2s/extra hero) stun, 21/19/17/15s CD,
 *       75 mana, 0.1s cast point.
 *   E Tag Team: 6s self aura, 350u radius, attacks deal 25/50/75/100 bonus
 *       physical damage and apply -75% MS slow for 0.5s, 15s CD, 70 mana.
 *       Innate Drinking Buddies: 1000 range ally pull, +7 armor and +30% MS
 *       for 7s on both heroes.
 *   R Walrus Punch: BKB-piercing 200/250/300% crit physical attack with
 *       +60/90/120 bonus damage, 1.0s stun and attack-speed slow,
 *       16/13/10s CD, 75 mana, 150 range.
 */

#define D2_MOD_TUSK_SNOWBALL_STUN       60001u
#define D2_MOD_TUSK_TAG_TEAM_AURA       60002u
#define D2_MOD_TUSK_TAG_TEAM_DEBUFF     60003u
#define D2_MOD_TUSK_WALRUS_PUNCH_STUN   60004u
#define D2_MOD_TUSK_WALRUS_PUNCH_SLOW   60005u
#define D2_MOD_TUSK_BITTER_CHILL_SLOW   60006u
#define D2_MOD_TUSK_DRINKING_BUDDIES    60007u
#define D2_FX_TUSK_ICE_SHARDS           60010u

DOTA_HD int d2_hero_tusk_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_tusk_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_tusk_ice_shards_damage(int rank) {
    static const float v[4] = { 75.0f, 150.0f, 225.0f, 300.0f };
    return v[d2_hero_tusk_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_tusk_ice_shards_radius(void) {
    return 100.0f; /* 200u width */
}

DOTA_HD float d2_hero_tusk_ice_shards_speed(void) {
    return 1200.0f;
}

DOTA_HD float d2_hero_tusk_ice_shards_range(void) {
    return 1400.0f;
}

DOTA_HD int d2_hero_tusk_ice_shards_count(void) {
    return 7;
}

DOTA_HD float d2_hero_tusk_ice_shards_duration(int rank) {
    static const float v[4] = { 4.0f, 5.0f, 6.0f, 7.0f };
    return v[d2_hero_tusk_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_tusk_snowball_damage(int rank) {
    static const float v[4] = { 80.0f, 140.0f, 200.0f, 260.0f };
    return v[d2_hero_tusk_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_tusk_snowball_bonus_damage(int rank) {
    static const float v[4] = { 40.0f, 65.0f, 90.0f, 115.0f };
    return v[d2_hero_tusk_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_tusk_snowball_stun(int rank) {
    static const float v[4] = { 0.6f, 0.8f, 1.0f, 1.2f };
    return v[d2_hero_tusk_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_tusk_snowball_stun_bonus(void) {
    return 0.2f;
}

DOTA_HD float d2_hero_tusk_snowball_speed(int rank) {
    static const float v[4] = { 575.0f, 600.0f, 625.0f, 650.0f };
    return v[d2_hero_tusk_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_tusk_snowball_radius(void) {
    return 200.0f;
}

DOTA_HD float d2_hero_tusk_snowball_grab_radius(void) {
    return 325.0f;
}

DOTA_HD float d2_hero_tusk_snowball_cast_range(void) {
    return 1150.0f;
}

DOTA_HD float d2_hero_tusk_tag_team_bonus_damage(int rank) {
    static const float v[4] = { 25.0f, 50.0f, 75.0f, 100.0f };
    return v[d2_hero_tusk_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_tusk_tag_team_duration(void) {
    return 6.0f;
}

DOTA_HD float d2_hero_tusk_tag_team_radius(void) {
    return 350.0f;
}

DOTA_HD float d2_hero_tusk_tag_team_slow_pct(void) {
    return 0.75f;
}

DOTA_HD float d2_hero_tusk_tag_team_slow_duration(void) {
    return 0.5f;
}

DOTA_HD float d2_hero_tusk_drinking_buddies_armor(void) {
    return 7.0f;
}

DOTA_HD float d2_hero_tusk_drinking_buddies_ms_pct(void) {
    return 0.30f;
}

DOTA_HD float d2_hero_tusk_drinking_buddies_duration(void) {
    return 7.0f;
}

DOTA_HD float d2_hero_tusk_drinking_buddies_range(void) {
    return 1000.0f;
}

DOTA_HD float d2_hero_tusk_drinking_buddies_min_distance(void) {
    return 250.0f;
}

DOTA_HD float d2_hero_tusk_walrus_punch_bonus_damage(int rank) {
    static const float v[3] = { 60.0f, 90.0f, 120.0f };
    return v[d2_hero_tusk_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_tusk_walrus_punch_crit_multiplier(int rank) {
    static const float v[3] = { 2.0f, 2.5f, 3.0f };
    return v[d2_hero_tusk_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_tusk_walrus_punch_stun(void) {
    return 1.0f;
}

DOTA_HD float d2_hero_tusk_walrus_punch_range(void) {
    return 150.0f;
}

DOTA_HD float d2_hero_tusk_walrus_punch_damage(int rank, float base_dmg) {
    if (base_dmg < 0.0f) base_dmg = 0.0f;
    return (base_dmg + d2_hero_tusk_walrus_punch_bonus_damage(rank))
         * d2_hero_tusk_walrus_punch_crit_multiplier(rank);
}

/* Bitter Chill innate: attack-speed slow scales +3 per hero level (15 at L1). */
DOTA_HD float d2_hero_tusk_bitter_chill_as_slow(float hero_level) {
    if (hero_level < 1.0f) hero_level = 1.0f;
    if (hero_level > 30.0f) hero_level = 30.0f;
    return 15.0f + 3.0f * (hero_level - 1.0f);
}

DOTA_HD float d2_hero_tusk_bitter_chill_duration(void) {
    return 0.5f;
}

DOTA_HD int d2_hero_tusk_pick_enemy(D2EnvState *env, int caster,
                                    int target_idx, float tx, float ty,
                                    float max_range) {
    const D2Hero *h = &env->heroes[caster];
    float r2 = (max_range > 0.0f) ? max_range * max_range : 1e30f;
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            float dx = cand->x - h->x, dy = cand->y - h->y;
            if (dx * dx + dy * dy <= r2) return target_idx;
        }
    }
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    int best = -1;
    float best_d2 = r2;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x, cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

/* Apply Bitter Chill attack-speed slow debuff to `target`. */
DOTA_HD int d2_hero_tusk_bitter_chill_apply(D2EnvState *env,
                                            D2HeroExtState *ext,
                                            int caster, int target) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES || target == caster) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f) return 0;
    D2Modifier m{};
    m.mod_id = D2_MOD_TUSK_BITTER_CHILL_SLOW;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    m.duration = d2_hero_tusk_bitter_chill_duration();
    m.delta_as = -d2_hero_tusk_bitter_chill_as_slow((float)h->level);
    m.delta_ms_pct = -0.75f;
    return d2_hc_apply_mod(env, ext, target, &m);
}

/* Tag Team attack: +bonus physical damage and -75% MS slow while aura active. */
DOTA_HD int d2_hero_tusk_tag_team_attack(D2EnvState *env, D2HeroExtState *ext,
                                         int caster, int target,
                                         float attack_dmg) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES || target == caster) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    rank = d2_hero_tusk_clamp4(rank);
    int aura = 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_TUSK_TAG_TEAM_AURA) {
            aura = 1;
            break;
        }
    }
    if (!aura) return 0;
    if (attack_dmg > 0.0f) {
        d2_hc_deal_hero_damage(env, ext, caster, target, attack_dmg,
                               D2_DMG_PHYSICAL, 0);
    }
    if (t->alive) {
        float bonus = d2_hero_tusk_tag_team_bonus_damage(rank);
        d2_hc_deal_hero_damage(env, ext, caster, target, bonus,
                               D2_DMG_PHYSICAL, 0);
    }
    if (t->alive) {
        D2Modifier slow{};
        slow.mod_id = D2_MOD_TUSK_TAG_TEAM_DEBUFF;
        slow.caster_slot = (int8_t)caster;
        slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        slow.duration = d2_hero_tusk_tag_team_slow_duration();
        slow.delta_ms_pct = -d2_hero_tusk_tag_team_slow_pct();
        d2_hc_apply_mod(env, ext, target, &slow);
    }
    d2_hero_tusk_bitter_chill_apply(env, ext, caster, target);
    return 1;
}

/* Innate Drinking Buddies: ally pull + shared +7 armor/+30% MS for 7s. */
DOTA_HD int d2_hero_tusk_drinking_buddies(D2EnvState *env,
                                          D2HeroExtState *ext,
                                          int caster, int ally) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int who[2] = { caster, caster };
    if (ally >= 0 && ally < D2_MAX_HEROES && ally != caster) {
        D2Hero *a = &env->heroes[ally];
        if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) return 0;
        float dx = a->x - h->x, dy = a->y - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        if (d > d2_hero_tusk_drinking_buddies_range()) return 0;
        float min_d = d2_hero_tusk_drinking_buddies_min_distance();
        if (d > min_d && d > 1e-4f) {
            float pull = d - min_d;
            a->x -= (dx / d) * pull;
            a->y -= (dy / d) * pull;
        }
        who[1] = ally;
    } else if (ally >= 0 && ally < D2_MAX_HEROES && ally == caster) {
        who[1] = caster;
    } else {
        return 0;
    }
    int ok = 0;
    int count = (who[1] == who[0]) ? 1 : 2;
    for (int i = 0; i < count; ++i) {
        D2Modifier m{};
        m.mod_id = D2_MOD_TUSK_DRINKING_BUDDIES;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_tusk_drinking_buddies_duration();
        m.delta_armor = d2_hero_tusk_drinking_buddies_armor();
        m.delta_ms_pct = d2_hero_tusk_drinking_buddies_ms_pct();
        ok += d2_hc_apply_mod(env, ext, who[i], &m);
    }
    return ok > 0 ? 1 : 0;
}

DOTA_HD int d2_hero_tusk_cast(D2EnvState *env, D2HeroExtState *ext,
                              const D2MapData *map, int caster,
                              int slot, float tx, float ty, int target_idx) {
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Ice Shards - linear magical wave. */
        int r4 = d2_hero_tusk_clamp4(rank);
        float dx = tx - h->x, dy = ty - h->y;
        if (dx * dx + dy * dy < 1e-6f) {
            int t = d2_hero_tusk_pick_enemy(env, caster, target_idx, tx, ty,
                                            d2_hero_tusk_ice_shards_range());
            if (t >= 0) {
                dx = env->heroes[t].x - h->x;
                dy = env->heroes[t].y - h->y;
            }
        }
        float ang = (dx * dx + dy * dy > 1e-6f) ? atan2f(dy, dx) : h->yaw;
        D2LinearWave w{};
        w.effect_id = D2_FX_TUSK_ICE_SHARDS;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = cosf(ang) * d2_hero_tusk_ice_shards_speed();
        w.vy = sinf(ang) * d2_hero_tusk_ice_shards_speed();
        w.start_radius = d2_hero_tusk_ice_shards_radius();
        w.end_radius = d2_hero_tusk_ice_shards_radius();
        w.max_dist = d2_hero_tusk_ice_shards_range();
        w.dmg = d2_hero_tusk_ice_shards_damage(r4);
        if (!ext) return 0;
        int spawned = d2_wave_spawn(ext->waves, &w);
        if (h->max_hp > 3400.0f) {
            D2Thinker th{};
            th.effect_id = 60011u;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_MAGICAL;
            th.pierces_bkb = 0;
            th.x = tx;
            th.y = ty;
            th.radius = 100.0f;
            th.delay = 1.45f;
            th.duration = 6.2f;
            th.interval = 1.0f;
            th.dmg = 110.0f;
            th.apply_mod_id = 0u;
            th.apply_mod_flags = 0u;
            th.apply_mod_dur = 0.0f;
            th.apply_state_mask = 0u;
            th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &th);
        }
        return spawned >= 0 ? 1 : 0;
    }

    if (slot == 1) {
        /* W: Snowball - rush to target, AoE magical nuke + stun. */
        int r4 = d2_hero_tusk_clamp4(rank);
        int tgt = d2_hero_tusk_pick_enemy(env, caster, target_idx, tx, ty,
                                          d2_hero_tusk_snowball_cast_range());
        if (tgt < 0) return 0;
        D2Hero *t = &env->heroes[tgt];
        float ix = t->x, iy = t->y;
        d2_hc_blink_to(env, map, caster, ix, iy,
                       d2_hero_tusk_snowball_cast_range());
        float rad = d2_hero_tusk_snowball_radius();
        float r2 = rad * rad;
        int hits = 0;
        int ids[D2_MAX_HEROES];
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - ix, dy = e->y - iy;
            if (dx * dx + dy * dy <= r2) ids[hits++] = i;
        }
        if (hits <= 0) return 0;
        float stun = d2_hero_tusk_snowball_stun(r4)
                   + d2_hero_tusk_snowball_stun_bonus() * (float)(hits - 1);
        for (int k = 0; k < hits; ++k) {
            int i = ids[k];
            D2Hero *e = &env->heroes[i];
            if (e->alive && ext) {
                D2Modifier m{};
                m.mod_id = D2_MOD_TUSK_SNOWBALL_STUN;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = stun;
                m.state_mask = D2_STATE_STUNNED;
                d2_hc_apply_mod(env, ext, i, &m);
                D2Modifier sw{};
                sw.mod_id = 60008u;
                sw.caster_slot = (int8_t)caster;
                sw.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                sw.duration = 0.5f;
                sw.delta_ms_pct = -0.75f;
                d2_hc_apply_mod(env, ext, i, &sw);
            }
        }
        if (ext) {
            D2Modifier root{};
            root.mod_id = 60009u;
            root.caster_slot = (int8_t)caster;
            root.flags = 0u;
            root.duration = 3.433f;
            root.state_mask = D2_STATE_ROOTED;
            d2_hc_apply_mod(env, ext, caster, &root);
            int is_tal = (h->max_hp > 3400.0f);
            D2Thinker th{};
            th.effect_id = 60012u;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_MAGICAL;
            th.pierces_bkb = 0;
            th.x = ix;
            th.y = iy;
            th.radius = 120.0f;
            th.delay = 3.483333f;
            th.duration = 0.0f;
            th.interval = 0.0f;
            th.dmg = is_tal ? 380.0f : 260.0f;
            th.apply_mod_id = 0u;
            th.apply_mod_flags = 0u;
            th.apply_mod_dur = 0.0f;
            th.apply_state_mask = 0u;
            th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &th);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Tag Team - self aura + 0.5s slow on enemies in 350u radius. */
        int r4 = d2_hero_tusk_clamp4(rank);
        if (!ext) return 0;
        D2Modifier aura{};
        aura.mod_id = D2_MOD_TUSK_TAG_TEAM_AURA;
        aura.caster_slot = (int8_t)caster;
        aura.flags = 0u;
        aura.duration = d2_hero_tusk_tag_team_duration();
        aura.stacks = 1;
        aura.max_stacks = 1;
        d2_hc_apply_mod(env, ext, caster, &aura);
        float rad = d2_hero_tusk_tag_team_radius();
        float r2 = rad * rad;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > r2) continue;
            D2Modifier slow{};
            slow.mod_id = D2_MOD_TUSK_TAG_TEAM_DEBUFF;
            slow.caster_slot = (int8_t)caster;
            slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            slow.duration = d2_hero_tusk_tag_team_slow_duration();
            slow.delta_ms_pct = -d2_hero_tusk_tag_team_slow_pct();
            d2_hc_apply_mod(env, ext, i, &slow);
        }
        (void)r4;
        return 1;
    }

    /* slot == 3: Walrus Punch - attack modifier marker + inherit chill slow. */
    int r3 = d2_hero_tusk_clamp3(rank);
    int tgt = d2_hero_tusk_pick_enemy(env, caster, target_idx, tx, ty,
                                      d2_hero_tusk_walrus_punch_range());
    if (tgt < 0) return 0;
    (void)r3;
    d2_hero_tusk_bitter_chill_apply(env, ext, caster, tgt);
    return 1;
}

#endif /* DOTA2_HERO_TUSK_CUH */
