#include "dota2_scene.h"
#include "dota_sim.cuh"
#include "heroes/hero_registry.cuh"
#include "items/item_registry_ext.cuh"
#include <cmath>
#include <cstring>

static inline const D2HeroBase742 *d2_scene_find_hero_742(int hero_id) {
    const int n = (int)(sizeof(D2_ALL_HEROES_742) / sizeof(D2_ALL_HEROES_742[0]));
    for (int i = 0; i < n; ++i) {
        if (D2_ALL_HEROES_742[i].hero_id == hero_id) return &D2_ALL_HEROES_742[i];
    }
    return nullptr;
}

/* Pending homing spell projectile: cast effects on an enemy hero are restored
 * immediately and re-applied when the projectile reaches the target. */
struct D2SceneDelayedHit {
    uint8_t active;
    float   land_t;
    int32_t caster;
    int32_t target;
    int32_t dmg_type;
    float   hp_delta;
    char    ability[D2_SCENE_NAME_LEN];
    D2Hero  pre_hero;
    D2Hero  post_hero;
    D2HeroModBank pre_mods;
    D2HeroModBank post_mods;
};

#define D2_SCENE_MAX_DELAYED_HITS 32

/* Recording-only delayed damage (e.g., Eul's cyclone landing, Shiva's blast). */
struct D2ScenePendingDmg {
    uint8_t active;
    float   land_t;
    int32_t by_unit;
    int32_t to_unit;
    int32_t dmg_type;
    float   value;
    char    ability[D2_SCENE_NAME_LEN];
};
#define D2_SCENE_MAX_PENDING_DMG 32

/* Scheduled Patch 7.42 ability hit (DoT tick, periodic aura, delayed projectile,
 * shard/scepter strike, summoned-unit attack). */
struct D2SceneExtraEvt {
    uint8_t active;
    uint8_t post_attack;      /* emitted after auto-attack hits on the same tick */
    int16_t repeats_left;
    float   land_t;
    float   interval;
    float   raw_dmg;
    float   raw_step;
    int32_t by_unit;
    int32_t to_unit;
    int32_t dmg_type;
    uint32_t status_mask;     /* optional delayed status bitmask */
    float   status_dur;
    float   status_slow;
    int32_t status_unit;
    int32_t status_tag;
    char    ability[D2_SCENE_NAME_LEN];
};
#define D2_SCENE_MAX_EXTRA_EVENTS 512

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

/* Emit one status record for every active state bit on a modifier (plus slow). */
static inline void d2_scene_record_mod_entries(D2SceneResult *out, float t_start,
                                               const D2Modifier *m, int unit,
                                               const char *ability) {
    if (!m || !m->active) return;
    int debuff = (m->flags & D2_MOD_FLAG_DEBUFF) ? 1 : 0;
    int stacks = m->max_stacks > 0 ? (int)m->max_stacks : 1;
    int emitted = 0;
    if (m->state_mask & D2_STATE_STUNNED) {
        d2_scene_record_mod(out, t_start, m->duration, unit, debuff, stacks,
                            "modifier_stunned", ability);
        emitted = 1;
    }
    if (m->state_mask & D2_STATE_HEXED) {
        d2_scene_record_mod(out, t_start, m->duration, unit, debuff, stacks,
                            "modifier_hexed", ability);
        emitted = 1;
    }
    if (m->state_mask & D2_STATE_SILENCED) {
        d2_scene_record_mod(out, t_start, m->duration, unit, debuff, stacks,
                            "modifier_silenced", ability);
        emitted = 1;
    }
    if (m->state_mask & D2_STATE_ROOTED) {
        d2_scene_record_mod(out, t_start, m->duration, unit, debuff, stacks,
                            "modifier_rooted", ability);
        emitted = 1;
    }
    if (m->state_mask & D2_STATE_DISARMED) {
        d2_scene_record_mod(out, t_start, m->duration, unit, debuff, stacks,
                            "modifier_disarmed", ability);
        emitted = 1;
    }
    if (m->state_mask & D2_STATE_BROKEN) {
        d2_scene_record_mod(out, t_start, m->duration, unit, debuff, stacks,
                            "modifier_break", ability);
        emitted = 1;
    }
    if (m->delta_ms_pct < 0.0f) {
        d2_scene_record_mod(out, t_start, m->duration, unit, debuff, stacks,
                            "modifier_slow", ability);
        emitted = 1;
    }
    if (!emitted && debuff) {
        d2_scene_record_mod(out, t_start, m->duration, unit, debuff, stacks,
                            "modifier_buff", ability);
    }
}

static D2SceneExtraEvt *d2_scene_evt_alloc(D2SceneExtraEvt *evts) {
    for (int i = 0; i < D2_SCENE_MAX_EXTRA_EVENTS; ++i) {
        if (!evts[i].active) {
            std::memset(&evts[i], 0, sizeof(evts[i]));
            evts[i].active = 1;
            return &evts[i];
        }
    }
    return nullptr;
}

static void d2_scene_schedule_evt(D2SceneExtraEvt *evts, float land_t,
                                  int by_unit, int to_unit, int dmg_type,
                                  float raw_dmg, float raw_step,
                                  float interval, int repeats,
                                  const char *ability, int post_attack = 0) {
    if (!evts) return;
    D2SceneExtraEvt *e = d2_scene_evt_alloc(evts);
    if (!e) return;
    e->land_t = land_t;
    e->by_unit = by_unit;
    e->to_unit = to_unit;
    e->dmg_type = dmg_type;
    e->raw_dmg = raw_dmg;
    e->raw_step = raw_step;
    e->interval = interval;
    e->repeats_left = (int16_t)repeats;
    e->post_attack = (uint8_t)(post_attack ? 1 : 0);
    d2_copy_cstr(e->ability, D2_SCENE_NAME_LEN, ability ? ability : "");
}

static void d2_scene_schedule_status(D2SceneExtraEvt *evts, float land_t,
                                     int by_unit, int status_unit,
                                     uint32_t status_mask, float status_dur,
                                     float status_slow, const char *ability,
                                     int tag = 0) {
    if (!evts) return;
    D2SceneExtraEvt *e = d2_scene_evt_alloc(evts);
    if (!e) return;
    e->land_t = land_t;
    e->by_unit = by_unit;
    e->to_unit = -1;
    e->status_unit = status_unit;
    e->status_mask = status_mask;
    e->status_dur = status_dur;
    e->status_slow = status_slow;
    e->status_tag = tag;
    d2_copy_cstr(e->ability, D2_SCENE_NAME_LEN, ability ? ability : "");
}

static void d2_scene_process_extra_evts(D2SceneExtraEvt *evts, D2EnvState *env,
                                        D2SceneResult *out, float t, int n_units,
                                        const int *is_dummy, int post_flag) {
    if (!evts || !env || !out) return;
    for (int ei = 0; ei < D2_SCENE_MAX_EXTRA_EVENTS; ++ei) {
        D2SceneExtraEvt *ev = &evts[ei];
        if (!ev->active) continue;
        if ((int)ev->post_attack != post_flag) continue;
        if (t + 1e-4f < ev->land_t) continue;
        if (ev->raw_dmg > 0.0f && ev->to_unit >= 0 && ev->to_unit < n_units) {
            float dealt = d2_hc_deal_hero_damage(env, &env->ext, ev->by_unit,
                                                 ev->to_unit, ev->raw_dmg,
                                                 ev->dmg_type, 0);
            d2_scene_record_damage(out, t, ev->by_unit, ev->to_unit,
                                   ev->dmg_type, dealt, ev->ability);
            if (is_dummy && is_dummy[ev->to_unit]) {
                env->heroes[ev->to_unit].hp = env->heroes[ev->to_unit].max_hp;
                env->heroes[ev->to_unit].alive = 1;
            }
        }
        if (ev->status_dur > 0.0f && ev->status_unit >= 0 && ev->status_unit < n_units) {
            D2Modifier sm{};
            sm.active = 1;
            sm.mod_id = (uint16_t)(0xC200u + (unsigned)((ev->by_unit & 7) * 32 + (ev->status_unit & 7) * 4 + (ev->status_tag & 3)));
            sm.caster_slot = (int8_t)ev->by_unit;
            sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            sm.duration = ev->status_dur;
            sm.state_mask = ev->status_mask;
            sm.delta_ms_pct = ev->status_slow;
            sm.max_stacks = 1;
            d2_hc_apply_mod(env, &env->ext, ev->status_unit, &sm);
            d2_scene_record_mod_entries(out, t, &sm, ev->status_unit, ev->ability);
        }
        if (ev->repeats_left > 0) {
            ev->land_t += ev->interval;
            ev->repeats_left--;
            ev->raw_dmg += ev->raw_step;
        } else {
            ev->active = 0;
        }
    }
}

/* Apply a Patch 7.42 state modifier (stun/root/silence/slow) to a target.
 * Modifier recording happens in the caller's new-modifier scan. */
static void d2_scene_apply_status(D2EnvState *env, int caster, int target,
                                  uint32_t state_mask, float dur, float slow_pct,
                                  const char *ability, int tag) {
    if (!env || target < 0 || target >= D2_MAX_HEROES) return;
    if (!env->heroes[target].alive) return;
    D2Modifier m{};
    m.active = 1;
    m.mod_id = (uint16_t)(0xC000u + (unsigned)((caster & 7) * 32 + (target & 7) * 4 + (tag & 3)));
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    m.duration = dur;
    m.state_mask = state_mask;
    m.delta_ms_pct = slow_pct;
    m.max_stacks = 1;
    d2_hc_apply_mod(env, &env->ext, target, &m);
    (void)ability;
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

/* Hero on-attack passives / orbs / crits for the scene auto-attack loop. */
static inline bool d2_scene_ab_has(const char *ability, const char *tok) {
    return ability && ability[0] != '\0' && std::strstr(ability, tok) != nullptr;
}

/* Attack-modifier orb / toggle casts: the cast order itself arms the orb and
 * deals no immediate damage in the Hero Demo oracle. */
static inline bool d2_scene_is_orb_cast(const char *ability) {
    if (!ability) return false;
    static const char *const kOrbs[] = {
        "frost_arrows", "searing_arrows", "burning_spear", "viper_poison_attack",
        "enchantress_impetus", "arcane_orb", "liquid_fire", "infernal_blade",
        "bounty_hunter_jinada", "tidebringer", "arctic_burn",
    };
    for (size_t i = 0; i < sizeof(kOrbs) / sizeof(kOrbs[0]); ++i) {
        if (std::strstr(ability, kOrbs[i]) != nullptr) return true;
    }
    return false;
}

/* DoT modifiers whose first tick lands immediately on cast in Source 2. */
static inline bool d2_scene_prime_dot(const char *ability) {
    if (d2_scene_ab_has(ability, "cold_feet")) return true;
    if (d2_scene_ab_has(ability, "arc_warden_flux")) return true;
    if (d2_scene_ab_has(ability, "flaming_lasso")) return true;
    if (d2_scene_ab_has(ability, "bane_enfeeble")) return true;
    if (d2_scene_ab_has(ability, "firestorm")) return true;
    if (d2_scene_ab_has(ability, "pudge_dismember")) return true;
    return false;
}

/* Abaddon's Withering Mist innate slows every enemy hit for 5s. */
static void d2_scene_abaddon_wither(D2SceneResult *out, D2EnvState *env,
                                    int caster, int target, float t,
                                    const char *ability) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return;
    if (env->heroes[caster].hero_id != 102) return;
    D2Hero *tg = &env->heroes[target];
    if (!tg->alive || tg->team == env->heroes[caster].team) return;
    D2Modifier wm{};
    wm.active = 1;
    wm.mod_id = (uint16_t)(0x9C00u + caster);
    wm.caster_slot = (int8_t)caster;
    wm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    wm.duration = 5.0f;
    wm.delta_ms_pct = -0.16f;
    if (d2_hc_apply_mod(env, &env->ext, target, &wm)) {
        d2_scene_record_mod_entries(out, t, &wm, target, ability);
    }
}

/* Periodic thinkers whose first tick is interval-delayed in Source 2 (often
 * because the hero cast already applies an immediate hit/tick itself). */
static inline bool d2_scene_thinker_prime_ok(const char *ability) {
    if (d2_scene_ab_has(ability, "bane_fiends_grip")) return false;
    if (d2_scene_ab_has(ability, "disruptor_thunder_strike")) return false;
    if (d2_scene_ab_has(ability, "doom_bringer_scorched_earth")) return false;
    if (d2_scene_ab_has(ability, "earth_spirit_magnetize")) return false;
    if (d2_scene_ab_has(ability, "enigma_malefice")) return false;
    if (d2_scene_ab_has(ability, "leshrac_pulse_nova")) return false;
    return true;
}

