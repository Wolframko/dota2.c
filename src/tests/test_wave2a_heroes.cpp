#include "heroes/hero_puck.cuh"
#include "heroes/hero_storm_spirit.cuh"
#include "heroes/hero_ember_spirit.cuh"
#include "heroes/hero_kunkka.cuh"
#include "heroes/hero_faceless_void.cuh"
#include "heroes/hero_slardar.cuh"
#include <cstdio>
#include <cstring>
#include <cmath>

static int g_pass = 0, g_fail = 0;
#define CHECK(cond, msg) do { \
    if (cond) { ++g_pass; } \
    else { ++g_fail; std::fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); } \
} while (0)

static void init_duel(D2EnvState *env, D2HeroExtState *ext,
                      float dummy_x, int dummy_mr_pct) {
    std::memset(env, 0, sizeof(*env));
    std::memset(ext, 0, sizeof(*ext));
    env->rng_state = 0x1234567u;
    D2Hero *c = &env->heroes[0];
    c->alive = 1; c->team = 0; c->x = 0.0f; c->y = 0.0f; c->yaw = 0.0f;
    c->level = 30; c->max_hp = 2420.0f; c->hp = 2420.0f;
    c->magic_resist = 0.25f; c->armor = 0.0f; c->move_speed = 300.0f;
    c->base_dmg = 150.0f;
    D2Hero *t = &env->heroes[5];
    t->alive = 1; t->team = 1; t->x = dummy_x; t->y = 0.0f;
    t->level = 30; t->max_hp = 5620.0f; t->hp = 5620.0f;
    t->magic_resist = (float)dummy_mr_pct / 100.0f;
    t->armor = 0.0f; t->move_speed = 270.0f;
}

static void add_enemy(D2EnvState *env, int slot, float x, float y) {
    D2Hero *e = &env->heroes[slot];
    e->alive = 1; e->team = 1; e->x = x; e->y = y;
    e->level = 30; e->max_hp = 5620.0f; e->hp = 5620.0f;
    e->magic_resist = 0.25f; e->armor = 0.0f; e->move_speed = 270.0f;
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
        if (t->active && (effect_id == 0u || t->effect_id == effect_id)) return t;
    }
    return nullptr;
}

static D2LinearWave *find_wave(D2HeroExtState *ext) {
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i)
        if (ext->waves[i].active) return &ext->waves[i];
    return nullptr;
}

static bool nearf(float a, float b, float eps = 1e-3f) {
    return std::fabs(a - b) <= eps;
}

/* ===================== Puck (13) ===================== */
static void test_puck() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Illusory Orb rank 4: 280 raw magic -> 210 df, 225u radius, 750u/s, 1950u */
    init_duel(&env, &ext, 500.0f, 25);
    int ok = d2_hero_puck_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Puck Q cast succeeds");
    D2LinearWave *orb = find_wave(&ext);
    CHECK(orb != nullptr, "Puck Illusory Orb spawns D2LinearWave");
    if (orb) {
        CHECK(orb->effect_id == D2_FX_PUCK_ORB, "Puck Orb effect id");
        CHECK(orb->dmg_type == D2_DMG_MAGICAL, "Puck Orb magical");
        CHECK(orb->pierces_bkb == 0, "Puck Orb does not pierce BKB");
        CHECK(nearf(orb->dmg, 280.0f), "Puck Orb rank4 damage = 280");
        CHECK(nearf(orb->max_dist, 1950.0f), "Puck Orb max distance = 1950");
        CHECK(nearf(orb->vx, 750.0f, 0.01f) && nearf(orb->vy, 0.0f, 0.01f),
              "Puck Orb speed = 750 toward target");
        CHECK(nearf(orb->start_radius, 225.0f) && nearf(orb->end_radius, 225.0f),
              "Puck Orb radius = 225");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, orb->dmg,
                                              orb->dmg_type, orb->pierces_bkb);
        CHECK(nearf(dealt, 210.0f), "Puck Orb rank4 = 210.0 (live df oracle)");
    }
    CHECK(nearf(d2_hero_puck_illusory_orb_damage(1), 70.0f) &&
          nearf(d2_hero_puck_illusory_orb_damage(4), 280.0f),
          "Puck Orb damage table 70..280");

    /* W Waning Rift rank 4: blink 350 max, 240 raw -> 180 df, 3.5s silence */
    init_duel(&env, &ext, 200.0f, 25);
    float hp0 = env.heroes[5].hp;
    ok = d2_hero_puck_cast(&env, &ext, nullptr, 0, 1, 200.0f, 0.0f, 5);
    CHECK(ok == 1, "Puck W cast succeeds");
    CHECK(nearf(env.heroes[0].x, 200.0f, 0.01f) &&
          nearf(env.heroes[0].y, 0.0f, 0.01f), "Puck Waning Rift blinks to point");
    CHECK(nearf(hp0 - env.heroes[5].hp, 180.0f),
          "Puck Waning Rift rank4 = 180.0 (live df oracle)");
    D2Modifier *sil = find_mod(&ext, 5, D2_MOD_PUCK_SILENCE);
    CHECK(sil != nullptr, "Puck Waning Rift silence modifier applied");
    if (sil) {
        CHECK(nearf(sil->duration, 3.5f), "Puck Waning Rift silence = 3.5s");
        CHECK((sil->state_mask & D2_STATE_SILENCED) != 0u,
              "Puck Waning Rift applies SILENCE state");
    }
    CHECK(nearf(env.heroes[5].silence_timer, 3.5f),
          "Puck Waning Rift mirrors silence_timer 3.5s");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK((agg.state_mask & D2_STATE_SILENCED) != 0u,
          "Puck Waning Rift aggregate silence state");

    init_duel(&env, &ext, 200.0f, 25);
    d2_hero_puck_cast(&env, &ext, nullptr, 0, 1, 1000.0f, 0.0f, 5);
    CHECK(nearf(env.heroes[0].x, 350.0f, 0.01f), "Puck Waning Rift blink clamps to 350");

    /* E Phase Shift rank 4: 3.25s INVULN */
    init_duel(&env, &ext, 200.0f, 25);
    ok = d2_hero_puck_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Puck E cast succeeds");
    D2Modifier *ph = find_mod(&ext, 0, D2_MOD_PUCK_PHASE);
    CHECK(ph != nullptr, "Puck Phase Shift self modifier applied");
    if (ph) {
        CHECK(nearf(ph->duration, 3.25f), "Puck Phase Shift rank4 duration = 3.25s");
        CHECK((ph->state_mask & D2_STATE_INVULN) != 0u,
              "Puck Phase Shift applies INVULN state");
    }
    agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK((agg.state_mask & D2_STATE_INVULN) != 0u,
          "Puck Phase Shift aggregate INVULN");
    float self_dmg = d2_hc_deal_hero_damage(&env, &ext, 0, 0, 500.0f,
                                            D2_DMG_MAGICAL, 1);
    CHECK(nearf(self_dmg, 0.0f), "Puck Phase Shift blocks all damage");
    CHECK(nearf(d2_hero_puck_phase_shift_duration(1), 1.0f) &&
          nearf(d2_hero_puck_phase_shift_duration(4), 3.25f),
          "Puck Phase Shift duration table 1..3.25s");

    /* R Dream Coil rank 3: 325 raw -> 243.75 df, 0.5 mini-stun, 6s coil */
    init_duel(&env, &ext, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    hp0 = env.heroes[5].hp;
    ok = d2_hero_puck_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Puck R cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 243.75f, 0.01f),
          "Puck Dream Coil rank3 = 243.75 (live df oracle)");
    D2Modifier *stun = find_mod(&ext, 5, D2_MOD_PUCK_COIL_STUN);
    CHECK(stun != nullptr && nearf(stun->duration, 0.5f) &&
          (stun->state_mask & D2_STATE_STUNNED) != 0u,
          "Puck Dream Coil mini-stun 0.5s");
    CHECK(nearf(env.heroes[5].stun_timer, 0.5f), "Puck Dream Coil stun_timer 0.5s");
    D2Modifier *coil = find_mod(&ext, 5, D2_MOD_PUCK_COIL);
    CHECK(coil != nullptr && nearf(coil->duration, 6.0f),
          "Puck Dream Coil leash modifier 6.0s");
    CHECK(nearf(d2_hero_puck_dream_coil_initial_damage(1), 175.0f) &&
          nearf(d2_hero_puck_dream_coil_initial_damage(3), 325.0f) &&
          nearf(d2_hero_puck_dream_coil_break_damage(3), 400.0f) &&
          nearf(d2_hero_puck_dream_coil_break_radius(1), 600.0f) &&
          nearf(d2_hero_puck_dream_coil_break_stun(3), 2.5f),
          "Puck Dream Coil helper tables");

    /* Dream Coil vs BKB: damage reduced, stun/leash blocked */
    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    ext.ability_lvl[0][3] = 3;
    hp0 = env.heroes[5].hp;
    d2_hero_puck_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(nearf(hp0 - env.heroes[5].hp, 97.5f, 0.01f),
          "Puck Dream Coil vs BKB = 325 * 0.30 = 97.5");
    CHECK(find_mod(&ext, 5, D2_MOD_PUCK_COIL) == nullptr &&
          find_mod(&ext, 5, D2_MOD_PUCK_COIL_STUN) == nullptr,
          "Puck Dream Coil stun/leash blocked by BKB");
}

