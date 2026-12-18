#ifndef D2_SYS_SUMMONS_TALENTS_CUH
#define D2_SYS_SUMMONS_TALENTS_CUH

#include "../../../include/dota2_talents_742.h"
#ifndef D2_SIM_HEADER_INCLUDED
#include "../dota_sim.cuh"
#endif

#ifndef D2_MAX_SUMMONS
#define D2_MAX_SUMMONS 32
#endif
#define D2_SUMMON_ASSIST_RANGE 700.0f

enum D2SummonTargetKind {
    D2_SUMMON_TARGET_NONE = 0,
    D2_SUMMON_TARGET_HERO = 1,
    D2_SUMMON_TARGET_CREEP = 2,
    D2_SUMMON_TARGET_TOWER = 3,
    D2_SUMMON_TARGET_ROSHAN = 4,
    D2_SUMMON_TARGET_SUMMON = 7,
};

enum D2SummonDamageEffect {
    D2_SUMMON_DAMAGE_NORMAL = 0,
    D2_SUMMON_DAMAGE_HEX,
    D2_SUMMON_DAMAGE_MANA_DRAIN,
    D2_SUMMON_DAMAGE_DAGON,
};

enum D2Upgrade742 {
    D2_UPGRADE_SCEPTER_742 = 0, /* D */
    D2_UPGRADE_SHARD_742 = 1,   /* F */
};

#ifndef D2_REAL_STATE_TYPES_DEFINED
typedef struct D2Summon {
    float x, y, z, yaw;
    float hp, max_hp, mp, max_mp;
    float dmg, armor, mr, move_speed, attack_range, attack_cd, bat, proj_speed;
    float lifetime, dmg_dealt_mult, dmg_taken_mult, bounty_gold, bounty_xp;
    float vis_day, vis_night;
    int32_t owner_slot, kind;
    uint8_t team, is_illusion, is_clone, is_ward_unit, alive, vis_mask;
    int32_t order_cmd;
    float order_tx, order_ty;
    int32_t order_target_kind, order_target_idx;
} D2Summon;

typedef struct D2SummonTalentState {
    D2Summon summons[D2_MAX_SUMMONS];
    uint8_t talent_mask[D2_MAX_HEROES];
    uint8_t has_scepter[D2_MAX_HEROES];
    uint8_t has_shard[D2_MAX_HEROES];
    float cd_d[D2_MAX_HEROES];
    float cd_f[D2_MAX_HEROES];
    D2Projectile summon_projectiles[D2_MAX_PROJ];
} D2SummonTalentState;
#endif

typedef struct D2TalentAggregate742 {
    const D2HeroMeta742 *meta;
    uint8_t talent_mask, has_scepter, has_shard;
    float stats[D2_TALENT_KIND_COUNT_742];
} D2TalentAggregate742;

DOTA_HD int d2_talent_can_learn(const D2SummonTalentState *st, int owner_slot,
                               int level, int tier, int side) {
    if (owner_slot < 0 || owner_slot >= D2_MAX_HEROES ||
        tier < 0 || tier >= 4 || side < 0 || side > 1) return 0;
    unsigned mask = st->talent_mask[owner_slot];
    unsigned choice = 1u << (2 * tier + side);
    if (mask & choice) return 0;
    unsigned opposite = 1u << (2 * tier + (1 - side));
    int required_level = (mask & opposite) ? 27 + tier : 10 + 5 * tier;
    return level >= required_level;
}

/* Each unlocked choice uses its own talent point, tracked by the learned mask. */
DOTA_HD int d2_talent_learn(D2SummonTalentState *st, int owner_slot, const D2Hero *hero,
                           int tier, int side) {
    if (!d2_find_hero_meta_742(hero->hero_id) ||
        !d2_talent_can_learn(st, owner_slot, hero->level, tier, side)) return 0;
    st->talent_mask[owner_slot] |= (uint8_t)(1u << (2 * tier + side));
    return 1;
}

