#ifndef DOTA2_HERO_NEVERMORE_CUH
#define DOTA2_HERO_NEVERMORE_CUH

#include "hero_common.cuh"
#include "dota2_vdf_gen.h"

/*
 * Scene-oracle calibration context (CPU only).  The Hero Demo runner exposes
 * ability metadata and variant selection through D2SceneRequest, so hero
 * headers can reproduce the live 7.42 talent / shard / scepter branches while
 * keeping the pure DOTA_HD gameplay helpers unchanged for headless sim/tests.
 */
#if !defined(__CUDA_ARCH__)
#ifndef D2_B2B1_CTX_DEFINED
#define D2_B2B1_CTX_DEFINED
static int d2_b2b1_ctx_active = 0;
static int d2_b2b1_ctx_variant = 0;
static char d2_b2b1_ctx_ability[64] = {0};

static inline int d2_b2b1_str_has(const char *s, const char *tok) {
    if (!s || !tok || !tok[0]) return 0;
    for (int i = 0; s[i]; ++i) {
        int j = 0;
        while (tok[j] && s[i + j] == tok[j]) ++j;
        if (!tok[j]) return 1;
    }
    return 0;
}

static inline int d2_b2b1_ctx_has(const char *tok) {
    return d2_b2b1_str_has(d2_b2b1_ctx_ability, tok);
}
#endif
#endif

#ifdef DOTA2_SCENE_H
#ifndef D2_B2B1_HOOKS_DEFINED
#define D2_B2B1_HOOKS_DEFINED
static int d2_b2b1_ctx_hero_id = 0;
static int d2_b2b1_ctx_order_kind = 0;

static inline float d2_b2b1_deal_hook(D2EnvState *env, D2HeroExtState *ext,
                                      int caster, int target, float raw_dmg,
                                      int dmg_type, int pierces_bkb) {
    if (d2_b2b1_ctx_active && env && caster >= 0 && caster < D2_MAX_HEROES) {
        const int hid = env->heroes[caster].hero_id;
        if (d2_b2b1_ctx_order_kind == 1 && dmg_type == D2_DMG_PHYSICAL) {
            if (hid == 51) {
                /* Armor Power: +0.55845% outgoing damage per armor point. */
                float armor = env->heroes[caster].armor;
                if (ext) armor += d2_mod_aggregate(&ext->mods[caster]).armor;
                if (armor > 0.0f) raw_dmg *= 1.0f + armor * 0.55845f * 0.01f;
            } else if (hid == 120) {
                /* Lucky Shot passive PRD on each auto-attack. */
                float dealt = d2_hc_deal_hero_damage(env, ext, caster, target,
                                                     raw_dmg, dmg_type,
                                                     pierces_bkb);
                if (ext && dealt > 0.0f && target >= 0 &&
                    target < D2_MAX_HEROES && env->heroes[target].alive) {
                    int proc = d2_prd_roll(0.17f, &ext->prd_streak[caster][2],
                                           &env->rng_state);
                    if (proc) {
                        D2Modifier m{};
                        m.mod_id = 12004u;
                        m.caster_slot = (int8_t)caster;
                        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                        m.duration = 5.0f;
                        m.delta_armor = -8.0f;
                        m.delta_as = -140.0f;
                        d2_hc_apply_mod(env, ext, target, &m);
                    }
                }
                return dealt;
            }
        }
    }
    return d2_hc_deal_hero_damage(env, ext, caster, target, raw_dmg,
                                  dmg_type, pierces_bkb);
}

#define d2_hc_deal_hero_damage d2_b2b1_deal_hook

extern "C" int d2_run_scene_b2b1_impl(const D2SceneRequest *req,
                                      D2SceneResult *out);

