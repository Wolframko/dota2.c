#include "heroes/hero_invoker.cuh"
#include "heroes/hero_tinker.cuh"
#include "heroes/hero_slark.cuh"
#include "heroes/hero_templar_assassin.cuh"
#include "heroes/hero_spectre.cuh"
#include "heroes/hero_phantom_lancer.cuh"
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
    c->level = 30; c->max_hp = 3520.0f; c->hp = 3520.0f;
    c->max_mp = 975.0f; c->mp = 975.0f;
    c->move_speed = 300.0f; c->attack_range = 150.0f;
    c->magic_resist = 0.25f; c->armor = 0.0f; c->base_dmg = 200.0f;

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

static D2Thinker *find_thinker(D2HeroExtState *ext, uint16_t effect_id) {
    for (int i = 0; i < D2_MAX_THINKERS; ++i)
        if (ext->thinkers[i].active && ext->thinkers[i].effect_id == effect_id)
            return &ext->thinkers[i];
    return nullptr;
}

/* ===================== Invoker (74) ===================== */
static void test_invoker() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q EMP + Cold Snap: 2.9s delayed 675u 60 raw think + 3s DoT/0.4s stun */
    init_duel(&env, &ext, 74, 300.0f, 25);
    int ok = d2_hero_invoker_cast(&env, &ext, nullptr, 0, 0, 300.0f, 0.0f, 5);
    CHECK(ok == 1, "Invoker Q EMP/Cold Snap cast succeeds");
    D2Thinker *emp = find_thinker(&ext, D2_FX_INVOKER_EMP);
    CHECK(emp != nullptr, "Invoker EMP spawns D2Thinker");
    if (emp) {
        CHECK(nearf(emp->delay, 2.9f), "Invoker EMP delay = 2.9s (live)");
        CHECK(nearf(emp->radius, 675.0f), "Invoker EMP radius = 675 (live)");
        CHECK(nearf(emp->dmg, 60.0f), "Invoker EMP max dmg = 100 mana * 60% = 60");
        CHECK(emp->dmg_type == D2_DMG_MAGICAL && emp->pierces_bkb == 0,
              "Invoker EMP magical non-piercing");
        CHECK(nearf(emp->x, 300.0f) && nearf(emp->y, 0.0f),
              "Invoker EMP placed at target point");
    }
    D2Modifier *cs = find_mod(&ext, 5, D2_MOD_INVOKER_COLD_SNAP);
    CHECK(cs != nullptr && nearf(cs->duration, 3.0f) &&
          nearf(cs->tick_interval, 0.8f) && nearf(cs->dot_dmg, 28.0f) &&
          cs->dot_dmg_type == D2_DMG_MAGICAL,
          "Invoker Cold Snap 3s, 0.8s ticks, 28 magic (live)");
    D2Modifier *cstun = find_mod(&ext, 5, D2_MOD_INVOKER_COLD_SNAP_STUN);
    CHECK(cstun != nullptr && nearf(cstun->duration, 0.4f) &&
          (cstun->state_mask & D2_STATE_STUNNED) != 0u &&
          nearf(env.heroes[5].stun_timer, 0.4f),
          "Invoker Cold Snap 0.4s freeze stun (live)");
    float pd = 0.0f, md = 0.0f, pu = 0.0f, hl = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 1.6f, &pd, &md, &pu, &hl);
    CHECK(nearf(md, 56.0f), "Invoker Cold Snap 28 magic per 0.8s (2 ticks = 56)");

    /* EMP detonation helper: burns 100 mana, 60 raw -> 45 df, restores 25 mana */
    init_duel(&env, &ext, 74, 300.0f, 25);
    env.heroes[0].mp = 0.0f;
    float hp0 = env.heroes[5].hp;
    float raw = d2_hero_invoker_emp_detonate(&env, &ext, 0, 5);
    CHECK(nearf(raw, 60.0f), "Invoker EMP detonate raw = 60");
    CHECK(nearf(env.heroes[5].mp, 4900.0f), "Invoker EMP burns 100 mana");
    CHECK(nearf(hp0 - env.heroes[5].hp, 45.0f), "Invoker EMP 60 magic -> 45 df (25% MR)");
    CHECK(nearf(env.heroes[0].mp, 25.0f), "Invoker EMP restores 25% of 100 burned mana");

    init_duel(&env, &ext, 74, 300.0f, 25);
    hp0 = env.heroes[5].hp;
    float dealt = d2_hero_invoker_cold_snap_trigger(&env, &ext, 0, 5);
    CHECK(nearf(dealt, 21.0f) && nearf(hp0 - env.heroes[5].hp, 21.0f),
          "Invoker Cold Snap freeze 28 magic -> 21 df (live)");

    /* W Tornado: 1000 u/s, 1500u, 200 radius, 95 magic, 1.2s invuln lift */
    init_duel(&env, &ext, 74, 300.0f, 25);
    ok = d2_hero_invoker_cast(&env, &ext, nullptr, 0, 1, 300.0f, 0.0f, -1);
    CHECK(ok == 1, "Invoker W Tornado cast succeeds");
    D2LinearWave *tw = find_wave(&ext);
    CHECK(tw != nullptr, "Invoker Tornado spawns D2LinearWave");
    if (tw) {
        CHECK(nearf(tw->dmg, 95.0f) && tw->dmg_type == D2_DMG_MAGICAL,
              "Invoker Tornado 50 base + 45 Wex = 95 magic");
        CHECK(nearf(tw->vx, 1000.0f, 0.01f) && nearf(tw->max_dist, 1500.0f),
              "Invoker Tornado 1000 u/s, 1500u travel (live)");
        CHECK(nearf(tw->start_radius, 200.0f) && nearf(tw->end_radius, 200.0f),
              "Invoker Tornado 200 radius (live)");
        CHECK(nearf(tw->apply_mod_dur, 1.2f) &&
              (tw->apply_state_mask & D2_STATE_INVULN) != 0u &&
              (tw->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Invoker Tornado 1.2s invulnerable lift (live)");
        float d = d2_hc_deal_hero_damage(&env, &ext, 0, 5, tw->dmg,
                                         tw->dmg_type, tw->pierces_bkb);
        CHECK(nearf(d, 71.25f), "Invoker Tornado 95 magic -> 71.25 df");
    }

    /* E Sun Strike: 1.7s delay 175u 175 pure, pierces BKB */
    init_duel(&env, &ext, 74, 300.0f, 25);
    ok = d2_hero_invoker_cast(&env, &ext, nullptr, 0, 2, 300.0f, 0.0f, -1);
    CHECK(ok == 1, "Invoker E Sun Strike cast succeeds");
    D2Thinker *ss = find_thinker(&ext, D2_FX_INVOKER_SUN_STRIKE);
    CHECK(ss != nullptr, "Invoker Sun Strike spawns D2Thinker");
    if (ss) {
        CHECK(nearf(ss->delay, 1.7f), "Invoker Sun Strike delay = 1.7s");
        CHECK(nearf(ss->radius, 175.0f), "Invoker Sun Strike radius = 175 (live)");
        CHECK(nearf(ss->dmg, 175.0f) && ss->dmg_type == D2_DMG_PURE &&
              ss->pierces_bkb == 1,
              "Invoker Sun Strike 175 pure BKB-piercing (live)");
        float bkb_dealt = d2_hc_mitigate_damage(ss->dmg, ss->dmg_type, 0.0f, 0.25f, 1, 1);
        CHECK(nearf(bkb_dealt, 175.0f), "Invoker Sun Strike pierces BKB for full 175");
    }

    /* R Chaos Meteor: 300 u/s wave 465u 275 radius 55 magic + 12 DPS burn 3s */
    init_duel(&env, &ext, 74, 300.0f, 25);
    ok = d2_hero_invoker_cast(&env, &ext, nullptr, 0, 3, 300.0f, 0.0f, -1);
    CHECK(ok == 1, "Invoker R Chaos Meteor cast succeeds");
    D2LinearWave *mw = find_wave(&ext);
    CHECK(mw != nullptr, "Invoker Chaos Meteor spawns D2LinearWave");
    if (mw) {
        CHECK(nearf(mw->dmg, 55.0f) && mw->dmg_type == D2_DMG_MAGICAL,
              "Invoker Chaos Meteor main damage = 55 magic (live)");
        CHECK(nearf(mw->vx, 300.0f, 0.01f) && nearf(mw->max_dist, 465.0f),
              "Invoker Chaos Meteor 300 u/s, 465u travel (live)");
        CHECK(nearf(mw->start_radius, 275.0f) && nearf(mw->end_radius, 275.0f),
              "Invoker Chaos Meteor 275 radius (live)");
        CHECK(mw->apply_mod_id == D2_MOD_INVOKER_METEOR_BURN &&
              nearf(mw->apply_mod_dur, 3.0f),
              "Invoker Chaos Meteor applies 3s burn");
    }
    D2Modifier *burn = find_mod(&ext, 5, D2_MOD_INVOKER_METEOR_BURN);
    CHECK(burn != nullptr && nearf(burn->duration, 3.0f) &&
          nearf(burn->tick_interval, 0.5f) && nearf(burn->dot_dmg, 6.0f) &&
          burn->dot_dmg_type == D2_DMG_MAGICAL,
          "Invoker Meteor burn 12 DPS = 6 raw per 0.5s tick for 3s");
    if (burn) {
        d2_mod_tick_bank(&ext.mods[5], 1.0f, &pd, &md, &pu, &hl);
        CHECK(nearf(md, 12.0f), "Invoker Meteor burn 1s = 12 raw magic");
    }
    CHECK(nearf(d2_hero_invoker_meteor_burn_dps(), 12.0f) &&
          nearf(d2_hero_invoker_cold_snap_freeze_damage(), 28.0f) &&
          nearf(d2_hero_invoker_sun_strike_damage(), 175.0f),
          "Invoker live helper tables");
}

/* ===================== Tinker (34) ===================== */
static void test_tinker() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Laser rank4: 300 pure damage + 100% miss blind 4.5s */
    init_duel(&env, &ext, 34, 400.0f, 25);
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_tinker_cast(&env, &ext, nullptr, 0, 0, 400.0f, 0.0f, 5);
    CHECK(ok == 1, "Tinker Q Laser cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 300.0f),
          "Tinker Laser rank4 = 300.0 pure (live)");
    D2Modifier *bl = find_mod(&ext, 5, D2_MOD_TINKER_LASER_BLIND);
    CHECK(bl != nullptr && nearf(bl->duration, 4.5f) &&
          nearf(bl->delta_evasion, -1.0f),
          "Tinker Laser blind 100% miss for 4.5s (live)");
    CHECK(nearf(d2_hero_tinker_laser_damage(1), 75.0f) &&
          nearf(d2_hero_tinker_laser_damage(4), 300.0f) &&
          nearf(d2_hero_tinker_laser_blind_duration(1), 3.0f) &&
          nearf(d2_hero_tinker_laser_blind_duration(4), 4.5f),
          "Tinker Laser rank tables");

    /* W March rank4: periodic AoE 900 radius, 6s, 0.5s, 40 magic -> 30 df */
    init_duel(&env, &ext, 34, 200.0f, 25);
    ok = d2_hero_tinker_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Tinker W March cast succeeds");
    D2Thinker *mt = find_thinker(&ext, D2_FX_TINKER_MARCH);
    CHECK(mt != nullptr, "Tinker March spawns D2Thinker");
    if (mt) {
        CHECK(nearf(mt->radius, 900.0f), "Tinker March radius = 900 (live)");
        CHECK(nearf(mt->duration, 6.0f) && nearf(mt->interval, 0.5f),
              "Tinker March 6s duration, 0.5s ticks");
        CHECK(nearf(mt->dmg, 40.0f) && mt->dmg_type == D2_DMG_MAGICAL,
              "Tinker March rank4 tick = 40 magic (live)");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, mt->dmg,
                                             mt->dmg_type, mt->pierces_bkb);
        CHECK(nearf(dealt, 30.0f), "Tinker March tick = 30 df (live)");
    }
    CHECK(nearf(d2_hero_tinker_march_damage(1), 13.0f) &&
          nearf(d2_hero_tinker_march_damage(4), 40.0f),
          "Tinker March rank table 13/22/31/40");

    /* E Defense Matrix: 240 barrier + 30% status resistance for 15s */
    init_duel(&env, &ext, 34, 200.0f, 25);
    ok = d2_hero_tinker_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Tinker E Defense Matrix cast succeeds");
    D2Modifier *dm = find_mod(&ext, 0, D2_MOD_TINKER_DEFENSE_MATRIX);
    CHECK(dm != nullptr && nearf(dm->duration, 15.0f) &&
          nearf(dm->delta_status_res, 0.30f) && nearf(dm->dot_dmg, -240.0f),
          "Tinker Defense Matrix 240 barrier, 30% status res, 15s (live)");
    CHECK(nearf(d2_hero_tinker_defense_matrix_absorb_damage(&ext, 0, 100.0f), 100.0f) &&
          nearf(d2_hero_tinker_defense_matrix_absorb_damage(&ext, 0, 200.0f), 140.0f),
          "Tinker Defense Matrix absorbs 240 total barrier damage");
    CHECK(find_mod(&ext, 0, D2_MOD_TINKER_DEFENSE_MATRIX) == nullptr,
          "Tinker Defense Matrix barrier exhausted at 0");
    /* Status resistance stretches a 1.0s stun to 0.7s on self. */
    init_duel(&env, &ext, 34, 200.0f, 25);
    d2_hero_tinker_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    D2Modifier stun{};
    stun.mod_id = 9999u;
    stun.caster_slot = 5;
    stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    stun.duration = 1.0f;
    stun.state_mask = D2_STATE_STUNNED;
    d2_hc_apply_mod(&env, &ext, 0, &stun);
    CHECK(nearf(env.heroes[0].stun_timer, 0.70f),
          "Tinker Defense Matrix 30% status res: 1.0s stun -> 0.70s");
    /* Can target allied hero. */
    init_duel(&env, &ext, 34, 200.0f, 25);
    D2Hero *ally = &env.heroes[1];
    ally->alive = 1; ally->team = 0; ally->max_hp = 1000.0f; ally->hp = 1000.0f;
    d2_hero_tinker_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, 1);
    CHECK(find_mod(&ext, 1, D2_MOD_TINKER_DEFENSE_MATRIX) != nullptr,
          "Tinker Defense Matrix can target allied hero");

    /* R Rearm: resets Q/W/E cooldowns, channel modifier rank3 = 1.25s */
    init_duel(&env, &ext, 34, 200.0f, 25);
    env.heroes[0].cd_q = 10.0f;
    env.heroes[0].cd_w = 8.0f;
    env.heroes[0].cd_e = 5.0f;
    env.heroes[0].cd_r = 4.0f;
    ok = d2_hero_tinker_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Tinker R Rearm cast succeeds");
    CHECK(nearf(env.heroes[0].cd_q, 0.0f) && nearf(env.heroes[0].cd_w, 0.0f) &&
          nearf(env.heroes[0].cd_e, 0.0f),
          "Tinker Rearm resets Q/W/E cooldowns");
    CHECK(nearf(env.heroes[0].cd_r, 4.0f),
          "Tinker Rearm does not reset its own cooldown");
    D2Modifier *rm = find_mod(&ext, 0, D2_MOD_TINKER_REARM);
    CHECK(rm != nullptr && nearf(rm->duration, 1.25f),
          "Tinker Rearm rank3 channel = 1.25s (live)");
    CHECK(nearf(d2_hero_tinker_rearm_channel(1), 2.75f) &&
          nearf(d2_hero_tinker_rearm_channel(2), 2.0f) &&
          nearf(d2_hero_tinker_rearm_channel(3), 1.25f),
          "Tinker Rearm channel table 2.75/2/1.25");
}

