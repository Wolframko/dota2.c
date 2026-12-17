#ifndef DOTA2_HERO_VENGEFULSPIRIT_CUH
#define DOTA2_HERO_VENGEFULSPIRIT_CUH

#include "hero_common.cuh"

/*
 * Vengeful Spirit (npc_dota_hero_vengefulspirit, hero_id = 20) - Patch 7.42 kit:
 *   Q Magic Missile: 100/180/260/340 magical unit nuke, 1.2/1.4/1.6/1.8s stun,
 *      650 range, 1350 projectile speed, 14/13/12/11s CD, 90/95/100/105 mana.
 *   W Wave of Terror: linear magical wave 60/80/100/120, 2000 u/s, 1400 range,
 *      325 width, -3/-4/-5/-6 armor for 8s, 16/14/12/10s CD, 50 mana.
 *   E Vengeance Aura: passive 1200 radius, +10/15/20/25% base damage to allies
 *      (self multiplier +25%), 25 mana.
 *   R Nether Swap: 150/300/450 magical BKB-piercing swap, 10s self barrier,
 *      850/975/1100 range, 46/38/30s CD, 100/150/200 mana.
 */

#define D2_MOD_VENGEFULSPIRIT_MAGIC_MISSILE_STUN  20001u
#define D2_MOD_VENGEFULSPIRIT_WAVE_OF_TERROR      20002u
#define D2_MOD_VENGEFULSPIRIT_VENGEANCE_AURA      20003u
#define D2_MOD_VENGEFULSPIRIT_VENGEANCE_AURA_BUFF 20004u
#define D2_MOD_VENGEFULSPIRIT_NETHER_SWAP         20005u
#define D2_FX_VENGEFULSPIRIT_WAVE_OF_TERROR       20010u
#define D2_FX_VS_WAVE_OF_TERROR                   20010u

/* Short prefix aliases for dispatch/tests that use the VS abbreviation. */
#define D2_MOD_VS_MAGIC_MISSILE_STUN D2_MOD_VENGEFULSPIRIT_MAGIC_MISSILE_STUN
#define D2_MOD_VS_MAGIC_MISSILE      D2_MOD_VENGEFULSPIRIT_MAGIC_MISSILE_STUN
#define D2_MOD_VS_WAVE_OF_TERROR     D2_MOD_VENGEFULSPIRIT_WAVE_OF_TERROR
#define D2_MOD_VS_VENGEANCE_AURA     D2_MOD_VENGEFULSPIRIT_VENGEANCE_AURA
#define D2_MOD_VS_NETHER_SWAP        D2_MOD_VENGEFULSPIRIT_NETHER_SWAP
#define D2_MOD_VENGEFULSPIRIT_NETHER_SWAP_SHIELD D2_MOD_VENGEFULSPIRIT_NETHER_SWAP
#define D2_MOD_VS_NETHER_SWAP_SHIELD D2_MOD_VENGEFULSPIRIT_NETHER_SWAP
#define D2_MOD_VS_WAVE_OF_TERROR_ARMOR D2_MOD_VENGEFULSPIRIT_WAVE_OF_TERROR
#define D2_MOD_VS_AURA                  D2_MOD_VENGEFULSPIRIT_VENGEANCE_AURA
#define D2_MOD_VS_AURA_BUFF             D2_MOD_VENGEFULSPIRIT_VENGEANCE_AURA_BUFF
#define D2_FX_VS_WAVE                   D2_FX_VENGEFULSPIRIT_WAVE_OF_TERROR

