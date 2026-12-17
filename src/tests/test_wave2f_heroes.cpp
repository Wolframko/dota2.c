#include "heroes/hero_luna.cuh"
#include "heroes/hero_gyrocopter.cuh"
#include "heroes/hero_medusa.cuh"
#include "heroes/hero_chaos_knight.cuh"
#include "heroes/hero_skeleton_king.cuh"
#include "heroes/hero_terrorblade.cuh"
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
    t->alive = 1; t->team = 1; t->x = dummy_x; t->y = 0.0f; t->z = 0.0f;
    t->level = 1; t->max_hp = 5620.0f; t->hp = 5620.0f;
    t->max_mp = 5000.0f; t->mp = 5000.0f;
    t->move_speed = 270.0f; t->magic_resist = (float)dummy_mr_pct / 100.0f;
    t->armor = 0.0f; t->base_dmg = 0.0f;
}

static void add_enemy(D2EnvState *env, int slot, float x, float y,
                      float max_hp = 5620.0f) {
    D2Hero *e = &env->heroes[slot];
    e->alive = 1; e->team = 1; e->x = x; e->y = y;
    e->level = 1; e->max_hp = max_hp; e->hp = max_hp;
    e->max_mp = 5000.0f; e->mp = 5000.0f;
    e->move_speed = 270.0f; e->magic_resist = 0.25f;
    e->armor = 0.0f; e->base_dmg = 0.0f;
}

static D2Modifier *find_mod(D2HeroExtState *ext, int hero, uint16_t mod_id) {
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == mod_id) return m;
    }
    return nullptr;
}

static int count_mod(D2HeroExtState *ext, int hero, uint16_t mod_id) {
    int n = 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == mod_id) ++n;
    }
    return n;
}

static D2Thinker *find_thinker_effect(D2HeroExtState *ext, uint16_t effect_id) {
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        D2Thinker *t = &ext->thinkers[i];
        if (t->active && t->effect_id == effect_id) return t;
    }
    return nullptr;
}

static int count_thinker_effect(D2HeroExtState *ext, uint16_t effect_id) {
    int n = 0;
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        const D2Thinker *t = &ext->thinkers[i];
        if (t->active && t->effect_id == effect_id) ++n;
    }
    return n;
}

/* ===================== Luna (48) ===================== */
static void test_luna() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Lucent Beam rank4: 300 raw -> 225 df + 0.6s mini-stun */
    init_duel(&env, &ext, 48, 500.0f, 25);
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_luna_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Luna Q cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 225.0f, 0.01f),
          "Luna Lucent Beam rank4 = 225.0 df (live 300 magic)");
    D2Modifier *st = find_mod(&ext, 5, D2_MOD_LUNA_LUCENT_BEAM_STUN);
    CHECK(st != nullptr && nearf(st->duration, 0.6f) &&
          (st->state_mask & D2_STATE_STUNNED) != 0u,
          "Luna Lucent Beam 0.6s mini-stun modifier");
    CHECK(nearf(env.heroes[5].stun_timer, 0.6f),
          "Luna Lucent Beam mirrors stun_timer 0.6s");
    CHECK(nearf(d2_hero_luna_lucent_beam_damage(1), 75.0f) &&
          nearf(d2_hero_luna_lucent_beam_damage(2), 150.0f) &&
          nearf(d2_hero_luna_lucent_beam_damage(3), 225.0f) &&
          nearf(d2_hero_luna_lucent_beam_damage(4), 300.0f) &&
          nearf(d2_hero_luna_lucent_beam_stun(1), 0.6f) &&
          nearf(d2_hero_luna_lucent_beam_range(), 800.0f),
          "Luna Lucent Beam rank table + 800 range");

    init_duel(&env, &ext, 48, 900.0f, 25);
    float far_hp = env.heroes[5].hp;
    ok = d2_hero_luna_cast(&env, &ext, nullptr, 0, 0, 900.0f, 0.0f, 5);
    CHECK(ok == 0 && nearf(env.heroes[5].hp, far_hp),
          "Luna Lucent Beam rejects target outside 800 range");

    /* W Lunar Orbit rank4: 8s self reduction + physical AoE thinker */
    init_duel(&env, &ext, 48, 200.0f, 25);
    env.heroes[0].base_dmg = 159.0f;
    ok = d2_hero_luna_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Luna W cast succeeds");
    D2Modifier *orb = find_mod(&ext, 0, D2_MOD_LUNA_LUNAR_ORBIT);
    CHECK(orb != nullptr && nearf(orb->duration, 8.0f) &&
          d2_hero_luna_lunar_orbit_active(&ext, 0),
          "Luna Lunar Orbit rank4 self buff 8s");
    D2Thinker *oth = find_thinker_effect(&ext, D2_FX_LUNA_ORBIT);
    CHECK(oth != nullptr, "Luna Lunar Orbit spawns D2Thinker");
    if (oth) {
        CHECK(nearf(oth->radius, 425.0f) &&
              nearf(oth->duration, 8.0f) &&
              nearf(oth->interval, 0.75f) &&
              nearf(oth->dmg, 87.7f, 0.01f) &&
              oth->dmg_type == D2_DMG_PHYSICAL &&
              nearf(oth->x, 0.0f) && nearf(oth->y, 0.0f),
              "Luna Lunar Orbit 425u, 8s, 0.75s, 40+30% of 159=87.7 physical");
    }
    CHECK(nearf(d2_hero_luna_lunar_orbit_duration(1), 5.0f) &&
          nearf(d2_hero_luna_lunar_orbit_duration(2), 6.0f) &&
          nearf(d2_hero_luna_lunar_orbit_duration(3), 7.0f) &&
          nearf(d2_hero_luna_lunar_orbit_collision_damage(1), 28.0f) &&
          nearf(d2_hero_luna_lunar_orbit_collision_damage(4), 40.0f) &&
          nearf(d2_hero_luna_lunar_orbit_damage_reduction(1), 0.08f) &&
          nearf(d2_hero_luna_lunar_orbit_damage_reduction(4), 0.20f),
          "Luna Lunar Orbit rank tables");
    CHECK(nearf(d2_hero_luna_lunar_orbit_hit_damage(4, 159.0f), 87.7f, 0.01f) &&
          nearf(d2_hero_luna_lunar_orbit_mitigate(&ext, 0, 4, 100.0f), 80.0f) &&
          nearf(d2_hero_luna_lunar_orbit_radius(), 425.0f) &&
          nearf(d2_hero_luna_lunar_orbit_movement_radius(), 225.0f) &&
          nearf(d2_hero_luna_lunar_orbit_hit_radius(), 200.0f) &&
          nearf(d2_hero_luna_lunar_orbit_speed(), 160.0f),
          "Luna Lunar Orbit hit + 20% damage reduction helpers");

    /* E Lunar Blessing: lvl30 self +60 dmg, ally +30 dmg within 1200, +250 night vision */
    init_duel(&env, &ext, 48, 500.0f, 25);
    env.heroes[0].base_dmg = 159.0f;
    D2Hero *ally = &env.heroes[1];
    ally->alive = 1; ally->team = 0; ally->x = 500.0f; ally->y = 0.0f;
    ally->level = 30; ally->max_hp = 2020.0f; ally->hp = 2020.0f;
    D2Hero *ally_far = &env.heroes[2];
    ally_far->alive = 1; ally_far->team = 0; ally_far->x = 1300.0f; ally_far->y = 0.0f;
    ally_far->level = 30; ally_far->max_hp = 2020.0f; ally_far->hp = 2020.0f;
    ok = d2_hero_luna_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Luna E cast succeeds");
    D2Modifier *self_bless = find_mod(&ext, 0, D2_MOD_LUNA_LUNAR_BLESSING);
    CHECK(self_bless != nullptr && nearf(self_bless->delta_dmg, 60.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 60.0f),
          "Luna Lunar Blessing self +2/level = +60 at lvl30");
    D2Modifier *ally_bless = find_mod(&ext, 1, D2_MOD_LUNA_LUNAR_BLESSING_AURA);
    CHECK(ally_bless != nullptr && nearf(ally_bless->delta_dmg, 30.0f) &&
          nearf(ally_bless->duration, 0.5f) &&
          nearf(d2_mod_aggregate(&ext.mods[1]).dmg, 30.0f),
          "Luna Lunar Blessing ally +1/level = +30 within 1200");
    CHECK(find_mod(&ext, 2, D2_MOD_LUNA_LUNAR_BLESSING_AURA) == nullptr,
          "Luna Lunar Blessing skips ally outside 1200");
    CHECK(nearf(d2_hero_luna_lunar_blessing_self_damage(30), 60.0f) &&
          nearf(d2_hero_luna_lunar_blessing_ally_damage(30), 30.0f) &&
          nearf(d2_hero_luna_lunar_blessing_night_vision(), 250.0f) &&
          nearf(d2_hero_luna_lunar_blessing_radius(), 1200.0f),
          "Luna Lunar Blessing helper tables");

    /* R Eclipse rank3: 6s periodic AoE magic thinker, dmg = Q rank4 300 */
    init_duel(&env, &ext, 48, 300.0f, 25);
    ext.ability_lvl[0][0] = 4;
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_luna_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Luna R cast succeeds");
    D2Thinker *ecl = find_thinker_effect(&ext, D2_FX_LUNA_ECLIPSE);
    CHECK(ecl != nullptr, "Luna Eclipse spawns D2Thinker");
    if (ecl) {
        CHECK(nearf(ecl->radius, 675.0f) &&
              nearf(ecl->duration, 6.0f) &&
              nearf(ecl->interval, 0.6f) &&
              nearf(ecl->delay, 0.0f) &&
              nearf(ecl->dmg, 300.0f) &&
              ecl->dmg_type == D2_DMG_MAGICAL &&
              ecl->pierces_bkb == 0u,
              "Luna Eclipse 675u, 6s, 0.6s, 300 magic (Lucent rank4)");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, ecl->dmg,
                                              ecl->dmg_type, ecl->pierces_bkb);
        CHECK(nearf(dealt, 225.0f, 0.01f),
              "Luna Eclipse beam = 225.0 df on 25% MR dummy");
    }
    D2Modifier *em = find_mod(&ext, 0, D2_MOD_LUNA_ECLIPSE);
    CHECK(em != nullptr && nearf(em->duration, 6.0f),
          "Luna Eclipse self marker 6s");
    CHECK(nearf(d2_hero_luna_eclipse_duration(1), 2.4f) &&
          nearf(d2_hero_luna_eclipse_duration(2), 4.2f) &&
          nearf(d2_hero_luna_eclipse_interval(), 0.6f) &&
          nearf(d2_hero_luna_eclipse_radius(), 675.0f) &&
          d2_hero_luna_eclipse_beams(1) == 6 &&
          d2_hero_luna_eclipse_beams(2) == 9 &&
          d2_hero_luna_eclipse_beams(3) == 12 &&
          d2_hero_luna_eclipse_hit_count() == 5 &&
          nearf(d2_hero_luna_eclipse_beam_damage(&env, &ext, 0), 300.0f),
          "Luna Eclipse rank helpers + beam damage from Q rank");
}

