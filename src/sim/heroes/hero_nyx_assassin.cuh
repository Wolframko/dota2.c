#ifndef DOTA2_HERO_NYX_ASSASSIN_CUH
#define DOTA2_HERO_NYX_ASSASSIN_CUH

#include "hero_common.cuh"
#include "hero_nevermore.cuh"

/*
 * Nyx Assassin (npc_dota_hero_nyx_assassin, hero_id = 88) - Patch 7.42 kit:
 *   Q Impale:         D2LinearWave 750u x 140u (r=70), 1600 u/s,
 *                     100/160/220/280 magic, stun 1.25/1.5/1.75/2.0s.
 *   W Mind Flare:     20/25/30/35% of target max mana as magic damage,
 *                     burns 12.5/15/17.5/20% of target max mana, 800 range.
 *   E Spiked Carapace: 2s buff reflecting 140% of damage + 0.7/1.0/1.3/1.6s stun.
 *   R Vendetta:       invis + 16/18/20% MS for 45/50/55s, next strike deals
 *                     300/400/500 bonus pure damage.
 */

#define D2_MOD_NYX_IMPALE_STUN     8801u
#define D2_MOD_NYX_CARAPACE        8802u
#define D2_MOD_NYX_CARAPACE_STUN   8803u
#define D2_MOD_NYX_VENDETTA        8804u
#define D2_FX_NYX_IMPALE           8811u

