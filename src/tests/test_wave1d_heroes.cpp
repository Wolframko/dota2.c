#include "heroes/hero_crystal_maiden.cuh"
#include "heroes/hero_drow_ranger.cuh"
#include "heroes/hero_juggernaut.cuh"
#include "heroes/hero_zuus.cuh"
#include "heroes/hero_lion.cuh"
#include "heroes/hero_witch_doctor.cuh"
#include <cstdio>
#include <cstring>
#include <cmath>

static int g_pass = 0, g_fail = 0;
#define CHECK(cond, msg) do { \
    if (cond) { ++g_pass; } \
    else { ++g_fail; std::fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); } \
} while (0)

static void reset_state(D2EnvState *env, D2HeroExtState *ext) {
    std::memset(env, 0, sizeof(*env));
    std::memset(ext, 0, sizeof(*ext));
    env->rng_state = 0x1234567u;
    env->heroes[0].alive = 1;
    env->heroes[0].team = 0;
    env->heroes[0].level = 30;
    env->heroes[0].max_hp = 100000.0f;
    env->heroes[0].hp = 100000.0f;
    env->heroes[0].max_mp = 5000.0f;
    env->heroes[0].mp = 5000.0f;
    env->heroes[0].move_speed = 305.0f;
    env->heroes[0].base_dmg = 150.0f;
    env->heroes[0].armor = 0.0f;
    env->heroes[0].magic_resist = 0.25f;
    env->heroes[0].yaw = 0.0f;

    env->heroes[5].alive = 1;
    env->heroes[5].team = 1;
    env->heroes[5].level = 1;
    env->heroes[5].max_hp = 5620.0f;
    env->heroes[5].hp = 5620.0f;
    env->heroes[5].max_mp = 5000.0f;
    env->heroes[5].mp = 5000.0f;
    env->heroes[5].magic_resist = 0.25f;
    env->heroes[5].armor = 0.0f;
    env->heroes[5].move_speed = 270.0f;
    env->heroes[5].base_dmg = 0.0f;
}

static int count_thinkers(const D2HeroExtState *ext, uint16_t effect_id) {
    int n = 0;
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        if (ext->thinkers[i].active && (effect_id == 0u || ext->thinkers[i].effect_id == effect_id)) {
            ++n;
        }
    }
    return n;
}

static int count_waves(const D2HeroExtState *ext) {
    int n = 0;
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i) n += ext->waves[i].active ? 1 : 0;
    return n;
}

static const D2Modifier *find_mod(const D2HeroExtState *ext, int hero, uint16_t mod_id) {
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == mod_id) return m;
    }
    return nullptr;
}

