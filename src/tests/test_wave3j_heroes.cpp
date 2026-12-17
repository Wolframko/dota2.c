#include "heroes/hero_marci.cuh"
#include "heroes/hero_primal_beast.cuh"
#include "heroes/hero_muerta.cuh"
#include "heroes/hero_largo.cuh"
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
    env->rng_state = 0x1234567u;
    D2Hero *c = &env->heroes[0];
    c->alive = 1; c->team = 0; c->hero_id = hero_id;
    c->x = 0.0f; c->y = 0.0f; c->z = 0.0f; c->yaw = 0.0f;
    c->level = 30; c->max_hp = 2420.0f; c->hp = 2420.0f;
    c->max_mp = 1500.0f; c->mp = 1500.0f;
    c->move_speed = 300.0f; c->attack_range = 150.0f;
    c->magic_resist = 0.25f; c->armor = 0.0f;
    c->base_dmg = 150.0f; c->bat = 1.7f;

    D2Hero *t = &env->heroes[5];
    t->alive = 1; t->team = 1; t->hero_id = 1;
    t->x = dummy_x; t->y = 0.0f; t->z = 0.0f;
    t->level = 1; t->max_hp = 5620.0f; t->hp = 5620.0f;
    t->max_mp = 5000.0f; t->mp = 5000.0f;
    t->move_speed = 270.0f; t->magic_resist = (float)dummy_mr_pct / 100.0f;
    t->armor = 0.0f; t->base_dmg = 0.0f;
}

static void add_enemy(D2EnvState *env, int slot, float x, float y,
                      float max_hp = 5620.0f) {
    D2Hero *e = &env->heroes[slot];
    e->alive = 1; e->team = 1; e->hero_id = 1;
    e->x = x; e->y = y; e->level = 1;
    e->max_hp = max_hp; e->hp = max_hp;
    e->max_mp = 5000.0f; e->mp = 5000.0f;
    e->move_speed = 270.0f; e->magic_resist = 0.25f;
    e->armor = 0.0f; e->base_dmg = 0.0f;
}

static void add_ally(D2EnvState *env, int slot, float x, float y,
                     float max_hp = 2000.0f) {
    D2Hero *a = &env->heroes[slot];
    a->alive = 1; a->team = 0; a->x = x; a->y = y;
    a->level = 30; a->max_hp = max_hp; a->hp = max_hp;
    a->max_mp = 1000.0f; a->mp = 1000.0f;
    a->move_speed = 270.0f; a->magic_resist = 0.25f;
    a->armor = 0.0f; a->base_dmg = 0.0f;
}

static D2Modifier *find_mod(D2HeroExtState *ext, int hero, uint16_t mod_id) {
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == mod_id) return m;
    }
    return nullptr;
}

static D2Thinker *find_thinker_effect(D2HeroExtState *ext, uint16_t effect_id) {
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        D2Thinker *t = &ext->thinkers[i];
        if (t->active && t->effect_id == effect_id) return t;
    }
    return nullptr;
}

static D2LinearWave *find_wave_effect(D2HeroExtState *ext, uint16_t effect_id) {
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i) {
        D2LinearWave *w = &ext->waves[i];
        if (w->active && w->effect_id == effect_id) return w;
    }
    return nullptr;
}