/* ===================== Storm Spirit (17) ===================== */
static void test_storm_spirit() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Static Remnant rank 4: delayed 0.75s thinker, 280 raw -> 210 df */
    init_duel(&env, &ext, 500.0f, 25);
    int ok = d2_hero_storm_spirit_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Storm Q cast succeeds");
    D2Thinker *rem = find_thinker(&ext, D2_FX_STORM_REMNANT);
    CHECK(rem != nullptr, "Storm Static Remnant spawns D2Thinker");
    if (rem) {
        CHECK(rem->dmg_type == D2_DMG_MAGICAL, "Storm Static Remnant magical");
        CHECK(rem->pierces_bkb == 0, "Storm Static Remnant does not pierce BKB");
        CHECK(nearf(rem->dmg, 280.0f), "Storm Static Remnant rank4 damage = 280");
        CHECK(nearf(rem->radius, 300.0f), "Storm Static Remnant radius = 300");
        CHECK(nearf(rem->delay, 0.75f), "Storm Static Remnant delay = 0.75s");
        CHECK(nearf(rem->x, 500.0f) && nearf(rem->y, 0.0f),
              "Storm Static Remnant at cast point");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, rem->dmg,
                                              rem->dmg_type, rem->pierces_bkb);
        CHECK(nearf(dealt, 210.0f), "Storm Static Remnant = 210.0 on 25% MR dummy");
    }
    CHECK(nearf(d2_hero_storm_static_remnant_damage(1), 100.0f) &&
          nearf(d2_hero_storm_static_remnant_damage(4), 280.0f),
          "Storm Static Remnant damage table 100..280");

    /* W Electric Vortex rank 4: 2s stun, pull 300u toward caster (stops 60u away) */
    init_duel(&env, &ext, 250.0f, 25);
    ok = d2_hero_storm_spirit_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Storm W cast succeeds");
    D2Modifier *vx = find_mod(&ext, 5, D2_MOD_STORM_VORTEX);
    CHECK(vx != nullptr, "Storm Electric Vortex modifier applied");
    if (vx) {
        CHECK(nearf(vx->duration, 2.0f), "Storm Electric Vortex rank4 duration = 2.0s");
        CHECK((vx->state_mask & D2_STATE_STUNNED) != 0u,
              "Storm Electric Vortex applies STUNNED");
    }
    CHECK(nearf(env.heroes[5].stun_timer, 2.0f),
          "Storm Electric Vortex stun_timer = 2.0s");
    CHECK(nearf(env.heroes[5].x, 60.0f, 0.01f),
          "Storm Electric Vortex pulls target to 60u from caster");
    CHECK(nearf(d2_hero_storm_vortex_pull(1), 180.0f) &&
          nearf(d2_hero_storm_vortex_pull(4), 300.0f) &&
          nearf(d2_hero_storm_vortex_duration(4), 2.0f),
          "Storm Electric Vortex tables 180..300 / 1.1..2.0s");

    init_duel(&env, &ext, 250.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_storm_spirit_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 5);
    CHECK(env.heroes[5].stun_timer <= 0.0f &&
          find_mod(&ext, 5, D2_MOD_STORM_VORTEX) == nullptr,
          "Storm Electric Vortex stun blocked by BKB");
    CHECK(nearf(env.heroes[5].x, 250.0f, 0.01f),
          "Storm Electric Vortex pull blocked by BKB");

    /* E Overload rank 4: 100 raw -> 75 df, -80% MS / -90 AS for 0.8s */
    init_duel(&env, &ext, 150.0f, 25);
    ok = d2_hero_storm_spirit_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Storm E cast succeeds");
    CHECK(find_mod(&ext, 0, D2_MOD_STORM_OVERLOAD) != nullptr,
          "Storm Overload passive marker applied");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 75.0f),
          "Storm Overload rank4 = 75.0 on 25% MR dummy");
    D2Modifier *os = find_mod(&ext, 5, D2_MOD_STORM_OVERLOAD_SLOW);
    CHECK(os != nullptr, "Storm Overload slow modifier applied");
    if (os) {
        CHECK(nearf(os->duration, 0.8f), "Storm Overload slow = 0.8s");
        CHECK(nearf(os->delta_ms_pct, -0.80f), "Storm Overload MS slow = -80%");
        CHECK(nearf(os->delta_as, -90.0f), "Storm Overload AS slow = -90");
    }
    CHECK(nearf(env.heroes[5].slow_pct, 0.80f) &&
          nearf(env.heroes[5].slow_timer, 0.8f),
          "Storm Overload mirrors slow 80% for 0.8s");
    CHECK(nearf(d2_hero_storm_overload_damage(1), 25.0f) &&
          nearf(d2_hero_storm_overload_damage(4), 100.0f),
          "Storm Overload damage table 25..100");

    /* R Ball Lightning rank 3: 500u travel, 14 per 100u -> 70 raw -> 52.5 df */
    init_duel(&env, &ext, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_storm_spirit_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Storm R cast succeeds");
    CHECK(nearf(env.heroes[0].x, 500.0f, 0.01f) &&
          nearf(env.heroes[0].y, 0.0f, 0.01f),
          "Storm Ball Lightning blinks to target point");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 52.5f, 0.01f),
          "Storm Ball Lightning 500u rank3 = 52.5 df (14/100u)");
    CHECK(nearf(d2_hero_storm_ball_lightning_damage(3, 500.0f), 70.0f) &&
          nearf(d2_hero_storm_ball_lightning_damage(1, 500.0f), 30.0f) &&
          nearf(d2_hero_storm_ball_lightning_damage(3, 250.0f), 35.0f),
          "Storm Ball Lightning distance-scaled damage table");
    D2Modifier *bl = find_mod(&ext, 0, D2_MOD_STORM_BALL);
    CHECK(bl != nullptr && (bl->state_mask & D2_STATE_INVULN) != 0u,
          "Storm Ball Lightning grants INVULN while traveling");
    if (bl) CHECK(nearf(bl->duration, 500.0f / 2300.0f, 1e-4f),
                  "Storm Ball Lightning travel time = 500/2300s");

    init_duel(&env, &ext, 200.0f, 25);
    ext.ability_lvl[0][3] = 3;
    d2_hero_storm_spirit_cast(&env, &ext, nullptr, 0, 3, 200.0f, 0.0f, 5);
    CHECK(nearf(5620.0f - env.heroes[5].hp, 21.0f, 0.01f),
          "Storm Ball Lightning 200u rank3 = 21.0 df");
}

