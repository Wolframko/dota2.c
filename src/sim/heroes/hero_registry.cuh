#ifndef DOTA2_HERO_REGISTRY_CUH
#define DOTA2_HERO_REGISTRY_CUH

/*
 * Unified static dispatch table for clean-room DOTA_HD 1:1 Patch 7.42 hero hooks.
 * Dispatches all 127/127 dedicated 1:1 Patch 7.42 heroes.
 * Returns 1 if handled, 0 if unknown hero_id.
 */

#ifdef D2_CUDA_SPLIT_HEROES
#include "hero_common.cuh"
extern __device__ int d2_hero_registry_cast_dev(D2EnvState *env, D2HeroExtState *ext,
                                                const D2MapData *map, int caster,
                                                int slot, float tx, float ty, int target_idx);
DOTA_HD int d2_hero_registry_cast(D2EnvState *env, D2HeroExtState *ext,
                                  const D2MapData *map, int caster,
                                  int slot, float tx, float ty, int target_idx) {
#ifdef __CUDA_ARCH__
    return d2_hero_registry_cast_dev(env, ext, map, caster, slot, tx, ty, target_idx);
#else
    (void)env; (void)ext; (void)map; (void)caster; (void)slot; (void)tx; (void)ty; (void)target_idx;
    return 0;
#endif
}
#else
#include "hero_common.cuh"
#include "hero_antimage.cuh"
#include "hero_axe.cuh"
#include "hero_bane.cuh"
#include "hero_bloodseeker.cuh"
#include "hero_crystal_maiden.cuh"
#include "hero_drow_ranger.cuh"
#include "hero_earthshaker.cuh"
#include "hero_juggernaut.cuh"
#include "hero_mirana.cuh"
#include "hero_morphling.cuh"
#include "hero_nevermore.cuh"
#include "hero_phantom_lancer.cuh"
#include "hero_puck.cuh"
#include "hero_pudge.cuh"
#include "hero_razor.cuh"
#include "hero_sand_king.cuh"
#include "hero_storm_spirit.cuh"
#include "hero_sven.cuh"
#include "hero_tiny.cuh"
#include "hero_vengefulspirit.cuh"
#include "hero_windrunner.cuh"
#include "hero_zuus.cuh"
#include "hero_kunkka.cuh"
#include "hero_lina.cuh"
#include "hero_lion.cuh"
#include "hero_shadow_shaman.cuh"
#include "hero_slardar.cuh"
#include "hero_tidehunter.cuh"
#include "hero_witch_doctor.cuh"
#include "hero_lich.cuh"
#include "hero_riki.cuh"
#include "hero_enigma.cuh"
#include "hero_tinker.cuh"
#include "hero_sniper.cuh"
#include "hero_necrolyte.cuh"
#include "hero_warlock.cuh"
#include "hero_beastmaster.cuh"
#include "hero_queenofpain.cuh"
#include "hero_venomancer.cuh"
#include "hero_faceless_void.cuh"
#include "hero_skeleton_king.cuh"
#include "hero_death_prophet.cuh"
#include "hero_phantom_assassin.cuh"
#include "hero_pugna.cuh"
#include "hero_templar_assassin.cuh"
#include "hero_viper.cuh"
#include "hero_luna.cuh"
#include "hero_dragon_knight.cuh"
#include "hero_dazzle.cuh"
#include "hero_rattletrap.cuh"
#include "hero_leshrac.cuh"
#include "hero_furion.cuh"
#include "hero_life_stealer.cuh"
#include "hero_dark_seer.cuh"
#include "hero_clinkz.cuh"
#include "hero_omniknight.cuh"
#include "hero_enchantress.cuh"
#include "hero_huskar.cuh"
#include "hero_night_stalker.cuh"
#include "hero_broodmother.cuh"
#include "hero_bounty_hunter.cuh"
#include "hero_weaver.cuh"
#include "hero_jakiro.cuh"
#include "hero_batrider.cuh"
#include "hero_chen.cuh"
#include "hero_spectre.cuh"
#include "hero_ancient_apparition.cuh"
#include "hero_doom_bringer.cuh"
#include "hero_ursa.cuh"
#include "hero_spirit_breaker.cuh"
#include "hero_gyrocopter.cuh"
#include "hero_alchemist.cuh"
#include "hero_invoker.cuh"
#include "hero_silencer.cuh"
#include "hero_obsidian_destroyer.cuh"
#include "hero_lycan.cuh"
#include "hero_brewmaster.cuh"
#include "hero_shadow_demon.cuh"
#include "hero_lone_druid.cuh"
#include "hero_chaos_knight.cuh"
#include "hero_meepo.cuh"
#include "hero_treant.cuh"
#include "hero_ogre_magi.cuh"
#include "hero_undying.cuh"
#include "hero_rubick.cuh"
#include "hero_disruptor.cuh"
#include "hero_nyx_assassin.cuh"
#include "hero_naga_siren.cuh"
#include "hero_keeper_of_the_light.cuh"
#include "hero_wisp.cuh"
#include "hero_visage.cuh"
#include "hero_slark.cuh"
#include "hero_medusa.cuh"
#include "hero_troll_warlord.cuh"
#include "hero_centaur.cuh"
#include "hero_magnataur.cuh"
#include "hero_shredder.cuh"
#include "hero_bristleback.cuh"
#include "hero_tusk.cuh"
#include "hero_skywrath_mage.cuh"
#include "hero_abaddon.cuh"
#include "hero_elder_titan.cuh"
#include "hero_legion_commander.cuh"
#include "hero_techies.cuh"
#include "hero_ember_spirit.cuh"
#include "hero_earth_spirit.cuh"
#include "hero_abyssal_underlord.cuh"
#include "hero_terrorblade.cuh"
#include "hero_phoenix.cuh"
#include "hero_oracle.cuh"
#include "hero_winter_wyvern.cuh"
#include "hero_arc_warden.cuh"
#include "hero_monkey_king.cuh"
#include "hero_dark_willow.cuh"
#include "hero_pangolier.cuh"
#include "hero_grimstroke.cuh"
#include "hero_hoodwink.cuh"
#include "hero_void_spirit.cuh"
#include "hero_snapfire.cuh"
#include "hero_mars.cuh"
#include "hero_ringmaster.cuh"
#include "hero_dawnbreaker.cuh"
#include "hero_marci.cuh"
#include "hero_primal_beast.cuh"
#include "hero_muerta.cuh"
#include "hero_kez.cuh"
#include "hero_largo.cuh"

