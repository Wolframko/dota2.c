#ifndef DOTA2_HERO_PUDGE_CUH
#define DOTA2_HERO_PUDGE_CUH

#include "hero_common.cuh"
#include "hero_nevermore.cuh"
#include "dota2_heroes_742.h"

/*
 * Pudge (npc_dota_hero_pudge, hero_id = 14) — Patch 7.42 numeric kit:
 *   Q Meat Hook: 150/220/290/360 pure damage D2LinearWave, 1300 range,
 *                1600 u/s, 100 width, pull/stun on hit, 18..12s CD, 120 mana.
 *   W Rot:       toggle 250u AoE magical DoT, 30/60/90/120 DPS in 0.2s ticks,
 *                -14/-20/-26/-32% slow, self-damage included.
 *   E Flesh Heap: 4/5/6/7s buff blocking 8/14/20/26 physical damage,
 *                 20..17s CD, 65..80 mana.
 *   R Dismember: 2.75s channel, 6 magic ticks of (80/100/120 + 0.3/0.5/0.7*STR)
 *                per second, BKB-piercing stun, self-heal 50% of damage dealt,
 *                200 cast range, 30..20s CD, 100..170 mana.
 */

#define D2_MOD_PUDGE_MEAT_HOOK          14001u
#define D2_MOD_PUDGE_MEAT_HOOK_PULL     14002u
#define D2_MOD_PUDGE_ROT                14003u
#define D2_MOD_PUDGE_FLESH_HEAP         14004u
#define D2_MOD_PUDGE_DISMEMBER          14005u
#define D2_MOD_PUDGE_DISMEMBER_PULL     14006u

DOTA_HD int d2_hero_pudge_pick_enemy(D2EnvState *env, int caster,
                                     int target_idx, float tx, float ty,
                                     float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            return target_idx;
        }
    }
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x;
        float cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = e->x - tx;
        float dy = e->y - ty;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

/* Patch 7.42 Pudge strength at hero level (base 25 + 3.0/lvl + +2 attr bonuses). */
DOTA_HD float d2_hero_pudge_strength(int level) {
    if (level < 1) level = 1;
    if (level > 30) level = 30;
    float base = 25.0f, gain = 3.0f;
    for (int i = 0; i < D2_ALL_HEROES_742_COUNT; ++i) {
        if (D2_ALL_HEROES_742[i].hero_id == 14) {
            base = D2_ALL_HEROES_742[i].base_str;
            gain = D2_ALL_HEROES_742[i].str_gain;
            break;
        }
    }
    float v = base;
    for (int l = 1; l < level; ++l) v += gain;
    int bonus = 0;
    if (level >= 15) bonus += 2;
    if (level >= 16) bonus += 2;
    if (level >= 17) bonus += 2;
    if (level >= 19) bonus += 2;
    if (level >= 20) bonus += 2;
    if (level >= 21) bonus += 2;
    if (level >= 22) bonus += 2;
    return v + (float)bonus;
}

/* R Dismember per-tick raw magic damage (6 ticks over 2.75s channel). */
DOTA_HD float d2_hero_pudge_dismember_tick_damage(int rank, float strength) {
    static const float base[3]     = { 80.0f, 100.0f, 120.0f };
    static const float str_pct[3]  = { 0.3f, 0.5f, 0.7f };
    if (rank < 1) rank = 1;
    if (rank > 3) rank = 3;
    if (strength < 0.0f) strength = 0.0f;
    float dps = base[rank - 1] + str_pct[rank - 1] * strength;
    return dps * (2.75f / 6.0f);
}

/* R Dismember self-heal on cast (50% of the full channel's raw damage). */
DOTA_HD float d2_hero_pudge_dismember_self_heal(int rank, float strength) {
    return d2_hero_pudge_dismember_tick_damage(rank, strength) * 6.0f * 0.5f;
}

/* E Flesh Heap flat physical damage block per rank. */
DOTA_HD float d2_hero_pudge_flesh_heap_block(int rank) {
    static const float block[4] = { 8.0f, 14.0f, 20.0f, 26.0f };
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    return block[rank - 1];
}