static void test_crystal_maiden() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Crystal Nova rank 4: 260 raw magic * 0.75 = 195.0 */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f; env.heroes[5].y = 0.0f;
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_crystal_maiden_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "CM Q cast succeeded");
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 195.0f) < 1e-3f,
          "CM Q rank 4 vs 25% MR = 195.0 magic damage");
    CHECK(std::fabs(env.heroes[5].slow_pct - 0.50f) < 1e-4f,
          "CM Q applies 50% MS slow");
    CHECK(std::fabs(env.heroes[5].slow_timer - 4.0f) < 1e-3f,
          "CM Q slow lasts 4.0s");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(std::fabs(agg.ms_pct + 0.50f) < 1e-4f, "CM Q aggregate MS -50%");
    CHECK(std::fabs(agg.as + 75.0f) < 1e-3f, "CM Q aggregate AS -75");

    /* W Frostbite rank 4: root + disarm + 25 raw magic per 0.25s tick (100 DPS) */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f; env.heroes[5].y = 0.0f;
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_crystal_maiden_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "CM W cast succeeded");
    agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK((agg.state_mask & D2_STATE_ROOTED) != 0u, "CM W Frostbite applies ROOT");
    CHECK((agg.state_mask & D2_STATE_DISARMED) != 0u, "CM W Frostbite applies DISARM");
    const D2Modifier *fb = find_mod(&ext, 5, D2_MOD_CM_FROSTBITE);
    CHECK(fb != nullptr, "CM W Frostbite modifier present");
    if (fb) {
        CHECK(std::fabs(fb->duration - 3.0f) < 1e-3f, "CM W duration rank 4 = 3.0s");
        CHECK(std::fabs(fb->tick_interval - 0.25f) < 1e-4f, "CM W tick interval = 0.25s");
        CHECK(std::fabs(fb->dot_dmg - 25.0f) < 1e-3f, "CM W tick raw = 25 magic");
        CHECK(fb->dot_dmg_type == D2_DMG_MAGICAL, "CM W damage type magical");
    }
    float out_phys = 0.0f, out_mag = 0.0f, out_pure = 0.0f, out_heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 1.0f, &out_phys, &out_mag, &out_pure, &out_heal);
    CHECK(std::fabs(out_mag - 100.0f) < 1e-3f, "CM W Frostbite 100 raw magic over 1s");
    d2_hc_deal_hero_damage(&env, &ext, 0, 5, out_mag, D2_DMG_MAGICAL, 0);
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 75.0f) < 1e-3f,
          "CM W Frostbite 75.0 post-mitigation magic over 1s");

    /* E Arcane Aura rank 4: (1.0 + 3.0 proximity) * 1.8 = 7.2 mana/sec */
    reset_state(&env, &ext);
    ext.ability_lvl[0][2] = 4;
    env.heroes[0].mp = 0.0f;
    env.heroes[1].alive = 1; env.heroes[1].team = 0;
    env.heroes[1].max_hp = 500.0f; env.heroes[1].hp = 500.0f;
    env.heroes[1].max_mp = 1000.0f; env.heroes[1].mp = 0.0f;
    env.heroes[1].x = 100.0f; env.heroes[1].y = 0.0f;
    ok = d2_hero_crystal_maiden_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "CM E passive slot returns success");
    CHECK(find_mod(&ext, 0, D2_MOD_CM_ARCANE_AURA) != nullptr, "CM E aura modifier present");
    float restored = d2_hero_crystal_maiden_arcane_aura_tick(&env, &ext, 0, 1.0f);
    CHECK(std::fabs(restored - 14.4f) < 1e-2f, "CM E aura restores 7.2 mana to two allies");
    CHECK(std::fabs(env.heroes[0].mp - 7.2f) < 1e-2f, "CM E caster +7.2 mana over 1s");

    /* R Freezing Field rank 3: 250 magic per tick D2Thinker + armor + slow */
    reset_state(&env, &ext);
    env.heroes[5].x = 200.0f; env.heroes[5].y = 0.0f;
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_crystal_maiden_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "CM R cast succeeded");
    CHECK(count_thinkers(&ext, D2_MOD_CM_FF_SLOW) == 1, "CM R spawns Freezing Field D2Thinker");
    const D2Thinker *ff = nullptr;
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        if (ext.thinkers[i].active && ext.thinkers[i].effect_id == D2_MOD_CM_FF_SLOW) ff = &ext.thinkers[i];
    }
    CHECK(ff != nullptr, "CM R thinker located");
    if (ff) {
        CHECK(std::fabs(ff->dmg - 250.0f) < 1e-3f, "CM R rank 3 raw = 250 magic per explosion");
        CHECK(std::fabs(ff->radius - 810.0f) < 1e-3f, "CM R radius = 810");
        CHECK(std::fabs(ff->interval - 0.1f) < 1e-4f, "CM R interval = 0.1s");
        CHECK(std::fabs(ff->duration - 10.0f) < 1e-3f, "CM R duration = 10s");
        CHECK(ff->dmg_type == D2_DMG_MAGICAL, "CM R damage type magical");
        CHECK(std::fabs(d2_hc_mitigate_damage(ff->dmg, ff->dmg_type, 0.0f, 0.25f, 0, 0) - 187.5f) < 1e-3f,
              "CM R explosion vs 25% MR = 187.5");
    }
    agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(std::fabs(agg.armor - 10.0f) < 1e-3f, "CM R applies +10 armor self buff");
    CHECK(std::fabs(env.heroes[5].slow_pct - 0.40f) < 1e-3f, "CM R applies 40% MS slow");
    CHECK(std::fabs(env.heroes[5].slow_timer - 1.0f) < 1e-3f, "CM R slow lasts 1.0s");
}

