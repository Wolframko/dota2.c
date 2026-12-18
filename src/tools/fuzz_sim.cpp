// Standalone adversarial fuzzer for libdota2_cpu (D2Batch C API).
//
// Feeds random + adversarial D2Action streams (NaN/Inf/out-of-range coords,
// invalid target indices, rapid STOP/cast/move/buy/use spam, and all 15
// Stage 3 commands incl. buyback / wards / Roshan) across N envs in both
// 1v1_SF and 5v5 modes, asserting every step:
//   * obs (N*A*160), rew (N*A), heroes, creeps, towers, roshan, wards finite
//   * all positions are within [-8192, 8192]
//   * no negative HP/MP/cooldowns/timers (incl. stun/slow/silence/bkb/
//     buyback/ward/Roshan HP), alive/done/has_aegis in {0,1}
//   * two batches from the same seed + draft + action stream stay bit-identical
//
// Build:
//   g++ -O3 -std=c++17 -Wall -Wextra -Werror -pthread -Iinclude -Isrc/sim
//       src/tools/fuzz_sim.cpp src/sim/dota_cpu.cpp -o build/fuzz_sim -lm
//
// Usage:
//   ./build/fuzz_sim [--envs 128] [--steps 1000] [--seed 1337] [--map PATH]
//                    [--mode 0|1] [--all-modes]

#include "dota2.h"
#include "dota2_heroes_742.h"

#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <limits>
#include <string>
#include <vector>