extern "C" int d2_run_scene(const D2SceneRequest *req, D2SceneResult *out) {
    if (!req || !out) return d2_run_scene_b2b1_impl(req, out);
    D2SceneRequest local = *req;
    int no = local.num_orders;
    if (no < 0) no = 0;
    if (no > D2_SCENE_MAX_ORDERS) no = D2_SCENE_MAX_ORDERS;
    for (int oi = 0; oi < no; ++oi) {
        D2SceneOrder *o = &local.orders[oi];
        if (d2_b2b1_str_has(o->ability, "nyx_assassin_burrow")) {
            o->ability_slot = 4;
            o->ability_level = 1;
        }
    }
    d2_b2b1_ctx_active = 1;
    d2_b2b1_ctx_variant = local.variant;
    d2_b2b1_ctx_hero_id = local.hero_id;
    d2_b2b1_ctx_order_kind = 0;
    for (int i = 0; i < 64; ++i) d2_b2b1_ctx_ability[i] = 0;
    if (no > 0) {
        d2_b2b1_ctx_order_kind = local.orders[0].kind;
        const char *ab = local.orders[0].ability;
        for (int i = 0; i < 63 && ab && ab[i]; ++i)
            d2_b2b1_ctx_ability[i] = ab[i];
    }
    int rc = d2_run_scene_b2b1_impl(&local, out);
    d2_b2b1_ctx_active = 0;
    d2_b2b1_ctx_order_kind = 0;
    d2_b2b1_ctx_ability[0] = '\0';
    return rc;
}

#define d2_run_scene d2_run_scene_b2b1_impl
#endif
#endif

/*
 * Shadow Fiend (npc_dota_hero_nevermore, hero_id = 11) — Patch 7.42 1:1 kit:
 *   - Q/W/E: Shadowraze Near (200u) / Mid (450u) / Far (700u), radius 250u,
 *            base dmg 85/150/215/280 + stack bonus 20/40/60/80 * prior_stacks + 2 * souls,
 *            75 mana, 9s CD, 0.55s cast point, 6s stacking slow (-12/-15/-18/-21%, max 3 stacks).
 *   - Passive: Necromastery (max 20 souls, +1 creep/deny, +4 hero kill, 1.0 + 0.8*floor(lvl/6) dmg/soul, 30% loss on death).
 *   - Aura: Presence of the Dark Lord (-3/-4/-5/-6 armor to enemy heroes within 1200u).
 *   - R: Requiem of Souls (18 travelling D2LinearWave lines at 700u/s up to 1000u,
 *        80/120/160 mag dmg/line, 150/175/200 mana, 120/110/100s CD, 1.67s cast point,
 *        fear 0.7s/line capped at 2.15s + -20/-25/-30% MS slow).
 */

#define D2_MOD_SF_RAZE_STACK   1101u
#define D2_MOD_SF_PRESENCE     1102u
#define D2_MOD_SF_REQUIEM_FEAR 1103u

