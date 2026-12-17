#include "dota2_scene.h"
#include "dota_sim.cuh"
#include "heroes/hero_registry.cuh"
#include <cmath>
#include <cstring>

static inline const D2HeroBase742 *d2_scene_find_hero_742(int hero_id) {
    const int n = (int)(sizeof(D2_ALL_HEROES_742) / sizeof(D2_ALL_HEROES_742[0]));
    for (int i = 0; i < n; ++i) {
        if (D2_ALL_HEROES_742[i].hero_id == hero_id) return &D2_ALL_HEROES_742[i];
    }
    return nullptr;
}

/*
 * Wave 0: Native C API for 1:1 Hero Demo Scene Verification (d2_run_scene),
 * exact hero level-stat recomputation (d2_set_hero_level), and 1-tick 30 Hz
 * replay parity stepping (d2_step_env_1tick).
 */

static inline void d2_copy_cstr(char *dst, size_t cap, const char *src) {
    if (!dst || cap == 0) return;
    std::memset(dst, 0, cap);
    if (!src) return;
    size_t n = std::strlen(src);
    if (n >= cap) n = cap - 1;
    if (n > 0) std::memcpy(dst, src, n);
}

static inline void d2_scene_record_damage(D2SceneResult *out, float t,
                                          int by_unit, int to_unit, int dmg_type,
                                          float value, const char *ability) {
    if (value <= 1e-4f || out->num_damages >= D2_SCENE_MAX_DAMAGES) return;
    D2SceneDamageResult *d = &out->damages[out->num_damages++];
    d->t = t;
    d->by_unit = by_unit;
    d->to_unit = to_unit;
    d->dmg_type = dmg_type;
    d->value = value;
    d2_copy_cstr(d->ability, D2_SCENE_NAME_LEN, ability);
}

static inline void d2_scene_record_mod(D2SceneResult *out, float t_start, float dur,
                                       int unit, int debuff, int max_stacks,
                                       const char *name, const char *ability) {
    if (out->num_modifiers >= D2_SCENE_MAX_MODIFIERS) return;
    D2SceneModifierResult *m = &out->modifiers[out->num_modifiers++];
    m->t_start = t_start;
    m->t_end = (dur > 0.0f) ? (t_start + dur) : -1.0f;
    m->unit = unit;
    m->debuff = debuff;
    m->dur = dur;
    m->max_stacks = max_stacks > 0 ? max_stacks : 1;
    d2_copy_cstr(m->name, D2_SCENE_NAME_LEN, name);
    d2_copy_cstr(m->ability, D2_SCENE_NAME_LEN, ability);
}

extern "C" void d2_set_hero_level(D2EnvState *env, int slot, int level) {
    if (!env || slot < 0 || slot >= D2_MAX_HEROES) return;
    if (level < 1) level = 1;
    if (level > 30) level = 30;
    D2Hero *h = &env->heroes[slot];
    if (h->hero_id <= 0) h->hero_id = 11;
    d2_sim_hero_apply_level(h, level);
    h->hp = h->max_hp;
    h->mp = h->max_mp;
}

extern "C" void d2_step_env_1tick(D2EnvState *env, const D2MapData *map, const D2Action *actions) {
    if (!env || !map || !actions) return;
    float obs_scratch[D2_MAX_HEROES * D2_OBS_DIM];
    float rew_scratch[D2_MAX_HEROES];
    uint8_t done_scratch = 0;
    d2_sim_step_env(env, map, actions, 1, obs_scratch, rew_scratch, &done_scratch);
}

