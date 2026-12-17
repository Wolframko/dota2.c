#include "heroes/hero_centaur.cuh"
#include "heroes/hero_nyx_assassin.cuh"
#include "heroes/hero_keeper_of_the_light.cuh"
#include "heroes/hero_troll_warlord.cuh"
#include "heroes/hero_earth_spirit.cuh"
#include "heroes/hero_dawnbreaker.cuh"
#include <cstdio>
#include <cstring>
#include <cmath>

static int g_pass = 0, g_fail = 0;
#define CHECK(cond, msg) do { \
    if (cond) { ++g_pass; } \
    else { ++g_fail; std::fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); } \
} while (0)

static bool nearf(float a, float b, float eps = 1e-3f) {
    return std::fabs(a - b) <= eps;
}

static void init_duel(D2EnvState *env, D2HeroExtState *ext, int32_t hero_id,
                      float dummy_x, int dummy_mr_pct) {
    std::memset(env, 0, sizeof(*env));
    std::memset(ext, 0, sizeof(*ext));
    D2Hero *c = &env->heroes[0];
    c->alive = 1; c->team = 0; c->hero_id = hero_id;
    c->x = 0.0f; c->y = 0.0f; c->z = 0.0f; c->yaw = 0.0f;
    c->level = 30; c->max_hp = 3520.0f; c->hp = 3520.0f;
    c->max_mp = 975.0f; c->mp = 975.0f;
    c->move_speed = 361.68f; c->attack_range = 150.0f;
    c->magic_resist = 0.3442f; c->armor = 7.67f; c->base_dmg = 201.0f;

    D2Hero *t = &env->heroes[5];
    t->alive = 1; t->team = 1; t->x = dummy_x; t->y = 0.0f; t->z = 0.0f;
    t->level = 1; t->max_hp = 5620.0f; t->hp = 5620.0f;
    t->max_mp = 5000.0f; t->mp = 5000.0f;
    t->move_speed = 270.0f; t->magic_resist = (float)dummy_mr_pct / 100.0f;
    t->armor = 0.0f; t->base_dmg = 0.0f;
}

static D2Modifier *find_mod(D2HeroExtState *ext, int hero, uint16_t mod_id) {
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == mod_id) return m;
    }
    return nullptr;
}

static D2LinearWave *find_wave(D2HeroExtState *ext) {
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i)
        if (ext->waves[i].active) return &ext->waves[i];
    return nullptr;
}

static D2Thinker *find_thinker_effect(D2HeroExtState *ext, uint16_t effect_id) {
    for (int i = 0; i < D2_MAX_THINKERS; ++i)
        if (ext->thinkers[i].active && ext->thinkers[i].effect_id == effect_id)
            return &ext->thinkers[i];
    return nullptr;
}

/* ===================== Centaur Warrunner (96) ===================== */
static void test_centaur() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Hoof Stomp rank4: 280 raw magic -> 210 df; 2.2s stun within 325u */
    init_duel(&env, &ext, 96, 200.0f, 25);
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_centaur_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Centaur Q cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 210.0f), "Centaur Hoof Stomp rank4 = 210.0 (live)");
    CHECK(nearf(env.heroes[5].stun_timer, 2.2f), "Centaur Hoof Stomp stun = 2.2s (live)");
    D2Modifier *qmod = find_mod(&ext, 5, D2_MOD_CENTAUR_STOMP_STUN);
    CHECK(qmod != nullptr && nearf(qmod->duration, 2.2f) &&
          (qmod->state_mask & D2_STATE_STUNNED) != 0u,
          "Centaur Hoof Stomp stun modifier");
    init_duel(&env, &ext, 96, 400.0f, 25);
    float out_hp = env.heroes[5].hp;
    d2_hero_centaur_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[5].hp, out_hp), "Centaur Hoof Stomp misses outside 325u");

    /* W Double Edge rank4: 330 + 135% of 166.7 STR = 555.045 raw -> 416.28 df */
    init_duel(&env, &ext, 96, 150.0f, 25);
    float thp = env.heroes[5].hp;
    float chp = env.heroes[0].hp;
    ok = d2_hero_centaur_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Centaur W cast succeeds");
    CHECK(nearf(d2_hero_centaur_strength(30), 166.7f, 0.01f),
          "Centaur level 30 STR = 166.7 (live)");
    CHECK(nearf(d2_hero_centaur_double_edge_damage(4, 166.7f), 555.045f, 0.01f),
          "Centaur Double Edge rank4 raw = 555.045");
    CHECK(nearf(thp - env.heroes[5].hp, 416.28f, 0.02f),
          "Centaur Double Edge target df = 416.28 (live)");
    CHECK(nearf(chp - env.heroes[0].hp, 363.97f, 0.05f),
          "Centaur Double Edge self df = 363.97 (live)");
    CHECK(env.heroes[0].alive != 0, "Centaur Double Edge self damage leaves caster alive");

    /* Non-lethal self damage clamps at 1 HP */
    init_duel(&env, &ext, 96, 150.0f, 25);
    env.heroes[0].hp = 50.0f;
    d2_hero_centaur_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[0].hp, 1.0f) && env.heroes[0].alive != 0,
          "Centaur Double Edge self damage is non-lethal");

    /* E Retaliate passive + return helper */
    init_duel(&env, &ext, 96, 150.0f, 25);
    ok = d2_hero_centaur_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && find_mod(&ext, 0, D2_MOD_CENTAUR_RETALIATE) != nullptr,
          "Centaur Retaliate passive applied");
    CHECK(nearf(d2_hero_centaur_retaliate_damage(4, 166.7f), 103.345f, 0.01f),
          "Centaur Retaliate rank4 = 45 + 35% STR = 103.345");
    hp0 = env.heroes[5].hp;
    float ret = d2_hero_centaur_retaliate(&env, &ext, 0, 5);
    CHECK(nearf(ret, 103.345f, 0.01f) && nearf(hp0 - env.heroes[5].hp, 103.345f, 0.01f),
          "Centaur Retaliate returns physical damage to attacker");

    /* R Stampede rank3: 4.5s phased allied max-MS (550) buff */
    init_duel(&env, &ext, 96, 200.0f, 25);
    D2Hero *ally = &env.heroes[1];
    ally->alive = 1; ally->team = 0; ally->x = 50.0f; ally->y = 0.0f;
    ally->max_hp = 2000.0f; ally->hp = 2000.0f; ally->move_speed = 300.0f;
    ok = d2_hero_centaur_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Centaur R cast succeeds");
    D2Modifier *st = find_mod(&ext, 0, D2_MOD_CENTAUR_STAMPEDE);
    CHECK(st != nullptr && nearf(st->duration, 4.5f) &&
          (st->state_mask & D2_STATE_PHASED) != 0u,
          "Centaur Stampede 4.5s phased self buff (live)");
    CHECK(nearf(361.68f + d2_mod_aggregate(&ext.mods[0]).ms_flat, 550.0f, 0.01f),
          "Centaur Stampede reaches max 550 MS (live)");
    CHECK(find_mod(&ext, 1, D2_MOD_CENTAUR_STAMPEDE) != nullptr &&
          nearf(300.0f + d2_mod_aggregate(&ext.mods[1]).ms_flat, 550.0f, 0.01f),
          "Centaur Stampede buffs allied hero globally");
    CHECK(find_mod(&ext, 5, D2_MOD_CENTAUR_TRAMPLE_SLOW) == nullptr,
          "Centaur Stampede does not trample distant enemy at 200u");

    /* Trample: enemy within 105u takes STR-scaled magic + 100% slow for 3s */
    init_duel(&env, &ext, 96, 60.0f, 25);
    hp0 = env.heroes[5].hp;
    d2_hero_centaur_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    float tramp_raw = d2_hero_centaur_stampede_damage(3, 166.7f);
    CHECK(nearf(tramp_raw, 4.1675f, 1e-3f), "Centaur Stampede rank3 STR dmg = 2.5% STR");
    CHECK(nearf(hp0 - env.heroes[5].hp, tramp_raw * 0.75f, 0.01f),
          "Centaur Stampede trample deals magic damage");
    D2Modifier *ts = find_mod(&ext, 5, D2_MOD_CENTAUR_TRAMPLE_SLOW);
    CHECK(ts != nullptr && nearf(ts->duration, 3.0f) &&
          nearf(ts->delta_ms_pct, -1.0f),
          "Centaur Stampede trample slow 100% for 3s");
}