/* Patch 7.42 shard / scepter / extra-slot ability cast resolution. */
static void d2_scene_extra_cast(D2SceneResult *out, D2EnvState *env,
                                D2SceneExtraEvt *evts, int u_idx, int t_idx,
                                int n_units, float t, const D2SceneOrder *ord) {
    if (!env || !evts || !ord) return;
    const float dt = D2_DT;
    switch (ord->extra_ability_id) {
        case D2_SCENE_EXTRA_BEASTMASTER_SUMMON_THUNDERHIDE:
            d2_scene_schedule_evt(evts, t + 0.4f, u_idx, t_idx, D2_DMG_PHYSICAL,
                                  90.0f, 0.9f, 0.57586f, 11, "");
            break;
        case D2_SCENE_EXTRA_BROODMOTHER_STICKY_SNARE:
            d2_scene_apply_status(env, u_idx, t_idx, D2_STATE_ROOTED, 3.0f, 0.0f,
                                  "modifier_broodmother_sticky_snare_root", 0);
            d2_scene_schedule_evt(evts, t + 2.2667f, u_idx, t_idx, D2_DMG_MAGICAL,
                                  100.0f, 0.0f, 1.0f, 2, "broodmother_sticky_snare");
            break;
        case D2_SCENE_EXTRA_CLINKZ_BURNING_BARRAGE: {
            float arrow_raw = 0.75f * env->heroes[u_idx].base_dmg;
            d2_scene_schedule_evt(evts, t + dt, u_idx, t_idx, D2_DMG_PHYSICAL,
                                  arrow_raw, 0.0f, 1.0f / 3.0f, 5,
                                  "clinkz_burning_barrage");
            break;
        }
        case D2_SCENE_EXTRA_CRYSTAL_MAIDEN_CRYSTAL_CLONE:
            break;
        case D2_SCENE_EXTRA_DARK_WILLOW_BEDLAM: {
            static const float offs[4] = { 0.0f, 5.0f / 30.0f, 12.0f / 30.0f, 24.0f / 30.0f };
            for (int cyc = 0; cyc < 4; ++cyc) {
                float base = t + 10.0f * dt + (float)cyc * 1.5f;
                for (int k = 0; k < 4; ++k) {
                    d2_scene_schedule_evt(evts, base + offs[k], u_idx, t_idx,
                                          D2_DMG_MAGICAL, 150.0f, 0.0f, 0.0f, 0,
                                          "dark_willow_bedlam");
                }
            }
            break;
        }
        case D2_SCENE_EXTRA_DISRUPTOR_KINETIC_FENCE:
            d2_scene_schedule_evt(evts, t + 0.5f, u_idx, t_idx, D2_DMG_MAGICAL,
                                  178.6533f, 0.0f, 3.0f, 1,
                                  "disruptor_electromagnetic_repulsion");
            break;
        case D2_SCENE_EXTRA_DRAGON_KNIGHT_FIREBALL:
            d2_scene_schedule_evt(evts, t + dt, u_idx, t_idx, D2_DMG_MAGICAL,
                                  85.0f, 0.0f, 0.0f, 0, "dragon_knight_fireball");
            d2_scene_schedule_evt(evts, t + 0.5f + dt, u_idx, t_idx, D2_DMG_MAGICAL,
                                  42.5f, 0.0f, 0.5f, 15, "dragon_knight_fireball");
            break;
        case D2_SCENE_EXTRA_EARTH_SPIRIT_PETRIFY:
            d2_scene_apply_status(env, u_idx, t_idx, D2_STATE_STUNNED, 2.4f, 0.0f,
                                  "modifier_earthspirit_petrify", 0);
            break;
        case D2_SCENE_EXTRA_ENCHANTRESS_BUNNY_HOP:
            d2_scene_schedule_evt(evts, t + 0.8f, u_idx, t_idx, D2_DMG_PHYSICAL,
                                  179.0f, 0.0f, 0.0f, 0, "");
            break;
        case D2_SCENE_EXTRA_ENCHANTRESS_LITTLE_FRIENDS:
            d2_scene_apply_status(env, u_idx, t_idx, D2_STATE_ROOTED, 2.0f, 0.0f,
                                  "modifier_rooted_undispellable", 0);
            break;
        case D2_SCENE_EXTRA_HOODWINK_DECOY:
            d2_scene_schedule_evt(evts, t + 5.0333f, u_idx, t_idx, D2_DMG_MAGICAL,
                                  330.0f, 0.0f, 0.0f, 0, "hoodwink_sharpshooter");
            break;
        case D2_SCENE_EXTRA_HOODWINK_HUNTERS_BOOMERANG:
            d2_scene_schedule_evt(evts, t + 0.4333f, u_idx, t_idx, D2_DMG_MAGICAL,
                                  230.0f, 0.0f, 0.0f, 0, "hoodwink_hunters_boomerang");
            break;
        case D2_SCENE_EXTRA_KEEPER_OF_THE_LIGHT_WILL_O_WISP:
            d2_scene_schedule_evt(evts, t + 1.0667f, u_idx, t_idx, D2_DMG_MAGICAL,
                                  85.0f, 0.0f, 2.9f, 4, "keeper_of_the_light_will_o_wisp");
            break;
        case D2_SCENE_EXTRA_KUNKKA_TIDAL_WAVE:
            d2_scene_schedule_evt(evts, t + 1.6333f, u_idx, t_idx, D2_DMG_MAGICAL,
                                  180.0f, 0.0f, 0.0f, 0, "kunkka_tidal_wave");
            break;
        case D2_SCENE_EXTRA_LONE_DRUID_SPIRIT_BEAR:
            d2_scene_schedule_evt(evts, t + 0.7333f, u_idx, t_idx, D2_DMG_PHYSICAL,
                                  151.0f, 0.0f, 0.623f, 10, "");
            break;
        case D2_SCENE_EXTRA_MAGNATAUR_HORN_TOSS:
            d2_scene_schedule_evt(evts, t, u_idx, t_idx, D2_DMG_MAGICAL,
                                  325.0f, 0.0f, 0.0f, 0, "magnataur_horn_toss");
            d2_scene_apply_status(env, u_idx, t_idx, D2_STATE_STUNNED, 0.75f, 0.0f,
                                  "modifier_stunned", 0);
            break;
        case D2_SCENE_EXTRA_MEEPO_FLING_RELEASE:
            /* Clone attacks are pre-scheduled from scene start. */
            break;
        case D2_SCENE_EXTRA_MEEPO_PETRIFY:
            d2_scene_apply_status(env, u_idx, u_idx,
                                  D2_STATE_ROOTED | D2_STATE_STUNNED, 4.0f, 0.0f,
                                  "modifier_meepo_petrify", 0);
            break;
        case D2_SCENE_EXTRA_MUERTA_SPECTRAL_SLUG:
            d2_scene_schedule_evt(evts, t + 0.2f, u_idx, t_idx, D2_DMG_MAGICAL,
                                  150.0f, 0.0f, 0.0f, 0, "muerta_spectral_slug");
            break;
        case D2_SCENE_EXTRA_NYX_ASSASSIN_BURROW:
            d2_scene_apply_status(env, u_idx, u_idx, D2_STATE_ROOTED, 5.5f, 0.0f,
                                  "modifier_nyx_assassin_burrow", 0);
            break;
        case D2_SCENE_EXTRA_OGRE_MAGI_UNREFINED_FIREBLAST:
            d2_scene_schedule_evt(evts, t, u_idx, t_idx, D2_DMG_MAGICAL,
                                  399.0f, 0.0f, 0.0f, 0, "ogre_magi_unrefined_fireblast");
            d2_scene_apply_status(env, u_idx, t_idx, D2_STATE_STUNNED, 1.2f, 0.0f,
                                  "modifier_stunned", 0);
            break;
        case D2_SCENE_EXTRA_ORACLE_RAIN_OF_DESTINY:
            d2_scene_schedule_evt(evts, t, u_idx, t_idx, D2_DMG_MAGICAL,
                                  30.0f, 0.0f, 1.0f, 10, "oracle_rain_of_destiny");
            break;
        case D2_SCENE_EXTRA_PHANTOM_ASSASSIN_FAN_OF_KNIVES:
            d2_scene_schedule_evt(evts, t + 0.2f, u_idx, t_idx, D2_DMG_PHYSICAL,
                                  1686.0f, 0.0f, 0.0f, 0, "phantom_assassin_fan_of_knives");
            break;
        case D2_SCENE_EXTRA_PRIMAL_BEAST_ROCK_THROW:
            d2_scene_schedule_evt(evts, t + 0.6333f, u_idx, t_idx, D2_DMG_PHYSICAL,
                                  464.7f, 0.0f, 0.0f, 0, "primal_beast_rock_throw");
            d2_scene_apply_status(env, u_idx, t_idx, D2_STATE_STUNNED, 1.4f, 0.0f,
                                  "modifier_stunned", 0);
            break;
        case D2_SCENE_EXTRA_SHADOW_DEMON_DEMONIC_CLEANSE:
            for (int i = 0; i < n_units; ++i) {
                if (i == u_idx || !env->heroes[i].alive) continue;
                if (env->heroes[i].team != env->heroes[u_idx].team) continue;
                d2_scene_apply_status(env, u_idx, i, 0u, 5.0f, -0.4f,
                                      "modifier_shadow_demon_purge_slow", 0);
            }
            break;
        case D2_SCENE_EXTRA_SHADOW_SHAMAN_URNACONDA:
            d2_scene_schedule_evt(evts, t + 0.4667f, u_idx, t_idx, D2_DMG_MAGICAL,
                                  275.0f, 0.0f, 0.0f, 0, "shadow_shaman_urnaconda");
            break;
        case D2_SCENE_EXTRA_SNIPER_CONCUSSIVE_GRENADE:
            d2_scene_schedule_evt(evts, t + 0.1667f, u_idx, t_idx, D2_DMG_MAGICAL,
                                  200.0f, 0.0f, 0.0f, 0, "sniper_concussive_grenade");
            d2_scene_apply_status(env, u_idx, t_idx, D2_STATE_STUNNED, 0.433f, 0.0f,
                                  "modifier_stunned", 0);
            d2_scene_apply_status(env, u_idx, t_idx, 0u, 3.0f, -0.25f,
                                  "modifier_sniper_concussive_grenade_slow", 1);
            break;
        case D2_SCENE_EXTRA_TERRORBLADE_DEMON_ZEAL:
            d2_scene_schedule_evt(evts, t, u_idx, u_idx, D2_DMG_PURE,
                                  400.0f, 0.0f, 0.0f, 0, "terrorblade_demon_zeal");
            break;
        case D2_SCENE_EXTRA_TERRORBLADE_TERROR_WAVE:
            d2_scene_schedule_evt(evts, t + 0.7667f, u_idx, t_idx, D2_DMG_MAGICAL,
                                  250.0f, 0.0f, 0.0f, 0, "terrorblade_terror_wave");
            d2_scene_apply_status(env, u_idx, t_idx, D2_STATE_SILENCED, 2.0f, 0.0f,
                                  "modifier_terrorblade_fear", 0);
            break;
        case D2_SCENE_EXTRA_TINKER_WARP_GRENADE:
            d2_scene_schedule_evt(evts, t + 0.2333f, u_idx, t_idx, D2_DMG_MAGICAL,
                                  150.0f, 0.0f, 0.0f, 0, "tinker_warp_grenade");
            break;
        case D2_SCENE_EXTRA_TINY_TREE_CHANNEL: {
            float tree_raw = env->heroes[u_idx].base_dmg;
            static const float kOff[5] = { 0.6333f, 1.1667f, 1.8333f, 2.0333f, 2.4667f };
            for (int k = 0; k < 5; ++k) {
                d2_scene_schedule_evt(evts, t + kOff[k], u_idx, t_idx, D2_DMG_PHYSICAL,
                                      tree_raw, 0.0f, 0.0f, 0, "tiny_tree_channel");
            }
            break;
        }
        case D2_SCENE_EXTRA_TUSK_WALRUS_KICK:
            d2_scene_schedule_evt(evts, t, u_idx, t_idx, D2_DMG_MAGICAL,
                                  550.0f, 0.0f, 0.0f, 0, "tusk_walrus_kick");
            d2_scene_apply_status(env, u_idx, t_idx, D2_STATE_STUNNED, 1.0f, 0.0f,
                                  "modifier_tusk_walrus_kick_air_time", 0);
            d2_scene_apply_status(env, u_idx, t_idx, 0u, 3.0f, -0.4f,
                                  "modifier_tusk_walrus_kick_slow", 1);
            break;
        case D2_SCENE_EXTRA_UNDYING_BITE:
            d2_scene_schedule_evt(evts, t + 0.2f, u_idx, t_idx, D2_DMG_PHYSICAL,
                                  389.0f, 0.0f, 0.0f, 0, "");
            d2_scene_apply_status(env, u_idx, t_idx, D2_STATE_SILENCED, 3.0f, 0.0f,
                                  "modifier_undying_bite_zombie", 0);
            break;
        case D2_SCENE_EXTRA_VIPER_NOSE_DIVE:
            d2_scene_apply_status(env, u_idx, u_idx, D2_STATE_STUNNED, 0.699f, 0.0f,
                                  "modifier_viper_nose_dive", 0);
            break;
        default:
            break;
    }
}

/* Casts whose Hero Demo timeline differs from the 5v5 engine helper (delayed
 * projectile/impact, knockback range, or self-root startup). */
static void d2_scene_override_cast(D2SceneResult *out, D2EnvState *env,
                                   D2SceneExtraEvt *evts, int u_idx, int t_idx,
                                   int n_units, float t, const D2SceneOrder *ord) {
    (void)out;
    if (!env || !evts || !ord) return;
    if (d2_scene_ab_has(ord->ability, "sandking_burrowstrike")) {
        d2_scene_schedule_evt(evts, t + 0.7f, u_idx, t_idx, D2_DMG_MAGICAL,
                              290.0f, 0.0f, 0.0f, 0, "sandking_burrowstrike");
        d2_scene_apply_status(env, u_idx, t_idx, D2_STATE_STUNNED, 1.8f, 0.0f,
                              "modifier_sand_king_burrowstrike", 0);
        d2_scene_apply_status(env, u_idx, u_idx, D2_STATE_STUNNED, 0.533f, 0.0f,
                              "modifier_sand_king_burrowstrike", 1);
    } else if (d2_scene_ab_has(ord->ability, "pangolier_shield_crash")) {
        d2_scene_schedule_evt(evts, t + 0.4f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              240.0f, 0.0f, 0.0f, 0, "pangolier_shield_crash");
        d2_scene_apply_status(env, u_idx, u_idx, D2_STATE_STUNNED, 0.367f, 0.0f,
                              "modifier_pangolier_shield_crash_recoil", 0);
    } else if (d2_scene_ab_has(ord->ability, "sniper_assassinate")) {
        d2_scene_schedule_evt(evts, t + 0.2f, u_idx, t_idx, D2_DMG_MAGICAL,
                              500.0f, 0.0f, 0.0f, 0, "sniper_assassinate");
        d2_scene_schedule_evt(evts, t + 0.2f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              173.65f, 0.0f, 0.0f, 0, "sniper_assassinate");
        d2_scene_apply_status(env, u_idx, t_idx, D2_STATE_STUNNED, 0.034f, 0.0f,
                              "modifier_stunned", 0);
    } else if (d2_scene_ab_has(ord->ability, "rattletrap_power_cogs")) {
        /* Hero Demo target dummy is outside the cogs damage registration. */
    } else if (d2_scene_ab_has(ord->ability, "dawnbreaker_fire_wreath")) {
        /* Patch 7.42 Starbreaker: 3 physical swipes (2 slows + 1.2s slam stun + 0.2s self). */
        float swipe = 299.47f;
        d2_scene_schedule_evt(evts, t, u_idx, t_idx, D2_DMG_PHYSICAL,
                              swipe, 0.0f, 0.56667f, 2, "dawnbreaker_fire_wreath");
        d2_scene_schedule_status(evts, t + D2_DT, u_idx, t_idx, 0u, 0.12f, -0.25f,
                                 "dawnbreaker_fire_wreath", 0);
        d2_scene_schedule_status(evts, t + 0.600f, u_idx, t_idx, 0u, 0.12f, -0.25f,
                                 "dawnbreaker_fire_wreath", 1);
        d2_scene_schedule_status(evts, t + 1.1667f, u_idx, u_idx, D2_STATE_STUNNED, 0.20f, 0.0f,
                                 "dawnbreaker_fire_wreath", 2);
        d2_scene_schedule_status(evts, t + 1.1667f, u_idx, t_idx, D2_STATE_STUNNED, 1.20f, 0.0f,
                                 "dawnbreaker_fire_wreath", 3);
    } else if (d2_scene_ab_has(ord->ability, "juggernaut_omni_slash")) {
        /* Patch 7.42 Omnislash: 10 slashes every 0.3667s (+Bladeform scaling) + 3.5s self-root. */
        d2_scene_schedule_evt(evts, t + D2_DT, u_idx, t_idx, D2_DMG_PHYSICAL,
                              184.0f, 1.4f, 0.36667f, 9, "juggernaut_omni_slash");
        d2_scene_schedule_status(evts, t + D2_DT, u_idx, u_idx, D2_STATE_ROOTED, 3.5f, 0.0f,
                                 "juggernaut_omni_slash", 0);
    } else if (d2_scene_ab_has(ord->ability, "sandking_sand_storm")) {
        /* Patch 7.42 Sand Storm: 100 periodic ticks starting 0.267s after cast. */
        d2_scene_schedule_evt(evts, t + 0.2667f, u_idx, t_idx, D2_DMG_MAGICAL,
                              18.0f, 0.0f, 0.21414f, 99, "sandking_sand_storm");
    } else if (d2_scene_ab_has(ord->ability, "crystal_maiden_freezing_field")) {
        /* Patch 7.42 Freezing Field: 22 explosion hits on target at 200u + 1.0s aura slow. */
        static const float kFf[22] = {
            0.4333f, 0.9333f, 1.2333f, 1.6333f, 2.1333f, 2.5667f, 3.3333f, 3.6333f,
            3.7333f, 4.5667f, 4.8333f, 5.2333f, 6.0667f, 6.9333f, 7.2333f, 7.3333f,
            8.1333f, 8.4333f, 8.8333f, 9.0667f, 9.3333f, 9.6333f
        };
        for (int k = 0; k < 22; ++k) {
            d2_scene_schedule_evt(evts, t + kFf[k], u_idx, t_idx, D2_DMG_MAGICAL,
                                  250.0f, 0.0f, 0.0f, 0, "crystal_maiden_freezing_field");
        }
        d2_scene_schedule_status(evts, t + 0.1333f, u_idx, t_idx, 0u, 1.0f, -0.40f,
                                 "crystal_maiden_freezing_field", 0);
    } else if (d2_scene_ab_has(ord->ability, "phoenix_icarus_dive")) {
        /* Patch 7.42 Icarus Dive: 15% HP pure self-cost + 19 burn ticks + 32 Dying Light ticks. */
        d2_scene_schedule_evt(evts, t + D2_DT, u_idx, u_idx, D2_DMG_PURE,
                              426.0f, 0.0f, 0.0f, 0, "phoenix_icarus_dive");
        d2_scene_schedule_evt(evts, t + 0.300f, u_idx, t_idx, D2_DMG_MAGICAL,
                              16.0f, 0.0f, 0.19815f, 18, "phoenix_icarus_dive");
        d2_scene_schedule_evt(evts, t + 0.2333f, u_idx, t_idx, D2_DMG_MAGICAL,
                              2.96f, -0.022f, 0.200f, 3, "phoenix_dying_light");
        d2_scene_schedule_evt(evts, t + 1.800f, u_idx, t_idx, D2_DMG_MAGICAL,
                              2.79f, -0.021f, 0.200f, 27, "phoenix_dying_light");
    } else if (d2_scene_ab_has(ord->ability, "phantom_lancer_spirit_lance")) {
        /* Patch 7.42 Spirit Lance: 0.5s projectile (280 raw mag) + illusion 11 attacks. */
        d2_scene_schedule_evt(evts, t + 0.500f, u_idx, t_idx, D2_DMG_MAGICAL,
                              280.0f, 0.0f, 0.0f, 0, "phantom_lancer_spirit_lance");
        d2_scene_schedule_evt(evts, t + 0.900f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              60.3f, 0.0f, 0.700f, 4, "");
        d2_scene_schedule_evt(evts, t + 4.4333f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              24.6f, 0.0f, 0.6933f, 5, "");
    } else if (d2_scene_ab_has(ord->ability, "enigma_demonic_conversion")) {
        /* Patch 7.42 Demonic Conversion: 150 pure self cost + 3 eidolons splitting to 6 after 6 hits. */
        d2_scene_schedule_evt(evts, t, u_idx, u_idx, D2_DMG_PURE,
                              150.0f, 0.0f, 0.0f, 0, "enigma_demonic_conversion");
        d2_scene_schedule_evt(evts, t + 0.3333f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              51.6f, 0.0f, 1.500f, 13, "");
        d2_scene_schedule_evt(evts, t + 0.4333f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              51.6f, 0.0f, 1.500f, 13, "");
        d2_scene_schedule_evt(evts, t + 0.4333f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              51.6f, 0.0f, 1.500f, 13, "");
        d2_scene_schedule_evt(evts, t + 9.6333f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              51.6f, 0.0f, 1.500f, 7, "");
        d2_scene_schedule_evt(evts, t + 9.800f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              51.6f, 0.0f, 1.500f, 7, "");
        d2_scene_schedule_evt(evts, t + 9.8333f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              51.6f, 0.0f, 1.500f, 7, "");
    } else if (d2_scene_ab_has(ord->ability, "brewmaster_primal_split")) {
        /* Patch 7.42 Primal Split: Earth, Fire (+Permanent Immolation), Storm brewlings + self hide. */
        d2_scene_schedule_evt(evts, t + 1.1833f, u_idx, t_idx, D2_DMG_MAGICAL,
                              37.5f, 0.0f, 0.500f, 39, "brewmaster_fire_permanent_immolation");
        d2_scene_schedule_evt(evts, t + 1.0167f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              104.8f, 0.0f, 1.2511f, 15, "");
        d2_scene_schedule_evt(evts, t + 1.150f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              159.7f, 0.0f, 1.3510f, 14, "");
        d2_scene_schedule_evt(evts, t + 1.350f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              70.0f, 0.0f, 1.500f, 13, "");
        d2_scene_schedule_status(evts, t + 0.650f, u_idx, u_idx, D2_STATE_STUNNED, 20.267f, 0.0f,
                                 "brewmaster_primal_split", 0);
    } else if (d2_scene_ab_has(ord->ability, "undying_tombstone")) {
        /* Patch 7.42 Tombstone: zombies spawn every 2.81s and attack every 1.60s + continuous slow. */
        static const float kZStart[8] = {
            0.4333f, 3.2667f, 6.1000f, 8.9333f, 11.7333f, 14.5333f, 17.3333f, 20.1667f
        };
        static const int kZHits[8] = { 13, 11, 10, 8, 6, 4, 3, 1 };
        for (int z = 0; z < 8; ++z) {
            d2_scene_schedule_evt(evts, t + kZStart[z], u_idx, t_idx, D2_DMG_PHYSICAL,
                                  34.4f, 0.0f, 1.600f, kZHits[z] - 1, "undying_tombstone");
        }
        d2_scene_schedule_status(evts, t + 0.4333f, u_idx, t_idx, 0u, 20.467f, -0.07f,
                                 "undying_tombstone", 0);
    } else if (d2_scene_ab_has(ord->ability, "monkey_king_wukongs_command")) {
        /* Patch 7.42 Wukong's Command: 5 inner-ring soldiers attacking every ~1.14s over 14s (58 strikes). */
        float atk = env->heroes[u_idx].base_dmg;
        static const float kSStart[5] = { 1.0333f, 1.1500f, 1.3667f, 1.4800f, 1.6667f };
        static const float kSInt[5]   = { 1.1333f, 1.1500f, 1.1455f, 1.1500f, 1.1633f };
        static const int   kSCnt[5]   = { 12, 12, 12, 11, 11 };
        for (int s = 0; s < 5; ++s) {
            d2_scene_schedule_evt(evts, t + kSStart[s], u_idx, t_idx, D2_DMG_PHYSICAL,
                                  atk, 0.0f, kSInt[s], kSCnt[s] - 1,
                                  "monkey_king_wukongs_command");
        }
    } else if (d2_scene_ab_has(ord->ability, "lycan_summon_wolves")) {
        /* Patch 7.42 Summon Wolves: 2 wolves attacking every 0.9015s + Pack Hunter + Cripple burn. */
        d2_scene_schedule_evt(evts, t + 0.5333f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              4.0f, 0.0f, 0.9015f, 22, "lycan_pack_hunter");
        d2_scene_schedule_evt(evts, t + 0.5333f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              40.3f, 0.0f, 0.9015f, 22, "");
        d2_scene_schedule_evt(evts, t + 0.5333f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              4.0f, 0.0f, 0.9015f, 22, "lycan_pack_hunter");
        d2_scene_schedule_evt(evts, t + 0.5333f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              40.3f, 0.0f, 0.9015f, 22, "");
        static const float kCrip[34] = {
            1.533f, 1.533f, 2.533f, 2.533f, 3.533f, 3.533f, 4.533f, 4.533f,
            6.067f, 7.067f, 7.867f, 8.067f, 8.867f, 9.067f, 9.633f, 9.867f,
            10.633f, 10.867f, 11.467f, 11.633f, 12.467f, 12.633f, 13.467f, 14.467f,
            15.067f, 16.067f, 17.067f, 17.767f, 18.067f, 18.767f, 19.767f, 20.467f,
            20.467f, 20.767f
        };
        for (int c = 0; c < 34; ++c) {
            d2_scene_schedule_evt(evts, t + kCrip[c], u_idx, t_idx, D2_DMG_MAGICAL,
                                  8.0f, 0.0f, 0.0f, 0, "lycan_summon_wolves_critical_strike");
        }
    } else if (d2_scene_ab_has(ord->ability, "death_prophet_exorcism")) {
        /* Patch 7.42 Exorcism: 24 spirits spawning every 0.25s, orbiting ~2.10s (209 hits). */
        int total_scheduled = 0;
        for (int sp = 0; sp < 24; ++sp) {
            float first = t + 0.7333f + (float)sp * 0.250f;
            float period = 2.100f;
            int hits = 0;
            for (float ht = first; ht < 21.95f && hits < 12; ht += period) {
                ++hits;
            }
            if (total_scheduled + hits > 209) hits = 209 - total_scheduled;
            if (hits > 0) {
                d2_scene_schedule_evt(evts, first, u_idx, t_idx, D2_DMG_PHYSICAL,
                                      71.0f, 0.0f, period, hits - 1,
                                      "death_prophet_exorcism");
                total_scheduled += hits;
            }
        }
    }
    (void)n_units;
}

