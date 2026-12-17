#include "heroes/hero_pangolier.cuh"
#include "heroes/hero_grimstroke.cuh"
#include "heroes/hero_hoodwink.cuh"
#include "heroes/hero_snapfire.cuh"
#include "heroes/hero_mars.cuh"
#include "heroes/hero_ringmaster.cuh"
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

static int count_wave_effect(D2HeroExtState *ext, uint16_t effect_id) {
    int n = 0;
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i) {
        const D2LinearWave *w = &ext->waves[i];
        if (w->active && w->effect_id == effect_id) ++n;
    }
    return n;
}

/* ===================== Pangolier (120) ===================== */
static void test_pangolier() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Swashbuckle rank4: dash up to 800, 4 physical 100 waves, slow 0.6s. */
    init_duel(&env, &ext, 120, 500.0f, 25);
    int ok = d2_hero_pangolier_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Pangolier Q Swashbuckle cast succeeds");
    CHECK(nearf(env.heroes[0].x, 500.0f, 0.01f) &&
          nearf(env.heroes[0].y, 0.0f, 0.01f),
          "Pangolier Swashbuckle dashes to target point");
    D2Modifier *swm = find_mod(&ext, 0, D2_MOD_PANGOLIER_SWASHBUCKLE);
    CHECK(swm != nullptr && swm->stacks == 4 && nearf(swm->duration, 0.5f),
          "Pangolier Swashbuckle self marker 4 stacks");
    D2LinearWave *sw = find_wave_effect(&ext, D2_FX_PANGOLIER_SWASHBUCKLE);
    CHECK(sw != nullptr, "Pangolier Swashbuckle spawns D2LinearWave");
    CHECK(count_wave_effect(&ext, D2_FX_PANGOLIER_SWASHBUCKLE) == 4,
          "Pangolier Swashbuckle spawns 4-slash waves");
    if (sw) {
        CHECK(sw->dmg_type == D2_DMG_PHYSICAL && nearf(sw->dmg, 100.0f) &&
              nearf(sw->start_radius, 155.0f) && nearf(sw->end_radius, 155.0f) &&
              nearf(sw->max_dist, 800.0f) &&
              nearf(sw->vx, 2000.0f) && nearf(sw->vy, 0.0f) &&
              sw->apply_mod_id == D2_MOD_PANGOLIER_SWASHBUCKLE_SLOW &&
              nearf(sw->apply_mod_dur, 0.6f) &&
              nearf(sw->apply_ms_pct, -1.0f),
              "Pangolier Swashbuckle wave 100 physical 155u x800 at 2000, 100% slow 0.6s");
    }
    CHECK(nearf(d2_hero_pangolier_swashbuckle_damage(1), 25.0f) &&
          nearf(d2_hero_pangolier_swashbuckle_damage(4), 100.0f) &&
          nearf(d2_hero_pangolier_swashbuckle_dash_range(1), 575.0f) &&
          nearf(d2_hero_pangolier_swashbuckle_dash_range(4), 800.0f) &&
          d2_hero_pangolier_swashbuckle_strikes(4) == 4 &&
          nearf(d2_hero_pangolier_swashbuckle_slow_pct(4), 1.0f) &&
          nearf(d2_hero_pangolier_swashbuckle_slow_duration(4), 0.6f) &&
          nearf(d2_hero_pangolier_swashbuckle_dash_speed(4), 2000.0f),
          "Pangolier Swashbuckle rank helpers");

    init_duel(&env, &ext, 120, 500.0f, 25);
    ok = d2_hero_pangolier_cast(&env, &ext, nullptr, 0, 0, 5000.0f, 0.0f, -1);
    CHECK(ok == 1 && nearf(env.heroes[0].x, 800.0f, 0.01f),
          "Pangolier Swashbuckle clamps dash to 800");

    /* W Shield Crash rank4: leap 225, 500u AoE 240 physical, barrier 240/hit. */
    init_duel(&env, &ext, 120, 300.0f, 25);
    ok = d2_hero_pangolier_cast(&env, &ext, nullptr, 0, 1, 300.0f, 0.0f, 5);
    CHECK(ok == 1, "Pangolier W Shield Crash cast succeeds");
    CHECK(nearf(env.heroes[0].x, 225.0f, 0.01f) &&
          nearf(env.heroes[0].y, 0.0f, 0.01f),
          "Pangolier Shield Crash leaps 225u toward point");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 240.0f, 0.01f),
          "Pangolier Shield Crash rank4 240 physical AoE");
    D2Modifier *sh = find_mod(&ext, 0, D2_MOD_PANGOLIER_SHIELD_CRASH);
    CHECK(sh != nullptr && nearf(sh->duration, 6.0f) &&
          nearf(sh->dot_dmg, -240.0f),
          "Pangolier Shield Crash barrier 240 per hero hit for 6s");
    add_enemy(&env, 6, 200.0f, 0.0f);
    init_duel(&env, &ext, 120, 300.0f, 25);
    add_enemy(&env, 6, 250.0f, 0.0f);
    d2_hero_pangolier_cast(&env, &ext, nullptr, 0, 1, 300.0f, 0.0f, 5);
    sh = find_mod(&ext, 0, D2_MOD_PANGOLIER_SHIELD_CRASH);
    CHECK(sh != nullptr && nearf(sh->dot_dmg, -480.0f),
          "Pangolier Shield Crash barrier stacks 240 per enemy hero hit (480 for 2)");
    CHECK(nearf(d2_hero_pangolier_shield_crash_damage(1), 60.0f) &&
          nearf(d2_hero_pangolier_shield_crash_damage(4), 240.0f) &&
          nearf(d2_hero_pangolier_shield_crash_hero_shield(4), 240.0f) &&
          nearf(d2_hero_pangolier_shield_crash_radius(4), 500.0f) &&
          nearf(d2_hero_pangolier_shield_crash_duration(4), 6.0f) &&
          nearf(d2_hero_pangolier_shield_crash_jump_horizontal_distance(4), 225.0f) &&
          nearf(d2_hero_pangolier_shield_crash_jump_duration(4), 0.4f),
          "Pangolier Shield Crash rank helpers");

    init_duel(&env, &ext, 120, 1000.0f, 25);
    d2_hero_pangolier_cast(&env, &ext, nullptr, 0, 1, 300.0f, 0.0f, 5);
    CHECK(find_mod(&ext, 0, D2_MOD_PANGOLIER_SHIELD_CRASH) == nullptr &&
          nearf(env.heroes[5].hp, 5620.0f),
          "Pangolier Shield Crash no barrier/damage without hero hit");

    /* E Lucky Shot rank4: 17% PRD, -8 armor / -140 AS for 5s. */
    init_duel(&env, &ext, 120, 200.0f, 25);
    ok = d2_hero_pangolier_cast(&env, &ext, nullptr, 0, 2, 200.0f, 0.0f, 5);
    CHECK(ok == 1, "Pangolier E Lucky Shot passive cast succeeds");
    D2Modifier *lp = find_mod(&ext, 0, D2_MOD_PANGOLIER_LUCKY_SHOT);
    CHECK(lp != nullptr && nearf(lp->duration, -1.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).armor, 0.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).as, 0.0f),
          "Pangolier Lucky Shot passive marker does not alter caster");
    ext.prd_streak[0][2] = 100;
    int proc = d2_hero_pangolier_lucky_shot_proc(&env, &ext, 0, 5, 4);
    CHECK(proc == 1 && ext.prd_streak[0][2] == 0,
          "Pangolier Lucky Shot PRD proc with forced streak resets streak");
    D2Modifier *ld = find_mod(&ext, 5, D2_MOD_PANGOLIER_LUCKY_SHOT);
    CHECK(ld != nullptr && nearf(ld->duration, 5.0f) &&
          nearf(ld->delta_armor, -8.0f) && nearf(ld->delta_as, -140.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[5]).armor, -8.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[5]).as, -140.0f) &&
          (ld->flags & D2_MOD_FLAG_DEBUFF) != 0u,
          "Pangolier Lucky Shot rank4 -8 armor / -140 AS for 5s");
    CHECK(nearf(d2_hero_pangolier_lucky_shot_chance(), 0.17f) &&
          nearf(d2_hero_pangolier_lucky_shot_duration(1), 3.5f) &&
          nearf(d2_hero_pangolier_lucky_shot_duration(4), 5.0f) &&
          nearf(d2_hero_pangolier_lucky_shot_armor_shred(1), 2.0f) &&
          nearf(d2_hero_pangolier_lucky_shot_armor_shred(4), 8.0f) &&
          nearf(d2_hero_pangolier_lucky_shot_attack_slow(1), 35.0f) &&
          nearf(d2_hero_pangolier_lucky_shot_attack_slow(4), 140.0f),
          "Pangolier Lucky Shot rank helpers");

    init_duel(&env, &ext, 120, 300.0f, 25);
    ext.prd_streak[0][2] = 100;
    d2_hero_pangolier_cast(&env, &ext, nullptr, 0, 2, 300.0f, 0.0f, 5);
    CHECK(find_mod(&ext, 5, D2_MOD_PANGOLIER_LUCKY_SHOT) != nullptr,
          "Pangolier Lucky Shot cast slot2 procs on valid target");

    /* R Rolling Thunder rank3: bkb 12s, 420 (300 + 80%*150) physical thinker. */
    init_duel(&env, &ext, 120, 200.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_pangolier_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Pangolier R Rolling Thunder cast succeeds");
    D2Modifier *gr = find_mod(&ext, 0, D2_MOD_PANGOLIER_GIROSHELL);
    CHECK(gr != nullptr && nearf(gr->duration, 12.0f) &&
          nearf(gr->delta_mr, 0.80f) &&
          nearf(gr->delta_ms_pct, 0.833333f, 0.01f) &&
          (gr->state_mask & D2_STATE_BKB) != 0u &&
          (gr->state_mask & D2_STATE_DISARMED) != 0u &&
          nearf(env.heroes[0].bkb_timer, 12.0f),
          "Pangolier Rolling Thunder 12s BKB immunity + haste + disarm");
    D2Modifier enemy_debuff{};
    enemy_debuff.mod_id = 9999u;
    enemy_debuff.caster_slot = 5;
    enemy_debuff.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    enemy_debuff.duration = 2.0f;
    enemy_debuff.state_mask = D2_STATE_STUNNED;
    CHECK(d2_hc_apply_mod(&env, &ext, 0, &enemy_debuff) == 0,
          "Pangolier Rolling Thunder debuff immunity rejects enemy debuff");
    D2Thinker *gt = find_thinker_effect(&ext, D2_FX_PANGOLIER_GIROSHELL);
    CHECK(gt != nullptr, "Pangolier Rolling Thunder spawns D2Thinker");
    if (gt) {
        CHECK(nearf(gt->x, 0.0f) && nearf(gt->y, 0.0f) &&
              nearf(gt->radius, 400.0f) &&
              nearf(gt->duration, 12.0f) &&
              nearf(gt->interval, 1.2f) &&
              nearf(gt->dmg, 420.0f) &&
              gt->dmg_type == D2_DMG_PHYSICAL &&
              gt->apply_mod_id == D2_MOD_PANGOLIER_GIROSHELL_STUN &&
              nearf(gt->apply_mod_dur, 1.2f) &&
              (gt->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Pangolier Rolling Thunder 400u, 12s, 1.2s, 420 physical + stun");
    }
    CHECK(nearf(d2_hero_pangolier_gyroshell_base_damage(3), 300.0f) &&
          nearf(d2_hero_pangolier_gyroshell_damage_pct(3), 0.80f) &&
          nearf(d2_hero_pangolier_gyroshell_damage(3, 181.0f), 444.8f) &&
          nearf(d2_hero_pangolier_gyroshell_duration(3), 12.0f) &&
          nearf(d2_hero_pangolier_gyroshell_forward_speed(3), 550.0f) &&
          nearf(d2_hero_pangolier_gyroshell_magic_resist_pct(3), 0.80f),
          "Pangolier Rolling Thunder rank helpers");
}

/* ===================== Grimstroke (121) ===================== */
static void test_grimstroke() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Stroke of Fate rank4: 280 magical wave 1400 range, 80% slow 1.75s. */
    init_duel(&env, &ext, 121, 500.0f, 25);
    int ok = d2_hero_grimstroke_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Grimstroke Q Stroke of Fate cast succeeds");
    D2LinearWave *sf = find_wave_effect(&ext, D2_FX_GRIMSTROKE_STROKE_OF_FATE);
    CHECK(sf != nullptr, "Grimstroke Stroke of Fate spawns D2LinearWave");
    if (sf) {
        CHECK(sf->dmg_type == D2_DMG_MAGICAL && nearf(sf->dmg, 280.0f) &&
              nearf(sf->vx, 2000.0f) && nearf(sf->vy, 0.0f) &&
              nearf(sf->start_radius, 120.0f) &&
              nearf(sf->end_radius, 160.0f) &&
              nearf(sf->max_dist, 1400.0f) &&
              sf->apply_mod_id == D2_MOD_GRIMSTROKE_STROKE_OF_FATE_SLOW &&
              nearf(sf->apply_mod_dur, 1.75f) &&
              nearf(sf->apply_ms_pct, -0.80f),
              "Grimstroke Stroke of Fate 280 magic 2000u/s 120->160u 1400, -80% 1.75s");
    }
    CHECK(nearf(d2_hero_grimstroke_stroke_of_fate_damage(1), 100.0f) &&
          nearf(d2_hero_grimstroke_stroke_of_fate_damage(4), 280.0f) &&
          nearf(d2_hero_grimstroke_stroke_of_fate_bonus_per_hero(4), 80.0f) &&
          nearf(d2_hero_grimstroke_stroke_of_fate_bonus_per_creep(4), 40.0f) &&
          nearf(d2_hero_grimstroke_stroke_of_fate_damage_with_targets(4, 1, 0), 280.0f) &&
          nearf(d2_hero_grimstroke_stroke_of_fate_damage_with_targets(4, 2, 0), 360.0f) &&
          nearf(d2_hero_grimstroke_stroke_of_fate_slow_pct(1), 0.50f) &&
          nearf(d2_hero_grimstroke_stroke_of_fate_slow_pct(4), 0.80f) &&
          nearf(d2_hero_grimstroke_stroke_of_fate_slow_duration(4), 1.75f),
          "Grimstroke Stroke of Fate rank helpers");

    /* W Phantom's Embrace rank4: 5s silence + 40 DPS DoT + 360 rend burst. */
    init_duel(&env, &ext, 121, 500.0f, 25);
    ok = d2_hero_grimstroke_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Grimstroke W Phantom's Embrace cast succeeds");
    D2Modifier *pe = find_mod(&ext, 5, D2_MOD_GRIMSTROKE_PHANTOM_EMBRACE);
    CHECK(pe != nullptr && nearf(pe->duration, 5.0f) &&
          nearf(pe->tick_interval, 0.5f) &&
          nearf(pe->dot_dmg, 20.0f) &&
          pe->dot_dmg_type == D2_DMG_MAGICAL &&
          (pe->state_mask & D2_STATE_SILENCED) != 0u &&
          (pe->flags & D2_MOD_FLAG_DEBUFF) != 0u &&
          nearf(env.heroes[5].silence_timer, 5.0f),
          "Grimstroke Phantom's Embrace silence + 20 magic/0.5s for 5s");
    D2Thinker *rend = find_thinker_effect(&ext, D2_FX_GRIMSTROKE_PHANTOM_EMBRACE_REND);
    CHECK(rend != nullptr, "Grimstroke Phantom's Embrace spawns rend burst thinker");
    if (rend) {
        CHECK(nearf(rend->x, 500.0f) && nearf(rend->y, 0.0f) &&
              nearf(rend->delay, 5.0f) && nearf(rend->duration, 0.0f) &&
              nearf(rend->dmg, 360.0f) && rend->dmg_type == D2_DMG_MAGICAL &&
              nearf(rend->radius, 200.0f),
              "Grimstroke Phantom's Embrace final rend 360 magical after 5s");
    }
    /* Periodic DoT tick: 20 raw magic -> 15 df on 25% MR. */
    float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 0.5f, &pd, &md, &pur, &heal);
    CHECK(nearf(md, 20.0f) &&
          nearf(d2_hc_deal_hero_damage(&env, &ext, 0, 5, md, D2_DMG_MAGICAL, 0),
                15.0f),
          "Grimstroke Phantom's Embrace tick 20 magic -> 15 df");
    CHECK(nearf(d2_hero_grimstroke_phantom_embrace_dps(1), 10.0f) &&
          nearf(d2_hero_grimstroke_phantom_embrace_dps(4), 40.0f) &&
          nearf(d2_hero_grimstroke_phantom_embrace_tick_damage(4), 20.0f) &&
          nearf(d2_hero_grimstroke_phantom_embrace_pop_damage(1), 120.0f) &&
          nearf(d2_hero_grimstroke_phantom_embrace_pop_damage(4), 360.0f) &&
          nearf(d2_hero_grimstroke_phantom_embrace_latch_duration(4), 5.0f) &&
          nearf(d2_hero_grimstroke_phantom_embrace_cast_range(4), 900.0f) &&
          nearf(d2_hero_grimstroke_phantom_embrace_speed(4), 1150.0f) &&
          d2_hero_grimstroke_phantom_embrace_destroy_attacks(4) == 3,
          "Grimstroke Phantom's Embrace rank helpers");
    init_duel(&env, &ext, 121, 1000.0f, 25);
    CHECK(d2_hero_grimstroke_cast(&env, &ext, nullptr, 0, 1, 1000.0f, 0.0f, 5) == 0,
          "Grimstroke Phantom's Embrace rejects target outside 900 range");

    /* E Ink Swell rank4: ally +20% MS 3s, 15 magic/0.2s AoE, 3s stun/nuke. */
    init_duel(&env, &ext, 121, 500.0f, 25);
    add_ally(&env, 1, 300.0f, 200.0f);
    ok = d2_hero_grimstroke_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, 1);
    CHECK(ok == 1, "Grimstroke E Ink Swell cast succeeds");
    D2Modifier *isw = find_mod(&ext, 1, D2_MOD_GRIMSTROKE_INK_SWELL);
    CHECK(isw != nullptr && nearf(isw->duration, 3.0f) &&
          nearf(isw->delta_ms_pct, 0.20f) &&
          nearf(d2_mod_aggregate(&ext.mods[1]).ms_pct, 0.20f),
          "Grimstroke Ink Swell ally +20% MS for 3s");
    D2Thinker *dot = find_thinker_effect(&ext, D2_FX_GRIMSTROKE_INK_SWELL_DOT);
    CHECK(dot != nullptr, "Grimstroke Ink Swell spawns periodic DoT thinker");
    if (dot) {
        CHECK(nearf(dot->x, 300.0f) && nearf(dot->y, 200.0f) &&
              nearf(dot->radius, 375.0f) &&
              nearf(dot->duration, 3.0f) &&
              nearf(dot->interval, 0.2f) &&
              nearf(dot->dmg, 15.0f) &&
              dot->dmg_type == D2_DMG_MAGICAL,
              "Grimstroke Ink Swell 375u, 3s, 0.2s, 15 magic ticks");
    }
    D2Thinker *burst = find_thinker_effect(&ext, D2_FX_GRIMSTROKE_INK_SWELL_BURST);
    CHECK(burst != nullptr, "Grimstroke Ink Swell spawns delayed burst thinker");
    if (burst) {
        CHECK(nearf(burst->x, 300.0f) && nearf(burst->y, 200.0f) &&
              nearf(burst->radius, 375.0f) &&
              nearf(burst->delay, 3.0f) &&
              nearf(burst->dmg, 360.0f) &&
              burst->dmg_type == D2_DMG_MAGICAL &&
              burst->apply_mod_id == D2_MOD_GRIMSTROKE_INK_SWELL_STUN &&
              nearf(burst->apply_mod_dur, 2.8f) &&
              (burst->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Grimstroke Ink Swell delayed 360 magic + 2.8s stun in 375u");
    }
    CHECK(nearf(d2_hero_grimstroke_ink_swell_ms_pct(4), 0.20f) &&
          nearf(d2_hero_grimstroke_ink_swell_duration(4), 3.0f) &&
          nearf(d2_hero_grimstroke_ink_swell_cast_range(1), 650.0f) &&
          nearf(d2_hero_grimstroke_ink_swell_cast_range(4), 800.0f) &&
          nearf(d2_hero_grimstroke_ink_swell_radius(4), 375.0f) &&
          nearf(d2_hero_grimstroke_ink_swell_damage_per_tick(1), 6.0f) &&
          nearf(d2_hero_grimstroke_ink_swell_damage_per_tick(4), 15.0f) &&
          nearf(d2_hero_grimstroke_ink_swell_max_damage(1), 120.0f) &&
          nearf(d2_hero_grimstroke_ink_swell_max_damage(4), 360.0f) &&
          nearf(d2_hero_grimstroke_ink_swell_max_stun(1), 1.6f) &&
          nearf(d2_hero_grimstroke_ink_swell_max_stun(4), 2.8f),
          "Grimstroke Ink Swell rank helpers");

    /* R Soulbind rank3: BKB-piercing root/leash + slow, links 2 enemies 8s. */
    init_duel(&env, &ext, 121, 500.0f, 25);
    add_enemy(&env, 6, 800.0f, 0.0f);
    add_enemy(&env, 7, 2000.0f, 0.0f);
    ok = d2_hero_grimstroke_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Grimstroke R Soulbind cast succeeds");
    D2Modifier *sb = find_mod(&ext, 5, D2_MOD_GRIMSTROKE_SOULBIND);
    D2Modifier *sb2 = find_mod(&ext, 6, D2_MOD_GRIMSTROKE_SOULBIND);
    D2Modifier *sb3 = find_mod(&ext, 7, D2_MOD_GRIMSTROKE_SOULBIND);
    CHECK(sb != nullptr && nearf(sb->duration, 8.0f) &&
          (sb->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
          (sb->state_mask & D2_STATE_ROOTED) != 0u &&
          nearf(sb->delta_ms_pct, -0.50f) &&
          nearf(env.heroes[5].slow_timer, 8.0f),
          "Grimstroke Soulbind rank3 BKB-piercing leash/slow 8s");
    CHECK(sb2 != nullptr && nearf(sb2->duration, 8.0f) &&
          sb3 == nullptr,
          "Grimstroke Soulbind links up to 2 enemies within 600u latch radius");
    init_duel(&env, &ext, 121, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_grimstroke_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(find_mod(&ext, 5, D2_MOD_GRIMSTROKE_SOULBIND) != nullptr &&
          (env.heroes[5].bkb_timer > 0.0f),
          "Grimstroke Soulbind leash applies through BKB");
    CHECK(nearf(d2_hero_grimstroke_soulbind_duration(1), 6.0f) &&
          nearf(d2_hero_grimstroke_soulbind_duration(3), 8.0f) &&
          nearf(d2_hero_grimstroke_soulbind_cast_range(1), 700.0f) &&
          nearf(d2_hero_grimstroke_soulbind_cast_range(3), 900.0f) &&
          nearf(d2_hero_grimstroke_soulbind_latch_radius(3), 600.0f) &&
          nearf(d2_hero_grimstroke_soulbind_slow_pct(3), 0.50f) &&
          d2_hero_grimstroke_soulbind_max_targets(3) == 2,
          "Grimstroke Soulbind rank helpers");
    init_duel(&env, &ext, 121, 1000.0f, 25);
    CHECK(d2_hero_grimstroke_cast(&env, &ext, nullptr, 0, 3, 1000.0f, 0.0f, 5) == 0,
          "Grimstroke Soulbind rejects target outside 900 range");
}

/* ===================== Hoodwink (123) ===================== */
static void test_hoodwink() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Acorn Shot rank4: 180 + 80% attack physical, bounces 5, slow 0.3s. */
    init_duel(&env, &ext, 123, 500.0f, 25);
    add_enemy(&env, 6, 1200.0f, 0.0f);
    int ok = d2_hero_hoodwink_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Hoodwink Q Acorn Shot cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 300.0f, 0.01f) &&
          nearf(env.heroes[6].hp, 5620.0f),
          "Hoodwink Acorn Shot primary 180 + 80%*150 = 300 physical within range");
    /* Enemy6 at 450u from primary is within 525 bounce range. */
    init_duel(&env, &ext, 123, 500.0f, 25);
    add_enemy(&env, 6, 900.0f, 0.0f);
    d2_hero_hoodwink_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(nearf(5620.0f - env.heroes[5].hp, 300.0f, 0.01f) &&
          nearf(5620.0f - env.heroes[6].hp, 300.0f, 0.01f),
          "Hoodwink Acorn Shot bounces to second enemy within 525u");
    D2Modifier *as = find_mod(&ext, 5, D2_MOD_HOODWINK_ACORN_SHOT_SLOW);
    CHECK(as != nullptr && nearf(as->duration, 0.3f) &&
          nearf(as->delta_ms_pct, -1.0f) &&
          nearf(env.heroes[5].slow_timer, 0.3f) &&
          nearf(env.heroes[5].slow_pct, 1.0f),
          "Hoodwink Acorn Shot 100% slow for 0.3s");
    CHECK(nearf(d2_hero_hoodwink_acorn_shot_bonus_damage(1), 45.0f) &&
          nearf(d2_hero_hoodwink_acorn_shot_bonus_damage(4), 180.0f) &&
          nearf(d2_hero_hoodwink_acorn_shot_base_damage_pct(4), 0.80f) &&
          nearf(d2_hero_hoodwink_acorn_shot_damage(4, 150.0f), 300.0f) &&
          d2_hero_hoodwink_acorn_shot_bounces(1) == 2 &&
          d2_hero_hoodwink_acorn_shot_bounces(4) == 5 &&
          nearf(d2_hero_hoodwink_acorn_shot_bounce_range(4), 525.0f) &&
          nearf(d2_hero_hoodwink_acorn_shot_cast_range(1), 675.0f) &&
          nearf(d2_hero_hoodwink_acorn_shot_cast_range(4), 750.0f) &&
          nearf(d2_hero_hoodwink_acorn_shot_slow_duration(4), 0.3f),
          "Hoodwink Acorn Shot rank helpers");

    /* W Bushwhack rank4: 275u, 360 magical, 2.0s stun projectile thinker. */
    init_duel(&env, &ext, 123, 500.0f, 25);
    ok = d2_hero_hoodwink_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Hoodwink W Bushwhack cast succeeds");
    D2Thinker *bw = find_thinker_effect(&ext, D2_FX_HOODWINK_BUSHWHACK);
    CHECK(bw != nullptr, "Hoodwink Bushwhack spawns D2Thinker");
    if (bw) {
        CHECK(nearf(bw->x, 500.0f) && nearf(bw->y, 0.0f) &&
              nearf(bw->radius, 275.0f) &&
              nearf(bw->delay, 500.0f / 1200.0f, 1e-4f) &&
              nearf(bw->duration, 0.0f) &&
              nearf(bw->interval, 0.0f) &&
              nearf(bw->dmg, 360.0f) &&
              bw->dmg_type == D2_DMG_MAGICAL &&
              bw->apply_mod_id == D2_MOD_HOODWINK_BUSHWHACK &&
              nearf(bw->apply_mod_dur, 2.0f) &&
              (bw->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Hoodwink Bushwhack 275u, 360 magic, 2.0s stun, 500/1200s delay");
    }
    CHECK(nearf(d2_hero_hoodwink_bushwhack_damage(1), 90.0f) &&
          nearf(d2_hero_hoodwink_bushwhack_damage(4), 360.0f) &&
          nearf(d2_hero_hoodwink_bushwhack_radius(4), 275.0f) &&
          nearf(d2_hero_hoodwink_bushwhack_stun_duration(1), 1.4f) &&
          nearf(d2_hero_hoodwink_bushwhack_stun_duration(4), 2.0f) &&
          nearf(d2_hero_hoodwink_bushwhack_cast_range(4), 1000.0f) &&
          nearf(d2_hero_hoodwink_bushwhack_projectile_speed(4), 1200.0f),
          "Hoodwink Bushwhack rank helpers");

    /* E Scurry rank4: +32% MS, 100% evasion, +275 attack range, 5s. */
    init_duel(&env, &ext, 123, 300.0f, 25);
    ok = d2_hero_hoodwink_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Hoodwink E Scurry cast succeeds");
    D2Modifier *sc = find_mod(&ext, 0, D2_MOD_HOODWINK_SCURRY);
    CHECK(sc != nullptr && nearf(sc->duration, 5.0f) &&
          nearf(sc->delta_ms_pct, 0.32f) &&
          nearf(sc->delta_evasion, 1.0f) &&
          (sc->state_mask & D2_STATE_PHASED) != 0u &&
          nearf(d2_mod_aggregate(&ext.mods[0]).ms_pct, 0.32f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).evasion, 1.0f),
          "Hoodwink Scurry rank4 +32% MS / 100% evasion / phased for 5s");
    CHECK(nearf(env.heroes[0].attack_range, 425.0f, 0.01f),
          "Hoodwink Scurry grants +275 attack range (150 -> 425)");
    CHECK(nearf(d2_hero_hoodwink_scurry_ms_pct(1), 0.20f) &&
          nearf(d2_hero_hoodwink_scurry_ms_pct(4), 0.32f) &&
          nearf(d2_hero_hoodwink_scurry_duration(1), 3.5f) &&
          nearf(d2_hero_hoodwink_scurry_duration(4), 5.0f) &&
          nearf(d2_hero_hoodwink_scurry_evasion(4), 1.0f) &&
          nearf(d2_hero_hoodwink_scurry_attack_range_bonus(4), 275.0f) &&
          d2_hero_hoodwink_scurry_charges(4) == 2,
          "Hoodwink Scurry rank helpers");

    /* R Sharpshooter rank3: 1200 magical wave 3000u, BREAK + 50% slow 5s, recoil. */
    init_duel(&env, &ext, 123, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_hoodwink_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Hoodwink R Sharpshooter cast succeeds");
    D2LinearWave *ss = find_wave_effect(&ext, D2_FX_HOODWINK_SHARPSHOOTER);
    CHECK(ss != nullptr, "Hoodwink Sharpshooter spawns D2LinearWave");
    if (ss) {
        CHECK(ss->dmg_type == D2_DMG_MAGICAL && nearf(ss->dmg, 1200.0f) &&
              nearf(ss->x, 0.0f) && nearf(ss->y, 0.0f) &&
              nearf(ss->vx, 2200.0f) && nearf(ss->vy, 0.0f) &&
              nearf(ss->start_radius, 125.0f) &&
              nearf(ss->end_radius, 125.0f) &&
              nearf(ss->max_dist, 3000.0f) &&
              ss->apply_mod_id == D2_MOD_HOODWINK_SHARPSHOOTER &&
              nearf(ss->apply_mod_dur, 5.0f) &&
              (ss->apply_state_mask & D2_STATE_BROKEN) != 0u &&
              nearf(ss->apply_ms_pct, -0.50f),
              "Hoodwink Sharpshooter 1200 magical 3000u, BREAK + 50% slow 5s");
    }
    CHECK(nearf(env.heroes[0].x, -350.0f, 0.01f),
          "Hoodwink Sharpshooter recoils caster 350u");
    CHECK(nearf(d2_hero_hoodwink_sharpshooter_damage(1), 550.0f) &&
          nearf(d2_hero_hoodwink_sharpshooter_damage(3), 1200.0f) &&
          nearf(d2_hero_hoodwink_sharpshooter_range(3), 3000.0f) &&
          nearf(d2_hero_hoodwink_sharpshooter_arrow_speed(3), 2200.0f) &&
          nearf(d2_hero_hoodwink_sharpshooter_arrow_width(3), 125.0f) &&
          nearf(d2_hero_hoodwink_sharpshooter_slow_pct(1), 0.30f) &&
          nearf(d2_hero_hoodwink_sharpshooter_slow_pct(3), 0.50f) &&
          nearf(d2_hero_hoodwink_sharpshooter_slow_duration(3), 5.0f) &&
          nearf(d2_hero_hoodwink_sharpshooter_recoil_distance(3), 350.0f),
          "Hoodwink Sharpshooter rank helpers");
}

/* ===================== Snapfire (128) ===================== */
static void test_snapfire() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Scatterblast rank4 at 500: 280 magic wave, 1s slow, no point-blank. */
    init_duel(&env, &ext, 128, 500.0f, 25);
    int ok = d2_hero_snapfire_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Snapfire Q Scatterblast cast succeeds");
    D2LinearWave *sb = find_wave_effect(&ext, D2_FX_SNAPFIRE_SCATTERBLAST);
    CHECK(sb != nullptr, "Snapfire Scatterblast spawns D2LinearWave");
    if (sb) {
        CHECK(sb->dmg_type == D2_DMG_MAGICAL && nearf(sb->dmg, 280.0f) &&
              nearf(sb->vx, 3000.0f) && nearf(sb->vy, 0.0f) &&
              nearf(sb->start_radius, 125.0f) &&
              nearf(sb->end_radius, 200.0f) &&
              nearf(sb->max_dist, 800.0f) &&
              sb->apply_mod_id == D2_MOD_SNAPFIRE_SCATTERBLAST_SLOW &&
              nearf(sb->apply_mod_dur, 1.0f) &&
              nearf(sb->apply_ms_pct, -1.0f),
              "Snapfire Scatterblast 280 magic 3000u/s 125->200u, -100% 1s");
    }
    D2Modifier *sbm = find_mod(&ext, 5, D2_MOD_SNAPFIRE_SCATTERBLAST_SLOW);
    CHECK(sbm != nullptr && nearf(sbm->duration, 1.0f) &&
          nearf(sbm->delta_ms_pct, -1.0f) && nearf(sbm->delta_as, -100.0f) &&
          nearf(env.heroes[5].slow_pct, 1.0f) &&
          nearf(env.heroes[5].slow_timer, 1.0f),
          "Snapfire Scatterblast long-range slow 100% MS/AS for 1s");
    CHECK(nearf(d2_hero_snapfire_scatterblast_damage(1), 100.0f) &&
          nearf(d2_hero_snapfire_scatterblast_damage(4), 280.0f) &&
          nearf(d2_hero_snapfire_scatterblast_cast_range(4), 800.0f) &&
          nearf(d2_hero_snapfire_scatterblast_speed(4), 3000.0f) &&
          nearf(d2_hero_snapfire_scatterblast_blast_width_initial(4), 250.0f) &&
          nearf(d2_hero_snapfire_scatterblast_blast_width_end(4), 400.0f) &&
          nearf(d2_hero_snapfire_scatterblast_slow_pct(4), 1.0f) &&
          nearf(d2_hero_snapfire_scatterblast_attack_slow_pct(4), 1.0f) &&
          nearf(d2_hero_snapfire_scatterblast_duration(4), 1.0f) &&
          nearf(d2_hero_snapfire_scatterblast_point_blank_range(4), 450.0f) &&
          nearf(d2_hero_snapfire_scatterblast_point_blank_dmg_bonus_pct(4), 0.25f) &&
          nearf(d2_hero_snapfire_scatterblast_point_blank_debuff_duration_pct(4), 0.50f) &&
          nearf(d2_hero_snapfire_scatterblast_damage_at_distance(4, 300.0f), 350.0f) &&
          nearf(d2_hero_snapfire_scatterblast_slow_duration_at_distance(4, 300.0f), 1.5f),
          "Snapfire Scatterblast rank + point-blank 25% dmg / 1.5x duration");

    /* Point-blank cast (300u): 350 magic and 1.5s slow. */
    init_duel(&env, &ext, 128, 300.0f, 25);
    d2_hero_snapfire_cast(&env, &ext, nullptr, 0, 0, 300.0f, 0.0f, 5);
    sb = find_wave_effect(&ext, D2_FX_SNAPFIRE_SCATTERBLAST);
    CHECK(sb != nullptr && nearf(sb->dmg, 350.0f) &&
          nearf(sb->apply_mod_dur, 1.5f),
          "Snapfire Scatterblast point-blank 350 magic / 1.5s slow");
    sbm = find_mod(&ext, 5, D2_MOD_SNAPFIRE_SCATTERBLAST_SLOW);
    CHECK(sbm != nullptr && nearf(sbm->duration, 1.5f),
          "Snapfire Scatterblast point-blank slow duration 1.5s");

    /* W Firesnap Cookie rank4: ally hop 425, 300u 270 magic + 2.2s stun. */
    init_duel(&env, &ext, 128, 500.0f, 25);
    add_ally(&env, 1, 300.0f, 200.0f);
    ok = d2_hero_snapfire_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 1);
    CHECK(ok == 1, "Snapfire W Firesnap Cookie cast succeeds");
    float moved = sqrtf(env.heroes[1].x * env.heroes[1].x +
                        env.heroes[1].y * env.heroes[1].y);
    float hop_dx = env.heroes[1].x - 300.0f;
    float hop_dy = env.heroes[1].y - 200.0f;
    CHECK(nearf(sqrtf(hop_dx * hop_dx + hop_dy * hop_dy), 425.0f, 0.1f) &&
          nearf(moved, 64.03f, 0.5f),
          "Snapfire Firesnap Cookie hops ally 425u toward caster default");
    CHECK(nearf(env.heroes[5].hp, 5620.0f),
          "Snapfire Firesnap Cookie no enemy in 300u of landing (500 away)");
    init_duel(&env, &ext, 128, 0.0f, 25);
    add_ally(&env, 1, 300.0f, 200.0f);
    env.heroes[5].x = 0.0f; env.heroes[5].y = 0.0f;
    d2_hero_snapfire_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 1);
    CHECK(nearf(5620.0f - env.heroes[5].hp, 202.5f, 0.01f),
          "Snapfire Firesnap Cookie rank4 270 magic -> 202.5 df on 25% MR");
    D2Modifier *fc = find_mod(&ext, 5, D2_MOD_SNAPFIRE_FIRESNAP_COOKIE_STUN);
    CHECK(fc != nullptr && nearf(fc->duration, 2.2f) &&
          (fc->state_mask & D2_STATE_STUNNED) != 0u &&
          nearf(env.heroes[5].stun_timer, 2.2f),
          "Snapfire Firesnap Cookie AoE stun 2.2s");
    CHECK(nearf(d2_hero_snapfire_firesnap_cookie_damage(1), 60.0f) &&
          nearf(d2_hero_snapfire_firesnap_cookie_damage(4), 270.0f) &&
          nearf(d2_hero_snapfire_firesnap_cookie_stun_duration(1), 1.0f) &&
          nearf(d2_hero_snapfire_firesnap_cookie_stun_duration(4), 2.2f) &&
          nearf(d2_hero_snapfire_firesnap_cookie_radius(4), 300.0f) &&
          nearf(d2_hero_snapfire_firesnap_cookie_cast_range(4), 650.0f) &&
          nearf(d2_hero_snapfire_firesnap_cookie_jump_distance(4), 425.0f) &&
          nearf(d2_hero_snapfire_firesnap_cookie_jump_duration(4), 0.484f),
          "Snapfire Firesnap Cookie rank helpers");

    /* E Lil' Shredder rank4: +300 AS / +400 range 6s, 5 attacks, 65+35% dmg, -0.5 armor. */
    init_duel(&env, &ext, 128, 300.0f, 25);
    ok = d2_hero_snapfire_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Snapfire E Lil' Shredder cast succeeds");
    D2Modifier *ls = find_mod(&ext, 0, D2_MOD_SNAPFIRE_LIL_SHREDDER);
    CHECK(ls != nullptr && nearf(ls->duration, 6.0f) &&
          nearf(ls->delta_as, 300.0f) &&
          ls->stacks == 1 && ls->max_stacks == 5 &&
          nearf(d2_mod_aggregate(&ext.mods[0]).as, 300.0f),
          "Snapfire Lil' Shredder +300 AS 5 attacks for 6s");
    CHECK(nearf(env.heroes[0].attack_range, 550.0f, 0.01f),
          "Snapfire Lil' Shredder rank4 +400 attack range (150 -> 550)");
    int hit = d2_hero_snapfire_lil_shredder_hit(&env, &ext, 0, 5, 4);
    CHECK(hit == 1 && nearf(5620.0f - env.heroes[5].hp, 117.5f, 0.01f),
          "Snapfire Lil' Shredder attack 65 + 35%*150 = 117.5 physical");
    D2Modifier *ar = find_mod(&ext, 5, D2_MOD_SNAPFIRE_LIL_SHREDDER_ARMOR);
    CHECK(ar != nullptr && nearf(ar->duration, 5.0f) &&
          nearf(ar->delta_armor, -0.5f) &&
          nearf(d2_mod_aggregate(&ext.mods[5]).armor, -0.5f),
          "Snapfire Lil' Shredder hit applies -0.5 armor for 5s");
    d2_hero_snapfire_lil_shredder_hit(&env, &ext, 0, 5, 4);
    ar = find_mod(&ext, 5, D2_MOD_SNAPFIRE_LIL_SHREDDER_ARMOR);
    CHECK(ar != nullptr && ar->stacks == 2 &&
          nearf(d2_mod_aggregate(&ext.mods[5]).armor, -1.0f),
          "Snapfire Lil' Shredder second hit stacks armor shred to -1.0");
    CHECK(nearf(d2_hero_snapfire_lil_shredder_damage(1), 20.0f) &&
          nearf(d2_hero_snapfire_lil_shredder_damage(4), 65.0f) &&
          nearf(d2_hero_snapfire_lil_shredder_damage_pct(4), 0.35f) &&
          nearf(d2_hero_snapfire_lil_shredder_attack_damage(4, 150.0f), 117.5f) &&
          d2_hero_snapfire_lil_shredder_buffed_attacks(4) == 5 &&
          nearf(d2_hero_snapfire_lil_shredder_duration(4), 6.0f) &&
          nearf(d2_hero_snapfire_lil_shredder_attack_speed_bonus(4), 300.0f) &&
          nearf(d2_hero_snapfire_lil_shredder_attack_range_bonus(1), 160.0f) &&
          nearf(d2_hero_snapfire_lil_shredder_attack_range_bonus(4), 400.0f) &&
          nearf(d2_hero_snapfire_lil_shredder_armor_reduction_per_attack(4), 0.5f) &&
          nearf(d2_hero_snapfire_lil_shredder_armor_duration(4), 5.0f),
          "Snapfire Lil' Shredder rank helpers");

    /* R Mortimer Kisses rank3: 8 impacts 320 magic/0.6875s + burn 50/0.5s slow. */
    init_duel(&env, &ext, 128, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_snapfire_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Snapfire R Mortimer Kisses cast succeeds");
    D2Modifier *mk = find_mod(&ext, 0, D2_MOD_SNAPFIRE_MORTIMER_KISSES);
    CHECK(mk != nullptr && nearf(mk->duration, 5.5f) &&
          (mk->state_mask & D2_STATE_DISARMED) != 0u,
          "Snapfire Mortimer Kisses caster channel 5.5s disarmed");
    D2Thinker *imp = find_thinker_effect(&ext, D2_FX_SNAPFIRE_MORTIMER_KISSES);
    CHECK(imp != nullptr, "Snapfire Mortimer Kisses spawns impact D2Thinker");
    if (imp) {
        CHECK(nearf(imp->x, 500.0f) && nearf(imp->y, 0.0f) &&
              nearf(imp->radius, 275.0f) &&
              nearf(imp->delay, 0.8f) &&
              nearf(imp->duration, 5.5f) &&
              nearf(imp->interval, 5.5f / 8.0f, 1e-4f) &&
              nearf(imp->dmg, 320.0f) &&
              imp->dmg_type == D2_DMG_MAGICAL &&
              imp->apply_mod_id == D2_MOD_SNAPFIRE_MORTIMER_SLOW &&
              nearf(imp->apply_mod_dur, 1.0f) &&
              nearf(imp->apply_ms_pct, -0.25f),
              "Snapfire Mortimer Kisses 275u, 5.5s, 8x320 magic, -25% slow 1s");
    }
    D2Thinker *burn = find_thinker_effect(&ext, D2_FX_SNAPFIRE_MORTIMER_BURN);
    CHECK(burn != nullptr, "Snapfire Mortimer Kisses spawns burn D2Thinker");
    if (burn) {
        CHECK(nearf(burn->x, 500.0f) && nearf(burn->y, 0.0f) &&
              nearf(burn->radius, 275.0f) &&
              nearf(burn->delay, 0.8f) &&
              nearf(burn->duration, 5.5f) &&
              nearf(burn->interval, 0.5f) &&
              nearf(burn->dmg, 50.0f) &&
              burn->dmg_type == D2_DMG_MAGICAL &&
              burn->apply_mod_id == D2_MOD_SNAPFIRE_MORTIMER_SLOW &&
              nearf(burn->apply_ms_pct, -0.25f),
              "Snapfire Mortimer Kisses burn 50 magic/0.5s + -25% slow");
    }
    CHECK(nearf(d2_hero_snapfire_mortimer_kisses_damage_per_impact(1), 180.0f) &&
          nearf(d2_hero_snapfire_mortimer_kisses_damage_per_impact(3), 320.0f) &&
          nearf(d2_hero_snapfire_mortimer_kisses_burn_damage(1), 60.0f) &&
          nearf(d2_hero_snapfire_mortimer_kisses_burn_damage(3), 100.0f) &&
          nearf(d2_hero_snapfire_mortimer_kisses_burn_tick_damage(3), 50.0f) &&
          nearf(d2_hero_snapfire_mortimer_kisses_impact_radius(3), 275.0f) &&
          nearf(d2_hero_snapfire_mortimer_kisses_cast_range(3), 3000.0f) &&
          nearf(d2_hero_snapfire_mortimer_kisses_duration(3), 5.5f) &&
          nearf(d2_hero_snapfire_mortimer_kisses_min_lob_travel_time(3), 0.8f) &&
          nearf(d2_hero_snapfire_mortimer_kisses_move_slow_pct(1), 0.15f) &&
          nearf(d2_hero_snapfire_mortimer_kisses_move_slow_pct(3), 0.25f) &&
          d2_hero_snapfire_mortimer_kisses_projectile_count(3) == 8,
          "Snapfire Mortimer Kisses rank helpers");
}