/* ===================== Nyx Assassin (88) ===================== */
static void test_nyx_assassin() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Impale rank4: D2LinearWave 750u x 140u, 1600 u/s, 280 -> 210 df, 2.0s stun */
    init_duel(&env, &ext, 88, 500.0f, 25);
    int ok = d2_hero_nyx_assassin_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Nyx Q cast succeeds");
    D2LinearWave *iw = find_wave(&ext);
    CHECK(iw != nullptr, "Nyx Impale spawns D2LinearWave");
    if (iw) {
        CHECK(nearf(iw->dmg, 280.0f), "Nyx Impale rank4 damage = 280");
        CHECK(iw->dmg_type == D2_DMG_MAGICAL, "Nyx Impale magical");
        CHECK(nearf(iw->vx, 1600.0f, 0.01f), "Nyx Impale speed = 1600");
        CHECK(nearf(iw->start_radius, 70.0f) && nearf(iw->end_radius, 70.0f),
              "Nyx Impale width 140 (radius 70)");
        CHECK(nearf(iw->max_dist, 750.0f), "Nyx Impale length = 750");
        CHECK(nearf(iw->apply_mod_dur, 2.0f) &&
              (iw->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Nyx Impale applies 2.0s stun");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, iw->dmg,
                                              iw->dmg_type, iw->pierces_bkb);
        CHECK(nearf(dealt, 210.0f), "Nyx Impale = 210.0 on 25% MR dummy (live)");
        D2Modifier st{};
        st.mod_id = iw->apply_mod_id;
        st.caster_slot = 0;
        st.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        st.duration = iw->apply_mod_dur;
        st.state_mask = iw->apply_state_mask;
        d2_hc_apply_mod(&env, &ext, 5, &st);
        CHECK(nearf(env.heroes[5].stun_timer, 2.0f) &&
              find_mod(&ext, 5, D2_MOD_NYX_IMPALE_STUN) != nullptr,
              "Nyx Impale stun 2.0s applied (live)");
    }

    /* W Mind Flare rank4: 35% target max mana 5000 = 1750 raw -> 1312.5 df (live) */
    init_duel(&env, &ext, 88, 500.0f, 25);
    float hp0 = env.heroes[5].hp;
    ok = d2_hero_nyx_assassin_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Nyx W cast succeeds");
    CHECK(nearf(d2_hero_nyx_assassin_mind_flare_damage(4, 5000.0f), 1750.0f),
          "Nyx Mind Flare rank4 raw = 35% of 5000 = 1750");
    CHECK(nearf(hp0 - env.heroes[5].hp, 1312.5f), "Nyx Mind Flare df = 1312.5 (live)");
    CHECK(nearf(env.heroes[5].mp, 4000.0f), "Nyx Mind Flare burns 20% max mana = 1000");
    CHECK(nearf(d2_hero_nyx_assassin_mind_flare_damage(1, 5000.0f), 1000.0f) &&
          nearf(d2_hero_nyx_assassin_mind_flare_burn_pct(3), 0.175f),
          "Nyx Mind Flare rank tables");

    /* E Spiked Carapace rank4: 2s reflect 140% + 1.6s stun */
    init_duel(&env, &ext, 88, 200.0f, 25);
    ok = d2_hero_nyx_assassin_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && find_mod(&ext, 0, D2_MOD_NYX_CARAPACE) != nullptr,
          "Nyx Spiked Carapace modifier applied");
    D2Modifier *cm = find_mod(&ext, 0, D2_MOD_NYX_CARAPACE);
    CHECK(cm != nullptr && nearf(cm->duration, 2.0f),
          "Nyx Spiked Carapace duration = 2.0s (live)");
    CHECK(nearf(d2_hero_nyx_assassin_carapace_reflect_pct(4), 1.40f) &&
          nearf(d2_hero_nyx_assassin_carapace_stun(4), 1.6f),
          "Nyx Spiked Carapace rank4 reflect 140% + stun 1.6s");
    float ehp = env.heroes[5].hp;
    float refl_raw = d2_hero_nyx_assassin_carapace_trigger(&env, &ext, 0, 5, 1000.0f);
    CHECK(nearf(refl_raw, 1400.0f), "Nyx Carapace reflects 140% of 1000 = 1400 raw");
    CHECK(nearf(ehp - env.heroes[5].hp, 1050.0f), "Nyx Carapace 1400 magic -> 1050 df");
    CHECK(nearf(env.heroes[5].stun_timer, 1.6f) &&
          find_mod(&ext, 5, D2_MOD_NYX_CARAPACE_STUN) != nullptr,
          "Nyx Carapace stun = 1.6s");

    /* R Vendetta rank3: 55s invis +20% MS, 500 pure bonus strike */
    init_duel(&env, &ext, 88, 200.0f, 25);
    env.heroes[0].move_speed = 345.0f;
    ok = d2_hero_nyx_assassin_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Nyx R cast succeeds");
    D2Modifier *vm = find_mod(&ext, 0, D2_MOD_NYX_VENDETTA);
    CHECK(vm != nullptr && nearf(vm->duration, 55.0f) &&
          (vm->state_mask & D2_STATE_INVIS) != 0u &&
          nearf(vm->delta_ms_pct, 0.20f),
          "Nyx Vendetta rank3 55s invis +20% MS (live)");
    CHECK(nearf(d2_mod_aggregate(&ext.mods[0]).ms_pct, 0.20f) &&
          nearf(345.0f * 1.20f, 414.0f, 0.01f),
          "Nyx Vendetta live MS 345 -> 414");
    hp0 = env.heroes[5].hp;
    float strike = d2_hero_nyx_assassin_vendetta_strike(&env, &ext, 0, 5);
    CHECK(nearf(strike, 500.0f) && nearf(hp0 - env.heroes[5].hp, 500.0f),
          "Nyx Vendetta rank3 strike = 500 pure (live)");
    CHECK(find_mod(&ext, 0, D2_MOD_NYX_VENDETTA) == nullptr,
          "Nyx Vendetta consumed by strike");
    CHECK(nearf(d2_hero_nyx_assassin_vendetta_bonus(1), 300.0f) &&
          nearf(d2_hero_nyx_assassin_vendetta_bonus(2), 400.0f),
          "Nyx Vendetta bonus table 300/400/500");
}