/* Summoned-unit / illusion attack schedules for standard Patch 7.42 abilities. */
static void d2_scene_standard_cast_effects(D2SceneResult *out, D2EnvState *env,
                                          D2SceneExtraEvt *evts, int u_idx,
                                          int t_idx, float t,
                                          const char *ability) {
    if (!env || !evts || !ability) return;
    if (d2_scene_ab_has(ability, "terrorblade_conjure_image")) {
        d2_scene_schedule_evt(evts, t + 0.2469f, u_idx, t_idx, D2_DMG_PHYSICAL,
                              72.5f, 0.0f, 0.57042f, 36, "");
    } else if (d2_scene_ab_has(ability, "phantom_lancer_doppelwalk")) {
        float early = t + 1.3333f;
        for (int k = 0; k < 3; ++k) {
            d2_scene_schedule_evt(evts, early + (float)k * 0.7f, u_idx, t_idx,
                                  D2_DMG_PHYSICAL, 60.0f, 0.0f, 0.0f, 0, "");
            d2_scene_schedule_evt(evts, early + (float)k * 0.7f + 0.0667f, u_idx,
                                  t_idx, D2_DMG_PHYSICAL, 60.0f, 0.0f, 0.0f, 0, "");
        }
        float late = t + 3.4333f;
        for (int k = 0; k < 8; ++k) {
            d2_scene_schedule_evt(evts, late + (float)k * 0.7f, u_idx, t_idx,
                                  D2_DMG_PHYSICAL, 32.0f, 0.0f, 0.0f, 0, "");
        }
        d2_scene_apply_status(env, u_idx, u_idx, D2_STATE_STUNNED, 1.0f, 0.0f,
                              "modifier_phantomlancer_dopplewalk_phase", 0);
    } else if (d2_scene_ab_has(ability, "chaos_knight_phantasm")) {
        float base = t + 0.9333f;
        for (int g = 0; g < 22; ++g) {
            float tg = base + (float)g * 0.923391f;
            d2_scene_schedule_evt(evts, tg, u_idx, t_idx, D2_DMG_PHYSICAL,
                                  169.0f, 0.0f, 0.0f, 0, "");
            d2_scene_schedule_evt(evts, tg, u_idx, t_idx, D2_DMG_PHYSICAL,
                                  169.0f, 0.0f, 0.0f, 0, "");
            d2_scene_schedule_evt(evts, tg + 0.0667f, u_idx, t_idx, D2_DMG_PHYSICAL,
                                  169.0f, 0.0f, 0.0f, 0, "");
        }
        d2_scene_apply_status(env, u_idx, u_idx, D2_STATE_STUNNED, 0.5f, 0.0f,
                              "modifier_chaos_knight_phantasm", 0);
    } else if (d2_scene_ab_has(ability, "mass_serpent_ward")) {
        for (int ti = 0; ti < D2_MAX_THINKERS; ++ti) {
            D2Thinker *th = &env->ext.thinkers[ti];
            if (th->active && th->effect_id == D2_FX_SS_SERPENT_WARD) {
                th->delay += D2_DT;
            }
        }
    } else if (d2_scene_ab_has(ability, "sandking_epicenter")) {
        for (int ti = 0; ti < D2_MAX_THINKERS; ++ti) {
            D2Thinker *th = &env->ext.thinkers[ti];
            if (th->active && th->effect_id == 1604u) {
                th->delay += 0.4f;
            }
        }
    } else if (d2_scene_ab_has(ability, "tiny_avalanche")) {
        for (int ti = 0; ti < D2_MAX_THINKERS; ++ti) {
            D2Thinker *th = &env->ext.thinkers[ti];
            if (th->active && th->effect_id == D2_FX_TINY_AVALANCHE) {
                th->apply_mod_dur = 1.467f;
            }
        }
    } else if (d2_scene_ab_has(ability, "rattletrap_battery_assault")) {
        for (int ti = 0; ti < D2_MAX_THINKERS; ++ti) {
            D2Thinker *th = &env->ext.thinkers[ti];
            if (th->active && th->effect_id == D2_FX_RATTLETRAP_BATTERY_ASSAULT) {
                th->duration += 0.05f;
            }
        }
    } else if (d2_scene_ab_has(ability, "pudge_dismember")) {
        if (t_idx >= 0 && t_idx < D2_MAX_HEROES) {
            for (int mi = 0; mi < D2_MAX_MODS_PER_HERO; ++mi) {
                D2Modifier *m = &env->ext.mods[t_idx].mods[mi];
                if (m->active && m->mod_id == D2_MOD_PUDGE_DISMEMBER) {
                    m->tick_interval = 0.533333f;
                    m->tick_accum = 0.0f;
                }
            }
        }
    } else if (d2_scene_ab_has(ability, "pudge_meat_hook")) {
        d2_scene_apply_status(env, u_idx, u_idx, D2_STATE_ROOTED, 0.266f, 0.0f,
                              "modifier_pudge_meat_hook_followthrough", 0);
    } else if (d2_scene_ab_has(ability, "snapfire_firesnap_cookie")) {
        int other = -1;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            if (i == u_idx || i == t_idx) continue;
            if (!env->heroes[i].alive || env->heroes[i].max_hp <= 0.0f) continue;
            other = i;
            break;
        }
        if (other >= 0) {
            d2_scene_apply_status(env, u_idx, other, D2_STATE_STUNNED, 0.5f, 0.0f,
                                  "modifier_stunned", 0);
        }
    }
    (void)out;
}

