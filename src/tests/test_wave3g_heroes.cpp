#include "heroes/hero_tusk.cuh"
#include "heroes/hero_skywrath_mage.cuh"
#include "heroes/hero_abaddon.cuh"
#include "heroes/hero_elder_titan.cuh"
#include "heroes/hero_legion_commander.cuh"
#include "heroes/hero_abyssal_underlord.cuh"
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
                      float dummy_x, int dummy_mr_pct = 25) {
    std::memset(env, 0, sizeof(*env));
    std::memset(ext, 0, sizeof(*ext));
    env->rng_state = 0x1234567u;
    env->num_heroes = 10;
    D2Hero *c = &env->heroes[0];
    c->alive = 1; c->team = 0; c->hero_id = hero_id;
    c->x = 0.0f; c->y = 0.0f; c->z = 0.0f; c->yaw = 0.0f;
    c->level = 30; c->max_hp = 2420.0f; c->hp = 2420.0f;
    c->max_mp = 1500.0f; c->mp = 1500.0f;
    c->move_speed = 300.0f; c->attack_range = 150.0f;
    c->magic_resist = 0.25f; c->armor = 0.0f;
    c->base_dmg = 150.0f; c->bat = 1.7f;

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

static void add_ally(D2EnvState *env, int slot, float x, float y,
                     float max_hp, float hp) {
    D2Hero *a = &env->heroes[slot];
    a->alive = 1; a->team = 0; a->x = x; a->y = y;
    a->level = 30; a->max_hp = max_hp; a->hp = hp;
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

static void apply_test_stun(D2EnvState *env, D2HeroExtState *ext, int target,
                            float dur) {
    D2Modifier m{};
    m.mod_id = 9999u;
    m.caster_slot = 5;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    m.duration = dur;
    m.state_mask = D2_STATE_STUNNED;
    d2_hc_apply_mod(env, ext, target, &m);
}

/* ===================== Tusk (100) ===================== */
static void test_tusk() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Ice Shards rank4: 1400 range, 1200 u/s, 100u radius, 300 magic. */
    init_duel(&env, &ext, 100, 500.0f);
    int ok = d2_hero_tusk_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Tusk Q Ice Shards cast succeeds");
    D2LinearWave *w = find_wave(&ext, D2_FX_TUSK_ICE_SHARDS);
    CHECK(w != nullptr, "Tusk Ice Shards spawns D2LinearWave");
    if (w) {
        CHECK(nearf(w->dmg, 300.0f) && w->dmg_type == D2_DMG_MAGICAL &&
              w->pierces_bkb == 0u && nearf(w->max_dist, 1400.0f) &&
              nearf(w->start_radius, 100.0f) &&
              nearf(w->end_radius, 100.0f) &&
              nearf(w->vx, 1200.0f, 0.1f) && nearf(w->vy, 0.0f) &&
              nearf(w->x, 0.0f) && nearf(w->y, 0.0f),
              "Tusk Ice Shards rank4 wave 300 magic, 1400 range, 100u radius");
    }
    CHECK(nearf(d2_hero_tusk_ice_shards_damage(1), 75.0f) &&
          nearf(d2_hero_tusk_ice_shards_damage(2), 150.0f) &&
          nearf(d2_hero_tusk_ice_shards_damage(3), 225.0f) &&
          nearf(d2_hero_tusk_ice_shards_damage(4), 300.0f) &&
          nearf(d2_hero_tusk_ice_shards_radius(), 100.0f) &&
          nearf(d2_hero_tusk_ice_shards_speed(), 1200.0f) &&
          nearf(d2_hero_tusk_ice_shards_range(), 1400.0f) &&
          d2_hero_tusk_ice_shards_count() == 7 &&
          nearf(d2_hero_tusk_ice_shards_duration(1), 4.0f) &&
          nearf(d2_hero_tusk_ice_shards_duration(4), 7.0f),
          "Tusk Ice Shards rank helpers");

    /* W Snowball rank4: rush + 260 magic (195 dealt) + 1.2s stun. */
    init_duel(&env, &ext, 100, 500.0f);
    float hp0 = env.heroes[5].hp;
    ok = d2_hero_tusk_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Tusk W Snowball cast succeeds");
    CHECK(nearf(env.heroes[0].x, 500.0f, 0.01f) &&
          nearf(env.heroes[0].y, 0.0f, 0.01f),
          "Tusk Snowball rushes caster to target");
    CHECK(nearf(hp0 - env.heroes[5].hp, 195.0f, 0.05f),
          "Tusk Snowball rank4 260 magic -> 195 dealt");
    D2Modifier *sb = find_mod(&ext, 5, D2_MOD_TUSK_SNOWBALL_STUN);
    CHECK(sb != nullptr && nearf(sb->duration, 1.2f) &&
          (sb->state_mask & D2_STATE_STUNNED) != 0u &&
          nearf(env.heroes[5].stun_timer, 1.2f),
          "Tusk Snowball 1.2s stun at rank4");

    /* W Snowball with two enemies: bonus damage/stun per extra hero. */
    init_duel(&env, &ext, 100, 500.0f);
    add_enemy(&env, 6, 560.0f, 0.0f);
    float h5 = env.heroes[5].hp, h6 = env.heroes[6].hp;
    ok = d2_hero_tusk_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1 && nearf(h5 - env.heroes[5].hp, 281.25f, 0.1f) &&
          nearf(h6 - env.heroes[6].hp, 281.25f, 0.1f),
          "Tusk Snowball 2 heroes: 260+115 magic -> 281.25 each");
    D2Modifier *sb6 = find_mod(&ext, 6, D2_MOD_TUSK_SNOWBALL_STUN);
    CHECK(sb6 != nullptr && nearf(sb6->duration, 1.4f) &&
          nearf(env.heroes[6].stun_timer, 1.4f),
          "Tusk Snowball 2 heroes: 1.2+0.2s stun");

    /* W Snowball out of range. */
    init_duel(&env, &ext, 100, 2000.0f);
    float farhp = env.heroes[5].hp;
    CHECK(d2_hero_tusk_cast(&env, &ext, nullptr, 0, 1, 2000.0f, 0.0f, 5) == 0 &&
          nearf(env.heroes[5].hp, farhp),
          "Tusk Snowball rejects target outside 1150 range");
    CHECK(nearf(d2_hero_tusk_snowball_damage(1), 80.0f) &&
          nearf(d2_hero_tusk_snowball_damage(4), 260.0f) &&
          nearf(d2_hero_tusk_snowball_bonus_damage(1), 40.0f) &&
          nearf(d2_hero_tusk_snowball_bonus_damage(4), 115.0f) &&
          nearf(d2_hero_tusk_snowball_stun(1), 0.6f) &&
          nearf(d2_hero_tusk_snowball_stun(4), 1.2f) &&
          nearf(d2_hero_tusk_snowball_stun_bonus(), 0.2f) &&
          nearf(d2_hero_tusk_snowball_speed(1), 575.0f) &&
          nearf(d2_hero_tusk_snowball_speed(4), 650.0f) &&
          nearf(d2_hero_tusk_snowball_radius(), 200.0f) &&
          nearf(d2_hero_tusk_snowball_grab_radius(), 325.0f) &&
          nearf(d2_hero_tusk_snowball_cast_range(), 1150.0f),
          "Tusk Snowball rank helpers");

    /* E Tag Team rank4: 6s aura, 75% slow 0.5s, +100 bonus physical. */
    init_duel(&env, &ext, 100, 200.0f);
    ok = d2_hero_tusk_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Tusk E Tag Team cast succeeds");
    D2Modifier *aura = find_mod(&ext, 0, D2_MOD_TUSK_TAG_TEAM_AURA);
    CHECK(aura != nullptr && nearf(aura->duration, 6.0f),
          "Tusk Tag Team self aura lasts 6s");
    D2Modifier *tg = find_mod(&ext, 5, D2_MOD_TUSK_TAG_TEAM_DEBUFF);
    CHECK(tg != nullptr && nearf(tg->duration, 0.5f) &&
          nearf(tg->delta_ms_pct, -0.75f) &&
          nearf(env.heroes[5].slow_pct, 0.75f) &&
          nearf(env.heroes[5].slow_timer, 0.5f),
          "Tusk Tag Team 75% slow for 0.5s");
    float thp = env.heroes[5].hp;
    ok = d2_hero_tusk_tag_team_attack(&env, &ext, 0, 5, 100.0f);
    CHECK(ok == 1 && nearf(thp - env.heroes[5].hp, 200.0f, 0.01f),
          "Tusk Tag Team attack 100 + 100 bonus physical");
    D2Modifier *chill = find_mod(&ext, 5, D2_MOD_TUSK_BITTER_CHILL_SLOW);
    CHECK(chill != nullptr && nearf(chill->duration, 0.5f) &&
          nearf(chill->delta_as, -102.0f),
          "Tusk Bitter Chill rank/level 30 AS slow -102 for 0.5s");
    init_duel(&env, &ext, 100, 200.0f);
    CHECK(d2_hero_tusk_tag_team_attack(&env, &ext, 0, 5, 100.0f) == 0,
          "Tusk Tag Team attack requires active aura");
    CHECK(nearf(d2_hero_tusk_tag_team_bonus_damage(1), 25.0f) &&
          nearf(d2_hero_tusk_tag_team_bonus_damage(4), 100.0f) &&
          nearf(d2_hero_tusk_tag_team_duration(), 6.0f) &&
          nearf(d2_hero_tusk_tag_team_radius(), 350.0f) &&
          nearf(d2_hero_tusk_tag_team_slow_pct(), 0.75f) &&
          nearf(d2_hero_tusk_tag_team_slow_duration(), 0.5f) &&
          nearf(d2_hero_tusk_bitter_chill_as_slow(1.0f), 15.0f) &&
          nearf(d2_hero_tusk_bitter_chill_as_slow(30.0f), 102.0f),
          "Tusk Tag Team / Bitter Chill helpers");

    /* Innate Drinking Buddies: pull to 250u + shared +7 armor/+30% MS 7s. */
    init_duel(&env, &ext, 100, 500.0f);
    add_ally(&env, 1, 600.0f, 0.0f, 2000.0f, 2000.0f);
    ok = d2_hero_tusk_drinking_buddies(&env, &ext, 0, 1);
    CHECK(ok == 1 && nearf(env.heroes[1].x, 250.0f, 0.01f),
          "Tusk Drinking Buddies pulls ally to 250u minimum distance");
    D2Modifier *db0 = find_mod(&ext, 0, D2_MOD_TUSK_DRINKING_BUDDIES);
    D2Modifier *db1 = find_mod(&ext, 1, D2_MOD_TUSK_DRINKING_BUDDIES);
    CHECK(db0 != nullptr && db1 != nullptr &&
          nearf(db0->duration, 7.0f) && nearf(db0->delta_armor, 7.0f) &&
          nearf(db0->delta_ms_pct, 0.30f) &&
          nearf(db1->delta_armor, 7.0f) &&
          nearf(db1->delta_ms_pct, 0.30f),
          "Tusk Drinking Buddies +7 armor/+30% MS for 7s on both heroes");
    CHECK(nearf(d2_hero_tusk_drinking_buddies_armor(), 7.0f) &&
          nearf(d2_hero_tusk_drinking_buddies_ms_pct(), 0.30f) &&
          nearf(d2_hero_tusk_drinking_buddies_duration(), 7.0f) &&
          nearf(d2_hero_tusk_drinking_buddies_range(), 1000.0f) &&
          nearf(d2_hero_tusk_drinking_buddies_min_distance(), 250.0f),
          "Tusk Drinking Buddies helpers");

    /* R Walrus Punch rank3: BKB-piercing 300% crit + 120 bonus, 1s stun. */
    init_duel(&env, &ext, 100, 100.0f);
    env.heroes[5].bkb_timer = 5.0f;
    float whp = env.heroes[5].hp;
    ok = d2_hero_tusk_cast(&env, &ext, nullptr, 0, 3, 100.0f, 0.0f, 5);
    CHECK(ok == 1, "Tusk R Walrus Punch cast succeeds");
    CHECK(nearf(whp - env.heroes[5].hp, 810.0f, 0.01f),
          "Tusk Walrus Punch rank3 (150+120)*3.0 = 810 physical");
    D2Modifier *wp = find_mod(&ext, 5, D2_MOD_TUSK_WALRUS_PUNCH_STUN);
    CHECK(wp != nullptr && nearf(wp->duration, 1.0f) &&
          (wp->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
          (wp->state_mask & D2_STATE_STUNNED) != 0u &&
          nearf(env.heroes[5].stun_timer, 1.0f),
          "Tusk Walrus Punch 1s BKB-piercing stun");
    D2Modifier *wps = find_mod(&ext, 5, D2_MOD_TUSK_WALRUS_PUNCH_SLOW);
    CHECK(wps != nullptr && nearf(wps->delta_ms_pct, -0.40f) &&
          nearf(wps->duration, 1.0f),
          "Tusk Walrus Punch -40% MS slow for 1s");
    CHECK(find_mod(&ext, 5, D2_MOD_TUSK_BITTER_CHILL_SLOW) == nullptr,
          "Tusk Walrus Punch Bitter Chill slow is blocked by BKB debuff immunity");
    init_duel(&env, &ext, 100, 100.0f);
    ok = d2_hero_tusk_cast(&env, &ext, nullptr, 0, 3, 100.0f, 0.0f, 5);
    D2Modifier *wbc = find_mod(&ext, 5, D2_MOD_TUSK_BITTER_CHILL_SLOW);
    CHECK(ok == 1 && wbc != nullptr && nearf(wbc->delta_as, -102.0f),
          "Tusk Walrus Punch applies Bitter Chill AS slow");
    init_duel(&env, &ext, 100, 300.0f);
    CHECK(d2_hero_tusk_cast(&env, &ext, nullptr, 0, 3, 300.0f, 0.0f, 5) == 0,
          "Tusk Walrus Punch rejects target outside 150 range");
    CHECK(nearf(d2_hero_tusk_walrus_punch_bonus_damage(1), 60.0f) &&
          nearf(d2_hero_tusk_walrus_punch_bonus_damage(3), 120.0f) &&
          nearf(d2_hero_tusk_walrus_punch_crit_multiplier(1), 2.0f) &&
          nearf(d2_hero_tusk_walrus_punch_crit_multiplier(2), 2.5f) &&
          nearf(d2_hero_tusk_walrus_punch_crit_multiplier(3), 3.0f) &&
          nearf(d2_hero_tusk_walrus_punch_stun(), 1.0f) &&
          nearf(d2_hero_tusk_walrus_punch_range(), 150.0f) &&
          nearf(d2_hero_tusk_walrus_punch_damage(1, 100.0f), 320.0f) &&
          nearf(d2_hero_tusk_walrus_punch_damage(3, 150.0f), 810.0f),
          "Tusk Walrus Punch rank helpers");
}

/* ===================== Skywrath Mage (101) ===================== */
static void test_skywrath_mage() {
    D2EnvState env;
    D2HeroExtState ext;

    /* INT scaling: level 1 = 25, level 30 = 157.9 with attr bonus. */
    init_duel(&env, &ext, 101, 500.0f);
    CHECK(nearf(d2_hero_skywrath_mage_int_stat(&env, 0), 157.9f, 0.05f),
          "Skywrath level30 INT = 157.9 (25 + 4.1*29 + attr)");
    env.heroes[0].level = 1;
    CHECK(nearf(d2_hero_skywrath_mage_int_stat(&env, 0), 25.0f),
          "Skywrath level1 INT = 25");
    env.heroes[0].level = 30;

    /* Q Arcane Bolt rank4: 150 + 150% of 157.9 = 386.85 magic -> 290.14. */
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_skywrath_mage_cast(&env, &ext, nullptr, 0, 0,
                                        0.0f, 0.0f, 5);
    CHECK(ok == 1, "Skywrath Q Arcane Bolt cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 290.1375f, 0.05f),
          "Skywrath Arcane Bolt rank4 150+1.5*157.9 magic -> 290.14 dealt");
    init_duel(&env, &ext, 101, 1200.0f);
    CHECK(d2_hero_skywrath_mage_cast(&env, &ext, nullptr, 0, 0,
                                     0.0f, 0.0f, 5) == 0,
          "Skywrath Arcane Bolt rejects target outside 875 range");
    CHECK(nearf(d2_hero_skywrath_mage_arcane_bolt_base_damage(1), 60.0f) &&
          nearf(d2_hero_skywrath_mage_arcane_bolt_base_damage(4), 150.0f) &&
          nearf(d2_hero_skywrath_mage_arcane_bolt_int_multiplier(), 1.5f) &&
          nearf(d2_hero_skywrath_mage_arcane_bolt_damage(1, 25.0f), 97.5f) &&
          nearf(d2_hero_skywrath_mage_arcane_bolt_damage(4, 157.9f),
                386.85f, 0.02f) &&
          nearf(d2_hero_skywrath_mage_arcane_bolt_range(), 875.0f) &&
          nearf(d2_hero_skywrath_mage_arcane_bolt_speed(), 500.0f),
          "Skywrath Arcane Bolt rank helpers");

    /* W Concussive Shot rank4: 250u AoE around target, 300 magic + 40% slow. */
    init_duel(&env, &ext, 101, 500.0f);
    add_enemy(&env, 6, 700.0f, 0.0f);
    add_enemy(&env, 7, 900.0f, 0.0f);
    float h5 = env.heroes[5].hp, h6 = env.heroes[6].hp, h7 = env.heroes[7].hp;
    ok = d2_hero_skywrath_mage_cast(&env, &ext, nullptr, 0, 1,
                                    0.0f, 0.0f, 5);
    CHECK(ok == 1, "Skywrath W Concussive Shot cast succeeds");
    CHECK(nearf(h5 - env.heroes[5].hp, 225.0f, 0.01f) &&
          nearf(h6 - env.heroes[6].hp, 225.0f, 0.01f) &&
          nearf(env.heroes[7].hp, h7),
          "Skywrath Concussive Shot 250u AoE 300 magic (225 dealt)");
    D2Modifier *cs5 = find_mod(&ext, 5, D2_MOD_SWM_CONCUSSIVE_SLOW);
    D2Modifier *cs6 = find_mod(&ext, 6, D2_MOD_SWM_CONCUSSIVE_SLOW);
    CHECK(cs5 != nullptr && cs6 != nullptr &&
          nearf(cs5->duration, 4.0f) && nearf(cs5->delta_ms_pct, -0.40f) &&
          nearf(env.heroes[5].slow_pct, 0.40f) &&
          nearf(env.heroes[5].slow_timer, 4.0f) &&
          find_mod(&ext, 7, D2_MOD_SWM_CONCUSSIVE_SLOW) == nullptr,
          "Skywrath Concussive Shot -40% slow 4s in 250u only");
    CHECK(nearf(d2_hero_skywrath_mage_concussive_shot_damage(1), 120.0f) &&
          nearf(d2_hero_skywrath_mage_concussive_shot_damage(4), 300.0f) &&
          nearf(d2_hero_skywrath_mage_concussive_shot_slow_pct(), 0.40f) &&
          nearf(d2_hero_skywrath_mage_concussive_shot_slow_duration(), 4.0f) &&
          nearf(d2_hero_skywrath_mage_concussive_shot_radius(), 250.0f) &&
          nearf(d2_hero_skywrath_mage_concussive_shot_launch_range(),
                1600.0f) &&
          nearf(d2_hero_skywrath_mage_concussive_shot_speed(), 800.0f),
          "Skywrath Concussive Shot rank helpers");

    /* E Ancient Seal rank4: 6s silence + -28% MR, damage becomes 96/100. */
    init_duel(&env, &ext, 101, 500.0f);
    ok = d2_hero_skywrath_mage_cast(&env, &ext, nullptr, 0, 2,
                                    0.0f, 0.0f, 5);
    CHECK(ok == 1, "Skywrath E Ancient Seal cast succeeds");
    D2Modifier *seal = find_mod(&ext, 5, D2_MOD_SWM_ANCIENT_SEAL);
    CHECK(seal != nullptr && nearf(seal->duration, 6.0f) &&
          nearf(seal->delta_mr, -0.28f) &&
          (seal->state_mask & D2_STATE_SILENCED) != 0u &&
          nearf(env.heroes[5].silence_timer, 6.0f),
          "Skywrath Ancient Seal rank4 6s silence + -28% MR");
    float shp = env.heroes[5].hp;
    d2_hc_deal_hero_damage(&env, &ext, 0, 5, 100.0f, D2_DMG_MAGICAL, 0);
    CHECK(nearf(shp - env.heroes[5].hp, 96.0f, 0.05f),
          "Skywrath Ancient Seal raises 100 magic to 96 dealt (4% MR)");
    init_duel(&env, &ext, 101, 1000.0f);
    CHECK(d2_hero_skywrath_mage_cast(&env, &ext, nullptr, 0, 2,
                                     0.0f, 0.0f, 5) == 0,
          "Skywrath Ancient Seal rejects target outside 850 range");
    CHECK(nearf(d2_hero_skywrath_mage_ancient_seal_resist_debuff(1), 16.0f) &&
          nearf(d2_hero_skywrath_mage_ancient_seal_resist_debuff(4), 28.0f) &&
          nearf(d2_hero_skywrath_mage_ancient_seal_duration(1), 3.0f) &&
          nearf(d2_hero_skywrath_mage_ancient_seal_duration(4), 6.0f) &&
          nearf(d2_hero_skywrath_mage_ancient_seal_range(1), 700.0f) &&
          nearf(d2_hero_skywrath_mage_ancient_seal_range(4), 850.0f),
          "Skywrath Ancient Seal rank helpers");

    /* R Mystic Flare rank3: 20 ticks of 1450 magic over 2s in 170u. */
    init_duel(&env, &ext, 101, 500.0f);
    ok = d2_hero_skywrath_mage_cast(&env, &ext, nullptr, 0, 3,
                                    500.0f, 0.0f, -1);
    CHECK(ok == 1, "Skywrath R Mystic Flare cast succeeds");
    D2Thinker *mf = find_thinker(&ext, D2_FX_SWM_MYSTIC_FLARE);
    CHECK(mf != nullptr, "Skywrath Mystic Flare spawns D2Thinker");
    if (mf) {
        CHECK(nearf(mf->x, 500.0f) && nearf(mf->y, 0.0f) &&
              nearf(mf->radius, 170.0f) && nearf(mf->delay, 0.0f) &&
              nearf(mf->duration, 2.0f) && nearf(mf->interval, 0.1f) &&
              nearf(mf->dmg, 72.5f, 0.01f) &&
              mf->dmg_type == D2_DMG_MAGICAL && mf->pierces_bkb == 0u,
              "Skywrath Mystic Flare 170u, 2s, 0.1s, 72.5/tick vs 1 hero");
    }
    float mfh = env.heroes[5].hp;
    for (int k = 0; k < 20; ++k) {
        d2_hc_deal_hero_damage(&env, &ext, 0, 5, 72.5f, D2_DMG_MAGICAL, 0);
    }
    CHECK(nearf(mfh - env.heroes[5].hp, 1087.5f, 0.5f),
          "Skywrath Mystic Flare 20 x 72.5 magic = 1087.5 dealt (1450 total)");

    /* Mystic Flare divided between two enemy heroes: 36.25/tick each. */
    init_duel(&env, &ext, 101, 500.0f);
    add_enemy(&env, 6, 520.0f, 0.0f);
    ok = d2_hero_skywrath_mage_cast(&env, &ext, nullptr, 0, 3,
                                    500.0f, 0.0f, -1);
    D2Thinker *mf2 = find_thinker(&ext, D2_FX_SWM_MYSTIC_FLARE);
    CHECK(ok == 1 && mf2 != nullptr && nearf(mf2->dmg, 36.25f, 0.01f),
          "Skywrath Mystic Flare divided among 2 heroes = 36.25/tick");

    /* Clamp to 1200 cast range. */
    init_duel(&env, &ext, 101, 500.0f);
    ok = d2_hero_skywrath_mage_cast(&env, &ext, nullptr, 0, 3,
                                    5000.0f, 0.0f, -1);
    D2Thinker *mfc = find_thinker(&ext, D2_FX_SWM_MYSTIC_FLARE);
    CHECK(ok == 1 && mfc != nullptr && nearf(mfc->x, 1200.0f) &&
          nearf(mfc->y, 0.0f),
          "Skywrath Mystic Flare clamps cast point to 1200 range");
    CHECK(nearf(d2_hero_skywrath_mage_mystic_flare_damage(1), 800.0f) &&
          nearf(d2_hero_skywrath_mage_mystic_flare_damage(2), 1125.0f) &&
          nearf(d2_hero_skywrath_mage_mystic_flare_damage(3), 1450.0f) &&
          nearf(d2_hero_skywrath_mage_mystic_flare_duration(), 2.0f) &&
          nearf(d2_hero_skywrath_mage_mystic_flare_interval(), 0.1f) &&
          nearf(d2_hero_skywrath_mage_mystic_flare_radius(), 170.0f) &&
          nearf(d2_hero_skywrath_mage_mystic_flare_range(), 1200.0f) &&
          d2_hero_skywrath_mage_mystic_flare_ticks() == 20 &&
          nearf(d2_hero_skywrath_mage_mystic_flare_tick_damage(3, 1), 72.5f) &&
          nearf(d2_hero_skywrath_mage_mystic_flare_tick_damage(3, 2), 36.25f),
          "Skywrath Mystic Flare rank helpers");
}

/* ===================== Abaddon (102) ===================== */
static void test_abaddon() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Mist Coil rank4: 320 magic (240 dealt) + 128 pure self damage. */
    init_duel(&env, &ext, 102, 500.0f);
    float hp0 = env.heroes[5].hp, chp0 = env.heroes[0].hp;
    int ok = d2_hero_abaddon_cast(&env, &ext, nullptr, 0, 0,
                                  0.0f, 0.0f, 5);
    CHECK(ok == 1, "Abaddon Q Mist Coil cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 240.0f, 0.01f),
          "Abaddon Mist Coil rank4 320 magic -> 240 dealt");
    CHECK(nearf(chp0 - env.heroes[0].hp, 128.0f, 0.01f),
          "Abaddon Mist Coil self pure damage 40% of 320 = 128");
    D2Modifier *mc = find_mod(&ext, 5, D2_MOD_ABADDON_MIST_COIL_EFFECT);
    CHECK(mc != nullptr && nearf(mc->duration, 1.0f),
          "Abaddon Mist Coil 1s effect modifier at rank4");

    /* Q ally target heals for 320 and does not hurt caster. */
    init_duel(&env, &ext, 102, 500.0f);
    add_ally(&env, 1, 300.0f, 0.0f, 2000.0f, 1000.0f);
    ok = d2_hero_abaddon_cast(&env, &ext, nullptr, 0, 0, 300.0f, 0.0f, 1);
    CHECK(ok == 1 && nearf(env.heroes[1].hp, 1320.0f, 0.01f) &&
          nearf(env.heroes[0].hp, 2420.0f),
          "Abaddon Mist Coil heals ally 320 with no self damage");
    CHECK(nearf(d2_hero_abaddon_death_coil_damage(1), 95.0f) &&
          nearf(d2_hero_abaddon_death_coil_damage(4), 320.0f) &&
          nearf(d2_hero_abaddon_death_coil_self_pct(), 0.40f) &&
          nearf(d2_hero_abaddon_death_coil_self_damage(1), 38.0f) &&
          nearf(d2_hero_abaddon_death_coil_self_damage(4), 128.0f) &&
          nearf(d2_hero_abaddon_death_coil_effect_duration(1), 0.7f) &&
          nearf(d2_hero_abaddon_death_coil_effect_duration(4), 1.0f) &&
          nearf(d2_hero_abaddon_death_coil_range(), 625.0f),
          "Abaddon Mist Coil rank helpers");

    /* W Aphotic Shield rank4: strong dispel + 210 barrier + 675u explosion. */
    init_duel(&env, &ext, 102, 500.0f);
    add_ally(&env, 1, 200.0f, 0.0f, 2000.0f, 2000.0f);
    apply_test_stun(&env, &ext, 1, 4.0f);
    CHECK(find_mod(&ext, 1, 9999u) != nullptr &&
          nearf(env.heroes[1].stun_timer, 4.0f),
          "Abaddon test setup stun on ally");
    ok = d2_hero_abaddon_cast(&env, &ext, nullptr, 0, 1, 200.0f, 0.0f, 1);
    CHECK(ok == 1, "Abaddon W Aphotic Shield cast succeeds");
    CHECK(find_mod(&ext, 1, 9999u) == nullptr &&
          nearf(env.heroes[1].stun_timer, 0.0f),
          "Abaddon Aphotic Shield strong dispel clears stun");
    D2Modifier *sh = find_mod(&ext, 1, D2_MOD_ABADDON_APHOTIC_SHIELD);
    CHECK(sh != nullptr && nearf(sh->duration, 12.0f) &&
          nearf(sh->dot_dmg, -210.0f) && nearf(sh->tick_interval, 0.0f),
          "Abaddon Aphotic Shield rank4 210 barrier for 12s");
    D2Thinker *ex = find_thinker(&ext, D2_FX_ABADDON_APHOTIC_SHIELD);
    CHECK(ex != nullptr && nearf(ex->x, 200.0f) && nearf(ex->y, 0.0f) &&
          nearf(ex->radius, 675.0f) && nearf(ex->delay, 12.0f) &&
          nearf(ex->dmg, 210.0f) && ex->dmg_type == D2_DMG_MAGICAL,
          "Abaddon Aphotic Shield explosion 675u 210 magic after 12s");
    float a1 = d2_hero_abaddon_aphotic_shield_absorb_damage(&ext, 1, 100.0f);
    CHECK(nearf(a1, 100.0f) && sh != nullptr &&
          nearf(sh->dot_dmg, -110.0f),
          "Abaddon Aphotic Shield absorbs 100 of 210 barrier");
    float a2 = d2_hero_abaddon_aphotic_shield_absorb_damage(&ext, 1, 150.0f);
    CHECK(nearf(a2, 110.0f) &&
          find_mod(&ext, 1, D2_MOD_ABADDON_APHOTIC_SHIELD) == nullptr,
          "Abaddon Aphotic Shield absorbs remaining 110 then breaks");
    float ehp = env.heroes[5].hp;
    d2_hc_deal_hero_damage(&env, &ext, 0, 5, 210.0f, D2_DMG_MAGICAL, 0);
    CHECK(nearf(ehp - env.heroes[5].hp, 157.5f, 0.05f),
          "Abaddon Aphotic Shield explosion 210 magic -> 157.5 dealt");
    CHECK(nearf(d2_hero_abaddon_aphotic_shield_absorb(1), 120.0f) &&
          nearf(d2_hero_abaddon_aphotic_shield_absorb(4), 210.0f) &&
          nearf(d2_hero_abaddon_aphotic_shield_duration(), 12.0f) &&
          nearf(d2_hero_abaddon_aphotic_shield_radius(), 675.0f) &&
          nearf(d2_hero_abaddon_aphotic_shield_cast_range(), 550.0f),
          "Abaddon Aphotic Shield rank helpers");

    /* E Curse of Avernus / Frostmourne: stacking slow/AS/dot, 4th silences. */
    init_duel(&env, &ext, 102, 150.0f);
    ok = d2_hero_abaddon_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1 &&
          find_mod(&ext, 0, D2_MOD_ABADDON_FROSTMOURNE_PASSIVE) != nullptr,
          "Abaddon E Curse of Avernus passive applied");
    float thp = env.heroes[5].hp;
    int atk = d2_hero_abaddon_frostmourne_attack(&env, &ext, 0, 5, 100.0f);
    CHECK(atk == 1 && nearf(thp - env.heroes[5].hp, 100.0f, 0.01f),
          "Abaddon Frostmourne attack deals 100 physical");
    D2Modifier *fd = find_mod(&ext, 5, D2_MOD_ABADDON_FROSTMOURNE_DEBUFF);
    CHECK(fd != nullptr && nearf(fd->duration, 3.0f) &&
          nearf(fd->delta_ms_pct, -0.25f) && nearf(fd->delta_as, -30.0f) &&
          nearf(fd->tick_interval, 0.5f) && nearf(fd->dot_dmg, 18.0f) &&
          fd->dot_dmg_type == D2_DMG_MAGICAL && fd->stacks == 1 &&
          nearf(env.heroes[5].slow_pct, 0.25f),
          "Abaddon Frostmourne rank4 -25% MS/-30 AS + 36 DPS (0.5s ticks)");
    D2Modifier *fb = find_mod(&ext, 0, D2_MOD_ABADDON_FROSTMOURNE_BUFF);
    CHECK(fb != nullptr && nearf(fb->duration, 3.0f) &&
          nearf(fb->delta_as, 45.0f),
          "Abaddon Frostmourne self +45 AS for 3s");
    float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 0.5f, &pd, &md, &pur, &heal);
    CHECK(nearf(md, 18.0f, 0.01f),
          "Abaddon Frostmourne burn ticks 18 magic per 0.5s");
    d2_hero_abaddon_frostmourne_attack(&env, &ext, 0, 5, 0.0f);
    d2_hero_abaddon_frostmourne_attack(&env, &ext, 0, 5, 0.0f);
    d2_hero_abaddon_frostmourne_attack(&env, &ext, 0, 5, 0.0f);
    D2Modifier *fd4 = find_mod(&ext, 5, D2_MOD_ABADDON_FROSTMOURNE_DEBUFF);
    CHECK(fd4 != nullptr && fd4->stacks == 4 &&
          (fd4->state_mask & D2_STATE_SILENCED) != 0u &&
          nearf(env.heroes[5].silence_timer, 3.0f),
          "Abaddon Curse of Avernus 4th stack silences 3s");
    init_duel(&env, &ext, 102, 150.0f);
    d2_hero_abaddon_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    d2_hero_abaddon_curse_of_avernus_attack(&env, &ext, 0, 5, 0.0f);
    CHECK(find_mod(&ext, 5, D2_MOD_ABADDON_FROSTMOURNE_DEBUFF) != nullptr,
          "Abaddon Curse of Avernus alias applies debuff");
    CHECK(nearf(d2_hero_abaddon_frostmourne_as_slow(1), 15.0f) &&
          nearf(d2_hero_abaddon_frostmourne_as_slow(4), 30.0f) &&
          nearf(d2_hero_abaddon_frostmourne_dps(1), 12.0f) &&
          nearf(d2_hero_abaddon_frostmourne_dps(4), 36.0f) &&
          nearf(d2_hero_abaddon_frostmourne_slow_pct(1), 0.10f) &&
          nearf(d2_hero_abaddon_frostmourne_slow_pct(4), 0.25f) &&
          nearf(d2_hero_abaddon_frostmourne_self_as_bonus(1), 22.5f) &&
          nearf(d2_hero_abaddon_frostmourne_self_as_bonus(4), 45.0f) &&
          nearf(d2_hero_abaddon_frostmourne_duration(), 3.0f) &&
          nearf(d2_hero_abaddon_frostmourne_tick_interval(), 0.5f) &&
          d2_hero_abaddon_frostmourne_max_stacks() == 4,
          "Abaddon Curse of Avernus rank helpers");

    /* R Borrowed Time rank3: strong dispel + 6s invuln/damage->heal. */
    init_duel(&env, &ext, 102, 500.0f);
    apply_test_stun(&env, &ext, 0, 3.0f);
    CHECK(find_mod(&ext, 0, 9999u) != nullptr,
          "Abaddon test setup stun on self");
    ok = d2_hero_abaddon_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && find_mod(&ext, 0, 9999u) == nullptr &&
          nearf(env.heroes[0].stun_timer, 0.0f),
          "Abaddon Borrowed Time strong dispel clears stun");
    D2Modifier *bt = find_mod(&ext, 0, D2_MOD_ABADDON_BORROWED_TIME);
    CHECK(bt != nullptr && nearf(bt->duration, 6.0f) &&
          (bt->state_mask & D2_STATE_INVULN) != 0u,
          "Abaddon Borrowed Time rank3 6s invulnerability");
    CHECK(nearf(d2_hc_deal_hero_damage(&env, &ext, 0, 0, 500.0f,
                                       D2_DMG_PURE, 1), 0.0f),
          "Abaddon Borrowed Time blocks incoming damage");
    env.heroes[0].hp = 1000.0f;
    float healed = d2_hero_abaddon_borrowed_time_heal(&env, &ext, 0, 500.0f);
    CHECK(nearf(healed, 500.0f) && nearf(env.heroes[0].hp, 1500.0f),
          "Abaddon Borrowed Time converts 500 damage into healing");
    CHECK(nearf(d2_hero_abaddon_borrowed_time_duration(1), 4.0f) &&
          nearf(d2_hero_abaddon_borrowed_time_duration(2), 5.0f) &&
          nearf(d2_hero_abaddon_borrowed_time_duration(3), 6.0f) &&
          nearf(d2_hero_abaddon_borrowed_time_threshold(), 400.0f),
          "Abaddon Borrowed Time rank helpers");
}

