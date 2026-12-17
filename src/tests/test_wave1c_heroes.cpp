#include "heroes/hero_lina.cuh"
#include "heroes/hero_axe.cuh"
#include "heroes/hero_sven.cuh"
#include "heroes/hero_antimage.cuh"
#include "heroes/hero_earthshaker.cuh"
#include <cstdio>
#include <cstring>
#include <cmath>

static int g_pass = 0, g_fail = 0;
#define CHECK(cond, msg) do { \
    if (cond) { ++g_pass; } \
    else { ++g_fail; std::fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); } \
} while (0)

static void reset_all(D2EnvState *env, D2HeroExtState *ext) {
    std::memset(env, 0, sizeof(*env));
    std::memset(ext, 0, sizeof(*ext));
    for (int i = 0; i < D2_MAX_HEROES; ++i) env->lineup[i] = 0;
}

static void hero_setup(D2Hero *h, int team, float x, float y, float yaw) {
    h->alive = 1;
    h->team = (uint8_t)team;
    h->x = x;
    h->y = y;
    h->z = 0.0f;
    h->yaw = yaw;
    h->hp = 5620.0f;
    h->max_hp = 5620.0f;
    h->mp = 5000.0f;
    h->max_mp = 5000.0f;
    h->magic_resist = 0.25f;
    h->armor = 0.0f;
    h->level = 30;
    h->base_dmg = 177.0f;
}

static void dummy_setup(D2Hero *h, int slot, int team, float x, float y) {
    hero_setup(h, team, x, y, 0.0f);
    h->hero_id = (slot == 0) ? 1 : 18;
    h->hp = 5620.0f;
    h->max_hp = 5620.0f;
    h->mp = 5000.0f;
    h->max_mp = 5000.0f;
    h->magic_resist = 0.25f;
    h->armor = 0.0f;
}