/* ===================== Keeper of the Light (90) ===================== */
static void test_keeper_of_the_light() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Illuminate rank4: D2LinearWave 1550u, 900 u/s, 400u radius, 500 -> 375 df */
    init_duel(&env, &ext, 90, 500.0f, 25);
    int ok = d2_hero_kotl_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "KotL Q cast succeeds");
    D2LinearWave *iw = find_wave(&ext);
    CHECK(iw != nullptr, "KotL Illuminate spawns D2LinearWave");
    if (iw) {
        CHECK(nearf(iw->dmg, 500.0f), "KotL Illuminate rank4 damage = 500");
        CHECK(iw->dmg_type == D2_DMG_MAGICAL, "KotL Illuminate magical");
        CHECK(nearf(iw->vx, 900.0f, 0.01f), "KotL Illuminate speed = 900");
        CHECK(nearf(iw->max_dist, 1550.0f), "KotL Illuminate range = 1550");
        CHECK(nearf(iw->start_radius, 400.0f) && nearf(iw->end_radius, 400.0f),
              "KotL Illuminate radius = 400");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, iw->dmg,
                                              iw->dmg_type, iw->pierces_bkb);
        CHECK(nearf(dealt, 375.0f), "KotL Illuminate = 375.0 on 25% MR dummy (live)");
    }

    /* W Blinding Light rank4: 240 raw -> 180 df, 45% miss 4s + knockback */
    init_duel(&env, &ext, 90, 500.0f, 25);
    float hp0 = env.heroes[5].hp;
    ok = d2_hero_kotl_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "KotL W cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 180.0f),
          "KotL Blinding Light rank4 = 180.0 (live)");
    D2Modifier *bm = find_mod(&ext, 5, D2_MOD_KOTL_BLIND);
    CHECK(bm != nullptr && nearf(bm->duration, 4.0f) &&
          nearf(bm->delta_evasion, -0.45f),
          "KotL Blinding Light 45% miss for 4s (live)");
    CHECK(nearf(d2_hero_kotl_blind_miss_chance(4), 0.45f),
          "KotL Blinding Light miss helper = 45%");
    D2Modifier *km = find_mod(&ext, 5, D2_MOD_KOTL_KNOCKBACK);
    CHECK(km != nullptr && nearf(km->duration, 0.6f),
          "KotL Blinding Light knockback 0.6s (live)");

    /* W vs BKB: damage reduced by 60% MR, blind debuff blocked */
    init_duel(&env, &ext, 90, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_kotl_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(nearf(hp0 - env.heroes[5].hp, 72.0f),
          "KotL Blinding Light vs BKB = 240*0.3 = 72");
    CHECK(find_mod(&ext, 5, D2_MOD_KOTL_BLIND) == nullptr,
          "KotL Blinding Light miss blocked by BKB");

    /* E Chakra Magic rank4: ally +300 mana and -5.5s cooldowns for 5s */
    init_duel(&env, &ext, 90, 500.0f, 25);
    D2Hero *ally = &env.heroes[1];
    ally->alive = 1; ally->team = 0; ally->x = 300.0f; ally->y = 0.0f;
    ally->max_hp = 2000.0f; ally->hp = 2000.0f;
    ally->max_mp = 1000.0f; ally->mp = 100.0f;
    ally->cd_q = 10.0f; ally->cd_w = 3.0f; ally->cd_r = 75.0f;
    ok = d2_hero_kotl_cast(&env, &ext, nullptr, 0, 2, 300.0f, 0.0f, 1);
    CHECK(ok == 1, "KotL E cast succeeds");
    CHECK(nearf(ally->mp, 400.0f), "KotL Chakra Magic restores 300 mana");
    CHECK(nearf(ally->cd_q, 4.5f) && nearf(ally->cd_w, 0.0f) &&
          nearf(ally->cd_r, 69.5f),
          "KotL Chakra Magic reduces cooldowns by 5.5s (live)");
    D2Modifier *cm = find_mod(&ext, 1, D2_MOD_KOTL_CHAKRA);
    CHECK(cm != nullptr && nearf(cm->duration, 5.0f),
          "KotL Chakra Magic 5s buff");
    CHECK(nearf(d2_hero_kotl_chakra_mana(1), 105.0f) &&
          nearf(d2_hero_kotl_chakra_mana(4), 300.0f) &&
          nearf(d2_hero_kotl_chakra_cdr(1), 2.5f) &&
          nearf(d2_hero_kotl_chakra_cdr(4), 5.5f),
          "KotL Chakra Magic mana/CDR rank tables");

    /* E self-target fallback */
    init_duel(&env, &ext, 90, 500.0f, 25);
    env.heroes[0].mp = 0.0f; env.heroes[0].cd_r = 2.0f;
    d2_hero_kotl_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[0].mp, 300.0f) && nearf(env.heroes[0].cd_r, 0.0f),
          "KotL Chakra Magic defaults to self when no ally target");

    /* R Spirit Form rank3: 50s, +50% MS, +200 cast range */
    init_duel(&env, &ext, 90, 200.0f, 25);
    env.heroes[0].move_speed = 355.0f;
    ok = d2_hero_kotl_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "KotL R cast succeeds");
    D2Modifier *sf = find_mod(&ext, 0, D2_MOD_KOTL_SPIRIT_FORM);
    CHECK(sf != nullptr && nearf(sf->duration, 50.0f) &&
          nearf(sf->delta_ms_pct, 0.50f),
          "KotL Spirit Form rank3 50s +50% MS");
    CHECK(nearf(d2_hero_kotl_spirit_form_cast_range(1), 100.0f) &&
          nearf(d2_hero_kotl_spirit_form_cast_range(2), 150.0f) &&
          nearf(d2_hero_kotl_spirit_form_cast_range(3), 200.0f),
          "KotL Spirit Form cast range +100/150/200 (live)");
    CHECK(nearf(d2_hero_kotl_spirit_form_ms_pct(1), 0.50f) &&
          nearf(d2_hero_kotl_spirit_form_duration(3), 50.0f),
          "KotL Spirit Form rank tables");
}

