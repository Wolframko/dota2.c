#include "heroes/hero_spirit_breaker.cuh"
#include "heroes/hero_alchemist.cuh"
#include "heroes/hero_silencer.cuh"
#include "heroes/hero_obsidian_destroyer.cuh"
#include "heroes/hero_lycan.cuh"
#include "heroes/hero_brewmaster.cuh"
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

/* ===================== Spirit Breaker (71) ===================== */
static void test_spirit_breaker() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Charge of Darkness rank4: dash + forced Greater Bash (2.2s stun). */
    init_duel(&env, &ext, 71, 500.0f, 25);
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_spirit_breaker_cast(&env, &ext, nullptr, 0, 0,
                                         500.0f, 0.0f, 5);
    CHECK(ok == 1, "Spirit Breaker Q Charge cast succeeds");
    CHECK(nearf(env.heroes[0].x, 500.0f, 0.01f),
          "Spirit Breaker Charge rushes caster to target");
    D2Modifier *st = find_mod(&ext, 5, D2_MOD_SB_BASH_STUN);
    CHECK(st != nullptr && nearf(st->duration, 2.2f) &&
          (st->state_mask & D2_STATE_STUNNED) != 0u &&
          (st->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
          "Spirit Breaker Charge applies 2.2s BKB-piercing stun");
    CHECK(nearf(env.heroes[5].stun_timer, 2.2f),
          "Spirit Breaker Charge mirrors stun_timer 2.2s");
    CHECK(nearf(hp0 - env.heroes[5].hp, 83.25f, 0.02f),
          "Spirit Breaker Charge Greater Bash MS-scaled magic 36+75 = 83.25 df");
    CHECK(env.heroes[5].x > 600.0f,
          "Spirit Breaker Greater Bash knocks target back");
    CHECK(find_mod(&ext, 0, D2_MOD_SB_BASH_BUFF) != nullptr &&
          nearf(find_mod(&ext, 0, D2_MOD_SB_BASH_BUFF)->delta_ms_pct, 0.17f),
          "Spirit Breaker Greater Bash self +17% MS buff");
    CHECK(nearf(d2_hero_spirit_breaker_charge_stun(1), 1.3f) &&
          nearf(d2_hero_spirit_breaker_charge_stun(4), 2.2f) &&
          nearf(d2_hero_spirit_breaker_charge_speed(1), 275.0f) &&
          nearf(d2_hero_spirit_breaker_charge_speed(4), 425.0f) &&
          nearf(d2_hero_spirit_breaker_charge_radius(), 275.0f),
          "Spirit Breaker Charge rank tables");

    /* W Bulldoze rank4: 7s +20% MS / +70% status resistance. */
    init_duel(&env, &ext, 71, 500.0f, 25);
    ok = d2_hero_spirit_breaker_cast(&env, &ext, nullptr, 0, 1,
                                     0.0f, 0.0f, -1);
    CHECK(ok == 1, "Spirit Breaker W Bulldoze cast succeeds");
    D2Modifier *bd = find_mod(&ext, 0, D2_MOD_SB_BULLDOZE);
    CHECK(bd != nullptr && nearf(bd->duration, 7.0f) &&
          nearf(bd->delta_ms_pct, 0.20f) &&
          nearf(bd->delta_status_res, 0.70f),
          "Spirit Breaker Bulldoze rank4 +20% MS/+70% status res 7s");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.ms_pct, 0.20f) && nearf(agg.status_res, 0.70f),
          "Spirit Breaker Bulldoze aggregate MS/status res");
    CHECK(nearf(d2_hero_spirit_breaker_bulldoze_ms_pct(1), 8.0f) &&
          nearf(d2_hero_spirit_breaker_bulldoze_status_res_pct(1), 40.0f) &&
          nearf(d2_hero_spirit_breaker_bulldoze_status_res_pct(4), 70.0f) &&
          nearf(d2_hero_spirit_breaker_bulldoze_duration(), 7.0f),
          "Spirit Breaker Bulldoze rank tables");

    /* E Greater Bash: 17% PRD forced proc, 1.5s stun, 162 knockback. */
    init_duel(&env, &ext, 71, 150.0f, 25);
    ok = d2_hero_spirit_breaker_cast(&env, &ext, nullptr, 0, 2,
                                     0.0f, 0.0f, -1);
    CHECK(ok == 1 && find_mod(&ext, 0, D2_MOD_SB_GREATER_BASH) != nullptr,
          "Spirit Breaker E Greater Bash passive marker");
    ext.prd_streak[0][2] = 100;
    float hp1 = env.heroes[5].hp;
    int proc = d2_hero_spirit_breaker_greater_bash_attack(&env, &ext, 0, 5);
    CHECK(proc == 1 && ext.prd_streak[0][2] == 0,
          "Spirit Breaker Greater Bash forced PRD proc resets streak");
    CHECK(nearf(hp1 - env.heroes[5].hp, 83.25f, 0.02f) &&
          nearf(env.heroes[5].x, 312.0f, 0.01f),
          "Spirit Breaker Greater Bash deals 83.25 magic + 162 knockback");
    D2Modifier *gbst = find_mod(&ext, 5, D2_MOD_SB_BASH_STUN);
    CHECK(gbst != nullptr && nearf(gbst->duration, 1.5f) &&
          nearf(env.heroes[5].stun_timer, 1.5f),
          "Spirit Breaker Greater Bash rank4 1.5s stun");
    CHECK(nearf(d2_hero_spirit_breaker_greater_bash_chance(), 0.17f) &&
          nearf(d2_hero_spirit_breaker_greater_bash_base_damage(4), 36.0f) &&
          nearf(d2_hero_spirit_breaker_greater_bash_stun(1), 0.9f) &&
          nearf(d2_hero_spirit_breaker_greater_bash_stun(4), 1.5f) &&
          nearf(d2_hero_spirit_breaker_greater_bash_knockback(4), 162.0f) &&
          nearf(d2_hero_spirit_breaker_greater_bash_damage(4, 300.0f), 111.0f),
          "Spirit Breaker Greater Bash rank helpers");

    /* R Nether Strike rank3: BKB-piercing nuke + Greater Bash + teleport. */
    init_duel(&env, &ext, 71, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    float hp2 = env.heroes[5].hp;
    ok = d2_hero_spirit_breaker_cast(&env, &ext, nullptr, 0, 3,
                                     500.0f, 0.0f, 5);
    CHECK(ok == 1, "Spirit Breaker R Nether Strike cast succeeds");
    CHECK(nearf(hp2 - env.heroes[5].hp, 345.75f, 0.05f),
          "Spirit Breaker Nether Strike 350+111 magic pierces BKB = 345.75 df");
    CHECK(env.heroes[0].x > 500.0f,
          "Spirit Breaker Nether Strike teleports behind target");
    D2Modifier *nst = find_mod(&ext, 5, D2_MOD_SB_BASH_STUN);
    CHECK(nst != nullptr && (nst->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
          (nst->state_mask & D2_STATE_STUNNED) != 0u &&
          nearf(env.heroes[5].stun_timer, 1.5f),
          "Spirit Breaker Nether Strike BKB-piercing Greater Bash stun");
    init_duel(&env, &ext, 71, 900.0f, 25);
    float hp3 = env.heroes[5].hp;
    CHECK(d2_hero_spirit_breaker_cast(&env, &ext, nullptr, 0, 3,
                                      900.0f, 0.0f, 5) == 0 &&
          nearf(env.heroes[5].hp, hp3),
          "Spirit Breaker Nether Strike rejects target outside 700 range");
    CHECK(nearf(d2_hero_spirit_breaker_nether_strike_damage(1), 150.0f) &&
          nearf(d2_hero_spirit_breaker_nether_strike_damage(2), 250.0f) &&
          nearf(d2_hero_spirit_breaker_nether_strike_damage(3), 350.0f) &&
          nearf(d2_hero_spirit_breaker_nether_strike_range(), 700.0f),
          "Spirit Breaker Nether Strike rank tables");
}

/* ===================== Alchemist (73) ===================== */
static void test_alchemist() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Acid Spray rank4: 500u 40/s physical thinker + -6 armor. */
    init_duel(&env, &ext, 73, 500.0f, 25);
    int ok = d2_hero_alchemist_cast(&env, &ext, nullptr, 0, 0,
                                    500.0f, 0.0f, -1);
    CHECK(ok == 1, "Alchemist Q Acid Spray cast succeeds");
    D2Thinker *as = find_thinker_effect(&ext, D2_FX_ALC_ACID_SPRAY);
    CHECK(as != nullptr, "Alchemist Acid Spray spawns D2Thinker");
    if (as) {
        CHECK(nearf(as->x, 500.0f) && nearf(as->y, 0.0f) &&
              nearf(as->radius, 500.0f) && nearf(as->delay, 0.0f) &&
              nearf(as->duration, 15.0f) && nearf(as->interval, 1.0f) &&
              nearf(as->dmg, 40.0f) &&
              as->dmg_type == D2_DMG_PHYSICAL && as->pierces_bkb == 0u,
              "Alchemist Acid Spray 500u, 15s, 1s, 40 physical");
    }
    D2Modifier *ac = find_mod(&ext, 5, D2_MOD_ALC_ACID_SPRAY);
    CHECK(ac != nullptr && nearf(ac->delta_armor, -6.0f) &&
          nearf(ac->duration, 15.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[5]).armor, -6.0f),
          "Alchemist Acid Spray rank4 -6 armor debuff");
    CHECK(nearf(d2_hero_alchemist_acid_spray_radius(1), 350.0f) &&
          nearf(d2_hero_alchemist_acid_spray_radius(4), 500.0f) &&
          nearf(d2_hero_alchemist_acid_spray_damage(1), 25.0f) &&
          nearf(d2_hero_alchemist_acid_spray_damage(4), 40.0f) &&
          nearf(d2_hero_alchemist_acid_spray_armor_reduction(4), 6.0f) &&
          nearf(d2_hero_alchemist_acid_spray_duration(), 15.0f) &&
          nearf(d2_hero_alchemist_acid_spray_tick_rate(), 1.0f) &&
          nearf(d2_hero_alchemist_acid_spray_cast_range(), 900.0f),
          "Alchemist Acid Spray rank helpers");
    init_duel(&env, &ext, 73, 0.0f, 25);
    d2_hero_alchemist_cast(&env, &ext, nullptr, 0, 0, 5000.0f, 0.0f, -1);
    D2Thinker *clamped = find_thinker_effect(&ext, D2_FX_ALC_ACID_SPRAY);
    CHECK(clamped != nullptr && nearf(clamped->x, 900.0f) &&
          nearf(clamped->y, 0.0f),
          "Alchemist Acid Spray clamps cast point to 900 range");

    /* W Unstable Concoction rank4: 250u 360 physical + 3.25s stun. */
    init_duel(&env, &ext, 73, 400.0f, 25);
    add_enemy(&env, 6, 600.0f, 0.0f);
    add_enemy(&env, 7, 800.0f, 0.0f);
    float h5 = env.heroes[5].hp, h6 = env.heroes[6].hp, h7 = env.heroes[7].hp;
    ok = d2_hero_alchemist_cast(&env, &ext, nullptr, 0, 1,
                                400.0f, 0.0f, 5);
    CHECK(ok == 1, "Alchemist W Unstable Concoction cast succeeds");
    CHECK(nearf(h5 - env.heroes[5].hp, 360.0f, 0.01f) &&
          nearf(h6 - env.heroes[6].hp, 360.0f, 0.01f) &&
          nearf(env.heroes[7].hp, h7),
          "Alchemist Unstable Concoction 250u AoE 360 physical only");
    D2Modifier *ust = find_mod(&ext, 5, D2_MOD_ALC_CONCOCTION_STUN);
    CHECK(ust != nullptr && nearf(ust->duration, 3.25f) &&
          (ust->state_mask & D2_STATE_STUNNED) != 0u &&
          nearf(env.heroes[5].stun_timer, 3.25f),
          "Alchemist Unstable Concoction 3.25s stun");
    CHECK(nearf(d2_hero_alchemist_unstable_concoction_damage(1), 150.0f) &&
          nearf(d2_hero_alchemist_unstable_concoction_damage(4), 360.0f) &&
          nearf(d2_hero_alchemist_unstable_concoction_stun(1), 1.75f) &&
          nearf(d2_hero_alchemist_unstable_concoction_stun(4), 3.25f) &&
          nearf(d2_hero_alchemist_unstable_concoction_radius(), 250.0f) &&
          nearf(d2_hero_alchemist_unstable_concoction_cast_range(), 775.0f),
          "Alchemist Unstable Concoction rank helpers");

    /* E Corrosive Weaponry: 2 stacks/attack, stack scaling slow + status res. */
    init_duel(&env, &ext, 73, 150.0f, 25);
    ok = d2_hero_alchemist_cast(&env, &ext, nullptr, 0, 2,
                                0.0f, 0.0f, -1);
    CHECK(ok == 1 &&
          find_mod(&ext, 0, D2_MOD_ALC_CORROSIVE_PASSIVE) != nullptr,
          "Alchemist E Corrosive Weaponry passive applies");
    int st1 = d2_hero_alchemist_corrosive_weaponry_attack(&env, &ext, 0, 5);
    CHECK(st1 == 2 &&
          d2_hero_alchemist_corrosive_weaponry_stacks(&ext, 5) == 2,
          "Alchemist Corrosive Weaponry applies 2 stacks on attack");
    D2Modifier *cw = find_mod(&ext, 5, D2_MOD_ALC_CORROSIVE);
    CHECK(cw != nullptr && nearf(cw->duration, 4.0f) &&
          nearf(cw->delta_ms_pct, -0.04f) &&
          nearf(d2_mod_aggregate(&ext.mods[5]).ms_pct, -0.08f) &&
          nearf(cw->delta_status_res, -0.08f) &&
          nearf(env.heroes[5].slow_pct, 0.08f) &&
          nearf(env.heroes[5].slow_timer, 4.0f),
          "Alchemist Corrosive rank4 2 stacks = -8% MS/status res 4s");
    int st2 = d2_hero_alchemist_corrosive_weaponry_attack(&env, &ext, 0, 5);
    CHECK(st2 == 4 && nearf(d2_mod_aggregate(&ext.mods[5]).ms_pct, -0.16f),
          "Alchemist Corrosive Weaponry stacks to 4 = -16% MS");
    CHECK(nearf(d2_hero_alchemist_corrosive_slow_per_stack(1), 2.5f) &&
          nearf(d2_hero_alchemist_corrosive_slow_per_stack(4), 4.0f) &&
          d2_hero_alchemist_corrosive_max_stacks(1) == 7 &&
          d2_hero_alchemist_corrosive_max_stacks(4) == 16 &&
          d2_hero_alchemist_corrosive_stacks_per_attack() == 2 &&
          nearf(d2_hero_alchemist_corrosive_debuff_duration(), 4.0f),
          "Alchemist Corrosive Weaponry rank helpers");

    /* R Chemical Rage rank3: BAT 1.0, +120 HP/s, +40 MS for 30s. */
    init_duel(&env, &ext, 73, 500.0f, 25);
    ok = d2_hero_alchemist_cast(&env, &ext, nullptr, 0, 3,
                                0.0f, 0.0f, -1);
    CHECK(ok == 1 && nearf(env.heroes[0].bat, 1.0f),
          "Alchemist R Chemical Rage rank3 sets BAT 1.0");
    D2Modifier *cr = find_mod(&ext, 0, D2_MOD_ALC_CHEMICAL_RAGE);
    CHECK(cr != nullptr && nearf(cr->duration, 30.0f) &&
          nearf(cr->delta_ms_flat, 40.0f) &&
          nearf(cr->dot_dmg, -120.0f) &&
          nearf(cr->tick_interval, 1.0f) &&
          cr->dot_dmg_type == D2_DMG_PURE &&
          nearf(d2_mod_aggregate(&ext.mods[0]).ms_flat, 40.0f),
          "Alchemist Chemical Rage +40 MS, +120 HP/s, 30s");
    env.heroes[0].hp = 1000.0f;
    float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[0], 1.0f, &pd, &md, &pur, &heal);
    CHECK(nearf(heal, 120.0f, 0.01f),
          "Alchemist Chemical Rage heals 120 HP per second");
    CHECK(nearf(d2_hero_alchemist_chemical_rage_bat(1), 1.2f) &&
          nearf(d2_hero_alchemist_chemical_rage_bat(2), 1.1f) &&
          nearf(d2_hero_alchemist_chemical_rage_bat(3), 1.0f) &&
          nearf(d2_hero_alchemist_chemical_rage_hp_regen(3), 120.0f) &&
          nearf(d2_hero_alchemist_chemical_rage_ms(1), 20.0f) &&
          nearf(d2_hero_alchemist_chemical_rage_ms(3), 40.0f) &&
          nearf(d2_hero_alchemist_chemical_rage_duration(), 30.0f),
          "Alchemist Chemical Rage rank helpers");
}