static void test_lina() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Dragon Slave rank 4: 245 raw magical -> 183.75 vs 25% MR (live 183.75). */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 25;
    ext.ability_lvl[0][0] = 4;
    ext.ability_lvl[0][1] = 4;
    ext.ability_lvl[0][2] = 4;
    ext.ability_lvl[0][3] = 3;
    dummy_setup(&env.heroes[5], 5, 1, 500.0f, 0.0f);
    int ok = d2_hero_lina_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Lina Q Dragon Slave cast returns 1");
    int wave_i = -1;
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i) {
        if (ext.waves[i].active) { wave_i = i; break; }
    }
    CHECK(wave_i >= 0, "Lina Q spawns a D2LinearWave");
    if (wave_i >= 0) {
        const D2LinearWave *w = &ext.waves[wave_i];
        CHECK(std::fabs(w->dmg - 245.0f) < 1e-3f, "Lina Q rank 4 wave damage = 245");
        CHECK(std::fabs(w->max_dist - 1075.0f) < 1e-3f, "Lina Q wave distance = 1075");
        CHECK(std::fabs(std::sqrt(w->vx * w->vx + w->vy * w->vy) - 1200.0f) < 1e-2f,
              "Lina Q wave speed = 1200 u/s");
        CHECK(std::fabs(w->start_radius * 2.0f - 275.0f) < 1e-3f &&
              std::fabs(w->end_radius * 2.0f - 200.0f) < 1e-3f,
              "Lina Q wave width 275 -> 200");
        CHECK(w->dmg_type == D2_DMG_MAGICAL && w->team == 0 &&
              w->caster_slot == 0, "Lina Q wave metadata");
    }
    float dmg_q = d2_hc_deal_hero_damage(&env, &ext, 0, 5, 245.0f,
                                         D2_DMG_MAGICAL, 0);
    CHECK(std::fabs(dmg_q - 183.75f) < 1e-3f,
          "Lina Q rank 4 vs 25% MR = 183.75 (live 183.75)");
    CHECK(d2_hero_lina_fiery_soul_stacks(&ext, 0) == 1,
          "Lina Q grants 1 Fiery Soul stack");
    D2ModAggStats ag = d2_mod_aggregate(&ext.mods[0]);
    CHECK(std::fabs(ag.as - 28.0f) < 1e-3f && std::fabs(ag.ms_pct - 0.025f) < 1e-5f,
          "Fiery Soul 1 stack = +28 AS, +2.5% MS");

    /* W Light Strike Array rank 4: 215 raw magical -> 161.25, 0.5s delay, 2.4s stun. */
    ok = d2_hero_lina_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Lina W Light Strike Array cast returns 1");
    int th_i = -1;
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        if (ext.thinkers[i].active) { th_i = i; break; }
    }
    CHECK(th_i >= 0, "Lina W spawns a D2Thinker");
    if (th_i >= 0) {
        const D2Thinker *t = &ext.thinkers[th_i];
        CHECK(std::fabs(t->dmg - 215.0f) < 1e-3f, "Lina W rank 4 damage = 215");
        CHECK(std::fabs(t->radius - 250.0f) < 1e-3f, "Lina W radius = 250");
        CHECK(std::fabs(t->delay - 0.5f) < 1e-3f, "Lina W delay = 0.5s");
        CHECK(std::fabs(t->apply_mod_dur - 2.4f) < 1e-3f,
              "Lina W rank 4 stun = 2.4s");
        CHECK(t->apply_state_mask == D2_STATE_STUNNED &&
              t->dmg_type == D2_DMG_MAGICAL, "Lina W stun + magical");
        /* Simulate thinker detonation stun modifier. */
        D2Modifier stun{};
        stun.mod_id = (uint16_t)t->apply_mod_id;
        stun.caster_slot = t->caster_slot;
        stun.flags = t->apply_mod_flags;
        stun.duration = t->apply_mod_dur;
        stun.state_mask = t->apply_state_mask;
        d2_hc_apply_mod(&env, &ext, 5, &stun);
        CHECK(std::fabs(env.heroes[5].stun_timer - 2.4f) < 1e-3f,
              "Lina W applies 2.4s stun");
    }
    float dmg_w = d2_hc_deal_hero_damage(&env, &ext, 0, 5, 215.0f,
                                         D2_DMG_MAGICAL, 0);
    CHECK(std::fabs(dmg_w - 161.25f) < 1e-3f,
          "Lina W rank 4 vs 25% MR = 161.25 (live 161.25)");
    CHECK(d2_hero_lina_fiery_soul_stacks(&ext, 0) == 2,
          "Lina W adds second Fiery Soul stack");

    /* Fiery Soul caps at 7 stacks (+196 AS, +17.5% MS) and refreshes 16s. */
    for (int i = 0; i < 6; ++i) {
        d2_hero_lina_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    }
    CHECK(d2_hero_lina_fiery_soul_stacks(&ext, 0) == 7,
          "Fiery Soul caps at 7 stacks");
    ag = d2_mod_aggregate(&ext.mods[0]);
    CHECK(std::fabs(ag.as - 196.0f) < 1e-3f, "Fiery Soul 7 stacks = +196 AS");
    CHECK(std::fabs(ag.ms_pct - 0.175f) < 1e-4f,
          "Fiery Soul 7 stacks = +17.5% MS");
    bool fs_found = false;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext.mods[0].mods[i];
        if (m->active && m->mod_id == D2_MOD_LINA_FIERY_SOUL) {
            fs_found = true;
            CHECK(std::fabs(m->duration - 16.0f) < 1e-3f &&
                  std::fabs(m->remaining - 16.0f) < 1e-3f,
                  "Fiery Soul duration = 16s");
        }
    }
    CHECK(fs_found, "Fiery Soul modifier exists");

    /* R Laguna Blade all ranks vs 25% MR: 360/525/690 -> 270/393.75/517.5. */
    static const float lag_raw[3] = { 360.0f, 525.0f, 690.0f };
    for (int rank = 1; rank <= 3; ++rank) {
        reset_all(&env, &ext);
        dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
        env.heroes[0].hero_id = 25;
        ext.ability_lvl[0][2] = 4;
        ext.ability_lvl[0][3] = rank;
        dummy_setup(&env.heroes[5], 5, 1, 500.0f, 0.0f);
        env.heroes[5].max_hp = 5620.0f;
        env.heroes[5].hp = 5620.0f;
        float hp0 = env.heroes[5].hp;
        int r = d2_hero_lina_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, 5);
        float dealt = hp0 - env.heroes[5].hp;
        CHECK(r == 1, "Lina R cast returns 1");
        CHECK(std::fabs(dealt - lag_raw[rank - 1] * 0.75f) < 1e-2f,
              "Lina R rank damage matches Patch 7.42 live");
        if (rank == 3) {
            CHECK(std::fabs(dealt - 517.5f) < 1e-2f,
                  "Lina R rank 3 vs 25% MR = 517.5 (live 517.5)");
        }
        CHECK(d2_hero_lina_fiery_soul_stacks(&ext, 0) == 1,
              "Lina R hits grant Fiery Soul stack");
    }
}