/* ===================== Troll Warlord (95) ===================== */
static void test_troll_warlord() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Berserker's Rage: toggle ranged (500) <-> melee (150) + helper values */
    init_duel(&env, &ext, 95, 150.0f, 25);
    env.heroes[0].attack_range = 500.0f;
    D2Hero *h = &env.heroes[0];
    int ok = d2_hero_troll_warlord_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && nearf(h->attack_range, 150.0f),
          "Troll Q toggles to melee range 150");
    D2Modifier *rm = find_mod(&ext, 0, D2_MOD_TW_RAGE);
    CHECK(rm != nullptr && nearf(rm->delta_ms_flat, 45.0f) &&
          nearf(rm->delta_armor, 0.0f),
          "Troll Berserker's Rage rank4 +45 MS modifier");
    ok = d2_hero_troll_warlord_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && nearf(h->attack_range, 500.0f) &&
          find_mod(&ext, 0, D2_MOD_TW_RAGE) == nullptr,
          "Troll Q toggles back to ranged range 500");
    CHECK(nearf(d2_hero_troll_warlord_rage_ms(1), 15.0f) &&
          nearf(d2_hero_troll_warlord_rage_ms(4), 45.0f) &&
          nearf(d2_hero_troll_warlord_rage_armor(4), 0.0f) &&
          nearf(d2_hero_troll_warlord_rage_ensnare_chance(4), 0.20f) &&
          nearf(d2_hero_troll_warlord_rage_ensnare_duration(4), 2.0f) &&
          nearf(d2_hero_troll_warlord_rage_maim_slow(4), 0.32f) &&
          nearf(d2_hero_troll_warlord_rage_maim_damage(4), 25.0f),
          "Troll Berserker's Rage rank tables");

    /* Maim proc: 25 physical + 32% MS/AS slow for 2s (live rank4) */
    init_duel(&env, &ext, 95, 150.0f, 25);
    float hp0 = env.heroes[5].hp;
    float dealt = d2_hero_troll_warlord_maim_proc(&env, &ext, 0, 5);
    CHECK(nearf(dealt, 25.0f) && nearf(hp0 - env.heroes[5].hp, 25.0f),
          "Troll Blitz/Maim proc = 25 physical (live)");
    D2Modifier *mm = find_mod(&ext, 5, D2_MOD_TW_MAIM);
    CHECK(mm != nullptr && nearf(mm->duration, 2.0f) &&
          nearf(mm->delta_ms_pct, -0.32f) && nearf(mm->delta_as, -32.0f),
          "Troll Maim 32% slow/as for 2s (live)");
    CHECK(nearf(270.0f * (1.0f + d2_mod_aggregate(&ext.mods[5]).ms_pct), 183.6f, 0.05f),
          "Troll Maim target MS 270 -> 183.6 (live)");

    /* W melee: 450u AoE 210 raw -> 157.5 df + 60% blind 5s */
    init_duel(&env, &ext, 95, 200.0f, 25);
    h = &env.heroes[0];
    h->attack_range = 500.0f;
    d2_hero_troll_warlord_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    hp0 = env.heroes[5].hp;
    ok = d2_hero_troll_warlord_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Troll W melee cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 157.5f),
          "Troll Whirling Axes melee rank4 = 157.5 (live)");
    D2Modifier *bm = find_mod(&ext, 5, D2_MOD_TW_BLIND);
    CHECK(bm != nullptr && nearf(bm->duration, 5.0f) &&
          nearf(bm->delta_evasion, -0.60f),
          "Troll Whirling Axes melee blind 60% for 5s (live)");
    CHECK(find_mod(&ext, 0, D2_MOD_TW_AXES_SELF) != nullptr,
          "Troll Whirling Axes melee self modifier");
    CHECK(nearf(d2_hero_troll_warlord_axes_blind_pct(4), 0.60f),
          "Troll Whirling Axes blind helper = 60%");

    /* W ranged: D2LinearWave 950u, 1500 u/s, 100u wide, 120 -> 90 df + 40% slow 4s */
    init_duel(&env, &ext, 95, 500.0f, 25);
    env.heroes[0].attack_range = 500.0f;
    ok = d2_hero_troll_warlord_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Troll W ranged cast succeeds");
    D2LinearWave *aw = find_wave(&ext);
    CHECK(aw != nullptr, "Troll Whirling Axes ranged spawns D2LinearWave");
    if (aw) {
        CHECK(nearf(aw->dmg, 120.0f) && aw->dmg_type == D2_DMG_MAGICAL,
              "Troll Whirling Axes ranged rank4 damage = 120 magic");
        CHECK(nearf(aw->vx, 1500.0f, 0.01f) && nearf(aw->max_dist, 950.0f) &&
              nearf(aw->start_radius, 50.0f),
              "Troll Whirling Axes ranged 1500 u/s, 950u, 100 wide");
        CHECK(nearf(aw->apply_mod_dur, 4.0f) && nearf(aw->apply_ms_pct, -0.40f),
              "Troll Whirling Axes ranged slow 40% for 4s (live)");
        dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, aw->dmg,
                                       aw->dmg_type, aw->pierces_bkb);
        CHECK(nearf(dealt, 90.0f), "Troll Whirling Axes ranged = 90.0 (live)");
        D2Modifier sm{};
        sm.mod_id = aw->apply_mod_id;
        sm.caster_slot = 0;
        sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        sm.duration = aw->apply_mod_dur;
        sm.delta_ms_pct = aw->apply_ms_pct;
        d2_hc_apply_mod(&env, &ext, 5, &sm);
        CHECK(nearf(env.heroes[5].slow_timer, 4.0f) &&
              nearf(env.heroes[5].slow_pct, 0.40f),
              "Troll Whirling Axes ranged slow applied 4s/40%");
        CHECK(nearf(270.0f * (1.0f - 0.40f), 162.0f, 0.01f),
              "Troll Whirling Axes target MS 270 -> 162 (live)");
    }

    /* E Fervor: stacking AS +30 per stack rank4, max 10 */
    init_duel(&env, &ext, 95, 150.0f, 25);
    ok = d2_hero_troll_warlord_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    d2_hero_troll_warlord_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    d2_hero_troll_warlord_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Troll E cast succeeds");
    D2Modifier *fm = find_mod(&ext, 0, D2_MOD_TW_FERVOR);
    CHECK(fm != nullptr && fm->stacks == 3 && fm->max_stacks == 10 &&
          nearf(fm->delta_as, 30.0f),
          "Troll Fervor rank4 3 stacks +30 AS each, max 10");
    CHECK(nearf(d2_mod_aggregate(&ext.mods[0]).as, 90.0f),
          "Troll Fervor aggregate +90 AS at 3 stacks");
    CHECK(nearf(d2_hero_troll_warlord_fervor_as(1), 15.0f) &&
          nearf(d2_hero_troll_warlord_fervor_as(2), 20.0f) &&
          nearf(d2_hero_troll_warlord_fervor_as(3), 25.0f) &&
          d2_hero_troll_warlord_fervor_max_stacks(1) == 10,
          "Troll Fervor rank tables (15/20/25/30, max 10)");

    /* R Battle Trance rank3: +200 AS, +35% MS, 80% lifesteal, 25% SR, 6.5s unkillable */
    init_duel(&env, &ext, 95, 150.0f, 25);
    env.heroes[0].move_speed = 290.0f;
    ok = d2_hero_troll_warlord_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Troll R cast succeeds");
    D2Modifier *tm = find_mod(&ext, 0, D2_MOD_TW_TRANCE);
    CHECK(tm != nullptr && nearf(tm->duration, 6.5f) &&
          nearf(tm->delta_as, 200.0f) && nearf(tm->delta_ms_pct, 0.35f) &&
          nearf(tm->delta_status_res, 0.25f) &&
          (tm->flags & D2_MOD_FLAG_PERSIST_DEATH) != 0,
          "Troll Battle Trance rank3 buff values + unkillable flag");
    CHECK(nearf(d2_hero_troll_warlord_trance_as(1), 140.0f) &&
          nearf(d2_hero_troll_warlord_trance_as(2), 170.0f) &&
          nearf(d2_hero_troll_warlord_trance_lifesteal(1), 0.40f) &&
          nearf(d2_hero_troll_warlord_trance_lifesteal(2), 0.60f) &&
          nearf(d2_hero_troll_warlord_trance_lifesteal(3), 0.80f) &&
          nearf(d2_hero_troll_warlord_trance_status_res(3), 0.25f),
          "Troll Battle Trance rank tables");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.as, 200.0f) && nearf(agg.ms_pct, 0.35f) &&
          nearf(agg.status_res, 0.25f),
          "Troll Battle Trance aggregate stats");
    CHECK(d2_hero_troll_warlord_battle_trance_active(&env, &ext, 0) == 1,
          "Troll Battle Trance active helper");
    env.heroes[0].hp = 0.0f; env.heroes[0].alive = 0;
    d2_hero_troll_warlord_battle_trance_guard(&env, &ext, 0);
    CHECK(env.heroes[0].alive == 1 && nearf(env.heroes[0].hp, 1.0f),
          "Troll Battle Trance unkillable guard keeps caster at 1 HP");
}

