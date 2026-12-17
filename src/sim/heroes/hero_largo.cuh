#ifndef DOTA2_HERO_LARGO_CUH
#define DOTA2_HERO_LARGO_CUH

#include "hero_common.cuh"

/*
 * Largo (npc_dota_hero_largo, hero_id = 155) - clean-room Patch 7.42 kit:
 *   Q Catchy Lick: unit target within 700u, basic dispel, pulls enemy
 *       235/265/295/325u (ally 375u), deals 85/170/255/340 magical damage
 *       to enemies and grants Largo +2.5/5/7.5/10 HP regen for 8s (+45%
 *       Encore duration = 11.6s).
 *   W Frogstomp: point AoE D2Thinker at 800u range, 0.5s delay, 350u radius,
 *       4/5/6/7 stomps 1s apart for 36/48/60/72 magical damage, 0.1s ministun
 *       and 12/18/24/30% slow.
 *   E Croak of Genius: friendly hero buff for 15/20/25/30s (+45% Encore =
 *       21.75/29/36.25/43.5s); -15 mana cost, 25/30/35/40% of damage dealt
 *       reverberates over 5s, duration reduced 0.5s per mana spend.
 *   R Amphibian Rhapsody: toggle 800u song mode; Groovin' stacks (max 5,
 *       5s) grant 2/3/4 armor per stack; Encore amplifies Largo buffs 45%.
 */

#define D2_MOD_LARGO_CATCHY_LICK_BUFF       15501u
#define D2_MOD_LARGO_CATCHY_LICK_KNOCKBACK  15502u
#define D2_MOD_LARGO_FROGSTOMP_SLOW         15503u
#define D2_MOD_LARGO_CROAK_OF_GENIUS        15504u
#define D2_MOD_LARGO_AMPHIBIAN_RHAPSODY     15505u
#define D2_MOD_LARGO_GROOVIN                15506u
#define D2_MOD_LARGO_SONG_DOUBLE_TIME       15507u
#define D2_MOD_LARGO_SONG_FIGHT_SONG        15508u
#define D2_MOD_LARGO_SONG_GOOD_VIBRATIONS   15509u
#define D2_FX_LARGO_FROGSTOMP               15511u

DOTA_HD int d2_hero_largo_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_largo_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

/* Encore innate: +45% duration to buffs Largo applies to himself/team. */
DOTA_HD float d2_hero_largo_encore_buff_amplification_pct(void) {
    return 0.45f;
}
DOTA_HD float d2_hero_largo_encore_duration_multiplier(void) {
    return 1.45f;
}
DOTA_HD float d2_hero_largo_encore_buff_duration(float base_duration) {
    if (base_duration <= 0.0f) return 0.0f;
    return base_duration * d2_hero_largo_encore_duration_multiplier();
}

