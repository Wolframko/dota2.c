#ifndef D2_SYS_COMBAT_UNIFIED_CUH
#define D2_SYS_COMBAT_UNIFIED_CUH

/* The ability opcode enum must precede the identically named modifier
 * macros, as in dota_sim.cuh. Combat takes the modifier values (1/2/4). */
#ifndef DOTA2_MODIFIERS_CUH
#include "dota2_abilities_742.h"
#endif
#include "heroes/hero_common.cuh"

DOTA_HD int d2_combat_from_sim_damage_type(int type) {
    return (unsigned)type <= 2 ? (1 << type) : 0;
}

#ifndef D2_REAL_STATE_TYPES_DEFINED
#define D2_MAX_SPELL_PROJS 32
#ifndef D2_STATE_ETHEREAL
#define D2_STATE_ETHEREAL (1u << 12)
#endif

typedef struct D2SpellProj {
    float x, y, speed, dmg, aoe_radius;
    int8_t caster_slot, target_slot;
    uint8_t active, team, dmg_type, pierces_bkb, disjointable, ability_slot;
    uint16_t apply_mod_id, _pad;
    float apply_mod_dur, apply_ms_pct;
    uint32_t apply_state_mask;
} D2SpellProj;

/* One zero-initialized bank per environment. Percentages are fractions. */
typedef struct D2CombatUnifiedState {
    D2SpellProj spell_projs[D2_MAX_SPELL_PROJS];
    float phys_barrier[D2_MAX_HEROES];
    float magic_barrier[D2_MAX_HEROES];
    float all_barrier[D2_MAX_HEROES];
    uint8_t hit_counter[D2_MAX_HEROES];
    float lifesteal_pct[D2_MAX_HEROES];
    float spell_lifesteal_pct[D2_MAX_HEROES];
} D2CombatUnifiedState;
#endif

enum D2CombatDamageFlags {
    D2_COMBAT_SPELL = 1,
    D2_COMBAT_IGNORE_ARMOR = 2
};

DOTA_HD int d2_combat_valid(int slot) {
    return (unsigned)slot < D2_MAX_HEROES;
}

/* Returns 1 for a miss. True Strike is unconditional, accuracy bypasses
 * evasion on just the corresponding fraction of attacks. */
DOTA_HD int d2_combat_roll_evasion(uint32_t *rng_state, float evasion_pct,
                                   int has_true_strike, float accuracy_pct) {
    if (has_true_strike || evasion_pct <= 0 || accuracy_pct >= 1) return 0;
    float miss = fminf(1, evasion_pct) * (1 - fmaxf(0, accuracy_pct));
    return d2_mod_rand01(rng_state) < miss;
}

DOTA_HD float d2_combat_scale_debuff_duration(float base_dur, float status_res, int is_debuff) {
    return is_debuff ? base_dur * (1 - fminf(0.8f, fmaxf(-0.5f, status_res))) : base_dur;
}

DOTA_HD D2Modifier *d2_combat_find(D2HeroModBank *bank, int caster, int id) {
    if (bank) {
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            D2Modifier *m = &bank->mods[i];
            if (m->active && m->caster_slot == caster && m->mod_id == id) return m;
        }
    }
    return NULL;
}

/* Include timer-only immunity and item modifiers in the same state mask. */
DOTA_HD D2ModAggStats d2_combat_stats(const D2HeroModBank *bank, const D2Hero *h) {
    D2ModAggStats s{};
    if (bank) {
        s = d2_mod_aggregate(bank);
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            const D2Modifier *m = &bank->mods[i];
            if (!m->active) continue;
            if (m->mod_id == 0x9140u) s.state_mask |= D2_STATE_ETHEREAL; /* Ethereal Blade */
            if (m->delta_status_res < 0) s.status_res += m->delta_status_res;
            /* Presence is resolved at damage time, including for creeps. */
            if (m->mod_id == 1102) s.armor -= m->delta_armor * m->stacks;
        }
    }
    if (h && h->bkb_timer > 0) s.state_mask |= D2_STATE_BKB;
    if (h && h->aegis_reincarnate_timer > 0) s.state_mask |= D2_STATE_INVULN;
    return s;
}