/* ===================== Silencer (75) ===================== */
static void test_silencer() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Arcane Curse rank4: 80 instant + 40/s magic DoT, -25% slow 6s. */
    init_duel(&env, &ext, 75, 400.0f, 25);
    add_enemy(&env, 6, 700.0f, 0.0f);
    add_enemy(&env, 7, 900.0f, 0.0f);
    float h5 = env.heroes[5].hp, h6 = env.heroes[6].hp, h7 = env.heroes[7].hp;
    int ok = d2_hero_silencer_cast(&env, &ext, nullptr, 0, 0,
                                   400.0f, 0.0f, -1);
    CHECK(ok == 1, "Silencer Q Arcane Curse cast succeeds");
    CHECK(nearf(h5 - env.heroes[5].hp, 60.0f, 0.01f) &&
          nearf(h6 - env.heroes[6].hp, 60.0f, 0.01f) &&
          nearf(env.heroes[7].hp, h7),
          "Silencer Arcane Curse 350u AoE 80 magic -> 60 df");
    D2Modifier *curse = find_mod(&ext, 5, D2_MOD_SIL_ARCANE_CURSE);
    CHECK(curse != nullptr && nearf(curse->duration, 6.0f) &&
          nearf(curse->tick_interval, 1.0f) &&
          nearf(curse->dot_dmg, 40.0f) &&
          curse->dot_dmg_type == D2_DMG_MAGICAL &&
          nearf(curse->delta_ms_pct, -0.25f) &&
          nearf(env.heroes[5].slow_pct, 0.25f) &&
          nearf(env.heroes[5].slow_timer, 6.0f),
          "Silencer Arcane Curse 40/s magic DoT + -25% slow 6s");
    float tot_mag = 0.0f;
    for (int k = 0; k < 60; ++k) {
        float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
        d2_mod_tick_bank(&ext.mods[5], 0.1f, &pd, &md, &pur, &heal);
        tot_mag += md;
    }
    CHECK(nearf(tot_mag, 240.0f, 0.01f),
          "Silencer Arcane Curse DoT ticks 6 x 40 magic = 240");
    CHECK(nearf(d2_hero_silencer_arcane_curse_application_damage(1), 20.0f) &&
          nearf(d2_hero_silencer_arcane_curse_application_damage(4), 80.0f) &&
          nearf(d2_hero_silencer_arcane_curse_damage(4), 40.0f) &&
          nearf(d2_hero_silencer_arcane_curse_slow_pct(1), 16.0f) &&
          nearf(d2_hero_silencer_arcane_curse_slow_pct(4), 25.0f) &&
          nearf(d2_hero_silencer_arcane_curse_radius(), 350.0f) &&
          nearf(d2_hero_silencer_arcane_curse_cast_range(), 850.0f),
          "Silencer Arcane Curse rank helpers");

    /* W Glaives: INT% pure bonus + INT steal helper. */
    init_duel(&env, &ext, 75, 150.0f, 25);
    ok = d2_hero_silencer_cast(&env, &ext, nullptr, 0, 1,
                               150.0f, 0.0f, 5);
    CHECK(ok == 1 &&
          find_mod(&ext, 0, D2_MOD_SIL_GLAIVES_PASSIVE) != nullptr,
          "Silencer W Glaives passive applied");
    float intel = d2_hero_silencer_int_stat(&env, &ext, 0);
    CHECK(nearf(intel, 123.1f, 0.02f),
          "Silencer level30 INT = 123.1 (25 + 29*2.9 + attr)");
    float ghp = env.heroes[5].hp;
    ok = d2_hero_silencer_glaives_attack(&env, &ext, 0, 5, 200.0f, 100.0f);
    CHECK(ok == 1 && nearf(ghp - env.heroes[5].hp, 280.0f, 0.01f),
          "Silencer Glaives rank4 200 physical + 80 pure (100 INT)");
    D2Modifier *tg = find_mod(&ext, 5, D2_MOD_SIL_GLAIVES_STEAL_DEBUFF);
    D2Modifier *cg = find_mod(&ext, 0, D2_MOD_SIL_GLAIVES_STEAL_BUFF);
    CHECK(tg != nullptr && cg != nullptr &&
          tg->stacks == 5 && cg->stacks == 5 &&
          nearf(tg->duration, 40.0f) && nearf(cg->duration, 40.0f),
          "Silencer Glaives steals 5 INT for 40s (rank4)");
    CHECK(nearf(d2_hero_silencer_int_stat(&env, &ext, 0), 128.1f, 0.02f),
          "Silencer stolen INT raises caster INT to 128.1");
    CHECK(nearf(d2_hero_silencer_glaives_bonus_damage(1, 100.0f), 35.0f) &&
          nearf(d2_hero_silencer_glaives_bonus_damage(4, 100.0f), 80.0f) &&
          d2_hero_silencer_glaives_int_steal(1) == 2 &&
          d2_hero_silencer_glaives_int_steal(4) == 5 &&
          nearf(d2_hero_silencer_glaives_int_steal_duration(1), 10.0f) &&
          nearf(d2_hero_silencer_glaives_int_steal_duration(4), 40.0f) &&
          nearf(d2_hero_silencer_glaives_linger_duration(4), 6.0f) &&
          nearf(d2_hero_silencer_glaives_silence_duration(), 2.5f),
          "Silencer Glaives rank helpers");

    /* E Last Word rank4: 4s delay, (240 + 2.5*123.1) magic + 6s silence. */
    init_duel(&env, &ext, 75, 500.0f, 25);
    float lw_exp = 240.0f + 2.5f * 123.1f;
    ok = d2_hero_silencer_cast(&env, &ext, nullptr, 0, 2,
                               500.0f, 0.0f, 5);
    CHECK(ok == 1, "Silencer E Last Word cast succeeds");
    D2Thinker *lw = find_thinker_effect(&ext, D2_FX_SIL_LAST_WORD);
    CHECK(lw != nullptr, "Silencer Last Word spawns D2Thinker");
    if (lw) {
        CHECK(nearf(lw->x, 500.0f) && nearf(lw->y, 0.0f) &&
              nearf(lw->delay, 4.0f) && nearf(lw->dmg, lw_exp, 0.02f) &&
              lw->dmg_type == D2_DMG_MAGICAL &&
              lw->apply_mod_id == D2_MOD_SIL_LAST_WORD_SILENCE &&
              nearf(lw->apply_mod_dur, 6.0f) &&
              (lw->apply_state_mask & D2_STATE_SILENCED) != 0u,
              "Silencer Last Word 4s delay, 547.75 magic, 6s silence");
        D2Modifier sil{};
        sil.mod_id = lw->apply_mod_id;
        sil.caster_slot = (int8_t)0;
        sil.flags = lw->apply_mod_flags;
        sil.duration = lw->apply_mod_dur;
        sil.state_mask = lw->apply_state_mask;
        d2_hc_apply_mod(&env, &ext, 5, &sil);
        CHECK(find_mod(&ext, 5, D2_MOD_SIL_LAST_WORD_SILENCE) != nullptr &&
              nearf(env.heroes[5].silence_timer, 6.0f),
              "Silencer Last Word silence mirrors silence_timer 6s");
    }
    D2Modifier *lwm = find_mod(&ext, 5, D2_MOD_SIL_LAST_WORD_MARK);
    CHECK(lwm != nullptr && nearf(lwm->duration, 4.0f),
          "Silencer Last Word 4s marker on target");
    CHECK(nearf(d2_hero_silencer_last_word_damage(4, 100.0f), 490.0f) &&
          nearf(d2_hero_silencer_last_word_base_damage(1), 120.0f) &&
          nearf(d2_hero_silencer_last_word_int_multiplier(1), 1.0f) &&
          nearf(d2_hero_silencer_last_word_int_multiplier(4), 2.5f) &&
          nearf(d2_hero_silencer_last_word_delay(), 4.0f) &&
          nearf(d2_hero_silencer_last_word_silence_duration(1), 3.0f) &&
          nearf(d2_hero_silencer_last_word_silence_duration(4), 6.0f),
          "Silencer Last Word rank helpers");
    init_duel(&env, &ext, 75, 950.0f, 25);
    CHECK(d2_hero_silencer_cast(&env, &ext, nullptr, 0, 2,
                                950.0f, 0.0f, 5) == 0,
          "Silencer Last Word rejects target outside 900 range");

    /* R Global Silence rank3: global BKB-piercing 6s silence. */
    init_duel(&env, &ext, 75, 200.0f, 25);
    add_enemy(&env, 6, 1500.0f, 0.0f);
    D2Hero *ally = &env.heroes[7];
    ally->alive = 1; ally->team = 0; ally->x = 100.0f; ally->max_hp = 1000.0f;
    ally->hp = 1000.0f;
    env.heroes[5].bkb_timer = 5.0f;
    ok = d2_hero_silencer_cast(&env, &ext, nullptr, 0, 3,
                               0.0f, 0.0f, -1);
    CHECK(ok == 1, "Silencer R Global Silence cast succeeds");
    D2Modifier *gs5 = find_mod(&ext, 5, D2_MOD_SIL_GLOBAL_SILENCE);
    D2Modifier *gs6 = find_mod(&ext, 6, D2_MOD_SIL_GLOBAL_SILENCE);
    CHECK(gs5 != nullptr && gs6 != nullptr &&
          nearf(gs5->duration, 6.0f) &&
          (gs5->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
          (gs5->state_mask & D2_STATE_SILENCED) != 0u &&
          nearf(env.heroes[5].silence_timer, 6.0f),
          "Silencer Global Silence hits all enemies through BKB for 6s");
    CHECK(count_mod(&ext, 7, D2_MOD_SIL_GLOBAL_SILENCE) == 0,
          "Silencer Global Silence ignores allied hero");
    CHECK(nearf(d2_hero_silencer_global_silence_duration(1), 4.5f) &&
          nearf(d2_hero_silencer_global_silence_duration(2), 5.25f) &&
          nearf(d2_hero_silencer_global_silence_duration(3), 6.0f),
          "Silencer Global Silence rank durations");
}