static void test_drow_ranger() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Frost Arrows rank 4: +30 physical vs armor 0 */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f; env.heroes[5].y = 0.0f;
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_drow_ranger_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Drow Q cast succeeded");
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 30.0f) < 1e-3f,
          "Drow Q rank 4 bonus physical = 30.0");
    CHECK(std::fabs(env.heroes[5].slow_pct - 0.45f) < 1e-3f, "Drow Q slow = 45%");
    CHECK(std::fabs(env.heroes[5].slow_timer - 1.5f) < 1e-3f, "Drow Q slow lasts 1.5s");

    /* W Gust rank 4: cone silence 6s + 450 knockback */
    reset_state(&env, &ext);
    env.heroes[5].x = 300.0f; env.heroes[5].y = 0.0f;
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_drow_ranger_cast(&env, &ext, nullptr, 0, 1, 300.0f, 0.0f, 5);
    CHECK(ok == 1, "Drow W Gust cast succeeded");
    CHECK(std::fabs(env.heroes[5].silence_timer - 6.0f) < 1e-3f, "Drow W silence = 6.0s");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK((agg.state_mask & D2_STATE_SILENCED) != 0u, "Drow W applies SILENCED state");
    CHECK(std::fabs(env.heroes[5].x - 750.0f) < 1e-2f, "Drow W knocks back 450u");

    /* E Multishot rank 4: 3 waves * 140% * 200 base = 840 physical */
    reset_state(&env, &ext);
    env.heroes[0].base_dmg = 200.0f;
    env.heroes[5].x = 300.0f; env.heroes[5].y = 0.0f;
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_drow_ranger_cast(&env, &ext, nullptr, 0, 2, 300.0f, 0.0f, 5);
    CHECK(ok == 1, "Drow E Multishot cast succeeded");
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 840.0f) < 1e-2f,
          "Drow E rank 4 = 3 waves * 280 = 840 physical");
    agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK((agg.state_mask & D2_STATE_DISARMED) != 0u, "Drow E self-disarms for volley");
    CHECK(std::fabs(env.heroes[0].slow_pct - 0.35f) < 1e-3f, "Drow E 35% self slow");

    /* R Marksmanship rank 3: +80 AGI stats + 40% PRD 90 bonus-damage proc */
    reset_state(&env, &ext);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_drow_ranger_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Drow R passive cast succeeded");
    agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(std::fabs(agg.dmg - 80.0f) < 1e-3f, "Drow R grants +80 damage from AGI");
    CHECK(std::fabs(agg.armor - (80.0f / 6.0f)) < 1e-3f, "Drow R grants AGI armor");
    int procs = 0;
    int bad_bonus = 0;
    for (int i = 0; i < 10000; ++i) {
        float bonus = -1.0f;
        int p = d2_hero_drow_ranger_marksmanship_proc(&env, &ext, 0, 3, &bonus);
        if (p) {
            ++procs;
            if (std::fabs(bonus - 90.0f) > 1e-3f) ++bad_bonus;
        } else if (std::fabs(bonus) > 1e-3f) {
            ++bad_bonus;
        }
    }
    CHECK(procs > 3500 && procs < 4500, "Drow R PRD 40% proc frequency near 4000/10000");
    CHECK(bad_bonus == 0, "Drow R proc bonus damage exactly 90");
}

