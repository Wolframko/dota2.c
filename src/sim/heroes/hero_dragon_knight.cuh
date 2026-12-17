#ifndef DOTA2_HERO_DRAGON_KNIGHT_CUH
#define DOTA2_HERO_DRAGON_KNIGHT_CUH

#include "hero_common.cuh"

/*
 * Dragon Knight (npc_dota_hero_dragon_knight, hero_id = 49) - Patch 7.42 kit:
 *   Q Breathe Fire: 80/160/240/320 magic wave, speed 1050, range 750,
 *       radius 150 -> 250, -20/24/28/32% enemy damage, 8/9/10/11s.
 *   W Dragon Tail: 60/90/120/150 magic + 1.8/2.0/2.2/2.4s stun, range 150.
 *   E Wyrm's Wrath / Dragon Blood: passive +2.5 armor and regen at level 1
 *       (+0.5/level, x1.5 during Elder Dragon Form), attacks add
 *       10/20/30/40 magic damage and apply corrosive/frost.
 *   R Elder Dragon Form: 60s, +350 range, +25/30/35 MS,
 *       0/75/75% splash in 0/375/375 radius, corrosive 25/s 3s,
 *       rank 3 frost -50 AS / -30% MS for 3s.
 */

#define D2_MOD_DK_BREATHE_FIRE         4901u
#define D2_MOD_DK_DRAGON_TAIL          4902u
#define D2_MOD_DK_DRAGON_BLOOD         4903u
#define D2_MOD_DK_ELDER_DRAGON_FORM    4904u
#define D2_MOD_DK_FROST_CORROSIVE      4905u
#define D2_FX_DK_BREATHE_FIRE          4910u

/* Base Dragon Blood armor/regen at the hero's level: 2.5 at level 1, +0.5/level. */
DOTA_HD float d2_hero_dragon_knight_dragon_blood_base(const D2EnvState *env,
                                                       int caster) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    int lvl = env->heroes[caster].level;
    if (lvl < 1) lvl = 1;
    if (lvl > 30) lvl = 30;
    return 2.0f + 0.5f * (float)lvl;
}

DOTA_HD int d2_hero_dragon_knight_dragon_form_active(const D2HeroExtState *ext,
                                                      int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_DK_ELDER_DRAGON_FORM) return 1;
    }
    return 0;
}

DOTA_HD float d2_hero_dragon_knight_dragon_blood_armor(const D2EnvState *env,
                                                        const D2HeroExtState *ext,
                                                        int caster) {
    float base = d2_hero_dragon_knight_dragon_blood_base(env, caster);
    return d2_hero_dragon_knight_dragon_form_active(ext, caster) ? base * 1.5f : base;
}

DOTA_HD float d2_hero_dragon_knight_dragon_blood_regen(const D2EnvState *env,
                                                        const D2HeroExtState *ext,
                                                        int caster) {
    return d2_hero_dragon_knight_dragon_blood_armor(env, ext, caster);
}

DOTA_HD float d2_hero_dragon_knight_wyrms_wrath_damage(const D2EnvState *env,
                                                        const D2HeroExtState *ext,
                                                        int caster) {
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    if (rank > 4) rank = 4;
    static const float dmg[4] = { 10.0f, 20.0f, 30.0f, 40.0f };
    return dmg[rank - 1];
}

DOTA_HD float d2_hero_dragon_knight_wyrms_wrath_bonus_aoe(const D2EnvState *env,
                                                          const D2HeroExtState *ext,
                                                          int caster) {
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    if (rank > 4) rank = 4;
    static const float aoe[4] = { 40.0f, 60.0f, 80.0f, 100.0f };
    return aoe[rank - 1];
}

DOTA_HD float d2_hero_dragon_knight_elder_splash_pct(const D2EnvState *env,
                                                      const D2HeroExtState *ext,
                                                      int caster) {
    int rank = d2_hc_ability_rank(env, ext, caster, 3);
    if (rank <= 0) return 0.0f;
    if (rank > 3) rank = 3;
    static const float pct[3] = { 0.0f, 0.75f, 0.75f };
    return pct[rank - 1];
}

