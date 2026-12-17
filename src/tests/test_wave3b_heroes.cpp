#include "heroes/hero_dark_seer.cuh"
#include "heroes/hero_clinkz.cuh"
#include "heroes/hero_omniknight.cuh"
#include "heroes/hero_enchantress.cuh"
#include "heroes/hero_huskar.cuh"
#include "heroes/hero_night_stalker.cuh"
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
    env->rng_state = 0x5EED3B42u;
    env->tick = 0;
    D2Hero *c = &env->heroes[0];
    c->alive = 1; c->team = 0; c->hero_id = 55;
    c->x = 0.0f; c->y = 0.0f; c->z = 0.0f; c->yaw = 0.0f;
    c->level = 30; c->max_hp = 2420.0f; c->hp = 2420.0f;
    c->max_mp = 975.0f; c->mp = 975.0f;
    c->magic_resist = 0.25f; c->armor = 0.0f; c->move_speed = 300.0f;
    c->base_dmg = 150.0f; c->attack_range = 600.0f;

    D2Hero *t = &env->heroes[5];
    t->alive = 1; t->team = 1; t->x = dummy_x; t->y = 0.0f; t->z = 0.0f;
    t->level = 30; t->max_hp = 5620.0f; t->hp = 5620.0f;
    t->max_mp = 5000.0f; t->mp = 5000.0f;
    t->magic_resist = (float)dummy_mr_pct / 100.0f; t->armor = 0.0f;
    t->move_speed = 270.0f; t->base_dmg = 0.0f; t->attack_range = 700.0f;
}

static void add_enemy(D2EnvState *env, int slot, float x, float y) {
    D2Hero *e = &env->heroes[slot];
    e->alive = 1; e->team = 1; e->x = x; e->y = y;
    e->level = 30; e->max_hp = 5620.0f; e->hp = 5620.0f;
    e->magic_resist = 0.25f; e->armor = 0.0f; e->move_speed = 270.0f;
}

static void add_ally(D2EnvState *env, int slot, float x, float y,
                     float hp, float max_hp, float base_dmg) {
    D2Hero *a = &env->heroes[slot];
    a->alive = 1; a->team = 0; a->x = x; a->y = y;
    a->level = 30; a->hp = hp; a->max_hp = max_hp;
    a->max_mp = 500.0f; a->mp = 500.0f;
    a->magic_resist = 0.25f; a->armor = 0.0f; a->move_speed = 300.0f;
    a->base_dmg = base_dmg; a->attack_range = 150.0f;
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

static D2LinearWave *find_wave(D2HeroExtState *ext, uint16_t effect_id) {
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i) {
        D2LinearWave *w = &ext->waves[i];
        if (w->active && w->effect_id == effect_id) return w;
    }
    return nullptr;
}

/* ===================== Dark Seer (55) ===================== */
static void test_dark_seer() {
    D2EnvState env;
    D2HeroExtState ext;

    init_duel(&env, &ext, 500.0f, 25);
    int ok = d2_hero_dark_seer_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Dark Seer Q Vacuum cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 187.5f),
          "Dark Seer Vacuum rank4 = 250 raw -> 187.5 magic df (live)");
    D2Modifier *vm = find_mod(&ext, 5, D2_MOD_DARK_SEER_VACUUM);
    CHECK(vm != nullptr && nearf(vm->duration, 0.6f) &&
          (vm->state_mask & D2_STATE_STUNNED) != 0u,
          "Dark Seer Vacuum rank4 stun 0.6s");
    CHECK(nearf(env.heroes[5].stun_timer, 0.6f),
          "Dark Seer Vacuum stun_timer 0.6s");
    CHECK(nearf(d2_hero_dark_seer_vacuum_damage(1), 70.0f) &&
          nearf(d2_hero_dark_seer_vacuum_damage(4), 250.0f) &&
          nearf(d2_hero_dark_seer_vacuum_radius(1), 325.0f) &&
          nearf(d2_hero_dark_seer_vacuum_radius(4), 550.0f) &&
          nearf(d2_hero_dark_seer_vacuum_cast_range(4), 600.0f) &&
          nearf(d2_hero_dark_seer_vacuum_stun(4), 0.6f),
          "Dark Seer Vacuum helper tables 70..250 / 325..550 / 0.3..0.6s");

    init_duel(&env, &ext, 350.0f, 25);
    add_enemy(&env, 6, 1100.0f, 0.0f);
    d2_hero_dark_seer_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(nearf(env.heroes[5].x, 470.0f, 0.01f) &&
          nearf(env.heroes[5].y, 0.0f, 0.01f),
          "Dark Seer Vacuum pulls target toward centre to 30u (live pull)");
    CHECK(nearf(env.heroes[6].hp, 5620.0f) && nearf(env.heroes[6].x, 1100.0f),
          "Dark Seer Vacuum ignores enemy outside 550u radius");

    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_dark_seer_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 0);
    CHECK(ok == 1, "Dark Seer W Ion Shell cast succeeds on self");
    D2Modifier *im = find_mod(&ext, 0, D2_MOD_DARK_SEER_ION_SHELL);
    CHECK(im != nullptr && nearf(im->duration, 26.0f),
          "Dark Seer Ion Shell rank4 carrier mod duration 26s (live)");
    D2Thinker *it = find_thinker(&ext, D2_FX_DARK_SEER_ION_SHELL);
    CHECK(it != nullptr && nearf(it->radius, 275.0f) &&
          nearf(it->duration, 26.0f) && nearf(it->interval, 0.2f) &&
          nearf(it->dmg, 18.0f) && it->dmg_type == D2_DMG_MAGICAL,
          "Dark Seer Ion Shell thinker 275u / 0.2s / 18 per tick (90 DPS)");
    CHECK(nearf(d2_hero_dark_seer_ion_shell_dps(1), 30.0f) &&
          nearf(d2_hero_dark_seer_ion_shell_dps(4), 90.0f) &&
          nearf(d2_hero_dark_seer_ion_shell_duration(1), 20.0f) &&
          nearf(d2_hero_dark_seer_ion_shell_duration(4), 26.0f) &&
          nearf(d2_hero_dark_seer_ion_shell_tick_damage(4), 18.0f),
          "Dark Seer Ion Shell helper tables 30..90 DPS / 20..26s");

    init_duel(&env, &ext, 500.0f, 25);
    add_ally(&env, 1, 100.0f, 0.0f, 1000.0f, 1000.0f, 100.0f);
    env.heroes[1].move_speed = 300.0f;
    ok = d2_hero_dark_seer_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, 1);
    CHECK(ok == 1, "Dark Seer E Surge cast succeeds on ally");
    D2Modifier *sm = find_mod(&ext, 1, D2_MOD_DARK_SEER_SURGE);
    CHECK(sm != nullptr && nearf(sm->duration, 6.0f) &&
          nearf(sm->delta_ms_flat, 250.0f),
          "Dark Seer Surge rank4 duration 6s and +250 MS to reach 550");
    CHECK(nearf(env.heroes[1].move_speed + d2_mod_aggregate(&ext.mods[1]).ms_flat,
                550.0f, 0.01f),
          "Dark Seer Surge aggregate movement speed forced to 550 (live)");
    CHECK(find_mod(&ext, 0, D2_MOD_DARK_SEER_SURGE) == nullptr,
          "Dark Seer Surge does not buff caster when ally targeted");
    CHECK(nearf(d2_hero_dark_seer_surge_duration(1), 3.0f) &&
          nearf(d2_hero_dark_seer_surge_duration(4), 6.0f) &&
          nearf(d2_hero_dark_seer_surge_speed_boost(), 550.0f),
          "Dark Seer Surge helper tables 3..6s / 550 speed");

    init_duel(&env, &ext, 500.0f, 25);
    add_enemy(&env, 6, 500.0f, 800.0f);
    ok = d2_hero_dark_seer_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Dark Seer R Wall of Replica cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 41.25f),
          "Dark Seer Wall of Replica rank3 = 55 raw -> 41.25 df (live)");
    D2Modifier *wm = find_mod(&ext, 5, D2_MOD_DARK_SEER_WALL_SLOW);
    CHECK(wm != nullptr && nearf(wm->duration, 1.0f) &&
          nearf(wm->delta_ms_pct, -0.40f) &&
          (wm->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
          "Dark Seer Wall slow -40% MS 1s BKB-piercing (live)");
    D2Thinker *wt = find_thinker(&ext, D2_FX_DARK_SEER_WALL_REPLICA);
    CHECK(wt != nullptr && nearf(wt->duration, 30.0f) &&
          nearf(wt->radius, 650.0f) && nearf(wt->x, 500.0f) &&
          nearf(wt->apply_ms_pct, -0.40f),
          "Dark Seer Wall replica thinker 30s / 650u half-width");
    D2Modifier *rp = find_mod(&ext, 0, D2_MOD_DARK_SEER_WALL_REPLICA);
    CHECK(rp != nullptr && nearf(rp->duration, 30.0f),
          "Dark Seer Wall replica caster marker duration 30s");
    CHECK(nearf(env.heroes[6].hp, 5620.0f) &&
          find_mod(&ext, 6, D2_MOD_DARK_SEER_WALL_SLOW) == nullptr,
          "Dark Seer Wall misses enemy beyond 650u half-length");
    CHECK(nearf(d2_hero_dark_seer_wall_damage(1), 25.0f) &&
          nearf(d2_hero_dark_seer_wall_damage(3), 55.0f) &&
          nearf(d2_hero_dark_seer_wall_slow_pct(3), 40.0f) &&
          nearf(d2_hero_dark_seer_wall_duration(1), 30.0f) &&
          nearf(d2_hero_dark_seer_wall_width(1), 1300.0f) &&
          nearf(d2_hero_dark_seer_wall_replica_outgoing_pct(3), -10.0f),
          "Dark Seer Wall helper tables 25..55 / -40% / 30s / 1300w");
}