DOTA_HD D2TalentAggregate742 d2_talent_aggregate(const D2SummonTalentState *st,
                                                int owner_slot, int hero_id) {
    D2TalentAggregate742 result = {};
    if (owner_slot < 0 || owner_slot >= D2_MAX_HEROES) return result;
    result.meta = d2_find_hero_meta_742(hero_id);
    if (!result.meta) return result;
    result.talent_mask = st->talent_mask[owner_slot];
    result.has_scepter = st->has_scepter[owner_slot] && result.meta->has_scepter_ability;
    result.has_shard = st->has_shard[owner_slot] && result.meta->has_shard_ability;
    for (int i = 0; i < D2_TALENTS_PER_HERO_742; ++i) {
        const D2TalentSpec742 *talent = &result.meta->talents[i];
        if (!(result.talent_mask & (1u << i)) || talent->kind == D2_TALENT_ABILITY_742) continue;
        result.stats[talent->kind] += talent->value;
    }
    float attributes = result.stats[D2_TALENT_ALL_STATS_742];
    result.stats[D2_TALENT_STRENGTH_742] += attributes;
    result.stats[D2_TALENT_AGILITY_742] += attributes;
    result.stats[D2_TALENT_INTELLIGENCE_742] += attributes;
    result.stats[D2_TALENT_HP_742] += result.stats[D2_TALENT_HERO_AND_SUMMON_HP_742];
    result.stats[D2_TALENT_MOVE_SPEED_742] += result.stats[D2_TALENT_HERO_AND_SUMMON_MOVE_SPEED_742];
    return result;
}

DOTA_HD float d2_talent_apply_modifiers_742(float value, int ability_id, uint32_t field,
                                           int rank_index, int first, int count) {
    const D2AbilityModifier742 *mods = d2_ability_modifiers_742_table() + first;
    for (int i = 0; i < count; ++i) {
        const D2AbilityModifier742 *mod = &mods[i];
        if (mod->ability_id != ability_id || mod->field_id != field) continue;
        float amount = mod->value[rank_index];
        switch (mod->op) {
            case D2_VALUE_ADD_742: value += amount; break;
            case D2_VALUE_SET_742: value = amount; break;
            case D2_VALUE_MULTIPLY_742: value *= amount; break;
            case D2_VALUE_PERCENT_742: value *= 1.0f + amount * 0.01f; break;
        }
    }
    return value;
}

/* Rank is one-based. Callers supply the base value, including any level scaling. */
DOTA_HD float d2_talent_ability_value_742(const D2TalentAggregate742 *agg, int ability_id,
                                        uint32_t field, int rank, float base_value) {
    if (!agg->meta || rank < 1) return base_value;
    int index = rank > 4 ? 3 : rank - 1;
    float value = base_value;
    for (int i = 0; i < D2_TALENTS_PER_HERO_742; ++i) {
        if (!(agg->talent_mask & (1u << i))) continue;
        const D2TalentSpec742 *talent = &agg->meta->talents[i];
        value = d2_talent_apply_modifiers_742(value, ability_id, field, index,
                                              talent->first_modifier, talent->modifier_count);
    }
    for (int i = 0; i < 2; ++i) {
        if (!(i == D2_UPGRADE_SCEPTER_742 ? agg->has_scepter : agg->has_shard)) continue;
        const D2UpgradeSpec742 *upgrade = &agg->meta->upgrades[i];
        value = d2_talent_apply_modifiers_742(value, ability_id, field, index,
                                              upgrade->first_modifier, upgrade->modifier_count);
    }
    return value;
}

/* ability_id == 0 selects the first castable grant. The caller executes the spell
 * after validating its target and mana, then uses this function to start its D/F CD. */
