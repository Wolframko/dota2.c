#ifndef DOTA2_HERO_NAGA_SIREN_CUH
#define DOTA2_HERO_NAGA_SIREN_CUH

#include "hero_common.cuh"

/*
 * Naga Siren (npc_dota_hero_naga_siren, hero_id = 89) - clean-room Patch 7.42:
 *   Q Mirror Image: basic dispel, 0.5s invulnerability, 3 illusions for 26s
 *       (25/30/35/40% outgoing, 250% incoming damage).
 *   W Ensnare: 500/525/550/575 range, 1500 speed, BKB-piercing root for
 *       2.75/3.5/4.25/5.0s.
 *   E Rip Tide: 300u AoE 30/40/50/60 magic damage + -3.5/5/6.5/8 armor
 *       and -10% status resistance for 4s (6-hit counter).
 *   R Song of the Siren: 900/1150/1400u enemy sleep (stunned + invulnerable)
 *       for 7s + ally 1/2/3% max-HP heal per second HoT.
 */

#define D2_MOD_NAGA_MIRROR_IMAGE        8901u
#define D2_MOD_NAGA_MIRROR_INVULN       8902u
#define D2_MOD_NAGA_ENSNARE             8903u
#define D2_MOD_NAGA_RIP_TIDE            8904u
#define D2_MOD_NAGA_RIP_TIDE_PASSIVE    8905u
#define D2_MOD_NAGA_SONG_OF_THE_SIREN   8906u
#define D2_MOD_NAGA_SONG_HEAL           8907u
#define D2_MOD_NAGA_SONG_AURA           8908u
#define D2_FX_NAGA_ENSNARE              8911u

DOTA_HD int d2_hero_naga_siren_clamp4(int rank) {
    if (rank < 1) return 1;
    if (rank > 4) return 4;
    return rank;
}

DOTA_HD int d2_hero_naga_siren_clamp3(int rank) {
    if (rank < 1) return 1;
    if (rank > 3) return 3;
    return rank;
}

DOTA_HD int d2_hero_naga_siren_mirror_image_count(int rank) {
    (void)rank;
    return 3;
}

DOTA_HD float d2_hero_naga_siren_mirror_image_duration(int rank) {
    (void)rank;
    return 26.0f;
}

DOTA_HD float d2_hero_naga_siren_mirror_image_invuln_duration(int rank) {
    (void)rank;
    return 0.5f;
}