/* ===================== Ember Spirit (106) ===================== */
static void test_ember_spirit() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Searing Chains rank 4: ROOT + 100 DPS over 2.8s in 0.5s ticks -> 5x37.5 */
    init_duel(&env, &ext, 350.0f, 25);
    int ok = d2_hero_ember_spirit_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Ember Q cast succeeds");
    D2Modifier *sc = find_mod(&ext, 5, D2_MOD_EMBER_SEARING);
    CHECK(sc != nullptr, "Ember Searing Chains modifier applied");
    if (sc) {
        CHECK(nearf(sc->duration, 2.8f), "Ember Searing Chains rank4 duration = 2.8s");
        CHECK(nearf(sc->tick_interval, 0.5f), "Ember Searing Chains tick = 0.5s");
        CHECK(nearf(sc->dot_dmg, 50.0f), "Ember Searing Chains 50 raw per tick");
        CHECK(sc->dot_dmg_type == D2_DMG_MAGICAL, "Ember Searing Chains magical DoT");
        CHECK((sc->state_mask & D2_STATE_ROOTED) != 0u,
              "Ember Searing Chains applies ROOT");
    }
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK((agg.state_mask & D2_STATE_ROOTED) != 0u,
          "Ember Searing Chains aggregate ROOT");
    int ticks = 0;
    float dot_total = 0.0f;
    for (int i = 0; i < 30; ++i) {
        float pd = 0.0f, md = 0.0f, pud = 0.0f, heal = 0.0f;
        d2_mod_tick_bank(&ext.mods[5], 0.1f, &pd, &md, &pud, &heal);
        if (md > 0.0f) {
            ++ticks;
            dot_total += d2_hc_deal_hero_damage(&env, &ext, 0, 5, md,
                                                D2_DMG_MAGICAL, 0);
        }
    }
    CHECK(ticks == 5, "Ember Searing Chains ticks 5 times over 2.8s");
    CHECK(nearf(dot_total, 187.5f, 0.02f),
          "Ember Searing Chains total = 5 * 37.5 = 187.5 (live oracle)");

    /* Q hits at most 2 nearest enemies in radius 400 */
    init_duel(&env, &ext, 350.0f, 25);
    add_enemy(&env, 6, 390.0f, 0.0f);
    add_enemy(&env, 7, 600.0f, 0.0f);
    d2_hero_ember_spirit_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(find_mod(&ext, 5, D2_MOD_EMBER_SEARING) != nullptr &&
          find_mod(&ext, 6, D2_MOD_EMBER_SEARING) != nullptr &&
          find_mod(&ext, 7, D2_MOD_EMBER_SEARING) == nullptr,
          "Ember Searing Chains hits 2 nearest enemies in 400u radius");

    /* W Sleight of Fist rank 4: 161 attack + 160 bonus = 321 physical (live oracle) */
    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[0].base_dmg = 161.0f;
    add_enemy(&env, 6, 900.0f, 0.0f);
    add_enemy(&env, 7, 1150.0f, 0.0f);
    ok = d2_hero_ember_spirit_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Ember W cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 321.0f),
          "Ember Sleight of Fist rank4 = 321 physical (live oracle)");
    CHECK(nearf(5620.0f - env.heroes[6].hp, 321.0f),
          "Ember Sleight hits enemy at 400u inside 550u radius");
    CHECK(nearf(env.heroes[7].hp, 5620.0f),
          "Ember Sleight misses enemy at 650u outside 550u radius");
    D2Modifier *sl = find_mod(&ext, 0, D2_MOD_EMBER_SLEIGHT);
    CHECK(sl != nullptr, "Ember Sleight self modifier applied");
    if (sl) {
        CHECK((sl->state_mask & D2_STATE_INVULN) != 0u &&
              (sl->state_mask & D2_STATE_DISARMED) != 0u,
              "Ember Sleight grants INVULN + DISARMED");
        CHECK(nearf(sl->duration, 0.5f), "Ember Sleight 2-target duration = 0.5s");
    }
    CHECK(nearf(d2_hero_ember_sleight_bonus(1), 40.0f) &&
          nearf(d2_hero_ember_sleight_bonus(4), 160.0f) &&
          nearf(d2_hero_ember_sleight_radius(4), 550.0f),
          "Ember Sleight radius/bonus tables");

    /* E Flame Guard rank 4: 18s barrier 300, periodic 500u radius 10 raw/0.2s */
    init_duel(&env, &ext, 350.0f, 25);
    ok = d2_hero_ember_spirit_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Ember E cast succeeds");
    D2Thinker *fg = find_thinker(&ext, D2_FX_EMBER_FLAME_GUARD);
    CHECK(fg != nullptr, "Ember Flame Guard spawns D2Thinker");
    if (fg) {
        CHECK(fg->dmg_type == D2_DMG_MAGICAL, "Ember Flame Guard magical");
        CHECK(fg->pierces_bkb == 0, "Ember Flame Guard does not pierce BKB");
        CHECK(nearf(fg->radius, 500.0f), "Ember Flame Guard radius = 500");
        CHECK(nearf(fg->delay, 0.0f), "Ember Flame Guard immediate");
        CHECK(nearf(fg->duration, 18.0f), "Ember Flame Guard duration = 18s");
        CHECK(nearf(fg->interval, 0.2f), "Ember Flame Guard tick = 0.2s");
        CHECK(nearf(fg->dmg, 10.0f), "Ember Flame Guard 10 raw per 0.2s tick");
        float tick_dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, fg->dmg,
                                                  fg->dmg_type, fg->pierces_bkb);
        CHECK(nearf(tick_dealt, 7.5f), "Ember Flame Guard tick = 7.5 df (live oracle)");
    }
    D2Modifier *fgb = find_mod(&ext, 0, D2_MOD_EMBER_FLAME_GUARD);
    CHECK(fgb != nullptr, "Ember Flame Guard self barrier modifier applied");
    if (fgb) {
        CHECK(nearf(fgb->duration, 18.0f), "Ember Flame Guard buff = 18s");
        CHECK(nearf(fgb->dot_dmg, -300.0f), "Ember Flame Guard barrier pool = 300");
    }
    CHECK(nearf(d2_hero_ember_flame_guard_absorb(1), 60.0f) &&
          nearf(d2_hero_ember_flame_guard_absorb(4), 300.0f) &&
          nearf(d2_hero_ember_flame_guard_dps(4), 50.0f) &&
          nearf(d2_hero_ember_flame_guard_duration(4), 18.0f),
          "Ember Flame Guard helper tables");

    /* R Activate Fire Remnant rank 3: blink + 270 raw -> 202.5 df in 450u */
    init_duel(&env, &ext, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_ember_spirit_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Ember R cast succeeds");
    CHECK(nearf(env.heroes[0].x, 500.0f, 0.01f),
          "Ember Activate Fire Remnant blinks to target");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 202.5f, 0.01f),
          "Ember Activate Fire Remnant rank3 = 202.5 (live df oracle)");
    CHECK(nearf(d2_hero_ember_remnant_damage(1), 100.0f) &&
          nearf(d2_hero_ember_remnant_damage(3), 270.0f),
          "Ember Activate Fire Remnant damage table 100..270");
}

