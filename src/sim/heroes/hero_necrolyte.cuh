#ifndef DOTA2_HERO_NECROLYTE_CUH
#define DOTA2_HERO_NECROLYTE_CUH

#include "hero_common.cuh"

/*
 * Necrophos (npc_dota_hero_necrolyte, hero_id = 36) - Patch 7.42 clean-room kit:
 *   Q Death Pulse:       500u AoE, 100/160/220/280 magic to enemies,
 *                        heals allies (incl. self) 70/90/110/130,
 *                        8/7/6/5s CD, 115/130/145/160 mana.
 *   W Ghost Shroud:      3/3.5/4/4.5s ethereal + disarm, +45/55/65/75%
 *                        healing received, +20% magic vulnerability, slows
 *                        enemies in 700u by 16/19/22/25%, 28/24/20/16s CD.
 *   E Heartstopper Aura: 700u aura, 0.8/1.3/1.8/2.3% of enemy max HP per
 *                        second as magic, dealt every 0.2s (0.5s linger).
 *   R Reaper's Scythe:   600u BKB-piercing 1.5s stun then 70/80/90% of
 *                        missing HP as magic after 1.5s, 100s CD,
 *                        250/375/500 mana.
 */

#define D2_MOD_NECRO_GHOST_SHROUD       3601u
#define D2_MOD_NECRO_GHOST_SLOW         3602u
#define D2_MOD_NECRO_HEARTSTOPPER       3603u
#define D2_MOD_NECRO_HEART_EFFECT       3604u
#define D2_MOD_NECRO_REAPERS_STUN       3605u
#define D2_FX_NECRO_REAPERS_SCYTHE      3611u

