#include "heroes/hero_undying.cuh"
#include "heroes/hero_disruptor.cuh"
#include "heroes/hero_naga_siren.cuh"
#include "heroes/hero_wisp.cuh"
#include "heroes/hero_visage.cuh"
#include "heroes/hero_shredder.cuh"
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
    c->base_dmg = 150.0f;

    D2Hero *t = &env->heroes[5];
    t->alive = 1; t->team = 1; t->hero_id = 1; /* Anti-Mage stat fallback */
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

/* ===================== Undying (85) ===================== */
static void test_undying() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Decay rank4: 140 magic -> 105 df, -80 max HP/-4 dmg target, +80 HP/+4 dmg self */
    init_duel(&env, &ext, 85, 400.0f, 25);
    add_enemy(&env, 6, 900.0f, 0.0f);
    int ok = d2_hero_undying_cast(&env, &ext, nullptr, 0, 0, 400.0f, 0.0f, 5);
    CHECK(ok == 1, "Undying Q Decay cast succeeds");
    CHECK(nearf(env.heroes[5].hp, 5435.0f, 0.01f) &&
          nearf(env.heroes[5].max_hp, 5540.0f, 0.01f),
          "Undying Decay rank4 105 magic df + -80 max HP");
    CHECK(nearf(env.heroes[0].max_hp, 2500.0f, 0.01f) &&
          nearf(env.heroes[0].hp, 2500.0f, 0.01f),
          "Undying Decay self +80 max HP/current HP");
    D2Modifier *db = find_mod(&ext, 5, D2_MOD_UNDYING_DECAY_DEBUFF);
    D2Modifier *sb = find_mod(&ext, 0, D2_MOD_UNDYING_DECAY_BUFF);
    CHECK(db != nullptr && nearf(db->duration, 35.0f) &&
          nearf(db->delta_dmg, -4.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[5]).dmg, -4.0f),
          "Undying Decay target -4 STR/dmg debuff 35s");
    CHECK(sb != nullptr && nearf(sb->duration, 35.0f) &&
          nearf(sb->delta_dmg, 4.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 4.0f),
          "Undying Decay self +4 STR/dmg buff 35s");
    CHECK(nearf(env.heroes[6].hp, 5620.0f),
          "Undying Decay ignores enemy outside 325u");
    CHECK(nearf(d2_hero_undying_decay_damage(1), 20.0f) &&
          nearf(d2_hero_undying_decay_damage(4), 140.0f) &&
          nearf(d2_hero_undying_decay_radius(4), 325.0f) &&
          nearf(d2_hero_undying_decay_duration(4), 35.0f) &&
          nearf(d2_hero_undying_decay_str_steal(4), 4.0f) &&
          nearf(d2_hero_undying_decay_hp_steal(4), 80.0f) &&
          nearf(d2_hero_undying_strength(30), 105.6f, 0.01f),
          "Undying Decay rank helpers + lvl30 strength 105.6");

    /* W Soul Rip rank4: 50/unit magic; 1 nearby unit -> 37.5 df */
    init_duel(&env, &ext, 85, 500.0f, 25);
    ok = d2_hero_undying_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Undying W Soul Rip cast succeeds");
    CHECK(d2_hero_undying_soul_rip_unit_count(&env, 0, 5) == 1 &&
          nearf(5620.0f - env.heroes[5].hp, 37.5f, 0.01f),
          "Undying Soul Rip 1 nearby unit = 50 magic -> 37.5 df");
    CHECK(nearf(d2_hero_undying_soul_rip_damage_per_unit(1), 14.0f) &&
          nearf(d2_hero_undying_soul_rip_damage_per_unit(4), 50.0f) &&
          d2_hero_undying_soul_rip_max_units() == 10 &&
          nearf(d2_hero_undying_soul_rip_damage(4, 3), 150.0f) &&
          nearf(d2_hero_undying_soul_rip_radius(), 1300.0f) &&
          nearf(d2_hero_undying_soul_rip_cast_range(), 750.0f),
          "Undying Soul Rip rank helpers");

    init_duel(&env, &ext, 85, 2000.0f, 25);
    add_ally(&env, 1, 100.0f, 0.0f);
    env.heroes[1].hp = 1000.0f;
    ok = d2_hero_undying_cast(&env, &ext, nullptr, 0, 1, 100.0f, 0.0f, 1);
    CHECK(ok == 1 && nearf(env.heroes[1].hp, 1050.0f, 0.01f),
          "Undying Soul Rip heals ally for 50 (1 nearby unit)");

    /* E Tombstone rank4: 30s 1200u physical 34 D2Thinker every 2.8s + 5% slow */
    init_duel(&env, &ext, 85, 450.0f, 25);
    ok = d2_hero_undying_cast(&env, &ext, nullptr, 0, 2, 450.0f, 0.0f, 5);
    CHECK(ok == 1, "Undying E Tombstone cast succeeds");
    D2Thinker *tt = find_thinker_effect(&ext, D2_FX_UNDYING_TOMBSTONE);
    CHECK(tt != nullptr, "Undying Tombstone spawns D2Thinker");
    if (tt) {
        CHECK(nearf(tt->x, 450.0f) && nearf(tt->y, 0.0f) &&
              nearf(tt->radius, 1200.0f) &&
              nearf(tt->duration, 30.0f) &&
              nearf(tt->interval, 2.8f) &&
              nearf(tt->dmg, 34.0f) &&
              tt->dmg_type == D2_DMG_PHYSICAL &&
              tt->apply_mod_id == D2_MOD_UNDYING_ZOMBIE_SLOW &&
              nearf(tt->apply_mod_dur, 2.5f) &&
              nearf(tt->apply_ms_pct, -0.05f),
              "Undying Tombstone 1200u, 30s, 2.8s, 34 physical, 5% slow");
    }
    CHECK(nearf(d2_hero_undying_tombstone_interval(1), 4.0f) &&
          nearf(d2_hero_undying_tombstone_interval(4), 2.8f) &&
          nearf(d2_hero_undying_tombstone_duration(4), 30.0f) &&
          nearf(d2_hero_undying_tombstone_zombie_damage(4), 34.0f) &&
          nearf(d2_hero_undying_tombstone_zombie_slow_pct(4), 0.05f) &&
          nearf(d2_hero_undying_tombstone_zombie_slow_duration(4), 2.5f) &&
          d2_hero_undying_tombstone_health(1) == 5 &&
          d2_hero_undying_tombstone_health(4) == 8,
          "Undying Tombstone rank helpers");
    int hit = d2_hero_undying_tombstone_zombie_hit(&env, &ext, 0, 5, 4);
    D2Modifier *zs = find_mod(&ext, 5, D2_MOD_UNDYING_ZOMBIE_SLOW);
    CHECK(hit == 1 && nearf(5620.0f - env.heroes[5].hp, 34.0f, 0.01f) &&
          zs != nullptr && nearf(zs->delta_ms_pct, -0.05f),
          "Undying Tombstone zombie hit 34 physical + 5% slow");
    d2_hero_undying_tombstone_zombie_hit(&env, &ext, 0, 5, 4);
    CHECK(zs != nullptr && zs->stacks == 2 &&
          nearf(d2_mod_aggregate(&ext.mods[5]).ms_pct, -0.10f),
          "Undying Tombstone zombie slow stacks to -10%");

    /* R Flesh Golem rank3: +63 STR = +1260 HP/+63 dmg, +25 MS, aura slow/amp */
    init_duel(&env, &ext, 85, 200.0f, 25);
    add_enemy(&env, 6, 500.0f, 0.0f);
    ok = d2_hero_undying_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Undying R Flesh Golem cast succeeds");
    CHECK(nearf(d2_hero_undying_flesh_golem_bonus_strength(3, 30), 63.0f) &&
          nearf(d2_hero_undying_flesh_golem_bonus_hp(3, 30), 1260.0f) &&
          nearf(d2_hero_undying_flesh_golem_bonus_damage(3, 30), 63.0f) &&
          nearf(env.heroes[0].max_hp, 3680.0f, 0.01f) &&
          nearf(env.heroes[0].hp, 3680.0f, 0.01f),
          "Undying Flesh Golem rank3 +63 STR/+1260 max HP");
    D2Modifier *fg = find_mod(&ext, 0, D2_MOD_UNDYING_FLESH_GOLEM);
    CHECK(fg != nullptr && nearf(fg->duration, 40.0f) &&
          nearf(fg->delta_dmg, 63.0f) &&
          nearf(fg->delta_ms_flat, 25.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 63.0f) &&
          nearf(d2_hero_undying_flesh_golem_amp_damage(&env, &ext, 0, 5, 100.0f),
                130.0f),
          "Undying Flesh Golem self buff + damage amp 30%");
    D2Modifier *fd = find_mod(&ext, 5, D2_MOD_UNDYING_FLESH_GOLEM_DEBUFF);
    CHECK(fd != nullptr && nearf(fd->duration, 3.0f) &&
          nearf(fd->delta_ms_pct, -0.40f) &&
          nearf(env.heroes[5].slow_pct, 0.40f) &&
          nearf(env.heroes[5].slow_timer, 3.0f),
          "Undying Flesh Golem aura -40% slow for 3s in 375u");
    CHECK(find_mod(&ext, 6, D2_MOD_UNDYING_FLESH_GOLEM_DEBUFF) == nullptr,
          "Undying Flesh Golem aura skips enemy outside 375u");
    CHECK(nearf(d2_hero_undying_flesh_golem_duration(3), 40.0f) &&
          nearf(d2_hero_undying_flesh_golem_str_pct(1), 0.40f) &&
          nearf(d2_hero_undying_flesh_golem_str_pct(3), 0.60f) &&
          nearf(d2_hero_undying_flesh_golem_slow_pct(1), 0.30f) &&
          nearf(d2_hero_undying_flesh_golem_slow_pct(3), 0.40f) &&
          nearf(d2_hero_undying_flesh_golem_damage_amp(1), 0.20f) &&
          nearf(d2_hero_undying_flesh_golem_damage_amp(3), 0.30f) &&
          nearf(d2_hero_undying_flesh_golem_move_bonus(3), 25.0f),
          "Undying Flesh Golem rank helpers");
}

