#include "items/item_registry.cuh"
#include <cstdio>
#include <cstring>
#include <cmath>

static int g_pass = 0, g_fail = 0;
#define CHECK(cond, msg) do { \
    if (cond) { ++g_pass; } \
    else { ++g_fail; std::fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); } \
} while (0)

int main() {
    D2EnvState env;
    D2HeroExtState ext;
    std::memset(&env, 0, sizeof(env));
    std::memset(&ext, 0, sizeof(ext));
    env.rng_state = 42u;

    env.heroes[0].alive = 1; env.heroes[0].team = 0; env.heroes[0].max_hp = 1000.f; env.heroes[0].hp = 500.f;
    env.heroes[0].max_mp = 1000.f; env.heroes[0].mp = 800.f; env.heroes[0].x = 0.f; env.heroes[0].y = 0.f;

    env.heroes[5].alive = 1; env.heroes[5].team = 1; env.heroes[5].max_hp = 1000.f; env.heroes[5].hp = 1000.f;
    env.heroes[5].max_mp = 500.f; env.heroes[5].mp = 500.f;
    env.heroes[5].magic_resist = 0.25f; env.heroes[5].x = 400.f; env.heroes[5].y = 0.f;

    /* 1. Blink Dagger overshoot rule: >1200u target blinks 960u */
    d2_item_use_742(&env, &ext, nullptr, 0, D2_ITEM_BLINK_DAGGER, 2000.f, 0.f, -1);
    CHECK(std::fabs(env.heroes[0].x - 960.f) < 1.0f, "Blink Dagger overshoot penalty lands at 960u");

    /* 2. Shiva's Guard: 200 mag dmg * 0.75 = 150 dmg + -40% slow */
    env.heroes[0].x = 0.f;
    d2_item_use_742(&env, &ext, nullptr, 0, D2_ITEM_SHIVAS_GUARD, 0.f, 0.f, -1);
    CHECK(std::fabs(env.heroes[5].hp - 850.f) < 0.1f, "Shiva's Guard deals exact 150 dmg vs 25% MR");
    CHECK(std::fabs(d2_mod_aggregate(&ext.mods[5]).ms_pct - (-0.40f)) < 1e-4f, "Shiva applies -40% slow");

    /* 3. Scythe of Vyse: HEX + SILENCE + DISARM */
    d2_item_use_742(&env, &ext, nullptr, 0, D2_ITEM_SCYTHE_OF_VYSE, 0.f, 0.f, 5);
    uint32_t st = d2_mod_aggregate(&ext.mods[5]).state_mask;
    CHECK((st & D2_STATE_HEXED) && (st & D2_STATE_SILENCED) && (st & D2_STATE_DISARMED), "Hex applies HEX+SILENCE+DISARM");

    /* 4. BKB basic-dispels debuffs and grants BKB state */
    d2_item_use_742(&env, &ext, nullptr, 5, D2_ITEM_BKB, 0.f, 0.f, -1);
    CHECK((d2_mod_aggregate(&ext.mods[5]).state_mask & D2_STATE_BKB) != 0, "BKB grants debuff immunity");
    CHECK((d2_mod_aggregate(&ext.mods[5]).state_mask & D2_STATE_HEXED) == 0, "BKB basic dispel clears Hex");

    /* 5. Desolator -6 armor pierces BKB + Daedalus 30% PRD 225% crit */
    int crits = 0;
    for (int i = 0; i < 10000; ++i) {
        float m = d2_item_on_attack_mult(&env, &ext, 0, 5, 1, 1);
        if (m > 2.0f) ++crits;
    }
    CHECK(std::fabs(d2_mod_aggregate(&ext.mods[5]).armor - (-6.0f)) < 1e-3f, "Desolator -6 armor pierces BKB");
    CHECK(crits > 2800 && crits < 3200, "Daedalus 30% PRD crit rate within [28%, 32%]");

    std::printf("[test_items] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