/* ===================== Gyrocopter (72) ===================== */
static void test_gyrocopter() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Rocket Barrage rank4: periodic 26 magic every 0.1s for 3s in 400u */
    init_duel(&env, &ext, 72, 200.0f, 25);
    int ok = d2_hero_gyrocopter_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Gyrocopter Q cast succeeds");
    D2Thinker *rb = find_thinker_effect(&ext, D2_FX_GYRO_ROCKET_BARRAGE);
    CHECK(rb != nullptr, "Gyrocopter Rocket Barrage spawns D2Thinker");
    if (rb) {
        CHECK(nearf(rb->radius, 400.0f) &&
              nearf(rb->duration, 3.0f) &&
              nearf(rb->interval, 0.1f) &&
              nearf(rb->delay, 0.0f) &&
              nearf(rb->dmg, 26.0f) &&
              rb->dmg_type == D2_DMG_MAGICAL &&
              rb->pierces_bkb == 0u,
              "Gyrocopter Rocket Barrage 400u, 3s, 0.1s, 26 magic");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, rb->dmg,
                                              rb->dmg_type, rb->pierces_bkb);
        CHECK(nearf(dealt, 19.5f, 0.01f),
              "Gyrocopter Rocket Barrage rocket = 19.5 df (live)");
    }
    CHECK(nearf(d2_hero_gyrocopter_rocket_barrage_damage(1), 8.0f) &&
          nearf(d2_hero_gyrocopter_rocket_barrage_damage(2), 14.0f) &&
          nearf(d2_hero_gyrocopter_rocket_barrage_damage(3), 20.0f) &&
          nearf(d2_hero_gyrocopter_rocket_barrage_duration(), 3.0f) &&
          nearf(d2_hero_gyrocopter_rocket_barrage_radius(), 400.0f) &&
          nearf(d2_hero_gyrocopter_rocket_barrage_interval(), 0.1f),
          "Gyrocopter Rocket Barrage rank tables");

    /* W Homing Missile rank4: 360 magic + 2.5s stun after 2.5s + 500u/500 */
    init_duel(&env, &ext, 72, 500.0f, 25);
    ok = d2_hero_gyrocopter_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Gyrocopter W cast succeeds");
    D2Thinker *hm = find_thinker_effect(&ext, D2_FX_GYRO_HOMING_MISSILE);
    CHECK(hm != nullptr, "Gyrocopter Homing Missile spawns D2Thinker");
    if (hm) {
        CHECK(nearf(hm->x, 500.0f) && nearf(hm->y, 0.0f) &&
              nearf(hm->delay, 3.5f) &&
              nearf(hm->dmg, 360.0f) &&
              hm->dmg_type == D2_DMG_MAGICAL &&
              nearf(hm->apply_mod_dur, 2.5f) &&
              hm->apply_mod_id == D2_MOD_GYRO_HOMING_STUN &&
              (hm->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Gyrocopter Homing Missile delay 3.5s, 360 magic, 2.5s stun");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, hm->dmg,
                                              hm->dmg_type, hm->pierces_bkb);
        CHECK(nearf(dealt, 270.0f, 0.01f),
              "Gyrocopter Homing Missile = 270.0 df (live)");
        D2Modifier st{};
        st.mod_id = hm->apply_mod_id;
        st.caster_slot = 0;
        st.flags = hm->apply_mod_flags;
        st.duration = hm->apply_mod_dur;
        st.state_mask = hm->apply_state_mask;
        d2_hc_apply_mod(&env, &ext, 5, &st);
        CHECK(nearf(env.heroes[5].stun_timer, 2.5f) &&
              find_mod(&ext, 5, D2_MOD_GYRO_HOMING_STUN) != nullptr,
              "Gyrocopter Homing Missile applies 2.5s stun");
    }
    CHECK(nearf(d2_hero_gyrocopter_homing_missile_damage(1), 90.0f) &&
          nearf(d2_hero_gyrocopter_homing_missile_damage(4), 360.0f) &&
          nearf(d2_hero_gyrocopter_homing_missile_stun(1), 1.3f) &&
          nearf(d2_hero_gyrocopter_homing_missile_stun(2), 1.7f) &&
          nearf(d2_hero_gyrocopter_homing_missile_stun(3), 2.1f) &&
          nearf(d2_hero_gyrocopter_homing_missile_delay(500.0f), 3.5f) &&
          nearf(d2_hero_gyrocopter_homing_missile_range(), 1050.0f) &&
          nearf(d2_hero_gyrocopter_homing_missile_pre_flight(), 2.5f) &&
          nearf(d2_hero_gyrocopter_homing_missile_speed(), 500.0f) &&
          nearf(d2_hero_gyrocopter_homing_missile_max_distance(), 1500.0f),
          "Gyrocopter Homing Missile rank tables + delay formula");

    /* E Flak Cannon rank4: 7 charges, 12s, 50% attack damage around target */
    init_duel(&env, &ext, 72, 500.0f, 25);
    env.heroes[5].hp = 50000.0f; env.heroes[5].max_hp = 50000.0f;
    add_enemy(&env, 6, 800.0f, 0.0f, 50000.0f);
    add_enemy(&env, 7, 1700.0f, 0.0f, 50000.0f);
    ok = d2_hero_gyrocopter_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Gyrocopter E cast succeeds");
    D2Modifier *flak = find_mod(&ext, 0, D2_MOD_GYRO_FLAK_CANNON);
    CHECK(flak != nullptr && flak->stacks == 7 && flak->max_stacks == 7 &&
          nearf(flak->duration, 12.0f) &&
          d2_hero_gyrocopter_flak_cannon_active(&ext, 0),
          "Gyrocopter Flak Cannon rank4 7 charges, 12s buff");
    float e6_hp0 = env.heroes[6].hp;
    float e7_hp0 = env.heroes[7].hp;
    int hits = d2_hero_gyrocopter_flak_cannon_attack(&env, &ext, 0, 5,
                                                     0.0f, 0.0f, 200.0f);
    CHECK(hits == 1 && nearf(e6_hp0 - env.heroes[6].hp, 100.0f, 0.01f) &&
          nearf(env.heroes[7].hp, e7_hp0),
          "Gyrocopter Flak Cannon hits within 1050u at 50% physical");
    CHECK(flak != nullptr && flak->stacks == 6,
          "Gyrocopter Flak Cannon consumes one charge");
    for (int k = 0; k < 6; ++k) {
        d2_hero_gyrocopter_flak_cannon_attack(&env, &ext, 0, 5, 0.0f, 0.0f, 200.0f);
    }
    CHECK(!d2_hero_gyrocopter_flak_cannon_active(&ext, 0) &&
          d2_hero_gyrocopter_flak_cannon_attack(&env, &ext, 0, 5, 0.0f, 0.0f, 200.0f) == 0,
          "Gyrocopter Flak Cannon expires after all 7 charges");
    CHECK(d2_hero_gyrocopter_flak_cannon_max_attacks(1) == 4 &&
          d2_hero_gyrocopter_flak_cannon_max_attacks(2) == 5 &&
          d2_hero_gyrocopter_flak_cannon_max_attacks(3) == 6 &&
          nearf(d2_hero_gyrocopter_flak_cannon_duration(), 12.0f) &&
          nearf(d2_hero_gyrocopter_flak_cannon_radius(), 1050.0f) &&
          nearf(d2_hero_gyrocopter_flak_cannon_effectiveness(), 0.50f) &&
          nearf(d2_hero_gyrocopter_flak_cannon_projectile_speed(), 800.0f) &&
          nearf(d2_hero_gyrocopter_flak_cannon_secondary_damage(200.0f), 100.0f),
          "Gyrocopter Flak Cannon rank helpers");

    /* R Call Down rank3: 2 delayed 500 magic strikes in 425u + -60% slow 4s */
    init_duel(&env, &ext, 72, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_gyrocopter_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Gyrocopter R cast succeeds");
    CHECK(count_thinker_effect(&ext, D2_FX_GYRO_CALL_DOWN) == 2,
          "Gyrocopter Call Down spawns 2 D2Thinker strikes");
    D2Thinker *cd0 = nullptr;
    D2Thinker *cd1 = nullptr;
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        D2Thinker *t = &ext.thinkers[i];
        if (t->active && t->effect_id == D2_FX_GYRO_CALL_DOWN) {
            if (!cd0) cd0 = t;
            else if (!cd1) cd1 = t;
        }
    }
    CHECK(cd0 != nullptr && cd1 != nullptr, "Gyrocopter Call Down thinkers locatable");
    if (cd0 && cd1) {
        float da = cd0->delay < cd1->delay ? cd0->delay : cd1->delay;
        float db = cd0->delay > cd1->delay ? cd0->delay : cd1->delay;
        CHECK(nearf(da, 2.0f) && nearf(db, 3.0f),
              "Gyrocopter Call Down delays 2.0s and 3.0s");
        CHECK(nearf(cd0->x, 500.0f) && nearf(cd0->y, 0.0f) &&
              nearf(cd0->radius, 425.0f) &&
              nearf(cd0->dmg, 500.0f) &&
              cd0->dmg_type == D2_DMG_MAGICAL &&
              cd0->apply_mod_id == D2_MOD_GYRO_CALL_DOWN_SLOW &&
              nearf(cd0->apply_mod_dur, 4.0f) &&
              nearf(cd0->apply_ms_pct, -0.60f),
              "Gyrocopter Call Down 425u, 500 magic, 4s -60% slow");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, cd0->dmg,
                                              cd0->dmg_type, cd0->pierces_bkb);
        CHECK(nearf(dealt, 375.0f, 0.01f),
              "Gyrocopter Call Down rank3 = 375.0 df (live)");
        D2Modifier slow{};
        slow.mod_id = cd0->apply_mod_id;
        slow.caster_slot = 0;
        slow.flags = cd0->apply_mod_flags;
        slow.duration = cd0->apply_mod_dur;
        slow.delta_ms_pct = cd0->apply_ms_pct;
        d2_hc_apply_mod(&env, &ext, 5, &slow);
        CHECK(nearf(env.heroes[5].slow_pct, 0.60f) &&
              nearf(env.heroes[5].slow_timer, 4.0f),
              "Gyrocopter Call Down applies 60% slow for 4s");
    }
    CHECK(nearf(d2_hero_gyrocopter_call_down_damage(1), 200.0f) &&
          nearf(d2_hero_gyrocopter_call_down_damage(2), 350.0f) &&
          d2_hero_gyrocopter_call_down_strikes() == 2 &&
          nearf(d2_hero_gyrocopter_call_down_radius(), 425.0f) &&
          nearf(d2_hero_gyrocopter_call_down_slow_pct(), 0.60f) &&
          nearf(d2_hero_gyrocopter_call_down_slow_duration(), 4.0f) &&
          nearf(d2_hero_gyrocopter_call_down_first_delay(), 2.0f) &&
          nearf(d2_hero_gyrocopter_call_down_second_delay(), 3.0f) &&
          nearf(d2_hero_gyrocopter_call_down_range(), 1000.0f),
          "Gyrocopter Call Down rank helpers");

    init_duel(&env, &ext, 72, 0.0f, 25);
    ext.ability_lvl[0][3] = 3;
    d2_hero_gyrocopter_cast(&env, &ext, nullptr, 0, 3, 5000.0f, 0.0f, -1);
    D2Thinker *clamped = find_thinker_effect(&ext, D2_FX_GYRO_CALL_DOWN);
    CHECK(clamped != nullptr && nearf(clamped->x, 1000.0f) && nearf(clamped->y, 0.0f),
          "Gyrocopter Call Down clamps cast point to 1000 range");
}

