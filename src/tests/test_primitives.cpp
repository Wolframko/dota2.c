#include "dota_modifiers.cuh"
#include <cstdio>
#include <cstring>
#include <cmath>

static int g_pass = 0, g_fail = 0;
#define CHECK(cond, msg) do { \
    if (cond) { ++g_pass; } \
    else { ++g_fail; std::fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); } \
} while (0)

int main() {
    /* 1. PRD empirical accuracy across 100k rolls for 15%, 25%, 35% */
    const float probs[3] = { 0.15f, 0.25f, 0.35f };
    for (int k = 0; k < 3; ++k) {
        uint32_t rng = 12345u + (uint32_t)k * 999u;
        uint16_t streak = 0;
        int procs = 0, N = 100000;
        for (int i = 0; i < N; ++i) procs += d2_prd_roll(probs[k], &streak, &rng);
        float emp = (float)procs / (float)N;
        std::printf("[test_primitives] PRD p=%.2f -> C=%.6f, emp=%.4f\n",
                    probs[k], d2_prd_c_from_p(probs[k]), emp);
        CHECK(std::fabs(emp - probs[k]) < 0.005f, "PRD empirical rate within 0.5% of nominal p");
    }

    /* 2. Modifier stacking, BKB blocking, status resistance, DoT ticks, dispel */
    D2HeroModBank bank;
    std::memset(&bank, 0, sizeof(bank));

    D2Modifier stun{};
    stun.mod_id = 101;
    stun.caster_slot = 5;
    stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    stun.duration = 2.0f;
    stun.state_mask = D2_STATE_STUNNED;
    CHECK(d2_mod_apply(&bank, &stun, 1, 0.0f) == 0, "Non-piercing stun blocked by BKB");
    CHECK(d2_mod_apply(&bank, &stun, 0, 0.25f) == 1, "Stun applied without BKB");
    CHECK(std::fabs(bank.mods[0].remaining - 1.5f) < 1e-4f, "25% status resistance trims 2.0s stun to 1.5s");

    D2Modifier dot{};
    dot.mod_id = 102;
    dot.caster_slot = 5;
    dot.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE | D2_MOD_FLAG_STACK_REFRESH;
    dot.duration = 3.0f;
    dot.max_stacks = 3;
    dot.tick_interval = 1.0f;
    dot.dot_dmg = 50.0f;
    dot.dot_dmg_type = D2_DMG_MAGICAL;
    dot.delta_ms_pct = -0.15f;
    d2_mod_apply(&bank, &dot, 0, 0.0f);
    d2_mod_apply(&bank, &dot, 0, 0.0f);
    D2ModAggStats agg = d2_mod_aggregate(&bank);
    CHECK((agg.state_mask & D2_STATE_STUNNED) != 0, "Aggregated state_mask reports STUNNED");
    CHECK(std::fabs(agg.ms_pct - (-0.30f)) < 1e-4f, "2 stacks of -15% slow = -30%");

    float tot_mag = 0.0f;
    for (int t = 0; t < 30; ++t) {
        float pd, md, pu, hl;
        d2_mod_tick_bank(&bank, D2_DT, &pd, &md, &pu, &hl);
        tot_mag += md;
    }
    CHECK(std::fabs(tot_mag - 100.0f) < 1e-3f, "2-stack 50/s DoT deals 100 dmg after 1.0s");

    /* Basic dispel removes DoT slow, leaves Stun; strong dispel removes Stun too */
    d2_mod_dispel(&bank, 1, 0);
    agg = d2_mod_aggregate(&bank);
    CHECK(std::fabs(agg.ms_pct) < 1e-4f, "Basic dispel clears dispellable DoT slow");
    CHECK((agg.state_mask & D2_STATE_STUNNED) != 0, "Basic dispel does NOT clear stun");
    d2_mod_dispel(&bank, 1, 1);
    agg = d2_mod_aggregate(&bank);
    CHECK((agg.state_mask & D2_STATE_STUNNED) == 0, "Strong dispel clears stun");

    /* 3. Linear wave & Thinker pool allocation */
    D2LinearWave waves[D2_MAX_LINEAR_WAVES];
    std::memset(waves, 0, sizeof(waves));
    D2LinearWave w{}; w.effect_id = 1; w.max_dist = 1075.0f; w.dmg = 310.0f;
    CHECK(d2_wave_spawn(waves, &w) == 0, "Linear wave spawns into slot 0");

    D2Thinker thinkers[D2_MAX_THINKERS];
    std::memset(thinkers, 0, sizeof(thinkers));
    D2Thinker th{}; th.effect_id = 2; th.delay = 0.5f; th.radius = 250.0f; th.dmg = 240.0f;
    CHECK(d2_thinker_spawn(thinkers, &th) == 0, "Thinker spawns into slot 0");

    std::printf("[test_primitives] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