static void test_juggernaut() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Blade Fury rank 4: BKB immunity + disarm + D2Thinker DoT 175/0.2s, 260u */
    reset_state(&env, &ext);
    env.heroes[5].x = 200.0f; env.heroes[5].y = 0.0f;
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_juggernaut_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Jugg Q Blade Fury cast succeeded");
    CHECK(env.heroes[0].bkb_timer > 4.99f && env.heroes[0].bkb_timer < 5.01f,
          "Jugg Q grants 5s BKB debuff immunity timer");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK((agg.state_mask & D2_STATE_BKB) != 0u, "Jugg Q applies BKB state");
    CHECK((agg.state_mask & D2_STATE_DISARMED) != 0u, "Jugg Q disarms self");
    D2Modifier enemy_stun{};
    enemy_stun.mod_id = 9999u;
    enemy_stun.caster_slot = 5;
    enemy_stun.flags = D2_MOD_FLAG_DEBUFF;
    enemy_stun.duration = 2.0f;
    enemy_stun.state_mask = D2_STATE_STUNNED;
    int blocked = d2_hc_apply_mod(&env, &ext, 0, &enemy_stun);
    CHECK(blocked == 0, "Jugg Q BKB blocks non-piercing enemy stun");
    CHECK(env.heroes[0].stun_timer == 0.0f, "Jugg Q prevented stun_timer");
    CHECK(count_thinkers(&ext, D2_MOD_JUGG_BLADE_FURY) == 1,
          "Jugg Q spawns Blade Fury D2Thinker");
    const D2Thinker *bf = nullptr;
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        if (ext.thinkers[i].active && ext.thinkers[i].effect_id == D2_MOD_JUGG_BLADE_FURY) bf = &ext.thinkers[i];
    }
    CHECK(bf != nullptr, "Jugg Q thinker located");
    if (bf) {
        CHECK(std::fabs(bf->dmg - 175.0f) < 1e-3f, "Jugg Q rank 4 = 175 magic per tick");
        CHECK(std::fabs(bf->interval - 0.2f) < 1e-4f, "Jugg Q tick interval = 0.2s");
        CHECK(std::fabs(bf->radius - 260.0f) < 1e-3f, "Jugg Q radius = 260");
        CHECK(std::fabs(bf->duration - 5.0f) < 1e-3f, "Jugg Q duration = 5s");
        CHECK(bf->dmg_type == D2_DMG_MAGICAL, "Jugg Q damage type magical");
        CHECK(std::fabs(d2_hc_mitigate_damage(bf->dmg, bf->dmg_type, 0.0f, 0.25f, 0, 0) - 131.25f) < 1e-3f,
              "Jugg Q tick vs 25% MR = 131.25");
    }

    /* W Healing Ward rank 4: 5% max HP/sec HoT + D2Thinker 400u */
    reset_state(&env, &ext);
    env.heroes[0].max_hp = 2040.0f; env.heroes[0].hp = 1020.0f;
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_juggernaut_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Jugg W Healing Ward cast succeeded");
    CHECK(count_thinkers(&ext, D2_MOD_JUGG_HEALING_WARD) == 1,
          "Jugg W spawns Healing Ward D2Thinker");
    const D2Thinker *hw = nullptr;
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        if (ext.thinkers[i].active && ext.thinkers[i].effect_id == D2_MOD_JUGG_HEALING_WARD) hw = &ext.thinkers[i];
    }
    CHECK(hw != nullptr, "Jugg W thinker located");
    if (hw) {
        CHECK(std::fabs(hw->radius - 400.0f) < 1e-3f, "Jugg W aura radius = 400");
        CHECK(std::fabs(hw->dmg + 102.0f) < 1e-2f, "Jugg W rank 4 heal = -102 HP/s (5% of 2040)");
        CHECK(std::fabs(hw->interval - 1.0f) < 1e-4f, "Jugg W heal interval = 1.0s");
    }
    const D2Modifier *hot = find_mod(&ext, 0, D2_MOD_JUGG_WARD_HOT);
    CHECK(hot != nullptr, "Jugg W applies HoT modifier");
    if (hot) {
        CHECK(std::fabs(hot->dot_dmg + 102.0f) < 1e-2f, "Jugg W HoT = -102 raw HP per tick");
    }
    float out_phys = 0.0f, out_mag = 0.0f, out_pure = 0.0f, out_heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[0], 1.0f, &out_phys, &out_mag, &out_pure, &out_heal);
    CHECK(std::fabs(out_heal - 102.0f) < 1e-2f, "Jugg W HoT emits 102 heal after 1s");
    float healed = d2_hc_heal(&env, 0, out_heal);
    CHECK(std::fabs(healed - 102.0f) < 1e-2f, "Jugg W heals target for 102 HP");

    /* E Blade Dance rank 4: 35% PRD crit, 200% total damage */
    reset_state(&env, &ext);
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_juggernaut_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Jugg E passive slot succeeded");
    int crits = 0;
    int bad_mult = 0;
    for (int i = 0; i < 10000; ++i) {
        float out = 0.0f;
        int c = d2_hero_juggernaut_blade_dance_roll(&env, &ext, 0, 4, 150.0f, &out);
        if (c) {
            ++crits;
            if (std::fabs(out - 300.0f) > 1e-3f) ++bad_mult;
        } else if (std::fabs(out - 150.0f) > 1e-3f) {
            ++bad_mult;
        }
    }
    CHECK(crits > 3100 && crits < 3900, "Jugg E PRD 35% crit frequency near 3500/10000");
    CHECK(bad_mult == 0, "Jugg E rank 4 crit multiplier = 200%");

    /* R Omnislash rank 3: 10 physical slashes of (150+35) = 185 => 1850 total */
    reset_state(&env, &ext);
    env.heroes[5].x = 300.0f; env.heroes[5].y = 0.0f;
    env.heroes[0].base_dmg = 150.0f;
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_juggernaut_cast(&env, &ext, nullptr, 0, 3, 300.0f, 0.0f, 5);
    CHECK(ok == 1, "Jugg R Omnislash cast succeeded");
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 1850.0f) < 1e-2f,
          "Jugg R rank 3 = 10 * 185 = 1850 physical");
    agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK((agg.state_mask & D2_STATE_INVULN) != 0u, "Jugg R applies INVULN state");
    CHECK((agg.state_mask & D2_STATE_ROOTED) != 0u, "Jugg R applies ROOTED state");
    CHECK((agg.state_mask & D2_STATE_DISARMED) != 0u, "Jugg R applies DISARMED state");
    float invuln_hit = d2_hc_deal_hero_damage(&env, &ext, 5, 0, 500.0f, D2_DMG_MAGICAL, 0);
    CHECK(invuln_hit == 0.0f, "Jugg R INVULN blocks incoming damage");
}

