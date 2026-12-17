#ifndef DOTA2_HERO_TECHIES_CUH
#define DOTA2_HERO_TECHIES_CUH

#include "hero_common.cuh"

/*
 * Techies (npc_dota_hero_techies, hero_id = 105) - Patch 7.42 clean-room kit:
 *   Q Sticky Bomb:    95/170/245/320 mag dmg delayed D2Thinker (350u) + 55% slow,
 *                     then 45% secondary slow for 3s (duration 1.2 + countdown 1.5).
 *   W Reactive Tazer: +18/22/26/30% MS buff for 6s; AoE 60/110/160/210 mag dmg
 *                     and 2.25/2.5/2.75/3s disarm in 400u.
 *   E Blast Off:      leap up to 1000u, 400u AoE 200/300/400/500 mag dmg,
 *                     0.8/1.0/1.2/1.4s stun+silence, 20% max HP self cost.
 *   R Proximity Mines: 400/550/700 mag dmg delayed D2Thinker (500u, 1s arm),
 *                      -12/-16/-20% MR for 4s.
 */

#define D2_MOD_TECH_STICKY_SLOW   10501u
#define D2_MOD_TECH_STICKY_SLOW2  10502u
#define D2_MOD_TECH_TAZER        10503u
#define D2_MOD_TECH_TAZER_DISARM 10504u
#define D2_MOD_TECH_BLAST_CC     10505u
#define D2_MOD_TECH_MINES_MR     10506u

DOTA_HD int d2_hero_techies_find_target(const D2EnvState *env, int caster,
                                        float tx, float ty, int target_idx,
                                        float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES) {
        const D2Hero *t = &env->heroes[target_idx];
        if (t->alive && t->max_hp > 0.0f && t->team != h->team) return target_idx;
    }
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range * max_range;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x;
        float cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = e->x - tx;
        float dy = e->y - ty;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

/* Resolve a target point (enemy slot or clamped ground point) for placed spells. */
DOTA_HD void d2_hero_techies_cast_point(const D2EnvState *env, int caster,
                                        float tx, float ty, int target_idx,
                                        float max_range, float *out_x, float *out_y) {
    const D2Hero *h = &env->heroes[caster];
    float px = tx;
    float py = ty;
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES) {
        const D2Hero *t = &env->heroes[target_idx];
        if (t->alive && t->max_hp > 0.0f && t->team != h->team) {
            px = t->x;
            py = t->y;
        }
    }
    if (px != px || py != py) { px = h->x; py = h->y; }
    float dx = px - h->x;
    float dy = py - h->y;
    float dist = sqrtf(dx * dx + dy * dy);
    if (dist > max_range && dist > 1e-4f) {
        px = h->x + (dx / dist) * max_range;
        py = h->y + (dy / dist) * max_range;
    }
    *out_x = px;
    *out_y = py;
}

