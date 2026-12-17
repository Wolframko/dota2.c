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

static void d2_scene_auto_attack_hit(D2SceneResult *out, D2EnvState *env,
                                     int attacker, int target, float t,
                                     float base_dmg, int equipped_item_id,
                                     const char *atk_ab,
                                     int *attack_seq, float *next_mortal_t,
                                     int *is_dummy) {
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
    }

    /* Passive attack-speed / damage auras that live applies before the swing. */
    if (hid == 95 && d2_scene_ab_has(atk_ab, "fervor")) {
        if (attack_seq[attacker] > 0) {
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
            int rank = d2_hc_ability_rank(env, ext, attacker, 2);
            d2_hero_fv_time_lock_proc(env, ext, attacker, target, rank);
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
        case 67: { /* Spectre Desolate (separate pure bonus event first) */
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
        default:
            dealt = d2_hc_deal_hero_damage(env, ext, attacker, target, raw,
                                           D2_DMG_PHYSICAL, 0);
            break;
    }

    if (dealt > 1e-3f) {
        d2_scene_record_damage(out, t, attacker, target, D2_DMG_PHYSICAL,
                               dealt + item_extra, "");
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

    for (int i = 0; i < D2_SCENE_MAX_UNITS; ++i) {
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
        unit_item[i] = u->equipped_item_id;
        if (u->equipped_item_id > 0) {
            d2_item_ext_apply_passives(h, u->equipped_item_id);
        }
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

    float dur_s = (req->duration_s > 0.1f && req->duration_s <= 60.0f) ? req->duration_s : 10.0f;

    for (int tick = 0; ; ++tick) {
        float t = (float)tick * D2_DT;
        if (t > dur_s + 1e-4f) break;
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
                next_atk_start[u_idx] = t + D2_DT;
                d2_copy_cstr(unit_atk_ability[u_idx], D2_SCENE_NAME_LEN, ord->ability);
                order_fired[oi] = 1;
            } else {
                order_fired[oi] = 1;
            }
        }

        /* 1b. Persistent auto-attack scheduling & landing */
        for (int i = 0; i < n_units; ++i) {
            if (pending_atk_hit[i] >= 0.0f && t + 3e-3f >= pending_atk_hit[i]) {
                int ti = pending_atk_target[i];
                pending_atk_hit[i] = -1.0f;
                pending_atk_target[i] = -1;
                if (ti >= 0 && ti < n_units && env.heroes[ti].alive) {
                    d2_scene_auto_attack_hit(out, &env, i, ti, t,
                                             env.heroes[i].base_dmg,
                                             unit_item[i], unit_atk_ability[i],
                                             attack_seq, next_mortal_t, is_dummy);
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
                                             attack_seq, next_mortal_t, is_dummy);
                    if (is_dummy[et]) {
                        env.heroes[et].hp = env.heroes[et].max_hp;
                        env.heroes[et].alive = 1;
                    }
                }
            }
            if (attack_target[i] >= 0 && t + 1e-4f >= next_atk_start[i]) {
                int ti = attack_target[i];
                D2Hero *h = &env.heroes[i];
                float as_mult = unit_as[i] / 100.0f;
                if (as_mult < 0.2f) as_mult = 0.2f;
                {
                    D2ModAggStats agg = d2_mod_aggregate(&env.ext.mods[i]);
                    if (agg.as != 0.0f) {
                        float as_eff = unit_as[i] + agg.as;
                        as_mult = as_eff / 100.0f;
                        if (as_mult < 0.2f) as_mult = 0.2f;
                    }
                }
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
                if (hid == 11) {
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
                        if (d2_scene_ab_has(ord->ability, "cold_feet")) {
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