static void test_zuus() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Arc Lightning rank 4: 180 raw magic -> 135 on 25% MR; chains to nearby enemy */
    reset_state(&env, &ext);
    env.heroes[5].x = 300.0f; env.heroes[5].y = 0.0f;
    env.heroes[6].alive = 1; env.heroes[6].team = 1;
    env.heroes[6].max_hp = 5620.0f; env.heroes[6].hp = 5620.0f;
    env.heroes[6].magic_resist = 0.25f; env.heroes[6].armor = 0.0f;
    env.heroes[6].x = 400.0f; env.heroes[6].y = 0.0f;
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_zuus_cast(&env, &ext, nullptr, 0, 0, 300.0f, 0.0f, 5);
    CHECK(ok == 1, "Zeus Q Arc Lightning cast succeeded");
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 135.0f) < 1e-3f,
          "Zeus Q rank 4 primary = 135.0 magic");
    CHECK(std::fabs((5620.0f - env.heroes[6].hp) - 135.0f) < 1e-3f,
          "Zeus Q chains to second enemy = 135.0 magic");

    /* W Lightning Bolt rank 4: 380 raw -> 285 on 25% MR + 0.35s stun + truesight */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f; env.heroes[5].y = 0.0f;
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_zuus_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Zeus W Lightning Bolt cast succeeded");
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 285.0f) < 1e-3f,
          "Zeus W rank 4 = 285.0 magic vs 25% MR");
    CHECK(std::fabs(env.heroes[5].stun_timer - 0.35f) < 1e-3f,
          "Zeus W mini-stun = 0.35s");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK((agg.state_mask & D2_STATE_STUNNED) != 0u, "Zeus W applies STUNNED state");
    const D2Modifier *ts = find_mod(&ext, 5, D2_MOD_ZEUS_TRUESIGHT);
    CHECK(ts != nullptr && std::fabs(ts->duration - 5.0f) < 1e-3f,
          "Zeus W applies 5s truesight modifier");

    /* E Heavenly Jump rank 4: 600u leap, 100 raw -> 75 magic, 80% slow + -100 AS */
    reset_state(&env, &ext);
    env.heroes[5].x = 200.0f; env.heroes[5].y = 0.0f;
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_zuus_cast(&env, &ext, nullptr, 0, 2, 600.0f, 0.0f, 5);
    CHECK(ok == 1, "Zeus E Heavenly Jump cast succeeded");
    CHECK(std::fabs(env.heroes[0].x - 600.0f) < 1e-2f, "Zeus E leaps 600u to target point");
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 75.0f) < 1e-3f,
          "Zeus E rank 4 = 75.0 magic vs 25% MR");
    CHECK(std::fabs(env.heroes[5].slow_pct - 0.80f) < 1e-3f, "Zeus E applies 80% MS slow");
    CHECK(std::fabs(env.heroes[5].slow_timer - 1.4f) < 1e-3f, "Zeus E slow lasts 1.4s");
    agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(std::fabs(agg.as + 100.0f) < 1e-3f, "Zeus E applies -100 AS slow");

    /* R Thundergod's Wrath rank 3: global 575 raw -> 431.25 to all 3 enemy heroes */
    reset_state(&env, &ext);
    env.heroes[1].alive = 1; env.heroes[1].team = 0; /* allied hero must be spared */
    env.heroes[1].max_hp = 2000.0f; env.heroes[1].hp = 1000.0f;
    env.heroes[1].x = 100.0f;
    const int enemies[3] = { 5, 6, 7 };
    const float ex[3] = { 500.0f, 6000.0f, -7000.0f };
    const float ey[3] = { 0.0f, -6000.0f, 5000.0f };
    for (int k = 0; k < 3; ++k) {
        int e = enemies[k];
        env.heroes[e].alive = 1; env.heroes[e].team = 1;
        env.heroes[e].max_hp = 5620.0f; env.heroes[e].hp = 5620.0f;
        env.heroes[e].magic_resist = 0.25f; env.heroes[e].armor = 0.0f;
        env.heroes[e].x = ex[k]; env.heroes[e].y = ey[k];
    }
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_zuus_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Zeus R Thundergod's Wrath cast succeeded");
    for (int k = 0; k < 3; ++k) {
        int e = enemies[k];
        CHECK(std::fabs((5620.0f - env.heroes[e].hp) - 431.25f) < 1e-2f,
              "Zeus R rank 3 hits every enemy hero globally for 431.25");
    }
    CHECK(std::fabs(env.heroes[1].hp - 1000.0f) < 1e-3f, "Zeus R spares allied hero");
}