/* ===================== Outworld Destroyer (76) ===================== */
static void test_obsidian_destroyer() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Arcane Orb rank4: 12% current mana pure bonus attack damage. */
    init_duel(&env, &ext, 76, 400.0f, 25);
    env.heroes[0].max_mp = 2055.0f; env.heroes[0].mp = 2055.0f;
    int ok = d2_hero_obsidian_destroyer_cast(&env, &ext, nullptr, 0, 0,
                                             400.0f, 0.0f, 5);
    CHECK(ok == 1 &&
          find_mod(&ext, 0, D2_MOD_OD_ARCANE_ORB_PASSIVE) != nullptr,
          "Outworld Destroyer Q Arcane Orb passive applied");
    float bonus = 0.0f;
    float ohp = env.heroes[5].hp;
    ok = d2_hero_obsidian_destroyer_arcane_orb_attack(
        &env, &ext, 0, 5, 100.0f, &bonus);
    CHECK(ok == 1 && nearf(bonus, 246.6f, 0.02f) &&
          nearf(ohp - env.heroes[5].hp, 346.6f, 0.02f),
          "Outworld Destroyer Arcane Orb 100 phys + 12% of 2055 = 346.6");
    CHECK(nearf(d2_hero_obsidian_destroyer_arcane_orb_mana_cost_pct(), 0.20f) &&
          nearf(d2_hero_obsidian_destroyer_arcane_orb_damage_pct(1), 0.09f) &&
          nearf(d2_hero_obsidian_destroyer_arcane_orb_damage_pct(4), 0.12f) &&
          nearf(d2_hero_obsidian_destroyer_arcane_orb_bonus(1, 1000.0f), 90.0f) &&
          nearf(d2_hero_obsidian_destroyer_arcane_orb_range(), 450.0f),
          "Outworld Destroyer Arcane Orb helpers");

    /* W Astral Imprisonment rank4: 4s banish, 25% mana steal, 360 thinker. */
    init_duel(&env, &ext, 76, 500.0f, 25);
    env.heroes[0].max_mp = 2055.0f; env.heroes[0].mp = 2055.0f;
    env.heroes[5].max_mp = 5000.0f; env.heroes[5].mp = 5000.0f;
    ok = d2_hero_obsidian_destroyer_cast(&env, &ext, nullptr, 0, 1,
                                         500.0f, 0.0f, 5);
    CHECK(ok == 1, "Outworld Destroyer W Astral Imprisonment cast succeeds");
    D2Modifier *pr = find_mod(&ext, 5, D2_MOD_OD_ASTRAL_PRISON);
    CHECK(pr != nullptr && nearf(pr->duration, 4.0f) &&
          (pr->state_mask & D2_STATE_INVULN) != 0u &&
          (pr->state_mask & D2_STATE_STUNNED) != 0u,
          "Outworld Destroyer Astral Imprisonment 4s INVULN|STUNNED");
    CHECK(nearf(env.heroes[0].max_mp, 3305.0f, 0.01f) &&
          nearf(env.heroes[5].max_mp, 3750.0f, 0.01f) &&
          nearf(env.heroes[0].mp, 3305.0f, 0.01f),
          "Outworld Destroyer Astral Imprisonment steals 25% max mana");
    D2Thinker *ai = find_thinker_effect(&ext, D2_FX_OD_ASTRAL_IMPRISONMENT);
    CHECK(ai != nullptr, "Outworld Destroyer Astral Imprisonment spawns thinker");
    if (ai) {
        CHECK(nearf(ai->x, 500.0f) && nearf(ai->y, 0.0f) &&
              nearf(ai->delay, 4.0f) && nearf(ai->dmg, 360.0f) &&
              ai->dmg_type == D2_DMG_MAGICAL &&
              nearf(ai->radius, 300.0f),
              "Outworld Destroyer Astral thinker 4s, 360 magic, 300u");
    }
    CHECK(nearf(d2_hc_deal_hero_damage(&env, &ext, 0, 5, 500.0f,
                                       D2_DMG_MAGICAL, 0), 0.0f),
          "Outworld Destroyer Astral Imprisonment invulnerability blocks damage");
    CHECK(nearf(d2_hero_obsidian_destroyer_astral_imprisonment_damage(1), 90.0f) &&
          nearf(d2_hero_obsidian_destroyer_astral_imprisonment_damage(4), 360.0f) &&
          nearf(d2_hero_obsidian_destroyer_astral_imprisonment_duration(1), 1.75f) &&
          nearf(d2_hero_obsidian_destroyer_astral_imprisonment_duration(4), 4.0f) &&
          nearf(d2_hero_obsidian_destroyer_astral_imprisonment_mana_steal_pct(4), 0.25f) &&
          nearf(d2_hero_obsidian_destroyer_astral_imprisonment_range(), 650.0f),
          "Outworld Destroyer Astral Imprisonment rank helpers");
    init_duel(&env, &ext, 76, 700.0f, 25);
    CHECK(d2_hero_obsidian_destroyer_cast(&env, &ext, nullptr, 0, 1,
                                          700.0f, 0.0f, 5) == 0,
          "Outworld Destroyer Astral rejects target outside 650 range");

    /* E Essence Flux: 30% PRD -> restore 40% max mana (cast) / 25% (attack). */
    init_duel(&env, &ext, 76, 200.0f, 25);
    ok = d2_hero_obsidian_destroyer_cast(&env, &ext, nullptr, 0, 2,
                                         0.0f, 0.0f, -1);
    CHECK(ok == 1 &&
          find_mod(&ext, 0, D2_MOD_OD_EQUILIBRIUM) != nullptr,
          "Outworld Destroyer E Essence Flux passive applied");
    env.heroes[0].max_mp = 1000.0f;
    env.heroes[0].mp = 100.0f;
    ext.prd_streak[0][2] = 100;
    int fp = d2_hero_obsidian_destroyer_essence_flux_proc(&env, &ext, 0, 0);
    CHECK(fp == 1 && nearf(env.heroes[0].mp, 500.0f, 0.01f) &&
          ext.prd_streak[0][2] == 0,
          "Outworld Destroyer Essence Flux proc restores 40% max mana");
    env.heroes[0].mp = 100.0f;
    ext.prd_streak[0][2] = 100;
    fp = d2_hero_obsidian_destroyer_essence_flux_proc(&env, &ext, 0, 1);
    CHECK(fp == 1 && nearf(env.heroes[0].mp, 350.0f, 0.01f),
          "Outworld Destroyer Essence Flux attack proc restores 25% max mana");
    CHECK(nearf(d2_hero_obsidian_destroyer_essence_flux_chance(), 0.30f) &&
          nearf(d2_hero_obsidian_destroyer_essence_flux_restore_pct(0), 0.40f) &&
          nearf(d2_hero_obsidian_destroyer_essence_flux_restore_pct(1), 0.25f),
          "Outworld Destroyer Essence Flux constants");

    /* R Sanity's Eclipse rank3: AoE base + 35% max-mana difference. */
    init_duel(&env, &ext, 76, 500.0f, 25);
    env.heroes[0].max_mp = 8000.0f; env.heroes[0].mp = 8000.0f;
    env.heroes[5].max_mp = 5000.0f; env.heroes[5].mp = 5000.0f;
    add_enemy(&env, 6, 1200.0f, 0.0f);
    D2Hero *ally = &env.heroes[7];
    ally->alive = 1; ally->team = 0; ally->x = 500.0f; ally->max_hp = 2000.0f;
    ally->hp = 2000.0f;
    float se5 = env.heroes[5].hp, se6 = env.heroes[6].hp;
    ok = d2_hero_obsidian_destroyer_cast(&env, &ext, nullptr, 0, 3,
                                         500.0f, 0.0f, -1);
    CHECK(ok == 1, "Outworld Destroyer R Sanity's Eclipse cast succeeds");
    float exp_raw = 360.0f + 0.35f * (8000.0f - 5000.0f);
    CHECK(nearf(se5 - env.heroes[5].hp, exp_raw * 0.75f, 0.02f) &&
          nearf(env.heroes[6].hp, se6) &&
          nearf(env.heroes[7].hp, ally->max_hp),
          "Outworld Destroyer Sanity's Eclipse 550u max-mana-diff magic AoE");
    CHECK(nearf(d2_hero_obsidian_destroyer_sanity_eclipse_damage(3, 2055.0f, 5000.0f), 360.0f) &&
          nearf(d2_hero_obsidian_destroyer_sanity_eclipse_damage(3, 8000.0f, 5000.0f), exp_raw) &&
          nearf(d2_hero_obsidian_destroyer_sanity_eclipse_base_damage(1), 180.0f) &&
          nearf(d2_hero_obsidian_destroyer_sanity_eclipse_base_damage(2), 270.0f) &&
          nearf(d2_hero_obsidian_destroyer_sanity_eclipse_radius(1), 500.0f) &&
          nearf(d2_hero_obsidian_destroyer_sanity_eclipse_radius(2), 525.0f) &&
          nearf(d2_hero_obsidian_destroyer_sanity_eclipse_radius(3), 550.0f) &&
          nearf(d2_hero_obsidian_destroyer_sanity_eclipse_multiplier(), 0.35f),
          "Outworld Destroyer Sanity's Eclipse rank tables");
}

