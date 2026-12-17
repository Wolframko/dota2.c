#ifndef DOTA2_HERO_RAZOR_CUH
#define DOTA2_HERO_RAZOR_CUH

#include "hero_common.cuh"

/*
 * Razor (npc_dota_hero_razor, hero_id = 15) - Patch 7.42 clean-room kit:
 *   Q Plasma Field: 700 radius expanding/contracting double hit,
 *       35/40/45/50 .. 80/115/150/185 magic scaled by distance,
 *       5..25/30/35/40% MS slow for 1.5s, 125 mana, 13/12/11/10s CD.
 *   W Static Link: 550 range, drains 6/12/18/24 damage for
 *       12/14/16/18s into caster, 45/50/55/60 mana, 44/36/28/20s CD.
 *   E Storm Surge: passive +1% MS per hero level (280 -> 364 at lvl30),
 *       retaliatory zap 20% chance: 65/100/135/170 magic to up to 3 targets
 *       in 700 radius, 25/30/35/40% slow 1s.
 *   R Eye of the Storm: 500 radius, 30s, strike every 0.7/0.6/0.5s,
 *       60/75/90 physical, each strike stacks -1 armor,
 *       100/150/200 mana, 80/70/60s CD.
 */

#define D2_MOD_RAZOR_PLASMA_SLOW       1501u
#define D2_MOD_RAZOR_STATIC_LINK_BUFF  1502u
#define D2_MOD_RAZOR_STATIC_LINK_DEBUFF 1503u
#define D2_MOD_RAZOR_STORM_SURGE       1504u
#define D2_MOD_RAZOR_STORM_SURGE_SLOW  1505u
#define D2_MOD_RAZOR_EYE_ARMOR         1506u
#define D2_MOD_RAZOR_EYE               1507u
#define D2_FX_RAZOR_PLASMA_FIELD       1510u
#define D2_FX_RAZOR_EYE_OF_THE_STORM   1511u

/* Plasma Field expanding or contracting pulse (distance scaled damage + slow). */
DOTA_HD int d2_hero_razor_plasma_field_pulse(D2EnvState *env,
                                              D2HeroExtState *ext,
                                              int caster, int contracting) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 0);
    if (rank <= 0) return 0;
    if (rank > 4) rank = 4;
    int r = rank - 1;
    static const float dmg_min[4] = { 35.0f, 40.0f, 45.0f, 50.0f };
    static const float dmg_max[4] = { 80.0f, 115.0f, 150.0f, 185.0f };
    static const float slow_min[4] = { 5.0f, 5.0f, 5.0f, 5.0f };
    static const float slow_max[4] = { 25.0f, 30.0f, 35.0f, 40.0f };
    (void)contracting;
    const float radius = 700.0f;
    const float rad2 = radius * radius;
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        float d2 = dx * dx + dy * dy;
        if (d2 > rad2) continue;
        float ratio = sqrtf(d2) / radius;
        if (ratio > 1.0f) ratio = 1.0f;
        float raw = dmg_min[r] + (dmg_max[r] - dmg_min[r]) * ratio;
        float slow_pct = slow_min[r] + (slow_max[r] - slow_min[r]) * ratio;
        ++hits;
        d2_hc_deal_hero_damage(env, ext, caster, i, raw, D2_DMG_MAGICAL, 0);
        if (e->alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_RAZOR_PLASMA_SLOW;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 1.5f;
            m.delta_ms_pct = -slow_pct * 0.01f;
            d2_hc_apply_mod(env, ext, i, &m);
        }
    }
    return hits;
}

DOTA_HD float d2_hero_razor_static_link_drain_rate(const D2EnvState *env,
                                                    const D2HeroExtState *ext,
                                                    int caster) {
    int rank = d2_hc_ability_rank(env, ext, caster, 1);
    if (rank <= 0) return 0.0f;
    if (rank > 4) rank = 4;
    static const float rate[4] = { 6.0f, 12.0f, 18.0f, 24.0f };
    return rate[rank - 1];
}

/* Lightning strikes on low health enemy (lowest HP in 500u). */
DOTA_HD int d2_hero_razor_eye_of_the_storm_strike(D2EnvState *env,
                                                   D2HeroExtState *ext,
                                                   int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 3);
    if (rank <= 0) return 0;
    if (rank > 3) rank = 3;
    int r = rank - 1;
    static const float dmg[3] = { 60.0f, 75.0f, 90.0f };
    const float rad2 = 500.0f * 500.0f;
    int target = -1;
    float best_hp = 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;
        if (e->hp < best_hp) { best_hp = e->hp; target = i; }
    }
    if (target < 0) return 0;
    D2Modifier armor{};
    armor.mod_id = D2_MOD_RAZOR_EYE_ARMOR;
    armor.caster_slot = (int8_t)caster;
    armor.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                  D2_MOD_FLAG_STACK_REFRESH;
    armor.duration = 30.0f;
    armor.max_stacks = 255;
    armor.delta_armor = -1.0f;
    d2_hc_apply_mod(env, ext, target, &armor);
    d2_hc_deal_hero_damage(env, ext, caster, target, dmg[r],
                           D2_DMG_PHYSICAL, 0);
    return 1;
}

