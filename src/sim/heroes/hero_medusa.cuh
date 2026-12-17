#ifndef DOTA2_HERO_MEDUSA_CUH
#define DOTA2_HERO_MEDUSA_CUH

#include "hero_common.cuh"

/*
 * Medusa (npc_dota_hero_medusa, hero_id = 94) - Patch 7.42 numeric kit:
 *   Q Split Shot: toggle, 4 extra arrows, 50/60/70/80% attack damage,
 *                 +150 bonus range, 0 mana/CD.
 *   W Mystic Snake: 90/140/190/240 magic, 3/4/5/6 jumps, 450 bounce radius,
 *                   750 cast range, 25% damage scale per jump,
 *                   15% damage dealt stolen as mana, -30% MS 2s,
 *                   80/95/110/125 mana, 15/14/13/12s CD, 0.2s cast point.
 *   E Mana Shield: passive, 98% damage absorbed by mana at 2.1 dmg/mana,
 *                  60% illusion effectiveness.
 *   R Stone Gaze: 1200 radius, 5/5.5/6s, 2s face, -35% MS, petrify stun
 *                 2/2.2/2.4s, +35/45/55% physical damage amp,
 *                 250 mana, 90s CD, 0.4s cast point.
 */

#define D2_MOD_MEDUSA_SPLIT_SHOT        53001u
#define D2_MOD_MEDUSA_SNAKE_SLOW        53002u
#define D2_MOD_MEDUSA_MANA_SHIELD       53003u
#define D2_MOD_MEDUSA_STONE_GAZE        53004u
#define D2_MOD_MEDUSA_GAZE_SLOW         53005u
#define D2_MOD_MEDUSA_GAZE_PETRIFY      53006u

DOTA_HD int d2_hero_medusa_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_medusa_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD int d2_hero_medusa_split_shot_arrow_count(int rank) {
    return 4 + (d2_hero_medusa_clamp4(rank) - 1) * 0;
}

DOTA_HD float d2_hero_medusa_split_shot_damage_pct(int rank) {
    static const float v[4] = { 0.50f, 0.60f, 0.70f, 0.80f };
    return v[d2_hero_medusa_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_medusa_split_shot_bonus_range(void) {
    return 150.0f;
}

DOTA_HD float d2_hero_medusa_split_shot_secondary_damage(int rank, float attack_dmg) {
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    return attack_dmg * d2_hero_medusa_split_shot_damage_pct(rank);
}

DOTA_HD int d2_hero_medusa_split_shot_active(const D2HeroExtState *ext, int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_MEDUSA_SPLIT_SHOT) return 1;
    }
    return 0;
}