DOTA_HD void d2_combat_mirror_cc(D2Hero *h, const D2Modifier *m) {
    if (m->state_mask & (D2_STATE_STUNNED | D2_STATE_HEXED))
        h->stun_timer = fmaxf(h->stun_timer, m->remaining);
    if (m->state_mask & D2_STATE_SILENCED)
        h->silence_timer = fmaxf(h->silence_timer, m->remaining);
    if (m->delta_ms_pct < 0) {
        h->slow_timer = fmaxf(h->slow_timer, m->remaining);
        h->slow_pct = fmaxf(h->slow_pct, -m->delta_ms_pct * m->stacks);
    }
}

DOTA_HD void d2_combat_dispel(D2EnvState *env, int hero_slot, int strong_dispel) {
    if (!d2_combat_valid(hero_slot)) return;
    D2Hero *h = &env->heroes[hero_slot];
    h->silence_timer = h->slow_timer = h->slow_pct = 0;
    if (strong_dispel) h->stun_timer = 0;
    const int flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &env->ext.mods[hero_slot].mods[i];
        if (!m->active) continue;
        int hard = (m->state_mask & (D2_STATE_STUNNED | D2_STATE_HEXED)) != 0;
        if ((m->flags & flags) == flags && (!hard || strong_dispel)) m->active = 0;
        else d2_combat_mirror_cc(h, m);
    }
}

/* A transient view, never stored in the environment. A summon owner can
 * supply its own HP/position fields and modifier bank without an ABI change. */
typedef struct D2CombatTarget {
    float *x, *y, *hp;
    uint8_t *alive;
    float max_hp, armor, mr;
    int team, hero_slot; /* -1 for non-heroes */
    D2HeroModBank *mods;
    float *mp;
    float damage_taken;
} D2CombatTarget;

DOTA_HD D2CombatTarget d2_combat_hero(D2EnvState *env, int slot) {
    D2Hero *h = &env->heroes[slot];
    return {&h->x, &h->y, &h->hp, &h->alive, h->max_hp, h->armor, h->magic_resist,
            h->team, slot, &env->ext.mods[slot], &h->mp, 1};
}

DOTA_HD D2CombatTarget d2_combat_creep(D2Creep *c, D2HeroModBank *mods = NULL) {
    return {&c->x, &c->y, &c->hp, &c->alive, c->max_hp, c->armor, 0, c->team, -1, mods, NULL, 1};
}

/* D2Summon is defined outside the core ABI. Defer field lookup so this
 * header can also be included by dota_sim.cuh before the summon system. */
template<class Summon>
DOTA_HD D2CombatTarget d2_combat_summon(Summon *s, D2HeroModBank *mods = NULL) {
    return {&s->x, &s->y, &s->hp, &s->alive, s->max_hp, s->armor, s->mr,
            s->team, -1, mods, &s->mp, s->dmg_taken_mult};
}

DOTA_HD D2ModAggStats d2_combat_target_stats(D2EnvState *env, D2CombatTarget t) {
    return d2_combat_stats(t.mods, d2_combat_valid(t.hero_slot) ? &env->heroes[t.hero_slot] : NULL);
}

DOTA_HD D2Modifier *d2_combat_debuff(D2EnvState *env, D2CombatTarget t, D2Modifier m) {
    if (!t.mods || !*t.alive || m.duration <= 0) return NULL;
    D2ModAggStats s = d2_combat_target_stats(env, t);
    if (s.state_mask & D2_STATE_INVULN) return NULL;
    m.flags |= D2_MOD_FLAG_DEBUFF;
    m.duration = d2_combat_scale_debuff_duration(m.duration, s.status_res, 1);
    if (!d2_mod_apply(t.mods, &m, s.state_mask & D2_STATE_BKB, 0)) return NULL;
    D2Modifier *applied = d2_combat_find(t.mods, m.caster_slot, m.mod_id);
    if (applied && d2_combat_valid(t.hero_slot))
        d2_combat_mirror_cc(&env->heroes[t.hero_slot], applied);
    return applied;
}