/* ===================== Slark (93) ===================== */
static void test_slark() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Dark Pact rank4: 1.5s delay, 10 pulses * 30 magic, 325 radius */
    init_duel(&env, &ext, 93, 200.0f, 25);
    int ok = d2_hero_slark_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Slark Q Dark Pact cast succeeds");
    D2Modifier *pend = find_mod(&ext, 0, D2_MOD_SLARK_DARK_PACT);
    CHECK(pend != nullptr && nearf(pend->duration, 1.5f),
          "Slark Dark Pact pending modifier 1.5s (live)");
    D2Thinker *dp = find_thinker(&ext, D2_FX_SLARK_DARK_PACT);
    CHECK(dp != nullptr, "Slark Dark Pact spawns D2Thinker");
    if (dp) {
        CHECK(nearf(dp->delay, 1.5f), "Slark Dark Pact delay = 1.5s (live)");
        CHECK(nearf(dp->radius, 325.0f), "Slark Dark Pact radius = 325 (live)");
        CHECK(nearf(dp->duration, 1.0f) && nearf(dp->interval, 0.1f),
              "Slark Dark Pact 10 pulses over 1s at 0.1s");
        CHECK(nearf(dp->dmg, 30.0f) && dp->dmg_type == D2_DMG_MAGICAL,
              "Slark Dark Pact rank4 = 300/10 = 30 magic per pulse");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, dp->dmg,
                                             dp->dmg_type, dp->pierces_bkb);
        CHECK(nearf(dealt, 22.5f), "Slark Dark Pact pulse = 22.5 df (live)");
    }
    CHECK(nearf(d2_hero_slark_dark_pact_total_damage(4), 300.0f) &&
          nearf(d2_hero_slark_dark_pact_pulse_damage(4), 30.0f) &&
          nearf(d2_hero_slark_dark_pact_self_pct(), 0.30f),
          "Slark Dark Pact helper tables");

    /* Dark Pact self-damage pulse: 30% of 30 = 9 raw -> 6.75 df vs 25% MR */
    init_duel(&env, &ext, 93, 200.0f, 25);
    float hp0 = env.heroes[0].hp;
    float self_dealt = d2_hero_slark_dark_pact_self_tick(&env, &ext, 0);
    CHECK(nearf(self_dealt, 6.75f) && nearf(hp0 - env.heroes[0].hp, 6.75f),
          "Slark Dark Pact self pulse = 9 raw -> 6.75 df (30% of 30)");

    /* Dark Pact resolve: strong self-dispel removes debuff and clears timers */
    init_duel(&env, &ext, 93, 200.0f, 25);
    D2Modifier deb{};
    deb.mod_id = 9399u;
    deb.caster_slot = 5;
    deb.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    deb.duration = 5.0f;
    deb.delta_ms_pct = -0.40f;
    d2_hc_apply_mod(&env, &ext, 0, &deb);
    CHECK(find_mod(&ext, 0, 9399u) != nullptr &&
          nearf(env.heroes[0].slow_timer, 5.0f) &&
          nearf(env.heroes[0].slow_pct, 0.40f),
          "Slark test debuff applied before Dark Pact resolve");
    d2_hero_slark_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(d2_hero_slark_dark_pact_resolve(&env, &ext, 0) == 1,
          "Slark Dark Pact resolve succeeds");
    CHECK(find_mod(&ext, 0, 9399u) == nullptr &&
          nearf(env.heroes[0].slow_timer, 0.0f) &&
          nearf(env.heroes[0].slow_pct, 0.0f) &&
          find_mod(&ext, 0, D2_MOD_SLARK_DARK_PACT) == nullptr,
          "Slark Dark Pact strong dispel removes debuff and pending marker");

    /* W Pounce rank4: leap 700, latch dummy at 200, leash 3.25s + 4 Essence */
    init_duel(&env, &ext, 93, 200.0f, 25);
    ok = d2_hero_slark_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Slark W Pounce cast succeeds");
    CHECK(nearf(env.heroes[0].x, 200.0f, 0.01f) && nearf(env.heroes[0].y, 0.0f, 0.01f),
          "Slark Pounce latches and stops at enemy at 200u");
    D2Modifier *leash = find_mod(&ext, 5, D2_MOD_SLARK_POUNCE_LEASH);
    CHECK(leash != nullptr && nearf(leash->duration, 3.25f) &&
          (leash->state_mask & D2_STATE_ROOTED) != 0u,
          "Slark Pounce rank4 leash/root 3.25s (live)");
    D2ModAggStats dagg = d2_mod_aggregate(&ext.mods[5]);
    CHECK((dagg.state_mask & D2_STATE_ROOTED) != 0u,
          "Slark Pounce leash aggregate ROOTED");
    CHECK(d2_hero_slark_essence_shift_stacks(&ext, 0) == 4 &&
          d2_hero_slark_essence_shift_stacks(&ext, 5) == 4,
          "Slark Pounce rank4 applies 4 Essence Shift stacks (live)");
    D2ModAggStats cagg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(cagg.as, 12.0f) && nearf(cagg.armor, 2.0f) && nearf(cagg.dmg, 12.0f),
          "Slark 4 stacks = +12 Agi (+12 AS/dmg, +2 armor)");
    D2ModAggStats tagg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(tagg.as, -4.0f) && nearf(tagg.dmg, -4.0f),
          "Slark 4 stolen stacks = -4 AS/dmg on target");

    /* E Essence Shift passive helper + one stack steal on target */
    init_duel(&env, &ext, 93, 150.0f, 25);
    ok = d2_hero_slark_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Slark E Essence Shift cast succeeds");
    CHECK(find_mod(&ext, 0, D2_MOD_SLARK_ESSENCE_SHIFT) != nullptr,
          "Slark Essence Shift passive marker applied");
    CHECK(d2_hero_slark_essence_shift_stacks(&ext, 0) == 1 &&
          d2_hero_slark_essence_shift_stacks(&ext, 5) == 1,
          "Slark Essence Shift steals 1 stack per attack");
    D2Modifier *sbuff = find_mod(&ext, 0, D2_MOD_SLARK_ESSENCE_SHIFT_BUFF);
    D2Modifier *sdeb = find_mod(&ext, 5, D2_MOD_SLARK_ESSENCE_SHIFT_DEB);
    CHECK(sbuff != nullptr && nearf(sbuff->duration, 12.5f) &&
          nearf(sbuff->delta_as, 3.0f) && nearf(sbuff->delta_armor, 0.5f),
          "Slark Essence Shift buff +3 AGI, 12.5s (live)");
    CHECK(sdeb != nullptr && nearf(sdeb->delta_armor, -1.0f / 6.0f) &&
          nearf(sdeb->delta_as, -1.0f),
          "Slark Essence Shift target -1 stat per stack");
    d2_hero_slark_essence_shift_steal(&env, &ext, 0, 5, 2);
    CHECK(d2_hero_slark_essence_shift_stacks(&ext, 0) == 3 &&
          d2_hero_slark_essence_shift_stacks(&ext, 5) == 3,
          "Slark Essence Shift stacks accumulate to 3");
    CHECK(nearf(d2_hero_slark_essence_shift_agi_gain(), 3.0f) &&
          nearf(d2_hero_slark_essence_shift_stat_loss(), 1.0f) &&
          nearf(d2_hero_slark_essence_shift_duration(), 12.5f) &&
          nearf(d2_hero_slark_essence_shift_radius(), 300.0f),
          "Slark Essence Shift helper tables");

    /* R Shadow Dance rank3: 4.5s invis, +40% MS, 120 HP/s regen */
    init_duel(&env, &ext, 93, 200.0f, 25);
    ok = d2_hero_slark_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Slark R Shadow Dance cast succeeds");
    D2Modifier *sd = find_mod(&ext, 0, D2_MOD_SLARK_SHADOW_DANCE);
    CHECK(sd != nullptr && nearf(sd->duration, 4.5f) &&
          (sd->state_mask & D2_STATE_INVIS) != 0u &&
          nearf(sd->delta_ms_pct, 0.40f) &&
          nearf(sd->tick_interval, 1.0f) && nearf(sd->dot_dmg, -120.0f),
          "Slark Shadow Dance 4.5s invis, +40% MS, 120 HP/s (live)");
    D2ModAggStats sagg = d2_mod_aggregate(&ext.mods[0]);
    CHECK((sagg.state_mask & D2_STATE_INVIS) != 0u && nearf(sagg.ms_pct, 0.40f),
          "Slark Shadow Dance aggregate INVIS +40% MS");
    env.heroes[0].hp = 1000.0f;
    float pd = 0.0f, md = 0.0f, pu = 0.0f, hl = 0.0f;
    d2_mod_tick_bank(&ext.mods[0], 1.0f, &pd, &md, &pu, &hl);
    CHECK(nearf(hl, 120.0f), "Slark Shadow Dance 1s regen tick = 120 HP");
    CHECK(nearf(d2_hc_heal(&env, 0, hl), 120.0f) && nearf(env.heroes[0].hp, 1120.0f),
          "Slark Shadow Dance heals 120 HP");
    CHECK(nearf(d2_hero_slark_shadow_dance_duration(1), 4.0f) &&
          nearf(d2_hero_slark_shadow_dance_ms(1), 0.20f) &&
          nearf(d2_hero_slark_shadow_dance_regen(1), 60.0f),
          "Slark Shadow Dance rank tables");
}