DOTA_HD const D2GrantedAbility742 *d2_upgrade_start_cooldown_742(
    D2SummonTalentState *st, int owner_slot, int hero_id, int upgrade, int ability_id, int rank) {
    if (owner_slot < 0 || owner_slot >= D2_MAX_HEROES || upgrade < 0 || upgrade > 1 || rank < 1) return 0;
    float *cd = upgrade == D2_UPGRADE_SCEPTER_742 ? &st->cd_d[owner_slot] : &st->cd_f[owner_slot];
    if (*cd > 0.0f) return 0;
    D2TalentAggregate742 agg = d2_talent_aggregate(st, owner_slot, hero_id);
    if (!(upgrade == D2_UPGRADE_SCEPTER_742 ? agg.has_scepter : agg.has_shard)) return 0;
    const D2UpgradeSpec742 *spec = &agg.meta->upgrades[upgrade];
    const D2GrantedAbility742 *grants = d2_granted_abilities_742_table() + spec->first_grant;
    int index = rank > 4 ? 3 : rank - 1;
    for (int i = 0; i < spec->grant_count; ++i) {
        const D2GrantedAbility742 *grant = &grants[i];
        if (!grant->castable || (ability_id && grant->ability_id != ability_id)) continue;
        *cd = fmaxf(0.0f, d2_talent_ability_value_742(&agg, grant->ability_id,
            d2_ability_field_id_742("AbilityCooldown"), rank, grant->cooldown[index]));
        return grant;
    }
    return 0;
}

DOTA_HD int d2_summon_reserve(D2SummonTalentState *st, const D2EnvState *env,
                             int owner_slot, float x, float y, float z, float lifetime) {
    if (owner_slot < 0 || owner_slot >= D2_MAX_HEROES ||
        env->heroes[owner_slot].max_hp <= 0.0f || env->heroes[owner_slot].team > 1) return -1;
    for (int i = 0; i < D2_MAX_SUMMONS; ++i) {
        D2Summon *s = &st->summons[i];
        if (s->alive) continue;
        for (int j = 0; j < D2_MAX_SUMMONS; ++j) {
            D2Summon *other = &st->summons[j];
            if (!other->alive || other->order_target_kind != D2_SUMMON_TARGET_SUMMON ||
                other->order_target_idx != i) continue;
            other->order_cmd = D2_CMD_NOOP;
            other->order_target_kind = D2_SUMMON_TARGET_NONE;
            other->order_target_idx = -1;
        }
        for (int p = 0; p < D2_MAX_PROJ; ++p) {
            D2Projectile *proj = &st->summon_projectiles[p];
            if (proj->active && proj->dst_kind == D2_SUMMON_TARGET_SUMMON && proj->dst_idx == i)
                proj->active = 0;
        }
        *s = D2Summon{};
        s->owner_slot = owner_slot;
        s->team = env->heroes[owner_slot].team;
        s->x = x; s->y = y; s->z = z;
        s->yaw = env->heroes[owner_slot].yaw;
        s->alive = 1u;
        s->vis_mask = (uint8_t)(1u << s->team);
        s->lifetime = lifetime > 0.0f ? lifetime : -1.0f;
        s->dmg_dealt_mult = s->dmg_taken_mult = 1.0f;
        s->order_target_idx = -1;
        return i;
    }
    return -1;
}

DOTA_HD int d2_summon_spawn_unit(D2EnvState *env, D2SummonTalentState *st, int owner_slot,
                                int kind, float x, float y, float z, float lifetime) {
    const D2SummonTemplate742 *spec = d2_summon_template_742(kind);
    if (!spec) return -1;
    int index = d2_summon_reserve(st, env, owner_slot, x, y, z, lifetime);
    if (index < 0) return index;
    D2Summon *s = &st->summons[index];
    D2TalentAggregate742 agg = d2_talent_aggregate(st, owner_slot, env->heroes[owner_slot].hero_id);
    s->kind = kind;
    s->hp = s->max_hp = spec->hp + agg.stats[D2_TALENT_HERO_AND_SUMMON_HP_742];
    s->mp = s->max_mp = spec->mp;
    s->dmg = spec->dmg;
    s->armor = spec->armor;
    s->mr = spec->mr;
    s->move_speed = spec->move_speed;
    if (s->move_speed > 0.0f) s->move_speed += agg.stats[D2_TALENT_HERO_AND_SUMMON_MOVE_SPEED_742];
    s->attack_range = spec->attack_range;
    s->bat = spec->bat;
    s->proj_speed = spec->proj_speed;
    s->bounty_gold = spec->bounty_gold;
    s->bounty_xp = spec->bounty_xp;
    s->is_ward_unit = spec->is_ward_unit;
    s->vis_day = spec->vis_day; s->vis_night = spec->vis_night;
    return index;
}