/* ===================== Marci (136) ===================== */
static void test_marci() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Dispose rank4: throw 150u target to 250u behind, 330 magic AoE + slow/stun */
    init_duel(&env, &ext, 136, 150.0f, 25);
    add_enemy(&env, 6, -100.0f, 0.0f);
    add_enemy(&env, 7, 900.0f, 0.0f);
    int ok = d2_hero_marci_cast(&env, &ext, nullptr, 0, 0, 150.0f, 0.0f, 5);
    CHECK(ok == 1, "Marci Q Dispose cast succeeds");
    CHECK(nearf(env.heroes[5].x, -250.0f, 0.01f) &&
          nearf(env.heroes[5].y, 0.0f, 0.01f),
          "Marci Dispose throws target 250u behind Marci");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 247.5f, 0.01f) &&
          nearf(5620.0f - env.heroes[6].hp, 247.5f, 0.01f) &&
          nearf(env.heroes[7].hp, 5620.0f),
          "Marci Dispose 330 magic -> 247.5 df in 300u landing AoE");
    D2Modifier *sl = find_mod(&ext, 5, D2_MOD_MARCI_GRAPPLE_SLOW);
    CHECK(sl != nullptr && nearf(sl->duration, 3.0f) &&
          nearf(sl->delta_ms_pct, -0.50f) &&
          nearf(env.heroes[5].slow_pct, 0.50f) &&
          nearf(env.heroes[5].slow_timer, 3.0f),
          "Marci Dispose 50% slow for 3s");
    D2Modifier *st = find_mod(&ext, 5, D2_MOD_MARCI_GRAPPLE_STUN);
    CHECK(st != nullptr && nearf(st->duration, 0.5f) &&
          (st->state_mask & D2_STATE_STUNNED) != 0u &&
          nearf(env.heroes[5].stun_timer, 0.5f),
          "Marci Dispose 0.5s air stun");
    CHECK(find_mod(&ext, 6, D2_MOD_MARCI_GRAPPLE_SLOW) != nullptr &&
          find_mod(&ext, 7, D2_MOD_MARCI_GRAPPLE_SLOW) == nullptr,
          "Marci Dispose slow only in 300u landing radius");
    CHECK(nearf(d2_hero_marci_grapple_damage(1), 60.0f) &&
          nearf(d2_hero_marci_grapple_damage(4), 330.0f) &&
          nearf(d2_hero_marci_grapple_slow_pct(1), 0.20f) &&
          nearf(d2_hero_marci_grapple_slow_pct(4), 0.50f) &&
          nearf(d2_hero_marci_grapple_radius(), 300.0f) &&
          nearf(d2_hero_marci_grapple_cast_range(), 175.0f) &&
          nearf(d2_hero_marci_grapple_air_duration(), 0.5f) &&
          nearf(d2_hero_marci_grapple_throw_distance(), 250.0f) &&
          nearf(d2_hero_marci_grapple_slow_duration(), 3.0f),
          "Marci Dispose rank helpers");
    init_duel(&env, &ext, 136, 300.0f, 25);
    CHECK(d2_hero_marci_cast(&env, &ext, nullptr, 0, 0, 300.0f, 0.0f, 5) == 0,
          "Marci Dispose rejects target outside 175 range");

    /* W Rebound rank4: leap to ally, +25% MS 4s, 300u 300 magic + 1.7s stun */
    init_duel(&env, &ext, 136, 400.0f, 25);
    env.heroes[5].y = 200.0f;
    add_ally(&env, 1, 300.0f, 200.0f);
    ok = d2_hero_marci_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 1);
    CHECK(ok == 1, "Marci W Rebound cast succeeds");
    CHECK(nearf(env.heroes[0].x, 300.0f, 0.01f) &&
          nearf(env.heroes[0].y, 200.0f, 0.01f),
          "Marci Rebound leaps to targeted ally");
    D2Modifier *ms = find_mod(&ext, 1, D2_MOD_MARCI_COMPANION_MS);
    CHECK(ms != nullptr && nearf(ms->duration, 4.0f) &&
          nearf(ms->delta_ms_pct, 0.25f) &&
          nearf(d2_mod_aggregate(&ext.mods[1]).ms_pct, 0.25f),
          "Marci Rebound ally +25% MS for 4s");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 225.0f, 0.01f),
          "Marci Rebound 300 magic -> 225 df in 300u landing area");
    D2Modifier *rst = find_mod(&ext, 5, D2_MOD_MARCI_COMPANION_STUN);
    CHECK(rst != nullptr && nearf(rst->duration, 1.7f) &&
          (rst->state_mask & D2_STATE_STUNNED) != 0u &&
          nearf(env.heroes[5].stun_timer, 1.7f),
          "Marci Rebound 1.7s landing stun");
    CHECK(nearf(d2_hero_marci_companion_run_damage(1), 75.0f) &&
          nearf(d2_hero_marci_companion_run_damage(4), 300.0f) &&
          nearf(d2_hero_marci_companion_run_stun(1), 0.8f) &&
          nearf(d2_hero_marci_companion_run_stun(4), 1.7f) &&
          nearf(d2_hero_marci_companion_run_range(1), 450.0f) &&
          nearf(d2_hero_marci_companion_run_range(4), 750.0f) &&
          nearf(d2_hero_marci_companion_run_radius(), 300.0f) &&
          nearf(d2_hero_marci_companion_run_ally_ms_pct(), 0.25f) &&
          nearf(d2_hero_marci_companion_run_ally_duration(), 4.0f) &&
          nearf(d2_hero_marci_companion_run_move_speed(), 1700.0f),
          "Marci Rebound rank helpers");
    init_duel(&env, &ext, 136, 500.0f, 25);
    add_ally(&env, 1, 1000.0f, 0.0f);
    CHECK(d2_hero_marci_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 1) == 0,
          "Marci Rebound rejects ally outside 750 range");

    /* E Bodyguard rank4: +30% self dmg passive, ally 75% share, 7s buffs */
    init_duel(&env, &ext, 136, 500.0f, 25);
    add_ally(&env, 1, 300.0f, 200.0f);
    ok = d2_hero_marci_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, 1);
    CHECK(ok == 1, "Marci E Bodyguard cast succeeds");
    D2Modifier *bs = find_mod(&ext, 0, D2_MOD_MARCI_BODYGUARD_SELF);
    CHECK(bs != nullptr && nearf(bs->duration, -1.0f) &&
          nearf(bs->delta_dmg, 45.0f, 0.01f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 45.0f, 0.01f),
          "Marci Bodyguard passive +30% base dmg = +45");
    D2Modifier *bc = find_mod(&ext, 0, D2_MOD_MARCI_BODYGUARDED);
    D2Modifier *ba = find_mod(&ext, 1, D2_MOD_MARCI_BODYGUARDED);
    CHECK(bc != nullptr && nearf(bc->duration, 7.0f) &&
          ba != nullptr && nearf(ba->duration, 7.0f) &&
          nearf(ba->delta_dmg, 33.75f, 0.01f) &&
          nearf(d2_mod_aggregate(&ext.mods[1]).dmg, 33.75f, 0.01f),
          "Marci Bodyguard 7s shared buff + 75% partner bonus dmg");
    CHECK(nearf(d2_hero_marci_bodyguard_bonus_damage_pct(1), 0.12f) &&
          nearf(d2_hero_marci_bodyguard_bonus_damage_pct(4), 0.30f) &&
          nearf(d2_hero_marci_bodyguard_bonus_damage(4, 150.0f), 45.0f) &&
          nearf(d2_hero_marci_bodyguard_lifesteal_pct(1), 0.12f) &&
          nearf(d2_hero_marci_bodyguard_lifesteal_pct(4), 0.30f) &&
          nearf(d2_hero_marci_bodyguard_duration(), 7.0f) &&
          nearf(d2_hero_marci_bodyguard_partner_pct(), 0.75f) &&
          nearf(d2_hero_marci_bodyguard_creep_lifesteal_reduction_pct(), 0.40f) &&
          nearf(d2_hero_marci_bodyguard_attack_range_buffer(), 125.0f) &&
          nearf(d2_hero_marci_bodyguard_counter_cooldown(), 0.45f) &&
          nearf(d2_hero_marci_bodyguard_shared_barrier(1), 120.0f) &&
          nearf(d2_hero_marci_bodyguard_shared_barrier(4), 300.0f) &&
          nearf(d2_hero_marci_bodyguard_barrier_replenish_pct(), 0.30f),
          "Marci Bodyguard rank helpers");
    env.heroes[0].hp = 1000.0f;
    float healed = d2_hero_marci_bodyguard_lifesteal_heal(&env, 0, 100.0f, 4);
    CHECK(nearf(healed, 30.0f, 0.01f) &&
          nearf(env.heroes[0].hp, 1030.0f, 0.01f),
          "Marci Bodyguard lifesteal heal 30% of damage");

    /* R Unleash rank3: +1150 AS / +15% MS 16s, 5 flurry charges, pulse nuke */
    init_duel(&env, &ext, 136, 200.0f, 25);
    ok = d2_hero_marci_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Marci R Unleash cast succeeds");
    D2Modifier *ub = find_mod(&ext, 0, D2_MOD_MARCI_UNLEASH);
    CHECK(ub != nullptr && nearf(ub->duration, 16.0f) &&
          nearf(ub->delta_as, 1150.0f) &&
          nearf(ub->delta_ms_pct, 0.15f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).as, 1150.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).ms_pct, 0.15f),
          "Marci Unleash rank3 +1150 AS/+15% MS for 16s");
    D2Modifier *fl = find_mod(&ext, 0, D2_MOD_MARCI_UNLEASH_FLURRY);
    CHECK(fl != nullptr && fl->stacks == 5 && fl->max_stacks == 5 &&
          nearf(fl->duration, -1.0f),
          "Marci Unleash 5 flurry charges");
    CHECK(nearf(env.heroes[5].hp, 5620.0f),
          "Marci Unleash cast itself deals no direct damage");
    int hits = d2_hero_marci_unleash_pulse(&env, &ext, 0, 3, 0.0f, 0.0f);
    CHECK(hits == 1 && nearf(5620.0f - env.heroes[5].hp, 112.5f, 0.01f),
          "Marci Unleash pulse 150 magic -> 112.5 df in 800u");
    D2Modifier *ps = find_mod(&ext, 5, D2_MOD_MARCI_UNLEASH_PULSE_SLOW);
    CHECK(ps != nullptr && nearf(ps->duration, 2.0f) &&
          nearf(ps->delta_ms_pct, -0.30f) &&
          nearf(ps->delta_as, -100.0f) &&
          nearf(env.heroes[5].slow_pct, 0.30f) &&
          nearf(env.heroes[5].slow_timer, 2.0f),
          "Marci Unleash pulse 30% MS / 100% AS slow for 2s");
    CHECK(nearf(d2_hero_marci_unleash_duration(), 16.0f) &&
          nearf(d2_hero_marci_unleash_bonus_ms_pct(), 0.15f) &&
          nearf(d2_hero_marci_unleash_flurry_as(1), 700.0f) &&
          nearf(d2_hero_marci_unleash_flurry_as(3), 1150.0f) &&
          d2_hero_marci_unleash_charges_per_flurry() == 5 &&
          nearf(d2_hero_marci_unleash_time_between_flurries(), 1.5f) &&
          nearf(d2_hero_marci_unleash_pulse_damage(1), 50.0f) &&
          nearf(d2_hero_marci_unleash_pulse_damage(3), 150.0f) &&
          nearf(d2_hero_marci_unleash_pulse_radius(), 800.0f) &&
          nearf(d2_hero_marci_unleash_pulse_move_slow_pct(), 0.30f) &&
          nearf(d2_hero_marci_unleash_pulse_attack_slow_pct(1), 0.60f) &&
          nearf(d2_hero_marci_unleash_pulse_attack_slow_pct(3), 1.00f) &&
          nearf(d2_hero_marci_unleash_pulse_debuff_duration(), 2.0f),
          "Marci Unleash rank helpers");
}

