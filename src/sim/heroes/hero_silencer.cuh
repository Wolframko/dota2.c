#ifndef DOTA2_HERO_SILENCER_CUH
#define DOTA2_HERO_SILENCER_CUH

#include "hero_common.cuh"

/*
 * Silencer (npc_dota_hero_silencer, hero_id = 75) - clean-room Patch 7.42
 * numeric kit:
 *   Q Arcane Curse: 850 range, 350 radius, 20/40/60/80 instant magic +
 *       16/24/32/40 magic per second for 6s, -16/-19/-22/-25% MS slow,
 *       22/20/18/16s CD, 120/130/140/150 mana, 0.3s cast point.
 *   W Glaives of Wisdom: passive attack modifier, +35/50/65/80% of INT as
 *       pure bonus damage, steals 2/3/4/5 INT for 10/20/30/40s
 *       (debuff linger 3/4/5/6s), 12/14/16/18 mana, 0s CD.
 *   E Last Word: 900 range, 4s delay magical nuke of 120/160/200/240 +
 *       100/150/200/250% of INT, then silences for 3/4/5/6s,
 *       22/18/14/10s CD, 100/105/110/115 mana, 0.3s cast point.
 *   R Global Silence: global enemy hero silence 4.5/5.25/6s,
 *       BKB-piercing, 120s CD, 300/450/600 mana, 0.3s cast point.
 */

#define D2_MOD_SIL_ARCANE_CURSE 57301u
#define D2_MOD_SIL_GLAIVES_PASSIVE 57302u
#define D2_MOD_SIL_GLAIVES_STEAL_BUFF 57303u
#define D2_MOD_SIL_GLAIVES_STEAL_DEBUFF 57304u
#define D2_MOD_SIL_LAST_WORD_MARK 57305u
#define D2_MOD_SIL_LAST_WORD_SILENCE 57306u
#define D2_MOD_SIL_GLOBAL_SILENCE 57307u
#define D2_FX_SIL_LAST_WORD 57310u

DOTA_HD int d2_hero_silencer_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_silencer_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD float d2_hero_silencer_arcane_curse_radius(void) {
    return 350.0f;
}

DOTA_HD float d2_hero_silencer_arcane_curse_cast_range(void) {
    return 850.0f;
}