static void test_axe() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Berserker's Call rank 4: 315u BKB-piercing stun + self +15 armor / 3s. */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 2;
    ext.ability_lvl[0][0] = 4;
    ext.ability_lvl[0][1] = 4;
    ext.ability_lvl[0][2] = 4;
    ext.ability_lvl[0][3] = 3;
    dummy_setup(&env.heroes[5], 5, 1, 200.0f, 0.0f);
    env.heroes[5].bkb_timer = 5.0f;
    dummy_setup(&env.heroes[6], 6, 1, 400.0f, 0.0f);
    int ok = d2_hero_axe_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Axe Q Berserker's Call returns 1");
    CHECK(std::fabs(env.heroes[5].stun_timer - 3.0f) < 1e-3f,
          "Axe Q rank 4 taunts/stuns BKB target for 3s");
    CHECK(std::fabs(env.heroes[6].stun_timer) < 1e-6f,
          "Axe Q does not hit enemy outside 315u");
    D2ModAggStats ag = d2_mod_aggregate(&ext.mods[0]);
    CHECK(std::fabs(ag.armor - 15.0f) < 1e-3f,
          "Axe Q rank 4 self armor buff = +15 (live 12.58->27.58)");
    D2Modifier *call_armor = nullptr;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        if (ext.mods[0].mods[i].active &&
            ext.mods[0].mods[i].mod_id == D2_MOD_AXE_CALL_ARMOR) {
            call_armor = &ext.mods[0].mods[i];
        }
    }
    CHECK(call_armor != nullptr && std::fabs(call_armor->duration - 3.0f) < 1e-3f,
          "Axe Q self armor buff duration = 3s");

    /* W Battle Hunger rank 4: 12 pure per 0.5s, 12s, 25% slow (live 12/tick). */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 2;
    ext.ability_lvl[0][1] = 4;
    dummy_setup(&env.heroes[5], 5, 1, 500.0f, 0.0f);
    env.heroes[5].armor = 50.0f;
    float hp0 = env.heroes[5].hp;
    ok = d2_hero_axe_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Axe W Battle Hunger returns 1");
    CHECK(std::fabs((hp0 - env.heroes[5].hp) - 12.0f) < 1e-3f,
          "Axe W initial pure tick = 12 (armor ignored)");
    CHECK(std::fabs(env.heroes[5].slow_timer - 12.0f) < 1e-3f &&
          std::fabs(env.heroes[5].slow_pct - 0.25f) < 1e-4f,
          "Axe W rank 4 applies 12s 25% slow");
    float phys = 0.0f, mag = 0.0f, pure = 0.0f, heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 0.5f, &phys, &mag, &pure, &heal);
    CHECK(std::fabs(pure - 12.0f) < 1e-3f && std::fabs(phys) < 1e-6f,
          "Axe W DoT ticks 12 pure every 0.5s");
    pure = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 0.5f, &phys, &mag, &pure, &heal);
    CHECK(std::fabs(pure - 12.0f) < 1e-3f, "Axe W second DoT tick = 12 pure");

    /* E Counter Helix rank 4: 160 pure AoE in 275u, BKB-piercing. */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 2;
    ext.ability_lvl[0][2] = 4;
    dummy_setup(&env.heroes[5], 5, 1, 250.0f, 0.0f);
    env.heroes[5].armor = 30.0f;
    env.heroes[5].bkb_timer = 5.0f;
    dummy_setup(&env.heroes[6], 6, 1, 300.0f, 0.0f);
    int hits = d2_hero_axe_counter_helix(&env, &ext, 0);
    CHECK(hits == 1, "Axe E hits exactly 1 enemy within 275u");
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 160.0f) < 1e-3f,
          "Axe E rank 4 deals 160 pure through armor/BKB");
    CHECK(std::fabs(env.heroes[6].hp - 5620.0f) < 1e-3f,
          "Axe E does not hit enemy outside 275u");

    /* R Culling Blade normal hit rank 3: 475 pure BKB-piercing (live 475). */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 2;
    ext.ability_lvl[0][3] = 3;
    dummy_setup(&env.heroes[5], 5, 1, 150.0f, 0.0f);
    env.heroes[5].armor = 50.0f;
    env.heroes[5].bkb_timer = 5.0f;
    env.heroes[0].cd_q = 5.0f; env.heroes[0].cd_w = 5.0f;
    env.heroes[0].cd_e = 5.0f; env.heroes[0].cd_r = 5.0f;
    hp0 = env.heroes[5].hp;
    ok = d2_hero_axe_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Axe R Culling Blade returns 1");
    CHECK(std::fabs((hp0 - env.heroes[5].hp) - 475.0f) < 1e-3f,
          "Axe R rank 3 deals 475 pure through BKB (live 475)");
    CHECK(std::fabs(env.heroes[0].cd_r - 5.0f) < 1e-5f,
          "Axe R non-lethal hit does not reset cooldown");
    ag = d2_mod_aggregate(&ext.mods[0]);
    CHECK(std::fabs(ag.armor) < 1e-5f,
          "Axe R non-lethal hit grants no armor buff");

    /* R Culling Blade threshold kill: HP <= 475 -> dead, CD reset, ally buff. */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 2;
    ext.ability_lvl[0][3] = 3;
    env.heroes[0].cd_q = 9.0f; env.heroes[0].cd_w = 9.0f;
    env.heroes[0].cd_e = 9.0f; env.heroes[0].cd_r = 9.0f;
    dummy_setup(&env.heroes[5], 5, 1, 150.0f, 0.0f);
    env.heroes[5].hp = 400.0f; /* below 475 threshold */
    env.heroes[5].max_hp = 400.0f;
    env.heroes[5].armor = 50.0f;
    env.heroes[5].bkb_timer = 5.0f;
    dummy_setup(&env.heroes[1], 1, 0, 500.0f, 0.0f);
    dummy_setup(&env.heroes[2], 2, 0, 1200.0f, 0.0f);
    env.heroes[1].max_hp = 2000.0f; env.heroes[1].hp = 2000.0f;
    env.heroes[2].max_hp = 2000.0f; env.heroes[2].hp = 2000.0f;
    ok = d2_hero_axe_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Axe R threshold kill cast returns 1");
    CHECK(env.heroes[5].alive == 0 && std::fabs(env.heroes[5].hp) < 1e-6f,
          "Axe R kills target at/below 475 threshold through BKB");
    CHECK(env.heroes[5].deaths == 1 && env.heroes[0].kills == 1,
          "Axe R kill increments deaths/kills");
    CHECK(env.heroes[0].cd_q == 0.0f && env.heroes[0].cd_w == 0.0f &&
          env.heroes[0].cd_e == 0.0f && env.heroes[0].cd_r == 0.0f,
          "Axe R kill resets all Axe cooldowns");
    ag = d2_mod_aggregate(&ext.mods[0]);
    CHECK(std::fabs(ag.armor - 20.0f) < 1e-3f &&
          std::fabs(ag.ms_pct - 0.25f) < 1e-5f,
          "Axe R kill buff: +20 armor, +25% MS (rank 3)");
    D2ModAggStats ally1 = d2_mod_aggregate(&ext.mods[1]);
    D2ModAggStats ally2 = d2_mod_aggregate(&ext.mods[2]);
    CHECK(std::fabs(ally1.armor - 20.0f) < 1e-3f &&
          std::fabs(ally1.ms_pct - 0.25f) < 1e-5f,
          "Axe R kill buffs nearby allied hero");
    CHECK(std::fabs(ally2.armor) < 1e-5f && std::fabs(ally2.ms_pct) < 1e-5f,
          "Axe R kill does not buff allied hero outside 900u");
    bool buff_dur_ok = false;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext.mods[0].mods[i];
        if (m->active && m->mod_id == D2_MOD_AXE_CULL_BUFF) {
            buff_dur_ok = std::fabs(m->duration - 6.0f) < 1e-3f;
        }
    }
    CHECK(buff_dur_ok, "Axe R kill buff duration = 6s");
}