/* Q Catchy Lick */
DOTA_HD float d2_hero_largo_catchy_lick_damage(int rank) {
    static const float v[4] = { 85.0f, 170.0f, 255.0f, 340.0f };
    return v[d2_hero_largo_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_largo_catchy_lick_pull_distance(int rank) {
    static const float v[4] = { 235.0f, 265.0f, 295.0f, 325.0f };
    return v[d2_hero_largo_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_largo_catchy_lick_pull_distance_ally(void) {
    return 375.0f;
}
DOTA_HD float d2_hero_largo_catchy_lick_pull_duration(void) {
    return 0.3f;
}
DOTA_HD float d2_hero_largo_catchy_lick_regeneration(int rank) {
    static const float v[4] = { 2.5f, 5.0f, 7.5f, 10.0f };
    return v[d2_hero_largo_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_largo_catchy_lick_buff_duration(void) {
    return d2_hero_largo_encore_buff_duration(8.0f);
}
DOTA_HD float d2_hero_largo_catchy_lick_cast_range(void) { return 700.0f; }

/* W Frogstomp */
DOTA_HD float d2_hero_largo_frogstomp_damage(int rank) {
    static const float v[4] = { 36.0f, 48.0f, 60.0f, 72.0f };
    return v[d2_hero_largo_clamp4(rank) - 1];
}
DOTA_HD int d2_hero_largo_frogstomp_ticks(int rank) {
    static const int v[4] = { 4, 5, 6, 7 };
    return v[d2_hero_largo_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_largo_frogstomp_slow_pct(int rank) {
    static const float v[4] = { 0.12f, 0.18f, 0.24f, 0.30f };
    return v[d2_hero_largo_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_largo_frogstomp_delay(void) { return 0.5f; }
DOTA_HD float d2_hero_largo_frogstomp_radius(void) { return 350.0f; }
DOTA_HD float d2_hero_largo_frogstomp_interval(void) { return 1.0f; }
DOTA_HD float d2_hero_largo_frogstomp_stun_duration(void) { return 0.1f; }
DOTA_HD float d2_hero_largo_frogstomp_cast_range(void) { return 800.0f; }
DOTA_HD float d2_hero_largo_frogstomp_slow_duration(void) { return 0.75f; }

/* E Croak of Genius */
DOTA_HD float d2_hero_largo_croak_of_genius_duration(int rank) {
    static const float base[4] = { 15.0f, 20.0f, 25.0f, 30.0f };
    return d2_hero_largo_encore_buff_duration(
        base[d2_hero_largo_clamp4(rank) - 1]);
}
DOTA_HD float d2_hero_largo_croak_of_genius_damage_portion_pct(int rank) {
    static const float v[4] = { 0.25f, 0.30f, 0.35f, 0.40f };
    return v[d2_hero_largo_clamp4(rank) - 1];
}
DOTA_HD float d2_hero_largo_croak_of_genius_damage_duration(void) {
    return 5.0f;
}
DOTA_HD float d2_hero_largo_croak_of_genius_duration_reduction(void) {
    return 0.5f;
}
DOTA_HD float d2_hero_largo_croak_of_genius_mana_cost_reduction(void) {
    return 15.0f;
}
DOTA_HD float d2_hero_largo_croak_of_genius_max_distance(void) {
    return 2000.0f;
}
DOTA_HD float d2_hero_largo_croak_of_genius_cast_range(void) {
    return 800.0f;
}
DOTA_HD float d2_hero_largo_croak_of_genius_reverberated_damage(
        int rank, float damage_dealt) {
    if (damage_dealt <= 0.0f) return 0.0f;
    return damage_dealt *
           d2_hero_largo_croak_of_genius_damage_portion_pct(rank);
}

/* R Amphibian Rhapsody / Groovin' */
DOTA_HD float d2_hero_largo_amphibian_rhapsody_armor_per_stack(int rank) {
    static const float v[3] = { 2.0f, 3.0f, 4.0f };
    return v[d2_hero_largo_clamp3(rank) - 1];
}
DOTA_HD int d2_hero_largo_amphibian_rhapsody_max_stacks(void) { return 5; }
DOTA_HD float d2_hero_largo_amphibian_rhapsody_stack_duration(void) {
    return 5.0f;
}
DOTA_HD float d2_hero_largo_amphibian_rhapsody_radius(void) { return 800.0f; }
DOTA_HD float d2_hero_largo_amphibian_rhapsody_rhythm_interval(void) {
    return 1.0f;
}
DOTA_HD float d2_hero_largo_amphibian_rhapsody_grace_period(void) {
    return 0.4f;
}
DOTA_HD float d2_hero_largo_amphibian_rhapsody_song_cost_reduction(
        int rank) {
    static const float v[3] = { 1.0f, 1.5f, 2.0f };
    return v[d2_hero_largo_clamp3(rank) - 1];
}
DOTA_HD float d2_hero_largo_amphibian_rhapsody_total_armor(int rank,
                                                            int stacks) {
    int limit = d2_hero_largo_amphibian_rhapsody_max_stacks();
    if (stacks < 0) stacks = 0;
    if (stacks > limit) stacks = limit;
    return d2_hero_largo_amphibian_rhapsody_armor_per_stack(rank) *
           (float)stacks;
}

DOTA_HD int d2_hero_largo_groovin_stacks(const D2HeroExtState *ext,
                                         int caster) {
    if (!ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[caster].mods[i];
        if (m->active && m->mod_id == D2_MOD_LARGO_GROOVIN) {
            return (int)m->stacks;
        }
    }
    return 0;
}

DOTA_HD int d2_hero_largo_groovin_add_stack(D2EnvState *env,
                                             D2HeroExtState *ext,
                                             int caster, int count) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (!env->heroes[caster].alive || count <= 0) {
        return d2_hero_largo_groovin_stacks(ext, caster);
    }
    int rank = d2_hc_ability_rank(env, ext, caster, 3);
    if (rank <= 0) rank = 1;
    rank = d2_hero_largo_clamp3(rank);
    int limit = d2_hero_largo_amphibian_rhapsody_max_stacks();
    for (int n = 0; n < count; ++n) {
        if (d2_hero_largo_groovin_stacks(ext, caster) >= limit) break;
        D2Modifier m{};
        m.mod_id = D2_MOD_LARGO_GROOVIN;
        m.caster_slot = (int8_t)caster;
        m.flags = D2_MOD_FLAG_STACK_REFRESH;
        m.duration = d2_hero_largo_amphibian_rhapsody_stack_duration();
        m.max_stacks = (uint8_t)limit;
        m.delta_armor = d2_hero_largo_amphibian_rhapsody_armor_per_stack(rank);
        d2_hc_apply_mod(env, ext, caster, &m);
    }
    return d2_hero_largo_groovin_stacks(ext, caster);
}

/* Song helpers (Amphibian Rhapsody sub-abilities). */
DOTA_HD float d2_hero_largo_song_double_time_ms_bonus(int rank) {
    static const float v[3] = { 0.16f, 0.20f, 0.24f };
    return v[d2_hero_largo_clamp3(rank) - 1];
}
DOTA_HD float d2_hero_largo_song_double_time_slow_resist(int rank) {
    static const float v[3] = { 0.70f, 0.75f, 0.80f };
    return v[d2_hero_largo_clamp3(rank) - 1];
}
DOTA_HD float d2_hero_largo_song_fight_song_burst_damage(int rank) {
    static const float v[3] = { 24.0f, 37.0f, 50.0f };
    return v[d2_hero_largo_clamp3(rank) - 1];
}
DOTA_HD float d2_hero_largo_song_fight_song_magic_damage_bonus(int rank) {
    static const float v[3] = { 20.0f, 25.0f, 30.0f };
    return v[d2_hero_largo_clamp3(rank) - 1];
}
DOTA_HD float d2_hero_largo_song_fight_song_spell_amp(int rank) {
    static const float v[3] = { 0.06f, 0.08f, 0.10f };
    return v[d2_hero_largo_clamp3(rank) - 1];
}
DOTA_HD float d2_hero_largo_song_good_vibrations_heal(int rank) {
    static const float v[3] = { 30.0f, 55.0f, 80.0f };
    return v[d2_hero_largo_clamp3(rank) - 1];
}

DOTA_HD int d2_hero_largo_song_double_time(D2EnvState *env,
                                           D2HeroExtState *ext,
                                           int caster, int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int r = d2_hero_largo_clamp3(rank);
    float rad = d2_hero_largo_amphibian_rhapsody_radius();
    float rad2 = rad * rad;
    int count = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *a = &env->heroes[i];
        if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
        float dx = a->x - h->x, dy = a->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;
        D2Modifier m{};
        m.mod_id = D2_MOD_LARGO_SONG_DOUBLE_TIME;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = 1.0f;
        m.delta_ms_pct = d2_hero_largo_song_double_time_ms_bonus(r);
        m.delta_status_res = d2_hero_largo_song_double_time_slow_resist(r);
        d2_hc_apply_mod(env, ext, i, &m);
        ++count;
    }
    return count;
}

DOTA_HD int d2_hero_largo_song_fight_song(D2EnvState *env,
                                          D2HeroExtState *ext,
                                          int caster, int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int r = d2_hero_largo_clamp3(rank);
    float rad = d2_hero_largo_amphibian_rhapsody_radius();
    float rad2 = rad * rad;
    float burst = d2_hero_largo_song_fight_song_burst_damage(r);
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;
        d2_hc_deal_hero_damage(env, ext, caster, i, burst,
                               D2_DMG_MAGICAL, 0);
        ++hits;
    }
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *a = &env->heroes[i];
        if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
        float dx = a->x - h->x, dy = a->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;
        D2Modifier m{};
        m.mod_id = D2_MOD_LARGO_SONG_FIGHT_SONG;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = 1.0f;
        d2_hc_apply_mod(env, ext, i, &m);
    }
    return hits;
}

DOTA_HD int d2_hero_largo_song_good_vibrations(D2EnvState *env,
                                               D2HeroExtState *ext,
                                               int caster, int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int r = d2_hero_largo_clamp3(rank);
    float rad = d2_hero_largo_amphibian_rhapsody_radius();
    float rad2 = rad * rad;
    float heal = d2_hero_largo_song_good_vibrations_heal(r);
    int count = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *a = &env->heroes[i];
        if (!a->alive || a->max_hp <= 0.0f || a->team != h->team) continue;
        float dx = a->x - h->x, dy = a->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;
        d2_hc_heal(env, i, heal);
        D2Modifier m{};
        m.mod_id = D2_MOD_LARGO_SONG_GOOD_VIBRATIONS;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = 1.0f;
        d2_hc_apply_mod(env, ext, i, &m);
        ++count;
    }
    return count;
}

DOTA_HD int d2_hero_largo_cast(D2EnvState *env, D2HeroExtState *ext,
                               const D2MapData *map, int caster,
                               int slot, float tx, float ty, int target_idx) {
    (void)map;
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    if (slot < 0 || slot > 3) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int rank = d2_hc_ability_rank(env, ext, caster, slot);
    if (rank <= 0) return 0;

    if (slot == 0) {
        /* Q Catchy Lick: basic dispel, pull target, damage enemy, regen buff. */
        int r = d2_hero_largo_clamp4(rank);
        float cr = d2_hero_largo_catchy_lick_cast_range();
        float cr2 = cr * cr;
        int target = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            target_idx != caster) {
            D2Hero *cand = &env->heroes[target_idx];
            if (cand->alive && cand->max_hp > 0.0f) {
                float dx = cand->x - h->x, dy = cand->y - h->y;
                if (dx * dx + dy * dy <= cr2) target = target_idx;
                else return 0;
            }
        }
        if (target < 0) {
            float best = cr2;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (i == caster) continue;
                D2Hero *cand = &env->heroes[i];
                if (!cand->alive || cand->max_hp <= 0.0f) continue;
                float dx = cand->x - h->x, dy = cand->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; target = i; }
            }
        }
        if (target < 0) return 0;
        D2Hero *th = &env->heroes[target];
        int enemy = (th->team != h->team);
        d2_mod_dispel(&ext->mods[target], enemy ? 0 : 1, 0);
        float dx = th->x - h->x, dy = th->y - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        if (enemy) {
            float dmg = d2_hero_largo_catchy_lick_damage(r);
            D2Modifier kb{};
            kb.mod_id = D2_MOD_LARGO_CATCHY_LICK_KNOCKBACK;
            kb.caster_slot = (int8_t)caster;
            kb.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            kb.duration = d2_hero_largo_catchy_lick_pull_duration();
            d2_hc_apply_mod(env, ext, target, &kb);
            d2_hc_deal_hero_damage(env, ext, caster, target, dmg,
                                   D2_DMG_MAGICAL, 0);
            if (dist > 1e-4f) {
                float pull = d2_hero_largo_catchy_lick_pull_distance(r);
                if (pull > dist) pull = dist;
                th->x += (h->x - th->x) / dist * pull;
                th->y += (h->y - th->y) / dist * pull;
            }
        } else {
            if (dist > 1e-4f) {
                float pull = d2_hero_largo_catchy_lick_pull_distance_ally();
                if (pull > dist) pull = dist;
                th->x += (h->x - th->x) / dist * pull;
                th->y += (h->y - th->y) / dist * pull;
            }
        }
        D2Modifier buff{};
        buff.mod_id = D2_MOD_LARGO_CATCHY_LICK_BUFF;
        buff.caster_slot = (int8_t)caster;
        buff.flags = 0u;
        buff.duration = d2_hero_largo_catchy_lick_buff_duration();
        buff.tick_interval = 1.0f;
        buff.dot_dmg = -d2_hero_largo_catchy_lick_regeneration(r);
        d2_hc_apply_mod(env, ext, caster, &buff);
        return 1;
    }

    if (slot == 1) {
        /* W Frogstomp: delayed periodic AoE magical D2Thinker + ministun/slow. */
        int r = d2_hero_largo_clamp4(rank);
        float ax = tx, ay = ty;
        int has_point = (fabsf(ax) > 1e-4f || fabsf(ay) > 1e-4f);
        if (!has_point && target_idx >= 0 && target_idx < D2_MAX_HEROES &&
            env->heroes[target_idx].alive) {
            ax = env->heroes[target_idx].x;
            ay = env->heroes[target_idx].y;
            has_point = 1;
        }
        if (!has_point) return 0;
        float dx = ax - h->x, dy = ay - h->y;
        float d = sqrtf(dx * dx + dy * dy);
        float cr = d2_hero_largo_frogstomp_cast_range();
        if (d > cr && d > 1e-4f) {
            ax = h->x + (dx / d) * cr;
            ay = h->y + (dy / d) * cr;
        }
        D2Thinker t{};
        t.effect_id = D2_FX_LARGO_FROGSTOMP;
        t.team = h->team;
        t.caster_slot = (int8_t)caster;
        t.dmg_type = D2_DMG_MAGICAL;
        t.pierces_bkb = 0;
        t.x = ax;
        t.y = ay;
        t.radius = d2_hero_largo_frogstomp_radius();
        t.delay = d2_hero_largo_frogstomp_delay();
        t.duration = (float)d2_hero_largo_frogstomp_ticks(r) *
                     d2_hero_largo_frogstomp_interval();
        t.interval = d2_hero_largo_frogstomp_interval();
        t.dmg = d2_hero_largo_frogstomp_damage(r);
        t.apply_mod_id = D2_MOD_LARGO_FROGSTOMP_SLOW;
        t.apply_mod_flags = (uint8_t)(D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE);
        t.apply_mod_dur = d2_hero_largo_frogstomp_stun_duration();
        t.apply_state_mask = D2_STATE_STUNNED;
        t.apply_ms_pct = -d2_hero_largo_frogstomp_slow_pct(r);
        d2_thinker_spawn(ext->thinkers, &t);
        return 1;
    }

    if (slot == 2) {
        /* E Croak of Genius: friendly hero buff, Encore-amplified duration. */
        int r = d2_hero_largo_clamp4(rank);
        float cr = d2_hero_largo_croak_of_genius_cast_range();
        float cr2 = cr * cr;
        int target = -1;
        if (target_idx >= 0 && target_idx < D2_MAX_HEROES) {
            D2Hero *cand = &env->heroes[target_idx];
            if (cand->alive && cand->max_hp > 0.0f && cand->team == h->team) {
                if (target_idx == caster) target = caster;
                else {
                    float dx = cand->x - h->x, dy = cand->y - h->y;
                    if (dx * dx + dy * dy <= cr2) target = target_idx;
                    else return 0;
                }
            }
        }
        if (target < 0) {
            float best = cr2;
            for (int i = 0; i < D2_MAX_HEROES; ++i) {
                if (i == caster) continue;
                D2Hero *cand = &env->heroes[i];
                if (!cand->alive || cand->max_hp <= 0.0f || cand->team != h->team) continue;
                float dx = cand->x - h->x, dy = cand->y - h->y;
                float d2 = dx * dx + dy * dy;
                if (d2 <= best) { best = d2; target = i; }
            }
        }
        if (target < 0) target = caster;
        D2Modifier m{};
        m.mod_id = D2_MOD_LARGO_CROAK_OF_GENIUS;
        m.caster_slot = (int8_t)caster;
        m.flags = 0u;
        m.duration = d2_hero_largo_croak_of_genius_duration(r);
        d2_hc_apply_mod(env, ext, target, &m);
        return 1;
    }

    /* slot == 3: R Amphibian Rhapsody toggle mode. */
    D2Modifier m{};
    m.mod_id = D2_MOD_LARGO_AMPHIBIAN_RHAPSODY;
    m.caster_slot = (int8_t)caster;
    m.flags = 0u;
    m.duration = -1.0f;
    d2_hc_apply_mod(env, ext, caster, &m);
    return 1;
}

#endif /* DOTA2_HERO_LARGO_CUH */
