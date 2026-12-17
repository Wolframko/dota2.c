#ifndef DOTA2_HERO_DROW_RANGER_CUH
#define DOTA2_HERO_DROW_RANGER_CUH

#include "hero_common.cuh"

/*
 * Drow Ranger (npc_dota_hero_drow_ranger, hero_id = 6) — Patch 7.42 numeric kit:
 *   Q Frost Arrows: 12/18/24/30 bonus physical damage, -15/-25/-35/-45% MS slow,
 *                   9/10/11/12 mana, 625 range.
 *   W Gust: 900u long, 250u wide cone wave, 3/4/5/6s silence, 450u knockback,
 *           12s CD, 55 mana, 0.25s cast point, 900 range.
 *   E Multishot: 3 waves x 4 arrows over 50 degrees, 80/100/120/140% attack damage
 *                physical per wave, 475u base range, 15s CD, 115 mana.
 *   R Marksmanship: passive +40/60/80 AGI; 30/35/40% PRD armor-pierce bonus
 *                   damage proc of 60/75/90.
 */

#define D2_MOD_DR_FROST_ARROWS 1301u
#define D2_MOD_DR_GUST         1302u
#define D2_MOD_DR_MULTISHOT    1303u
#define D2_MOD_DR_MARKSMANSHIP 1304u

#define D2_DR_MULTISHOT_WAVES  3

DOTA_HD int d2_hero_drow_ranger_pick_enemy(D2EnvState *env, int caster,
                                            int target_idx, float tx, float ty,
                                            float max_range) {
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != env->heroes[caster].team) {
            return target_idx;
        }
    }
    const D2Hero *h = &env->heroes[caster];
    int best = -1;
    float best_d2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = (use_point ? tx : h->x) - e->x;
        float dy = (use_point ? ty : h->y) - e->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD void d2_hero_drow_ranger_aim(D2EnvState *env, int caster, int target_idx,
                                      float tx, float ty, float *out_dx, float *out_dy) {
    const D2Hero *h = &env->heroes[caster];
    float dx = tx - h->x, dy = ty - h->y;
    float len = sqrtf(dx * dx + dy * dy);
    if (len < 1.0f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster &&
            env->heroes[target_idx].alive && env->heroes[target_idx].team != h->team) {
            dx = env->heroes[target_idx].x - h->x;
            dy = env->heroes[target_idx].y - h->y;
            len = sqrtf(dx * dx + dy * dy);
        }
    }
    if (len < 1e-4f) {
        *out_dx = cosf(h->yaw);
        *out_dy = sinf(h->yaw);
        return;
    }
    *out_dx = dx / len;
    *out_dy = dy / len;
}

DOTA_HD float d2_hero_drow_ranger_marksmanship_bonus_agi(int rank) {
    static const float agi[3] = { 40.0f, 60.0f, 80.0f };
    if (rank < 1) rank = 1;
    if (rank > 3) rank = 3;
    return agi[rank - 1];
}

/* Roll Marksmanship armor-pierce proc via Valve PRD. Returns 1 on proc. */
DOTA_HD int d2_hero_drow_ranger_marksmanship_proc(D2EnvState *env, D2HeroExtState *ext,
                                                   int caster, int slot,
                                                   float *out_bonus_damage) {
    (void)slot;
    static const float chance[3] = { 0.30f, 0.35f, 0.40f };
    static const float bonus_dmg[3] = { 60.0f, 75.0f, 90.0f };
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 3);
    if (rank < 1) rank = 1;
    if (rank > 3) rank = 3;
    int proc = d2_prd_roll(chance[rank - 1], &ext->prd_streak[caster][3], &env->rng_state);
    if (out_bonus_damage) *out_bonus_damage = proc ? bonus_dmg[rank - 1] : 0.0f;
    return proc;
}