DOTA_HD float d2_combat_presence(const D2EnvState *env, D2CombatTarget t) {
    float best = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *sf = &env->heroes[i];
        if (sf->hero_id != 11 || !sf->alive || sf->team == t.team) continue;
        float dx = sf->x - *t.x, dy = sf->y - *t.y;
        if (dx*dx + dy*dy > 1200*1200 || sf->aegis_reincarnate_timer > 0) continue;
        if (d2_mod_aggregate(&env->ext.mods[i]).state_mask & D2_STATE_BROKEN) continue;
        int r = env->ext.ability_lvl[i][2];
        if (!r && sf->level >= 4) r = 1 + (sf->level - 4) / 2;
        if (r) best = fmaxf(best, 3 + fminf(4, (float)r));
    }
    return best;
}

DOTA_HD float d2_combat_absorb(float *barrier, float amount) {
    float used = fminf(amount, fmaxf(0, *barrier));
    *barrier -= used;
    return amount - used;
}

/* All sources share this path. Return actual HP removed, excluding overkill,
 * barriers and the HP restored by reincarnation. */
DOTA_HD float d2_combat_damage(D2CombatUnifiedState *cb, D2EnvState *env, D2CombatTarget t,
                               int caster, float raw, int type, int pierce, int flags) {
    if (!*t.alive || *t.hp <= 0 || t.max_hp <= 0 || raw <= 0 || t.damage_taken <= 0) return 0;
    raw *= t.damage_taken;
    D2ModAggStats s = d2_combat_target_stats(env, t);
    if (s.state_mask & D2_STATE_INVULN) return 0;
    int ethereal = (s.state_mask & D2_STATE_ETHEREAL) != 0;
    int slot = t.hero_slot;
    int hero = d2_combat_valid(slot);
    if (type == D2_DMG_PHYSICAL) {
        if (ethereal) return 0;
        if (!(flags & D2_COMBAT_IGNORE_ARMOR))
            raw *= d2_hc_armor_mult(t.armor + s.armor - d2_combat_presence(env, t));
        if (hero) raw = d2_combat_absorb(&cb->phys_barrier[slot], raw);
    } else if (type == D2_DMG_MAGICAL) {
        if ((s.state_mask & D2_STATE_BKB) && !pierce) return 0;
        raw *= fmaxf(0, 1 - t.mr) * fmaxf(0, 1 - s.mr) * (ethereal ? 1.4f : 1);
        if (hero) raw = d2_combat_absorb(&cb->magic_barrier[slot], raw);
    } else if (type != D2_DMG_PURE) return 0;
    if (hero) raw = d2_combat_absorb(&cb->all_barrier[slot], raw);
    float dealt = fminf(*t.hp, raw);
    if (dealt <= 0) return 0;
    D2Hero *src = d2_combat_valid(caster) ? &env->heroes[caster] : NULL;
    if (hero) {
        D2Hero *h = &env->heroes[slot];
        if (src && src->team != t.team) h->salve_timer = 0;
        /* Commit already mitigated damage via the shared kill/Aegis helper. */
        d2_hc_deal_hero_damage(env, NULL, caster, slot, dealt, D2_DMG_PURE, 1);
        if (!h->alive) h->souls = h->souls * 7 / 10;
    } else {
        *t.hp -= dealt;
        if (*t.hp <= 0) *t.alive = 0;
    }
    if (src && src->team != t.team) {
        if ((flags & D2_COMBAT_SPELL) && cb->spell_lifesteal_pct[caster] > 0)
            d2_hc_heal(env, caster, dealt * cb->spell_lifesteal_pct[caster]);
        if (!*t.alive && src->hero_id == 11 && src->alive &&
            !(d2_mod_aggregate(&env->ext.mods[caster]).state_mask & D2_STATE_BROKEN)) {
            src->souls += hero ? 4 : 1;
            if (src->souls > 20) src->souls = 20;
        }
    }
    return dealt;
}