DOTA_HD float d2_hero_dragon_knight_elder_splash_radius(const D2EnvState *env,
                                                         const D2HeroExtState *ext,
                                                         int caster) {
    int rank = d2_hc_ability_rank(env, ext, caster, 3);
    if (rank <= 0) return 0.0f;
    if (rank > 3) rank = 3;
    static const float radius[3] = { 0.0f, 375.0f, 375.0f };
    return radius[rank - 1];
}

/* Apply Elder Dragon Form attack corrosive (25/s for 3s) and rank-3 frost. */
DOTA_HD int d2_hero_dragon_knight_apply_frost_corrosive(D2EnvState *env,
                                                         D2HeroExtState *ext,
                                                         int caster, int target) {
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 3);
    if (rank <= 0) return 0;
    if (rank > 3) rank = 3;
    if (!env->heroes[target].alive || env->heroes[target].team == env->heroes[caster].team)
        return 0;
    D2Modifier m{};
    m.mod_id = D2_MOD_DK_FROST_CORROSIVE;
    m.caster_slot = (int8_t)caster;
    m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    m.duration = 3.0f;
    m.tick_interval = 1.0f;
    m.dot_dmg = 25.0f;
    m.dot_dmg_type = D2_DMG_MAGICAL;
    if (rank >= 3) {
        m.delta_as = -50.0f;
        m.delta_ms_pct = -0.30f;
    }
    return d2_hc_apply_mod(env, ext, target, &m);
}

/* Wyrm's Wrath attack proc: 10/20/30/40 magic damage + corrosive/frost helper. */
DOTA_HD int d2_hero_dragon_knight_wyrms_wrath_strike(D2EnvState *env,
                                                      D2HeroExtState *ext,
                                                      int caster, int target) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) return 0;
    float dmg = d2_hero_dragon_knight_wyrms_wrath_damage(env, ext, caster);
    d2_hc_deal_hero_damage(env, ext, caster, target, dmg, D2_DMG_MAGICAL, 0);
    if (t->alive) d2_hero_dragon_knight_apply_frost_corrosive(env, ext, caster, target);
    return 1;
}

/* Breathe Fire damage reduction modifier factory (delta_dmg = -pct * base_dmg). */
DOTA_HD int d2_hero_dragon_knight_breathe_fire_modifier(const D2EnvState *env,
                                                         const D2HeroExtState *ext,
                                                         int caster, int target,
                                                         D2Modifier *out) {
    if (!env || !out) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 0);
    if (rank <= 0) return 0;
    if (rank > 4) rank = 4;
    int r = rank - 1;
    static const float reduction[4] = { 0.20f, 0.24f, 0.28f, 0.32f };
    static const float duration[4] = { 8.0f, 9.0f, 10.0f, 11.0f };
    float base_dmg = 0.0f;
    if (target >= 0 && target < D2_MAX_HEROES) base_dmg = env->heroes[target].base_dmg;
    *out = D2Modifier{};
    out->mod_id = D2_MOD_DK_BREATHE_FIRE;
    out->caster_slot = (int8_t)caster;
    out->flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    out->duration = duration[r];
    out->delta_dmg = -reduction[r] * base_dmg;
    return 1;
}

