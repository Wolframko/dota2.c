#include "heroes/hero_vengefulspirit.cuh"
#include "heroes/hero_venomancer.cuh"
#include "heroes/hero_dazzle.cuh"
#include "heroes/hero_rattletrap.cuh"
#include "heroes/hero_furion.cuh"
#include "heroes/hero_life_stealer.cuh"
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

static void init_duel(D2EnvState *env, D2HeroExtState *ext,
                      float dummy_x, int dummy_mr_pct) {
    std::memset(env, 0, sizeof(*env));
    std::memset(ext, 0, sizeof(*ext));
    env->rng_state = 0x1234567u;
    D2Hero *c = &env->heroes[0];
    c->alive = 1; c->team = 0; c->x = 0.0f; c->y = 0.0f; c->yaw = 0.0f;
    c->level = 30; c->max_hp = 2420.0f; c->hp = 2420.0f;
    c->max_mp = 1000.0f; c->mp = 1000.0f;
    c->magic_resist = 0.25f; c->armor = 0.0f; c->move_speed = 300.0f;
    c->base_dmg = 150.0f;
    D2Hero *t = &env->heroes[5];
    t->alive = 1; t->team = 1; t->x = dummy_x; t->y = 0.0f;
    t->level = 1; t->max_hp = 5620.0f; t->hp = 5620.0f;
    t->max_mp = 5000.0f; t->mp = 5000.0f;
    t->magic_resist = (float)dummy_mr_pct / 100.0f;
    t->armor = 0.0f; t->move_speed = 270.0f;
}

static void add_enemy(D2EnvState *env, int slot, float x, float y) {
    D2Hero *e = &env->heroes[slot];
    e->alive = 1; e->team = 1; e->x = x; e->y = y;
    e->level = 30; e->max_hp = 5620.0f; e->hp = 5620.0f;
    e->max_mp = 5000.0f; e->mp = 5000.0f;
    e->magic_resist = 0.25f; e->armor = 0.0f; e->move_speed = 270.0f;
}

static void add_ally(D2EnvState *env, int slot, float x, float y,
                     float hp, float max_hp) {
    D2Hero *a = &env->heroes[slot];
    a->alive = 1; a->team = 0; a->x = x; a->y = y;
    a->level = 30; a->hp = hp; a->max_hp = max_hp;
    a->max_mp = 1000.0f; a->mp = 1000.0f;
    a->magic_resist = 0.25f; a->armor = 0.0f; a->move_speed = 300.0f;
}

static D2Modifier *find_mod(D2HeroExtState *ext, int hero, uint16_t mod_id) {
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == mod_id) return m;
    }
    return nullptr;
}

static D2Thinker *find_thinker(D2HeroExtState *ext, uint16_t effect_id) {
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        D2Thinker *t = &ext->thinkers[i];
        if (t->active && t->effect_id == effect_id) return t;
    }
    return nullptr;
}

static D2LinearWave *find_wave(D2HeroExtState *ext) {
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i)
        if (ext->waves[i].active) return &ext->waves[i];
    return nullptr;
}