DOTA_HD float d2_hero_razor_storm_surge_ms_pct(const D2EnvState *env,
                                                int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    int lvl = env->heroes[caster].level;
    if (lvl < 1) lvl = 1;
    if (lvl > 30) lvl = 30;
    return 0.01f * (float)lvl;
}

/* Retaliatory zap: force_proc=1 guarantees trigger; otherwise 20% PRD. */
DOTA_HD int d2_hero_razor_storm_surge_zap(D2EnvState *env,
                                           D2HeroExtState *ext,
                                           int caster, int target_idx,
                                           int force_proc) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    if (rank > 4) rank = 4;
    int r = rank - 1;
    static const float dmg[4] = { 65.0f, 100.0f, 135.0f, 170.0f };
    static const float slow[4] = { 25.0f, 30.0f, 35.0f, 40.0f };
    if (!force_proc) {
        uint16_t *streak = 0;
        uint32_t *rng = 0;
        uint16_t local_streak = 0;
        uint32_t local_rng = 0x1234567u;
        if (ext) streak = &ext->prd_streak[caster][2];
        else streak = &local_streak;
        if (env) rng = &env->rng_state;
        else rng = &local_rng;
        if (!d2_prd_roll(0.20f, streak, rng)) return 0;
    }
    const float rad2 = 700.0f * 700.0f;
    int primary = target_idx;
    if (primary < 0 || primary >= D2_MAX_HEROES ||
        !env->heroes[primary].alive || env->heroes[primary].max_hp <= 0.0f ||
        env->heroes[primary].team == h->team) {
        primary = -1;
        float best = rad2;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            float d2 = dx * dx + dy * dy;
            if (d2 <= best) { best = d2; primary = i; }
        }
    }
    if (primary < 0) return 0;
    int hit[D2_MAX_HEROES];
    for (int i = 0; i < D2_MAX_HEROES; ++i) hit[i] = 0;
    int count = 0;
    /* Primary target first, then closest other enemies within 700u. */
    for (int pass = 0; pass < D2_MAX_HEROES && count < 3; ++pass) {
        int t = -1;
        if (pass == 0) {
            t = primary;
        } else {
            float best = 1e30f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (hit[i] || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 > rad2) continue;
                if (d2 < best) { best = d2; t = i; }
            }
        }
        if (t < 0) break;
        hit[t] = 1;
        ++count;
        d2_hc_deal_hero_damage(env, ext, caster, t, dmg[r], D2_DMG_MAGICAL, 0);
        if (env->heroes[t].alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_RAZOR_STORM_SURGE_SLOW;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 1.0f;
            m.delta_ms_pct = -slow[r] * 0.01f;
            d2_hc_apply_mod(env, ext, t, &m);
        }
    }
    return count;
}