DOTA_HD int d2_hero_drow_ranger_cast(D2EnvState *env, D2HeroExtState *ext,
                                      const D2MapData *map, int caster,
                                      int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Frost Arrows: bonus physical hit + movement slow */
        static const float bonus_dmg[4] = { 12.0f, 18.0f, 24.0f, 30.0f };
        static const float slow_pct[4] = { -0.15f, -0.25f, -0.35f, -0.45f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        int t = d2_hero_drow_ranger_pick_enemy(env, caster, target_idx, tx, ty, 625.0f);
        if (t < 0) return 0;
        d2_hc_deal_hero_damage(env, ext, caster, t, bonus_dmg[r], D2_DMG_PHYSICAL, 0);
        D2Hero *te = &env->heroes[t];
        if (te->alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_DR_FROST_ARROWS;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 1.5f;
            m.delta_ms_pct = slow_pct[r];
            d2_hc_apply_mod(env, ext, t, &m);
        }
        return 1;
    }

    if (slot == 1) {
        /* Gust: cone silence + 450u knockback */
        static const float silence_dur[4] = { 3.0f, 4.0f, 5.0f, 6.0f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        float dirx, diry;
        d2_hero_drow_ranger_aim(env, caster, target_idx, tx, ty, &dirx, &diry);
        const float wave_len = 900.0f;
        const float half_width = 125.0f;
        const float knock_dist = 450.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - h->x, ey = e->y - h->y;
            float along = ex * dirx + ey * diry;
            float perp = fabsf(ex * (-diry) + ey * dirx);
            if (along < 0.0f || along > wave_len || perp > half_width) continue;

            D2Modifier m{};
            m.mod_id = D2_MOD_DR_GUST;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = silence_dur[r];
            m.state_mask = D2_STATE_SILENCED;
            d2_hc_apply_mod(env, ext, i, &m);

            float kx = e->x + dirx * knock_dist;
            float ky = e->y + diry * knock_dist;
            if (map) d2_nav_find_nearest_walkable(map, kx, ky, &kx, &ky);
            e->x = kx;
            e->y = ky;
        }
        return 1;
    }

    if (slot == 2) {
        /* Multishot: 3 cone waves, each 80/100/120/140% attack damage physical */
        static const float dmg_pct[4] = { 0.80f, 1.00f, 1.20f, 1.40f };
        if (rank > 4) rank = 4;
        int r = rank - 1;
        D2ModAggStats agg = ext ? d2_mod_aggregate(&ext->mods[caster]) : D2ModAggStats{};
        float attack_dmg = h->base_dmg + agg.dmg;
        if (attack_dmg < 0.0f) attack_dmg = 0.0f;
        float dirx, diry;
        d2_hero_drow_ranger_aim(env, caster, target_idx, tx, ty, &dirx, &diry);
        const float range = 850.0f;
        const float cos_half_angle = cosf(25.0f * D2_PI_F / 180.0f);
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - h->x, ey = e->y - h->y;
            float dist = sqrtf(ex * ex + ey * ey);
            if (dist > range) continue;
            if (dist > 1e-4f) {
                float dot = (ex * dirx + ey * diry) / dist;
                if (dot < cos_half_angle) continue;
            }
            for (int w = 0; w < D2_DR_MULTISHOT_WAVES; ++w) {
                if (!e->alive) break;
                d2_hc_deal_hero_damage(env, ext, caster, i,
                                       attack_dmg * dmg_pct[r], D2_DMG_PHYSICAL, 0);
            }
        }
        /* Self disarm + 35% movement slow for 1.75s during the volley. */
        D2Modifier self_m{};
        self_m.mod_id = D2_MOD_DR_MULTISHOT;
        self_m.caster_slot = (int8_t)caster;
        self_m.flags = 0;
        self_m.duration = 1.75f;
        self_m.delta_ms_pct = -0.35f;
        self_m.state_mask = D2_STATE_DISARMED;
        d2_hc_apply_mod(env, ext, caster, &self_m);
        return 1;
    }

    if (slot == 3) {
        /* Marksmanship passive: +AGI stats via modifier and PRD proc helper */
        if (rank > 3) rank = 3;
        float agi = d2_hero_drow_ranger_marksmanship_bonus_agi(rank);
        D2Modifier m{};
        m.mod_id = D2_MOD_DR_MARKSMANSHIP;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = -1.0f;
        m.delta_dmg = agi;
        m.delta_armor = agi / 6.0f;
        m.delta_as = agi;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_DROW_RANGER_CUH */
