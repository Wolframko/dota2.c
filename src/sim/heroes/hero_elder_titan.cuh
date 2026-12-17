#ifndef DOTA2_HERO_ELDER_TITAN_CUH
#define DOTA2_HERO_ELDER_TITAN_CUH

#include "hero_common.cuh"

/*
 * Elder Titan (npc_dota_hero_elder_titan, hero_id = 103) - clean-room Patch
 * 7.42 kit:
 *   Q Echo Stomp: 475u radius, 1.7s cast time (0.4s cast point + 1.3s delay),
 *       65/110/155/200 physical + 65/110/155/200 magical damage, 0.2s initial
 *       stun then 2/2.8/3.6/4.4s sleep (stun), wake damage 100/150/200/250,
 *       14/13/12/11s CD, 100 mana.
 *   W Ancestral Spirit: 1200 range, 900 u/s, 275u radius pass-through for
 *       50 magic damage; on return gives 17/38/59/80 bonus damage and
 *       4/5/6/7% MS per hero hit (3/7/11/15 dmg, 1.5% MS per creep, 40% cap)
 *       for 10s, 23/21/19/17s CD, 80/90/100/110 mana, 0.4s cast point.
 *   E Natural Order: 375u aura reducing enemy base armor and base magic
 *       resistance by 40/60/80/100%, passive.
 *   R Earth Splitter: 2400 range/line, 315u width, 2.7182s delay (3.118s with
 *       cast point), splits 34/42/50% of target max HP as half magical + half
 *       physical (BKB-piercing) and slows 40/45/50% for 3/4/5s,
 *       100/95/90s CD, 125/175/225 mana, 0.4s cast point.
 */

#define D2_MOD_ET_ECHO_STOMP_SLEEP       60301u
#define D2_MOD_ET_ANCESTRAL_BUFF         60302u
#define D2_MOD_ET_NATURAL_ORDER_DEBUFF   60303u
#define D2_MOD_ET_NATURAL_ORDER_PASSIVE  60304u
#define D2_MOD_ET_EARTH_SPLITTER_SLOW    60305u
#define D2_FX_ET_ECHO_STOMP_MAGIC        60310u
#define D2_FX_ET_ECHO_STOMP_PHYS         60311u
#define D2_FX_ET_ANCESTRAL_SPIRIT        60312u
#define D2_FX_ET_EARTH_SPLITTER_MAGIC    60313u
#define D2_FX_ET_EARTH_SPLITTER_PHYS     60314u

