#ifndef DOTA2_HERO_UNDYING_CUH
#define DOTA2_HERO_UNDYING_CUH

#include "hero_common.cuh"

/*
 * Undying (npc_dota_hero_undying, hero_id = 85) - clean-room Patch 7.42 kit:
 *   Q Decay: 325u AoE 20/60/100/140 magical damage, 35s duration,
 *       steals 4 strength (+80 max HP and +4 damage) per enemy hit.
 *   W Soul Rip: 750 cast range, 1300u soul search radius, up to 10 units,
 *       14/26/38/50 magic damage or ally heal per nearby unit.
 *   E Tombstone: 500 cast range, 30s tombstone in 1200u radius, zombie
 *       interval 4/3.6/3.2/2.8s, 34 physical damage and 5% stacking slow.
 *   R Flesh Golem: 40s, +40/50/60% strength as max HP + damage, +25 MS,
 *       enemy aura slow 30/35/40% and +20/25/30% damage amp for 3s.
 */

#define D2_MOD_UNDYING_DECAY_BUFF        8501u
#define D2_MOD_UNDYING_DECAY_DEBUFF      8502u
#define D2_MOD_UNDYING_ZOMBIE_SLOW       8503u
#define D2_MOD_UNDYING_FLESH_GOLEM       8504u
#define D2_MOD_UNDYING_FLESH_GOLEM_DEBUFF 8505u
#define D2_FX_UNDYING_TOMBSTONE          8511u

DOTA_HD int d2_hero_undying_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_undying_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

/* Patch 7.42 Undying strength progression (base 22, +2.4/lvl, +2 at key levels). */
DOTA_HD float d2_hero_undying_strength(int lvl) {
    int l = lvl;
    if (l < 1) l = 1;
    if (l > 30) l = 30;
    float v = 22.0f + 2.4f * (float)(l - 1);
    int b = 0;
    if (l >= 15) b += 2;
    if (l >= 16) b += 2;
    if (l >= 17) b += 2;
    if (l >= 19) b += 2;
    if (l >= 20) b += 2;
    if (l >= 21) b += 2;
    if (l >= 22) b += 2;
    return v + (float)b;
}