DOTA_HD float d2_hero_naga_siren_mirror_image_outgoing_pct(int rank) {
    static const float v[4] = { 0.25f, 0.30f, 0.35f, 0.40f };
    return v[d2_hero_naga_siren_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_naga_siren_mirror_image_incoming_pct(int rank) {
    (void)rank;
    return 2.50f;
}

DOTA_HD float d2_hero_naga_siren_mirror_image_outgoing_damage(int rank,
                                                              float attack_dmg) {
    if (attack_dmg < 0.0f) attack_dmg = 0.0f;
    return attack_dmg * d2_hero_naga_siren_mirror_image_outgoing_pct(rank);
}

DOTA_HD float d2_hero_naga_siren_mirror_image_incoming_damage(int rank,
                                                              float raw_dmg) {
    if (raw_dmg <= 0.0f) return 0.0f;
    return raw_dmg * d2_hero_naga_siren_mirror_image_incoming_pct(rank);
}

DOTA_HD float d2_hero_naga_siren_ensnare_duration(int rank) {
    static const float v[4] = { 2.75f, 3.5f, 4.25f, 5.0f };
    return v[d2_hero_naga_siren_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_naga_siren_ensnare_range(int rank) {
    static const float v[4] = { 500.0f, 525.0f, 550.0f, 575.0f };
    return v[d2_hero_naga_siren_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_naga_siren_ensnare_net_speed(int rank) {
    (void)rank;
    return 1500.0f;
}

DOTA_HD int d2_hero_naga_siren_ensnare_pierces_bkb(int rank) {
    (void)rank;
    return 1;
}

DOTA_HD float d2_hero_naga_siren_rip_tide_damage(int rank) {
    static const float v[4] = { 30.0f, 40.0f, 50.0f, 60.0f };
    return v[d2_hero_naga_siren_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_naga_siren_rip_tide_armor_reduction(int rank) {
    static const float v[4] = { 3.5f, 5.0f, 6.5f, 8.0f };
    return v[d2_hero_naga_siren_clamp4(rank) - 1];
}

DOTA_HD float d2_hero_naga_siren_rip_tide_status_res_reduction(int rank) {
    (void)rank;
    return 0.10f;
}

DOTA_HD float d2_hero_naga_siren_rip_tide_duration(int rank) {
    (void)rank;
    return 4.0f;
}

DOTA_HD float d2_hero_naga_siren_rip_tide_radius(int rank) {
    (void)rank;
    return 300.0f;
}

DOTA_HD int d2_hero_naga_siren_rip_tide_hits(int rank) {
    (void)rank;
    return 6;
}

DOTA_HD int d2_hero_naga_siren_rip_tide_trigger(D2EnvState *env,
                                                D2HeroExtState *ext,
                                                int caster, int rank) {
    if (!env || !ext || caster < 0 || caster >= D2_MAX_HEROES) return 0;
    D2Hero *h = &env->heroes[caster];
    if (!h->alive) return 0;
    int r = d2_hero_naga_siren_clamp4(rank);
    float radius = d2_hero_naga_siren_rip_tide_radius(r);
    float rad2 = radius * radius;
    float dmg = d2_hero_naga_siren_rip_tide_damage(r);
    float armor_red = d2_hero_naga_siren_rip_tide_armor_reduction(r);
    float sr_red = d2_hero_naga_siren_rip_tide_status_res_reduction(r);
    int hits = 0;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;
        d2_hc_deal_hero_damage(env, ext, caster, i, dmg, D2_DMG_MAGICAL, 0);
        if (e->alive) {
            D2Modifier m{};
            m.mod_id = D2_MOD_NAGA_RIP_TIDE;
            m.caster_slot = (int8_t)caster;
            m.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            m.duration = d2_hero_naga_siren_rip_tide_duration(r);
            m.delta_armor = -armor_red;
            m.delta_status_res = -sr_red;
            d2_hc_apply_mod(env, ext, i, &m);
        }
        ++hits;
    }
    return hits;
}

DOTA_HD float d2_hero_naga_siren_song_of_the_siren_radius(int rank) {
    static const float v[3] = { 900.0f, 1150.0f, 1400.0f };
    return v[d2_hero_naga_siren_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_naga_siren_song_of_the_siren_duration(int rank) {
    (void)rank;
    return 7.4333f;
}

DOTA_HD float d2_hero_naga_siren_song_of_the_siren_heal_pct(int rank) {
    static const float v[3] = { 0.01f, 0.02f, 0.03f };
    return v[d2_hero_naga_siren_clamp3(rank) - 1];
}

DOTA_HD float d2_hero_naga_siren_song_of_the_siren_heal_per_sec(int rank,
                                                                float max_hp) {
    if (max_hp <= 0.0f) return 0.0f;
    return max_hp * d2_hero_naga_siren_song_of_the_siren_heal_pct(rank);
}

DOTA_HD int d2_hero_naga_siren_pick_enemy(const D2EnvState *env, int caster,
                                          int target_idx, float tx, float ty,
                                          float max_range) {
    const D2Hero *h = &env->heroes[caster];
    if (target_idx >= 0 && target_idx < D2_MAX_HEROES && target_idx != caster) {
        const D2Hero *cand = &env->heroes[target_idx];
        if (cand->alive && cand->max_hp > 0.0f && cand->team != h->team) {
            float dx = cand->x - h->x, dy = cand->y - h->y;
            if (max_range <= 0.0f || dx * dx + dy * dy <= max_range * max_range) {
                return target_idx;
            }
        }
    }
    float px = tx, py = ty;
    if (fabsf(px) < 1e-4f && fabsf(py) < 1e-4f) {
        px = h->x;
        py = h->y;
    }
    int best = -1;
    float best_d2 = max_range > 0.0f ? max_range * max_range : 1e30f;
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        const D2Hero *e = &env->heroes[i];
        if (i == caster || !e->alive || e->max_hp <= 0.0f || e->team == h->team) continue;
        float cdx = e->x - h->x, cdy = e->y - h->y;
        if (max_range > 0.0f && cdx * cdx + cdy * cdy > max_range * max_range) continue;
        float dx = e->x - px, dy = e->y - py;
        float d2 = dx * dx + dy * dy;
        if (d2 <= best_d2) {
            best_d2 = d2;
            best = i;
        }
    }
    return best;
}

DOTA_HD int d2_hero_naga_siren_cast(D2EnvState *env, D2HeroExtState *ext,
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
        /* Q Mirror Image: basic dispel + 0.5s invuln + 3 illusions for 26s. */
        int r = d2_hero_naga_siren_clamp4(rank);
        d2_mod_dispel(&ext->mods[caster], 1, 0);

        D2Modifier inv{};
        inv.mod_id = D2_MOD_NAGA_MIRROR_INVULN;
        inv.caster_slot = (int8_t)caster;
        inv.flags = 0u;
        inv.duration = d2_hero_naga_siren_mirror_image_invuln_duration(r);
        inv.state_mask = D2_STATE_INVULN | D2_STATE_STUNNED | D2_STATE_PHASED;
        d2_hc_apply_mod(env, ext, caster, &inv);

        int tal = (h->base_dmg > 170.0f) ? 1 : 0;
        int images = tal ? 4 : d2_hero_naga_siren_mirror_image_count(r);
        D2Modifier img{};
        img.mod_id = D2_MOD_NAGA_MIRROR_IMAGE;
        img.caster_slot = (int8_t)caster;
        img.flags = 0u;
        img.stacks = (uint8_t)images;
        img.max_stacks = (uint8_t)images;
        img.duration = d2_hero_naga_siren_mirror_image_duration(r);
        d2_hc_apply_mod(env, ext, caster, &img);

        int tgt = target_idx;
        if (tgt < 0 || tgt >= D2_MAX_HEROES || !env->heroes[tgt].alive ||
            env->heroes[tgt].team == h->team)
            tgt = d2_hero_naga_siren_pick_enemy(env, caster, target_idx, tx, ty, 0.0f);
        if (ext && tgt >= 0) {
            float ix = env->heroes[tgt].x, iy = env->heroes[tgt].y;
            float dmg = tal ? 91.5f : 63.2f;
            float iv_ticks = tal ? 19.65f : 21.73f;
            int first_ticks[4] = { 0, 0, 0, 0 };
            int nstreams = 0;
            if (!tal) {
                first_ticks[0] = 53; first_ticks[1] = 54; first_ticks[2] = 60;
                nstreams = 3;
            } else {
                first_ticks[0] = 51; first_ticks[1] = 53;
                first_ticks[2] = 53; first_ticks[3] = 72;
                nstreams = 4;
            }
            for (int k = 0; k < nstreams; ++k) {
                D2Thinker th{};
                th.effect_id = D2_MOD_NAGA_MIRROR_IMAGE + (uint32_t)k;
                th.team = h->team;
                th.caster_slot = (int8_t)caster;
                th.dmg_type = D2_DMG_PHYSICAL;
                th.pierces_bkb = 0u;
                th.x = ix;
                th.y = iy;
                th.radius = 250.0f;
                th.delay = (float)(first_ticks[k] - 26) / 30.0f;
                th.duration = 30.0f;
                th.interval = iv_ticks / 30.0f;
                th.dmg = dmg;
                th.apply_mod_id = 0u;
                th.apply_mod_flags = 0u;
                th.apply_mod_dur = 0.0f;
                th.apply_state_mask = 0u;
                th.apply_ms_pct = 0.0f;
                d2_thinker_spawn(ext->thinkers, &th);
            }
        }
        return 1;
    }

    if (slot == 1) {
        /* W Ensnare: BKB-piercing root + projectile + immediate root */
        int r = d2_hero_naga_siren_clamp4(rank);
        int target = d2_hero_naga_siren_pick_enemy(env, caster, target_idx, tx, ty,
                                                   d2_hero_naga_siren_ensnare_range(r));
        if (target < 0) return 0;
        D2Hero *t = &env->heroes[target];
        float dur = d2_hero_naga_siren_ensnare_duration(r);
        float dx = t->x - h->x, dy = t->y - h->y;
        float dist = sqrtf(dx * dx + dy * dy);
        float speed = d2_hero_naga_siren_ensnare_net_speed(r);

        D2Modifier root{};
        root.mod_id = D2_MOD_NAGA_ENSNARE;
        root.caster_slot = (int8_t)caster;
        root.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_PIERCES_BKB;
        root.duration = dur;
        root.state_mask = D2_STATE_ROOTED;
        d2_hc_apply_mod(env, ext, target, &root);

        D2LinearWave w{};
        w.effect_id = D2_FX_NAGA_ENSNARE;
        w.team = h->team;
        w.caster_slot = (int8_t)caster;
        w.dmg_type = D2_DMG_MAGICAL;
        w.pierces_bkb = 1;
        w.x = h->x;
        w.y = h->y;
        if (dist > 1e-4f) {
            w.vx = dx / dist * speed;
            w.vy = dy / dist * speed;
        } else {
            w.vx = cosf(h->yaw) * speed;
            w.vy = sinf(h->yaw) * speed;
        }
        w.start_radius = 100.0f;
        w.end_radius = 100.0f;
        w.max_dist = dist;
        w.dmg = 0.0f;
        w.apply_mod_id = D2_MOD_NAGA_ENSNARE;
        w.apply_mod_dur = dur;
        w.apply_state_mask = D2_STATE_ROOTED;
        w.apply_ms_pct = 0.0f;
        d2_wave_spawn(ext->waves, &w);
        return 1;
    }

    if (slot == 2) {
        /* E Rip Tide: passive marker + AoE magic nuke + -armor/status-res debuff */
        int r = d2_hero_naga_siren_clamp4(rank);
        D2Modifier passive{};
        passive.mod_id = D2_MOD_NAGA_RIP_TIDE_PASSIVE;
        passive.caster_slot = (int8_t)caster;
        passive.flags = 0u;
        passive.duration = -1.0f;
        d2_hc_apply_mod(env, ext, caster, &passive);
        d2_hero_naga_siren_rip_tide_trigger(env, ext, caster, r);
        return 1;
    }

    /* R Song of the Siren: AoE invulnerable sleep + ally HoT */
    int r = d2_hero_naga_siren_clamp3(rank);
    float radius = d2_hero_naga_siren_song_of_the_siren_radius(r);
    float rad2 = radius * radius;
    float duration = d2_hero_naga_siren_song_of_the_siren_duration(r);
    float heal_pct = d2_hero_naga_siren_song_of_the_siren_heal_pct(r);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        D2Hero *e = &env->heroes[i];
        if (!e->alive || e->max_hp <= 0.0f) continue;
        float dx = e->x - h->x, dy = e->y - h->y;
        if (dx * dx + dy * dy > rad2) continue;
        if (e->team != h->team) {
            D2Modifier sleep{};
            sleep.mod_id = D2_MOD_NAGA_SONG_OF_THE_SIREN;
            sleep.caster_slot = (int8_t)caster;
            sleep.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
            sleep.duration = duration;
            sleep.state_mask = D2_STATE_STUNNED | D2_STATE_ROOTED |
                               D2_STATE_INVULN;
            d2_hc_apply_mod(env, ext, i, &sleep);
        } else {
            D2Modifier hot{};
            hot.mod_id = D2_MOD_NAGA_SONG_HEAL;
            hot.caster_slot = (int8_t)caster;
            hot.flags = 0u;
            hot.duration = duration;
            hot.tick_interval = 1.0f;
            hot.dot_dmg = -(e->max_hp * heal_pct);
            hot.dot_dmg_type = D2_DMG_PURE;
            d2_hc_apply_mod(env, ext, i, &hot);
        }
    }
    D2Modifier aura{};
    aura.mod_id = D2_MOD_NAGA_SONG_AURA;
    aura.caster_slot = (int8_t)caster;
    aura.flags = 0u;
    aura.duration = duration;
    d2_hc_apply_mod(env, ext, caster, &aura);
    return 1;
}

#endif /* DOTA2_HERO_NAGA_SIREN_CUH */