DOTA_HD float d2_combat_apply_damage_ext(D2CombatUnifiedState *cb, D2EnvState *env,
                                         int target_slot, int caster_slot, float raw_dmg,
                                         int dmg_type, int pierces_bkb, int flags) {
    if (!d2_combat_valid(target_slot)) return 0;
    return d2_combat_damage(cb, env, d2_combat_hero(env, target_slot), caster_slot,
                            raw_dmg, dmg_type, pierces_bkb, flags);
}

/* The caller supplies spell data. Origin and team are sampled at launch.
 * Return the pool index, or -1 without overwriting an in-flight projectile. */
DOTA_HD int d2_combat_spawn_spell_proj(D2CombatUnifiedState *cb, const D2EnvState *env,
                                      const D2SpellProj *spec) {
    if (!spec || !d2_combat_valid(spec->caster_slot) || !d2_combat_valid(spec->target_slot) ||
        !(spec->speed > 0) || !env->heroes[spec->target_slot].alive) return -1;
    const D2Hero *caster = &env->heroes[spec->caster_slot];
    for (int i = 0; i < D2_MAX_SPELL_PROJS; ++i) {
        D2SpellProj *p = &cb->spell_projs[i];
        if (p->active) continue;
        *p = *spec;
        p->x = caster->x;
        p->y = caster->y;
        p->team = caster->team;
        p->_pad = 0;
        p->active = 1;
        return i;
    }
    return -1;
}

DOTA_HD void d2_combat_disjoint_hero(D2CombatUnifiedState *cb, D2EnvState *env, int hero_slot) {
    if (!d2_combat_valid(hero_slot)) return;
    for (int i = 0; i < D2_MAX_SPELL_PROJS; ++i) {
        D2SpellProj *p = &cb->spell_projs[i];
        if (p->disjointable && p->target_slot == hero_slot) p->active = 0;
    }
    for (int i = 0; i < D2_MAX_PROJ; ++i) {
        D2Projectile *p = &env->projs[i];
        if (p->dst_kind == 1 && p->dst_idx == hero_slot) p->active = 0;
    }
}

DOTA_HD void d2_combat_spell_hit(D2CombatUnifiedState *cb, D2EnvState *env,
                                  const D2SpellProj *p, D2CombatTarget t) {
    if (t.team == p->team || !*t.alive) return;
    if (p->aoe_radius > 0) {
        float dx = *t.x - p->x, dy = *t.y - p->y;
        if (dx*dx + dy*dy > p->aoe_radius * p->aoe_radius) return;
    }
    d2_combat_damage(cb, env, t, p->caster_slot, p->dmg, p->dmg_type, p->pierces_bkb, D2_COMBAT_SPELL);
    if (t.mods && p->apply_mod_dur > 0) {
        D2Modifier m{};
        m.mod_id = p->apply_mod_id ? p->apply_mod_id : (uint16_t)(0xf000u + p->ability_slot);
        m.caster_slot = p->caster_slot;
        m.flags = D2_MOD_FLAG_DISPELLABLE | (p->pierces_bkb ? D2_MOD_FLAG_PIERCES_BKB : 0);
        m.duration = p->apply_mod_dur;
        m.state_mask = p->apply_state_mask;
        m.delta_ms_pct = p->apply_ms_pct;
        d2_combat_debuff(env, t, m);
    }
}