DOTA_HD int d2_summon_spawn_copy(D2EnvState *env, D2SummonTalentState *st, int owner_slot,
                                int source_slot, float x, float y, float z, float lifetime,
                                int kind, float dealt, float taken, float gold, float xp) {
    if (source_slot < 0 || source_slot >= D2_MAX_HEROES || dealt < 0.0f || taken < 0.0f) return -1;
    const D2Hero *hero = &env->heroes[source_slot];
    if (!hero->alive || hero->hp <= 0.0f || hero->max_hp <= 0.0f) return -1;
    int index = d2_summon_reserve(st, env, owner_slot, x, y, z, lifetime);
    if (index < 0) return index;
    D2Summon *s = &st->summons[index];
    s->kind = kind;
    s->is_illusion = kind == D2_SUMMON_ILLUSION_742;
    s->is_clone = kind == D2_SUMMON_CLONE_742;
    s->hp = hero->hp; s->max_hp = hero->max_hp;
    s->mp = hero->mp; s->max_mp = hero->max_mp;
    s->yaw = hero->yaw;
    s->dmg = hero->base_dmg;
    s->armor = hero->armor;
    s->mr = hero->magic_resist;
    s->move_speed = hero->move_speed;
    s->attack_range = hero->attack_range;
    s->bat = hero->bat;
    s->proj_speed = hero->proj_speed;
    s->dmg_dealt_mult = dealt; s->dmg_taken_mult = taken;
    s->bounty_gold = gold; s->bounty_xp = xp;
    D2TalentAggregate742 agg = d2_talent_aggregate(st, source_slot, hero->hero_id);
    float day = agg.meta ? agg.meta->vis_day : D2_SIM_HERO_VIS_DAY;
    float night = agg.meta ? agg.meta->vis_night : D2_SIM_HERO_VIS_NIGHT;
    s->vis_day = s->is_illusion ? 800.0f : day;
    s->vis_night = (s->is_illusion ? 400.0f : night) + agg.stats[D2_TALENT_NIGHT_VISION_742];
    return index;
}

DOTA_HD int d2_summon_spawn_illusion(D2EnvState *env, D2SummonTalentState *st, int owner_slot,
                                    int source_slot, float x, float y, float z, float lifetime,
                                    float dealt, float taken, float gold, float xp) {
    return d2_summon_spawn_copy(env, st, owner_slot, source_slot, x, y, z, lifetime,
                                 D2_SUMMON_ILLUSION_742, dealt, taken, gold, xp);
}

DOTA_HD int d2_summon_spawn_clone(D2EnvState *env, D2SummonTalentState *st, int owner_slot,
                                 int source_slot, float x, float y, float z, float lifetime,
                                 float gold, float xp) {
    return d2_summon_spawn_copy(env, st, owner_slot, source_slot, x, y, z, lifetime,
                                 D2_SUMMON_CLONE_742, 1.0f, 1.0f, gold, xp);
}

DOTA_HD void d2_summon_kill(D2Summon *s) {
    s->hp = 0.0f;
    s->alive = 0u;
    s->vis_mask = 0u;
}

/* Damage is after armor/MR mitigation. The return value signals a new death. */
DOTA_HD int d2_summon_apply_damage(D2Summon *s, float damage, int effect,
                                  float *bounty_gold, float *bounty_xp) {
    if (bounty_gold) *bounty_gold = 0.0f;
    if (bounty_xp) *bounty_xp = 0.0f;
    if (!s->alive) return 0;
    int dispel = s->is_illusion && (effect == D2_SUMMON_DAMAGE_HEX ||
        effect == D2_SUMMON_DAMAGE_MANA_DRAIN || effect == D2_SUMMON_DAMAGE_DAGON);
    if (!dispel) {
        if (!(damage > 0.0f)) return 0;
        s->hp -= damage * s->dmg_taken_mult;
        if (s->hp > 0.0f) return 0;
    }
    d2_summon_kill(s);
    if (bounty_gold) *bounty_gold = s->bounty_gold;
    if (bounty_xp) *bounty_xp = s->bounty_xp;
    return 1;
}

/* Attack commands use the corresponding entity kind. A hero attack command
 * may also use D2_SUMMON_TARGET_SUMMON to target another managed summon. */