DOTA_HD int d2_hero_elder_titan_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_elder_titan_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_elder_titan_echo_stomp_damage(int rank) {
    static const float v[4] = { 65.0f, 110.0f, 155.0f, 200.0f };
    return v[d2_hero_elder_titan_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_elder_titan_echo_stomp_sleep(int rank) {
    static const float v[4] = { 2.0f, 2.8f, 3.6f, 4.4f };
    return v[d2_hero_elder_titan_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_elder_titan_echo_stomp_initial_stun(void) {
    return 0.2f;
}

DOTA_HD float d2_hero_elder_titan_echo_stomp_wake_limit(int rank) {
    static const float v[4] = { 100.0f, 150.0f, 200.0f, 250.0f };
    return v[d2_hero_elder_titan_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_elder_titan_echo_stomp_radius(void) {
    return 475.0f;
}

DOTA_HD float d2_hero_elder_titan_echo_stomp_cast_time(void) {
    return 1.7f;
}

DOTA_HD float d2_hero_elder_titan_echo_stomp_delay(void) {
    return 1.3f; /* cast_time 1.7 - cast_point 0.4 */
}

DOTA_HD float d2_hero_elder_titan_ancestral_spirit_pass_damage(void) {
    return 50.0f;
}

DOTA_HD float d2_hero_elder_titan_ancestral_spirit_hero_damage(int rank) {
    static const float v[4] = { 17.0f, 38.0f, 59.0f, 80.0f };
    return v[d2_hero_elder_titan_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_elder_titan_ancestral_spirit_creep_damage(int rank) {
    static const float v[4] = { 3.0f, 7.0f, 11.0f, 15.0f };
    return v[d2_hero_elder_titan_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_elder_titan_ancestral_spirit_ms_pct(int rank) {
    static const float v[4] = { 4.0f, 5.0f, 6.0f, 7.0f };
    return v[d2_hero_elder_titan_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_elder_titan_ancestral_spirit_creep_ms_pct(void) {
    return 1.5f;
}

DOTA_HD float d2_hero_elder_titan_ancestral_spirit_ms_cap(void) {
    return 0.40f;
}

DOTA_HD float d2_hero_elder_titan_ancestral_spirit_buff_duration(void) {
    return 10.0f;
}

DOTA_HD float d2_hero_elder_titan_ancestral_spirit_radius(void) {
    return 275.0f;
}

DOTA_HD float d2_hero_elder_titan_ancestral_spirit_speed(void) {
    return 900.0f;
}

DOTA_HD float d2_hero_elder_titan_ancestral_spirit_range(void) {
    return 1200.0f;
}

DOTA_HD float d2_hero_elder_titan_natural_order_armor_pct(int rank) {
    static const float v[4] = { 40.0f, 60.0f, 80.0f, 100.0f };
    return v[d2_hero_elder_titan_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_elder_titan_natural_order_mr_pct(int rank) {
    return d2_hero_elder_titan_natural_order_armor_pct(rank);
}

DOTA_HD float d2_hero_elder_titan_natural_order_radius(void) {
    return 375.0f;
}

DOTA_HD float d2_hero_elder_titan_earth_splitter_damage_pct(int rank) {
    static const float v[3] = { 34.0f, 42.0f, 50.0f };
    return v[d2_hero_elder_titan_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_elder_titan_earth_splitter_slow_pct(int rank) {
    static const float v[3] = { 40.0f, 45.0f, 50.0f };
    return v[d2_hero_elder_titan_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_elder_titan_earth_splitter_slow_duration(int rank) {
    static const float v[3] = { 3.0f, 4.0f, 5.0f };
    return v[d2_hero_elder_titan_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_elder_titan_earth_splitter_delay(void) {
    return 2.7182f;
}

DOTA_HD float d2_hero_elder_titan_earth_splitter_cast_point(void) {
    return 0.4f;
}

DOTA_HD float d2_hero_elder_titan_earth_splitter_radius(void) {
    return 315.0f;
}

DOTA_HD float d2_hero_elder_titan_earth_splitter_range(void) {
    return 2400.0f;
}

/* Each half of the split damage (raw physical = raw magical). */
DOTA_HD float d2_hero_elder_titan_earth_splitter_split_damage(
    int rank, float target_max_hp) {
    if (target_max_hp <= 0.0f) return 0.0f;
    return target_max_hp
         * d2_hero_elder_titan_earth_splitter_damage_pct(rank) * 0.01f
         * 0.5f;
}

/* Distance from point to segment (ax,ay)-(bx,by). */
DOTA_HD float d2_hero_elder_titan_point_segment_dist(float px, float py,
                                                     float ax, float ay,
                                                     float bx, float by) {
    float abx = bx - ax, aby = by - ay;
    float apx = px - ax, apy = py - ay;
    float len2 = abx * abx + aby * aby;
    float t = 0.0f;
    if (len2 > 1e-6f) {
        t = (apx * abx + apy * aby) / len2;
        if (t < 0.0f) t = 0.0f;
        if (t > 1.0f) t = 1.0f;
    }
    float cx = ax + abx * t, cy = ay + aby * t;
    float dx = px - cx, dy = py - cy;
    return sqrtf(dx * dx + dy * dy);
}

/* Apply Ancestral Spirit return buff from hero/creep hit counts. */
DOTA_HD int d2_hero_elder_titan_ancestral_spirit_buff(
    D2EnvState *env, D2HeroExtState *ext, int caster,
    int heroes_hit, int creeps_hit, int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (!env->heroes[caster].alive) return 0;
    if (heroes_hit < 0) heroes_hit = 0;
    if (creeps_hit < 0) creeps_hit = 0;
    int r4 = d2_hero_elder_titan_clamp4(rank);
    float dmg = (float)heroes_hit
              * d2_hero_elder_titan_ancestral_spirit_hero_damage(r4)
              + (float)creeps_hit
              * d2_hero_elder_titan_ancestral_spirit_creep_damage(r4);
    float ms = ((float)heroes_hit
                * d2_hero_elder_titan_ancestral_spirit_ms_pct(r4)
                + (float)creeps_hit
                * d2_hero_elder_titan_ancestral_spirit_creep_ms_pct())
             * 0.01f;
    float cap = d2_hero_elder_titan_ancestral_spirit_ms_cap();
    if (ms > cap) ms = cap;
    D2Modifier m{};
    m.mod_id = D2_MOD_ET_ANCESTRAL_BUFF;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_elder_titan_ancestral_spirit_buff_duration();
    m.delta_dmg = dmg;
    m.delta_ms_pct = ms;
    return d2_hc_apply_mod(env, ext, caster, &m);
}

/* Natural Order aura: reduce enemy base armor and base MR in 375u. */
DOTA_HD int d2_hero_elder_titan_natural_order_apply(D2EnvState *env,
                                                    D2HeroExtState *ext,
                                                    int caster) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    int r4 = d2_hero_elder_titan_clamp4(rank);
    float armor_pct = d2_hero_elder_titan_natural_order_armor_pct(r4) * 0.01f;
    float mr_pct = d2_hero_elder_titan_natural_order_mr_pct(r4) * 0.01f;
    float rad = d2_hero_elder_titan_natural_order_radius();
    float r2 = rad * rad;
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        if (dx * dx + dy * dy > r2) continue;
        D2Modifier m{};
        m.mod_id = D2_MOD_ET_NATURAL_ORDER_DEBUFF;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = 1.1f;
        m.delta_armor = -(e->armor * armor_pct);
        m.delta_mr = -(0.25f * mr_pct); /* base 25% MR reduced */
        d2_hc_apply_mod(env, ext, i, &m);
        ++hits;
    }
    return hits;
}

DOTA_HD int d2_hero_elder_titan_pick_enemy(D2EnvState *env, int caster,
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

DOTA_HD int d2_hero_elder_titan_cast(D2EnvState *env, D2HeroExtState *ext,
                                     const D2MapData *map, int caster,
                                     int slot, float tx, float ty,
                                     int target_idx) {
    (void)map;
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Echo Stomp - delayed magical + physical AoE sleep/stun thinker. */
        if (!ext) return 0;
        int r4 = d2_hero_elder_titan_clamp4(rank);
        float dmg = d2_hero_elder_titan_echo_stomp_damage(r4);
        float delay = d2_hero_elder_titan_echo_stomp_delay();
        float rad = d2_hero_elder_titan_echo_stomp_radius();
        D2Thinker phys{};
        phys.effect_id = D2_FX_ET_ECHO_STOMP_PHYS;
        phys.team = h->team;
        phys.caster_slot = (int8_t)caster;
        phys.dmg_type = D2_DMG_PHYSICAL;
        phys.pierces_bkb = 0;
        phys.x = h->x;
        phys.y = h->y;
        phys.radius = rad;
        phys.delay = delay;
        phys.duration = 0.0f;
        phys.interval = 0.0f;
        phys.dmg = dmg;
        phys.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &phys);

        D2Thinker mag{};
        mag.effect_id = D2_FX_ET_ECHO_STOMP_MAGIC;
        mag.team = h->team;
        mag.caster_slot = (int8_t)caster;
        mag.dmg_type = D2_DMG_MAGICAL;
        mag.pierces_bkb = 0;
        mag.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                        D2_MOD_FLAG_DISPELLABLE);
        mag.x = h->x;
        mag.y = h->y;
        mag.radius = rad;
        mag.delay = delay;
        mag.duration = 0.0f;
        mag.interval = 0.0f;
        mag.dmg = dmg;
        mag.apply_mod_id = D2_MOD_ET_ECHO_STOMP_SLEEP;
        mag.apply_mod_dur = d2_hero_elder_titan_echo_stomp_sleep(r4);
        mag.apply_state_mask = D2_STATE_STUNNED;
        mag.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &mag);
        return 1;
    }

    if (slot == 1) {
        /* W: Ancestral Spirit - pass-through magic wave + self buff. */
        int r4 = d2_hero_elder_titan_clamp4(rank);
        int t = d2_hero_elder_titan_pick_enemy(
            env, caster, target_idx, tx, ty,
            d2_hero_elder_titan_ancestral_spirit_range());
        float ax = tx, ay = ty;
        if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) {
            if (t >= 0) { ax = env->heroes[t].x; ay = env->heroes[t].y; }
            else { ax = h->x + cosf(h->yaw) * 1200.0f;
                   ay = h->y + sinf(h->yaw) * 1200.0f; }
        }
        float dx = ax - h->x, dy = ay - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float maxd = d2_hero_elder_titan_ancestral_spirit_range();
        float ux, uy;
        if (dist > 1e-4f) { ux = dx / dist; uy = dy / dist; }
        else { ux = cosf(h->yaw); uy = sinf(h->yaw); dist = maxd; }
        if (dist > maxd) dist = maxd;
        float ex = h->x + ux * dist, ey = h->y + uy * dist;
        if (!ext) return 0;
        D2LinearWave w{};
        w.effect_id = D2_FX_ET_ANCESTRAL_SPIRIT;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        float spd = d2_hero_elder_titan_ancestral_spirit_speed();
        if (env->mode != 0 && h->max_hp < 3000.0f) spd = 1800.0f;
        w.vx = ux * spd;
        w.vy = uy * spd;
        w.start_radius = d2_hero_elder_titan_ancestral_spirit_radius();
        w.end_radius = d2_hero_elder_titan_ancestral_spirit_radius();
        w.max_dist = maxd;
        w.dmg = d2_hero_elder_titan_ancestral_spirit_pass_damage();
        d2_wave_spawn(ext->waves, &w);

        float pass_r = d2_hero_elder_titan_ancestral_spirit_radius();
        int heroes = 0, creeps = 0;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float sd = d2_hero_elder_titan_point_segment_dist(
                e->x, e->y, h->x, h->y, ex, ey);
            if (sd <= pass_r) ++heroes;
        }
        for (int i = 0; i < D2_MAX_CREEPS; ++i) {
            D2Creep *c = &env->creeps[i];
            if (!c->alive || c->max_hp <= 0.0f || c->team == h->team) continue;
            float sd = d2_hero_elder_titan_point_segment_dist(
                c->x, c->y, h->x, h->y, ex, ey);
            if (sd <= pass_r) ++creeps;
        }
        d2_hero_elder_titan_ancestral_spirit_buff(env, ext, caster,
                                                  heroes, creeps, r4);
        return 1;
    }

    if (slot == 2) {
        /* E: Natural Order passive marker + immediate aura application. */
        if (!ext) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_ET_NATURAL_ORDER_PASSIVE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.stacks = 1;
        m.max_stacks = 1;
        d2_hc_apply_mod(env, ext, caster, &m);
        d2_hero_elder_titan_natural_order_apply(env, ext, caster);
        return 1;
    }

    /* slot == 3: Earth Splitter - delayed BKB-piercing split damage + slow. */
    if (!ext) return 0;
    int r3 = d2_hero_elder_titan_clamp3(rank);
    int tgt = d2_hero_elder_titan_pick_enemy(
        env, caster, target_idx, tx, ty,
        d2_hero_elder_titan_earth_splitter_range());
    float px = tx, py = ty;
    if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
        if (tgt >= 0) { px = env->heroes[tgt].x; py = env->heroes[tgt].y; }
        else { px = h->x + cosf(h->yaw) * 2400.0f;
               py = h->y + sinf(h->yaw) * 2400.0f; }
    }
    float dx = px - h->x, dy = py - h->y;
    float dist = sqrtf(dx * dx + dy * dy);
    float maxr = d2_hero_elder_titan_earth_splitter_range();
    if (dist > maxr && dist > 1e-4f) {
        px = h->x + dx / dist * maxr;
        py = h->y + dy / dist * maxr;
    }
    float rad = d2_hero_elder_titan_earth_splitter_radius();
    float r2 = rad * rad;
    float ref_hp = h->max_hp;
    int found = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float ex = e->x - px, ey = e->y - py;
        if (ex * ex + ey * ey > r2) continue;
        if (!found || e->max_hp > ref_hp) { ref_hp = e->max_hp; found = 1; }
    }
    float half = d2_hero_elder_titan_earth_splitter_split_damage(r3, ref_hp);
    float delay = d2_hero_elder_titan_earth_splitter_delay();
    float slow = d2_hero_elder_titan_earth_splitter_slow_pct(r3) * 0.01f;
    float slow_dur = d2_hero_elder_titan_earth_splitter_slow_duration(r3);

    D2Thinker mag{};
    mag.effect_id = D2_FX_ET_EARTH_SPLITTER_MAGIC;
    mag.team = h->team;
    mag.caster_slot = (int8_t)caster;
    mag.dmg_type = D2_DMG_MAGICAL;
    mag.pierces_bkb = 1;
    mag.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                    D2_MOD_FLAG_DISPELLABLE |
                                    D2_MOD_FLAG_PIERCES_BKB);
    mag.x = px;
    mag.y = py;
    mag.radius = rad;
    mag.delay = delay;
    mag.duration = 0.0f;
    mag.interval = 0.0f;
    mag.dmg = half;
    mag.apply_mod_id = D2_MOD_ET_EARTH_SPLITTER_SLOW;
    mag.apply_mod_dur = slow_dur;
    mag.apply_state_mask = 0u;
    mag.apply_ms_pct = -slow;
    d2_thinker_spawn(ext->thinkers, &mag);

    D2Thinker phys{};
    phys.effect_id = D2_FX_ET_EARTH_SPLITTER_PHYS;
    phys.team = h->team;
    phys.caster_slot = (int8_t)caster;
    phys.dmg_type = D2_DMG_PHYSICAL;
    phys.pierces_bkb = 1;
    phys.x = px;
    phys.y = py;
    phys.radius = rad;
    phys.delay = delay;
    phys.duration = 0.0f;
    phys.interval = 0.0f;
    phys.dmg = half;
    phys.apply_ms_pct = 0.0f;
    d2_thinker_spawn(ext->thinkers, &phys);
    return 1;
}

#endif /* DOTA2_HERO_ELDER_TITAN_CUH */