DOTA_HD float d2_hero_undying_decay_damage(int rank) {
    static const float v[4] = { 20.0f, 60.0f, 100.0f, 140.0f };
    return v[d2_hero_undying_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_undying_decay_radius(int rank) {
    (void)rank;
    return 325.0f;
}

DOTA_HD float d2_hero_undying_decay_duration(int rank) {
    (void)rank;
    return 35.0f;
}

DOTA_HD float d2_hero_undying_decay_str_steal(int rank) {
    (void)rank;
    return 4.0f;
}

DOTA_HD float d2_hero_undying_decay_hp_steal(int rank) {
    return d2_hero_undying_decay_str_steal(rank) * 20.0f;
}

DOTA_HD float d2_hero_undying_decay_range(void) {
    return 650.0f;
}

DOTA_HD float d2_hero_undying_soul_rip_damage_per_unit(int rank) {
    static const float v[4] = { 14.0f, 26.0f, 38.0f, 50.0f };
    return v[d2_hero_undying_clamp4(rank) - 1];
}

DOTA_HD int d2_hero_undying_soul_rip_max_units(void) {
    return 10;
}

DOTA_HD float d2_hero_undying_soul_rip_radius(void) {
    return 1300.0f;
}

DOTA_HD float d2_hero_undying_soul_rip_cast_range(void) {
    return 750.0f;
}

DOTA_HD float d2_hero_undying_soul_rip_damage(int rank, int units) {
    if (units < 0) units = 0;
    if (units > d2_hero_undying_soul_rip_max_units()) {
        units = d2_hero_undying_soul_rip_max_units();
    }
    return d2_hero_undying_soul_rip_damage_per_unit(rank) * (float)units;
}

/* Count living units near `target` (excluding target, capped at 10). */
DOTA_HD int d2_hero_undying_soul_rip_unit_count(const D2EnvState *env,
                                                int caster, int target) {
    if (!env || target < 0 || target >= D2_MAX_HEROES) return 0;
    const D2Hero *t = &env->heroes[target];
    const float rad = d2_hero_undying_soul_rip_radius();
    const float rad2 = rad * rad;
    int count = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        if (i == target) continue;
        const D2Hero *u = &env->heroes[i];
        if (!u->alive || u->max_hp <= 0.0f) continue;
        float dx = u->x - t->x;
        float dy = u->y - t->y;
        if (dx * dx + dy * dy > rad2) continue;
        ++count;
        if (count >= d2_hero_undying_soul_rip_max_units()) break;
    }
    if (count < d2_hero_undying_soul_rip_max_units()) {
        for (int i = 0; i < D2_MAX_CREEPS; ++i) {
            const D2Creep *c = &env->creeps[i];
            if (!c->alive || c->max_hp <= 0.0f) continue;
            float dx = c->x - t->x;
            float dy = c->y - t->y;
            if (dx * dx + dy * dy > rad2) continue;
            ++count;
            if (count >= d2_hero_undying_soul_rip_max_units()) break;
        }
    }
    (void)caster;
    if (count < 1) count = 1;
    return count;
}

DOTA_HD float d2_hero_undying_tombstone_interval(int rank) {
    static const float v[4] = { 4.0f, 3.6f, 3.2f, 2.8f };
    return v[d2_hero_undying_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_undying_tombstone_duration(int rank) {
    (void)rank;
    return 30.0f;
}

DOTA_HD float d2_hero_undying_tombstone_radius(int rank) {
    (void)rank;
    return 1200.0f;
}

DOTA_HD float d2_hero_undying_tombstone_cast_range(int rank) {
    (void)rank;
    return 500.0f;
}

DOTA_HD float d2_hero_undying_tombstone_zombie_damage(int rank) {
    (void)rank;
    return 34.0f;
}

DOTA_HD float d2_hero_undying_tombstone_zombie_slow_pct(int rank) {
    (void)rank;
    return 0.05f;
}

DOTA_HD float d2_hero_undying_tombstone_zombie_slow_duration(int rank) {
    (void)rank;
    return 2.5f;
}

DOTA_HD int d2_hero_undying_tombstone_health(int rank) {
    static const int v[4] = { 5, 6, 7, 8 };
    return v[d2_hero_undying_clamp4(rank) - 1];
}

/* One zombie deathstrike: 34 physical damage + stacking 5% slow for 2.5s. */
DOTA_HD int d2_hero_undying_tombstone_zombie_hit(D2EnvState *env,
                                                 D2HeroExtState *ext,
                                                 int caster, int target,
                                                 int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f || t->team == h->team) return 0;
    int r = rank;
    if (r <= 0) r = d2_hc_ability_rank(env, ext, caster, 2);
    r = d2_hero_undying_clamp4(r);
    d2_hc_deal_hero_damage(env, ext, caster, target,
                           d2_hero_undying_tombstone_zombie_damage(r),
                           D2_DMG_PHYSICAL, 0);
    if (t->alive) {
        D2Modifier m{};
        m.mod_id = D2_MOD_UNDYING_ZOMBIE_SLOW;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE |
                  D2_MOD_FLAG_STACK_REFRESH;
        m.duration = d2_hero_undying_tombstone_zombie_slow_duration(r);
        m.max_stacks = 30;
        m.delta_ms_pct = -d2_hero_undying_tombstone_zombie_slow_pct(r);
        d2_hc_apply_mod(env, ext, target, &m);
    }
    return 1;
}

DOTA_HD float d2_hero_undying_flesh_golem_duration(int rank) {
    (void)rank;
    return 40.0f;
}

DOTA_HD float d2_hero_undying_flesh_golem_str_pct(int rank) {
    static const float v[3] = { 0.40f, 0.50f, 0.60f };
    return v[d2_hero_undying_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_undying_flesh_golem_bonus_strength(int rank, int lvl) {
    float str = d2_hero_undying_strength(lvl);
    float pct = d2_hero_undying_flesh_golem_str_pct(rank);
    int bonus = (int)(str * pct + 1e-4f);
    return (float)bonus;
}

DOTA_HD float d2_hero_undying_flesh_golem_bonus_hp(int rank, int lvl) {
    return d2_hero_undying_flesh_golem_bonus_strength(rank, lvl) * 20.0f;
}

DOTA_HD float d2_hero_undying_flesh_golem_bonus_damage(int rank, int lvl) {
    return d2_hero_undying_flesh_golem_bonus_strength(rank, lvl);
}

DOTA_HD float d2_hero_undying_flesh_golem_move_bonus(int rank) {
    (void)rank;
    return 25.0f;
}

DOTA_HD float d2_hero_undying_flesh_golem_slow_pct(int rank) {
    static const float v[3] = { 0.30f, 0.35f, 0.40f };
    return v[d2_hero_undying_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_undying_flesh_golem_damage_amp(int rank) {
    static const float v[3] = { 0.20f, 0.25f, 0.30f };
    return v[d2_hero_undying_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_undying_flesh_golem_slow_duration(int rank) {
    (void)rank;
    return 3.0f;
}

DOTA_HD float d2_hero_undying_flesh_golem_aura_radius(void) {
    return 375.0f;
}

/* Apply Flesh Golem's slow + damage-amp aura debuff to enemies in radius. */
DOTA_HD int d2_hero_undying_flesh_golem_apply_aura(D2EnvState *env,
                                                   D2HeroExtState *ext,
                                                   int caster, int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int r = d2_hero_undying_clamp3(rank);
    float rad = d2_hero_undying_flesh_golem_aura_radius();
    float rad2 = rad * rad;
    int affected = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x;
        float dy = e->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;
        D2Modifier m{};
        m.mod_id = D2_MOD_UNDYING_FLESH_GOLEM_DEBUFF;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        m.duration = d2_hero_undying_flesh_golem_slow_duration(r);
        m.delta_ms_pct = -d2_hero_undying_flesh_golem_slow_pct(r);
        if (d2_hc_apply_mod(env, ext, i, &m)) ++affected;
    }
    return affected;
}

/* Amplify `raw` damage against a target carrying Flesh Golem's debuff. */
DOTA_HD float d2_hero_undying_flesh_golem_amp_damage(const D2EnvState *env,
                                                     const D2HeroExtState *ext,
                                                     int caster, int target,
                                                     float raw) {
    if (!env || !ext || raw <= 0.0f) return raw;
    if (caster < 0 || caster >= D2_MAX_HEROES ||
        target < 0 || target >= D2_MAX_HEROES) return raw;
    int rank = d2_hc_ability_rank(env, ext, caster, 3);
    if (rank <= 0) return raw;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[target].mods[i];
        if (m->active && m->mod_id == D2_MOD_UNDYING_FLESH_GOLEM_DEBUFF) {
            return raw * (1.0f + d2_hero_undying_flesh_golem_damage_amp(rank));
        }
    }
    return raw;
}

DOTA_HD int d2_hero_undying_cast(D2EnvState *env, D2HeroExtState *ext,
                                 const D2MapData *map, int caster,
                                 int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || !ext) return 0;
    if (caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q Decay: AoE magical nuke + strength/max-HP steal per enemy hit. */
        int r = d2_hero_undying_clamp4(rank);
        float cx = tx, cy = ty;
        if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                cx = env->heroes[target_idx].x;
                cy = env->heroes[target_idx].y;
            } else {
                cx = h->x;
                cy = h->y;
            }
        }
        float dx = cx - h->x, dy = cy - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float range = d2_hero_undying_decay_range();
        if (dist > range && dist > 1e-4f) {
            cx = h->x + dx / dist * range;
            cy = h->y + dy / dist * range;
        }
        float radius = d2_hero_undying_decay_radius(r);
        float rad2 = radius * radius;
        float dmg = d2_hero_undying_decay_damage(r);
        float hp_steal = d2_hero_undying_decay_hp_steal(r);
        float str_steal = d2_hero_undying_decay_str_steal(r);
        int hits = 0;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - cx, ey = e->y - cy;
            if (ex * ex + ey * ey > rad2) continue;
            if (e->max_hp > hp_steal) e->max_hp -= hp_steal;
            if (e->hp > e->max_hp) e->hp = e->max_hp;
            d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_MAGICAL, 0);
            if (e->alive) {
                D2Modifier deb{};
                deb.mod_id = D2_MOD_UNDYING_DECAY_DEBUFF;
                deb.caster_slot = (int8_t)caster;
                deb.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                deb.duration = d2_hero_undying_decay_duration(r);
                deb.delta_dmg = -str_steal;
                d2_hc_apply_mod(env, ext, i, &deb);
            }
            ++hits;
        }
        if (hits > 0) {
            float gain = hp_steal * (float)hits;
            h->max_hp += gain;
            h->hp += gain;
            if (h->hp > h->max_hp) h->hp = h->max_hp;
            for (int k = 0; k < hits; ++k) {
                D2Modifier buff{};
                buff.mod_id = D2_MOD_UNDYING_DECAY_BUFF;
                buff.caster_slot = (int8_t)caster;
                buff.flags = 0u;
                buff.duration = d2_hero_undying_decay_duration(r);
                buff.max_stacks = 10;
                buff.delta_dmg = str_steal;
                d2_hc_apply_mod(env, ext, caster, &buff);
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* W Soul Rip: target enemy nuke or ally heal scaled by nearby units. */
        int r = d2_hero_undying_clamp4(rank);
        float range = d2_hero_undying_soul_rip_cast_range();
        int target = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].max_hp > 0.0f) {
            float dx = env->heroes[target_idx].x - h->x;
            float dy = env->heroes[target_idx].y - h->y;
            if (dx * dx + dy * dy <= range * range || target_idx == caster) {
                target = target_idx;
            }
        }
        if (target < 0) {
            float px = tx, py = ty;
            if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
                px = h->x;
                py = h->y;
            }
            float best = range * range;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f) continue;
                float dx = e->x - px, dy = e->y - py;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) {
                    best = d2;
                    target = i;
                }
            }
        }
        if (target < 0) return 0;
        int units = d2_hero_undying_soul_rip_unit_count(env, caster, target);
        float amount = d2_hero_undying_soul_rip_damage(r, units);
        D2Hero *t = &env->heroes[target];
        if (t->team == h->team) {
            d2_hc_heal(env, target, amount);
        } else {
            d2_hc_deal_hero_damage(env, ext, caster, target, amount,
                                   D2_DMG_MAGICAL, 0);
        }
        return 1;
    }

    if (slot == 2) {
        /* E Tombstone: periodic zombie physical damage + stacking slow thinker. */
        int r = d2_hero_undying_clamp4(rank);
        float cx = tx, cy = ty;
        if (fabsf(cx) < 1e-4f && fabsf(cy) < 1e-4f) {
            if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
                env->heroes[target_idx].alive &&
                env->heroes[target_idx].team != h->team) {
                cx = env->heroes[target_idx].x;
                cy = env->heroes[target_idx].y;
            } else {
                cx = h->x;
                cy = h->y;
            }
        }
        float dx = cx - h->x, dy = cy - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float range = d2_hero_undying_tombstone_cast_range(r);
        if (dist > range && dist > 1e-4f) {
            cx = h->x + dx / dist * range;
            cy = h->y + dy / dist * range;
        }
        D2Thinker t{};
        t.effect_id = D2_FX_UNDYING_TOMBSTONE;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_PHYSICAL;
        t.pierces_bkb = 0;
        t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                      D2_MOD_FLAG_DISPELLABLE |
                                      D2_MOD_FLAG_STACK_REFRESH);
        t.x = cx;
        t.y = cy;
        t.radius = d2_hero_undying_tombstone_radius(r);
        t.delay = 0.0f;
        t.duration = d2_hero_undying_tombstone_duration(r);
        t.interval = d2_hero_undying_tombstone_interval(r);
        t.dmg = d2_hero_undying_tombstone_zombie_damage(r);
        t.apply_mod_id = D2_MOD_UNDYING_ZOMBIE_SLOW;
        t.apply_mod_dur = d2_hero_undying_tombstone_zombie_slow_duration(r);
        t.apply_state_mask = 0u;
        t.apply_ms_pct = -d2_hero_undying_tombstone_zombie_slow_pct(r);
        d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    /* R Flesh Golem: bonus STR/HP + MS + enemy slow/damage-amp aura. */
    int r3 = d2_hero_undying_clamp3(rank);
    float bonus_dmg = d2_hero_undying_flesh_golem_bonus_damage(r3, h->level);
    float bonus_hp = d2_hero_undying_flesh_golem_bonus_hp(r3, h->level);
    h->max_hp += bonus_hp;
    h->hp += bonus_hp;
    if (h->hp > h->max_hp) h->hp = h->max_hp;
    D2Modifier self{};
    self.mod_id = D2_MOD_UNDYING_FLESH_GOLEM;
    self.caster_slot = (int8_t)caster;
    self.flags = 0u;
    self.duration = d2_hero_undying_flesh_golem_duration(r3);
    self.delta_dmg = bonus_dmg;
    self.delta_ms_flat = d2_hero_undying_flesh_golem_move_bonus(r3);
    d2_hc_apply_mod(env, ext, caster, &self);
    d2_hero_undying_flesh_golem_apply_aura(env, ext, caster, r3);
    return 1;
}

#endif /* DOTA2_HERO_UNDYING_CUH */