DOTA_HD void d2_summon_issue_order(D2SummonTalentState *st, int owner_slot, int cmd,
                                  float tx, float ty, int target_kind, int target_idx) {
    if (owner_slot < 0 || owner_slot >= D2_MAX_HEROES) return;
    switch (cmd) {
        case D2_CMD_ATTACK_HERO:
            if (target_kind != D2_SUMMON_TARGET_SUMMON) target_kind = D2_SUMMON_TARGET_HERO;
            break;
        case D2_CMD_ATTACK_CREEP: target_kind = D2_SUMMON_TARGET_CREEP; break;
        case D2_CMD_ATTACK_TOWER: target_kind = D2_SUMMON_TARGET_TOWER; break;
        case D2_CMD_ATTACK_ROSHAN:
            target_kind = D2_SUMMON_TARGET_ROSHAN;
            target_idx = 0;
            break;
        case D2_CMD_NOOP:
        case D2_CMD_MOVE:
        case D2_CMD_STOP:
            target_kind = D2_SUMMON_TARGET_NONE;
            target_idx = -1;
            break;
        default: return;
    }
    for (int i = 0; i < D2_MAX_SUMMONS; ++i) {
        D2Summon *s = &st->summons[i];
        if (!s->alive || s->owner_slot != owner_slot) continue;
        s->order_cmd = cmd;
        s->order_tx = fminf(D2_MAP_HALF, fmaxf(-D2_MAP_HALF, tx));
        s->order_ty = fminf(D2_MAP_HALF, fmaxf(-D2_MAP_HALF, ty));
        s->order_target_kind = target_kind;
        s->order_target_idx = target_idx;
    }
}

typedef struct D2SummonTarget {
    float x, y, z;
    uint8_t visible;
} D2SummonTarget;

DOTA_HD int d2_summon_target(const D2EnvState *env, const D2SummonTalentState *st,
                            int team, int kind, int index, D2SummonTarget *target) {
    if (index < 0) return 0;
    unsigned mask = 1u << team;
    switch (kind) {
        case D2_SUMMON_TARGET_HERO: {
            if (index >= D2_MAX_HEROES) return 0;
            const D2Hero *h = &env->heroes[index];
            if (!h->alive || h->team == team || h->aegis_reincarnate_timer > 0.0f) return 0;
            if (h->invis && !d2_sim_hero_revealed_by_enemy(env, h)) return 0;
            *target = D2SummonTarget{h->x, h->y, h->z, (uint8_t)(h->vis_mask & mask)};
            return 1;
        }
        case D2_SUMMON_TARGET_CREEP: {
            if (index >= D2_MAX_CREEPS) return 0;
            const D2Creep *c = &env->creeps[index];
            if (!c->alive || (c->team == team && !c->is_neutral)) return 0;
            *target = D2SummonTarget{c->x, c->y, c->z, (uint8_t)(c->vis_mask & mask)};
            return 1;
        }
        case D2_SUMMON_TARGET_TOWER: {
            if (index >= env->num_towers || index >= D2_MAX_TOWERS) return 0;
            const D2Tower *t = &env->towers[index];
            if (!t->alive || t->team == team || d2_sim_tower_invulnerable(env, index)) return 0;
            *target = D2SummonTarget{t->x, t->y, t->z, 0};
            return 1;
        }
        case D2_SUMMON_TARGET_ROSHAN: {
            if (index != 0 || !env->roshan.alive) return 0;
            *target = D2SummonTarget{env->roshan.x, env->roshan.y, 0.0f, 0};
            return 1;
        }
        case D2_SUMMON_TARGET_SUMMON: {
            if (index >= D2_MAX_SUMMONS) return 0;
            const D2Summon *s = &st->summons[index];
            if (!s->alive || s->team == team) return 0;
            *target = D2SummonTarget{s->x, s->y, s->z, (uint8_t)(s->vis_mask & mask)};
            return 1;
        }
        default: return 0;
    }
}

DOTA_HD float d2_summon_dist2(float x, float y, float tx, float ty) {
    float dx = tx - x, dy = ty - y;
    return dx * dx + dy * dy;
}

