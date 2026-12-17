// Standalone adversarial fuzzer for libdota2_cpu (D2Batch C API).
//
// Feeds random + adversarial D2Action streams (NaN/Inf/out-of-range coords,
// invalid target indices, rapid STOP/cast/move/buy/use spam) across N envs,
// asserting every step:
//   * obs (N*A*160) and rew (N*A) contain no NaN/Inf
//   * all hero/creep/tower positions are finite and within [-8192, 8192]
//   * no negative HP/MP/cooldowns, alive in {0,1}, done in {0,1}
//   * two batches from the same seed + action stream stay bit-identical
//
// Build:
//   g++ -O3 -std=c++17 -Wall -Wextra -Werror -pthread -Iinclude -Isrc/sim
//       src/tools/fuzz_sim.cpp src/sim/dota_cpu.cpp -o build/fuzz_sim -lm
//
// Usage:
//   ./build/fuzz_sim [--envs 128] [--steps 1000] [--seed 1337] [--map PATH] [--mode 0|1]

#include "dota2.h"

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

// Weighted command list: hammers STOP, casts, move, buy/use-item.
const int32_t kCmdBag[] = {
    D2_CMD_NOOP, D2_CMD_MOVE, D2_CMD_STOP, D2_CMD_STOP,
    D2_CMD_ATTACK_HERO, D2_CMD_ATTACK_CREEP, D2_CMD_ATTACK_TOWER,
    D2_CMD_CAST_Q, D2_CMD_CAST_W, D2_CMD_CAST_E, D2_CMD_CAST_R,
    D2_CMD_CAST_Q, D2_CMD_CAST_W, D2_CMD_CAST_E,
    D2_CMD_USE_ITEM, D2_CMD_USE_ITEM, D2_CMD_BUY_ITEM, D2_CMD_BUY_ITEM,
    D2_CMD_STOP, D2_CMD_MOVE,
};
const int kNumCmdBag = (int)(sizeof(kCmdBag) / sizeof(kCmdBag[0]));

D2Action gen_action(uint64_t seed, long step, int env, int agent) {
    // Independent deterministic stream per (seed, step, env, agent).
    uint64_t x = seed ^ ((uint64_t)(step + 1) * 0xD6E8FEB86659FD93ULL) ^
                 ((uint64_t)(env + 1) * 0xA5A3564E27F8862FULL) ^
                 ((uint64_t)(agent + 1) * 0x9E3779B97F4A7C15ULL);
    D2Action a{};
    a.cmd = kCmdBag[splitmix64(x) % (uint64_t)kNumCmdBag];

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
        if (done[i] != 0u && done[i] != 1u) {
            fail(tag, step, i, "done not in {0,1}", (double)done[i]);
        }
    }

    for (int i = 0; i < envs; ++i) {
        const D2EnvState *e = d2_get_env_ptr(b, i);
        if (!e) fail_plain(tag, step, i, "d2_get_env_ptr returned NULL");

        for (int h = 0; h < D2_MAX_HEROES; ++h) {
            const D2Hero &hero = e->heroes[h];
            check_finite_pos(tag, step, i, "hero", hero.x, hero.y, hero.z);
            check_nonneg(tag, step, i, "hero hp", hero.hp);
            check_nonneg(tag, step, i, "hero max_hp", hero.max_hp);
            check_nonneg(tag, step, i, "hero mp", hero.mp);
            check_nonneg(tag, step, i, "hero max_mp", hero.max_mp);
            check_nonneg(tag, step, i, "hero attack_cd", hero.attack_cd);
            check_nonneg(tag, step, i, "hero attack_windup", hero.attack_windup);
            check_nonneg(tag, step, i, "hero cast_windup", hero.cast_windup);
            check_nonneg(tag, step, i, "hero cd_q", hero.cd_q);
            check_nonneg(tag, step, i, "hero cd_w", hero.cd_w);
            check_nonneg(tag, step, i, "hero cd_e", hero.cd_e);
            check_nonneg(tag, step, i, "hero cd_r", hero.cd_r);
            check_nonneg(tag, step, i, "hero raze_stack_timer", hero.raze_stack_timer);
            check_nonneg(tag, step, i, "hero respawn_timer", hero.respawn_timer);
            check_nonneg(tag, step, i, "hero salve_timer", hero.salve_timer);
            check_nonneg(tag, step, i, "hero bottle_timer", hero.bottle_timer);
            if (!std::isfinite(hero.gold) || !std::isfinite(hero.xp) || !std::isfinite(hero.yaw)) {
                fail_plain(tag, step, i, "non-finite hero scalar");
            }
            if (hero.alive != 0u && hero.alive != 1u) {
                fail(tag, step, i, "hero alive not in {0,1}", (double)hero.alive);
            }
            if (hero.raze_stacks < 0 || hero.souls < 0) {
                fail_plain(tag, step, i, "negative raze_stacks/souls");
            }
        }

        for (int c = 0; c < D2_MAX_CREEPS; ++c) {
            const D2Creep &cr = e->creeps[c];
            check_finite_pos(tag, step, i, "creep", cr.x, cr.y, cr.z);
            check_nonneg(tag, step, i, "creep hp", cr.hp);
            check_nonneg(tag, step, i, "creep max_hp", cr.max_hp);
            check_nonneg(tag, step, i, "creep attack_cd", cr.attack_cd);
            check_nonneg(tag, step, i, "creep aggro_timer", cr.aggro_timer);
            if (cr.alive != 0u && cr.alive != 1u) {
                fail(tag, step, i, "creep alive not in {0,1}", (double)cr.alive);
            }
        }

        for (int t = 0; t < D2_MAX_TOWERS; ++t) {
            const D2Tower &tw = e->towers[t];
            check_finite_pos(tag, step, i, "tower", tw.x, tw.y, tw.z);
            check_nonneg(tag, step, i, "tower hp", tw.hp);
            check_nonneg(tag, step, i, "tower max_hp", tw.max_hp);
            check_nonneg(tag, step, i, "tower attack_cd", tw.attack_cd);
            if (tw.alive != 0u && tw.alive != 1u) {
                fail(tag, step, i, "tower alive not in {0,1}", (double)tw.alive);
            }
        }

        for (int p = 0; p < D2_MAX_PROJ; ++p) {
            const D2Projectile &pr = e->projs[p];
            if (!std::isfinite(pr.x) || !std::isfinite(pr.y)) {
                fail_plain(tag, step, i, "non-finite projectile position");
            }
            check_nonneg(tag, step, i, "projectile speed", pr.speed);
            check_nonneg(tag, step, i, "projectile dmg", pr.dmg);
        }

        for (int r = 0; r < 2; ++r) {
            if (!std::isfinite(e->raze_fx_x[r]) || !std::isfinite(e->raze_fx_y[r]) ||
                !std::isfinite(e->raze_fx_timer[r])) {
                fail_plain(tag, step, i, "non-finite raze fx");
            }
            check_nonneg(tag, step, i, "raze_fx_timer", e->raze_fx_timer[r]);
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
}

void usage(const char *prog) {
    std::printf(
        "Usage: %s [--envs N] [--steps S] [--seed SEED] [--map PATH] [--mode 0|1]\n"
        "  --envs  N     number of parallel environments (default 128)\n"
        "  --steps S     number of agent steps to fuzz (default 1000)\n"
        "  --seed SEED   base RNG seed (default 1337)\n"
        "  --map PATH    optional .d2map file (default synthetic mid map)\n"
        "  --mode 0|1    0 = 1v1_SF, 1 = 5v5 (default 0)\n",
        prog);
}

} // namespace