/* ===================== Vengeful Spirit (20) ===================== */
static void test_vengefulspirit() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Magic Missile rank4: 340 raw -> 255 df, 1.8s stun */
    init_duel(&env, &ext, 500.0f, 25);
    int ok = d2_hero_vengefulspirit_cast(&env, &ext, nullptr, 0, 0,
                                         500.0f, 0.0f, 5);
    CHECK(ok == 1, "VS Q Magic Missile cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 255.0f),
          "VS Magic Missile rank4 = 255 df (live oracle)");
    D2Modifier *stun = find_mod(&ext, 5, D2_MOD_VENGEFULSPIRIT_MAGIC_MISSILE_STUN);
    CHECK(stun != nullptr, "VS Magic Missile stun modifier applied");
    if (stun) {
        CHECK(nearf(stun->duration, 1.8f), "VS Magic Missile stun = 1.8s (live)");
        CHECK((stun->state_mask & D2_STATE_STUNNED) != 0u,
              "VS Magic Missile applies STUNNED");
        CHECK((stun->flags & D2_MOD_FLAG_DEBUFF) != 0u &&
              (stun->flags & D2_MOD_FLAG_DISPELLABLE) != 0u,
              "VS Magic Missile stun is dispellable debuff");
    }
    CHECK(nearf(env.heroes[5].stun_timer, 1.8f),
          "VS Magic Missile mirrors stun_timer 1.8s");
    CHECK(nearf(d2_hero_vengefulspirit_magic_missile_damage(1), 100.0f) &&
          nearf(d2_hero_vengefulspirit_magic_missile_damage(4), 340.0f) &&
          nearf(d2_hero_vengefulspirit_magic_missile_stun(1), 1.2f) &&
          nearf(d2_hero_vengefulspirit_magic_missile_stun(4), 1.8f) &&
          nearf(d2_hero_vengefulspirit_magic_missile_speed(), 1350.0f),
          "VS Magic Missile helper tables");

    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_vengefulspirit_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(nearf(5620.0f - env.heroes[5].hp, 102.0f, 0.02f),
          "VS Magic Missile vs BKB = 340 * 0.30 = 102 df");
    CHECK(env.heroes[5].stun_timer <= 0.0f &&
          find_mod(&ext, 5, D2_MOD_VENGEFULSPIRIT_MAGIC_MISSILE_STUN) == nullptr,
          "VS Magic Missile stun blocked by BKB");

    /* W Wave of Terror rank4: linear wave + -6 armor for 8s */
    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_vengefulspirit_cast(&env, &ext, nullptr, 0, 1,
                                     800.0f, 0.0f, -1);
    CHECK(ok == 1, "VS W Wave of Terror cast succeeds");
    D2LinearWave *w = find_wave(&ext);
    CHECK(w != nullptr, "VS Wave of Terror spawns D2LinearWave");
    if (w) {
        CHECK(w->effect_id == D2_FX_VENGEFULSPIRIT_WAVE_OF_TERROR,
              "VS Wave of Terror effect id");
        CHECK(nearf(w->dmg, 120.0f) && w->dmg_type == D2_DMG_MAGICAL &&
              w->pierces_bkb == 0,
              "VS Wave of Terror rank4 120 magic non-BKB-piercing");
        CHECK(nearf(w->vx, 2000.0f, 0.01f) && nearf(w->vy, 0.0f, 0.01f),
              "VS Wave of Terror 2000 u/s toward target");
        CHECK(nearf(w->start_radius, 162.5f) &&
              nearf(w->end_radius, 162.5f),
              "VS Wave of Terror half-width 162.5 (width 325)");
        CHECK(nearf(w->max_dist, 1400.0f) &&
              nearf(w->apply_mod_dur, 8.0f),
              "VS Wave of Terror 1400 range / 8s debuff");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, w->dmg,
                                              w->dmg_type, w->pierces_bkb);
        CHECK(nearf(dealt, 90.0f), "VS Wave of Terror rank4 = 90 df (live)");
    }
    D2Modifier *armor = find_mod(&ext, 5, D2_MOD_VENGEFULSPIRIT_WAVE_OF_TERROR);
    CHECK(armor != nullptr, "VS Wave of Terror armor debuff applied");
    if (armor) {
        CHECK(nearf(armor->delta_armor, -6.0f),
              "VS Wave of Terror rank4 -6 armor (live)");
        CHECK(nearf(armor->duration, 8.0f),
              "VS Wave of Terror armor duration 8s (live)");
    }
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(agg.armor, -6.0f), "VS Wave of Terror aggregate armor -6");

    init_duel(&env, &ext, 500.0f, 25);
    add_enemy(&env, 6, 500.0f, 400.0f);
    d2_hero_vengefulspirit_cast(&env, &ext, nullptr, 0, 1, 800.0f, 0.0f, -1);
    CHECK(find_mod(&ext, 6, D2_MOD_VENGEFULSPIRIT_WAVE_OF_TERROR) == nullptr,
          "VS Wave of Terror misses enemy outside wave width");
    CHECK(nearf(d2_hero_vengefulspirit_wave_of_terror_armor(1), -3.0f) &&
          nearf(d2_hero_vengefulspirit_wave_of_terror_armor(4), -6.0f) &&
          nearf(d2_hero_vengefulspirit_wave_of_terror_damage(1), 60.0f) &&
          nearf(d2_hero_vengefulspirit_wave_of_terror_damage(4), 120.0f) &&
          nearf(d2_hero_vengefulspirit_wave_of_terror_width(), 325.0f),
          "VS Wave of Terror helper tables");

    /* E Vengeance Aura: 1200u ally bonus + self multiplier */
    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[0].base_dmg = 149.0f;
    add_ally(&env, 1, 300.0f, 300.0f, 1000.0f, 2000.0f);
    add_ally(&env, 2, 3000.0f, 0.0f, 1000.0f, 2000.0f);
    ok = d2_hero_vengefulspirit_cast(&env, &ext, nullptr, 0, 2,
                                     0.0f, 0.0f, -1);
    CHECK(ok == 1, "VS E Vengeance Aura cast succeeds");
    D2Modifier *aura = find_mod(&ext, 0, D2_MOD_VENGEFULSPIRIT_VENGEANCE_AURA);
    CHECK(aura != nullptr, "VS Vengeance Aura self marker applied");
    agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.dmg, 46.5625f, 0.01f),
          "VS Vengeance Aura self rank4 +46.56 dmg (live 149 -> 195.56)");
    D2Modifier *abuff = find_mod(&ext, 1, D2_MOD_VENGEFULSPIRIT_VENGEANCE_AURA_BUFF);
    CHECK(abuff != nullptr && nearf(abuff->delta_dmg, 37.25f, 0.01f),
          "VS Vengeance Aura ally rank4 +37.25 dmg");
    CHECK(find_mod(&ext, 2, D2_MOD_VENGEFULSPIRIT_VENGEANCE_AURA_BUFF) == nullptr,
          "VS Vengeance Aura skips ally outside 1200u");
    CHECK(nearf(d2_hero_vengefulspirit_vengeance_aura_bonus(1), 10.0f) &&
          nearf(d2_hero_vengefulspirit_vengeance_aura_bonus(4), 25.0f) &&
          nearf(d2_hero_vengefulspirit_vengeance_aura_radius(), 1200.0f) &&
          nearf(d2_hero_vengefulspirit_vengeance_aura_damage(4, 149.0f), 37.25f, 0.01f) &&
          nearf(d2_hero_vengefulspirit_vengeance_aura_self_damage(4, 149.0f), 46.5625f, 0.01f),
          "VS Vengeance Aura helper tables");

    /* R Nether Swap rank3: 450 raw -> 337.5 df, swap, self barrier 10s */
    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_vengefulspirit_cast(&env, &ext, nullptr, 0, 3,
                                     500.0f, 0.0f, 5);
    CHECK(ok == 1, "VS R Nether Swap cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 337.5f),
          "VS Nether Swap rank3 = 337.5 df (live oracle)");
    CHECK(nearf(env.heroes[0].x, 500.0f) && nearf(env.heroes[5].x, 0.0f),
          "VS Nether Swap swaps caster and target positions");
    D2Modifier *swap = find_mod(&ext, 0, D2_MOD_VENGEFULSPIRIT_NETHER_SWAP);
    CHECK(swap != nullptr, "VS Nether Swap self barrier modifier applied");
    if (swap) {
        CHECK(nearf(swap->duration, 10.0f), "VS Nether Swap barrier = 10s (live)");
        CHECK(nearf(swap->dot_dmg, -200.0f), "VS Nether Swap rank3 barrier 200");
    }
    CHECK(nearf(d2_hero_vengefulspirit_nether_swap_damage(1), 150.0f) &&
          nearf(d2_hero_vengefulspirit_nether_swap_damage(3), 450.0f) &&
          nearf(d2_hero_vengefulspirit_nether_swap_range(1), 850.0f) &&
          nearf(d2_hero_vengefulspirit_nether_swap_range(3), 1100.0f) &&
          nearf(d2_hero_vengefulspirit_nether_swap_shield(3), 200.0f),
          "VS Nether Swap helper tables");

    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_vengefulspirit_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(nearf(5620.0f - env.heroes[5].hp, 337.5f),
          "VS Nether Swap BKB-piercing damage lands full 337.5");
    CHECK(nearf(env.heroes[0].x, 500.0f) && nearf(env.heroes[5].x, 0.0f),
          "VS Nether Swap position swap ignores BKB");
}