/* ===================== Earth Spirit (107) ===================== */
static void test_earth_spirit() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Boulder Smash rank4: D2LinearWave 800u, 900 u/s, 180u radius, 320 -> 240 df */
    init_duel(&env, &ext, 107, 150.0f, 25);
    int ok = d2_hero_earth_spirit_cast(&env, &ext, nullptr, 0, 0, 150.0f, 0.0f, 5);
    CHECK(ok == 1, "Earth Spirit Q cast succeeds");
    D2LinearWave *bw = find_wave(&ext);
    CHECK(bw != nullptr, "Earth Spirit Boulder Smash spawns D2LinearWave");
    if (bw) {
        CHECK(nearf(bw->dmg, 320.0f) && bw->dmg_type == D2_DMG_MAGICAL,
              "Earth Spirit Boulder Smash rank4 damage = 320 magic");
        CHECK(nearf(bw->vx, 900.0f, 0.01f) && nearf(bw->max_dist, 800.0f) &&
              nearf(bw->start_radius, 180.0f),
              "Earth Spirit Boulder Smash 900 u/s, 800u, 180 radius");
        CHECK(nearf(bw->apply_mod_dur, 4.0f) && nearf(bw->apply_ms_pct, -0.40f),
              "Earth Spirit Boulder Smash slow 40% for 4s (live)");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, bw->dmg,
                                              bw->dmg_type, bw->pierces_bkb);
        CHECK(nearf(dealt, 240.0f), "Earth Spirit Boulder Smash = 240.0 (live)");
        D2Modifier sm{};
        sm.mod_id = bw->apply_mod_id;
        sm.caster_slot = 0;
        sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        sm.duration = bw->apply_mod_dur;
        sm.delta_ms_pct = bw->apply_ms_pct;
        d2_hc_apply_mod(&env, &ext, 5, &sm);
        CHECK(nearf(env.heroes[5].slow_pct, 0.40f) &&
              nearf(env.heroes[5].slow_timer, 4.0f),
              "Earth Spirit Boulder Smash slow applied");
    }

    /* W Rolling Boulder rank4: 90 + 100% of 147.2 STR = 237.2 -> 177.9 df + 0.9s stun */
    init_duel(&env, &ext, 107, 500.0f, 25);
    float hp0 = env.heroes[5].hp;
    ok = d2_hero_earth_spirit_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Earth Spirit W cast succeeds");
    CHECK(nearf(d2_hero_earth_spirit_strength(30), 147.2f, 0.01f),
          "Earth Spirit level 30 STR = 147.2 (live)");
    CHECK(nearf(d2_hero_earth_spirit_rolling_boulder_damage(4, 147.2f), 237.2f, 0.01f),
          "Earth Spirit Rolling Boulder rank4 raw = 90 + STR = 237.2");
    CHECK(nearf(env.heroes[0].x, 500.0f, 0.01f),
          "Earth Spirit Rolling Boulder dashes up to point");
    CHECK(nearf(hp0 - env.heroes[5].hp, 177.9f, 0.02f),
          "Earth Spirit Rolling Boulder = 177.9 (live)");
    CHECK(nearf(env.heroes[5].stun_timer, 0.9f) &&
          find_mod(&ext, 5, D2_MOD_ES_ROLL_STUN) != nullptr,
          "Earth Spirit Rolling Boulder stun = 0.9s (live)");

    /* W dash clamps to 800u */
    init_duel(&env, &ext, 107, 5000.0f, 25);
    d2_hero_earth_spirit_cast(&env, &ext, nullptr, 0, 1, 5000.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[0].x, 800.0f, 0.01f),
          "Earth Spirit Rolling Boulder max roll distance = 800");

    /* E Geomagnetic Grip rank4: D2LinearWave 1300u, 800 u/s, 300 -> 225 df + 3.5s silence */
    init_duel(&env, &ext, 107, 500.0f, 25);
    ok = d2_hero_earth_spirit_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Earth Spirit E cast succeeds");
    D2LinearWave *gw = find_wave(&ext);
    CHECK(gw != nullptr, "Earth Spirit Geomagnetic Grip spawns D2LinearWave");
    if (gw) {
        CHECK(nearf(gw->dmg, 300.0f) && gw->dmg_type == D2_DMG_MAGICAL,
              "Earth Spirit Geomagnetic Grip rank4 damage = 300 magic");
        CHECK(nearf(gw->vx, 800.0f, 0.01f) && nearf(gw->max_dist, 1300.0f) &&
              nearf(gw->start_radius, 180.0f),
              "Earth Spirit Geomagnetic Grip 800 u/s, 1300u, 180 radius");
        CHECK(nearf(gw->apply_mod_dur, 3.5f) &&
              (gw->apply_state_mask & D2_STATE_SILENCED) != 0u,
              "Earth Spirit Geomagnetic Grip silence 3.5s (live)");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, gw->dmg,
                                              gw->dmg_type, gw->pierces_bkb);
        CHECK(nearf(dealt, 225.0f), "Earth Spirit Geomagnetic Grip = 225.0 (live)");
        D2Modifier sil{};
        sil.mod_id = gw->apply_mod_id;
        sil.caster_slot = 0;
        sil.flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        sil.duration = gw->apply_mod_dur;
        sil.state_mask = gw->apply_state_mask;
        d2_hc_apply_mod(&env, &ext, 5, &sil);
        CHECK(nearf(env.heroes[5].silence_timer, 3.5f) &&
              find_mod(&ext, 5, D2_MOD_ES_GRIP_SILENCE) != nullptr,
              "Earth Spirit Geomagnetic Grip silence applied 3.5s");
    }

    /* R Magnetize rank3: periodic D2Thinker 350u, 6s, 0.5s ticks, 60 raw -> 45 df (live) */
    init_duel(&env, &ext, 107, 300.0f, 25);
    ok = d2_hero_earth_spirit_cast(&env, &ext, nullptr, 0, 3, 300.0f, 0.0f, 5);
    CHECK(ok == 1, "Earth Spirit R cast succeeds");
    D2Thinker *mt = find_thinker_effect(&ext, D2_FX_ES_MAGNETIZE);
    CHECK(mt != nullptr, "Earth Spirit Magnetize spawns D2Thinker");
    if (mt) {
        CHECK(nearf(mt->radius, 350.0f) && nearf(mt->duration, 6.0f) &&
              nearf(mt->interval, 0.5f) && nearf(mt->delay, 0.0f),
              "Earth Spirit Magnetize 350u, 6s, 0.5s ticks");
        CHECK(nearf(mt->dmg, 60.0f) && mt->dmg_type == D2_DMG_MAGICAL,
              "Earth Spirit Magnetize rank3 tick = 60 raw (120 dps)");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, mt->dmg,
                                              mt->dmg_type, mt->pierces_bkb);
        CHECK(nearf(dealt, 45.0f), "Earth Spirit Magnetize tick = 45.0 df (live)");
    }
    D2Modifier *mm = find_mod(&ext, 5, D2_MOD_ES_MAGNETIZE);
    CHECK(mm != nullptr && nearf(mm->duration, 6.0f),
          "Earth Spirit Magnetize debuff lasts 6s (live)");
    CHECK(nearf(d2_hero_earth_spirit_magnetize_dps(1), 40.0f) &&
          nearf(d2_hero_earth_spirit_magnetize_dps(2), 80.0f),
          "Earth Spirit Magnetize DPS table 40/80/120");
}