/* ===================== Clinkz (56) ===================== */
static void test_clinkz() {
    D2EnvState env;
    D2HeroExtState ext;

    init_duel(&env, &ext, 500.0f, 25);
    int ok = d2_hero_clinkz_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Clinkz Q Strafe cast succeeds");
    D2Modifier *sm = find_mod(&ext, 0, D2_MOD_CLINKZ_STRAFE);
    CHECK(sm != nullptr && nearf(sm->duration, 3.5f) &&
          nearf(sm->delta_as, 240.0f),
          "Clinkz Strafe rank4 +240 AS for 3.5s (live)");
    CHECK(nearf(env.heroes[0].attack_range, 800.0f),
          "Clinkz Strafe rank4 +200 attack range (600 -> 800 live)");
    d2_hero_clinkz_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[0].attack_range, 800.0f),
          "Clinkz Strafe refresh does not stack attack range");
    CHECK(nearf(d2_mod_aggregate(&ext.mods[0]).as, 240.0f),
          "Clinkz Strafe aggregate +240 AS");
    CHECK(nearf(d2_hero_clinkz_strafe_attack_speed(1), 120.0f) &&
          nearf(d2_hero_clinkz_strafe_attack_speed(4), 240.0f) &&
          nearf(d2_hero_clinkz_strafe_range_bonus(4), 200.0f) &&
          nearf(d2_hero_clinkz_strafe_duration(4), 3.5f),
          "Clinkz Strafe helper tables 120..240 / +200 range / 3.5s");

    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_clinkz_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Clinkz W Searing Arrows cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 65.0f),
          "Clinkz Searing Arrows rank4 = 65 bonus physical (live values)");
    CHECK(find_mod(&ext, 0, D2_MOD_CLINKZ_SEARING_ARROWS) != nullptr,
          "Clinkz Searing Arrows self marker applied");
    CHECK(nearf(d2_hero_clinkz_searing_arrows_bonus(1), 20.0f) &&
          nearf(d2_hero_clinkz_searing_arrows_bonus(4), 65.0f),
          "Clinkz Searing Arrows helper table 20..65");

    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_clinkz_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Clinkz E Death Pact cast succeeds");
    CHECK(nearf(env.heroes[0].max_hp, 2820.0f) &&
          nearf(env.heroes[0].hp, 2820.0f),
          "Clinkz Death Pact rank4 +400 max HP/heal");
    D2Modifier *dp = find_mod(&ext, 0, D2_MOD_CLINKZ_DEATH_PACT);
    CHECK(dp != nullptr && nearf(dp->duration, 45.0f),
          "Clinkz Death Pact duration 45s");
    d2_hero_clinkz_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, 5);
    CHECK(nearf(env.heroes[0].max_hp, 2820.0f),
          "Clinkz Death Pact refresh does not double max HP");
    CHECK(nearf(d2_hero_clinkz_death_pact_health_gain(1), 175.0f) &&
          nearf(d2_hero_clinkz_death_pact_health_gain(4), 400.0f) &&
          nearf(d2_hero_clinkz_death_pact_duration(4), 45.0f),
          "Clinkz Death Pact helper table 175..400 / 45s");

    init_duel(&env, &ext, 200.0f, 25);
    ok = d2_hero_clinkz_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Clinkz R Wind Walk cast succeeds");
    D2Modifier *ww = find_mod(&ext, 0, D2_MOD_CLINKZ_WIND_WALK);
    CHECK(ww != nullptr && nearf(ww->duration, 45.0f) &&
          nearf(ww->delta_ms_pct, 0.45f) &&
          (ww->state_mask & D2_STATE_INVIS) != 0u,
          "Clinkz Wind Walk rank3 invis +45% MS 45s (live)");
    CHECK(nearf(d2_mod_aggregate(&ext.mods[0]).ms_pct, 0.45f) &&
          (d2_mod_aggregate(&ext.mods[0]).state_mask & D2_STATE_INVIS) != 0u,
          "Clinkz Wind Walk aggregate INVIS +45% MS");
    CHECK(nearf(d2_hero_clinkz_wind_walk_ms_pct(1), 25.0f) &&
          nearf(d2_hero_clinkz_wind_walk_ms_pct(3), 45.0f) &&
          nearf(d2_hero_clinkz_wind_walk_duration(1), 35.0f) &&
          nearf(d2_hero_clinkz_wind_walk_duration(3), 45.0f) &&
          nearf(d2_hero_clinkz_wind_walk_fade_time(), 0.6f) &&
          nearf(d2_hero_clinkz_wind_walk_skeleton_damage_pct(), 20.0f) &&
          nearf(d2_hero_clinkz_wind_walk_attack_rate(), 1.6f) &&
          d2_hero_clinkz_wind_walk_skeleton_count(1) == 2 &&
          d2_hero_clinkz_wind_walk_skeleton_count(3) == 4 &&
          nearf(d2_hero_clinkz_wind_walk_skeleton_duration(3), 30.0f),
          "Clinkz Wind Walk helper tables 25..45% / 35..45s / skeletons");

    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_clinkz_burning_barrage_cast(&env, &ext, nullptr, 0,
                                             500.0f, 0.0f);
    CHECK(ok == 1, "Clinkz shard Burning Barrage helper cast succeeds");
    D2Modifier *bb = find_mod(&ext, 0, D2_MOD_CLINKZ_BURNING_BARRAGE);
    CHECK(bb != nullptr && nearf(bb->duration, 2.0f) &&
          (bb->state_mask & D2_STATE_DISARMED) != 0u,
          "Clinkz Burning Barrage disarms self during 2s channel");
    D2LinearWave *bw = find_wave(&ext, D2_FX_CLINKZ_BURNING_BARRAGE);
    CHECK(bw != nullptr && nearf(bw->dmg, 112.5f) &&
          bw->dmg_type == D2_DMG_PHYSICAL &&
          nearf(bw->max_dist, 850.0f) &&
          nearf(bw->start_radius, 100.0f) &&
          nearf(bw->vx, 1600.0f),
          "Clinkz Burning Barrage linear wave 112.5 physical / 850u x 200u");
    D2Thinker *bt = find_thinker(&ext, D2_FX_CLINKZ_BURNING_BARRAGE_THINKER);
    CHECK(bt != nullptr && nearf(bt->duration, 2.0f) &&
          nearf(bt->interval, 2.0f / 6.0f, 0.01f) &&
          nearf(bt->dmg, 112.5f) &&
          nearf(d2_hero_clinkz_burning_barrage_damage_pct(), 75.0f) &&
          d2_hero_clinkz_burning_barrage_wave_count() == 6,
          "Clinkz Burning Barrage 6-wave 2s thinker at 75% attack damage");
}