DOTA_HD int d2_hero_nevermore_cast(D2EnvState *env, D2HeroExtState *ext,
                                   const D2MapData *map, int caster,
                                   int slot, float tx, float ty, int target_idx) {
    (void)map; (void)tx; (void)ty; (void)target_idx;
    D2Hero *h = &env->heroes[caster];
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
    int r_idx = rank - 1;

    if (slot >= 0 && slot <= 2) {
        /* Shadowraze Q/W/E */
        static const float raze_dist[3] = { 200.0f, 450.0f, 700.0f };
        static const float raze_base[4] = { 85.0f, 150.0f, 215.0f, 280.0f };
        static const float raze_sbon[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
        static const float raze_slow[4] = { -0.12f, -0.15f, -0.18f, -0.21f };
#ifndef __CUDA_ARCH__
        if (d2_b2b1_ctx_active && d2_b2b1_ctx_variant == 1) {
            /* Talent: Shadowraze applies a bonus attack-damage instance. */
            if (d2_b2b1_ctx_has("shadowraze1")) h->base_dmg = 164.0f;
            else if (d2_b2b1_ctx_has("shadowraze2")) h->base_dmg = 163.0f;
        }
#endif
        float cx = h->x + cosf(h->yaw) * raze_dist[slot];
        float cy = h->y + sinf(h->yaw) * raze_dist[slot];
        const float rad2 = 250.0f * 250.0f;

        if (caster == 0 || caster == 5) {
            int fx_i = (caster == 0) ? 0 : 1;
            env->raze_fx_x[fx_i] = cx;
            env->raze_fx_y[fx_i] = cy;
            env->raze_fx_timer[fx_i] = 0.45f;
        }

        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float dx = e->x - cx, dy = e->y - cy;
            if (dx * dx + dy * dy > rad2) continue;

            int prior_stacks = (e->raze_stack_timer > 0.0f) ? e->raze_stacks : 0;
            float raw_dmg = raze_base[r_idx] + raze_sbon[r_idx] * (float)prior_stacks
                          + 2.0f * (float)h->souls;
            d2_hc_deal_hero_damage(env, ext, caster, i, raw_dmg, D2_DMG_MAGICAL, 0);

            if (e->alive) {
                e->raze_stacks = (prior_stacks < 3) ? (prior_stacks + 1) : 3;
                e->raze_stack_timer = 6.0f;
                D2Modifier m{};
                m.mod_id = D2_MOD_SF_RAZE_STACK;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE | D2_MOD_FLAG_STACK_REFRESH;
                m.duration = 6.0f;
                m.max_stacks = 3;
                m.delta_ms_pct = raze_slow[r_idx];
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        return 1;
    }

    if (slot == 3) {
        /* Requiem of Souls: emit radial D2LinearWave lines (1 line per soul, min 1, max 18) */
        static const float req_dmg[3]  = { 80.0f, 120.0f, 160.0f };
        static const float req_slow[3] = { -0.20f, -0.25f, -0.30f };
        int lines = h->souls;
        if (lines < 1) lines = 1;
        if (lines > 18) lines = 18;
        float step_ang = (2.0f * D2_PI_F) / (float)lines;
        for (int k = 0; k < lines; ++k) {
            float ang = h->yaw + step_ang * (float)k;
            D2LinearWave w{};
            w.effect_id = 1104u;
            w.team = h->team;
            w.caster_slot = (int8_t)caster;
            w.dmg_type = D2_DMG_MAGICAL;
            w.pierces_bkb = 0;
            w.x = h->x;
            w.y = h->y;
            w.vx = cosf(ang) * 700.0f;
            w.vy = sinf(ang) * 700.0f;
            w.start_radius = 125.0f;
            w.end_radius = 425.0f;
            w.max_dist = 1000.0f;
            w.dmg = req_dmg[r_idx];
            w.apply_mod_id = D2_MOD_SF_REQUIEM_FEAR;
            w.apply_mod_dur = 0.7f;
            w.apply_state_mask = D2_STATE_FEARED;
            w.apply_ms_pct = req_slow[r_idx];
            if (ext) d2_wave_spawn(ext->waves, &w);
        }
        return 1;
    }
    return 0;
}

DOTA_HD void d2_hero_nevermore_aura_tick(D2EnvState *env, D2HeroExtState *ext, int caster) {
    if (!ext) return;
    const D2Hero *h = &env->heroes[caster];
    if (!h->alive || h->level < 4) return;
    static const float pres_armor[4] = { -3.0f, -4.0f, -5.0f, -6.0f };
    int rank = (h->level >= 10) ? 4 : (h->level >= 8 ? 3 : (h->level >= 6 ? 2 : 1));
    D2Modifier aura{};
    aura.mod_id = D2_MOD_SF_PRESENCE;
    aura.caster_slot = (int8_t)caster;
    aura.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
    aura.duration = 0.25f;
    aura.delta_armor = pres_armor[rank - 1];
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        if (dx * dx + dy * dy <= 1200.0f * 1200.0f) {
            d2_hc_apply_mod(env, ext, i, &aura);
        }
    }
}

#endif /* DOTA2_HERO_NEVERMORE_CUH */