/* ===================== Templar Assassin (46) ===================== */
static void test_templar_assassin() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Refraction: 6 instances, 30 barrier each (180), +60 dmg each, 17s */
    init_duel(&env, &ext, 46, 200.0f, 25);
    int ok = d2_hero_templar_assassin_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Templar Assassin Q Refraction cast succeeds");
    D2Modifier *rd = find_mod(&ext, 0, D2_MOD_TA_REFRACTION_DAMAGE);
    D2Modifier *ra = find_mod(&ext, 0, D2_MOD_TA_REFRACTION_ABSORB);
    CHECK(rd != nullptr && nearf(rd->duration, 17.0f) && rd->stacks == 6 &&
          rd->max_stacks == 6 && nearf(rd->delta_dmg, 60.0f),
          "TA Refraction rank4: 6 damage instances, +60 dmg each, 17s (live)");
    CHECK(ra != nullptr && nearf(ra->duration, 17.0f) && ra->stacks == 6 &&
          nearf(ra->dot_dmg, -30.0f),
          "TA Refraction rank4: 6 absorb instances of 30 (live)");
    CHECK(nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 360.0f),
          "TA Refraction 6 * 60 = +360 aggregate bonus damage");
    CHECK(nearf(d2_hero_ta_refraction_absorb(4), 180.0f) &&
          nearf(d2_hero_ta_refraction_absorb(1), 90.0f) &&
          nearf(d2_hero_ta_refraction_bonus_damage(4), 60.0f),
          "TA Refraction helper tables");
    CHECK(nearf(d2_hero_ta_refraction_absorb_hit(&ext, 0, 500.0f), 0.0f) &&
          rd->stacks == 5 && ra->stacks == 5,
          "TA Refraction instance absorbs full hit and consumes 1 stack");
    for (int i = 0; i < 5; ++i) d2_hero_ta_refraction_absorb_hit(&ext, 0, 500.0f);
    CHECK(find_mod(&ext, 0, D2_MOD_TA_REFRACTION_DAMAGE) == nullptr &&
          find_mod(&ext, 0, D2_MOD_TA_REFRACTION_ABSORB) == nullptr,
          "TA Refraction both modifiers expire after 6 absorbed hits");
    CHECK(nearf(d2_hero_ta_refraction_absorb_hit(&ext, 0, 500.0f), 500.0f),
          "TA Refraction no barrier left passes damage through");

    /* W Meld: invis + 200 bonus physical, then -8 armor for 6s */
    init_duel(&env, &ext, 46, 150.0f, 25);
    ok = d2_hero_templar_assassin_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Templar Assassin W Meld cast succeeds");
    D2Modifier *meld = find_mod(&ext, 0, D2_MOD_TA_MELD);
    CHECK(meld != nullptr && (meld->state_mask & D2_STATE_INVIS) != 0u &&
          nearf(meld->delta_dmg, 200.0f) && meld->duration < 0.0f,
          "TA Meld invis +200 bonus damage until attack (live)");
    float hp0 = env.heroes[5].hp;
    float raw = d2_hero_ta_meld_strike(&env, &ext, 0, 5, 200.0f);
    CHECK(nearf(raw, 400.0f), "TA Meld strike raw = 200 base + 200 bonus = 400");
    CHECK(nearf(hp0 - env.heroes[5].hp, 400.0f),
          "TA Meld 400 physical -> 400 df vs 0 armor");
    CHECK(find_mod(&ext, 0, D2_MOD_TA_MELD) == nullptr,
          "TA Meld invisibility consumed by strike");
    D2Modifier *marm = find_mod(&ext, 5, D2_MOD_TA_MELD_ARMOR);
    CHECK(marm != nullptr && nearf(marm->duration, 6.0f) &&
          nearf(marm->delta_armor, -8.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[5]).armor, -8.0f),
          "TA Meld applies -8 armor for 6s (live)");
    CHECK(nearf(d2_hero_ta_meld_strike(&env, &ext, 0, 5, 200.0f), 0.0f),
          "TA Meld strike requires active Meld");
    CHECK(nearf(d2_hero_ta_meld_bonus_damage(1), 50.0f) &&
          nearf(d2_hero_ta_meld_armor(1), -2.0f) &&
          nearf(d2_hero_ta_meld_bonus_damage(4), 200.0f) &&
          nearf(d2_hero_ta_meld_armor(4), -8.0f),
          "TA Meld rank tables");

    /* E Psi Blades rank4: pure spill 100% of attack dmg behind primary */
    init_duel(&env, &ext, 46, 200.0f, 25);
    D2Hero *behind = &env.heroes[6];
    behind->alive = 1; behind->team = 1; behind->x = 350.0f; behind->y = 0.0f;
    behind->max_hp = 5620.0f; behind->hp = 5620.0f; behind->magic_resist = 0.25f;
    D2Hero *offline = &env.heroes[7];
    offline->alive = 1; offline->team = 1; offline->x = 350.0f; offline->y = 200.0f;
    offline->max_hp = 5620.0f; offline->hp = 5620.0f;
    ok = d2_hero_templar_assassin_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Templar Assassin E Psi Blades cast succeeds");
    CHECK(find_mod(&ext, 0, D2_MOD_TA_PSI_BLADES) != nullptr,
          "TA Psi Blades passive marker applied");
    CHECK(nearf(5620.0f - behind->hp, 200.0f),
          "TA Psi Blades rank4 spills 100% pure 200 damage behind primary");
    CHECK(nearf(offline->hp, 5620.0f),
          "TA Psi Blades line width 90 misses lateral enemy at 200u");
    CHECK(nearf(d2_hero_ta_psi_blades_attack_range(4), 200.0f) &&
          nearf(d2_hero_ta_psi_blades_spill_range(4), 700.0f) &&
          nearf(d2_hero_ta_psi_blades_spill_pct(4), 1.0f) &&
          nearf(d2_hero_ta_psi_blades_width(), 90.0f),
          "TA Psi Blades helper tables");
    init_duel(&env, &ext, 46, 200.0f, 25);
    float spill_raw = d2_hero_ta_psi_blades_spill(&env, &ext, 0, 5, 100.0f);
    CHECK(nearf(spill_raw, 0.0f), "TA Psi Blades spill helper hits no one alone");

    /* R Psionic Trap: 400 radius, 5s, 0.5s ticks, rank3 400 -> 200/tick + slow */
    init_duel(&env, &ext, 46, 300.0f, 25);
    ok = d2_hero_templar_assassin_cast(&env, &ext, nullptr, 0, 3, 300.0f, 0.0f, -1);
    CHECK(ok == 1, "Templar Assassin R Psionic Trap cast succeeds");
    D2Thinker *tr = find_thinker(&ext, D2_FX_TA_PSIONIC_TRAP);
    CHECK(tr != nullptr, "TA Psionic Trap spawns D2Thinker");
    if (tr) {
        CHECK(nearf(tr->radius, 400.0f), "TA Psionic Trap radius = 400 (live)");
        CHECK(nearf(tr->duration, 5.0f) && nearf(tr->interval, 0.5f),
              "TA Psionic Trap 5s duration, 0.5s tick rate (live)");
        CHECK(nearf(tr->dmg, 200.0f) && tr->dmg_type == D2_DMG_MAGICAL,
              "TA Psionic Trap rank3 400 / 2 = 200 magic per tick");
        CHECK(nearf(tr->apply_mod_dur, 5.0f) &&
              nearf(tr->apply_ms_pct, -0.50f) &&
              (tr->apply_mod_flags & D2_MOD_FLAG_DEBUFF) != 0u,
              "TA Psionic Trap applies 50% slow for 5s");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, tr->dmg,
                                             tr->dmg_type, tr->pierces_bkb);
        CHECK(nearf(dealt, 150.0f), "TA Psionic Trap tick = 150 df (25% MR)");
        D2Modifier slow{};
        slow.mod_id = tr->apply_mod_id;
        slow.caster_slot = 0;
        slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        slow.duration = tr->apply_mod_dur;
        slow.delta_ms_pct = tr->apply_ms_pct;
        d2_hc_apply_mod(&env, &ext, 5, &slow);
        CHECK(nearf(env.heroes[5].slow_timer, 5.0f) &&
              nearf(env.heroes[5].slow_pct, 0.50f),
              "TA Psionic Trap 50% slow applied for 5s");
    }
    CHECK(nearf(d2_hero_ta_trap_bonus_damage(1), 200.0f) &&
          nearf(d2_hero_ta_trap_bonus_damage(3), 400.0f) &&
          nearf(d2_hero_ta_trap_tick_damage(3), 200.0f) &&
          nearf(d2_hero_ta_trap_slow_min(), 0.20f) &&
          nearf(d2_hero_ta_trap_slow_max(), 0.50f),
          "TA Psionic Trap helper tables");
}

