#include "items/item_registry_ext.cuh"
#include <cstdio>
#include <cstring>
#include <cmath>

static int g_pass = 0, g_fail = 0;

#define CHECK(cond, msg) do { \
    if (cond) { ++g_pass; } \
    else { ++g_fail; std::fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); } \
} while (0)

#define CHECK_NEAR(a, b, tol, msg) do { \
    double _a = (double)(a), _b = (double)(b); \
    if (std::fabs(_a - _b) <= (double)(tol)) { ++g_pass; } \
    else { ++g_fail; std::fprintf(stderr, "FAIL [%s:%d]: %s (got %.4f, expected %.4f)\n", \
        __FILE__, __LINE__, msg, _a, _b); } \
} while (0)

static void init_basic(D2EnvState &env, D2HeroExtState &ext) {
    std::memset(&env, 0, sizeof(env));
    std::memset(&ext, 0, sizeof(ext));
    env.rng_state = 0x1234567u;
    D2Hero &c = env.heroes[0];
    c.alive = 1; c.team = 0;
    c.x = 0.0f; c.y = 0.0f; c.yaw = 0.0f;
    c.hp = c.max_hp = 2000.0f;
    c.mp = c.max_mp = 800.0f;
    c.move_speed = 325.0f;
    c.base_dmg = 100.0f;
    c.armor = 0.0f;
    c.attack_range = 150.0f;
    c.proj_speed = 0.0f;
    c.magic_resist = 0.25f;
    D2Hero &e = env.heroes[5];
    e.alive = 1; e.team = 1;
    e.x = 300.0f; e.y = 0.0f; e.yaw = 0.0f;
    e.hp = e.max_hp = 1000.0f;
    e.mp = e.max_mp = 500.0f;
    e.move_speed = 270.0f;
    e.base_dmg = 0.0f;
    e.armor = 0.0f;
    e.attack_range = 700.0f;
    e.proj_speed = 900.0f;
    e.magic_resist = 0.25f;
}

static void add_ally(D2EnvState &env, int slot, float x, float hp, float max_hp, float mp, float max_mp) {
    D2Hero &a = env.heroes[slot];
    a.alive = 1; a.team = 0;
    a.x = x; a.y = 0.0f; a.yaw = 0.0f;
    a.hp = hp; a.max_hp = max_hp;
    a.mp = mp; a.max_mp = max_mp;
    a.move_speed = 300.0f;
    a.attack_range = 150.0f;
    a.proj_speed = 0.0f;
    a.magic_resist = 0.25f;
}

static void add_enemy(D2EnvState &env, int slot, int team, float x, float hp, float max_hp) {
    D2Hero &e = env.heroes[slot];
    e.alive = 1; e.team = (uint8_t)team;
    e.x = x; e.y = 0.0f; e.yaw = 0.0f;
    e.hp = hp; e.max_hp = max_hp;
    e.mp = e.max_mp = 500.0f;
    e.move_speed = 270.0f;
    e.armor = 0.0f;
    e.attack_range = 700.0f;
    e.proj_speed = 900.0f;
    e.magic_resist = 0.25f;
}

static void add_debuff(D2EnvState &env, D2HeroExtState &ext, int target, int slot, uint16_t mod_id) {
    D2Modifier m{};
    m.mod_id = mod_id; m.caster_slot = (int8_t)slot;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    m.duration = 5.0f; m.delta_ms_pct = -0.20f;
    d2_hc_apply_mod(&env, &ext, target, &m);
}

static void add_buff(D2EnvState &env, D2HeroExtState &ext, int target, int slot, uint16_t mod_id) {
    D2Modifier m{};
    m.mod_id = mod_id; m.caster_slot = (int8_t)slot;
    m.flags = D2_MOD_FLAG_DISPELLABLE;
    m.duration = 5.0f; m.delta_ms_pct = 0.10f;
    d2_hc_apply_mod(&env, &ext, target, &m);
}