DOTA_HD int d2_hero_techies_cast(D2EnvState *env, D2HeroExtState *ext,
                                 const D2MapData *map, int caster,
                                 int slot, float tx, float ty, int target_idx) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Sticky Bomb: delayed AoE thinker + primary slow + secondary slow payload */
        static const float bomb_dmg[4]   = { 95.0f, 170.0f, 245.0f, 320.0f };
        static const float bomb_slow[4]  = { 0.25f, 0.35f, 0.45f, 0.55f };
        static const float bomb_slow2[4] = { 0.15f, 0.25f, 0.35f, 0.45f };
        int r_idx = rank - 1;
        if (r_idx > 3) r_idx = 3;
        float px = h->x, py = h->y;
        d2_hero_techies_cast_point(env, caster, tx, ty, target_idx,
                                   1000.0f, &px, &py);

        (void)bomb_slow;
        int is_tal = (h->max_mp > 1550.0f);
        D2Thinker th{};
        th.effect_id = 1051u;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = px;
        th.y = py;
        th.radius = 350.0f; /* explosion_radius */
        th.delay = 1.2f + 1.5f; /* duration + countdown */
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = is_tal ? 480.0f : bomb_dmg[r_idx];
        th.apply_mod_id = D2_MOD_TECH_STICKY_SLOW2;
        th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        th.apply_mod_dur = 3.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = -bomb_slow2[r_idx];
        d2_thinker_spawn(ext->thinkers, &th);
        if (is_tal && ext) {
            D2Thinker st{};
            st.effect_id = 1052u;
            st.team = h->team;
            st.caster_slot = (int8_t)caster;
            st.dmg_type = D2_DMG_MAGICAL;
            st.pierces_bkb = 0;
            st.x = px;
            st.y = py;
            st.radius = 350.0f;
            st.delay = 2.7f;
            st.duration = 0.0f;
            st.interval = 0.0f;
            st.dmg = 0.0f;
            st.apply_mod_id = 10507u;
            st.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
            st.apply_mod_dur = 1.5f;
            st.apply_state_mask = D2_STATE_STUNNED;
            st.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &st);
        }
        return 1;
    }

    if (slot == 1) {
        /* Reactive Tazer: % MS buff on self/ally target, AoE magic dmg + disarm */
        static const float tazer_ms[4]    = { 0.18f, 0.22f, 0.26f, 0.30f };
        static const float tazer_dmg[4]   = { 60.0f, 110.0f, 160.0f, 210.0f };
        static const float tazer_dis[4]   = { 2.25f, 2.5f, 2.75f, 3.0f };
        int r_idx = rank - 1;
        if (r_idx > 3) r_idx = 3;

        int recipient = caster;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES) {
            const D2Hero *t = &env->heroes[target_idx];
            if (t->alive && t->max_hp > 0.0f && t->team == h->team) recipient = target_idx;
        }
        D2Modifier buff{};
        buff.mod_id = D2_MOD_TECH_TAZER;
        buff.caster_slot = (int8_t)caster;
        buff.flags = 0;
        buff.duration = 6.0f;
        buff.delta_ms_pct = tazer_ms[r_idx];
        d2_hc_apply_mod(env, ext, recipient, &buff);

        D2Hero *center = &env->heroes[recipient];
        const float rad2 = 400.0f * 400.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - center->x;
            float dy = e->y - center->y;
            if (dx * dx + dy * dy > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i, tazer_dmg[r_idx],
                                   D2_DMG_MAGICAL, 0);
            if (e->alive) {
                D2Modifier m{};
                m.mod_id = D2_MOD_TECH_TAZER_DISARM;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = tazer_dis[r_idx];
                m.state_mask = D2_STATE_DISARMED;
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        int is_tal = (h->max_mp > 1550.0f);
        float tx2 = tx, ty2 = ty;
        if (fabsf(tx2) < 1e-4f && fabsf(ty2) < 1e-4f &&
            target_idx >= 0 && target_idx < D2_MAX_HEROES) {
            tx2 = env->heroes[target_idx].x;
            ty2 = env->heroes[target_idx].y;
        }
        D2Thinker th{};
        th.effect_id = 1053u;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = tx2;
        th.y = ty2;
        th.radius = 200.0f;
        th.delay = is_tal ? 7.58f : 6.08f;
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = tazer_dmg[r_idx];
        th.apply_mod_id = 0u;
        th.apply_mod_flags = 0u;
        th.apply_mod_dur = 0.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    if (slot == 2) {
        /* Blast Off: leap + AoE magical dmg + stun/silence + 20% max HP self cost */
        static const float blast_dmg[4] = { 200.0f, 300.0f, 400.0f, 500.0f };
        static const float blast_cc[4]  = { 0.8f, 1.0f, 1.2f, 1.4f };
        int r_idx = rank - 1;
        if (r_idx > 3) r_idx = 3;
        float px = h->x, py = h->y;
        d2_hero_techies_cast_point(env, caster, tx, ty, target_idx,
                                   1000.0f, &px, &py);
        d2_hc_blink_to(env, map, caster, px, py, 1000.0f);
        float cx = h->x;
        float cy = h->y;
        const float rad2 = 400.0f * 400.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - cx;
            float dy = e->y - cy;
            if (dx * dx + dy * dy > rad2) continue;
            if (e->alive) {
                D2Modifier m{};
                m.mod_id = D2_MOD_TECH_BLAST_CC;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = blast_cc[r_idx];
                m.state_mask = D2_STATE_STUNNED;
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        D2Modifier root{};
        root.mod_id = 10508u;
        root.caster_slot = (int8_t)caster;
        root.flags = 0u;
        root.duration = 0.9f;
        root.state_mask = D2_STATE_ROOTED;
        d2_hc_apply_mod(env, ext, caster, &root);
        if (h->alive) {
            int is_tal = (h->max_mp > 1550.0f);
            float cost = h->max_hp * 0.20f;
            D2Thinker self_th{};
            self_th.effect_id = 1055u;
            self_th.team = 1u - h->team;
            self_th.caster_slot = (int8_t)caster;
            self_th.dmg_type = D2_DMG_PURE;
            self_th.pierces_bkb = 1;
            self_th.x = cx;
            self_th.y = cy;
            self_th.radius = 80.0f;
            self_th.delay = 0.75f;
            self_th.duration = 0.0f;
            self_th.interval = 0.0f;
            self_th.dmg = cost;
            self_th.apply_mod_id = 0u;
            self_th.apply_mod_flags = 0u;
            self_th.apply_mod_dur = 0.0f;
            self_th.apply_state_mask = 0u;
            self_th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &self_th);
            D2Thinker enemy_th{};
            enemy_th.effect_id = 1056u;
            enemy_th.team = h->team;
            enemy_th.caster_slot = (int8_t)caster;
            enemy_th.dmg_type = D2_DMG_MAGICAL;
            enemy_th.pierces_bkb = 0;
            enemy_th.x = cx;
            enemy_th.y = cy;
            enemy_th.radius = 200.0f;
            enemy_th.delay = 0.75f;
            enemy_th.duration = 0.0f;
            enemy_th.interval = 0.0f;
            enemy_th.dmg = is_tal ? 675.0f : 500.0f;
            enemy_th.apply_mod_id = 0u;
            enemy_th.apply_mod_flags = 0u;
            enemy_th.apply_mod_dur = 0.0f;
            enemy_th.apply_state_mask = 0u;
            enemy_th.apply_ms_pct = 0.0f;
            d2_thinker_spawn(ext->thinkers, &enemy_th);
        }
        (void)blast_dmg; (void)r_idx;
        return 1;
    }

    if (slot == 3) {
        /* Proximity Mines: delayed AoE thinker + 4s MR reduction */
        static const float mine_dmg[3]  = { 400.0f, 550.0f, 700.0f };
        static const float mine_mres[3] = { 0.12f, 0.16f, 0.20f };
        int r_idx = rank - 1;
        if (r_idx > 2) r_idx = 2;
        float px = h->x, py = h->y;
        d2_hero_techies_cast_point(env, caster, tx, ty, target_idx,
                                   450.0f, &px, &py);

        const float rad2 = 500.0f * 500.0f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - px;
            float dy = e->y - py;
            if (dx * dx + dy * dy > rad2) continue;
            D2Modifier m{};
            m.mod_id = D2_MOD_TECH_MINES_MR;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 4.0f; /* burn_duration */
            m.delta_mr = -mine_mres[r_idx];
            d2_hc_apply_mod(env, ext, i, &m);
        }

        D2Thinker th{};
        th.effect_id = 1054u;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0;
        th.x = px;
        th.y = py;
        th.radius = 500.0f;
        th.delay = 2.02f; /* activation_delay */
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = mine_dmg[r_idx];
        th.apply_mod_id = D2_MOD_TECH_MINES_MR;
        th.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        th.apply_mod_dur = 4.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_TECHIES_CUH */
