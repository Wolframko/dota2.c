#ifndef DOTA2_HERO_OBSIDIAN_DESTROYER_CUH
#define DOTA2_HERO_OBSIDIAN_DESTROYER_CUH

#include "hero_common.cuh"

/*
 * Outworld Destroyer (npc_dota_hero_obsidian_destroyer, hero_id = 76) -
 * clean-room Patch 7.42 numeric kit:
 *   Q Arcane Orb: 450 range attack modifier, costs 20% current mana, deals
 *       9/10/11/12% of current mana as pure bonus damage,
 *       4.5/3/1.5/0s CD, 0s cast point.
 *   W Astral Imprisonment: 650 range, 1.75/2.5/3.25/4s banish
 *       (INVULN | STUNNED), steals 16/19/22/25% of target max mana for
 *       30/40/50/60s, delayed 90/180/270/360 magic AoE damage D2Thinker,
 *       18/16/14/12s CD, 150 mana, 0.3s cast point.
 *   E Essence Flux: passive 30% PRD chance to restore 40% max mana on spell
 *       cast (25% on attack).
 *   R Sanity's Eclipse: 700 range point, 500/525/550 radius, 180/270/360
 *       magic + 35% of (caster max mana - target max mana) clamped >= 0,
 *       140/130/120s CD, 200/300/400 mana, 0.25s cast point.
 */

#define D2_MOD_OD_ARCANE_ORB_PASSIVE 57401u
#define D2_MOD_OD_ASTRAL_PRISON 57402u
#define D2_MOD_OD_EQUILIBRIUM 57403u
#define D2_FX_OD_ASTRAL_IMPRISONMENT 57410u

DOTA_HD int d2_hero_obsidian_destroyer_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_obsidian_destroyer_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_obsidian_destroyer_arcane_orb_mana_cost_pct(void) {
    return 0.20f;
}