static void test_lion() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Earth Spike rank 4: D2LinearWave 300 raw -> 225 on 25% MR + 2.2s stun */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f; env.heroes[5].y = 0.0f;
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_lion_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Lion Q Earth Spike cast succeeded");
    CHECK(count_waves(&ext) == 1, "Lion Q spawns one D2LinearWave");
    const D2LinearWave *w = nullptr;
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i) {
        if (ext.waves[i].active) w = &ext.waves[i];
    }
    CHECK(w != nullptr, "Lion Q wave located");
    if (w) {
        CHECK(std::fabs(w->dmg - 300.0f) < 1e-3f, "Lion Q rank 4 raw = 300 magic");
        CHECK(std::fabs(w->vx - 2800.0f) < 1e-2f && std::fabs(w->vy) < 1e-3f,
              "Lion Q wave velocity = 2800 u/s along aim");
        CHECK(w->dmg_type == D2_DMG_MAGICAL, "Lion Q damage type magical");
        CHECK(w->apply_state_mask == D2_STATE_STUNNED, "Lion Q applies STUNNED state on hit");
        CHECK(std::fabs(w->apply_mod_dur - 2.2f) < 1e-3f, "Lion Q stun duration rank 4 = 2.2s");
        CHECK(std::fabs(d2_hc_mitigate_damage(w->dmg, w->dmg_type, 0.0f, 0.25f, 0, 0) - 225.0f) < 1e-3f,
              "Lion Q hit vs 25% MR = 225.0");
        d2_hc_deal_hero_damage(&env, &ext, 0, 5, w->dmg, w->dmg_type, w->pierces_bkb);
    }
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 225.0f) < 1e-3f,
          "Lion Q applied wave damage = 225.0");

    /* W Hex rank 4 + R Finger of Death rank 3 combined */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f; env.heroes[5].y = 0.0f;
    env.heroes[5].move_speed = 270.0f;
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_lion_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Lion W Hex cast succeeded");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK((agg.state_mask & D2_STATE_HEXED) != 0u, "Lion W applies HEXED state");
    CHECK((agg.state_mask & D2_STATE_SILENCED) != 0u, "Lion W applies SILENCED state");
    CHECK((agg.state_mask & D2_STATE_DISARMED) != 0u, "Lion W applies DISARMED state");
    CHECK((agg.state_mask & D2_STATE_MUTED) != 0u, "Lion W applies MUTED state");
    CHECK(std::fabs(env.heroes[5].stun_timer - 3.2f) < 1e-3f, "Lion W hex timer = 3.2s");
    CHECK(std::fabs(env.heroes[5].silence_timer - 3.2f) < 1e-3f, "Lion W silence timer = 3.2s");
    CHECK(std::fabs((env.heroes[5].move_speed + agg.ms_flat) - 120.0f) < 1e-3f,
          "Lion W sets target MS to 120");
    CHECK(std::fabs(env.heroes[5].slow_pct - (1.0f - 120.0f / 270.0f)) < 1e-3f,
          "Lion W slow_pct reflects 120 MS");

    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_lion_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Lion R Finger of Death cast succeeded");
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 600.0f) < 1e-3f,
          "Lion R rank 3 = 800 raw -> 600.0 magic vs 25% MR");
    agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK((agg.state_mask & D2_STATE_HEXED) != 0u, "Lion Hex persists after Finger of Death");

    /* E Mana Drain rank 4: 120 mana/s in 0.1s ticks + 30% slow */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f; env.heroes[5].y = 0.0f;
    env.heroes[0].mp = 0.0f;
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_lion_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Lion E Mana Drain cast succeeded");
    CHECK(std::fabs((5000.0f - env.heroes[5].mp) - 12.0f) < 1e-2f,
          "Lion E drains 12 mana on initial 0.1s tick");
    CHECK(std::fabs(env.heroes[0].mp - 12.0f) < 1e-2f,
          "Lion E transfers 12 mana to caster");
    float drained = d2_hero_lion_mana_drain_tick(&env, &ext, 0, 5, 1.0f);
    CHECK(std::fabs(drained - 120.0f) < 1e-2f, "Lion E drains 120 mana over 1s");
    CHECK(std::fabs(env.heroes[0].mp - 132.0f) < 1e-2f, "Lion E caster gains 120 mana over 1s");
    CHECK(std::fabs(env.heroes[5].slow_pct - 0.30f) < 1e-3f, "Lion E applies 30% MS slow");
    CHECK(std::fabs(env.heroes[5].slow_timer - 5.0f) < 1e-3f, "Lion E slow lasts 5.0s");
}