static void test_sven() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Storm Hammer rank 4: 320 raw magical -> 240 vs 25% MR (live 240). */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 18;
    ext.ability_lvl[0][0] = 4;
    ext.ability_lvl[0][1] = 4;
    ext.ability_lvl[0][2] = 4;
    ext.ability_lvl[0][3] = 3;
    dummy_setup(&env.heroes[5], 5, 1, 500.0f, 0.0f);
    dummy_setup(&env.heroes[6], 6, 1, 500.0f, 250.0f);
    dummy_setup(&env.heroes[7], 7, 1, 500.0f, -350.0f);
    int ok = d2_hero_sven_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Sven Q Storm Hammer returns 1");
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 240.0f) < 1e-3f,
          "Sven Q rank 4 vs 25% MR = 240 (live 240)");
    CHECK(std::fabs((5620.0f - env.heroes[6].hp) - 240.0f) < 1e-3f,
          "Sven Q AoE hits enemy within 310u of target");
    CHECK(std::fabs(env.heroes[7].hp - 5620.0f) < 1e-3f,
          "Sven Q does not hit enemy outside 310u");
    CHECK(std::fabs(env.heroes[5].stun_timer - 1.75f) < 1e-3f &&
          std::fabs(env.heroes[6].stun_timer - 1.75f) < 1e-3f &&
          std::fabs(env.heroes[7].stun_timer) < 1e-6f,
          "Sven Q rank 4 stun = 1.75s on AoE targets only");

    /* Q rank table: 80/160/240/320 raw magical, stun 1/1.25/1.5/1.75. */
    static const float q_raw[4] = { 80.0f, 160.0f, 240.0f, 320.0f };
    static const float q_stun[4] = { 1.0f, 1.25f, 1.5f, 1.75f };
    for (int rank = 1; rank <= 4; ++rank) {
        reset_all(&env, &ext);
        dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
        env.heroes[0].hero_id = 18;
        ext.ability_lvl[0][0] = rank;
        dummy_setup(&env.heroes[5], 5, 1, 500.0f, 0.0f);
        env.heroes[5].magic_resist = 0.0f;
        d2_hero_sven_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
        CHECK(std::fabs((5620.0f - env.heroes[5].hp) - q_raw[rank - 1]) < 1e-2f,
              "Sven Q rank damage matches Patch 7.42 table");
        CHECK(std::fabs(env.heroes[5].stun_timer - q_stun[rank - 1]) < 1e-3f,
              "Sven Q rank stun matches Patch 7.42 table");
    }

    /* W Great Cleave rank 4: 90% armor-mitigated physical cone cleave. */
    reset_all(&env, &ext);
    hero_setup(&env.heroes[0], 0, 0.0f, 0.0f, 0.0f);
    env.heroes[0].hero_id = 18;
    env.heroes[0].base_dmg = 200.0f;
    ext.ability_lvl[0][1] = 4;
    dummy_setup(&env.heroes[5], 5, 1, 150.0f, 0.0f);   /* primary */
    dummy_setup(&env.heroes[6], 6, 1, 330.0f, 70.0f);  /* in cone, armor 0 */
    dummy_setup(&env.heroes[7], 7, 1, 380.0f, -90.0f); /* in cone, armor 10 */
    env.heroes[7].armor = 10.0f;
    dummy_setup(&env.heroes[8], 8, 1, -150.0f, 0.0f);  /* behind */
    dummy_setup(&env.heroes[9], 9, 1, 800.0f, 0.0f);   /* beyond 700u */
    for (int i = 5; i <= 9; ++i) { env.heroes[i].max_hp = 5000.0f; env.heroes[i].hp = 5000.0f; }
    int hits = d2_hero_sven_great_cleave(&env, &ext, 0, 5, 200.0f);
    CHECK(hits == 2, "Sven W cleaves exactly 2 secondary enemies");
    CHECK(std::fabs(env.heroes[5].hp - 5000.0f) < 1e-3f,
          "Sven W cleave excludes primary attack target");
    CHECK(std::fabs((5000.0f - env.heroes[6].hp) - 180.0f) < 1e-2f,
          "Sven W rank 4 cleave = 90% of 200 attack dmg");
    CHECK(std::fabs((5000.0f - env.heroes[7].hp) - 112.5f) < 1e-2f,
          "Sven W cleave is armor-mitigated (10 armor -> 112.5)");
    CHECK(std::fabs(env.heroes[8].hp - 5000.0f) < 1e-3f &&
          std::fabs(env.heroes[9].hp - 5000.0f) < 1e-3f,
          "Sven W cleave excludes behind/out-of-range enemies");

    /* E Warcry rank 4: +14 armor, +15% MS, 8s, radius 700, allies only. */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 18;
    ext.ability_lvl[0][2] = 4;
    dummy_setup(&env.heroes[1], 1, 0, 600.0f, 0.0f);
    dummy_setup(&env.heroes[2], 2, 0, 800.0f, 0.0f);
    dummy_setup(&env.heroes[5], 5, 1, 100.0f, 0.0f);
    ok = d2_hero_sven_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Sven E Warcry returns 1");
    D2ModAggStats ag = d2_mod_aggregate(&ext.mods[0]);
    CHECK(std::fabs(ag.armor - 14.0f) < 1e-3f &&
          std::fabs(ag.ms_pct - 0.15f) < 1e-5f,
          "Sven E rank 4 = +14 armor, +15% MS (live 15.97->29.97, 325->373.75)");
    D2ModAggStats ally = d2_mod_aggregate(&ext.mods[1]);
    D2ModAggStats far_ally = d2_mod_aggregate(&ext.mods[2]);
    D2ModAggStats enemy = d2_mod_aggregate(&ext.mods[5]);
    CHECK(std::fabs(ally.armor - 14.0f) < 1e-3f &&
          std::fabs(ally.ms_pct - 0.15f) < 1e-5f,
          "Sven E buffs allied hero within 700u");
    CHECK(std::fabs(far_ally.armor) < 1e-5f &&
          std::fabs(enemy.armor) < 1e-5f,
          "Sven E does not buff distant ally or enemy");
    bool warcry_dur = false;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext.mods[0].mods[i];
        if (m->active && m->mod_id == D2_MOD_SVEN_WARCRY) {
            warcry_dur = std::fabs(m->duration - 8.0f) < 1e-3f;
        }
    }
    CHECK(warcry_dur, "Sven E Warcry duration = 8s");

    /* R God's Strength rank 3: +190% of base damage (live 271->607 delta 336). */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 18;
    env.heroes[0].base_dmg = 177.0f;
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_sven_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Sven R God's Strength returns 1");
    ag = d2_mod_aggregate(&ext.mods[0]);
    CHECK(std::fabs(ag.dmg - 336.3f) < 1e-2f,
          "Sven R rank 3 delta = 190% of base dmg (live delta 336)");
    CHECK(std::fabs(ag.dmg - 336.0f) < 2.0f,
          "Sven R matches live scene 607-271=336 within rounding");
    bool gs_dur = false;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext.mods[0].mods[i];
        if (m->active && m->mod_id == D2_MOD_SVEN_GODS) {
            gs_dur = std::fabs(m->duration - 30.0f) < 1e-3f;
        }
    }
    CHECK(gs_dur, "Sven R duration = 30s");

    static const float gs_pct[3] = { 110.0f, 150.0f, 190.0f };
    for (int rank = 1; rank <= 3; ++rank) {
        reset_all(&env, &ext);
        dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
        env.heroes[0].hero_id = 18;
        env.heroes[0].base_dmg = 100.0f;
        ext.ability_lvl[0][3] = rank;
        d2_hero_sven_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
        ag = d2_mod_aggregate(&ext.mods[0]);
        CHECK(std::fabs(ag.dmg - gs_pct[rank - 1]) < 1e-3f,
              "Sven R rank bonus % matches Patch 7.42 table");
    }
}