/* ===================== Lycan (77) ===================== */
static void test_lycan() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Summon Wolves rank4: 2 wolves 50s + burst helper. */
    init_duel(&env, &ext, 77, 150.0f, 25);
    int ok = d2_hero_lycan_cast(&env, &ext, nullptr, 0, 0,
                                0.0f, 0.0f, -1);
    CHECK(ok == 1, "Lycan Q Summon Wolves cast succeeds");
    D2Modifier *wolves = find_mod(&ext, 0, D2_MOD_LYCAN_WOLVES);
    CHECK(wolves != nullptr && wolves->stacks == 2 &&
          wolves->max_stacks == 2 && nearf(wolves->duration, 50.0f) &&
          d2_hero_lycan_wolves_active(&ext, 0) == 2,
          "Lycan Summon Wolves rank4 2 wolves for 50s");
    float whp = env.heroes[5].hp;
    ok = d2_hero_lycan_summon_wolves_burst(&env, &ext, 0, 5);
    CHECK(ok == 1 && nearf(whp - env.heroes[5].hp, 104.0f, 0.01f),
          "Lycan Summon Wolves burst 2 x 52 = 104 physical");
    CHECK(d2_hero_lycan_summon_wolves_count() == 2 &&
          nearf(d2_hero_lycan_summon_wolves_duration(), 50.0f) &&
          nearf(d2_hero_lycan_summon_wolves_hp(1), 325.0f) &&
          nearf(d2_hero_lycan_summon_wolves_hp(4), 475.0f) &&
          nearf(d2_hero_lycan_summon_wolves_damage(1), 22.0f) &&
          nearf(d2_hero_lycan_summon_wolves_damage(4), 52.0f) &&
          nearf(d2_hero_lycan_summon_wolves_bat(4), 0.9f) &&
          nearf(d2_hero_lycan_summon_wolves_bash_chance(), 0.15f) &&
          nearf(d2_hero_lycan_summon_wolves_bash_duration(), 1.0f),
          "Lycan Summon Wolves rank tables");
    init_duel(&env, &ext, 77, 150.0f, 25);
    CHECK(d2_hero_lycan_summon_wolves_burst(&env, &ext, 0, 5) == 0,
          "Lycan Summon Wolves burst requires active wolves");

    /* W Howl rank4: 2000u -7 armor and -40% attack damage for 8s. */
    init_duel(&env, &ext, 77, 200.0f, 25);
    env.heroes[5].base_dmg = 200.0f;
    add_enemy(&env, 6, 2500.0f, 0.0f);
    ok = d2_hero_lycan_cast(&env, &ext, nullptr, 0, 1,
                            0.0f, 0.0f, -1);
    CHECK(ok == 1, "Lycan W Howl cast succeeds");
    D2Modifier *howl = find_mod(&ext, 5, D2_MOD_LYCAN_HOWL);
    CHECK(howl != nullptr && nearf(howl->duration, 8.0f) &&
          nearf(howl->delta_armor, -7.0f) &&
          nearf(howl->delta_dmg, -80.0f),
          "Lycan Howl rank4 -7 armor and -40% of 200 attack dmg");
    D2ModAggStats hagg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(hagg.armor, -7.0f) && nearf(hagg.dmg, -80.0f),
          "Lycan Howl aggregate armor/damage penalty");
    CHECK(count_mod(&ext, 6, D2_MOD_LYCAN_HOWL) == 0,
          "Lycan Howl ignores enemy outside 2000u");
    CHECK(nearf(d2_hero_lycan_howl_radius(), 2000.0f) &&
          nearf(d2_hero_lycan_howl_duration(), 8.0f) &&
          nearf(d2_hero_lycan_howl_armor(1), 4.0f) &&
          nearf(d2_hero_lycan_howl_armor(4), 7.0f) &&
          nearf(d2_hero_lycan_howl_attack_dmg_reduction_pct(1), 25.0f) &&
          nearf(d2_hero_lycan_howl_attack_dmg_reduction_pct(4), 40.0f),
          "Lycan Howl rank helpers");

    /* E Feral Impulse rank4: +40 dmg, +8 HP/s aura. */
    init_duel(&env, &ext, 77, 200.0f, 25);
    D2Hero *ally = &env.heroes[1];
    ally->alive = 1; ally->team = 0; ally->x = 300.0f; ally->max_hp = 1000.0f;
    ally->hp = 1000.0f;
    ok = d2_hero_lycan_cast(&env, &ext, nullptr, 0, 2,
                            0.0f, 0.0f, -1);
    CHECK(ok == 1, "Lycan E Feral Impulse cast succeeds");
    D2Modifier *fi = find_mod(&ext, 0, D2_MOD_LYCAN_FERAL_IMPULSE);
    D2Modifier *fia = find_mod(&ext, 1, D2_MOD_LYCAN_FERAL_IMPULSE);
    CHECK(fi != nullptr && nearf(fi->delta_dmg, 40.0f) &&
          nearf(fi->tick_interval, 1.0f) &&
          nearf(fi->dot_dmg, -8.0f) &&
          fi->dot_dmg_type == D2_DMG_PURE &&
          nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 40.0f),
          "Lycan Feral Impulse rank4 +40 dmg +8 HP/s on self");
    CHECK(fia != nullptr && nearf(fia->delta_dmg, 40.0f) &&
          count_mod(&ext, 5, D2_MOD_LYCAN_FERAL_IMPULSE) == 0,
          "Lycan Feral Impulse aura applies to ally in 900u only");
    env.heroes[0].hp = 1000.0f;
    float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[0], 1.0f, &pd, &md, &pur, &heal);
    CHECK(nearf(heal, 8.0f, 0.01f),
          "Lycan Feral Impulse heals 8 HP per second");
    CHECK(nearf(d2_hero_lycan_feral_impulse_damage(1), 10.0f) &&
          nearf(d2_hero_lycan_feral_impulse_damage(4), 40.0f) &&
          nearf(d2_hero_lycan_feral_impulse_hp_regen(1), 2.0f) &&
          nearf(d2_hero_lycan_feral_impulse_hp_regen(4), 8.0f) &&
          nearf(d2_hero_lycan_feral_impulse_radius(), 900.0f),
          "Lycan Feral Impulse rank helpers");

    /* R Shapeshift rank3: 550 MS, +425 HP, 40% PRD 240% crit. */
    init_duel(&env, &ext, 77, 200.0f, 25);
    float base_hp = env.heroes[0].max_hp;
    ok = d2_hero_lycan_cast(&env, &ext, nullptr, 0, 3,
                            0.0f, 0.0f, -1);
    CHECK(ok == 1 && d2_hero_lycan_shapeshift_active(&ext, 0),
          "Lycan R Shapeshift cast succeeds");
    D2Modifier *ss = find_mod(&ext, 0, D2_MOD_LYCAN_SHAPESHIFT);
    CHECK(ss != nullptr && nearf(ss->duration, 25.0f) &&
          nearf(ss->delta_ms_flat, 250.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).ms_flat, 250.0f) &&
          nearf(env.heroes[0].move_speed +
                d2_mod_aggregate(&ext.mods[0]).ms_flat, 550.0f),
          "Lycan Shapeshift haste MS 550 for 25s");
    CHECK(nearf(env.heroes[0].max_hp, base_hp + 425.0f) &&
          nearf(env.heroes[0].hp, base_hp + 425.0f),
          "Lycan Shapeshift rank3 +425 max HP");
    ext.prd_streak[0][3] = 100;
    float crit_dmg = 0.0f;
    int crit = d2_hero_lycan_shapeshift_crit_roll(&env, &ext, 0, 3,
                                                  200.0f, &crit_dmg);
    CHECK(crit == 1 && nearf(crit_dmg, 480.0f, 0.01f) &&
          ext.prd_streak[0][3] == 0,
          "Lycan Shapeshift forced PRD crit 200 * 2.4 = 480");
    d2_hero_lycan_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[0].max_hp, base_hp + 425.0f),
          "Lycan Shapeshift re-cast does not stack bonus HP");
    CHECK(nearf(d2_hero_lycan_shapeshift_duration(), 25.0f) &&
          nearf(d2_hero_lycan_shapeshift_speed(), 550.0f) &&
          nearf(d2_hero_lycan_shapeshift_health_bonus(1), 225.0f) &&
          nearf(d2_hero_lycan_shapeshift_health_bonus(2), 325.0f) &&
          nearf(d2_hero_lycan_shapeshift_health_bonus(3), 425.0f) &&
          nearf(d2_hero_lycan_shapeshift_crit_chance(), 0.40f) &&
          nearf(d2_hero_lycan_shapeshift_crit_multiplier(1), 1.6f) &&
          nearf(d2_hero_lycan_shapeshift_crit_multiplier(3), 2.4f),
          "Lycan Shapeshift rank helpers");
}