/* ===================== Disruptor (87) ===================== */
static void test_disruptor() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Thunder Strike rank4: immediate 90 df + periodic thinker 4 strikes 2s */
    init_duel(&env, &ext, 87, 500.0f, 25);
    int ok = d2_hero_disruptor_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Disruptor Q Thunder Strike cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 90.0f, 0.01f),
          "Disruptor Thunder Strike rank4 immediate 120 magic -> 90 df");
    D2Modifier *ts = find_mod(&ext, 5, D2_MOD_DISRUPTOR_THUNDER_SLOW);
    CHECK(ts != nullptr && nearf(ts->duration, 0.3f) &&
          nearf(ts->delta_ms_pct, -1.0f) &&
          nearf(env.heroes[5].slow_pct, 1.0f) &&
          nearf(env.heroes[5].slow_timer, 0.3f),
          "Disruptor Thunder Strike 100% slow for 0.3s");
    D2Thinker *tt = find_thinker_effect(&ext, D2_FX_DISRUPTOR_THUNDER_STRIKE);
    CHECK(tt != nullptr, "Disruptor Thunder Strike spawns D2Thinker");
    if (tt) {
        CHECK(nearf(tt->x, 500.0f) && nearf(tt->y, 0.0f) &&
              nearf(tt->radius, 260.0f) &&
              nearf(tt->duration, 6.0f) &&
              nearf(tt->interval, 2.0f) &&
              nearf(tt->dmg, 120.0f) &&
              tt->dmg_type == D2_DMG_MAGICAL &&
              tt->apply_mod_id == D2_MOD_DISRUPTOR_THUNDER_SLOW &&
              nearf(tt->apply_mod_dur, 0.3f) &&
              nearf(tt->apply_ms_pct, -1.0f),
              "Disruptor Thunder Strike 260u, 6s, 2s, 120 magic, 100% slow");
    }
    CHECK(nearf(d2_hero_disruptor_thunder_strike_damage(1), 30.0f) &&
          nearf(d2_hero_disruptor_thunder_strike_damage(4), 120.0f) &&
          d2_hero_disruptor_thunder_strike_strikes(4) == 4 &&
          nearf(d2_hero_disruptor_thunder_strike_interval(4), 2.0f) &&
          nearf(d2_hero_disruptor_thunder_strike_slow_pct(4), 1.0f) &&
          nearf(d2_hero_disruptor_thunder_strike_slow_duration(4), 0.3f) &&
          nearf(d2_hero_disruptor_thunder_strike_range(4), 800.0f),
          "Disruptor Thunder Strike rank helpers");
    init_duel(&env, &ext, 87, 900.0f, 25);
    CHECK(d2_hero_disruptor_cast(&env, &ext, nullptr, 0, 0, 900.0f, 0.0f, 5) == 0,
          "Disruptor Thunder Strike rejects target outside 800 range");

    /* W Glimpse: fixed target -> min 25 magic -> 18.75 df */
    init_duel(&env, &ext, 87, 500.0f, 25);
    ok = d2_hero_disruptor_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1 && nearf(5620.0f - env.heroes[5].hp, 18.75f, 0.01f),
          "Disruptor Glimpse rank4 no-move = 18.75 df (min 25 magic)");
    init_duel(&env, &ext, 87, 800.0f, 25);
    ok = d2_hero_disruptor_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1 && nearf(env.heroes[5].x, 500.0f, 0.01f) &&
          nearf(env.heroes[5].y, 0.0f, 0.01f) &&
          nearf(5620.0f - env.heroes[5].hp, 105.0f * 0.75f, 0.01f),
          "Disruptor Glimpse repositions 300u + 300*35% = 105 magic -> 78.75 df");
    D2Modifier *gm = find_mod(&ext, 5, D2_MOD_DISRUPTOR_GLIMPSE);
    CHECK(gm != nullptr && nearf(gm->duration, 4.0f),
          "Disruptor Glimpse backtrack marker 4s");
    CHECK(nearf(d2_hero_disruptor_glimpse_damage(4, 0.0f), 25.0f) &&
          nearf(d2_hero_disruptor_glimpse_damage(4, 500.0f), 175.0f) &&
          nearf(d2_hero_disruptor_glimpse_damage(4, 2000.0f), 280.0f) &&
          nearf(d2_hero_disruptor_glimpse_damage(1, 500.0f), 100.0f) &&
          nearf(d2_hero_disruptor_glimpse_cast_range(1), 600.0f) &&
          nearf(d2_hero_disruptor_glimpse_cast_range(4), 1800.0f) &&
          nearf(d2_hero_disruptor_glimpse_backtrack_time(4), 4.0f),
          "Disruptor Glimpse distance-scaled rank helpers");

    /* E Kinetic Field rank4: 1s delay, 350u, 4.4s root thinker */
    init_duel(&env, &ext, 87, 500.0f, 25);
    ok = d2_hero_disruptor_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Disruptor E Kinetic Field cast succeeds");
    D2Thinker *kf = find_thinker_effect(&ext, D2_FX_DISRUPTOR_KINETIC_FIELD);
    CHECK(kf != nullptr, "Disruptor Kinetic Field spawns D2Thinker");
    if (kf) {
        CHECK(nearf(kf->x, 500.0f) && nearf(kf->y, 0.0f) &&
              nearf(kf->radius, 350.0f) &&
              nearf(kf->delay, 1.0f) &&
              nearf(kf->duration, 4.4f) &&
              nearf(kf->interval, 0.5f) &&
              kf->dmg == 0.0f &&
              kf->apply_mod_id == D2_MOD_DISRUPTOR_KINETIC_FIELD &&
              nearf(kf->apply_mod_dur, 0.5f) &&
              (kf->apply_state_mask & D2_STATE_ROOTED) != 0u,
              "Disruptor Kinetic Field 350u, 1s delay, 4.4s, root");
    }
    CHECK(nearf(d2_hero_disruptor_kinetic_field_radius(4), 350.0f) &&
          nearf(d2_hero_disruptor_kinetic_field_formation_time(4), 1.0f) &&
          nearf(d2_hero_disruptor_kinetic_field_duration(1), 2.6f) &&
          nearf(d2_hero_disruptor_kinetic_field_duration(4), 4.4f) &&
          nearf(d2_hero_disruptor_kinetic_field_cast_range(4), 900.0f),
          "Disruptor Kinetic Field rank helpers");

    /* R Static Storm rank3: silence + ramping 550u 6s magic thinker */
    init_duel(&env, &ext, 87, 500.0f, 25);
    add_enemy(&env, 6, 1500.0f, 0.0f);
    ok = d2_hero_disruptor_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Disruptor R Static Storm cast succeeds");
    D2Modifier *ss = find_mod(&ext, 5, D2_MOD_DISRUPTOR_STATIC_STORM);
    CHECK(ss != nullptr && nearf(ss->duration, 0.3f) &&
          (ss->state_mask & D2_STATE_SILENCED) != 0u &&
          nearf(env.heroes[5].silence_timer, 0.3f),
          "Disruptor Static Storm immediate silence 0.3s");
    D2Thinker *st = find_thinker_effect(&ext, D2_FX_DISRUPTOR_STATIC_STORM);
    CHECK(st != nullptr, "Disruptor Static Storm spawns D2Thinker");
    if (st) {
        CHECK(nearf(st->x, 500.0f) && nearf(st->y, 0.0f) &&
              nearf(st->radius, 550.0f) &&
              nearf(st->duration, 6.0f) &&
              nearf(st->interval, 0.3f) &&
              st->dmg_type == D2_DMG_MAGICAL &&
              nearf(st->dmg, 45.9375f, 0.01f) &&
              st->apply_mod_id == D2_MOD_DISRUPTOR_STATIC_STORM &&
              nearf(st->apply_mod_dur, 0.3f) &&
              (st->apply_state_mask & D2_STATE_SILENCED) != 0u,
              "Disruptor Static Storm 550u, 6s, 0.3s, ramped magic, silence");
    }
    CHECK(find_mod(&ext, 6, D2_MOD_DISRUPTOR_STATIC_STORM) == nullptr,
          "Disruptor Static Storm ignores enemy outside 550u");
    CHECK(nearf(d2_hero_disruptor_static_storm_radius(3), 550.0f) &&
          nearf(d2_hero_disruptor_static_storm_duration(3), 6.0f) &&
          d2_hero_disruptor_static_storm_pulses(3) == 20 &&
          nearf(d2_hero_disruptor_static_storm_interval(3), 0.3f) &&
          nearf(d2_hero_disruptor_static_storm_max_dps(1), 200.0f) &&
          nearf(d2_hero_disruptor_static_storm_max_dps(3), 350.0f) &&
          nearf(d2_hero_disruptor_static_storm_pulse_damage(3, 1), 4.375f) &&
          nearf(d2_hero_disruptor_static_storm_pulse_damage(3, 10), 43.75f) &&
          nearf(d2_hero_disruptor_static_storm_pulse_damage(3, 20), 87.5f) &&
          nearf(d2_hero_disruptor_static_storm_tick_damage(3), 45.9375f, 0.01f),
          "Disruptor Static Storm ramping pulse helpers");
}