/* ===================== Spectre (67) ===================== */
static void test_spectre() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Spectral Dagger rank4: 800 u/s wave, 200 magic, -20% slow 7s, self path */
    init_duel(&env, &ext, 67, 500.0f, 25);
    int ok = d2_hero_spectre_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, -1);
    CHECK(ok == 1, "Spectre Q Spectral Dagger cast succeeds");
    D2LinearWave *dw = find_wave(&ext);
    CHECK(dw != nullptr, "Spectre Spectral Dagger spawns D2LinearWave");
    if (dw) {
        CHECK(nearf(dw->dmg, 200.0f) && dw->dmg_type == D2_DMG_MAGICAL,
              "Spectre Spectral Dagger rank4 = 200 magic (live)");
        CHECK(nearf(dw->vx, 800.0f, 0.01f) && nearf(dw->max_dist, 1800.0f),
              "Spectre Spectral Dagger 800 u/s, 1800u (live)");
        CHECK(nearf(dw->start_radius, 125.0f) && nearf(dw->end_radius, 125.0f),
              "Spectre Spectral Dagger 125 radius (live)");
        CHECK(nearf(dw->apply_mod_dur, 7.0f) &&
              nearf(dw->apply_ms_pct, -0.20f),
              "Spectre Spectral Dagger -20% slow for 7s (live)");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, dw->dmg,
                                             dw->dmg_type, dw->pierces_bkb);
        CHECK(nearf(dealt, 150.0f), "Spectre Spectral Dagger 200 magic -> 150 df (live)");
        D2Modifier slow{};
        slow.mod_id = dw->apply_mod_id;
        slow.caster_slot = 0;
        slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        slow.duration = dw->apply_mod_dur;
        slow.delta_ms_pct = dw->apply_ms_pct;
        d2_hc_apply_mod(&env, &ext, 5, &slow);
        CHECK(nearf(env.heroes[5].slow_timer, 7.0f) &&
              nearf(env.heroes[5].slow_pct, 0.20f),
              "Spectre Spectral Dagger applies 20% slow for 7s");
    }
    D2Modifier *path = find_mod(&ext, 0, D2_MOD_SPECTRE_DAGGER_PATH);
    CHECK(path != nullptr && nearf(path->duration, 12.0f) &&
          nearf(path->delta_ms_pct, 0.20f) &&
          (path->state_mask & D2_STATE_PHASED) != 0u,
          "Spectre Spectral Dagger self +20% MS phased for 12s");
    CHECK(nearf(d2_hero_spectre_dagger_damage(1), 80.0f) &&
          nearf(d2_hero_spectre_dagger_ms_pct(4), 0.20f),
          "Spectre Spectral Dagger helper tables");

    /* W Desolate: 23.5 + 1.5*level pure bonus when isolated within 350 */
    init_duel(&env, &ext, 67, 200.0f, 25);
    CHECK(nearf(d2_hero_spectre_desolate_bonus_by_level(1), 25.0f) &&
          nearf(d2_hero_spectre_desolate_bonus_by_level(30), 68.5f) &&
          nearf(d2_hero_spectre_desolate_bonus(&env, 0), 68.5f),
          "Spectre Desolate bonus 25 at L1, 68.5 at L30 (live)");
    CHECK(d2_hero_spectre_desolate_isolated(&env, 0, 5) == 1,
          "Spectre Desolate target is isolated");
    float hp0 = env.heroes[5].hp;
    ok = d2_hero_spectre_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 5);
    CHECK(ok == 1 && find_mod(&ext, 0, D2_MOD_SPECTRE_DESOLATE) != nullptr,
          "Spectre Desolate passive marker applied");
    CHECK(nearf(hp0 - env.heroes[5].hp, 68.5f),
          "Spectre Desolate deals 68.5 pure bonus at level 30 (live)");
    D2Hero *ally = &env.heroes[6];
    ally->alive = 1; ally->team = 1; ally->x = 300.0f; ally->y = 0.0f;
    ally->max_hp = 5620.0f; ally->hp = 5620.0f;
    CHECK(d2_hero_spectre_desolate_isolated(&env, 0, 5) == 0,
          "Spectre Desolate disabled by allied hero within 350");
    hp0 = env.heroes[5].hp;
    CHECK(nearf(d2_hero_spectre_desolate_hit(&env, &ext, 0, 5), 0.0f) &&
          nearf(env.heroes[5].hp, hp0),
          "Spectre Desolate bonus is 0 when not isolated");

    /* E Dispersion rank4: 18% reduction, reflect 180 raw at <=350, falloff */
    init_duel(&env, &ext, 67, 200.0f, 25);
    ok = d2_hero_spectre_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && find_mod(&ext, 0, D2_MOD_SPECTRE_DISPERSION) != nullptr,
          "Spectre Dispersion passive marker applied");
    CHECK(nearf(d2_hero_spectre_dispersion_pct(4), 0.18f) &&
          nearf(d2_hero_spectre_dispersion_pct(1), 0.09f) &&
          nearf(d2_hero_spectre_dispersion_reduce(4, 1000.0f), 820.0f),
          "Spectre Dispersion rank4 18% reduction = 820 from 1000");
    float refl = d2_hero_spectre_dispersion_reflect(&env, &ext, 0, 1000.0f,
                                                    D2_DMG_MAGICAL);
    CHECK(nearf(refl, 180.0f), "Spectre Dispersion reflects 18% of 1000 = 180 raw");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 135.0f),
          "Spectre Dispersion 180 magic -> 135 df (25% MR)");
    init_duel(&env, &ext, 67, 525.0f, 25);
    float refl_mid = d2_hero_spectre_dispersion_reflect(&env, &ext, 0, 1000.0f,
                                                        D2_DMG_MAGICAL);
    CHECK(nearf(refl_mid, 90.0f, 0.01f) &&
          nearf(5620.0f - env.heroes[5].hp, 67.5f, 0.01f),
          "Spectre Dispersion 50% falloff at 525u = 90 raw -> 67.5 df");
    init_duel(&env, &ext, 67, 750.0f, 25);
    CHECK(nearf(d2_hero_spectre_dispersion_reflect(&env, &ext, 0, 1000.0f,
                                                   D2_DMG_MAGICAL), 0.0f),
          "Spectre Dispersion reflects 0 beyond 700 radius");

    /* R Shadow Step / Haunt rank3: blink 1000 + 65% base dmg physical */
    init_duel(&env, &ext, 67, 500.0f, 25);
    env.heroes[0].base_dmg = 200.0f;
    hp0 = env.heroes[5].hp;
    ok = d2_hero_spectre_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Spectre R Shadow Step/Haunt cast succeeds");
    CHECK(nearf(env.heroes[0].x, 500.0f, 0.01f) &&
          nearf(env.heroes[0].y, 0.0f, 0.01f),
          "Spectre Shadow Step blinks to target at 500u");
    CHECK(nearf(hp0 - env.heroes[5].hp, 130.0f),
          "Spectre Haunt rank3 strike = 65% of 200 = 130 physical");
    D2Modifier *ha = find_mod(&ext, 0, D2_MOD_SPECTRE_HAUNT);
    CHECK(ha != nullptr && nearf(ha->duration, 6.0f),
          "Spectre Haunt 6s buff (live)");
    CHECK(nearf(d2_hero_spectre_haunt_outgoing_pct(1), 0.35f) &&
          nearf(d2_hero_spectre_haunt_outgoing_pct(2), 0.50f) &&
          nearf(d2_hero_spectre_haunt_outgoing_pct(3), 0.65f) &&
          nearf(d2_hero_spectre_shadow_step_outgoing_pct(4), 0.50f) &&
          nearf(d2_hero_spectre_shadow_step_duration(4), 5.0f),
          "Spectre Haunt/Shadow Step helper tables");
}

