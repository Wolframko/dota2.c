# Patch 7.42 All-127 Hero Oracle Parity

- Oracle source: live dump `/home/ubuntu/dota2-sandbox/tools/live/out/static_live.json`
- Engine library: `/home/ubuntu/dota2.c/build/libdota2_cpu.so`
- Heroes checked: 127 (Patch 7.42 `include/dota2_heroes_742.h`)
- Engine probe: `D2_MODE_5V5`, `d2_set_lineup` + `d2_reset_batch` in batches of 10
- Metrics: `max_hp`, `max_mp`, `armor`, `move_speed`, `attack_range`, `base_dmg`, `magic_resist`
- Result: **110/127 heroes PASS** (17 mismatched, 19 field mismatches)

| Hero | ID | Max HP | Max MP | Armor | Move Speed | Attack Range | Base Damage | Magic Resist | Status |
|---|---:|---:|---:|---:|---:|---:|---:|---:|:---:|
| antimage | 1 | 620 | 219 | 6.167 | 315 | 150 | 56 | 0.265 | PASS |
| axe | 2 | 700 | 291 | 3 | 315 | 150 | 58 | 0.273 | PASS |
| bane | 3 | 660 | 351 | 3.833 | 305 | 425 | 58 | 0.279 | PASS |
| bloodseeker | 4 | 680 | 279 | 6 | 290 | 150 | 62 | 0.271 | PASS |
| crystal_maiden | 5 | 540 | 315 | 2.667 | 280 | 600 | 51 | 0.275 | PASS |
| drow_ranger | 6 | 520 | 255 | **4** (≠ 5.929) | 310 | 625 | **54.5** (≠ 65) | 0.269 | FAIL |
| earthshaker | 7 | 640 | 291 | 4 | 315 | 150 | 56 | 0.273 | PASS |
| juggernaut | 8 | 600 | 243 | 5.333 | 305 | 150 | 55 | 0.268 | PASS |
| mirana | 9 | 600 | 339 | 2.333 | 285 | 630 | 51 | 0.278 | PASS |
| morphling | 10 | 520 | 303 | 4.5 | **285** (≠ 289.95) | **350** (≠ 358.25) | 49.5 | 0.274 | FAIL |
| nevermore | 11 | 580 | 267 | 4.167 | 305 | 525 | 44 | 0.27 | PASS |
| phantom_lancer | 12 | 620 | 327 | 4.333 | 285 | 225 | 57 | 0.276 | PASS |
| puck | 13 | 540 | 351 | 2.667 | 290 | 550 | 49 | 0.279 | PASS |
| pudge | 14 | 700 | 267 | 2.167 | 280 | 175 | 73 | 0.27 | PASS |
| razor | 15 | 640 | 327 | 4 | **280** (≠ 282.8) | 475 | 50 | 0.276 | FAIL |
| sand_king | 16 | 660 | 279 | 4.167 | 290 | 150 | 50 | 0.271 | PASS |
| storm_spirit | 17 | 620 | 363 | 4.667 | 285 | 480 | 53.5 | 0.28 | PASS |
| sven | 18 | 680 | 267 | 3 | 325 | 150 | **62** (≠ 64) | 0.27 | FAIL |
| tiny | 19 | 800 | 303 | 0 | 275 | 150 | 64 | 0.274 | PASS |
| vengefulspirit | 20 | 620 | 303 | 3.833 | 300 | 400 | 54 | 0.274 | PASS |
| windrunner | 21 | 560 | 291 | 3.333 | 285 | 600 | 55 | 0.273 | PASS |
| zuus | 22 | 620 | 351 | 2.833 | 305 | 365 | 60 | 0.279 | PASS |
| kunkka | 23 | 680 | 291 | 4.333 | 315 | 150 | 57 | 0.273 | PASS |
| lina | 25 | 600 | 411 | 3.5 | 290 | 670 | 53 | 0.285 | PASS |
| lion | 26 | 560 | 303 | 3 | 290 | 600 | 51 | 0.274 | PASS |
| shadow_shaman | 27 | 600 | 351 | 4.667 | 285 | 400 | 66.5 | 0.279 | PASS |
| slardar | 28 | 620 | 255 | 4.833 | 300 | 150 | 55 | 0.269 | PASS |
| tidehunter | 29 | 700 | 315 | 2.5 | 300 | 150 | 53 | 0.275 | PASS |
| witch_doctor | 30 | 600 | 339 | 2.167 | 300 | 550 | 53 | 0.278 | PASS |
| lich | 31 | 600 | 411 | 1.833 | 290 | 550 | 56.5 | 0.285 | PASS |
| riki | 32 | 560 | 243 | 5 | 315 | 150 | 54 | 0.268 | PASS |
| enigma | 33 | 620 | 315 | 3.333 | 280 | 500 | 46 | 0.275 | PASS |
| tinker | 34 | 600 | 435 | 4.833 | 305 | 500 | 55 | 0.287 | PASS |
| sniper | 35 | 580 | 255 | 4.5 | 285 | 550 | 43 | 0.269 | PASS |
| necrolyte | 36 | 560 | 351 | 4 | 280 | 500 | 51 | 0.279 | PASS |
| warlock | 37 | 640 | 375 | 2.667 | 300 | 600 | 57 | 0.281 | PASS |
| beastmaster | 38 | 680 | 267 | 2.167 | 305 | 150 | 51 | 0.27 | PASS |
| queenofpain | 39 | 600 | 375 | 3.333 | 290 | 550 | 54 | 0.281 | PASS |
| venomancer | 40 | 580 | 303 | 4.167 | 280 | 450 | 47.5 | 0.274 | PASS |
| faceless_void | 41 | 600 | 255 | 4 | 300 | 150 | 61 | 0.269 | PASS |
| skeleton_king | 42 | 640 | 267 | 2.667 | 310 | 150 | 63 | 0.27 | PASS |
| death_prophet | 43 | 620 | 363 | 3.833 | **295** (≠ 296.475) | 500 | 50 | 0.28 | FAIL |
| phantom_assassin | 44 | 580 | 255 | 4.667 | 310 | 150 | 58 | 0.269 | PASS |
| pugna | 45 | 580 | 423 | 2.667 | 325 | 600 | 53.5 | 0.286 | PASS |
| templar_assassin | 46 | 620 | 315 | 3.833 | 315 | 250 | 53.5 | 0.275 | PASS |
| viper | 47 | 620 | 279 | 1.5 | 275 | 575 | 49 | 0.271 | PASS |
| luna | 48 | 620 | 351 | 6 | 325 | 330 | 53 | 0.279 | PASS |
| dragon_knight | 49 | 620 | 291 | **2.333** (≠ 4.833) | 310 | 150 | 58 | 0.273 | FAIL |
| dazzle | 50 | 580 | 375 | 3.333 | 305 | 575 | 50 | 0.281 | PASS |
| rattletrap | 51 | 720 | 291 | 3.167 | 310 | 150 | 51 | 0.273 | PASS |
| leshrac | 52 | 600 | 339 | 3.833 | 325 | 575 | 52 | 0.278 | PASS |
| furion | 53 | 580 | 339 | 2.333 | 295 | 600 | 47 | 0.278 | PASS |
| life_stealer | 54 | 660 | 255 | 3.5 | 320 | 150 | 49 | 0.269 | PASS |
| dark_seer | 55 | 600 | 351 | 5.167 | 295 | 150 | 57 | 0.279 | PASS |
| clinkz | 56 | 560 | 327 | 4.167 | 285 | 600 | 47 | 0.276 | PASS |
| omniknight | 57 | 640 | 291 | 4.5 | 310 | 150 | 58 | 0.273 | PASS |
| enchantress | 58 | 540 | 339 | 4.167 | 320 | 575 | 48 | 0.278 | PASS |
| huskar | 59 | 640 | 0 | 1.667 | 290 | 400 | 45.5 | 0.273 | PASS |
| night_stalker | 60 | 660 | 255 | 5 | 295 | 150 | 65 | 0.269 | PASS |
| broodmother | 61 | 560 | 291 | 2.333 | 285 | 175 | 50 | 0.273 | PASS |
| bounty_hunter | 62 | 580 | 315 | 8.5 | 325 | 150 | 58 | 0.275 | PASS |
| weaver | 63 | 520 | 315 | 3.833 | 275 | 425 | 57 | 0.275 | PASS |
| jakiro | 64 | 700 | 387 | 3.5 | 290 | 400 | **57** (≠ 30) | 0.282 | FAIL |
| batrider | 65 | 660 | 351 | 3.167 | 310 | 400 | 40 | 0.279 | PASS |
| chen | 66 | 660 | 303 | 1.5 | 305 | 650 | 53 | 0.274 | PASS |
| spectre | 67 | 640 | 267 | 4.833 | 295 | 150 | 54 | 0.27 | PASS |
| ancient_apparition | 68 | 600 | 351 | 2.333 | 285 | 675 | 49 | 0.279 | PASS |
| doom_bringer | 69 | 680 | 255 | 3.5 | 290 | 175 | 61 | 0.269 | PASS |
| ursa | 70 | 700 | 267 | 4 | 310 | 150 | **44** (≠ 56) | 0.27 | FAIL |
| spirit_breaker | 71 | 760 | 243 | 3.833 | 295 | 170 | 67 | 0.268 | PASS |
| gyrocopter | 72 | 640 | 327 | 5.167 | 315 | 365 | 46 | 0.276 | PASS |
| alchemist | 73 | 660 | 375 | 3.167 | 290 | 150 | 53 | 0.281 | PASS |
| invoker | 74 | 580 | 339 | 1.333 | 280 | 600 | 44 | 0.278 | PASS |
| silencer | 75 | 580 | 375 | 3.667 | 300 | 600 | 51.5 | 0.281 | PASS |
| obsidian_destroyer | 76 | 620 | 435 | 2.833 | 315 | 450 | 57.5 | 0.287 | PASS |
| lycan | 77 | 760 | 351 | 3 | 305 | 150 | 54.5 | 0.279 | PASS |
| brewmaster | 78 | 680 | 279 | 4.167 | 310 | 150 | 56.5 | 0.271 | PASS |
| shadow_demon | 79 | 660 | 339 | 3 | 290 | 500 | 53 | 0.278 | PASS |
| lone_druid | 80 | 600 | 231 | 3.667 | 300 | 550 | 46 | 0.266 | PASS |
| chaos_knight | 81 | 680 | 291 | 5 | 325 | 150 | 66 | 0.273 | PASS |
| meepo | 82 | 660 | 291 | 5.833 | 310 | 150 | 49 | 0.273 | PASS |
| treant | 83 | 700 | 279 | 3.5 | 280 | 150 | 89 | 0.271 | PASS |
| ogre_magi | 84 | 720 | 276 | 6.333 | 295 | 150 | 74 | 0.25 | PASS |
| undying | 85 | 640 | 399 | 2.167 | 295 | 150 | 59 | 0.284 | PASS |
| rubick | 86 | 620 | 363 | 4.833 | 290 | 550 | **52** (≠ 53) | 0.28 | FAIL |
| disruptor | 87 | 620 | 327 | 2.5 | 300 | 625 | 52 | 0.276 | PASS |
| nyx_assassin | 88 | 540 | 327 | 4 | **310** (≠ 316) | 150 | 53 | 0.276 | FAIL |
| naga_siren | 89 | 620 | 303 | 4.667 | 330 | 150 | 46 | 0.274 | PASS |
| keeper_of_the_light | 90 | 560 | 363 | 2.5 | **310** (≠ 318) | 600 | 47.5 | 0.28 | FAIL |
| wisp | 91 | 580 | 327 | 3.333 | 320 | 500 | 48 | 0.276 | PASS |
| visage | 92 | 640 | 339 | 2 | 285 | 600 | 51 | 0.278 | PASS |
| slark | 93 | 600 | 267 | 3.5 | 300 | 150 | 59 | 0.27 | PASS |
| medusa | 94 | 200 | 387 | 2.667 | 275 | 600 | 51 | 0.282 | PASS |
| troll_warlord | 95 | 620 | 231 | **3** (≠ 3.8) | 290 | 500 | 55 | 0.266 | FAIL |
| centaur | 96 | 760 | 255 | 0.5 | **295** (≠ 306.2) | 150 | 63 | 0.269 | FAIL |
| magnataur | 97 | 680 | 315 | 3.333 | 305 | 200 | 61 | 0.275 | PASS |
| shredder | 98 | 660 | 363 | 2.167 | 280 | 150 | 50 | 0.28 | PASS |
| bristleback | 99 | 640 | 243 | 3.833 | 295 | 150 | 59 | 0.268 | PASS |
| tusk | 100 | 660 | 291 | 4.833 | 310 | 150 | 54 | 0.273 | PASS |
| skywrath_mage | 101 | 640 | 375 | 0.167 | 325 | 625 | 46 | 0.281 | PASS |
| abaddon | 102 | 620 | 303 | 2.667 | 325 | 150 | 54 | 0.274 | PASS |
| elder_titan | 103 | 720 | 351 | 2.667 | 305 | 150 | 54 | 0.279 | PASS |
| legion_commander | 104 | 700 | 315 | 2 | 325 | 150 | 60 | 0.275 | PASS |
| techies | 105 | 580 | 375 | 4.667 | 310 | 600 | 48 | 0.281 | PASS |
| ember_spirit | 106 | 620 | 315 | 3.5 | 295 | 150 | 53 | 0.275 | PASS |
| earth_spirit | 107 | 660 | 279 | 2.833 | 290 | 150 | **50** (≠ 60) | 0.271 | FAIL |
| abyssal_underlord | 108 | 700 | 291 | 5 | 290 | 200 | 65 | 0.273 | PASS |
| terrorblade | 109 | 560 | 303 | 9.833 | 315 | 150 | 52 | 0.274 | PASS |
| phoenix | 110 | 660 | 267 | 1 | 280 | 500 | 49 | 0.27 | PASS |
| oracle | 111 | 600 | 387 | 3.5 | 295 | 625 | 42 | 0.282 | PASS |
| winter_wyvern | 112 | 640 | 387 | 3.667 | 285 | 450 | 45.5 | 0.282 | PASS |
| arc_warden | 113 | 600 | 363 | 3.667 | 300 | 625 | 55 | 0.28 | PASS |
| monkey_king | 114 | 580 | 315 | 4.833 | 300 | 300 | 54 | 0.275 | PASS |
| dark_willow | 119 | 580 | 339 | 3 | 290 | 475 | 53 | 0.278 | PASS |
| pangolier | 120 | 600 | 267 | 3.833 | 300 | 150 | 52 | 0.27 | PASS |
| grimstroke | 121 | 620 | 375 | 3 | 290 | 600 | 51 | 0.281 | PASS |
| hoodwink | 123 | 520 | 327 | 3.667 | 315 | 575 | 50.5 | 0.276 | PASS |
| void_spirit | 126 | 640 | 363 | 2.667 | 290 | 200 | **50** (≠ 55) | 0.28 | FAIL |
| snapfire | 128 | 620 | 327 | 3.667 | 300 | 400 | 56 | 0.276 | PASS |
| mars | 129 | 660 | 327 | 3 | 310 | 250 | 53 | 0.276 | PASS |
| ringmaster | 131 | 620 | 375 | 2.833 | 310 | 575 | 53 | 0.281 | PASS |
| dawnbreaker | 135 | 700 | 315 | 4.333 | 300 | 150 | **57** (≠ 62) | 0.275 | FAIL |
| marci | 136 | 660 | 303 | 3.667 | 315 | 150 | 59 | 0.274 | PASS |
| primal_beast | 137 | 720 | 267 | 4.5 | 305 | 150 | 68 | 0.27 | PASS |
| muerta | 138 | 580 | 351 | 3.5 | 295 | 575 | 52.5 | 0.279 | PASS |
| kez | 145 | 600 | 315 | 5.5 | 310 | 225 | **52** (≠ 63) | 0.275 | FAIL |
| largo | 155 | 680 | 327 | 4.333 | 290 | 150 | 64 | 0.276 | PASS |

