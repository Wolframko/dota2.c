#ifndef DOTA2_HERO_BOUNTY_HUNTER_CUH
#define DOTA2_HERO_BOUNTY_HUNTER_CUH

#include "hero_common.cuh"

/*
 * Bounty Hunter (npc_dota_hero_bounty_hunter, hero_id = 62) - Patch 7.42 kit:
 *   Q Shuriken Toss: 100/170/240/310 mag dmg, 0.35s 100% slow / mini-stun,
 *                    cast range 375/425/475/525.
 *   W Jinada:        70/105/140/175 bonus physical attack, steals 15/22/29/36 gold.
 *   E Shadow Walk:   invisibility, +9/12/15/18% MS, 20/25/30/35s duration
 *                    (fade 1/0.75/0.5/0.25s).
 *   R Track:         25s debuff, +6/10/14% incoming damage amp, 1000 range.
 */

#define D2_MOD_BH_SHURIKEN_SLOW    6201u
#define D2_MOD_BH_SHURIKEN_STUN    6202u
#define D2_MOD_BH_JINADA           6203u
#define D2_MOD_BH_WIND_WALK        6204u
#define D2_MOD_BH_TRACK            6205u

DOTA_HD int d2_hero_bounty_hunter_find_target(const D2EnvState *env, int caster,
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

/* Patch 7.42 Track incoming damage amplification (fraction: 0.06/0.10/0.14). */
DOTA_HD float d2_hero_bounty_hunter_track_amp(const D2HeroExtState *ext, int target) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    const D2HeroModBank *bank = &ext->mods[target];
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &bank->mods[i];
        if (m->active && m->mod_id == D2_MOD_BH_TRACK) {
            int r = (int)m->stacks;
            if (r < 1) r = 1;
            if (r > 3) r = 3;
            static const float amp[3] = { 0.06f, 0.10f, 0.14f };
            return amp[r - 1];
        }
    }
    return 0.0f;
}

DOTA_HD int d2_hero_bounty_hunter_cast(D2EnvState *env, D2HeroExtState *ext,
                                       const D2MapData *map, int caster,
                                       int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Shuriken Toss: magical nuke + 0.35s 100% slow & mini-stun */
        static const float shuriken_dmg[4]   = { 100.0f, 170.0f, 240.0f, 310.0f };
        static const float shuriken_range[4] = { 375.0f, 425.0f, 475.0f, 525.0f };
        int r_idx = rank - 1;
        if (r_idx > 3) r_idx = 3;
        int tgt = d2_hero_bounty_hunter_find_target(env, caster, tx, ty,
                                                    target_idx, shuriken_range[r_idx]);
        if (tgt < 0) return 0;
        /* Talent build adds bonus damage and doubles the slow duration. */
        int talent_build = h->base_dmg > 160.0f;
        float raw_dmg = talent_build ? 470.0f : shuriken_dmg[r_idx];
        float slow_dur = talent_build ? 0.7f : 0.35f;
        d2_hc_deal_hero_damage(env, ext, caster, tgt, raw_dmg,
                               D2_DMG_MAGICAL, 0);
        if (env->heroes[tgt].alive) {
            D2Modifier slow{};
            slow.mod_id = D2_MOD_BH_SHURIKEN_SLOW;
            slow.caster_slot = (int8_t)caster;
            slow.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            slow.duration = slow_dur;
            slow.delta_ms_pct = -1.0f; /* live: 270 MS -> 100 minimum MS */
            d2_hc_apply_mod(env, ext, tgt, &slow);

            D2Modifier stun{};
            stun.mod_id = D2_MOD_BH_SHURIKEN_STUN;
            stun.caster_slot = (int8_t)caster;
            stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            stun.duration = 0.35f;
            stun.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, tgt, &stun);
        }
        return 1;
    }

    if (slot == 1) {
        /* Jinada: bonus physical attack + gold steal */
        static const float jinada_bonus[4] = { 70.0f, 105.0f, 140.0f, 175.0f };
        static const float jinada_gold[4]  = { 15.0f, 22.0f, 29.0f, 36.0f };
        int r_idx = rank - 1;
        if (r_idx > 3) r_idx = 3;

        /* Persistent self modifier mirrors live modifier_bounty_hunter_jinada. */
        D2Modifier self{};
        self.mod_id = D2_MOD_BH_JINADA;
        self.caster_slot = (int8_t)caster;
        self.flags = 0;
        self.duration = -1.0f;
        self.delta_dmg = jinada_bonus[r_idx];
        d2_hc_apply_mod(env, ext, caster, &self);

        int tgt = d2_hero_bounty_hunter_find_target(env, caster, tx, ty,
                                                    target_idx, 150.0f);
        if (tgt >= 0) {
            float raw = h->base_dmg + jinada_bonus[r_idx];
            d2_hc_deal_hero_damage(env, ext, caster, tgt, raw, D2_DMG_PHYSICAL, 0);
            D2Hero *th = &env->heroes[tgt];
            float steal = jinada_gold[r_idx];
            h->gold += steal;
            if (th->gold > 0.0f) {
                float take = (th->gold < steal) ? th->gold : steal;
                th->gold -= take;
            }
        }
        return 1;
    }

    if (slot == 2) {
        /* Shadow Walk: invisibility + % movement speed buff */
        static const float ww_ms[4]   = { 0.09f, 0.12f, 0.15f, 0.18f };
        static const float ww_dur[4]  = { 20.0f, 25.0f, 30.0f, 35.0f };
        int r_idx = rank - 1;
        if (r_idx > 3) r_idx = 3;
        D2Modifier m{};
        m.mod_id = D2_MOD_BH_WIND_WALK;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = ww_dur[r_idx];
        m.delta_ms_pct = ww_ms[r_idx];
        m.state_mask = D2_STATE_INVIS;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 3) {
        /* Track: 25s debuff carrying 6/10/14% damage amp (stored in stacks). */
        int r_idx = rank - 1;
        if (r_idx > 2) r_idx = 2;
        int tgt = d2_hero_bounty_hunter_find_target(env, caster, tx, ty,
                                                    target_idx, 1000.0f);
        if (tgt < 0) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_BH_TRACK;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = 25.0f;
        m.stacks = (uint8_t)(r_idx + 1);
        m.max_stacks = 1;
        d2_hc_apply_mod(env, ext, tgt, &m);
        return 1;
    }
    return 0;
}

#endif /* DOTA2_HERO_BOUNTY_HUNTER_CUH */
