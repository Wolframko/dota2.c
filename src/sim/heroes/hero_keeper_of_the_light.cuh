#ifndef DOTA2_HERO_KEEPER_OF_THE_LIGHT_CUH
#define DOTA2_HERO_KEEPER_OF_THE_LIGHT_CUH

#include "hero_common.cuh"

/*
 * Keeper of the Light (npc_dota_hero_keeper_of_the_light, hero_id = 90) -
 * Patch 7.42 kit:
 *   Q Illuminate:     D2LinearWave 400u radius, 1550u range, 900 u/s,
 *                     185/290/395/500 magic.
 *   W Blinding Light: 425/450/475/500u AoE, 90/140/190/240 magic,
 *                     45% miss (4s) + 175u/0.6s knockback.
 *   E Chakra Magic:   ally 105/170/235/300 mana restore + 2.5/3.5/4.5/5.5s
 *                     cooldown reduction, 5s buff, 0 mana cost.
 *   R Spirit Form:    40/45/50s buff, +50% MS, +100/150/200 cast range.
 */

#define D2_MOD_KOTL_BLIND        9001u
#define D2_MOD_KOTL_KNOCKBACK    9002u
#define D2_MOD_KOTL_CHAKRA       9003u
#define D2_MOD_KOTL_SPIRIT_FORM  9004u
#define D2_FX_KOTL_ILLUMINATE    9011u

DOTA_HD float d2_hero_kotl_illuminate_damage(int rank) {
    static const float v[4] = { 185.0f, 290.0f, 395.0f, 500.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_kotl_blinding_damage(int rank) {
    static const float v[4] = { 90.0f, 140.0f, 190.0f, 240.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_kotl_blinding_radius(int rank) {
    static const float v[4] = { 425.0f, 450.0f, 475.0f, 500.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_kotl_blinding_cast_range(int rank) {
    static const float v[4] = { 500.0f, 575.0f, 650.0f, 725.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_kotl_blind_miss_chance(int rank) {
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return 0.45f;
}

DOTA_HD float d2_hero_kotl_chakra_mana(int rank) {
    static const float v[4] = { 105.0f, 170.0f, 235.0f, 300.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_kotl_chakra_cdr(int rank) {
    static const float v[4] = { 2.5f, 3.5f, 4.5f, 5.5f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_kotl_spirit_form_duration(int rank) {
    static const float v[3] = { 40.0f, 45.0f, 50.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD float d2_hero_kotl_spirit_form_cast_range(int rank) {
    static const float v[3] = { 100.0f, 150.0f, 200.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD float d2_hero_kotl_spirit_form_ms_pct(int rank) {
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return 0.50f;
}

DOTA_HD int d2_hero_kotl_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Illuminate: D2LinearWave magic nuke. */
        float dx = tx - h->x, dy = ty - h->y;
        float len = sqrtf(dx * dx + dy * dy);
        if (len < 1.0f && target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            dx = env->heroes[target_idx].x - h->x;
            dy = env->heroes[target_idx].y - h->y;
            len = sqrtf(dx * dx + dy * dy);
        }
        float dirx, diry;
        if (len < 1e-4f) {
            dirx = cosf(h->yaw);
            diry = sinf(h->yaw);
        } else {
            dirx = dx / len;
            diry = dy / len;
        }
        D2LinearWave w{};
        w.effect_id = D2_FX_KOTL_ILLUMINATE;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = dirx * 900.0f;
        w.vy = diry * 900.0f;
        w.start_radius = 400.0f;
        w.end_radius = 400.0f;
        w.max_dist = 1550.0f;
        w.dmg = d2_hero_kotl_illuminate_damage(rank);
        w.apply_mod_id = 0u;
        w.apply_mod_dur = 0.0f;
        w.apply_state_mask = 0u;
        w.apply_ms_pct = 0.0f;
        d2_wave_spawn(ext->waves, &w);
        return 1;
    }

    if (slot == 1) {
        /* Blinding Light: AoE magic damage + miss/blind debuff + knockback. */
        int r = rank - 1;
        if (r > 3) r = 3;
        float cx = tx, cy = ty;
        if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f &&
            target_idx >= 0 && target_idx < D2_MAX_HEROES) {
            cx = env->heroes[target_idx].x;
            cy = env->heroes[target_idx].y;
        }
        float dx = cx - h->x, dy = cy - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float cr = d2_hero_kotl_blinding_cast_range(rank);
        if (dist > cr && dist > 1e-4f) {
            cx = h->x + (dx / dist) * cr;
            cy = h->y + (dy / dist) * cr;
        }
        float rad = d2_hero_kotl_blinding_radius(rank);
        float rad2 = rad * rad;
        float miss = d2_hero_kotl_blind_miss_chance(rank);
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - cx, ey = e->y - cy;
            if (ex * ex + ey * ey > rad2) continue;
            d2_hc_deal_hero_damage(env, ext, caster, i,
                                   d2_hero_kotl_blinding_damage(rank),
                                   D2_DMG_MAGICAL, 0);
            if (!e->alive) continue;
            D2Modifier kb{};
            kb.mod_id = D2_MOD_KOTL_KNOCKBACK;
            kb.caster_slot = (int8_t)caster;
            kb.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            kb.duration = 0.6f;
            d2_hc_apply_mod(env, ext, i, &kb);

            D2Modifier m{};
            m.mod_id = D2_MOD_KOTL_BLIND;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = 4.0f;
            m.delta_evasion = -miss; /* negative evasion encodes miss chance */
            d2_hc_apply_mod(env, ext, i, &m);
        }
        return 1;
    }

    if (slot == 2) {
        /* Chakra Magic: ally mana restore + cooldown reduction. */
        int tgt = caster;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team == h->team) {
            tgt = target_idx;
        }
        D2Hero *a = &env->heroes[tgt];
        float restore = d2_hero_kotl_chakra_mana(rank);
        float before = a->mp;
        a->mp += restore;
        if (a->mp > a->max_mp) a->mp = a->max_mp;
        (void)before;
        float cdr = d2_hero_kotl_chakra_cdr(rank);
        a->cd_q -= cdr; if (a->cd_q < 0.0f) a->cd_q = 0.0f;
        a->cd_w -= cdr; if (a->cd_w < 0.0f) a->cd_w = 0.0f;
        a->cd_e -= cdr; if (a->cd_e < 0.0f) a->cd_e = 0.0f;
        a->cd_r -= cdr; if (a->cd_r < 0.0f) a->cd_r = 0.0f;

        D2Modifier m{};
        m.mod_id = D2_MOD_KOTL_CHAKRA;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = 5.0f;
        d2_hc_apply_mod(env, ext, tgt, &m);
        return 1;
    }

    /* slot == 3: Spirit Form - self MS + cast range buff. */
    int r = rank - 1;
    if (r > 2) r = 2;
    D2Modifier m{};
    m.mod_id = D2_MOD_KOTL_SPIRIT_FORM;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_kotl_spirit_form_duration(rank);
    m.delta_ms_pct = d2_hero_kotl_spirit_form_ms_pct(rank);
    d2_hc_apply_mod(env, ext, caster, &m);
    return 1;
}

#endif /* DOTA2_HERO_KEEPER_OF_THE_LIGHT_CUH */