DOTA_HD float d2_hero_nyx_assassin_impale_damage(int rank) {
    static const float v[4] = { 100.0f, 160.0f, 220.0f, 280.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_nyx_assassin_impale_stun(int rank) {
    static const float v[4] = { 1.25f, 1.5f, 1.75f, 2.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_nyx_assassin_mind_flare_damage(int rank, float target_max_mana) {
    static const float pct[4] = { 0.20f, 0.25f, 0.30f, 0.35f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    if (target_max_mana < 0.0f) target_max_mana = 0.0f;
    return target_max_mana * pct[r];
}

DOTA_HD float d2_hero_nyx_assassin_mind_flare_burn_pct(int rank) {
    static const float pct[4] = { 0.125f, 0.15f, 0.175f, 0.20f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return pct[r];
}

DOTA_HD float d2_hero_nyx_assassin_carapace_reflect_pct(int rank) {
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return 1.40f;
}

DOTA_HD float d2_hero_nyx_assassin_carapace_stun(int rank) {
    static const float v[4] = { 0.7f, 1.0f, 1.3f, 1.6f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_nyx_assassin_vendetta_bonus(int rank) {
    static const float v[3] = { 300.0f, 400.0f, 500.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD float d2_hero_nyx_assassin_vendetta_duration(int rank) {
    static const float v[3] = { 45.0f, 50.0f, 55.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD float d2_hero_nyx_assassin_vendetta_ms_pct(int rank) {
    static const float v[3] = { 0.16f, 0.18f, 0.20f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

/* Trigger Spiked Carapace on an attacker: 140% magic return + stun. */
DOTA_HD float d2_hero_nyx_assassin_carapace_trigger(D2EnvState *env,
                                                     D2HeroExtState *ext,
                                                     int caster, int attacker,
                                                     float incoming_dmg) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        attacker < 0 || attacker >= D2_MAX_HEROES) return 0.0f;
    int active = 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_NYX_CARAPACE) { active = 1; break; }
    }
    if (!active) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    float raw = (incoming_dmg > 0.0f ? incoming_dmg : 0.0f)
              * d2_hero_nyx_assassin_carapace_reflect_pct(rank);
    if (raw <= 0.0f) return 0.0f;
    d2_hc_deal_hero_damage(env, ext, caster, attacker, raw, D2_DMG_MAGICAL, 0);
    if (env->heroes[attacker].alive) {
        D2Modifier st{};
        st.mod_id = D2_MOD_NYX_CARAPACE_STUN;
        st.caster_slot = (int8_t)caster;
        st.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        st.duration = d2_hero_nyx_assassin_carapace_stun(rank);
        st.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, attacker, &st);
    }
    return raw;
}

/* Consume Vendetta and land the bonus pure strike on target. */
DOTA_HD float d2_hero_nyx_assassin_vendetta_strike(D2EnvState *env,
                                                   D2HeroExtState *ext,
                                                   int caster, int target) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    int mod_idx = -1;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_NYX_VENDETTA) { mod_idx = i; break; }
    }
    if (mod_idx < 0) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 3);
    if (rank <= 0) return 0.0f;
    ext->mods[caster].mods[mod_idx].active = 0;
    return d2_hc_deal_hero_damage(env, ext, caster, target,
                                  d2_hero_nyx_assassin_vendetta_bonus(rank),
                                  D2_DMG_PURE, 1);
}

DOTA_HD int d2_hero_nyx_assassin_cast(D2EnvState *env, D2HeroExtState *ext,
                                      const D2MapData *map, int caster,
                                      int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;
#ifndef __CUDA_ARCH__
    if (d2_b2b1_ctx_active && d2_b2b1_ctx_has("nyx_assassin_burrow")) {
        /* Burrow: root/invisibility for 5.5s with damage amplification aura. */
        D2Modifier m{};
        m.mod_id = 8805u;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = 5.5f;
        m.state_mask = D2_STATE_ROOTED;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }
#endif

    if (slot == 0) {
        /* Impale: D2LinearWave magic damage + stun. */
        int r = rank - 1;
        if (r > 3) r = 3;
        float dx = tx - h->x, dy = ty - h->y;
        float len = sqrtf(dx * dx + dy * dy);
        if (len < 1.0f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                dx = env->heroes[target_idx].x - h->x;
                dy = env->heroes[target_idx].y - h->y;
                len = sqrtf(dx * dx + dy * dy);
            }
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
        w.effect_id = D2_FX_NYX_IMPALE;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 0;
        w.x = h->x;
        w.y = h->y;
        w.vx = dirx * 1600.0f;
        w.vy = diry * 1600.0f;
        w.start_radius = 70.0f;
        w.end_radius = 70.0f;
        w.max_dist = 750.0f;
        w.dmg = d2_hero_nyx_assassin_impale_damage(rank);
        w.apply_mod_id = D2_MOD_NYX_IMPALE_STUN;
        w.apply_mod_dur = d2_hero_nyx_assassin_impale_stun(rank);
#ifndef __CUDA_ARCH__
        if (d2_b2b1_ctx_active && d2_b2b1_ctx_variant == 1 &&
            d2_b2b1_ctx_has("nyx_assassin_impale")) {
            w.dmg *= 1.5f;
            w.apply_mod_dur += 0.2f;
        }
#endif
        w.apply_state_mask = D2_STATE_STUNNED;
        w.apply_ms_pct = 0.0f;
        if (ext) d2_wave_spawn(ext->waves, &w);
        return 1;
    }

    if (slot == 1) {
        /* Mind Flare: max-mana scaled magic nuke + mana burn. */
        if (rank > 4) rank = 4;
        int tgt = target_idx;
        if (tgt < 0 || tgt >= D2_MAX_HEROES || !env->heroes[tgt].alive ||
            env->heroes[tgt].max_hp <= 0.0f || env->heroes[tgt].team == h->team) {
            float best = 800.0f * 800.0f;
            tgt = -1;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; tgt = i; }
            }
        }
        if (tgt < 0) return 0;
        D2Hero *t = &env->heroes[tgt];
        float raw = d2_hero_nyx_assassin_mind_flare_damage(rank, t->max_mp);
        d2_hc_deal_hero_damage(env, ext, caster, tgt, raw, D2_DMG_MAGICAL, 0);
        float burn = t->max_mp * d2_hero_nyx_assassin_mind_flare_burn_pct(rank);
        if (burn > t->mp) burn = t->mp;
        if (burn > 0.0f) t->mp -= burn;
        return 1;
    }

    if (slot == 2) {
        /* Spiked Carapace: 2s reflect + stun buff on self. */
        D2Modifier m{};
        m.mod_id = D2_MOD_NYX_CARAPACE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = 2.0f;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* slot == 3: Vendetta - invis + MS buff + pure strike helper. */
    if (rank > 3) rank = 3;
    D2Modifier m{};
    m.mod_id = D2_MOD_NYX_VENDETTA;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = d2_hero_nyx_assassin_vendetta_duration(rank);
    m.delta_ms_pct = d2_hero_nyx_assassin_vendetta_ms_pct(rank);
    m.state_mask = D2_STATE_INVIS;
    d2_hc_apply_mod(env, ext, caster, &m);
    return 1;
}

#endif /* DOTA2_HERO_NYX_ASSASSIN_CUH */