/* ===================== Brewmaster (78) ===================== */
static void test_brewmaster() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Thunder Clap rank4: 400u 320 magic + -60% MS / -60 AS 4.25s. */
    init_duel(&env, &ext, 78, 200.0f, 25);
    add_enemy(&env, 6, 500.0f, 0.0f);
    float h5 = env.heroes[5].hp, h6 = env.heroes[6].hp;
    int ok = d2_hero_brewmaster_cast(&env, &ext, nullptr, 0, 0,
                                     0.0f, 0.0f, -1);
    CHECK(ok == 1, "Brewmaster Q Thunder Clap cast succeeds");
    CHECK(nearf(h5 - env.heroes[5].hp, 240.0f, 0.01f) &&
          nearf(env.heroes[6].hp, h6),
          "Brewmaster Thunder Clap 400u AoE 320 magic -> 240 df");
    D2Modifier *tc = find_mod(&ext, 5, D2_MOD_BRM_THUNDER_CLAP);
    CHECK(tc != nullptr && nearf(tc->duration, 4.25f) &&
          nearf(tc->delta_ms_pct, -0.60f) &&
          nearf(tc->delta_as, -60.0f) &&
          count_mod(&ext, 6, D2_MOD_BRM_THUNDER_CLAP) == 0,
          "Brewmaster Thunder Clap rank4 -60% MS/AS slow 4.25s");
    D2ModAggStats tagg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(tagg.ms_pct, -0.60f) && nearf(tagg.as, -60.0f) &&
          nearf(env.heroes[5].slow_pct, 0.60f) &&
          nearf(env.heroes[5].slow_timer, 4.25f),
          "Brewmaster Thunder Clap aggregate slow timers");
    CHECK(nearf(d2_hero_brewmaster_thunder_clap_radius(), 400.0f) &&
          nearf(d2_hero_brewmaster_thunder_clap_damage(1), 80.0f) &&
          nearf(d2_hero_brewmaster_thunder_clap_damage(4), 320.0f) &&
          nearf(d2_hero_brewmaster_thunder_clap_slow_pct(1), 15.0f) &&
          nearf(d2_hero_brewmaster_thunder_clap_slow_pct(4), 60.0f) &&
          nearf(d2_hero_brewmaster_thunder_clap_duration(1), 3.5f) &&
          nearf(d2_hero_brewmaster_thunder_clap_duration(4), 4.25f),
          "Brewmaster Thunder Clap rank helpers");

    /* W Cinder Brew rank4: 400u physical impact 130 + slow/ignite 5s. */
    init_duel(&env, &ext, 78, 500.0f, 25);
    float chp = env.heroes[5].hp;
    ok = d2_hero_brewmaster_cast(&env, &ext, nullptr, 0, 1,
                                 500.0f, 0.0f, 5);
    CHECK(ok == 1 && nearf(chp - env.heroes[5].hp, 130.0f, 0.01f),
          "Brewmaster Cinder Brew rank4 130 physical impact");
    D2Modifier *cb = find_mod(&ext, 5, D2_MOD_BRM_CINDER_BREW);
    CHECK(cb != nullptr && nearf(cb->duration, 5.0f) &&
          nearf(cb->delta_ms_pct, -0.36f) &&
          nearf(cb->tick_interval, 1.0f) &&
          nearf(cb->dot_dmg, 60.0f) &&
          cb->dot_dmg_type == D2_DMG_PHYSICAL &&
          nearf(env.heroes[5].slow_pct, 0.36f),
          "Brewmaster Cinder Brew -36% slow + 60/s physical ignite 5s");
    float tot_cb = 0.0f;
    for (int k = 0; k < 50; ++k) {
        float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
        d2_mod_tick_bank(&ext.mods[5], 0.1f, &pd, &md, &pur, &heal);
        tot_cb += pd;
    }
    CHECK(nearf(tot_cb, 300.0f, 0.01f),
          "Brewmaster Cinder Brew ignite ticks 5 x 60 = 300 physical");
    CHECK(nearf(d2_hero_brewmaster_cinder_brew_radius(), 400.0f) &&
          nearf(d2_hero_brewmaster_cinder_brew_cast_range(), 950.0f) &&
          nearf(d2_hero_brewmaster_cinder_brew_duration(), 5.0f) &&
          nearf(d2_hero_brewmaster_cinder_brew_slow_pct(1), 24.0f) &&
          nearf(d2_hero_brewmaster_cinder_brew_slow_pct(4), 36.0f) &&
          nearf(d2_hero_brewmaster_cinder_brew_impact_damage(1), 40.0f) &&
          nearf(d2_hero_brewmaster_cinder_brew_total_ignite(4), 300.0f) &&
          nearf(d2_hero_brewmaster_cinder_brew_ignite_tick(4), 60.0f),
          "Brewmaster Cinder Brew rank helpers");
    init_duel(&env, &ext, 78, 900.0f, 25);
    ok = d2_hero_brewmaster_cast(&env, &ext, nullptr, 0, 1,
                                 5000.0f, 0.0f, -1);
    CHECK(ok == 1 &&
          find_mod(&ext, 5, D2_MOD_BRM_CINDER_BREW) != nullptr,
          "Brewmaster Cinder Brew clamps cast point to 950 range");

    /* E Drunken Brawler rank4: evasion/armor/MS/AS/MR + 20% PRD crit. */
    init_duel(&env, &ext, 78, 150.0f, 25);
    ok = d2_hero_brewmaster_cast(&env, &ext, nullptr, 0, 2,
                                 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Brewmaster E Drunken Brawler cast succeeds");
    D2Modifier *db = find_mod(&ext, 0, D2_MOD_BRM_DRUNKEN_BRAWLER);
    CHECK(db != nullptr && nearf(db->duration, -1.0f) &&
          nearf(db->delta_armor, 9.0f) &&
          nearf(db->delta_ms_pct, 0.10f) &&
          nearf(db->delta_as, 40.0f) &&
          nearf(db->delta_evasion, 0.30f) &&
          nearf(db->delta_mr, 0.20f),
          "Brewmaster Drunken Brawler rank4 all stance stats");
    D2ModAggStats dagg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(dagg.armor, 9.0f) && nearf(dagg.ms_pct, 0.10f) &&
          nearf(dagg.as, 40.0f) && nearf(dagg.evasion, 0.30f) &&
          nearf(dagg.mr, 0.20f),
          "Brewmaster Drunken Brawler aggregate stats");
    ext.prd_streak[0][2] = 100;
    float crit_dmg = 0.0f;
    int crit = d2_hero_brewmaster_drunken_brawler_crit_roll(
        &env, &ext, 0, 4, 150.0f, &crit_dmg);
    CHECK(crit == 1 && nearf(crit_dmg, 270.0f, 0.01f) &&
          ext.prd_streak[0][2] == 0,
          "Brewmaster Drunken Brawler forced PRD crit 150 * 1.8 = 270");
    CHECK(nearf(d2_hero_brewmaster_drunken_brawler_armor(1), 3.0f) &&
          nearf(d2_hero_brewmaster_drunken_brawler_armor(4), 9.0f) &&
          nearf(d2_hero_brewmaster_drunken_brawler_ms_pct(4), 10.0f) &&
          nearf(d2_hero_brewmaster_drunken_brawler_evasion_pct(1), 15.0f) &&
          nearf(d2_hero_brewmaster_drunken_brawler_evasion_pct(4), 30.0f) &&
          nearf(d2_hero_brewmaster_drunken_brawler_crit_chance(), 0.20f) &&
          nearf(d2_hero_brewmaster_drunken_brawler_crit_multiplier(4), 1.8f) &&
          nearf(d2_hero_brewmaster_drunken_brawler_attack_speed(4), 40.0f) &&
          nearf(d2_hero_brewmaster_drunken_brawler_magic_resist_pct(4), 20.0f),
          "Brewmaster Drunken Brawler rank helpers");

    /* R Primal Split rank3: 24s invulnerable/haste + 105 boulder burst. */
    init_duel(&env, &ext, 78, 200.0f, 25);
    add_enemy(&env, 6, 600.0f, 0.0f);
    float bhp = env.heroes[5].hp, ehp = env.heroes[6].hp;
    ok = d2_hero_brewmaster_cast(&env, &ext, nullptr, 0, 3,
                                 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Brewmaster R Primal Split cast succeeds");
    D2Modifier *ps = find_mod(&ext, 0, D2_MOD_BRM_PRIMAL_SPLIT);
    CHECK(ps != nullptr && nearf(ps->duration, 24.0f) &&
          (ps->state_mask & D2_STATE_INVULN) != 0u &&
          (ps->state_mask & D2_STATE_PHASED) != 0u &&
          nearf(ps->delta_ms_pct, 0.30f),
          "Brewmaster Primal Split 24s INVULN|PHASED +30% haste");
    CHECK(nearf(bhp - env.heroes[5].hp, 105.0f, 0.01f) &&
          nearf(env.heroes[6].hp, ehp),
          "Brewmaster Primal Split 350u boulder burst 105 physical");
    CHECK(nearf(d2_hc_deal_hero_damage(&env, &ext, 0, 0, 500.0f,
                                       D2_DMG_MAGICAL, 1), 0.0f),
          "Brewmaster Primal Split invulnerability blocks damage");
    CHECK(nearf(d2_hero_brewmaster_primal_split_duration(1), 16.0f) &&
          nearf(d2_hero_brewmaster_primal_split_duration(2), 20.0f) &&
          nearf(d2_hero_brewmaster_primal_split_duration(3), 24.0f) &&
          nearf(d2_hero_brewmaster_primal_split_damage(1), 35.0f) &&
          nearf(d2_hero_brewmaster_primal_split_damage(2), 70.0f) &&
          nearf(d2_hero_brewmaster_primal_split_damage(3), 105.0f) &&
          nearf(d2_hero_brewmaster_primal_split_boulder_radius(), 350.0f),
          "Brewmaster Primal Split rank helpers");
}

int main() {
    test_spirit_breaker();
    test_alchemist();
    test_silencer();
    test_obsidian_destroyer();
    test_lycan();
    test_brewmaster();
    std::printf("[test_wave3d_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