/* ===================== Omniknight (57) ===================== */
static void test_omniknight() {
    D2EnvState env;
    D2HeroExtState ext;

    init_duel(&env, &ext, 500.0f, 25);
    add_ally(&env, 1, 300.0f, 200.0f, 1000.0f, 2000.0f, 100.0f);
    add_enemy(&env, 6, 700.0f, 200.0f);
    int ok = d2_hero_omniknight_cast(&env, &ext, nullptr, 0, 0,
                                     0.0f, 0.0f, 1);
    CHECK(ok == 1, "Omniknight Q Purification cast succeeds");
    CHECK(nearf(env.heroes[1].hp, 1300.0f),
          "Omniknight Purification rank4 heals ally 300 (live)");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 300.0f),
          "Omniknight Purification deals 300 pure damage (no MR reduction)");
    CHECK(nearf(env.heroes[6].hp, 5620.0f),
          "Omniknight Purification misses enemy outside 260u+hull radius");
    CHECK(nearf(d2_hero_omniknight_purification_heal(1), 90.0f) &&
          nearf(d2_hero_omniknight_purification_heal(4), 300.0f) &&
          nearf(d2_hero_omniknight_purification_radius(4), 260.0f),
          "Omniknight Purification helper table 90..300 / 260 radius");

    init_duel(&env, &ext, 500.0f, 25);
    add_ally(&env, 1, 100.0f, 0.0f, 1000.0f, 2000.0f, 100.0f);
    env.heroes[5].bkb_timer = 0.0f;
    /* Apply a dispellable stun debuff to the ally before Martyr. */
    D2Modifier deb{};
    deb.mod_id = 9999u;
    deb.caster_slot = 5;
    deb.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    deb.duration = 5.0f;
    deb.state_mask = D2_STATE_STUNNED;
    d2_hc_apply_mod(&env, &ext, 1, &deb);
    CHECK(find_mod(&ext, 1, 9999u) != nullptr &&
          nearf(env.heroes[1].stun_timer, 5.0f),
          "Omniknight Martyr test setup stun active");
    ok = d2_hero_omniknight_cast(&env, &ext, nullptr, 0, 1,
                                 0.0f, 0.0f, 1);
    CHECK(ok == 1, "Omniknight W Martyr cast succeeds");
    CHECK(find_mod(&ext, 1, 9999u) == nullptr &&
          nearf(env.heroes[1].stun_timer, 0.0f),
          "Omniknight Martyr strong dispel removes debuff/stun");
    D2Modifier *mm = find_mod(&ext, 1, D2_MOD_OMNIKNIGHT_MARTYR);
    CHECK(mm != nullptr && nearf(mm->duration, 5.0f) &&
          (mm->state_mask & D2_STATE_BKB) != 0u &&
          nearf(mm->delta_mr, 0.60f) &&
          nearf(mm->tick_interval, 1.0f) &&
          nearf(mm->dot_dmg, -20.0f),
          "Omniknight Martyr 5s BKB immunity +60% MR +20 HP/s regen");
    CHECK(env.heroes[1].bkb_timer >= 5.0f,
          "Omniknight Martyr mirrors BKB timer 5s");
    float pd = 0.0f, md = 0.0f, pu = 0.0f, hl = 0.0f;
    d2_mod_tick_bank(&ext.mods[1], 1.0f, &pd, &md, &pu, &hl);
    CHECK(nearf(hl, 20.0f),
          "Omniknight Martyr rank4 HoT tick heals 20/s");
    CHECK(nearf(d2_hero_omniknight_martyr_hp_regen(1), 8.0f) &&
          nearf(d2_hero_omniknight_martyr_hp_regen(4), 20.0f) &&
          nearf(d2_hero_omniknight_martyr_magic_resist_pct(4), 60.0f) &&
          nearf(d2_hero_omniknight_martyr_duration(4), 5.0f),
          "Omniknight Martyr helper tables 8..20 / 60% MR / 5s");

    init_duel(&env, &ext, 150.0f, 25);
    ok = d2_hero_omniknight_cast(&env, &ext, nullptr, 0, 2,
                                 150.0f, 0.0f, 5);
    CHECK(ok == 1, "Omniknight E Hammer of Purity cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 220.0f),
          "Omniknight Hammer rank4 = 85 + 90% of 150 = 220 pure");
    D2Modifier *hm = find_mod(&ext, 5, D2_MOD_OMNIKNIGHT_HAMMER_PURITY);
    CHECK(hm != nullptr && nearf(hm->duration, 0.2f) &&
          nearf(hm->delta_ms_pct, -0.75f) &&
          (hm->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
          "Omniknight Hammer -75% slow for 0.2s BKB-piercing");
    CHECK(nearf(d2_hero_omniknight_hammer_bonus_damage(1), 25.0f) &&
          nearf(d2_hero_omniknight_hammer_bonus_damage(4), 85.0f) &&
          nearf(d2_hero_omniknight_hammer_base_damage_pct(4), 90.0f) &&
          nearf(d2_hero_omniknight_hammer_base_damage(4), 90.0f) &&
          nearf(d2_hero_omniknight_hammer_damage(4, 150.0f), 220.0f) &&
          nearf(d2_hero_omniknight_hammer_slow_pct(4), 75.0f) &&
          nearf(d2_hero_omniknight_hammer_slow_duration(4), 0.2f) &&
          nearf(d2_hero_omniknight_hammer_heal_pct(4), 40.0f) &&
          nearf(d2_hero_omniknight_hammer_heal_duration(4), 4.0f) &&
          d2_hero_omniknight_hammer_total_ticks(4) == 4,
          "Omniknight Hammer helper tables 25..85 / 30..90% / 75% / 0.2s");

    init_duel(&env, &ext, 200.0f, 25);
    add_ally(&env, 1, 100.0f, 0.0f, 1000.0f, 1000.0f, 100.0f);
    add_ally(&env, 2, 800.0f, 0.0f, 1000.0f, 1000.0f, 100.0f);
    ok = d2_hero_omniknight_cast(&env, &ext, nullptr, 0, 3,
                                 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Omniknight R Guardian Angel cast succeeds");
    D2Modifier *ga0 = find_mod(&ext, 0, D2_MOD_OMNIKNIGHT_GUARDIAN_ANGEL);
    D2Modifier *ga1 = find_mod(&ext, 1, D2_MOD_OMNIKNIGHT_GUARDIAN_ANGEL);
    CHECK(ga0 != nullptr && nearf(ga0->duration, 5.5f) &&
          ga0->delta_armor > 100000.0f,
          "Omniknight Guardian Angel rank3 self 5.5s massive armor");
    CHECK(ga1 != nullptr && ga1->delta_armor > 100000.0f,
          "Omniknight Guardian Angel buffs ally within 700u");
    CHECK(find_mod(&ext, 2, D2_MOD_OMNIKNIGHT_GUARDIAN_ANGEL) == nullptr,
          "Omniknight Guardian Angel does not affect ally outside 700u");
    float phys = d2_hc_deal_hero_damage(&env, &ext, 5, 0, 1000.0f,
                                        D2_DMG_PHYSICAL, 0);
    CHECK(phys < 0.01f,
          "Omniknight Guardian Angel physical damage reduced to ~0");
    float mag = d2_hc_deal_hero_damage(&env, &ext, 5, 0, 100.0f,
                                       D2_DMG_MAGICAL, 0);
    CHECK(nearf(mag, 75.0f),
          "Omniknight Guardian Angel does not block magical damage");
    CHECK(nearf(d2_hero_omniknight_guardian_angel_duration(1), 4.0f) &&
          nearf(d2_hero_omniknight_guardian_angel_duration(3), 5.5f) &&
          nearf(d2_hero_omniknight_guardian_angel_radius(3), 700.0f),
          "Omniknight Guardian Angel helper tables 4..5.5s / 700u");
}

/* ===================== Enchantress (58) ===================== */
static void test_enchantress() {
    D2EnvState env;
    D2HeroExtState ext;

    init_duel(&env, &ext, 500.0f, 25);
    int ok = d2_hero_enchantress_cast(&env, &ext, nullptr, 0, 0,
                                      500.0f, 0.0f, 5);
    CHECK(ok == 1, "Enchantress Q Impetus cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 100.0f),
          "Enchantress Impetus rank4 at 500u = 20% * 500 = 100 pure");
    CHECK(find_mod(&ext, 0, D2_MOD_ENCHANTRESS_IMPETUS) != nullptr,
          "Enchantress Impetus passive marker applied");
    CHECK(nearf(d2_hero_enchantress_impetus_damage(4, 500.0f), 100.0f) &&
          nearf(d2_hero_enchantress_impetus_damage(4, 1750.0f), 350.0f) &&
          nearf(d2_hero_enchantress_impetus_damage(4, 3000.0f), 350.0f) &&
          nearf(d2_hero_enchantress_impetus_damage(1, 500.0f), 25.0f) &&
          nearf(d2_hero_enchantress_impetus_attack_damage(4, 500.0f, 1), 200.0f),
          "Enchantress Impetus distance scaling capped at 1750u (x2 illusion)");

    init_duel(&env, &ext, 2000.0f, 25);
    d2_hero_enchantress_cast(&env, &ext, nullptr, 0, 0, 2000.0f, 0.0f, 5);
    CHECK(nearf(5620.0f - env.heroes[5].hp, 350.0f),
          "Enchantress Impetus at 2000u is capped at 350 pure");

    init_duel(&env, &ext, 500.0f, 25);
    D2Modifier buff{};
    buff.mod_id = 9998u;
    buff.caster_slot = 5;
    buff.flags = D2_MOD_FLAG_DISPELLABLE;
    buff.duration = 10.0f;
    buff.delta_armor = 5.0f;
    d2_hc_apply_mod(&env, &ext, 5, &buff);
    CHECK(find_mod(&ext, 5, 9998u) != nullptr,
          "Enchantress Enchant test setup buff active");
    ok = d2_hero_enchantress_cast(&env, &ext, nullptr, 0, 1,
                                  500.0f, 0.0f, 5);
    CHECK(ok == 1, "Enchantress W Enchant cast succeeds");
    CHECK(find_mod(&ext, 5, 9998u) == nullptr,
          "Enchantress Enchant basic dispel removes target buff");
    D2Modifier *em = find_mod(&ext, 5, D2_MOD_ENCHANTRESS_ENCHANT_SLOW);
    CHECK(em != nullptr && nearf(em->duration, 5.0f) &&
          nearf(em->delta_ms_pct, -0.60f),
          "Enchantress Enchant rank4 -60% MS for 5s (live)");
    CHECK(nearf(env.heroes[5].slow_timer, 5.0f) &&
          nearf(env.heroes[5].slow_pct, 0.60f),
          "Enchantress Enchant mirrors slow timer/pct");
    CHECK(nearf(d2_hero_enchantress_enchant_cast_range(1), 500.0f) &&
          nearf(d2_hero_enchantress_enchant_cast_range(4), 800.0f) &&
          nearf(d2_hero_enchantress_enchant_slow_pct(1), 30.0f) &&
          nearf(d2_hero_enchantress_enchant_slow_pct(4), 60.0f) &&
          nearf(d2_hero_enchantress_enchant_slow_duration(1), 3.5f) &&
          nearf(d2_hero_enchantress_enchant_slow_duration(4), 5.0f) &&
          nearf(d2_hero_enchantress_enchant_attack_range_bonus(4), 200.0f) &&
          nearf(d2_hero_enchantress_enchant_creep_health(4), 400.0f) &&
          nearf(d2_hero_enchantress_enchant_creep_damage(4), 60.0f) &&
          nearf(d2_hero_enchantress_enchant_dominate_duration(4), 120.0f),
          "Enchantress Enchant helper tables 500..800 / 30..60% / 3.5..5s");

    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[0].hp = 1000.0f;
    add_ally(&env, 1, 200.0f, 0.0f, 1000.0f, 2000.0f, 100.0f);
    ok = d2_hero_enchantress_cast(&env, &ext, nullptr, 0, 2,
                                  0.0f, 0.0f, -1);
    CHECK(ok == 1, "Enchantress E Nature's Attendants cast succeeds");
    D2Modifier *na = find_mod(&ext, 0, D2_MOD_ENCHANTRESS_NATURES_ATTENDANTS);
    CHECK(na != nullptr && nearf(na->duration, 13.5f) &&
          nearf(na->tick_interval, 0.5f) && nearf(na->dot_dmg, -72.0f),
          "Enchantress Attendants rank4 duration 13.5s / 0.5s / -72 heal tick");
    D2Modifier *na1 = find_mod(&ext, 1, D2_MOD_ENCHANTRESS_NATURES_ATTENDANTS);
    CHECK(na1 != nullptr && nearf(na1->duration, 13.5f),
          "Enchantress Attendants also heals ally within 275u");
    float pd = 0.0f, md = 0.0f, pu = 0.0f, hl = 0.0f;
    d2_mod_tick_bank(&ext.mods[0], 0.5f, &pd, &md, &pu, &hl);
    CHECK(nearf(hl, 72.0f),
          "Enchantress Attendants rank4 tick heals 72 (144/s)");
    CHECK(nearf(d2_hero_enchantress_attendants_heal(4), 16.0f) &&
          nearf(d2_hero_enchantress_attendants_duration(4), 13.5f) &&
          nearf(d2_hero_enchantress_attendants_heal_interval(4), 0.5f) &&
          nearf(d2_hero_enchantress_attendants_radius(4), 275.0f) &&
          d2_hero_enchantress_attendants_wisp_count(4) == 9 &&
          nearf(d2_hero_enchantress_attendants_total_max_heal(4), 1872.0f) &&
          nearf(d2_hero_enchantress_attendants_heal_per_tick(4), 72.0f),
          "Enchantress Attendants helper tables 9 wisps / 275u / 1872 total");

    init_duel(&env, &ext, 150.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    ok = d2_hero_enchantress_cast(&env, &ext, nullptr, 0, 3,
                                  0.0f, 0.0f, 5);
    CHECK(ok == 1, "Enchantress R Untouchable cast succeeds");
    CHECK(find_mod(&ext, 0, D2_MOD_ENCHANTRESS_UNTOUCHABLE) != nullptr,
          "Enchantress Untouchable passive marker applied");
    D2Modifier *um = find_mod(&ext, 5, D2_MOD_ENCHANTRESS_UNTOUCHABLE_SLOW);
    CHECK(um != nullptr && nearf(um->duration, 4.0f) &&
          nearf(um->delta_as, -210.0f) &&
          (um->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
          "Enchantress Untouchable rank3 -210 AS for 4s BKB-piercing");
    add_enemy(&env, 6, 150.0f, 0.0f);
    CHECK(d2_hero_enchantress_untouchable_slow_attacker(&env, &ext, 0, 6, 2) == 1,
          "Enchantress Untouchable trigger helper succeeds");
    D2Modifier *u2 = find_mod(&ext, 6, D2_MOD_ENCHANTRESS_UNTOUCHABLE_SLOW);
    CHECK(u2 != nullptr && nearf(u2->delta_as, -160.0f),
          "Enchantress Untouchable rank2 helper -160 AS");
    CHECK(nearf(d2_hero_enchantress_untouchable_slow(1), 110.0f) &&
          nearf(d2_hero_enchantress_untouchable_slow(3), 210.0f) &&
          nearf(d2_hero_enchantress_untouchable_slow_duration(3), 4.0f),
          "Enchantress Untouchable helper tables 110..210 / 4s");
}

/* ===================== Huskar (59) ===================== */
static void test_huskar() {
    D2EnvState env;
    D2HeroExtState ext;

    init_duel(&env, &ext, 450.0f, 25);
    float c_hp0 = env.heroes[0].hp;
    float t_hp0 = env.heroes[5].hp;
    int ok = d2_hero_huskar_cast(&env, &ext, nullptr, 0, 0,
                                 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Huskar Q Inner Fire cast succeeds with 0 mana");
    CHECK(nearf(env.heroes[0].mp, 975.0f),
          "Huskar Inner Fire costs no mana (Blood Magic)");
    CHECK(nearf(c_hp0 - env.heroes[0].hp, 112.5f),
          "Huskar Inner Fire rank4 health cost 150 magic -> 112.5 on 25% MR");
    CHECK(nearf(t_hp0 - env.heroes[5].hp, 240.0f),
          "Huskar Inner Fire rank4 320 magic -> 240 df (live)");
    CHECK(nearf(env.heroes[5].x, 475.0f, 0.01f),
          "Huskar Inner Fire knocks target out to 400u? (min 25 from 450 -> 475)");
    D2Modifier *kb = find_mod(&ext, 5, D2_MOD_HUSKAR_INNER_FIRE_KNOCKBACK);
    CHECK(kb != nullptr && nearf(kb->duration, 1.0f),
          "Huskar Inner Fire knockback modifier 1s (live)");
    D2Modifier *dis = find_mod(&ext, 5, D2_MOD_HUSKAR_INNER_FIRE_DISARM);
    CHECK(dis != nullptr && nearf(dis->duration, 3.0f) &&
          (dis->state_mask & D2_STATE_SILENCED) != 0u &&
          (dis->state_mask & D2_STATE_DISARMED) != 0u,
          "Huskar Inner Fire rank4 3s silence+disarm state (7.42 live silence)");
    CHECK(nearf(env.heroes[5].silence_timer, 3.0f),
          "Huskar Inner Fire mirrors silence_timer 3s");
    CHECK(nearf(d2_hero_huskar_inner_fire_damage(1), 110.0f) &&
          nearf(d2_hero_huskar_inner_fire_damage(4), 320.0f) &&
          nearf(d2_hero_huskar_inner_fire_health_cost(4), 150.0f) &&
          nearf(d2_hero_huskar_inner_fire_disarm_duration(4), 3.0f) &&
          nearf(d2_hero_huskar_inner_fire_radius(4), 500.0f) &&
          nearf(d2_hero_huskar_inner_fire_knockback_distance(4), 400.0f) &&
          nearf(d2_hero_huskar_inner_fire_min_knockback(4), 25.0f),
          "Huskar Inner Fire helper tables 110..320 / 75..150 / 1.5..3s");

    init_duel(&env, &ext, 600.0f, 25);
    d2_hero_huskar_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[5].hp, 5620.0f),
          "Huskar Inner Fire misses enemy outside 500u");
    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[0].hp = 50.0f;
    d2_hero_huskar_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[0].hp, 1.0f) && env.heroes[0].alive != 0,
          "Huskar Inner Fire health cost is non-lethal");

    init_duel(&env, &ext, 400.0f, 25);
    c_hp0 = env.heroes[0].hp;
    ok = d2_hero_huskar_cast(&env, &ext, nullptr, 0, 1,
                             400.0f, 0.0f, 5);
    CHECK(ok == 1, "Huskar W Burning Spear cast succeeds");
    CHECK(nearf(c_hp0 - env.heroes[0].hp, 36.3f),
          "Huskar Burning Spear rank4 2% max HP cost = 48.4 raw -> 36.3 magic");
    D2Modifier *sp = find_mod(&ext, 5, D2_MOD_HUSKAR_BURNING_SPEAR_DEBUFF);
    CHECK(sp != nullptr && sp->stacks == 1 &&
          nearf(sp->duration, 9.0f) && nearf(sp->tick_interval, 1.0f) &&
          nearf(sp->dot_dmg, 44.1f) && sp->dot_dmg_type == D2_DMG_MAGICAL,
          "Huskar Burning Spear rank4 stack 1: 16 + 0.5% of 5620 = 44.1/s");
    CHECK(find_mod(&ext, 0, D2_MOD_HUSKAR_BURNING_SPEAR_SELF) != nullptr,
          "Huskar Burning Spear self marker applied");
    d2_hero_huskar_cast(&env, &ext, nullptr, 0, 1, 400.0f, 0.0f, 5);
    D2Modifier *sp2 = find_mod(&ext, 5, D2_MOD_HUSKAR_BURNING_SPEAR_DEBUFF);
    CHECK(sp2 != nullptr && sp2->stacks == 2,
          "Huskar Burning Spear stacks to 2 on second hit");
    float pd = 0.0f, md = 0.0f, pu = 0.0f, hl = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 1.0f, &pd, &md, &pu, &hl);
    CHECK(nearf(md, 88.2f),
          "Huskar Burning Spear 2 stacks tick 88.2 magic per second");
    CHECK(nearf(d2_hero_huskar_burning_spear_tick_damage(4, 5620.0f), 44.1f) &&
          nearf(d2_hero_huskar_burning_spear_burn_damage(1), 4.0f) &&
          nearf(d2_hero_huskar_burning_spear_burn_damage(4), 16.0f) &&
          nearf(d2_hero_huskar_burning_spear_max_hp_pct(4), 0.5f) &&
          nearf(d2_hero_huskar_burning_spear_duration(4), 9.0f) &&
          nearf(d2_hero_huskar_burning_spear_health_cost_pct(4), 2.0f),
          "Huskar Burning Spear helper tables 4..16 / 0.5% / 9s / 2%");

    init_duel(&env, &ext, 400.0f, 25);
    ok = d2_hero_huskar_cast(&env, &ext, nullptr, 0, 2,
                             0.0f, 0.0f, -1);
    CHECK(ok == 1, "Huskar E Berserker's Blood cast succeeds");
    D2Modifier *bb = find_mod(&ext, 0, D2_MOD_HUSKAR_BERSERKERS_BLOOD);
    CHECK(bb != nullptr && nearf(bb->delta_as, 0.0f) &&
          nearf(bb->delta_mr, 0.0f),
          "Huskar Berserker's Blood at full HP gives 0 bonus");
    env.heroes[0].hp = 1210.0f;
    d2_hero_huskar_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    float k50 = (1.0f - 1210.0f / 2420.0f) / 0.90f;
    CHECK(nearf(d2_mod_aggregate(&ext.mods[0]).as, 320.0f * k50, 0.01f),
          "Huskar Berserker's Blood 50% HP gives 177.78 AS");
    CHECK(nearf(d2_mod_aggregate(&ext.mods[0]).mr, 0.30f * k50, 0.01f),
          "Huskar Berserker's Blood 50% HP gives 16.67% MR");
    env.heroes[0].hp = 242.0f;
    d2_hero_huskar_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(nearf(d2_mod_aggregate(&ext.mods[0]).as, 320.0f, 0.01f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).mr, 0.30f, 0.01f),
          "Huskar Berserker's Blood at 10% HP gives full 320 AS / 30% MR");
    CHECK(nearf(d2_hero_huskar_berserkers_blood_k(242.0f, 2420.0f), 1.0f) &&
          nearf(d2_hero_huskar_berserkers_blood_attack_speed(4, 242.0f, 2420.0f), 320.0f) &&
          nearf(d2_hero_huskar_berserkers_blood_mr_bonus(4, 242.0f, 2420.0f), 0.30f) &&
          nearf(d2_hero_huskar_berserkers_blood_mr_pct(4, 242.0f, 2420.0f), 30.0f) &&
          nearf(d2_hero_huskar_berserkers_blood_hp_regen_bonus(4, 242.0f, 2420.0f, 100.0f), 70.0f) &&
          nearf(d2_hero_huskar_berserkers_blood_max_attack_speed(1), 170.0f) &&
          nearf(d2_hero_huskar_berserkers_blood_max_health_regen_pct(4), 70.0f) &&
          nearf(d2_hero_huskar_berserkers_blood_max_magic_resist_pct(4), 30.0f),
          "Huskar Berserker's Blood helper tables 170..320 / 25..70% / 15..30%");

    init_duel(&env, &ext, 500.0f, 25);
    c_hp0 = env.heroes[0].hp;
    t_hp0 = env.heroes[5].hp;
    ok = d2_hero_huskar_cast(&env, &ext, nullptr, 0, 3,
                             500.0f, 0.0f, 5);
    CHECK(ok == 1, "Huskar R Life Break cast succeeds");
    CHECK(nearf(env.heroes[0].x, 445.0f, 0.01f) &&
          nearf(env.heroes[0].y, 0.0f, 0.01f),
          "Huskar Life Break leap lands 55u from target (live x=445)");
    CHECK(nearf(t_hp0 - env.heroes[5].hp, 1854.6f, 0.02f),
          "Huskar Life Break rank3 44% of current 5620 -> 1854.6 df (live)");
    CHECK(nearf(c_hp0 - env.heroes[0].hp, 798.6f, 0.02f),
          "Huskar Life Break rank3 self cost 44% hp -> 798.6 magic df");
    D2Modifier *lb = find_mod(&ext, 5, D2_MOD_HUSKAR_LIFE_BREAK_SLOW);
    CHECK(lb != nullptr && nearf(lb->duration, 5.0f) &&
          nearf(lb->delta_ms_pct, -0.60f) &&
          nearf(lb->delta_as, -140.0f) &&
          (lb->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
          "Huskar Life Break rank3 -60% MS / -140 AS 5s BKB-piercing");
    CHECK(nearf(env.heroes[5].slow_timer, 5.0f) &&
          nearf(env.heroes[5].slow_pct, 0.60f),
          "Huskar Life Break mirrors target slow timer/pct");
    CHECK(nearf(d2_hero_huskar_life_break_health_damage_pct(1), 32.0f) &&
          nearf(d2_hero_huskar_life_break_health_damage_pct(3), 44.0f) &&
          nearf(d2_hero_huskar_life_break_health_cost_pct(3), 44.0f) &&
          nearf(d2_hero_huskar_life_break_slow_ms_pct(3), 60.0f) &&
          nearf(d2_hero_huskar_life_break_slow_as(3), 140.0f) &&
          nearf(d2_hero_huskar_life_break_duration(3), 5.0f) &&
          nearf(d2_hero_huskar_life_break_charge_speed(), 1200.0f) &&
          nearf(d2_hero_huskar_blood_magic_mana_cost(3), 0.0f),
          "Huskar Life Break helper tables 32..44% / 60..140 AS / 3..5s");

    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_huskar_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(nearf(5620.0f - env.heroes[5].hp, 1854.6f, 0.02f) &&
          find_mod(&ext, 5, D2_MOD_HUSKAR_LIFE_BREAK_SLOW) != nullptr,
          "Huskar Life Break BKB-piercing nuke + slow still apply");
}