DOTA_HD int d2_summon_source_sees(const D2MapData *map, float x, float y, float z,
                                 float radius, float tx, float ty, float tz) {
    if (!(radius > 0.0f)) return 0;
    return map ? d2_sim_source_sees(map, x, y, z, radius, tx, ty, tz)
               : d2_summon_dist2(x, y, tx, ty) <= radius * radius;
}

DOTA_HD float d2_summon_hero_vision(const D2SummonTalentState *st, int slot, int id, int day) {
    D2TalentAggregate742 agg = d2_talent_aggregate(st, slot, id);
    float base = day ? D2_SIM_HERO_VIS_DAY : D2_SIM_HERO_VIS_NIGHT;
    if (agg.meta) base = day ? agg.meta->vis_day : agg.meta->vis_night;
    return base + (day ? 0.0f : agg.stats[D2_TALENT_NIGHT_VISION_742]);
}

DOTA_HD int d2_summon_enemy_sees(const D2EnvState *env, const D2SummonTalentState *st,
                                const D2MapData *map, const D2Summon *s, int day) {
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *h = &env->heroes[i];
        if (h->alive && h->team != s->team &&
            d2_summon_source_sees(map, h->x, h->y, h->z,
                d2_summon_hero_vision(st, i, h->hero_id, day), s->x, s->y, s->z)) return 1;
    }
    for (int i = 0; i < env->num_towers && i < D2_MAX_TOWERS; ++i) {
        const D2Tower *t = &env->towers[i];
        if (t->alive && t->team != s->team &&
            d2_summon_source_sees(map, t->x, t->y, t->z, day ? D2_SIM_TOWER_VIS_DAY : D2_SIM_TOWER_VIS_NIGHT,
                                  s->x, s->y, s->z)) return 1;
    }
    for (int i = 0; i < D2_MAX_CREEPS; ++i) {
        const D2Creep *c = &env->creeps[i];
        if (c->alive && !c->is_neutral && c->team != s->team &&
            d2_summon_source_sees(map, c->x, c->y, c->z, D2_SIM_CREEP_VIS, s->x, s->y, s->z)) return 1;
    }
    for (int i = 0; i < D2_MAX_WARDS; ++i) {
        const D2Ward *w = &env->wards[i];
        if (w->active && w->team != s->team && w->ward_type == 0 &&
            d2_summon_source_sees(map, w->x, w->y, map ? d2_sim_map_z(map, w->x, w->y) : 0.0f,
                                  1600.0f, s->x, s->y, s->z)) return 1;
    }
    for (int i = 0; i < D2_MAX_SUMMONS; ++i) {
        const D2Summon *other = &st->summons[i];
        if (other->alive && other->team != s->team &&
            d2_summon_source_sees(map, other->x, other->y, other->z,
                (day ? other->vis_day : other->vis_night), s->x, s->y, s->z)) return 1;
    }
    return 0;
}

DOTA_HD int d2_summon_target_visible(const D2MapData *map, const D2Summon *s,
                                    float vision, const D2SummonTarget *target) {
    return target->visible || d2_summon_source_sees(map, s->x, s->y, s->z, vision,
                                                    target->x, target->y, target->z);
}

DOTA_HD void d2_summon_assist(const D2EnvState *env, const D2SummonTalentState *st,
                              const D2MapData *map, const D2Summon *s, float vision,
                              int *kind, int *index, D2SummonTarget *target) {
    const D2Hero *owner = &env->heroes[s->owner_slot];
    float best = D2_SUMMON_ASSIST_RANGE * D2_SUMMON_ASSIST_RANGE;
    if (owner->alive && d2_summon_target(env, st, s->team,
            owner->attack_target_kind, owner->attack_target_idx, target) &&
        d2_summon_dist2(s->x, s->y, target->x, target->y) <= best &&
        d2_summon_target_visible(map, s, vision, target)) {
        *kind = owner->attack_target_kind;
        *index = owner->attack_target_idx;
        return;
    }
    for (int candidate_kind = D2_SUMMON_TARGET_HERO; candidate_kind <= D2_SUMMON_TARGET_SUMMON; ++candidate_kind) {
        int count;
        switch (candidate_kind) {
            case D2_SUMMON_TARGET_HERO: count = D2_MAX_HEROES; break;
            case D2_SUMMON_TARGET_CREEP: count = D2_MAX_CREEPS; break;
            case D2_SUMMON_TARGET_TOWER: count = env->num_towers; break;
            case D2_SUMMON_TARGET_SUMMON: count = D2_MAX_SUMMONS; break;
            default: continue;
        }
        for (int i = 0; i < count; ++i) {
            D2SummonTarget candidate;
            if (!d2_summon_target(env, st, s->team, candidate_kind, i, &candidate)) continue;
            float distance = d2_summon_dist2(s->x, s->y, candidate.x, candidate.y);
            if (distance > best || (distance == best && *kind != D2_SUMMON_TARGET_NONE)) continue;
            if (!d2_summon_target_visible(map, s, vision, &candidate)) continue;
            best = distance;
            *kind = candidate_kind;
            *index = i;
            *target = candidate;
        }
    }
}