static void test_antimage() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Mana Break rank 4: 40 + 4.5% max mana = 265 burn, 65% bonus physical. */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 1;
    env.heroes[0].base_dmg = 151.0f;
    ext.ability_lvl[0][0] = 4;
    dummy_setup(&env.heroes[5], 5, 1, 150.0f, 0.0f);
    float hp0 = env.heroes[5].hp;
    float dealt = d2_hero_antimage_mana_break_hit(&env, &ext, 0, 5, 151.0f);
    float hp_loss = hp0 - env.heroes[5].hp;
    CHECK(std::fabs((5000.0f - env.heroes[5].mp) - 265.0f) < 1e-2f,
          "AM Q mana burn rank 4 = 40 + 4.5% of 5000 = 265 (live 5000->4735)");
    CHECK(std::fabs(dealt - 323.25f) < 1e-2f && std::fabs(hp_loss - 323.25f) < 1e-2f,
          "AM Q bonus+attack physical = 151 + 65%*265 = 323.25 (live 324)");
    CHECK(std::fabs(hp_loss - 324.0f) < 1.0f,
          "AM Q matches live rounded damage 324");
    env.heroes[5].mp = 100.0f;
    float burn = d2_hero_antimage_mana_break_burn(&env, &ext, 0, 5);
    CHECK(std::fabs(burn - 100.0f) < 1e-4f && std::fabs(env.heroes[5].mp) < 1e-4f,
          "AM Q mana burn clamps to target's available mana");

    /* Q via cast slot applies burn + bonus physical only. */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 1;
    ext.ability_lvl[0][0] = 4;
    dummy_setup(&env.heroes[5], 5, 1, 150.0f, 0.0f);
    int ok = d2_hero_antimage_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "AM Q Mana Break cast returns 1");
    CHECK(std::fabs(env.heroes[5].mp - 4735.0f) < 1e-2f &&
          std::fabs((5620.0f - env.heroes[5].hp) - 172.25f) < 1e-2f,
          "AM Q cast burns 265 mana and deals 65% (172.25) physical");

    /* W Blink rank table: 875/950/1025/1100 max distance. */
    static const float blink_dist[4] = { 875.0f, 950.0f, 1025.0f, 1100.0f };
    for (int rank = 1; rank <= 4; ++rank) {
        reset_all(&env, &ext);
        dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
        env.heroes[0].hero_id = 1;
        ext.ability_lvl[0][1] = rank;
        d2_hero_antimage_cast(&env, &ext, nullptr, 0, 1, 2000.0f, 0.0f, -1);
        CHECK(std::fabs(env.heroes[0].x - blink_dist[rank - 1]) < 1e-2f &&
              std::fabs(env.heroes[0].y) < 1e-3f,
              "AM W Blink clamps to 875/950/1025/1100 (Patch 7.42)");
    }

    /* E Counterspell rank 4: active 1.3s self MR buff -> agg.mr = 35%. */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 1;
    ext.ability_lvl[0][2] = 4;
    dummy_setup(&env.heroes[5], 5, 1, 200.0f, 0.0f);
    ok = d2_hero_antimage_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "AM E Counterspell returns 1");
    D2ModAggStats ag = d2_mod_aggregate(&ext.mods[0]);
    CHECK(std::fabs(ag.mr - 0.35f) < 1e-4f,
          "AM E rank 4 Counterspell = +35% MR");
    bool cs_dur = false;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext.mods[0].mods[i];
        if (m->active && m->mod_id == D2_MOD_AM_COUNTERSPELL) {
            cs_dur = std::fabs(m->duration - 1.3f) < 1e-3f;
        }
    }
    CHECK(cs_dur, "AM E Counterspell active shell duration = 1.3s");
    /* Magical hit vs AM (base 25% MR + 35% shell): 1-(0.75*0.65)=0.5125 -> 48.75 */
    float dmg = d2_hc_deal_hero_damage(&env, &ext, 5, 0, 100.0f,
                                       D2_DMG_MAGICAL, 0);
    CHECK(std::fabs(dmg - 48.75f) < 1e-3f,
          "AM E active shell stacks multiplicatively with base 25% MR");
    /* Passive Counterspell helper: permanent MR modifier (duration -1). */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 1;
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_antimage_counterspell_passive(&env, &ext, 0);
    CHECK(ok == 1, "AM E passive helper returns 1");
    ag = d2_mod_aggregate(&ext.mods[0]);
    CHECK(std::fabs(ag.mr - 0.35f) < 1e-4f,
          "AM E passive grants +14/21/28/35% magic resistance");
    float phys = 0.0f, mag = 0.0f, pure = 0.0f, heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[0], 2.0f, &phys, &mag, &pure, &heal);
    ag = d2_mod_aggregate(&ext.mods[0]);
    CHECK(std::fabs(ag.mr - 0.35f) < 1e-4f,
          "AM E passive MR does not expire");

    /* R Mana Void rank 3: 1 dmg per missing mana, 500u AoE, 0.3s mini-stun. */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 1;
    ext.ability_lvl[0][3] = 3;
    dummy_setup(&env.heroes[5], 5, 1, 500.0f, 0.0f);
    env.heroes[5].max_hp = 5000.0f; env.heroes[5].hp = 5000.0f;
    env.heroes[5].max_mp = 5000.0f; env.heroes[5].mp = 2000.0f; /* missing 3000 */
    dummy_setup(&env.heroes[6], 6, 1, 900.0f, 0.0f);
    env.heroes[6].max_hp = 5000.0f; env.heroes[6].hp = 5000.0f;
    env.heroes[6].magic_resist = 0.0f;
    dummy_setup(&env.heroes[7], 7, 1, 1200.0f, 0.0f);
    env.heroes[7].max_hp = 5000.0f; env.heroes[7].hp = 5000.0f;
    ok = d2_hero_antimage_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "AM R Mana Void returns 1");
    CHECK(std::fabs((5000.0f - env.heroes[5].hp) - 2250.0f) < 1e-2f,
          "AM R rank 3 target takes missing_mana*0.75 (3000*0.75=2250)");
    CHECK(std::fabs((5000.0f - env.heroes[6].hp) - 3000.0f) < 1e-2f,
          "AM R AoE nearby enemy takes full 3000 magical (0% MR)");
    CHECK(std::fabs(env.heroes[7].hp - 5000.0f) < 1e-3f,
          "AM R does not damage enemy outside 500u AoE");
    CHECK(std::fabs(env.heroes[5].stun_timer - 0.3f) < 1e-3f,
          "AM R mini-stuns primary target for 0.3s");
    CHECK(std::fabs(env.heroes[6].stun_timer) < 1e-6f,
          "AM R does not mini-stun AoE secondary targets");

    /* Mana Void with full mana target (live scene): 0 damage + 0.3s stun. */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 1;
    ext.ability_lvl[0][3] = 3;
    dummy_setup(&env.heroes[5], 5, 1, 500.0f, 0.0f);
    env.heroes[5].max_mp = 5000.0f; env.heroes[5].mp = 5000.0f;
    float hp5 = env.heroes[5].hp;
    d2_hero_antimage_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(std::fabs(env.heroes[5].hp - hp5) < 1e-4f,
          "AM R vs full-mana dummy deals 0 damage (live df 0)");
    CHECK(std::fabs(env.heroes[5].stun_timer - 0.3f) < 1e-3f,
          "AM R vs full-mana dummy still applies 0.3s mini-stun (live 0.3)");
}