/* ===================== Primal Beast (137) ===================== */
static void test_primal_beast() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Onslaught rank4: 2000u charge, 360 physical, 200 knockback, 1.6s stun */
    init_duel(&env, &ext, 137, 200.0f, 25);
    add_enemy(&env, 6, 1000.0f, 500.0f);
    int ok = d2_hero_primal_beast_cast(&env, &ext, nullptr, 0, 0,
                                       200.0f, 0.0f, 5);
    CHECK(ok == 1, "Primal Beast Q Onslaught cast succeeds");
    CHECK(nearf(env.heroes[0].x, 2000.0f, 0.01f) &&
          nearf(env.heroes[0].y, 0.0f, 0.01f),
          "Primal Beast Onslaught charges full 2000u");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 360.0f, 0.01f) &&
          nearf(env.heroes[6].hp, 5620.0f),
          "Primal Beast Onslaught 360 physical only in 190u corridor");
    CHECK(nearf(env.heroes[5].x, 400.0f, 0.01f) &&
          nearf(env.heroes[5].y, 0.0f, 0.01f),
          "Primal Beast Onslaught knocks target back 200u");
    D2Modifier *st = find_mod(&ext, 5, D2_MOD_PRIMAL_BEAST_ONSLAUGHT_STUN);
    CHECK(st != nullptr && nearf(st->duration, 1.6f) &&
          (st->state_mask & D2_STATE_STUNNED) != 0u &&
          nearf(env.heroes[5].stun_timer, 1.6f),
          "Primal Beast Onslaught 1.6s stun");
    D2Modifier *oself = find_mod(&ext, 0, D2_MOD_PRIMAL_BEAST_ONSLAUGHT_SELF);
    CHECK(oself != nullptr && nearf(oself->duration, 2.2f) &&
          (oself->state_mask & D2_STATE_DISARMED) != 0u,
          "Primal Beast Onslaught 2.2s self windup disarm");
    CHECK(nearf(d2_hero_primal_beast_onslaught_damage(1), 75.0f) &&
          nearf(d2_hero_primal_beast_onslaught_damage(4), 360.0f) &&
          nearf(d2_hero_primal_beast_onslaught_stun(1), 0.7f) &&
          nearf(d2_hero_primal_beast_onslaught_stun(4), 1.6f) &&
          nearf(d2_hero_primal_beast_onslaught_speed(), 1200.0f) &&
          nearf(d2_hero_primal_beast_onslaught_max_distance(), 2000.0f) &&
          nearf(d2_hero_primal_beast_onslaught_knockback_radius(), 190.0f) &&
          nearf(d2_hero_primal_beast_onslaught_knockback_distance(), 200.0f) &&
          nearf(d2_hero_primal_beast_onslaught_knockback_duration(), 0.2f) &&
          nearf(d2_hero_primal_beast_onslaught_chargeup_time(), 2.2f) &&
          nearf(d2_hero_primal_beast_onslaught_max_charge_time(), 1.7f),
          "Primal Beast Onslaught rank helpers");

    /* W Trample rank4: periodic magical thinker 60 + 35% attack dmg = 112.5 */
    init_duel(&env, &ext, 137, 200.0f, 25);
    ok = d2_hero_primal_beast_cast(&env, &ext, nullptr, 0, 1,
                                   0.0f, 0.0f, 5);
    CHECK(ok == 1, "Primal Beast W Trample cast succeeds");
    D2Thinker *tt = find_thinker_effect(&ext, D2_FX_PRIMAL_BEAST_TRAMPLE);
    CHECK(tt != nullptr, "Primal Beast Trample spawns D2Thinker");
    if (tt) {
        CHECK(nearf(tt->x, 0.0f) && nearf(tt->y, 0.0f) &&
              nearf(tt->radius, 207.0f) &&
              nearf(tt->duration, 5.5f) &&
              nearf(tt->interval, 0.5f) &&
              nearf(tt->dmg, 112.5f, 0.01f) &&
              tt->dmg_type == D2_DMG_MAGICAL,
              "Primal Beast Trample 207u, 5.5s, 0.5s, 112.5 magic");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, tt->dmg,
                                              tt->dmg_type, tt->pierces_bkb);
        CHECK(nearf(dealt, 84.375f, 0.01f),
              "Primal Beast Trample 112.5 magic -> 84.375 df at 25% MR");
    }
    D2Modifier *tself = find_mod(&ext, 0, D2_MOD_PRIMAL_BEAST_TRAMPLE_SELF);
    CHECK(tself != nullptr && nearf(tself->duration, 5.5f) &&
          (tself->state_mask & D2_STATE_DISARMED) != 0u,
          "Primal Beast Trample 5.5s self disarm");
    CHECK(nearf(d2_hero_primal_beast_trample_base_damage(1), 15.0f) &&
          nearf(d2_hero_primal_beast_trample_base_damage(4), 60.0f) &&
          nearf(d2_hero_primal_beast_trample_attack_pct(4), 0.35f) &&
          nearf(d2_hero_primal_beast_trample_damage(4, 200.0f), 130.0f) &&
          nearf(d2_hero_primal_beast_trample_radius(4), 207.0f) &&
          nearf(d2_hero_primal_beast_trample_duration(), 5.5f) &&
          nearf(d2_hero_primal_beast_trample_step_distance(), 140.0f) &&
          nearf(d2_hero_primal_beast_trample_interval(), 0.5f),
          "Primal Beast Trample rank helpers");

    /* E Uproar: stacks max 6 (+40 dmg each), roar armor/dmg + per-stack slow */
    init_duel(&env, &ext, 137, 200.0f, 25);
    int stacks = d2_hero_primal_beast_uproar_add_stack(&env, &ext, 0, 2);
    CHECK(stacks == 2 &&
          d2_hero_primal_beast_uproar_stacks(&ext, 0) == 2 &&
          nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 80.0f, 0.01f),
          "Primal Beast Uproar 2 stacks = +80 passive attack dmg");
    int low = d2_hero_primal_beast_uproar_on_hero_damage(&env, &ext, 0, 49.0f);
    int high = d2_hero_primal_beast_uproar_on_hero_damage(&env, &ext, 0, 50.0f);
    CHECK(low == 0 && high == 3,
          "Primal Beast Uproar gains stack on 50+ hero damage only");
    int capped = d2_hero_primal_beast_uproar_add_stack(&env, &ext, 0, 10);
    CHECK(capped == 6 && nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 240.0f, 0.01f),
          "Primal Beast Uproar caps at 6 stacks (+240 dmg)");
    /* Reset to 2 stacks for a clean roar check */
    init_duel(&env, &ext, 137, 200.0f, 25);
    add_enemy(&env, 6, 1200.0f, 0.0f);
    d2_hero_primal_beast_uproar_add_stack(&env, &ext, 0, 2);
    ok = d2_hero_primal_beast_cast(&env, &ext, nullptr, 0, 2,
                                   0.0f, 0.0f, 5);
    CHECK(ok == 1, "Primal Beast E Uproar cast succeeds");
    D2Modifier *roar = find_mod(&ext, 0, D2_MOD_PRIMAL_BEAST_UPROAR_ROAR);
    CHECK(roar != nullptr && nearf(roar->duration, 7.0f) &&
          nearf(roar->delta_armor, 10.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).armor, 10.0f),
          "Primal Beast Uproar roar +10 armor (2 stacks x 5) for 7s");
    D2Modifier *uslow = find_mod(&ext, 5, D2_MOD_PRIMAL_BEAST_UPROAR_SLOW);
    CHECK(uslow != nullptr && nearf(uslow->duration, 3.0f) &&
          nearf(uslow->delta_ms_pct, -0.20f) &&
          nearf(env.heroes[5].slow_pct, 0.20f) &&
          nearf(env.heroes[5].slow_timer, 3.0f),
          "Primal Beast Uproar 20% slow (2 stacks x 10%) for 3s");
    CHECK(find_mod(&ext, 6, D2_MOD_PRIMAL_BEAST_UPROAR_SLOW) == nullptr,
          "Primal Beast Uproar roar ignores enemy outside 931.5u");
    CHECK(nearf(d2_hero_primal_beast_uproar_bonus_damage_per_stack(1), 10.0f) &&
          nearf(d2_hero_primal_beast_uproar_bonus_damage_per_stack(4), 40.0f) &&
          nearf(d2_hero_primal_beast_uproar_move_slow_per_stack_pct(1), 0.04f) &&
          nearf(d2_hero_primal_beast_uproar_move_slow_per_stack_pct(4), 0.10f) &&
          nearf(d2_hero_primal_beast_uproar_bonus_armor_per_stack(1), 2.0f) &&
          nearf(d2_hero_primal_beast_uproar_bonus_armor_per_stack(4), 5.0f) &&
          d2_hero_primal_beast_uproar_stack_limit() == 6 &&
          nearf(d2_hero_primal_beast_uproar_stack_duration(), 20.0f) &&
          nearf(d2_hero_primal_beast_uproar_roar_duration(), 7.0f) &&
          nearf(d2_hero_primal_beast_uproar_slow_duration(), 3.0f) &&
          nearf(d2_hero_primal_beast_uproar_radius(), 931.5f) &&
          nearf(d2_hero_primal_beast_uproar_damage_limit(), 50.0f),
          "Primal Beast Uproar rank helpers");

    /* R Pulverize rank3: BKB-piercing channel stun + 3 slam magical thinker */
    init_duel(&env, &ext, 137, 150.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    ok = d2_hero_primal_beast_cast(&env, &ext, nullptr, 0, 3,
                                   150.0f, 0.0f, 5);
    CHECK(ok == 1, "Primal Beast R Pulverize cast succeeds");
    D2Modifier *pg = find_mod(&ext, 5, D2_MOD_PRIMAL_BEAST_PULVERIZE_STUN);
    CHECK(pg != nullptr && nearf(pg->duration, 2.3f) &&
          (pg->state_mask & D2_STATE_STUNNED) != 0u &&
          (pg->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
          nearf(env.heroes[5].stun_timer, 2.3f),
          "Primal Beast Pulverize BKB-piercing 2.3s channel stun");
    D2Modifier *pself = find_mod(&ext, 0, D2_MOD_PRIMAL_BEAST_PULVERIZE_SELF);
    CHECK(pself != nullptr && nearf(pself->duration, 2.3f),
          "Primal Beast Pulverize 2.3s self channel marker");
    D2Thinker *pt = find_thinker_effect(&ext, D2_FX_PRIMAL_BEAST_PULVERIZE);
    CHECK(pt != nullptr, "Primal Beast Pulverize spawns D2Thinker");
    if (pt) {
        CHECK(nearf(pt->x, 150.0f) && nearf(pt->y, 0.0f) &&
              nearf(pt->radius, 595.125f) &&
              nearf(pt->delay, 0.0f) &&
              nearf(pt->duration, 2.3f) &&
              nearf(pt->interval, 0.75f) &&
              nearf(pt->dmg, 250.0f) &&
              pt->dmg_type == D2_DMG_MAGICAL &&
              pt->pierces_bkb == 1u &&
              pt->apply_mod_id == D2_MOD_PRIMAL_BEAST_PULVERIZE_MINISTUN &&
              nearf(pt->apply_mod_dur, 0.2f) &&
              (pt->apply_state_mask & D2_STATE_STUNNED) != 0u &&
              (pt->apply_mod_flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
              "Primal Beast Pulverize 595.125u, 2.3s, 0.75s, 250 magic, BKB pierce");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, pt->dmg,
                                              pt->dmg_type, pt->pierces_bkb);
        CHECK(nearf(dealt, 187.5f, 0.01f),
              "Primal Beast Pulverize 250 magic -> 187.5 df even through BKB");
    }
    CHECK(nearf(d2_hero_primal_beast_pulverize_damage(1), 100.0f) &&
          nearf(d2_hero_primal_beast_pulverize_damage(3), 250.0f) &&
          nearf(d2_hero_primal_beast_pulverize_bonus_per_hit(1), 20.0f) &&
          nearf(d2_hero_primal_beast_pulverize_bonus_per_hit(3), 60.0f) &&
          nearf(d2_hero_primal_beast_pulverize_slam_damage(3, 0), 250.0f) &&
          nearf(d2_hero_primal_beast_pulverize_slam_damage(3, 1), 310.0f) &&
          nearf(d2_hero_primal_beast_pulverize_slam_damage(3, 2), 370.0f) &&
          nearf(d2_hero_primal_beast_pulverize_interval(), 0.75f) &&
          nearf(d2_hero_primal_beast_pulverize_channel_time(), 2.3f) &&
          nearf(d2_hero_primal_beast_pulverize_ministun(), 0.2f) &&
          nearf(d2_hero_primal_beast_pulverize_radius(3), 595.125f) &&
          nearf(d2_hero_primal_beast_pulverize_cast_range(), 200.0f) &&
          d2_hero_primal_beast_pulverize_slams() == 3,
          "Primal Beast Pulverize rank helpers");
    init_duel(&env, &ext, 137, 400.0f, 25);
    CHECK(d2_hero_primal_beast_cast(&env, &ext, nullptr, 0, 3,
                                    400.0f, 0.0f, 5) == 0,
          "Primal Beast Pulverize rejects target outside 200 range");
}

/* ===================== Muerta (138) ===================== */
static void test_muerta() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Dead Shot rank4: linear wave 2000 u/s, 1000u, 150u, 325 magic + slow */
    init_duel(&env, &ext, 138, 500.0f, 25);
    int ok = d2_hero_muerta_cast(&env, &ext, nullptr, 0, 0,
                                 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Muerta Q Dead Shot cast succeeds");
    D2LinearWave *w = find_wave_effect(&ext, D2_FX_MUERTA_DEAD_SHOT);
    CHECK(w != nullptr, "Muerta Dead Shot spawns D2LinearWave");
    CHECK(nearf(env.heroes[5].hp, 5620.0f),
          "Muerta Dead Shot wave does not hit before travelling");
    if (w) {
        CHECK(nearf(w->x, 0.0f) && nearf(w->y, 0.0f) &&
              nearf(w->vx, 2000.0f) && nearf(w->vy, 0.0f) &&
              nearf(w->start_radius, 150.0f) &&
              nearf(w->end_radius, 150.0f) &&
              nearf(w->max_dist, 1000.0f) &&
              nearf(w->dmg, 325.0f) &&
              w->dmg_type == D2_DMG_MAGICAL &&
              w->pierces_bkb == 0u &&
              w->apply_mod_id == D2_MOD_MUERTA_DEAD_SHOT_SLOW &&
              nearf(w->apply_mod_dur, 1.0f) &&
              nearf(w->apply_ms_pct, -1.0f) &&
              w->apply_state_mask == 0u,
              "Muerta Dead Shot 2000 speed, 150u, 1000u, 325 magic, 100% slow 1s");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, w->dmg,
                                              w->dmg_type, w->pierces_bkb);
        CHECK(nearf(dealt, 243.75f, 0.01f),
              "Muerta Dead Shot 325 magic -> 243.75 df at 25% MR");
    }
    CHECK(nearf(d2_hero_muerta_dead_shot_damage(1), 100.0f) &&
          nearf(d2_hero_muerta_dead_shot_damage(4), 325.0f) &&
          nearf(d2_hero_muerta_dead_shot_range(), 1000.0f) &&
          nearf(d2_hero_muerta_dead_shot_speed(), 2000.0f) &&
          nearf(d2_hero_muerta_dead_shot_radius(), 150.0f) &&
          nearf(d2_hero_muerta_dead_shot_slow_pct(), 1.0f) &&
          nearf(d2_hero_muerta_dead_shot_slow_duration(), 1.0f) &&
          nearf(d2_hero_muerta_dead_shot_fear_duration(1), 0.8f) &&
          nearf(d2_hero_muerta_dead_shot_fear_duration(4), 1.25f) &&
          nearf(d2_hero_muerta_dead_shot_ricochet_multiplier(), 1.5f) &&
          nearf(d2_hero_muerta_dead_shot_ricochet_radius(), 115.0f),
          "Muerta Dead Shot rank helpers");
    init_duel(&env, &ext, 138, 1200.0f, 25);
    CHECK(d2_hero_muerta_cast(&env, &ext, nullptr, 0, 0,
                              1200.0f, 0.0f, 5) == 0,
          "Muerta Dead Shot rejects target outside 1000 range");

    /* W The Calling rank4: 340u periodic thinker 180 magic + 3s silence + slow */
    init_duel(&env, &ext, 138, 500.0f, 25);
    add_enemy(&env, 6, 1500.0f, 0.0f);
    ok = d2_hero_muerta_cast(&env, &ext, nullptr, 0, 1,
                             500.0f, 0.0f, 5);
    CHECK(ok == 1, "Muerta W The Calling cast succeeds");
    D2Thinker *ct = find_thinker_effect(&ext, D2_FX_MUERTA_THE_CALLING);
    CHECK(ct != nullptr, "Muerta The Calling spawns D2Thinker");
    if (ct) {
        CHECK(nearf(ct->x, 500.0f) && nearf(ct->y, 0.0f) &&
              nearf(ct->radius, 340.0f) &&
              nearf(ct->delay, 0.0f) &&
              nearf(ct->duration, 8.0f) &&
              nearf(ct->interval, 0.5f) &&
              nearf(ct->dmg, 180.0f) &&
              ct->dmg_type == D2_DMG_MAGICAL &&
              ct->pierces_bkb == 0u &&
              ct->apply_mod_id == D2_MOD_MUERTA_THE_CALLING_SILENCE &&
              nearf(ct->apply_mod_dur, 3.0f) &&
              (ct->apply_state_mask & D2_STATE_SILENCED) != 0u &&
              nearf(ct->apply_ms_pct, -0.20f),
              "Muerta The Calling 340u, 8s, 0.5s, 180 magic, 3s silence, -20% slow");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, ct->dmg,
                                              ct->dmg_type, ct->pierces_bkb);
        CHECK(nearf(dealt, 135.0f, 0.01f),
              "Muerta The Calling 180 magic -> 135 df at 25% MR");
    }
    D2Modifier *cs = find_mod(&ext, 5, D2_MOD_MUERTA_THE_CALLING_SLOW);
    CHECK(cs != nullptr && nearf(cs->duration, 0.5f) &&
          nearf(cs->delta_ms_pct, -0.20f) &&
          nearf(env.heroes[5].slow_pct, 0.20f) &&
          nearf(env.heroes[5].slow_timer, 0.5f),
          "Muerta The Calling immediate -20% aura slow 0.5s");
    CHECK(find_mod(&ext, 6, D2_MOD_MUERTA_THE_CALLING_SLOW) == nullptr,
          "Muerta The Calling ignores enemy outside 340u");
    CHECK(nearf(d2_hero_muerta_the_calling_damage(1), 45.0f) &&
          nearf(d2_hero_muerta_the_calling_damage(4), 180.0f) &&
          nearf(d2_hero_muerta_the_calling_duration(1), 5.0f) &&
          nearf(d2_hero_muerta_the_calling_duration(4), 8.0f) &&
          nearf(d2_hero_muerta_the_calling_silence_duration(1), 1.5f) &&
          nearf(d2_hero_muerta_the_calling_silence_duration(4), 3.0f) &&
          nearf(d2_hero_muerta_the_calling_slow_pct(), 0.20f) &&
          nearf(d2_hero_muerta_the_calling_radius(), 340.0f) &&
          nearf(d2_hero_muerta_the_calling_cast_range(), 600.0f) &&
          nearf(d2_hero_muerta_the_calling_hit_radius(), 120.0f) &&
          d2_hero_muerta_the_calling_revenants() == 4,
          "Muerta The Calling rank helpers");

    /* E Gunslinger rank4: PRD 50% extra physical shot, search range +175 */
    init_duel(&env, &ext, 138, 200.0f, 25);
    env.heroes[0].attack_range = 575.0f;
    add_enemy(&env, 6, 500.0f, 0.0f);
    ok = d2_hero_muerta_cast(&env, &ext, nullptr, 0, 2,
                             0.0f, 0.0f, -1);
    CHECK(ok == 1 &&
          find_mod(&ext, 0, D2_MOD_MUERTA_GUNSLINGER) != nullptr,
          "Muerta E Gunslinger toggle passive marker");
    CHECK(nearf(d2_hero_muerta_gunslinger_chance(1), 0.20f) &&
          nearf(d2_hero_muerta_gunslinger_chance(4), 0.50f) &&
          nearf(d2_hero_muerta_gunslinger_search_bonus_range(), 175.0f),
          "Muerta Gunslinger rank helpers");
    ext.prd_streak[0][2] = 100;
    float e6_before = env.heroes[6].hp;
    int proc = d2_hero_muerta_gunslinger_attack(&env, &ext, 0, 5, 0.0f);
    CHECK(proc == 1 && ext.prd_streak[0][2] == 0,
          "Muerta Gunslinger forced PRD proc resets streak");
    CHECK(nearf(e6_before - env.heroes[6].hp, 150.0f, 0.01f) &&
          nearf(env.heroes[5].hp, 5620.0f),
          "Muerta Gunslinger extra shot hits secondary target for 150 physical");

    /* R Pierce the Veil rank3: basic dispel, ethereal/phased, +100% base dmg */
    init_duel(&env, &ext, 138, 200.0f, 25);
    D2Modifier deb{};
    deb.mod_id = 9999u;
    deb.caster_slot = 5;
    deb.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    deb.duration = 5.0f;
    deb.state_mask = D2_STATE_SILENCED;
    d2_hc_apply_mod(&env, &ext, 0, &deb);
    CHECK(find_mod(&ext, 0, 9999u) != nullptr,
          "Muerta Pierce the Veil test debuff applied");
    ok = d2_hero_muerta_cast(&env, &ext, nullptr, 0, 3,
                             200.0f, 0.0f, 5);
    CHECK(ok == 1, "Muerta R Pierce the Veil cast succeeds");
    CHECK(find_mod(&ext, 0, 9999u) == nullptr,
          "Muerta Pierce the Veil basic dispel removes dispellable debuff");
    D2Modifier *buff = find_mod(&ext, 0, D2_MOD_MUERTA_PIERCE_THE_VEIL);
    CHECK(buff != nullptr && nearf(buff->duration, 8.35f) &&
          nearf(buff->delta_dmg, 150.0f) &&
          (buff->state_mask & D2_STATE_PHASED) != 0u &&
          nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 150.0f, 0.01f),
          "Muerta Pierce the Veil 8.35s ethereal/phased +100% base dmg");
    D2Modifier *tr = find_mod(&ext, 0, D2_MOD_MUERTA_PIERCE_TRANSFORM);
    CHECK(tr != nullptr && nearf(tr->duration, 0.35f) &&
          (tr->state_mask & D2_STATE_STUNNED) != 0u &&
          (tr->state_mask & D2_STATE_PHASED) != 0u &&
          nearf(env.heroes[0].stun_timer, 0.35f),
          "Muerta Pierce the Veil 0.35s transform stun/phased");
    CHECK(d2_hero_muerta_pierce_the_veil_is_ethereal(&ext, 0) == 1 &&
          d2_hero_muerta_pierce_the_veil_is_ethereal(&ext, 5) == 0 &&
          d2_hero_muerta_pierce_the_veil_attack_damage_type(&ext, 0, 5) ==
              D2_DMG_MAGICAL &&
          d2_hero_muerta_pierce_the_veil_attack_damage_type(&ext, 5, 5) ==
              D2_DMG_PHYSICAL,
          "Muerta Pierce ethereal makes attacks magical");
    CHECK(nearf(d2_hero_muerta_pierce_the_veil_duration(), 8.0f) &&
          nearf(d2_hero_muerta_pierce_the_veil_transform_time(), 0.35f) &&
          nearf(d2_hero_muerta_pierce_the_veil_base_damage_pct(1), 0.70f) &&
          nearf(d2_hero_muerta_pierce_the_veil_base_damage_pct(3), 1.00f) &&
          nearf(d2_hero_muerta_pierce_the_veil_bonus_damage(1, 100.0f), 70.0f) &&
          nearf(d2_hero_muerta_pierce_the_veil_bonus_damage(3, 150.0f), 150.0f),
          "Muerta Pierce the Veil rank helpers");
}