/* ===================== Naga Siren (89) ===================== */
static void test_naga_siren() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Mirror Image rank4: basic dispel + 0.5s invuln + 3 illusions 26s */
    init_duel(&env, &ext, 89, 200.0f, 25);
    D2Modifier deb{};
    deb.mod_id = 8999u;
    deb.caster_slot = 1;
    deb.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    deb.duration = 5.0f;
    deb.state_mask = D2_STATE_SILENCED;
    d2_hc_apply_mod(&env, &ext, 0, &deb);
    int ok = d2_hero_naga_siren_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Naga Siren Q Mirror Image cast succeeds");
    CHECK(find_mod(&ext, 0, 8999u) == nullptr,
          "Naga Siren Mirror Image basic dispel removes dispellable debuff");
    D2Modifier *inv = find_mod(&ext, 0, D2_MOD_NAGA_MIRROR_INVULN);
    CHECK(inv != nullptr && nearf(inv->duration, 0.5f) &&
          (inv->state_mask & D2_STATE_INVULN) != 0u,
          "Naga Siren Mirror Image 0.5s invulnerability");
    D2Modifier *mi = find_mod(&ext, 0, D2_MOD_NAGA_MIRROR_IMAGE);
    CHECK(mi != nullptr && nearf(mi->duration, 26.0f) &&
          mi->stacks == 3 && mi->max_stacks == 3,
          "Naga Siren Mirror Image 3 illusions for 26s");
    float self_dmg = d2_hc_deal_hero_damage(&env, &ext, 0, 0, 500.0f,
                                             D2_DMG_MAGICAL, 1);
    CHECK(nearf(self_dmg, 0.0f), "Naga Siren Mirror Image invuln blocks damage");
    CHECK(d2_hero_naga_siren_mirror_image_count(4) == 3 &&
          nearf(d2_hero_naga_siren_mirror_image_duration(4), 26.0f) &&
          nearf(d2_hero_naga_siren_mirror_image_invuln_duration(4), 0.5f) &&
          nearf(d2_hero_naga_siren_mirror_image_outgoing_pct(1), 0.25f) &&
          nearf(d2_hero_naga_siren_mirror_image_outgoing_pct(4), 0.40f) &&
          nearf(d2_hero_naga_siren_mirror_image_incoming_pct(4), 2.50f) &&
          nearf(d2_hero_naga_siren_mirror_image_outgoing_damage(4, 200.0f), 80.0f) &&
          nearf(d2_hero_naga_siren_mirror_image_incoming_damage(4, 200.0f), 500.0f),
          "Naga Siren Mirror Image rank helpers");

    /* W Ensnare rank4: BKB-piercing root 5s + projectile */
    init_duel(&env, &ext, 89, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    ok = d2_hero_naga_siren_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Naga Siren W Ensnare cast succeeds");
    D2Modifier *net = find_mod(&ext, 5, D2_MOD_NAGA_ENSNARE);
    CHECK(net != nullptr && nearf(net->duration, 5.0f) &&
          (net->state_mask & D2_STATE_ROOTED) != 0u &&
          (net->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
          "Naga Siren Ensnare BKB-piercing ROOTED for 5s");
    D2LinearWave *nw = find_wave_effect(&ext, D2_FX_NAGA_ENSNARE);
    CHECK(nw != nullptr && nearf(nw->max_dist, 500.0f) &&
          nw->pierces_bkb == 1u &&
          nearf(nw->vx, 1500.0f) && nearf(nw->vy, 0.0f) &&
          nw->apply_mod_id == D2_MOD_NAGA_ENSNARE &&
          nearf(nw->apply_mod_dur, 5.0f) &&
          (nw->apply_state_mask & D2_STATE_ROOTED) != 0u,
          "Naga Siren Ensnare 1500 speed projectile root 5s");
    CHECK(nearf(d2_hero_naga_siren_ensnare_duration(1), 2.75f) &&
          nearf(d2_hero_naga_siren_ensnare_duration(4), 5.0f) &&
          nearf(d2_hero_naga_siren_ensnare_range(1), 500.0f) &&
          nearf(d2_hero_naga_siren_ensnare_range(4), 575.0f) &&
          nearf(d2_hero_naga_siren_ensnare_net_speed(4), 1500.0f) &&
          d2_hero_naga_siren_ensnare_pierces_bkb(4) == 1,
          "Naga Siren Ensnare rank helpers");
    init_duel(&env, &ext, 89, 700.0f, 25);
    CHECK(d2_hero_naga_siren_cast(&env, &ext, nullptr, 0, 1, 700.0f, 0.0f, 5) == 0,
          "Naga Siren Ensnare rejects target outside 575 range");

    /* E Rip Tide rank4: 300u AoE 45 df magic + -8 armor/-10% status res 4s */
    init_duel(&env, &ext, 89, 200.0f, 25);
    add_enemy(&env, 6, 400.0f, 0.0f);
    ok = d2_hero_naga_siren_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Naga Siren E Rip Tide cast succeeds");
    CHECK(find_mod(&ext, 0, D2_MOD_NAGA_RIP_TIDE_PASSIVE) != nullptr,
          "Naga Siren Rip Tide passive marker applied");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 45.0f, 0.01f),
          "Naga Siren Rip Tide rank4 60 magic -> 45 df");
    D2Modifier *rt = find_mod(&ext, 5, D2_MOD_NAGA_RIP_TIDE);
    CHECK(rt != nullptr && nearf(rt->duration, 4.0f) &&
          nearf(rt->delta_armor, -8.0f) &&
          nearf(rt->delta_status_res, -0.10f) &&
          nearf(d2_mod_aggregate(&ext.mods[5]).armor, -8.0f),
          "Naga Siren Rip Tide -8 armor / -10% status res for 4s");
    CHECK(find_mod(&ext, 6, D2_MOD_NAGA_RIP_TIDE) == nullptr &&
          nearf(env.heroes[6].hp, 5620.0f),
          "Naga Siren Rip Tide ignores enemy outside 300u");
    CHECK(nearf(d2_hero_naga_siren_rip_tide_damage(1), 30.0f) &&
          nearf(d2_hero_naga_siren_rip_tide_damage(4), 60.0f) &&
          nearf(d2_hero_naga_siren_rip_tide_armor_reduction(1), 3.5f) &&
          nearf(d2_hero_naga_siren_rip_tide_armor_reduction(4), 8.0f) &&
          nearf(d2_hero_naga_siren_rip_tide_status_res_reduction(4), 0.10f) &&
          nearf(d2_hero_naga_siren_rip_tide_radius(4), 300.0f) &&
          nearf(d2_hero_naga_siren_rip_tide_duration(4), 4.0f) &&
          d2_hero_naga_siren_rip_tide_hits(4) == 6,
          "Naga Siren Rip Tide rank helpers");

    /* R Song of the Siren rank3: 1400u sleep (stun+invuln) 7s + ally HoT */
    init_duel(&env, &ext, 89, 500.0f, 25);
    add_enemy(&env, 6, 1500.0f, 0.0f);
    add_ally(&env, 1, 300.0f, 0.0f);
    env.heroes[1].hp = 1000.0f;
    ok = d2_hero_naga_siren_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Naga Siren R Song of the Siren cast succeeds");
    D2Modifier *sl = find_mod(&ext, 5, D2_MOD_NAGA_SONG_OF_THE_SIREN);
    CHECK(sl != nullptr && nearf(sl->duration, 7.0f) &&
          (sl->state_mask & D2_STATE_STUNNED) != 0u &&
          (sl->state_mask & D2_STATE_INVULN) != 0u &&
          nearf(env.heroes[5].stun_timer, 7.0f),
          "Naga Siren Song sleep = STUNNED|INVULN for 7s");
    CHECK(find_mod(&ext, 6, D2_MOD_NAGA_SONG_OF_THE_SIREN) == nullptr,
          "Naga Siren Song ignores enemy outside 1400u");
    float blocked = d2_hc_deal_hero_damage(&env, &ext, 0, 5, 500.0f,
                                            D2_DMG_MAGICAL, 1);
    CHECK(nearf(blocked, 0.0f), "Naga Siren Song invulnerability blocks damage");
    D2Modifier *hot_a = find_mod(&ext, 1, D2_MOD_NAGA_SONG_HEAL);
    D2Modifier *hot_c = find_mod(&ext, 0, D2_MOD_NAGA_SONG_HEAL);
    CHECK(hot_a != nullptr && nearf(hot_a->duration, 7.0f) &&
          nearf(hot_a->tick_interval, 1.0f) &&
          nearf(hot_a->dot_dmg, -60.0f, 0.01f),
          "Naga Siren Song ally HoT 3% max HP/s = 60/s");
    CHECK(hot_c != nullptr && nearf(hot_c->dot_dmg, -72.6f, 0.01f),
          "Naga Siren Song caster HoT 3% of 2420 = 72.6/s");
    float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[1], 1.0f, &pd, &md, &pur, &heal);
    CHECK(nearf(heal, 60.0f, 0.01f) &&
          nearf(d2_hc_heal(&env, 1, heal), 60.0f, 0.01f),
          "Naga Siren Song HoT ticks 60 HP after 1s");
    CHECK(nearf(d2_hero_naga_siren_song_of_the_siren_radius(1), 900.0f) &&
          nearf(d2_hero_naga_siren_song_of_the_siren_radius(3), 1400.0f) &&
          nearf(d2_hero_naga_siren_song_of_the_siren_duration(3), 7.0f) &&
          nearf(d2_hero_naga_siren_song_of_the_siren_heal_pct(1), 0.01f) &&
          nearf(d2_hero_naga_siren_song_of_the_siren_heal_pct(3), 0.03f) &&
          nearf(d2_hero_naga_siren_song_of_the_siren_heal_per_sec(3, 2000.0f), 60.0f),
          "Naga Siren Song rank helpers");
}