DOTA_HD int d2_hero_vengefulspirit_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_vengefulspirit_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_vengefulspirit_magic_missile_damage(int rank) {
    static const float dmg[4] = { 100.0f, 180.0f, 260.0f, 340.0f };
    return dmg[d2_hero_vengefulspirit_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_vengefulspirit_magic_missile_stun(int rank) {
    static const float stun[4] = { 1.2f, 1.4f, 1.6f, 1.8f };
    return stun[d2_hero_vengefulspirit_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_vengefulspirit_magic_missile_speed(void) {
    return 1350.0f;
}

DOTA_HD float d2_hero_vengefulspirit_wave_of_terror_damage(int rank) {
    static const float dmg[4] = { 60.0f, 80.0f, 100.0f, 120.0f };
    return dmg[d2_hero_vengefulspirit_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_vengefulspirit_wave_of_terror_armor(int rank) {
    static const float armor[4] = { -3.0f, -4.0f, -5.0f, -6.0f };
    return armor[d2_hero_vengefulspirit_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_vengefulspirit_wave_of_terror_armor_reduction(int rank) {
    return d2_hero_vengefulspirit_wave_of_terror_armor(rank);
}

DOTA_HD float d2_hero_vengefulspirit_wave_of_terror_width(void) {
    return 325.0f;
}

DOTA_HD float d2_hero_vengefulspirit_wave_of_terror_duration(void) {
    return 8.0f;
}

DOTA_HD float d2_hero_vengefulspirit_vengeance_aura_bonus(int rank) {
    static const float pct[4] = { 10.0f, 15.0f, 20.0f, 25.0f };
    return pct[d2_hero_vengefulspirit_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_vengefulspirit_vengeance_aura_bonus_damage(int rank) {
    return d2_hero_vengefulspirit_vengeance_aura_bonus(rank);
}

DOTA_HD float d2_hero_vengefulspirit_vengeance_aura_radius(void) {
    return 1200.0f;
}

DOTA_HD float d2_hero_vengefulspirit_vengeance_aura_self_multiplier(void) {
    return 25.0f;
}

DOTA_HD float d2_hero_vengefulspirit_vengeance_aura_damage(int rank, float base_dmg) {
    if (base_dmg <= 0.0f) return 0.0f;
    return base_dmg * d2_hero_vengefulspirit_vengeance_aura_bonus(rank) * 0.01f;
}

DOTA_HD float d2_hero_vengefulspirit_vengeance_aura_self_damage(int rank, float base_dmg) {
    float ally = d2_hero_vengefulspirit_vengeance_aura_damage(rank, base_dmg);
    return ally * (1.0f + d2_hero_vengefulspirit_vengeance_aura_self_multiplier() * 0.01f);
}

DOTA_HD float d2_hero_vengefulspirit_nether_swap_damage(int rank) {
    static const float dmg[3] = { 150.0f, 300.0f, 450.0f };
    return dmg[d2_hero_vengefulspirit_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_vengefulspirit_nether_swap_range(int rank) {
    static const float range[3] = { 850.0f, 975.0f, 1100.0f };
    return range[d2_hero_vengefulspirit_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_vengefulspirit_nether_swap_duration(int rank) {
    (void)rank;
    return 10.0f;
}

DOTA_HD float d2_hero_vengefulspirit_nether_swap_shield(int rank) {
    static const float barrier[3] = { 100.0f, 150.0f, 200.0f };
    return barrier[d2_hero_vengefulspirit_clamp3(rank) - 1];
}

DOTA_HD int d2_hero_vengefulspirit_find_target(const D2EnvState *env, int caster,
                                               int target_idx, float tx, float ty,
                                               float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        const D2Hero *t = &env->heroes[target_idx];
        if (t->alive && t->max_hp > 0.0f && t->team != h->team) return target_idx;
    }
    float ax = tx, ay = ty;
    if (fabsf(ax) < 1e-4f && fabsf(ay) < 1e-4f) {
        ax = h->x;
        ay = h->y;
    }
    int best = -1;
    float best_d2 = 1e30f;
    float r2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == caster) continue;
        const D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x, cdy = e->y - h->y;
        if (cdx * cdx + cdy * cdy > r2) continue;
        float dx = e->x - ax, dy = e->y - ay;
        float d2 = dx * dx + dy * dy;
        if (d2 < best_d2) { best_d2 = d2; best = i; }
    }
    return best;
}

DOTA_HD int d2_hero_vengefulspirit_cast(D2EnvState *env, D2HeroExtState *ext,
                                        const D2MapData *map, int caster,
                                        int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    if (slot < 0 || slot > 3) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Magic Missile: single-target magical nuke + stun. */
        int tgt = d2_hero_vengefulspirit_find_target(env, caster, target_idx,
                                                     tx, ty, 650.0f);
        if (tgt < 0) return 0;
        float dmg = d2_hero_vengefulspirit_magic_missile_damage(rank);
        d2_hc_deal_hero_damage(env, ext, caster, tgt, dmg, D2_DMG_MAGICAL, 0);
        if (env->heroes[tgt].alive) {
            D2Modifier stun{};
            stun.mod_id = D2_MOD_VENGEFULSPIRIT_MAGIC_MISSILE_STUN;
            stun.caster_slot = (int8_t)caster;
            stun.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            stun.duration = d2_hero_vengefulspirit_magic_missile_stun(rank);
            stun.state_mask = D2_STATE_STUNNED;
            d2_hc_apply_mod(env, ext, tgt, &stun);
        }
        return 1;
    }

    if (slot == 1) {
        /* Wave of Terror: linear magical wave + armor debuff along its path. */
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
        if (ext) {
            D2LinearWave w{};
            w.effect_id = D2_FX_VENGEFULSPIRIT_WAVE_OF_TERROR;
            w.team = h->team;
            w.caster_slot = (int8_t)caster;
            w.dmg_type = D2_DMG_MAGICAL;
            w.pierces_bkb = 0;
            w.x = h->x;
            w.y = h->y;
            w.vx = ux * 2000.0f;
            w.vy = uy * 2000.0f;
            w.start_radius = d2_hero_vengefulspirit_wave_of_terror_width() * 0.5f;
            w.end_radius = w.start_radius;
            w.max_dist = 1400.0f;
            w.dmg = d2_hero_vengefulspirit_wave_of_terror_damage(rank);
            w.apply_mod_id = D2_MOD_VENGEFULSPIRIT_WAVE_OF_TERROR;
            w.apply_mod_dur = d2_hero_vengefulspirit_wave_of_terror_duration();
            w.apply_state_mask = 0u;
            w.apply_ms_pct = 0.0f;
            d2_wave_spawn(ext->waves, &w);

            float half_width = d2_hero_vengefulspirit_wave_of_terror_width() * 0.5f;
            float max_dist = 1400.0f;
            float armor = d2_hero_vengefulspirit_wave_of_terror_armor(rank);
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (i == caster || !e->alive || e->max_hp <= 0.0f ||
                    e->team == h->team) continue;
                float ex = e->x - h->x, ey = e->y - h->y;
                float fwd = ex * ux + ey * uy;
                if (fwd < -half_width || fwd > max_dist + half_width) continue;
                float lat = fabsf(-ex * uy + ey * ux);
                if (lat > half_width) continue;
                D2Modifier m{};
                m.mod_id = D2_MOD_VENGEFULSPIRIT_WAVE_OF_TERROR;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = d2_hero_vengefulspirit_wave_of_terror_duration();
                m.delta_armor = armor;
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        return 1;
    }

    if (slot == 2) {
        /* Vengeance Aura: passive self + 1200u allied bonus damage buff. */
        if (ext) {
            D2Modifier aura{};
            aura.mod_id = D2_MOD_VENGEFULSPIRIT_VENGEANCE_AURA;
            aura.caster_slot = (int8_t)caster;
            aura.flags = 0;
            aura.duration = -1.0f;
            aura.delta_dmg = d2_hero_vengefulspirit_vengeance_aura_self_damage(
                rank, h->base_dmg);
            d2_hc_apply_mod(env, ext, caster, &aura);

            float ally_bonus = d2_hero_vengefulspirit_vengeance_aura_damage(
                rank, h->base_dmg);
            float rad2 = d2_hero_vengefulspirit_vengeance_aura_radius();
            rad2 *= rad2;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (i == caster) continue;
                D2Hero *a = &env->heroes[i];
                if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
                float dx = a->x - h->x, dy = a->y - h->y;
                if (dx * dx + dy * dy > rad2) continue;
                D2Modifier ab{};
                ab.mod_id = D2_MOD_VENGEFULSPIRIT_VENGEANCE_AURA_BUFF;
                ab.caster_slot = (int8_t)caster;
                ab.flags = 0;
                ab.duration = -1.0f;
                ab.delta_dmg = ally_bonus;
                d2_hc_apply_mod(env, ext, i, &ab);
            }
        }
        return 1;
    }

    /* slot == 3: Nether Swap - BKB-piercing position swap + self barrier. */
    int tgt = d2_hero_vengefulspirit_find_target(
        env, caster, target_idx, tx, ty,
        d2_hero_vengefulspirit_nether_swap_range(rank));
    if (tgt < 0) return 0;
    D2Hero *th = &env->heroes[tgt];
    float cx = h->x, cy = h->y, cz = h->z;
    float ex = th->x, ey = th->y, ez = th->z;
    h->x = ex; h->y = ey; h->z = ez;
    th->x = cx; th->y = cy; th->z = cz;
    d2_hc_deal_hero_damage(env, ext, caster, tgt,
                           d2_hero_vengefulspirit_nether_swap_damage(rank),
                           D2_DMG_MAGICAL, 1);
    if (ext) {
        D2Modifier m{};
        m.mod_id = D2_MOD_VENGEFULSPIRIT_NETHER_SWAP;
        m.caster_slot = (int8_t)caster;
        m.flags = 0;
        m.duration = d2_hero_vengefulspirit_nether_swap_duration(rank);
        m.dot_dmg = -d2_hero_vengefulspirit_nether_swap_shield(rank);
        d2_hc_apply_mod(env, ext, caster, &m);
    }
    return 1;
}

#endif /* DOTA2_HERO_VENGEFULSPIRIT_CUH */