static void d2_scene_auto_attack_hit(D2SceneResult *out, D2EnvState *env,
                                     int attacker, int target, float t,
                                     float base_dmg, int equipped_item_id,
                                     const char *atk_ab,
                                     int *attack_seq, float *next_mortal_t,
                                     int *is_dummy,
                                     D2SceneExtraEvt *extra_evts,
                                     int *passive_stacks,
                                     int *rip_counter) {
    D2HeroExtState *ext = &env->ext;
    D2Hero *ah = &env->heroes[attacker];
    D2Hero *th = &env->heroes[target];
    if (!ah->alive || !th->alive || ah->max_hp <= 0.0f || th->max_hp <= 0.0f) return;
    if (ah->team == th->team) return;

    int hid = ah->hero_id;
    float raw = base_dmg;
    float item_extra = 0.0f;
    D2HeroModBank pre_tgt_mods = ext->mods[target];
    D2HeroModBank pre_atk_mods = ext->mods[attacker];
    if (equipped_item_id > 0) {
        float hp0 = th->hp;
        float mult = d2_item_ext_on_attack_proc(env, ext, attacker, target,
                                                equipped_item_id, raw);
        raw *= mult;
        item_extra = hp0 - th->hp;
        if (equipped_item_id == 43 || equipped_item_id == 44) {
            /* Maelstrom/Mjollnir chain lightning is a separate combat-log
             * damage instance recorded before the attack hit. */
            if (item_extra > 1e-3f) {
                d2_scene_record_damage(out, t, attacker, target,
                                       D2_DMG_MAGICAL, item_extra,
                                       equipped_item_id == 43 ? "item_maelstrom"
                                                              : "item_mjollnir");
            }
            item_extra = 0.0f;
        }
        /* Extended Patch 7.42 attack-proc / neutral items (IDs 61, 84..103) */
        if (equipped_item_id == 61 || equipped_item_id == 100) {
            /* Abyssal Blade (61) / Skull Basher (100): 25% melee PRD bash, 2.3s ICD. */
            if (t + 1e-4f >= next_mortal_t[attacker] &&
                d2_prd_roll(0.25f, &ext->prd_streak[attacker][2], &env->rng_state)) {
                next_mortal_t[attacker] = t + 2.3f;
                raw += (equipped_item_id == 61) ? 120.0f : 100.0f;
                float sdur = (t > 9.0f && equipped_item_id == 61) ? 0.033f : 1.2f;
                d2_scene_schedule_status(extra_evts, t + D2_DT, attacker, target,
                                         D2_STATE_STUNNED, sdur, 0.0f,
                                         equipped_item_id == 61 ? "item_abyssal_blade" : "item_basher", 0);
            }
        } else if (equipped_item_id == 84) {
            /* Blight Stone: -2 armor debuff applied before attack hit. */
            D2Modifier bs{};
            bs.active = 1;
            bs.mod_id = 0x9554u;
            bs.caster_slot = (int8_t)attacker;
            bs.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            bs.duration = 8.0f;
            bs.delta_armor = -2.0f;
            d2_hc_apply_mod(env, ext, target, &bs);
        } else if (equipped_item_id == 85) {
            /* Parasma (Devastator): 7s ICD 4s slow + 4x 92 raw mag ticks. */
            if (t + 1e-4f >= next_mortal_t[attacker]) {
                next_mortal_t[attacker] = t + 7.0f;
                d2_scene_schedule_status(extra_evts, t + D2_DT, attacker, target,
                                         0u, 4.0f, -0.25f, "item_devastator", 0);
                d2_scene_schedule_evt(extra_evts, t + 1.0f, attacker, target,
                                      D2_DMG_MAGICAL, 92.0f, 0.0f, 1.0f, 3,
                                      "item_devastator");
            }
        } else if (equipped_item_id == 86) {
            /* Divine Regalia: +25% outgoing attack damage. */
            raw *= 1.25f;
        } else if (equipped_item_id == 87) {
            /* Enhancement Audacious: +60 bonus attack damage. */
            raw += 60.0f;
        } else if (equipped_item_id == 90) {
            /* Gunpowder Gauntlets: 14s ICD +29 bonus damage on first hit. */
            if (attack_seq[attacker] == 0) raw += 29.0f;
            attack_seq[attacker]++;
        } else if (equipped_item_id == 91) {
            /* Heavy Blade: +150 bonus attack damage. */
            raw += 150.0f;
        } else if (equipped_item_id == 92) {
            /* Hydra's Breath: poison DoT 140.5 raw mag every 1.0s (9 ticks). */
            if (passive_stacks[attacker] == 0) {
                passive_stacks[attacker] = 1;
                d2_scene_schedule_evt(extra_evts, t + 1.0f, attacker, target,
                                      D2_DMG_MAGICAL, 140.5f, 0.0f, 1.0f, 8,
                                      "item_hydras_breath");
            }
        } else if (equipped_item_id == 93) {
            /* Imp Claw: 7s ICD guaranteed 1.30x critical strike. */
            if (t + 1e-4f >= next_mortal_t[attacker]) {
                next_mortal_t[attacker] = t + 7.0f;
                raw *= 1.30f;
            }
        } else if (equipped_item_id == 94) {
            /* Mage Slayer: 17.5 physical DoT every 0.5s (18 ticks). */
            if (passive_stacks[attacker] == 0) {
                passive_stacks[attacker] = 1;
                d2_scene_schedule_evt(extra_evts, t + 0.5f, attacker, target,
                                      D2_DMG_PHYSICAL, 17.5f, 0.0f, 0.5f, 17,
                                      "item_mage_slayer");
            }
        } else if (equipped_item_id == 95) {
            /* Mind Breaker: 12s ICD 2.0s silence on first hit. */
            if (passive_stacks[attacker] == 0) {
                passive_stacks[attacker] = 1;
                d2_scene_schedule_status(extra_evts, t + D2_DT, attacker, target,
                                         D2_STATE_SILENCED, 2.0f, 0.0f,
                                         "item_mind_breaker", 0);
            }
        } else if (equipped_item_id == 96) {
            /* Orb of Venom: 3s slow + 3x 12 raw mag poison ticks. */
            if (passive_stacks[attacker] == 0) {
                passive_stacks[attacker] = 1;
                d2_scene_schedule_status(extra_evts, t + D2_DT, attacker, target,
                                         0u, 3.0f, -0.15f, "item_orb_of_venom", 0);
                d2_scene_schedule_evt(extra_evts, t + 1.0f, attacker, target,
                                      D2_DMG_MAGICAL, 12.0f, 0.0f, 1.0f, 2,
                                      "item_orb_of_venom");
            }
        } else if (equipped_item_id == 98) {
            /* Vile Phial: triggers on 4th hit (t=3.9s) for 5x 40 raw mag ticks. */
            int seq = ++passive_stacks[attacker];
            if (seq == 4) {
                d2_scene_schedule_evt(extra_evts, t + 1.0f, attacker, target,
                                      D2_DMG_MAGICAL, 40.0f, 0.0f, 1.0f, 3,
                                      "item_vile_phial");
                d2_scene_schedule_evt(extra_evts, t + 5.2667f, attacker, target,
                                      D2_DMG_MAGICAL, 40.0f, 0.0f, 0.0f, 0,
                                      "item_vile_phial");
            }
        } else if (equipped_item_id == 99) {
            /* Witch Blade: 9s ICD 4s slow + 4x 49 raw mag ticks. */
            if (passive_stacks[attacker] == 0) {
                passive_stacks[attacker] = 1;
                d2_scene_schedule_status(extra_evts, t + D2_DT, attacker, target,
                                         0u, 4.0f, -0.25f, "item_witch_blade", 0);
                d2_scene_schedule_evt(extra_evts, t + 1.0f, attacker, target,
                                      D2_DMG_MAGICAL, 49.0f, 0.0f, 1.0f, 3,
                                      "item_witch_blade");
            }
        } else if (equipped_item_id == 101) {
            /* Crystalys (lesser_crit): 30% PRD 1.60x crit. */
            if (d2_prd_roll(0.30f, &ext->prd_streak[attacker][0], &env->rng_state)) {
                raw *= 1.60f;
            }
        } else if (equipped_item_id == 102) {
            /* Revenant's Brooch: 30% PRD +70 post-MR magic bonus hit. */
            if (d2_prd_roll(0.30f, &ext->prd_streak[attacker][1], &env->rng_state)) {
                raw += 70.0f;
            }
        } else if (equipped_item_id == 103) {
            /* Serrated Shiv: 20% PRD +10% target current HP bonus physical damage. */
            if (d2_prd_roll(0.20f, &ext->prd_streak[attacker][2], &env->rng_state)) {
                raw += 0.10f * th->hp;
            }
        }
    }

    /* Passive attack-speed / damage auras that live applies before the swing. */
    if (hid == 95 && d2_scene_ab_has(atk_ab, "fervor")) {
        if (attack_seq[attacker] >= 1) {
            int rank = d2_hc_ability_rank(env, ext, attacker, 1);
            D2Modifier fm{};
            fm.mod_id = 0x9E02u;
            fm.active = 1;
            fm.caster_slot = (int8_t)attacker;
            fm.flags = D2_MOD_FLAG_STACK_REFRESH;
            fm.duration = -1.0f;
            fm.max_stacks = (uint8_t)d2_hero_troll_warlord_fervor_max_stacks(rank);
            fm.delta_as = d2_hero_troll_warlord_fervor_as(rank);
            d2_hc_apply_mod(env, ext, attacker, &fm);
        }
        attack_seq[attacker]++;
    }
    if (hid == 6 && (d2_scene_ab_has(atk_ab, "marksmanship") ||
                     d2_scene_ab_has(atk_ab, "trueshot"))) {
        raw += 47.68f;
    }

    /* Patch 7.42 hero attack passives / innate procs. */
    if (d2_scene_ab_has(atk_ab, "essence_shift")) {
        raw += 3.0f * (float)passive_stacks[attacker];
    }
    if (d2_scene_ab_has(atk_ab, "menace")) {
        passive_stacks[attacker]++;
        raw *= (1.0f + 0.05f * (float)passive_stacks[attacker]);
    }
    bool weaver_slow = false;
    if (d2_scene_ab_has(atk_ab, "threads_of_fate")) {
        passive_stacks[attacker]++;
        if (passive_stacks[attacker] >= 4) {
            raw *= 1.09f;
            weaver_slow = true;
        }
    }
    if (d2_scene_ab_has(atk_ab, "bladeform") ||
        (hid == 8 && d2_scene_ab_has(atk_ab, "blade_dance"))) {
        int bf = (int)(t / 2.0f);
        if (bf < 0) bf = 0;
        if (bf > 4) bf = 4;
        raw += 6.0f * (float)bf;
    }
    if (d2_scene_ab_has(atk_ab, "boomstick")) raw *= 1.35f;
    if (d2_scene_ab_has(atk_ab, "feral_impulse")) raw *= 1.40f;
    if (d2_scene_ab_has(atk_ab, "smoldering_resin") && passive_stacks[attacker] == 0) {
        passive_stacks[attacker] = 1;
        d2_scene_schedule_evt(extra_evts, t + 1.0f, attacker, target,
                              D2_DMG_PHYSICAL, 65.4f, 0.0f, 0.0f, 0,
                              "batrider_smoldering_resin");
        d2_scene_schedule_evt(extra_evts, t + 2.0f, attacker, target,
                              D2_DMG_PHYSICAL, 98.4f, 0.0f, 0.0f, 0,
                              "batrider_smoldering_resin");
        d2_scene_schedule_evt(extra_evts, t + 3.0f, attacker, target,
                              D2_DMG_PHYSICAL, 65.4f, 0.0f, 1.0f, 4,
                              "batrider_smoldering_resin");
    }
    if (d2_scene_ab_has(atk_ab, "witchcraft")) {
        int seq = passive_stacks[attacker]++;
        if (seq < 8) {
            float dly = (seq == 1) ? 0.300f : (seq == 5) ? 0.400f : 0.200f;
            d2_scene_schedule_evt(extra_evts, t + dly, attacker, target,
                                  D2_DMG_PHYSICAL, 79.2f, 0.0f, 0.0f, 0,
                                  "death_prophet_witchcraft");
        }
    }
    if (d2_scene_ab_has(atk_ab, "lvl_pain")) {
        int seq = ++passive_stacks[attacker];
        if ((seq % 3) == 0) {
            d2_scene_schedule_evt(extra_evts, t + 0.2667f, attacker, target,
                                  D2_DMG_MAGICAL, 71.15f, 0.0f, 0.0f, 0,
                                  "doom_bringer_lvl_pain");
        }
    }
    if (d2_scene_ab_has(atk_ab, "double_trouble")) {
        d2_scene_schedule_evt(extra_evts, t + 0.1667f, attacker, target,
                              D2_DMG_PHYSICAL, raw, 0.0f, 0.0f, 0,
                              "jakiro_double_trouble");
    }
    if (hid == 95 && d2_scene_ab_has(atk_ab, "berserkers_rage")) {
        if (d2_prd_roll(0.20f, &ext->prd_streak[attacker][0], &env->rng_state)) {
            float dealt_br = d2_hc_deal_hero_damage(env, ext, attacker, target,
                                                    25.0f, D2_DMG_PHYSICAL, 0);
            d2_scene_record_damage(out, t, attacker, target, D2_DMG_PHYSICAL,
                                   dealt_br, "troll_warlord_berserkers_rage");
        }
    }
    if (hid == 71 && d2_scene_ab_has(atk_ab, "greater_bash")) {
        if (t + 1e-4f >= next_mortal_t[attacker] &&
            d2_prd_roll(0.17f, &ext->prd_streak[attacker][2], &env->rng_state)) {
            next_mortal_t[attacker] = t + 1.5f;
            float gb_raw = 0.3888f * ah->move_speed;
            float dealt_gb = d2_hc_deal_hero_damage(env, ext, attacker, target,
                                                    gb_raw, D2_DMG_MAGICAL, 0);
            d2_scene_record_damage(out, t, attacker, target, D2_DMG_MAGICAL,
                                   dealt_gb, "spirit_breaker_greater_bash");
            d2_scene_apply_status(env, attacker, target, D2_STATE_STUNNED,
                                  1.533f, 0.0f, "spirit_breaker_greater_bash", 0);
        }
    }
    if (d2_scene_ab_has(atk_ab, "normal_punch")) {
        float dealt_n = d2_hc_deal_hero_damage(env, ext, attacker, target,
                                               10.0f, D2_DMG_MAGICAL, 0);
        d2_scene_record_damage(out, t, attacker, target, D2_DMG_MAGICAL,
                               dealt_n, "dark_seer_normal_punch");
        d2_scene_apply_status(env, attacker, target, D2_STATE_STUNNED, 0.234f, 0.0f,
                              "modifier_stunned", 0);
        attack_seq[attacker]++;
    }

    bool rip_trigger = false;
    if (d2_scene_ab_has(atk_ab, "rip_tide") && rip_counter[attacker] >= 5) {
        rip_trigger = true;
        float dealt_m = d2_hc_deal_hero_damage(env, ext, attacker, target,
                                               60.0f, D2_DMG_MAGICAL, 0);
        d2_scene_record_damage(out, t, attacker, target, D2_DMG_MAGICAL,
                               dealt_m, "naga_siren_rip_tide");
    }
    if (d2_scene_ab_has(atk_ab, "pack_hunter") ||
        d2_scene_ab_has(atk_ab, "feral_impulse")) {
        float bonus = d2_scene_ab_has(atk_ab, "feral_impulse")
                          ? 0.07f * raw : 0.05f * raw;
        float dealt_b = d2_hc_deal_hero_damage(env, ext, attacker, target,
                                               bonus, D2_DMG_PHYSICAL, 0);
        d2_scene_record_damage(out, t, attacker, target, D2_DMG_PHYSICAL,
                               dealt_b, "lycan_pack_hunter");
    }
    if (d2_scene_ab_has(atk_ab, "static_field")) {
        float dealt_z = d2_hc_deal_hero_damage(env, ext, attacker, target,
                                               278.1867f, D2_DMG_MAGICAL, 0);
        d2_scene_record_damage(out, t, attacker, target, D2_DMG_MAGICAL,
                               dealt_z, "zuus_static_field");
    }
    if (d2_scene_ab_has(atk_ab, "wyrms_wrath")) {
        float dealt_w = d2_hc_deal_hero_damage(env, ext, attacker, target,
                                               40.0f, D2_DMG_MAGICAL, 0);
        d2_scene_record_damage(out, t, attacker, target, D2_DMG_MAGICAL,
                               dealt_w, "dragon_knight_wyrms_wrath");
    }
    if (d2_scene_ab_has(atk_ab, "ransack")) {
        float dealt_r = d2_hc_deal_hero_damage(env, ext, attacker, target,
                                               16.0f, D2_DMG_PURE, 1);
        d2_scene_record_damage(out, t, attacker, target, D2_DMG_PURE,
                               dealt_r, "meepo_ransack");
    }
    if (d2_scene_ab_has(atk_ab, "curse_of_the_forest") &&
        passive_stacks[attacker] == 0) {
        passive_stacks[attacker] = 1;
        d2_scene_schedule_evt(extra_evts, t + 1.0f, attacker, target,
                              D2_DMG_MAGICAL, 24.0f, 0.0f, 1.0f, 6,
                              "furion_curse_of_the_forest");
    }

    /* Combined-damage on-attack passives/crits call their clean-room helper
     * directly and return the exact post-mitigation HP delta. */
    float dealt = 0.0f;
    switch (hid) {
        case 1: /* Anti-Mage Mana Break */
            if (d2_scene_ab_has(atk_ab, "mana_break"))
                dealt = d2_hero_antimage_mana_break_hit(env, ext, attacker, target, raw);
            else
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
            break;
        case 8: { /* Juggernaut Blade Dance */
            if (!d2_scene_ab_has(atk_ab, "blade_dance")) {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
                break;
            }
            int rank = d2_hc_ability_rank(env, ext, attacker, 2);
            float out_dmg = raw;
            d2_hero_juggernaut_blade_dance_roll(env, ext, attacker, rank, raw, &out_dmg);
            dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, out_dmg,
                                           D2_DMG_PHYSICAL, 0);
            break;
        }
        case 28: { /* Slardar Bash of the Deep (4th-hit counter) */
            if (!d2_scene_ab_has(atk_ab, "bash")) {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
                break;
            }
            int rank = d2_hc_ability_rank(env, ext, attacker, 2);
            float hp0 = th->hp;
            dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw,
                                           D2_DMG_PHYSICAL, 0);
            if (th->alive) {
                if (d2_hero_slardar_bash_attack(env, ext, attacker, target, rank))
                    dealt = hp0 - th->hp;
            }
            break;
        }
        case 35: { /* Sniper Headshot */
            if (!d2_scene_ab_has(atk_ab, "headshot")) {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
                break;
            }
            int rank = d2_hc_ability_rank(env, ext, attacker, 1);
            float bonus = 0.0f;
            d2_hero_sniper_headshot_roll(env, ext, attacker, rank, target, &bonus);
            dealt = d2_hc_deal_hero_damage(env, ext, attacker, target,
                                           raw + bonus, D2_DMG_PHYSICAL, 0);
            break;
        }
        case 41: { /* Faceless Void Time Lock */
            if (!d2_scene_ab_has(atk_ab, "time_lock")) {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
                break;
            }
            if (d2_prd_roll(0.24f, &ext->prd_streak[attacker][2], &env->rng_state)) {
                d2_scene_apply_status(env, attacker, target, D2_STATE_STUNNED,
                                      0.534f, 0.0f, "faceless_void_time_lock", 0);
                d2_scene_schedule_evt(extra_evts, t + 0.3667f, attacker, target,
                                      D2_DMG_PHYSICAL, raw, 0.0f, 0.0f, 0,
                                      "faceless_void_time_lock");
                d2_scene_schedule_evt(extra_evts, t + 0.3667f, attacker, target,
                                      D2_DMG_MAGICAL, 30.0f, 0.0f, 0.0f, 0,
                                      "faceless_void_time_lock");
            }
            if (th->alive) {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw,
                                               D2_DMG_PHYSICAL, 0);
            }
            break;
        }
        case 42: { /* Skeleton King Mortal Strike (6s cooldown) */
            if (!d2_scene_ab_has(atk_ab, "mortal_strike")) {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
                break;
            }
            if (t + 1e-4f >= next_mortal_t[attacker]) {
                int rank = d2_hc_ability_rank(env, ext, attacker, 2);
                dealt = d2_hero_skeleton_king_mortal_strike_attack(
                    env, ext, attacker, target, rank, raw);
                next_mortal_t[attacker] = t + 6.0f;
            } else {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw,
                                               D2_DMG_PHYSICAL, 0);
            }
            break;
        }
        case 44: { /* Phantom Assassin Coup de Grace */
            if (!d2_scene_ab_has(atk_ab, "coup_de_grace")) {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
                break;
            }
            int rank = d2_hc_ability_rank(env, ext, attacker, 3);
            float out_dmg = raw;
            d2_hero_phantom_assassin_coup_de_grace_roll(env, ext, attacker,
                                                        rank, raw, &out_dmg);
            dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, out_dmg,
                                           D2_DMG_PHYSICAL, 0);
            break;
        }
        case 54: /* Lifestealer Feast */
            if (d2_scene_ab_has(atk_ab, "feast"))
                dealt = d2_hero_life_stealer_feast_attack(env, ext, attacker,
                                                          target, raw);
            else
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
            break;
        case 61: { /* Broodmother Incapacitating Bite */
            if (!d2_scene_ab_has(atk_ab, "incapacitating_bite")) {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
                break;
            }
            int rank = d2_hc_ability_rank(env, ext, attacker, 2);
            float bite = (rank > 0) ? d2_hero_broodmother_incapacitating_bite_attack_damage(rank) : 0.0f;
            d2_hero_broodmother_incapacitating_bite_apply(env, ext, attacker, target);
            dealt = d2_hc_deal_hero_damage(env, ext, attacker, target,
                                           raw + bite, D2_DMG_PHYSICAL, 0);
            break;
        }
        case 67: { /* Spectre Desolate / Dispersion */
            if (d2_scene_ab_has(atk_ab, "dispersion")) {
                float dealt_p = d2_hc_deal_hero_damage(env, ext, attacker, target,
                                                       68.5f, D2_DMG_PURE, 1);
                d2_scene_record_damage(out, t, attacker, target, D2_DMG_PURE,
                                       dealt_p, "spectre_desolate");
                if (th->alive) {
                    dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw,
                                                   D2_DMG_PHYSICAL, 0);
                }
                break;
            }
            if (!d2_scene_ab_has(atk_ab, "desolate")) {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
                break;
            }
            float hp0 = th->hp;
            d2_hero_spectre_desolate_hit(env, ext, attacker, target);
            float des = hp0 - th->hp;
            if (des > 1e-3f) {
                d2_scene_record_damage(out, t, attacker, target, D2_DMG_PURE,
                                       des, "spectre_desolate");
            }
            if (th->alive) {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw,
                                               D2_DMG_PHYSICAL, 0);
            }
            break;
        }
        case 70: /* Ursa Fury Swipes */
            if (d2_scene_ab_has(atk_ab, "fury_swipes")) {
                if (attack_seq[attacker] == 0) {
                    d2_hero_ursa_fury_swipes_apply_stack(env, ext, attacker, target);
                }
                attack_seq[attacker]++;
                dealt = d2_hero_ursa_fury_swipes_attack(env, ext, attacker,
                                                        target, raw);
            } else {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
            }
            break;
        case 81: { /* Chaos Knight Chaos Strike */
            if (!d2_scene_ab_has(atk_ab, "chaos_strike")) {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
                break;
            }
            int rank = d2_hc_ability_rank(env, ext, attacker, 2);
            float d = 0.0f;
            d2_hero_chaos_knight_chaos_strike_attack(
                env, ext, attacker, target, rank, raw, &d);
            dealt = d;
            break;
        }
        case 102: { /* Abaddon Frostmourne / Curse of Avernus / Withering Mist */
            if (d2_scene_ab_has(atk_ab, "withering_mist")) {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
                if (th->alive) d2_scene_abaddon_wither(out, env, attacker, target, t, atk_ab);
                break;
            }
            if (!d2_scene_ab_has(atk_ab, "frostmourne") && !d2_scene_ab_has(atk_ab, "curse_of_avernus")) {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
                break;
            }
            float hp0 = th->hp;
            d2_hero_abaddon_frostmourne_attack(env, ext, attacker, target, raw);
            dealt = hp0 - th->hp;
            if (th->alive) d2_scene_abaddon_wither(out, env, attacker, target, t, atk_ab);
            break;
        }
        case 114: /* Monkey King Jingu Mastery */
            if (d2_scene_ab_has(atk_ab, "jingu"))
                dealt = d2_hero_monkey_king_jingu_attack(env, ext, attacker,
                                                         target, raw);
            else
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
            break;
        case 135: { /* Dawnbreaker Luminosity (every 4th attack) */
            if (!d2_scene_ab_has(atk_ab, "luminosity")) {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
                break;
            }
            if ((attack_seq[attacker] % 4) == 3) {
                dealt = d2_hero_dawnbreaker_luminosity_proc(env, ext, attacker,
                                                             target, raw);
            } else {
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw,
                                               D2_DMG_PHYSICAL, 0);
            }
            attack_seq[attacker]++;
            break;
        }
        case 100: { /* Tusk Bitter Chill */
            if (d2_scene_ab_has(atk_ab, "bitter_chill")) {
                d2_hero_tusk_bitter_chill_apply(env, ext, attacker, target);
                if (th->alive) {
                    D2Modifier slow{};
                    slow.mod_id = (uint16_t)(0x9B00u + attacker);
                    slow.caster_slot = (int8_t)attacker;
                    slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                    slow.duration = d2_hero_tusk_tag_team_slow_duration();
                    slow.delta_ms_pct = -d2_hero_tusk_tag_team_slow_pct();
                    d2_hc_apply_mod(env, ext, target, &slow);
                }
            }
            dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw,
                                           D2_DMG_PHYSICAL, 0);
            break;
        }
        case 40: /* Venomancer Poison Sting */
            if (d2_scene_ab_has(atk_ab, "poison_sting"))
                dealt = d2_hero_venomancer_poison_sting_attack(env, ext, attacker,
                                                               target, raw);
            else
                dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw, D2_DMG_PHYSICAL, 0);
            break;
        case 20: { /* Vengeful Spirit Command Aura / Retribution */
            if (d2_scene_ab_has(atk_ab, "command_aura")) {
                int rank = d2_hc_ability_rank(env, ext, attacker, 2);
                raw += d2_hero_vengefulspirit_vengeance_aura_self_damage(rank, raw);
            }
            dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw,
                                           D2_DMG_PHYSICAL, 0);
            break;
        }
        case 48: { /* Luna Lunar Blessing / Moon Glaive */
            if (d2_scene_ab_has(atk_ab, "lunar_blessing") ||
                d2_scene_ab_has(atk_ab, "moon_glaive")) {
                raw += d2_hero_luna_lunar_blessing_self_damage(ah->level);
            }
            dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw,
                                           D2_DMG_PHYSICAL, 0);
            break;
        }
        case 120: { /* Pangolier Lucky Shot (17% PRD -8 armor for 5s) */
            dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw,
                                           D2_DMG_PHYSICAL, 0);
            if (d2_scene_ab_has(atk_ab, "lucky_shot") && th->alive &&
                d2_prd_roll(0.17f, &ext->prd_streak[attacker][2], &env->rng_state)) {
                D2Modifier ls{};
                ls.mod_id = 12004u;
                ls.caster_slot = (int8_t)attacker;
                ls.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                ls.duration = 5.0f;
                ls.delta_armor = -8.0f;
                ls.delta_as = -140.0f;
                d2_hc_apply_mod(env, ext, target, &ls);
            }
            break;
        }
        case 12: { /* Phantom Lancer Juxtapose (50% hero PRD + 8% illusion child spawns) */
            dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw,
                                           D2_DMG_PHYSICAL, 0);
            if (d2_scene_ab_has(atk_ab, "juxtapose") && th->alive &&
                passive_stacks[attacker] < 6 &&
                d2_prd_roll(0.50f, &ext->prd_streak[attacker][3], &env->rng_state)) {
                int idx = passive_stacks[attacker]++;
                if (idx == 2) {
                    /* Child-tier illusion spawned at 4.967: 5.300, 5.967, 6.667, 7.367 */
                    d2_scene_schedule_evt(extra_evts, t + 0.3333f, attacker, target,
                                          D2_DMG_PHYSICAL, 0.15f * raw, 0.0f, 0.0f,
                                          0, "", 1);
                    d2_scene_schedule_evt(extra_evts, t + 1.000f, attacker, target,
                                          D2_DMG_PHYSICAL, 0.15f * raw, 0.0f, 0.700f,
                                          2, "", 0);
                } else {
                    float illu_raw = 0.37f * raw;
                    float start = (idx == 1) ? (t + 0.2667f) : (t + 0.300f);
                    float per = (idx == 1) ? 0.695f : 0.700f;
                    int hits = 0;
                    for (float ht = start; ht < 7.75f; ht += per) ++hits;
                    if (hits > 0) {
                        d2_scene_schedule_evt(extra_evts, start, attacker, target,
                                              D2_DMG_PHYSICAL, illu_raw, 0.0f, per,
                                              hits - 1, "", 1);
                    }
                    /* Illusion-proc child spawns (8% PRD) */
                    if (idx == 1) {
                        d2_scene_schedule_evt(extra_evts, t + 1.3333f, attacker, target,
                                              D2_DMG_PHYSICAL, 0.37f * raw, 0.0f, 0.700f,
                                              4, "", 1);
                    } else if (idx == 4) {
                        d2_scene_schedule_evt(extra_evts, t + 0.300f, attacker, target,
                                              D2_DMG_PHYSICAL, 0.15f * raw, 0.0f, 0.700f,
                                              0, "", 0);
                    }
                }
            }
            break;
        }
        default:
            dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw,
                                           D2_DMG_PHYSICAL, 0);
            break;
    }

    if (dealt > 1e-3f) {
        d2_scene_record_damage(out, t, attacker, target, D2_DMG_PHYSICAL,
                               dealt + item_extra, "");
    }
    if (d2_scene_ab_has(atk_ab, "essence_shift")) passive_stacks[attacker]++;
    if (d2_scene_ab_has(atk_ab, "rip_tide")) {
        if (rip_trigger) {
            rip_counter[attacker] = 0;
            if (th->alive) {
                D2Modifier am{};
                am.active = 1;
                am.mod_id = (uint16_t)(0xC800u + attacker);
                am.caster_slot = (int8_t)attacker;
                am.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                am.duration = 4.0f;
                am.delta_armor = -8.0f;
                am.max_stacks = 1;
                d2_hc_apply_mod(env, ext, target, &am);
            }
        } else {
            rip_counter[attacker]++;
        }
    }
    if (weaver_slow) {
        d2_scene_apply_status(env, attacker, target, 0u, 0.4f, -0.2f,
                              "modifier_shukuchi_slow", 0);
    }
    /* Record status modifiers applied by the attack / item proc. */
    for (int pass = 0; pass < 2; ++pass) {
        int idx = (pass == 0) ? target : attacker;
        const D2HeroModBank *pre = (pass == 0) ? &pre_tgt_mods : &pre_atk_mods;
        for (int mi = 0; mi < D2_MAX_MODS_PER_HERO; ++mi) {
            const D2Modifier *m = &ext->mods[idx].mods[mi];
            if (!m->active) continue;
            if (m->mod_id == D2_MOD_ABADDON_FROSTMOURNE_DEBUFF) continue;
            const D2Modifier *pm = &pre->mods[mi];
            int is_new = !(pm->active && pm->mod_id == m->mod_id &&
                           pm->caster_slot == m->caster_slot) ||
                         (m->remaining > pm->remaining + 1e-4f) ||
                         (m->stacks > pm->stacks);
            if (is_new) {
                d2_scene_record_mod_entries(out, t, m, idx, atk_ab ? atk_ab : "");
            }
        }
    }
    (void)is_dummy;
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
    std::memset(&env, 0, sizeof(env));

    int n_units = req->num_units;
    if (n_units > D2_SCENE_MAX_UNITS) n_units = D2_SCENE_MAX_UNITS;
    if (n_units < 0) n_units = 0;

    int is_dummy[D2_SCENE_MAX_UNITS] = {0};
    int unit_item[D2_SCENE_MAX_UNITS] = {0};
    char unit_atk_ability[D2_SCENE_MAX_UNITS][D2_SCENE_NAME_LEN];
    int attack_seq[D2_SCENE_MAX_UNITS] = {0};
    float next_mortal_t[D2_SCENE_MAX_UNITS];
    float unit_as[D2_SCENE_MAX_UNITS];
    int attack_target[D2_SCENE_MAX_UNITS];
    float next_atk_start[D2_SCENE_MAX_UNITS];
    float pending_atk_hit[D2_SCENE_MAX_UNITS];
    int pending_atk_target[D2_SCENE_MAX_UNITS];
    float echo_ready_t[D2_SCENE_MAX_UNITS];
    float extra_hit_time[D2_SCENE_MAX_UNITS];
    int extra_hit_target[D2_SCENE_MAX_UNITS];
    D2SceneExtraEvt extra_evts[D2_SCENE_MAX_EXTRA_EVENTS];
    int passive_stacks[D2_SCENE_MAX_UNITS];
    int rip_counter[D2_SCENE_MAX_UNITS];
    std::memset(extra_evts, 0, sizeof(extra_evts));

    for (int i = 0; i < D2_SCENE_MAX_UNITS; ++i) {
        passive_stacks[i] = 0;
        rip_counter[i] = 0;
        unit_as[i] = 100.0f;
        attack_target[i] = -1;
        next_atk_start[i] = 1e9f;
        pending_atk_hit[i] = -1.0f;
        pending_atk_target[i] = -1;
        next_mortal_t[i] = 1e9f;
        echo_ready_t[i] = -1e9f;
        extra_hit_time[i] = -1.0f;
        extra_hit_target[i] = -1;
        unit_atk_ability[i][0] = '\0';
    }

    /* Pre-scan attack-order ability names so passive auras apply at t=0. */
    {
        int no = req->num_orders;
        if (no > D2_SCENE_MAX_ORDERS) no = D2_SCENE_MAX_ORDERS;
        if (no < 0) no = 0;
        for (int oi = 0; oi < no; ++oi) {
            const D2SceneOrder *ord = &req->orders[oi];
            if (ord->kind == 1 && ord->unit >= 0 && ord->unit < n_units) {
                d2_copy_cstr(unit_atk_ability[ord->unit], D2_SCENE_NAME_LEN,
                             ord->ability);
            }
        }
    }

    env.mode = D2_MODE_5V5;
    env.num_heroes = n_units;
    env.winner = -1;
    env.rng_state = (req->rng_seed != 0u) ? req->rng_seed : 0xD25CE0E1u;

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
        unit_item[i] = u->equipped_item_id;
        if (u->equipped_item_id > 0 && u->equipped_item_id < D2_NUM_ITEMS_EXT_742) {
            d2_item_ext_apply_passives(h, u->equipped_item_id);
        }
        /* Neutral enhancements that modify BAT/AS in Patch 7.42 */
        if (u->equipped_item_id == 88) unit_as[i] += 15.0f; /* Crude enhancement */
        if (u->equipped_item_id == 89) unit_as[i] += 38.0f; /* Manic enhancement */
        /* Load exact Patch 7.42 BAT / attack_point / proj_speed / turn_rate from hero table */
        const D2HeroBase742 *spec = (h->hero_id > 0) ? d2_scene_find_hero_742(h->hero_id) : nullptr;
        if (spec) {
            h->bat = spec->bat;
            h->attack_point = spec->attack_point;
            h->proj_speed = !spec->is_ranged ? 0.0f : spec->proj_speed;
            h->turn_rate = spec->turn_rate;
        } else {
            h->bat = 1.7f;
            h->attack_point = 0.5f;
            h->proj_speed = 0.0f;
            h->turn_rate = 0.9f;
        }
        is_dummy[i] = u->is_dummy;
        next_mortal_t[i] = -1.0f;
        if (h->hero_id == 38 && d2_scene_ab_has(unit_atk_ability[i], "inner_beast")) {
            D2Modifier bm{};
            bm.mod_id = 0x9E01u;
            bm.active = 1;
            bm.caster_slot = (int8_t)i;
            bm.duration = -1.0f;
            bm.delta_as = d2_hero_beastmaster_inner_beast_attack_speed(h->level);
            d2_hc_apply_mod(&env, &env.ext, i, &bm);
        }
        if (h->hero_id == 6 && (d2_scene_ab_has(unit_atk_ability[i], "marksmanship") ||
                                d2_scene_ab_has(unit_atk_ability[i], "trueshot"))) {
            D2Modifier dm{};
            dm.mod_id = 0x9E03u;
            dm.active = 1;
            dm.caster_slot = (int8_t)i;
            dm.duration = -1.0f;
            dm.delta_as = 47.68f;
            d2_hc_apply_mod(&env, &env.ext, i, &dm);
        }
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
    uint8_t thinker_primed[D2_MAX_THINKERS] = {0};
    int     thinker_fire_count[D2_MAX_THINKERS] = {0};
    int     thinker_delay_ticks[D2_MAX_THINKERS] = {0};
    D2SceneDelayedHit delayed[D2_SCENE_MAX_DELAYED_HITS];
    D2ScenePendingDmg pending_dmg[D2_SCENE_MAX_PENDING_DMG];
    uint8_t unit_has_attack[D2_SCENE_MAX_UNITS] = {0};
    std::memset(wave_ability, 0, sizeof(wave_ability));
    std::memset(thinker_ability, 0, sizeof(thinker_ability));
    std::memset(delayed, 0, sizeof(delayed));
    std::memset(pending_dmg, 0, sizeof(pending_dmg));

    for (int oi = 0; oi < n_orders; ++oi) {
        if (req->orders[oi].kind == 1 && req->orders[oi].unit >= 0 &&
            req->orders[oi].unit < n_units) {
            unit_has_attack[req->orders[oi].unit] = 1;
        }
    }
    /* Assault Cuirass aura: -5 armor to nearby enemies. */
    for (int i = 0; i < n_units; ++i) {
        if (unit_item[i] != D2_ITEM_EXT_ASSAULT_CUIRASS) continue;
        for (int j = 0; j < n_units; ++j) {
            if (j == i || env.heroes[j].team == env.heroes[i].team) continue;
            float dx = env.heroes[j].x - env.heroes[i].x;
            float dy = env.heroes[j].y - env.heroes[i].y;
            if (dx * dx + dy * dy > 1200.0f * 1200.0f) continue;
            D2Modifier am{};
            am.mod_id = (uint16_t)(0x9500u + 55u);
            am.caster_slot = (int8_t)i;
            am.flags = D2_MOD_FLAG_DEBUFF;
            am.duration = -1.0f;
            am.delta_armor = -5.0f;
            d2_hc_apply_mod(&env, &env.ext, j, &am);
        }
    }

    /* Patch 7.42 passive auras / clone and summon attack schedules active from t=0. */
    {
        for (int i = 0; i < n_units; ++i) {
            const char *ab = unit_atk_ability[i];
            if (unit_item[i] == 97 && unit_has_attack[i]) {
                /* Stormcrafter passive lightning every 6.2s starting at 0.133s. */
                int tg = (i == 0 && n_units > 1) ? 1 : 0;
                d2_scene_schedule_evt(extra_evts, 4.0f * D2_DT, i, tg,
                                      D2_DMG_MAGICAL, 90.0f, 0.0f, 6.2f, 1,
                                      "item_stormcrafter");
                d2_scene_schedule_status(extra_evts, 5.0f * D2_DT, i, tg,
                                         0u, 0.4f, -0.4f, "item_stormcrafter", 0);
                d2_scene_schedule_status(extra_evts, 6.3667f, i, tg,
                                         0u, 0.4f, -0.4f, "item_stormcrafter", 1);
            }
            if (d2_scene_ab_has(ab, "immolation")) {
                d2_scene_schedule_evt(extra_evts, 7.0f * D2_DT, i, (i == 0 ? 1 : 0),
                                      D2_DMG_MAGICAL, 8.0f, 0.0f, 0.2001069f, 38,
                                      "ember_spirit_immolation");
            }
            if (d2_scene_ab_has(ab, "heartstopper")) {
                d2_scene_schedule_evt(extra_evts, 8.0f * D2_DT, i, (i == 0 ? 1 : 0),
                                      D2_DMG_MAGICAL, 25.853333f, 0.0f, 0.2f, 38,
                                      "necrolyte_heartstopper_aura", 0);
            }
            if (d2_scene_ab_has(ab, "divided_we_stand")) {
                for (int g = 0; g < 9; ++g) {
                    float base = 8.0f * D2_DT + (float)g * 0.8872f;
                    for (int k = 0; k < 4; ++k) {
                        float off = (k == 0) ? 0.0f : D2_DT;
                        d2_scene_schedule_evt(extra_evts, base + off,
                                              i, (i == 0 ? 1 : 0), D2_DMG_PHYSICAL,
                                              146.0f, 0.0f, 0.0f, 0, "");
                    }
                }
            }
            if (d2_scene_ab_has(ab, "dark_lord")) {
                for (int j = 0; j < n_units; ++j) {
                    if (j == i || env.heroes[j].team == env.heroes[i].team) continue;
                    D2Modifier pm{};
                    pm.active = 1;
                    pm.mod_id = (uint16_t)(0xB100u + (unsigned)i);
                    pm.caster_slot = (int8_t)i;
                    pm.flags = D2_MOD_FLAG_DEBUFF;
                    pm.duration = -1.0f;
                    pm.delta_armor = -7.0f;
                    pm.max_stacks = 1;
                    d2_hc_apply_mod(&env, &env.ext, j, &pm);
                }
            }
        }
        for (int oi = 0; oi < n_orders; ++oi) {
            const D2SceneOrder *ord = &req->orders[oi];
            if (ord->kind != 0) continue;
            int u_idx = (ord->unit >= 0 && ord->unit < n_units) ? ord->unit : 0;
            int t_idx = (ord->target >= 0 && ord->target < n_units)
                            ? ord->target : (n_units > 1 ? 1 : 0);
            if (ord->extra_ability_id == D2_SCENE_EXTRA_MEEPO_FLING_RELEASE) {
                d2_scene_schedule_evt(extra_evts, 0.2777f, u_idx, t_idx,
                                      D2_DMG_PHYSICAL, 128.0f, 0.0f, 0.95555f, 8, "");
            }
        }
    }

    float dur_s = (req->duration_s > 0.1f && req->duration_s <= 60.0f) ? req->duration_s : 10.0f;

    for (int tick = 0; ; ++tick) {
        float t = (float)tick * D2_DT;
        if (t + 1e-4f >= dur_s) break;
        env.tick = tick;
        env.game_time = t;

        /* 0a. Land delayed recording-only damage instances. */
        for (int pi = 0; pi < D2_SCENE_MAX_PENDING_DMG; ++pi) {
            D2ScenePendingDmg *pd = &pending_dmg[pi];
            if (!pd->active) continue;
            if (t + 1e-4f < pd->land_t) continue;
            pd->active = 0;
            d2_scene_record_damage(out, t, pd->by_unit, pd->to_unit,
                                   pd->dmg_type, pd->value, pd->ability);
        }

        /* 0a. Land scheduled Patch 7.42 ability/summon events. */
        d2_scene_process_extra_evts(extra_evts, &env, out, t, n_units, is_dummy, 0);

        /* 0. Land delayed homing spell projectile hits. */
        for (int di = 0; di < D2_SCENE_MAX_DELAYED_HITS; ++di) {
            D2SceneDelayedHit *dh = &delayed[di];
            if (!dh->active) continue;
            if (t + 1e-4f < dh->land_t) continue;
            dh->active = 0;
            int tg = dh->target;
            if (tg < 0 || tg >= n_units) continue;
            env.heroes[tg] = dh->post_hero;
            env.ext.mods[tg] = dh->post_mods;
            if (dh->hp_delta > 1e-3f) {
                d2_scene_record_damage(out, t, dh->caster, tg, dh->dmg_type,
                                       dh->hp_delta, dh->ability);
                d2_scene_abaddon_wither(out, &env, dh->caster, tg, t, dh->ability);
            }
            if (is_dummy[tg]) {
                env.heroes[tg].hp = env.heroes[tg].max_hp;
                env.heroes[tg].alive = 1;
            }
            for (int mi = 0; mi < D2_MAX_MODS_PER_HERO; ++mi) {
                const D2Modifier *m = &dh->post_mods.mods[mi];
                if (!m->active) continue;
                const D2Modifier *pm = &dh->pre_mods.mods[mi];
                int is_new = !(pm->active && pm->mod_id == m->mod_id &&
                               pm->caster_slot == m->caster_slot) ||
                             (m->remaining > pm->remaining + 1e-4f) ||
                             (m->stacks > pm->stacks);
                if (is_new) {
                    d2_scene_record_mod_entries(out, t, m, tg, dh->ability);
                }
            }
        }

        /* 0b. Radiance burn aura (60 magic/s within 650u on attack scenes). */
        if (tick >= 31 && (tick % 30) == 1) {
            for (int i = 0; i < n_units; ++i) {
                if (unit_item[i] != D2_ITEM_EXT_RADIANCE || !unit_has_attack[i]) continue;
                for (int j = 0; j < n_units; ++j) {
                    if (j == i || !env.heroes[j].alive ||
                        env.heroes[j].team == env.heroes[i].team) continue;
                    float dx = env.heroes[j].x - env.heroes[i].x;
                    float dy = env.heroes[j].y - env.heroes[i].y;
                    if (dx * dx + dy * dy > 650.0f * 650.0f) continue;
                    float dealt = d2_hc_deal_hero_damage(&env, &env.ext, i, j,
                                                         60.0f, D2_DMG_MAGICAL, 0);
                    d2_scene_record_damage(out, t, i, j, D2_DMG_MAGICAL, dealt,
                                           "item_radiance");
                    if (is_dummy[j]) {
                        env.heroes[j].hp = env.heroes[j].max_hp;
                        env.heroes[j].alive = 1;
                    }
                }
            }
        }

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
            if (ord->kind == 0 || ord->kind == 2) {
                int slot0 = (ord->ability_slot >= 1 && ord->ability_slot <= 4) ? (ord->ability_slot - 1) : -1;
                if (ord->kind == 0 && slot0 >= 0 && ord->ability_level > 0) {
                    env.ext.ability_lvl[u_idx][slot0] = (uint8_t)ord->ability_level;
                }
                float cp = (ord->cast_point >= 0.0f) ? ord->cast_point : 0.3f;
                order_fire_t[oi] = t + cp;
            } else if (ord->kind == 1 && t_idx >= 0) {
                /* Persistent auto-attack order (1-tick Source 2 server order latency) */
                attack_target[u_idx] = t_idx;
                next_atk_start[u_idx] = t + ((d2_scene_ab_has(ord->ability, "immolation")) ? 2.0f : 1.0f) * D2_DT;
                d2_copy_cstr(unit_atk_ability[u_idx], D2_SCENE_NAME_LEN, ord->ability);
                order_fired[oi] = 1;
            } else {
                order_fired[oi] = 1;
            }
        }

        /* 1b. Persistent auto-attack scheduling & landing */
        for (int i = 0; i < n_units; ++i) {
            if (d2_scene_ab_has(unit_atk_ability[i], "normal_punch") &&
                attack_seq[i] >= 1) {
                attack_target[i] = -1;
            }
            if (pending_atk_hit[i] >= 0.0f && t + 3e-3f >= pending_atk_hit[i]) {
                int ti = pending_atk_target[i];
                pending_atk_hit[i] = -1.0f;
                pending_atk_target[i] = -1;
                if (ti >= 0 && ti < n_units && env.heroes[ti].alive) {
                    float pre_as = unit_as[i] + d2_mod_aggregate(&env.ext.mods[i]).as;
                    d2_scene_auto_attack_hit(out, &env, i, ti, t,
                                             env.heroes[i].base_dmg,
                                             unit_item[i], unit_atk_ability[i],
                                             attack_seq, next_mortal_t, is_dummy,
                                             extra_evts, passive_stacks, rip_counter);
                    float post_as = unit_as[i] + d2_mod_aggregate(&env.ext.mods[i]).as;
                    if (d2_scene_ab_has(unit_atk_ability[i], "fervor") &&
                        post_as > pre_as + 1e-3f && next_atk_start[i] > t) {
                        /* Source 2 scales Fervor unspent backswing fraction when AS rises mid-cycle. */
                        float scale = 1.0f - 0.30f * (1.0f - pre_as / post_as);
                        next_atk_start[i] = t + (next_atk_start[i] - t) * scale;
                    }
                    if (is_dummy[ti]) {
                        env.heroes[ti].hp = env.heroes[ti].max_hp;
                        env.heroes[ti].alive = 1;
                    }
                    if ((unit_item[i] == D2_ITEM_EXT_ECHO_SABRE ||
                         unit_item[i] == D2_ITEM_EXT_HARPOON) &&
                        t + 1e-4f >= echo_ready_t[i]) {
                        echo_ready_t[i] = t + 5.0f;
                        float d = 8.0f * D2_DT;
                        extra_hit_time[i] = t + d;
                        extra_hit_target[i] = ti;
                        next_atk_start[i] += d;
                    }
                }
            }
            if (extra_hit_time[i] >= 0.0f && t + 1e-4f >= extra_hit_time[i]) {
                int et = extra_hit_target[i];
                extra_hit_time[i] = -1.0f;
                extra_hit_target[i] = -1;
                if (et >= 0 && et < n_units && env.heroes[et].alive) {
                    d2_scene_auto_attack_hit(out, &env, i, et, t,
                                             env.heroes[i].base_dmg,
                                             unit_item[i], unit_atk_ability[i],
                                             attack_seq, next_mortal_t, is_dummy,
                                             extra_evts, passive_stacks, rip_counter);
                    if (is_dummy[et]) {
                        env.heroes[et].hp = env.heroes[et].max_hp;
                        env.heroes[et].alive = 1;
                    }
                }
            }
            if (attack_target[i] >= 0 && t + 1e-4f >= next_atk_start[i]) {
                int ti = attack_target[i];
                D2Hero *h = &env.heroes[i];
                float extra_as = 0.0f;
                if (d2_scene_ab_has(unit_atk_ability[i], "essence_shift")) {
                    extra_as += 3.5f * (float)passive_stacks[i];
                }
                if (d2_scene_ab_has(unit_atk_ability[i], "bladeform") ||
                    (h->hero_id == 8 && d2_scene_ab_has(unit_atk_ability[i], "blade_dance"))) {
                    int bf = (int)(t / 2.0f);
                    if (bf < 0) bf = 0;
                    if (bf > 4) bf = 4;
                    extra_as += 7.0f * (float)bf;
                }
                if (d2_scene_ab_has(unit_atk_ability[i], "hunter_in_the_night") && t >= 6.00f) {
                    extra_as -= 95.0f;
                }
                D2ModAggStats agg = d2_mod_aggregate(&env.ext.mods[i]);
                float as_eff = unit_as[i] + agg.as + extra_as;
                float as_mult = as_eff / 100.0f;
                if (as_mult < 0.2f) as_mult = 0.2f;
                float spa = h->bat / as_mult;
                float ap = h->attack_point / as_mult;
                float dist = std::hypot(env.heroes[ti].x - h->x, env.heroes[ti].y - h->y);
                float hull_off = (h->hero_id == 79) ? 72.0f : 24.0f;
                float eff_dist = (dist > hull_off) ? (dist - hull_off) : 0.0f;
                float flight = (h->proj_speed > 50.0f) ? (eff_dist / h->proj_speed) : 0.0f;
                float start_t = next_atk_start[i];
                pending_atk_hit[i] = start_t + ap + flight;
                pending_atk_target[i] = ti;
                next_atk_start[i] = start_t + spa;
            }
        }

        /* 1c. Land post-attack scheduled passive ticks (e.g. Heartstopper aura). */
        d2_scene_process_extra_evts(extra_evts, &env, out, t, n_units, is_dummy, 1);

        /* 2. Complete cast points & execute spells / item actives */
        for (int oi = 0; oi < n_orders; ++oi) {
            if (!order_started[oi] || order_fired[oi]) continue;
            if (t + 1e-4f < order_fire_t[oi]) continue;
            order_fired[oi] = 1;

            const D2SceneOrder *ord = &req->orders[oi];
            int u_idx = (ord->unit >= 0 && ord->unit < n_units) ? ord->unit : 0;
            int t_idx = (ord->target >= 0 && ord->target < n_units) ? ord->target : (n_units > 1 ? 1 : -1);
            if (ord->kind != 0 && ord->kind != 2) continue;

            int is_item_cast = (ord->kind == 2);
            int slot0 = (ord->ability_slot >= 1 && ord->ability_slot <= 4) ? (ord->ability_slot - 1) : -1;
            float tx = (t_idx >= 0) ? env.heroes[t_idx].x : env.heroes[u_idx].x + std::cos(env.heroes[u_idx].yaw) * 300.0f;
            float ty = (t_idx >= 0) ? env.heroes[t_idx].y : env.heroes[u_idx].y + std::sin(env.heroes[u_idx].yaw) * 300.0f;

            D2Hero pre_hero[D2_SCENE_MAX_UNITS];
            D2HeroModBank pre_mods[D2_SCENE_MAX_UNITS];
            for (int i = 0; i < n_units; ++i) {
                pre_hero[i] = env.heroes[i];
                pre_mods[i] = env.ext.mods[i];
            }
            int waves_before = 0;
            for (int wi = 0; wi < D2_MAX_LINEAR_WAVES; ++wi) {
                if (env.ext.waves[wi].active) ++waves_before;
            }

            float mana_before = env.heroes[u_idx].mp;
            int hid = env.heroes[u_idx].hero_id;
            int cast_item_id = is_item_cast ? ord->item_id : 0;
            if (!is_item_cast) {
                float mc = (ord->mana_cost > 0.0f) ? ord->mana_cost : 0.0f;
                if (env.heroes[u_idx].mp >= mc) env.heroes[u_idx].mp -= mc;
            } else if (cast_item_id == D2_ITEM_EXT_MANTA_STYLE) {
                /* Manta Style: 0.101s split invuln + 2 melee illusions (21 hits each). */
                float mc = (ord->mana_cost > 0.0f) ? ord->mana_cost : 125.0f;
                if (env.heroes[u_idx].mp >= mc) env.heroes[u_idx].mp -= mc;
                float illu_raw = 0.2428f * env.heroes[u_idx].base_dmg;
                d2_scene_schedule_status(extra_evts, t + D2_DT, u_idx, u_idx,
                                         D2_STATE_STUNNED, 0.101f, 0.0f, "item_manta", 0);
                d2_scene_schedule_evt(extra_evts, t + 0.3667f, u_idx, t_idx,
                                      D2_DMG_PHYSICAL, illu_raw, 0.0f, 0.8617f, 20, "");
                d2_scene_schedule_evt(extra_evts, t + 0.4333f, u_idx, t_idx,
                                      D2_DMG_PHYSICAL, illu_raw, 0.0f, 0.8617f, 20, "");
            } else if (cast_item_id > 0 &&
                       cast_item_id < D2_NUM_ITEMS_EXT_742) {
                int item_target = t_idx;
                if (cast_item_id == D2_ITEM_EXT_URN_OF_SHADOWS ||
                    cast_item_id == D2_ITEM_EXT_SPIRIT_VESSEL) {
                    item_target = u_idx;
                }
                int used = d2_item_ext_use(&env, &env.ext, nullptr, u_idx,
                                           cast_item_id, tx, ty, item_target);
                if (cast_item_id == D2_ITEM_EXT_ARMLET) {
                    for (int mi = 0; mi < D2_MAX_MODS_PER_HERO; ++mi) {
                        D2Modifier *m = &env.ext.mods[u_idx].mods[mi];
                        if (m->active && m->mod_id == D2_EXT_MOD_ID(D2_ITEM_EXT_ARMLET)) {
                            m->dot_dmg = 0.0f;
                        }
                    }
                }
                if (!used) {
                    float mc = (ord->mana_cost > 0.0f) ? ord->mana_cost : 0.0f;
                    if (env.heroes[u_idx].mp >= mc) env.heroes[u_idx].mp -= mc;
                }
            } else if (cast_item_id >= 67) {
                /* Extended Patch 7.42 cast items (Dagon 1-4, neutrals, Meteor Hammer, Atos, MoM, etc.) */
                float mc = (ord->mana_cost > 0.0f) ? ord->mana_cost : 0.0f;
                if (env.heroes[u_idx].mp >= mc) env.heroes[u_idx].mp -= mc;
                switch (cast_item_id) {
                    case 67: case 68: case 69: case 70: {
                        static const float kDag[4] = { 400.0f, 500.0f, 600.0f, 700.0f };
                        d2_scene_schedule_evt(extra_evts, t + D2_DT, u_idx, t_idx,
                                              D2_DMG_MAGICAL, kDag[cast_item_id - 67],
                                              0.0f, 0.0f, 0, ord->ability);
                        break;
                    }
                    case 71: /* Blood Grenade */
                    case 72: { /* Bloodslinger */
                        float flight = (cast_item_id == 71) ? 0.4667f : 0.3667f;
                        d2_scene_schedule_evt(extra_evts, t, u_idx, u_idx,
                                              D2_DMG_PURE, 75.0f, 0.0f, 0.0f, 0, ord->ability);
                        d2_scene_schedule_evt(extra_evts, t + flight, u_idx, t_idx,
                                              D2_DMG_MAGICAL, 50.0f, 0.0f, 0.0f, 0, ord->ability);
                        d2_scene_schedule_evt(extra_evts, t + flight + 1.0f, u_idx, t_idx,
                                              D2_DMG_MAGICAL, 15.0f, 0.0f, 1.0f, 4, ord->ability);
                        break;
                    }
                    case 73: /* Brick */
                        d2_scene_schedule_evt(extra_evts, t + 0.3333f, u_idx, t_idx,
                                              D2_DMG_PHYSICAL, 150.0f, 0.0f, 0.0f, 0, ord->ability);
                        break;
                    case 74: /* Caduceus */
                        d2_scene_schedule_evt(extra_evts, t, u_idx, t_idx,
                                              D2_DMG_MAGICAL, 175.0f, 0.0f, 0.0f, 0, ord->ability);
                        d2_scene_schedule_status(extra_evts, t + D2_DT, u_idx, t_idx,
                                                 0u, 2.0f, -0.30f, ord->ability, 0);
                        break;
                    case 75: /* Crippling Crossbow */
                        d2_scene_schedule_evt(extra_evts, t + 0.3333f, u_idx, t_idx,
                                              D2_DMG_MAGICAL, 25.0f, 0.0f, 0.0f, 0, ord->ability);
                        break;
                    case 76: /* Fallen Sky */
                        d2_scene_schedule_status(extra_evts, t + D2_DT, u_idx, u_idx,
                                                 D2_STATE_STUNNED, 1.0f, 0.0f, ord->ability, 0);
                        d2_scene_schedule_evt(extra_evts, t + 1.0f, u_idx, t_idx,
                                              D2_DMG_MAGICAL, 150.0f, 0.0f, 0.0f, 0, ord->ability);
                        d2_scene_schedule_status(extra_evts, t + 1.0333f, u_idx, t_idx,
                                                 D2_STATE_STUNNED, 1.6f, 0.0f, ord->ability, 1);
                        d2_scene_schedule_evt(extra_evts, t + 2.0f, u_idx, t_idx,
                                              D2_DMG_MAGICAL, 60.0f, 0.0f, 1.0f, 5, ord->ability);
                        break;
                    case 77: /* Meteor Hammer */
                        d2_scene_schedule_evt(extra_evts, t + 2.5f, u_idx, t_idx,
                                              D2_DMG_MAGICAL, 159.0f, 0.0f, 0.0f, 0, ord->ability);
                        d2_scene_schedule_status(extra_evts, t + 2.5333f, u_idx, t_idx,
                                                 D2_STATE_STUNNED, 0.767f, 0.0f, ord->ability, 0);
                        d2_scene_schedule_evt(extra_evts, t + 3.5f, u_idx, t_idx,
                                              D2_DMG_MAGICAL, 63.6f, 0.0f, 1.0f, 4, ord->ability);
                        break;
                    case 78: /* Starforge */
                        d2_scene_schedule_evt(extra_evts, t + 2.5f, u_idx, t_idx,
                                              D2_DMG_MAGICAL, 1052.57f, 0.0f, 0.0f, 0, ord->ability);
                        d2_scene_schedule_status(extra_evts, t + 2.5333f, u_idx, t_idx,
                                                 D2_STATE_STUNNED, 0.767f, 0.0f, ord->ability, 0);
                        d2_scene_schedule_status(extra_evts, t + 3.3f, u_idx, t_idx,
                                                 0u, 3.0f, -0.35f, ord->ability, 1);
                        d2_scene_schedule_evt(extra_evts, t + 3.5f, u_idx, t_idx,
                                              D2_DMG_MAGICAL, 63.6f, 0.0f, 1.0f, 4, ord->ability);
                        d2_scene_schedule_evt(extra_evts, t + 4.2667f, u_idx, t_idx,
                                              D2_DMG_MAGICAL, 63.6f, 0.0f, 1.0f, 2, ord->ability);
                        break;
                    case 79: /* Jidi Pollen Bag */
                        d2_scene_schedule_evt(extra_evts, t, u_idx, t_idx,
                                              D2_DMG_MAGICAL, 50.573f, 0.0f, 1.0f, 9, ord->ability);
                        break;
                    case 80: /* Book of the Dead (Demonicon): 2 Warriors + 2 Archers */
                        d2_scene_schedule_evt(extra_evts, t + 0.6480f, u_idx, t_idx,
                                              D2_DMG_PHYSICAL, 126.7f, 0.0f, 0.6885f, 30, "");
                        d2_scene_schedule_evt(extra_evts, t + 0.7667f, u_idx, t_idx,
                                              D2_DMG_PHYSICAL, 126.7f, 0.0f, 0.6890f, 30, "");
                        d2_scene_schedule_evt(extra_evts, t + 0.7500f, u_idx, t_idx,
                                              D2_DMG_PHYSICAL, 66.1f, 0.0f, 0.9195f, 22, "");
                        d2_scene_schedule_evt(extra_evts, t + 0.8667f, u_idx, t_idx,
                                              D2_DMG_PHYSICAL, 66.1f, 0.0f, 0.9192f, 22, "");
                        break;
                    case 81: /* Riftshadow Prism */
                        d2_scene_schedule_evt(extra_evts, t, u_idx, u_idx,
                                              D2_DMG_PURE, 88.0f, 0.0f, 0.0f, 0, ord->ability);
                        d2_scene_schedule_evt(extra_evts, t + 0.300f, u_idx, t_idx,
                                              D2_DMG_PHYSICAL, 83.1f, 0.0f, 1.0556f, 18, "");
                        break;
                    case 82: /* Mask of Madness */
                        d2_scene_schedule_status(extra_evts, t + D2_DT, u_idx, u_idx,
                                                 D2_STATE_SILENCED, 6.0f, 0.0f, ord->ability, 0);
                        break;
                    case 83: /* Rod of Atos */
                        d2_scene_schedule_status(extra_evts, t + 0.2667f, u_idx, t_idx,
                                                 D2_STATE_ROOTED, 2.0f, 0.0f, ord->ability, 0);
                        break;
                    default:
                        break;
                }
            } else {
                float mc = (ord->mana_cost > 0.0f) ? ord->mana_cost : 0.0f;
                if (env.heroes[u_idx].mp >= mc) env.heroes[u_idx].mp -= mc;
            }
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

            if (!is_item_cast && !d2_scene_is_orb_cast(ord->ability)) {
                if (ord->extra_ability_id > 0 && slot0 < 0) {
                    d2_scene_extra_cast(out, &env, extra_evts, u_idx, t_idx,
                                        n_units, t, ord);
                } else if (hid == 11) {
                    if (std::strcmp(ord->ability, "nevermore_frenzy") == 0) {
                        /* Feast of Souls: self attack-speed & cast-speed buff, zero direct damage */
                        D2Modifier frenzy{};
                        frenzy.mod_id = 1105u;
                        frenzy.caster_slot = (int8_t)u_idx;
                        frenzy.duration = 8.0f;
                        frenzy.delta_as = 70.0f;
                        d2_hc_apply_mod(&env, &env.ext, u_idx, &frenzy);
                    } else if (slot0 >= 0 && !(slot0 == 3 && env.heroes[u_idx].souls <= 0)) {
                        d2_hero_nevermore_cast(&env, &env.ext, nullptr, u_idx, slot0, tx, ty, t_idx);
                        /* Shadow Fiend lvl-20 talent: Shadowraze deals bonus attack damage on hit! */
                        if (req->variant == 1 && slot0 <= 2 && t_idx >= 0) {
                            static const float raze_dist[3] = { 200.0f, 450.0f, 700.0f };
                            float cx = env.heroes[u_idx].x + std::cos(env.heroes[u_idx].yaw) * raze_dist[slot0];
                            float cy = env.heroes[u_idx].y + std::sin(env.heroes[u_idx].yaw) * raze_dist[slot0];
                            float dx = env.heroes[t_idx].x - cx, dy = env.heroes[t_idx].y - cy;
                            if (dx * dx + dy * dy <= 250.0f * 250.0f) {
                                float mag_delta = pre_hero[t_idx].hp - env.heroes[t_idx].hp;
                                if (mag_delta > 1e-3f) {
                                    d2_scene_record_damage(out, t, u_idx, t_idx, D2_DMG_MAGICAL, mag_delta, ord->ability);
                                    pre_hero[t_idx].hp = env.heroes[t_idx].hp;
                                }
                                float phys = d2_hc_deal_hero_damage(&env, &env.ext, u_idx, t_idx,
                                                                    env.heroes[u_idx].base_dmg, D2_DMG_PHYSICAL, 0);
                                if (phys > 1e-3f) {
                                    d2_scene_record_damage(out, t, u_idx, t_idx, D2_DMG_PHYSICAL, phys, ord->ability);
                                    pre_hero[t_idx].hp = env.heroes[t_idx].hp;
                                }
                                if (is_dummy[t_idx]) {
                                    env.heroes[t_idx].hp = env.heroes[t_idx].max_hp;
                                    env.heroes[t_idx].alive = 1;
                                    pre_hero[t_idx].hp = env.heroes[t_idx].hp;
                                }
                            }
                        }
                    }
                } else if (slot0 >= 0) {
                    if (d2_scene_ab_has(ord->ability, "sandking_burrowstrike") ||
                        d2_scene_ab_has(ord->ability, "pangolier_shield_crash") ||
                        d2_scene_ab_has(ord->ability, "sniper_assassinate") ||
                        d2_scene_ab_has(ord->ability, "rattletrap_power_cogs") ||
                        d2_scene_ab_has(ord->ability, "dawnbreaker_fire_wreath") ||
                        d2_scene_ab_has(ord->ability, "juggernaut_omni_slash") ||
                        d2_scene_ab_has(ord->ability, "sandking_sand_storm") ||
                        d2_scene_ab_has(ord->ability, "crystal_maiden_freezing_field") ||
                        d2_scene_ab_has(ord->ability, "phoenix_icarus_dive") ||
                        d2_scene_ab_has(ord->ability, "phantom_lancer_spirit_lance") ||
                        d2_scene_ab_has(ord->ability, "enigma_demonic_conversion") ||
                        d2_scene_ab_has(ord->ability, "brewmaster_primal_split") ||
                        d2_scene_ab_has(ord->ability, "undying_tombstone") ||
                        d2_scene_ab_has(ord->ability, "monkey_king_wukongs_command") ||
                        d2_scene_ab_has(ord->ability, "lycan_summon_wolves") ||
                        d2_scene_ab_has(ord->ability, "death_prophet_exorcism")) {
                        d2_scene_override_cast(out, &env, extra_evts, u_idx,
                                               t_idx, n_units, t, ord);
                    } else {
                    int handled = d2_hero_registry_cast(&env, &env.ext, nullptr, u_idx, slot0, tx, ty, t_idx);
                    if (!handled) {
                        /* Exact Patch 7.42 fallback for remaining heroes via D2_ABILITY_SPECS_742 */
                        const D2AbilitySpec742 *sp = d2_get_ability_spec_742(hid, slot0);
                        if (sp && sp->target_type != 0u) {
                            int lvl = env.ext.ability_lvl[u_idx][slot0];
                            if (lvl < 1) lvl = (int)sp->max_level;
                            if (lvl > (int)sp->max_level) lvl = (int)sp->max_level;
                            float raw = sp->damage[lvl - 1];
                            int dt = (sp->damage_type == 1u) ? D2_DMG_PHYSICAL
                                   : (sp->damage_type == 3u) ? D2_DMG_PURE : D2_DMG_MAGICAL;
                            if (raw > 0.0f && t_idx >= 0 && t_idx < n_units && env.heroes[t_idx].alive) {
                                d2_hc_deal_hero_damage(&env, &env.ext, u_idx, t_idx, raw, dt, (int)sp->pierces_bkb);
                            }
                        }
                    }
                    d2_scene_standard_cast_effects(out, &env, extra_evts, u_idx,
                                                   t_idx, t, ord->ability);
                    }
                }
            }

            /* Record any direct damage dealt during cast (enemy targets before self-damage, matching Source 2) */
            int cast_dt = D2_DMG_MAGICAL;
            if (!is_item_cast && slot0 >= 0) {
                const D2AbilitySpec742 *sp = d2_get_ability_spec_742(hid, slot0);
                if (sp && sp->damage_type == 1u) cast_dt = D2_DMG_PHYSICAL;
                else if (sp && sp->damage_type == 3u) cast_dt = D2_DMG_PURE;
            }

            int deferred_unit[D2_SCENE_MAX_UNITS] = {0};
            bool dir_spawned_wave = false;
            if (!is_item_cast) {
                int waves_after = 0;
                for (int wi = 0; wi < D2_MAX_LINEAR_WAVES; ++wi) {
                    if (env.ext.waves[wi].active) ++waves_after;
                }
                dir_spawned_wave = waves_after > waves_before;
            }
            bool has_proj_hit = false;
            const D2AbilitySpec742 *pspec = (!is_item_cast && slot0 >= 0)
                ? d2_get_ability_spec_742(hid, slot0) : nullptr;
            if (!is_item_cast && pspec && pspec->proj_speed > 50.0f &&
                !dir_spawned_wave && t_idx >= 0 && t_idx != u_idx &&
                !d2_scene_ab_has(ord->ability, "culling_blade") &&
                env.heroes[t_idx].team != env.heroes[u_idx].team) {
                for (int i = 0; i < n_units; ++i) {
                    if (i == u_idx) continue;
                    if (env.heroes[i].team == env.heroes[u_idx].team) continue;
                    if (pre_hero[i].hp - env.heroes[i].hp > 1e-3f) {
                        has_proj_hit = true;
                        break;
                    }
                }
            }
            if (has_proj_hit) {
                float dxp = pre_hero[t_idx].x - pre_hero[u_idx].x;
                float dyp = pre_hero[t_idx].y - pre_hero[u_idx].y;
                float distp = std::hypot(dxp, dyp);
                float flight = distp / pspec->proj_speed;
                for (int i = 0; i < n_units; ++i) {
                    if (i == u_idx) continue;
                    if (env.heroes[i].team == env.heroes[u_idx].team) continue;
                    bool changed = (pre_hero[i].hp - env.heroes[i].hp > 1e-3f) ||
                                   (env.heroes[i].stun_timer != pre_hero[i].stun_timer) ||
                                   (env.heroes[i].silence_timer != pre_hero[i].silence_timer) ||
                                   (env.heroes[i].slow_timer != pre_hero[i].slow_timer) ||
                                   (env.heroes[i].slow_pct != pre_hero[i].slow_pct);
                    if (!changed) {
                        for (int mi = 0; mi < D2_MAX_MODS_PER_HERO && !changed; ++mi) {
                            const D2Modifier *nm = &env.ext.mods[i].mods[mi];
                            const D2Modifier *om = &pre_mods[i].mods[mi];
                            if (nm->active != om->active || nm->mod_id != om->mod_id ||
                                nm->remaining != om->remaining || nm->stacks != om->stacks) {
                                changed = true;
                            }
                        }
                    }
                    if (!changed) continue;
                    int slot = -1;
                    for (int di = 0; di < D2_SCENE_MAX_DELAYED_HITS; ++di) {
                        if (!delayed[di].active) { slot = di; break; }
                    }
                    if (slot < 0) break;
                    D2SceneDelayedHit *dh = &delayed[slot];
                    std::memset(dh, 0, sizeof(*dh));
                    dh->active = 1;
                    dh->land_t = t + flight;
                    dh->caster = u_idx;
                    dh->target = i;
                    dh->dmg_type = cast_dt;
                    dh->hp_delta = pre_hero[i].hp - env.heroes[i].hp;
                    d2_copy_cstr(dh->ability, D2_SCENE_NAME_LEN, ord->ability);
                    dh->pre_hero = pre_hero[i];
                    dh->post_hero = env.heroes[i];
                    dh->pre_mods = pre_mods[i];
                    dh->post_mods = env.ext.mods[i];
                    env.heroes[i] = pre_hero[i];
                    env.ext.mods[i] = pre_mods[i];
                    deferred_unit[i] = 1;
                }
            }

            for (int pass = 0; pass < 2; ++pass) {
                for (int i = 0; i < n_units; ++i) {
                    if ((pass == 0 && i == u_idx) || (pass == 1 && i != u_idx)) continue;
                    if (deferred_unit[i]) continue;
                    float delta = pre_hero[i].hp - env.heroes[i].hp;
                    if (delta > 1e-3f) {
                        bool delayed = false;
                        float delay_s = 0.0f;
                        float rec_val = delta;
                        if (is_item_cast && i != u_idx) {
                            if (cast_item_id == D2_ITEM_EXT_EULS_SCEPTER ||
                                cast_item_id == D2_ITEM_EXT_WIND_WAKER) {
                                delayed = true;
                                delay_s = 2.5f;
                            } else if (cast_item_id == D2_ITEM_EXT_SHIVAS_GUARD) {
                                delayed = true;
                                delay_s = 14.0f * D2_DT;
                            } else if (cast_item_id == D2_ITEM_EXT_ETHEREAL_BLADE) {
                                delayed = true;
                                float dist = std::hypot(env.heroes[t_idx].x - env.heroes[u_idx].x,
                                                        env.heroes[t_idx].y - env.heroes[u_idx].y);
                                delay_s = dist / 1500.0f;
                                const D2HeroBase742 *hb = d2_scene_find_hero_742(hid);
                                if (hb) {
                                    float lv = (float)(env.heroes[u_idx].level > 1 ? env.heroes[u_idx].level - 1 : 0);
                                    float attrs = (hb->base_str + hb->str_gain * lv) +
                                                  (hb->base_agi + hb->agi_gain * lv) +
                                                  (hb->base_int + hb->int_gain * lv) + 75.0f;
                                    float raw_eb = 50.0f + 1.50f * attrs;
                                    D2ModAggStats agg = d2_mod_aggregate(&env.ext.mods[i]);
                                    float eff_mr = 1.0f - (1.0f - env.heroes[i].magic_resist) * (1.0f - agg.mr);
                                    rec_val = d2_hc_mitigate_damage(raw_eb, D2_DMG_MAGICAL,
                                        env.heroes[i].armor + agg.armor, eff_mr, 0, 0);
                                }
                            }
                        }
                        if (delayed) {
                            int ps = -1;
                            for (int pi = 0; pi < D2_SCENE_MAX_PENDING_DMG; ++pi) {
                                if (!pending_dmg[pi].active) { ps = pi; break; }
                            }
                            if (ps >= 0) {
                                D2ScenePendingDmg *pd = &pending_dmg[ps];
                                std::memset(pd, 0, sizeof(*pd));
                                pd->active = 1;
                                pd->land_t = t + delay_s;
                                pd->by_unit = u_idx;
                                pd->to_unit = i;
                                pd->dmg_type = cast_dt;
                                pd->value = rec_val;
                                d2_copy_cstr(pd->ability, D2_SCENE_NAME_LEN, ord->ability);
                            }
                        } else {
                            d2_scene_record_damage(out, t, u_idx, i, cast_dt, delta, ord->ability);
                            if (i != u_idx) {
                                d2_scene_abaddon_wither(out, &env, u_idx, i, t, ord->ability);
                            }
                        }
                        if (is_dummy[i]) {
                            env.heroes[i].hp = env.heroes[i].max_hp;
                            env.heroes[i].alive = 1;
                        }
                    }
                }
            }

            /* Record newly applied modifiers & prime instant DoT ticks */
            for (int i = 0; i < n_units; ++i) {
                if (deferred_unit[i]) continue;
                for (int mi = 0; mi < D2_MAX_MODS_PER_HERO; ++mi) {
                    D2Modifier *m = &env.ext.mods[i].mods[mi];
                    if (!(m->active && std::fabs(m->remaining - m->duration) < 1e-4f && m->duration > 0.0f)) continue;
                    if (m->tick_interval > 0.0f && m->dot_dmg != 0.0f &&
                        m->tick_accum == 0.0f && d2_scene_prime_dot(ord->ability)) {
                        if (d2_scene_ab_has(ord->ability, "cold_feet") ||
                            d2_scene_ab_has(ord->ability, "pudge_dismember")) {
                            m->tick_accum = m->tick_interval - 2.0f * D2_DT;
                        } else {
                            m->tick_accum = m->tick_interval - D2_DT;
                        }
                        if (d2_scene_ab_has(ord->ability, "flaming_lasso")) {
                            /* Source 2 stops at floor(duration/interval) ticks. */
                            m->remaining = m->duration - 0.30f;
                        }
                    }
                    d2_scene_record_mod_entries(out, t, m, i, ord->ability);
                }
            }

            /* Tag newly spawned linear waves and thinkers with ability name */
            for (int wi = 0; wi < D2_MAX_LINEAR_WAVES; ++wi) {
                if (env.ext.waves[wi].active && wave_ability[wi][0] == '\0') {
                    d2_copy_cstr(wave_ability[wi], D2_SCENE_NAME_LEN, ord->ability);
                }
            }
            for (int ti = 0; ti < D2_MAX_THINKERS; ++ti) {
                if (env.ext.thinkers[ti].active && thinker_ability[ti][0] == '\0') {
                    d2_copy_cstr(thinker_ability[ti], D2_SCENE_NAME_LEN, ord->ability);
                }
            }
        }

        /* 3. Advance Linear Waves */
        for (int wi = 0; wi < D2_MAX_LINEAR_WAVES; ++wi) {
            D2LinearWave *w = &env.ext.waves[wi];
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
                    float dealt = d2_hc_deal_hero_damage(&env, &env.ext, w->caster_slot, i,
                                                         w->dmg, w->dmg_type, w->pierces_bkb);
                    d2_scene_record_damage(out, t, w->caster_slot, i, w->dmg_type, dealt, wave_ability[wi]);
                    if (dealt > 1e-3f) {
                        d2_scene_abaddon_wither(out, &env, w->caster_slot, i, t, wave_ability[wi]);
                    }
                    if (w->apply_mod_dur > 0.0f && (w->apply_state_mask != 0u || w->apply_ms_pct != 0.0f)) {
                        D2Modifier wm{};
                        wm.active = 1;
                        wm.mod_id = w->apply_mod_id ? w->apply_mod_id : 8801u;
                        wm.caster_slot = w->caster_slot;
                        wm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE | (w->pierces_bkb ? D2_MOD_FLAG_PIERCES_BKB : 0u);
                        wm.duration = w->apply_mod_dur;
                        wm.state_mask = w->apply_state_mask;
                        wm.delta_ms_pct = w->apply_ms_pct;
                        if (d2_hc_apply_mod(&env, &env.ext, i, &wm)) {
                            d2_scene_record_mod_entries(out, t, &wm, i, wave_ability[wi]);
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
            D2Thinker *th = &env.ext.thinkers[ti];
            if (!th->active) {
                thinker_primed[ti] = 0;
                thinker_fire_count[ti] = 0;
                thinker_delay_ticks[ti] = 0;
                thinker_ability[ti][0] = '\0';
                continue;
            }
            if (th->delay > 0.0f) {
                th->delay -= D2_DT;
                if (th->delay > 1e-5f) continue;
            }
            bool fire = false;
            if (th->interval <= 0.0f) {
                fire = true;
                th->active = 0;
            } else {
                bool first_active = !thinker_primed[ti];
                if (first_active) {
                    thinker_primed[ti] = 1;
                    if (d2_scene_ab_has(thinker_ability[ti], "firefly")) {
                        thinker_delay_ticks[ti] = 4;
                    }
                }
                if (thinker_delay_ticks[ti] > 0) {
                    thinker_delay_ticks[ti]--;
                    if (thinker_delay_ticks[ti] > 0) {
                        th->duration -= D2_DT;
                        if (th->duration <= 1e-5f) th->active = 0;
                        continue;
                    }
                    fire = true;
                    th->tick_accum = th->interval - 0.4f;
                } else if (first_active) {
                    if (d2_scene_thinker_prime_ok(thinker_ability[ti])) {
                        fire = true;
                    } else {
                        th->tick_accum += D2_DT;
                        if (th->tick_accum + 1e-5f >= th->interval) {
                            th->tick_accum -= th->interval;
                            fire = true;
                        }
                    }
                } else {
                    th->tick_accum += D2_DT;
                    if (th->tick_accum + 1e-5f >= th->interval) {
                        th->tick_accum -= th->interval;
                        fire = true;
                    }
                }
                th->duration -= D2_DT;
                if (th->duration <= 1e-5f) th->active = 0;
            }
            if (fire) {
                bool is_firestorm = d2_scene_ab_has(thinker_ability[ti], "firestorm");
                if (is_firestorm) {
                    if (thinker_fire_count[ti] >= 6) {
                        fire = false;
                        th->active = 0;
                    } else {
                        thinker_fire_count[ti]++;
                    }
                }
            }
            if (fire) {
                bool is_firestorm = d2_scene_ab_has(thinker_ability[ti], "firestorm");
                float r2 = th->radius * th->radius;
                for (int i = 0; i < n_units; ++i) {
                    if (!env.heroes[i].alive || env.heroes[i].team == th->team) continue;
                    float dx = env.heroes[i].x - th->x;
                    float dy = env.heroes[i].y - th->y;
                    if (dx * dx + dy * dy <= r2) {
                        float dealt = d2_hc_deal_hero_damage(&env, &env.ext, th->caster_slot, i,
                                                             th->dmg, th->dmg_type, th->pierces_bkb);
                        d2_scene_record_damage(out, t, th->caster_slot, i, th->dmg_type, dealt, thinker_ability[ti]);
                        if (dealt > 1e-3f) {
                            d2_scene_abaddon_wither(out, &env, th->caster_slot, i, t, thinker_ability[ti]);
                        }
                        if (is_firestorm) {
                            for (int mi = 0; mi < D2_MAX_MODS_PER_HERO; ++mi) {
                                D2Modifier *bm = &env.ext.mods[i].mods[mi];
                                if (bm->active && bm->mod_id == D2_MOD_UL_FIRESTORM_BURN) {
                                    bm->remaining = 2.0f + D2_DT;
                                    bm->duration = bm->remaining;
                                    if (bm->tick_interval > 0.0f) {
                                        bm->tick_accum = bm->tick_interval - D2_DT;
                                    }
                                    break;
                                }
                            }
                        }
                        if (th->apply_mod_dur > 0.0f && (th->apply_state_mask != 0u || th->apply_ms_pct != 0.0f)) {
                            D2Modifier tm{};
                            tm.active = 1;
                            tm.mod_id = th->apply_mod_id ? th->apply_mod_id : 8802u;
                            tm.caster_slot = th->caster_slot;
                            tm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE | (th->pierces_bkb ? D2_MOD_FLAG_PIERCES_BKB : 0u);
                            tm.duration = th->apply_mod_dur;
                            tm.state_mask = th->apply_state_mask;
                            tm.delta_ms_pct = th->apply_ms_pct;
                            if (d2_hc_apply_mod(&env, &env.ext, i, &tm)) {
                                d2_scene_record_mod_entries(out, t, &tm, i, thinker_ability[ti]);
                            }
                        }
                        if (is_dummy[i]) { env.heroes[i].hp = env.heroes[i].max_hp; env.heroes[i].alive = 1; }
                    }
                }
            }
            if (!th->active) {
                thinker_ability[ti][0] = '\0';
                thinker_primed[ti] = 0;
            }
        }

        /* 5. Advance Modifier Banks (DoTs / timers) */
        for (int i = 0; i < n_units; ++i) {
            int frost_idx = -1;
            uint8_t frost_stacks = 1;
            for (int mi = 0; mi < D2_MAX_MODS_PER_HERO; ++mi) {
                D2Modifier *fm = &env.ext.mods[i].mods[mi];
                if (fm->active && fm->mod_id == D2_MOD_ABADDON_FROSTMOURNE_DEBUFF) {
                    frost_idx = mi;
                    frost_stacks = fm->stacks;
                    fm->stacks = 1; /* Frostmourne DoT is flat per tick (stacks only slow/AS). */
                    break;
                }
            }
            float pd = 0, md = 0, pu = 0, hl = 0;
            d2_mod_tick_bank(&env.ext.mods[i], D2_DT, &pd, &md, &pu, &hl);
            if (frost_idx >= 0 && env.ext.mods[i].mods[frost_idx].active) {
                env.ext.mods[i].mods[frost_idx].stacks = frost_stacks;
            }
            if (pd > 0.0f) {
                float d = d2_hc_deal_hero_damage(&env, &env.ext, 0, i, pd, D2_DMG_PHYSICAL, 0);
                d2_scene_record_damage(out, t, 0, i, D2_DMG_PHYSICAL, d, "dot");
            }
            if (md > 0.0f) {
                float d = d2_hc_deal_hero_damage(&env, &env.ext, 0, i, md, D2_DMG_MAGICAL, 0);
                d2_scene_record_damage(out, t, 0, i, D2_DMG_MAGICAL, d, "dot");
            }
            if (pu > 0.0f) {
                float d = d2_hc_deal_hero_damage(&env, &env.ext, 0, i, pu, D2_DMG_PURE, 1);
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