/* ===================== Io / Wisp (91) ===================== */
static void test_wisp() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Tether rank4: dash to ally, ally +12% MS, pass-through -60% slow 0.2s */
    init_duel(&env, &ext, 91, 200.0f, 25);
    add_ally(&env, 1, 300.0f, 200.0f);
    add_enemy(&env, 6, 150.0f, 100.0f);
    add_enemy(&env, 7, 800.0f, 0.0f);
    int ok = d2_hero_wisp_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, 1);
    CHECK(ok == 1, "Wisp Q Tether cast succeeds");
    CHECK(nearf(env.heroes[0].x, 300.0f, 0.01f) &&
          nearf(env.heroes[0].y, 200.0f, 0.01f),
          "Wisp Tether dashes to ally within 700 latch range");
    D2Modifier *th = find_mod(&ext, 1, D2_MOD_WISP_TETHER);
    CHECK(th != nullptr && nearf(th->delta_ms_pct, 0.12f) &&
          nearf(d2_mod_aggregate(&ext.mods[1]).ms_pct, 0.12f),
          "Wisp Tether ally +12% MS buff");
    D2Modifier *ts = find_mod(&ext, 6, D2_MOD_WISP_TETHER_SLOW);
    CHECK(ts != nullptr && nearf(ts->duration, 0.2f) &&
          nearf(ts->delta_ms_pct, -0.60f) &&
          nearf(env.heroes[6].slow_pct, 0.60f) &&
          nearf(env.heroes[6].slow_timer, 0.2f),
          "Wisp Tether pass-through -60% slow for 0.2s");
    CHECK(find_mod(&ext, 7, D2_MOD_WISP_TETHER_SLOW) == nullptr,
          "Wisp Tether ignores enemy off the dash line");
    CHECK(nearf(d2_hero_wisp_tether_ms_pct(1), 0.06f) &&
          nearf(d2_hero_wisp_tether_ms_pct(4), 0.12f) &&
          nearf(d2_hero_wisp_tether_slow_pct(1), 0.15f) &&
          nearf(d2_hero_wisp_tether_slow_pct(4), 0.60f) &&
          nearf(d2_hero_wisp_tether_slow_duration(4), 0.2f) &&
          nearf(d2_hero_wisp_tether_cast_range(), 1600.0f) &&
          nearf(d2_hero_wisp_tether_latch_distance(), 700.0f),
          "Wisp Tether rank helpers");

    /* W Spirits rank4: 15s 425u magic burst thinker every 1s + self marker */
    init_duel(&env, &ext, 91, 200.0f, 25);
    ok = d2_hero_wisp_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Wisp W Spirits cast succeeds");
    D2Thinker *sp = find_thinker_effect(&ext, D2_FX_WISP_SPIRITS);
    CHECK(sp != nullptr, "Wisp Spirits spawns D2Thinker");
    if (sp) {
        CHECK(nearf(sp->x, 0.0f) && nearf(sp->y, 0.0f) &&
              nearf(sp->radius, 425.0f) &&
              nearf(sp->duration, 15.0f) &&
              nearf(sp->interval, 1.0f) &&
              nearf(sp->dmg, 90.0f) &&
              sp->dmg_type == D2_DMG_MAGICAL,
              "Wisp Spirits 425u, 15s, 1s interval, 90 magic");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, sp->dmg,
                                              sp->dmg_type, sp->pierces_bkb);
        CHECK(nearf(dealt, 67.5f, 0.01f),
              "Wisp Spirits burst 90 magic -> 67.5 df on 25% MR");
    }
    D2Modifier *spm = find_mod(&ext, 0, D2_MOD_WISP_SPIRITS);
    CHECK(spm != nullptr && nearf(spm->duration, 15.0f),
          "Wisp Spirits self marker 15s");
    CHECK(nearf(d2_hero_wisp_spirits_damage(1), 30.0f) &&
          nearf(d2_hero_wisp_spirits_damage(4), 90.0f) &&
          nearf(d2_hero_wisp_spirits_creep_damage(4), 30.0f) &&
          d2_hero_wisp_spirits_count(4) == 5 &&
          nearf(d2_hero_wisp_spirits_duration(4), 15.0f) &&
          nearf(d2_hero_wisp_spirits_radius(4), 425.0f) &&
          nearf(d2_hero_wisp_spirits_hit_radius(4), 150.0f) &&
          nearf(d2_hero_wisp_spirits_explode_radius(4), 360.0f) &&
          nearf(d2_hero_wisp_spirits_revolution_time(4), 5.0f) &&
          nearf(d2_hero_wisp_spirits_interval(4), 1.0f),
          "Wisp Spirits rank helpers");

    /* E Overcharge rank4: +110 AS, +14% spell amp, 0.8% max HP/s HoT 7s */
    init_duel(&env, &ext, 91, 200.0f, 25);
    env.heroes[0].hp = 1000.0f;
    ok = d2_hero_wisp_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Wisp E Overcharge cast succeeds");
    D2Modifier *oc = find_mod(&ext, 0, D2_MOD_WISP_OVERCHARGE);
    CHECK(oc != nullptr && nearf(oc->duration, 7.0f) &&
          nearf(oc->delta_as, 110.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).as, 110.0f) &&
          nearf(oc->tick_interval, 0.5f) &&
          nearf(oc->dot_dmg, -(2420.0f * 0.008f * 0.5f), 0.01f),
          "Wisp Overcharge rank4 +110 AS, 0.5s max-HP% HoT 7s");
    float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[0], 0.5f, &pd, &md, &pur, &heal);
    CHECK(nearf(heal, 9.68f, 0.01f) &&
          nearf(d2_hc_heal(&env, 0, heal), 9.68f, 0.01f),
          "Wisp Overcharge HoT heals 9.68 (0.4% max HP) per 0.5s");
    CHECK(nearf(d2_hero_wisp_overcharge_as_bonus(1), 35.0f) &&
          nearf(d2_hero_wisp_overcharge_as_bonus(4), 110.0f) &&
          nearf(d2_hero_wisp_overcharge_spell_amp(1), 0.08f) &&
          nearf(d2_hero_wisp_overcharge_spell_amp(4), 0.14f) &&
          nearf(d2_hero_wisp_overcharge_duration(4), 7.0f) &&
          nearf(d2_hero_wisp_overcharge_hp_regen_pct(1), 0.005f) &&
          nearf(d2_hero_wisp_overcharge_hp_regen_pct(4), 0.008f) &&
          nearf(d2_hero_wisp_overcharge_hp_regen_per_sec(4, 2420.0f), 19.36f, 0.01f),
          "Wisp Overcharge rank helpers");

    /* R Relocate rank3: 3s delayed global teleport thinker + 12s return */
    init_duel(&env, &ext, 91, 200.0f, 25);
    ok = d2_hero_wisp_cast(&env, &ext, nullptr, 0, 3, 500.0f, -100.0f, -1);
    CHECK(ok == 1, "Wisp R Relocate cast succeeds");
    D2Thinker *rl = find_thinker_effect(&ext, D2_FX_WISP_RELOCATE);
    CHECK(rl != nullptr, "Wisp Relocate spawns D2Thinker");
    if (rl) {
        CHECK(nearf(rl->x, 500.0f) && nearf(rl->y, -100.0f) &&
              nearf(rl->delay, 3.0f) && nearf(rl->duration, 12.0f) &&
              nearf(rl->interval, 0.0f) && nearf(rl->dmg, 0.0f),
              "Wisp Relocate rank3 delay 3s, x500 y-100, 12s return");
    }
    D2Modifier *tp = find_mod(&ext, 0, D2_MOD_WISP_RELOCATE);
    D2Modifier *rr = find_mod(&ext, 0, D2_MOD_WISP_RELOCATE_RETURN);
    CHECK(tp != nullptr && nearf(tp->duration, 3.0f) &&
          rr != nullptr && nearf(rr->duration, 12.0f),
          "Wisp Relocate teleport 3s + return 12s markers");
    CHECK(nearf(d2_hero_wisp_relocate_cast_delay(1), 3.5f) &&
          nearf(d2_hero_wisp_relocate_cast_delay(2), 3.25f) &&
          nearf(d2_hero_wisp_relocate_cast_delay(3), 3.0f) &&
          nearf(d2_hero_wisp_relocate_return_time(3), 12.0f),
          "Wisp Relocate rank helpers");
}