/* ===================== Phantom Lancer (12) ===================== */
static void test_phantom_lancer() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Spirit Lance rank4: 280 magic -> 210 df, -35% slow for 3s */
    init_duel(&env, &ext, 12, 500.0f, 25);
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_phantom_lancer_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Phantom Lancer Q Spirit Lance cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 210.0f),
          "Phantom Lancer Spirit Lance rank4 = 210 df (live)");
    D2Modifier *sl = find_mod(&ext, 5, D2_MOD_PL_SPIRIT_LANCE);
    CHECK(sl != nullptr && nearf(sl->duration, 3.0f) &&
          nearf(sl->delta_ms_pct, -0.35f) &&
          nearf(env.heroes[5].slow_timer, 3.0f) &&
          nearf(env.heroes[5].slow_pct, 0.35f),
          "Phantom Lancer Spirit Lance -35% slow for 3s (live)");
    CHECK(nearf(d2_hero_pl_spirit_lance_damage(1), 100.0f) &&
          nearf(d2_hero_pl_spirit_lance_damage(4), 280.0f) &&
          nearf(d2_hero_pl_spirit_lance_slow_pct(1), 0.14f) &&
          nearf(d2_hero_pl_spirit_lance_range(4), 750.0f),
          "Phantom Lancer Spirit Lance rank tables");
    init_duel(&env, &ext, 12, 800.0f, 25);
    CHECK(d2_hero_phantom_lancer_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, 5) == 0,
          "Phantom Lancer Spirit Lance misses beyond 750 range");

    /* W Doppelganger rank4: dispel debuff + 1s invuln blink up to 575 */
    init_duel(&env, &ext, 12, 500.0f, 25);
    D2Modifier deb{};
    deb.mod_id = 1299u;
    deb.caster_slot = 5;
    deb.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    deb.duration = 5.0f;
    deb.delta_ms_pct = -0.40f;
    d2_hc_apply_mod(&env, &ext, 0, &deb);
    ok = d2_hero_phantom_lancer_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, -1);
    CHECK(ok == 1, "Phantom Lancer W Doppelganger cast succeeds");
    CHECK(find_mod(&ext, 0, 1299u) == nullptr &&
          nearf(env.heroes[0].slow_timer, 0.0f) &&
          nearf(env.heroes[0].slow_pct, 0.0f),
          "Phantom Lancer Doppelganger dispels debuff");
    CHECK(nearf(env.heroes[0].x, 500.0f, 0.01f) &&
          nearf(env.heroes[0].y, 0.0f, 0.01f),
          "Phantom Lancer Doppelganger blinks 500u");
    D2Modifier *ph = find_mod(&ext, 0, D2_MOD_PL_DOPPELGANGER);
    CHECK(ph != nullptr && nearf(ph->duration, 1.0f) &&
          (ph->state_mask & D2_STATE_INVULN) != 0u &&
          (ph->state_mask & D2_STATE_INVIS) != 0u,
          "Phantom Lancer Doppelganger 1s invuln + invis phase (live)");
    init_duel(&env, &ext, 12, 500.0f, 25);
    d2_hero_phantom_lancer_cast(&env, &ext, nullptr, 0, 1, 1000.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[0].x, 575.0f, 0.01f),
          "Phantom Lancer Doppelganger blink clamped to 575 cast range (live)");

    /* E Phantom Rush rank4: gap close, +800 MS, +24 AGI, 50% evasion */
    init_duel(&env, &ext, 12, 400.0f, 25);
    ok = d2_hero_phantom_lancer_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Phantom Lancer E Phantom Rush cast succeeds");
    CHECK(nearf(env.heroes[0].x, 400.0f, 0.01f),
          "Phantom Lancer Phantom Rush gap-closes to target within 825");
    D2Modifier *rush = find_mod(&ext, 0, D2_MOD_PL_PHANTOM_RUSH);
    CHECK(rush != nullptr && nearf(rush->delta_ms_flat, 800.0f) &&
          nearf(rush->delta_evasion, 0.50f) &&
          nearf(rush->delta_as, 24.0f) && nearf(rush->delta_dmg, 24.0f) &&
          nearf(rush->delta_armor, 4.0f),
          "Phantom Lancer Phantom Rush +800 MS, +24 AGI, 50% evasion (live)");
    D2ModAggStats ragg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(ragg.ms_flat, 800.0f) && nearf(ragg.evasion, 0.50f) &&
          nearf(ragg.as, 24.0f),
          "Phantom Lancer Phantom Rush aggregate buff");
    CHECK(nearf(d2_hero_pl_phantom_rush_distance(4), 825.0f) &&
          nearf(d2_hero_pl_phantom_rush_evasion(4), 0.50f) &&
          nearf(d2_hero_pl_phantom_rush_agility(4), 24.0f) &&
          nearf(d2_hero_pl_phantom_rush_bonus_speed(), 800.0f),
          "Phantom Lancer Phantom Rush rank tables");

    /* R Juxtapose: PRD proc chance 50%, max 10 illusions, 7s duration */
    init_duel(&env, &ext, 12, 150.0f, 25);
    ok = d2_hero_phantom_lancer_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && find_mod(&ext, 0, D2_MOD_PL_JUXTAPOSE) != nullptr,
          "Phantom Lancer Juxtapose passive marker applied");
    CHECK(nearf(d2_hero_pl_juxtapose_proc_chance(1), 0.40f) &&
          nearf(d2_hero_pl_juxtapose_proc_chance(3), 0.50f) &&
          d2_hero_pl_juxtapose_max_illusions(1) == 6 &&
          d2_hero_pl_juxtapose_max_illusions(3) == 10 &&
          nearf(d2_hero_pl_juxtapose_illusion_duration(), 7.0f) &&
          nearf(d2_hero_pl_juxtapose_illusion_outgoing_pct(), 0.15f),
          "Phantom Lancer Juxtapose helper tables");
    env.rng_state = 0x1234567u;
    int procs = 0;
    for (int i = 0; i < 30; ++i) {
        procs += d2_hero_pl_juxtapose_proc(&env, &ext, 0);
    }
    int ill = d2_hero_pl_juxtapose_illusion_count(&ext, 0);
    CHECK(procs > 0 && ill == (procs < 10 ? procs : 10),
          "Phantom Lancer Juxtapose PRD procs and caps at 10 illusions");
    D2Modifier *im = find_mod(&ext, 0, D2_MOD_PL_JUXTAPOSE_ILLUSION);
    CHECK(im != nullptr && nearf(im->duration, 7.0f) && im->max_stacks == 10,
          "Phantom Lancer Juxtapose illusion modifier 7s, max 10 stacks");
    /* Attack proc through cast slot3 on enemy target */
    init_duel(&env, &ext, 12, 150.0f, 25);
    ok = d2_hero_phantom_lancer_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Phantom Lancer Juxtapose attack-target cast succeeds");
}

int main() {
    test_invoker();
    test_tinker();
    test_slark();
    test_templar_assassin();
    test_spectre();
    test_phantom_lancer();
    std::printf("[test_wave2e_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