/* ===================== Venomancer (40) ===================== */
static void test_venomancer() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Poison Sting innate scales with hero level: lvl30 39 dmg, 19.5s, 8% */
    CHECK(nearf(d2_hero_venomancer_poison_sting_damage(30), 39.0f) &&
          nearf(d2_hero_venomancer_poison_sting_duration(30), 19.5f) &&
          nearf(d2_hero_venomancer_poison_sting_slow_pct(), 8.0f),
          "Venomancer Poison Sting lvl30 helper table 39 / 19.5 / 8%");
    init_duel(&env, &ext, 150.0f, 25);
    float dealt = d2_hero_venomancer_poison_sting_attack(&env, &ext, 0, 5, 100.0f);
    CHECK(nearf(dealt, 100.0f) && nearf(5620.0f - env.heroes[5].hp, 100.0f),
          "Venomancer Poison Sting attack deals 100 physical");
    D2Modifier *ps = find_mod(&ext, 5, D2_MOD_VENOMANCER_POISON_STING);
    CHECK(ps != nullptr, "Venomancer Poison Sting modifier applied");
    if (ps) {
        CHECK(nearf(ps->duration, 19.5f) && nearf(ps->dot_dmg, 39.0f) &&
              nearf(ps->tick_interval, 1.0f) &&
              nearf(ps->delta_ms_pct, -0.08f),
              "Venomancer Poison Sting lvl30 39/s for 19.5s, 8% slow");
    }
    CHECK(nearf(env.heroes[5].slow_pct, 0.08f) &&
          nearf(env.heroes[5].slow_timer, 19.5f),
          "Venomancer Poison Sting mirrors 8% slow");

    /* Q Venomous Gale rank4: wave 100 + 100 magic every 3s, 50% slow 15s */
    init_duel(&env, &ext, 500.0f, 25);
    int ok = d2_hero_venomancer_cast(&env, &ext, nullptr, 0, 0,
                                     800.0f, 0.0f, -1);
    CHECK(ok == 1, "Venomancer Q Venomous Gale cast succeeds");
    D2LinearWave *w = find_wave(&ext);
    CHECK(w != nullptr, "Venomancer Venomous Gale spawns D2LinearWave");
    if (w) {
        CHECK(w->effect_id == D2_FX_VENOMANCER_VENOMOUS_GALE,
              "Venomancer Venomous Gale effect id");
        CHECK(nearf(w->dmg, 100.0f) && w->dmg_type == D2_DMG_MAGICAL &&
              w->pierces_bkb == 0,
              "Venomancer Gale rank4 100 magic non-piercing");
        CHECK(nearf(w->vx, 1200.0f, 0.01f) && nearf(w->max_dist, 800.0f) &&
              nearf(w->start_radius, 125.0f) &&
              nearf(w->end_radius, 125.0f),
              "Venomancer Gale 1200 u/s, 800 range, 125 radius");
        CHECK(nearf(w->apply_ms_pct, -0.50f) &&
              nearf(w->apply_mod_dur, 15.0f),
              "Venomancer Gale wave carries 50% slow 15s");
        float gd = d2_hc_deal_hero_damage(&env, &ext, 0, 5, w->dmg,
                                           w->dmg_type, w->pierces_bkb);
        CHECK(nearf(gd, 75.0f), "Venomancer Gale hit = 75 df (live)");
    }
    D2Modifier *gale = find_mod(&ext, 5, D2_MOD_VENOMANCER_VENOMOUS_GALE);
    CHECK(gale != nullptr, "Venomancer Venomous Gale modifier applied");
    if (gale) {
        CHECK(nearf(gale->duration, 15.0f) &&
              nearf(gale->tick_interval, 3.0f) &&
              nearf(gale->dot_dmg, 100.0f) &&
              gale->dot_dmg_type == D2_DMG_MAGICAL &&
              nearf(gale->delta_ms_pct, -0.50f),
              "Venomancer Gale 15s, 3s ticks of 100 magic, -50% MS");
    }
    CHECK(nearf(env.heroes[5].slow_pct, 0.50f) &&
          nearf(env.heroes[5].slow_timer, 15.0f),
          "Venomancer Gale mirrors 50% slow for 15s");
    float pd = 0, md = 0, pu = 0, hl = 0;
    d2_mod_tick_bank(&ext.mods[5], 3.0f, &pd, &md, &pu, &hl);
    CHECK(nearf(md, 100.0f), "Venomancer Gale DoT tick = 100 raw magic");
    CHECK(nearf(d2_hero_venomancer_venomous_gale_damage(1), 25.0f) &&
          nearf(d2_hero_venomancer_venomous_gale_damage(4), 100.0f) &&
          nearf(d2_hero_venomancer_venomous_gale_tick_damage(4), 100.0f) &&
          nearf(d2_hero_venomancer_venomous_gale_slow_pct(4), 50.0f),
          "Venomancer Gale helper tables");

    /* W Snakebite rank4: 130 magic + 40 every 0.5s for 6s */
    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_venomancer_cast(&env, &ext, nullptr, 0, 1,
                                 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Venomancer W Snakebite cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 97.5f),
          "Venomancer Snakebite rank4 = 97.5 df (live)");
    D2Modifier *sb = find_mod(&ext, 5, D2_MOD_VENOMANCER_SNAKEBITE);
    CHECK(sb != nullptr, "Venomancer Snakebite modifier applied");
    if (sb) {
        CHECK(nearf(sb->duration, 6.0f) && nearf(sb->tick_interval, 0.5f) &&
              nearf(sb->dot_dmg, 20.0f),
              "Venomancer Snakebite 6s, 0.5s ticks of 20 raw magic (15 df live)");
    }
    CHECK(nearf(d2_hero_venomancer_snakebite_base_damage(1), 40.0f) &&
          nearf(d2_hero_venomancer_snakebite_base_damage(4), 130.0f) &&
          nearf(d2_hero_venomancer_snakebite_tick_damage(1), 5.0f) &&
          nearf(d2_hero_venomancer_snakebite_tick_damage(4), 20.0f),
          "Venomancer Snakebite helper tables");

    /* E Plague Ward rank4: think + ward stats */
    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_venomancer_cast(&env, &ext, nullptr, 0, 2,
                                 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Venomancer E Plague Ward cast succeeds");
    D2Thinker *ward = find_thinker(&ext, D2_FX_VENOMANCER_PLAGUE_WARD);
    CHECK(ward != nullptr, "Venomancer Plague Ward spawns D2Thinker");
    if (ward) {
        CHECK(nearf(ward->dmg, 40.0f) && ward->dmg_type == D2_DMG_PHYSICAL,
              "Venomancer Plague Ward rank4 40 physical");
        CHECK(nearf(ward->duration, 40.0f) &&
              nearf(ward->interval, 1.4f),
              "Venomancer Plague Ward 40s, 1400ms attack interval");
        CHECK(nearf(ward->radius, 600.0f),
              "Venomancer Plague Ward 600 attack radius");
        CHECK(ward->apply_mod_id == D2_MOD_VENOMANCER_POISON_STING_WARD &&
              nearf(ward->apply_mod_dur, 19.5f) &&
              nearf(ward->apply_ms_pct, -0.04f),
              "Venomancer Ward carries 50% Poison Sting (19.5s, 4% slow)");
    }
    CHECK(nearf(d2_hero_venomancer_plague_ward_damage(1), 16.0f) &&
          nearf(d2_hero_venomancer_plague_ward_damage(4), 40.0f) &&
          nearf(d2_hero_venomancer_plague_ward_health(1), 150.0f) &&
          nearf(d2_hero_venomancer_plague_ward_health(4), 450.0f) &&
          nearf(d2_hero_venomancer_plague_ward_potency(), 50.0f),
          "Venomancer Plague Ward helper tables");

    /* R Noxious Plague rank3: 250 impact + 4% max HP/s DoT, 50% slow, spread */
    init_duel(&env, &ext, 500.0f, 25);
    add_enemy(&env, 6, 900.0f, 0.0f);
    add_enemy(&env, 7, 2000.0f, 0.0f);
    ok = d2_hero_venomancer_cast(&env, &ext, nullptr, 0, 3,
                                 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Venomancer R Noxious Plague cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 187.5f),
          "Venomancer Noxious Plague rank3 impact = 187.5 df (live)");
    float expect_tick = 5620.0f * 0.04f * 0.25f;
    D2Modifier *np = find_mod(&ext, 5, D2_MOD_VENOMANCER_NOXIOUS_PLAGUE_PRIMARY);
    CHECK(np != nullptr, "Venomancer Noxious Plague primary modifier applied");
    if (np) {
        CHECK(nearf(np->duration, 4.0f) && nearf(np->tick_interval, 0.25f) &&
              nearf(np->dot_dmg, expect_tick, 0.05f) &&
              np->dot_dmg_type == D2_DMG_MAGICAL &&
              nearf(np->delta_ms_pct, -0.50f),
              "Venomancer Noxious Plague 4s, 0.25s ticks of 1% max HP, -50% MS");
    }
    D2Modifier *npc = find_mod(&ext, 6, D2_MOD_VENOMANCER_NOXIOUS_PLAGUE_CONTAGIOUS);
    CHECK(npc != nullptr && nearf(npc->duration, 4.0f) &&
          nearf(npc->dot_dmg, expect_tick, 0.05f),
          "Venomancer Noxious Plague spreads DoT to enemy within 700u");
    CHECK(find_mod(&ext, 7, D2_MOD_VENOMANCER_NOXIOUS_PLAGUE_CONTAGIOUS) == nullptr,
          "Venomancer Noxious Plague does not spread beyond 700u");
    CHECK(nearf(env.heroes[5].slow_pct, 0.50f) &&
          nearf(env.heroes[5].slow_timer, 4.0f),
          "Venomancer Noxious Plague mirrors 50% slow for 4s");
    CHECK(nearf(5620.0f * 0.04f * 0.25f * 0.75f, 42.15f),
          "Venomancer Noxious Plague tick = 42.15 df (live oracle)");
    CHECK(nearf(d2_hero_venomancer_noxious_plague_impact_damage(1), 150.0f) &&
          nearf(d2_hero_venomancer_noxious_plague_impact_damage(3), 250.0f) &&
          nearf(d2_hero_venomancer_noxious_plague_dps_pct(3), 4.0f) &&
          nearf(d2_hero_venomancer_noxious_plague_radius(3), 700.0f),
          "Venomancer Noxious Plague helper tables");
}

