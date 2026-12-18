#ifndef D2_SYS_ENTITY_OBS_CUH
#define D2_SYS_ENTITY_OBS_CUH

#include "../../../include/dota2.h"
#include "../../../include/dota2_entity_obs.h"

/*
 * Zero-leak OpenAI Five Entity-Centric Observation Builder (6,208 floats/agent).
 * Pure DOTA_HD (CPU + CUDA), zero STL/heap/printf.
 *
 * Strictly FoW-masked: hidden enemy heroes, creeps, summons, couriers, wards,
 * and spell effects are omitted completely so their coordinates/stats/order
 * cannot leak a single bit into any observation float.
 */

DOTA_HD void d2_ent_obs_zero_row(float *row) {
    for (int i = 0; i < D2_ENTITY_FEAT; ++i) row[i] = 0.0f;
}

DOTA_HD float d2_ent_obs_clamp(float v, float lo, float hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

DOTA_HD void d2_ent_obs_fill_rel(float *row, const D2Hero *me,
                                 float ex, float ey, float ez, float yaw) {
    float dx = ex - me->x;
    float dy = ey - me->y;
    float dz = ez - me->z;
    float dist = sqrtf(dx * dx + dy * dy);
    row[D2_EF_DX] = d2_ent_obs_clamp(dx / 8192.0f, -2.0f, 2.0f);
    row[D2_EF_DY] = d2_ent_obs_clamp(dy / 8192.0f, -2.0f, 2.0f);
    row[D2_EF_DZ] = d2_ent_obs_clamp(dz / 8192.0f, -1.0f, 1.0f);
    row[D2_EF_DIST] = d2_ent_obs_clamp(dist / 8192.0f, 0.0f, 2.5f);
    row[D2_EF_COS_YAW] = cosf(yaw);
    row[D2_EF_SIN_YAW] = sinf(yaw);
}

DOTA_HD_NOINLINE void d2_sim_build_entity_obs(const D2EnvState *env, const D2MapData *map,
                                     float *ent_obs_out) {
    if (!env || !ent_obs_out) return;
    int agents = d2_sim_agents_per_env(env->mode);
    int is_night = d2_lane_is_night(&env->real.lane_rules, env->game_time);
    int day = is_night ? 0 : 1;

    uint8_t hv[2][D2_MAX_HEROES];
    uint8_t cv[2][D2_MAX_CREEPS];
    uint8_t tv[2][D2_MAX_TOWERS];
    for (int t = 0; t < 2; ++t) {
        d2_sim_compute_vis(env, map, t, day, hv[t], cv[t], tv[t]);
    }

    for (int a = 0; a < agents; ++a) {
        int self_slot = (env->mode == D2_MODE_1V1_SF) ? ((a == 0) ? 0 : 5) : a;
        const D2Hero *me = &env->heroes[self_slot];
        int my_team = (int)me->team;
        float *out = ent_obs_out + (size_t)a * (size_t)D2_ENTITY_OBS_DIM;

        /* Zero entire 6,208-float observation first (guarantees zero stale/uninit data). */
        for (int i = 0; i < D2_ENTITY_OBS_DIM; ++i) out[i] = 0.0f;

        /* ---- Global + Self-Extended Feature Vector (64 floats) ---- */
        const D2Inventory742 *inv = &env->real.inv742[self_slot];
        const D2SummonTalentState *st = &env->real.summons;
        const D2LaneRulesState *lr = &env->real.lane_rules;
        int g = 0;
        out[g++] = d2_ent_obs_clamp(env->game_time / 3600.0f, 0.0f, 2.0f);
        out[g++] = is_night ? 1.0f : 0.0f;
        out[g++] = (float)my_team;
        out[g++] = d2_ent_obs_clamp(env->glyph_cd[my_team] / 300.0f, 0.0f, 1.0f);
        out[g++] = d2_ent_obs_clamp(env->glyph_timer[my_team] / 7.0f, 0.0f, 1.0f);
        out[g++] = (float)(env->mega_creeps[my_team] & 7u) / 7.0f;
        out[g++] = (float)((env->mega_creeps[my_team] >> 3) & 1u);
        out[g++] = d2_ent_obs_clamp(lr->reliable_gold[self_slot] / 10000.0f, 0.0f, 5.0f);
        out[g++] = d2_ent_obs_clamp(lr->unreliable_gold[self_slot] / 10000.0f, 0.0f, 5.0f);
        out[g++] = d2_ent_obs_clamp(me->gold / 10000.0f, 0.0f, 5.0f);
        out[g++] = d2_ent_obs_clamp((float)me->skill_points / 5.0f, 0.0f, 3.0f);
        out[g++] = st->has_scepter[self_slot] ? 1.0f : 0.0f;
        out[g++] = st->has_shard[self_slot] ? 1.0f : 0.0f;
        out[g++] = (float)inv->pt_attr / 2.0f;
        out[g++] = inv->armlet_on ? 1.0f : 0.0f;
        out[g++] = d2_ent_obs_clamp(me->tp_cd / 80.0f, 0.0f, 1.0f);
        out[g++] = d2_ent_obs_clamp(me->tp_channel / 3.0f, 0.0f, 1.0f);
        out[g++] = d2_ent_obs_clamp(me->buyback_cd / 480.0f, 0.0f, 1.0f);
        out[g++] = d2_ent_obs_clamp((float)inv->neutral_artifact / 320.0f, 0.0f, 1.5f);
        out[g++] = d2_ent_obs_clamp((float)inv->neutral_enchant / 320.0f, 0.0f, 1.5f);
        out[g++] = d2_ent_obs_clamp((float)inv->madstones / 30.0f, 0.0f, 2.0f);
        out[g++] = me->has_aegis ? 1.0f : 0.0f;
        out[g++] = me->has_cheese ? 1.0f : 0.0f;
        out[g++] = me->has_refresher_shard ? 1.0f : 0.0f;
        /* 8 learned talent bits (g = 24..31) */
        for (int b = 0; b < 8; ++b) {
            out[g++] = (st->talent_mask[self_slot] & (1u << b)) ? 1.0f : 0.0f;
        }
        /* 6 main slots + 6 CDs (g = 32..43) */
        for (int s = 0; s < 6; ++s) {
            int iid = inv->main_slots[s] > 0 ? inv->main_slots[s] : me->inv_items[s];
            out[g++] = d2_ent_obs_clamp((float)iid / 320.0f, 0.0f, 1.5f);
        }
        for (int s = 0; s < 6; ++s) {
            float cd = inv->main_cd[s] > me->inv_cd[s] ? inv->main_cd[s] : me->inv_cd[s];
            out[g++] = d2_ent_obs_clamp(cd / 120.0f, 0.0f, 2.0f);
        }
        /* 3 backpack slots + 3 unlock CDs (g = 44..49) */
        for (int s = 0; s < 3; ++s) {
            out[g++] = d2_ent_obs_clamp((float)inv->backpack[s] / 320.0f, 0.0f, 1.5f);
        }
        for (int s = 0; s < 3; ++s) {
            out[g++] = d2_ent_obs_clamp(inv->backpack_cd[s] / 120.0f, 0.0f, 2.0f);
        }
        /* Ability levels Q/W/E/R + CDs Q/W/E/R/D/F + self coords/kills/deaths/cs (g = 50..63) */
        for (int k = 0; k < 4; ++k) {
            out[g++] = d2_ent_obs_clamp((float)env->ext.ability_lvl[self_slot][k] / 4.0f, 0.0f, 1.5f);
        }
        out[g++] = d2_ent_obs_clamp(me->cd_q / 30.0f, 0.0f, 4.0f);
        out[g++] = d2_ent_obs_clamp(me->cd_w / 30.0f, 0.0f, 4.0f);
        out[g++] = d2_ent_obs_clamp(me->cd_e / 30.0f, 0.0f, 4.0f);
        out[g++] = d2_ent_obs_clamp(me->cd_r / 120.0f, 0.0f, 3.0f);
        out[g++] = d2_ent_obs_clamp(st->cd_d[self_slot] / 60.0f, 0.0f, 3.0f);
        out[g++] = d2_ent_obs_clamp(st->cd_f[self_slot] / 60.0f, 0.0f, 3.0f);
        out[g++] = d2_ent_obs_clamp(me->x / 8192.0f, -1.0f, 1.0f);
        out[g++] = d2_ent_obs_clamp(me->y / 8192.0f, -1.0f, 1.0f);
        out[g++] = d2_ent_obs_clamp((float)me->cs / 200.0f, 0.0f, 5.0f);
        out[g++] = d2_ent_obs_clamp((float)me->level / 30.0f, 0.0f, 1.0f);

        /* ---- Packed FoW-Masked Entities (up to 128 x 48 floats) ---- */
        float *ent_base = out + D2_GLOBAL_FEAT;
        int n_ent = 0;

        /* 1) Heroes: self first, then allies, then VISIBLE enemies only. */
        for (int pass = 0; pass < 3 && n_ent < D2_ENTITY_MAX; ++pass) {
            for (int hi = 0; hi < D2_MAX_HEROES && n_ent < D2_ENTITY_MAX; ++hi) {
                const D2Hero *h = &env->heroes[hi];
                if (h->max_hp <= 0.0f) continue;
                int is_self = (hi == self_slot);
                int is_ally = ((int)h->team == my_team);
                if (pass == 0 && !is_self) continue;
                if (pass == 1 && (is_self || !is_ally)) continue;
                if (pass == 2 && (is_ally || !hv[my_team][hi])) continue;
                if (!h->alive && !is_ally) continue; /* never leak hidden dead enemy position */

                float *row = ent_base + n_ent * D2_ENTITY_FEAT;
                D2ModAggStats agg = d2_mod_aggregate(&env->ext.mods[hi]);
                row[D2_EF_VALID] = 1.0f;
                row[D2_EF_TYPE] = (float)D2_ENTITY_HERO;
                row[D2_EF_IS_RANGED] = (h->proj_speed > 0.0f) ? 1.0f : 0.0f;
                row[D2_EF_IS_SELF] = is_self ? 1.0f : 0.0f;
                row[D2_EF_IS_ALLY] = is_ally ? 1.0f : 0.0f;
                row[D2_EF_IS_ENEMY] = is_ally ? 0.0f : 1.0f;
                d2_ent_obs_fill_rel(row, me, h->x, h->y, h->z, h->yaw);
                row[D2_EF_HP_FRAC] = (h->max_hp > 0.0f) ? d2_ent_obs_clamp(h->hp / h->max_hp, 0.0f, 1.0f) : 0.0f;
                row[D2_EF_MAX_HP] = d2_ent_obs_clamp(h->max_hp / 4000.0f, 0.0f, 3.0f);
                row[D2_EF_MP_FRAC] = (h->max_mp > 0.0f) ? d2_ent_obs_clamp(h->mp / h->max_mp, 0.0f, 1.0f) : 0.0f;
                row[D2_EF_MAX_MP] = d2_ent_obs_clamp(h->max_mp / 2000.0f, 0.0f, 3.0f);
                row[D2_EF_ARMOR] = d2_ent_obs_clamp(h->armor / 30.0f, -1.0f, 3.0f);
                row[D2_EF_MR] = d2_ent_obs_clamp(h->magic_resist, 0.0f, 1.0f);
                row[D2_EF_MS] = d2_ent_obs_clamp(h->move_speed / 550.0f, 0.0f, 2.0f);
                row[D2_EF_DMG] = d2_ent_obs_clamp(h->base_dmg / 300.0f, 0.0f, 3.0f);
                row[D2_EF_ATTACK_RANGE] = d2_ent_obs_clamp(h->attack_range / 1000.0f, 0.0f, 2.0f);
                row[D2_EF_ATTACK_CD] = d2_ent_obs_clamp(h->attack_cd / 2.0f, 0.0f, 2.0f);
                row[D2_EF_LEVEL] = d2_ent_obs_clamp((float)h->level / 30.0f, 0.0f, 1.0f);
                row[D2_EF_HERO_ID] = d2_ent_obs_clamp((float)h->hero_id / 140.0f, 0.0f, 1.2f);
                if (is_ally) {
                    row[D2_EF_CD_Q] = d2_ent_obs_clamp(h->cd_q / 30.0f, 0.0f, 4.0f);
                    row[D2_EF_CD_W] = d2_ent_obs_clamp(h->cd_w / 30.0f, 0.0f, 4.0f);
                    row[D2_EF_CD_E] = d2_ent_obs_clamp(h->cd_e / 30.0f, 0.0f, 4.0f);
                    row[D2_EF_CD_R] = d2_ent_obs_clamp(h->cd_r / 120.0f, 0.0f, 3.0f);
                }
                row[D2_EF_STUNNED] = (h->stun_timer > 0.0f || (agg.state_mask & D2_STATE_STUNNED)) ? 1.0f : 0.0f;
                row[D2_EF_SILENCED] = (h->silence_timer > 0.0f || (agg.state_mask & D2_STATE_SILENCED)) ? 1.0f : 0.0f;
                row[D2_EF_ROOTED] = (agg.state_mask & D2_STATE_ROOTED) ? 1.0f : 0.0f;
                row[D2_EF_DISARMED] = (agg.state_mask & D2_STATE_DISARMED) ? 1.0f : 0.0f;
                row[D2_EF_HEXED] = (agg.state_mask & D2_STATE_HEXED) ? 1.0f : 0.0f;
                row[D2_EF_BROKEN] = (agg.state_mask & D2_STATE_BROKEN) ? 1.0f : 0.0f;
                row[D2_EF_BKB] = (h->bkb_timer > 0.0f || (agg.state_mask & D2_STATE_BKB)) ? 1.0f : 0.0f;
                int vis_flags = (h->invis ? D2_ENTITY_FLAG_INVIS : 0) | (h->revealed ? D2_ENTITY_FLAG_REVEALED : 0);
                row[D2_EF_INVIS_REVEALED] = (float)vis_flags;
                for (int s = 0; s < 6; ++s) {
                    int iid = env->real.inv742[hi].main_slots[s] > 0
                            ? env->real.inv742[hi].main_slots[s] : h->inv_items[s];
                    row[D2_EF_ITEM_0 + s] = d2_ent_obs_clamp((float)iid / 256.0f, 0.0f, 2.0f);
                }
                row[D2_EF_AEGIS] = h->has_aegis ? 1.0f : 0.0f;
                row[D2_EF_HAS_SCEPTER] = st->has_scepter[hi] ? 1.0f : 0.0f;
                row[D2_EF_HAS_SHARD] = st->has_shard[hi] ? 1.0f : 0.0f;
                row[D2_EF_LIFETIME_OR_TIMER] = h->alive ? 0.0f : d2_ent_obs_clamp(h->respawn_timer / 120.0f, 0.0f, 2.0f);
                ++n_ent;
            }
        }

        /* 2) Alive Towers (allied + visible enemy). */
        for (int ti = 0; ti < env->num_towers && n_ent < D2_ENTITY_MAX; ++ti) {
            const D2Tower *t = &env->towers[ti];
            if (!t->alive) continue;
            if ((int)t->team != my_team && !tv[my_team][ti]) continue;
            float *row = ent_base + n_ent * D2_ENTITY_FEAT;
            row[D2_EF_VALID] = 1.0f;
            row[D2_EF_TYPE] = (float)D2_ENTITY_TOWER;
            row[D2_EF_IS_RANGED] = 1.0f;
            row[D2_EF_SUBTYPE] = (float)t->tier;
            row[D2_EF_IS_ALLY] = ((int)t->team == my_team) ? 1.0f : 0.0f;
            row[D2_EF_IS_ENEMY] = ((int)t->team != my_team) ? 1.0f : 0.0f;
            d2_ent_obs_fill_rel(row, me, t->x, t->y, t->z, 0.0f);
            row[D2_EF_HP_FRAC] = (t->max_hp > 0.0f) ? d2_ent_obs_clamp(t->hp / t->max_hp, 0.0f, 1.0f) : 0.0f;
            row[D2_EF_MAX_HP] = d2_ent_obs_clamp(t->max_hp / 4000.0f, 0.0f, 2.0f);
            row[D2_EF_ARMOR] = d2_ent_obs_clamp(t->armor / 30.0f, 0.0f, 2.0f);
            row[D2_EF_DMG] = d2_ent_obs_clamp(t->dmg / 300.0f, 0.0f, 2.0f);
            row[D2_EF_ATTACK_RANGE] = d2_ent_obs_clamp(t->attack_range / 1000.0f, 0.0f, 2.0f);
            ++n_ent;
        }

        /* 3) Alive Barracks (allied + visible enemy). */
        if (env->mode == D2_MODE_5V5) {
            for (int bi = 0; bi < D2_MAX_BARRACKS && n_ent < D2_ENTITY_MAX; ++bi) {
                const D2Barracks *b = &env->barracks[bi];
                if (!b->alive) continue;
                if ((int)b->team != my_team && !d2_sim_team_sees_point(env, map, my_team, b->x, b->y, b->z, day)) continue;
                float *row = ent_base + n_ent * D2_ENTITY_FEAT;
                row[D2_EF_VALID] = 1.0f;
                row[D2_EF_TYPE] = (float)D2_ENTITY_BARRACKS;
                row[D2_EF_IS_RANGED] = (float)b->is_ranged;
                row[D2_EF_SUBTYPE] = (float)b->lane;
                row[D2_EF_IS_ALLY] = ((int)b->team == my_team) ? 1.0f : 0.0f;
                row[D2_EF_IS_ENEMY] = ((int)b->team != my_team) ? 1.0f : 0.0f;
                d2_ent_obs_fill_rel(row, me, b->x, b->y, b->z, 0.0f);
                row[D2_EF_HP_FRAC] = (b->max_hp > 0.0f) ? d2_ent_obs_clamp(b->hp / b->max_hp, 0.0f, 1.0f) : 0.0f;
                row[D2_EF_MAX_HP] = d2_ent_obs_clamp(b->max_hp / 4000.0f, 0.0f, 2.0f);
                ++n_ent;
            }
        }

        /* 4) Summons / Illusions / Clones (allied + visible enemy). */
        for (int si = 0; si < D2_MAX_SUMMONS && n_ent < D2_ENTITY_MAX; ++si) {
            const D2Summon *s = &st->summons[si];
            if (!s->alive) continue;
            if ((int)s->team != my_team && !d2_sim_team_sees_point(env, map, my_team, s->x, s->y, s->z, day)) continue;
            float *row = ent_base + n_ent * D2_ENTITY_FEAT;
            row[D2_EF_VALID] = 1.0f;
            row[D2_EF_TYPE] = (float)D2_ENTITY_SUMMON_ILLUSION;
            row[D2_EF_IS_RANGED] = (s->proj_speed > 0.0f) ? 1.0f : 0.0f;
            row[D2_EF_ILLUSION_CLONE] = (float)((s->is_illusion ? D2_ENTITY_FLAG_ILLUSION : 0) |
                                                (s->is_clone ? D2_ENTITY_FLAG_CLONE : 0));
            row[D2_EF_SUBTYPE] = (float)s->kind;
            row[D2_EF_IS_ALLY] = ((int)s->team == my_team) ? 1.0f : 0.0f;
            row[D2_EF_IS_ENEMY] = ((int)s->team != my_team) ? 1.0f : 0.0f;
            d2_ent_obs_fill_rel(row, me, s->x, s->y, s->z, s->yaw);
            row[D2_EF_HP_FRAC] = (s->max_hp > 0.0f) ? d2_ent_obs_clamp(s->hp / s->max_hp, 0.0f, 1.0f) : 0.0f;
            row[D2_EF_MAX_HP] = d2_ent_obs_clamp(s->max_hp / 4000.0f, 0.0f, 2.0f);
            row[D2_EF_DMG] = d2_ent_obs_clamp(s->dmg / 300.0f, 0.0f, 2.0f);
            row[D2_EF_MS] = d2_ent_obs_clamp(s->move_speed / 550.0f, 0.0f, 2.0f);
            row[D2_EF_LIFETIME_OR_TIMER] = d2_ent_obs_clamp(s->lifetime / 300.0f, 0.0f, 2.0f);
            ++n_ent;
        }

        /* 5) Couriers (allied + visible enemy). */
        if (env->mode == D2_MODE_5V5) {
            for (int ci = 0; ci < D2_MAX_HEROES && n_ent < D2_ENTITY_MAX; ++ci) {
                const D2Courier *c = &env->couriers[ci];
                if (!c->alive) continue;
                if ((int)c->team != my_team && !d2_sim_team_sees_point(env, map, my_team, c->x, c->y, c->z, day)) continue;
                float *row = ent_base + n_ent * D2_ENTITY_FEAT;
                row[D2_EF_VALID] = 1.0f;
                row[D2_EF_TYPE] = (float)D2_ENTITY_COURIER;
                row[D2_EF_SUBTYPE] = (float)c->flying;
                row[D2_EF_IS_ALLY] = ((int)c->team == my_team) ? 1.0f : 0.0f;
                row[D2_EF_IS_ENEMY] = ((int)c->team != my_team) ? 1.0f : 0.0f;
                d2_ent_obs_fill_rel(row, me, c->x, c->y, c->z, 0.0f);
                row[D2_EF_HP_FRAC] = (c->max_hp > 0.0f) ? d2_ent_obs_clamp(c->hp / c->max_hp, 0.0f, 1.0f) : 0.0f;
                row[D2_EF_MS] = d2_ent_obs_clamp(c->move_speed / 550.0f, 0.0f, 2.0f);
                ++n_ent;
            }
        }

        /* 6) Roshan & Tormentor (FoW-gated!). */
        if (env->mode == D2_MODE_5V5) {
            if (env->roshan.alive && n_ent < D2_ENTITY_MAX) {
                float rz = map ? d2_sim_map_z(map, env->roshan.x, env->roshan.y) : 0.0f;
                if (d2_sim_team_sees_point(env, map, my_team, env->roshan.x, env->roshan.y, rz, day)) {
                    float *row = ent_base + n_ent * D2_ENTITY_FEAT;
                    row[D2_EF_VALID] = 1.0f;
                    row[D2_EF_TYPE] = (float)D2_ENTITY_ROSHAN;
                    d2_ent_obs_fill_rel(row, me, env->roshan.x, env->roshan.y, rz, 0.0f);
                    row[D2_EF_HP_FRAC] = (env->roshan.max_hp > 0.0f) ? d2_ent_obs_clamp(env->roshan.hp / env->roshan.max_hp, 0.0f, 1.0f) : 0.0f;
                    row[D2_EF_MAX_HP] = d2_ent_obs_clamp(env->roshan.max_hp / 4000.0f, 0.0f, 4.0f);
                    ++n_ent;
                }
            }
            const D2ObjTormentor *tor = &env->real.objectives.tormentor;
            if (tor->alive && n_ent < D2_ENTITY_MAX) {
                float tz = map ? d2_sim_map_z(map, tor->pos.x, tor->pos.y) : 0.0f;
                if (d2_sim_team_sees_point(env, map, my_team, tor->pos.x, tor->pos.y, tz, day)) {
                    float *row = ent_base + n_ent * D2_ENTITY_FEAT;
                    row[D2_EF_VALID] = 1.0f;
                    row[D2_EF_TYPE] = (float)D2_ENTITY_TORMENTOR;
                    d2_ent_obs_fill_rel(row, me, tor->pos.x, tor->pos.y, tz, 0.0f);
                    row[D2_EF_HP_FRAC] = (tor->max_barrier > 0.0f) ? d2_ent_obs_clamp(tor->barrier / tor->max_barrier, 0.0f, 1.0f) : 0.0f;
                    row[D2_EF_MAX_HP] = d2_ent_obs_clamp(tor->max_barrier / 4000.0f, 0.0f, 2.0f);
                    ++n_ent;
                }
            }
        }

        /* 7) Visible Runes, Wards, Watchers, Lotus Pools, Twin Gates. */
        const D2ObjectivesState *obj = &env->real.objectives;
        for (int ri = 0; ri < D2_OBJ_RUNE_COUNT && n_ent < D2_ENTITY_MAX; ++ri) {
            const D2RuneExt *r = &obj->runes[ri];
            if (r->type == D2_RUNE_NONE) continue;
            float rz = map ? d2_sim_map_z(map, r->pos.x, r->pos.y) : 0.0f;
            if (!d2_sim_team_sees_point(env, map, my_team, r->pos.x, r->pos.y, rz, day)) continue;
            float *row = ent_base + n_ent * D2_ENTITY_FEAT;
            row[D2_EF_VALID] = 1.0f;
            row[D2_EF_TYPE] = (float)D2_ENTITY_RUNE;
            row[D2_EF_SUBTYPE] = (float)r->type;
            d2_ent_obs_fill_rel(row, me, r->pos.x, r->pos.y, rz, 0.0f);
            ++n_ent;
        }
        for (int wi = 0; wi < D2_MAX_WARDS && n_ent < D2_ENTITY_MAX; ++wi) {
            const D2Ward *w = &env->wards[wi];
            if (!w->active) continue;
            if ((int)w->team != my_team) continue; /* enemy wards hidden unless truesight */
            float wz = map ? d2_sim_map_z(map, w->x, w->y) : 0.0f;
            float *row = ent_base + n_ent * D2_ENTITY_FEAT;
            row[D2_EF_VALID] = 1.0f;
            row[D2_EF_TYPE] = (float)D2_ENTITY_WARD;
            row[D2_EF_SUBTYPE] = (float)w->ward_type;
            row[D2_EF_IS_ALLY] = 1.0f;
            d2_ent_obs_fill_rel(row, me, w->x, w->y, wz, 0.0f);
            row[D2_EF_LIFETIME_OR_TIMER] = d2_ent_obs_clamp(w->timer / 300.0f, 0.0f, 2.0f);
            ++n_ent;
        }
        if (env->mode == D2_MODE_5V5) {
            for (int wi = 0; wi < D2_OBJ_WATCHER_COUNT && n_ent < D2_ENTITY_MAX; ++wi) {
                const D2ObjWatcher *w = &obj->watchers[wi];
                if (w->owner_team != my_team) {
                    float wz = map ? d2_sim_map_z(map, w->x, w->y) : 0.0f;
                    if (!d2_sim_team_sees_point(env, map, my_team, w->x, w->y, wz, day)) continue;
                }
                float *row = ent_base + n_ent * D2_ENTITY_FEAT;
                row[D2_EF_VALID] = 1.0f;
                row[D2_EF_TYPE] = (float)D2_ENTITY_WATCHER;
                row[D2_EF_IS_ALLY] = (w->owner_team == my_team) ? 1.0f : 0.0f;
                row[D2_EF_IS_ENEMY] = (w->owner_team == 1 - my_team) ? 1.0f : 0.0f;
                d2_ent_obs_fill_rel(row, me, w->x, w->y, 0.0f, 0.0f);
                row[D2_EF_LIFETIME_OR_TIMER] = d2_ent_obs_clamp(w->active_timer / 420.0f, 0.0f, 1.5f);
                ++n_ent;
            }
            for (int si = 0; si < D2_OBJ_SITE_COUNT && n_ent < D2_ENTITY_MAX; ++si) {
                const D2ObjLotusPool *lp = &obj->lotus_pools[si];
                float *row = ent_base + n_ent * D2_ENTITY_FEAT;
                row[D2_EF_VALID] = 1.0f;
                row[D2_EF_TYPE] = (float)D2_ENTITY_LOTUS_POOL;
                row[D2_EF_SUBTYPE] = (float)lp->lotus_count;
                d2_ent_obs_fill_rel(row, me, lp->pos.x, lp->pos.y, 0.0f, 0.0f);
                ++n_ent;
            }
            for (int si = 0; si < D2_OBJ_SITE_COUNT && n_ent < D2_ENTITY_MAX; ++si) {
                float *row = ent_base + n_ent * D2_ENTITY_FEAT;
                row[D2_EF_VALID] = 1.0f;
                row[D2_EF_TYPE] = (float)D2_ENTITY_TWIN_GATE;
                row[D2_EF_SUBTYPE] = (float)si;
                d2_ent_obs_fill_rel(row, me, obj->twin_gates[si].x, obj->twin_gates[si].y, 0.0f, 0.0f);
                ++n_ent;
            }
        }

        /* 8) Visible Active Spell Zones / Homing Spell Projs (up to 8 slots). */
        int spell_added = 0;
        for (int ti = 0; ti < D2_MAX_THINKERS && n_ent < D2_ENTITY_MAX && spell_added < 4; ++ti) {
            const D2Thinker *tk = &env->ext.thinkers[ti];
            if (!tk->active) continue;
            if ((int)tk->team != my_team && !d2_sim_team_sees_point(env, map, my_team, tk->x, tk->y, 0.0f, day)) continue;
            float *row = ent_base + n_ent * D2_ENTITY_FEAT;
            row[D2_EF_VALID] = 1.0f;
            row[D2_EF_TYPE] = (float)D2_ENTITY_SPELL_ZONE_OR_PROJ;
            row[D2_EF_IS_ALLY] = ((int)tk->team == my_team) ? 1.0f : 0.0f;
            row[D2_EF_IS_ENEMY] = ((int)tk->team != my_team) ? 1.0f : 0.0f;
            d2_ent_obs_fill_rel(row, me, tk->x, tk->y, 0.0f, 0.0f);
            row[D2_EF_ATTACK_RANGE] = d2_ent_obs_clamp(tk->radius / 1000.0f, 0.0f, 2.0f);
            row[D2_EF_DMG] = d2_ent_obs_clamp(tk->dmg / 300.0f, 0.0f, 3.0f);
            ++n_ent; ++spell_added;
        }
        for (int pi = 0; pi < D2_MAX_SPELL_PROJS && n_ent < D2_ENTITY_MAX && spell_added < 8; ++pi) {
            const D2SpellProj *sp = &env->real.combat.spell_projs[pi];
            if (!sp->active) continue;
            if ((int)sp->team != my_team && !d2_sim_team_sees_point(env, map, my_team, sp->x, sp->y, 0.0f, day)) continue;
            float *row = ent_base + n_ent * D2_ENTITY_FEAT;
            row[D2_EF_VALID] = 1.0f;
            row[D2_EF_TYPE] = (float)D2_ENTITY_SPELL_ZONE_OR_PROJ;
            row[D2_EF_SUBTYPE] = 1.0f;
            row[D2_EF_IS_ALLY] = ((int)sp->team == my_team) ? 1.0f : 0.0f;
            row[D2_EF_IS_ENEMY] = ((int)sp->team != my_team) ? 1.0f : 0.0f;
            d2_ent_obs_fill_rel(row, me, sp->x, sp->y, 0.0f, 0.0f);
            row[D2_EF_DMG] = d2_ent_obs_clamp(sp->dmg / 300.0f, 0.0f, 3.0f);
            ++n_ent; ++spell_added;
        }

        /* 9) Fill remaining entity slots with closest visible Lane & Neutral Creeps. */
        uint8_t picked[D2_MAX_CREEPS];
        for (int ci = 0; ci < D2_MAX_CREEPS; ++ci) picked[ci] = 0u;
        while (n_ent < D2_ENTITY_MAX) {
            int best_ci = -1;
            float best_d2 = 1e30f;
            for (int ci = 0; ci < D2_MAX_CREEPS; ++ci) {
                if (picked[ci] || !cv[my_team][ci]) continue;
                const D2Creep *c = &env->creeps[ci];
                if (!c->alive) continue;
                float dx = c->x - me->x, dy = c->y - me->y;
                float d2 = dx * dx + dy * dy;
                if (d2 < best_d2) { best_d2 = d2; best_ci = ci; }
            }
            if (best_ci < 0) break;
            picked[best_ci] = 1u;
            const D2Creep *c = &env->creeps[best_ci];
            float *row = ent_base + n_ent * D2_ENTITY_FEAT;
            row[D2_EF_VALID] = 1.0f;
            row[D2_EF_TYPE] = c->is_neutral ? (float)D2_ENTITY_NEUTRAL_CREEP : (float)D2_ENTITY_LANE_CREEP;
            row[D2_EF_IS_RANGED] = (float)c->is_ranged;
            row[D2_EF_SUBTYPE] = (float)c->lane;
            row[D2_EF_IS_ALLY] = (!c->is_neutral && (int)c->team == my_team) ? 1.0f : 0.0f;
            row[D2_EF_IS_ENEMY] = (c->is_neutral || (int)c->team != my_team) ? 1.0f : 0.0f;
            d2_ent_obs_fill_rel(row, me, c->x, c->y, c->z, 0.0f);
            row[D2_EF_HP_FRAC] = (c->max_hp > 0.0f) ? d2_ent_obs_clamp(c->hp / c->max_hp, 0.0f, 1.0f) : 0.0f;
            row[D2_EF_MAX_HP] = d2_ent_obs_clamp(c->max_hp / 4000.0f, 0.0f, 1.5f);
            row[D2_EF_ARMOR] = d2_ent_obs_clamp(c->armor / 30.0f, 0.0f, 1.0f);
            row[D2_EF_DMG] = d2_ent_obs_clamp(c->dmg / 300.0f, 0.0f, 1.5f);
            row[D2_EF_ATTACK_RANGE] = d2_ent_obs_clamp(c->attack_range / 1000.0f, 0.0f, 1.5f);
            ++n_ent;
        }
    }
}

#endif /* D2_SYS_ENTITY_OBS_CUH */
