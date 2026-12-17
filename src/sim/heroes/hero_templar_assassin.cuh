#ifndef DOTA2_HERO_TEMPLAR_ASSASSIN_CUH
#define DOTA2_HERO_TEMPLAR_ASSASSIN_CUH

#include "hero_common.cuh"

/*
 * Templar Assassin (npc_dota_hero_templar_assassin, hero_id = 46) — Patch 7.42:
 *   Q Refraction: 3/4/5/6 instances, each 30 damage barrier and +15/30/45/60
 *       bonus attack damage, 17s duration, 14s CD, 95 mana.
 *   W Meld: invisibility until next attack; strike deals +50/100/150/200
 *       bonus physical damage and applies -2/-4/-6/-8 armor for 6s,
 *       11/9/7/5s CD, 35/40/45/50 mana.
 *   E Psi Blades: +50/100/150/200 attack range, spills 70/80/90/100% of
 *       attack damage as pure damage in a 90u wide, 400/500/600/700u line.
 *   R Psionic Trap: 400 radius, 5s duration, 0.5s ticks, 200/300/400 trap
 *       damage (100/150/200 per tick) + 50% MS slow; 11/8/5s CD, 15 mana.
 */

#define D2_MOD_TA_REFRACTION_DAMAGE    4601u
#define D2_MOD_TA_REFRACTION_ABSORB    4602u
#define D2_MOD_TA_MELD                 4603u
#define D2_MOD_TA_MELD_ARMOR           4604u
#define D2_MOD_TA_PSI_BLADES           4605u
#define D2_MOD_TA_TRAP_SLOW            4606u
#define D2_FX_TA_PSIONIC_TRAP          4610u