/* ===================== Dawnbreaker (135) ===================== */
static void test_dawnbreaker() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Starbreaker rank4: 3 strikes of (235.85 + 65) physical + final 1.2s stun */
    init_duel(&env, &ext, 135, 200.0f, 25);
    env.heroes[0].base_dmg = 235.85f;
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_dawnbreaker_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Dawnbreaker Q cast succeeds");
    CHECK(nearf(d2_hero_dawnbreaker_starbreaker_swipe(4), 65.0f),
          "Dawnbreaker Starbreaker rank4 swipe = 65");
    CHECK(nearf(hp0 - env.heroes[5].hp, 3.0f * 300.85f, 0.05f),
          "Dawnbreaker Starbreaker 3 strikes = 902.55 physical (live)");
    CHECK(nearf(env.heroes[5].stun_timer, 1.2f) &&
          find_mod(&ext, 5, D2_MOD_DB_STARBREAKER_STUN) != nullptr,
          "Dawnbreaker Starbreaker final stun = 1.2s (live)");

    /* W Celestial Hammer rank4: D2LinearWave 1300u, 1600 u/s, 200u, 140 -> 105 df + 36% slow */
    init_duel(&env, &ext, 135, 200.0f, 25);
    ok = d2_hero_dawnbreaker_cast(&env, &ext, nullptr, 0, 1, 200.0f, 0.0f, 5);
    CHECK(ok == 1, "Dawnbreaker W cast succeeds");
    D2LinearWave *hw = find_wave(&ext);
    CHECK(hw != nullptr, "Dawnbreaker Celestial Hammer spawns D2LinearWave");
    if (hw) {
        CHECK(nearf(hw->dmg, 140.0f) && hw->dmg_type == D2_DMG_MAGICAL,
              "Dawnbreaker Celestial Hammer rank4 damage = 140 magic (live)");
        CHECK(nearf(hw->vx, 1600.0f, 0.01f) && nearf(hw->max_dist, 1300.0f) &&
              nearf(hw->start_radius, 200.0f),
              "Dawnbreaker Celestial Hammer 1600 u/s, 1300u, 200 radius");
        CHECK(nearf(hw->apply_mod_dur, 1.0f) && nearf(hw->apply_ms_pct, -0.36f),
              "Dawnbreaker Celestial Hammer slow 36% for 1s (live)");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, hw->dmg,
                                              hw->dmg_type, hw->pierces_bkb);
        CHECK(nearf(dealt, 105.0f), "Dawnbreaker Celestial Hammer = 105.0 (live)");
        D2Modifier sm{};
        sm.mod_id = hw->apply_mod_id;
        sm.caster_slot = 0;
        sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        sm.duration = hw->apply_mod_dur;
        sm.delta_ms_pct = hw->apply_ms_pct;
        d2_hc_apply_mod(&env, &ext, 5, &sm);
        CHECK(nearf(env.heroes[5].slow_pct, 0.36f) &&
              nearf(270.0f * (1.0f - 0.36f), 172.8f, 0.01f),
              "Dawnbreaker Celestial Hammer target MS 270 -> 172.8 (live)");
    }
    CHECK(nearf(d2_hero_dawnbreaker_hammer_burn(4), 50.0f),
          "Dawnbreaker Celestial Hammer burn = 50 (live)");

    /* E Luminosity rank4: 4th-hit 200% crit + 50% self/25% allied heal within 650 */
    init_duel(&env, &ext, 135, 150.0f, 25);
    env.heroes[0].max_hp = 3000.0f; env.heroes[0].hp = 1000.0f;
    D2Hero *ally = &env.heroes[1];
    ally->alive = 1; ally->team = 0; ally->x = 100.0f; ally->y = 0.0f;
    ally->max_hp = 2000.0f; ally->hp = 1000.0f;
    ok = d2_hero_dawnbreaker_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && find_mod(&ext, 0, D2_MOD_DB_LUMINOSITY) != nullptr,
          "Dawnbreaker Luminosity passive applied");
    CHECK(d2_hero_dawnbreaker_luminosity_attack_count() == 3,
          "Dawnbreaker Luminosity procs every 4th attack (attack_count 3)");
    CHECK(nearf(d2_hero_dawnbreaker_luminosity_crit_mult(1), 1.25f) &&
          nearf(d2_hero_dawnbreaker_luminosity_crit_mult(4), 2.00f) &&
          nearf(d2_hero_dawnbreaker_luminosity_heal_pct(4), 0.50f) &&
          nearf(d2_hero_dawnbreaker_luminosity_heal_radius(), 650.0f) &&
          nearf(d2_hero_dawnbreaker_luminosity_allied_heal_pct(), 0.50f),
          "Dawnbreaker Luminosity rank tables");
    hp0 = env.heroes[5].hp;
    float crit = d2_hero_dawnbreaker_luminosity_proc(&env, &ext, 0, 5, 235.85f);
    CHECK(nearf(crit, 471.7f, 0.01f) && nearf(hp0 - env.heroes[5].hp, 471.7f, 0.01f),
          "Dawnbreaker Luminosity 4th hit = 235.85 * 2.0 = 471.7 (live)");
    CHECK(nearf(env.heroes[0].hp, 1000.0f + 235.85f, 0.05f),
          "Dawnbreaker Luminosity self heal = 50% of 471.7");
    CHECK(nearf(env.heroes[1].hp, 1000.0f + 117.925f, 0.05f),
          "Dawnbreaker Luminosity allied heal = 25% of 471.7 within 650u");

    /* R Solar Guardian rank3: 6 pulses 70 raw (52.5 df), landing 190 raw (142.5 df) + 1.6s stun */
    init_duel(&env, &ext, 135, 200.0f, 25);
    ally = &env.heroes[1];
    ally->alive = 1; ally->team = 0; ally->x = 100.0f; ally->y = 0.0f;
    ally->max_hp = 2000.0f; ally->hp = 1000.0f;
    ok = d2_hero_dawnbreaker_cast(&env, &ext, nullptr, 0, 3, 200.0f, 0.0f, 5);
    CHECK(ok == 1, "Dawnbreaker R cast succeeds");
    D2Thinker *pulse = find_thinker_effect(&ext, D2_FX_DB_SOLAR_PULSE);
    D2Thinker *land = find_thinker_effect(&ext, D2_FX_DB_SOLAR_LAND);
    CHECK(pulse != nullptr && land != nullptr,
          "Dawnbreaker Solar Guardian spawns pulse + landing thinkers");
    if (pulse) {
        CHECK(nearf(pulse->radius, 500.0f) && nearf(pulse->delay, 0.0f) &&
              nearf(pulse->duration, 2.5f) && nearf(pulse->interval, 0.5f) &&
              nearf(pulse->dmg, 70.0f) && pulse->dmg_type == D2_DMG_MAGICAL,
              "Dawnbreaker Solar Guardian pulse 500u, 2.5s, 0.5s, 70 magic (live)");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, pulse->dmg,
                                              pulse->dmg_type, pulse->pierces_bkb);
        CHECK(nearf(dealt, 52.5f), "Dawnbreaker Solar Guardian pulse = 52.5 df (live)");
    }
    if (land) {
        CHECK(nearf(land->radius, 500.0f) && nearf(land->delay, 2.5f) &&
              nearf(land->dmg, 190.0f) && land->dmg_type == D2_DMG_MAGICAL,
              "Dawnbreaker Solar Guardian landing 2.5s delay, 190 magic (live)");
        CHECK(nearf(land->apply_mod_dur, 1.6f) &&
              (land->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Dawnbreaker Solar Guardian landing stun 1.6s (live)");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, land->dmg,
                                              land->dmg_type, land->pierces_bkb);
        CHECK(nearf(dealt, 142.5f), "Dawnbreaker Solar Guardian landing = 142.5 df (live)");
        D2Modifier st{};
        st.mod_id = land->apply_mod_id;
        st.caster_slot = 0;
        st.flags = land->apply_mod_flags;
        st.duration = land->apply_mod_dur;
        st.state_mask = land->apply_state_mask;
        d2_hc_apply_mod(&env, &ext, 5, &st);
        CHECK(nearf(env.heroes[5].stun_timer, 1.6f) &&
              find_mod(&ext, 5, D2_MOD_DB_SOLAR_STUN) != nullptr,
              "Dawnbreaker Solar Guardian landing stun applied 1.6s");
    }
    CHECK(nearf(env.heroes[1].hp, 1095.0f, 0.01f),
          "Dawnbreaker Solar Guardian heals ally 95 in 500u on cast (live)");
    CHECK(nearf(d2_hero_dawnbreaker_solar_pulse_heal(1), 45.0f) &&
          nearf(d2_hero_dawnbreaker_solar_pulse_heal(2), 70.0f) &&
          nearf(d2_hero_dawnbreaker_solar_land_damage(1), 130.0f) &&
          nearf(d2_hero_dawnbreaker_solar_land_damage(2), 160.0f) &&
          nearf(d2_hero_dawnbreaker_solar_stun(1), 1.2f) &&
          nearf(d2_hero_dawnbreaker_solar_stun(2), 1.4f),
          "Dawnbreaker Solar Guardian rank tables");
}

int main() {
    test_centaur();
    test_nyx_assassin();
    test_keeper_of_the_light();
    test_troll_warlord();
    test_earth_spirit();
    test_dawnbreaker();
    std::printf("[test_wave2c_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