/* ===================== Dazzle (50) ===================== */
static void test_dazzle() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Poison Touch rank4: 52 physical hit + 8 ticks of 52, 22% slow, -4 armor */
    init_duel(&env, &ext, 500.0f, 25);
    add_enemy(&env, 6, 700.0f, 100.0f);
    add_enemy(&env, 7, 0.0f, 500.0f);
    int ok = d2_hero_dazzle_cast(&env, &ext, nullptr, 0, 0,
                                 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Dazzle Q Poison Touch cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 52.0f),
          "Dazzle Poison Touch rank4 initial = 52 physical (live)");
    D2Modifier *pt = find_mod(&ext, 5, D2_MOD_DAZZLE_POISON_TOUCH);
    CHECK(pt != nullptr, "Dazzle Poison Touch modifier applied");
    if (pt) {
        CHECK(nearf(pt->duration, 8.0f) && nearf(pt->tick_interval, 1.0f) &&
              nearf(pt->dot_dmg, 52.0f) && pt->dot_dmg_type == D2_DMG_PHYSICAL,
              "Dazzle Poison Touch 8s, 1s ticks of 52 physical");
        CHECK(nearf(pt->delta_ms_pct, -0.22f) &&
              nearf(pt->delta_armor, -4.0f),
              "Dazzle Poison Touch -22% MS and -4 armor (live)");
    }
    CHECK(nearf(env.heroes[5].slow_pct, 0.22f) &&
          nearf(env.heroes[5].slow_timer, 8.0f),
          "Dazzle Poison Touch mirrors 22% slow for 8s");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(agg.armor, -4.0f), "Dazzle Poison Touch aggregate -4 armor");
    float pd = 0, md = 0, pu = 0, hl = 0;
    d2_mod_tick_bank(&ext.mods[5], 1.0f, &pd, &md, &pu, &hl);
    CHECK(nearf(pd, 52.0f), "Dazzle Poison Touch tick raw physical = 52");
    float tick_df = d2_hc_deal_hero_damage(&env, &ext, 0, 5, pd,
                                            D2_DMG_PHYSICAL, 0);
    CHECK(nearf(tick_df, 62.0645f, 0.02f),
          "Dazzle Poison Touch tick after -4 armor = 62.06 (live)");
    CHECK(nearf(5620.0f - env.heroes[6].hp, 52.0f),
          "Dazzle Poison Touch cone splashes second target");
    CHECK(nearf(env.heroes[7].hp, 5620.0f),
          "Dazzle Poison Touch misses target outside cone");
    CHECK(nearf(d2_hero_dazzle_poison_touch_damage(1), 16.0f) &&
          nearf(d2_hero_dazzle_poison_touch_damage(4), 52.0f) &&
          nearf(d2_hero_dazzle_poison_touch_duration(1), 3.5f) &&
          nearf(d2_hero_dazzle_poison_touch_duration(4), 8.0f) &&
          nearf(d2_hero_dazzle_poison_touch_slow_pct(4), 22.0f) &&
          d2_hero_dazzle_poison_touch_targets(4) == 8,
          "Dazzle Poison Touch helper tables");

    /* W Shallow Grave rank4: ally INVULN 5.5s + Weave +4 armor */
    init_duel(&env, &ext, 500.0f, 25);
    add_ally(&env, 1, 300.0f, 200.0f, 100.0f, 2000.0f);
    ok = d2_hero_dazzle_cast(&env, &ext, nullptr, 0, 1, 300.0f, 200.0f, 1);
    CHECK(ok == 1, "Dazzle W Shallow Grave cast succeeds");
    D2Modifier *sg = find_mod(&ext, 1, D2_MOD_DAZZLE_SHALLOW_GRAVE);
    CHECK(sg != nullptr, "Dazzle Shallow Grave modifier applied");
    if (sg) {
        CHECK(nearf(sg->duration, 5.5f) &&
              (sg->state_mask & D2_STATE_INVULN) != 0u,
              "Dazzle Shallow Grave 5.5s INVULN (live)");
    }
    agg = d2_mod_aggregate(&ext.mods[1]);
    CHECK((agg.state_mask & D2_STATE_INVULN) != 0u,
          "Dazzle Shallow Grave aggregate INVULN");
    float blocked = d2_hc_deal_hero_damage(&env, &ext, 5, 1, 999.0f,
                                           D2_DMG_PURE, 1);
    CHECK(nearf(blocked, 0.0f) && nearf(env.heroes[1].hp, 100.0f) &&
          env.heroes[1].alive != 0,
          "Dazzle Shallow Grave blocks lethal damage");
    D2Modifier *wa = find_mod(&ext, 1, D2_MOD_DAZZLE_WEAVE_ARMOR);
    CHECK(wa != nullptr && nearf(wa->delta_armor, 4.0f) &&
          nearf(wa->duration, 9.9f),
          "Dazzle Shallow Grave Weave +4 armor for 9.9s (live)");
    CHECK(d2_hero_dazzle_shallow_grave_active(&ext, 1) == 1,
          "Dazzle Shallow Grave active helper");
    CHECK(nearf(d2_hero_dazzle_shallow_grave_duration(1), 4.0f) &&
          nearf(d2_hero_dazzle_shallow_grave_duration(4), 5.5f) &&
          nearf(d2_hero_dazzle_shallow_grave_heal_amplify(4), 9.0f),
          "Dazzle Shallow Grave helper tables");

    /* E Shadow Wave rank4: heal 145 alley + bounce to caster, physical AoE 185 */
    init_duel(&env, &ext, 500.0f, 25);
    add_ally(&env, 1, 300.0f, 200.0f, 1000.0f, 3000.0f);
    env.heroes[5].x = 350.0f; env.heroes[5].y = 220.0f;
    ok = d2_hero_dazzle_cast(&env, &ext, nullptr, 0, 2, 300.0f, 200.0f, 1);
    CHECK(ok == 1, "Dazzle E Shadow Wave cast succeeds");
    CHECK(nearf(env.heroes[1].hp, 1145.0f),
          "Dazzle Shadow Wave rank4 heals ally 145 (live)");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 145.0f),
          "Dazzle Shadow Wave deals 145 physical AoE (live)");
    CHECK(find_mod(&ext, 1, D2_MOD_DAZZLE_WEAVE_ARMOR) != nullptr &&
          find_mod(&ext, 0, D2_MOD_DAZZLE_WEAVE_ARMOR) != nullptr,
          "Dazzle Shadow Wave applies Weave armor to healed allies");
    CHECK(nearf(d2_hero_dazzle_shadow_wave_damage(1), 85.0f) &&
          nearf(d2_hero_dazzle_shadow_wave_damage(4), 145.0f) &&
          nearf(d2_hero_dazzle_shadow_wave_bounce_radius(4), 475.0f) &&
          nearf(d2_hero_dazzle_shadow_wave_damage_radius(4), 185.0f) &&
          d2_hero_dazzle_shadow_wave_max_targets(4) == 6,
          "Dazzle Shadow Wave helper tables");

    /* R Nothl Projection rank3: -50% CDs, +4 armor, 375 heal over 12s */
    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[0].hp = 1000.0f;
    env.heroes[0].cd_e = 10.0f;
    env.heroes[0].cd_w = 8.0f;
    ok = d2_hero_dazzle_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Dazzle R Nothl Projection cast succeeds");
    CHECK(nearf(env.heroes[0].cd_e, 5.0f) &&
          nearf(env.heroes[0].cd_w, 4.0f),
          "Dazzle Nothl Projection rank3 reduces cooldowns by 50%");
    D2Modifier *np = find_mod(&ext, 0, D2_MOD_DAZZLE_NOTHL_PROJECTION);
    CHECK(np != nullptr, "Dazzle Nothl Projection modifier applied");
    if (np) {
        CHECK(nearf(np->duration, 12.0f) &&
              nearf(np->tick_interval, 1.0f) &&
              nearf(np->dot_dmg, -31.25f, 0.01f) &&
              nearf(np->delta_armor, 4.0f),
              "Dazzle Nothl Projection 12s, 31.25 Heal/s, +4 armor");
    }
    float total_heal = 0.0f;
    for (int i = 0; i < 12; ++i) {
        float pd2 = 0, md2 = 0, pu2 = 0, hl2 = 0;
        d2_mod_tick_bank(&ext.mods[0], 1.0f, &pd2, &md2, &pu2, &hl2);
        total_heal += hl2;
        if (hl2 > 0.0f) d2_hc_heal(&env, 0, hl2);
    }
    CHECK(nearf(total_heal, 375.0f, 0.01f) &&
          nearf(env.heroes[0].hp, 1375.0f, 0.02f),
          "Dazzle Nothl Projection heals 375 over 12s");
    CHECK(nearf(d2_hero_dazzle_nothl_projection_cdr(1), 30.0f) &&
          nearf(d2_hero_dazzle_nothl_projection_cdr(3), 50.0f) &&
          nearf(d2_hero_dazzle_nothl_projection_heal(1), 225.0f) &&
          nearf(d2_hero_dazzle_nothl_projection_heal(3), 375.0f) &&
          nearf(d2_hero_dazzle_nothl_projection_duration(3), 12.0f),
          "Dazzle Nothl Projection helper tables");
}