/* ===================== Medusa (94) ===================== */
static void test_medusa() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Split Shot toggle: 4 arrows, 50..80% damage, +150 range */
    init_duel(&env, &ext, 94, 200.0f, 25);
    int ok = d2_hero_medusa_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Medusa Q cast succeeds");
    D2Modifier *ss = find_mod(&ext, 0, D2_MOD_MEDUSA_SPLIT_SHOT);
    CHECK(ss != nullptr && ss->stacks == 4 && nearf(ss->duration, -1.0f) &&
          d2_hero_medusa_split_shot_active(&ext, 0),
          "Medusa Split Shot toggles on with 4 arrows");
    ok = d2_hero_medusa_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && !d2_hero_medusa_split_shot_active(&ext, 0),
          "Medusa Split Shot toggles off on second cast");
    CHECK(d2_hero_medusa_split_shot_arrow_count(1) == 4 &&
          nearf(d2_hero_medusa_split_shot_damage_pct(1), 0.50f) &&
          nearf(d2_hero_medusa_split_shot_damage_pct(2), 0.60f) &&
          nearf(d2_hero_medusa_split_shot_damage_pct(3), 0.70f) &&
          nearf(d2_hero_medusa_split_shot_damage_pct(4), 0.80f) &&
          nearf(d2_hero_medusa_split_shot_bonus_range(), 150.0f) &&
          nearf(d2_hero_medusa_split_shot_secondary_damage(4, 100.0f), 80.0f),
          "Medusa Split Shot rank helpers");

    /* W Mystic Snake rank4: 240 magic, 6 jumps, 25% scale, 15% mana steal, slow */
    init_duel(&env, &ext, 94, 500.0f, 25);
    add_enemy(&env, 6, 800.0f, 0.0f);
    env.heroes[0].max_mp = 2000.0f; env.heroes[0].mp = 1000.0f;
    env.heroes[5].mp = 500.0f;
    env.heroes[6].mp = 400.0f;
    float h5 = env.heroes[5].hp;
    float h6 = env.heroes[6].hp;
    ok = d2_hero_medusa_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Medusa W cast succeeds");
    CHECK(nearf(h5 - env.heroes[5].hp, 180.0f, 0.01f),
          "Medusa Mystic Snake first hit rank4 = 180.0 df");
    CHECK(nearf(h6 - env.heroes[6].hp, 135.0f, 0.01f),
          "Medusa Mystic Snake second bounce = 240*0.75*0.75 = 135 df");
    CHECK(nearf(env.heroes[0].mp, 1000.0f + 180.0f * 0.15f + 135.0f * 0.15f, 0.01f),
          "Medusa Mystic Snake steals 15% of damage dealt as mana");
    CHECK(nearf(env.heroes[5].mp, 500.0f - 180.0f * 0.15f, 0.01f) &&
          nearf(env.heroes[6].mp, 400.0f - 135.0f * 0.15f, 0.01f),
          "Medusa Mystic Snake drains target mana");
    D2Modifier *s5 = find_mod(&ext, 5, D2_MOD_MEDUSA_SNAKE_SLOW);
    D2Modifier *s6 = find_mod(&ext, 6, D2_MOD_MEDUSA_SNAKE_SLOW);
    CHECK(s5 != nullptr && s6 != nullptr &&
          nearf(s5->duration, 2.0f) && nearf(s5->delta_ms_pct, -0.30f) &&
          nearf(s6->duration, 2.0f) && nearf(s6->delta_ms_pct, -0.30f),
          "Medusa Mystic Snake 30% slow for 2s on both targets");
    CHECK(nearf(d2_hero_medusa_mystic_snake_damage(1), 90.0f) &&
          nearf(d2_hero_medusa_mystic_snake_damage(2), 140.0f) &&
          nearf(d2_hero_medusa_mystic_snake_damage(3), 190.0f) &&
          d2_hero_medusa_mystic_snake_jumps(1) == 3 &&
          d2_hero_medusa_mystic_snake_jumps(2) == 4 &&
          d2_hero_medusa_mystic_snake_jumps(3) == 5 &&
          nearf(d2_hero_medusa_mystic_snake_scale(), 0.25f) &&
          nearf(d2_hero_medusa_mystic_snake_mana_steal_pct(), 0.15f) &&
          nearf(d2_hero_medusa_mystic_snake_radius(), 450.0f) &&
          nearf(d2_hero_medusa_mystic_snake_cast_range(), 750.0f) &&
          nearf(d2_hero_medusa_mystic_snake_slow_pct(), 0.30f) &&
          nearf(d2_hero_medusa_mystic_snake_jump_damage(4, 1), 180.0f) &&
          nearf(d2_hero_medusa_mystic_snake_jump_damage(4, 2), 135.0f),
          "Medusa Mystic Snake rank helpers + 25% scale");

    /* E Mana Shield: 98% absorbed at 2.1 damage per mana */
    init_duel(&env, &ext, 94, 200.0f, 25);
    ok = d2_hero_medusa_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && d2_hero_medusa_mana_shield_active(&ext, 0),
          "Medusa Mana Shield passive applied");
    env.heroes[0].max_mp = 200.0f; env.heroes[0].mp = 100.0f;
    float hp_taken = d2_hero_medusa_mana_shield_mitigate(&env, &ext, 0, 100.0f);
    CHECK(nearf(hp_taken, 2.0f, 0.01f) &&
          nearf(env.heroes[0].mp, 100.0f - 98.0f / 2.1f, 0.01f),
          "Medusa Mana Shield 100 dmg -> 2 HP, 46.67 mana");
    env.heroes[0].mp = 10.0f;
    hp_taken = d2_hero_medusa_mana_shield_mitigate(&env, &ext, 0, 100.0f);
    CHECK(nearf(hp_taken, 79.0f, 0.01f) && nearf(env.heroes[0].mp, 0.0f, 0.01f),
          "Medusa Mana Shield floors at available mana (10*2.1=21)");
    float unshielded = d2_hero_medusa_mana_shield_mitigate(&env, &ext, 5, 100.0f);
    CHECK(nearf(unshielded, 100.0f),
          "Medusa Mana Shield leaves heroes without passive untouched");
    CHECK(nearf(d2_hero_medusa_mana_shield_absorption_pct(), 0.98f) &&
          nearf(d2_hero_medusa_mana_shield_damage_per_mana(), 2.1f) &&
          nearf(d2_hero_medusa_mana_shield_illusion_pct(), 0.60f),
          "Medusa Mana Shield constants");

    /* R Stone Gaze rank3: 1200u slow + petrify stun + 55% physical amp */
    init_duel(&env, &ext, 94, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    add_enemy(&env, 6, 1500.0f, 0.0f);
    add_enemy(&env, 7, 600.0f, 0.0f);
    env.heroes[7].team = 0;
    ok = d2_hero_medusa_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Medusa R cast succeeds");
    D2Modifier *gs = find_mod(&ext, 0, D2_MOD_MEDUSA_STONE_GAZE);
    CHECK(gs != nullptr && nearf(gs->duration, 6.0f),
          "Medusa Stone Gaze self marker 6s");
    D2Modifier *gsl = find_mod(&ext, 5, D2_MOD_MEDUSA_GAZE_SLOW);
    D2Modifier *gp = find_mod(&ext, 5, D2_MOD_MEDUSA_GAZE_PETRIFY);
    CHECK(gsl != nullptr && nearf(gsl->duration, 2.0f) &&
          nearf(gsl->delta_ms_pct, -0.35f),
          "Medusa Stone Gaze -35% MS slow for 2s");
    CHECK(gp != nullptr && nearf(gp->duration, 2.4f) &&
          (gp->state_mask & D2_STATE_STUNNED) != 0u &&
          gp->stacks == 3,
          "Medusa Stone Gaze rank3 petrify stun 2.4s");
    CHECK(nearf(env.heroes[5].stun_timer, 2.4f),
          "Medusa Stone Gaze mirrors stun_timer 2.4s");
    CHECK(count_mod(&ext, 6, D2_MOD_MEDUSA_GAZE_SLOW) == 0 &&
          count_mod(&ext, 6, D2_MOD_MEDUSA_GAZE_PETRIFY) == 0 &&
          count_mod(&ext, 7, D2_MOD_MEDUSA_GAZE_PETRIFY) == 0,
          "Medusa Stone Gaze ignores out-of-radius and allied heroes");
    CHECK(d2_hero_medusa_stone_gaze_petrified(&ext, 5) &&
          nearf(d2_hero_medusa_stone_gaze_amp_physical(&ext, 5, 200.0f), 310.0f) &&
          nearf(d2_hero_medusa_stone_gaze_amp_physical(&ext, 6, 200.0f), 200.0f),
          "Medusa Stone Gaze +55% physical amp on petrified target");
    float ph0 = env.heroes[5].hp;
    float amp_raw = d2_hero_medusa_stone_gaze_amp_physical(&ext, 5, 200.0f);
    d2_hc_deal_hero_damage(&env, &ext, 0, 5, amp_raw, D2_DMG_PHYSICAL, 0);
    CHECK(nearf(ph0 - env.heroes[5].hp, 310.0f, 0.01f),
          "Medusa Stone Gaze amplified physical 200 -> 310 HP");
    CHECK(nearf(d2_hero_medusa_stone_gaze_duration(1), 5.0f) &&
          nearf(d2_hero_medusa_stone_gaze_duration(2), 5.5f) &&
          nearf(d2_hero_medusa_stone_gaze_face_duration(), 2.0f) &&
          nearf(d2_hero_medusa_stone_gaze_slow_pct(), 0.35f) &&
          nearf(d2_hero_medusa_stone_gaze_stone_duration(1), 2.0f) &&
          nearf(d2_hero_medusa_stone_gaze_stone_duration(2), 2.2f) &&
          nearf(d2_hero_medusa_stone_gaze_physical_amp(1), 0.35f) &&
          nearf(d2_hero_medusa_stone_gaze_physical_amp(2), 0.45f) &&
          nearf(d2_hero_medusa_stone_gaze_radius(), 1200.0f),
          "Medusa Stone Gaze rank helpers");

    /* R vs BKB: debuffs blocked */
    init_duel(&env, &ext, 94, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_medusa_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(find_mod(&ext, 5, D2_MOD_MEDUSA_GAZE_SLOW) == nullptr &&
          find_mod(&ext, 5, D2_MOD_MEDUSA_GAZE_PETRIFY) == nullptr &&
          find_mod(&ext, 0, D2_MOD_MEDUSA_STONE_GAZE) != nullptr,
          "Medusa Stone Gaze debuffs blocked by BKB, self marker still applied");
}

/* ===================== Chaos Knight (81) ===================== */
static void test_chaos_knight() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Chaos Bolt rank4: 180..410 magic + 2.0..3.25s stun from same roll */
    init_duel(&env, &ext, 81, 500.0f, 25);
    ext.ability_lvl[0][0] = 4;
    uint32_t rs = 0x1234567u;
    float tcopy = d2_mod_rand01(&rs);
    float exp_raw = 180.0f + (410.0f - 180.0f) * tcopy;
    float exp_stun = 2.0f + (3.25f - 2.0f) * tcopy;
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_chaos_knight_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Chaos Knight Q cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, exp_raw * 0.75f, 0.02f),
          "Chaos Knight Chaos Bolt random magic damage matches roll");
    D2Modifier *st = find_mod(&ext, 5, D2_MOD_CK_CHAOS_BOLT_STUN);
    CHECK(st != nullptr && nearf(st->duration, exp_stun, 0.001f) &&
          (st->state_mask & D2_STATE_STUNNED) != 0u &&
          nearf(env.heroes[5].stun_timer, exp_stun, 0.001f),
          "Chaos Knight Chaos Bolt random stun 2.0..3.25s matches roll");
    CHECK(nearf(d2_hero_chaos_knight_chaos_bolt_damage_min(1), 90.0f) &&
          nearf(d2_hero_chaos_knight_chaos_bolt_damage_max(1), 155.0f) &&
          nearf(d2_hero_chaos_knight_chaos_bolt_damage_min(2), 120.0f) &&
          nearf(d2_hero_chaos_knight_chaos_bolt_damage_max(2), 240.0f) &&
          nearf(d2_hero_chaos_knight_chaos_bolt_damage_min(3), 150.0f) &&
          nearf(d2_hero_chaos_knight_chaos_bolt_damage_max(3), 325.0f) &&
          nearf(d2_hero_chaos_knight_chaos_bolt_stun_min(1), 1.25f) &&
          nearf(d2_hero_chaos_knight_chaos_bolt_stun_max(1), 1.75f) &&
          nearf(d2_hero_chaos_knight_chaos_bolt_stun_min(4), 2.0f) &&
          nearf(d2_hero_chaos_knight_chaos_bolt_stun_max(4), 3.25f) &&
          nearf(d2_hero_chaos_knight_chaos_bolt_range(), 600.0f),
          "Chaos Knight Chaos Bolt rank tables");
    init_duel(&env, &ext, 81, 700.0f, 25);
    CHECK(d2_hero_chaos_knight_cast(&env, &ext, nullptr, 0, 0, 700.0f, 0.0f, 5) == 0,
          "Chaos Knight Chaos Bolt rejects target outside 600 range");

    /* W Reality Rift rank4: blink midpoint, pull, -7 armor for 6s */
    init_duel(&env, &ext, 81, 500.0f, 25);
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_chaos_knight_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Chaos Knight W cast succeeds");
    CHECK(nearf(env.heroes[0].x, 250.0f, 0.01f) &&
          nearf(env.heroes[0].y, 0.0f, 0.01f),
          "Chaos Knight Reality Rift blinks caster to midpoint 250u");
    CHECK(nearf(env.heroes[5].x, 350.0f, 0.01f) &&
          nearf(env.heroes[5].y, 0.0f, 0.01f),
          "Chaos Knight Reality Rift pulls target to 100u separation");
    D2Modifier *rf = find_mod(&ext, 5, D2_MOD_CK_REALITY_RIFT);
    CHECK(rf != nullptr && nearf(rf->duration, 6.0f) &&
          nearf(rf->delta_armor, -7.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[5]).armor, -7.0f),
          "Chaos Knight Reality Rift -7 armor for 6s");
    CHECK(nearf(d2_hero_chaos_knight_reality_rift_armor_reduction(1), 4.0f) &&
          nearf(d2_hero_chaos_knight_reality_rift_armor_reduction(2), 5.0f) &&
          nearf(d2_hero_chaos_knight_reality_rift_armor_reduction(3), 6.0f) &&
          nearf(d2_hero_chaos_knight_reality_rift_duration(), 6.0f) &&
          nearf(d2_hero_chaos_knight_reality_rift_range(1), 600.0f) &&
          nearf(d2_hero_chaos_knight_reality_rift_range(2), 650.0f) &&
          nearf(d2_hero_chaos_knight_reality_rift_range(3), 700.0f) &&
          nearf(d2_hero_chaos_knight_reality_rift_pull_distance(1), 300.0f) &&
          nearf(d2_hero_chaos_knight_reality_rift_pull_distance(2), 350.0f) &&
          nearf(d2_hero_chaos_knight_reality_rift_pull_distance(3), 400.0f),
          "Chaos Knight Reality Rift rank helpers");
    init_duel(&env, &ext, 81, 800.0f, 25);
    ext.ability_lvl[0][1] = 4;
    CHECK(d2_hero_chaos_knight_cast(&env, &ext, nullptr, 0, 1, 800.0f, 0.0f, 5) == 0,
          "Chaos Knight Reality Rift rejects target outside 750 range");

    /* E Chaos Strike: passive + PRD crit + lifesteal */
    init_duel(&env, &ext, 81, 150.0f, 25);
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_chaos_knight_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && d2_hero_chaos_knight_chaos_strike_active(&ext, 0),
          "Chaos Knight Chaos Strike passive applied");
    CHECK(nearf(d2_hero_chaos_knight_chaos_strike_chance(4), 0.3333f) &&
          nearf(d2_hero_chaos_knight_chaos_strike_crit_min(4), 1.20f) &&
          nearf(d2_hero_chaos_knight_chaos_strike_crit_max(1), 1.50f) &&
          nearf(d2_hero_chaos_knight_chaos_strike_crit_max(2), 1.90f) &&
          nearf(d2_hero_chaos_knight_chaos_strike_crit_max(3), 2.30f) &&
          nearf(d2_hero_chaos_knight_chaos_strike_lifesteal(1), 0.30f) &&
          nearf(d2_hero_chaos_knight_chaos_strike_lifesteal(2), 0.40f) &&
          nearf(d2_hero_chaos_knight_chaos_strike_lifesteal(3), 0.50f),
          "Chaos Knight Chaos Strike rank helpers");

    init_duel(&env, &ext, 81, 150.0f, 0);
    ext.ability_lvl[0][2] = 4;
    env.heroes[0].max_hp = 10000.0f; env.heroes[0].hp = 1000.0f;
    ext.prd_streak[0][2] = 10; /* guaranteed PRD proc */
    env.rng_state = 0x1234567u;
    rs = env.rng_state;
    float crit_t = d2_mod_rand01(&rs);
    float crit_mult = 1.20f + (2.70f - 1.20f) * crit_t;
    float exp_dealt = 200.0f * crit_mult;
    float out_dealt = 0.0f;
    int crit = d2_hero_chaos_knight_chaos_strike_attack(&env, &ext, 0, 5, 4,
                                                        200.0f, &out_dealt);
    CHECK(crit == 1 && nearf(out_dealt, exp_dealt, 0.05f) &&
          nearf(5620.0f - env.heroes[5].hp, exp_dealt, 0.05f),
          "Chaos Knight Chaos Strike forced PRD crit matches roll");
    CHECK(nearf(env.heroes[0].hp, 1000.0f + exp_dealt * 0.60f, 0.05f),
          "Chaos Knight Chaos Strike rank4 lifesteal 60% of dealt damage");
    CHECK(ext.prd_streak[0][2] == 0,
          "Chaos Knight Chaos Strike PRD streak resets after crit");

    /* R Phantasm rank3: basic dispel, 0.5s invuln, 3 images 30s */
    init_duel(&env, &ext, 81, 200.0f, 25);
    ext.ability_lvl[0][3] = 3;
    D2Modifier debuff{};
    debuff.mod_id = 8199u;
    debuff.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    debuff.duration = 5.0f;
    debuff.state_mask = D2_STATE_SILENCED;
    d2_hc_apply_mod(&env, &ext, 0, &debuff);
    CHECK(find_mod(&ext, 0, 8199u) != nullptr,
          "Chaos Knight Phantasm test debuff applied");
    ok = d2_hero_chaos_knight_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Chaos Knight R cast succeeds");
    CHECK(find_mod(&ext, 0, 8199u) == nullptr,
          "Chaos Knight Phantasm basic dispel removes dispellable debuff");
    D2Modifier *inv = find_mod(&ext, 0, D2_MOD_CK_PHANTASM_INVULN);
    CHECK(inv != nullptr && nearf(inv->duration, 0.5f) &&
          (inv->state_mask & D2_STATE_INVULN) != 0u,
          "Chaos Knight Phantasm 0.5s invulnerability");
    D2Modifier *pm = find_mod(&ext, 0, D2_MOD_CK_PHANTASM);
    CHECK(pm != nullptr && nearf(pm->duration, 30.0f) && pm->stacks == 3 &&
          d2_hero_chaos_knight_phantasm_active(&ext, 0),
          "Chaos Knight Phantasm 3 images for 30s");
    float self_dmg = d2_hc_deal_hero_damage(&env, &ext, 0, 0, 500.0f,
                                             D2_DMG_MAGICAL, 1);
    CHECK(nearf(self_dmg, 0.0f),
          "Chaos Knight Phantasm invulnerability blocks damage");
    CHECK(d2_hero_chaos_knight_phantasm_images(1) == 3 &&
          nearf(d2_hero_chaos_knight_phantasm_duration(1), 30.0f) &&
          nearf(d2_hero_chaos_knight_phantasm_invuln_duration(1), 0.5f) &&
          nearf(d2_hero_chaos_knight_phantasm_outgoing_pct(1), 0.60f) &&
          nearf(d2_hero_chaos_knight_phantasm_outgoing_pct(2), 0.80f) &&
          nearf(d2_hero_chaos_knight_phantasm_incoming_pct(1), 2.50f) &&
          nearf(d2_hero_chaos_knight_phantasm_illusion_damage(1, 100.0f), 60.0f),
          "Chaos Knight Phantasm rank helpers");
}