DOTA_HD float d2_hero_medusa_mystic_snake_damage(int rank) {
    static const float v[4] = { 90.0f, 140.0f, 190.0f, 240.0f };
    return v[d2_hero_medusa_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_medusa_mystic_snake_jumps(int rank) {
    static const int v[4] = { 3, 4, 5, 6 };
    return v[d2_hero_medusa_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_medusa_mystic_snake_scale(void) {
    return 0.25f;
}

DOTA_HD float d2_hero_medusa_mystic_snake_mana_steal_pct(void) {
    return 0.15f;
}

DOTA_HD float d2_hero_medusa_mystic_snake_radius(void) {
    return 450.0f;
}

DOTA_HD float d2_hero_medusa_mystic_snake_cast_range(void) {
    return 750.0f;
}

DOTA_HD float d2_hero_medusa_mystic_snake_slow_pct(void) {
    return 0.30f;
}

DOTA_HD float d2_hero_medusa_mystic_snake_slow_duration(void) {
    return 2.0f;
}

DOTA_HD float d2_hero_medusa_mystic_snake_jump_damage(int rank, int jump) {
    if (jump < 0) jump = 0;
    float dmg = d2_hero_medusa_mystic_snake_damage(rank);
    float keep = 1.0f - d2_hero_medusa_mystic_snake_scale();
    for (int i = 0; i < jump; ++i) dmg *= keep;
    return dmg;
}

DOTA_HD float d2_hero_medusa_mana_shield_absorption_pct(void) {
    return 0.98f;
}

DOTA_HD float d2_hero_medusa_mana_shield_damage_per_mana(void) {
    return 2.1f;
}

DOTA_HD float d2_hero_medusa_mana_shield_illusion_pct(void) {
    return 0.60f;
}

DOTA_HD int d2_hero_medusa_mana_shield_active(const D2HeroExtState *ext, int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_MEDUSA_MANA_SHIELD) return 1;
    }
    return 0;
}

/* Apply Mana Shield absorption to incoming damage; returns HP damage taken. */
DOTA_HD float d2_hero_medusa_mana_shield_mitigate(D2EnvState *env,
                                                  D2HeroExtState *ext,
                                                  int target,
                                                  float incoming_dmg) {
    if (!env || target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    if (incoming_dmg <= 0.0f) return 0.0f;
    D2Hero *h = &env->heroes[target];
    if (!h->alive) return incoming_dmg;
    if (!d2_hero_medusa_mana_shield_active(ext, target)) return incoming_dmg;
    float want_absorb = incoming_dmg * d2_hero_medusa_mana_shield_absorption_pct();
    float mana_absorbs = h->mp * d2_hero_medusa_mana_shield_damage_per_mana();
    if (mana_absorbs < 0.0f) mana_absorbs = 0.0f;
    float absorb = want_absorb < mana_absorbs ? want_absorb : mana_absorbs;
    if (absorb > 0.0f) {
        float mana_cost = absorb / d2_hero_medusa_mana_shield_damage_per_mana();
        if (mana_cost > h->mp) mana_cost = h->mp;
        h->mp -= mana_cost;
        if (h->mp < 0.0f) h->mp = 0.0f;
    }
    return incoming_dmg - absorb;
}

DOTA_HD float d2_hero_medusa_stone_gaze_duration(int rank) {
    static const float v[3] = { 5.0f, 5.5f, 6.0f };
    return v[d2_hero_medusa_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_medusa_stone_gaze_face_duration(void) {
    return 2.0f;
}

DOTA_HD float d2_hero_medusa_stone_gaze_slow_pct(void) {
    return 0.35f;
}

DOTA_HD float d2_hero_medusa_stone_gaze_stone_duration(int rank) {
    static const float v[3] = { 2.0f, 2.2f, 2.4f };
    return v[d2_hero_medusa_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_medusa_stone_gaze_physical_amp(int rank) {
    static const float v[3] = { 0.35f, 0.45f, 0.55f };
    return v[d2_hero_medusa_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_medusa_stone_gaze_radius(void) {
    return 1200.0f;
}

DOTA_HD int d2_hero_medusa_stone_gaze_petrified(const D2HeroExtState *ext,
                                                int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_MEDUSA_GAZE_PETRIFY) return 1;
    }
    return 0;
}

DOTA_HD float d2_hero_medusa_stone_gaze_amp_physical(const D2HeroExtState *ext,
                                                     int target,
                                                     float raw_phys_dmg) {
    if (raw_phys_dmg <= 0.0f) return 0.0f;
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return raw_phys_dmg;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_MEDUSA_GAZE_PETRIFY) {
            int rank = m->stacks > 0 ? (int)m->stacks : 1;
            return raw_phys_dmg * (1.0f + d2_hero_medusa_stone_gaze_physical_amp(rank));
        }
    }
    return raw_phys_dmg;
}

DOTA_HD int d2_hero_medusa_pick_first(D2EnvState *env, int caster,
                                       int target_idx, float tx, float ty,
                                       float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            float dx = cand->x - h->x, dy = cand->y - h->y;
            if (dx * dx + dy * dy <= max_range * max_range) return target_idx;
        }
    }
    int use_point = (fabsf(tx) > 1e-4f || fabsf(ty) > 1e-4f);
    float ax = use_point ? tx : h->x;
    float ay = use_point ? ty : h->y;
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range * max_range;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cx = e->x - h->x, cy = e->y - h->y;
        if (cx * cx + cy * cy > r2) continue;
        float dx = e->x - ax, dy = e->y - ay;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD int d2_hero_medusa_pick_next(D2EnvState *env, int caster, int prev,
                                      uint32_t visited, float radius) {
    D2Hero *h = &env->heroes[caster];
    D2Hero *p = &env->heroes[prev];
    float r2 = radius * radius;
    int best = -1;
    float best_d2 = 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == caster || (visited & (1u << (uint32_t)i))) continue;
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - p->x, dy = e->y - p->y;
        float d2 = dx * dx + dy * dy;
        if (d2 <= r2 && d2 < best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD int d2_hero_medusa_cast(D2EnvState *env, D2HeroExtState *ext,
                                const D2MapData *map, int caster,
                                int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Split Shot toggle */
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            D2Modifier *m = &ext->mods[caster].mods[i];
            if (m->active && m->mod_id == D2_MOD_MEDUSA_SPLIT_SHOT) {
                m->active = 0;
                return 1;
            }
        }
        int arrows = d2_hero_medusa_split_shot_arrow_count(rank);
        D2Modifier m{};
        m.mod_id = D2_MOD_MEDUSA_SPLIT_SHOT;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.stacks = (uint8_t)arrows;
        m.max_stacks = (uint8_t)arrows;
        m.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 1) {
        /* W: Mystic Snake - bouncing magic nuke + mana steal + slow */
        int rank4 = d2_hero_medusa_clamp4(rank);
        int cur = d2_hero_medusa_pick_first(env, caster, target_idx, tx, ty,
                                            d2_hero_medusa_mystic_snake_cast_range());
        if (cur < 0) return 0;
        uint32_t visited = 0u;
        int jumps = d2_hero_medusa_mystic_snake_jumps(rank4);
        float steal_pct = d2_hero_medusa_mystic_snake_mana_steal_pct();
        float slow = d2_hero_medusa_mystic_snake_slow_pct();
        float slow_dur = d2_hero_medusa_mystic_snake_slow_duration();
        for (int j = 0; j < jumps && cur >= 0; ++j) {
            visited |= (1u << (uint32_t)cur);
            D2Hero *e = &env->heroes[cur];
            float raw = d2_hero_medusa_mystic_snake_jump_damage(rank4, j);
            float dealt = d2_hc_deal_hero_damage(env, ext, caster, cur,
                                                 raw, D2_DMG_MAGICAL, 0);
            float steal = dealt * steal_pct;
            if (steal > 0.0f) {
                h->mp += steal;
                if (h->max_mp > 0.0f && h->mp > h->max_mp) h->mp = h->max_mp;
                e->mp -= steal;
                if (e->mp < 0.0f) e->mp = 0.0f;
            }
            if (e->alive) {
                D2Modifier sm{};
                sm.mod_id = D2_MOD_MEDUSA_SNAKE_SLOW;
                sm.caster_slot = (int8_t)caster;
                sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                sm.duration = slow_dur;
                sm.delta_ms_pct = -slow;
                d2_hc_apply_mod(env, ext, cur, &sm);
            }
            cur = d2_hero_medusa_pick_next(env, caster, cur, visited,
                                           d2_hero_medusa_mystic_snake_radius());
        }
        return 1;
    }

    if (slot == 2) {
        /* E: Gorgon's Grasp - delayed root + initial magic burst + rapid
         * magical pulses over 2s (rank 4 live 7.42 values). */
        int r4 = d2_hero_medusa_clamp4(rank);
        int tgt = target_idx;
        if (tgt < 0 || tgt >= D2_MAX_HEROES || !env->heroes[tgt].alive ||
            env->heroes[tgt].max_hp <= 0.0f ||
            env->heroes[tgt].team == h->team) {
            tgt = d2_hero_medusa_pick_first(env, caster, -1, tx, ty, 750.0f);
        }
        if (tgt < 0) return 0;
        D2Hero *te = &env->heroes[tgt];
        float px = te->x, py = te->y;
        static const float burst_raw[4] = { 160.0f, 200.0f, 220.0f, 240.0f };
        static const float pulse_raw[4] = { 6.4f, 8.0f, 8.8f, 9.6f };
        static const float root_dur[4] = { 1.4f, 1.6f, 1.8f, 2.0f };
        int r = r4 - 1;
        float first_delay = 1.11f;
        /* First pulse (applies root) then initial burst at the same tick. */
        D2Thinker tp{};
        tp.effect_id = D2_MOD_MEDUSA_GAZE_SLOW;
        tp.team = h->team;
        tp.caster_slot = (int8_t)caster;
        tp.dmg_type = D2_DMG_MAGICAL;
        tp.pierces_bkb = 0;
        tp.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        tp.x = px;
        tp.y = py;
        tp.radius = 80.0f;
        tp.delay = first_delay;
        tp.duration = 0.0f;
        tp.interval = 0.0f;
        tp.dmg = pulse_raw[r];
        tp.apply_mod_id = D2_MOD_MEDUSA_GAZE_SLOW;
        tp.apply_mod_dur = root_dur[r];
        tp.apply_state_mask = D2_STATE_ROOTED;
        tp.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &tp);
        D2Thinker tb{};
        tb.effect_id = D2_MOD_MEDUSA_GAZE_PETRIFY;
        tb.team = h->team;
        tb.caster_slot = (int8_t)caster;
        tb.dmg_type = D2_DMG_MAGICAL;
        tb.pierces_bkb = 0;
        tb.x = px;
        tb.y = py;
        tb.radius = 80.0f;
        tb.delay = first_delay;
        tb.duration = 0.0f;
        tb.interval = 0.0f;
        tb.dmg = burst_raw[r];
        d2_thinker_spawn(ext->thinkers, &tb);
        /* Remaining 9 pulses at 0.2s spacing (total 10 pulses). */
        for (int k = 1; k < 10; ++k) {
            D2Thinker tk{};
            tk.effect_id = D2_MOD_MEDUSA_GAZE_SLOW;
            tk.team = h->team;
            tk.caster_slot = (int8_t)caster;
            tk.dmg_type = D2_DMG_MAGICAL;
            tk.pierces_bkb = 0;
            tk.x = px;
            tk.y = py;
            tk.radius = 80.0f;
            tk.delay = first_delay + 0.2f * (float)k;
            tk.duration = 0.0f;
            tk.interval = 0.0f;
            tk.dmg = pulse_raw[r];
            d2_thinker_spawn(ext->thinkers, &tk);
        }
        return 1;
    }

    /* R: Stone Gaze - AoE slow + petrify stun + physical amp */
    int r3 = d2_hero_medusa_clamp3(rank);
    float dur = d2_hero_medusa_stone_gaze_duration(r3);
    float face = d2_hero_medusa_stone_gaze_face_duration();
    float slow = d2_hero_medusa_stone_gaze_slow_pct();
    float stone = d2_hero_medusa_stone_gaze_stone_duration(r3);
    float rad = d2_hero_medusa_stone_gaze_radius();
    float rad2 = rad * rad;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;

        D2Modifier sm{};
        sm.mod_id = D2_MOD_MEDUSA_GAZE_SLOW;
        sm.caster_slot = (int8_t)caster;
        sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        sm.duration = face;
        sm.delta_ms_pct = -slow;
        d2_hc_apply_mod(env, ext, i, &sm);

        D2Modifier pm{};
        pm.mod_id = D2_MOD_MEDUSA_GAZE_PETRIFY;
        pm.caster_slot = (int8_t)caster;
        pm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        pm.duration = stone;
        pm.stacks = (uint8_t)r3;
        pm.max_stacks = (uint8_t)r3;
        pm.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, i, &pm);
    }

    D2Modifier self_m{};
    self_m.mod_id = D2_MOD_MEDUSA_STONE_GAZE;
    self_m.caster_slot = (int8_t)caster;
    self_m.flags = 0u;
    self_m.duration = dur;
    d2_hc_apply_mod(env, ext, caster, &self_m);
    return 1;
}

#endif /* DOTA2_HERO_MEDUSA_CUH */