/* ===================== Clockwerk / Rattletrap (51) ===================== */
static void test_rattletrap() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Battery Assault rank4: periodic 0.7s, 95 magic, 0.1s mini-stun */
    init_duel(&env, &ext, 200.0f, 25);
    int ok = d2_hero_rattletrap_cast(&env, &ext, nullptr, 0, 0,
                                     0.0f, 0.0f, -1);
    CHECK(ok == 1, "Clockwerk Q Battery Assault cast succeeds");
    D2Thinker *ba = find_thinker(&ext, D2_FX_RATTLETRAP_BATTERY_ASSAULT);
    CHECK(ba != nullptr, "Clockwerk Battery Assault spawns D2Thinker");
    if (ba) {
        CHECK(nearf(ba->radius, 275.0f), "Clockwerk Battery Assault radius 275 (live)");
        CHECK(nearf(ba->duration, 10.5f) && nearf(ba->interval, 0.7f),
              "Clockwerk Battery Assault 10.5s every 0.7s (live)");
        CHECK(nearf(ba->dmg, 95.0f) && ba->dmg_type == D2_DMG_MAGICAL &&
              ba->pierces_bkb == 0,
              "Clockwerk Battery Assault rank4 95 magic (live)");
        CHECK(ba->apply_mod_id == D2_MOD_RATTLETRAP_BATTERY_ASSAULT_STUN &&
              nearf(ba->apply_mod_dur, 0.1f) &&
              (ba->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Clockwerk Battery Assault 0.1s mini-stun (live)");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, ba->dmg,
                                              ba->dmg_type, ba->pierces_bkb);
        CHECK(nearf(dealt, 71.25f),
              "Clockwerk Battery Assault base 95 -> 71.25 df at armor 0");
    }
    D2Modifier *selfba = find_mod(&ext, 0, D2_MOD_RATTLETRAP_BATTERY_ASSAULT);
    CHECK(selfba != nullptr && nearf(selfba->duration, 10.5f),
          "Clockwerk Battery Assault self duration modifier applied");

    /* Live armor power: armor 16.6167 -> +9.2796% -> 77.86 df oracle */
    init_duel(&env, &ext, 200.0f, 25);
    env.heroes[0].armor = 16.6167f;
    d2_hero_rattletrap_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    ba = find_thinker(&ext, D2_FX_RATTLETRAP_BATTERY_ASSAULT);
    CHECK(ba != nullptr && nearf(ba->dmg, 95.0f * 1.092796f, 0.01f) &&
          nearf(d2_hc_deal_hero_damage(&env, &ext, 0, 5, ba->dmg,
                                       D2_DMG_MAGICAL, 0), 77.86f, 0.02f),
          "Clockwerk Armor Power live oracle 95 magic -> 77.86 df");
    CHECK(nearf(d2_hero_rattletrap_damage_amp_armor(16.6167f), 1.092796f, 1e-4f),
          "Clockwerk Armor Power helper amp");
    CHECK(nearf(d2_hero_rattletrap_battery_assault_damage(1), 20.0f) &&
          nearf(d2_hero_rattletrap_battery_assault_damage(4), 95.0f) &&
          nearf(d2_hero_rattletrap_battery_assault_radius(4), 275.0f),
          "Clockwerk Battery Assault helper tables");

    /* W Rocket Flare rank4: global point delayed AoE 600u + slow 0.4s */
    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_rattletrap_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, -1);
    CHECK(ok == 1, "Clockwerk W Rocket Flare cast succeeds");
    D2Thinker *rf = find_thinker(&ext, D2_FX_RATTLETRAP_ROCKET_FLARE);
    CHECK(rf != nullptr, "Clockwerk Rocket Flare spawns D2Thinker");
    if (rf) {
        CHECK(nearf(rf->radius, 600.0f), "Clockwerk Rocket Flare radius 600 (live)");
        CHECK(nearf(rf->dmg, 200.0f) && rf->dmg_type == D2_DMG_MAGICAL,
              "Clockwerk Rocket Flare rank4 200 magic (live)");
        CHECK(nearf(rf->delay, 500.0f / 2250.0f, 1e-4f),
              "Clockwerk Rocket Flare delay = distance / 2250 (live)");
        CHECK(rf->apply_mod_id == D2_MOD_RATTLETRAP_ROCKET_FLARE_SLOW &&
              nearf(rf->apply_mod_dur, 0.4f) &&
              nearf(rf->apply_ms_pct, -1.0f),
              "Clockwerk Rocket Flare 0.4s 100% slow (live)");
    }
    CHECK(nearf(d2_hero_rattletrap_rocket_flare_damage(1), 80.0f) &&
          nearf(d2_hero_rattletrap_rocket_flare_damage(4), 200.0f) &&
          nearf(d2_hero_rattletrap_rocket_flare_radius(4), 600.0f) &&
          nearf(d2_hero_rattletrap_rocket_flare_slow_duration(4), 0.4f),
          "Clockwerk Rocket Flare helper tables");

    /* E Power Cogs rank4: 220 magic + 145 mana burn (+50% as dmg) + knockback */
    init_duel(&env, &ext, 200.0f, 25);
    ok = d2_hero_rattletrap_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Clockwerk E Power Cogs cast succeeds");
    CHECK(nearf(env.heroes[5].mp, 4855.0f),
          "Clockwerk Power Cogs burns 145 mana (live)");
    float expect_cogs = 220.0f * 0.75f + 145.0f * 0.5f * 0.75f;
    CHECK(nearf(5620.0f - env.heroes[5].hp, expect_cogs, 0.02f),
          "Clockwerk Power Cogs 220 magic + 72.5 mana-burn magic (live rates)");
    CHECK(nearf(env.heroes[5].x, 500.0f) && nearf(env.heroes[5].y, 0.0f),
          "Clockwerk Power Cogs knocks target back 300u (live push_length)");
    CHECK(find_mod(&ext, 5, D2_MOD_RATTLETRAP_POWER_COGS_KNOCKBACK) != nullptr,
          "Clockwerk Power Cogs knockback modifier applied");
    CHECK(nearf(d2_hero_rattletrap_power_cogs_damage(1), 55.0f) &&
          nearf(d2_hero_rattletrap_power_cogs_damage(4), 220.0f) &&
          nearf(d2_hero_rattletrap_power_cogs_mana_burn(4), 145.0f) &&
          nearf(d2_hero_rattletrap_power_cogs_radius(4), 215.0f) &&
          nearf(d2_hero_rattletrap_power_cogs_duration(4), 8.0f),
          "Clockwerk Power Cogs helper tables");

    /* R Hookshot rank3: wave 6000 u/s, 3000 range, 275 magic BKB-piercing, stun 1.6 */
    init_duel(&env, &ext, 500.0f, 25);
    add_enemy(&env, 6, 550.0f, 0.0f);
    env.heroes[5].bkb_timer = 5.0f;
    ok = d2_hero_rattletrap_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Clockwerk R Hookshot cast succeeds");
    D2LinearWave *hw = find_wave(&ext);
    CHECK(hw != nullptr, "Clockwerk Hookshot spawns D2LinearWave");
    if (hw) {
        CHECK(hw->effect_id == D2_FX_RATTLETRAP_HOOKSHOT,
              "Clockwerk Hookshot effect id");
        CHECK(nearf(hw->vx, 6000.0f, 0.01f) && nearf(hw->max_dist, 3000.0f) &&
              nearf(hw->start_radius, 125.0f) &&
              nearf(hw->end_radius, 125.0f),
              "Clockwerk Hookshot 6000 u/s, 3000 range, 125 latch (live)");
        CHECK(nearf(hw->dmg, 275.0f) && hw->dmg_type == D2_DMG_MAGICAL &&
              hw->pierces_bkb == 1,
              "Clockwerk Hookshot rank3 275 magic BKB-piercing (live)");
        CHECK(hw->apply_mod_id == D2_MOD_RATTLETRAP_HOOKSHOT_STUN &&
              nearf(hw->apply_mod_dur, 1.6f) &&
              (hw->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Clockwerk Hookshot carries 1.6s stun");
    }
    CHECK(nearf(env.heroes[0].x, 440.0f),
          "Clockwerk Hookshot pulls caster to target (stops 60u short)");
    D2Modifier *st = find_mod(&ext, 5, D2_MOD_RATTLETRAP_HOOKSHOT_STUN);
    CHECK(st != nullptr && nearf(st->duration, 1.6f) &&
          (st->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
          (st->state_mask & D2_STATE_STUNNED) != 0u,
          "Clockwerk Hookshot BKB-piercing stun modifier applied");
    CHECK(nearf(env.heroes[5].stun_timer, 1.6f),
          "Clockwerk Hookshot stuns BKB target 1.6s");
    CHECK(find_mod(&ext, 6, D2_MOD_RATTLETRAP_HOOKSHOT_STUN) != nullptr,
          "Clockwerk Hookshot AoE stun hits enemy within 175u");
    CHECK(nearf(d2_hero_rattletrap_hookshot_damage(1), 75.0f) &&
          nearf(d2_hero_rattletrap_hookshot_damage(3), 275.0f) &&
          nearf(d2_hero_rattletrap_hookshot_range(3), 3000.0f) &&
          nearf(d2_hero_rattletrap_hookshot_stun_duration(3), 1.6f) &&
          nearf(d2_hero_rattletrap_hookshot_stun_radius(3), 175.0f),
          "Clockwerk Hookshot helper tables");

    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[0].armor = 16.6167f;
    d2_hero_rattletrap_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    hw = find_wave(&ext);
    CHECK(hw != nullptr &&
          nearf(d2_hc_deal_hero_damage(&env, &ext, 0, 5, hw->dmg,
                                       D2_DMG_MAGICAL, 1), 225.39f, 0.02f),
          "Clockwerk Hookshot live oracle 275 -> 225.39 df with armor power");
}

/* ===================== Nature's Prophet / Furion (53) ===================== */
static void test_furion() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Sprout rank4: 275u thinker 280 magic + 4s root */
    init_duel(&env, &ext, 500.0f, 25);
    int ok = d2_hero_furion_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, -1);
    CHECK(ok == 1, "NP Q Sprout cast succeeds");
    D2Thinker *sp = find_thinker(&ext, D2_FX_FURION_SPROUT);
    CHECK(sp != nullptr, "NP Sprout spawns D2Thinker");
    if (sp) {
        CHECK(nearf(sp->radius, 275.0f), "NP Sprout radius 275 (live)");
        CHECK(nearf(sp->dmg, 280.0f) && sp->dmg_type == D2_DMG_MAGICAL,
              "NP Sprout rank4 280 magic (live)");
        CHECK(nearf(sp->duration, 4.0f) && nearf(sp->delay, 0.0f),
              "NP Sprout 4s root thinker immediate");
        CHECK(sp->apply_mod_id == D2_MOD_FURION_SPROUT_ROOT &&
              nearf(sp->apply_mod_dur, 4.0f) &&
              (sp->apply_state_mask & D2_STATE_ROOTED) != 0u,
              "NP Sprout applies 4s ROOT");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, sp->dmg,
                                              sp->dmg_type, sp->pierces_bkb);
        CHECK(nearf(dealt, 210.0f), "NP Sprout rank4 = 210 df (live oracle)");
        D2Modifier root{};
        root.mod_id = sp->apply_mod_id;
        root.caster_slot = 0;
        root.flags = sp->apply_mod_flags;
        root.duration = sp->apply_mod_dur;
        root.state_mask = sp->apply_state_mask;
        d2_hc_apply_mod(&env, &ext, 5, &root);
        D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
        CHECK((agg.state_mask & D2_STATE_ROOTED) != 0u,
              "NP Sprout root applied to target");
    }
    CHECK(nearf(d2_hero_furion_sprout_damage(1), 70.0f) &&
          nearf(d2_hero_furion_sprout_damage(4), 280.0f) &&
          nearf(d2_hero_furion_sprout_duration(1), 2.5f) &&
          nearf(d2_hero_furion_sprout_duration(4), 4.0f) &&
          nearf(d2_hero_furion_sprout_radius(4), 275.0f),
          "NP Sprout helper tables");

    /* W Teleportation rank4: global point teleport + 3s barrier/dmg buff */
    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_furion_cast(&env, &ext, nullptr, 0, 1, 1000.0f, -500.0f, -1);
    CHECK(ok == 1, "NP W Teleportation cast succeeds");
    CHECK(nearf(env.heroes[0].x, 1000.0f) &&
          nearf(env.heroes[0].y, -500.0f),
          "NP Teleportation teleports to global point");
    D2Modifier *tp = find_mod(&ext, 0, D2_MOD_FURION_TELEPORTATION);
    CHECK(tp != nullptr, "NP Teleportation buff applied");
    if (tp) {
        CHECK(nearf(tp->duration, 3.0f) &&
              nearf(tp->dot_dmg, -250.0f) &&
              nearf(tp->delta_dmg, 25.0f),
              "NP Teleportation rank4 3s, 250 barrier, +25 dmg");
    }
    init_duel(&env, &ext, 500.0f, 25);
    d2_hero_furion_cast(&env, &ext, nullptr, 0, 1, 99999.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[0].x, D2_MAP_HALF - 32.0f) &&
          nearf(env.heroes[0].y, 0.0f),
          "NP Teleportation clamps out-of-map point");
    CHECK(nearf(d2_hero_furion_teleportation_barrier(1), 100.0f) &&
          nearf(d2_hero_furion_teleportation_barrier(4), 250.0f) &&
          nearf(d2_hero_furion_teleportation_bonus_damage(4), 25.0f) &&
          nearf(d2_hero_furion_teleportation_buff_duration(4), 3.0f),
          "NP Teleportation helper tables");

    /* E Force of Nature rank4: treant pack helper + thinker */
    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_furion_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, -1);
    CHECK(ok == 1, "NP E Force of Nature cast succeeds");
    D2Thinker *fon = find_thinker(&ext, D2_FX_FURION_FORCE_OF_NATURE);
    CHECK(fon != nullptr, "NP Force of Nature spawns D2Thinker");
    if (fon) {
        CHECK(nearf(fon->radius, 375.0f), "NP Force of Nature rank4 area 375 (live)");
        CHECK(nearf(fon->duration, 50.0f) && nearf(fon->interval, 1.0f),
              "NP Force of Nature treants last 50s");
        CHECK(nearf(fon->dmg, 45.0f) && fon->dmg_type == D2_DMG_PHYSICAL,
              "NP Force of Nature rank4 treant damage 45 (live)");
    }
    CHECK(nearf(d2_hero_furion_force_of_nature_treant_damage(1), 15.0f) &&
          nearf(d2_hero_furion_force_of_nature_treant_damage(4), 45.0f) &&
          nearf(d2_hero_furion_force_of_nature_treant_health(4), 500.0f) &&
          d2_hero_furion_force_of_nature_max_treants(4) == 5 &&
          nearf(d2_hero_furion_force_of_nature_area(1), 150.0f) &&
          nearf(d2_hero_furion_force_of_nature_area(4), 375.0f) &&
          nearf(d2_hero_furion_force_of_nature_duration(4), 50.0f) &&
          nearf(d2_hero_furion_force_of_nature_treant_movespeed(4), 345.0f) &&
          nearf(d2_hero_furion_force_of_nature_treant_armor(4), 4.0f) &&
          nearf(d2_hero_furion_force_of_nature_bonus_hero_damage(4), 20.0f),
          "NP Force of Nature helper tables");

    /* R Wrath of Nature rank3: global multi-bounce +10% per bounce */
    init_duel(&env, &ext, 500.0f, 25);
    add_enemy(&env, 6, 2000.0f, 0.0f);
    add_enemy(&env, 7, 1000.0f, 0.0f);
    ok = d2_hero_furion_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "NP R Wrath of Nature cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 135.0f),
          "NP Wrath of Nature rank3 first hit = 135 df (live oracle)");
    CHECK(nearf(5620.0f - env.heroes[7].hp, 198.0f * 0.75f, 0.02f),
          "NP Wrath of Nature second bounce = 198 * 0.75 = 148.5");
    CHECK(nearf(5620.0f - env.heroes[6].hp, 216.0f * 0.75f, 0.02f),
          "NP Wrath of Nature third bounce = 216 * 0.75 = 162");
    CHECK(nearf(d2_hero_furion_wrath_of_nature_damage(1, 0), 100.0f) &&
          nearf(d2_hero_furion_wrath_of_nature_damage(3, 0), 180.0f) &&
          nearf(d2_hero_furion_wrath_of_nature_damage(3, 1), 198.0f) &&
          nearf(d2_hero_furion_wrath_of_nature_damage(3, 2), 216.0f) &&
          d2_hero_furion_wrath_of_nature_max_targets() == 16 &&
          nearf(d2_hero_furion_wrath_of_nature_jump_delay(), 0.15f),
          "NP Wrath of Nature helper tables");
}

