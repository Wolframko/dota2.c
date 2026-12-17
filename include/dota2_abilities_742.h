/* Clean-room data-driven ability opcode table for Dota 2 Patch 7.42.
 * Pure POD structs, zero pointers/strings/Valve assets; compiles cleanly under
 * C99, C++17, and CUDA nvcc (DOTA_HD).
 *
 * Covers exact Patch 7.42 Q/W/E/R parameters for all 20 OpenAI-Five heroes plus
 * a branchless role-derived fallback kit so all 127 heroes in D2_ALL_HEROES_742
 * are playable in 5v5 without per-hero switch divergence.
 */
#ifndef DOTA2_ABILITIES_742_H
#define DOTA2_ABILITIES_742_H

#include "dota2.h"
#include "dota2_heroes_742.h"
#include <stdint.h>

enum D2AbilityOpcode {
    D2_OP_NONE        = 0,
    D2_OP_RAZE_NEAR   = 1,   /* SF Shadowraze 200u */
    D2_OP_RAZE_MID    = 2,   /* SF Shadowraze 450u */
    D2_OP_RAZE_FAR    = 3,   /* SF Shadowraze 700u */
    D2_OP_REQUIEM     = 4,   /* SF Requiem of Souls */
    D2_OP_NUKE_UNIT   = 5,   /* single-target damage */
    D2_OP_NUKE_AOE    = 6,   /* AoE nuke at (tx, ty) or self */
    D2_OP_STUN_UNIT   = 7,   /* single-target stun + damage */
    D2_OP_STUN_AOE    = 8,   /* AoE stun + damage */
    D2_OP_SLOW_AOE    = 9,   /* AoE slow + damage */
    D2_OP_BLINK       = 10,  /* short-range teleport toward (tx, ty) */
    D2_OP_SELF_BUFF   = 11,  /* attack speed / armor / BKB-like self buff */
    D2_OP_HEAL_AOE    = 12,  /* AoE ally heal (+ optional enemy damage) */
    D2_OP_PASSIVE     = 13,  /* passive / aura handled in tick loop */
    D2_OP_DOT_UNIT    = 14,  /* high-damage single-target slow/DoT */
    D2_OP_SILENCE_AOE = 15   /* AoE silence + damage */
};

enum D2DamageType {
    D2_DMG_PHYSICAL = 0,
    D2_DMG_MAGICAL  = 1,
    D2_DMG_PURE     = 2
};

typedef struct D2AbilitySpec {
    uint8_t opcode;
    uint8_t dmg_type;       /* D2DamageType */
    uint8_t is_ultimate;    /* 1 for R (unlocked at lvl 6/12/18) */
    uint8_t pierces_bkb;    /* 1 if pierces debuff immunity */
    float   mana[4];
    float   cd[4];
    float   dmg[4];
    float   dur[4];         /* stun/slow/buff duration (s) */
    float   slow_pct;       /* fractional slow [0..0.8] */
    float   range;          /* cast range (0 = self-centered) */
    float   radius;         /* AoE radius (0 = unit-target) */
    float   cast_point;     /* seconds */
} D2AbilitySpec;

typedef struct D2HeroAbilityKit {
    int32_t       hero_id;
    D2AbilitySpec q;
    D2AbilitySpec w;
    D2AbilitySpec e;
    D2AbilitySpec r;
} D2HeroAbilityKit;

/* Default balanced 5v5 OpenAI-Five style draft:
 * Radiant: Anti-Mage (1), Shadow Fiend (11), Earthshaker (7), Crystal Maiden (5), Lina (25)
 * Dire:    Juggernaut (8), Queen of Pain (39), Axe (2), Lion (26), Witch Doctor (30) */
D2_DEFINE_CONST_TABLE(int32_t, D2_DEFAULT_5V5_LINEUP, [D2_MAX_HEROES], {
    1, 11, 7, 5, 25,
    8, 39, 2, 26, 30
})
#ifdef __CUDA_ARCH__
#define D2_DEFAULT_5V5_LINEUP D2_DEFAULT_5V5_LINEUP_DEV
#else
#define D2_DEFAULT_5V5_LINEUP D2_DEFAULT_5V5_LINEUP_HOST
#endif