/* ===================== Visage (92) ===================== */
static void test_visage() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Grave Chill rank4: steal 70 AS + 30% MS for 5s */
    init_duel(&env, &ext, 92, 500.0f, 25);
    int ok = d2_hero_visage_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Visage Q Grave Chill cast succeeds");
    D2Modifier *gb = find_mod(&ext, 0, D2_MOD_VISAGE_GRAVE_CHILL_BUFF);
    D2Modifier *gd = find_mod(&ext, 5, D2_MOD_VISAGE_GRAVE_CHILL_DEBUFF);
    CHECK(gb != nullptr && nearf(gb->duration, 5.0f) &&
          nearf(gb->delta_as, 70.0f) && nearf(gb->delta_ms_pct, 0.30f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).as, 70.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).ms_pct, 0.30f),
          "Visage Grave Chill self +70 AS/+30% MS buff");
    CHECK(gd != nullptr && nearf(gd->duration, 5.0f) &&
          nearf(gd->delta_as, -70.0f) && nearf(gd->delta_ms_pct, -0.30f) &&
          nearf(d2_mod_aggregate(&ext.mods[5]).as, -70.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[5]).ms_pct, -0.30f) &&
          nearf(env.heroes[5].slow_pct, 0.30f) &&
          nearf(env.heroes[5].slow_timer, 5.0f),
          "Visage Grave Chill target -70 AS/-30% MS debuff");
    CHECK(nearf(d2_hero_visage_grave_chill_as_bonus(1), 40.0f) &&
          nearf(d2_hero_visage_grave_chill_as_bonus(4), 70.0f) &&
          nearf(d2_hero_visage_grave_chill_ms_pct(1), 0.12f) &&
          nearf(d2_hero_visage_grave_chill_ms_pct(4), 0.30f) &&
          nearf(d2_hero_visage_grave_chill_duration(4), 5.0f) &&
          nearf(d2_hero_visage_grave_chill_range(4), 625.0f),
          "Visage Grave Chill rank helpers");
    init_duel(&env, &ext, 92, 700.0f, 25);
    CHECK(d2_hero_visage_cast(&env, &ext, nullptr, 0, 0, 700.0f, 0.0f, 5) == 0,
          "Visage Grave Chill rejects target outside 625 range");

    /* W Soul Assumption: 20 base magic -> 15 df, then 3 charges -> 230 magic */
    init_duel(&env, &ext, 92, 500.0f, 25);
    ok = d2_hero_visage_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Visage W Soul Assumption cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 15.0f, 0.01f),
          "Visage Soul Assumption 0 charges = 20 magic -> 15 df");
    D2Modifier *sa = find_mod(&ext, 0, D2_MOD_VISAGE_SOUL_ASSUMPTION);
    CHECK(sa != nullptr && sa->stacks == 0 &&
          d2_hero_visage_soul_assumption_charges(&ext, 0) == 0,
          "Visage Soul Assumption marker active with 0 charges");
    int ch = d2_hero_visage_soul_assumption_add_charge(&env, &ext, 0, 3);
    CHECK(ch == 3 && d2_hero_visage_soul_assumption_charges(&ext, 0) == 3,
          "Visage Soul Assumption gains 3 soul charges");
    env.heroes[5].hp = 5620.0f;
    ok = d2_hero_visage_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1 && nearf(5620.0f - env.heroes[5].hp, 172.5f, 0.01f),
          "Visage Soul Assumption 3 charges = 230 magic -> 172.5 df");
    CHECK(d2_hero_visage_soul_assumption_charges(&ext, 0) == 0,
          "Visage Soul Assumption consumes all charges on cast");
    CHECK(nearf(d2_hero_visage_soul_assumption_base_damage(1), 20.0f) &&
          nearf(d2_hero_visage_soul_assumption_charge_damage(1), 70.0f) &&
          d2_hero_visage_soul_assumption_max_charges(1) == 3 &&
          d2_hero_visage_soul_assumption_max_charges(4) == 6 &&
          nearf(d2_hero_visage_soul_assumption_damage(4, 0), 20.0f) &&
          nearf(d2_hero_visage_soul_assumption_damage(4, 3), 230.0f) &&
          nearf(d2_hero_visage_soul_assumption_damage(4, 6), 440.0f) &&
          nearf(d2_hero_visage_soul_assumption_damage(4, 10), 440.0f) &&
          nearf(d2_hero_visage_soul_assumption_stack_duration(4), 6.0f) &&
          nearf(d2_hero_visage_soul_assumption_cast_range(4), 1000.0f) &&
          nearf(d2_hero_visage_soul_assumption_radius(4), 1800.0f),
          "Visage Soul Assumption charge scaling helpers");

    /* E Gravekeeper's Cloak rank4: 4 layers, 20%/layer, 80% max reduction */
    init_duel(&env, &ext, 92, 300.0f, 25);
    ok = d2_hero_visage_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Visage E Gravekeeper's Cloak cast succeeds");
    D2Modifier *ck = find_mod(&ext, 0, D2_MOD_VISAGE_GRAVEKEEPERS_CLOAK);
    CHECK(ck != nullptr && ck->stacks == 4 && ck->max_stacks == 4 &&
          d2_hero_visage_gravekeepers_cloak_layers(&ext, 0) == 4,
          "Visage Gravekeeper's Cloak 4 layers applied");
    CHECK(nearf(d2_hero_visage_gravekeepers_cloak_per_layer(1), 0.08f) &&
          nearf(d2_hero_visage_gravekeepers_cloak_per_layer(4), 0.20f) &&
          d2_hero_visage_gravekeepers_cloak_max_layers(4) == 4 &&
          nearf(d2_hero_visage_gravekeepers_cloak_max_reduction(1), 0.32f) &&
          nearf(d2_hero_visage_gravekeepers_cloak_max_reduction(4), 0.80f) &&
          nearf(d2_hero_visage_gravekeepers_cloak_damage_reduction(4, 4), 0.80f) &&
          nearf(d2_hero_visage_gravekeepers_cloak_damage_reduction(4, 2), 0.40f) &&
          nearf(d2_hero_visage_gravekeepers_cloak_damage_reduction(4, 9), 0.80f) &&
          nearf(d2_hero_visage_gravekeepers_cloak_mitigate(4, 4, 100.0f), 20.0f) &&
          nearf(d2_hero_visage_gravekeepers_cloak_mitigate(4, 2, 100.0f), 60.0f) &&
          nearf(d2_hero_visage_gravekeepers_cloak_mitigate_current(&env, &ext,
                                                                  0, 0, 100.0f),
                20.0f) &&
          d2_hero_visage_gravekeepers_cloak_recovery_time(1) == 7 &&
          d2_hero_visage_gravekeepers_cloak_recovery_time(4) == 4 &&
          nearf(d2_hero_visage_gravekeepers_cloak_minimum_damage(4), 40.0f),
          "Visage Gravekeeper's Cloak layer reduction helpers");

    /* R Summon Familiars rank3: 2 familiars + 0.55s delayed 375u stun burst */
    init_duel(&env, &ext, 92, 300.0f, 25);
    ok = d2_hero_visage_cast(&env, &ext, nullptr, 0, 3, 300.0f, 0.0f, 5);
    CHECK(ok == 1, "Visage R Summon Familiars cast succeeds");
    D2Modifier *fm = find_mod(&ext, 0, D2_MOD_VISAGE_SUMMON_FAMILIARS);
    CHECK(fm != nullptr && fm->stacks == 2 && fm->max_stacks == 2,
          "Visage Summon Familiars summons 2 familiars");
    D2Thinker *sf = find_thinker_effect(&ext, D2_FX_VISAGE_STONE_FORM);
    CHECK(sf != nullptr, "Visage Stone Form spawns D2Thinker");
    if (sf) {
        CHECK(nearf(sf->x, 300.0f) && nearf(sf->y, 0.0f) &&
              nearf(sf->radius, 375.0f) &&
              nearf(sf->delay, 0.55f) &&
              nearf(sf->duration, 0.0f) &&
              nearf(sf->dmg, 140.0f) &&
              sf->dmg_type == D2_DMG_MAGICAL &&
              sf->apply_mod_id == D2_MOD_VISAGE_STONE_STUN &&
              nearf(sf->apply_mod_dur, 1.2f) &&
              (sf->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Visage Stone Form 375u, 0.55s delay, 140 magic + 1.2s stun");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, sf->dmg,
                                             sf->dmg_type, sf->pierces_bkb);
        CHECK(nearf(dealt, 105.0f, 0.01f),
              "Visage Stone Form 140 magic -> 105 df on 25% MR");
    }
    CHECK(d2_hero_visage_summon_familiars_count(3) == 2 &&
          nearf(d2_hero_visage_summon_familiars_hp(1), 450.0f) &&
          nearf(d2_hero_visage_summon_familiars_hp(3), 750.0f) &&
          nearf(d2_hero_visage_summon_familiars_damage(1), 25.0f) &&
          nearf(d2_hero_visage_summon_familiars_damage(3), 75.0f) &&
          nearf(d2_hero_visage_summon_familiars_armor(1), 2.0f) &&
          nearf(d2_hero_visage_summon_familiars_armor(3), 4.0f) &&
          nearf(d2_hero_visage_summon_familiars_stone_delay(3), 0.55f) &&
          nearf(d2_hero_visage_summon_familiars_stone_radius(3), 375.0f) &&
          nearf(d2_hero_visage_summon_familiars_stone_damage(1), 60.0f) &&
          nearf(d2_hero_visage_summon_familiars_stone_damage(3), 140.0f) &&
          nearf(d2_hero_visage_summon_familiars_stone_stun(1), 0.8f) &&
          nearf(d2_hero_visage_summon_familiars_stone_stun(3), 1.2f) &&
          nearf(d2_hero_visage_summon_familiars_stone_duration(3), 6.0f) &&
          nearf(d2_hero_visage_summon_familiars_stone_hp_regen(1), 150.0f) &&
          nearf(d2_hero_visage_summon_familiars_stone_hp_regen(3), 200.0f),
          "Visage Summon Familiars / Stone Form rank helpers");
}