DOTA_HD_NOINLINE void d2_combat_tick_spell_projs(D2CombatUnifiedState *cb, D2EnvState *env, float dt) {
    if (!(dt > 0)) return;
    for (int i = 0; i < D2_MAX_SPELL_PROJS; ++i) {
        D2SpellProj *p = &cb->spell_projs[i];
        if (!p->active) continue;
        int slot = p->target_slot;
        if (!d2_combat_valid(slot) || !env->heroes[slot].alive) {
            p->active = 0;
            continue;
        }
        const D2Hero *h = &env->heroes[slot];
        float dx = h->x - p->x, dy = h->y - p->y;
        /* At the map edges, adding a step to a float can lose almost
         * 0.0005 units every tick. Carry the untraveled distance in the
         * spare 16 bits (signed, 2^-24 units), keeping the POD layout. */
        float carry = (float)(int16_t)p->_pad * (1.0f / 16777216.0f);
        float dist = sqrtf(dx*dx + dy*dy), step = p->speed * dt;
        if (dist > step + carry && dist > 0) {
            float scale = (step + carry) / dist;
            float nx = p->x + dx * scale, ny = p->y + dy * scale;
            float mx = nx - p->x, my = ny - p->y;
            float error = (step - sqrtf(mx*mx + my*my)) + carry;
            p->_pad = (uint16_t)(int)roundf(error * 16777216.0f);
            p->x = nx;
            p->y = ny;
            continue;
        }
        p->active = 0;
        p->x = h->x;
        p->y = h->y;
        if (d2_combat_stats(&env->ext.mods[slot], h).state_mask & D2_STATE_INVULN) continue;
        if (p->aoe_radius <= 0) {
            d2_combat_spell_hit(cb, env, p, d2_combat_hero(env, slot));
            continue;
        }
        for (int j = 0; j < D2_MAX_HEROES; ++j)
            d2_combat_spell_hit(cb, env, p, d2_combat_hero(env, j));
        for (int j = 0; j < D2_MAX_CREEPS; ++j)
            if (env->creeps[j].alive) d2_combat_spell_hit(cb, env, p, d2_combat_creep(&env->creeps[j]));
    }
}

DOTA_HD int d2_combat_fourth(D2CombatUnifiedState *cb, int attacker) {
    cb->hit_counter[attacker] = (cb->hit_counter[attacker] + 1) & 3;
    return cb->hit_counter[attacker] == 0;
}

/* Jingu and Curse build on one victim. The modifier bank owns the expiry
 * and per-caster stacks, hit_counter mirrors progress on the current victim. */
DOTA_HD int d2_combat_fourth_on_target(D2CombatUnifiedState *cb, D2EnvState *env,
                                        int attacker, D2CombatTarget t, int id, float duration) {
    if (!t.mods) return d2_combat_fourth(cb, attacker);
    D2Modifier counter{};
    counter.mod_id = (uint16_t)id;
    counter.caster_slot = (int8_t)attacker;
    counter.flags = D2_MOD_FLAG_STACK_REFRESH | D2_MOD_FLAG_PIERCES_BKB;
    counter.duration = duration;
    counter.max_stacks = 4;
    D2Modifier *m = d2_combat_debuff(env, t, counter);
    if (!m) return 0;
    cb->hit_counter[attacker] = m->stacks & 3;
    if (m->stacks < 4) return 0;
    m->active = 0;
    return 1;
}

DOTA_HD void d2_combat_bash(D2EnvState *env, int attacker, D2CombatTarget t,
                            uint16_t mod_id, float duration) {
    D2Modifier m{};
    m.mod_id = mod_id;
    m.caster_slot = (int8_t)attacker;
    m.duration = duration;
    m.flags = D2_MOD_FLAG_DISPELLABLE | D2_MOD_FLAG_PIERCES_BKB;
    m.state_mask = D2_STATE_STUNNED;
    d2_combat_debuff(env, t, m);
}

DOTA_HD void d2_combat_cleave(D2CombatUnifiedState *cb, D2EnvState *env, int attacker,
                              D2CombatTarget primary, float raw, float range, float end_width) {
    const D2Hero *a = &env->heroes[attacker];
    float ux = *primary.x - a->x, uy = *primary.y - a->y;
    float len = sqrtf(ux*ux + uy*uy);
    if (len > 1e-5f) { ux /= len; uy /= len; }
    else { ux = cosf(a->yaw); uy = sinf(a->yaw); }
    for (int i = 0; i < D2_MAX_HEROES + D2_MAX_CREEPS; ++i) {
        D2CombatTarget t = i < D2_MAX_HEROES ? d2_combat_hero(env, i)
                                             : d2_combat_creep(&env->creeps[i - D2_MAX_HEROES]);
        if (!*t.alive || t.team == a->team || t.hp == primary.hp) continue;
        float dx = *t.x - a->x, dy = *t.y - a->y;
        float forward = dx*ux + dy*uy;
        if (forward < 0 || forward > range) continue;
        float width = 150 + (end_width - 150) * (forward / range);
        if (fabsf(dx*uy - dy*ux) <= 0.5f * width)
            d2_combat_damage(cb, env, t, attacker, raw, D2_DMG_PHYSICAL, 0, 0);
    }
}