DOTA_HD void d2_summon_move(D2Summon *s, const D2MapData *map,
                            float x, float y, float stop_range, float dt) {
    float tx = fminf(D2_MAP_HALF, fmaxf(-D2_MAP_HALF, x));
    float ty = fminf(D2_MAP_HALF, fmaxf(-D2_MAP_HALF, y));
    float dx = tx - s->x, dy = ty - s->y;
    float distance = sqrtf(dx * dx + dy * dy);
    if (distance <= 0.001f) return;
    s->yaw = atan2f(dy, dx);
    if (s->move_speed <= 0.0f || distance <= stop_range) return;
    float step = fminf(distance - stop_range, s->move_speed * dt);
    const D2SummonTemplate742 *spec = d2_summon_template_742(s->kind);
    if (map && !(spec && spec->flying)) {
        d2_sim_move_step_goal(map, &s->x, &s->y, dx / distance, dy / distance, step, tx, ty);
    } else {
        s->x += dx / distance * step;
        s->y += dy / distance * step;
    }
    if (map) s->z = d2_sim_map_z(map, s->x, s->y);
}

DOTA_HD void d2_summon_attack_hit(D2EnvState *env, D2SummonTalentState *st, int owner_slot,
                                 int team, int kind, int index, float damage) {
    switch (kind) {
        case D2_SUMMON_TARGET_HERO: d2_sim_damage_hero(env, index, damage, 1, owner_slot, team, 1); break;
        case D2_SUMMON_TARGET_CREEP: d2_sim_damage_creep(env, index, damage, 1, owner_slot, team, 0); break;
        case D2_SUMMON_TARGET_TOWER: d2_sim_damage_tower(env, index, damage, team); break;
        case D2_SUMMON_TARGET_ROSHAN: d2_sim_damage_roshan(env, damage, 1, owner_slot, team); break;
        case D2_SUMMON_TARGET_SUMMON: {
            D2Summon *target = &st->summons[index];
            float gold, xp;
            if (d2_summon_apply_damage(target, damage * d2_sim_armor_multiplier(target->armor),
                                       D2_SUMMON_DAMAGE_NORMAL, &gold, &xp)) {
                env->heroes[owner_slot].gold += gold;
                if (xp > 0.0f) d2_sim_add_xp(&env->heroes[owner_slot], xp);
            }
            break;
        }
    }
}

DOTA_HD int d2_summon_attack(D2EnvState *env, D2SummonTalentState *st, const D2Summon *s,
                             int kind, int index) {
    float damage = s->dmg * s->dmg_dealt_mult;
    if (s->proj_speed <= 0.0f) {
        d2_summon_attack_hit(env, st, s->owner_slot, s->team, kind, index, damage);
        return 1;
    }
    for (int i = 0; i < D2_MAX_PROJ; ++i) {
        D2Projectile *p = &st->summon_projectiles[i];
        if (p->active) continue;
        *p = D2Projectile{};
        p->active = 1u;
        p->x = s->x; p->y = s->y;
        p->speed = s->proj_speed;
        p->dmg = damage;
        p->src_idx = s->owner_slot;
        p->dst_kind = kind; p->dst_idx = index;
        p->team = s->team;
        return 1;
    }
    return 0;
}