/* ===================== Timbersaw / Shredder (98) ===================== */
static void test_shredder() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Whirling Death rank4: 325u pure 240 + -13% primary stat 13s */
    init_duel(&env, &ext, 98, 200.0f, 25);
    add_enemy(&env, 6, 400.0f, 0.0f);
    int ok = d2_hero_shredder_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Shredder Q Whirling Death cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 240.0f, 0.01f),
          "Shredder Whirling Death rank4 240 pure");
    D2Modifier *wd = find_mod(&ext, 5, D2_MOD_SHREDDER_WHIRLING_DEATH);
    CHECK(wd != nullptr && nearf(wd->duration, 13.0f) &&
          nearf(wd->delta_dmg, -3.25f, 0.01f) &&
          nearf(d2_mod_aggregate(&ext.mods[5]).dmg, -3.25f, 0.01f),
          "Shredder Whirling Death -13% primary stat (AM lvl1 agi25 -> -3.25) 13s");
    CHECK(find_mod(&ext, 6, D2_MOD_SHREDDER_WHIRLING_DEATH) == nullptr &&
          nearf(env.heroes[6].hp, 5620.0f),
          "Shredder Whirling Death ignores enemy outside 325u");
    CHECK(nearf(d2_hero_shredder_whirling_death_damage(1), 60.0f) &&
          nearf(d2_hero_shredder_whirling_death_damage(4), 240.0f) &&
          nearf(d2_hero_shredder_whirling_death_radius(4), 325.0f) &&
          nearf(d2_hero_shredder_whirling_death_duration(1), 7.0f) &&
          nearf(d2_hero_shredder_whirling_death_duration(4), 13.0f) &&
          nearf(d2_hero_shredder_whirling_death_stat_loss_pct(4), 0.13f) &&
          nearf(d2_hero_shredder_whirling_death_tree_scale(1), 7.0f) &&
          nearf(d2_hero_shredder_whirling_death_tree_scale(4), 28.0f) &&
          nearf(d2_hero_shredder_whirling_death_stat_loss(&env.heroes[5], 4), 3.25f, 0.01f),
          "Shredder Whirling Death rank + primary stat loss helpers");

    /* W Timber Chain rank4: dash 1000u + pure 225 linear wave at 2800 speed */
    init_duel(&env, &ext, 98, 600.0f, 25);
    ok = d2_hero_shredder_cast(&env, &ext, nullptr, 0, 1, 1000.0f, 0.0f, -1);
    CHECK(ok == 1, "Shredder W Timber Chain cast succeeds");
    CHECK(nearf(env.heroes[0].x, 1000.0f, 0.01f) &&
          nearf(env.heroes[0].y, 0.0f, 0.01f),
          "Shredder Timber Chain dashes to target point 1000u");
    D2LinearWave *tc = find_wave_effect(&ext, D2_FX_SHREDDER_TIMBER_CHAIN);
    CHECK(tc != nullptr, "Shredder Timber Chain spawns D2LinearWave");
    if (tc) {
        CHECK(nearf(tc->x, 0.0f) && nearf(tc->y, 0.0f) &&
              nearf(tc->vx, 2800.0f) && nearf(tc->vy, 0.0f) &&
              nearf(tc->start_radius, 225.0f) &&
              nearf(tc->end_radius, 225.0f) &&
              nearf(tc->max_dist, 1000.0f) &&
              nearf(tc->dmg, 225.0f) &&
              tc->dmg_type == D2_DMG_PURE,
              "Shredder Timber Chain wave 2800 speed, 225u, 225 pure");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, tc->dmg,
                                              tc->dmg_type, tc->pierces_bkb);
        CHECK(nearf(dealt, 225.0f, 0.01f),
              "Shredder Timber Chain pure 225 ignores 25% MR");
    }
    init_duel(&env, &ext, 98, 600.0f, 25);
    ok = d2_hero_shredder_cast(&env, &ext, nullptr, 0, 1, 3000.0f, 0.0f, -1);
    CHECK(ok == 1 && nearf(env.heroes[0].x, 1200.0f, 0.01f),
          "Shredder Timber Chain clamps dash to 1200 range");
    CHECK(nearf(d2_hero_shredder_timber_chain_damage(1), 45.0f) &&
          nearf(d2_hero_shredder_timber_chain_damage(4), 225.0f) &&
          nearf(d2_hero_shredder_timber_chain_range(1), 750.0f) &&
          nearf(d2_hero_shredder_timber_chain_range(4), 1200.0f) &&
          nearf(d2_hero_shredder_timber_chain_speed(1), 2200.0f) &&
          nearf(d2_hero_shredder_timber_chain_speed(4), 2800.0f) &&
          nearf(d2_hero_shredder_timber_chain_radius(4), 225.0f) &&
          nearf(d2_hero_shredder_timber_chain_chain_radius(4), 90.0f),
          "Shredder Timber Chain rank helpers");

    /* E Reactive Armor rank4: +0.7 armor/+0.8 regen per stack, max 40 */
    init_duel(&env, &ext, 98, 300.0f, 25);
    ok = d2_hero_shredder_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Shredder E Reactive Armor cast succeeds");
    D2Modifier *ra = find_mod(&ext, 0, D2_MOD_SHREDDER_REACTIVE_ARMOR);
    CHECK(ra != nullptr && ra->stacks == 1 &&
          nearf(ra->delta_armor, 0.7f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).armor, 0.7f) &&
          nearf(ra->tick_interval, 1.0f) &&
          nearf(ra->dot_dmg, -0.8f),
          "Shredder Reactive Armor first stack +0.7 armor/-0.8 regen tick");
    int st = d2_hero_shredder_reactive_armor_add_stack(&env, &ext, 0, 3);
    CHECK(st == 4 && nearf(d2_hero_shredder_reactive_armor_stacks(&ext, 0), 4.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).armor, 2.8f, 0.01f),
          "Shredder Reactive Armor stacks to 4 -> +2.8 armor");
    float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[0], 1.0f, &pd, &md, &pur, &heal);
    CHECK(nearf(heal, 3.2f, 0.01f),
          "Shredder Reactive Armor 4 stacks heals 3.2 HP/s");
    CHECK(nearf(d2_hero_shredder_reactive_armor_per_stack(1), 0.4f) &&
          nearf(d2_hero_shredder_reactive_armor_per_stack(4), 0.7f) &&
          nearf(d2_hero_shredder_reactive_armor_hp_regen_per_stack(1), 0.5f) &&
          nearf(d2_hero_shredder_reactive_armor_hp_regen_per_stack(4), 0.8f) &&
          d2_hero_shredder_reactive_armor_limit(1) == 10 &&
          d2_hero_shredder_reactive_armor_limit(4) == 40 &&
          nearf(d2_hero_shredder_reactive_armor_stack_duration(1), 10.0f) &&
          nearf(d2_hero_shredder_reactive_armor_stack_duration(4), 16.0f) &&
          d2_hero_shredder_reactive_armor_stacks_per_hero_attack(4) == 4 &&
          nearf(d2_hero_shredder_reactive_armor_total_armor(4, 4), 2.8f, 0.01f) &&
          nearf(d2_hero_shredder_reactive_armor_total_hp_regen(4, 4), 3.2f, 0.01f) &&
          nearf(d2_hero_shredder_reactive_armor_total_armor(4, 99), 28.0f, 0.01f),
          "Shredder Reactive Armor rank helpers + cap");
    int capped = d2_hero_shredder_reactive_armor_add_stack(&env, &ext, 0, 100);
    CHECK(capped == 40, "Shredder Reactive Armor caps at 40 stacks");
    CHECK(nearf(env.heroes[0].max_hp, 2420.0f),
          "Shredder Reactive Armor does not alter hero HP");

    /* R Chakram rank3: 210 pure pass + 200u 45 pure/0.5s thinker + 5% slow */
    init_duel(&env, &ext, 98, 500.0f, 25);
    add_enemy(&env, 6, 900.0f, 0.0f);
    ok = d2_hero_shredder_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Shredder R Chakram cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 210.0f, 0.01f) &&
          nearf(env.heroes[6].hp, 5620.0f),
          "Shredder Chakram rank3 pass 210 pure within 200u only");
    D2Modifier *cs = find_mod(&ext, 5, D2_MOD_SHREDDER_CHAKRAM_SLOW);
    CHECK(cs != nullptr && nearf(cs->duration, 0.5f) &&
          nearf(cs->delta_ms_pct, -0.05f) &&
          nearf(env.heroes[5].slow_pct, 0.05f) &&
          nearf(env.heroes[5].slow_timer, 0.5f),
          "Shredder Chakram 5% slow for 0.5s");
    D2Thinker *ck = find_thinker_effect(&ext, D2_FX_SHREDDER_CHAKRAM);
    CHECK(ck != nullptr, "Shredder Chakram spawns D2Thinker");
    if (ck) {
        CHECK(nearf(ck->x, 500.0f) && nearf(ck->y, 0.0f) &&
              nearf(ck->radius, 200.0f) &&
              nearf(ck->duration, 8.0f) &&
              nearf(ck->interval, 0.5f) &&
              nearf(ck->dmg, 45.0f) &&
              ck->dmg_type == D2_DMG_PURE &&
              ck->apply_mod_id == D2_MOD_SHREDDER_CHAKRAM_SLOW &&
              nearf(ck->apply_mod_dur, 0.5f) &&
              nearf(ck->apply_ms_pct, -0.05f),
              "Shredder Chakram thinker 200u, 8s, 0.5s, 45 pure, slow");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, ck->dmg,
                                              ck->dmg_type, ck->pierces_bkb);
        CHECK(nearf(dealt, 45.0f, 0.01f),
              "Shredder Chakram tick 45 pure ignores 25% MR");
    }
    D2Modifier *dis = find_mod(&ext, 0, D2_MOD_SHREDDER_CHAKRAM_DISARM);
    CHECK(dis != nullptr && nearf(dis->duration, 8.0f) &&
          (dis->state_mask & D2_STATE_DISARMED) != 0u,
          "Shredder Chakram disarms caster for 8s");
    CHECK(nearf(d2_hero_shredder_chakram_dps(1), 50.0f) &&
          nearf(d2_hero_shredder_chakram_dps(3), 90.0f) &&
          nearf(d2_hero_shredder_chakram_interval(3), 0.5f) &&
          nearf(d2_hero_shredder_chakram_tick_damage(1), 25.0f) &&
          nearf(d2_hero_shredder_chakram_tick_damage(3), 45.0f) &&
          nearf(d2_hero_shredder_chakram_pass_damage(1), 70.0f) &&
          nearf(d2_hero_shredder_chakram_pass_damage(3), 210.0f) &&
          nearf(d2_hero_shredder_chakram_radius(3), 200.0f) &&
          nearf(d2_hero_shredder_chakram_slow_pct(3), 0.05f) &&
          nearf(d2_hero_shredder_chakram_duration(3), 8.0f),
          "Shredder Chakram rank helpers");
}

int main() {
    test_undying();
    test_disruptor();
    test_naga_siren();
    test_wisp();
    test_visage();
    test_shredder();
    std::printf("[test_wave3f_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