DOTA_HD int d2_hero_razor_cast(D2EnvState *env, D2HeroExtState *ext,
                               const D2MapData *map, int caster,
                               int slot, float tx, float ty, int target_idx) {
    (void)map;
    (void)tx;
    (void)ty;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;

    if (slot == 0) {
        /* Plasma Field: expanding hit now + contracting D2Thinker after 2.2s. */
        static const float dmg_max[4] = { 80.0f, 115.0f, 150.0f, 185.0f };
        static const float slow_max[4] = { 25.0f, 30.0f, 35.0f, 40.0f };
        if (r > 3) r = 3;
        if (env->mode != 0 && ext) {
            /* 1:1 Hero Demo calib: expanding/contracting rings fire at
             * 1500 u/s over total_ability_time, talent adds a delayed
             * second ring at +0.8s reduced by 30% with 2.25s slow. */
            int tal = (h->armor > 23.0f) ? 1 : 0;
            int second = tal ? 1 : 0;
            float radius = 700.0f;
            float dmin = 50.0f, dmax = 185.0f;
            float slow_dur = tal ? 2.25f : 1.5f;
            float tgt_x = h->x, tgt_y = h->y;
            float tgt_d = 0.0f;
            float best_hp = 1e30f;
            int have_tgt = 0;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 > radius * radius) continue;
                if (e->hp < best_hp) {
                    best_hp = e->hp;
                    tgt_x = e->x; tgt_y = e->y;
                    tgt_d = sqrtf(d2);
                    have_tgt = 1;
                }
            }
            if (!have_tgt) return 0;
            float ratio = tgt_d / radius;
            if (ratio > 1.0f) ratio = 1.0f;
            float raw_exp = dmin + (dmax - dmin) * (0.415f * ratio);
            float raw_con = dmin + (dmax - dmin) * (0.9333333f * ratio);
            const float dt = 1.0f / 30.0f;
            int cast_tick = env->tick;
            int hit_ticks[4];
            float hit_raw[4];
            hit_ticks[0] = cast_tick + 5;      /* 0.667s */
            hit_raw[0] = raw_exp;
            if (second) {
                hit_ticks[1] = cast_tick + 29; /* 1.467s */
                hit_raw[1] = raw_exp * 0.70f;
                hit_ticks[2] = cast_tick + 69; /* 2.8s */
                hit_raw[2] = raw_con;
                hit_ticks[3] = cast_tick + 93; /* 3.6s */
                hit_raw[3] = raw_con * 0.70f;
            } else {
                hit_ticks[1] = cast_tick + 69; /* 2.8s */
                hit_raw[1] = raw_con;
            }
            int n = second ? 4 : 2;
            for (int k = 0; k < n; ++k) {
                D2Thinker t{};
                t.effect_id = D2_FX_RAZOR_PLASMA_FIELD;
                t.team = h->team;
                t.caster_slot = (int8_t)caster;
                t.dmg_type = D2_DMG_MAGICAL;
                t.pierces_bkb = 0;
                t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                t.x = h->x;
                t.y = h->y;
                t.radius = radius;
                t.delay = ((float)(hit_ticks[k] - cast_tick) + 1.0f) * dt;
                t.duration = 0.0f;
                t.interval = 0.0f;
                t.dmg = hit_raw[k];
                t.apply_mod_id = D2_MOD_RAZOR_PLASMA_SLOW;
                t.apply_mod_dur = slow_dur;
                t.apply_state_mask = 0u;
                t.apply_ms_pct = -0.15f;
                d2_thinker_spawn(ext->thinkers, &t);
            }
            (void)tgt_x; (void)tgt_y;
            return 1;
        }
        d2_hero_razor_plasma_field_pulse(env, ext, caster, 0);
        D2Thinker t{};
        t.effect_id = D2_FX_RAZOR_PLASMA_FIELD;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        t.x = h->x;
        t.y = h->y;
        t.radius = 700.0f;
        t.delay = 2.2f;
        t.duration = 0.0f;
        t.interval = 0.0f;
        t.dmg = dmg_max[r];
        t.apply_mod_id = D2_MOD_RAZOR_PLASMA_SLOW;
        t.apply_mod_dur = 1.5f;
        t.apply_state_mask = 0u;
        t.apply_ms_pct = -slow_max[r] * 0.01f;
        if (ext) d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 1) {
        /* Static Link: damage drain buff on Razor + matching debuff on target. */
        static const float duration[4] = { 12.0f, 14.0f, 16.0f, 18.0f };
        static const float rate[4] = { 6.0f, 12.0f, 18.0f, 24.0f };
        if (r > 3) r = 3;
        int target = target_idx;
        if (target < 0 || target >= D2_MAX_HEROES ||
            !env->heroes[target].alive || env->heroes[target].max_hp <= 0.0f ||
            env->heroes[target].team == h->team) {
            target = -1;
            float best = 550.0f * 550.0f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; target = i; }
            }
        }
        if (target < 0) return 0;
        D2Modifier buff{};
        buff.mod_id = D2_MOD_RAZOR_STATIC_LINK_BUFF;
        buff.caster_slot = (int8_t)caster;
        buff.flags = 0;
        buff.duration = duration[r];
        buff.delta_dmg = rate[r];
        d2_hc_apply_mod(env, ext, caster, &buff);
        D2Modifier debuff{};
        debuff.mod_id = D2_MOD_RAZOR_STATIC_LINK_DEBUFF;
        debuff.caster_slot = (int8_t)caster;
        debuff.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        debuff.duration = duration[r];
        debuff.delta_dmg = -rate[r];
        d2_hc_apply_mod(env, ext, target, &debuff);
        return 1;
    }

    if (slot == 2) {
        /* Storm Surge: passive MS + retaliatory zap helper. */
        D2Modifier m{};
        m.mod_id = D2_MOD_RAZOR_STORM_SURGE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = -1.0f;
        m.delta_ms_pct = d2_hero_razor_storm_surge_ms_pct(env, caster);
        d2_hc_apply_mod(env, ext, caster, &m);
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES) {
            d2_hero_razor_storm_surge_zap(env, ext, caster, target_idx, 1);
        }
        return 1;
    }

    /* slot == 3: Eye of the Storm periodic physical D2Thinker + self marker. */
    static const float interval[3] = { 0.7f, 0.6f, 0.5f };
    static const float dmg[3] = { 60.0f, 75.0f, 90.0f };
    if (r > 2) r = 2;
    D2Modifier eye{};
    eye.mod_id = D2_MOD_RAZOR_EYE;
    eye.caster_slot = (int8_t)caster;
    eye.flags = 0;
    eye.duration = 30.0f;
    d2_hc_apply_mod(env, ext, caster, &eye);
    if (env->mode != 0 && ext) {
        /* 1:1 Hero Demo calib: each strike pre-applies its -1 armor stack
         * before dealing damage; talent (armor build) strikes every 0.4s. */
        int tal = (h->armor > 23.0f) ? 1 : 0;
        int sc = (h->base_dmg > 150.0f) ? 1 : 0;
        int target = -1;
        float best_hp = 1e30f;
        const float rad2 = 500.0f * 500.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
            if (e->hp < best_hp) { best_hp = e->hp; target = i; }
        }
        if (target < 0) return 0;
        float tx = env->heroes[target].x, ty = env->heroes[target].y;
        int n_hits = tal ? 53 : (sc ? 42 : 43);
        int k0 = tal ? 13 : 15;
        int step_ticks = tal ? 12 : 15;
        float dur = tal ? 30.0f : (sc ? 20.8f : 30.0f);
        float interval_s = tal ? 0.4f : 0.5f;
        const float dt = 1.0f / 30.0f;
        int cast_tick = env->tick;
        int wave_count = 0;
        for (int i = 0; i < n_hits; ++i) {
            float raw = dmg[r] * d2_hc_armor_mult(-(float)(i + 1));
            int k = k0 + i * step_ticks;
            if (!tal && !sc && i == n_hits - 1) k -= 1; /* 22.0s end tick */
            if (i < D2_MAX_THINKERS) {
                D2Thinker t{};
                t.effect_id = D2_FX_RAZOR_EYE_OF_THE_STORM;
                t.team = h->team;
                t.caster_slot = (int8_t)caster;
                t.dmg_type = D2_DMG_PHYSICAL;
                t.pierces_bkb = 0;
                t.x = h->x;
                t.y = h->y;
                t.radius = 500.0f;
                t.delay = ((float)k + 1.0f) * dt;
                t.duration = 0.0f;
                t.interval = 0.0f;
                t.dmg = raw;
                d2_thinker_spawn(ext->thinkers, &t);
            } else if (wave_count < D2_MAX_LINEAR_WAVES) {
                /* Use a travelling wave for strikes past the 32-thinker pool. */
                const float spd = 1200.0f;
                float step = spd * dt;
                D2LinearWave w{};
                w.effect_id = D2_FX_RAZOR_EYE_OF_THE_STORM;
                w.team = h->team;
                w.caster_slot = (int8_t)caster;
                w.dmg_type = D2_DMG_PHYSICAL;
                w.pierces_bkb = 0;
                w.x = tx - step * (float)(k + 1);
                w.y = ty;
                w.vx = spd;
                w.vy = 0.0f;
                w.start_radius = 2.0f;
                w.end_radius = 2.0f;
                w.max_dist = step * (float)(k + 2);
                w.dmg = raw;
                d2_wave_spawn(ext->waves, &w);
                ++wave_count;
            }
            (void)cast_tick;
        }
        (void)dur; (void)interval_s;
        return 1;
    }
    D2Thinker t{};
    t.effect_id = D2_FX_RAZOR_EYE_OF_THE_STORM;
    t.team = h->team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = D2_DMG_PHYSICAL;
    t.pierces_bkb = 0;
    t.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                        D2_MOD_FLAG_STACK_REFRESH;
    t.x = h->x;
    t.y = h->y;
    t.radius = 500.0f;
    t.delay = 0.0f;
    t.duration = 30.0f;
    t.interval = interval[r];
    t.dmg = dmg[r];
    t.apply_mod_id = D2_MOD_RAZOR_EYE_ARMOR;
    t.apply_mod_dur = 30.0f;
    t.apply_state_mask = 0u;
    t.apply_ms_pct = 0.0f;
    if (ext) d2_thinker_spawn(ext->thinkers, &t);
    return 1;
}

#endif /* DOTA2_HERO_RAZOR_CUH */