DOTA_HD void d2_combat_jingu(D2CombatUnifiedState *cb, D2EnvState *env, int attacker,
                             D2CombatTarget t, int r, float *raw, float *ls) {
    D2HeroModBank *bank = &env->ext.mods[attacker];
    D2Modifier *buff = d2_combat_find(bank, attacker, 11406);
    if (buff) {
        *raw += 30 + 50 * (r - 1);
        *ls += 0.20f * r;
        if (--buff->stacks == 0) buff->active = 0;
    } else if (d2_combat_valid(t.hero_slot) &&
               d2_combat_fourth_on_target(cb, env, attacker, t, 11405, 4 + 1.5f*r)) {
        D2Modifier m{};
        m.mod_id = 11406;
        m.caster_slot = (int8_t)attacker;
        m.duration = 35;
        m.stacks = m.max_stacks = 4;
        d2_mod_apply(bank, &m, 0, 0);
    }
}

/* Attack modifiers are timed by d2_mod_tick_bank along with spell modifiers. */
DOTA_HD void d2_combat_attack_dot(D2EnvState *env, int attacker, D2CombatTarget t, int r) {
    D2Hero *a = &env->heroes[attacker];
    D2Modifier m{};
    m.caster_slot = (int8_t)attacker;
    m.flags = D2_MOD_FLAG_DISPELLABLE | D2_MOD_FLAG_STACK_REFRESH;
    m.tick_interval = 1;
    m.dot_dmg_type = D2_DMG_MAGICAL;
    m.dot_dmg = 4.0f * r;
    if (a->hero_id == 47) { /* Poison Attack */
        m.mod_id = 47001;
        m.duration = 4;
        m.max_stacks = 6;
        m.delta_mr = -0.02f * (r + 1);
        m.delta_ms_pct = -0.03f * r;
    } else { /* Burning Spear */
        m.mod_id = 5904;
        m.duration = 9;
        m.max_stacks = 255;
        m.dot_dmg += 0.005f * t.max_hp;
        a->hp = fmaxf(1, a->hp - 0.02f * a->max_hp);
    }
    D2Modifier *dot = d2_combat_debuff(env, t, m);
    /* A cast may already have installed the same poison as a stat-only debuff. */
    if (dot) {
        dot->tick_interval = m.tick_interval;
        dot->dot_dmg_type = m.dot_dmg_type;
    }
}

/* Resolve one landed attack, including the base hit. Caller supplies raw
 * damage before hero passives and handles misses, cooldown and modifier ticks.
 * Return primary HP loss only. Secondary cleave never re-enters this hook. */