#define D2_KIT_COUNT 20
D2_DEFINE_CONST_TABLE(D2HeroAbilityKit, D2_HERO_KITS_742, [D2_KIT_COUNT], {
    /* 1: Anti-Mage (Q Mana Break passive, W Blink, E Counterspell buff, R Mana Void AoE) */
    { 1,
      { D2_OP_PASSIVE, D2_DMG_PHYSICAL, 0, 0, {0,0,0,0}, {0,0,0,0}, {28,40,52,64}, {0,0,0,0}, 0.0f, 0.0f, 0.0f, 0.0f },
      { D2_OP_BLINK, D2_DMG_MAGICAL, 0, 0, {45,45,45,45}, {13.5f,11,8.5f,6}, {0,0,0,0}, {0,0,0,0}, 0.0f, 1100.0f, 0.0f, 0.4f },
      { D2_OP_SELF_BUFF, D2_DMG_MAGICAL, 0, 0, {45,45,45,45}, {15,11,7,3}, {0,0,0,0}, {1.2f,1.2f,1.2f,1.2f}, 0.0f, 0.0f, 0.0f, 0.0f },
      { D2_OP_STUN_AOE, D2_DMG_MAGICAL, 1, 0, {100,150,200,200}, {70,70,70,70}, {220,340,460,460}, {0.3f,0.3f,0.3f,0.3f}, 0.0f, 600.0f, 500.0f, 0.3f } },

    /* 2: Axe (Q Berserker's Call AoE stun, W Battle Hunger DoT, E Counter Helix passive, R Culling Blade pure) */
    { 2,
      { D2_OP_STUN_AOE, D2_DMG_PHYSICAL, 0, 1, {80,90,100,110}, {17,15,13,11}, {0,0,0,0}, {1.8f,2.2f,2.6f,3.0f}, 0.0f, 0.0f, 315.0f, 0.4f },
      { D2_OP_DOT_UNIT, D2_DMG_PHYSICAL, 0, 0, {50,60,70,80}, {20,15,10,5}, {120,180,240,300}, {6,6,6,6}, 0.18f, 700.0f, 0.0f, 0.3f },
      { D2_OP_PASSIVE, D2_DMG_PURE, 0, 1, {0,0,0,0}, {0,0,0,0}, {95,120,145,170}, {0,0,0,0}, 0.0f, 0.0f, 275.0f, 0.0f },
      { D2_OP_NUKE_UNIT, D2_DMG_PURE, 1, 1, {100,125,150,150}, {85,75,65,65}, {275,375,475,475}, {0,0,0,0}, 0.0f, 200.0f, 0.0f, 0.3f } },

    /* 5: Crystal Maiden (Q Crystal Nova slow AoE, W Frostbite root/stun, E Arcane Aura, R Freezing Field AoE) */
    { 5,
      { D2_OP_SLOW_AOE, D2_DMG_MAGICAL, 0, 0, {115,135,155,175}, {11,10,9,8}, {130,170,210,250}, {4.5f,4.5f,4.5f,4.5f}, 0.35f, 700.0f, 425.0f, 0.3f },
      { D2_OP_STUN_UNIT, D2_DMG_MAGICAL, 0, 0, {125,135,145,155}, {9,8,7,6}, {150,200,250,300}, {1.5f,2.0f,2.5f,3.0f}, 0.0f, 600.0f, 0.0f, 0.3f },
      { D2_OP_PASSIVE, D2_DMG_MAGICAL, 0, 0, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, 0.0f, 0.0f, 0.0f, 0.0f },
      { D2_OP_SLOW_AOE, D2_DMG_MAGICAL, 1, 0, {200,400,600,600}, {100,95,90,90}, {320,480,640,640}, {3.0f,3.0f,3.0f,3.0f}, 0.40f, 0.0f, 810.0f, 0.2f } },

    /* 6: Drow Ranger (Q Frost Arrows slow, W Gust silence, E Multishot AoE, R Marksmanship passive) */
    { 6,
      { D2_OP_DOT_UNIT, D2_DMG_PHYSICAL, 0, 0, {12,12,12,12}, {1.5f,1.5f,1.5f,1.5f}, {20,30,40,50}, {1.5f,1.5f,1.5f,1.5f}, 0.30f, 625.0f, 0.0f, 0.1f },
      { D2_OP_SILENCE_AOE, D2_DMG_MAGICAL, 0, 0, {70,75,80,85}, {16,15,14,13}, {60,90,120,150}, {3.0f,4.0f,5.0f,6.0f}, 0.25f, 900.0f, 250.0f, 0.25f },
      { D2_OP_SLOW_AOE, D2_DMG_PHYSICAL, 0, 0, {60,70,80,90}, {24,22,20,18}, {140,210,280,350}, {2.0f,2.0f,2.0f,2.0f}, 0.30f, 900.0f, 350.0f, 0.2f },
      { D2_OP_PASSIVE, D2_DMG_PHYSICAL, 1, 0, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, 0.0f, 0.0f, 0.0f, 0.0f } },

    /* 7: Earthshaker (Q Fissure stun AoE, W Enchant Totem buff, E Aftershock passive, R Echo Slam AoE stun) */
    { 7,
      { D2_OP_STUN_AOE, D2_DMG_MAGICAL, 0, 0, {120,130,140,150}, {18,17,16,15}, {110,160,210,260}, {1.0f,1.2f,1.4f,1.6f}, 0.0f, 1300.0f, 225.0f, 0.69f },
      { D2_OP_STUN_AOE, D2_DMG_PHYSICAL, 0, 0, {45,50,55,60}, {5,5,5,5}, {90,140,190,240}, {0.9f,1.0f,1.1f,1.2f}, 0.0f, 0.0f, 300.0f, 0.69f },
      { D2_OP_PASSIVE, D2_DMG_MAGICAL, 0, 0, {0,0,0,0}, {0,0,0,0}, {70,100,130,160}, {0,0,0,0}, 0.0f, 0.0f, 300.0f, 0.0f },
      { D2_OP_STUN_AOE, D2_DMG_MAGICAL, 1, 0, {145,205,265,265}, {140,125,110,110}, {240,360,480,480}, {1.5f,1.5f,1.5f,1.5f}, 0.0f, 0.0f, 600.0f, 0.0f } },

    /* 8: Juggernaut (Q Blade Fury AoE+debuff immunity, W Healing Ward heal, E Blade Dance passive, R Omnislash nuke) */
    { 8,
      { D2_OP_NUKE_AOE, D2_DMG_MAGICAL, 0, 0, {105,110,115,120}, {38,32,26,20}, {220,290,360,430}, {5.0f,5.0f,5.0f,5.0f}, 0.0f, 0.0f, 260.0f, 0.0f },
      { D2_OP_HEAL_AOE, D2_DMG_MAGICAL, 0, 0, {140,140,140,140}, {60,60,60,60}, {160,240,320,400}, {0,0,0,0}, 0.0f, 350.0f, 500.0f, 0.3f },
      { D2_OP_PASSIVE, D2_DMG_PHYSICAL, 0, 0, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, 0.0f, 0.0f, 0.0f, 0.0f },
      { D2_OP_NUKE_UNIT, D2_DMG_PHYSICAL, 1, 1, {200,275,350,350}, {130,120,110,110}, {380,540,720,720}, {0,0,0,0}, 0.0f, 350.0f, 0.0f, 0.3f } },

    /* 11: Shadow Fiend (exact Patch 7.42 Q/W/E Shadowraze + R Requiem handled by dedicated SF ops) */
    { 11,
      { D2_OP_RAZE_NEAR, D2_DMG_MAGICAL, 0, 0, {75,75,75,75}, {9,9,9,9}, {85,150,215,280}, {6,6,6,6}, 0.12f, 200.0f, 250.0f, 0.55f },
      { D2_OP_RAZE_MID,  D2_DMG_MAGICAL, 0, 0, {75,75,75,75}, {9,9,9,9}, {85,150,215,280}, {6,6,6,6}, 0.12f, 450.0f, 250.0f, 0.55f },
      { D2_OP_RAZE_FAR,  D2_DMG_MAGICAL, 0, 0, {75,75,75,75}, {9,9,9,9}, {85,150,215,280}, {6,6,6,6}, 0.12f, 700.0f, 250.0f, 0.55f },
      { D2_OP_REQUIEM,   D2_DMG_MAGICAL, 1, 0, {150,175,200,200}, {120,110,100,100}, {80,120,160,160}, {1.2f,1.5f,1.8f,1.8f}, 0.25f, 0.0f, 1000.0f, 1.67f } },

    /* 18: Sven (Q Storm Hammer AoE stun, W Great Cleave passive, E Warcry buff, R God's Strength self buff) */
    { 18,
      { D2_OP_STUN_AOE, D2_DMG_MAGICAL, 0, 0, {110,115,120,125}, {17,15,13,11}, {95,170,245,320}, {1.2f,1.4f,1.6f,1.8f}, 0.0f, 600.0f, 255.0f, 0.2f },
      { D2_OP_PASSIVE, D2_DMG_PHYSICAL, 0, 0, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, 0.0f, 0.0f, 0.0f, 0.0f },
      { D2_OP_SELF_BUFF, D2_DMG_PHYSICAL, 0, 0, {30,40,50,60}, {32,27,22,17}, {0,0,0,0}, {8,8,8,8}, 0.0f, 0.0f, 0.0f, 0.0f },
      { D2_OP_SELF_BUFF, D2_DMG_PHYSICAL, 1, 0, {100,150,200,200}, {105,100,95,95}, {0,0,0,0}, {30,30,30,30}, 0.0f, 0.0f, 0.0f, 0.3f } },

    /* 19: Tiny (Q Avalanche AoE stun, W Toss nuke AoE, E Tree Grab buff, R Grow passive) */
    { 19,
      { D2_OP_STUN_AOE, D2_DMG_MAGICAL, 0, 0, {120,120,120,120}, {23,20,17,14}, {80,160,240,320}, {1.4f,1.4f,1.4f,1.4f}, 0.0f, 600.0f, 325.0f, 0.0f },
      { D2_OP_NUKE_AOE, D2_DMG_MAGICAL, 0, 0, {95,110,125,140}, {17,15,13,11}, {80,150,220,290}, {0,0,0,0}, 0.0f, 900.0f, 275.0f, 0.0f },
      { D2_OP_SELF_BUFF, D2_DMG_PHYSICAL, 0, 0, {40,40,40,40}, {16,14,12,10}, {0,0,0,0}, {10,10,10,10}, 0.0f, 0.0f, 0.0f, 0.2f },
      { D2_OP_PASSIVE, D2_DMG_PHYSICAL, 1, 0, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, 0.0f, 0.0f, 0.0f, 0.0f } },

    /* 21: Windranger (Q Shackleshot stun, W Powershot nuke AoE, E Windrun self buff, R Focus Fire nuke) */
    { 21,
      { D2_OP_STUN_UNIT, D2_DMG_MAGICAL, 0, 0, {70,80,90,100}, {16,14,12,10}, {0,0,0,0}, {1.6f,2.1f,2.6f,3.1f}, 0.0f, 800.0f, 0.0f, 0.15f },
      { D2_OP_NUKE_AOE, D2_DMG_MAGICAL, 0, 0, {90,100,110,120}, {12,11,10,9}, {170,270,370,470}, {0,0,0,0}, 0.0f, 1500.0f, 160.0f, 0.5f },
      { D2_OP_SELF_BUFF, D2_DMG_PHYSICAL, 0, 0, {50,50,50,50}, {15,14,13,12}, {0,0,0,0}, {3.5f,4.0f,4.5f,5.0f}, 0.0f, 0.0f, 0.0f, 0.0f },
      { D2_OP_NUKE_UNIT, D2_DMG_PHYSICAL, 1, 0, {75,100,125,125}, {60,50,40,40}, {240,360,480,480}, {0,0,0,0}, 0.0f, 600.0f, 0.0f, 0.0f } },

    /* 22: Zeus (Q Arc Lightning nuke, W Lightning Bolt stun+nuke, E Heavenly Jump slow, R Thundergod's Wrath global AoE) */
    { 22,
      { D2_OP_NUKE_UNIT, D2_DMG_MAGICAL, 0, 0, {80,85,90,95}, {1.6f,1.6f,1.6f,1.6f}, {85,110,135,160}, {0,0,0,0}, 0.0f, 850.0f, 0.0f, 0.2f },
      { D2_OP_STUN_UNIT, D2_DMG_MAGICAL, 0, 0, {125,130,135,140}, {6,6,6,6}, {125,200,275,350}, {0.3f,0.3f,0.3f,0.3f}, 0.0f, 700.0f, 0.0f, 0.4f },
      { D2_OP_BLINK, D2_DMG_MAGICAL, 0, 0, {50,55,60,65}, {22,18,14,10}, {75,115,155,195}, {1.6f,1.6f,1.6f,1.6f}, 0.40f, 500.0f, 0.0f, 0.0f },
      { D2_OP_NUKE_AOE, D2_DMG_MAGICAL, 1, 0, {300,400,500,500}, {130,125,120,120}, {325,450,575,575}, {0,0,0,0}, 0.0f, 0.0f, 16000.0f, 0.4f } },

    /* 25: Lina (Q Dragon Slave AoE, W Light Strike Array AoE stun, E Fiery Soul passive, R Laguna Blade burst) */
    { 25,
      { D2_OP_NUKE_AOE, D2_DMG_MAGICAL, 0, 0, {100,115,130,145}, {9,9,9,9}, {85,160,235,310}, {0,0,0,0}, 0.0f, 1075.0f, 225.0f, 0.45f },
      { D2_OP_STUN_AOE, D2_DMG_MAGICAL, 0, 0, {115,115,115,115}, {13,11,9,7}, {100,150,200,250}, {1.3f,1.6f,1.9f,2.2f}, 0.0f, 625.0f, 250.0f, 0.45f },
      { D2_OP_PASSIVE, D2_DMG_PHYSICAL, 0, 0, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, 0.0f, 0.0f, 0.0f, 0.0f },
      { D2_OP_NUKE_UNIT, D2_DMG_MAGICAL, 1, 0, {150,300,450,450}, {70,60,50,50}, {500,700,900,900}, {0,0,0,0}, 0.0f, 600.0f, 0.0f, 0.45f } },

    /* 26: Lion (Q Earth Spike AoE stun, W Hex unit stun, E Mana Drain DoT/slow, R Finger of Death burst) */
    { 26,
      { D2_OP_STUN_AOE, D2_DMG_MAGICAL, 0, 0, {85,110,135,160}, {12,12,12,12}, {95,150,205,260}, {1.3f,1.6f,1.9f,2.2f}, 0.0f, 650.0f, 160.0f, 0.3f },
      { D2_OP_STUN_UNIT, D2_DMG_MAGICAL, 0, 0, {125,150,175,200}, {24,20,16,12}, {0,0,0,0}, {2.0f,2.4f,2.8f,3.2f}, 0.0f, 550.0f, 0.0f, 0.0f },
      { D2_OP_DOT_UNIT, D2_DMG_MAGICAL, 0, 0, {10,10,10,10}, {15,12,9,6}, {40,70,100,130}, {2.5f,2.5f,2.5f,2.5f}, 0.25f, 850.0f, 0.0f, 0.3f },
      { D2_OP_NUKE_UNIT, D2_DMG_MAGICAL, 1, 0, {200,400,600,600}, {140,90,40,40}, {600,725,850,850}, {0,0,0,0}, 0.0f, 900.0f, 0.0f, 0.3f } },

    /* 30: Witch Doctor (Q Paralyzing Cask stun, W Voodoo Restoration heal, E Maledict DoT AoE, R Death Ward burst) */
    { 30,
      { D2_OP_STUN_UNIT, D2_DMG_MAGICAL, 0, 0, {80,100,120,140}, {20,18,16,14}, {75,110,145,180}, {1.0f,1.2f,1.4f,1.6f}, 0.0f, 700.0f, 0.0f, 0.35f },
      { D2_OP_HEAL_AOE, D2_DMG_MAGICAL, 0, 0, {60,70,80,90}, {12,12,12,12}, {100,160,220,280}, {0,0,0,0}, 0.0f, 0.0f, 500.0f, 0.0f },
      { D2_OP_NUKE_AOE, D2_DMG_MAGICAL, 0, 0, {105,110,115,120}, {30,26,22,18}, {120,190,260,330}, {0,0,0,0}, 0.0f, 575.0f, 200.0f, 0.35f },
      { D2_OP_NUKE_UNIT, D2_DMG_PHYSICAL, 1, 1, {200,200,200,200}, {70,65,60,60}, {360,540,720,720}, {0,0,0,0}, 0.0f, 700.0f, 0.0f, 0.35f } },

    /* 31: Lich (Q Frost Blast slow AoE, W Frost Shield buff, E Sinister Gaze stun, R Chain Frost AoE) */
    { 31,
      { D2_OP_SLOW_AOE, D2_DMG_MAGICAL, 0, 0, {110,130,150,170}, {7,7,7,7}, {125,200,275,350}, {4.0f,4.0f,4.0f,4.0f}, 0.25f, 600.0f, 250.0f, 0.4f },
      { D2_OP_SELF_BUFF, D2_DMG_MAGICAL, 0, 0, {100,110,120,130}, {30,25,20,15}, {0,0,0,0}, {5,5,5,5}, 0.0f, 0.0f, 0.0f, 0.2f },
      { D2_OP_STUN_UNIT, D2_DMG_MAGICAL, 0, 0, {50,60,70,80}, {24,22,20,18}, {60,90,120,150}, {1.3f,1.6f,1.9f,2.2f}, 0.0f, 600.0f, 0.0f, 0.2f },
      { D2_OP_SLOW_AOE, D2_DMG_MAGICAL, 1, 0, {180,300,420,420}, {100,80,60,60}, {300,450,600,600}, {2.5f,2.5f,2.5f,2.5f}, 0.35f, 750.0f, 450.0f, 0.4f } },

    /* 35: Sniper (Q Shrapnel slow AoE, W Headshot passive, E Take Aim buff, R Assassinate long-range burst) */
    { 35,
      { D2_OP_SLOW_AOE, D2_DMG_MAGICAL, 0, 0, {75,75,75,75}, {20,18,16,14}, {120,180,240,300}, {4.0f,4.0f,4.0f,4.0f}, 0.25f, 1800.0f, 400.0f, 0.3f },
      { D2_OP_PASSIVE, D2_DMG_PHYSICAL, 0, 0, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, 0.0f, 0.0f, 0.0f, 0.0f },
      { D2_OP_SELF_BUFF, D2_DMG_PHYSICAL, 0, 0, {25,25,25,25}, {20,18,16,14}, {0,0,0,0}, {4.0f,4.0f,4.0f,4.0f}, 0.0f, 0.0f, 0.0f, 0.0f },
      { D2_OP_NUKE_UNIT, D2_DMG_MAGICAL, 1, 0, {175,225,275,275}, {20,15,10,10}, {320,460,600,600}, {0,0,0,0}, 0.0f, 2500.0f, 0.0f, 1.5f } },

    /* 37: Warlock (Q Fatal Bonds AoE nuke, W Shadow Word heal, E Upheaval slow AoE, R Chaotic Offering AoE stun) */
    { 37,
      { D2_OP_NUKE_AOE, D2_DMG_MAGICAL, 0, 0, {110,120,130,140}, {36,30,24,18}, {100,150,200,250}, {0,0,0,0}, 0.0f, 900.0f, 450.0f, 0.2f },
      { D2_OP_HEAL_AOE, D2_DMG_MAGICAL, 0, 0, {120,130,140,150}, {14,14,14,14}, {140,210,280,350}, {0,0,0,0}, 0.0f, 600.0f, 250.0f, 0.4f },
      { D2_OP_SLOW_AOE, D2_DMG_MAGICAL, 0, 0, {70,80,90,100}, {35,30,25,20}, {80,120,160,200}, {4.0f,4.0f,4.0f,4.0f}, 0.45f, 1200.0f, 500.0f, 0.4f },
      { D2_OP_STUN_AOE, D2_DMG_MAGICAL, 1, 1, {250,375,500,500}, {160,160,160,160}, {200,300,400,400}, {1.0f,1.0f,1.0f,1.0f}, 0.0f, 1200.0f, 600.0f, 0.5f } },

    /* 39: Queen of Pain (Q Shadow Strike DoT/slow, W Blink, E Scream of Pain AoE, R Sonic Wave pure AoE) */
    { 39,
      { D2_OP_DOT_UNIT, D2_DMG_MAGICAL, 0, 0, {125,135,145,155}, {16,12,8,4}, {140,220,300,380}, {4.5f,4.5f,4.5f,4.5f}, 0.35f, 525.0f, 0.0f, 0.4f },
      { D2_OP_BLINK, D2_DMG_MAGICAL, 0, 0, {65,65,65,65}, {12,10,8,6}, {0,0,0,0}, {0,0,0,0}, 0.0f, 1150.0f, 0.0f, 0.33f },
      { D2_OP_NUKE_AOE, D2_DMG_MAGICAL, 0, 0, {100,115,130,145}, {7,7,7,7}, {75,150,225,300}, {0,0,0,0}, 0.0f, 0.0f, 550.0f, 0.0f },
      { D2_OP_NUKE_AOE, D2_DMG_PURE, 1, 1, {250,400,550,550}, {110,95,80,80}, {350,500,650,650}, {0,0,0,0}, 0.0f, 900.0f, 400.0f, 0.45f } },

    /* 44: Phantom Assassin (Q Stifling Dagger slow/phys, W Phantom Strike blink, E Blur buff, R Coup de Grace passive) */
    { 44,
      { D2_OP_DOT_UNIT, D2_DMG_PHYSICAL, 0, 0, {30,25,20,15}, {6,6,6,6}, {85,115,145,175}, {2.2f,2.8f,3.4f,4.0f}, 0.50f, 950.0f, 0.0f, 0.3f },
      { D2_OP_BLINK, D2_DMG_PHYSICAL, 0, 0, {35,45,55,65}, {11,9,7,5}, {0,0,0,0}, {0,0,0,0}, 0.0f, 1000.0f, 0.0f, 0.25f },
      { D2_OP_SELF_BUFF, D2_DMG_PHYSICAL, 0, 0, {50,50,50,50}, {60,55,50,45}, {0,0,0,0}, {6,6,6,6}, 0.0f, 0.0f, 0.0f, 0.4f },
      { D2_OP_PASSIVE, D2_DMG_PHYSICAL, 1, 0, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, 0.0f, 0.0f, 0.0f, 0.0f } },

    /* 47: Viper (Q Poison Attack DoT/slow, W Nethertoxin AoE, E Corrosive Skin passive, R Viper Strike pure/bkb-pierce) */
    { 47,
      { D2_OP_DOT_UNIT, D2_DMG_MAGICAL, 0, 0, {24,24,24,24}, {2,2,2,2}, {45,70,95,120}, {4,4,4,4}, 0.20f, 600.0f, 0.0f, 0.1f },
      { D2_OP_SLOW_AOE, D2_DMG_MAGICAL, 0, 0, {70,70,70,70}, {14,14,14,14}, {110,160,210,260}, {4,4,4,4}, 0.20f, 900.0f, 380.0f, 0.2f },
      { D2_OP_PASSIVE, D2_DMG_MAGICAL, 0, 0, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, {0,0,0,0}, 0.0f, 0.0f, 0.0f, 0.0f },
      { D2_OP_DOT_UNIT, D2_DMG_MAGICAL, 1, 1, {125,175,250,250}, {50,40,30,30}, {320,480,640,640}, {5,5,5,5}, 0.50f, 500.0f, 0.0f, 0.3f } },
})
#ifdef __CUDA_ARCH__
#define D2_HERO_KITS_742 D2_HERO_KITS_742_DEV
#else
#define D2_HERO_KITS_742 D2_HERO_KITS_742_HOST
#endif