DOTA_HD int d2_hero_registry_cast(D2EnvState *env, D2HeroExtState *ext,
                                  const D2MapData *map, int caster,
                                  int slot, float tx, float ty, int target_idx) {
    if (caster < 0 || caster >= D2_MAX_HEROES || slot < 0 || slot > 3) return 0;
    const int hid = env->heroes[caster].hero_id;
    switch (hid) {
        case 1:   return d2_hero_antimage_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 2:   return d2_hero_axe_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 3:   return d2_hero_bane_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 4:   return d2_hero_bloodseeker_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 5:   return d2_hero_crystal_maiden_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 6:   return d2_hero_drow_ranger_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 7:   return d2_hero_earthshaker_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 8:   return d2_hero_juggernaut_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 9:   return d2_hero_mirana_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 10:  return d2_hero_morphling_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 11:  return d2_hero_nevermore_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 12:  return d2_hero_phantom_lancer_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 13:  return d2_hero_puck_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 14:  return d2_hero_pudge_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 15:  return d2_hero_razor_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 16:  return d2_hero_sand_king_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 17:  return d2_hero_storm_spirit_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 18:  return d2_hero_sven_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 19:  return d2_hero_tiny_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 20:  return d2_hero_vengefulspirit_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 21:  return d2_hero_windrunner_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 22:  return d2_hero_zuus_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 23:  return d2_hero_kunkka_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 25:  return d2_hero_lina_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 26:  return d2_hero_lion_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 27:  return d2_hero_shadow_shaman_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 28:  return d2_hero_slardar_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 29:  return d2_hero_tidehunter_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 30:  return d2_hero_witch_doctor_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 31:  return d2_hero_lich_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 32:  return d2_hero_riki_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 33:  return d2_hero_enigma_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 34:  return d2_hero_tinker_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 35:  return d2_hero_sniper_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 36:  return d2_hero_necrolyte_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 37:  return d2_hero_warlock_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 38:  return d2_hero_beastmaster_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 39:  return d2_hero_queenofpain_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 40:  return d2_hero_venomancer_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 41:  return d2_hero_faceless_void_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 42:  return d2_hero_skeleton_king_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 43:  return d2_hero_death_prophet_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 44:  return d2_hero_phantom_assassin_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 45:  return d2_hero_pugna_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 46:  return d2_hero_templar_assassin_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 47:  return d2_hero_viper_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 48:  return d2_hero_luna_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 49:  return d2_hero_dragon_knight_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 50:  return d2_hero_dazzle_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 51:  return d2_hero_rattletrap_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 52:  return d2_hero_leshrac_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 53:  return d2_hero_furion_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 54:  return d2_hero_life_stealer_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 55:  return d2_hero_dark_seer_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 56:  return d2_hero_clinkz_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 57:  return d2_hero_omniknight_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 58:  return d2_hero_enchantress_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 59:  return d2_hero_huskar_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 60:  return d2_hero_night_stalker_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 61:  return d2_hero_broodmother_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 62:  return d2_hero_bounty_hunter_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 63:  return d2_hero_weaver_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 64:  return d2_hero_jakiro_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 65:  return d2_hero_batrider_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 66:  return d2_hero_chen_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 67:  return d2_hero_spectre_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 68:  return d2_hero_ancient_apparition_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 69:  return d2_hero_doom_bringer_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 70:  return d2_hero_ursa_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 71:  return d2_hero_spirit_breaker_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 72:  return d2_hero_gyrocopter_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 73:  return d2_hero_alchemist_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 74:  return d2_hero_invoker_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 75:  return d2_hero_silencer_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 76:  return d2_hero_obsidian_destroyer_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 77:  return d2_hero_lycan_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 78:  return d2_hero_brewmaster_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 79:  return d2_hero_shadow_demon_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 80:  return d2_hero_lone_druid_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 81:  return d2_hero_chaos_knight_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 82:  return d2_hero_meepo_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 83:  return d2_hero_treant_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 84:  return d2_hero_ogre_magi_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 85:  return d2_hero_undying_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 86:  return d2_hero_rubick_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 87:  return d2_hero_disruptor_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 88:  return d2_hero_nyx_assassin_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 89:  return d2_hero_naga_siren_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 90:  return d2_hero_kotl_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 91:  return d2_hero_wisp_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 92:  return d2_hero_visage_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 93:  return d2_hero_slark_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 94:  return d2_hero_medusa_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 95:  return d2_hero_troll_warlord_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 96:  return d2_hero_centaur_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 97:  return d2_hero_magnataur_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 98:  return d2_hero_shredder_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 99:  return d2_hero_bristleback_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 100: return d2_hero_tusk_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 101: return d2_hero_skywrath_mage_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 102: return d2_hero_abaddon_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 103: return d2_hero_elder_titan_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 104: return d2_hero_legion_commander_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 105: return d2_hero_techies_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 106: return d2_hero_ember_spirit_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 107: return d2_hero_earth_spirit_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 108: return d2_hero_abyssal_underlord_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 109: return d2_hero_terrorblade_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 110: return d2_hero_phoenix_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 111: return d2_hero_oracle_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 112: return d2_hero_winter_wyvern_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 113: return d2_hero_arc_warden_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 114: return d2_hero_monkey_king_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 119: return d2_hero_dark_willow_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 120: return d2_hero_pangolier_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 121: return d2_hero_grimstroke_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 123: return d2_hero_hoodwink_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 126: return d2_hero_void_spirit_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 128: return d2_hero_snapfire_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 129: return d2_hero_mars_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 131: return d2_hero_ringmaster_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 135: return d2_hero_dawnbreaker_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 136: return d2_hero_marci_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 137: return d2_hero_primal_beast_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 138: return d2_hero_muerta_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 145: return d2_hero_kez_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        case 155: return d2_hero_largo_cast(env, ext, map, caster, slot, tx, ty, target_idx);
        default:  return 0;
    }
}

#endif /* D2_CUDA_SPLIT_HEROES */
#endif /* DOTA2_HERO_REGISTRY_CUH */