/* ===================== Night Stalker (60) ===================== */
static void test_night_stalker() {
    D2EnvState env;
    D2HeroExtState ext;

    init_duel(&env, &ext, 475.0f, 25);
    int ok = d2_hero_night_stalker_cast(&env, &ext, nullptr, 0, 0,
                                        475.0f, 0.0f, 5);
    CHECK(ok == 1, "Night Stalker Q Void cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 240.0f),
          "Night Stalker Void rank4 320 magic -> 240 df (live)");
    D2Modifier *vm = find_mod(&ext, 5, D2_MOD_NIGHT_STALKER_VOID);
    CHECK(vm != nullptr && nearf(vm->duration, 1.25f) &&
          nearf(vm->delta_ms_pct, -0.50f) && nearf(vm->delta_as, -50.0f),
          "Night Stalker Void day slow 1.25s / -50% MS / -50 AS (live)");
    CHECK(nearf(env.heroes[5].stun_timer, 0.0f) &&
          find_mod(&ext, 5, D2_MOD_NIGHT_STALKER_VOID_STUN) == nullptr,
          "Night Stalker Void has no daytime stun");
    CHECK(nearf(d2_hero_night_stalker_void_damage(1), 80.0f) &&
          nearf(d2_hero_night_stalker_void_damage(4), 320.0f) &&
          nearf(d2_hero_night_stalker_void_slow_pct(4), 50.0f) &&
          nearf(d2_hero_night_stalker_void_as_slow(4), 50.0f) &&
          nearf(d2_hero_night_stalker_void_duration_day(4), 1.25f) &&
          nearf(d2_hero_night_stalker_void_duration_night(1), 1.6f) &&
          nearf(d2_hero_night_stalker_void_duration_night(4), 3.4f) &&
          nearf(d2_hero_night_stalker_void_mini_stun(), 2.0f * D2_DT),
          "Night Stalker Void helper tables 80..320 / 1.25..3.4s / -50%");

    init_duel(&env, &ext, 475.0f, 25);
    ok = d2_hero_night_stalker_cast(&env, &ext, nullptr, 0, 3,
                                    0.0f, 0.0f, -1);
    CHECK(ok == 1, "Night Stalker R Darkness cast succeeds");
    D2Modifier *dk = find_mod(&ext, 0, D2_MOD_NIGHT_STALKER_DARKNESS);
    CHECK(dk != nullptr && nearf(dk->duration, 30.0f) &&
          nearf(dk->delta_dmg, 150.0f) &&
          (dk->state_mask & D2_STATE_PHASED) != 0u,
          "Night Stalker Darkness rank3 30s +150 damage + flying phase");
    D2Modifier *hn = find_mod(&ext, 0, D2_MOD_NIGHT_STALKER_HUNTER_NIGHT);
    CHECK(hn != nullptr && nearf(hn->delta_ms_pct, 0.44f) &&
          nearf(hn->delta_as, 98.0f),
          "Night Stalker lvl30 night Hunter in the Night +44% MS / +98 AS");
    CHECK(nearf(d2_mod_aggregate(&ext.mods[0]).ms_pct, 0.44f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).as, 98.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 150.0f),
          "Night Stalker Darkness aggregate night stats +150 dmg");
    CHECK(nearf(d2_hero_night_stalker_hunter_ms_pct(30), 44.0f) &&
          nearf(d2_hero_night_stalker_hunter_ms_pct(1), 24.0f) &&
          nearf(d2_hero_night_stalker_hunter_as_bonus(30), 98.0f) &&
          nearf(d2_hero_night_stalker_darkness_bonus_damage(1), 50.0f) &&
          nearf(d2_hero_night_stalker_darkness_bonus_damage(3), 150.0f) &&
          nearf(d2_hero_night_stalker_darkness_duration(1), 30.0f),
          "Night Stalker Hunter/Darkness helper tables 24..44% / 38..98 AS");

    d2_hero_night_stalker_cast(&env, &ext, nullptr, 0, 0, 475.0f, 0.0f, 5);
    D2Modifier *vn = find_mod(&ext, 5, D2_MOD_NIGHT_STALKER_VOID);
    CHECK(nearf(5620.0f - env.heroes[5].hp, 240.0f) &&
          vn != nullptr && nearf(vn->duration, 3.4f),
          "Night Stalker Void at night lasts 3.4s (rank4 live)");
    CHECK(nearf(env.heroes[5].stun_timer, 2.0f * D2_DT, 0.001f) &&
          find_mod(&ext, 5, D2_MOD_NIGHT_STALKER_VOID_STUN) != nullptr,
          "Night Stalker Void at night applies 2-tick mini-stun");

    init_duel(&env, &ext, 200.0f, 25);
    add_enemy(&env, 6, 400.0f, 0.0f);
    ok = d2_hero_night_stalker_cast(&env, &ext, nullptr, 0, 1,
                                    0.0f, 0.0f, -1);
    CHECK(ok == 1, "Night Stalker W Crippling Fear cast succeeds");
    D2Modifier *fa = find_mod(&ext, 0, D2_MOD_NIGHT_STALKER_FEAR_AURA);
    CHECK(fa != nullptr && nearf(fa->duration, 3.0f),
          "Night Stalker Crippling Fear day aura duration 3s");
    D2Modifier *fs = find_mod(&ext, 5, D2_MOD_NIGHT_STALKER_FEAR_DEBUFF);
    CHECK(fs != nullptr && nearf(fs->duration, 0.5f) &&
          (fs->state_mask & D2_STATE_SILENCED) != 0u,
          "Night Stalker Crippling Fear initial 0.5s silence debuff");
    CHECK(nearf(env.heroes[5].silence_timer, 0.5f) &&
          find_mod(&ext, 6, D2_MOD_NIGHT_STALKER_FEAR_DEBUFF) == nullptr,
          "Night Stalker Crippling Fear silences only enemies in 350u");
    D2Thinker *ft = find_thinker(&ext, D2_FX_NIGHT_STALKER_FEAR);
    CHECK(ft != nullptr && nearf(ft->radius, 350.0f) &&
          nearf(ft->duration, 3.0f) && nearf(ft->interval, 0.1f) &&
          nearf(ft->dmg, 4.0f) && ft->dmg_type == D2_DMG_MAGICAL &&
          nearf(ft->apply_mod_dur, 0.5f) &&
          (ft->apply_state_mask & D2_STATE_SILENCED) != 0u,
          "Night Stalker Crippling Fear thinker 350u / 0.1s / 4 dmg (40 DPS)");
    CHECK(nearf(d2_hero_night_stalker_fear_dps(1), 25.0f) &&
          nearf(d2_hero_night_stalker_fear_dps(4), 40.0f) &&
          nearf(d2_hero_night_stalker_fear_duration_day(4), 3.0f) &&
          nearf(d2_hero_night_stalker_fear_duration_night(1), 4.5f) &&
          nearf(d2_hero_night_stalker_fear_duration_night(4), 6.0f) &&
          nearf(d2_hero_night_stalker_fear_radius(4), 350.0f) &&
          nearf(d2_hero_night_stalker_fear_tick_rate(4), 0.1f) &&
          nearf(d2_hero_night_stalker_fear_tick_damage(4), 4.0f) &&
          nearf(d2_hero_night_stalker_fear_linger(), 0.5f),
          "Night Stalker Crippling Fear helper tables 25..40 / 3..6s");

    init_duel(&env, &ext, 150.0f, 25);
    ok = d2_hero_night_stalker_cast(&env, &ext, nullptr, 0, 2,
                                    0.0f, 0.0f, -1);
    CHECK(ok == 1, "Night Stalker E Midnight Feast cast succeeds");
    CHECK(find_mod(&ext, 0, D2_MOD_NIGHT_STALKER_MIDNIGHT_FEAST) != nullptr &&
          find_mod(&ext, 0, D2_MOD_NIGHT_STALKER_HUNTER_NIGHT) != nullptr,
          "Night Stalker Midnight Feast + Hunter passive markers applied");
    env.heroes[0].hp = 1000.0f;
    CHECK(nearf(d2_hero_night_stalker_midnight_feast_attack(&env, &ext, 0, 1), 24.0f) &&
          nearf(env.heroes[0].hp, 1024.0f),
          "Night Stalker Midnight Feast heals 24 on hero attack");
    CHECK(nearf(d2_hero_night_stalker_midnight_feast_attack(&env, &ext, 0, 0), 14.4f) &&
          nearf(env.heroes[0].hp, 1038.4f),
          "Night Stalker Midnight Feast heals 60% (14.4) on creep attack");
    CHECK(nearf(d2_hero_night_stalker_midnight_feast_heal(4), 24.0f) &&
          nearf(d2_hero_night_stalker_midnight_feast_heal(1), 12.0f) &&
          nearf(d2_hero_night_stalker_midnight_feast_mana(4), 16.0f) &&
          nearf(d2_hero_night_stalker_midnight_feast_cooldown(1), 39.0f) &&
          nearf(d2_hero_night_stalker_midnight_feast_cooldown(4), 30.0f),
          "Night Stalker Midnight Feast helper tables 12..24 / 39..30s");

    init_duel(&env, &ext, 150.0f, 25);
    env.tick = 10000;
    CHECK(d2_hero_night_stalker_is_night(&env, &ext, 0) == 1,
          "Night Stalker is_night detects night cycle tick 10000");
    d2_hero_night_stalker_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    D2Modifier *hn2 = find_mod(&ext, 0, D2_MOD_NIGHT_STALKER_HUNTER_NIGHT);
    CHECK(hn2 != nullptr && nearf(hn2->delta_ms_pct, 0.44f) &&
          nearf(hn2->delta_as, 98.0f),
          "Night Stalker Hunter passive activates night MS/AS at night");
    d2_hero_night_stalker_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    D2Modifier *fa2 = find_mod(&ext, 0, D2_MOD_NIGHT_STALKER_FEAR_AURA);
    D2Thinker *ft2 = find_thinker(&ext, D2_FX_NIGHT_STALKER_FEAR);
    CHECK(fa2 != nullptr && nearf(fa2->duration, 6.0f) &&
          ft2 != nullptr && nearf(ft2->duration, 6.0f),
          "Night Stalker Crippling Fear at night lasts 6s (rank4)");
}

int main() {
    test_dark_seer();
    test_clinkz();
    test_omniknight();
    test_enchantress();
    test_huskar();
    test_night_stalker();
    std::printf("[test_wave3b_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