static void test_witch_doctor() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Paralyzing Cask rank 4: 100 raw -> 75 on 25% MR + 0.8s stun */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f; env.heroes[5].y = 0.0f;
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_witch_doctor_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "WD Q Paralyzing Cask cast succeeded");
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 75.0f) < 1e-3f,
          "WD Q rank 4 = 75.0 magic vs 25% MR");
    CHECK(std::fabs(env.heroes[5].stun_timer - 0.8f) < 1e-3f, "WD Q stun duration = 0.8s");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK((agg.state_mask & D2_STATE_STUNNED) != 0u, "WD Q applies STUNNED state");

    /* Q bounce test: second enemy within 575 takes +20 bonus = 120 raw -> 90 */
    reset_state(&env, &ext);
    env.heroes[5].x = 300.0f; env.heroes[5].y = 0.0f;
    env.heroes[6].alive = 1; env.heroes[6].team = 1;
    env.heroes[6].max_hp = 5620.0f; env.heroes[6].hp = 5620.0f;
    env.heroes[6].magic_resist = 0.25f; env.heroes[6].armor = 0.0f;
    env.heroes[6].x = 450.0f; env.heroes[6].y = 0.0f;
    ext.ability_lvl[0][0] = 4;
    ok = d2_hero_witch_doctor_cast(&env, &ext, nullptr, 0, 0, 300.0f, 0.0f, 5);
    CHECK(ok == 1, "WD Q bounce cast succeeded");
    CHECK(std::fabs((5620.0f - env.heroes[6].hp) - 90.0f) < 1e-3f,
          "WD Q second bounce = (100+20) * 0.75 = 90.0");

    /* W Voodoo Restoration rank 4: toggle 50 HP/s (16.5 per 0.33s tick) 650u aura */
    reset_state(&env, &ext);
    env.heroes[0].max_hp = 2000.0f; env.heroes[0].hp = 1000.0f; env.heroes[0].mp = 200.0f;
    env.heroes[1].alive = 1; env.heroes[1].team = 0;
    env.heroes[1].max_hp = 1000.0f; env.heroes[1].hp = 500.0f;
    env.heroes[1].x = 100.0f; env.heroes[1].y = 0.0f;
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_witch_doctor_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "WD W Voodoo Restoration toggle on");
    CHECK(find_mod(&ext, 0, D2_MOD_WD_VOODOO_RESTORE) != nullptr, "WD W toggle marker active");
    const D2Modifier *heal_c = find_mod(&ext, 0, D2_MOD_WD_VOODOO_HEAL);
    const D2Modifier *heal_a = find_mod(&ext, 1, D2_MOD_WD_VOODOO_HEAL);
    CHECK(heal_c != nullptr && heal_a != nullptr, "WD W heal aura applied to allies in 650u");
    if (heal_c) {
        CHECK(std::fabs(heal_c->tick_interval - 0.33f) < 1e-4f, "WD W tick interval = 0.33s");
        CHECK(std::fabs(heal_c->dot_dmg + 16.5f) < 1e-2f, "WD W rank 4 heal = -16.5 per 0.33s tick");
    }
    float out_phys = 0.0f, out_mag = 0.0f, out_pure = 0.0f, out_heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[0], 0.33f, &out_phys, &out_mag, &out_pure, &out_heal);
    CHECK(std::fabs(out_heal - 16.5f) < 1e-2f, "WD W tick emits 16.5 heal");
    ok = d2_hero_witch_doctor_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "WD W toggles off");
    CHECK(find_mod(&ext, 0, D2_MOD_WD_VOODOO_RESTORE) == nullptr, "WD W toggle marker removed");
    CHECK(find_mod(&ext, 0, D2_MOD_WD_VOODOO_HEAL) == nullptr, "WD W heal aura removed on toggle off");

    /* E Maledict rank 4: 40 raw magic every 4s for 12s + burst per 100 HP lost */
    reset_state(&env, &ext);
    env.heroes[5].x = 300.0f; env.heroes[5].y = 0.0f;
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_witch_doctor_cast(&env, &ext, nullptr, 0, 2, 300.0f, 0.0f, 5);
    CHECK(ok == 1, "WD E Maledict cast succeeded");
    const D2Modifier *mal = find_mod(&ext, 5, D2_MOD_WD_MALEDICT);
    CHECK(mal != nullptr, "WD E Maledict modifier applied");
    if (mal) {
        CHECK(std::fabs(mal->duration - 12.0f) < 1e-3f, "WD E duration = 12s");
        CHECK(std::fabs(mal->tick_interval - 4.0f) < 1e-4f, "WD E tick interval = 4s (3 ticks)");
        CHECK(std::fabs(mal->dot_dmg - 40.0f) < 1e-3f, "WD E rank 4 tick = 40 magic");
        CHECK(mal->dot_dmg_type == D2_DMG_MAGICAL, "WD E damage type magical");
    }
    d2_mod_tick_bank(&ext.mods[5], 4.0f, &out_phys, &out_mag, &out_pure, &out_heal);
    CHECK(std::fabs(out_mag - 40.0f) < 1e-3f, "WD E emits 40 raw magic on 4s tick");
    d2_hc_deal_hero_damage(&env, &ext, 0, 5, out_mag, D2_DMG_MAGICAL, 0);
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 30.0f) < 1e-3f,
          "WD E tick = 30.0 magic vs 25% MR");
    CHECK(std::fabs(d2_hero_witch_doctor_maledict_burst_damage(4, 350.0f) - 120.0f) < 1e-3f,
          "WD E burst for 350 HP lost = 3 * 40 = 120 raw");
    float burst_dealt = d2_hero_witch_doctor_maledict_burst(&env, &ext, 0, 5, 4, 350.0f);
    CHECK(std::fabs(burst_dealt - 90.0f) < 1e-3f,
          "WD E burst 120 raw -> 90.0 magic vs 25% MR");

    /* R Death Ward rank 3: 120 physical piercing per hit D2Thinker, 650 range, 8s */
    reset_state(&env, &ext);
    env.heroes[5].x = 450.0f; env.heroes[5].y = 0.0f;
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_witch_doctor_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "WD R Death Ward cast succeeded");
    CHECK(count_thinkers(&ext, D2_MOD_WD_DEATH_WARD) == 1,
          "WD R spawns Death Ward D2Thinker");
    const D2Thinker *dw = nullptr;
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        if (ext.thinkers[i].active && ext.thinkers[i].effect_id == D2_MOD_WD_DEATH_WARD) dw = &ext.thinkers[i];
    }
    CHECK(dw != nullptr, "WD R thinker located");
    if (dw) {
        CHECK(std::fabs(dw->dmg - 120.0f) < 1e-3f, "WD R rank 3 = 120 physical per hit");
        CHECK(dw->dmg_type == D2_DMG_PHYSICAL, "WD R damage type physical");
        CHECK(dw->pierces_bkb == 1, "WD R pierces debuff immunity");
        CHECK(std::fabs(dw->radius - 650.0f) < 1e-3f, "WD R rank 3 attack range = 650");
        CHECK(std::fabs(dw->duration - 8.0f) < 1e-3f, "WD R channel duration = 8s");
        CHECK(std::fabs(dw->interval - 0.2333333f) < 1e-4f, "WD R hit interval = 0.233s");
        CHECK(std::fabs(d2_hc_mitigate_damage(dw->dmg, dw->dmg_type, 0.0f, 0.25f, 0, 1) - 120.0f) < 1e-3f,
              "WD R hit on armor 0 dummy = 120 physical");
    }
}

int main() {
    test_crystal_maiden();
    test_drow_ranger();
    test_juggernaut();
    test_zuus();
    test_lion();
    test_witch_doctor();
    std::printf("[test_wave1d_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