/* ===================== Elder Titan (103) ===================== */
static void test_elder_titan() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Echo Stomp rank4: two delayed thinkers (magic+physical), sleep 4.4s. */
    init_duel(&env, &ext, 103, 200.0f);
    int ok = d2_hero_elder_titan_cast(&env, &ext, nullptr, 0, 0,
                                      0.0f, 0.0f, -1);
    CHECK(ok == 1, "Elder Titan Q Echo Stomp cast succeeds");
    D2Thinker *tm = find_thinker(&ext, D2_FX_ET_ECHO_STOMP_MAGIC);
    D2Thinker *tp = find_thinker(&ext, D2_FX_ET_ECHO_STOMP_PHYS);
    CHECK(tm != nullptr && tp != nullptr,
          "Elder Titan Echo Stomp spawns magical + physical D2Thinkers");
    if (tm) {
        CHECK(nearf(tm->x, 0.0f) && nearf(tm->y, 0.0f) &&
              nearf(tm->radius, 475.0f) && nearf(tm->delay, 1.3f) &&
              nearf(tm->dmg, 200.0f) &&
              tm->dmg_type == D2_DMG_MAGICAL &&
              tm->apply_mod_id == D2_MOD_ET_ECHO_STOMP_SLEEP &&
              nearf(tm->apply_mod_dur, 4.4f) &&
              (tm->apply_state_mask & D2_STATE_STUNNED) != 0u &&
              (tm->apply_mod_flags & D2_MOD_FLAG_DEBUFF) != 0u,
              "Elder Titan Echo Stomp magic thinker 200, 475u, 1.3s, 4.4s sleep");
        D2Modifier sm{};
        sm.mod_id = tm->apply_mod_id;
        sm.caster_slot = tm->caster_slot;
        sm.flags = tm->apply_mod_flags;
        sm.duration = tm->apply_mod_dur;
        sm.state_mask = tm->apply_state_mask;
        d2_hc_apply_mod(&env, &ext, 5, &sm);
        CHECK(find_mod(&ext, 5, D2_MOD_ET_ECHO_STOMP_SLEEP) != nullptr &&
              nearf(env.heroes[5].stun_timer, 4.4f),
              "Elder Titan Echo Stomp sleep mirrors stun_timer 4.4s");
    }
    if (tp) {
        CHECK(nearf(tp->delay, 1.3f) && nearf(tp->radius, 475.0f) &&
              nearf(tp->dmg, 200.0f) &&
              tp->dmg_type == D2_DMG_PHYSICAL,
              "Elder Titan Echo Stomp physical thinker 200, 475u, 1.3s");
    }
    float hp0 = env.heroes[5].hp;
    d2_hc_deal_hero_damage(&env, &ext, 0, 5, 200.0f, D2_DMG_MAGICAL, 0);
    d2_hc_deal_hero_damage(&env, &ext, 0, 5, 200.0f, D2_DMG_PHYSICAL, 0);
    CHECK(nearf(hp0 - env.heroes[5].hp, 350.0f, 0.05f),
          "Elder Titan Echo Stomp 200 physical + 200 magic (150) = 350");
    CHECK(nearf(d2_hero_elder_titan_echo_stomp_damage(1), 65.0f) &&
          nearf(d2_hero_elder_titan_echo_stomp_damage(4), 200.0f) &&
          nearf(d2_hero_elder_titan_echo_stomp_sleep(1), 2.0f) &&
          nearf(d2_hero_elder_titan_echo_stomp_sleep(4), 4.4f) &&
          nearf(d2_hero_elder_titan_echo_stomp_initial_stun(), 0.2f) &&
          nearf(d2_hero_elder_titan_echo_stomp_wake_limit(1), 100.0f) &&
          nearf(d2_hero_elder_titan_echo_stomp_wake_limit(4), 250.0f) &&
          nearf(d2_hero_elder_titan_echo_stomp_radius(), 475.0f) &&
          nearf(d2_hero_elder_titan_echo_stomp_cast_time(), 1.7f) &&
          nearf(d2_hero_elder_titan_echo_stomp_delay(), 1.3f),
          "Elder Titan Echo Stomp rank helpers");

    /* W Ancestral Spirit rank4: 50 magic wave + 80 dmg/+7% MS self buff. */
    init_duel(&env, &ext, 103, 400.0f);
    ok = d2_hero_elder_titan_cast(&env, &ext, nullptr, 0, 1,
                                  1200.0f, 0.0f, -1);
    CHECK(ok == 1, "Elder Titan W Ancestral Spirit cast succeeds");
    D2LinearWave *aw = find_wave(&ext, D2_FX_ET_ANCESTRAL_SPIRIT);
    CHECK(aw != nullptr, "Elder Titan Ancestral Spirit spawns D2LinearWave");
    if (aw) {
        CHECK(nearf(aw->dmg, 50.0f) && aw->dmg_type == D2_DMG_MAGICAL &&
              aw->pierces_bkb == 0u && nearf(aw->max_dist, 1200.0f) &&
              nearf(aw->start_radius, 275.0f) &&
              nearf(aw->end_radius, 275.0f) &&
              nearf(aw->vx, 900.0f, 0.1f) && nearf(aw->vy, 0.0f),
              "Elder Titan Ancestral Spirit 50 magic, 900 u/s, 275u, 1200");
    }
    D2Modifier *ab = find_mod(&ext, 0, D2_MOD_ET_ANCESTRAL_BUFF);
    CHECK(ab != nullptr && nearf(ab->duration, 10.0f) &&
          nearf(ab->delta_dmg, 80.0f) && nearf(ab->delta_ms_pct, 0.07f),
          "Elder Titan Ancestral Spirit rank4 +80 dmg/+7% MS for 10s");
    init_duel(&env, &ext, 103, 400.0f);
    CHECK(d2_hero_elder_titan_ancestral_spirit_buff(&env, &ext, 0, 10, 10, 4) == 1,
          "Elder Titan Ancestral Spirit buff helper applies");
    D2Modifier *capb = find_mod(&ext, 0, D2_MOD_ET_ANCESTRAL_BUFF);
    CHECK(capb != nullptr && nearf(capb->delta_dmg, 950.0f) &&
          nearf(capb->delta_ms_pct, 0.40f),
          "Elder Titan Ancestral Spirit MS capped at 40% (950 bonus dmg)");
    CHECK(nearf(d2_hero_elder_titan_ancestral_spirit_pass_damage(), 50.0f) &&
          nearf(d2_hero_elder_titan_ancestral_spirit_hero_damage(1), 17.0f) &&
          nearf(d2_hero_elder_titan_ancestral_spirit_hero_damage(4), 80.0f) &&
          nearf(d2_hero_elder_titan_ancestral_spirit_creep_damage(1), 3.0f) &&
          nearf(d2_hero_elder_titan_ancestral_spirit_creep_damage(4), 15.0f) &&
          nearf(d2_hero_elder_titan_ancestral_spirit_ms_pct(1), 4.0f) &&
          nearf(d2_hero_elder_titan_ancestral_spirit_ms_pct(4), 7.0f) &&
          nearf(d2_hero_elder_titan_ancestral_spirit_creep_ms_pct(), 1.5f) &&
          nearf(d2_hero_elder_titan_ancestral_spirit_ms_cap(), 0.40f) &&
          nearf(d2_hero_elder_titan_ancestral_spirit_buff_duration(), 10.0f) &&
          nearf(d2_hero_elder_titan_ancestral_spirit_radius(), 275.0f) &&
          nearf(d2_hero_elder_titan_ancestral_spirit_speed(), 900.0f) &&
          nearf(d2_hero_elder_titan_ancestral_spirit_range(), 1200.0f),
          "Elder Titan Ancestral Spirit rank helpers");

    /* E Natural Order rank4: -100% base armor/MR in 375u aura. */
    init_duel(&env, &ext, 103, 300.0f);
    env.heroes[5].armor = 20.0f;
    add_enemy(&env, 6, 1000.0f, 0.0f);
    env.heroes[6].armor = 20.0f;
    ok = d2_hero_elder_titan_cast(&env, &ext, nullptr, 0, 2,
                                  0.0f, 0.0f, -1);
    CHECK(ok == 1 &&
          find_mod(&ext, 0, D2_MOD_ET_NATURAL_ORDER_PASSIVE) != nullptr,
          "Elder Titan E Natural Order passive applied");
    D2Modifier *no = find_mod(&ext, 5, D2_MOD_ET_NATURAL_ORDER_DEBUFF);
    CHECK(no != nullptr && nearf(no->duration, 1.1f) &&
          nearf(no->delta_armor, -20.0f) && nearf(no->delta_mr, -0.25f) &&
          find_mod(&ext, 6, D2_MOD_ET_NATURAL_ORDER_DEBUFF) == nullptr,
          "Elder Titan Natural Order rank4 -100% base armor/MR within 375u");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(agg.armor, -20.0f) && nearf(agg.mr, -0.25f),
          "Elder Titan Natural Order aggregate armor/MR");
    float nhp = env.heroes[5].hp;
    d2_hc_deal_hero_damage(&env, &ext, 0, 5, 100.0f, D2_DMG_PHYSICAL, 0);
    d2_hc_deal_hero_damage(&env, &ext, 0, 5, 100.0f, D2_DMG_MAGICAL, 0);
    CHECK(nearf(nhp - env.heroes[5].hp, 193.75f, 0.05f),
          "Elder Titan Natural Order 100 phys + 100 magic (93.75) = 193.75");
    CHECK(nearf(d2_hero_elder_titan_natural_order_armor_pct(1), 40.0f) &&
          nearf(d2_hero_elder_titan_natural_order_armor_pct(4), 100.0f) &&
          nearf(d2_hero_elder_titan_natural_order_mr_pct(4), 100.0f) &&
          nearf(d2_hero_elder_titan_natural_order_radius(), 375.0f),
          "Elder Titan Natural Order rank helpers");

    /* R Earth Splitter rank3: 2.7182s delay, 50% max HP split 50/50, BKB pierce. */
    init_duel(&env, &ext, 103, 500.0f);
    ok = d2_hero_elder_titan_cast(&env, &ext, nullptr, 0, 3,
                                  500.0f, 0.0f, -1);
    CHECK(ok == 1, "Elder Titan R Earth Splitter cast succeeds");
    D2Thinker *em = find_thinker(&ext, D2_FX_ET_EARTH_SPLITTER_MAGIC);
    D2Thinker *ep = find_thinker(&ext, D2_FX_ET_EARTH_SPLITTER_PHYS);
    CHECK(em != nullptr && ep != nullptr,
          "Elder Titan Earth Splitter spawns magical + physical thinkers");
    if (em) {
        CHECK(nearf(em->x, 500.0f) && nearf(em->y, 0.0f) &&
              nearf(em->radius, 315.0f) && nearf(em->delay, 2.7182f) &&
              nearf(em->dmg, 1405.0f, 0.01f) &&
              em->dmg_type == D2_DMG_MAGICAL && em->pierces_bkb == 1u &&
              em->apply_mod_id == D2_MOD_ET_EARTH_SPLITTER_SLOW &&
              nearf(em->apply_mod_dur, 5.0f) &&
              nearf(em->apply_ms_pct, -0.50f) &&
              (em->apply_mod_flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
              "Elder Titan Earth Splitter magic half 1405, 315u, 2.7182s, slow 50% 5s");
    }
    if (ep) {
        CHECK(nearf(ep->delay, 2.7182f) && nearf(ep->radius, 315.0f) &&
              nearf(ep->dmg, 1405.0f, 0.01f) &&
              ep->dmg_type == D2_DMG_PHYSICAL && ep->pierces_bkb == 1u,
              "Elder Titan Earth Splitter physical half 1405 BKB-piercing");
    }
    env.heroes[5].bkb_timer = 10.0f;
    float ehp = env.heroes[5].hp;
    d2_hc_deal_hero_damage(&env, &ext, 0, 5, 1405.0f, D2_DMG_MAGICAL, 1);
    d2_hc_deal_hero_damage(&env, &ext, 0, 5, 1405.0f, D2_DMG_PHYSICAL, 1);
    CHECK(nearf(ehp - env.heroes[5].hp, 2458.75f, 0.05f),
          "Elder Titan Earth Splitter vs BKB: 1053.75 magic + 1405 phys");
    if (em) {
        D2Modifier sl{};
        sl.mod_id = em->apply_mod_id;
        sl.caster_slot = em->caster_slot;
        sl.flags = em->apply_mod_flags;
        sl.duration = em->apply_mod_dur;
        sl.delta_ms_pct = em->apply_ms_pct;
        d2_hc_apply_mod(&env, &ext, 5, &sl);
        CHECK(nearf(env.heroes[5].slow_pct, 0.50f) &&
              nearf(env.heroes[5].slow_timer, 5.0f),
              "Elder Titan Earth Splitter -50% slow 5s through BKB");
    }
    init_duel(&env, &ext, 103, 500.0f);
    ok = d2_hero_elder_titan_cast(&env, &ext, nullptr, 0, 3,
                                  5000.0f, 0.0f, -1);
    D2Thinker *emc = find_thinker(&ext, D2_FX_ET_EARTH_SPLITTER_MAGIC);
    CHECK(ok == 1 && emc != nullptr && nearf(emc->x, 2400.0f) &&
          nearf(emc->y, 0.0f),
          "Elder Titan Earth Splitter clamps to 2400 range");
    CHECK(nearf(d2_hero_elder_titan_earth_splitter_damage_pct(1), 34.0f) &&
          nearf(d2_hero_elder_titan_earth_splitter_damage_pct(2), 42.0f) &&
          nearf(d2_hero_elder_titan_earth_splitter_damage_pct(3), 50.0f) &&
          nearf(d2_hero_elder_titan_earth_splitter_split_damage(3, 5620.0f),
                1405.0f) &&
          nearf(d2_hero_elder_titan_earth_splitter_slow_pct(1), 40.0f) &&
          nearf(d2_hero_elder_titan_earth_splitter_slow_pct(3), 50.0f) &&
          nearf(d2_hero_elder_titan_earth_splitter_slow_duration(1), 3.0f) &&
          nearf(d2_hero_elder_titan_earth_splitter_slow_duration(3), 5.0f) &&
          nearf(d2_hero_elder_titan_earth_splitter_delay(), 2.7182f) &&
          nearf(d2_hero_elder_titan_earth_splitter_cast_point(), 0.4f) &&
          nearf(d2_hero_elder_titan_earth_splitter_radius(), 315.0f) &&
          nearf(d2_hero_elder_titan_earth_splitter_range(), 2400.0f),
          "Elder Titan Earth Splitter rank helpers");
}