/* ===================== Largo (155) ===================== */
static void test_largo() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Catchy Lick rank4: dispel, 340 magic, pull 325u, 11.6s +10 regen buff */
    init_duel(&env, &ext, 155, 500.0f, 25);
    D2Modifier e_buff{};
    e_buff.mod_id = 9998u;
    e_buff.caster_slot = 5;
    e_buff.flags = D2_MOD_FLAG_DISPELLABLE;
    e_buff.duration = 5.0f;
    d2_hc_apply_mod(&env, &ext, 5, &e_buff);
    CHECK(find_mod(&ext, 5, 9998u) != nullptr,
          "Largo Catchy Lick test dispellable buff applied");
    int ok = d2_hero_largo_cast(&env, &ext, nullptr, 0, 0,
                                500.0f, 0.0f, 5);
    CHECK(ok == 1, "Largo Q Catchy Lick cast succeeds");
    CHECK(find_mod(&ext, 5, 9998u) == nullptr,
          "Largo Catchy Lick basic dispel removes target buff");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 255.0f, 0.01f),
          "Largo Catchy Lick 340 magic -> 255 df at 25% MR");
    CHECK(nearf(env.heroes[5].x, 175.0f, 0.01f),
          "Largo Catchy Lick pulls enemy 325u toward Largo");
    D2Modifier *kb = find_mod(&ext, 5, D2_MOD_LARGO_CATCHY_LICK_KNOCKBACK);
    CHECK(kb != nullptr && nearf(kb->duration, 0.3f) &&
          (kb->flags & D2_MOD_FLAG_DEBUFF) != 0u,
          "Largo Catchy Lick 0.3s pull/knockback debuff");
    D2Modifier *lb = find_mod(&ext, 0, D2_MOD_LARGO_CATCHY_LICK_BUFF);
    CHECK(lb != nullptr && nearf(lb->duration, 11.6f) &&
          nearf(lb->tick_interval, 1.0f) &&
          nearf(lb->dot_dmg, -10.0f),
          "Largo Catchy Lick 11.6s +10 HP regen buff (Encore +45%)");
    env.heroes[0].hp = 1000.0f;
    float pd = 0.0f, md = 0.0f, pu = 0.0f, hl = 0.0f;
    d2_mod_tick_bank(&ext.mods[0], 1.0f, &pd, &md, &pu, &hl);
    CHECK(nearf(hl, 10.0f, 0.01f) &&
          nearf(d2_hc_heal(&env, 0, hl), 10.0f, 0.01f) &&
          nearf(env.heroes[0].hp, 1010.0f, 0.01f),
          "Largo Catchy Lick regen ticks +10 HP/s");
    CHECK(nearf(d2_hero_largo_catchy_lick_damage(1), 85.0f) &&
          nearf(d2_hero_largo_catchy_lick_damage(4), 340.0f) &&
          nearf(d2_hero_largo_catchy_lick_pull_distance(1), 235.0f) &&
          nearf(d2_hero_largo_catchy_lick_pull_distance(4), 325.0f) &&
          nearf(d2_hero_largo_catchy_lick_pull_distance_ally(), 375.0f) &&
          nearf(d2_hero_largo_catchy_lick_pull_duration(), 0.3f) &&
          nearf(d2_hero_largo_catchy_lick_regeneration(1), 2.5f) &&
          nearf(d2_hero_largo_catchy_lick_regeneration(4), 10.0f) &&
          nearf(d2_hero_largo_catchy_lick_buff_duration(), 11.6f) &&
          nearf(d2_hero_largo_catchy_lick_cast_range(), 700.0f) &&
          nearf(d2_hero_largo_encore_buff_amplification_pct(), 0.45f) &&
          nearf(d2_hero_largo_encore_duration_multiplier(), 1.45f) &&
          nearf(d2_hero_largo_encore_buff_duration(8.0f), 11.6f, 0.01f) &&
          nearf(d2_hero_largo_encore_buff_duration(30.0f), 43.5f, 0.01f),
          "Largo Catchy Lick / Encore rank helpers");
    /* Ally lick: pull 375u, no damage, removes ally debuff */
    init_duel(&env, &ext, 155, 500.0f, 25);
    add_ally(&env, 1, 400.0f, 0.0f);
    env.heroes[1].hp = 1000.0f;
    D2Modifier a_deb{};
    a_deb.mod_id = 9997u;
    a_deb.caster_slot = 5;
    a_deb.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    a_deb.duration = 4.0f;
    a_deb.delta_ms_pct = -0.30f;
    d2_hc_apply_mod(&env, &ext, 1, &a_deb);
    ok = d2_hero_largo_cast(&env, &ext, nullptr, 0, 0,
                            400.0f, 0.0f, 1);
    CHECK(ok == 1 && find_mod(&ext, 1, 9997u) == nullptr,
          "Largo Catchy Lick ally cast dispels ally debuff");
    CHECK(nearf(env.heroes[1].x, 25.0f, 0.01f) &&
          nearf(env.heroes[1].hp, 1000.0f, 0.01f),
          "Largo Catchy Lick pulls ally 375u without damage");
    init_duel(&env, &ext, 155, 800.0f, 25);
    CHECK(d2_hero_largo_cast(&env, &ext, nullptr, 0, 0,
                             800.0f, 0.0f, 5) == 0,
          "Largo Catchy Lick rejects target outside 700 range");

    /* W Frogstomp rank4: delayed 350u periodic thinker, 7x72 magic, 0.1s stun/slow */
    init_duel(&env, &ext, 155, 500.0f, 25);
    ok = d2_hero_largo_cast(&env, &ext, nullptr, 0, 1,
                            500.0f, 0.0f, 5);
    CHECK(ok == 1, "Largo W Frogstomp cast succeeds");
    D2Thinker *ft = find_thinker_effect(&ext, D2_FX_LARGO_FROGSTOMP);
    CHECK(ft != nullptr, "Largo Frogstomp spawns D2Thinker");
    if (ft) {
        CHECK(nearf(ft->x, 500.0f) && nearf(ft->y, 0.0f) &&
              nearf(ft->radius, 350.0f) &&
              nearf(ft->delay, 0.5f) &&
              nearf(ft->duration, 7.0f) &&
              nearf(ft->interval, 1.0f) &&
              nearf(ft->dmg, 72.0f) &&
              ft->dmg_type == D2_DMG_MAGICAL &&
              ft->pierces_bkb == 0u &&
              ft->apply_mod_id == D2_MOD_LARGO_FROGSTOMP_SLOW &&
              nearf(ft->apply_mod_dur, 0.1f) &&
              (ft->apply_state_mask & D2_STATE_STUNNED) != 0u &&
              nearf(ft->apply_ms_pct, -0.30f),
              "Largo Frogstomp 350u, 0.5s delay, 7s, 1s, 72 magic, 30% slow, 0.1s ministun");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, ft->dmg,
                                              ft->dmg_type, ft->pierces_bkb);
        CHECK(nearf(dealt, 54.0f, 0.01f),
              "Largo Frogstomp 72 magic -> 54 df at 25% MR");
    }
    CHECK(nearf(d2_hero_largo_frogstomp_damage(1), 36.0f) &&
          nearf(d2_hero_largo_frogstomp_damage(4), 72.0f) &&
          d2_hero_largo_frogstomp_ticks(1) == 4 &&
          d2_hero_largo_frogstomp_ticks(4) == 7 &&
          nearf(d2_hero_largo_frogstomp_slow_pct(1), 0.12f) &&
          nearf(d2_hero_largo_frogstomp_slow_pct(4), 0.30f) &&
          nearf(d2_hero_largo_frogstomp_delay(), 0.5f) &&
          nearf(d2_hero_largo_frogstomp_radius(), 350.0f) &&
          nearf(d2_hero_largo_frogstomp_interval(), 1.0f) &&
          nearf(d2_hero_largo_frogstomp_stun_duration(), 0.1f) &&
          nearf(d2_hero_largo_frogstomp_cast_range(), 800.0f) &&
          nearf(d2_hero_largo_frogstomp_slow_duration(), 0.75f),
          "Largo Frogstomp rank helpers");

    /* E Croak of Genius rank4: ally buff 43.5s (Encore), -15 mana cost, 40% reverb */
    init_duel(&env, &ext, 155, 500.0f, 25);
    add_ally(&env, 1, 300.0f, 200.0f);
    ok = d2_hero_largo_cast(&env, &ext, nullptr, 0, 2,
                            300.0f, 200.0f, 1);
    CHECK(ok == 1, "Largo E Croak of Genius cast succeeds");
    D2Modifier *cb = find_mod(&ext, 1, D2_MOD_LARGO_CROAK_OF_GENIUS);
    CHECK(cb != nullptr && nearf(cb->duration, 43.5f) &&
          (cb->flags & D2_MOD_FLAG_DEBUFF) == 0u &&
          find_mod(&ext, 0, D2_MOD_LARGO_CROAK_OF_GENIUS) == nullptr,
          "Largo Croak of Genius ally buff 43.5s (Encore +45%)");
    CHECK(nearf(d2_hero_largo_croak_of_genius_duration(1), 21.75f, 0.01f) &&
          nearf(d2_hero_largo_croak_of_genius_duration(4), 43.5f, 0.01f) &&
          nearf(d2_hero_largo_croak_of_genius_damage_portion_pct(1), 0.25f) &&
          nearf(d2_hero_largo_croak_of_genius_damage_portion_pct(4), 0.40f) &&
          nearf(d2_hero_largo_croak_of_genius_damage_duration(), 5.0f) &&
          nearf(d2_hero_largo_croak_of_genius_duration_reduction(), 0.5f) &&
          nearf(d2_hero_largo_croak_of_genius_mana_cost_reduction(), 15.0f) &&
          nearf(d2_hero_largo_croak_of_genius_max_distance(), 2000.0f) &&
          nearf(d2_hero_largo_croak_of_genius_cast_range(), 800.0f) &&
          nearf(d2_hero_largo_croak_of_genius_reverberated_damage(4, 100.0f),
                40.0f),
          "Largo Croak of Genius rank helpers");
    init_duel(&env, &ext, 155, 500.0f, 25);
    add_ally(&env, 1, 1000.0f, 0.0f);
    CHECK(d2_hero_largo_cast(&env, &ext, nullptr, 0, 2,
                             1000.0f, 0.0f, 1) == 0,
          "Largo Croak of Genius rejects ally outside 800 range");

    /* R Amphibian Rhapsody rank3: toggle self marker + Groovin' armor stacks */
    init_duel(&env, &ext, 155, 200.0f, 25);
    ok = d2_hero_largo_cast(&env, &ext, nullptr, 0, 3,
                            0.0f, 0.0f, -1);
    CHECK(ok == 1, "Largo R Amphibian Rhapsody cast succeeds");
    D2Modifier *rm = find_mod(&ext, 0, D2_MOD_LARGO_AMPHIBIAN_RHAPSODY);
    CHECK(rm != nullptr && nearf(rm->duration, -1.0f),
          "Largo Amphibian Rhapsody permanent toggle modifier");
    CHECK(d2_hero_largo_groovin_add_stack(&env, &ext, 0, 3) == 3 &&
          nearf(d2_mod_aggregate(&ext.mods[0]).armor, 12.0f, 0.01f),
          "Largo 3 Groovin' stacks x 4 armor = +12 armor");
    D2Modifier *gm = find_mod(&ext, 0, D2_MOD_LARGO_GROOVIN);
    CHECK(gm != nullptr && gm->stacks == 3 && gm->max_stacks == 5 &&
          nearf(gm->duration, 5.0f) &&
          nearf(gm->delta_armor, 4.0f),
          "Largo Groovin' modifier 3/5 stacks, 5s, 4 armor/stack");
    CHECK(d2_hero_largo_groovin_add_stack(&env, &ext, 0, 10) == 5 &&
          nearf(d2_mod_aggregate(&ext.mods[0]).armor, 20.0f, 0.01f),
          "Largo Groovin' caps at 5 stacks (+20 armor)");
    CHECK(nearf(d2_hero_largo_amphibian_rhapsody_armor_per_stack(1), 2.0f) &&
          nearf(d2_hero_largo_amphibian_rhapsody_armor_per_stack(3), 4.0f) &&
          d2_hero_largo_amphibian_rhapsody_max_stacks() == 5 &&
          nearf(d2_hero_largo_amphibian_rhapsody_stack_duration(), 5.0f) &&
          nearf(d2_hero_largo_amphibian_rhapsody_radius(), 800.0f) &&
          nearf(d2_hero_largo_amphibian_rhapsody_rhythm_interval(), 1.0f) &&
          nearf(d2_hero_largo_amphibian_rhapsody_grace_period(), 0.4f) &&
          nearf(d2_hero_largo_amphibian_rhapsody_song_cost_reduction(1), 1.0f) &&
          nearf(d2_hero_largo_amphibian_rhapsody_song_cost_reduction(3), 2.0f) &&
          nearf(d2_hero_largo_amphibian_rhapsody_total_armor(3, 5), 20.0f),
          "Largo Amphibian Rhapsody rank helpers");

    /* Rhapsody songs */
    init_duel(&env, &ext, 155, 500.0f, 25);
    add_ally(&env, 1, 100.0f, 0.0f);
    int db = d2_hero_largo_song_double_time(&env, &ext, 0, 3);
    D2Modifier *dt = find_mod(&ext, 0, D2_MOD_LARGO_SONG_DOUBLE_TIME);
    CHECK(db == 2 && dt != nullptr && nearf(dt->duration, 1.0f) &&
          nearf(dt->delta_ms_pct, 0.24f) &&
          nearf(dt->delta_status_res, 0.80f),
          "Largo Double Time song +24% MS/+80% slow resist for 1s");
    init_duel(&env, &ext, 155, 200.0f, 25);
    int fh = d2_hero_largo_song_fight_song(&env, &ext, 0, 3);
    CHECK(fh == 1 && nearf(5620.0f - env.heroes[5].hp, 37.5f, 0.01f) &&
          find_mod(&ext, 0, D2_MOD_LARGO_SONG_FIGHT_SONG) != nullptr,
          "Largo Fight Song 50 magic -> 37.5 df + ally buff");
    init_duel(&env, &ext, 155, 500.0f, 25);
    add_ally(&env, 1, 100.0f, 0.0f);
    env.heroes[0].hp = 1000.0f;
    env.heroes[1].hp = 500.0f;
    int gh = d2_hero_largo_song_good_vibrations(&env, &ext, 0, 3);
    CHECK(gh == 2 && nearf(env.heroes[0].hp, 1080.0f, 0.01f) &&
          nearf(env.heroes[1].hp, 580.0f, 0.01f),
          "Largo Good Vibrations heals 80 in 800u");
    CHECK(nearf(d2_hero_largo_song_double_time_ms_bonus(1), 0.16f) &&
          nearf(d2_hero_largo_song_double_time_ms_bonus(3), 0.24f) &&
          nearf(d2_hero_largo_song_double_time_slow_resist(1), 0.70f) &&
          nearf(d2_hero_largo_song_double_time_slow_resist(3), 0.80f) &&
          nearf(d2_hero_largo_song_fight_song_burst_damage(1), 24.0f) &&
          nearf(d2_hero_largo_song_fight_song_burst_damage(3), 50.0f) &&
          nearf(d2_hero_largo_song_fight_song_magic_damage_bonus(1), 20.0f) &&
          nearf(d2_hero_largo_song_fight_song_magic_damage_bonus(3), 30.0f) &&
          nearf(d2_hero_largo_song_fight_song_spell_amp(1), 0.06f) &&
          nearf(d2_hero_largo_song_fight_song_spell_amp(3), 0.10f) &&
          nearf(d2_hero_largo_song_good_vibrations_heal(1), 30.0f) &&
          nearf(d2_hero_largo_song_good_vibrations_heal(3), 80.0f),
          "Largo song rank helpers");
}

int main() {
    test_marci();
    test_primal_beast();
    test_muerta();
    test_largo();
    std::printf("[test_wave3j_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