DOTA_HD int d2_hero_dragon_knight_cast(D2EnvState *env, D2HeroExtState *ext,
                                       const D2MapData *map, int caster,
                                       int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r = rank - 1;

    if (slot == 0) {
        /* Breathe Fire: linear magic wave + enemy damage reduction. */
        static const float dmg[4] = { 80.0f, 160.0f, 240.0f, 320.0f };
        static const float reduction[4] = { 0.20f, 0.24f, 0.28f, 0.32f };
        static const float duration[4] = { 8.0f, 9.0f, 10.0f, 11.0f };
        if (r > 3) r = 3;
        float breath_dmg = dmg[r];
        if (env->mode != 0 && h->max_hp > 2900.0f) breath_dmg += 180.0f;
        float dx = tx - h->x, dy = ty - h->y;
        if (dx * dx + dy * dy < 1e-6f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive) {
                dx = env->heroes[target_idx].x - h->x;
                dy = env->heroes[target_idx].y - h->y;
            } else {
                dx = cosf(h->yaw);
                dy = sinf(h->yaw);
            }
        }
        float dist = sqrtf(dx * dx + dy * dy);
        float ux = 1.0f, uy = 0.0f;
        if (dist > 1e-4f) { ux = dx / dist; uy = dy / dist; }
        D2LinearWave w{};
        w.effect_id = D2_FX_DK_BREATHE_FIRE;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = ux * 1050.0f;
        w.vy = uy * 1050.0f;
        w.start_radius = 150.0f;
        w.end_radius = 250.0f;
        w.max_dist = 750.0f;
        w.dmg = breath_dmg;
        w.apply_mod_id = D2_MOD_DK_BREATHE_FIRE;
        w.apply_mod_dur = duration[r];
        w.apply_state_mask = 0u;
        w.apply_ms_pct = 0.0f;
        if (ext) d2_wave_spawn(ext->waves, &w);

        /* Apply the reduction debuff to enemies caught in the initial breath line. */
        if (ext) {
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float ex = e->x - h->x, ey = e->y - h->y;
                float fwd = ex * ux + ey * uy;
                if (fwd < 0.0f || fwd > 750.0f) continue;
                float lat = fabsf(-ex * uy + ey * ux);
                float rad = 150.0f + (250.0f - 150.0f) * (fwd / 750.0f);
                if (lat > rad) continue;
                D2Modifier m{};
                m.mod_id = D2_MOD_DK_BREATHE_FIRE;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = duration[r];
                m.delta_dmg = -reduction[r] * e->base_dmg;
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* Dragon Tail: single-target magic damage + stun. */
        static const float dmg[4] = { 60.0f, 90.0f, 120.0f, 150.0f };
        static const float stun[4] = { 1.8f, 2.0f, 2.2f, 2.4f };
        if (r > 3) r = 3;
        float tail_stun = stun[r];
        if (env->mode != 0 && h->max_hp > 2900.0f) tail_stun = 2.7f;
        int target = target_idx;
        if (target < 0 || target >= D2_MAX_HEROES ||
            !env->heroes[target].alive || env->heroes[target].max_hp <= 0.0f ||
            env->heroes[target].team == h->team) {
            float best = 150.0f * 150.0f;
            target = -1;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; target = i; }
            }
        }
        if (target < 0) return 0;
        d2_hc_deal_hero_damage(env, ext, caster, target, dmg[r], D2_DMG_MAGICAL, 0);
        if (env->heroes[target].alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_DK_DRAGON_TAIL;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = tail_stun;
            m.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, target, &m);
        }
        return 1;
    }

    if (slot == 2) {
        /* Wyrm's Wrath / Dragon Blood passive helper. */
        if (ext) {
            D2Modifier passive{};
            passive.mod_id = D2_MOD_DK_DRAGON_BLOOD;
            passive.caster_slot = (int8_t)caster;
            passive.flags = 0;
            passive.duration = -1.0f;
            passive.delta_armor = d2_hero_dragon_knight_dragon_blood_base(env, caster);
            d2_hc_apply_mod(env, ext, caster, &passive);
        }
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES) {
            d2_hero_dragon_knight_wyrms_wrath_strike(env, ext, caster, target_idx);
        }
        return 1;
    }

    /* slot == 3: Elder Dragon Form self buff modifier. */
    static const float ms_bonus[3] = { 25.0f, 30.0f, 35.0f };
    if (r > 2) r = 2;
    int already = d2_hero_dragon_knight_dragon_form_active(ext, caster);
    D2Modifier buff{};
    buff.mod_id = D2_MOD_DK_ELDER_DRAGON_FORM;
    buff.caster_slot = (int8_t)caster;
    buff.flags = 0;
    buff.duration = 60.0f;
    buff.delta_ms_flat = ms_bonus[r];
    buff.delta_armor = 0.5f * d2_hero_dragon_knight_dragon_blood_base(env, caster);
    d2_hc_apply_mod(env, ext, caster, &buff);
    if (!already) h->attack_range += 350.0f;
    return 1;
}

#endif /* DOTA2_HERO_DRAGON_KNIGHT_CUH */
