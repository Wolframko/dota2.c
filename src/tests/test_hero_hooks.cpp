#include "heroes/hero_nevermore.cuh"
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

    /* Setup lvl-30 SF vs Target Dummy matching live Hero Demo nevermore_shadowraze1.live.json:
     * Caster at (0,0) facing yaw=0, level=30, souls=0, Raze rank=4 (280 raw dmg)
     * Target dummy at (200,0), maxHp=5620, mr=0.25 -> expected post-reduction damage = 210.0! */
    env.heroes[0].alive = 1; env.heroes[0].team = 0; env.heroes[0].hero_id = 11;
    env.heroes[0].x = 0.0f; env.heroes[0].y = 0.0f; env.heroes[0].yaw = 0.0f;
    env.heroes[0].level = 30; env.heroes[0].max_hp = 2420.0f; env.heroes[0].hp = 2420.0f;
    env.heroes[0].souls = 0;
    ext.ability_lvl[0][0] = 4;

    env.heroes[5].alive = 1; env.heroes[5].team = 1; env.heroes[5].hero_id = 11;
    env.heroes[5].x = 200.0f; env.heroes[5].y = 0.0f;
    env.heroes[5].max_hp = 5620.0f; env.heroes[5].hp = 5620.0f;
    env.heroes[5].magic_resist = 0.25f;

    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_nevermore_cast(&env, &ext, nullptr, 0, 0, 200.0f, 0.0f, 5);
    float dmg1 = hp0 - env.heroes[5].hp;
    std::printf("[test_hero_hooks] SF Raze Q rank 4 vs 25%% MR dummy: dmg=%.2f (expected 210.00)\n", dmg1);
    CHECK(ok == 1, "Shadowraze Q cast succeeded");
    CHECK(std::fabs(dmg1 - 210.0f) < 1e-3f, "Exact 1:1 live Hero Demo damage = 210.0 on first raze");
    CHECK(env.heroes[5].raze_stacks == 1, "Target received 1 raze stack");

    /* Second raze with 1 stack: raw = 280 + 80 = 360 -> 360 * 0.75 = 270.0 */
    float hp1 = env.heroes[5].hp;
    d2_hero_nevermore_cast(&env, &ext, nullptr, 0, 0, 200.0f, 0.0f, 5);
    float dmg2 = hp1 - env.heroes[5].hp;
    std::printf("[test_hero_hooks] SF Raze Q 2nd stack: dmg=%.2f (expected 270.00)\n", dmg2);
    CHECK(std::fabs(dmg2 - 270.0f) < 1e-3f, "Exact 1:1 second raze stack damage = 270.0");

    /* Requiem spawns 18 linear waves when souls == 20 */
    env.heroes[0].souls = 20;
    ext.ability_lvl[0][3] = 3;
    d2_hero_nevermore_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    int active_waves = 0;
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i) active_waves += ext.waves[i].active;
    CHECK(active_waves == 18, "Requiem emits 18 radial D2LinearWave lines");

    /* Presence aura applies -6 armor at level 30 within 1200u */
    d2_hero_nevermore_aura_tick(&env, &ext, 0);
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(std::fabs(agg.armor - (-6.0f)) < 1e-3f, "Presence aura applies -6 armor");

    std::printf("[test_hero_hooks] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