/* ===================== Kunkka (23) ===================== */
static void test_kunkka() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Torrent rank 4: 1.6s delay, 250u, 320 over 8 ticks (40 raw -> 30 df) */
    init_duel(&env, &ext, 500.0f, 25);
    int ok = d2_hero_kunkka_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Kunkka Q cast succeeds");
    D2Thinker *tor = find_thinker(&ext, D2_FX_KUNKKA_TORRENT);
    CHECK(tor != nullptr, "Kunkka Torrent spawns D2Thinker");
    if (tor) {
        CHECK(tor->dmg_type == D2_DMG_MAGICAL, "Kunkka Torrent magical");
        CHECK(tor->pierces_bkb == 0, "Kunkka Torrent does not pierce BKB");
        CHECK(nearf(tor->radius, 250.0f), "Kunkka Torrent radius = 250");
        CHECK(nearf(tor->delay, 1.6f), "Kunkka Torrent delay = 1.6s");
        CHECK(nearf(tor->duration, 1.4f), "Kunkka Torrent stun window = 1.4s");
        CHECK(nearf(tor->interval, 0.2f), "Kunkka Torrent tick = 0.2s");
        CHECK(nearf(tor->dmg, 40.0f), "Kunkka Torrent 40 raw/tick (320/8)");
        CHECK(tor->apply_mod_id == D2_MOD_KUNKKA_TORRENT_STUN &&
              nearf(tor->apply_mod_dur, 1.4f) &&
              (tor->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Kunkka Torrent applies 1.4s stun");
        float tick_dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, tor->dmg,
                                                  tor->dmg_type, tor->pierces_bkb);
        CHECK(nearf(tick_dealt, 30.0f), "Kunkka Torrent tick = 30.0 df (live oracle)");
        D2Modifier st{};
        st.mod_id = tor->apply_mod_id;
        st.caster_slot = 0;
        st.flags = tor->apply_mod_flags;
        st.duration = tor->apply_mod_dur;
        st.state_mask = tor->apply_state_mask;
        d2_hc_apply_mod(&env, &ext, 5, &st);
        CHECK(nearf(env.heroes[5].stun_timer, 1.4f), "Kunkka Torrent stun applied 1.4s");
    }
    D2Thinker *tors = find_thinker(&ext, D2_FX_KUNKKA_TORRENT_SLOW);
    CHECK(tors != nullptr, "Kunkka Torrent spawns slow thinker");
    if (tors) {
        CHECK(nearf(tors->delay, 1.6f) && nearf(tors->radius, 250.0f),
              "Kunkka Torrent slow lands with impact");
        CHECK(tors->apply_mod_id == D2_MOD_KUNKKA_TORRENT_SLOW &&
              nearf(tors->apply_mod_dur, 5.4f) &&
              nearf(tors->apply_ms_pct, -0.40f),
              "Kunkka Torrent slow = -40% for 5.4s (1.4 + 4)");
    }
    CHECK(nearf(d2_hero_kunkka_torrent_damage(1), 110.0f) &&
          nearf(d2_hero_kunkka_torrent_damage(4), 320.0f) &&
          nearf(d2_hero_kunkka_torrent_slow_duration(4), 4.0f),
          "Kunkka Torrent tables 110..320 / slow 1..4s");

    /* W Tidebringer rank 4: +140 attack damage, cleave cone 1025u */
    init_duel(&env, &ext, 150.0f, 25);
    ok = d2_hero_kunkka_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Kunkka W cast succeeds");
    D2Modifier *tb = find_mod(&ext, 0, D2_MOD_KUNKKA_TIDEBRINGER);
    CHECK(tb != nullptr, "Kunkka Tidebringer passive modifier applied");
    if (tb) {
        CHECK(nearf(tb->delta_dmg, 140.0f), "Kunkka Tidebringer rank4 +140 damage");
        CHECK(tb->duration < 0.0f, "Kunkka Tidebringer passive duration -1");
    }
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.dmg, 140.0f), "Kunkka Tidebringer aggregate damage +140");
    CHECK(nearf(d2_hero_kunkka_tidebringer_bonus(1), 35.0f) &&
          nearf(d2_hero_kunkka_tidebringer_bonus(4), 140.0f) &&
          nearf(d2_hero_kunkka_tidebringer_range(4), 1025.0f),
          "Kunkka Tidebringer bonus/range tables");

    init_duel(&env, &ext, 150.0f, 25);
    add_enemy(&env, 6, 400.0f, 50.0f);
    add_enemy(&env, 7, 400.0f, 400.0f);
    d2_hero_kunkka_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    int hits = d2_hero_kunkka_tidebringer_cleave(&env, &ext, 0, 4, 150.0f, 0.0f, 5);
    CHECK(hits == 2, "Kunkka Tidebringer cleave hits primary + cone target");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 290.0f),
          "Kunkka Tidebringer primary = 150 + 140 = 290 physical");
    CHECK(nearf(5620.0f - env.heroes[6].hp, 435.0f),
          "Kunkka Tidebringer cone target = 290 * 150% = 435 physical");
    CHECK(nearf(env.heroes[7].hp, 5620.0f),
          "Kunkka Tidebringer misses outside cleave cone");

    /* E X Marks the Spot rank 4: 3s enemy debuff marker */
    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_kunkka_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Kunkka E cast succeeds");
    D2Modifier *xm = find_mod(&ext, 5, D2_MOD_KUNKKA_XMARKS);
    CHECK(xm != nullptr, "Kunkka X Marks the Spot modifier applied");
    if (xm) {
        CHECK(nearf(xm->duration, 3.0f), "Kunkka X Marks enemy duration = 3.0s");
        CHECK((xm->flags & D2_MOD_FLAG_DEBUFF) != 0u,
              "Kunkka X Marks is a debuff marker");
    }
    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_kunkka_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, 5);
    CHECK(find_mod(&ext, 5, D2_MOD_KUNKKA_XMARKS) == nullptr,
          "Kunkka X Marks blocked by BKB");

    /* R Ghostship rank 3: 3.077s delay, 450u, 550 raw -> 412.5 df, 1.2s stun, Rum */
    init_duel(&env, &ext, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_kunkka_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Kunkka R cast succeeds");
    D2Thinker *gs = find_thinker(&ext, D2_FX_KUNKKA_GHOSTSHIP);
    CHECK(gs != nullptr, "Kunkka Ghostship spawns D2Thinker");
    if (gs) {
        CHECK(gs->dmg_type == D2_DMG_MAGICAL, "Kunkka Ghostship magical");
        CHECK(gs->pierces_bkb == 0, "Kunkka Ghostship does not pierce BKB");
        CHECK(nearf(gs->radius, 450.0f), "Kunkka Ghostship radius = 450");
        CHECK(nearf(gs->delay, 2000.0f / 650.0f, 1e-4f),
              "Kunkka Ghostship delay = 2000/650s");
        CHECK(nearf(gs->dmg, 550.0f), "Kunkka Ghostship rank3 damage = 550");
        CHECK(gs->apply_mod_id == D2_MOD_KUNKKA_GHOST_STUN &&
              nearf(gs->apply_mod_dur, 1.2f) &&
              (gs->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Kunkka Ghostship applies 1.2s stun");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, gs->dmg,
                                              gs->dmg_type, gs->pierces_bkb);
        CHECK(nearf(dealt, 412.5f, 0.01f),
              "Kunkka Ghostship = 412.5 df (live oracle)");
        D2Modifier st{};
        st.mod_id = gs->apply_mod_id;
        st.caster_slot = 0;
        st.flags = gs->apply_mod_flags;
        st.duration = gs->apply_mod_dur;
        st.state_mask = gs->apply_state_mask;
        d2_hc_apply_mod(&env, &ext, 5, &st);
        CHECK(nearf(env.heroes[5].stun_timer, 1.2f), "Kunkka Ghostship stun applied 1.2s");
    }
    D2Modifier *rum = find_mod(&ext, 0, D2_MOD_KUNKKA_RUM);
    CHECK(rum != nullptr, "Kunkka Ghostship applies Rum buff to ally in path");
    if (rum) {
        CHECK(nearf(rum->duration, 10.0f), "Kunkka Rum duration = 10s (5 * 2)");
        CHECK(nearf(rum->delta_ms_pct, 0.305f, 1e-4f),
              "Kunkka Rum MS = +30.5% at level 30 (15.25 * 2)");
    }
    CHECK(find_mod(&ext, 5, D2_MOD_KUNKKA_RUM) == nullptr,
          "Kunkka Ghostship does not give Rum to enemies");
    CHECK(nearf(d2_hero_kunkka_ghostship_damage(1), 350.0f) &&
          nearf(d2_hero_kunkka_ghostship_damage(3), 550.0f),
          "Kunkka Ghostship damage table 350..550");
}

/* ===================== Faceless Void (41) ===================== */
static void test_faceless_void() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Time Walk rank 4: blink 800 max, heals recent damage, INVULN walk */
    init_duel(&env, &ext, 200.0f, 25);
    d2_hc_deal_hero_damage(&env, &ext, 5, 0, 500.0f, D2_DMG_PURE, 1);
    CHECK(nearf(env.heroes[0].hp, 1920.0f), "FV Time Walk test: 500 recent damage");
    d2_hero_fv_time_walk_record(&env, &ext, 0, 500.0f);
    int ok = d2_hero_faceless_void_cast(&env, &ext, nullptr, 0, 0, 200.0f, 0.0f, 5);
    CHECK(ok == 1, "FV Q cast succeeds");
    CHECK(nearf(env.heroes[0].x, 200.0f, 0.01f),
          "FV Time Walk blinks to target point");
    CHECK(nearf(env.heroes[0].hp, 2420.0f, 0.01f),
          "FV Time Walk heals 500 recent damage");
    CHECK(find_mod(&ext, 0, D2_MOD_FV_TIME_WALK_TRACK) == nullptr,
          "FV Time Walk consumes recent-damage tracker");
    D2Modifier *tw = find_mod(&ext, 0, D2_MOD_FV_TIME_WALK_MOVING);
    CHECK(tw != nullptr, "FV Time Walk moving modifier applied");
    if (tw) {
        CHECK(nearf(tw->duration, 200.0f / 3000.0f, 1e-4f),
              "FV Time Walk travel duration = 200/3000s");
        CHECK((tw->state_mask & D2_STATE_INVULN) != 0u &&
              (tw->state_mask & D2_STATE_STUNNED) != 0u,
              "FV Time Walk grants INVULN + STUNNED during walk");
    }
    CHECK(nearf(d2_hero_fv_time_walk_range(1), 650.0f) &&
          nearf(d2_hero_fv_time_walk_range(4), 800.0f),
          "FV Time Walk range table 650..800");

    init_duel(&env, &ext, 5000.0f, 25);
    d2_hero_faceless_void_cast(&env, &ext, nullptr, 0, 0, 5000.0f, 0.0f, 5);
    CHECK(nearf(env.heroes[0].x, 800.0f, 0.01f), "FV Time Walk clamps to 800");

    /* W Time Dilation rank 4: 700u AoE, 9s, -7% MS/-7 AS, 12 raw/s -> 9 df/s */
    init_duel(&env, &ext, 200.0f, 25);
    ok = d2_hero_faceless_void_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "FV W cast succeeds");
    D2Modifier *td = find_mod(&ext, 5, D2_MOD_FV_TIME_DILATION);
    CHECK(td != nullptr, "FV Time Dilation modifier applied");
    if (td) {
        CHECK(nearf(td->duration, 9.0f), "FV Time Dilation rank4 duration = 9s");
        CHECK(nearf(td->tick_interval, 1.0f), "FV Time Dilation tick = 1s");
        CHECK(nearf(td->dot_dmg, 12.0f), "FV Time Dilation 12 raw per stack per tick");
        CHECK(td->dot_dmg_type == D2_DMG_MAGICAL, "FV Time Dilation magical DoT");
        CHECK(nearf(td->delta_ms_pct, -0.07f), "FV Time Dilation MS slow = -7%");
        CHECK(nearf(td->delta_as, -7.0f), "FV Time Dilation AS slow = -7");
    }
    CHECK(nearf(env.heroes[5].slow_pct, 0.07f) &&
          nearf(env.heroes[5].slow_timer, 9.0f),
          "FV Time Dilation mirrors 7% slow for 9s");
    int ticks = 0;
    float dot_total = 0.0f;
    for (int i = 0; i < 100; ++i) {
        float pd = 0.0f, md = 0.0f, pud = 0.0f, heal = 0.0f;
        d2_mod_tick_bank(&ext.mods[5], 0.1f, &pd, &md, &pud, &heal);
        if (md > 0.0f) {
            ++ticks;
            dot_total += d2_hc_deal_hero_damage(&env, &ext, 0, 5, md,
                                                D2_DMG_MAGICAL, 0);
        }
    }
    CHECK(ticks == 9, "FV Time Dilation ticks 9 times over 9s");
    CHECK(nearf(dot_total, 81.0f, 0.05f),
          "FV Time Dilation total = 9 * 9 = 81.0 (live oracle)");
    CHECK(nearf(d2_hero_fv_time_dilation_slow_pct(1), 4.0f) &&
          nearf(d2_hero_fv_time_dilation_dmg_per_stack(4), 12.0f),
          "FV Time Dilation slow/damage tables 4..7 / 6..12");

    /* E Time Lock: passive marker + PRD proc 30 raw -> 22.5 df + BKB-pierce freeze */
    init_duel(&env, &ext, 150.0f, 25);
    ok = d2_hero_faceless_void_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "FV E cast succeeds");
    CHECK(find_mod(&ext, 0, D2_MOD_FV_TIME_LOCK_PASSIVE) != nullptr,
          "FV Time Lock passive marker applied");
    ext.prd_streak[0][2] = 100; /* threshold >= 1 guarantees a proc */
    int proc = d2_hero_fv_time_lock_proc(&env, &ext, 0, 5, 4);
    CHECK(proc == 1, "FV Time Lock PRD proc succeeds (forced streak)");
    CHECK(ext.prd_streak[0][2] == 0, "FV Time Lock PRD streak resets on proc");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 22.5f),
          "FV Time Lock rank4 bonus = 22.5 df (live oracle)");
    D2Modifier *frz = find_mod(&ext, 5, D2_MOD_FV_TIME_LOCK_FREEZE);
    CHECK(frz != nullptr, "FV Time Lock freeze modifier applied");
    if (frz) {
        CHECK(nearf(frz->duration, 0.5f), "FV Time Lock freeze = 0.5s");
        CHECK((frz->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
              "FV Time Lock freeze pierces BKB");
        CHECK((frz->state_mask & D2_STATE_STUNNED) != 0u,
              "FV Time Lock freeze applies STUNNED");
    }
    CHECK(nearf(env.heroes[5].stun_timer, 0.5f), "FV Time Lock stun_timer 0.5s");
    CHECK(nearf(d2_hero_fv_time_lock_chance(1), 0.12f) &&
          nearf(d2_hero_fv_time_lock_chance(4), 0.24f) &&
          nearf(d2_hero_fv_time_lock_bonus_damage(1), 18.0f) &&
          nearf(d2_hero_fv_time_lock_bonus_damage(4), 30.0f),
          "FV Time Lock PRD chance/bonus tables");

    init_duel(&env, &ext, 150.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    ext.prd_streak[0][2] = 100;
    proc = d2_hero_fv_time_lock_proc(&env, &ext, 0, 5, 4);
    CHECK(proc == 1, "FV Time Lock proc vs BKB");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 9.0f, 0.01f),
          "FV Time Lock bonus vs BKB = 30 * 0.30 = 9.0");
    CHECK(nearf(env.heroes[5].stun_timer, 0.5f) &&
          find_mod(&ext, 5, D2_MOD_FV_TIME_LOCK_FREEZE) != nullptr,
          "FV Time Lock freeze stuns through BKB");

    /* R Chronosphere rank 3: 500u radius, 4.75s BKB-piercing stun D2Thinker */
    init_duel(&env, &ext, 450.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_faceless_void_cast(&env, &ext, nullptr, 0, 3, 450.0f, 0.0f, 5);
    CHECK(ok == 1, "FV R cast succeeds");
    D2Thinker *ch = find_thinker(&ext, D2_FX_FV_CHRONO);
    CHECK(ch != nullptr, "FV Chronosphere spawns D2Thinker");
    if (ch) {
        CHECK(nearf(ch->radius, 500.0f), "FV Chronosphere radius = 500");
        CHECK(nearf(ch->delay, 0.0f), "FV Chronosphere immediate");
        CHECK(nearf(ch->duration, 4.75f), "FV Chronosphere rank3 duration = 4.75s");
        CHECK(ch->pierces_bkb == 1, "FV Chronosphere thinker pierces BKB");
        CHECK(ch->apply_mod_id == D2_MOD_FV_CHRONO_STUN &&
              nearf(ch->apply_mod_dur, 4.75f) &&
              (ch->apply_state_mask & D2_STATE_STUNNED) != 0u &&
              (ch->apply_mod_flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
              "FV Chronosphere applies BKB-piercing stun");
    }
    CHECK(nearf(env.heroes[5].stun_timer, 4.75f),
          "FV Chronosphere stuns target 4.75s");
    D2Modifier *cs = find_mod(&ext, 5, D2_MOD_FV_CHRONO_STUN);
    CHECK(cs != nullptr && (cs->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
          "FV Chronosphere stun modifier pierces BKB");
    D2Modifier *csp = find_mod(&ext, 0, D2_MOD_FV_CHRONO_SPEED);
    CHECK(csp != nullptr && nearf(csp->delta_ms_flat, 700.0f),
          "FV Chronosphere self speed +700 -> 1000 total");
    CHECK(nearf(d2_hero_fv_chronosphere_duration(1), 3.75f) &&
          nearf(d2_hero_fv_chronosphere_duration(3), 4.75f) &&
          nearf(d2_hero_fv_chronosphere_radius(3), 500.0f),
          "FV Chronosphere duration/radius tables");

    init_duel(&env, &ext, 450.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    ext.ability_lvl[0][3] = 3;
    d2_hero_faceless_void_cast(&env, &ext, nullptr, 0, 3, 450.0f, 0.0f, 5);
    CHECK(nearf(env.heroes[5].stun_timer, 4.75f) &&
          find_mod(&ext, 5, D2_MOD_FV_CHRONO_STUN) != nullptr,
          "FV Chronosphere stuns BKB target (pierces BKB)");
}

/* ===================== Slardar (28) ===================== */
static void test_slardar() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Guardian Sprint rank 4: 10s +34% MS, PHASED */
    init_duel(&env, &ext, 200.0f, 25);
    int ok = d2_hero_slardar_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Slardar Q cast succeeds");
    D2Modifier *sp = find_mod(&ext, 0, D2_MOD_SLARDAR_SPRINT);
    CHECK(sp != nullptr, "Slardar Guardian Sprint modifier applied");
    if (sp) {
        CHECK(nearf(sp->duration, 10.0f), "Slardar Sprint duration = 10s");
        CHECK(nearf(sp->delta_ms_pct, 0.34f, 1e-4f), "Slardar Sprint rank4 MS = +34%");
        CHECK((sp->state_mask & D2_STATE_PHASED) != 0u,
              "Slardar Sprint applies PHASED");
    }
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.ms_pct, 0.34f, 1e-4f) &&
          (agg.state_mask & D2_STATE_PHASED) != 0u,
          "Slardar Sprint aggregate +34% MS + PHASED");
    CHECK(nearf(d2_hero_slardar_sprint_bonus_pct(1), 10.0f) &&
          nearf(d2_hero_slardar_sprint_bonus_pct(4), 34.0f),
          "Slardar Sprint MS table 10..34%");

    /* W Slithereen Crush rank 4: 300 physical, 0.8s stun, -35% MS/AS for 6.8s */
    init_duel(&env, &ext, 200.0f, 25);
    ok = d2_hero_slardar_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Slardar W cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 300.0f),
          "Slardar Slithereen Crush rank4 = 300 physical (live oracle)");
    D2Modifier *st = find_mod(&ext, 5, D2_MOD_SLARDAR_CRUSH_STUN);
    CHECK(st != nullptr && nearf(st->duration, 0.8f) &&
          (st->state_mask & D2_STATE_STUNNED) != 0u,
          "Slardar Crush stun 0.8s");
    CHECK(nearf(env.heroes[5].stun_timer, 0.8f), "Slardar Crush stun_timer 0.8s");
    D2Modifier *sl = find_mod(&ext, 5, D2_MOD_SLARDAR_CRUSH_SLOW);
    CHECK(sl != nullptr, "Slardar Crush slow modifier applied");
    if (sl) {
        CHECK(nearf(sl->duration, 6.8f), "Slardar Crush slow = 6.8s (0.8 + 6)");
        CHECK(nearf(sl->delta_ms_pct, -0.35f), "Slardar Crush MS slow = -35%");
        CHECK(nearf(sl->delta_as, -35.0f), "Slardar Crush AS slow = -35");
    }
    CHECK(nearf(env.heroes[5].slow_pct, 0.35f) &&
          nearf(env.heroes[5].slow_timer, 6.8f),
          "Slardar Crush mirrors 35% slow for 6.8s");
    agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(agg.ms_pct, -0.35f) && nearf(agg.as, -35.0f),
          "Slardar Crush aggregate -35% MS / -35 AS");

    init_duel(&env, &ext, 200.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_slardar_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(nearf(5620.0f - env.heroes[5].hp, 300.0f),
          "Slardar Crush physical damage applies through BKB");
    CHECK(env.heroes[5].stun_timer <= 0.0f &&
          find_mod(&ext, 5, D2_MOD_SLARDAR_CRUSH_SLOW) == nullptr,
          "Slardar Crush stun/slow blocked by BKB");

    /* E Bash of the Deep: 4th-hit +200 physical, 1s BKB-piercing stun */
    init_duel(&env, &ext, 150.0f, 25);
    ok = d2_hero_slardar_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Slardar E cast succeeds");
    CHECK(find_mod(&ext, 0, D2_MOD_SLARDAR_BASH) != nullptr,
          "Slardar Bash passive marker applied");
    int b1 = d2_hero_slardar_bash_attack(&env, &ext, 0, 5, 4);
    int b2 = d2_hero_slardar_bash_attack(&env, &ext, 0, 5, 4);
    int b3 = d2_hero_slardar_bash_attack(&env, &ext, 0, 5, 4);
    CHECK(b1 == 0 && b2 == 0 && b3 == 0, "Slardar Bash first 3 attacks do not bash");
    CHECK(nearf(env.heroes[5].hp, 5620.0f), "Slardar Bash first 3 attacks deal no bonus");
    int b4 = d2_hero_slardar_bash_attack(&env, &ext, 0, 5, 4);
    CHECK(b4 == 1, "Slardar Bash 4th attack bashes");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 200.0f),
          "Slardar Bash rank4 bonus = 200 physical (live oracle)");
    D2Modifier *bs = find_mod(&ext, 5, D2_MOD_SLARDAR_BASH_STUN);
    CHECK(bs != nullptr && nearf(bs->duration, 1.0f) &&
          (bs->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
          (bs->state_mask & D2_STATE_STUNNED) != 0u,
          "Slardar Bash applies 1s BKB-piercing stun");
    CHECK(nearf(env.heroes[5].stun_timer, 1.0f), "Slardar Bash stun_timer 1.0s");
    int b5 = d2_hero_slardar_bash_attack(&env, &ext, 0, 5, 4);
    CHECK(b5 == 0, "Slardar Bash counter resets after bash");
    CHECK(nearf(d2_hero_slardar_bash_bonus_damage(1), 35.0f) &&
          nearf(d2_hero_slardar_bash_bonus_damage(4), 200.0f),
          "Slardar Bash bonus table 35..200");

    init_duel(&env, &ext, 150.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_slardar_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    d2_hero_slardar_bash_attack(&env, &ext, 0, 5, 4);
    d2_hero_slardar_bash_attack(&env, &ext, 0, 5, 4);
    d2_hero_slardar_bash_attack(&env, &ext, 0, 5, 4);
    int bb = d2_hero_slardar_bash_attack(&env, &ext, 0, 5, 4);
    CHECK(bb == 1, "Slardar Bash 4th attack procs vs BKB");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 200.0f),
          "Slardar Bash physical bonus applies vs BKB");
    CHECK(nearf(env.heroes[5].stun_timer, 1.0f) &&
          find_mod(&ext, 5, D2_MOD_SLARDAR_BASH_STUN) != nullptr,
          "Slardar Bash stuns through BKB");

    /* R Corrosive Haze rank 3: 18s -20 armor debuff, BKB-piercing */
    init_duel(&env, &ext, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_slardar_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Slardar R cast succeeds");
    D2Modifier *hz = find_mod(&ext, 5, D2_MOD_SLARDAR_HAZE);
    CHECK(hz != nullptr, "Slardar Corrosive Haze modifier applied");
    if (hz) {
        CHECK(nearf(hz->duration, 18.0f), "Slardar Haze duration = 18s");
        CHECK(nearf(hz->delta_armor, -20.0f), "Slardar Haze rank3 armor = -20");
        CHECK((hz->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
              "Slardar Haze pierces BKB");
    }
    agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(agg.armor, -20.0f), "Slardar Haze aggregate armor -20");
    float phys = d2_hc_deal_hero_damage(&env, &ext, 0, 5, 100.0f,
                                        D2_DMG_PHYSICAL, 0);
    CHECK(nearf(phys, 100.0f * (1.0f + 1.2f / 2.2f), 0.01f),
          "Slardar Haze -20 armor amplifies 100 physical to 154.55");
    CHECK(nearf(d2_hero_slardar_haze_armor(1), -8.0f) &&
          nearf(d2_hero_slardar_haze_armor(2), -14.0f) &&
          nearf(d2_hero_slardar_haze_armor(3), -20.0f),
          "Slardar Haze armor table -8/-14/-20 (Patch 7.42 oracle)");

    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    ext.ability_lvl[0][3] = 3;
    d2_hero_slardar_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(find_mod(&ext, 5, D2_MOD_SLARDAR_HAZE) != nullptr,
          "Slardar Corrosive Haze applies through BKB");
}

int main() {
    test_puck();
    test_storm_spirit();
    test_ember_spirit();
    test_kunkka();
    test_faceless_void();
    test_slardar();
    std::printf("[test_wave2a_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