DOTA_HD float d2_hero_obsidian_destroyer_arcane_orb_damage_pct(int rank) {
    static const float v[4] = { 0.09f, 0.10f, 0.11f, 0.12f };
    return v[d2_hero_obsidian_destroyer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_obsidian_destroyer_arcane_orb_bonus(int rank,
                                                          float current_mana) {
    if (current_mana < 0.0f) current_mana = 0.0f;
    return current_mana * d2_hero_obsidian_destroyer_arcane_orb_damage_pct(rank);
}

DOTA_HD float d2_hero_obsidian_destroyer_arcane_orb_range(void) {
    return 450.0f;
}

DOTA_HD float d2_hero_obsidian_destroyer_astral_imprisonment_damage(int rank) {
    static const float v[4] = { 90.0f, 180.0f, 270.0f, 360.0f };
    return v[d2_hero_obsidian_destroyer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_obsidian_destroyer_astral_imprisonment_duration(int rank) {
    static const float v[4] = { 1.75f, 2.5f, 3.25f, 4.0f };
    return v[d2_hero_obsidian_destroyer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_obsidian_destroyer_astral_imprisonment_mana_steal_pct(int rank) {
    static const float v[4] = { 0.16f, 0.19f, 0.22f, 0.25f };
    return v[d2_hero_obsidian_destroyer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_obsidian_destroyer_astral_imprisonment_range(void) {
    return 650.0f;
}

DOTA_HD float d2_hero_obsidian_destroyer_astral_imprisonment_radius(void) {
    return 300.0f;
}

DOTA_HD float d2_hero_obsidian_destroyer_essence_flux_chance(void) {
    return 0.30f;
}

DOTA_HD float d2_hero_obsidian_destroyer_essence_flux_restore_pct(int from_attack) {
    return from_attack ? 0.25f : 0.40f;
}

DOTA_HD float d2_hero_obsidian_destroyer_essence_flux_restore_amount(
    const D2EnvState *env, int caster, int from_attack) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    return env->heroes[caster].max_mp *
           d2_hero_obsidian_destroyer_essence_flux_restore_pct(from_attack);
}

DOTA_HD int d2_hero_obsidian_destroyer_essence_flux_proc(D2EnvState *env,
                                                         D2HeroExtState *ext,
                                                         int caster,
                                                         int from_attack) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0;
    if (!d2_prd_roll(d2_hero_obsidian_destroyer_essence_flux_chance(),
                     &ext->prd_streak[caster][2], &env->rng_state)) {
        return 0;
    }
    float restore = d2_hero_obsidian_destroyer_essence_flux_restore_amount(
        env, caster, from_attack);
    h->mp += restore;
    if (h->mp > h->max_mp) h->mp = h->max_mp;
    return 1;
}

DOTA_HD float d2_hero_obsidian_destroyer_sanity_eclipse_base_damage(int rank) {
    static const float v[3] = { 180.0f, 270.0f, 360.0f };
    return v[d2_hero_obsidian_destroyer_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_obsidian_destroyer_sanity_eclipse_radius(int rank) {
    static const float v[3] = { 500.0f, 525.0f, 550.0f };
    return v[d2_hero_obsidian_destroyer_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_obsidian_destroyer_sanity_eclipse_multiplier(void) {
    return 0.35f;
}

DOTA_HD float d2_hero_obsidian_destroyer_sanity_eclipse_damage(
    int rank, float caster_max_mana, float target_max_mana) {
    float diff = caster_max_mana - target_max_mana;
    if (diff < 0.0f) diff = 0.0f;
    return d2_hero_obsidian_destroyer_sanity_eclipse_base_damage(rank)
         + d2_hero_obsidian_destroyer_sanity_eclipse_multiplier() * diff;
}

/*
 * Arcane Orb attack: physical attack damage plus pure bonus damage equal to
 * 9/10/11/12% of caster's current mana. Writes bonus to *out_bonus if non-null.
 */
DOTA_HD int d2_hero_obsidian_destroyer_arcane_orb_attack(
    D2EnvState *env, D2HeroExtState *ext, int caster, int target,
    float attack_dmg, float *out_bonus) {
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES || target == caster) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 0);
    if (rank <= 0) return 0;
    rank = d2_hero_obsidian_destroyer_clamp4(rank);
    float bonus = d2_hero_obsidian_destroyer_arcane_orb_bonus(rank, h->mp);
    if (out_bonus) *out_bonus = bonus;
    if (attack_dmg > 0.0f) {
        d2_hc_deal_hero_damage(env, ext, caster, target, attack_dmg,
                               D2_DMG_PHYSICAL, 0);
    }
    if (bonus > 0.0f && t->alive) {
        d2_hc_deal_hero_damage(env, ext, caster, target, bonus,
                               D2_DMG_PURE, 0);
    }
    return 1;
}

DOTA_HD int d2_hero_obsidian_destroyer_cast(D2EnvState *env,
                                            D2HeroExtState *ext,
                                            const D2MapData *map, int caster,
                                            int slot, float tx, float ty,
                                            int target_idx) {
    (void)map;
    if (!env) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q: Arcane Orb passive attack-modifier marker. */
        if (!ext) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_OD_ARCANE_ORB_PASSIVE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.stacks = 1;
        m.max_stacks = 1;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 1) {
        /* W: Astral Imprisonment - banish + delayed AoE magic thinker. */
        int r4 = d2_hero_obsidian_destroyer_clamp4(rank);
        int tgt = -1;
        float maxr = d2_hero_obsidian_destroyer_astral_imprisonment_range();
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster) {
            D2Hero *cand = &env->heroes[target_idx];
            if (cand->alive && cand->max_hp > 0.0f) {
                float dx = cand->x - h->x, dy = cand->y - h->y;
                if (dx * dx + dy * dy <= maxr * maxr) tgt = target_idx;
            }
        }
        if (tgt < 0) {
            float best = maxr * maxr;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                    e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; tgt = i; }
            }
        }
        if (tgt < 0) return 0;
        if (!ext) return 0;
        D2Hero *t = &env->heroes[tgt];
        float prison_dur =
            d2_hero_obsidian_destroyer_astral_imprisonment_duration(r4);
        D2Modifier prison{};
        prison.mod_id = D2_MOD_OD_ASTRAL_PRISON;
        prison.caster_slot = (int8_t)caster;
        prison.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        prison.duration = prison_dur;
        prison.state_mask = D2_STATE_INVULN | D2_STATE_STUNNED;
        d2_hc_apply_mod(env, ext, tgt, &prison);

        /* Steal a percentage of the target's max mana capacity. */
        float steal = t->max_mp *
            d2_hero_obsidian_destroyer_astral_imprisonment_mana_steal_pct(r4);
        if (steal > 0.0f) {
            t->max_mp -= steal;
            if (t->max_mp < 0.0f) t->max_mp = 0.0f;
            if (t->mp > t->max_mp) t->mp = t->max_mp;
            h->max_mp += steal;
            h->mp += steal;
            if (h->mp > h->max_mp) h->mp = h->max_mp;
        }

        D2Thinker th{};
        th.effect_id = D2_FX_OD_ASTRAL_IMPRISONMENT;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0u;
        th.x = t->x;
        th.y = t->y;
        th.radius = d2_hero_obsidian_destroyer_astral_imprisonment_radius();
        th.delay = prison_dur + 0.05f;
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = d2_hero_obsidian_destroyer_astral_imprisonment_damage(r4);
        th.apply_mod_id = 0u;
        th.apply_mod_dur = 0.0f;
        th.apply_state_mask = 0u;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);
        return 1;
    }

    if (slot == 2) {
        /* E: Essence Flux passive marker (procs via helper). */
        if (!ext) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_OD_EQUILIBRIUM;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.stacks = 1;
        m.max_stacks = 1;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    /* slot == 3: Sanity's Eclipse - AoE max-mana-diff magical nuke. */
    int r3 = d2_hero_obsidian_destroyer_clamp3(rank);
    float cx = tx, cy = ty;
    float dx = cx - h->x, dy = cy - h->y;
    float d = sqrtf(dx * dx + dy * dy);
    if (d > 700.0f && d > 1e-4f) {
        cx = h->x + dx / d * 700.0f;
        cy = h->y + dy / d * 700.0f;
    }
    float rad = d2_hero_obsidian_destroyer_sanity_eclipse_radius(r3);
    float r2 = rad * rad;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float ex = e->x - cx, ey = e->y - cy;
        if (ex * ex + ey * ey > r2) continue;
        float raw = d2_hero_obsidian_destroyer_sanity_eclipse_damage(
            r3, h->max_mp, e->max_mp);
        d2_hc_deal_hero_damage(env, ext, caster, i, raw, D2_DMG_MAGICAL, 0);
    }
    return 1;
}

#endif /* DOTA2_HERO_OBSIDIAN_DESTROYER_CUH */