int main(int argc, char **argv) {
    int envs = 128;
    long steps = 1000;
    uint64_t seed = 1337;
    std::string map_path;
    int mode = D2_MODE_1V1_SF;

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

    uint32_t base_seed = (uint32_t)(seed & 0xFFFFFFFFu);
    D2Batch *ba = d2_create_batch(envs, mode, map_ptr, base_seed);
    D2Batch *bb = d2_create_batch(envs, mode, map_ptr, base_seed);
    if (!ba || !bb) {
        std::fprintf(stderr, "d2_create_batch failed\n");
        return 1;
    }
    if (d2_batch_is_cuda(ba) || d2_batch_num_envs(ba) != envs ||
        d2_batch_agents_per_env(ba) != d2_batch_agents_per_env(bb)) {
        std::fprintf(stderr, "Unexpected batch metadata\n");
        return 1;
    }

    const int agents = d2_batch_agents_per_env(ba);
    std::vector<D2Action> actions((size_t)envs * (size_t)agents);
    std::vector<uint8_t> reset_mask((size_t)envs, 0u);
    long long episodes_done = 0;

    // Validate initial state (reset).
    validate_batch(ba, envs, agents, 0, "reset");
    compare_batches(ba, bb, envs, agents, 0);

    auto t0 = std::chrono::steady_clock::now();
    for (long step = 1; step <= steps; ++step) {
        for (int e = 0; e < envs; ++e) {
            for (int a = 0; a < agents; ++a) {
                actions[(size_t)e * (size_t)agents + (size_t)a] =
                    gen_action(seed, step, e, a);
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
            compare_batches(ba, bb, envs, agents, step);
        }
    }
    auto t1 = std::chrono::steady_clock::now();
    double elapsed = std::chrono::duration<double>(t1 - t0).count();
    if (elapsed <= 0.0) elapsed = 1e-9;

    double env_steps = (double)steps * (double)envs;
    double ticks = env_steps * (double)D2_ACTION_REPEAT;
    std::printf(
        "fuzz_sim: envs=%d agents=%d mode=%d steps=%ld seed=%llu map=%s\n",
        envs, agents, mode, steps, (unsigned long long)seed,
        map_path.empty() ? "<synthetic>" : map_path.c_str());
    std::printf("  throughput: %.2f env_steps/s | %.2f ticks/s (%.3f s)\n",
                env_steps / elapsed, ticks / elapsed, elapsed);
    std::printf("  episodes completed: %lld\n", episodes_done);
    std::printf("  invariants: obs/rew finite, positions in [-8192,8192], "
                "no negative hp/mp/cd, alive/done in {0,1}, bit-identical determinism\n");
    std::printf("FUZZ PASS\n");

    d2_destroy_batch(ba);
    d2_destroy_batch(bb);
    return 0;
}