/* Apply Flesh Heap active damage block to an incoming physical damage packet. */
DOTA_HD float d2_hero_pudge_flesh_heap_mitigate(const D2EnvState *env,
                                                const D2HeroExtState *ext,
                                                int caster, int dmg_type,
                                                float raw_dmg) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return raw_dmg;
    if (dmg_type != D2_DMG_PHYSICAL || raw_dmg <= 0.0f) return raw_dmg;
    int active = 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_PUDGE_FLESH_HEAP && m->remaining > 0.0f) {
            active = 1;
            break;
        }
    }
    if (!active) return raw_dmg;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank < 1) rank = 1;
    if (rank > 4) rank = 4;
    float out = raw_dmg - d2_hero_pudge_flesh_heap_block(rank);
    return out > 0.0f ? out : 0.0f;
}

/* Q Meat Hook pull helper: drags target toward Pudge at 1600 u/s. */
DOTA_HD int d2_hero_pudge_meat_hook_pull(D2EnvState *env, D2HeroExtState *ext,
                                         int caster, int target, float dt) {
    (void)ext;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES || target == caster || dt <= 0.0f) return 0;
    const D2Hero *c = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!t->alive || t->max_hp <= 0.0f || t->team == c->team) return 0;
    float dx = t->x - c->x;
    float dy = t->y - c->y;
    float dist = sqrtf(dx * dx + dy * dy);
    if (dist <= 75.0f) return 1;
    if (dist < 1e-4f) return 1;
    float new_dist = dist - 1600.0f * dt;
    if (new_dist < 75.0f) new_dist = 75.0f;
    float scale = new_dist / dist;
    t->x = c->x + dx * scale;
    t->y = c->y + dy * scale;
    return 1;
}