## Mismatches

| Hero | Field | 7.42 Oracle | dota2.c | Delta |
|---|---|---:|---:|---:|
| drow_ranger | Armor | 5.929 | 4 | -1.929 |
| drow_ranger | Base Damage | 65 | 54.5 | -10.500 |
| morphling | Move Speed | 289.95 | 285 | -4.950 |
| morphling | Attack Range | 358.25 | 350 | -8.250 |
| razor | Move Speed | 282.8 | 280 | -2.800 |
| sven | Base Damage | 64 | 62 | -2.000 |
| death_prophet | Move Speed | 296.475 | 295 | -1.475 |
| dragon_knight | Armor | 4.833 | 2.333 | -2.500 |
| jakiro | Base Damage | 30 | 57 | +27.000 |
| ursa | Base Damage | 56 | 44 | -12.000 |
| rubick | Base Damage | 53 | 52 | -1.000 |
| nyx_assassin | Move Speed | 316 | 310 | -6.000 |
| keeper_of_the_light | Move Speed | 318 | 310 | -8.000 |
| troll_warlord | Armor | 3.8 | 3 | -0.800 |
| centaur | Move Speed | 306.2 | 295 | -11.200 |
| earth_spirit | Base Damage | 60 | 50 | -10.000 |
| void_spirit | Base Damage | 55 | 50 | -5.000 |
| dawnbreaker | Base Damage | 62 | 57 | -5.000 |
| kez | Base Damage | 63 | 52 | -11.000 |