/* ===================== Mars (129) ===================== */
static void test_mars() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Spear rank4: 325 magic wave 1200 range at 1400, 2.2s stun. */
    init_duel(&env, &ext, 129, 500.0f, 25);
    int ok = d2_hero_mars_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Mars Q Spear of Mars cast succeeds");
    D2LinearWave *sp = find_wave_effect(&ext, D2_FX_MARS_SPEAR);
    CHECK(sp != nullptr, "Mars Spear of Mars spawns D2LinearWave");
    if (sp) {
        CHECK(sp->dmg_type == D2_DMG_MAGICAL && nearf(sp->dmg, 325.0f) &&
              nearf(sp->vx, 1400.0f) && nearf(sp->vy, 0.0f) &&
              nearf(sp->start_radius, 125.0f) &&
              nearf(sp->end_radius, 125.0f) &&
              nearf(sp->max_dist, 1200.0f) &&
              sp->apply_mod_id == D2_MOD_MARS_SPEAR_IMPALE &&
              nearf(sp->apply_mod_dur, 2.2f) &&
              (sp->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Mars Spear 325 magic 1400u/s 125u 1200 range, 2.2s stun");
    }
    CHECK(nearf(d2_hero_mars_spear_damage(1), 100.0f) &&
          nearf(d2_hero_mars_spear_damage(4), 325.0f) &&
          nearf(d2_hero_mars_spear_range(1), 900.0f) &&
          nearf(d2_hero_mars_spear_range(4), 1200.0f) &&
          nearf(d2_hero_mars_spear_speed(4), 1400.0f) &&
          nearf(d2_hero_mars_spear_width(4), 125.0f) &&
          nearf(d2_hero_mars_spear_stun_duration(1), 1.3f) &&
          nearf(d2_hero_mars_spear_stun_duration(4), 2.2f) &&
          nearf(d2_hero_mars_spear_knockback_distance(4), 75.0f) &&
          nearf(d2_hero_mars_spear_knockback_duration(4), 0.25f),
          "Mars Spear rank helpers");

    /* W God's Rebuke rank4: 280% crit + 20 hero bonus cone, 150 knockback, 40% slow. */
    init_duel(&env, &ext, 129, 200.0f, 25);
    add_enemy(&env, 6, -200.0f, 0.0f); /* behind Mars, must be skipped */
    ok = d2_hero_mars_cast(&env, &ext, nullptr, 0, 1, 200.0f, 0.0f, 5);
    CHECK(ok == 1, "Mars W God's Rebuke cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 440.0f, 0.01f) &&
          env.heroes[6].hp == 5620.0f,
          "Mars God's Rebuke 150*2.8+20 = 440 physical in front cone only");
    CHECK(nearf(env.heroes[5].x, 350.0f, 0.01f),
          "Mars God's Rebuke knocks target 150u away");
    D2Modifier *gk = find_mod(&ext, 5, D2_MOD_MARS_GODS_REBUKE_KNOCKBACK);
    D2Modifier *gs = find_mod(&ext, 5, D2_MOD_MARS_GODS_REBUKE_SLOW);
    CHECK(gk != nullptr && nearf(gk->duration, 0.3f) &&
          gs != nullptr && nearf(gs->duration, 2.5f) &&
          nearf(gs->delta_ms_pct, -0.40f) &&
          nearf(env.heroes[5].slow_timer, 2.5f) &&
          nearf(env.heroes[5].slow_pct, 0.40f),
          "Mars God's Rebuke knockback 0.3s + 40% slow 2.5s");
    CHECK(nearf(d2_hero_mars_gods_rebuke_crit_mult(1), 1.6f) &&
          nearf(d2_hero_mars_gods_rebuke_crit_mult(4), 2.8f) &&
          nearf(d2_hero_mars_gods_rebuke_crit_pct(4), 280.0f) &&
          nearf(d2_hero_mars_gods_rebuke_bonus_vs_heroes(1), 5.0f) &&
          nearf(d2_hero_mars_gods_rebuke_bonus_vs_heroes(4), 20.0f) &&
          nearf(d2_hero_mars_gods_rebuke_radius(1), 500.0f) &&
          nearf(d2_hero_mars_gods_rebuke_radius(4), 575.0f) &&
          nearf(d2_hero_mars_gods_rebuke_angle(4), 140.0f) &&
          nearf(d2_hero_mars_gods_rebuke_knockback_distance(4), 150.0f) &&
          nearf(d2_hero_mars_gods_rebuke_slow_pct(4), 0.40f) &&
          nearf(d2_hero_mars_gods_rebuke_slow_duration(4), 2.5f) &&
          nearf(d2_hero_mars_gods_rebuke_damage(4, 150.0f, 1), 440.0f) &&
          nearf(d2_hero_mars_gods_rebuke_damage(4, 150.0f, 0), 420.0f),
          "Mars God's Rebuke rank helpers");

    /* E Bulwark rank4: 70% front / 35% side physical reduction. */
    init_duel(&env, &ext, 129, 200.0f, 25);
    ok = d2_hero_mars_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && find_mod(&ext, 0, D2_MOD_MARS_BULWARK) != nullptr,
          "Mars E Bulwark passive marker applied");
    CHECK(nearf(d2_hero_mars_bulwark_front_reduction(1), 0.40f) &&
          nearf(d2_hero_mars_bulwark_front_reduction(4), 0.70f) &&
          nearf(d2_hero_mars_bulwark_side_reduction(1), 0.20f) &&
          nearf(d2_hero_mars_bulwark_side_reduction(4), 0.35f) &&
          nearf(d2_hero_mars_bulwark_forward_angle(4), 140.0f) &&
          nearf(d2_hero_mars_bulwark_side_angle(4), 240.0f) &&
          nearf(d2_hero_mars_bulwark_redirect_chance(4), 0.70f) &&
          nearf(d2_hero_mars_bulwark_redirect_range(4), 900.0f) &&
          nearf(d2_hero_mars_bulwark_redirect_speed_penalty(4), 0.18f) &&
          nearf(d2_hero_mars_bulwark_mitigate(4, 100.0f, 0.0f), 30.0f) &&
          nearf(d2_hero_mars_bulwark_mitigate(4, 100.0f, 1.5707963f), 65.0f) &&
          nearf(d2_hero_mars_bulwark_mitigate(4, 100.0f, 3.1415926f), 100.0f) &&
          nearf(d2_hero_mars_bulwark_damage_after(4, 100.0f, 0.0f), 30.0f),
          "Mars Bulwark front/side reduction helpers");

    /* R Arena of Blood rank3: 550u, 5.5s, 1s tick 260 magic, leash/root. */
    init_duel(&env, &ext, 129, 350.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_mars_cast(&env, &ext, nullptr, 0, 3, 350.0f, 0.0f, 5);
    CHECK(ok == 1, "Mars R Arena of Blood cast succeeds");
    D2Thinker *ar = find_thinker_effect(&ext, D2_FX_MARS_ARENA_OF_BLOOD);
    CHECK(ar != nullptr, "Mars Arena of Blood spawns D2Thinker");
    if (ar) {
        CHECK(nearf(ar->x, 350.0f) && nearf(ar->y, 0.0f) &&
              nearf(ar->radius, 550.0f) &&
              nearf(ar->delay, 0.1f) &&
              nearf(ar->duration, 5.5f) &&
              nearf(ar->interval, 1.0f) &&
              nearf(ar->dmg, 260.0f) &&
              ar->dmg_type == D2_DMG_MAGICAL &&
              ar->apply_mod_id == D2_MOD_MARS_ARENA_OF_BLOOD_LEASH &&
              nearf(ar->apply_mod_dur, 0.5f) &&
              (ar->apply_state_mask & D2_STATE_ROOTED) != 0u,
              "Mars Arena of Blood 550u, 5.5s, 1s tick 260 magic, leash/root");
    }
    D2Modifier *al = find_mod(&ext, 5, D2_MOD_MARS_ARENA_OF_BLOOD_LEASH);
    CHECK(al != nullptr && nearf(al->duration, 0.5f) &&
          (al->state_mask & D2_STATE_ROOTED) != 0u,
          "Mars Arena of Blood immediate leash/root on enemy inside 550u");
    CHECK(nearf(d2_hero_mars_arena_of_blood_damage(1), 80.0f) &&
          nearf(d2_hero_mars_arena_of_blood_damage(3), 260.0f) &&
          nearf(d2_hero_mars_arena_of_blood_radius(3), 550.0f) &&
          nearf(d2_hero_mars_arena_of_blood_width(3), 100.0f) &&
          nearf(d2_hero_mars_arena_of_blood_duration(3), 5.5f) &&
          nearf(d2_hero_mars_arena_of_blood_formation_time(3), 0.1f) &&
          nearf(d2_hero_mars_arena_of_blood_interval(3), 1.0f) &&
          nearf(d2_hero_mars_arena_of_blood_spear_distance_from_wall(3), 160.0f) &&
          d2_hero_mars_arena_of_blood_warrior_count(3) == 14 &&
          nearf(d2_hero_mars_arena_of_blood_cast_range(3), 400.0f),
          "Mars Arena of Blood rank helpers");
}

/* ===================== Ringmaster (131) ===================== */
static void test_ringmaster() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Tame the Beasts rank4: delayed 500 magic + 1.2s fear/stun thinker. */
    init_duel(&env, &ext, 131, 500.0f, 25);
    int ok = d2_hero_ringmaster_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Ringmaster Q Tame the Beasts cast succeeds");
    D2Modifier *ch = find_mod(&ext, 0, D2_MOD_RINGMASTER_TAME_THE_BEASTS_FEAR_MOD);
    CHECK(ch != nullptr && nearf(ch->duration, 1.0f),
          "Ringmaster Tame the Beasts 1s channel marker");
    D2Thinker *tb = find_thinker_effect(&ext, D2_FX_RINGMASTER_TAME_THE_BEASTS);
    CHECK(tb != nullptr, "Ringmaster Tame the Beasts spawns D2Thinker");
    if (tb) {
        CHECK(nearf(tb->x, 500.0f) && nearf(tb->y, 0.0f) &&
              nearf(tb->radius, 450.0f) &&
              nearf(tb->delay, 1.0f) &&
              nearf(tb->duration, 0.0f) &&
              nearf(tb->dmg, 500.0f) &&
              tb->dmg_type == D2_DMG_MAGICAL &&
              tb->apply_mod_id == D2_MOD_RINGMASTER_TAME_THE_BEASTS_FEAR &&
              nearf(tb->apply_mod_dur, 1.2f) &&
              (tb->apply_state_mask & D2_STATE_FEARED) != 0u &&
              (tb->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Ringmaster Tame the Beasts 450u, 1s delay, 500 magic, 1.2s fear/stun");
    }
    CHECK(nearf(d2_hero_ringmaster_tame_the_beasts_damage_min(1), 50.0f) &&
          nearf(d2_hero_ringmaster_tame_the_beasts_damage_min(4), 125.0f) &&
          nearf(d2_hero_ringmaster_tame_the_beasts_damage_max(1), 180.0f) &&
          nearf(d2_hero_ringmaster_tame_the_beasts_damage_max(4), 480.0f) &&
          nearf(d2_hero_ringmaster_tame_the_beasts_max_multiplier(4), 4.0f) &&
          nearf(d2_hero_ringmaster_tame_the_beasts_damage(1), 200.0f) &&
          nearf(d2_hero_ringmaster_tame_the_beasts_damage(4), 500.0f) &&
          nearf(d2_hero_ringmaster_tame_the_beasts_start_width(4), 450.0f) &&
          nearf(d2_hero_ringmaster_tame_the_beasts_end_width(4), 200.0f) &&
          nearf(d2_hero_ringmaster_tame_the_beasts_fear_min(4), 0.4f) &&
          nearf(d2_hero_ringmaster_tame_the_beasts_fear_max(1), 0.6f) &&
          nearf(d2_hero_ringmaster_tame_the_beasts_fear_max(4), 1.2f) &&
          nearf(d2_hero_ringmaster_tame_the_beasts_crack_duration(4), 0.2f) &&
          nearf(d2_hero_ringmaster_tame_the_beasts_cast_range(4), 700.0f) &&
          nearf(d2_hero_ringmaster_tame_the_beasts_channel_time(4), 1.0f),
          "Ringmaster Tame the Beasts rank helpers");

    /* W Escape Act rank4: ally banish invuln 3.2s + 24% MS / 80% MR. */
    init_duel(&env, &ext, 131, 500.0f, 25);
    add_ally(&env, 1, 300.0f, 200.0f);
    ok = d2_hero_ringmaster_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 1);
    CHECK(ok == 1, "Ringmaster W Escape Act cast succeeds");
    D2Modifier *box = find_mod(&ext, 1, D2_MOD_RINGMASTER_THE_BOX);
    CHECK(box != nullptr && nearf(box->duration, 3.2f) &&
          nearf(box->delta_ms_pct, 0.24f) &&
          nearf(box->delta_mr, 0.80f) &&
          (box->state_mask & D2_STATE_INVULN) != 0u &&
          (box->state_mask & D2_STATE_PHASED) != 0u &&
          (box->state_mask & D2_STATE_SILENCED) != 0u &&
          (box->state_mask & D2_STATE_DISARMED) != 0u &&
          nearf(d2_mod_aggregate(&ext.mods[1]).ms_pct, 0.24f),
          "Ringmaster Escape Act 3.2s invuln/banish + 24% MS + 80% MR");
    float blocked = d2_hc_deal_hero_damage(&env, &ext, 5, 1, 500.0f,
                                           D2_DMG_PURE, 1);
    CHECK(nearf(blocked, 0.0f) && nearf(env.heroes[1].hp, 2000.0f),
          "Ringmaster Escape Act invulnerability blocks damage");
    init_duel(&env, &ext, 131, 200.0f, 25);
    d2_hero_ringmaster_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    D2Modifier *selfbox = find_mod(&ext, 0, D2_MOD_RINGMASTER_THE_BOX);
    CHECK(selfbox != nullptr && nearf(selfbox->duration, 3.2f) &&
          d2_hero_ringmaster_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 5) == 1 &&
          find_mod(&ext, 5, D2_MOD_RINGMASTER_THE_BOX) == nullptr,
          "Ringmaster Escape Act self-cast default and ignores enemy target");
    CHECK(nearf(d2_hero_ringmaster_the_box_duration(1), 2.0f) &&
          nearf(d2_hero_ringmaster_the_box_duration(4), 3.2f) &&
          nearf(d2_hero_ringmaster_the_box_move_speed_pct(1), 0.0f) &&
          nearf(d2_hero_ringmaster_the_box_move_speed_pct(4), 0.24f) &&
          nearf(d2_hero_ringmaster_the_box_move_speed(4), 24.0f) &&
          nearf(d2_hero_ringmaster_the_box_magic_resist(1), 0.50f) &&
          nearf(d2_hero_ringmaster_the_box_magic_resist(4), 0.80f) &&
          nearf(d2_hero_ringmaster_the_box_cast_range(4), 600.0f) &&
          nearf(d2_hero_ringmaster_the_box_transform_time(4), 0.5f) &&
          nearf(d2_hero_ringmaster_the_box_leap_distance(4), 250.0f),
          "Ringmaster Escape Act rank helpers");

    /* E Impalement Arts rank4: 80 magic wave, 6% max-HP/s bleed 4s, 100% slow 0.8s. */
    init_duel(&env, &ext, 131, 500.0f, 25);
    ok = d2_hero_ringmaster_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Ringmaster E Impalement Arts cast succeeds");
    D2LinearWave *im = find_wave_effect(&ext, D2_FX_RINGMASTER_IMPALEMENT);
    CHECK(im != nullptr, "Ringmaster Impalement Arts spawns D2LinearWave");
    if (im) {
        CHECK(im->dmg_type == D2_DMG_MAGICAL && nearf(im->dmg, 80.0f) &&
              nearf(im->vx, 1350.0f) && nearf(im->vy, 0.0f) &&
              nearf(im->start_radius, 130.0f) &&
              nearf(im->end_radius, 130.0f) &&
              nearf(im->max_dist, 500.0f) &&
              im->apply_mod_id == D2_MOD_RINGMASTER_IMPALEMENT_SLOW &&
              nearf(im->apply_mod_dur, 0.8f) &&
              nearf(im->apply_ms_pct, -1.0f),
              "Ringmaster Impalement dagger 80 magic 1350u/s 130u 500 range, slow 0.8s");
    }
    D2Modifier *ib = find_mod(&ext, 5, D2_MOD_RINGMASTER_IMPALEMENT_BLEED);
    CHECK(ib != nullptr && nearf(ib->duration, 4.0f) &&
          nearf(ib->tick_interval, 1.0f) &&
          nearf(ib->dot_dmg, 5620.0f * 0.06f, 0.01f) &&
          ib->dot_dmg_type == D2_DMG_MAGICAL,
          "Ringmaster Impalement bleed 6% max HP (337.2)/s for 4s");
    D2Modifier *is = find_mod(&ext, 5, D2_MOD_RINGMASTER_IMPALEMENT_SLOW);
    CHECK(is != nullptr && nearf(is->duration, 0.8f) &&
          nearf(is->delta_ms_pct, -1.0f) &&
          nearf(env.heroes[5].slow_timer, 0.8f),
          "Ringmaster Impalement 100% slow for 0.8s");
    CHECK(nearf(d2_hero_ringmaster_impalement_impact_damage(1), 20.0f) &&
          nearf(d2_hero_ringmaster_impalement_impact_damage(4), 80.0f) &&
          nearf(d2_hero_ringmaster_impalement_bleed_pct(1), 0.03f) &&
          nearf(d2_hero_ringmaster_impalement_bleed_pct(4), 0.06f) &&
          nearf(d2_hero_ringmaster_impalement_bleed_damage(4, 5620.0f), 337.2f, 0.01f) &&
          nearf(d2_hero_ringmaster_impalement_bleed_creep_dps(1), 60.0f) &&
          nearf(d2_hero_ringmaster_impalement_bleed_creep_dps(4), 105.0f) &&
          nearf(d2_hero_ringmaster_impalement_bleed_duration(4), 4.0f) &&
          nearf(d2_hero_ringmaster_impalement_slow_pct(4), 1.0f) &&
          nearf(d2_hero_ringmaster_impalement_slow_duration(1), 0.5f) &&
          nearf(d2_hero_ringmaster_impalement_slow_duration(4), 0.8f) &&
          nearf(d2_hero_ringmaster_impalement_speed(4), 1350.0f) &&
          nearf(d2_hero_ringmaster_impalement_width(4), 130.0f) &&
          nearf(d2_hero_ringmaster_impalement_cast_range(4), 2400.0f) &&
          d2_hero_ringmaster_impalement_charges(4) == 3,
          "Ringmaster Impalement Arts rank helpers");

    /* R Wheel of Wonder rank3: delayed 4s aura 45 magic/0.5s -50%, then 575 magic + 3s stun. */
    init_duel(&env, &ext, 131, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_ringmaster_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Ringmaster R Wheel of Wonder cast succeeds");
    D2Thinker *wa = find_thinker_effect(&ext, D2_FX_RINGMASTER_WHEEL_AURA);
    CHECK(wa != nullptr, "Ringmaster Wheel spawns aura D2Thinker");
    if (wa) {
        CHECK(nearf(wa->x, 500.0f) && nearf(wa->y, 0.0f) &&
              nearf(wa->radius, 500.0f) &&
              nearf(wa->delay, 500.0f / 1200.0f, 1e-4f) &&
              nearf(wa->duration, 4.0f) &&
              nearf(wa->interval, 0.5f) &&
              nearf(wa->dmg, 45.0f) &&
              wa->dmg_type == D2_DMG_MAGICAL &&
              wa->apply_mod_id == D2_MOD_RINGMASTER_WHEEL_SLOW &&
              nearf(wa->apply_ms_pct, -0.50f),
              "Ringmaster Wheel aura 500u, 4s, 0.5s, 45 magic, -50% slow");
    }
    D2Thinker *we = find_thinker_effect(&ext, D2_FX_RINGMASTER_WHEEL_EXPLOSION);
    CHECK(we != nullptr, "Ringmaster Wheel spawns delayed explosion D2Thinker");
    if (we) {
        CHECK(nearf(we->x, 500.0f) && nearf(we->y, 0.0f) &&
              nearf(we->radius, 500.0f) &&
              nearf(we->delay, 500.0f / 1200.0f + 4.0f, 1e-4f) &&
              nearf(we->duration, 0.0f) &&
              nearf(we->dmg, 575.0f) &&
              we->dmg_type == D2_DMG_MAGICAL &&
              we->apply_mod_id == D2_MOD_RINGMASTER_WHEEL_STUN &&
              nearf(we->apply_mod_dur, 3.0f) &&
              (we->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Ringmaster Wheel delayed 575 magic explosion + 3s stun");
    }
    CHECK(nearf(d2_hero_ringmaster_wheel_explosion_damage(1), 275.0f) &&
          nearf(d2_hero_ringmaster_wheel_explosion_damage(3), 575.0f) &&
          nearf(d2_hero_ringmaster_wheel_stun_duration(1), 2.5f) &&
          nearf(d2_hero_ringmaster_wheel_stun_duration(3), 3.0f) &&
          nearf(d2_hero_ringmaster_wheel_trap_duration(3), 4.0f) &&
          nearf(d2_hero_ringmaster_wheel_aura_damage(1), 50.0f) &&
          nearf(d2_hero_ringmaster_wheel_aura_damage(3), 90.0f) &&
          nearf(d2_hero_ringmaster_wheel_aura_slow_pct(3), 0.50f) &&
          nearf(d2_hero_ringmaster_wheel_aura_tick_interval(3), 0.5f) &&
          nearf(d2_hero_ringmaster_wheel_aura_tick_damage(3), 45.0f) &&
          nearf(d2_hero_ringmaster_wheel_mesmerize_radius(3), 500.0f) &&
          nearf(d2_hero_ringmaster_wheel_cast_range(3), 1400.0f) &&
          nearf(d2_hero_ringmaster_wheel_min_range(3), 700.0f) &&
          nearf(d2_hero_ringmaster_wheel_projectile_speed(3), 1200.0f) &&
          nearf(d2_hero_ringmaster_wheel_knockback_distance(3), 100.0f) &&
          nearf(d2_hero_ringmaster_wheel_knockback_duration(3), 0.35f),
          "Ringmaster Wheel of Wonder rank helpers");
}

int main() {
    test_pangolier();
    test_grimstroke();
    test_hoodwink();
    test_snapfire();
    test_mars();
    test_ringmaster();
    std::printf("[test_wave3i_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