DOTA_HD void d2_summon_projectiles_tick(D2EnvState *env, D2SummonTalentState *st, float dt) {
    for (int i = 0; i < D2_MAX_PROJ; ++i) {
        D2Projectile *p = &st->summon_projectiles[i];
        if (!p->active) continue;
        D2SummonTarget target = {};
        if (!d2_summon_target(env, st, p->team, p->dst_kind, p->dst_idx, &target)) {
            p->active = 0u;
            continue;
        }
        float dx = target.x - p->x, dy = target.y - p->y;
        float distance = sqrtf(dx * dx + dy * dy);
        float step = p->speed * dt;
        if (distance <= step + 16.0f) {
            p->active = 0u;
            d2_summon_attack_hit(env, st, p->src_idx, p->team, p->dst_kind, p->dst_idx, p->dmg);
        } else {
            p->x += dx / distance * step;
            p->y += dy / distance * step;
        }
    }
}

DOTA_HD_NOINLINE void d2_summon_tick_all(D2EnvState *env, D2SummonTalentState *st, const D2MapData *map, float dt) {
    if (!(dt > 0.0f)) return;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        st->cd_d[i] = fmaxf(0.0f, st->cd_d[i] - dt);
        st->cd_f[i] = fmaxf(0.0f, st->cd_f[i] - dt);
    }
    for (int i = 0; i < D2_MAX_SUMMONS; ++i) {
        D2Summon *s = &st->summons[i];
        if (!s->alive) continue;
        if (s->lifetime >= 0.0f) {
            s->lifetime = fmaxf(0.0f, s->lifetime - dt);
            if (s->lifetime <= 0.0f) d2_summon_kill(s);
        }
        s->attack_cd = fmaxf(0.0f, s->attack_cd - dt);
    }
    d2_summon_projectiles_tick(env, st, dt);
    int day = d2_sim_is_day(env->tick);
    for (int i = 0; i < D2_MAX_SUMMONS; ++i) {
        D2Summon *s = &st->summons[i];
        if (!s->alive || s->order_cmd == D2_CMD_STOP) continue;
        if (s->order_cmd == D2_CMD_MOVE) {
            d2_summon_move(s, map, s->order_tx, s->order_ty, 0.0f, dt);
            if (d2_summon_dist2(s->x, s->y, s->order_tx, s->order_ty) < 0.01f)
                s->order_cmd = D2_CMD_NOOP;
            continue;
        }

        int kind = s->order_target_kind;
        int index = s->order_target_idx;
        D2SummonTarget target = {};
        float vision = day ? s->vis_day : s->vis_night;
        if (kind != D2_SUMMON_TARGET_NONE &&
            (!d2_summon_target(env, st, s->team, kind, index, &target) ||
             !d2_summon_target_visible(map, s, vision, &target))) {
            kind = s->order_target_kind = D2_SUMMON_TARGET_NONE;
            index = s->order_target_idx = -1;
            s->order_cmd = D2_CMD_NOOP;
        }
        if (s->dmg <= 0.0f || s->dmg_dealt_mult <= 0.0f) continue;
        if (kind == D2_SUMMON_TARGET_NONE)
            d2_summon_assist(env, st, map, s, vision, &kind, &index, &target);
        if (kind == D2_SUMMON_TARGET_NONE) continue;

        float distance2 = d2_summon_dist2(s->x, s->y, target.x, target.y);
        if (distance2 > s->attack_range * s->attack_range) {
            d2_summon_move(s, map, target.x, target.y, s->attack_range, dt);
        } else {
            if (distance2 > 0.0f) s->yaw = atan2f(target.y - s->y, target.x - s->x);
            if (s->attack_cd <= 0.0f && d2_summon_attack(env, st, s, kind, index))
                s->attack_cd = s->bat > 0.0f ? s->bat : 1.7f;
        }
    }
    for (int i = 0; i < D2_MAX_SUMMONS; ++i) {
        D2Summon *s = &st->summons[i];
        if (!s->alive) continue;
        s->vis_mask = d2_summon_enemy_sees(env, st, map, s, day) ? 3u : (uint8_t)(1u << s->team);
    }
}

#endif