/* ===================== Legion Commander (104) ===================== */
static void test_legion_commander() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Overwhelming Odds rank4: 130+130*2=390 magic -> 292.5 each. */
    init_duel(&env, &ext, 104, 300.0f);
    add_enemy(&env, 6, 400.0f, 0.0f);
    float h5 = env.heroes[5].hp, h6 = env.heroes[6].hp;
    int ok = d2_hero_legion_commander_cast(&env, &ext, nullptr, 0, 0,
                                           0.0f, 0.0f, -1);
    CHECK(ok == 1, "Legion Q Overwhelming Odds cast succeeds");
    CHECK(nearf(h5 - env.heroes[5].hp, 292.5f, 0.05f) &&
          nearf(h6 - env.heroes[6].hp, 292.5f, 0.05f),
          "Legion Overwhelming Odds rank4 2 heroes = 390 magic (292.5)");
    D2Modifier *slow5 = find_mod(&ext, 5, D2_MOD_LC_INTIMIDATE_SLOW);
    CHECK(slow5 != nullptr && nearf(slow5->duration, 0.3f) &&
          nearf(slow5->delta_ms_pct, -1.0f) &&
          nearf(env.heroes[5].slow_pct, 1.0f) &&
          nearf(env.heroes[5].slow_timer, 0.3f),
          "Legion Overwhelming Odds -100% MS slow 0.3s");
    D2Modifier *buff = find_mod(&ext, 0, D2_MOD_LC_OVERWHELMING_ODDS);
    CHECK(buff != nullptr && nearf(buff->duration, 6.0f) &&
          nearf(buff->delta_as, 250.0f) &&
          nearf(buff->delta_ms_pct, 0.10f),
          "Legion Overwhelming Odds self +250 AS/+10% MS for 6s");
    CHECK(nearf(d2_mod_aggregate(&ext.mods[0]).as, 250.0f),
          "Legion Overwhelming Odds aggregate self AS");
    CHECK(nearf(d2_hero_legion_commander_overwhelming_odds_damage(1), 40.0f) &&
          nearf(d2_hero_legion_commander_overwhelming_odds_damage(4), 130.0f) &&
          nearf(d2_hero_legion_commander_overwhelming_odds_per_hero(4), 130.0f) &&
          nearf(d2_hero_legion_commander_overwhelming_odds_per_unit(1), 14.0f) &&
          nearf(d2_hero_legion_commander_overwhelming_odds_per_unit(4), 20.0f) &&
          nearf(d2_hero_legion_commander_overwhelming_odds_total_damage(
                    4, 2, 1), 410.0f) &&
          nearf(d2_hero_legion_commander_overwhelming_odds_as_bonus(1), 50.0f) &&
          nearf(d2_hero_legion_commander_overwhelming_odds_as_bonus(4), 125.0f) &&
          nearf(d2_hero_legion_commander_overwhelming_odds_slow_duration(), 0.3f) &&
          nearf(d2_hero_legion_commander_overwhelming_odds_duration(), 6.0f) &&
          nearf(d2_hero_legion_commander_overwhelming_odds_radius(), 600.0f),
          "Legion Overwhelming Odds rank helpers");

    /* W Press the Attack rank4: strong dispel + 60 HP/s + 22% MS + BKB 5s. */
    init_duel(&env, &ext, 104, 400.0f);
    add_ally(&env, 1, 200.0f, 0.0f, 2000.0f, 500.0f);
    apply_test_stun(&env, &ext, 1, 3.0f);
    CHECK(find_mod(&ext, 1, 9999u) != nullptr &&
          nearf(env.heroes[1].stun_timer, 3.0f),
          "Legion test setup stun on ally");
    ok = d2_hero_legion_commander_cast(&env, &ext, nullptr, 0, 1,
                                       200.0f, 0.0f, 1);
    CHECK(ok == 1, "Legion W Press the Attack cast succeeds");
    CHECK(find_mod(&ext, 1, 9999u) == nullptr &&
          nearf(env.heroes[1].stun_timer, 0.0f),
          "Legion Press the Attack strong dispel clears stun");
    D2Modifier *pta = find_mod(&ext, 1, D2_MOD_LC_PRESS_THE_ATTACK);
    CHECK(pta != nullptr && nearf(pta->duration, 5.0f) &&
          nearf(pta->delta_ms_pct, 0.22f) &&
          nearf(pta->dot_dmg, -60.0f) &&
          pta->dot_dmg_type == D2_DMG_PURE &&
          nearf(pta->tick_interval, 1.0f) &&
          (pta->state_mask & D2_STATE_BKB) != 0u,
          "Legion Press the Attack rank4 60 HP/s, +22% MS, BKB 5s");
    float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[1], 1.0f, &pd, &md, &pur, &heal);
    CHECK(nearf(heal, 60.0f, 0.01f),
          "Legion Press the Attack HoT heals 60 per 1s tick");
    d2_hc_heal(&env, 1, heal);
    CHECK(nearf(env.heroes[1].hp, 560.0f, 0.01f),
          "Legion Press the Attack heals ally 500 -> 560");
    CHECK(nearf(d2_hero_legion_commander_press_the_attack_duration(), 5.0f) &&
          nearf(d2_hero_legion_commander_press_the_attack_hp_regen(1), 24.0f) &&
          nearf(d2_hero_legion_commander_press_the_attack_hp_regen(4), 60.0f) &&
          nearf(d2_hero_legion_commander_press_the_attack_ms_pct(1), 13.0f) &&
          nearf(d2_hero_legion_commander_press_the_attack_ms_pct(4), 22.0f) &&
          nearf(d2_hero_legion_commander_press_the_attack_range(), 700.0f),
          "Legion Press the Attack rank helpers");

    /* E Moment of Courage rank4: PRD 25% counterattack + 85% lifesteal. */
    init_duel(&env, &ext, 104, 150.0f);
    ok = d2_hero_legion_commander_cast(&env, &ext, nullptr, 0, 2,
                                       0.0f, 0.0f, -1);
    CHECK(ok == 1 &&
          find_mod(&ext, 0, D2_MOD_LC_MOMENT_OF_COURAGE) != nullptr,
          "Legion E Moment of Courage passive applied");
    env.heroes[0].hp = 1000.0f;
    ext.prd_streak[0][2] = 100;
    float ahp = env.heroes[5].hp;
    int proc = d2_hero_legion_commander_moment_of_courage_attack(
        &env, &ext, 0, 5, 200.0f);
    CHECK(proc == 1 && ext.prd_streak[0][2] == 0,
          "Legion Moment of Courage forced PRD proc resets streak");
    CHECK(nearf(ahp - env.heroes[5].hp, 200.0f, 0.01f),
          "Legion Moment of Courage counterattacks for 200 physical");
    CHECK(nearf(env.heroes[0].hp, 1170.0f, 0.01f),
          "Legion Moment of Courage rank4 lifesteals 85% of 200 = 170");
    D2Modifier *mp = find_mod(&ext, 0, D2_MOD_LC_MOMENT_PROC_BUFF);
    CHECK(mp != nullptr && nearf(mp->duration, 1.0f),
          "Legion Moment of Courage 1s buff applied on proc");
    CHECK(d2_hero_legion_commander_moment_trigger_attacks(1) == 7 &&
          d2_hero_legion_commander_moment_trigger_attacks(2) == 6 &&
          d2_hero_legion_commander_moment_trigger_attacks(3) == 5 &&
          d2_hero_legion_commander_moment_trigger_attacks(4) == 4 &&
          nearf(d2_hero_legion_commander_moment_chance(1), 1.0f / 7.0f, 1e-4f) &&
          nearf(d2_hero_legion_commander_moment_chance(4), 0.25f) &&
          nearf(d2_hero_legion_commander_moment_lifesteal_pct(1), 55.0f) &&
          nearf(d2_hero_legion_commander_moment_lifesteal_pct(4), 85.0f) &&
          nearf(d2_hero_legion_commander_moment_secondary_damage_pct(), 1.0f) &&
          nearf(d2_hero_legion_commander_moment_buff_duration(), 1.0f),
          "Legion Moment of Courage rank helpers");

    /* R Duel rank3: BKB-piercing taunt/stun+silence+mute, +30 permanent dmg. */
    init_duel(&env, &ext, 104, 150.0f);
    env.heroes[5].bkb_timer = 10.0f;
    float dp = env.heroes[5].hp;
    ok = d2_hero_legion_commander_cast(&env, &ext, nullptr, 0, 3,
                                       150.0f, 0.0f, 5);
    CHECK(ok == 1 && nearf(env.heroes[5].hp, dp),
          "Legion R Duel cast succeeds without direct damage");
    D2Modifier *duel = find_mod(&ext, 5, D2_MOD_LC_DUEL);
    CHECK(duel != nullptr && nearf(duel->duration, 5.0f) &&
          (duel->flags & D2_MOD_FLAG_DEBUFF) != 0u &&
          (duel->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
          (duel->state_mask & D2_STATE_STUNNED) != 0u &&
          (duel->state_mask & D2_STATE_SILENCED) != 0u &&
          (duel->state_mask & D2_STATE_MUTED) != 0u &&
          nearf(env.heroes[5].stun_timer, 5.0f) &&
          nearf(env.heroes[5].silence_timer, 5.0f),
          "Legion Duel 5s BKB-piercing stun+silence+mute on target");
    D2Modifier *self_duel = find_mod(&ext, 0, D2_MOD_LC_DUEL);
    CHECK(self_duel != nullptr && nearf(self_duel->duration, 5.0f) &&
          (self_duel->state_mask & D2_STATE_MUTED) != 0u &&
          (self_duel->state_mask & D2_STATE_STUNNED) == 0u,
          "Legion Duel caster holds muted duel link");
    float r1 = d2_hero_legion_commander_duel_win(&env, &ext, 0, 0);
    CHECK(nearf(r1, 30.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 30.0f) &&
          find_mod(&ext, 5, D2_MOD_LC_DUEL) == nullptr &&
          find_mod(&ext, 0, D2_MOD_LC_DUEL) == nullptr,
          "Legion Duel win clears duel and grants +30 permanent damage");
    float r2 = d2_hero_legion_commander_duel_win(&env, &ext, 0, 0);
    CHECK(nearf(r2, 30.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 60.0f),
          "Legion Duel second win stacks to +60 permanent damage");
    float r3 = d2_hero_legion_commander_duel_win(&env, &ext, 0, 5);
    CHECK(nearf(r3, 0.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 60.0f),
          "Legion Duel loss grants no reward damage");
    init_duel(&env, &ext, 104, 400.0f);
    CHECK(d2_hero_legion_commander_cast(&env, &ext, nullptr, 0, 3,
                                        400.0f, 0.0f, 5) == 0,
          "Legion Duel rejects target outside 200 range");
    CHECK(nearf(d2_hero_legion_commander_duel_duration(1), 4.0f) &&
          nearf(d2_hero_legion_commander_duel_duration(2), 4.5f) &&
          nearf(d2_hero_legion_commander_duel_duration(3), 5.0f) &&
          nearf(d2_hero_legion_commander_duel_reward_damage(1), 10.0f) &&
          nearf(d2_hero_legion_commander_duel_reward_damage(2), 20.0f) &&
          nearf(d2_hero_legion_commander_duel_reward_damage(3), 30.0f) &&
          nearf(d2_hero_legion_commander_duel_range(), 200.0f),
          "Legion Duel rank helpers");
}