DOTA_HD float d2_hero_silencer_arcane_curse_application_damage(int rank) {
    static const float v[4] = { 20.0f, 40.0f, 60.0f, 80.0f };
    return v[d2_hero_silencer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_silencer_arcane_curse_damage(int rank) {
    static const float v[4] = { 16.0f, 24.0f, 32.0f, 40.0f };
    return v[d2_hero_silencer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_silencer_arcane_curse_slow_pct(int rank) {
    static const float v[4] = { 16.0f, 19.0f, 22.0f, 25.0f };
    return v[d2_hero_silencer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_silencer_arcane_curse_duration(void) {
    return 6.0f;
}

DOTA_HD float d2_hero_silencer_glaives_int_pct(int rank) {
    static const float v[4] = { 0.35f, 0.50f, 0.65f, 0.80f };
    return v[d2_hero_silencer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_silencer_glaives_bonus_damage(int rank,
                                                    float int_stat) {
    if (int_stat < 0.0f) int_stat = 0.0f;
    return int_stat * d2_hero_silencer_glaives_int_pct(rank);
}

DOTA_HD int d2_hero_silencer_glaives_int_steal(int rank) {
    static const int v[4] = { 2, 3, 4, 5 };
    return v[d2_hero_silencer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_silencer_glaives_int_steal_duration(int rank) {
    static const float v[4] = { 10.0f, 20.0f, 30.0f, 40.0f };
    return v[d2_hero_silencer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_silencer_glaives_linger_duration(int rank) {
    static const float v[4] = { 3.0f, 4.0f, 5.0f, 6.0f };
    return v[d2_hero_silencer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_silencer_glaives_silence_duration(void) {
    return 2.5f;
}

DOTA_HD float d2_hero_silencer_last_word_base_damage(int rank) {
    static const float v[4] = { 120.0f, 160.0f, 200.0f, 240.0f };
    return v[d2_hero_silencer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_silencer_last_word_int_multiplier(int rank) {
    static const float v[4] = { 1.0f, 1.5f, 2.0f, 2.5f };
    return v[d2_hero_silencer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_silencer_last_word_damage(int rank, float int_stat) {
    if (int_stat < 0.0f) int_stat = 0.0f;
    return d2_hero_silencer_last_word_base_damage(rank)
         + d2_hero_silencer_last_word_int_multiplier(rank) * int_stat;
}

DOTA_HD float d2_hero_silencer_last_word_delay(void) {
    return 4.0f;
}

DOTA_HD float d2_hero_silencer_last_word_silence_duration(int rank) {
    static const float v[4] = { 3.0f, 4.0f, 5.0f, 6.0f };
    return v[d2_hero_silencer_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_silencer_last_word_cast_range(void) {
    return 900.0f;
}

DOTA_HD float d2_hero_silencer_global_silence_duration(int rank) {
    static const float v[3] = { 4.5f, 5.25f, 6.0f };
    return v[d2_hero_silencer_clamp3(rank) - 1];
}

/* Patch 7.42 Silencer INT from level (base 25, +2.9/level, +2 attr at 15-22). */
DOTA_HD float d2_hero_silencer_int_stat(const D2EnvState *env,
                                        const D2HeroExtState *ext,
                                        int caster) {
    float intel = 25.0f;
    if (env && caster >= 0 && caster < D2_MAX_HEROES) {
        int lvl = env->heroes[caster].level;
        if (lvl < 1) lvl = 1;
        if (lvl > 30) lvl = 30;
        float bonus = 0.0f;
        if (lvl >= 15) bonus += 2.0f;
        if (lvl >= 16) bonus += 2.0f;
        if (lvl >= 17) bonus += 2.0f;
        if (lvl >= 19) bonus += 2.0f;
        if (lvl >= 20) bonus += 2.0f;
        if (lvl >= 21) bonus += 2.0f;
        if (lvl >= 22) bonus += 2.0f;
        intel = 25.0f + 2.9f * (float)(lvl - 1) + bonus;
    }
    if (ext && caster >= 0 && caster < D2_MAX_HEROES) {
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            const D2Modifier *m = &ext->mods[caster].mods[i];
            if (m->active && m->mod_id == D2_MOD_SIL_GLAIVES_STEAL_BUFF) {
                intel += (float)(m->stacks > 0 ? m->stacks : 1);
                break;
            }
        }
    }
    return intel;
}

/* Apply Glaives INT steal on `target` and grant the stolen INT to caster. */
DOTA_HD int d2_hero_silencer_glaives_steal_int(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, int target) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES || target == caster) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 1);
    if (rank <= 0) return 0;
    rank = d2_hero_silencer_clamp4(rank);
    int steal = d2_hero_silencer_glaives_int_steal(rank);
    float dur = d2_hero_silencer_glaives_int_steal_duration(rank);
    for (int pass = 0; pass < 2; ++pass) {
        int who = (pass == 0) ? target : caster;
        D2Modifier spec{};
        spec.mod_id = (pass == 0) ? D2_MOD_SIL_GLAIVES_STEAL_DEBUFF
                                  : D2_MOD_SIL_GLAIVES_STEAL_BUFF;
        spec.caster_slot = (int8_t)caster;
        spec.flags = (pass == 0)
                         ? (uint8_t)(D2_MOD_FLAG_DEBUFF |
                                     D2_MOD_FLAG_DISPELLABLE |
                                     D2_MOD_FLAG_STACK_REFRESH)
                         : (uint8_t)D2_MOD_FLAG_STACK_REFRESH;
        spec.duration = dur;
        spec.max_stacks = 255;
        d2_hc_apply_mod(env, ext, who, &spec);
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            D2Modifier *m = &ext->mods[who].mods[i];
            if (m->active && m->mod_id == spec.mod_id &&
                m->caster_slot == (int8_t)caster) {
                int st = (int)m->stacks + (steal > 1 ? steal - 1 : 0);
                if (st > 255) st = 255;
                m->stacks = (uint8_t)st;
                m->duration = dur;
                m->remaining = dur;
                break;
            }
        }
    }
    return steal;
}

/*
 * Glaives of Wisdom attack: physical attack damage + pure INT-scaled bonus
 * damage (BKB-piercing) and INT steal.
 */
DOTA_HD int d2_hero_silencer_glaives_attack(D2EnvState *env,
                                            D2HeroExtState *ext, int caster,
                                            int target, float attack_dmg,
                                            float int_stat) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (target < 0 || target >= D2_MAX_HEROES || target == caster) return 0;
    D2Hero *h = &env->heroes[caster];
    D2Hero *t = &env->heroes[target];
    if (!h->alive || !t->alive || t->max_hp <= 0.0f) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, 1);
    if (rank <= 0) return 0;
    rank = d2_hero_silencer_clamp4(rank);
    if (attack_dmg > 0.0f) {
        d2_hc_deal_hero_damage(env, ext, caster, target, attack_dmg,
                               D2_DMG_PHYSICAL, 0);
    }
    float bonus = d2_hero_silencer_glaives_bonus_damage(rank, int_stat);
    if (bonus > 0.0f && t->alive) {
        d2_hc_deal_hero_damage(env, ext, caster, target, bonus,
                               D2_DMG_PURE, 1);
    }
    if (t->alive) {
        d2_hero_silencer_glaives_steal_int(env, ext, caster, target);
    }
    return 1;
}

DOTA_HD int d2_hero_silencer_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q: Arcane Curse - AoE instant magic + magic DoT + MS slow. */
        int r4 = d2_hero_silencer_clamp4(rank);
        float cx = tx, cy = ty;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive &&
            env->heroes[target_idx].team != h->team) {
            cx = env->heroes[target_idx].x;
            cy = env->heroes[target_idx].y;
        } else if (fabsf(tx) < 1e-4f && fabsf(ty) < 1e-4f) {
            float best = d2_hero_silencer_arcane_curse_cast_range();
            best = best * best;
            int found = -1;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                D2Hero *e = &env->heroes[i];
                if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
                float dx = e->x - h->x, dy = e->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; found = i; }
            }
            if (found >= 0) {
                cx = env->heroes[found].x;
                cy = env->heroes[found].y;
            } else {
                cx = h->x;
                cy = h->y;
            }
        }
        float dx = cx - h->x, dy = cy - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        float maxr = d2_hero_silencer_arcane_curse_cast_range();
        if (d > maxr && d > 1e-4f) {
            cx = h->x + dx / d * maxr;
            cy = h->y + dy / d * maxr;
        }
        float rad = d2_hero_silencer_arcane_curse_radius();
        float r2 = rad * rad;
        float slow = d2_hero_silencer_arcane_curse_slow_pct(r4) * 0.01f;
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero *e = &env->heroes[i];
            if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
            float ex = e->x - cx, ey = e->y - cy;
            if (ex * ex + ey * ey > r2) continue;
            d2_hc_deal_hero_damage(
                env, ext, caster, i,
                d2_hero_silencer_arcane_curse_application_damage(r4),
                D2_DMG_MAGICAL, 0);
            if (e->alive && ext) {
                D2Modifier m{};
                m.mod_id = D2_MOD_SIL_ARCANE_CURSE;
                m.caster_slot = (int8_t)caster;
                m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
                m.duration = d2_hero_silencer_arcane_curse_duration();
                m.tick_interval = 1.0f;
                m.dot_dmg = d2_hero_silencer_arcane_curse_damage(r4);
                m.dot_dmg_type = D2_DMG_MAGICAL;
                m.delta_ms_pct = -slow;
                m.state_mask = D2_STATE_SILENCED;
                d2_hc_apply_mod(env, ext, i, &m);
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* W: Glaives of Wisdom passive marker (attack helper does damage). */
        if (!ext) return 0;
        D2Modifier m{};
        m.mod_id = D2_MOD_SIL_GLAIVES_PASSIVE;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = -1.0f;
        m.stacks = 1;
        m.max_stacks = 1;
        d2_hc_apply_mod(env, ext, caster, &m);
        return 1;
    }

    if (slot == 2) {
        /* E: Last Word - delayed magic nuke + silence. */
        int r4 = d2_hero_silencer_clamp4(rank);
        int tgt = -1;
        float maxr = d2_hero_silencer_last_word_cast_range();
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster) {
            D2Hero *cand = &env->heroes[target_idx];
            if (cand->alive && cand->max_hp > 0.0f &&
                cand->team != h->team) {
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
        D2Hero *t = &env->heroes[tgt];
        float int_stat = d2_hero_silencer_int_stat(env, ext, caster);
        float dmg = d2_hero_silencer_last_word_damage(r4, int_stat) * 1.2f;
        if (!ext) return 0;
        D2Thinker th{};
        th.effect_id = D2_FX_SIL_LAST_WORD;
        th.team = h->team;
        th.caster_slot = (int8_t)caster;
        th.dmg_type = D2_DMG_MAGICAL;
        th.pierces_bkb = 0u;
        th.apply_mod_flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        th.x = t->x;
        th.y = t->y;
        th.radius = 0.0f;
        th.delay = d2_hero_silencer_last_word_delay();
        th.duration = 0.0f;
        th.interval = 0.0f;
        th.dmg = dmg;
        th.apply_mod_id = D2_MOD_SIL_LAST_WORD_SILENCE;
        th.apply_mod_dur = d2_hero_silencer_last_word_silence_duration(r4);
        th.apply_state_mask = D2_STATE_SILENCED;
        th.apply_ms_pct = 0.0f;
        d2_thinker_spawn(ext->thinkers, &th);

        D2Modifier mark{};
        mark.mod_id = D2_MOD_SIL_LAST_WORD_MARK;
        mark.caster_slot = (int8_t)caster;
        mark.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        mark.duration = d2_hero_silencer_last_word_delay();
        d2_hc_apply_mod(env, ext, tgt, &mark);
        return 1;
    }

    /* slot == 3: Global Silence - global BKB-piercing enemy hero silence. */
    int r3 = d2_hero_silencer_clamp3(rank);
    if (!ext) return 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        D2Modifier m{};
        m.mod_id = D2_MOD_SIL_GLOBAL_SILENCE;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
        m.duration = d2_hero_silencer_global_silence_duration(r3);
        m.state_mask = D2_STATE_SILENCED;
        d2_hc_apply_mod(env, ext, i, &m);
    }
    return 1;
}

#endif /* DOTA2_HERO_SILENCER_CUH */