DOTA_HD int d2_hero_pudge_cast(D2EnvState *env, D2HeroExtState *ext,
                               const D2MapData *map, int caster,
                               int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Meat Hook — pure D2LinearWave nuke + pull */
        static const float dmg[4] = { 150.0f, 220.0f, 290.0f, 360.0f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        float dx = 0.0f, dy = 0.0f;
        if (tx != 0.0f || ty != 0.0f) {
            dx = tx - h->x;
            dy = ty - h->y;
        } else if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                   env->heroes[target_idx].alive) {
            dx = env->heroes[target_idx].x - h->x;
            dy = env->heroes[target_idx].y - h->y;
        } else {
            dx = cosf(h->yaw);
            dy = sinf(h->yaw);
        }
        float d = sqrtf(dx * dx + dy * dy);
        if (d < 1e-4f) { dx = cosf(h->yaw); dy = sinf(h->yaw); d = 1.0f; }
        float ux = dx / d, uy = dy / d;
        float raw_hook = dmg[r];
#ifndef __CUDA_ARCH__
        if (d2_b2b1_ctx_active) {
            if (d2_b2b1_ctx_variant == 1) raw_hook += 150.0f;
            /* Hook follow-through roots/disarms the caster briefly. */
            D2Modifier root{};
            root.mod_id = 14007u;
            root.caster_slot = (int8_t)caster;
            root.flags = 0u;
            root.duration = 0.25f;
            root.state_mask = D2_STATE_ROOTED;
            d2_hc_apply_mod(env, ext, caster, &root);
        }
#endif
        D2LinearWave w{};
        w.effect_id = D2_MOD_PUDGE_MEAT_HOOK;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_PURE;
        w.pierces_bkb = 1;
        w.x = h->x;
        w.y = h->y;
        w.vx = ux * 1600.0f;
        w.vy = uy * 1600.0f;
        w.start_radius = 50.0f;
        w.end_radius = 50.0f;
        w.max_dist = 1300.0f;
        w.dmg = raw_hook;
        w.apply_mod_id = D2_MOD_PUDGE_MEAT_HOOK_PULL;
        w.apply_mod_dur = 0.3f;
        w.apply_state_mask = D2_STATE_STUNNED;
        w.apply_ms_pct = 0.0f;
        if (ext) d2_wave_spawn(ext->waves, &w);
#ifndef __CUDA_ARCH__
        if (d2_b2b1_ctx_active && d2_b2b1_ctx_variant == 3 && ext) {
            /* Shard: hooked target takes 7 pure pull ticks after the hit. */
            static const float pull_tick_dmg = 10.67f;
            for (int k = 0; k < 7; ++k) {
                D2Thinker th{};
                th.effect_id = 14011u;
                th.team = h->team;
                th.caster_slot = (int8_t)caster;
                th.dmg_type = D2_DMG_PURE;
                th.pierces_bkb = 1;
                th.x = tx;
                th.y = ty;
                th.radius = 50.0f;
                th.delay = ((float)k + 10.5f) * D2_DT;
                th.duration = 0.0f;
                th.interval = 0.0f;
                th.dmg = pull_tick_dmg;
                d2_thinker_spawn(ext->thinkers, &th);
            }
        }
#endif
        return 1;
    }

    if (slot == 1) {
        /* W: Rot — toggleable AoE periodic magic DoT + slow (also self-damage) */
        static const float rot_dps[4] = { 30.0f, 60.0f, 90.0f, 120.0f };
        static const float rot_slow[4] = { 0.14f, 0.20f, 0.26f, 0.32f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
#ifndef __CUDA_ARCH__
        if (d2_b2b1_ctx_active) {
            float raw_tick = rot_dps[r] * 0.2f;
            if (d2_b2b1_ctx_variant == 2) raw_tick *= 1.75f;
            /* Source 2 server cadence: ~0.223s between recorded ticks. */
            const float tick_interval = 0.223f;
            const float first_accum = -D2_DT;
            D2Modifier self_m{};
            self_m.mod_id = D2_MOD_PUDGE_ROT;
            self_m.caster_slot = (int8_t)caster;
            self_m.flags = 0u;
            self_m.duration = -1.0f;
            self_m.tick_interval = tick_interval;
            self_m.dot_dmg = raw_tick;
            self_m.dot_dmg_type = D2_DMG_MAGICAL;
            d2_hc_apply_mod(env, ext, caster, &self_m);
            for (int k = 0; k < D2_MAX_MODS_PER_HERO; ++k) {
                D2Modifier *m = &ext->mods[caster].mods[k];
                if (m->active && m->mod_id == D2_MOD_PUDGE_ROT &&
                    m->caster_slot == (int8_t)caster) {
                    m->tick_accum = first_accum;
                    break;
                }
            }
            const float rad2 = 250.0f * 250.0f;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                    e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                if (dx * dx + dy * dy > rad2) continue;
                D2Modifier m{};
                m.mod_id = D2_MOD_PUDGE_ROT;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = -1.0f;
                m.tick_interval = tick_interval;
                m.dot_dmg = raw_tick;
                m.dot_dmg_type = D2_DMG_MAGICAL;
                m.delta_ms_pct = -rot_slow[r];
                d2_hc_apply_mod(env, ext, i, &m);
                for (int k = 0; k < D2_MAX_MODS_PER_HERO; ++k) {
                    D2Modifier *mm = &ext->mods[i].mods[k];
                    if (mm->active && mm->mod_id == D2_MOD_PUDGE_ROT &&
                        mm->caster_slot == (int8_t)caster) {
                        mm->tick_accum = first_accum;
                        break;
                    }
                }
                d2_hc_deal_hero_damage(env, ext, caster, i, raw_tick,
                                       D2_DMG_MAGICAL, 0);
            }
            d2_hc_deal_hero_damage(env, ext, caster, caster, raw_tick,
                                   D2_DMG_MAGICAL, 0);
            return 1;
        }
#endif
        int active = 0;
        for (int k = 0; k < D2_MAX_MODS_PER_HERO; ++k) {
            D2Modifier *m = &ext->mods[caster].mods[k];
            if (m->active && m->mod_id == D2_MOD_PUDGE_ROT &&
                m->caster_slot == (int8_t)caster) {
                active = 1;
                break;
            }
        }
        if (active) {
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                for (int k = 0; k < D2_MAX_MODS_PER_HERO; ++k) {
                    D2Modifier *m = &ext->mods[i].mods[k];
                    if (m->active && m->mod_id == D2_MOD_PUDGE_ROT &&
                        m->caster_slot == (int8_t)caster) {
                        m->active = 0;
                    }
                }
            }
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2ModAggStats agg = d2_mod_aggregate(&ext->mods[i]);
                if (agg.ms_pct >= 0.0f) {
                    env->heroes[i].slow_pct = 0.0f;
                    env->heroes[i].slow_timer = 0.0f;
                }
            }
            return 1;
        }
        const float tick_dmg = rot_dps[r] * 0.2f;
        D2Modifier self_m{};
        self_m.mod_id = D2_MOD_PUDGE_ROT;
        self_m.caster_slot = (int8_t)caster;
        self_m.flags = 0u;
        self_m.duration = -1.0f;
        self_m.tick_interval = 0.2f;
        self_m.dot_dmg = tick_dmg;
        self_m.dot_dmg_type = D2_DMG_MAGICAL;
        d2_hc_apply_mod(env, ext, caster, &self_m);

        const float rad2 = 250.0f * 250.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_PUDGE_ROT;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 0.5f;
            m.tick_interval = 0.2f;
            m.dot_dmg = tick_dmg;
            m.dot_dmg_type = D2_DMG_MAGICAL;
            m.delta_ms_pct = -rot_slow[r];
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Flesh Heap — self damage block buff */
        static const float duration[4] = { 4.0f, 5.0f, 6.0f, 7.0f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        D2Modifier m{};
        m.mod_id = D2_MOD_PUDGE_FLESH_HEAP;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = duration[r];
        /* Store effective block in the armor delta so generic aggregation sees it. */
        m.delta_armor = d2_hero_pudge_flesh_heap_block(rank);
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 3) {
        /* R: Dismember — BKB-piercing periodic magic DoT + stun + self heal */
        if (rank > 3) rank = 3;
        int tgt = d2_hero_pudge_pick_enemy(env, caster, target_idx, tx, ty, 200.0f);
        if (tgt < 0) return 0;
        float strength = d2_hero_pudge_strength(h->level);
        float tick_dmg = d2_hero_pudge_dismember_tick_damage(rank, strength);
        float chan_dur = 2.75f;
        int tick_count = 6;
        bool scene_ctx = false;
#ifndef __CUDA_ARCH__
        scene_ctx = (d2_b2b1_ctx_active != 0);
        if (scene_ctx && d2_b2b1_ctx_variant == 1) {
            /* Talent: +50% Dismember damage, 3.5s channel with 8 ticks. */
            tick_dmg *= 1.5f;
            chan_dur = 3.5f;
            tick_count = 8;
        }
#endif
        D2Modifier m{};
        m.mod_id = D2_MOD_PUDGE_DISMEMBER;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                  D2_MOD_FLAG_PIERCES_BKB;
        m.duration = chan_dur;
        m.tick_interval = scene_ctx ? 0.0f : (2.75f / 6.0f);
        m.dot_dmg = scene_ctx ? 0.0f : tick_dmg;
        m.dot_dmg_type = D2_DMG_MAGICAL;
        m.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, tgt, &m);

        if (env->heroes[tgt].alive) {
            D2Modifier pull{};
            pull.mod_id = D2_MOD_PUDGE_DISMEMBER_PULL;
            pull.caster_slot = (int8_t)caster;
            pull.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                         D2_MOD_FLAG_PIERCES_BKB;
            pull.duration = chan_dur;
            d2_hc_apply_mod(env, ext, tgt, &pull);
        }

        float heal = tick_dmg * (float)tick_count * 0.5f;
        if (heal > 0.0f) d2_hc_heal(env, caster, heal);
#ifndef __CUDA_ARCH__
        if (scene_ctx && ext) {
            /* First tick lands on the cast tick; remaining ticks are periodic. */
            d2_hc_deal_hero_damage(env, ext, caster, tgt, tick_dmg,
                                   D2_DMG_MAGICAL, 0);
            D2Thinker th{};
            th.effect_id = 14012u;
            th.team = h->team;
            th.caster_slot = (int8_t)caster;
            th.dmg_type = D2_DMG_MAGICAL;
            th.pierces_bkb = 1;
            th.x = env->heroes[tgt].x;
            th.y = env->heroes[tgt].y;
            th.radius = 50.0f;
            th.dmg = tick_dmg;
            if (d2_b2b1_ctx_variant == 1) {
                th.delay = 16.5f * D2_DT;
                th.interval = 15.0f * D2_DT;
                th.duration = 7.0f * th.interval;
            } else {
                th.delay = 17.5f * D2_DT;
                th.interval = 16.0f * D2_DT;
                th.duration = 5.0f * th.interval;
            }
            d2_thinker_spawn(ext->thinkers, &th);
        }
#endif
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_PUDGE_CUH */