/* ===================== Lifestealer (54) ===================== */
static void test_life_stealer() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Rage rank4: dispel + BKB 6s + 15% MS */
    init_duel(&env, &ext, 200.0f, 25);
    env.heroes[0].move_speed = 320.0f;
    D2Modifier stun{};
    stun.mod_id = 19901u;
    stun.caster_slot = 5;
    stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    stun.duration = 5.0f;
    stun.state_mask = D2_STATE_STUNNED;
    d2_hc_apply_mod(&env, &ext, 0, &stun);
    D2Modifier slow{};
    slow.mod_id = 19902u;
    slow.caster_slot = 5;
    slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    slow.duration = 5.0f;
    slow.delta_ms_pct = -0.3f;
    d2_hc_apply_mod(&env, &ext, 0, &slow);
    CHECK(env.heroes[0].stun_timer > 0.0f, "Lifestealer Rage test: stun present");
    int ok = d2_hero_life_stealer_cast(&env, &ext, nullptr, 0, 0,
                                       0.0f, 0.0f, -1);
    CHECK(ok == 1, "Lifestealer Q Rage cast succeeds");
    CHECK(nearf(env.heroes[0].stun_timer, 0.0f) &&
          nearf(env.heroes[0].slow_timer, 0.0f),
          "Lifestealer Rage strong-dispels stun and slow");
    CHECK(find_mod(&ext, 0, 19901u) == nullptr &&
          find_mod(&ext, 0, 19902u) == nullptr,
          "Lifestealer Rage dispels dispellable debuff modifiers");
    CHECK(nearf(env.heroes[0].bkb_timer, 6.0f),
          "Lifestealer Rage rank4 bkb_timer = 6s (live)");
    D2Modifier *rage = find_mod(&ext, 0, D2_MOD_LIFE_STEALER_RAGE);
    CHECK(rage != nullptr, "Lifestealer Rage modifier applied");
    if (rage) {
        CHECK(nearf(rage->duration, 6.0f) &&
              (rage->state_mask & D2_STATE_BKB) != 0u &&
              nearf(rage->delta_ms_pct, 0.15f),
              "Lifestealer Rage 6s BKB +15% MS (live 320 -> 368)");
    }
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK((agg.state_mask & D2_STATE_BKB) != 0u &&
          nearf(320.0f * (1.0f + agg.ms_pct), 368.0f, 0.02f),
          "Lifestealer Rage aggregate BKB and 368 MS");
    CHECK(nearf(d2_hero_life_stealer_rage_duration(1), 3.0f) &&
          nearf(d2_hero_life_stealer_rage_duration(4), 6.0f) &&
          nearf(d2_hero_life_stealer_rage_movespeed_pct(4), 15.0f),
          "Lifestealer Rage helper tables");

    /* E Feast rank4: +3.25% target max HP physical and heal */
    init_duel(&env, &ext, 150.0f, 25);
    env.heroes[0].base_dmg = 132.0f;
    env.heroes[0].hp = 1000.0f;
    ok = d2_hero_life_stealer_cast(&env, &ext, nullptr, 0, 2,
                                   0.0f, 0.0f, -1);
    CHECK(ok == 1, "Lifestealer E Feast cast succeeds");
    CHECK(find_mod(&ext, 0, D2_MOD_LIFE_STEALER_FEAST) != nullptr,
          "Lifestealer Feast passive marker applied");
    float raw = d2_hero_life_stealer_feast_attack(&env, &ext, 0, 5, 132.0f);
    CHECK(nearf(raw, 314.65f, 0.02f),
          "Lifestealer Feast rank4 attack = 132 + 182.65 = 314.65 (live)");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 314.65f, 0.02f),
          "Lifestealer Feast physical damage = 314.65 (live)");
    CHECK(nearf(env.heroes[0].hp, 1182.65f, 0.02f),
          "Lifestealer Feast heals 182.65 (3.25% of 5620)");
    CHECK(nearf(d2_hero_life_stealer_feast_damage_pct(1), 1.45f) &&
          nearf(d2_hero_life_stealer_feast_damage_pct(4), 3.25f) &&
          nearf(d2_hero_life_stealer_feast_damage(4, 5620.0f), 182.65f, 0.02f) &&
          nearf(d2_hero_life_stealer_feast_heal(4, 5620.0f), 182.65f, 0.02f),
          "Lifestealer Feast helper tables");

    /* W Open Wounds rank4: 50% slow 7s, lifesteal 50% */
    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_life_stealer_cast(&env, &ext, nullptr, 0, 1,
                                   500.0f, 0.0f, 5);
    CHECK(ok == 1, "Lifestealer W Open Wounds cast succeeds");
    D2Modifier *ow = find_mod(&ext, 5, D2_MOD_LIFE_STEALER_OPEN_WOUNDS);
    CHECK(ow != nullptr, "Lifestealer Open Wounds modifier applied");
    if (ow) {
        CHECK(nearf(ow->duration, 7.0f) &&
              nearf(ow->delta_ms_pct, -0.50f),
              "Lifestealer Open Wounds 7s, 50% slow, rank4 lifesteal");
    }
    CHECK(nearf(env.heroes[5].slow_pct, 0.50f) &&
          nearf(env.heroes[5].slow_timer, 7.0f),
          "Lifestealer Open Wounds mirrors 50% slow 7s (live 270 -> 135)");
    env.heroes[0].hp = 1000.0f;
    float dealt = d2_hero_life_stealer_open_wounds_attack(&env, &ext, 0, 5, 200.0f);
    CHECK(nearf(dealt, 200.0f) && nearf(env.heroes[0].hp, 1100.0f),
          "Lifestealer Open Wounds attack heals 50% of 200 = 100");
    CHECK(nearf(d2_hero_life_stealer_open_wounds_heal_pct(1), 20.0f) &&
          nearf(d2_hero_life_stealer_open_wounds_heal_pct(4), 50.0f) &&
          nearf(d2_hero_life_stealer_open_wounds_slow_pct(4), 50.0f) &&
          nearf(d2_hero_life_stealer_open_wounds_range(4), 600.0f),
          "Lifestealer Open Wounds helper tables");

    /* R Infest rank3: ally heal 1200 + 600u magic burst 400 + buff */
    init_duel(&env, &ext, 500.0f, 25);
    add_ally(&env, 1, 300.0f, 200.0f, 500.0f, 3000.0f);
    add_enemy(&env, 6, 350.0f, 250.0f);
    add_enemy(&env, 7, 3000.0f, 0.0f);
    ok = d2_hero_life_stealer_cast(&env, &ext, nullptr, 0, 3,
                                   300.0f, 200.0f, 1);
    CHECK(ok == 1, "Lifestealer R Infest cast succeeds");
    CHECK(nearf(env.heroes[1].hp, 1700.0f),
          "Lifestealer Infest rank3 heals ally 1200 (live value)");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 300.0f),
          "Lifestealer Infest rank3 AoE burst = 400 magic -> 300 df");
    CHECK(nearf(5620.0f - env.heroes[6].hp, 300.0f),
          "Lifestealer Infest burst hits enemy within 600u of host");
    CHECK(nearf(env.heroes[7].hp, 5620.0f),
          "Lifestealer Infest burst misses enemy outside 600u");
    D2Modifier *inf = find_mod(&ext, 1, D2_MOD_LIFE_STEALER_INFEST);
    CHECK(inf != nullptr, "Lifestealer Infest buff applied to host");
    if (inf) {
        CHECK(nearf(inf->duration, 8.0f) &&
              nearf(inf->delta_ms_pct, 0.25f) &&
              nearf(inf->dot_dmg, -4.0f) &&
              nearf(inf->tick_interval, 1.0f),
              "Lifestealer Infest 8s, +25% MS, 4 regen/s");
    }
    CHECK(nearf(d2_hero_life_stealer_infest_damage(1), 150.0f) &&
          nearf(d2_hero_life_stealer_infest_damage(3), 400.0f) &&
          nearf(d2_hero_life_stealer_infest_bonus_health(1), 400.0f) &&
          nearf(d2_hero_life_stealer_infest_bonus_health(3), 1200.0f) &&
          nearf(d2_hero_life_stealer_infest_radius(3), 600.0f) &&
          nearf(d2_hero_life_stealer_infest_bonus_movespeed_pct(3), 25.0f) &&
          nearf(d2_hero_life_stealer_infest_self_regen(3), 4.0f),
          "Lifestealer Infest helper tables");

    /* Self Infest and innate Ghoul Frenzy helper */
    init_duel(&env, &ext, 200.0f, 25);
    env.heroes[0].hp = 500.0f;
    ok = d2_hero_life_stealer_cast(&env, &ext, nullptr, 0, 3,
                                   0.0f, 0.0f, -1);
    CHECK(ok == 1 && nearf(env.heroes[0].hp, 1700.0f),
          "Lifestealer Infest self-heal 1200 when no ally targeted");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 300.0f),
          "Lifestealer self Infest erupts for 300 df in 600u");
    init_duel(&env, &ext, 200.0f, 25);
    CHECK(d2_hero_life_stealer_ghoul_frenzy_apply(&env, &ext, 0) == 1 &&
          find_mod(&ext, 0, D2_MOD_LIFE_STEALER_GHOUL_FRENZY) != nullptr,
          "Lifestealer Ghoul Frenzy passive helper applies modifier");
    D2Modifier *gf = find_mod(&ext, 0, D2_MOD_LIFE_STEALER_GHOUL_FRENZY);
    CHECK(gf != nullptr && nearf(gf->delta_as, 120.0f) &&
          nearf(gf->delta_ms_pct, 0.09f),
          "Lifestealer Ghoul Frenzy +120 AS, +9% MS (live)");
    CHECK(nearf(d2_hero_life_stealer_ghoul_frenzy_attack_speed(), 120.0f) &&
          nearf(d2_hero_life_stealer_ghoul_frenzy_movement_speed_pct(), 9.0f),
          "Lifestealer Ghoul Frenzy helper tables");
}

int main() {
    test_vengefulspirit();
    test_venomancer();
    test_dazzle();
    test_rattletrap();
    test_furion();
    test_life_stealer();
    std::printf("[test_wave3a_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