DOTA_HD_NOINLINE float d2_combat_on_hero_attack_hit(D2CombatUnifiedState *cb, D2EnvState *env,
                                           int attacker, D2CombatTarget t, float base_dmg) {
    if (!d2_combat_valid(attacker) || !*t.alive || *t.hp <= 0 || base_dmg < 0) return 0;
    D2Hero *a = &env->heroes[attacker];
    if (!a->alive || a->team == t.team) return 0;
    D2ModAggStats defense = d2_combat_target_stats(env, t);
    if (defense.state_mask & (D2_STATE_INVULN | D2_STATE_ETHEREAL)) return 0;
    D2Hero *victim = d2_combat_valid(t.hero_slot) ? &env->heroes[t.hero_slot] : NULL;
    D2ModAggStats stats = d2_mod_aggregate(&env->ext.mods[attacker]);
    int id = (stats.state_mask & D2_STATE_BROKEN) ? 0 : a->hero_id;
    int slot = (id == 1 || id == 47 || id == 76) ? 0 :
               (id == 18 || id == 23 || id == 35 || id == 59 || id == 62 || id == 75) ? 1 :
               (id == 6 || id == 44) ? 3 : 2;
    int r = d2_hc_ability_rank(env, &env->ext, attacker, slot);
    int cap = slot == 3 ? 3 : 4;
    if (r > cap) r = cap;
    uint16_t *streak = &env->ext.prd_streak[attacker][slot];
    float raw = base_dmg, ls = cb->lifesteal_pct[attacker], feast = 0;
    float pure = 0, magical = 0, luminosity = 0;
    int flags = 0, extra_hit = 0;
    if (r > 0) switch (id) {
        case 1: /* Mana Break */
            if (t.mp && !(defense.state_mask & D2_STATE_BKB)) {
                float burn = fminf(fmaxf(0, *t.mp), 16 + 12.0f*r);
                *t.mp -= burn;
                raw += burn * 0.5f;
            }
            break;
        case 6: /* Marksmanship */
            if (d2_prd_roll(0.25f + 0.05f*r, streak, &env->rng_state)) {
                flags |= D2_COMBAT_IGNORE_ARMOR;
                raw += 30 + 20*r;
            }
            break;
        case 8: /* Blade Dance */
            if (d2_prd_roll(0.35f, streak, &env->rng_state)) raw *= 1.9f;
            break;
        case 11: /* Necromastery */
            raw += 2.0f * a->souls;
            break;
        case 18: /* Great Cleave */
            d2_combat_cleave(cb, env, attacker, t, raw * (0.2f + 0.2f*r), 300 + 100*r, 240 + 30*r);
            break;
        case 23: /* Tidebringer */
            if (a->cd_w <= 0) {
                raw += 35*r;
                d2_combat_cleave(cb, env, attacker, t, raw * 1.5f, 525 + 125*r, 450 + 50*r);
                a->cd_w = 16 - 3*r;
            }
            break;
        case 28: /* Bash of the Deep */
            if (d2_combat_fourth(cb, attacker)) {
                raw += 50*r;
                d2_combat_bash(env, attacker, t, 28105, 1.1f);
            }
            break;
        case 35: /* Headshot */
            if (d2_prd_roll(0.4f, streak, &env->rng_state)) {
                raw += 30*r - 10;
                float dx = *t.x - a->x, dy = *t.y - a->y;
                float dist = sqrtf(dx*dx + dy*dy);
                if (dist > 0 && !(defense.state_mask & D2_STATE_BKB)) {
                    *t.x += dx * (10 / dist);
                    *t.y += dy * (10 / dist);
                }
            }
            break;
        case 41: /* Time Lock */
            if (d2_prd_roll(0.08f + 0.04f*r, streak, &env->rng_state)) {
                d2_combat_bash(env, attacker, t, 41105, 0.5f);
                extra_hit = 1;
            }
            break;
        case 42: /* Mortal Strike */
            if (a->cd_e <= 0) {
                raw *= 1.1f + 0.4f*r;
                a->cd_e = 6;
            }
            break;
        case 44: /* Coup de Grace */
            if (d2_prd_roll(0.17f, streak, &env->rng_state)) raw *= 2 + 1.25f*(r - 1);
            break;
        case 47: /* Viper */
        case 59: /* Huskar */
            d2_combat_attack_dot(env, attacker, t, r);
            break;
        case 54: /* Feast */
            feast = t.max_hp * (0.01f + 0.0075f*r);
            raw += feast;
            break;
        case 62: /* Jinada */
            if (a->cd_w <= 0) {
                raw += 35*(r + 1);
                a->cd_w = 12 - 2*r;
                if (victim) {
                    float gold = fminf(fmaxf(0, victim->gold), 8 + 7*r);
                    victim->gold -= gold;
                    a->gold += gold;
                }
            }
            break;
        case 70: { /* Fury Swipes */
            D2Modifier m{};
            m.mod_id = 7003;
            m.caster_slot = (int8_t)attacker;
            m.duration = 4 + 4*r;
            m.max_stacks = 255;
            m.flags = D2_MOD_FLAG_STACK_REFRESH | D2_MOD_FLAG_PIERCES_BKB;
            D2Modifier *stack = d2_combat_debuff(env, t, m);
            raw += (1 + 9*r) * (stack ? stack->stacks : 1);
            break;
        }
        case 71: /* Greater Bash */
            if (d2_prd_roll(0.17f, streak, &env->rng_state)) {
                d2_combat_bash(env, attacker, t, 57104, 0.7f + 0.2f*r);
                magical = 20 + 4*r + 0.25f * (a->move_speed + stats.ms_flat) * (1 + stats.ms_pct);
            }
            break;
        case 75: { /* Glaives of Wisdom */
            float intel = 25 + 2.9f*fmaxf(0, a->level - 1) + 2*a->stat_bonus_pts;
            D2Modifier *steal = d2_combat_find(&env->ext.mods[attacker], attacker, 57303);
            if (steal) intel += steal->stacks;
            pure = intel * (0.20f + 0.15f*r);
            break;
        }
        case 76: /* Arcane Orb uses current mana before paying its cost. */
            pure = a->mp * (0.08f + 0.01f*r);
            a->mp *= 0.8f;
            break;
        case 81: /* Chaos Strike */
            if (d2_prd_roll(1.0f / 3, streak, &env->rng_state)) {
                raw *= 1.2f + d2_mod_rand01(&env->rng_state) * (0.4f*r - 0.1f);
                ls += 0.2f + 0.1f*r;
            }
            break;
        case 102: /* Curse of Avernus */
            if (d2_combat_fourth_on_target(cb, env, attacker, t, 0xf101, 3)) {
                D2Modifier m{};
                m.mod_id = 60204;
                m.caster_slot = (int8_t)attacker;
                m.flags = D2_MOD_FLAG_DISPELLABLE;
                m.duration = 3;
                m.state_mask = D2_STATE_SILENCED;
                m.delta_ms_pct = -0.05f * (r + 1);
                d2_combat_debuff(env, t, m);
            }
            break;
        case 114: /* Jingu Mastery */
            d2_combat_jingu(cb, env, attacker, t, r, &raw, &ls);
            break;
        case 135: /* Luminosity */
            if (d2_combat_fourth(cb, attacker)) {
                raw *= 1 + 0.25f*r;
                luminosity = 0.30f + 0.05f*r;
            }
            break;
    }
    float physical = d2_combat_damage(cb, env, t, attacker, raw, D2_DMG_PHYSICAL, 0, flags);
    if (extra_hit)
        physical += d2_combat_damage(cb, env, t, attacker, base_dmg, D2_DMG_PHYSICAL, 0, 0);
    if (physical > 0) {
        d2_hc_heal(env, attacker, physical * (ls + luminosity) + feast);
        if (luminosity > 0) {
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                const D2Hero *ally = &env->heroes[i];
                if (i == attacker || ally->team != a->team || !ally->alive) continue;
                float dx = a->x - ally->x, dy = a->y - ally->y;
                if (dx*dx + dy*dy <= 650*650) d2_hc_heal(env, i, physical * luminosity * 0.5f);
            }
        }
    }
    float dealt = physical;
    if (pure > 0) dealt += d2_combat_damage(cb, env, t, attacker, pure, D2_DMG_PURE, 0, D2_COMBAT_SPELL);
    if (magical > 0) dealt += d2_combat_damage(cb, env, t, attacker, magical, D2_DMG_MAGICAL, 1, D2_COMBAT_SPELL);
    return dealt;
}

DOTA_HD_NOINLINE float d2_combat_on_hero_attack_hit(D2CombatUnifiedState *cb, D2EnvState *env,
                                           int attacker, int target_slot, float base_dmg) {
    if (!d2_combat_valid(target_slot)) return 0;
    return d2_combat_on_hero_attack_hit(cb, env, attacker, d2_combat_hero(env, target_slot), base_dmg);
}

#endif /* D2_SYS_COMBAT_UNIFIED_CUH */