DOTA_HD int d2_hero_ta_instances(int rank) {
    static const int v[4] = { 3, 4, 5, 6 };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_ta_refraction_bonus_damage(int rank) {
    static const float v[4] = { 15.0f, 30.0f, 45.0f, 60.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_ta_refraction_shield_per_instance(void) { return 30.0f; }

DOTA_HD float d2_hero_ta_refraction_absorb(int rank) {
    return (float)d2_hero_ta_instances(rank) * d2_hero_ta_refraction_shield_per_instance();
}

DOTA_HD float d2_hero_ta_refraction_duration(void) { return 17.0f; }

DOTA_HD float d2_hero_ta_meld_bonus_damage(int rank) {
    static const float v[4] = { 50.0f, 100.0f, 150.0f, 200.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_ta_meld_armor(int rank) {
    static const float v[4] = { -2.0f, -4.0f, -6.0f, -8.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_ta_meld_debuff_duration(void) { return 6.0f; }

DOTA_HD float d2_hero_ta_psi_blades_attack_range(int rank) {
    static const float v[4] = { 50.0f, 100.0f, 150.0f, 200.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_ta_psi_blades_spill_range(int rank) {
    static const float v[4] = { 400.0f, 500.0f, 600.0f, 700.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_ta_psi_blades_spill_pct(int rank) {
    static const float v[4] = { 0.70f, 0.80f, 0.90f, 1.00f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 3) r = 3;
    return v[r];
}

DOTA_HD float d2_hero_ta_psi_blades_width(void) { return 90.0f; }

DOTA_HD float d2_hero_ta_trap_bonus_damage(int rank) {
    static const float v[3] = { 200.0f, 300.0f, 400.0f };
    int r = rank - 1;
    if (r < 0) r = 0;
    if (r > 2) r = 2;
    return v[r];
}

DOTA_HD float d2_hero_ta_trap_tick_damage(int rank) {
    return d2_hero_ta_trap_bonus_damage(rank) * 0.5f;
}

DOTA_HD float d2_hero_ta_trap_radius(void) { return 400.0f; }
DOTA_HD float d2_hero_ta_trap_duration(void) { return 5.0f; }
DOTA_HD float d2_hero_ta_trap_slow_max(void) { return 0.50f; }
DOTA_HD float d2_hero_ta_trap_slow_min(void) { return 0.20f; }

/*
 * Refraction barrier hit: one instance absorbs a whole damage instance
 * (all damage of that hit) and consumes one charge from both barriers.
 * Returns remaining incoming damage after absorption (0 if absorbed).
 */
DOTA_HD float d2_hero_ta_refraction_absorb_hit(D2HeroExtState *ext, int target,
                                               float incoming) {
    if (!ext || target < 0 || target >= D2_MAX_HEROES || incoming <= 0.0f) return incoming;
    D2Modifier *absorb = 0;
    D2Modifier *dmg = 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[target].mods[i];
        if (!m->active) continue;
        if (m->mod_id == D2_MOD_TA_REFRACTION_ABSORB) absorb = m;
        if (m->mod_id == D2_MOD_TA_REFRACTION_DAMAGE) dmg = m;
    }
    if (!absorb) return incoming;
    if (absorb->stacks > 1) absorb->stacks = (uint8_t)(absorb->stacks - 1u);
    else absorb->active = 0;
    if (dmg) {
        if (dmg->stacks > 1) dmg->stacks = (uint8_t)(dmg->stacks - 1u);
        else dmg->active = 0;
    }
    return 0.0f;
}

/* Meld attack: consumes invisibility, deals bonus physical, applies -armor. */
DOTA_HD float d2_hero_ta_meld_strike(D2EnvState *env, D2HeroExtState *ext,
                                     int caster, int target, float base_attack_damage) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0.0f;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 1);
    if (rank <= 0) return 0.0f;
    int meld_active = 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_TA_MELD) {
            m->active = 0;
            meld_active = 1;
        }
    }
    if (!meld_active) return 0.0f;
    float bonus = d2_hero_ta_meld_bonus_damage(rank);
    float raw = (base_attack_damage > 0.0f ? base_attack_damage : 0.0f) + bonus;
    d2_hc_deal_hero_damage(env, ext, caster, target, raw, D2_DMG_PHYSICAL, 0);
    if (t->alive) {
        D2Modifier armor{};
        armor.mod_id = D2_MOD_TA_MELD_ARMOR;
        armor.caster_slot = (int8_t)caster;
        armor.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        armor.duration = d2_hero_ta_meld_debuff_duration();
        armor.delta_armor = d2_hero_ta_meld_armor(rank);
        d2_hc_apply_mod(env, ext, target, &armor);
    }
    return raw;
}

/*
 * Psi Blades spill: pure damage equal to spill_pct * attack_damage to every
 * other enemy in a 90u wide line extending behind primary target up to
 * the rank's spill range from Templar Assassin. Returns total raw spill.
 */
DOTA_HD float d2_hero_ta_psi_blades_spill(D2EnvState *env, D2HeroExtState *ext,
                                          int caster, int primary_target,
                                          float attack_damage) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0.0f;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive || attack_damage <= 0.0f) return 0.0f;
    if (primary_target < 0 || primary_target >= D2_MAX_HEROES) return 0.0f;
    D2Hero *pt = &env->heroes[primary_target];
    if (!pt->alive || pt->max_hp <= 0.0f || pt->team == h->team) return 0.0f;
    int rank = d2_hc_ability_rank(env, ext, caster, 2);
    if (rank <= 0) return 0.0f;
    float dx = pt->x - h->x, dy = pt->y - h->y;
    float d = sqrtf(dx * dx + dy * dy);
    float ux = cosf(h->yaw), uy = sinf(h->yaw);
    if (d > 1e-4f) { ux = dx / d; uy = dy / d; }
    float primary_fwd = dx * ux + dy * uy;
    float spill_range = d2_hero_ta_psi_blades_spill_range(rank);
    float half_w = d2_hero_ta_psi_blades_width() * 0.5f;
    float raw = attack_damage * d2_hero_ta_psi_blades_spill_pct(rank);
    float total_raw = 0.0f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == caster || i == primary_target) continue;
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float ex = e->x - h->x, ey = e->y - h->y;
        float fwd = ex * ux + ey * uy;
        float lat = fabsf(-ex * uy + ey * ux);
        if (fwd <= primary_fwd) continue;
        if (fwd > spill_range) continue;
        if (lat > half_w) continue;
        total_raw += raw;
        d2_hc_deal_hero_damage(env, ext, caster, i, raw, D2_DMG_PURE, 0);
    }
    return total_raw;
}

DOTA_HD int d2_hero_templar_assassin_cast(D2EnvState *env, D2HeroExtState *ext,
                                          const D2MapData *map, int caster,
                                          int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Refraction: damage barrier instances + bonus damage instances. */
        int inst = d2_hero_ta_instances(rank);
        D2Modifier dm{};
        dm.mod_id = D2_MOD_TA_REFRACTION_DAMAGE;
        dm.caster_slot = (int8_t)caster;
        dm.flags = 0;
        dm.duration = d2_hero_ta_refraction_duration();
        dm.stacks = (uint8_t)inst;
        dm.max_stacks = (uint8_t)inst;
        dm.delta_dmg = d2_hero_ta_refraction_bonus_damage(rank);
        d2_hc_apply_mod(env, ext, caster, &dm);

        D2Modifier ab{};
        ab.mod_id = D2_MOD_TA_REFRACTION_ABSORB;
        ab.caster_slot = (int8_t)caster;
        ab.flags = 0;
        ab.duration = d2_hero_ta_refraction_duration();
        ab.stacks = (uint8_t)inst;
        ab.max_stacks = (uint8_t)inst;
        ab.tick_interval = 0.0f;
        ab.dot_dmg = -d2_hero_ta_refraction_shield_per_instance();
        ab.dot_dmg_type = D2_DMG_MAGICAL;
        d2_hc_apply_mod(env, ext, caster, &ab);
        return 1;
    }

    if (slot == 1) {
        /* Meld: self invisibility + bonus damage, -armor on selected target. */
        D2Modifier mm{};
        mm.mod_id = D2_MOD_TA_MELD;
        mm.caster_slot = (int8_t)caster;
        mm.flags = 0;
        mm.duration = -1.0f;
        mm.delta_dmg = d2_hero_ta_meld_bonus_damage(rank);
        mm.state_mask = D2_STATE_INVIS;
        d2_hc_apply_mod(env, ext, caster, &mm);
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster && env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team != h->team) {
            D2Modifier armor{};
            armor.mod_id = D2_MOD_TA_MELD_ARMOR;
            armor.caster_slot = (int8_t)caster;
            armor.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            armor.duration = d2_hero_ta_meld_debuff_duration();
            armor.delta_armor = d2_hero_ta_meld_armor(rank);
            d2_hc_apply_mod(env, ext, target_idx, &armor);
        }
        return 1;
    }

    if (slot == 2) {
        /* Psi Blades passive marker + spill helper invocation on target. */
        D2Modifier pb{};
        pb.mod_id = D2_MOD_TA_PSI_BLADES;
        pb.caster_slot = (int8_t)caster;
        pb.flags = 0;
        pb.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &pb);
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster && env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f &&
            env->heroes[target_idx].team != h->team) {
            d2_hero_ta_psi_blades_spill(env, ext, caster, target_idx, h->base_dmg);
        }
        return 1;
    }

    /* slot == 3: Psionic Trap — periodic AoE magic DoT + MS slow thinker. */
    float px = tx, py = ty;
    if (px == 0.0f && py == 0.0f) {
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster && env->heroes[target_idx].alive) {
            px = env->heroes[target_idx].x;
            py = env->heroes[target_idx].y;
        } else {
            px = h->x;
            py = h->y;
        }
    }
    static const float cast_range[3] = { 1600.0f, 1800.0f, 2000.0f };
    if (rank > 3) rank = 3;
    float cr = cast_range[rank - 1];
    float cdx = px - h->x, cdy = py - h->y;
    float cd = sqrtf(cdx * cdx + cdy * cdy);
    if (cd > cr && cd > 1e-4f) {
        px = h->x + (cdx / cd) * cr;
        py = h->y + (cdy / cd) * cr;
    }
    D2Thinker t{};
    t.effect_id = D2_FX_TA_PSIONIC_TRAP;
    t.team = h->team;
    t.caster_slot = (int8_t)caster;
    t.dmg_type = D2_DMG_MAGICAL;
    t.pierces_bkb = 0;
    t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
    t.x = px;
    t.y = py;
    t.radius = d2_hero_ta_trap_radius();
    t.delay = 0.0f;
    t.duration = d2_hero_ta_trap_duration();
    t.interval = 0.5f;
    t.dmg = d2_hero_ta_trap_tick_damage(rank);
    t.apply_mod_id = D2_MOD_TA_TRAP_SLOW;
    t.apply_mod_dur = d2_hero_ta_trap_duration();
    t.apply_state_mask = 0u;
    t.apply_ms_pct = -d2_hero_ta_trap_slow_max();
    d2_thinker_spawn(ext->thinkers, &t);
    return 1;
}

#endif /* DOTA2_HERO_TEMPLAR_ASSASSIN_CUH */