/* ===================== Wraith King / skeleton_king (42) ===================== */
static void test_skeleton_king() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Wraithfire Blast rank4: 140 magic -> 105 df, 1.8s stun, burn 80/s + -20% MS */
    init_duel(&env, &ext, 42, 500.0f, 25);
    ext.ability_lvl[0][0] = 4;
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_skeleton_king_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Wraith King Q cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 105.0f, 0.01f),
          "Wraith King Wraithfire Blast rank4 = 105.0 df (live 140 magic)");
    D2Modifier *st = find_mod(&ext, 5, D2_MOD_SK_HELLFIRE_STUN);
    CHECK(st != nullptr && nearf(st->duration, 1.8f) &&
          (st->state_mask & D2_STATE_STUNNED) != 0u &&
          nearf(env.heroes[5].stun_timer, 1.8f),
          "Wraith King Wraithfire Blast 1.8s stun");
    D2Modifier *burn = find_mod(&ext, 5, D2_MOD_SK_HELLFIRE_BLAST);
    CHECK(burn != nullptr && nearf(burn->duration, 3.8f) &&
          nearf(burn->delta_ms_pct, -0.20f) &&
          nearf(burn->dot_dmg, 80.0f) &&
          nearf(burn->tick_interval, 1.0f) &&
          burn->dot_dmg_type == D2_DMG_MAGICAL,
          "Wraith King Wraithfire Blast 3.8s debuff, -20% MS, 80/s magic DoT");
    float total_dot = 0.0f;
    for (int step = 0; step < 40; ++step) {
        float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
        d2_mod_tick_bank(&ext.mods[5], 0.1f, &pd, &md, &pur, &heal);
        total_dot += md;
    }
    CHECK(nearf(total_dot, 240.0f, 0.01f),
          "Wraith King Wraithfire Blast burn ticks 3x80 magic over 3.8s");
    CHECK(find_mod(&ext, 5, D2_MOD_SK_HELLFIRE_BLAST) == nullptr,
          "Wraith King Wraithfire Blast burn expires");
    CHECK(nearf(d2_hero_skeleton_king_hellfire_blast_damage(1), 80.0f) &&
          nearf(d2_hero_skeleton_king_hellfire_blast_damage(2), 100.0f) &&
          nearf(d2_hero_skeleton_king_hellfire_blast_damage(3), 120.0f) &&
          nearf(d2_hero_skeleton_king_hellfire_blast_stun(1), 1.2f) &&
          nearf(d2_hero_skeleton_king_hellfire_blast_stun(2), 1.4f) &&
          nearf(d2_hero_skeleton_king_hellfire_blast_stun(3), 1.6f) &&
          nearf(d2_hero_skeleton_king_hellfire_blast_dot(1), 20.0f) &&
          nearf(d2_hero_skeleton_king_hellfire_blast_dot(2), 40.0f) &&
          nearf(d2_hero_skeleton_king_hellfire_blast_dot(3), 60.0f) &&
          nearf(d2_hero_skeleton_king_hellfire_blast_dot_duration(), 2.0f) &&
          nearf(d2_hero_skeleton_king_hellfire_blast_slow_pct(), 0.20f) &&
          nearf(d2_hero_skeleton_king_hellfire_blast_debuff_duration(1), 3.2f) &&
          nearf(d2_hero_skeleton_king_hellfire_blast_debuff_duration(2), 3.4f) &&
          nearf(d2_hero_skeleton_king_hellfire_blast_debuff_duration(3), 3.6f) &&
          nearf(d2_hero_skeleton_king_hellfire_blast_range(), 525.0f),
          "Wraith King Wraithfire Blast rank helpers");

    /* W Bone Guard rank4: 6 charges, 40s, skeleton dmg 49, +36 hero dmg, 35% building red */
    init_duel(&env, &ext, 42, 500.0f, 25);
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_skeleton_king_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Wraith King W cast succeeds");
    D2Modifier *bg = find_mod(&ext, 0, D2_MOD_SK_BONE_GUARD);
    CHECK(bg != nullptr && bg->stacks == 6 && bg->max_stacks == 6 &&
          nearf(bg->duration, 40.0f) &&
          d2_hero_skeleton_king_bone_guard_active(&ext, 0),
          "Wraith King Bone Guard rank4 6 charges, 40s");
    CHECK(d2_hero_skeleton_king_bone_guard_charges(1) == 3 &&
          d2_hero_skeleton_king_bone_guard_charges(2) == 4 &&
          d2_hero_skeleton_king_bone_guard_charges(3) == 5 &&
          nearf(d2_hero_skeleton_king_bone_guard_skeleton_damage(1), 34.0f) &&
          nearf(d2_hero_skeleton_king_bone_guard_skeleton_damage(2), 39.0f) &&
          nearf(d2_hero_skeleton_king_bone_guard_skeleton_damage(3), 43.0f) &&
          nearf(d2_hero_skeleton_king_bone_guard_bonus_hero_damage(1), 24.0f) &&
          nearf(d2_hero_skeleton_king_bone_guard_bonus_hero_damage(2), 28.0f) &&
          nearf(d2_hero_skeleton_king_bone_guard_bonus_hero_damage(3), 32.0f) &&
          nearf(d2_hero_skeleton_king_bone_guard_spawn_interval(), 0.25f) &&
          nearf(d2_hero_skeleton_king_bone_guard_building_reduction(), 0.35f) &&
          nearf(d2_hero_skeleton_king_bone_guard_building_multiplier(), 0.65f) &&
          nearf(d2_hero_skeleton_king_bone_guard_building_damage(100.0f), 65.0f),
          "Wraith King Bone Guard rank helpers");

    /* E Mortal Strike rank4: guaranteed 280% crit */
    init_duel(&env, &ext, 42, 150.0f, 0);
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_skeleton_king_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && d2_hero_skeleton_king_mortal_strike_active(&ext, 0),
          "Wraith King Mortal Strike passive applied");
    float dealt = d2_hero_skeleton_king_mortal_strike_attack(&env, &ext, 0, 5,
                                                              4, 158.0f);
    CHECK(nearf(dealt, 442.4f, 0.01f) &&
          nearf(5620.0f - env.heroes[5].hp, 442.4f, 0.01f),
          "Wraith King Mortal Strike rank4 = 158 * 2.8 = 442.4 physical");
    CHECK(nearf(d2_hero_skeleton_king_mortal_strike_cooldown(4), 5.0f) &&
          nearf(d2_hero_skeleton_king_mortal_strike_crit_mult(1), 1.60f) &&
          nearf(d2_hero_skeleton_king_mortal_strike_crit_mult(2), 2.00f) &&
          nearf(d2_hero_skeleton_king_mortal_strike_crit_mult(3), 2.40f) &&
          nearf(d2_hero_skeleton_king_mortal_strike_damage(4, 159.0f), 445.2f, 0.01f),
          "Wraith King Mortal Strike rank helpers");

    /* R Reincarnation rank3: 3s revive, 600u -75% MS/-75 AS slow for 4s */
    init_duel(&env, &ext, 42, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    add_enemy(&env, 6, 700.0f, 0.0f);
    ok = d2_hero_skeleton_king_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && d2_hero_skeleton_king_reincarnation_active(&ext, 0),
          "Wraith King Reincarnation passive applied");
    env.heroes[0].alive = 0; env.heroes[0].hp = 0.0f; env.heroes[0].mp = 0.0f;
    env.heroes[0].respawn_timer = 5.0f;
    int slowed = d2_hero_skeleton_king_reincarnation_revive(&env, &ext, 0, 3);
    CHECK(slowed == 1 && env.heroes[0].alive &&
          nearf(env.heroes[0].hp, env.heroes[0].max_hp) &&
          nearf(env.heroes[0].mp, env.heroes[0].max_mp) &&
          nearf(env.heroes[0].respawn_timer, 0.0f),
          "Wraith King Reincarnation revives at full HP/MP");
    D2Modifier *rs = find_mod(&ext, 5, D2_MOD_SK_REINCARNATION_SLOW);
    CHECK(rs != nullptr && nearf(rs->duration, 4.0f) &&
          nearf(rs->delta_ms_pct, -0.75f) && nearf(rs->delta_as, -75.0f) &&
          nearf(env.heroes[5].slow_pct, 0.75f) &&
          nearf(env.heroes[5].slow_timer, 4.0f),
          "Wraith King Reincarnation AoE -75% MS / -75 AS slow 4s");
    CHECK(find_mod(&ext, 6, D2_MOD_SK_REINCARNATION_SLOW) == nullptr,
          "Wraith King Reincarnation slow ignores enemy outside 600u");
    CHECK(nearf(d2_hero_skeleton_king_reincarnation_cooldown(1), 180.0f) &&
          nearf(d2_hero_skeleton_king_reincarnation_cooldown(2), 150.0f) &&
          nearf(d2_hero_skeleton_king_reincarnation_mana_cost(1), 220.0f) &&
          nearf(d2_hero_skeleton_king_reincarnation_mana_cost(2), 110.0f) &&
          nearf(d2_hero_skeleton_king_reincarnation_mana_cost(3), 0.0f) &&
          nearf(d2_hero_skeleton_king_reincarnation_delay(), 3.0f) &&
          nearf(d2_hero_skeleton_king_reincarnation_slow_radius(), 600.0f) &&
          nearf(d2_hero_skeleton_king_reincarnation_slow_duration(), 4.0f) &&
          nearf(d2_hero_skeleton_king_reincarnation_slow_ms_pct(), 0.75f) &&
          nearf(d2_hero_skeleton_king_reincarnation_slow_as(), 75.0f),
          "Wraith King Reincarnation rank helpers");

    /* Reincarnation trigger directly without revive */
    init_duel(&env, &ext, 42, 300.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    int bkb_hits = d2_hero_skeleton_king_reincarnation_trigger(&env, &ext, 0, 3);
    CHECK(bkb_hits == 1 && find_mod(&ext, 5, D2_MOD_SK_REINCARNATION_SLOW) == nullptr,
          "Wraith King Reincarnation slow blocked by BKB");
}

