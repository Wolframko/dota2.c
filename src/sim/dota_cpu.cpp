#include "dota2.h"
#include "dota_sim.cuh"

#include <stdio.h>
#include <stdlib.h>
#include <thread>
#include <vector>

struct D2Batch {
    int      num_envs;
    int      mode;
    int      agents_per_env;
    int      num_threads;
    D2MapData map;
    D2EnvState *envs;
    uint32_t *seeds;
    float    *obs;
    float    *entity_obs;
    int       entity_obs_enabled;
    float    *rew;
    uint8_t  *done;
    int32_t   lineup[D2_MAX_HEROES];
};

extern "C" {

void d2_init_synthetic_mid_map(D2MapData *map) {
    if (!map) return;
    d2_sim_init_synthetic_map(map);
}

int d2_load_map(const char *path, D2MapData *out_map) {
    if (!path || !out_map) return -1;
    FILE *f = fopen(path, "rb");
    if (!f) return -1;
    D2MapData tmp;
    size_t n = fread(&tmp, 1, sizeof(tmp), f);
    fclose(f);
    if (n != sizeof(tmp)) return -1;
    if (tmp.magic != D2_MAP_MAGIC) return -1;
    if (tmp.version != 1u) return -1;
    if (tmp.nav_size != (uint32_t)D2_NAV_SIZE) return -1;
    if (tmp.num_trees > (uint32_t)D2_MAX_TREES) return -1;
    *out_map = tmp;
    return 0;
}

int d2_save_map(const char *path, const D2MapData *map) {
    if (!path || !map) return -1;
    FILE *f = fopen(path, "wb");
    if (!f) return -1;
    size_t n = fwrite(map, 1, sizeof(*map), f);
    int close_rc = fclose(f);
    if (n != sizeof(*map) || close_rc != 0) return -1;
    return 0;
}

D2Batch *d2_create_batch(int num_envs, int mode, const D2MapData *map, uint32_t seed) {
    if (num_envs <= 0) return NULL;
    if (mode != D2_MODE_1V1_SF && mode != D2_MODE_5V5) mode = D2_MODE_1V1_SF;

    D2Batch *b = (D2Batch *)calloc(1, sizeof(D2Batch));
    if (!b) return NULL;
    b->num_envs = num_envs;
    b->mode = mode;
    b->agents_per_env = d2_sim_agents_per_env(mode);
    if (map) b->map = *map;
    else d2_sim_init_synthetic_map(&b->map);

    size_t n_agents = (size_t)num_envs * (size_t)b->agents_per_env;
    b->envs = (D2EnvState *)calloc((size_t)num_envs, sizeof(D2EnvState));
    b->seeds = (uint32_t *)calloc((size_t)num_envs, sizeof(uint32_t));
    b->obs = (float *)calloc(n_agents * (size_t)D2_OBS_DIM, sizeof(float));
    b->rew = (float *)calloc(n_agents, sizeof(float));
    b->done = (uint8_t *)calloc((size_t)num_envs, sizeof(uint8_t));
    if (!b->envs || !b->seeds || !b->obs || !b->rew || !b->done) {
        free(b->envs); free(b->seeds); free(b->obs); free(b->rew); free(b->done);
        free(b);
        return NULL;
    }

    unsigned hc = std::thread::hardware_concurrency();
    if (hc == 0u) hc = 1u;
    if (hc > 8u) hc = 8u;
    b->num_threads = (int)hc;

    for (int i = 0; i < num_envs; ++i) {
        uint32_t s = seed + (uint32_t)i * 2654435761u;
        if (s == 0u) s = 0x1F123BB5u;
        b->seeds[i] = s;
        for (int k = 0; k < D2_MAX_HEROES; ++k) b->envs[i].lineup[k] = b->lineup[k];
        d2_sim_reset_env(&b->envs[i], &b->map, b->mode, s);
        d2_sim_build_obs(&b->envs[i], &b->map,
                         b->obs + (size_t)i * (size_t)b->agents_per_env * D2_OBS_DIM);
        for (int a = 0; a < b->agents_per_env; ++a) {
            b->rew[(size_t)i * (size_t)b->agents_per_env + (size_t)a] = 0.0f;
        }
        b->done[i] = 0u;
    }
    return b;
}

void d2_destroy_batch(D2Batch *batch) {
    if (!batch) return;
    free(batch->envs);
    free(batch->seeds);
    free(batch->obs);
    free(batch->entity_obs);
    free(batch->rew);
    free(batch->done);
    free(batch);
}

void d2_set_lineup(D2Batch *batch, const int32_t hero_ids[D2_MAX_HEROES]) {
    if (!batch || !hero_ids) return;
    for (int k = 0; k < D2_MAX_HEROES; ++k) {
        batch->lineup[k] = hero_ids[k];
    }
    for (int i = 0; i < batch->num_envs; ++i) {
        for (int k = 0; k < D2_MAX_HEROES; ++k) {
            batch->envs[i].lineup[k] = hero_ids[k];
        }
    }
}

void d2_reset_batch(D2Batch *batch, const uint8_t *reset_mask) {
    if (!batch) return;
    for (int i = 0; i < batch->num_envs; ++i) {
        if (reset_mask && !reset_mask[i]) continue;
        for (int k = 0; k < D2_MAX_HEROES; ++k) batch->envs[i].lineup[k] = batch->lineup[k];
        d2_sim_reset_env(&batch->envs[i], &batch->map, batch->mode, batch->seeds[i]);
        d2_sim_build_obs(&batch->envs[i], &batch->map,
                         batch->obs + (size_t)i * (size_t)batch->agents_per_env * D2_OBS_DIM);
        if (batch->entity_obs_enabled && batch->entity_obs) {
            d2_sim_build_entity_obs(&batch->envs[i], &batch->map,
                                    batch->entity_obs + (size_t)i * (size_t)batch->agents_per_env * D2_ENTITY_OBS_DIM);
        }
        for (int a = 0; a < batch->agents_per_env; ++a) {
            batch->rew[(size_t)i * (size_t)batch->agents_per_env + (size_t)a] = 0.0f;
        }
        batch->done[i] = 0u;
    }
}

void d2_step_batch(D2Batch *batch, const D2Action *actions, int action_repeat) {
    if (!batch) return;
    int agents = batch->agents_per_env;
    int reps = (action_repeat < 1) ? D2_ACTION_REPEAT : action_repeat;

    auto run_range = [&](int begin, int end) {
        for (int i = begin; i < end; ++i) {
            const D2Action *act = actions
                ? (actions + (size_t)i * (size_t)agents)
                : NULL;
            float *obs_i = batch->obs + (size_t)i * (size_t)agents * D2_OBS_DIM;
            float *eobs_i = (batch->entity_obs_enabled && batch->entity_obs)
                ? (batch->entity_obs + (size_t)i * (size_t)agents * D2_ENTITY_OBS_DIM)
                : NULL;
            float *rew_i = batch->rew + (size_t)i * (size_t)agents;
            d2_sim_step_env_ex(&batch->envs[i], &batch->map, act, reps, obs_i, eobs_i, rew_i, &batch->done[i]);
        }
    };

    if (batch->num_envs >= 64 && batch->num_threads > 1) {
        int nt = batch->num_threads;
        if (nt > batch->num_envs) nt = batch->num_envs;
        int chunk = (batch->num_envs + nt - 1) / nt;
        if (chunk < 1) chunk = 1;
        std::vector<std::thread> threads;
        threads.reserve((size_t)nt - 1u);
        for (int t = 1; t < nt; ++t) {
            int s = t * chunk;
            if (s >= batch->num_envs) break;
            int e = s + chunk;
            if (e > batch->num_envs) e = batch->num_envs;
            threads.emplace_back(run_range, s, e);
        }
        int e0 = chunk;
        if (e0 > batch->num_envs) e0 = batch->num_envs;
        run_range(0, e0);
        for (size_t t = 0; t < threads.size(); ++t) threads[t].join();
    } else {
        run_range(0, batch->num_envs);
    }
}

int d2_batch_is_cuda(const D2Batch *batch) {
    (void)batch;
    return 0;
}

int d2_batch_num_envs(const D2Batch *batch) {
    return batch ? batch->num_envs : 0;
}

int d2_batch_agents_per_env(const D2Batch *batch) {
    return batch ? batch->agents_per_env : 0;
}

float *d2_get_obs_ptr(D2Batch *batch) {
    return batch ? batch->obs : NULL;
}

void d2_enable_entity_obs(D2Batch *batch, int enabled) {
    if (!batch) return;
    if (!enabled) {
        batch->entity_obs_enabled = 0;
        return;
    }
    if (!batch->entity_obs) {
        size_t n = (size_t)batch->num_envs * (size_t)batch->agents_per_env * (size_t)D2_ENTITY_OBS_DIM;
        batch->entity_obs = (float *)calloc(n, sizeof(float));
        if (!batch->entity_obs) return;
    }
    batch->entity_obs_enabled = 1;
    for (int i = 0; i < batch->num_envs; ++i) {
        d2_sim_build_entity_obs(&batch->envs[i], &batch->map,
                                batch->entity_obs + (size_t)i * (size_t)batch->agents_per_env * D2_ENTITY_OBS_DIM);
    }
}

float *d2_get_entity_obs_ptr(D2Batch *batch) {
    return (batch && batch->entity_obs_enabled) ? batch->entity_obs : NULL;
}

float *d2_get_rew_ptr(D2Batch *batch) {
    return batch ? batch->rew : NULL;
}

uint8_t *d2_get_done_ptr(D2Batch *batch) {
    return batch ? batch->done : NULL;
}

D2EnvState *d2_get_env_ptr(D2Batch *batch, int env_idx) {
    if (!batch || env_idx < 0 || env_idx >= batch->num_envs) return NULL;
    return &batch->envs[env_idx];
}

} /* extern "C" */
