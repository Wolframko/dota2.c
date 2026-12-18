#ifndef DOTA2_ITEM_REGISTRY_EXT_CUH
#define DOTA2_ITEM_REGISTRY_EXT_CUH

#include "../heroes/hero_common.cuh"
#include <math.h>
#include <stdint.h>

/*
 * Clean-room DOTA_HD Patch 7.42 Extended Item Registry.
 * Zero STL, zero heap, no display/lore strings, CPU + CUDA compatible.
 *
 * Numeric stats, costs, cooldowns, mana costs, cast ranges and active/proc
 * effects are verified against the Patch 7.42 live item scenes
 * (item_*.live.json) and gamedata.json.  Where the shipped 7.42 values changed
 * from older tables, the shipped 7.42 value is used (e.g. Shiva's Guard blast
 * 225 / slow 30% / radius 840, first-use Black King Bar 9 s, Arcane Boots 150
 * mana, Shiva 4500 gold, Daedalus 5200 gold).
 */

enum D2ItemExtId {
    D2_ITEM_EXT_NONE              = 0,
    /* Boots & Early (10) */
    D2_ITEM_EXT_POWER_TREADS      = 1,
    D2_ITEM_EXT_PHASE_BOOTS       = 2,
    D2_ITEM_EXT_ARCANE_BOOTS      = 3,
    D2_ITEM_EXT_BOOTS_OF_TRAVEL   = 4,
    D2_ITEM_EXT_MAGIC_WAND        = 5,
    D2_ITEM_EXT_BRACER            = 6,
    D2_ITEM_EXT_WRAITH_BAND       = 7,
    D2_ITEM_EXT_NULL_TALISMAN     = 8,
    D2_ITEM_EXT_SOUL_RING         = 9,
    D2_ITEM_EXT_ORB_OF_CORROSION  = 10,
    /* Support & Utility (15) */
    D2_ITEM_EXT_FORCE_STAFF       = 11,
    D2_ITEM_EXT_HURRICANE_PIKE    = 12,
    D2_ITEM_EXT_EULS_SCEPTER      = 13,
    D2_ITEM_EXT_WIND_WAKER        = 14,
    D2_ITEM_EXT_GLIMMER_CAPE      = 15,
    D2_ITEM_EXT_URN_OF_SHADOWS    = 16,
    D2_ITEM_EXT_SPIRIT_VESSEL     = 17,
    D2_ITEM_EXT_MEKANSM           = 18,
    D2_ITEM_EXT_GUARDIAN_GREAVES  = 19,
    D2_ITEM_EXT_PIPE_OF_INSIGHT   = 20,
    D2_ITEM_EXT_CRIMSON_GUARD     = 21,
    D2_ITEM_EXT_SOLAR_CREST       = 22,
    D2_ITEM_EXT_LOTUS_ORB         = 23,
    D2_ITEM_EXT_GHOST_SCEPTER     = 24,
    D2_ITEM_EXT_AEON_DISK         = 25,
    /* Core & Mobility (17 enumerated) */
    D2_ITEM_EXT_BLINK_DAGGER      = 26,
    D2_ITEM_EXT_OVERWHELMING_BLINK= 27,
    D2_ITEM_EXT_SWIFT_BLINK       = 28,
    D2_ITEM_EXT_ARCANE_BLINK      = 29,
    D2_ITEM_EXT_SHADOW_BLADE      = 30,
    D2_ITEM_EXT_SILVER_EDGE       = 31,
    D2_ITEM_EXT_MANTA_STYLE       = 32,
    D2_ITEM_EXT_LINKENS_SPHERE    = 33,
    D2_ITEM_EXT_BLACK_KING_BAR    = 34,
    D2_ITEM_EXT_SANGE_AND_YASHA   = 35,
    D2_ITEM_EXT_KAYA_AND_SANGE    = 36,
    D2_ITEM_EXT_YASHA_AND_KAYA    = 37,
    D2_ITEM_EXT_ARMLET            = 38,
    D2_ITEM_EXT_ECHO_SABRE        = 39,
    D2_ITEM_EXT_HARPOON           = 40,
    D2_ITEM_EXT_DIFFUSAL_BLADE    = 41,
    D2_ITEM_EXT_DISPERSER         = 42,
    /* Damage & Endgame (24 enumerated) */
    D2_ITEM_EXT_MAELSTROM         = 43,
    D2_ITEM_EXT_MJOLLNIR          = 44,
    D2_ITEM_EXT_GLEIPNIR          = 45,
    D2_ITEM_EXT_BATTLE_FURY       = 46,
    D2_ITEM_EXT_RADIANCE          = 47,
    D2_ITEM_EXT_DESOLATOR         = 48,
    D2_ITEM_EXT_DAEDALUS          = 49,
    D2_ITEM_EXT_MONKEY_KING_BAR   = 50,
    D2_ITEM_EXT_BUTTERFLY         = 51,
    D2_ITEM_EXT_EYE_OF_SKADI      = 52,
    D2_ITEM_EXT_SATANIC           = 53,
    D2_ITEM_EXT_HEART_OF_TARRASQUE= 54,
    D2_ITEM_EXT_ASSAULT_CUIRASS   = 55,
    D2_ITEM_EXT_SHIVAS_GUARD      = 56,
    D2_ITEM_EXT_SCYTHE_OF_VYSE    = 57,
    D2_ITEM_EXT_ORCHID_MALEVOLENCE= 58,
    D2_ITEM_EXT_BLOODTHORN        = 59,
    D2_ITEM_EXT_NULLIFIER         = 60,
    D2_ITEM_EXT_ABYSSAL_BLADE     = 61,
    D2_ITEM_EXT_REFRESHER_ORB     = 62,
    D2_ITEM_EXT_DAGON_5           = 63,
    D2_ITEM_EXT_ETHEREAL_BLADE    = 64,
    D2_ITEM_EXT_OCTARINE_CORE     = 65,
    D2_ITEM_EXT_BLOODSTONE        = 66,
    D2_NUM_ITEMS_EXT_742          = 67
};

typedef struct {
    int32_t  item_id;
    uint16_t cost;
    uint8_t  is_active;
    uint8_t  is_passive;
    float    mana_cost;
    float    cooldown;
    float    cast_range;
    float    blink_range;
    float    blink_clamp;
    float    bonus_hp;
    float    bonus_mp;
    float    bonus_armor;
    float    bonus_mr;              /* additive fractional MR */
    float    bonus_ms;
    float    bonus_ms_pct;
    float    bonus_as;
    float    bonus_dmg;
    float    bonus_attack_range;
    float    bonus_evasion;
    float    bonus_hp_regen;
    float    bonus_hp_regen_pct;
    float    bonus_missing_hp_regen;
    float    bonus_mana_regen;
    float    bonus_mana_regen_amp;
    float    bonus_status_res;
    float    bonus_slow_resist;
    float    bonus_spell_amp;
    float    bonus_heal_amp;
    float    bonus_mana_cost_red;
    float    bonus_cast_speed;
    float    bonus_lifesteal;
    float    bonus_spell_lifesteal;
    float    bonus_cdr;
    float    active_duration;
    float    active_duration2;
    float    active_value;
    float    active_value2;
    float    active_radius;
    float    active_slow_pct;
    float    active_barrier;
    float    active_lifesteal;
    float    proc_chance;
    float    proc_value;
    float    crit_mult;
    float    aura_radius;
    float    aura_value;
    float    aura_value2;
} D2ItemExtSpec;