namespace {

inline uint64_t splitmix64(uint64_t &x) {
    uint64_t z = (x += 0x9E3779B97F4A7C15ULL);
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
    return z ^ (z >> 31);
}

[[noreturn]] void fail(const char *tag, long step, int env, const char *what, double val) {
    std::fprintf(stderr,
                 "FUZZ FAIL [%s] step=%ld env=%d: %s (value=%.9g)\n",
                 tag, step, env, what, val);
    std::exit(1);
}

[[noreturn]] void fail_plain(const char *tag, long step, int env, const char *what) {
    std::fprintf(stderr, "FUZZ FAIL [%s] step=%ld env=%d: %s\n", tag, step, env, what);
    std::exit(1);
}

const float kAdvCoords[] = {
    0.0f,
    8192.0f,
    -8192.0f,
    8192.5f,
    -8192.5f,
    1.0e6f,
    -1.0e6f,
    1.0e30f,
    -1.0e30f,
    std::numeric_limits<float>::quiet_NaN(),
    std::numeric_limits<float>::infinity(),
    -std::numeric_limits<float>::infinity(),
    123.456f,
    -7000.25f,
    7000.25f,
    0.5f,
};
const int kNumAdvCoords = (int)(sizeof(kAdvCoords) / sizeof(kAdvCoords[0]));

const int32_t kAdvTargets[] = {
    -1, -100, 0, 1, 2, 4, 5, 9, 10, 15, 63, 64, 1000,
    std::numeric_limits<int32_t>::min(),
    std::numeric_limits<int32_t>::max(),
};
const int kNumAdvTargets = (int)(sizeof(kAdvTargets) / sizeof(kAdvTargets[0]));

// 1v1_SF weighted command list: hammers STOP, casts, move, buy/use-item.
const int32_t kCmdBag1v1[] = {
    D2_CMD_NOOP, D2_CMD_MOVE, D2_CMD_STOP, D2_CMD_STOP,
    D2_CMD_ATTACK_HERO, D2_CMD_ATTACK_CREEP, D2_CMD_ATTACK_TOWER,
    D2_CMD_CAST_Q, D2_CMD_CAST_W, D2_CMD_CAST_E, D2_CMD_CAST_R,
    D2_CMD_CAST_Q, D2_CMD_CAST_W, D2_CMD_CAST_E,
    D2_CMD_USE_ITEM, D2_CMD_USE_ITEM, D2_CMD_BUY_ITEM, D2_CMD_BUY_ITEM,
    D2_CMD_STOP, D2_CMD_MOVE,
};
const int kNumCmdBag1v1 = (int)(sizeof(kCmdBag1v1) / sizeof(kCmdBag1v1[0]));

// 5v5 weighted command list: all 24 Patch 7.42 commands (0..23).
const int32_t kCmdBag5v5[] = {
    D2_CMD_NOOP, D2_CMD_MOVE, D2_CMD_STOP, D2_CMD_STOP,
    D2_CMD_ATTACK_HERO, D2_CMD_ATTACK_CREEP, D2_CMD_ATTACK_TOWER,
    D2_CMD_CAST_Q, D2_CMD_CAST_W, D2_CMD_CAST_E, D2_CMD_CAST_R,
    D2_CMD_CAST_Q, D2_CMD_CAST_W, D2_CMD_CAST_E,
    D2_CMD_USE_ITEM, D2_CMD_USE_ITEM, D2_CMD_BUY_ITEM, D2_CMD_BUY_ITEM,
    D2_CMD_BUYBACK, D2_CMD_PLACE_WARD, D2_CMD_PLACE_WARD,
    D2_CMD_ATTACK_ROSHAN, D2_CMD_LEVEL_UP, D2_CMD_TP_SCROLL,
    D2_CMD_GLYPH, D2_CMD_COURIER,
    D2_CMD_CAST_D, D2_CMD_CAST_F,
    D2_CMD_TOGGLE_ITEM, D2_CMD_SWAP_SLOT, D2_CMD_INTERACT, D2_CMD_INTERACT,
    D2_CMD_STOP, D2_CMD_MOVE,
};
const int kNumCmdBag5v5 = (int)(sizeof(kCmdBag5v5) / sizeof(kCmdBag5v5[0]));

D2Action gen_action(uint64_t seed, long step, int env, int agent, bool is_5v5) {
    // Independent deterministic stream per (seed, step, env, agent).
    uint64_t x = seed ^ ((uint64_t)(step + 1) * 0xD6E8FEB86659FD93ULL) ^
                 ((uint64_t)(env + 1) * 0xA5A3564E27F8862FULL) ^
                 ((uint64_t)(agent + 1) * 0x9E3779B97F4A7C15ULL);
    const int32_t *bag = is_5v5 ? kCmdBag5v5 : kCmdBag1v1;
    const int nbag = is_5v5 ? kNumCmdBag5v5 : kNumCmdBag1v1;
    D2Action a{};
    a.cmd = bag[splitmix64(x) % (uint64_t)nbag];

    // 55% adversarial coordinates, 45% in-map random coordinates.
    uint64_t rc = splitmix64(x);
    if ((rc % 100u) < 55u) {
        a.tx = kAdvCoords[splitmix64(x) % (uint64_t)kNumAdvCoords];
        a.ty = kAdvCoords[splitmix64(x) % (uint64_t)kNumAdvCoords];
    } else {
        a.tx = ((float)(splitmix64(x) >> 40) / 16777216.0f) * 2.0f * D2_MAP_HALF - D2_MAP_HALF;
        a.ty = ((float)(splitmix64(x) >> 40) / 16777216.0f) * 2.0f * D2_MAP_HALF - D2_MAP_HALF;
    }

    // 50% adversarial target indices, 50% random 32-bit indices.
    uint64_t rt = splitmix64(x);
    if ((rt % 100u) < 50u) {
        a.target_idx = kAdvTargets[splitmix64(x) % (uint64_t)kNumAdvTargets];
    } else {
        a.target_idx = (int32_t)(uint32_t)splitmix64(x);
    }
    return a;
}

void pick_draft(uint64_t seed, uint64_t draft_idx, int32_t out_ids[D2_MAX_HEROES]) {
    uint64_t x = seed ^ ((draft_idx + 1ULL) * 0xD1B54A32D192ED03ULL);
    int used[D2_MAX_HEROES];
    int nused = 0;
    for (int k = 0; k < D2_MAX_HEROES; ++k) {
        int chosen = -1;
        while (chosen < 0) {
            int cand = (int)(splitmix64(x) % (uint64_t)D2_ALL_HEROES_742_COUNT);
            bool dup = false;
            for (int j = 0; j < nused; ++j) {
                if (used[j] == cand) {
                    dup = true;
                    break;
                }
            }
            if (!dup) {
                used[nused++] = cand;
                chosen = cand;
            }
        }
        out_ids[k] = D2_ALL_HEROES_742[chosen].hero_id;
    }
}

inline void check_finite(const char *tag, long step, int env, const char *what, float v) {
    if (!std::isfinite(v)) {
        fail(tag, step, env, what, (double)v);
    }
}

inline void check_finite_pos(const char *tag, long step, int env, const char *who, float x, float y, float z) {
    if (!std::isfinite(x) || !std::isfinite(y) || !std::isfinite(z)) {
        fail_plain(tag, step, env, "non-finite position");
    }
    if (x < -D2_MAP_HALF || x > D2_MAP_HALF || y < -D2_MAP_HALF || y > D2_MAP_HALF) {
        fail(tag, step, env, "position out of [-8192, 8192]", x);
    }
    (void)who;
}

inline void check_nonneg(const char *tag, long step, int env, const char *what, float v) {
    if (!std::isfinite(v)) {
        fail(tag, step, env, what, v);
    }
    if (v < 0.0f) {
        fail(tag, step, env, what, v);
    }
}

inline void check_bool01(const char *tag, long step, int env, const char *what, uint8_t v) {
    if (v != 0u && v != 1u) {
        fail(tag, step, env, what, (double)v);
    }
}

void validate_batch(D2Batch *b, int envs, int agents, long step, const char *tag) {
    const float *obs = d2_get_obs_ptr(b);
    const size_t nobs = (size_t)envs * (size_t)agents * (size_t)D2_OBS_DIM;
    for (size_t i = 0; i < nobs; ++i) {
        if (!std::isfinite(obs[i])) {
            fail(tag, step, (int)(i / ((size_t)agents * D2_OBS_DIM)), "non-finite obs", (double)obs[i]);
        }
    }

    const float *rew = d2_get_rew_ptr(b);
    const size_t nrew = (size_t)envs * (size_t)agents;
    for (size_t i = 0; i < nrew; ++i) {
        if (!std::isfinite(rew[i])) {
            fail(tag, step, (int)(i / (size_t)agents), "non-finite rew", (double)rew[i]);
        }
    }

    const uint8_t *done = d2_get_done_ptr(b);
    for (int i = 0; i < envs; ++i) {
        check_bool01(tag, step, i, "done not in {0,1}", done[i]);
    }

    for (int i = 0; i < envs; ++i) {
        const D2EnvState *e = d2_get_env_ptr(b, i);
        if (!e) fail_plain(tag, step, i, "d2_get_env_ptr returned NULL");

        for (int h = 0; h < D2_MAX_HEROES; ++h) {
            const D2Hero &hero = e->heroes[h];
            check_finite_pos(tag, step, i, "hero", hero.x, hero.y, hero.z);
            check_finite(tag, step, i, "hero yaw", hero.yaw);
            check_nonneg(tag, step, i, "hero hp", hero.hp);
            check_nonneg(tag, step, i, "hero max_hp", hero.max_hp);
            check_nonneg(tag, step, i, "hero mp", hero.mp);
            check_nonneg(tag, step, i, "hero max_mp", hero.max_mp);
            check_nonneg(tag, step, i, "hero move_speed", hero.move_speed);
            check_nonneg(tag, step, i, "hero base_dmg", hero.base_dmg);
            check_finite(tag, step, i, "hero armor", hero.armor);
            check_finite(tag, step, i, "hero attack_range", hero.attack_range);
            check_nonneg(tag, step, i, "hero attack_cd", hero.attack_cd);
            check_nonneg(tag, step, i, "hero attack_windup", hero.attack_windup);
            check_nonneg(tag, step, i, "hero cast_windup", hero.cast_windup);
            check_nonneg(tag, step, i, "hero cd_q", hero.cd_q);
            check_nonneg(tag, step, i, "hero cd_w", hero.cd_w);
            check_nonneg(tag, step, i, "hero cd_e", hero.cd_e);
            check_nonneg(tag, step, i, "hero cd_r", hero.cd_r);
            check_nonneg(tag, step, i, "hero raze_stack_timer", hero.raze_stack_timer);
            check_finite(tag, step, i, "hero xp", hero.xp);
            check_finite(tag, step, i, "hero gold", hero.gold);
            check_nonneg(tag, step, i, "hero respawn_timer", hero.respawn_timer);
            check_nonneg(tag, step, i, "hero salve_timer", hero.salve_timer);
            check_nonneg(tag, step, i, "hero bottle_timer", hero.bottle_timer);
            check_finite(tag, step, i, "hero move_tx", hero.move_tx);
            check_finite(tag, step, i, "hero move_ty", hero.move_ty);
            check_nonneg(tag, step, i, "hero stun_timer", hero.stun_timer);
            check_nonneg(tag, step, i, "hero slow_timer", hero.slow_timer);
            check_nonneg(tag, step, i, "hero slow_pct", hero.slow_pct);
            check_nonneg(tag, step, i, "hero silence_timer", hero.silence_timer);
            check_nonneg(tag, step, i, "hero bkb_timer", hero.bkb_timer);
            check_nonneg(tag, step, i, "hero buyback_cd", hero.buyback_cd);
            check_finite(tag, step, i, "hero magic_resist", hero.magic_resist);
            check_nonneg(tag, step, i, "hero attack_point", hero.attack_point);
            check_nonneg(tag, step, i, "hero bat", hero.bat);
            check_nonneg(tag, step, i, "hero proj_speed", hero.proj_speed);
            check_nonneg(tag, step, i, "hero turn_rate", hero.turn_rate);
            if (hero.raze_stacks < 0 || hero.souls < 0) {
                fail_plain(tag, step, i, "negative raze_stacks/souls");
            }
            check_bool01(tag, step, i, "hero moving not in {0,1}", hero.moving);
            check_bool01(tag, step, i, "hero alive not in {0,1}", hero.alive);
            check_bool01(tag, step, i, "hero has_aegis not in {0,1}", hero.has_aegis);
        }

        for (int c = 0; c < D2_MAX_CREEPS; ++c) {
            const D2Creep &cr = e->creeps[c];
            check_finite_pos(tag, step, i, "creep", cr.x, cr.y, cr.z);
            check_nonneg(tag, step, i, "creep hp", cr.hp);
            check_nonneg(tag, step, i, "creep max_hp", cr.max_hp);
            check_finite(tag, step, i, "creep dmg", cr.dmg);
            check_finite(tag, step, i, "creep armor", cr.armor);
            check_finite(tag, step, i, "creep attack_range", cr.attack_range);
            check_nonneg(tag, step, i, "creep attack_cd", cr.attack_cd);
            check_nonneg(tag, step, i, "creep aggro_timer", cr.aggro_timer);
            check_bool01(tag, step, i, "creep alive not in {0,1}", cr.alive);
        }

        for (int t = 0; t < D2_MAX_TOWERS; ++t) {
            const D2Tower &tw = e->towers[t];
            check_finite_pos(tag, step, i, "tower", tw.x, tw.y, tw.z);
            check_nonneg(tag, step, i, "tower hp", tw.hp);
            check_nonneg(tag, step, i, "tower max_hp", tw.max_hp);
            check_finite(tag, step, i, "tower dmg", tw.dmg);
            check_finite(tag, step, i, "tower armor", tw.armor);
            check_finite(tag, step, i, "tower attack_range", tw.attack_range);
            check_nonneg(tag, step, i, "tower attack_cd", tw.attack_cd);
            check_bool01(tag, step, i, "tower alive not in {0,1}", tw.alive);
        }

        for (int p = 0; p < D2_MAX_PROJ; ++p) {
            const D2Projectile &pr = e->projs[p];
            check_finite_pos(tag, step, i, "projectile", pr.x, pr.y, 0.0f);
            check_nonneg(tag, step, i, "projectile speed", pr.speed);
            check_nonneg(tag, step, i, "projectile dmg", pr.dmg);
            check_bool01(tag, step, i, "projectile active not in {0,1}", pr.active);
        }

        for (int r = 0; r < D2_MAX_RUNES; ++r) {
            const D2Rune &rn = e->runes[r];
            check_finite_pos(tag, step, i, "rune", rn.x, rn.y, 0.0f);
            check_bool01(tag, step, i, "rune active not in {0,1}", rn.active);
        }

        for (int r = 0; r < 2; ++r) {
            check_finite(tag, step, i, "raze_fx_x", e->raze_fx_x[r]);
            check_finite(tag, step, i, "raze_fx_y", e->raze_fx_y[r]);
            check_nonneg(tag, step, i, "raze_fx_timer", e->raze_fx_timer[r]);
        }

        const D2Roshan &rosh = e->roshan;
        check_finite_pos(tag, step, i, "roshan", rosh.x, rosh.y, 0.0f);
        check_nonneg(tag, step, i, "roshan hp", rosh.hp);
        check_nonneg(tag, step, i, "roshan max_hp", rosh.max_hp);
        check_finite(tag, step, i, "roshan dmg", rosh.dmg);
        check_finite(tag, step, i, "roshan armor", rosh.armor);
        check_nonneg(tag, step, i, "roshan attack_cd", rosh.attack_cd);
        check_nonneg(tag, step, i, "roshan respawn_timer", rosh.respawn_timer);
        check_nonneg(tag, step, i, "roshan aegis_timer", rosh.aegis_timer);
        check_bool01(tag, step, i, "roshan alive not in {0,1}", rosh.alive);

        for (int w = 0; w < D2_MAX_WARDS; ++w) {
            const D2Ward &ward = e->wards[w];
            check_finite_pos(tag, step, i, "ward", ward.x, ward.y, 0.0f);
            check_nonneg(tag, step, i, "ward timer", ward.timer);
            check_bool01(tag, step, i, "ward active not in {0,1}", ward.active);
        }

        for (int c = 0; c < D2_MAX_CAMPS; ++c) {
            check_finite(tag, step, i, "camp_respawn", e->camp_respawn[c]);
        }

        if (!std::isfinite(e->game_time) || e->tick < 0) {
            fail_plain(tag, step, i, "non-finite game_time or negative tick");
        }
    }
}

void compare_batches(D2Batch *a, D2Batch *b, int envs, int agents, long step) {
    const size_t nobs = (size_t)envs * (size_t)agents * (size_t)D2_OBS_DIM;
    const size_t nrew = (size_t)envs * (size_t)agents;
    if (std::memcmp(d2_get_obs_ptr(a), d2_get_obs_ptr(b), nobs * sizeof(float)) != 0) {
        fail_plain("determinism", step, 0, "obs mismatch between identical batches");
    }
    if (std::memcmp(d2_get_rew_ptr(a), d2_get_rew_ptr(b), nrew * sizeof(float)) != 0) {
        fail_plain("determinism", step, 0, "rew mismatch between identical batches");
    }
    if (std::memcmp(d2_get_done_ptr(a), d2_get_done_ptr(b), (size_t)envs * sizeof(uint8_t)) != 0) {
        fail_plain("determinism", step, 0, "done mismatch between identical batches");
    }
    for (int i = 0; i < envs; ++i) {
        const D2EnvState *ea = d2_get_env_ptr(a, i);
        const D2EnvState *eb = d2_get_env_ptr(b, i);
        if (!ea || !eb) fail_plain("determinism", step, i, "d2_get_env_ptr returned NULL");
        if (std::memcmp(ea, eb, sizeof(D2EnvState)) != 0) {
            fail_plain("determinism", step, i, "D2EnvState mismatch between identical batches");
        }
    }
}

void usage(const char *prog) {
    std::printf(
        "Usage: %s [--envs N] [--steps S] [--seed SEED] [--map PATH] [--mode 0|1] [--all-modes]\n"
        "  --envs  N     number of parallel environments (default 128)\n"
        "  --steps S     number of agent steps to fuzz (default 1000)\n"
        "  --seed SEED   base RNG seed (default 1337)\n"
        "  --map PATH    optional .d2map file (default synthetic mid map)\n"
        "  --mode 0|1    0 = 1v1_SF, 1 = 5v5 (default 0)\n"
        "  --all-modes   run 1v1_SF and 5v5 sequentially\n",
        prog);
}

bool run_mode(int mode, int envs, long steps, uint64_t seed,
              const D2MapData *map_ptr, const std::string &map_path) {
    const bool is_5v5 = (mode == D2_MODE_5V5);
    uint32_t base_seed = (uint32_t)(seed & 0xFFFFFFFFu);
    D2Batch *ba = d2_create_batch(envs, mode, map_ptr, base_seed);
    D2Batch *bb = d2_create_batch(envs, mode, map_ptr, base_seed);
    if (!ba || !bb) {
        std::fprintf(stderr, "d2_create_batch failed\n");
        if (ba) d2_destroy_batch(ba);
        if (bb) d2_destroy_batch(bb);
        return false;
    }
    if (d2_batch_is_cuda(ba) || d2_batch_num_envs(ba) != envs ||
        d2_batch_num_envs(bb) != envs ||
        d2_batch_agents_per_env(ba) != d2_batch_agents_per_env(bb)) {
        std::fprintf(stderr, "Unexpected batch metadata\n");
        d2_destroy_batch(ba);
        d2_destroy_batch(bb);
        return false;
    }

    const int agents = d2_batch_agents_per_env(ba);
    const int expected_agents = is_5v5 ? D2_MAX_HEROES : 2;
    if (agents != expected_agents) {
        std::fprintf(stderr, "Unexpected agents_per_env=%d for mode=%d\n", agents, mode);
        d2_destroy_batch(ba);
        d2_destroy_batch(bb);
        return false;
    }

    uint64_t drafts_tested = 0;
    auto apply_new_draft = [&](long step, const char *tag) {
        int32_t ids[D2_MAX_HEROES];
        pick_draft(seed, drafts_tested, ids);
        d2_set_lineup(ba, ids);
        d2_set_lineup(bb, ids);
        d2_reset_batch(ba, nullptr);
        d2_reset_batch(bb, nullptr);
        drafts_tested += 1;
        validate_batch(ba, envs, agents, step, tag);
        validate_batch(bb, envs, agents, step, tag);
        compare_batches(ba, bb, envs, agents, step);
    };

    if (is_5v5) {
        apply_new_draft(0, "draft-reset");
    } else {
        validate_batch(ba, envs, agents, 0, "reset");
        validate_batch(bb, envs, agents, 0, "reset");
        compare_batches(ba, bb, envs, agents, 0);
    }

    std::vector<D2Action> actions((size_t)envs * (size_t)agents);
    std::vector<uint8_t> reset_mask((size_t)envs, 0u);
    long long episodes_done = 0;

    auto t0 = std::chrono::steady_clock::now();
    for (long step = 1; step <= steps; ++step) {
        if (is_5v5 && step > 1 && ((step - 1) % 100 == 0)) {
            apply_new_draft(step, "draft-reset");
        }
        for (int e = 0; e < envs; ++e) {
            for (int a = 0; a < agents; ++a) {
                actions[(size_t)e * (size_t)agents + (size_t)a] =
                    gen_action(seed, step, e, a, is_5v5);
            }
        }
        d2_step_batch(ba, actions.data(), D2_ACTION_REPEAT);
        d2_step_batch(bb, actions.data(), D2_ACTION_REPEAT);

        validate_batch(ba, envs, agents, step, "A");
        validate_batch(bb, envs, agents, step, "B");
        compare_batches(ba, bb, envs, agents, step);

        bool any_done = false;
        const uint8_t *done = d2_get_done_ptr(ba);
        for (int e = 0; e < envs; ++e) {
            if (done[e]) {
                reset_mask[(size_t)e] = 1u;
                episodes_done += 1;
                any_done = true;
            } else {
                reset_mask[(size_t)e] = 0u;
            }
        }
        if (any_done) {
            d2_reset_batch(ba, reset_mask.data());
            d2_reset_batch(bb, reset_mask.data());
            validate_batch(ba, envs, agents, step, "A-reset");
            validate_batch(bb, envs, agents, step, "B-reset");
            compare_batches(ba, bb, envs, agents, step);
        }
    }
    auto t1 = std::chrono::steady_clock::now();
    double elapsed = std::chrono::duration<double>(t1 - t0).count();
    if (elapsed <= 0.0) elapsed = 1e-9;

    double env_steps = (double)steps * (double)envs;
    double ticks = env_steps * (double)D2_ACTION_REPEAT;
    std::printf(
        "fuzz_sim: mode=%d (%s) envs=%d agents=%d steps=%ld seed=%llu map=%s\n",
        mode, is_5v5 ? "5v5" : "1v1_SF", envs, agents, steps,
        (unsigned long long)seed,
        map_path.empty() ? "<synthetic>" : map_path.c_str());
    std::printf("  throughput: %.2f env_steps/s | %.2f ticks/s (%.3f s)\n",
                env_steps / elapsed, ticks / elapsed, elapsed);
    std::printf("  episodes completed: %lld\n", episodes_done);
    if (is_5v5) {
        std::printf("  drafts tested: %llu (random 10-hero lineups via d2_set_lineup)\n",
                    (unsigned long long)drafts_tested);
    }
    std::printf("  invariants: obs/rew/entities finite, positions in [-8192,8192], "
                "no negative hp/mp/cd/stun/slow/silence/bkb/buyback/ward/roshan, "
                "alive/done/has_aegis in {0,1}, bit-identical determinism\n");

    d2_destroy_batch(ba);
    d2_destroy_batch(bb);
    return true;
}

} // namespace