/* ===================== Terrorblade (109) ===================== */
static void test_terrorblade() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Reflection rank4: 400u AoE slow -30% MS/-30 AS + illusion physical DoT */
    init_duel(&env, &ext, 109, 500.0f, 25);
    ext.ability_lvl[0][0] = 4;
    env.heroes[0].base_dmg = 182.0f;
    add_enemy(&env, 6, 300.0f, 0.0f);
    add_enemy(&env, 7, 1000.0f, 0.0f);
    int ok = d2_hero_terrorblade_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Terrorblade Q cast succeeds");
    D2Modifier *r5 = find_mod(&ext, 5, D2_MOD_TB_REFLECTION);
    D2Modifier *r6 = find_mod(&ext, 6, D2_MOD_TB_REFLECTION);
    D2Modifier *r7 = find_mod(&ext, 7, D2_MOD_TB_REFLECTION);
    float exp_dps = 182.0f * 0.75f * 0.25f;
    CHECK(r5 != nullptr && nearf(r5->duration, 5.0f) &&
          nearf(r5->delta_ms_pct, -0.30f) &&
          nearf(r5->delta_as, -30.0f) &&
          nearf(r5->tick_interval, 0.5f) &&
          nearf(r5->dot_dmg, exp_dps * 0.5f, 0.01f) &&
          r5->dot_dmg_type == D2_DMG_PHYSICAL,
          "Terrorblade Reflection rank4 slow -30% + physical DoT");
    CHECK(r6 != nullptr && r7 == nullptr,
          "Terrorblade Reflection hits 400u AoE only");
    float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 0.5f, &pd, &md, &pur, &heal);
    CHECK(nearf(pd, exp_dps * 0.5f, 0.01f) && nearf(md, 0.0f) &&
          r5 != nullptr && nearf(r5->remaining, 4.5f),
          "Terrorblade Reflection DoT ticks 0.5s physical");
    CHECK(nearf(d2_hero_terrorblade_reflection_radius(), 400.0f) &&
          nearf(d2_hero_terrorblade_reflection_cast_range(), 700.0f) &&
          nearf(d2_hero_terrorblade_reflection_duration(), 5.0f) &&
          nearf(d2_hero_terrorblade_reflection_slow_pct(1), 0.15f) &&
          nearf(d2_hero_terrorblade_reflection_slow_pct(2), 0.20f) &&
          nearf(d2_hero_terrorblade_reflection_slow_pct(3), 0.25f) &&
          nearf(d2_hero_terrorblade_reflection_outgoing_pct(1), 0.30f) &&
          nearf(d2_hero_terrorblade_reflection_outgoing_pct(2), 0.45f) &&
          nearf(d2_hero_terrorblade_reflection_outgoing_pct(3), 0.60f) &&
          nearf(d2_hero_terrorblade_reflection_illusion_effectiveness(), 0.25f) &&
          nearf(d2_hero_terrorblade_reflection_dps(4, 182.0f), 34.125f),
          "Terrorblade Reflection rank helpers");

    /* W Conjure Image rank4: 34s illusion, 40% outgoing, 250% incoming */
    init_duel(&env, &ext, 109, 200.0f, 25);
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_terrorblade_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Terrorblade W cast succeeds");
    D2Modifier *ci = find_mod(&ext, 0, D2_MOD_TB_CONJURE_IMAGE);
    CHECK(ci != nullptr && nearf(ci->duration, 34.0f) && ci->stacks == 4 &&
          d2_hero_terrorblade_conjure_image_active(&ext, 0),
          "Terrorblade Conjure Image rank4 34s marker");
    CHECK(nearf(d2_hero_terrorblade_conjure_image_outgoing_pct(1), 0.25f) &&
          nearf(d2_hero_terrorblade_conjure_image_outgoing_pct(2), 0.30f) &&
          nearf(d2_hero_terrorblade_conjure_image_outgoing_pct(3), 0.35f) &&
          nearf(d2_hero_terrorblade_conjure_image_incoming_pct(4), 2.50f) &&
          nearf(d2_hero_terrorblade_conjure_image_duration(), 34.0f) &&
          nearf(d2_hero_terrorblade_conjure_image_outgoing_damage(4, 200.0f), 80.0f) &&
          nearf(d2_hero_terrorblade_conjure_image_incoming_damage(4, 200.0f), 500.0f),
          "Terrorblade Conjure Image outgoing/incoming helpers");

    /* E Metamorphosis rank4: +80 dmg, +450 range, 50s, 1.5 BAT, ranged */
    init_duel(&env, &ext, 109, 200.0f, 25);
    ext.ability_lvl[0][2] = 4;
    env.heroes[0].base_dmg = 182.0f;
    env.heroes[0].attack_range = 150.0f;
    env.heroes[0].proj_speed = 0.0f;
    env.heroes[0].bat = 0.0f;
    ok = d2_hero_terrorblade_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Terrorblade E cast succeeds");
    D2Modifier *meta = find_mod(&ext, 0, D2_MOD_TB_METAMORPHOSIS);
    CHECK(meta != nullptr && nearf(meta->duration, 50.0f) &&
          nearf(meta->delta_dmg, 80.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 80.0f) &&
          d2_hero_terrorblade_metamorphosis_active(&ext, 0),
          "Terrorblade Metamorphosis rank4 50s, +80 damage");
    CHECK(nearf(env.heroes[0].attack_range, 600.0f) &&
          nearf(env.heroes[0].base_dmg + d2_mod_aggregate(&ext.mods[0]).dmg, 262.0f) &&
          nearf(env.heroes[0].proj_speed, 900.0f) &&
          nearf(env.heroes[0].bat, 1.5f),
          "Terrorblade Metamorphosis rank4 range 600, dmg 262, ranged 1.5 BAT");
    d2_hero_terrorblade_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[0].attack_range, 600.0f),
          "Terrorblade Metamorphosis re-cast does not stack range");
    CHECK(nearf(d2_hero_terrorblade_metamorphosis_bonus_damage(1), 20.0f) &&
          nearf(d2_hero_terrorblade_metamorphosis_bonus_damage(2), 40.0f) &&
          nearf(d2_hero_terrorblade_metamorphosis_bonus_damage(3), 60.0f) &&
          nearf(d2_hero_terrorblade_metamorphosis_bonus_range(1), 300.0f) &&
          nearf(d2_hero_terrorblade_metamorphosis_bonus_range(2), 350.0f) &&
          nearf(d2_hero_terrorblade_metamorphosis_bonus_range(3), 400.0f) &&
          nearf(d2_hero_terrorblade_metamorphosis_duration(1), 35.0f) &&
          nearf(d2_hero_terrorblade_metamorphosis_duration(2), 40.0f) &&
          nearf(d2_hero_terrorblade_metamorphosis_duration(3), 45.0f) &&
          nearf(d2_hero_terrorblade_metamorphosis_bat(), 1.5f) &&
          nearf(d2_hero_terrorblade_metamorphosis_range(150.0f, 4), 600.0f),
          "Terrorblade Metamorphosis rank helpers");

    /* R Sunder rank3: swap HP%, target floor 25% */
    init_duel(&env, &ext, 109, 400.0f, 25);
    ext.ability_lvl[0][3] = 3;
    env.heroes[0].max_hp = 2000.0f; env.heroes[0].hp = 200.0f;
    env.heroes[5].max_hp = 5620.0f; env.heroes[5].hp = 5620.0f;
    ok = d2_hero_terrorblade_cast(&env, &ext, nullptr, 0, 3, 400.0f, 0.0f, 5);
    CHECK(ok == 1, "Terrorblade R cast succeeds");
    CHECK(nearf(env.heroes[0].hp, 2000.0f, 0.01f),
          "Terrorblade Sunder gives caster target 100% HP");
    CHECK(nearf(env.heroes[5].hp, 5620.0f * 0.25f, 0.01f),
          "Terrorblade Sunder floors target at rank3 25% max HP = 1405");
    init_duel(&env, &ext, 109, 400.0f, 25);
    ext.ability_lvl[0][3] = 3;
    env.heroes[0].max_hp = 2000.0f; env.heroes[0].hp = 2000.0f;
    env.heroes[5].max_hp = 5620.0f; env.heroes[5].hp = 562.0f;
    ok = d2_hero_terrorblade_cast(&env, &ext, nullptr, 0, 3, 400.0f, 0.0f, 5);
    CHECK(ok == 1 && nearf(env.heroes[0].hp, 200.0f, 0.01f) &&
          nearf(env.heroes[5].hp, 5620.0f, 0.01f),
          "Terrorblade Sunder swaps 100%/10% to 10%/100%");
    int swap = d2_hero_terrorblade_sunder_swap(&env, &ext, 0, 5, 3);
    CHECK(swap == 1 && nearf(env.heroes[0].hp, 2000.0f, 0.01f) &&
          nearf(env.heroes[5].hp, 5620.0f * 0.25f, 0.01f),
          "Terrorblade Sunder direct helper floors target back at 25% = 1405");

    init_duel(&env, &ext, 109, 400.0f, 25);
    ext.ability_lvl[0][3] = 1;
    env.heroes[0].max_hp = 2000.0f; env.heroes[0].hp = 200.0f;
    env.heroes[5].max_hp = 5620.0f; env.heroes[5].hp = 5620.0f;
    ok = d2_hero_terrorblade_cast(&env, &ext, nullptr, 0, 3, 400.0f, 0.0f, 5);
    CHECK(ok == 1 && nearf(env.heroes[5].hp, 5620.0f * 0.35f, 0.01f),
          "Terrorblade Sunder rank1 floors target at 35% max HP = 1967");

    init_duel(&env, &ext, 109, 600.0f, 25);
    float chp = env.heroes[0].hp, thp = env.heroes[5].hp;
    ok = d2_hero_terrorblade_cast(&env, &ext, nullptr, 0, 3, 600.0f, 0.0f, 5);
    CHECK(ok == 0 && nearf(env.heroes[0].hp, chp) &&
          nearf(env.heroes[5].hp, thp),
          "Terrorblade Sunder rejects target outside 475 range");
    CHECK(nearf(d2_hero_terrorblade_sunder_cooldown(1), 110.0f) &&
          nearf(d2_hero_terrorblade_sunder_cooldown(2), 75.0f) &&
          nearf(d2_hero_terrorblade_sunder_cooldown(3), 40.0f) &&
          nearf(d2_hero_terrorblade_sunder_mana_cost(1), 100.0f) &&
          nearf(d2_hero_terrorblade_sunder_mana_cost(2), 75.0f) &&
          nearf(d2_hero_terrorblade_sunder_mana_cost(3), 50.0f) &&
          nearf(d2_hero_terrorblade_sunder_range(), 475.0f) &&
          nearf(d2_hero_terrorblade_sunder_min_hp_pct(1), 0.35f) &&
          nearf(d2_hero_terrorblade_sunder_min_hp_pct(2), 0.30f) &&
          nearf(d2_hero_terrorblade_sunder_min_hp_pct(3), 0.25f),
          "Terrorblade Sunder rank helpers");
}

int main() {
    test_luna();
    test_gyrocopter();
    test_medusa();
    test_chaos_knight();
    test_skeleton_king();
    test_terrorblade();
    std::printf("[test_wave2f_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