static void test_earthshaker() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Fissure rank 4: 280 magical line, 225 radius, 1.6s stun + Aftershock. */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 7;
    ext.ability_lvl[0][0] = 4;
    ext.ability_lvl[0][1] = 4;
    ext.ability_lvl[0][2] = 4;
    ext.ability_lvl[0][3] = 3;
    dummy_setup(&env.heroes[5], 5, 1, 200.0f, 0.0f); /* inside Aftershock 350u */
    dummy_setup(&env.heroes[6], 6, 1, 500.0f, 0.0f); /* on Fissure line only */
    int ok = d2_hero_earthshaker_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, -1);
    CHECK(ok == 1, "ES Q Fissure returns 1");
    int wv = -1;
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i) {
        if (ext.waves[i].active) { wv = i; break; }
    }
    CHECK(wv >= 0, "ES Q spawns a D2LinearWave");
    if (wv >= 0) {
        const D2LinearWave *w = &ext.waves[wv];
        CHECK(std::fabs(w->dmg - 280.0f) < 1e-3f, "ES Q rank 4 damage = 280");
        CHECK(std::fabs(w->start_radius - 225.0f) < 1e-3f &&
              std::fabs(w->end_radius - 225.0f) < 1e-3f,
              "ES Q Fissure radius = 225");
        CHECK(std::fabs(w->max_dist - 1600.0f) < 1e-3f,
              "ES Q Fissure max distance = 1600");
        CHECK(std::fabs(w->apply_mod_dur - 1.6f) < 1e-3f,
              "ES Q rank 4 stun = 1.6s");
        CHECK(w->apply_state_mask == D2_STATE_STUNNED &&
              w->dmg_type == D2_DMG_MAGICAL, "ES Q stun + magical");
        CHECK(w->vx > 0.0f && std::fabs(w->vy) < 1e-3f,
              "ES Q wave travels toward cast point");
    }
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 105.0f) < 1e-2f,
          "ES Q triggers Aftershock: rank 4 140*0.75 = 105");
    CHECK(std::fabs(env.heroes[5].stun_timer - 1.3f) < 1e-3f,
          "ES Q Aftershock rank 4 stun = 1.3s");
    CHECK(std::fabs(env.heroes[6].hp - 5620.0f) < 1e-3f &&
          std::fabs(env.heroes[6].stun_timer) < 1e-6f,
          "ES Q Aftershock does not reach beyond 350u");
    float fissure_dmg = d2_hc_deal_hero_damage(&env, &ext, 0, 6, 280.0f,
                                               D2_DMG_MAGICAL, 0);
    CHECK(std::fabs(fissure_dmg - 210.0f) < 1e-2f,
          "ES Q rank 4 Fissure vs 25% MR = 210 (live 210)");

    /* W Enchant Totem rank 4: +400% base damage (live 177->885), 14s + Aftershock. */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 7;
    env.heroes[0].base_dmg = 177.0f;
    ext.ability_lvl[0][1] = 4;
    ext.ability_lvl[0][2] = 4;
    dummy_setup(&env.heroes[5], 5, 1, 200.0f, 0.0f);
    ok = d2_hero_earthshaker_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "ES W Enchant Totem returns 1");
    D2ModAggStats ag = d2_mod_aggregate(&ext.mods[0]);
    CHECK(std::fabs(ag.dmg - 708.0f) < 1e-2f,
          "ES W rank 4 delta = 400% of 177 = 708");
    CHECK(std::fabs((177.0f + ag.dmg) - 885.0f) < 1e-2f,
          "ES W matches live dmg 177->885 (delta 708)");
    bool totem_dur = false;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext.mods[0].mods[i];
        if (m->active && m->mod_id == D2_MOD_ES_ENCHANT_TOTEM) {
            totem_dur = std::fabs(m->duration - 14.0f) < 1e-3f;
        }
    }
    CHECK(totem_dur, "ES W Enchant Totem duration = 14s");
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 105.0f) < 1e-2f &&
          std::fabs(env.heroes[5].stun_timer - 1.3f) < 1e-3f,
          "ES W Enchant Totem cast triggers Aftershock damage+stun");

    /* E Aftershock rank table: 65/90/115/140 dmg, 1.0/1.1/1.2/1.3s stun, 350u. */
    static const float as_raw[4] = { 65.0f, 90.0f, 115.0f, 140.0f };
    static const float as_stun[4] = { 1.0f, 1.1f, 1.2f, 1.3f };
    for (int rank = 1; rank <= 4; ++rank) {
        reset_all(&env, &ext);
        dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
        env.heroes[0].hero_id = 7;
        ext.ability_lvl[0][2] = rank;
        dummy_setup(&env.heroes[5], 5, 1, 300.0f, 0.0f);
        dummy_setup(&env.heroes[6], 6, 1, 400.0f, 0.0f);
        int hits = d2_hero_earthshaker_aftershock(&env, &ext, 0);
        CHECK(hits == 1, "ES E Aftershock hits only enemies within 350u");
        CHECK(std::fabs((5620.0f - env.heroes[5].hp) -
                        as_raw[rank - 1] * 0.75f) < 1e-2f,
              "ES E Aftershock rank damage matches Patch 7.42 table");
        CHECK(std::fabs(env.heroes[5].stun_timer - as_stun[rank - 1]) < 1e-3f,
              "ES E Aftershock rank stun matches Patch 7.42 table");
        CHECK(std::fabs(env.heroes[6].hp - 5620.0f) < 1e-3f,
              "ES E Aftershock does not hit enemy outside 350u");
    }

    /* R Echo Slam rank 3 single target (live): initial 180*0.75 = 135, no echo. */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 7;
    ext.ability_lvl[0][3] = 3;
    ext.ability_lvl[0][2] = 4;
    dummy_setup(&env.heroes[5], 5, 1, 500.0f, 0.0f); /* >350u so no Aftershock */
    ok = d2_hero_earthshaker_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "ES R Echo Slam returns 1");
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 135.0f) < 1e-2f,
          "ES R rank 3 single target initial = 180*0.75 = 135 (live 135)");
    CHECK(std::fabs(env.heroes[5].hp - 5485.0f) < 1e-2f,
          "ES R matches live hp 5620->5485");
    CHECK(std::fabs(env.heroes[5].stun_timer) < 1e-6f,
          "ES R alone does not stun when Aftershock out of range");

    /* R Echo Slam echo math: two heroes near each other, 2 echoes each. */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 7;
    ext.ability_lvl[0][3] = 3;
    ext.ability_lvl[0][2] = 4;
    dummy_setup(&env.heroes[5], 5, 1, 400.0f, 0.0f);
    dummy_setup(&env.heroes[6], 6, 1, 600.0f, 0.0f);
    env.heroes[5].max_hp = 5000.0f; env.heroes[5].hp = 5000.0f;
    env.heroes[6].max_hp = 5000.0f; env.heroes[6].hp = 5000.0f;
    d2_hero_earthshaker_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    /* Each: initial 180 + 2 echoes * 100 = 380 raw -> *0.75 = 285 post-MR. */
    CHECK(std::fabs((5000.0f - env.heroes[5].hp) - 285.0f) < 1e-2f &&
          std::fabs((5000.0f - env.heroes[6].hp) - 285.0f) < 1e-2f,
          "ES R echo slam: initial + 2 echoes per hero = 285 post-MR each");

    /* R Echo Slam triggers Aftershock on nearby enemy: 135 + 105 = 240. */
    reset_all(&env, &ext);
    dummy_setup(&env.heroes[0], 0, 0, 0.0f, 0.0f);
    env.heroes[0].hero_id = 7;
    ext.ability_lvl[0][3] = 3;
    ext.ability_lvl[0][2] = 4;
    dummy_setup(&env.heroes[5], 5, 1, 200.0f, 0.0f);
    d2_hero_earthshaker_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(std::fabs((5620.0f - env.heroes[5].hp) - 240.0f) < 1e-2f,
          "ES R triggers Aftershock: 180+140 raw = 240 post-MR");
    CHECK(std::fabs(env.heroes[5].stun_timer - 1.3f) < 1e-3f,
          "ES R Aftershock applies 1.3s stun at rank 4");
}

int main() {
    test_lina();
    test_axe();
    test_sven();
    test_antimage();
    test_earthshaker();
    std::printf("[test_wave1c_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