/* ===================== Underlord (108) ===================== */
static void test_abyssal_underlord() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Firestorm rank4: 6-wave thinker 105 magic + 3% max HP burn 2s. */
    init_duel(&env, &ext, 108, 500.0f);
    int ok = d2_hero_abyssal_underlord_cast(&env, &ext, nullptr, 0, 0,
                                            500.0f, 0.0f, -1);
    CHECK(ok == 1, "Underlord Q Firestorm cast succeeds");
    D2Thinker *fs = find_thinker(&ext, D2_FX_UL_FIRESTORM);
    CHECK(fs != nullptr, "Underlord Firestorm spawns D2Thinker");
    if (fs) {
        CHECK(nearf(fs->x, 500.0f) && nearf(fs->y, 0.0f) &&
              nearf(fs->radius, 425.0f) && nearf(fs->delay, 0.0f) &&
              nearf(fs->duration, 7.0f) && nearf(fs->interval, 1.0f) &&
              nearf(fs->dmg, 105.0f) &&
              fs->dmg_type == D2_DMG_MAGICAL && fs->pierces_bkb == 0u,
              "Underlord Firestorm rank4 6 waves x 105 magic, 425u, 7s/1s");
    }
    D2Modifier *burn = find_mod(&ext, 5, D2_MOD_UL_FIRESTORM_BURN);
    CHECK(burn != nullptr && nearf(burn->duration, 2.0f) &&
          nearf(burn->tick_interval, 1.0f) &&
          nearf(burn->dot_dmg, 168.6f, 0.05f) &&
          burn->dot_dmg_type == D2_DMG_MAGICAL,
          "Underlord Firestorm rank4 3% of 5620 max HP = 168.6 burn");
    float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 1.0f, &pd, &md, &pur, &heal);
    CHECK(nearf(md, 168.6f, 0.05f),
          "Underlord Firestorm burn ticks 168.6 magic per second");
    float wave_dmg = d2_hc_deal_hero_damage(&env, &ext, 0, 5, 105.0f,
                                            D2_DMG_MAGICAL, 0);
    float burn_dmg = d2_hc_deal_hero_damage(&env, &ext, 0, 5, 168.6f,
                                            D2_DMG_MAGICAL, 0);
    CHECK(nearf(wave_dmg, 78.75f, 0.02f) &&
          nearf(burn_dmg, 126.45f, 0.05f),
          "Underlord Firestorm 105 wave (78.75) + 168.6 burn (126.45) dealt");
    init_duel(&env, &ext, 108, 500.0f);
    ok = d2_hero_abyssal_underlord_cast(&env, &ext, nullptr, 0, 0,
                                        5000.0f, 0.0f, -1);
    D2Thinker *fsc = find_thinker(&ext, D2_FX_UL_FIRESTORM);
    CHECK(ok == 1 && fsc != nullptr && nearf(fsc->x, 675.0f) &&
          nearf(fsc->y, 0.0f),
          "Underlord Firestorm clamps cast point to 675 range");
    CHECK(nearf(d2_hero_abyssal_underlord_firestorm_wave_damage(1), 30.0f) &&
          nearf(d2_hero_abyssal_underlord_firestorm_wave_damage(4), 105.0f) &&
          nearf(d2_hero_abyssal_underlord_firestorm_burn_pct(1), 1.5f) &&
          nearf(d2_hero_abyssal_underlord_firestorm_burn_pct(4), 3.0f) &&
          nearf(d2_hero_abyssal_underlord_firestorm_burn_tick(1, 1000.0f), 15.0f) &&
          nearf(d2_hero_abyssal_underlord_firestorm_burn_tick(4, 1000.0f), 30.0f) &&
          d2_hero_abyssal_underlord_firestorm_wave_count() == 6 &&
          nearf(d2_hero_abyssal_underlord_firestorm_duration(), 7.0f) &&
          nearf(d2_hero_abyssal_underlord_firestorm_interval(), 1.0f) &&
          nearf(d2_hero_abyssal_underlord_firestorm_radius(), 425.0f) &&
          nearf(d2_hero_abyssal_underlord_firestorm_burn_duration(), 2.0f) &&
          nearf(d2_hero_abyssal_underlord_firestorm_cast_range(), 675.0f),
          "Underlord Firestorm rank helpers");

    /* W Pit of Malice rank4: 12s zone, 3.6s ticks, 50 magic + 1.8s BKB root. */
    init_duel(&env, &ext, 108, 500.0f);
    ok = d2_hero_abyssal_underlord_cast(&env, &ext, nullptr, 0, 1,
                                        500.0f, 0.0f, -1);
    CHECK(ok == 1, "Underlord W Pit of Malice cast succeeds");
    D2Thinker *pit = find_thinker(&ext, D2_FX_UL_PIT_OF_MALICE);
    CHECK(pit != nullptr, "Underlord Pit of Malice spawns D2Thinker");
    if (pit) {
        CHECK(nearf(pit->x, 500.0f) && nearf(pit->y, 0.0f) &&
              nearf(pit->radius, 400.0f) && nearf(pit->delay, 0.0f) &&
              nearf(pit->duration, 12.0f) && nearf(pit->interval, 3.6f) &&
              nearf(pit->dmg, 50.0f) && pit->dmg_type == D2_DMG_MAGICAL &&
              pit->pierces_bkb == 1u &&
              pit->apply_mod_id == D2_MOD_UL_PIT_ROOT &&
              nearf(pit->apply_mod_dur, 1.8f) &&
              (pit->apply_state_mask & D2_STATE_ROOTED) != 0u &&
              (pit->apply_mod_flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
              "Underlord Pit of Malice 400u, 12s, 3.6s, 50 magic, 1.8s BKB root");
        env.heroes[5].bkb_timer = 10.0f;
        D2Modifier root{};
        root.mod_id = pit->apply_mod_id;
        root.caster_slot = pit->caster_slot;
        root.flags = pit->apply_mod_flags;
        root.duration = pit->apply_mod_dur;
        root.state_mask = pit->apply_state_mask;
        d2_hc_apply_mod(&env, &ext, 5, &root);
        CHECK(find_mod(&ext, 5, D2_MOD_UL_PIT_ROOT) != nullptr &&
              (find_mod(&ext, 5, D2_MOD_UL_PIT_ROOT)->state_mask &
               D2_STATE_ROOTED) != 0u,
              "Underlord Pit of Malice root applies through BKB");
        env.heroes[5].bkb_timer = 0.0f;
        float ph = env.heroes[5].hp;
        d2_hc_deal_hero_damage(&env, &ext, 0, 5, 50.0f, D2_DMG_MAGICAL, 0);
        CHECK(nearf(ph - env.heroes[5].hp, 37.5f, 0.02f),
              "Underlord Pit of Malice 50 magic -> 37.5 dealt");
    }
    CHECK(nearf(d2_hero_abyssal_underlord_pit_damage(1), 20.0f) &&
          nearf(d2_hero_abyssal_underlord_pit_damage(4), 50.0f) &&
          nearf(d2_hero_abyssal_underlord_pit_ensnare_duration(1), 1.5f) &&
          nearf(d2_hero_abyssal_underlord_pit_ensnare_duration(4), 1.8f) &&
          nearf(d2_hero_abyssal_underlord_pit_radius(), 400.0f) &&
          nearf(d2_hero_abyssal_underlord_pit_duration(), 12.0f) &&
          nearf(d2_hero_abyssal_underlord_pit_interval(), 3.6f) &&
          nearf(d2_hero_abyssal_underlord_pit_cast_range(), 675.0f),
          "Underlord Pit of Malice rank helpers");

    /* E Atrophy Aura rank4: -32% enemy base dmg; kills grant +45/+8 dmg. */
    init_duel(&env, &ext, 108, 300.0f);
    env.heroes[5].base_dmg = 200.0f;
    add_enemy(&env, 6, 1000.0f, 0.0f);
    env.heroes[6].base_dmg = 200.0f;
    ok = d2_hero_abyssal_underlord_cast(&env, &ext, nullptr, 0, 2,
                                        0.0f, 0.0f, -1);
    CHECK(ok == 1 &&
          find_mod(&ext, 0, D2_MOD_UL_ATROPHY_PASSIVE) != nullptr,
          "Underlord E Atrophy Aura passive applied");
    D2Modifier *ad = find_mod(&ext, 5, D2_MOD_UL_ATROPHY_DEBUFF);
    CHECK(ad != nullptr && nearf(ad->duration, 0.5f) &&
          nearf(ad->delta_dmg, -64.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[5]).dmg, -64.0f) &&
          find_mod(&ext, 6, D2_MOD_UL_ATROPHY_DEBUFF) == nullptr,
          "Underlord Atrophy Aura rank4 -32% of 200 base dmg = -64 in 900u");
    float g1 = d2_hero_abyssal_underlord_atrophy_gain(&env, &ext, 0, 1);
    D2Modifier *hb = find_mod(&ext, 0, D2_MOD_UL_ATROPHY_HERO_BUFF);
    CHECK(nearf(g1, 45.0f) && hb != nullptr &&
          nearf(hb->duration, 60.0f) && nearf(hb->delta_dmg, 45.0f) &&
          hb->stacks == 1 &&
          nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 45.0f),
          "Underlord Atrophy Aura hero death grants +45 dmg for 60s");
    float g2 = d2_hero_abyssal_underlord_atrophy_gain(&env, &ext, 0, 0);
    D2Modifier *cb = find_mod(&ext, 0, D2_MOD_UL_ATROPHY_CREEP_BUFF);
    CHECK(nearf(g2, 8.0f) && cb != nullptr &&
          nearf(cb->delta_dmg, 8.0f) && cb->stacks == 1 &&
          nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 53.0f),
          "Underlord Atrophy Aura creep death grants +8 dmg (total 53)");
    d2_hero_abyssal_underlord_atrophy_gain(&env, &ext, 0, 1);
    CHECK(hb != nullptr && hb->stacks == 2 &&
          nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 98.0f),
          "Underlord Atrophy Aura second hero kill stacks +90+8 = 98");
    CHECK(nearf(d2_hero_abyssal_underlord_atrophy_radius(), 900.0f) &&
          nearf(d2_hero_abyssal_underlord_atrophy_reduction_pct(1), 8.0f) &&
          nearf(d2_hero_abyssal_underlord_atrophy_reduction_pct(4), 32.0f) &&
          nearf(d2_hero_abyssal_underlord_atrophy_bonus_from_hero(1), 30.0f) &&
          nearf(d2_hero_abyssal_underlord_atrophy_bonus_from_hero(4), 45.0f) &&
          nearf(d2_hero_abyssal_underlord_atrophy_bonus_from_creep(1), 2.0f) &&
          nearf(d2_hero_abyssal_underlord_atrophy_bonus_from_creep(4), 8.0f) &&
          nearf(d2_hero_abyssal_underlord_atrophy_bonus_duration(1), 30.0f) &&
          nearf(d2_hero_abyssal_underlord_atrophy_bonus_duration(4), 60.0f),
          "Underlord Atrophy Aura rank helpers");

    /* R Fiend's Gate rank3: global teleport + allied MS/barrier buff 6s. */
    init_duel(&env, &ext, 108, 500.0f);
    add_ally(&env, 1, 3100.0f, 0.0f, 3000.0f, 3000.0f);
    ok = d2_hero_abyssal_underlord_cast(&env, &ext, nullptr, 0, 3,
                                        3000.0f, 0.0f, -1);
    CHECK(ok == 1, "Underlord R Fiend's Gate cast succeeds");
    CHECK(nearf(env.heroes[0].x, 3000.0f, 0.01f) &&
          nearf(env.heroes[0].y, 0.0f, 0.01f),
          "Underlord Fiend's Gate teleports caster globally");
    D2Modifier *fg0 = find_mod(&ext, 0, D2_MOD_UL_FIENDS_GATE_BUFF);
    D2Modifier *fg1 = find_mod(&ext, 1, D2_MOD_UL_FIENDS_GATE_BUFF);
    CHECK(fg0 != nullptr && nearf(fg0->duration, 6.0f) &&
          nearf(fg0->delta_ms_pct, 0.245f, 0.001f) &&
          nearf(fg0->dot_dmg, -387.2f, 0.05f),
          "Underlord Fiend's Gate level30 caster +24.5% MS, 387.2 barrier");
    CHECK(fg1 != nullptr && nearf(fg1->duration, 6.0f) &&
          nearf(fg1->delta_ms_pct, 0.245f, 0.001f) &&
          nearf(fg1->dot_dmg, -480.0f, 0.05f),
          "Underlord Fiend's Gate allied buff +24.5% MS, 480 barrier");
    CHECK(find_mod(&ext, 5, D2_MOD_UL_FIENDS_GATE_BUFF) == nullptr,
          "Underlord Fiend's Gate ignores distant enemies");
    CHECK(nearf(d2_hero_abyssal_underlord_dark_portal_duration(), 20.0f) &&
          nearf(d2_hero_abyssal_underlord_dark_portal_warp_channel(1), 3.5f) &&
          nearf(d2_hero_abyssal_underlord_dark_portal_warp_channel(2), 3.25f) &&
          nearf(d2_hero_abyssal_underlord_dark_portal_warp_channel(3), 3.0f) &&
          nearf(d2_hero_abyssal_underlord_dark_portal_min_distance(), 1500.0f) &&
          nearf(d2_hero_abyssal_underlord_dark_portal_fountain_distance(),
                1425.0f) &&
          nearf(d2_hero_abyssal_underlord_fiends_gate_barrier_pct(1.0f), 8.75f) &&
          nearf(d2_hero_abyssal_underlord_fiends_gate_barrier_pct(30.0f), 16.0f) &&
          nearf(d2_hero_abyssal_underlord_fiends_gate_bonus_ms(1.0f), 10.0f) &&
          nearf(d2_hero_abyssal_underlord_fiends_gate_bonus_ms(30.0f), 24.5f) &&
          nearf(d2_hero_abyssal_underlord_fiends_gate_barrier(30.0f, 2420.0f),
                387.2f, 0.02f) &&
          nearf(d2_hero_abyssal_underlord_fiends_gate_buff_duration(), 6.0f) &&
          nearf(d2_hero_abyssal_underlord_fiends_gate_ally_radius(), 1200.0f),
          "Underlord Fiend's Gate rank helpers");
}

int main() {
    test_tusk();
    test_skywrath_mage();
    test_abaddon();
    test_elder_titan();
    test_legion_commander();
    test_abyssal_underlord();
    std::printf("[test_wave3g_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