int main(int argc, char **argv) {
    int envs = 128;
    long steps = 1000;
    uint64_t seed = 1337;
    std::string map_path;
    int mode = D2_MODE_1V1_SF;
    bool all_modes = false;

    for (int i = 1; i < argc; ++i) {
        std::string arg = argv[i];
        auto next_val = [&](const char *flag) -> const char * {
            if (i + 1 >= argc) {
                std::fprintf(stderr, "Missing value for %s\n", flag);
                usage(argv[0]);
                std::exit(2);
            }
            return argv[++i];
        };
        if (arg == "--envs") {
            envs = std::atoi(next_val("--envs"));
        } else if (arg == "--steps") {
            steps = std::atol(next_val("--steps"));
        } else if (arg == "--seed") {
            seed = (uint64_t)std::strtoull(next_val("--seed"), nullptr, 10);
        } else if (arg == "--map") {
            map_path = next_val("--map");
        } else if (arg == "--mode") {
            mode = std::atoi(next_val("--mode"));
        } else if (arg == "--all-modes") {
            all_modes = true;
        } else if (arg == "--help" || arg == "-h") {
            usage(argv[0]);
            return 0;
        } else {
            std::fprintf(stderr, "Unknown argument: %s\n", arg.c_str());
            usage(argv[0]);
            return 2;
        }
    }

    if (envs < 1) {
        std::fprintf(stderr, "--envs must be >= 1\n");
        return 2;
    }
    if (steps < 0) {
        std::fprintf(stderr, "--steps must be >= 0\n");
        return 2;
    }
    if (mode != D2_MODE_1V1_SF && mode != D2_MODE_5V5) {
        std::fprintf(stderr, "--mode must be 0 (1v1_SF) or 1 (5v5)\n");
        return 2;
    }

    D2MapData map;
    const D2MapData *map_ptr = nullptr;
    if (!map_path.empty()) {
        if (d2_load_map(map_path.c_str(), &map) != 0) {
            std::fprintf(stderr, "Failed to load map: %s\n", map_path.c_str());
            return 1;
        }
        map_ptr = &map;
    }

    bool ok = true;
    if (all_modes) {
        ok = run_mode(D2_MODE_1V1_SF, envs, steps, seed, map_ptr, map_path) &&
             run_mode(D2_MODE_5V5, envs, steps, seed, map_ptr, map_path);
    } else {
        ok = run_mode(mode, envs, steps, seed, map_ptr, map_path);
    }
    if (!ok) return 1;
    std::printf("FUZZ PASS\n");
    return 0;
}