D2_DEFINE_CONST_TABLE(D2ItemExtSpec, D2_ITEMS_EXT_742, [D2_NUM_ITEMS_EXT_742], {
    { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* NONE */
    { 1, 1400, 1, 1, 0, 0, 0, 0, 0, 200, 0, 0, 0, 55, 0, 25, 15, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* POWER_TREADS */
    { 2, 1450, 1, 1, 0, 8, 0, 0, 0, 0, 0, 4, 0, 55, 0, 0, 15, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 0, 0.2f, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* PHASE_BOOTS */
    { 3, 1500, 1, 1, 0, 50, 0, 0, 0, 0, 150, 0, 0, 50, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 150, 0, 1200, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* ARCANE_BOOTS */
    { 4, 2500, 0, 1, 0, 40, 0, 0, 0, 0, 0, 0, 0, 90, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* BOOTS_OF_TRAVEL */
    { 5, 460, 1, 1, 0, 15, 0, 0, 0, 60, 36, 0.5f, 0.00375f, 0, 0, 3, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 15, 20, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* MAGIC_WAND */
    { 6, 505, 0, 1, 0, 0, 0, 0, 0, 150, 24, 0.3333333f, 0.0025f, 0, 0, 2, 7, 0, 0, 0.75f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* BRACER */
    { 7, 505, 0, 1, 0, 0, 0, 0, 0, 40, 24, 2.5833333f, 0.0025f, 0, 0, 15, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* WRAITH_BAND */
    { 8, 505, 0, 1, 0, 0, 0, 0, 0, 40, 120, 0.3333333f, 0.00625f, 0, 0, 2, 3, 0, 0, 0, 0, 0, 1.0f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* NULL_TALISMAN */
    { 9, 805, 1, 1, 0, 30, 0, 0, 0, 120, 0, 2, 0, 0, 0, 0, 9, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 10, 0, 170, 170, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* SOUL_RING */
    { 10, 880, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1.1666667f, 0, 0, 0, 7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 1.0f, 2, 0.0f, 0, 0, 0 }, /* ORB_OF_CORROSION */
    { 11, 2200, 1, 1, 150, 19, 550, 0, 0, 175, 120, 0, 0.0125f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.5f, 0, 600, 850, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* FORCE_STAFF */
    { 12, 4550, 1, 1, 150, 19, 650, 0, 0, 500, 180, 3.3333333f, 0.01875f, 0, 0, 20, 22, 130, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 0, 600, 425, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* HURRICANE_PIKE */
    { 13, 2600, 1, 1, 175, 23, 550, 0, 0, 0, 120, 0, 0.0125f, 20, 0, 0, 0, 0, 0, 0, 0, 0, 2.5f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2.5f, 0, 50, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* EULS_SCEPTER */
    { 14, 6800, 1, 1, 175, 19, 550, 0, 0, 0, 420, 0, 0.04375f, 25, 0, 0, 0, 0, 0, 0, 0, 0, 3.0f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2.5f, 0, 50, 300, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* WIND_WAKER */
    { 15, 2150, 1, 1, 125, 15, 600, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 0, 20, 0, 0, 0, 375, 0, 0, 0, 0.0f, 0, 0, 0 }, /* GLIMMER_CAPE */
    { 16, 875, 1, 1, 0, 10, 750, 0, 0, 40, 24, 2.3333333f, 0.0025f, 0, 0, 2, 3, 0, 0, 0, 0, 0, 1.0f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 8, 0, 25, 30, 1500, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* URN_OF_SHADOWS */
    { 17, 2725, 1, 1, 0, 10, 750, 0, 0, 200, 120, 3.6666667f, 0.0125f, 0, 0, 10, 15, 0, 0, 0, 0, 0, 1.75f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 8, 0, 25, 4, 1500, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* SPIRIT_VESSEL */
    { 18, 1775, 1, 1, 100, 50, 1200, 0, 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 250, 0, 1200, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* MEKANSM */
    { 19, 4350, 1, 1, 0, 45, 1200, 0, 0, 0, 150, 5, 0, 55, 0, 0, 0, 0, 0, 0, 0, 0, 1.0f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 325, 200, 1200, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* GUARDIAN_GREAVES */
    { 20, 3725, 1, 1, 150, 50, 1200, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 14.0f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 8, 0, 425, 0, 1200, 0, 0, 0, 0, 0, 0.0f, 1200, 0.08f, 0 }, /* PIPE_OF_INSIGHT */
    { 21, 3725, 1, 1, 75, 40, 1200, 0, 0, 250, 0, 7, 0, 0, 0, 0, 0, 0, 0, 9.0f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 7, 0, 70, 0, 1200, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* CRIMSON_GUARD */
    { 22, 2575, 1, 1, 100, 16, 1000, 0, 0, 200, 200, 7, 0, 25, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 7, 0, 350, 60, 0, 0, 350, 0, 0, 0, 0.0f, 0, 0, 0 }, /* SOLAR_CREST */
    { 23, 3850, 1, 1, 175, 15, 900, 0, 0, 0, 250, 10, 0, 0, 0, 0, 0, 0, 0, 6.5f, 0, 0, 4.0f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* LOTUS_ORB */
    { 24, 1500, 1, 1, 0, 22, 0, 0, 0, 100, 60, 0.8333333f, 0.00625f, 0, 0, 5, 7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 0, -30, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* GHOST_SCEPTER */
    { 25, 3000, 0, 1, 0, 105, 0, 0, 0, 250, 300, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2.5f, 0, 0.7f, 0.75f, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* AEON_DISK */
    { 26, 2250, 1, 1, 0, 15, 1200, 1200, 960, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* BLINK_DAGGER */
    { 27, 6800, 1, 1, 0, 15, 1200, 1200, 960, 500, 0, 0, 0, 0, 0, 0, 37, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4.5f, 0, 100, 0.5f, 800, 0.35f, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* OVERWHELMING_BLINK */
    { 28, 6800, 1, 1, 0, 15, 1200, 1200, 960, 0, 0, 4.1666667f, 0, 0, 0, 25, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 6, 0, 35, 0.4f, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* SWIFT_BLINK */
    { 29, 6800, 1, 1, 0, 9, 1400, 1400, 1120, 0, 300, 0, 0.03125f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 250, 100, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* ARCANE_BLINK */
    { 30, 3250, 1, 1, 75, 25, 0, 0, 0, 0, 0, 0, 0, 0, 0, 35, 25, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 17, 0, 175, 0.16f, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* SHADOW_BLADE */
    { 31, 5700, 1, 1, 75, 23, 0, 0, 0, 0, 0, 0, 0, 0, 0, 35, 70, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 17, 5, 300, 0.18f, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* SILVER_EDGE */
    { 32, 4550, 1, 1, 125, 34, 0, 0, 0, 200, 120, 4.3333333f, 0.0125f, 0, 0.06f, 41, 15, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.1f, 18, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* MANTA_STYLE */
    { 33, 4800, 1, 1, 0, 14, 700, 0, 0, 340, 204, 2.8333333f, 0.02125f, 0, 0, 17, 25, 0, 0, 6.5f, 0, 0, 4.25f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 14, 10, 300, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* LINKENS_SPHERE */
    { 34, 4050, 1, 1, 50, 95, 0, 0, 0, 200, 0, 0, 0, 0, 0, 0, 39, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 9.0f, 0, 60, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* BLACK_KING_BAR */
    { 35, 4000, 0, 1, 0, 0, 0, 0, 0, 320, 0, 2.6666667f, 0, 0, 0.1f, 36, 23, 0, 0, 0, 0, 0, 0, 0, 0.16f, 0.3f, 0, 0.2f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* SANGE_AND_YASHA */
    { 36, 4000, 0, 1, 0, 0, 0, 0, 0, 320, 192, 0, 0.02f, 0, 0, 0, 23, 0, 0, 0, 0, 0, 0, 0, 0, 0.25f, 0.1f, 0.2f, 0.25f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* KAYA_AND_SANGE */
    { 37, 4000, 0, 1, 0, 0, 0, 0, 0, 0, 192, 2.6666667f, 0.02f, 0, 0.1f, 36, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.1f, 0, 0, 0.25f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* YASHA_AND_KAYA */
    { 38, 2500, 1, 1, 0, 0, 0, 0, 0, 0, 0, 6, 0, 0, 0, 25, 15, 0, 0, 5.0f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 35, 25, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* ARMLET */
    { 39, 2700, 0, 1, 0, 5, 0, 0, 0, 300, 0, 0, 0, 0, 0, 0, 42, 0, 0, 0, 0, 0, 1.75f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.8f, 0, 0, 0, 0, 1.0f, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* ECHO_SABRE */
    { 40, 4700, 1, 1, 50, 19, 700, 0, 0, 600, 0, 2.5f, 0, 0, 0, 15, 69, 25, 0, 0, 0, 0, 2.5f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.3f, 1.0f, 0.35f, 0, 0, 1.0f, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* HARPOON */
    { 41, 2500, 1, 1, 25, 15, 600, 0, 0, 0, 120, 2.5f, 0.0125f, 0, 0, 15, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 0, 40, 0, 0, 1.0f, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* DIFFUSAL_BLADE */
    { 42, 6100, 1, 1, 75, 15, 600, 0, 0, 0, 120, 6.6666667f, 0.0125f, 0, 0, 40, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 0, 40, 0, 0, 1.0f, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* DISPERSER */
    { 43, 2950, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 25, 25, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.25f, 110, 0.0f, 0, 0, 0 }, /* MAELSTROM */
    { 44, 5500, 1, 1, 50, 35, 800, 0, 0, 0, 0, 0, 0, 0, 0, 90, 25, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 12, 0, 225, 0.2f, 900, 0, 0, 0, 0.25f, 180, 0.0f, 0, 0, 0 }, /* MJOLLNIR */
    { 45, 4650, 1, 1, 150, 17, 1100, 0, 0, 450, 440, 0, 0.025f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 340, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* GLEIPNIR */
    { 46, 3900, 0, 1, 0, 3, 350, 0, 0, 0, 0, 0, 0, 0, 0, 0, 50, 0, 0, 7.5f, 0, 0, 2.75f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.6f, 0.4f, 650, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* BATTLE_FURY */
    { 47, 4700, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 55, 0, 0.25f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 650, 60, 0 }, /* RADIANCE */
    { 48, 3500, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 55, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 7, 0, 0, 0, 0, 0, 0, 0, 1.0f, 6, 0.0f, 0, 0, 0 }, /* DESOLATOR */
    { 49, 5200, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 88, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.3f, 0, 2.25f, 0, 0, 0 }, /* DAEDALUS */
    { 50, 5000, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 50, 55, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.8f, 70, 0.0f, 0, 0, 0 }, /* MONKEY_KING_BAR */
    { 51, 5000, 0, 1, 0, 0, 0, 0, 0, 0, 0, 5, 0, 0, 0, 60, 30, 0, 0.3f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* BUTTERFLY */
    { 52, 5900, 0, 1, 0, 0, 0, 0, 0, 700, 420, 5.8333333f, 0.04375f, 0, 0, 35, 52, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3, 0, -25, 0, 0, 0.2f, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* EYE_OF_SKADI */
    { 53, 5050, 1, 1, 0, 40, 0, 0, 0, 500, 0, 0, 0, 0, 0, 0, 62, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.25f, 0, 0, 6, 0, 0, 0, 0, 0, 0, 1.75f, 0, 0, 0.0f, 0, 0, 0 }, /* SATANIC */
    { 54, 5300, 0, 1, 0, 0, 0, 0, 0, 800, 0, 0, 0, 0, 0, 0, 59, 0, 0, 1.0f, 0.01f, 0.015f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* HEART_OF_TARRASQUE */
    { 55, 5125, 0, 1, 0, 0, 0, 0, 0, 0, 0, 15, 0, 0, 0, 60, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 1200, -5, 30 }, /* ASSAULT_CUIRASS */
    { 56, 4500, 1, 1, 75, 27, 0, 0, 0, 0, 0, 17, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 0, 225, 0, 840, 0.3f, 0, 0, 0, 0, 0.0f, 1200, -40, 0 }, /* SHIVAS_GUARD */
    { 57, 5200, 1, 1, 250, 20, 800, 0, 0, 0, 360, 0, 0.0375f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 8.5f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2.8f, 0, 140, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* SCYTHE_OF_VYSE */
    { 58, 3275, 1, 1, 125, 18, 900, 0, 0, 0, 144, 0, 0.015f, 0, 0, 35, 20, 0, 0, 0, 0, 0, 2.5f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 0, 30, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* ORCHID_MALEVOLENCE */
    { 59, 6250, 1, 1, 150, 15, 900, 0, 0, 0, 300, 0, 0.03125f, 0, 0, 70, 20, 0, 0, 0, 0, 0, 4.0f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 0, 60, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* BLOODTHORN */
    { 60, 4350, 1, 1, 0, 10, 900, 0, 0, 0, 0, 10, 0, 0, 0, 0, 75, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 0, 0, 0, 0, 0.1f, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* NULLIFIER */
    { 61, 6150, 1, 1, 75, 35, 175, 0, 0, 600, 0, 2.5f, 0, 0, 0, 15, 79, 25, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1.6f, 1.2f, 120, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* ABYSSAL_BLADE */
    { 62, 5000, 1, 1, 325, 180, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 14.0f, 0, 0, 7.0f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* REFRESHER_ORB */
    { 63, 7400, 1, 1, 200, 15, 640, 0, 0, 440, 570, 1.6666667f, 0.0125f, 0, 0, 10, 15, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 800, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* DAGON_5 */
    { 64, 5200, 1, 1, 100, 20, 800, 0, 0, 500, 300, 4.1666667f, 0.03125f, 0, 0, 25, 37, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 0, 50, 1.0f, 0, 0.8f, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* ETHEREAL_BLADE */
    { 65, 5100, 0, 1, 0, 0, 0, 0, 0, 450, 450, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 6.0f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.2f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.0f, 0, 0, 0 }, /* OCTARINE_CORE */
    { 66, 4700, 1, 1, 0, 30, 0, 0, 0, 625, 630, 0, 0.01875f, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0.2f, 0, 5, 0, 0.7f, 0, 0, 0, 0, 0, 0, 0, 0.0f, 1200, 0.08f, 0 }, /* BLOODSTONE */
})
#ifdef __CUDA_ARCH__
#define D2_ITEMS_EXT_742 D2_ITEMS_EXT_742_DEV
#else
#define D2_ITEMS_EXT_742 D2_ITEMS_EXT_742_HOST
#endif

#define D2_EXT_MOD_ID(item_id) ((uint16_t)(0x9100u + (uint32_t)(item_id)))

DOTA_HD const D2ItemExtSpec *d2_item_ext_spec(int item_id) {
    if (item_id <= 0 || item_id >= D2_NUM_ITEMS_EXT_742) return 0;
    return &D2_ITEMS_EXT_742[item_id];
}

/* ---------------------------------------------------------------- helpers */
DOTA_HD float d2_ext_str_est(const D2Hero *h) {
    float s = (h->max_hp - 200.0f) / 20.0f;
    return (s > 0.0f) ? s : 0.0f;
}

DOTA_HD float d2_ext_int_est(const D2Hero *h) {
    float s = (h->max_mp - 75.0f) / 12.0f;
    return (s > 0.0f) ? s : 0.0f;
}

DOTA_HD float d2_ext_agi_est(const D2Hero *h) {
    float s = h->armor * 6.0f;
    return (s > 0.0f) ? s : 0.0f;
}

DOTA_HD int d2_ext_target_ranged(const D2Hero *h) {
    return (h->proj_speed > 0.0f || h->attack_range > 250.0f) ? 1 : 0;
}

DOTA_HD int d2_ext_find_mod(const D2HeroExtState *ext, int hero, uint16_t mod_id) {
    if (!ext || hero < 0 || hero >= D2_MAX_HEROES) return -1;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == mod_id) return i;
    }
    return -1;
}

DOTA_HD void d2_ext_clear_mod(D2HeroExtState *ext, int hero, uint16_t mod_id) {
    if (!ext || hero < 0 || hero >= D2_MAX_HEROES) return;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == mod_id) m->active = 0;
    }
}

/* Apply passive numeric bonuses to a hero's current D2Hero state. */
DOTA_HD void d2_item_ext_apply_passives(D2Hero *h, int item_id) {
    if (!h || item_id <= 0 || item_id >= D2_NUM_ITEMS_EXT_742) return;
    const D2ItemExtSpec *sp = &D2_ITEMS_EXT_742[item_id];
    if (sp->bonus_hp != 0.0f) {
        h->max_hp += sp->bonus_hp;
        if (h->hp > 0.0f) {
            h->hp += sp->bonus_hp;
            if (h->hp > h->max_hp) h->hp = h->max_hp;
        }
    }
    if (sp->bonus_mp != 0.0f) {
        h->max_mp += sp->bonus_mp;
        if (h->mp > 0.0f) {
            h->mp += sp->bonus_mp;
            if (h->mp > h->max_mp) h->mp = h->max_mp;
        }
    }
    h->armor += sp->bonus_armor;
    h->magic_resist += sp->bonus_mr;
    h->move_speed += sp->bonus_ms;
    if (sp->bonus_ms_pct != 0.0f) h->move_speed *= (1.0f + sp->bonus_ms_pct);
    h->base_dmg += sp->bonus_dmg;
    float ar = sp->bonus_attack_range;
    if (item_id == D2_ITEM_EXT_HURRICANE_PIKE && !d2_ext_target_ranged(h)) ar = 0.0f;
    h->attack_range += ar;
}

/* ---------------------------------------------------------------- active effects */
DOTA_HD_NOINLINE int d2_item_ext_use(D2EnvState *env, D2HeroExtState *ext,
                            const D2MapData *map, int caster,
                            int item_id, float tx, float ty, int target_idx) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES ||
        item_id <= 0 || item_id >= D2_NUM_ITEMS_EXT_742) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    const D2ItemExtSpec *sp = &D2_ITEMS_EXT_742[item_id];
    if (!sp->is_active) return 0;
    if (h->mp < sp->mana_cost) return 0;
    h->mp -= sp->mana_cost;

    const uint16_t mid = D2_EXT_MOD_ID(item_id);

    switch (item_id) {
        case D2_ITEM_EXT_POWER_TREADS:
            return 1; /* stat mode toggle is applied by inventory code */
        case D2_ITEM_EXT_PHASE_BOOTS: {
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.duration = 3.0f; m.delta_ms_pct = 0.20f; m.state_mask = D2_STATE_PHASED;
            d2_hc_apply_mod(env, ext, caster, &m);
            return 1;
        }
        case D2_ITEM_EXT_ARCANE_BOOTS: {
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *a = &env->heroes[i];
                if (!a->alive || a->team != h->team) continue;
                float dx = a->x - h->x, dy = a->y - h->y;
                if (dx * dx + dy * dy <= 1200.0f * 1200.0f) {
                    a->mp += 150.0f;
                    if (a->mp > a->max_mp) a->mp = a->max_mp;
                }
            }
            return 1;
        }
        case D2_ITEM_EXT_MAGIC_WAND:
            d2_hc_heal(env, caster, 15.0f);
            h->mp += 15.0f;
            if (h->mp > h->max_mp) h->mp = h->max_mp;
            return 1;
        case D2_ITEM_EXT_SOUL_RING: {
            h->hp -= 170.0f;
            if (h->hp < 1.0f) h->hp = 1.0f;
            h->mp += 170.0f;
            if (h->mp > h->max_mp) h->mp = h->max_mp;
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.duration = 10.0f;
            d2_hc_apply_mod(env, ext, caster, &m);
            return 1;
        }
        case D2_ITEM_EXT_FORCE_STAFF: {
            int ti = (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                      env->heroes[target_idx].alive) ? target_idx : caster;
            D2Hero *th = &env->heroes[ti];
            float fx = th->x + cosf(th->yaw) * 600.0f;
            float fy = th->y + sinf(th->yaw) * 600.0f;
            d2_hc_blink_to(env, map, ti, fx, fy, 600.0f);
            return 1;
        }
        case D2_ITEM_EXT_HURRICANE_PIKE: {
            int ti = (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                      env->heroes[target_idx].alive) ? target_idx : caster;
            D2Hero *th = &env->heroes[ti];
            if (ti != caster && th->team != h->team) {
                float dx = th->x - h->x, dy = th->y - h->y;
                float d = sqrtf(dx * dx + dy * dy);
                if (d > 1e-4f) {
                    float ux = dx / d, uy = dy / d;
                    float ntx = th->x + ux * 425.0f, nty = th->y + uy * 425.0f;
                    float ncx = h->x - ux * 425.0f, ncy = h->y - uy * 425.0f;
                    d2_hc_blink_to(env, map, ti, ntx, nty, 425.0f);
                    d2_hc_blink_to(env, map, caster, ncx, ncy, 425.0f);
                    D2Modifier m{};
                    m.mod_id = mid; m.caster_slot = (int8_t)caster;
                    m.duration = 5.0f; m.delta_as = 100.0f;
                    d2_hc_apply_mod(env, ext, caster, &m);
                }
            } else {
                float fx = th->x + cosf(th->yaw) * 600.0f;
                float fy = th->y + sinf(th->yaw) * 600.0f;
                d2_hc_blink_to(env, map, ti, fx, fy, 600.0f);
            }
            return 1;
        }
        case D2_ITEM_EXT_EULS_SCEPTER:
        case D2_ITEM_EXT_WIND_WAKER: {
            int ti = (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                      env->heroes[target_idx].alive) ? target_idx : caster;
            D2Hero *th = &env->heroes[ti];
            int enemy = (th->team != h->team);
            if (ext) d2_mod_dispel(&ext->mods[ti], enemy ? 0 : 1, 0);
            if (enemy) d2_hc_deal_hero_damage(env, ext, caster, ti, 50.0f, D2_DMG_MAGICAL, 0);
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.flags = enemy ? (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE) : 0;
            m.duration = 2.5f; m.state_mask = D2_STATE_INVULN | D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, ti, &m);
            return 1;
        }
        case D2_ITEM_EXT_GLIMMER_CAPE: {
            int ti = (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                      env->heroes[target_idx].alive &&
                      env->heroes[target_idx].team == h->team) ? target_idx : caster;
            if (ext) d2_mod_dispel(&ext->mods[ti], 1, 0);
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.duration = 5.0f; m.delta_ms_flat = 20.0f; m.state_mask = D2_STATE_INVIS;
            d2_hc_apply_mod(env, ext, ti, &m);
            return 1;
        }
        case D2_ITEM_EXT_URN_OF_SHADOWS:
        case D2_ITEM_EXT_SPIRIT_VESSEL: {
            int ti = (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                      env->heroes[target_idx].alive) ? target_idx : caster;
            D2Hero *th = &env->heroes[ti];
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.duration = 8.0f; m.tick_interval = 1.0f;
            if (th->team == h->team) {
                m.dot_dmg = (item_id == D2_ITEM_EXT_URN_OF_SHADOWS) ? -30.0f : -40.0f;
                m.dot_dmg_type = D2_DMG_MAGICAL;
            } else {
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                if (item_id == D2_ITEM_EXT_URN_OF_SHADOWS) {
                    m.dot_dmg = 25.0f;
                } else {
                    m.dot_dmg = 25.0f + 0.04f * th->hp;
                }
                m.dot_dmg_type = D2_DMG_MAGICAL;
            }
            d2_hc_apply_mod(env, ext, ti, &m);
            return 1;
        }
        case D2_ITEM_EXT_MEKANSM:
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *a = &env->heroes[i];
                if (!a->alive || a->team != h->team) continue;
                float dx = a->x - h->x, dy = a->y - h->y;
                if (dx * dx + dy * dy <= 1200.0f * 1200.0f) d2_hc_heal(env, i, 250.0f);
            }
            return 1;
        case D2_ITEM_EXT_GUARDIAN_GREAVES:
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *a = &env->heroes[i];
                if (!a->alive || a->team != h->team) continue;
                float dx = a->x - h->x, dy = a->y - h->y;
                if (dx * dx + dy * dy <= 1200.0f * 1200.0f) {
                    if (ext) d2_mod_dispel(&ext->mods[i], 1, 0);
                    d2_hc_heal(env, i, 325.0f);
                    a->mp += 200.0f;
                    if (a->mp > a->max_mp) a->mp = a->max_mp;
                }
            }
            return 1;
        case D2_ITEM_EXT_PIPE_OF_INSIGHT: {
            uint16_t pid = mid;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *a = &env->heroes[i];
                if (!a->alive || a->team != h->team) continue;
                float dx = a->x - h->x, dy = a->y - h->y;
                if (dx * dx + dy * dy <= 1200.0f * 1200.0f) {
                    D2Modifier m{};
                    m.mod_id = pid; m.caster_slot = (int8_t)caster;
                    m.duration = 8.0f;
                    d2_hc_apply_mod(env, ext, i, &m);
                }
            }
            return 1;
        }
        case D2_ITEM_EXT_CRIMSON_GUARD: {
            uint16_t cid = mid;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *a = &env->heroes[i];
                if (!a->alive || a->team != h->team) continue;
                float dx = a->x - h->x, dy = a->y - h->y;
                if (dx * dx + dy * dy <= 1200.0f * 1200.0f) {
                    D2Modifier m{};
                    m.mod_id = cid; m.caster_slot = (int8_t)caster;
                    m.duration = 7.0f;
                    d2_hc_apply_mod(env, ext, i, &m);
                }
            }
            return 1;
        }
        case D2_ITEM_EXT_SOLAR_CREST: {
            int ti = (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                      env->heroes[target_idx].alive) ? target_idx : caster;
            D2Hero *th = &env->heroes[ti];
            int enemy = (th->team != h->team);
            float k = (!enemy && ti == caster) ? 0.5f : 1.0f;
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.duration = 7.0f;
            if (enemy) {
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.delta_armor = -5.0f;
                m.delta_as = -60.0f;
                m.delta_ms_pct = -0.15f;
            } else {
                m.delta_armor = 5.0f * k;
                m.delta_as = 60.0f * k;
                m.delta_ms_pct = 0.15f * k;
            }
            d2_hc_apply_mod(env, ext, ti, &m);
            return 1;
        }
        case D2_ITEM_EXT_LOTUS_ORB: {
            int ti = (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                      env->heroes[target_idx].alive &&
                      env->heroes[target_idx].team == h->team) ? target_idx : caster;
            if (ext) d2_mod_dispel(&ext->mods[ti], 1, 0);
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.duration = 5.0f;
            d2_hc_apply_mod(env, ext, ti, &m);
            return 1;
        }
        case D2_ITEM_EXT_GHOST_SCEPTER: {
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.duration = 4.0f; m.state_mask = D2_STATE_DISARMED;
            d2_hc_apply_mod(env, ext, caster, &m);
            return 1;
        }
        case D2_ITEM_EXT_BLINK_DAGGER:
        case D2_ITEM_EXT_OVERWHELMING_BLINK:
        case D2_ITEM_EXT_SWIFT_BLINK:
        case D2_ITEM_EXT_ARCANE_BLINK: {
            float range = sp->blink_range;
            float clamp = sp->blink_clamp;
            float dx = tx - h->x, dy = ty - h->y;
            float dist = sqrtf(dx * dx + dy * dy);
            float max_d = (dist > range) ? clamp : range;
            d2_hc_blink_to(env, map, caster, tx, ty, max_d);
            if (item_id == D2_ITEM_EXT_OVERWHELMING_BLINK) {
                float str = d2_ext_str_est(h);
                float tick = str * 1.0f / 4.5f;
                for (int i = 0; i < D2_MAX_HEROES; ++i) {
                    D2Hero *e = &env->heroes[i];
                    if (!e->alive || e->team == h->team || e->max_hp <= 0.0f) continue;
                    float ex = e->x - h->x, ey = e->y - h->y;
                    if (ex * ex + ey * ey > 800.0f * 800.0f) continue;
                    d2_hc_deal_hero_damage(env, ext, caster, i,
                        100.0f + 0.50f * str, D2_DMG_MAGICAL, 0);
                    D2Modifier m{};
                    m.mod_id = mid; m.caster_slot = (int8_t)caster;
                    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                    m.duration = 4.5f; m.tick_interval = 1.0f;
                    m.dot_dmg = tick; m.dot_dmg_type = D2_DMG_MAGICAL;
                    m.delta_ms_pct = -0.35f; m.delta_as = -70.0f;
                    d2_hc_apply_mod(env, ext, i, &m);
                }
            } else if (item_id == D2_ITEM_EXT_SWIFT_BLINK) {
                D2Modifier m{};
                m.mod_id = mid; m.caster_slot = (int8_t)caster;
                m.duration = 6.0f;
                m.delta_as = 35.0f;
                m.delta_armor = 35.0f / 6.0f;
                m.delta_ms_pct = 0.40f;
                d2_hc_apply_mod(env, ext, caster, &m);
            } else if (item_id == D2_ITEM_EXT_ARCANE_BLINK) {
                d2_hc_heal(env, caster, 250.0f);
                h->mp += 100.0f;
                if (h->mp > h->max_mp) h->mp = h->max_mp;
            }
            return 1;
        }
        case D2_ITEM_EXT_SHADOW_BLADE:
        case D2_ITEM_EXT_SILVER_EDGE: {
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.duration = 17.0f;
            m.delta_ms_pct = (item_id == D2_ITEM_EXT_SHADOW_BLADE) ? 0.16f : 0.18f;
            m.state_mask = D2_STATE_INVIS;
            d2_hc_apply_mod(env, ext, caster, &m);
            return 1;
        }
        case D2_ITEM_EXT_MANTA_STYLE: {
            if (ext) d2_mod_dispel(&ext->mods[caster], 1, 0);
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.duration = 0.1f; m.state_mask = D2_STATE_INVULN | D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, caster, &m);
            return 1;
        }
        case D2_ITEM_EXT_LINKENS_SPHERE: {
            int ti = (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                      env->heroes[target_idx].alive &&
                      env->heroes[target_idx].team == h->team) ? target_idx : caster;
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.duration = 14.0f;
            d2_hc_apply_mod(env, ext, ti, &m);
            return 1;
        }
        case D2_ITEM_EXT_BLACK_KING_BAR: {
            if (ext) d2_mod_dispel(&ext->mods[caster], 1, 0);
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.duration = 9.0f; m.state_mask = D2_STATE_BKB;
            d2_hc_apply_mod(env, ext, caster, &m);
            h->bkb_timer = 9.0f;
            return 1;
        }
        case D2_ITEM_EXT_ARMLET: {
            int idx = d2_ext_find_mod(ext, caster, mid);
            if (idx >= 0) {
                if (ext) ext->mods[caster].mods[idx].active = 0;
                h->max_hp -= 500.0f;
                if (h->max_hp < 1.0f) h->max_hp = 1.0f;
                if (h->hp > h->max_hp) h->hp = h->max_hp;
            } else {
                h->max_hp += 500.0f;
                h->hp += 500.0f;
                if (h->hp > h->max_hp) h->hp = h->max_hp;
                D2Modifier m{};
                m.mod_id = mid; m.caster_slot = (int8_t)caster;
                m.duration = -1.0f;
                m.delta_armor = 4.0f;
                m.delta_dmg = 35.0f + 25.0f * 1.48f;
                m.tick_interval = 1.0f; m.dot_dmg = 45.0f;
                m.dot_dmg_type = D2_DMG_PURE;
                d2_hc_apply_mod(env, ext, caster, &m);
            }
            return 1;
        }
        case D2_ITEM_EXT_HARPOON: {
            if (target_idx < 0 || target_idx >= D2_MAX_HEROES) return 0;
            D2Hero *th = &env->heroes[target_idx];
            if (!th->alive || th->team == h->team) return 0;
            float dx = th->x - h->x, dy = th->y - h->y;
            float d = sqrtf(dx * dx + dy * dy);
            if (d > 1e-4f) {
                float ux = dx / d, uy = dy / d;
                int melee = (h->proj_speed <= 0.0f && h->attack_range <= 250.0f);
                float close = melee ? (d - (h->attack_range + 48.0f)) : (d * 0.35f);
                if (close < 0.0f) close = 0.0f;
                if (close > 600.0f) close = 600.0f;
                float half = close * 0.5f;
                float ntx = th->x - ux * half, nty = th->y - uy * half;
                float ncx = h->x + ux * half, ncy = h->y + uy * half;
                d2_hc_blink_to(env, map, target_idx, ntx, nty, 600.0f);
                d2_hc_blink_to(env, map, caster, ncx, ncy, 600.0f);
            }
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 1.0f; m.delta_ms_pct = -1.0f;
            d2_hc_apply_mod(env, ext, target_idx, &m);
            return 1;
        }
        case D2_ITEM_EXT_DIFFUSAL_BLADE: {
            if (target_idx < 0 || target_idx >= D2_MAX_HEROES) return 0;
            D2Hero *th = &env->heroes[target_idx];
            if (!th->alive) return 0;
            if (ext) d2_mod_dispel(&ext->mods[target_idx], 0, 0);
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 4.0f; m.delta_ms_pct = -1.0f;
            d2_hc_apply_mod(env, ext, target_idx, &m);
            return 1;
        }
        case D2_ITEM_EXT_DISPERSER: {
            int ti = (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                      env->heroes[target_idx].alive) ? target_idx : caster;
            if (ext) d2_mod_dispel(&ext->mods[caster], 1, 0);
            D2Modifier hm{};
            hm.mod_id = mid; hm.caster_slot = (int8_t)caster;
            hm.duration = 4.0f; hm.delta_ms_pct = 1.0f;
            d2_hc_apply_mod(env, ext, caster, &hm);
            if (ti != caster) {
                D2Hero *th = &env->heroes[ti];
                if (th->team != h->team) {
                    if (ext) d2_mod_dispel(&ext->mods[ti], 0, 0);
                    D2Modifier sm{};
                    sm.mod_id = mid; sm.caster_slot = (int8_t)caster;
                    sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                    sm.duration = 4.0f; sm.delta_ms_pct = -1.0f;
                    d2_hc_apply_mod(env, ext, ti, &sm);
                } else {
                    if (ext) d2_mod_dispel(&ext->mods[ti], 1, 0);
                    D2Modifier am{};
                    am.mod_id = mid; am.caster_slot = (int8_t)caster;
                    am.duration = 4.0f; am.delta_ms_pct = 1.0f;
                    d2_hc_apply_mod(env, ext, ti, &am);
                }
            }
            return 1;
        }
        case D2_ITEM_EXT_MJOLLNIR: {
            int ti = (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                      env->heroes[target_idx].alive &&
                      env->heroes[target_idx].team == h->team) ? target_idx : caster;
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.duration = 12.0f;
            d2_hc_apply_mod(env, ext, ti, &m);
            return 1;
        }
        case D2_ITEM_EXT_GLEIPNIR: {
            float cx = tx, cy = ty;
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive) {
                cx = env->heroes[target_idx].x;
                cy = env->heroes[target_idx].y;
            }
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->team == h->team || e->max_hp <= 0.0f) continue;
                float dx = e->x - cx, dy = e->y - cy;
                if (dx * dx + dy * dy > 340.0f * 340.0f) continue;
                D2Modifier m{};
                m.mod_id = mid; m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = 2.0f; m.state_mask = D2_STATE_ROOTED;
                d2_hc_apply_mod(env, ext, i, &m);
            }
            return 1;
        }
        case D2_ITEM_EXT_RADIANCE:
            return 1; /* aura burn toggle; stats/aura fields carry the numbers */
        case D2_ITEM_EXT_SATANIC: {
            if (ext) d2_mod_dispel(&ext->mods[caster], 1, 0);
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.duration = 6.0f;
            d2_hc_apply_mod(env, ext, caster, &m);
            return 1;
        }
        case D2_ITEM_EXT_SHIVAS_GUARD: {
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                if (dx * dx + dy * dy <= 840.0f * 840.0f) {
                    d2_hc_deal_hero_damage(env, ext, caster, i, 225.0f, D2_DMG_MAGICAL, 0);
                    D2Modifier m{};
                    m.mod_id = mid; m.caster_slot = (int8_t)caster;
                    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                    m.duration = 4.0f; m.delta_ms_pct = -0.30f;
                    d2_hc_apply_mod(env, ext, i, &m);
                }
            }
            return 1;
        }
        case D2_ITEM_EXT_SCYTHE_OF_VYSE: {
            if (target_idx < 0 || target_idx >= D2_MAX_HEROES) return 0;
            D2Hero *th = &env->heroes[target_idx];
            if (!th->alive) return 0;
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 2.8f;
            m.state_mask = D2_STATE_HEXED | D2_STATE_SILENCED | D2_STATE_DISARMED | D2_STATE_MUTED;
            m.delta_ms_flat = 140.0f - th->move_speed;
            d2_hc_apply_mod(env, ext, target_idx, &m);
            return 1;
        }
        case D2_ITEM_EXT_ORCHID_MALEVOLENCE:
        case D2_ITEM_EXT_BLOODTHORN: {
            if (target_idx < 0 || target_idx >= D2_MAX_HEROES) return 0;
            if (!env->heroes[target_idx].alive) return 0;
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 5.0f; m.state_mask = D2_STATE_SILENCED;
            d2_hc_apply_mod(env, ext, target_idx, &m);
            return 1;
        }
        case D2_ITEM_EXT_NULLIFIER: {
            if (target_idx < 0 || target_idx >= D2_MAX_HEROES) return 0;
            D2Hero *th = &env->heroes[target_idx];
            if (!th->alive) return 0;
            if (ext) {
                D2ModAggStats agg = d2_mod_aggregate(&ext->mods[target_idx]);
                int immune = (th->bkb_timer > 0.0f) || ((agg.state_mask & D2_STATE_BKB) != 0);
                if (!immune) d2_mod_dispel(&ext->mods[target_idx], 0, 0);
                D2Modifier m{};
                m.mod_id = mid; m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
                m.duration = 4.0f; m.state_mask = D2_STATE_MUTED;
                m.delta_ms_pct = -0.10f;
                d2_hc_apply_mod(env, ext, target_idx, &m);
            }
            return 1;
        }
        case D2_ITEM_EXT_ABYSSAL_BLADE: {
            if (target_idx < 0 || target_idx >= D2_MAX_HEROES) return 0;
            if (!env->heroes[target_idx].alive) return 0;
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE | D2_MOD_FLAG_PIERCES_BKB;
            m.duration = 1.6f; m.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, target_idx, &m);
            return 1;
        }
        case D2_ITEM_EXT_REFRESHER_ORB:
            h->cd_q = 0.0f; h->cd_w = 0.0f; h->cd_e = 0.0f; h->cd_r = 0.0f;
            return 1;
        case D2_ITEM_EXT_DAGON_5: {
            if (target_idx < 0 || target_idx >= D2_MAX_HEROES) return 0;
            if (!env->heroes[target_idx].alive) return 0;
            d2_hc_deal_hero_damage(env, ext, caster, target_idx, 800.0f, D2_DMG_MAGICAL, 0);
            return 1;
        }
        case D2_ITEM_EXT_ETHEREAL_BLADE: {
            if (target_idx < 0 || target_idx >= D2_MAX_HEROES) return 0;
            D2Hero *th = &env->heroes[target_idx];
            if (!th->alive) return 0;
            int enemy = (th->team != h->team);
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.flags = enemy ? (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE) : 0;
            m.duration = 4.0f; m.state_mask = D2_STATE_DISARMED;
            if (enemy) m.delta_ms_pct = -0.80f;
            d2_hc_apply_mod(env, ext, target_idx, &m);
            if (enemy) {
                float stats = d2_ext_str_est(h) + d2_ext_agi_est(h) + d2_ext_int_est(h);
                d2_hc_deal_hero_damage(env, ext, caster, target_idx,
                    50.0f + 1.0f * stats, D2_DMG_MAGICAL, 0);
            }
            return 1;
        }
        case D2_ITEM_EXT_BLOODSTONE: {
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)caster;
            m.duration = 5.0f;
            d2_hc_apply_mod(env, ext, caster, &m);
            return 1;
        }
        default:
            return 0;
    }
}

/* ---------------------------------------------------------------- on-attack procs */
DOTA_HD_NOINLINE float d2_item_ext_on_attack_proc(D2EnvState *env, D2HeroExtState *ext,
                                         int attacker, int target, int item_id,
                                         float base_dmg) {
    (void)base_dmg;
    if (!env || attacker < 0 || attacker >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES ||
        item_id <= 0 || item_id >= D2_NUM_ITEMS_EXT_742) return 1.0f;
    D2Hero *ah = &env->heroes[attacker];
    D2Hero *th = &env->heroes[target];
    if (!ah->alive || !th->alive || th->max_hp <= 0.0f) return 1.0f;
    const uint16_t mid = D2_EXT_MOD_ID(item_id);

    switch (item_id) {
        case D2_ITEM_EXT_DAEDALUS:
            if (ext && d2_prd_roll(0.30f, &ext->prd_streak[attacker][0], &env->rng_state))
                return 2.25f;
            return 1.0f;
        case D2_ITEM_EXT_MONKEY_KING_BAR:
            if (ext && d2_prd_roll(0.80f, &ext->prd_streak[attacker][1], &env->rng_state)) {
                d2_hc_deal_hero_damage(env, ext, attacker, target, 70.0f, D2_DMG_MAGICAL, 1);
            }
            return 1.0f;
        case D2_ITEM_EXT_DESOLATOR: {
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)attacker;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE | D2_MOD_FLAG_PIERCES_BKB;
            m.duration = 7.0f; m.delta_armor = -6.0f;
            d2_hc_apply_mod(env, ext, target, &m);
            return 1.0f;
        }
        case D2_ITEM_EXT_ORB_OF_CORROSION: {
            int ranged = d2_ext_target_ranged(th);
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)attacker;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE | D2_MOD_FLAG_PIERCES_BKB;
            m.duration = 3.0f; m.delta_armor = -2.0f;
            m.delta_ms_pct = ranged ? -0.16f : -0.08f;
            d2_hc_apply_mod(env, ext, target, &m);
            return 1.0f;
        }
        case D2_ITEM_EXT_EYE_OF_SKADI: {
            int ranged = d2_ext_target_ranged(th);
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)attacker;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE | D2_MOD_FLAG_PIERCES_BKB;
            m.duration = 3.0f;
            m.delta_ms_pct = ranged ? -0.40f : -0.20f;
            m.delta_as = -25.0f;
            d2_hc_apply_mod(env, ext, target, &m);
            return 1.0f;
        }
        case D2_ITEM_EXT_MAELSTROM:
        case D2_ITEM_EXT_MJOLLNIR: {
            if (!ext || !d2_prd_roll(0.25f, &ext->prd_streak[attacker][2], &env->rng_state))
                return 1.0f;
            float raw = (item_id == D2_ITEM_EXT_MAELSTROM) ? 110.0f : 180.0f;
            int strikes = (item_id == D2_ITEM_EXT_MAELSTROM) ? 4 : 12;
            int hit[D2_MAX_HEROES];
            for (int i = 0; i < D2_MAX_HEROES; ++i) hit[i] = 0;
            int cur = target;
            for (int s = 0; s < strikes && cur >= 0; ++s) {
                if (hit[cur]) break;
                hit[cur] = 1;
                float cx = env->heroes[cur].x, cy = env->heroes[cur].y;
                d2_hc_deal_hero_damage(env, ext, attacker, cur, raw, D2_DMG_MAGICAL, 0);
                int next = -1;
                float best = 650.0f * 650.0f;
                for (int i = 0; i < D2_MAX_HEROES; ++i) {
                    if (hit[i]) continue;
                    D2Hero *e = &env->heroes[i];
                    if (!e->alive || e->team == ah->team || e->max_hp <= 0.0f) continue;
                    float dx = e->x - cx, dy = e->y - cy;
                    float d2 = dx * dx + dy * dy;
                    if (d2 <= best) { best = d2; next = i; }
                }
                cur = next;
            }
            return 1.0f;
        }
        case D2_ITEM_EXT_DIFFUSAL_BLADE:
        case D2_ITEM_EXT_DISPERSER: {
            if (th->max_mp <= 0.0f) return 1.0f;
            float burn = 40.0f;
            if (burn > th->mp) burn = th->mp;
            if (burn <= 0.0f) return 1.0f;
            th->mp -= burn;
            d2_hc_deal_hero_damage(env, ext, attacker, target, burn, D2_DMG_PHYSICAL, 0);
            return 1.0f;
        }
        case D2_ITEM_EXT_ECHO_SABRE:
        case D2_ITEM_EXT_HARPOON: {
            D2Modifier m{};
            m.mod_id = mid; m.caster_slot = (int8_t)attacker;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = (item_id == D2_ITEM_EXT_HARPOON) ? 1.0f : 0.8f;
            m.delta_ms_pct = -1.0f;
            d2_hc_apply_mod(env, ext, target, &m);
            return 1.0f;
        }
        case D2_ITEM_EXT_SHADOW_BLADE:
        case D2_ITEM_EXT_SILVER_EDGE: {
            int idx = d2_ext_find_mod(ext, attacker, mid);
            if (idx < 0) return 1.0f;
            D2Modifier *wm = &ext->mods[attacker].mods[idx];
            if (!(wm->state_mask & D2_STATE_INVIS)) return 1.0f;
            wm->active = 0;
            float bonus = (item_id == D2_ITEM_EXT_SHADOW_BLADE) ? 175.0f : 300.0f;
            d2_hc_deal_hero_damage(env, ext, attacker, target, bonus, D2_DMG_PHYSICAL, 0);
            if (item_id == D2_ITEM_EXT_SILVER_EDGE) {
                D2Modifier m{};
                m.mod_id = D2_EXT_MOD_ID(D2_ITEM_EXT_SILVER_EDGE);
                m.caster_slot = (int8_t)attacker;
                m.flags = D2_MOD_FLAG_DEBUFF;
                m.duration = 5.0f;
                m.state_mask = D2_STATE_BROKEN;
                /* Keep break distinct from the consumed windwalk modifier. */
                m.mod_id = (uint16_t)(0x9100u + 500u + (uint32_t)D2_ITEM_EXT_SILVER_EDGE);
                d2_hc_apply_mod(env, ext, target, &m);
            }
            return 1.0f;
        }
        default:
            return 1.0f;
    }
}

#endif /* DOTA2_ITEM_REGISTRY_EXT_CUH */