int main() {
    D2EnvState env;
    D2HeroExtState ext;

    /* ---------------------------------------------------------------- 1. Spec table: all enumerated items cost/cd/mana/range/passives verified vs live 7.42 */
    struct ExpSpec {
        int id; int cost; float cd; float mana; float range;
        float hp; float mp; float armor; float dmg; float as; float ms; float range_add; float mr_pp;
    };
    const ExpSpec expected[] = {
        { D2_ITEM_EXT_POWER_TREADS,      1400,   0.0f,   0.0f,    0.0f, 200,   0, 0.00f, 15, 25, 55.0f, 0, 0.00f },
        { D2_ITEM_EXT_PHASE_BOOTS,       1450,   8.0f,   0.0f,    0.0f,   0,   0, 4.00f, 15,  0, 55.0f, 0, 0.00f },
        { D2_ITEM_EXT_ARCANE_BOOTS,      1500,  50.0f,   0.0f,    0.0f,   0, 150, 0.00f,  0,  0, 50.0f, 0, 0.00f },
        { D2_ITEM_EXT_BOOTS_OF_TRAVEL,   2500,  40.0f,   0.0f,    0.0f,   0,   0, 0.00f,  0,  0, 90.0f, 0, 0.00f },
        { D2_ITEM_EXT_MAGIC_WAND,         460,  15.0f,   0.0f,    0.0f,  60,  36, 0.50f,  4,  3,  0.0f, 0, 0.38f },
        { D2_ITEM_EXT_BRACER,             505,   0.0f,   0.0f,    0.0f, 150,  24, 0.34f,  7,  2,  0.0f, 0, 0.25f },
        { D2_ITEM_EXT_WRAITH_BAND,        505,   0.0f,   0.0f,    0.0f,  40,  24, 2.59f,  3, 15,  0.0f, 0, 0.25f },
        { D2_ITEM_EXT_NULL_TALISMAN,      505,   0.0f,   0.0f,    0.0f,  40, 120, 0.34f,  3,  2,  0.0f, 0, 0.63f },
        { D2_ITEM_EXT_SOUL_RING,          805,  30.0f,   0.0f,    0.0f, 120,   0, 2.00f,  9,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_ORB_OF_CORROSION,   880,   0.0f,   0.0f,    0.0f,   0,   0, 1.17f,  0,  7,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_FORCE_STAFF,       2200,  19.0f, 150.0f,  550.0f, 175, 120, 0.00f,  0,  0,  0.0f, 0, 1.25f },
        { D2_ITEM_EXT_HURRICANE_PIKE,    4550,  19.0f, 150.0f,  650.0f, 500, 180, 3.34f, 22, 20,  0.0f, 0, 1.88f },
        { D2_ITEM_EXT_EULS_SCEPTER,      2600,  23.0f, 175.0f,  550.0f,   0, 120, 0.00f,  0,  0, 20.0f, 0, 1.25f },
        { D2_ITEM_EXT_WIND_WAKER,        6800,  19.0f, 175.0f,  550.0f,   0, 420, 0.00f,  0,  0, 25.0f, 0, 4.38f },
        { D2_ITEM_EXT_GLIMMER_CAPE,      2150,  15.0f, 125.0f,  600.0f,   0,   0, 0.00f,  0,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_URN_OF_SHADOWS,     875,  10.0f,   0.0f,  750.0f,  40,  24, 2.34f,  3,  2,  0.0f, 0, 0.25f },
        { D2_ITEM_EXT_SPIRIT_VESSEL,     2725,  10.0f,   0.0f,  750.0f, 200, 120, 3.67f, 15, 10,  0.0f, 0, 1.25f },
        { D2_ITEM_EXT_MEKANSM,           1775,  50.0f, 100.0f, 1200.0f,   0,   0, 5.00f,  0,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_GUARDIAN_GREAVES,  4350,  45.0f,   0.0f, 1200.0f,   0, 150, 5.00f,  0,  0, 55.0f, 0, 0.00f },
        { D2_ITEM_EXT_PIPE_OF_INSIGHT,   3725,  50.0f, 150.0f, 1200.0f,   0,   0, 0.00f,  0,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_CRIMSON_GUARD,     3725,  40.0f,  75.0f, 1200.0f, 250,   0, 7.00f,  0,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_SOLAR_CREST,       2575,  16.0f, 100.0f, 1000.0f, 200, 200, 7.00f,  0,  0, 25.0f, 0, 0.00f },
        { D2_ITEM_EXT_LOTUS_ORB,         3850,  15.0f, 175.0f,  900.0f,   0, 250,10.00f,  0,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_GHOST_SCEPTER,     1500,  22.0f,   0.0f,    0.0f, 100,  60, 0.84f,  7,  5,  0.0f, 0, 0.63f },
        { D2_ITEM_EXT_AEON_DISK,         3000, 105.0f,   0.0f,    0.0f, 250, 300, 0.00f,  0,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_BLINK_DAGGER,      2250,  15.0f,   0.0f, 1200.0f,   0,   0, 0.00f,  0,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_OVERWHELMING_BLINK,6800,  15.0f,   0.0f, 1200.0f, 500,   0, 0.00f, 37,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_SWIFT_BLINK,       6800,  15.0f,   0.0f, 1200.0f,   0,   0, 4.17f,  0, 25,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_ARCANE_BLINK,      6800,   9.0f,   0.0f, 1400.0f,   0, 300, 0.00f,  0,  0,  0.0f, 0, 3.13f },
        { D2_ITEM_EXT_SHADOW_BLADE,      3250,  25.0f,  75.0f,    0.0f,   0,   0, 0.00f, 25, 35,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_SILVER_EDGE,       5700,  23.0f,  75.0f,    0.0f,   0,   0, 0.00f, 70, 35,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_MANTA_STYLE,       4550,  34.0f, 125.0f,    0.0f, 200, 120, 4.34f, 15, 41, 19.5f, 0, 1.25f },
        { D2_ITEM_EXT_LINKENS_SPHERE,    4800,  14.0f,   0.0f,  700.0f, 340, 204, 2.84f, 25, 17,  0.0f, 0, 2.13f },
        { D2_ITEM_EXT_BLACK_KING_BAR,    4050,  95.0f,  50.0f,    0.0f, 200,   0, 0.00f, 39,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_SANGE_AND_YASHA,   4000,   0.0f,   0.0f,    0.0f, 320,   0, 2.67f, 23, 36, 32.5f, 0, 0.00f },
        { D2_ITEM_EXT_KAYA_AND_SANGE,    4000,   0.0f,   0.0f,    0.0f, 320, 192, 0.00f, 23,  0,  0.0f, 0, 2.00f },
        { D2_ITEM_EXT_YASHA_AND_KAYA,    4000,   0.0f,   0.0f,    0.0f,   0, 192, 2.67f,  0, 36, 32.5f, 0, 2.00f },
        { D2_ITEM_EXT_ARMLET,            2500,   0.0f,   0.0f,    0.0f,   0,   0, 6.00f, 15, 25,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_ECHO_SABRE,        2700,   5.0f,   0.0f,    0.0f, 300,   0, 0.00f, 42,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_HARPOON,           4700,  19.0f,  50.0f,  700.0f, 600,   0, 2.50f, 69, 15,  0.0f,25, 0.00f },
        { D2_ITEM_EXT_DIFFUSAL_BLADE,    2500,  15.0f,  25.0f,  600.0f,   0, 120, 2.50f,  0, 15,  0.0f, 0, 1.25f },
        { D2_ITEM_EXT_DISPERSER,         6100,  15.0f,  75.0f,  600.0f,   0, 120, 6.67f,  0, 40,  0.0f, 0, 1.25f },
        { D2_ITEM_EXT_MAELSTROM,         2950,   0.0f,   0.0f,    0.0f,   0,   0, 0.00f, 25, 25,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_MJOLLNIR,          5500,  35.0f,  50.0f,  800.0f,   0,   0, 0.00f, 25, 90,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_GLEIPNIR,          4650,  17.0f, 150.0f, 1100.0f, 450, 440, 0.00f,  0,  0,  0.0f, 0, 2.50f },
        { D2_ITEM_EXT_BATTLE_FURY,       3900,   3.0f,   0.0f,  350.0f,   0,   0, 0.00f, 50,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_RADIANCE,          4700,   0.0f,   0.0f,    0.0f,   0,   0, 0.00f, 55,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_DESOLATOR,         3500,   0.0f,   0.0f,    0.0f,   0,   0, 0.00f, 55,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_DAEDALUS,          5200,   0.0f,   0.0f,    0.0f,   0,   0, 0.00f, 88,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_MONKEY_KING_BAR,   5000,   0.0f,   0.0f,    0.0f,   0,   0, 0.00f, 55, 50,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_BUTTERFLY,         5000,   0.0f,   0.0f,    0.0f,   0,   0, 5.00f, 30, 60,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_EYE_OF_SKADI,      5900,   0.0f,   0.0f,    0.0f, 700, 420, 5.84f, 52, 35,  0.0f, 0, 4.38f },
        { D2_ITEM_EXT_SATANIC,           5050,  40.0f,   0.0f,    0.0f, 500,   0, 0.00f, 62,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_HEART_OF_TARRASQUE,5300,   0.0f,   0.0f,    0.0f, 800,   0, 0.00f, 59,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_ASSAULT_CUIRASS,   5125,   0.0f,   0.0f,    0.0f,   0,   0,15.00f,  0, 60,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_SHIVAS_GUARD,      4500,  27.0f,  75.0f,    0.0f,   0,   0,17.00f,  0,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_SCYTHE_OF_VYSE,    5200,  20.0f, 250.0f,  800.0f,   0, 360, 0.00f,  0,  0,  0.0f, 0, 3.75f },
        { D2_ITEM_EXT_ORCHID_MALEVOLENCE,3275,  18.0f, 125.0f,  900.0f,   0, 144, 0.00f, 20, 35,  0.0f, 0, 1.50f },
        { D2_ITEM_EXT_BLOODTHORN,        6250,  15.0f, 150.0f,  900.0f,   0, 300, 0.00f, 20, 70,  0.0f, 0, 3.13f },
        { D2_ITEM_EXT_NULLIFIER,         4350,  10.0f,   0.0f,  900.0f,   0,   0,10.00f, 75,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_ABYSSAL_BLADE,     6150,  35.0f,  75.0f,  175.0f, 600,   0, 2.50f, 79, 15,  0.0f,25, 0.00f },
        { D2_ITEM_EXT_REFRESHER_ORB,     5000, 180.0f, 325.0f,    0.0f,   0,   0, 0.00f,  0,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_DAGON_5,           7400,  15.0f, 200.0f,  640.0f, 440, 570, 1.67f, 15, 10,  0.0f, 0, 1.25f },
        { D2_ITEM_EXT_ETHEREAL_BLADE,    5200,  20.0f, 100.0f,  800.0f, 500, 300, 4.17f, 37, 25,  0.0f, 0, 3.13f },
        { D2_ITEM_EXT_OCTARINE_CORE,     5100,   0.0f,   0.0f,    0.0f, 450, 450, 0.00f,  0,  0,  0.0f, 0, 0.00f },
        { D2_ITEM_EXT_BLOODSTONE,        4700,  30.0f,   0.0f,    0.0f, 625, 630, 0.00f,  0,  0,  0.0f, 0, 1.88f }
    };
    const int n_expected = (int)(sizeof(expected) / sizeof(expected[0]));
    CHECK(n_expected == 66, "Registry enumerates 66 Patch 7.42 items in the brief");
    CHECK(D2_NUM_ITEMS_EXT_742 == 67, "D2_NUM_ITEMS_EXT_742 includes NONE slot");

    for (int i = 0; i < n_expected; ++i) {
        const ExpSpec &x = expected[i];
        const D2ItemExtSpec *sp = d2_item_ext_spec(x.id);
        CHECK(sp != 0, "d2_item_ext_spec returns non-null");
        if (!sp) continue;
        CHECK(sp->item_id == x.id, "spec item_id matches enum id");
        CHECK(sp->cost == x.cost, "cost matches live Patch 7.42");
        CHECK_NEAR(sp->cooldown, x.cd, 0.01, "cooldown matches live Patch 7.42");
        CHECK_NEAR(sp->mana_cost, x.mana, 0.01, "mana cost matches live Patch 7.42");
        CHECK_NEAR(sp->cast_range, x.range, 0.01, "cast range matches live Patch 7.42");

        D2Hero h{};
        h.alive = 1;
        h.hp = h.max_hp = 2200.0f;
        h.mp = h.max_mp = 723.0f;
        h.armor = 11.63f;
        h.base_dmg = 186.0f;
        h.move_speed = 325.0f;
        h.attack_range = 150.0f;
        h.proj_speed = 0.0f;
        h.magic_resist = 0.3181f;
        d2_item_ext_apply_passives(&h, x.id);
        CHECK_NEAR(h.max_hp - 2200.0f, x.hp, 0.05, "passive HP delta matches live scene");
        CHECK_NEAR(h.max_mp - 723.0f, x.mp, 0.05, "passive MP delta matches live scene");
        CHECK_NEAR(h.armor - 11.63f, x.armor, 0.02, "passive armor delta matches live scene");
        CHECK_NEAR(h.base_dmg - 186.0f, x.dmg, 0.05, "passive damage delta matches live scene");
        CHECK_NEAR(sp->bonus_as, x.as, 0.05, "passive attack speed delta matches live scene");
        CHECK_NEAR(h.move_speed - 325.0f, x.ms, 0.05, "passive move speed delta matches live scene");
        CHECK_NEAR(h.attack_range - 150.0f, x.range_add, 0.05, "passive attack range delta matches live scene");
        CHECK_NEAR((h.magic_resist - 0.3181f) * 100.0f, x.mr_pp, 0.02, "passive INT MR delta matches live scene");
    }

    /* extra passive/modifier fields from 7.42 data */
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_SANGE_AND_YASHA)->bonus_status_res, 0.16, 1e-5, "S&Y status resist 16%");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_SANGE_AND_YASHA)->bonus_slow_resist, 0.30, 1e-5, "S&Y slow resist 30%");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_KAYA_AND_SANGE)->bonus_spell_amp, 0.10, 1e-5, "K&S spell amp 10%");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_KAYA_AND_SANGE)->bonus_mana_cost_red, 0.25, 1e-5, "K&S mana cost red 25%");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_YASHA_AND_KAYA)->bonus_cast_speed, 0.25, 1e-5, "Y&K cast speed 25%");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_BUTTERFLY)->bonus_evasion, 0.30, 1e-5, "Butterfly evasion 30%");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_RADIANCE)->bonus_evasion, 0.25, 1e-5, "Radiance evasion 25%");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_RADIANCE)->aura_value, 60.0, 1e-5, "Radiance burn 60/s");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_RADIANCE)->aura_radius, 650.0, 1e-5, "Radiance burn radius 650");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_DESOLATOR)->proc_value, 6.0, 1e-5, "Desolator -6 corruption armor");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_DAEDALUS)->proc_chance, 0.30, 1e-5, "Daedalus 30% PRD chance");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_DAEDALUS)->crit_mult, 2.25, 1e-5, "Daedalus 225% crit");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_MONKEY_KING_BAR)->proc_chance, 0.80, 1e-5, "MKB 80% PRD chance");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_MONKEY_KING_BAR)->proc_value, 70.0, 1e-5, "MKB 70 magical pierce");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_MAELSTROM)->proc_value, 110.0, 1e-5, "Maelstrom 110 chain");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_MJOLLNIR)->proc_value, 180.0, 1e-5, "Mjollnir 180 chain");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_SHIVAS_GUARD)->active_value, 225.0, 1e-5, "Shiva blast 225 live 7.42");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_SHIVAS_GUARD)->active_slow_pct, 0.30, 1e-5, "Shiva slow 30% live 7.42");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_SHIVAS_GUARD)->active_radius, 840.0, 1e-5, "Shiva radius 840 live 7.42");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_BLACK_KING_BAR)->active_duration, 9.0, 1e-5, "BKB first-use 9s live 7.42");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_SATANIC)->active_lifesteal, 1.75, 1e-5, "Satanic 175% lifesteal");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_SATANIC)->bonus_lifesteal, 0.25, 1e-5, "Satanic passive 25% lifesteal");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_BLOODSTONE)->bonus_spell_lifesteal, 0.20, 1e-5, "Bloodstone 20% spell lifesteal");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_OCTARINE_CORE)->bonus_cdr, 0.20, 1e-5, "Octarine 20% CDR");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_BLINK_DAGGER)->blink_range, 1200.0, 1e-5, "Blink range 1200");
    CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_BLINK_DAGGER)->blink_clamp, 960.0, 1e-5, "Blink overshoot clamp 960");

    /* ---------------------------------------------------------------- 2. Actives */
    /* Power Treads */
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_POWER_TREADS, 0, 0, -1) == 1, "Power Treads active toggle returns 1");
    CHECK_NEAR(env.heroes[0].mp, 800.0f, 1e-4, "Power Treads is free");

    /* Phase Boots */
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_PHASE_BOOTS, 0, 0, -1) == 1, "Phase Boots active");
    {
        D2ModAggStats a = d2_mod_aggregate(&ext.mods[0]);
        CHECK_NEAR(a.ms_pct, 0.20f, 1e-4, "Phase Boots +20% MS");
        CHECK((a.state_mask & D2_STATE_PHASED) != 0, "Phase Boots grants PHASED");
        CHECK_NEAR(ext.mods[0].mods[0].remaining, 3.0f, 1e-3, "Phase Boots duration 3s");
    }

    /* Arcane Boots */
    init_basic(env, ext);
    add_ally(env, 1, 500.0f, 1000.0f, 1000.0f, 100.0f, 500.0f);
    env.heroes[0].mp = 100.0f; env.heroes[0].max_mp = 500.0f;
    env.heroes[5].mp = 100.0f; env.heroes[5].max_mp = 500.0f;
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_ARCANE_BOOTS, 0, 0, -1) == 1, "Arcane Boots active");
    CHECK_NEAR(env.heroes[0].mp, 250.0f, 1e-3, "Arcane Boots self +150 mana");
    CHECK_NEAR(env.heroes[1].mp, 250.0f, 1e-3, "Arcane Boots ally +150 mana");
    CHECK_NEAR(env.heroes[5].mp, 100.0f, 1e-3, "Arcane Boots enemy unaffected");

    /* Magic Wand */
    init_basic(env, ext);
    env.heroes[0].hp = 100.0f; env.heroes[0].max_hp = 1000.0f;
    env.heroes[0].hp = 100.0f; env.heroes[0].mp = 100.0f; env.heroes[0].max_mp = 800.0f;
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_MAGIC_WAND, 0, 0, -1) == 1, "Magic Wand active");
    CHECK_NEAR(env.heroes[0].hp, 115.0f, 1e-3, "Magic Wand heals 15/charge");
    CHECK_NEAR(env.heroes[0].mp, 115.0f, 1e-3, "Magic Wand restores 15 mana/charge");

    /* Soul Ring */
    init_basic(env, ext);
    env.heroes[0].hp = 1000.0f; env.heroes[0].mp = 100.0f;
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_SOUL_RING, 0, 0, -1) == 1, "Soul Ring active");
    CHECK_NEAR(env.heroes[0].hp, 830.0f, 1e-3, "Soul Ring costs 170 HP");
    CHECK_NEAR(env.heroes[0].mp, 270.0f, 1e-3, "Soul Ring grants 170 mana");
    CHECK(d2_ext_find_mod(&ext, 0, D2_EXT_MOD_ID(D2_ITEM_EXT_SOUL_RING)) >= 0, "Soul Ring buff modifier applied");

    /* Force Staff */
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_FORCE_STAFF, 0, 0, -1) == 1, "Force Staff self cast");
    CHECK_NEAR(env.heroes[0].x, 600.0f, 0.5, "Force Staff pushes 600u");
    CHECK_NEAR(env.heroes[0].mp, 650.0f, 1e-3, "Force Staff costs 150 mana");
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_FORCE_STAFF, 0, 0, 5) == 1, "Force Staff enemy target cast");
    CHECK_NEAR(env.heroes[5].x, 900.0f, 0.5, "Force Staff pushes target 600u along facing");

    /* Hurricane Pike */
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_HURRICANE_PIKE, 0, 0, -1) == 1, "Hurricane Pike ally/self cast");
    CHECK_NEAR(env.heroes[0].x, 600.0f, 0.5, "Hurricane Pike ally push 600u");
    CHECK_NEAR(env.heroes[0].mp, 650.0f, 1e-3, "Hurricane Pike costs 150 mana");
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_HURRICANE_PIKE, 0, 0, 5) == 1, "Hurricane Pike enemy cast");
    CHECK_NEAR(env.heroes[5].x, 725.0f, 0.5, "Hurricane Pike moves enemy 425u away");
    CHECK_NEAR(env.heroes[0].x, -425.0f, 0.5, "Hurricane Pike moves caster 425u back");
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[0]).as, 100.0f, 1e-3, "Hurricane Pike grants +100 AS buff");
    CHECK_NEAR(ext.mods[0].mods[0].remaining, 5.0f, 1e-3, "Hurricane Pike buff lasts 5s");

    /* Eul's / Wind Waker */
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_EULS_SCEPTER, 0, 0, 5) == 1, "Eul's cast");
    CHECK_NEAR(env.heroes[5].hp, 962.5f, 0.1, "Eul's deals 50 magic (37.5 after 25% MR)");
    {
        D2ModAggStats a = d2_mod_aggregate(&ext.mods[5]);
        CHECK((a.state_mask & D2_STATE_INVULN) != 0, "Eul's grants invulnerability");
        CHECK((a.state_mask & D2_STATE_STUNNED) != 0, "Eul's stuns");
        CHECK_NEAR(ext.mods[5].mods[0].remaining, 2.5f, 1e-3, "Eul's lasts 2.5s");
    }
    CHECK_NEAR(env.heroes[0].mp, 625.0f, 1e-3, "Eul's costs 175 mana");
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_WIND_WAKER, 0, 0, 5) == 1, "Wind Waker cast");
    CHECK_NEAR(env.heroes[5].hp, 962.5f, 0.1, "Wind Waker deals 50 magic drop damage");
    CHECK_NEAR(ext.mods[5].mods[0].remaining, 2.5f, 1e-3, "Wind Waker cyclone 2.5s");
    CHECK_NEAR(env.heroes[0].mp, 625.0f, 1e-3, "Wind Waker costs 175 mana");

    /* Glimmer Cape */
    init_basic(env, ext);
    add_ally(env, 1, 100.0f, 1000.0f, 1000.0f, 500.0f, 500.0f);
    add_debuff(env, ext, 1, 0, 9500u);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_GLIMMER_CAPE, 0, 0, 1) == 1, "Glimmer Cape cast on ally");
    {
        D2ModAggStats a = d2_mod_aggregate(&ext.mods[1]);
        CHECK((a.state_mask & D2_STATE_INVIS) != 0, "Glimmer grants INVIS");
        CHECK_NEAR(a.ms_flat, 20.0f, 1e-4, "Glimmer +20 MS active");
        int has_barrier_mod = 0;
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i)
            if (ext.mods[1].mods[i].active && ext.mods[1].mods[i].mod_id == D2_EXT_MOD_ID(D2_ITEM_EXT_GLIMMER_CAPE))
                has_barrier_mod = 1;
        CHECK(has_barrier_mod, "Glimmer barrier/invis modifier applied");
        CHECK_NEAR(ext.mods[1].mods[0].remaining, 5.0f, 1e-2, "Glimmer lasts 5s");
    }
    CHECK_NEAR(env.heroes[0].mp, 675.0f, 1e-3, "Glimmer costs 125 mana");

    /* Urn / Spirit Vessel */
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_URN_OF_SHADOWS, 0, 0, 5) == 1, "Urn cast enemy");
    {
        float pd=0, md=0, pured=0, heal=0;
        d2_mod_tick_bank(&ext.mods[5], 1.0f, &pd, &md, &pured, &heal);
        CHECK_NEAR(md, 25.0f, 1e-3, "Urn deals 25 magic/s");
        CHECK_NEAR(ext.mods[5].mods[0].remaining, 7.0f, 1e-2, "Urn damage ticks over 8s");
    }
    init_basic(env, ext);
    add_ally(env, 1, 100.0f, 500.0f, 1000.0f, 500.0f, 500.0f);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_URN_OF_SHADOWS, 0, 0, 1) == 1, "Urn cast ally");
    {
        float pd=0, md=0, pured=0, heal=0;
        d2_mod_tick_bank(&ext.mods[1], 1.0f, &pd, &md, &pured, &heal);
        CHECK_NEAR(heal, 30.0f, 1e-3, "Urn heals ally 30 HP/s");
    }
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_SPIRIT_VESSEL, 0, 0, 5) == 1, "Vessel cast enemy");
    {
        float pd=0, md=0, pured=0, heal=0;
        CHECK_NEAR(ext.mods[5].mods[0].dot_dmg, 25.0f + 0.04f * 1000.0f, 1e-2, "Vessel tick 25 + 4% current HP");
        d2_mod_tick_bank(&ext.mods[5], 1.0f, &pd, &md, &pured, &heal);
        CHECK_NEAR(md, 65.0f, 1e-2, "Vessel magic damage tick");
    }
    init_basic(env, ext);
    add_ally(env, 1, 100.0f, 500.0f, 1000.0f, 500.0f, 500.0f);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_SPIRIT_VESSEL, 0, 0, 1) == 1, "Vessel cast ally");
    {
        float pd=0, md=0, pured=0, heal=0;
        d2_mod_tick_bank(&ext.mods[1], 1.0f, &pd, &md, &pured, &heal);
        CHECK_NEAR(heal, 40.0f, 1e-3, "Vessel heals ally 40 HP/s");
    }

    /* Mekansm */
    init_basic(env, ext);
    env.heroes[0].hp = 500.0f;
    add_ally(env, 1, 500.0f, 500.0f, 1000.0f, 500.0f, 500.0f);
    env.heroes[5].hp = 500.0f;
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_MEKANSM, 0, 0, -1) == 1, "Mekansm active");
    CHECK_NEAR(env.heroes[0].hp, 750.0f, 1e-2, "Mekansm heals self 250");
    CHECK_NEAR(env.heroes[1].hp, 750.0f, 1e-2, "Mekansm heals ally 250");
    CHECK_NEAR(env.heroes[5].hp, 500.0f, 1e-2, "Mekansm does not heal enemy");
    CHECK_NEAR(env.heroes[0].mp, 700.0f, 1e-3, "Mekansm costs 100 mana");

    /* Guardian Greaves */
    init_basic(env, ext);
    env.heroes[0].hp = 500.0f;
    add_ally(env, 1, 500.0f, 500.0f, 1000.0f, 50.0f, 500.0f);
    add_debuff(env, ext, 1, 0, 9510u);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_GUARDIAN_GREAVES, 0, 0, -1) == 1, "Guardian Greaves active");
    CHECK_NEAR(env.heroes[0].hp, 825.0f, 1e-2, "Greaves heals self 325");
    CHECK_NEAR(env.heroes[1].hp, 825.0f, 1e-2, "Greaves heals ally 325");
    CHECK_NEAR(env.heroes[1].mp, 250.0f, 1e-2, "Greaves restores 200 mana");
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[1]).ms_pct, 0.0f, 1e-4, "Greaves dispels ally debuff");
    CHECK_NEAR(env.heroes[0].mp, 800.0f, 1e-3, "Greaves costs 0 mana");

    /* Pipe / Crimson */
    init_basic(env, ext);
    add_ally(env, 1, 500.0f, 1000.0f, 1000.0f, 500.0f, 500.0f);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_PIPE_OF_INSIGHT, 0, 0, -1) == 1, "Pipe active");
    CHECK(d2_ext_find_mod(&ext, 0, D2_EXT_MOD_ID(D2_ITEM_EXT_PIPE_OF_INSIGHT)) >= 0, "Pipe barrier on self");
    CHECK(d2_ext_find_mod(&ext, 1, D2_EXT_MOD_ID(D2_ITEM_EXT_PIPE_OF_INSIGHT)) >= 0, "Pipe barrier on ally");
    CHECK(d2_ext_find_mod(&ext, 5, D2_EXT_MOD_ID(D2_ITEM_EXT_PIPE_OF_INSIGHT)) < 0, "Pipe excludes enemy");
    CHECK_NEAR(env.heroes[0].mp, 650.0f, 1e-3, "Pipe costs 150 mana");
    init_basic(env, ext);
    add_ally(env, 1, 500.0f, 1000.0f, 1000.0f, 500.0f, 500.0f);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_CRIMSON_GUARD, 0, 0, -1) == 1, "Crimson Guard active");
    CHECK(d2_ext_find_mod(&ext, 0, D2_EXT_MOD_ID(D2_ITEM_EXT_CRIMSON_GUARD)) >= 0, "Crimson Guard buff on self");
    CHECK(d2_ext_find_mod(&ext, 1, D2_EXT_MOD_ID(D2_ITEM_EXT_CRIMSON_GUARD)) >= 0, "Crimson Guard buff on ally");
    CHECK_NEAR(env.heroes[0].mp, 725.0f, 1e-3, "Crimson Guard costs 75 mana");

    /* Solar Crest / Lotus Orb */
    init_basic(env, ext);
    add_ally(env, 1, 500.0f, 1000.0f, 1000.0f, 500.0f, 500.0f);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_SOLAR_CREST, 0, 0, 1) == 1, "Solar Crest ally cast");
    {
        D2ModAggStats a = d2_mod_aggregate(&ext.mods[1]);
        CHECK_NEAR(a.armor, 5.0f, 1e-4, "Solar Crest ally +5 armor");
        CHECK_NEAR(a.as, 60.0f, 1e-3, "Solar Crest ally +60 AS");
        CHECK_NEAR(a.ms_pct, 0.15f, 1e-4, "Solar Crest ally +15% MS");
        CHECK_NEAR(ext.mods[1].mods[0].remaining, 7.0f, 1e-3, "Solar Crest lasts 7s");
        CHECK_NEAR(d2_item_ext_spec(D2_ITEM_EXT_SOLAR_CREST)->active_barrier, 350.0, 1e-4, "Solar Crest barrier 350");
    }
    CHECK_NEAR(env.heroes[0].mp, 700.0f, 1e-3, "Solar Crest costs 100 mana");
    init_basic(env, ext);
    add_ally(env, 1, 500.0f, 1000.0f, 1000.0f, 500.0f, 500.0f);
    add_debuff(env, ext, 1, 0, 9511u);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_LOTUS_ORB, 0, 0, 1) == 1, "Lotus Orb cast ally");
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[1]).ms_pct, 0.0f, 1e-4, "Lotus Orb basic dispels ally");
    CHECK_NEAR(ext.mods[1].mods[0].remaining, 5.0f, 1e-3, "Lotus Orb shell lasts 5s");
    CHECK_NEAR(env.heroes[0].mp, 625.0f, 1e-3, "Lotus Orb costs 175 mana");

    /* Ghost Scepter */
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_GHOST_SCEPTER, 0, 0, -1) == 1, "Ghost Scepter active");
    {
        D2ModAggStats a = d2_mod_aggregate(&ext.mods[0]);
        CHECK((a.state_mask & D2_STATE_DISARMED) != 0, "Ghost applies disarm/ethereal state");
        CHECK_NEAR(ext.mods[0].mods[0].remaining, 4.0f, 1e-3, "Ghost lasts 4s");
        CHECK_NEAR(env.heroes[0].mp, 800.0f, 1e-3, "Ghost costs 0 mana");
    }

    /* Blink Dagger family */
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_BLINK_DAGGER, 2000.0f, 0.0f, -1) == 1, "Blink Dagger cast");
    CHECK_NEAR(env.heroes[0].x, 960.0f, 0.5, "Blink Dagger >1200u overshoot lands at 960u");
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_BLINK_DAGGER, 800.0f, 0.0f, -1) == 1, "Blink Dagger short cast");
    CHECK_NEAR(env.heroes[0].x, 800.0f, 0.5, "Blink Dagger <=1200u reaches exact point");
    init_basic(env, ext);
    env.heroes[0].max_hp = 2700.0f; env.heroes[0].hp = 2700.0f;
    env.heroes[5].x = 100.0f; env.heroes[5].magic_resist = 0.0f;
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_OVERWHELMING_BLINK, 200.0f, 0.0f, -1) == 1, "Overwhelming Blink cast");
    CHECK_NEAR(env.heroes[0].x, 200.0f, 1.0, "Overwhelming Blink teleports");
    CHECK_NEAR(env.heroes[5].hp, 1000.0f - (100.0f + 0.5f * 125.0f), 0.1, "Overwhelming Blink AoE 100+50% STR magic");
    {
        D2ModAggStats a = d2_mod_aggregate(&ext.mods[5]);
        CHECK_NEAR(a.ms_pct, -0.35f, 1e-4, "Overwhelming Blink -35% MS");
        CHECK_NEAR(a.as, -70.0f, 1e-3, "Overwhelming Blink -70 AS");
        CHECK_NEAR(ext.mods[5].mods[0].remaining, 4.5f, 1e-2, "Overwhelming Blink slow 4.5s");
    }
    init_basic(env, ext);
    env.heroes[0].max_hp = 2700.0f; env.heroes[0].hp = 2700.0f;
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_OVERWHELMING_BLINK, 3000.0f, 0.0f, -1) == 1, "Overwhelming Blink overshoot");
    CHECK_NEAR(env.heroes[0].x, 960.0f, 0.5, "Overwhelming Blink overshoot lands at 960u");
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_SWIFT_BLINK, 2000.0f, 0.0f, -1) == 1, "Swift Blink cast");
    CHECK_NEAR(env.heroes[0].x, 960.0f, 0.5, "Swift Blink overshoot lands at 960u");
    {
        D2ModAggStats a = d2_mod_aggregate(&ext.mods[0]);
        CHECK_NEAR(a.as, 35.0f, 1e-3, "Swift Blink active +35 AGI AS");
        CHECK_NEAR(a.armor, 35.0f / 6.0f, 1e-3, "Swift Blink active +35 AGI armor");
        CHECK_NEAR(a.ms_pct, 0.40f, 1e-4, "Swift Blink active +40% MS");
        CHECK_NEAR(ext.mods[0].mods[0].remaining, 6.0f, 1e-2, "Swift Blink buff 6s");
    }
    init_basic(env, ext);
    env.heroes[0].hp = 500.0f; env.heroes[0].mp = 0.0f;
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_ARCANE_BLINK, 2000.0f, 0.0f, -1) == 1, "Arcane Blink cast");
    CHECK_NEAR(env.heroes[0].x, 1120.0f, 0.5, "Arcane Blink range 1400 overshoot clamps 1120u");
    CHECK_NEAR(env.heroes[0].hp, 750.0f, 1e-3, "Arcane Blink heals 250");
    CHECK_NEAR(env.heroes[0].mp, 100.0f, 1e-3, "Arcane Blink restores 100 mana");

    /* Shadow Blade / Silver Edge */
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_SHADOW_BLADE, 0, 0, -1) == 1, "Shadow Blade cast");
    CHECK((d2_mod_aggregate(&ext.mods[0]).state_mask & D2_STATE_INVIS) != 0, "Shadow Blade invisibility");
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[0]).ms_pct, 0.16f, 1e-4, "Shadow Blade +16% MS");
    CHECK_NEAR(env.heroes[0].mp, 725.0f, 1e-3, "Shadow Blade costs 75 mana");
    (void)d2_item_ext_on_attack_proc(&env, &ext, 0, 5, D2_ITEM_EXT_SHADOW_BLADE, 100.0f);
    CHECK_NEAR(env.heroes[5].hp, 825.0f, 0.1, "Shadow Blade attacks deal +175 windwalk damage");
    CHECK((d2_mod_aggregate(&ext.mods[0]).state_mask & D2_STATE_INVIS) == 0, "Shadow Blade invis consumed on attack");
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_SILVER_EDGE, 0, 0, -1) == 1, "Silver Edge cast");
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[0]).ms_pct, 0.18f, 1e-4, "Silver Edge +18% MS");
    (void)d2_item_ext_on_attack_proc(&env, &ext, 0, 5, D2_ITEM_EXT_SILVER_EDGE, 100.0f);
    CHECK_NEAR(env.heroes[5].hp, 700.0f, 0.1, "Silver Edge attacks deal +300 windwalk damage");
    {
        D2ModAggStats a = d2_mod_aggregate(&ext.mods[5]);
        CHECK((a.state_mask & D2_STATE_BROKEN) != 0, "Silver Edge applies BREAK");
        int found_dur = 0;
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i)
            if (ext.mods[5].mods[i].active && ext.mods[5].mods[i].state_mask == D2_STATE_BROKEN)
                found_dur = (std::fabs(ext.mods[5].mods[i].remaining - 5.0f) < 1e-3f);
        CHECK(found_dur, "Silver Edge Break lasts 5s");
    }

    /* Manta Style */
    init_basic(env, ext);
    add_debuff(env, ext, 0, 5, 9502u);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_MANTA_STYLE, 0, 0, -1) == 1, "Manta Style active");
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[0]).ms_pct, 0.0f, 1e-4, "Manta basic dispels self");
    {
        D2ModAggStats a = d2_mod_aggregate(&ext.mods[0]);
        CHECK((a.state_mask & D2_STATE_INVULN) != 0, "Manta grants 0.1s invuln");
        CHECK_NEAR(ext.mods[0].mods[0].remaining, 0.1f, 1e-3, "Manta invuln 0.1s");
    }
    CHECK_NEAR(env.heroes[0].mp, 675.0f, 1e-3, "Manta costs 125 mana");

    /* Linken's Sphere */
    init_basic(env, ext);
    add_ally(env, 1, 100.0f, 1000.0f, 1000.0f, 500.0f, 500.0f);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_LINKENS_SPHERE, 0, 0, 1) == 1, "Linken's transfer cast");
    CHECK(d2_ext_find_mod(&ext, 1, D2_EXT_MOD_ID(D2_ITEM_EXT_LINKENS_SPHERE)) >= 0, "Linken's target modifier applied");
    CHECK_NEAR(env.heroes[0].mp, 800.0f, 1e-3, "Linken's active costs 0 mana");

    /* Black King Bar */
    init_basic(env, ext);
    add_debuff(env, ext, 0, 5, 9503u);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_BLACK_KING_BAR, 0, 0, -1) == 1, "BKB active");
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[0]).ms_pct, 0.0f, 1e-4, "BKB basic dispels debuff");
    CHECK((d2_mod_aggregate(&ext.mods[0]).state_mask & D2_STATE_BKB) != 0, "BKB grants debuff immunity");
    CHECK_NEAR(env.heroes[0].bkb_timer, 9.0f, 1e-3, "BKB live 7.42 first-use 9s timer");
    env.heroes[0].hp = 1000.0f; env.heroes[0].max_hp = 1000.0f; env.heroes[0].magic_resist = 0.25f;
    (void)d2_hc_deal_hero_damage(&env, &ext, 5, 0, 100.0f, D2_DMG_MAGICAL, 0);
    CHECK_NEAR(env.heroes[0].hp, 970.0f, 0.05, "BKB 60% magic resist -> 100 magic deals 30");
    {
        D2Modifier stun{};
        stun.mod_id = 9601u; stun.caster_slot = 5;
        stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        stun.duration = 1.0f; stun.state_mask = D2_STATE_STUNNED;
        CHECK(d2_hc_apply_mod(&env, &ext, 0, &stun) == 0, "BKB blocks non-piercing stun");
    }
    CHECK_NEAR(env.heroes[0].mp, 750.0f, 1e-3, "BKB costs 50 mana");

    /* Armlet of Mordiggian toggle */
    init_basic(env, ext);
    env.heroes[0].hp = 1500.0f; env.heroes[0].max_hp = 2000.0f;
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_ARMLET, 0, 0, -1) == 1, "Armlet active ON");
    CHECK_NEAR(env.heroes[0].max_hp, 2500.0f, 0.1, "Armlet +25 STR -> +500 max HP");
    CHECK_NEAR(env.heroes[0].hp, 2000.0f, 0.1, "Armlet adds 500 current HP");
    {
        D2ModAggStats a = d2_mod_aggregate(&ext.mods[0]);
        CHECK_NEAR(a.armor, 4.0f, 1e-4, "Armlet unholy +4 armor");
        CHECK_NEAR(a.dmg, 35.0f + 25.0f * 1.48f, 1e-2, "Armlet unholy +35 dmg + 25 STR dmg");
        float pd=0, md=0, pured=0, heal=0;
        d2_mod_tick_bank(&ext.mods[0], 1.0f, &pd, &md, &pured, &heal);
        CHECK_NEAR(pured, 45.0f, 1e-3, "Armlet drains 45 HP/s");
    }
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_ARMLET, 0, 0, -1) == 1, "Armlet toggle OFF");
    CHECK_NEAR(env.heroes[0].max_hp, 2000.0f, 0.1, "Armlet OFF restores max HP");
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[0]).armor, 0.0f, 1e-4, "Armlet OFF removes unholy armor");

    /* Harpoon */
    init_basic(env, ext);
    env.heroes[5].x = 600.0f;
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_HARPOON, 0, 0, 5) == 1, "Harpoon Draw Forth cast");
    CHECK_NEAR(env.heroes[0].x, 201.0f, 0.5, "Harpoon melee caster slides half pull");
    CHECK_NEAR(env.heroes[5].x, 399.0f, 0.5, "Harpoon target slides to attack reach");
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[5]).ms_pct, -1.0f, 1e-3, "Harpoon slows target 100%");
    CHECK_NEAR(env.heroes[0].mp, 750.0f, 1e-3, "Harpoon costs 50 mana");

    /* Diffusal Blade / Disperser */
    init_basic(env, ext);
    add_buff(env, ext, 5, 0, 9520u);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_DIFFUSAL_BLADE, 0, 0, 5) == 1, "Diffusal active cast");
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[5]).ms_pct, -1.0f, 1e-3, "Diffusal active slow applied");
    CHECK_NEAR(env.heroes[0].mp, 775.0f, 1e-3, "Diffusal costs 25 mana");
    init_basic(env, ext);
    env.heroes[5].mp = 100.0f; env.heroes[5].max_mp = 500.0f;
    (void)d2_item_ext_on_attack_proc(&env, &ext, 0, 5, D2_ITEM_EXT_DIFFUSAL_BLADE, 100.0f);
    CHECK_NEAR(env.heroes[5].mp, 60.0f, 1e-3, "Diffusal burns 40 mana on attack");
    CHECK_NEAR(env.heroes[5].hp, 960.0f, 0.1, "Diffusal mana burn deals 40 physical damage");
    init_basic(env, ext);
    add_debuff(env, ext, 0, 5, 9521u);
    add_buff(env, ext, 5, 0, 9522u);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_DISPERSER, 0, 0, 5) == 1, "Disperser active cast");
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[0]).ms_pct, 1.0f, 1e-3, "Disperser self haste +100%");
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[5]).ms_pct, -1.0f, 1e-3, "Disperser enemy slow -100%");
    CHECK_NEAR(env.heroes[0].mp, 725.0f, 1e-3, "Disperser costs 75 mana");

    /* Maelstrom / Mjollnir chain proc rates */
    init_basic(env, ext);
    env.heroes[5].hp = env.heroes[5].max_hp = 1.0e6f;
    {
        int procs = 0;
        float start = env.heroes[5].hp;
        for (int i = 0; i < 10000; ++i) {
            float before = env.heroes[5].hp;
            (void)d2_item_ext_on_attack_proc(&env, &ext, 0, 5, D2_ITEM_EXT_MAELSTROM, 100.0f);
            if (env.heroes[5].hp < before - 0.5f) ++procs;
        }
        CHECK(procs > 2200 && procs < 2800, "Maelstrom 25% PRD chain proc rate");
        CHECK_NEAR((start - env.heroes[5].hp) / (procs ? (float)procs : 1.0f), 82.5f, 0.2, "Maelstrom proc deals 110 magic (82.5 after MR)");
    }
    init_basic(env, ext);
    env.heroes[5].hp = env.heroes[5].max_hp = 1.0e6f;
    {
        int procs = 0;
        float start = env.heroes[5].hp;
        for (int i = 0; i < 10000; ++i) {
            float before = env.heroes[5].hp;
            (void)d2_item_ext_on_attack_proc(&env, &ext, 0, 5, D2_ITEM_EXT_MJOLLNIR, 100.0f);
            if (env.heroes[5].hp < before - 0.5f) ++procs;
        }
        CHECK(procs > 2200 && procs < 2800, "Mjollnir 25% PRD chain proc rate");
        CHECK_NEAR((start - env.heroes[5].hp) / (procs ? (float)procs : 1.0f), 135.0f, 0.2, "Mjollnir proc deals 180 magic (135 after MR)");
    }
    init_basic(env, ext);
    add_ally(env, 1, 100.0f, 1000.0f, 1000.0f, 500.0f, 500.0f);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_MJOLLNIR, 0, 0, 1) == 1, "Mjollnir static shield cast");
    CHECK(d2_ext_find_mod(&ext, 1, D2_EXT_MOD_ID(D2_ITEM_EXT_MJOLLNIR)) >= 0, "Mjollnir static shield applied to ally");
    CHECK_NEAR(env.heroes[0].mp, 750.0f, 1e-3, "Mjollnir costs 50 mana");

    /* Desolator */
    init_basic(env, ext);
    env.heroes[5].bkb_timer = 5.0f;
    (void)d2_item_ext_on_attack_proc(&env, &ext, 0, 5, D2_ITEM_EXT_DESOLATOR, 100.0f);
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[5]).armor, -6.0f, 1e-3, "Desolator -6 armor pierces BKB");

    /* Daedalus */
    init_basic(env, ext);
    {
        int crits = 0, mult_ok = 0;
        for (int i = 0; i < 10000; ++i) {
            float m = d2_item_ext_on_attack_proc(&env, &ext, 0, 5, D2_ITEM_EXT_DAEDALUS, 100.0f);
            if (m > 2.0f) { ++crits; if (std::fabs(m - 2.25f) < 1e-5f) ++mult_ok; }
        }
        CHECK(crits > 2800 && crits < 3200, "Daedalus 30% PRD crit rate");
        CHECK(mult_ok == crits && crits > 0, "Daedalus crit multiplier is 2.25x");
    }

    /* Monkey King Bar */
    init_basic(env, ext);
    env.heroes[5].hp = env.heroes[5].max_hp = 1.0e6f;
    env.heroes[5].bkb_timer = 5.0f;
    {
        int procs = 0;
        float start = env.heroes[5].hp;
        for (int i = 0; i < 10000; ++i) {
            float before = env.heroes[5].hp;
            (void)d2_item_ext_on_attack_proc(&env, &ext, 0, 5, D2_ITEM_EXT_MONKEY_KING_BAR, 100.0f);
            if (env.heroes[5].hp < before - 0.5f) ++procs;
        }
        CHECK(procs > 7600 && procs < 8400, "MKB 80% PRD proc rate");
        CHECK_NEAR((start - env.heroes[5].hp) / (procs ? (float)procs : 1.0f), 52.5f, 0.2, "MKB 70 magical pierce (52.5 after 25% MR, pierces BKB)");
    }

    /* Orb of Corrosion / Eye of Skadi / Echo Sabre procs */
    init_basic(env, ext);
    (void)d2_item_ext_on_attack_proc(&env, &ext, 0, 5, D2_ITEM_EXT_ORB_OF_CORROSION, 100.0f);
    {
        D2ModAggStats a = d2_mod_aggregate(&ext.mods[5]);
        CHECK_NEAR(a.armor, -2.0f, 1e-4, "Orb of Corrosion -2 armor");
        CHECK_NEAR(a.ms_pct, -0.16f, 1e-4, "Orb of Corrosion ranged-target slow 16%");
    }
    init_basic(env, ext);
    env.heroes[5].attack_range = 150.0f; env.heroes[5].proj_speed = 0.0f;
    (void)d2_item_ext_on_attack_proc(&env, &ext, 0, 5, D2_ITEM_EXT_ORB_OF_CORROSION, 100.0f);
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[5]).ms_pct, -0.08f, 1e-4, "Orb of Corrosion melee-target slow 8%");
    init_basic(env, ext);
    env.heroes[5].bkb_timer = 5.0f;
    (void)d2_item_ext_on_attack_proc(&env, &ext, 0, 5, D2_ITEM_EXT_EYE_OF_SKADI, 100.0f);
    {
        D2ModAggStats a = d2_mod_aggregate(&ext.mods[5]);
        CHECK_NEAR(a.ms_pct, -0.40f, 1e-4, "Skadi ranged-target slow 40% pierces BKB");
        CHECK_NEAR(a.as, -25.0f, 1e-3, "Skadi attack slow 25");
        CHECK_NEAR(ext.mods[5].mods[0].remaining, 3.0f, 1e-3, "Skadi cold lasts 3s");
    }
    init_basic(env, ext);
    env.heroes[5].attack_range = 150.0f; env.heroes[5].proj_speed = 0.0f;
    (void)d2_item_ext_on_attack_proc(&env, &ext, 0, 5, D2_ITEM_EXT_EYE_OF_SKADI, 100.0f);
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[5]).ms_pct, -0.20f, 1e-4, "Skadi melee-target slow 20%");
    init_basic(env, ext);
    (void)d2_item_ext_on_attack_proc(&env, &ext, 0, 5, D2_ITEM_EXT_ECHO_SABRE, 100.0f);
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[5]).ms_pct, -1.0f, 1e-3, "Echo Sabre slows 100%");
    CHECK_NEAR(ext.mods[5].mods[0].remaining, 0.8f, 1e-3, "Echo Sabre slow lasts 0.8s");

    /* Gleipnir */
    init_basic(env, ext);
    add_enemy(env, 6, 1, 400.0f, 1000.0f, 1000.0f);
    env.heroes[5].x = 100.0f;
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_GLEIPNIR, 0.0f, 0.0f, -1) == 1, "Gleipnir point cast");
    CHECK((d2_mod_aggregate(&ext.mods[5]).state_mask & D2_STATE_ROOTED) != 0, "Gleipnir roots enemy in radius");
    CHECK((d2_mod_aggregate(&ext.mods[6]).state_mask & D2_STATE_ROOTED) == 0, "Gleipnir excludes enemy outside radius");
    CHECK_NEAR(ext.mods[5].mods[0].remaining, 2.0f, 1e-3, "Gleipnir root lasts 2s");
    CHECK_NEAR(env.heroes[0].mp, 650.0f, 1e-3, "Gleipnir costs 150 mana");

    /* Satanic */
    init_basic(env, ext);
    add_debuff(env, ext, 0, 5, 9602u);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_SATANIC, 0, 0, -1) == 1, "Satanic active");
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[0]).ms_pct, 0.0f, 1e-4, "Satanic basic dispels self");
    CHECK(d2_ext_find_mod(&ext, 0, D2_EXT_MOD_ID(D2_ITEM_EXT_SATANIC)) >= 0, "Satanic unholy modifier applied");
    CHECK_NEAR(ext.mods[0].mods[0].remaining, 6.0f, 1e-3, "Satanic active lasts 6s");

    /* Shiva's Guard */
    init_basic(env, ext);
    env.heroes[5].x = 500.0f;
    add_enemy(env, 6, 1, 900.0f, 1000.0f, 1000.0f);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_SHIVAS_GUARD, 0, 0, -1) == 1, "Shiva's Guard cast");
    CHECK_NEAR(env.heroes[5].hp, 831.25f, 0.1, "Shiva deals 225 magic -> 168.75 vs 25% MR");
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[5]).ms_pct, -0.30f, 1e-4, "Shiva applies -30% slow");
    CHECK_NEAR(ext.mods[5].mods[0].remaining, 4.0f, 1e-3, "Shiva slow lasts 4s");
    CHECK_NEAR(env.heroes[6].hp, 1000.0f, 0.01, "Shiva excludes enemy outside 840u");
    CHECK_NEAR(env.heroes[0].mp, 725.0f, 1e-3, "Shiva costs 75 mana");

    /* Scythe of Vyse */
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_SCYTHE_OF_VYSE, 0, 0, 5) == 1, "Scythe cast");
    {
        D2ModAggStats a = d2_mod_aggregate(&ext.mods[5]);
        CHECK((a.state_mask & D2_STATE_HEXED) != 0, "Scythe applies HEX");
        CHECK((a.state_mask & D2_STATE_SILENCED) != 0, "Scythe applies SILENCE");
        CHECK((a.state_mask & D2_STATE_DISARMED) != 0, "Scythe applies DISARM");
        CHECK((a.state_mask & D2_STATE_MUTED) != 0, "Scythe applies MUTE");
        CHECK_NEAR(ext.mods[5].mods[0].remaining, 2.8f, 1e-3, "Scythe hex lasts 2.8s");
        CHECK_NEAR(270.0f + a.ms_flat, 140.0f, 0.1, "Scythe sets 140 move speed");
    }
    CHECK_NEAR(env.heroes[0].mp, 550.0f, 1e-3, "Scythe costs 250 mana");

    /* Orchid / Bloodthorn */
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_ORCHID_MALEVOLENCE, 0, 0, 5) == 1, "Orchid cast");
    CHECK((d2_mod_aggregate(&ext.mods[5]).state_mask & D2_STATE_SILENCED) != 0, "Orchid applies SILENCE");
    CHECK_NEAR(ext.mods[5].mods[0].remaining, 5.0f, 1e-3, "Orchid silence lasts 5s");
    CHECK_NEAR(env.heroes[0].mp, 675.0f, 1e-3, "Orchid costs 125 mana");
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_BLOODTHORN, 0, 0, 5) == 1, "Bloodthorn cast");
    CHECK((d2_mod_aggregate(&ext.mods[5]).state_mask & D2_STATE_SILENCED) != 0, "Bloodthorn applies SILENCE");
    CHECK_NEAR(ext.mods[5].mods[0].remaining, 5.0f, 1e-3, "Bloodthorn silence lasts 5s");
    CHECK_NEAR(env.heroes[0].mp, 650.0f, 1e-3, "Bloodthorn costs 150 mana");

    /* Nullifier */
    init_basic(env, ext);
    add_buff(env, ext, 5, 0, 9605u);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_NULLIFIER, 0, 0, 5) == 1, "Nullifier cast");
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[5]).ms_pct, -0.10f, 1e-4, "Nullifier -10% slow");
    CHECK((d2_mod_aggregate(&ext.mods[5]).state_mask & D2_STATE_MUTED) != 0, "Nullifier applies MUTE");
    CHECK_NEAR(ext.mods[5].mods[0].remaining, 4.0f, 1e-3, "Nullifier lasts 4s");
    init_basic(env, ext);
    env.heroes[5].bkb_timer = 5.0f;
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_NULLIFIER, 0, 0, 5) == 1, "Nullifier cast on BKB target");
    CHECK((d2_mod_aggregate(&ext.mods[5]).state_mask & D2_STATE_MUTED) != 0, "Nullifier mute pierces BKB");

    /* Abyssal Blade */
    init_basic(env, ext);
    env.heroes[5].bkb_timer = 5.0f;
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_ABYSSAL_BLADE, 0, 0, 5) == 1, "Abyssal cast");
    CHECK((d2_mod_aggregate(&ext.mods[5]).state_mask & D2_STATE_STUNNED) != 0, "Abyssal stun pierces BKB");
    CHECK_NEAR(ext.mods[5].mods[0].remaining, 1.6f, 1e-3, "Abyssal stun lasts 1.6s");
    CHECK_NEAR(env.heroes[5].stun_timer, 1.6f, 1e-3, "Abyssal mirrors stun timer");
    CHECK_NEAR(env.heroes[0].mp, 725.0f, 1e-3, "Abyssal costs 75 mana");

    /* Refresher Orb */
    init_basic(env, ext);
    env.heroes[0].cd_q = 5.0f; env.heroes[0].cd_w = 7.0f;
    env.heroes[0].cd_e = 9.0f; env.heroes[0].cd_r = 60.0f;
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_REFRESHER_ORB, 0, 0, -1) == 1, "Refresher Orb cast");
    CHECK(env.heroes[0].cd_q == 0.0f && env.heroes[0].cd_w == 0.0f &&
          env.heroes[0].cd_e == 0.0f && env.heroes[0].cd_r == 0.0f, "Refresher resets Q/W/E/R cooldowns");
    CHECK_NEAR(env.heroes[0].mp, 475.0f, 1e-3, "Refresher costs 325 mana");

    /* Dagon 5 */
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_DAGON_5, 0, 0, 5) == 1, "Dagon 5 cast");
    CHECK_NEAR(env.heroes[5].hp, 400.0f, 0.1, "Dagon 5 deals 800 magic -> 600 vs 25% MR");
    CHECK_NEAR(env.heroes[0].mp, 600.0f, 1e-3, "Dagon 5 costs 200 mana");

    /* Ethereal Blade */
    init_basic(env, ext);
    env.heroes[0].hp = env.heroes[0].max_hp = 2700.0f;
    env.heroes[0].mp = env.heroes[0].max_mp = 1023.0f;
    env.heroes[0].armor = 15.8f;
    env.heroes[5].magic_resist = 0.0f;
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_ETHEREAL_BLADE, 0, 0, 5) == 1, "Ethereal Blade cast");
    CHECK_NEAR(d2_mod_aggregate(&ext.mods[5]).ms_pct, -0.80f, 1e-4, "Ethereal Blade target slow 80%");
    CHECK((d2_mod_aggregate(&ext.mods[5]).state_mask & D2_STATE_DISARMED) != 0, "Ethereal Blade disarms target");
    {
        float stats = (2700.0f - 200.0f) / 20.0f + 15.8f * 6.0f + (1023.0f - 75.0f) / 12.0f;
        CHECK_NEAR(env.heroes[5].hp, 1000.0f - (50.0f + stats), 0.2, "Ethereal Blade blast 50 + stat multiplier magic");
    }
    CHECK_NEAR(ext.mods[5].mods[0].remaining, 4.0f, 1e-3, "Ethereal Blade lasts 4s");
    CHECK_NEAR(env.heroes[0].mp, 923.0f, 1e-3, "Ethereal Blade costs 100 mana");

    /* Bloodstone */
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_BLOODSTONE, 0, 0, -1) == 1, "Bloodstone Bloodpact cast");
    CHECK(d2_ext_find_mod(&ext, 0, D2_EXT_MOD_ID(D2_ITEM_EXT_BLOODSTONE)) >= 0, "Bloodstone active modifier applied");
    CHECK_NEAR(ext.mods[0].mods[0].remaining, 5.0f, 1e-3, "Bloodstone active lasts 5s");
    CHECK_NEAR(env.heroes[0].mp, 800.0f, 1e-3, "Bloodstone costs 0 mana");

    /* passive-only active entries return 0 and cost nothing */
    init_basic(env, ext);
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_AEON_DISK, 0, 0, -1) == 0, "Aeon Disk is passive (use returns 0)");
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_BATTLE_FURY, 0, 0, -1) == 0, "Battle Fury has no combat active");
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_DESOLATOR, 0, 0, -1) == 0, "Desolator passive use returns 0");
    env.heroes[0].mp = 0.0f;
    CHECK(d2_item_ext_use(&env, &ext, 0, 0, D2_ITEM_EXT_DAGON_5, 0, 0, 5) == 0, "Active fails without mana");

    std::printf("[test_items_ext] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