DOTA_HD int d2_hero_necrolyte_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_necrolyte_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_necrolyte_death_pulse_damage(int rank) {
    static const float dmg[4] = { 100.0f, 160.0f, 220.0f, 280.0f };
    return dmg[d2_hero_necrolyte_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_necrolyte_death_pulse_heal(int rank) {
    static const float heal[4] = { 70.0f, 90.0f, 110.0f, 130.0f };
    return heal[d2_hero_necrolyte_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_necrolyte_ghost_shroud_duration(int rank) {
    static const float dur[4] = { 3.0f, 3.5f, 4.0f, 4.5f };
    return dur[d2_hero_necrolyte_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_necrolyte_ghost_shroud_heal_amp(int rank) {
    static const float amp[4] = { 0.45f, 0.55f, 0.65f, 0.75f };
    return amp[d2_hero_necrolyte_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_necrolyte_ghost_shroud_slow_pct(int rank) {
    static const float slow[4] = { 16.0f, 19.0f, 22.0f, 25.0f };
    return slow[d2_hero_necrolyte_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_necrolyte_ghost_shroud_heal(D2EnvState *env,
                                                  D2HeroExtState *ext,
                                                  int caster, float amount,
                                                  int rank) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES || amount <= 0.0f) return 0.0f;
    int active = 0;
    if (ext) {
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            const D2Modifier *m = &ext->mods[caster].mods[i];
            if (m->active && m->mod_id == D2_MOD_NECRO_GHOST_SHROUD) {
                active = 1;
                break;
            }
        }
    }
    float amp = active ? d2_hero_necrolyte_ghost_shroud_heal_amp(rank) : 0.0f;
    return d2_hc_heal(env, caster, amount * (1.0f + amp));
}

DOTA_HD float d2_hero_necrolyte_heartstopper_pct(int rank) {
    static const float pct[4] = { 0.8f, 1.3f, 1.8f, 2.3f };
    return pct[d2_hero_necrolyte_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_necrolyte_heartstopper_tick_damage(int rank, float max_hp) {
    return max_hp * d2_hero_necrolyte_heartstopper_pct(rank) * 0.01f * 0.2f;
}

/* Periodic Heartstopper Aura tick: always on while the hero is alive (rank 4). */
DOTA_HD float d2_hero_necrolyte_heartstopper_aura_tick(D2EnvState *env,
                                                       D2HeroExtState *ext,
                                                       int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) rank = 1;
    float total = 0.0f;
    const float rad2 = 700.0f * 700.0f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;
        float raw = d2_hero_necrolyte_heartstopper_tick_damage(rank, e->max_hp);
        total += d2_hc_deal_hero_damage(env, ext, caster, i, raw,
                                        D2_DMG_MAGICAL, 1);
        if (e->alive) {
            D2Modifier mark{};
            mark.mod_id = D2_MOD_NECRO_HEART_EFFECT;
            mark.caster_slot = (int8_t)caster;
            mark.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
            mark.duration = 0.5f;
            d2_hc_apply_mod(env, ext, i, &mark);
        }
    }
    return total;
}

DOTA_HD float d2_hero_necrolyte_reapers_scythe_damage(int rank, float missing_hp) {
    static const float pct[3] = { 0.7f, 0.8f, 0.9f };
    if (missing_hp <= 0.0f) return 0.0f;
    return missing_hp * pct[d2_hero_necrolyte_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_necrolyte_reapers_scythe_stun(int rank) {
    (void)rank;
    return 1.5f;
}

DOTA_HD int d2_hero_necrolyte_pick_enemy(D2EnvState *env, int caster,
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

DOTA_HD int d2_hero_necrolyte_cast(D2EnvState *env, D2HeroExtState *ext,
                                   const D2MapData *map, int caster,
                                   int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Death Pulse AoE enemy damage + ally heal in 500u */
        float dmg = d2_hero_necrolyte_death_pulse_damage(rank);
        float heal = d2_hero_necrolyte_death_pulse_heal(rank);
        const float rad2 = 500.0f * 500.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > rad2) continue;
            if (e->team == h->team) {
                d2_hc_heal(env, i, heal);
            } else {
                d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_MAGICAL, 0);
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Ghost Shroud ethereal disarm + heal amp + AoE slow */
        float dur = d2_hero_necrolyte_ghost_shroud_duration(rank);
        D2Modifier self{};
        self.mod_id = D2_MOD_NECRO_GHOST_SHROUD;
        self.caster_slot = (int8_t)caster;
        self.flags = 0u;
        self.duration = dur;
        self.state_mask = D2_STATE_DISARMED;
        self.delta_mr = -0.20f;
        d2_hc_apply_mod(env, ext, caster, &self);

        float slow = d2_hero_necrolyte_ghost_shroud_slow_pct(rank) * 0.01f;
        const float aoe2 = 700.0f * 700.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - h->x, dy = e->y - h->y;
            if (dx * dx + dy * dy > aoe2) continue;
            D2Modifier sm{};
            sm.mod_id = D2_MOD_NECRO_GHOST_SLOW;
            sm.caster_slot = (int8_t)caster;
            sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            sm.duration = 0.5f;
            sm.delta_ms_pct = -slow;
            d2_hc_apply_mod(env, ext, i, &sm);
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Heartstopper Aura passive marker (periodic via helper) */
        D2Modifier m{};
        m.mod_id = D2_MOD_NECRO_HEARTSTOPPER;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 3) {
        /* R: Reaper's Scythe BKB-piercing stun + delayed missing-HP magic */
        int target = d2_hero_necrolyte_pick_enemy(env, caster, target_idx, tx, ty, 600.0f);
        if (target < 0) return 0;
        D2Hero *th = &env->heroes[target];
        float missing = th->max_hp - th->hp;
        if (missing < 0.0f) missing = 0.0f;
        float raw = d2_hero_necrolyte_reapers_scythe_damage(rank, missing);
        float stun = d2_hero_necrolyte_reapers_scythe_stun(rank);
        float tx0 = th->x, ty0 = th->y;

        D2Modifier st{};
        st.mod_id = D2_MOD_NECRO_REAPERS_STUN;
        st.caster_slot = (int8_t)caster;
        st.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
        st.duration = stun + 0.05f;
        st.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, target, &st);

        if (ext) {
            D2Thinker t{};
            t.effect_id = D2_FX_NECRO_REAPERS_SCYTHE;
            t.team = h->team;
            t.caster_slot = (int8_t)caster;
            t.dmg_type = D2_DMG_MAGICAL;
            t.pierces_bkb = 1;
            t.x = tx0;
            t.y = ty0;
            t.radius = 1.0f;
            t.delay = stun;
            t.duration = 0.0f;
            t.interval = 0.0f;
            t.dmg = raw;
            d2_thinker_spawn(ext->thinkers, &t);
        }
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_NECROLYTE_CUH */