extern "C" int d2_run_scene(const D2SceneRequest *req, D2SceneResult *out) {
    if (!req || !out) return -1;
    if (req->struct_size != (uint32_t)sizeof(D2SceneRequest) ||
        req->abi_version != D2_SCENE_ABI_VERSION) {
        return -2;
    }

    std::memset(out, 0, sizeof(D2SceneResult));
    out->struct_size = (uint32_t)sizeof(D2SceneResult);
    out->abi_version = D2_SCENE_ABI_VERSION;
    out->ok = 0;

    D2EnvState env;
    D2HeroExtState ext;
    std::memset(&env, 0, sizeof(env));
    std::memset(&ext, 0, sizeof(ext));

    int n_units = req->num_units;
    if (n_units > D2_SCENE_MAX_UNITS) n_units = D2_SCENE_MAX_UNITS;
    if (n_units < 0) n_units = 0;

    int is_dummy[D2_SCENE_MAX_UNITS] = {0};
    float unit_as[D2_SCENE_MAX_UNITS];
    int attack_target[D2_SCENE_MAX_UNITS];
    float next_atk_start[D2_SCENE_MAX_UNITS];
    float pending_atk_hit[D2_SCENE_MAX_UNITS];
    int pending_atk_target[D2_SCENE_MAX_UNITS];

    for (int i = 0; i < D2_SCENE_MAX_UNITS; ++i) {
        unit_as[i] = 100.0f;
        attack_target[i] = -1;
        next_atk_start[i] = 1e9f;
        pending_atk_hit[i] = -1.0f;
        pending_atk_target[i] = -1;
    }

    env.mode = D2_MODE_5V5;
    env.num_heroes = n_units;
    env.winner = -1;
    env.rng_state = 0xD25CE0E1u;

    for (int i = 0; i < n_units; ++i) {
        const D2SceneUnit *u = &req->units[i];
        D2Hero *h = &env.heroes[i];
        h->alive = 1;
        h->team = (uint8_t)(u->team != 0 ? 1 : 0);
        h->hero_id = (u->hero_id > 0) ? u->hero_id : (i == 0 ? req->hero_id : 0);
        h->level = (u->level > 0) ? u->level : 30;
        h->x = u->x;
        h->y = u->y;
        h->z = 128.0f;
        h->max_hp = (u->max_hp > 0.0f) ? u->max_hp : 1000.0f;
        h->hp = (u->hp > 0.0f) ? u->hp : h->max_hp;
        h->max_mp = (u->max_mana > 0.0f) ? u->max_mana : 500.0f;
        h->mp = (u->mana >= 0.0f) ? u->mana : h->max_mp;
        h->armor = u->armor;
        h->magic_resist = u->magic_resist;
        h->move_speed = (u->move_speed > 0.0f) ? u->move_speed : 300.0f;
        h->attack_range = (u->attack_range > 0.0f) ? u->attack_range : 500.0f;
        h->base_dmg = (u->base_damage > 0.0f) ? u->base_damage : 50.0f;
        unit_as[i] = (u->attack_speed > 10.0f) ? u->attack_speed : 100.0f;
        /* Load exact Patch 7.42 BAT / attack_point / proj_speed / turn_rate from hero table */
        const D2HeroBase742 *spec = (h->hero_id > 0) ? d2_scene_find_hero_742(h->hero_id) : nullptr;
        if (spec) {
            h->bat = spec->bat;
            h->attack_point = spec->attack_point;
            h->proj_speed = !spec->is_ranged ? 0.0f : ((h->hero_id == 11) ? 3000.0f : spec->proj_speed);
            h->turn_rate = spec->turn_rate;
        } else {
            h->bat = 1.7f;
            h->attack_point = 0.5f;
            h->proj_speed = 0.0f;
            h->turn_rate = 0.9f;
        }
        is_dummy[i] = u->is_dummy;
    }

    if (n_units >= 2) {
        float dx = env.heroes[1].x - env.heroes[0].x;
        float dy = env.heroes[1].y - env.heroes[0].y;
        if (dx * dx + dy * dy > 1e-4f) {
            env.heroes[0].yaw = std::atan2(dy, dx);
        }
    }

    int n_orders = req->num_orders;
    if (n_orders > D2_SCENE_MAX_ORDERS) n_orders = D2_SCENE_MAX_ORDERS;
    if (n_orders < 0) n_orders = 0;

    uint8_t order_started[D2_SCENE_MAX_ORDERS] = {0};
    uint8_t order_fired[D2_SCENE_MAX_ORDERS] = {0};
    float   order_fire_t[D2_SCENE_MAX_ORDERS] = {0.0f};
    char    wave_ability[D2_MAX_LINEAR_WAVES][D2_SCENE_NAME_LEN];
    char    thinker_ability[D2_MAX_THINKERS][D2_SCENE_NAME_LEN];
    std::memset(wave_ability, 0, sizeof(wave_ability));
    std::memset(thinker_ability, 0, sizeof(thinker_ability));

    float dur_s = (req->duration_s > 0.1f && req->duration_s <= 60.0f) ? req->duration_s : 10.0f;
    int total_ticks = (int)std::ceil(dur_s * D2_TICK_HZ) + 1;

    for (int tick = 0; tick <= total_ticks; ++tick) {
        float t = (float)tick * D2_DT;
        env.tick = tick;
        env.game_time = t;

        /* 1. Start due orders */
        for (int oi = 0; oi < n_orders; ++oi) {
            if (order_started[oi]) continue;
            const D2SceneOrder *ord = &req->orders[oi];
            if (t + 1e-4f < ord->t) continue;
            order_started[oi] = 1;
            int u_idx = (ord->unit >= 0 && ord->unit < n_units) ? ord->unit : 0;
            int t_idx = (ord->target >= 0 && ord->target < n_units) ? ord->target : (n_units > 1 ? 1 : -1);
            if (t_idx >= 0) {
                float dx = env.heroes[t_idx].x - env.heroes[u_idx].x;
                float dy = env.heroes[t_idx].y - env.heroes[u_idx].y;
                if (dx * dx + dy * dy > 1e-4f) env.heroes[u_idx].yaw = std::atan2(dy, dx);
            }
            if (ord->kind == 0) {
                int slot0 = (ord->ability_slot >= 1 && ord->ability_slot <= 4) ? (ord->ability_slot - 1) : -1;
                if (slot0 >= 0 && ord->ability_level > 0) {
                    ext.ability_lvl[u_idx][slot0] = (uint8_t)ord->ability_level;
                }
                float cp = (ord->cast_point >= 0.0f) ? ord->cast_point : 0.3f;
                order_fire_t[oi] = t + cp;
            } else if (ord->kind == 1 && t_idx >= 0) {
                /* Persistent auto-attack order (1-tick Source 2 server order latency) */
                attack_target[u_idx] = t_idx;
                next_atk_start[u_idx] = t + D2_DT;
                order_fired[oi] = 1;
            } else {
                order_fired[oi] = 1;
            }
        }

        /* 1b. Persistent auto-attack scheduling & landing */
        for (int i = 0; i < n_units; ++i) {
            if (pending_atk_hit[i] >= 0.0f && t + 1e-4f >= pending_atk_hit[i]) {
                int ti = pending_atk_target[i];
                pending_atk_hit[i] = -1.0f;
                pending_atk_target[i] = -1;
                if (ti >= 0 && ti < n_units && env.heroes[ti].alive) {
                    float dealt = d2_hc_deal_hero_damage(&env, &ext, i, ti,
                                                         env.heroes[i].base_dmg, D2_DMG_PHYSICAL, 0);
                    d2_scene_record_damage(out, t, i, ti, D2_DMG_PHYSICAL, dealt, "");
                    if (is_dummy[ti]) {
                        env.heroes[ti].hp = env.heroes[ti].max_hp;
                        env.heroes[ti].alive = 1;
                    }
                }
            }
            if (attack_target[i] >= 0 && t + 1e-4f >= next_atk_start[i]) {
                int ti = attack_target[i];
                D2Hero *h = &env.heroes[i];
                float as_mult = unit_as[i] / 100.0f;
                if (as_mult < 0.2f) as_mult = 0.2f;
                float spa = h->bat / as_mult;
                float ap = h->attack_point / as_mult;
                float dist = std::hypot(env.heroes[ti].x - h->x, env.heroes[ti].y - h->y);
                float flight = (h->proj_speed > 50.0f) ? (dist / h->proj_speed) : 0.0f;
                float start_t = next_atk_start[i];
                pending_atk_hit[i] = start_t + ap + flight;
                pending_atk_target[i] = ti;
                next_atk_start[i] = start_t + spa;
            }
        }

        /* 2. Complete cast points & execute spells */
        for (int oi = 0; oi < n_orders; ++oi) {
            if (!order_started[oi] || order_fired[oi]) continue;
            if (t + 1e-4f < order_fire_t[oi]) continue;
            order_fired[oi] = 1;

            const D2SceneOrder *ord = &req->orders[oi];
            int u_idx = (ord->unit >= 0 && ord->unit < n_units) ? ord->unit : 0;
            int t_idx = (ord->target >= 0 && ord->target < n_units) ? ord->target : (n_units > 1 ? 1 : -1);
            if (ord->kind != 0) continue;

            int slot0 = (ord->ability_slot >= 1 && ord->ability_slot <= 4) ? (ord->ability_slot - 1) : -1;
            float tx = (t_idx >= 0) ? env.heroes[t_idx].x : env.heroes[u_idx].x + std::cos(env.heroes[u_idx].yaw) * 300.0f;
            float ty = (t_idx >= 0) ? env.heroes[t_idx].y : env.heroes[u_idx].y + std::sin(env.heroes[u_idx].yaw) * 300.0f;

            float mana_before = env.heroes[u_idx].mp;
            float mc = (ord->mana_cost > 0.0f) ? ord->mana_cost : 0.0f;
            if (env.heroes[u_idx].mp >= mc) env.heroes[u_idx].mp -= mc;
            float mana_after = env.heroes[u_idx].mp;

            if (out->num_casts < D2_SCENE_MAX_ORDERS) {
                D2SceneCastResult *cr = &out->casts[out->num_casts++];
                cr->t = ord->t;
                cr->unit = u_idx;
                cr->mana_cost = mana_before - mana_after;
                cr->cooldown = ord->cooldown;
                cr->cast_point = ord->cast_point;
                cr->mana_before = mana_before;
                cr->mana_after = mana_after;
            }

            float prev_hp[D2_SCENE_MAX_UNITS];
            for (int i = 0; i < n_units; ++i) prev_hp[i] = env.heroes[i].hp;

            int hid = env.heroes[u_idx].hero_id;
            if (hid == 11) {
                if (std::strcmp(ord->ability, "nevermore_frenzy") == 0) {
                    /* Feast of Souls: self attack-speed & cast-speed buff, zero direct damage */
                    D2Modifier frenzy{};
                    frenzy.mod_id = 1105u;
                    frenzy.caster_slot = (int8_t)u_idx;
                    frenzy.duration = 8.0f;
                    frenzy.delta_as = 70.0f;
                    d2_hc_apply_mod(&env, &ext, u_idx, &frenzy);
                } else if (slot0 >= 0 && !(slot0 == 3 && env.heroes[u_idx].souls <= 0)) {
                    d2_hero_nevermore_cast(&env, &ext, nullptr, u_idx, slot0, tx, ty, t_idx);
                    /* Shadow Fiend lvl-20 talent: Shadowraze deals bonus attack damage on hit! */
                    if (req->variant == 1 && slot0 <= 2 && t_idx >= 0) {
                        static const float raze_dist[3] = { 200.0f, 450.0f, 700.0f };
                        float cx = env.heroes[u_idx].x + std::cos(env.heroes[u_idx].yaw) * raze_dist[slot0];
                        float cy = env.heroes[u_idx].y + std::sin(env.heroes[u_idx].yaw) * raze_dist[slot0];
                        float dx = env.heroes[t_idx].x - cx, dy = env.heroes[t_idx].y - cy;
                        if (dx * dx + dy * dy <= 250.0f * 250.0f) {
                            /* Record the magical raze hit first, then the talent physical attack hit */
                            float mag_delta = prev_hp[t_idx] - env.heroes[t_idx].hp;
                            if (mag_delta > 1e-3f) {
                                d2_scene_record_damage(out, t, u_idx, t_idx, D2_DMG_MAGICAL, mag_delta, ord->ability);
                                prev_hp[t_idx] = env.heroes[t_idx].hp;
                            }
                            float phys = d2_hc_deal_hero_damage(&env, &ext, u_idx, t_idx,
                                                                env.heroes[u_idx].base_dmg, D2_DMG_PHYSICAL, 0);
                            if (phys > 1e-3f) {
                                d2_scene_record_damage(out, t, u_idx, t_idx, D2_DMG_PHYSICAL, phys, ord->ability);
                                prev_hp[t_idx] = env.heroes[t_idx].hp;
                            }
                            if (is_dummy[t_idx]) {
                                env.heroes[t_idx].hp = env.heroes[t_idx].max_hp;
                                env.heroes[t_idx].alive = 1;
                                prev_hp[t_idx] = env.heroes[t_idx].hp;
                            }
                        }
                    }
                }
            } else if (slot0 >= 0) {
                int handled = d2_hero_registry_cast(&env, &ext, nullptr, u_idx, slot0, tx, ty, t_idx);
                if (!handled) {
                    /* Exact Patch 7.42 fallback for remaining heroes via D2_ABILITY_SPECS_742 */
                    const D2AbilitySpec742 *sp = d2_get_ability_spec_742(hid, slot0);
                    if (sp && sp->target_type != 0u) {
                        int lvl = ext.ability_lvl[u_idx][slot0];
                        if (lvl < 1) lvl = (int)sp->max_level;
                        if (lvl > (int)sp->max_level) lvl = (int)sp->max_level;
                        float raw = sp->damage[lvl - 1];
                        int dt = (sp->damage_type == 1u) ? D2_DMG_PHYSICAL
                               : (sp->damage_type == 3u) ? D2_DMG_PURE : D2_DMG_MAGICAL;
                        if (raw > 0.0f && t_idx >= 0 && t_idx < n_units && env.heroes[t_idx].alive) {
                            d2_hc_deal_hero_damage(&env, &ext, u_idx, t_idx, raw, dt, (int)sp->pierces_bkb);
                        }
                    }
                }
            }

            /* Record any direct damage dealt during cast (enemy targets before self-damage, matching Source 2) */
            int cast_dt = D2_DMG_MAGICAL;
            if (slot0 >= 0) {
                const D2AbilitySpec742 *sp = d2_get_ability_spec_742(hid, slot0);
                if (sp && sp->damage_type == 1u) cast_dt = D2_DMG_PHYSICAL;
                else if (sp && sp->damage_type == 3u) cast_dt = D2_DMG_PURE;
            }
            for (int pass = 0; pass < 2; ++pass) {
                for (int i = 0; i < n_units; ++i) {
                    if ((pass == 0 && i == u_idx) || (pass == 1 && i != u_idx)) continue;
                    float delta = prev_hp[i] - env.heroes[i].hp;
                    if (delta > 1e-3f) {
                        d2_scene_record_damage(out, t, u_idx, i, cast_dt, delta, ord->ability);
                        if (is_dummy[i]) {
                            env.heroes[i].hp = env.heroes[i].max_hp;
                            env.heroes[i].alive = 1;
                        }
                    }
                }
            }

            /* Record newly applied debuffs on targets */
            for (int i = 0; i < n_units; ++i) {
                for (int mi = 0; mi < D2_MAX_MODS_PER_HERO; ++mi) {
                    const D2Modifier *m = &ext.mods[i].mods[mi];
                    if (m->active && std::fabs(m->remaining - m->duration) < 1e-4f && m->duration > 0.0f) {
                        const char *mname = (m->state_mask & D2_STATE_STUNNED) ? "modifier_stunned"
                                          : (m->state_mask & D2_STATE_SILENCED) ? "modifier_silenced"
                                          : (m->state_mask & D2_STATE_ROOTED) ? "modifier_rooted"
                                          : (m->delta_ms_pct < 0.0f) ? "modifier_slow" : "modifier_buff";
                        d2_scene_record_mod(out, t, m->duration, i,
                                            (m->flags & D2_MOD_FLAG_DEBUFF) ? 1 : 0,
                                            m->max_stacks, mname, ord->ability);
                    }
                }
            }

            /* Tag newly spawned linear waves and thinkers with ability name */
            for (int wi = 0; wi < D2_MAX_LINEAR_WAVES; ++wi) {
                if (ext.waves[wi].active && wave_ability[wi][0] == '\0') {
                    d2_copy_cstr(wave_ability[wi], D2_SCENE_NAME_LEN, ord->ability);
                }
            }
            for (int ti = 0; ti < D2_MAX_THINKERS; ++ti) {
                if (ext.thinkers[ti].active && thinker_ability[ti][0] == '\0') {
                    d2_copy_cstr(thinker_ability[ti], D2_SCENE_NAME_LEN, ord->ability);
                }
            }
        }

        /* 3. Advance Linear Waves */
        for (int wi = 0; wi < D2_MAX_LINEAR_WAVES; ++wi) {
            D2LinearWave *w = &ext.waves[wi];
            if (!w->active) continue;
            float spd = std::hypot(w->vx, w->vy);
            w->x += w->vx * D2_DT;
            w->y += w->vy * D2_DT;
            w->traveled += spd * D2_DT;
            float frac = (w->max_dist > 1.0f) ? (w->traveled / w->max_dist) : 1.0f;
            if (frac > 1.0f) frac = 1.0f;
            float rad = w->start_radius + (w->end_radius - w->start_radius) * frac;
            for (int i = 0; i < n_units; ++i) {
                if (!env.heroes[i].alive || env.heroes[i].team == w->team) continue;
                if (w->hit_hero_mask & (1u << i)) continue;
                float dx = env.heroes[i].x - w->x;
                float dy = env.heroes[i].y - w->y;
                if (dx * dx + dy * dy <= rad * rad) {
                    w->hit_hero_mask |= (uint16_t)(1u << i);
                    float dealt = d2_hc_deal_hero_damage(&env, &ext, w->caster_slot, i,
                                                         w->dmg, w->dmg_type, w->pierces_bkb);
                    d2_scene_record_damage(out, t, w->caster_slot, i, w->dmg_type, dealt, wave_ability[wi]);
                    if (w->apply_mod_dur > 0.0f && (w->apply_state_mask != 0u || w->apply_ms_pct != 0.0f)) {
                        D2Modifier wm{};
                        wm.mod_id = w->apply_mod_id ? w->apply_mod_id : 8801u;
                        wm.caster_slot = w->caster_slot;
                        wm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE | (w->pierces_bkb ? D2_MOD_FLAG_PIERCES_BKB : 0u);
                        wm.duration = w->apply_mod_dur;
                        wm.state_mask = w->apply_state_mask;
                        wm.delta_ms_pct = w->apply_ms_pct;
                        if (d2_hc_apply_mod(&env, &ext, i, &wm)) {
                            const char *mn = (wm.state_mask & D2_STATE_STUNNED) ? "modifier_stunned"
                                           : (wm.state_mask & D2_STATE_SILENCED) ? "modifier_silenced"
                                           : (wm.state_mask & D2_STATE_ROOTED) ? "modifier_rooted" : "modifier_slow";
                            d2_scene_record_mod(out, t, wm.duration, i, 1, 1, mn, wave_ability[wi]);
                        }
                    }
                    if (is_dummy[i]) { env.heroes[i].hp = env.heroes[i].max_hp; env.heroes[i].alive = 1; }
                }
            }
            if (w->traveled >= w->max_dist) {
                w->active = 0;
                wave_ability[wi][0] = '\0';
            }
        }

        /* 4. Advance Delayed / Periodic AoE Thinkers */
        for (int ti = 0; ti < D2_MAX_THINKERS; ++ti) {
            D2Thinker *th = &ext.thinkers[ti];
            if (!th->active) continue;
            if (th->delay > 0.0f) {
                th->delay -= D2_DT;
                if (th->delay > 1e-5f) continue;
            }
            bool fire = false;
            if (th->interval <= 0.0f) {
                fire = true;
                th->active = 0;
            } else {
                th->tick_accum += D2_DT;
                if (th->tick_accum + 1e-5f >= th->interval) {
                    th->tick_accum -= th->interval;
                    fire = true;
                }
                th->duration -= D2_DT;
                if (th->duration <= 1e-5f) th->active = 0;
            }
            if (fire) {
                float r2 = th->radius * th->radius;
                for (int i = 0; i < n_units; ++i) {
                    if (!env.heroes[i].alive || env.heroes[i].team == th->team) continue;
                    float dx = env.heroes[i].x - th->x;
                    float dy = env.heroes[i].y - th->y;
                    if (dx * dx + dy * dy <= r2) {
                        float dealt = d2_hc_deal_hero_damage(&env, &ext, th->caster_slot, i,
                                                             th->dmg, th->dmg_type, th->pierces_bkb);
                        d2_scene_record_damage(out, t, th->caster_slot, i, th->dmg_type, dealt, thinker_ability[ti]);
                        if (th->apply_mod_dur > 0.0f && (th->apply_state_mask != 0u || th->apply_ms_pct != 0.0f)) {
                            D2Modifier tm{};
                            tm.mod_id = th->apply_mod_id ? th->apply_mod_id : 8802u;
                            tm.caster_slot = th->caster_slot;
                            tm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE | (th->pierces_bkb ? D2_MOD_FLAG_PIERCES_BKB : 0u);
                            tm.duration = th->apply_mod_dur;
                            tm.state_mask = th->apply_state_mask;
                            tm.delta_ms_pct = th->apply_ms_pct;
                            if (d2_hc_apply_mod(&env, &ext, i, &tm)) {
                                const char *mn = (tm.state_mask & D2_STATE_STUNNED) ? "modifier_stunned"
                                               : (tm.state_mask & D2_STATE_SILENCED) ? "modifier_silenced"
                                               : (tm.state_mask & D2_STATE_ROOTED) ? "modifier_rooted" : "modifier_slow";
                                d2_scene_record_mod(out, t, tm.duration, i, 1, 1, mn, thinker_ability[ti]);
                            }
                        }
                        if (is_dummy[i]) { env.heroes[i].hp = env.heroes[i].max_hp; env.heroes[i].alive = 1; }
                    }
                }
            }
            if (!th->active) thinker_ability[ti][0] = '\0';
        }

        /* 5. Advance Modifier Banks (DoTs / timers) */
        for (int i = 0; i < n_units; ++i) {
            float pd = 0, md = 0, pu = 0, hl = 0;
            d2_mod_tick_bank(&ext.mods[i], D2_DT, &pd, &md, &pu, &hl);
            if (pd > 0.0f) {
                float d = d2_hc_deal_hero_damage(&env, &ext, 0, i, pd, D2_DMG_PHYSICAL, 0);
                d2_scene_record_damage(out, t, 0, i, D2_DMG_PHYSICAL, d, "dot");
            }
            if (md > 0.0f) {
                float d = d2_hc_deal_hero_damage(&env, &ext, 0, i, md, D2_DMG_MAGICAL, 0);
                d2_scene_record_damage(out, t, 0, i, D2_DMG_MAGICAL, d, "dot");
            }
            if (pu > 0.0f) {
                float d = d2_hc_deal_hero_damage(&env, &ext, 0, i, pu, D2_DMG_PURE, 1);
                d2_scene_record_damage(out, t, 0, i, D2_DMG_PURE, d, "dot");
            }
            if (hl > 0.0f) d2_hc_heal(&env, i, hl);
            if (is_dummy[i] && env.heroes[i].hp < env.heroes[i].max_hp) {
                env.heroes[i].hp = env.heroes[i].max_hp;
                env.heroes[i].alive = 1;
            }
        }
    }

    for (int i = 0; i < n_units; ++i) {
        out->final_hp[i] = env.heroes[i].hp;
        out->final_mana[i] = env.heroes[i].mp;
    }
    return 0;
}