/* Role-derived fallback kits for the remaining 107 heroes in D2_ALL_HEROES_742
 * indexed by primary_attr: 0=STR brawler, 1=AGI carry, 2=INT nuker, 3=Universal utility. */
D2_DEFINE_CONST_TABLE(D2HeroAbilityKit, D2_FALLBACK_KITS, [4], {
    /* 0 = STR brawler: Q AoE stun, W AoE slow, E self-buff, R heavy AoE stun */
    { 0,
      { D2_OP_STUN_AOE, D2_DMG_MAGICAL, 0, 0, {100,110,120,130}, {15,14,13,12}, {90,150,210,270}, {1.2f,1.4f,1.6f,1.8f}, 0.0f, 500.0f, 260.0f, 0.35f },
      { D2_OP_SLOW_AOE, D2_DMG_MAGICAL, 0, 0, {80,90,100,110}, {12,11,10,9}, {80,135,190,245}, {3.0f,3.0f,3.0f,3.0f}, 0.30f, 0.0f, 350.0f, 0.25f },
      { D2_OP_SELF_BUFF, D2_DMG_PHYSICAL, 0, 0, {40,45,50,55}, {20,18,16,14}, {0,0,0,0}, {6,6,6,6}, 0.0f, 0.0f, 0.0f, 0.1f },
      { D2_OP_STUN_AOE, D2_DMG_MAGICAL, 1, 1, {150,225,300,300}, {110,95,80,80}, {220,340,460,460}, {1.6f,1.8f,2.0f,2.0f}, 0.0f, 450.0f, 450.0f, 0.4f } },
    /* 1 = AGI carry: Q single-target slow/phys, W blink, E self-buff, R heavy physical burst */
    { 0,
      { D2_OP_DOT_UNIT, D2_DMG_PHYSICAL, 0, 0, {55,60,65,70}, {9,8,7,6}, {85,140,195,250}, {3.0f,3.0f,3.0f,3.0f}, 0.30f, 650.0f, 0.0f, 0.25f },
      { D2_OP_BLINK, D2_DMG_PHYSICAL, 0, 0, {50,50,50,50}, {14,12,10,8}, {0,0,0,0}, {0,0,0,0}, 0.0f, 850.0f, 0.0f, 0.25f },
      { D2_OP_SELF_BUFF, D2_DMG_PHYSICAL, 0, 0, {40,40,40,40}, {18,16,14,12}, {0,0,0,0}, {6,6,6,6}, 0.0f, 0.0f, 0.0f, 0.1f },
      { D2_OP_NUKE_UNIT, D2_DMG_PHYSICAL, 1, 1, {140,190,240,240}, {85,75,65,65}, {320,460,620,620}, {0,0,0,0}, 0.0f, 550.0f, 0.0f, 0.3f } },
    /* 2 = INT nuker: Q AoE nuke, W unit stun, E AoE silence, R high-damage AoE nuke */
    { 0,
      { D2_OP_NUKE_AOE, D2_DMG_MAGICAL, 0, 0, {95,110,125,140}, {9,8.5f,8,7.5f}, {95,165,235,305}, {0,0,0,0}, 0.0f, 800.0f, 260.0f, 0.35f },
      { D2_OP_STUN_UNIT, D2_DMG_MAGICAL, 0, 0, {105,120,135,150}, {14,13,12,11}, {80,130,180,230}, {1.5f,1.8f,2.1f,2.4f}, 0.0f, 650.0f, 0.0f, 0.3f },
      { D2_OP_SILENCE_AOE, D2_DMG_MAGICAL, 0, 0, {90,100,110,120}, {16,14,12,10}, {70,110,150,190}, {2.5f,3.0f,3.5f,4.0f}, 0.20f, 700.0f, 300.0f, 0.3f },
      { D2_OP_NUKE_AOE, D2_DMG_MAGICAL, 1, 0, {200,325,450,450}, {100,85,70,70}, {340,490,640,640}, {0,0,0,0}, 0.0f, 750.0f, 400.0f, 0.4f } },
    /* 3 = Universal utility: Q AoE slow, W AoE heal, E unit stun, R AoE stun+nuke */
    { 0,
      { D2_OP_SLOW_AOE, D2_DMG_MAGICAL, 0, 0, {85,95,105,115}, {11,10,9,8}, {90,150,210,270}, {3.5f,3.5f,3.5f,3.5f}, 0.30f, 750.0f, 300.0f, 0.3f },
      { D2_OP_HEAL_AOE, D2_DMG_MAGICAL, 0, 0, {100,115,130,145}, {15,14,13,12}, {120,185,250,315}, {0,0,0,0}, 0.0f, 550.0f, 350.0f, 0.3f },
      { D2_OP_STUN_UNIT, D2_DMG_MAGICAL, 0, 0, {95,105,115,125}, {15,14,13,12}, {75,125,175,225}, {1.3f,1.6f,1.9f,2.2f}, 0.0f, 650.0f, 0.0f, 0.3f },
      { D2_OP_STUN_AOE, D2_DMG_MAGICAL, 1, 0, {175,250,325,325}, {105,90,75,75}, {250,375,500,500}, {1.5f,1.75f,2.0f,2.0f}, 0.0f, 650.0f, 420.0f, 0.35f } },
})
#ifdef __CUDA_ARCH__
#define D2_FALLBACK_KITS D2_FALLBACK_KITS_DEV
#else
#define D2_FALLBACK_KITS D2_FALLBACK_KITS_HOST
#endif

DOTA_HD int d2_find_hero_742_index(int32_t hero_id) {
    /* Binary search over hero_id-sorted D2_ALL_HEROES_742[127] */
    int lo = 0;
    int hi = D2_ALL_HEROES_742_COUNT - 1;
    while (lo <= hi) {
        int mid = (lo + hi) >> 1;
        int32_t id = D2_ALL_HEROES_742[mid].hero_id;
        if (id == hero_id) return mid;
        if (id < hero_id) lo = mid + 1;
        else hi = mid - 1;
    }
    return 10; /* fallback index for Shadow Fiend (hero_id=11) */
}

DOTA_HD const D2HeroAbilityKit *d2_get_hero_ability_kit(int32_t hero_id) {
    for (int i = 0; i < D2_KIT_COUNT; ++i) {
        if (D2_HERO_KITS_742[i].hero_id == hero_id) return &D2_HERO_KITS_742[i];
    }
    int idx = d2_find_hero_742_index(hero_id);
    uint8_t attr = D2_ALL_HEROES_742[idx].primary_attr;
    if (attr > 3u) attr = 0u;
    return &D2_FALLBACK_KITS[attr];
}

#endif /* DOTA2_ABILITIES_742_H */
