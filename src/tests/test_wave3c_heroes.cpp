#include "heroes/hero_broodmother.cuh"
#include "heroes/hero_weaver.cuh"
#include "heroes/hero_batrider.cuh"
#include "heroes/hero_chen.cuh"
#include "heroes/hero_ancient_apparition.cuh"
#include "heroes/hero_doom_bringer.cuh"
#include <cstdio>
#include <cstring>
#include <cmath>

static int g_pass = 0, g_fail = 0;
#define CHECK(cond, msg) do { \
    if (cond) { ++g_pass; } \
    else { ++g_fail; std::fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); } \
} while (0)

static bool nearf(float a, float b, float eps = 1e-3f) {
    return std::fabs(a - b) <= eps;
}

static void init_duel(D2EnvState *env, D2HeroExtState *ext, int32_t hero_id,
                      float dummy_x, int dummy_mr_pct = 25) {
    std::memset(env, 0, sizeof(*env));
    std::memset(ext, 0, sizeof(*ext));
    env->rng_state = 0x1234567u;
    D2Hero *c = &env->heroes[0];
    c->alive = 1; c->team = 0; c->hero_id = (int32_t)hero_id;
    c->x = 0.0f; c->y = 0.0f; c->z = 0.0f; c->yaw = 0.0f;
    c->level = 30; c->max_hp = 2420.0f; c->hp = 2420.0f;
    c->max_mp = 1500.0f; c->mp = 1500.0f;
    c->move_speed = 300.0f; c->attack_range = 150.0f;
    c->magic_resist = 0.25f; c->armor = 0.0f; c->base_dmg = 150.0f;
    c->attack_point = 0.3f; c->bat = 1.7f;

    D2Hero *t = &env->heroes[5];
    t->alive = 1; t->team = 1; t->x = dummy_x; t->y = 0.0f; t->z = 0.0f;
    t->level = 1; t->max_hp = 5620.0f; t->hp = 5620.0f;
    t->max_mp = 5000.0f; t->mp = 5000.0f;
    t->move_speed = 270.0f; t->magic_resist = (float)dummy_mr_pct / 100.0f;
    t->armor = 0.0f; t->base_dmg = 0.0f;
}

static void add_ally(D2EnvState *env, int slot, float x, float hp, float max_hp) {
    D2Hero *a = &env->heroes[slot];
    a->alive = 1; a->team = 0; a->x = x; a->y = 0.0f;
    a->level = 1; a->max_hp = max_hp; a->hp = hp;
    a->max_mp = 500.0f; a->mp = 500.0f;
    a->magic_resist = 0.25f; a->armor = 0.0f; a->base_dmg = 50.0f;
}

static D2Modifier *find_mod(D2HeroExtState *ext, int hero, uint16_t mod_id) {
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == mod_id) return m;
    }
    return nullptr;
}

static D2Thinker *find_thinker(D2HeroExtState *ext, uint16_t effect_id) {
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        D2Thinker *t = &ext->thinkers[i];
        if (t->active && t->effect_id == effect_id) return t;
    }
    return nullptr;
}

static D2LinearWave *find_wave(D2HeroExtState *ext, uint16_t effect_id) {
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i) {
        D2LinearWave *w = &ext->waves[i];
        if (w->active && w->effect_id == effect_id) return w;
    }
    return nullptr;
}

/* ===================== Broodmother (61) ===================== */
static void test_broodmother() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Insatiable Hunger: +70 dmg, 100% lifesteal, 14s at rank 4 */
    init_duel(&env, &ext, 61, 200.0f);
    int ok = d2_hero_broodmother_cast(&env, &ext, nullptr, 0, 0, 200.0f, 0.0f, 5);
    CHECK(ok == 1, "Broodmother Q Insatiable Hunger cast succeeds");
    D2Modifier *ih = find_mod(&ext, 0, D2_MOD_BROOD_INSATIABLE_HUNGER);
    CHECK(ih != nullptr && nearf(ih->delta_dmg, 70.0f) &&
          nearf(ih->duration, 14.0f) && nearf(ih->dot_dmg, 1.0f),
          "Insatiable Hunger rank4 +70 dmg, 100% lifesteal, 14s");
    CHECK(nearf(d2_hero_broodmother_insatiable_hunger_damage(1), 40.0f) &&
          nearf(d2_hero_broodmother_insatiable_hunger_damage(2), 50.0f) &&
          nearf(d2_hero_broodmother_insatiable_hunger_damage(3), 60.0f) &&
          nearf(d2_hero_broodmother_insatiable_hunger_damage(4), 70.0f) &&
          nearf(d2_hero_broodmother_insatiable_hunger_lifesteal(1), 0.40f) &&
          nearf(d2_hero_broodmother_insatiable_hunger_lifesteal(2), 0.60f) &&
          nearf(d2_hero_broodmother_insatiable_hunger_lifesteal(3), 0.80f) &&
          nearf(d2_hero_broodmother_insatiable_hunger_lifesteal(4), 1.00f) &&
          nearf(d2_hero_broodmother_insatiable_hunger_duration(1), 8.0f) &&
          nearf(d2_hero_broodmother_insatiable_hunger_duration(2), 10.0f) &&
          nearf(d2_hero_broodmother_insatiable_hunger_duration(3), 12.0f) &&
          nearf(d2_hero_broodmother_insatiable_hunger_duration(4), 14.0f),
          "Insatiable Hunger rank tables match Patch 7.42");
    CHECK(d2_hero_broodmother_insatiable_hunger_active(&ext, 0) == 1,
          "Insatiable Hunger active helper");
    env.heroes[0].hp = 1000.0f;
    float healed = d2_hero_broodmother_insatiable_hunger_lifesteal_heal(
            &env, &ext, 0, 100.0f);
    CHECK(nearf(healed, 100.0f) && nearf(env.heroes[0].hp, 1100.0f),
          "Insatiable Hunger lifesteal helper heals 100% of dealt");

    /* W Spin Web: 1200u thinker + +40% MS + 8 HP/s regen permanent */
    init_duel(&env, &ext, 61, 200.0f);
    ok = d2_hero_broodmother_cast(&env, &ext, nullptr, 0, 1, 300.0f, 100.0f, 5);
    CHECK(ok == 1, "Broodmother W Spin Web cast succeeds");
    D2Thinker *web = find_thinker(&ext, D2_FX_BROOD_SPIN_WEB);
    CHECK(web != nullptr && nearf(web->x, 300.0f) && nearf(web->y, 100.0f) &&
          nearf(web->radius, 1200.0f) && web->interval > 0.0f &&
          nearf(web->apply_ms_pct, 0.40f),
          "Spin Web spawns 1200u zone D2Thinker (+40% MS marker)");
    D2Modifier *web_b = find_mod(&ext, 0, D2_MOD_BROOD_SPIN_WEB);
    CHECK(web_b != nullptr && nearf(web_b->delta_ms_pct, 0.40f) &&
          nearf(web_b->dot_dmg, -8.0f) && nearf(web_b->tick_interval, 1.0f) &&
          web_b->duration < 0.0f,
          "Spin Web self buff +40% MS and 8 HP/s regen");
    CHECK(nearf(d2_hero_broodmother_spin_web_move_speed_pct(1), 0.10f) &&
          nearf(d2_hero_broodmother_spin_web_move_speed_pct(2), 0.20f) &&
          nearf(d2_hero_broodmother_spin_web_move_speed_pct(3), 0.30f) &&
          nearf(d2_hero_broodmother_spin_web_move_speed_pct(4), 0.40f) &&
          nearf(d2_hero_broodmother_spin_web_regen(1), 2.0f) &&
          nearf(d2_hero_broodmother_spin_web_regen(4), 8.0f),
          "Spin Web MS/regen rank tables");

    /* E Incapacitating Bite: passive +12 dmg, attack debuff -30% MS/60% miss */
    init_duel(&env, &ext, 61, 200.0f);
    ok = d2_hero_broodmother_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Broodmother E Incapacitating Bite passive cast succeeds");
    D2Modifier *bite_p = find_mod(&ext, 0, D2_MOD_BROOD_INCAP_BITE);
    CHECK(bite_p != nullptr && nearf(bite_p->delta_dmg, 12.0f) &&
          bite_p->duration < 0.0f,
          "Incapacitating Bite passive marker +12 attack damage");
    int bite_ok = d2_hero_broodmother_incapacitating_bite_apply(&env, &ext, 0, 5);
    CHECK(bite_ok == 1, "Incapacitating Bite attack helper applies debuff");
    D2Modifier *bite_d = find_mod(&ext, 5, D2_MOD_BROOD_INCAP_BITE_ORB);
    CHECK(bite_d != nullptr && nearf(bite_d->duration, 2.0f) &&
          nearf(bite_d->delta_ms_pct, -0.30f) &&
          nearf(bite_d->delta_evasion, -0.60f) &&
          (bite_d->flags & D2_MOD_FLAG_DEBUFF) != 0u,
          "Incapacitating Bite debuff -30% MS, 60% miss, 2s");

    /* R Spawn Spiderlings: 420 magic -> 315 after 25% MR, slow + 20s DoT */
    init_duel(&env, &ext, 61, 500.0f);
    float hp0 = env.heroes[5].hp;
    ok = d2_hero_broodmother_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Broodmother R Spawn Spiderlings cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 315.0f, 0.01f),
          "Spawn Spiderlings rank3 420 magic = 315 after 25% MR");
    D2Modifier *sp_slow = find_mod(&ext, 5, D2_MOD_BROOD_SPIDERLINGS_SLOW);
    CHECK(sp_slow != nullptr && nearf(sp_slow->duration, 4.0f) &&
          nearf(sp_slow->delta_ms_pct, -0.45f),
          "Spawn Spiderlings -45% MS slow for 4s");
    D2Modifier *sp_mark = find_mod(&ext, 5, D2_MOD_BROOD_SPIDERLINGS);
    CHECK(sp_mark != nullptr && nearf(sp_mark->duration, 20.0f) &&
          nearf(sp_mark->tick_interval, 1.0f) && sp_mark->dot_dmg > 0.0f &&
          sp_mark->dot_dmg_type == D2_DMG_MAGICAL,
          "Spawn Spiderlings 20s magical spiderling DoT mark");
    CHECK(nearf(d2_hero_broodmother_spawn_spiderlings_damage(1), 220.0f) &&
          nearf(d2_hero_broodmother_spawn_spiderlings_damage(2), 320.0f) &&
          nearf(d2_hero_broodmother_spawn_spiderlings_damage(3), 420.0f) &&
          d2_hero_broodmother_spawn_spiderlings_count(1) == 4 &&
          d2_hero_broodmother_spawn_spiderlings_count(2) == 5 &&
          d2_hero_broodmother_spawn_spiderlings_count(3) == 6,
          "Spawn Spiderlings rank tables");
}

/* ===================== Weaver (63) ===================== */
static void test_weaver() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q The Swarm: 750 u/s line, 33 dmg, 100 radius, 3000 range, armor shred DoT */
    init_duel(&env, &ext, 63, 500.0f);
    int ok = d2_hero_weaver_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Weaver Q The Swarm cast succeeds");
    D2LinearWave *w = find_wave(&ext, D2_FX_WEAVER_SWARM);
    CHECK(w != nullptr && nearf(w->dmg, 33.0f) &&
          nearf(std::hypot(w->vx, w->vy), 750.0f) &&
          nearf(w->start_radius, 100.0f) && nearf(w->end_radius, 100.0f) &&
          nearf(w->max_dist, 3000.0f) && w->dmg_type == D2_DMG_MAGICAL &&
          w->apply_mod_id == D2_MOD_WEAVER_SWARM &&
          nearf(w->apply_mod_dur, 16.0f),
          "The Swarm D2LinearWave 750 u/s, 33 dmg, 100u radius, 3000 range");
    D2Modifier *sw = find_mod(&ext, 5, D2_MOD_WEAVER_SWARM);
    CHECK(sw != nullptr && nearf(sw->delta_armor, -1.0f) &&
          nearf(sw->dot_dmg, 33.0f) && nearf(sw->tick_interval, 0.75f) &&
          nearf(sw->duration, 16.0f) && sw->dot_dmg_type == D2_DMG_MAGICAL &&
          sw->stacks == 1,
          "The Swarm armor-shred (-1) magical DoT debuff 16s");
    int st_ok = d2_hero_weaver_swarm_apply(&env, &ext, 0, 5);
    sw = find_mod(&ext, 5, D2_MOD_WEAVER_SWARM);
    CHECK(st_ok == 1 && sw != nullptr && sw->stacks == 2,
          "The Swarm debuff stacks on repeated beetle hits");
    CHECK(nearf(d2_hero_weaver_swarm_speed(), 750.0f) &&
          nearf(d2_hero_weaver_swarm_cast_range(), 3000.0f) &&
          d2_hero_weaver_swarm_count() == 12 &&
          nearf(d2_hero_weaver_swarm_damage(1), 18.0f) &&
          nearf(d2_hero_weaver_swarm_damage(2), 23.0f) &&
          nearf(d2_hero_weaver_swarm_damage(3), 28.0f) &&
          nearf(d2_hero_weaver_swarm_damage(4), 33.0f),
          "The Swarm rank/table values");

    /* W Shukuchi: 4s invis+phased+290 flat MS, 175u pass-through 190 magic */
    init_duel(&env, &ext, 63, 150.0f);
    float hp0 = env.heroes[5].hp;
    ok = d2_hero_weaver_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Weaver W Shukuchi cast succeeds");
    D2Modifier *sh = find_mod(&ext, 0, D2_MOD_WEAVER_SHUKUCHI);
    CHECK(sh != nullptr && nearf(sh->duration, 4.0f) &&
          nearf(sh->delta_ms_flat, 250.0f) &&
          nearf(env.heroes[0].move_speed + sh->delta_ms_flat, 550.0f) &&
          (sh->state_mask & D2_STATE_INVIS) != 0u &&
          (sh->state_mask & D2_STATE_PHASED) != 0u,
          "Shukuchi invis+phased, MS forced to 550, 4s");
    CHECK(nearf(hp0 - env.heroes[5].hp, 142.5f, 0.01f),
          "Shukuchi rank4 190 magic = 142.5 after 25% MR within 175u");
    CHECK(nearf(d2_hero_weaver_shukuchi_damage(1), 100.0f) &&
          nearf(d2_hero_weaver_shukuchi_damage(2), 130.0f) &&
          nearf(d2_hero_weaver_shukuchi_damage(3), 160.0f) &&
          nearf(d2_hero_weaver_shukuchi_damage(4), 190.0f) &&
          nearf(d2_hero_weaver_shukuchi_bonus_ms(1), 200.0f) &&
          nearf(d2_hero_weaver_shukuchi_bonus_ms(4), 290.0f) &&
          nearf(d2_hero_weaver_shukuchi_radius(), 175.0f),
          "Shukuchi rank tables");
    float far_dealt = d2_hero_weaver_shukuchi_pass_through(&env, &ext, 0, 5);
    CHECK(nearf(far_dealt, 142.5f, 0.01f),
          "Shukuchi pass-through helper deals 142.5 magic at rank4");

    /* E Geminate Attack: passive marker + bonus physical attack helper */
    init_duel(&env, &ext, 63, 200.0f);
    ok = d2_hero_weaver_cast(&env, &ext, nullptr, 0, 2, 200.0f, 0.0f, 5);
    CHECK(ok == 1, "Weaver E Geminate Attack passive cast succeeds");
    D2Modifier *gm = find_mod(&ext, 0, D2_MOD_WEAVER_GEMINATE);
    CHECK(gm != nullptr && gm->duration < 0.0f,
          "Geminate Attack passive marker on caster");
    float hp_before = env.heroes[5].hp;
    float g_dealt = d2_hero_weaver_geminate_attack_proc(&env, &ext, 0, 5, 100.0f);
    CHECK(nearf(g_dealt, 165.0f, 0.01f) &&
          nearf(hp_before - env.heroes[5].hp, 165.0f, 0.01f),
          "Geminate Attack extra hit = 100 + 65 bonus physical");
    CHECK(nearf(d2_hero_weaver_geminate_attack_bonus_damage(1), 20.0f) &&
          nearf(d2_hero_weaver_geminate_attack_bonus_damage(2), 35.0f) &&
          nearf(d2_hero_weaver_geminate_attack_bonus_damage(3), 50.0f) &&
          nearf(d2_hero_weaver_geminate_attack_bonus_damage(4), 65.0f),
          "Geminate bonus damage rank table");

    /* R Time Lapse: strong dispel + HP/MP restore */
    init_duel(&env, &ext, 63, 200.0f);
    D2Modifier deb{};
    deb.mod_id = 63999u;
    deb.caster_slot = 5;
    deb.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    deb.duration = 5.0f;
    deb.state_mask = D2_STATE_STUNNED;
    d2_hc_apply_mod(&env, &ext, 0, &deb);
    env.heroes[0].hp = 500.0f;
    env.heroes[0].mp = 10.0f;
    env.heroes[0].stun_timer = 5.0f;
    CHECK(find_mod(&ext, 0, 63999u) != nullptr,
          "Weaver Time Lapse target debuff armed");
    ok = d2_hero_weaver_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Weaver R Time Lapse cast succeeds");
    CHECK(find_mod(&ext, 0, 63999u) == nullptr && nearf(env.heroes[0].stun_timer, 0.0f),
          "Time Lapse strong dispel removes stun debuff");
    CHECK(nearf(env.heroes[0].hp, 2420.0f) && nearf(env.heroes[0].mp, 1500.0f),
          "Time Lapse restores HP/MP");
    CHECK(find_mod(&ext, 0, D2_MOD_WEAVER_TIME_LAPSE) != nullptr,
          "Time Lapse applies self restore buff marker");
}

/* ===================== Batrider (65) ===================== */
static void test_batrider() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Sticky Napalm: stacks 10 max, -8%/stack MS, +24 magical amp per stack */
    init_duel(&env, &ext, 65, 300.0f);
    int ok = d2_hero_batrider_cast(&env, &ext, nullptr, 0, 0, 300.0f, 0.0f, 5);
    CHECK(ok == 1, "Batrider Q Sticky Napalm cast succeeds");
    D2Modifier *nap = find_mod(&ext, 5, D2_MOD_BAT_NAPALM);
    CHECK(nap != nullptr && nap->stacks == 1 && nap->max_stacks == 10 &&
          nearf(nap->duration, 7.0f) && nearf(nap->delta_ms_pct, -0.08f) &&
          nearf(nap->dot_dmg, 24.0f) &&
          (nap->flags & D2_MOD_FLAG_STACK_REFRESH) != 0u,
          "Sticky Napalm rank4 -8% MS, +24 amp, 7s, max 10 stacks");
    d2_hero_batrider_cast(&env, &ext, nullptr, 0, 0, 300.0f, 0.0f, 5);
    nap = find_mod(&ext, 5, D2_MOD_BAT_NAPALM);
    CHECK(nap != nullptr && nap->stacks == 2 &&
          d2_hero_batrider_sticky_napalm_stacks(&ext, 5) == 2,
          "Sticky Napalm stacks to 2 on second cast");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(agg.ms_pct, -0.16f) &&
          nearf(d2_hero_batrider_sticky_napalm_bonus_damage(&ext, 5), 48.0f),
          "Sticky Napalm 2 stacks = -16% MS and +48 amp");
    float hp0 = env.heroes[5].hp;
    float proc = d2_hero_batrider_sticky_napalm_proc(&env, &ext, 0, 5, 10.0f);
    CHECK(nearf(proc, 43.5f, 0.01f) &&
          nearf(hp0 - env.heroes[5].hp, 43.5f, 0.01f),
          "Sticky Napalm proc: (10 + 48) magic * 0.75 = 43.5");
    CHECK(nearf(d2_hero_batrider_sticky_napalm_damage(1), 6.0f) &&
          nearf(d2_hero_batrider_sticky_napalm_damage(2), 12.0f) &&
          nearf(d2_hero_batrider_sticky_napalm_damage(3), 18.0f) &&
          nearf(d2_hero_batrider_sticky_napalm_damage(4), 24.0f) &&
          nearf(d2_hero_batrider_sticky_napalm_application_damage(4), 28.0f) &&
          nearf(d2_hero_batrider_sticky_napalm_slow_per_stack(4), 0.08f),
          "Sticky Napalm rank tables");

    /* W Flamebreak: 90 impact after MR + 40 DPS 5s + -24% MS + 250 knockback */
    init_duel(&env, &ext, 65, 500.0f);
    hp0 = env.heroes[5].hp;
    ok = d2_hero_batrider_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Batrider W Flamebreak cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 90.0f, 0.01f),
          "Flamebreak rank4 impact 120 magic = 90 after MR");
    D2Modifier *fb = find_mod(&ext, 5, D2_MOD_BAT_FLAMEBREAK);
    CHECK(fb != nullptr && nearf(fb->duration, 5.0f) &&
          nearf(fb->tick_interval, 1.0f) && nearf(fb->dot_dmg, 40.0f) &&
          fb->dot_dmg_type == D2_DMG_MAGICAL &&
          nearf(fb->delta_ms_pct, -0.24f),
          "Flamebreak 40 magical DPS for 5s + -24% MS");
    D2Modifier *kb = find_mod(&ext, 5, D2_MOD_BAT_FLAMEBREAK_KB);
    CHECK(kb != nullptr && nearf(kb->duration, 0.35f) &&
          nearf(env.heroes[5].x, 750.0f),
          "Flamebreak knockback 250u over 0.35s");
    CHECK(nearf(d2_hero_batrider_flamebreak_impact(1), 30.0f) &&
          nearf(d2_hero_batrider_flamebreak_impact(2), 60.0f) &&
          nearf(d2_hero_batrider_flamebreak_impact(3), 90.0f) &&
          nearf(d2_hero_batrider_flamebreak_impact(4), 120.0f) &&
          nearf(d2_hero_batrider_flamebreak_dps(1), 25.0f) &&
          nearf(d2_hero_batrider_flamebreak_dps(4), 40.0f) &&
          nearf(d2_hero_batrider_flamebreak_duration(1), 2.0f) &&
          nearf(d2_hero_batrider_flamebreak_duration(4), 5.0f) &&
          nearf(d2_hero_batrider_flamebreak_radius(), 400.0f),
          "Flamebreak rank tables");

    /* E Firefly: 15s +30% MS phased + 250u thinker 80 DPS on 0.5s ticks */
    init_duel(&env, &ext, 65, 200.0f);
    ok = d2_hero_batrider_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Batrider E Firefly cast succeeds");
    D2Modifier *ff = find_mod(&ext, 0, D2_MOD_BAT_FIREFLY);
    CHECK(ff != nullptr && nearf(ff->duration, 15.0f) &&
          nearf(ff->delta_ms_pct, 0.30f) &&
          (ff->state_mask & D2_STATE_PHASED) != 0u,
          "Firefly rank4 +30% MS flying/phased for 15s");
    D2Thinker *ft = find_thinker(&ext, D2_FX_BAT_FIREFLY);
    CHECK(ft != nullptr && nearf(ft->radius, 250.0f) &&
          nearf(ft->duration, 15.0f) && nearf(ft->interval, 0.5f) &&
          nearf(ft->dmg, 40.0f) && ft->dmg_type == D2_DMG_MAGICAL,
          "Firefly 250u trail D2Thinker 40 magic per 0.5s tick");
    CHECK(nearf(d2_hero_batrider_firefly_dps(1), 20.0f) &&
          nearf(d2_hero_batrider_firefly_dps(2), 40.0f) &&
          nearf(d2_hero_batrider_firefly_dps(3), 60.0f) &&
          nearf(d2_hero_batrider_firefly_dps(4), 80.0f) &&
          nearf(d2_hero_batrider_firefly_ms_pct(1), 0.12f) &&
          nearf(d2_hero_batrider_firefly_ms_pct(4), 0.30f),
          "Firefly rank tables");

    /* R Flaming Lasso: BKB-piercing 3.25s stun/leash + 375 total magic DoT */
    init_duel(&env, &ext, 65, 200.0f);
    env.heroes[5].bkb_timer = 5.0f;
    ok = d2_hero_batrider_cast(&env, &ext, nullptr, 0, 3, 200.0f, 0.0f, 5);
    CHECK(ok == 1, "Batrider R Flaming Lasso cast succeeds on BKB target");
    D2Modifier *lasso = find_mod(&ext, 5, D2_MOD_BAT_LASSO);
    float expected_tick = 375.0f / (3.25f / 0.5f);
    CHECK(lasso != nullptr && nearf(lasso->duration, 3.25f) &&
          nearf(lasso->tick_interval, 0.5f) &&
          nearf(lasso->dot_dmg, expected_tick, 0.01f) &&
          lasso->dot_dmg_type == D2_DMG_MAGICAL &&
          (lasso->state_mask & D2_STATE_STUNNED) != 0u &&
          (lasso->state_mask & D2_STATE_ROOTED) != 0u &&
          (lasso->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
          (lasso->flags & D2_MOD_FLAG_DEBUFF) != 0u,
          "Flaming Lasso BKB-piercing stun/leash + 375 magic DoT");
    CHECK(nearf(env.heroes[5].stun_timer, 3.25f) &&
          find_mod(&ext, 0, D2_MOD_BAT_LASSO_SELF) != nullptr,
          "Flaming Lasso mirrors 3.25s stun and self tether marker");
    CHECK(nearf(d2_hero_batrider_flaming_lasso_damage(1), 125.0f) &&
          nearf(d2_hero_batrider_flaming_lasso_damage(2), 250.0f) &&
          nearf(d2_hero_batrider_flaming_lasso_damage(3), 375.0f) &&
          nearf(d2_hero_batrider_flaming_lasso_duration(1), 2.25f) &&
          nearf(d2_hero_batrider_flaming_lasso_duration(2), 2.75f) &&
          nearf(d2_hero_batrider_flaming_lasso_duration(3), 3.25f),
          "Flaming Lasso rank tables");
}

/* ===================== Chen (66) ===================== */
static void test_chen() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Penitence: 240 pure dmg, -30% MS 8s, allied +80 AS */
    init_duel(&env, &ext, 66, 500.0f);
    add_ally(&env, 1, 300.0f, 1000.0f, 1000.0f);
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_chen_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Chen Q Penitence cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 240.0f, 0.01f),
          "Penitence rank4 240 pure damage bypasses 25% MR");
    D2Modifier *pen = find_mod(&ext, 5, D2_MOD_CHEN_PENITENCE);
    CHECK(pen != nullptr && nearf(pen->duration, 8.0f) &&
          nearf(pen->delta_ms_pct, -0.30f) &&
          (pen->flags & D2_MOD_FLAG_DEBUFF) != 0u,
          "Penitence -30% target slow for 8s");
    D2Modifier *pen_self = find_mod(&ext, 0, D2_MOD_CHEN_PENITENCE_SELF);
    D2Modifier *pen_ally = find_mod(&ext, 1, D2_MOD_CHEN_PENITENCE_SELF);
    CHECK(pen_self != nullptr && pen_ally != nullptr &&
          nearf(pen_self->delta_as, 80.0f) && nearf(pen_self->duration, 8.0f) &&
          nearf(pen_ally->delta_as, 80.0f),
          "Penitence +80 allied AS buff on caster and ally");
    CHECK(nearf(d2_hero_chen_penitence_damage(1), 60.0f) &&
          nearf(d2_hero_chen_penitence_damage(2), 120.0f) &&
          nearf(d2_hero_chen_penitence_damage(3), 180.0f) &&
          nearf(d2_hero_chen_penitence_damage(4), 240.0f) &&
          nearf(d2_hero_chen_penitence_duration(1), 5.0f) &&
          nearf(d2_hero_chen_penitence_duration(4), 8.0f) &&
          nearf(d2_hero_chen_penitence_bonus_attack_speed(1), 20.0f) &&
          nearf(d2_hero_chen_penitence_bonus_attack_speed(4), 80.0f),
          "Penitence rank tables");

    /* W Holy Persuasion: ally +8 armor, +40 damage */
    init_duel(&env, &ext, 66, 500.0f);
    add_ally(&env, 1, 300.0f, 1000.0f, 1000.0f);
    ok = d2_hero_chen_cast(&env, &ext, nullptr, 0, 1, 300.0f, 0.0f, 1);
    CHECK(ok == 1, "Chen W Holy Persuasion cast succeeds");
    D2Modifier *hp_buff = find_mod(&ext, 1, D2_MOD_CHEN_HOLY_PERSUASION);
    CHECK(hp_buff != nullptr && nearf(hp_buff->delta_armor, 8.0f) &&
          nearf(hp_buff->delta_dmg, 40.0f) && hp_buff->duration < 0.0f,
          "Holy Persuasion ally +8 armor/+40 dmg buff");
    CHECK(nearf(d2_hero_chen_holy_persuasion_bonus_armor(1), 2.0f) &&
          nearf(d2_hero_chen_holy_persuasion_bonus_armor(4), 8.0f) &&
          nearf(d2_hero_chen_holy_persuasion_bonus_damage(1), 10.0f) &&
          nearf(d2_hero_chen_holy_persuasion_bonus_damage(4), 40.0f),
          "Holy Persuasion rank tables");

    /* E Divine Favor: aura/active +20 armor, 6s HoT 6 HP/s, +20% heal amp */
    init_duel(&env, &ext, 66, 500.0f);
    add_ally(&env, 1, 200.0f, 500.0f, 1000.0f);
    ok = d2_hero_chen_cast(&env, &ext, nullptr, 0, 2, 200.0f, 0.0f, 1);
    CHECK(ok == 1, "Chen E Divine Favor cast succeeds");
    D2Modifier *df = find_mod(&ext, 1, D2_MOD_CHEN_DIVINE_FAVOR);
    CHECK(df != nullptr && nearf(df->delta_armor, 20.0f) &&
          nearf(df->duration, 6.0f) && nearf(df->tick_interval, 1.0f) &&
          nearf(df->dot_dmg, -6.0f) && df->dot_dmg_type == D2_DMG_MAGICAL,
          "Divine Favor rank4 +20 armor, +6 HP/s HoT, 6s");
    D2Modifier *df_c = find_mod(&ext, 0, D2_MOD_CHEN_DIVINE_FAVOR);
    CHECK(df_c != nullptr && nearf(df_c->delta_armor, 20.0f),
          "Divine Favor aura also affects caster within 1200u");
    CHECK(nearf(d2_hero_chen_divine_favor_heal_amp(&ext, 1), 0.20f),
          "Divine Favor heal amp helper = 20% at rank4");
    float h = d2_hero_chen_divine_favor_heal(&env, &ext, 1, 100.0f);
    CHECK(nearf(h, 120.0f, 0.01f) && nearf(env.heroes[1].hp, 620.0f, 0.01f),
          "Divine Favor amplified heal 100 * 1.20 = 120");
    CHECK(nearf(d2_hero_chen_divine_favor_bonus_armor(1), 5.0f) &&
          nearf(d2_hero_chen_divine_favor_bonus_armor(2), 10.0f) &&
          nearf(d2_hero_chen_divine_favor_bonus_armor(3), 15.0f) &&
          nearf(d2_hero_chen_divine_favor_bonus_armor(4), 20.0f) &&
          nearf(d2_hero_chen_divine_favor_heal_rate(1), 1.5f) &&
          nearf(d2_hero_chen_divine_favor_heal_rate(4), 6.0f),
          "Divine Favor rank tables");

    /* R Hand of God: global ally +400 heal and 40 HP/s HoT for 10s */
    init_duel(&env, &ext, 66, 500.0f);
    add_ally(&env, 1, 4000.0f, 500.0f, 1000.0f);
    env.heroes[0].hp = 1000.0f;
    ok = d2_hero_chen_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Chen R Hand of God cast succeeds");
    CHECK(nearf(env.heroes[0].hp, 1400.0f, 0.01f) &&
          nearf(env.heroes[1].hp, 900.0f, 0.01f),
          "Hand of God rank3 +400 global heal to all allies");
    D2Modifier *hot = find_mod(&ext, 1, D2_MOD_CHEN_HAND_OF_GOD);
    CHECK(hot != nullptr && nearf(hot->duration, 10.0f) &&
          nearf(hot->tick_interval, 1.0f) && nearf(hot->dot_dmg, -40.0f) &&
          hot->dot_dmg_type == D2_DMG_MAGICAL &&
          find_mod(&ext, 0, D2_MOD_CHEN_HAND_OF_GOD) != nullptr,
          "Hand of God 10s HoT 40 HP/s on allies");
    CHECK(nearf(d2_hero_chen_hand_of_god_heal(1), 200.0f) &&
          nearf(d2_hero_chen_hand_of_god_heal(2), 300.0f) &&
          nearf(d2_hero_chen_hand_of_god_heal(3), 400.0f) &&
          nearf(d2_hero_chen_hand_of_god_heal_per_second(1), 20.0f) &&
          nearf(d2_hero_chen_hand_of_god_heal_per_second(2), 30.0f) &&
          nearf(d2_hero_chen_hand_of_god_heal_per_second(3), 40.0f),
          "Hand of God rank tables");
}

/* ===================== Ancient Apparition (68) ===================== */
static void test_ancient_apparition() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Cold Feet: 85 DPS for 4s (0.5s ticks) + 4s delayed 3s stun thinker */
    init_duel(&env, &ext, 68, 500.0f);
    int ok = d2_hero_ancient_apparition_cast(&env, &ext, nullptr, 0, 0,
                                             500.0f, 0.0f, 5);
    CHECK(ok == 1, "Ancient Apparition Q Cold Feet cast succeeds");
    D2Modifier *cf = find_mod(&ext, 5, D2_MOD_AA_COLD_FEET);
    CHECK(cf != nullptr && nearf(cf->duration, 4.0f) &&
          nearf(cf->tick_interval, 0.5f) && nearf(cf->dot_dmg, 42.5f) &&
          cf->dot_dmg_type == D2_DMG_MAGICAL &&
          nearf(cf->delta_ms_pct, -0.10f),
          "Cold Feet 85 DPS -> 42.5 per 0.5s tick, -10% MS, 4s");
    D2Thinker *stun = find_thinker(&ext, D2_FX_AA_COLD_FEET);
    CHECK(stun != nullptr && nearf(stun->x, 500.0f) &&
          nearf(stun->delay, 4.0f) &&
          stun->apply_mod_id == D2_MOD_AA_COLD_FEET_STUN &&
          nearf(stun->apply_mod_dur, 3.0f) &&
          (stun->apply_state_mask & D2_STATE_STUNNED) != 0u,
          "Cold Feet delayed D2Thinker stun 3s after 4s delay");
    CHECK(nearf(d2_hero_aa_cold_feet_dps(1), 25.0f) &&
          nearf(d2_hero_aa_cold_feet_dps(2), 45.0f) &&
          nearf(d2_hero_aa_cold_feet_dps(3), 65.0f) &&
          nearf(d2_hero_aa_cold_feet_dps(4), 85.0f) &&
          nearf(d2_hero_aa_cold_feet_stun_duration(1), 1.8f) &&
          nearf(d2_hero_aa_cold_feet_stun_duration(2), 2.2f) &&
          nearf(d2_hero_aa_cold_feet_stun_duration(3), 2.6f) &&
          nearf(d2_hero_aa_cold_feet_stun_duration(4), 3.0f),
          "Cold Feet rank tables");

    /* W Ice Vortex: 275u thinker, 12s, 40 DPS, -25% MS, -20% MR */
    init_duel(&env, &ext, 68, 500.0f);
    ok = d2_hero_ancient_apparition_cast(&env, &ext, nullptr, 0, 1,
                                         500.0f, 0.0f, 5);
    CHECK(ok == 1, "Ancient Apparition W Ice Vortex cast succeeds");
    D2Modifier *vx = find_mod(&ext, 5, D2_MOD_AA_ICE_VORTEX);
    CHECK(vx != nullptr && nearf(vx->duration, 12.0f) &&
          nearf(vx->delta_ms_pct, -0.25f) && nearf(vx->delta_mr, -0.20f) &&
          (vx->flags & D2_MOD_FLAG_DEBUFF) != 0u,
          "Ice Vortex -25% MS and -20% magic resistance for 12s");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(agg.mr, -0.20f) && nearf(agg.ms_pct, -0.25f),
          "Ice Vortex aggregates -20 MR and -25% MS");
    D2Thinker *vt = find_thinker(&ext, D2_FX_AA_ICE_VORTEX);
    CHECK(vt != nullptr && nearf(vt->radius, 275.0f) &&
          nearf(vt->duration, 12.0f) && nearf(vt->interval, 1.0f) &&
          nearf(vt->dmg, 40.0f) && vt->dmg_type == D2_DMG_MAGICAL,
          "Ice Vortex 275u D2Thinker 40 magic DPS for 12s");
    CHECK(nearf(d2_hero_aa_ice_vortex_dps(1), 10.0f) &&
          nearf(d2_hero_aa_ice_vortex_dps(4), 40.0f) &&
          nearf(d2_hero_aa_ice_vortex_duration(1), 6.0f) &&
          nearf(d2_hero_aa_ice_vortex_duration(4), 12.0f) &&
          nearf(d2_hero_aa_ice_vortex_slow_pct(4), 0.25f) &&
          nearf(d2_hero_aa_ice_vortex_mr_reduction(4), 0.20f),
          "Ice Vortex rank tables");

    /* E Chilling Touch: 3s self buff, attack helper +160 magic/+100% slow */
    init_duel(&env, &ext, 68, 200.0f);
    ok = d2_hero_ancient_apparition_cast(&env, &ext, nullptr, 0, 2,
                                         200.0f, 0.0f, 5);
    CHECK(ok == 1, "Ancient Apparition E Chilling Touch cast succeeds");
    D2Modifier *ct = find_mod(&ext, 0, D2_MOD_AA_CHILLING_TOUCH);
    CHECK(ct != nullptr && nearf(ct->duration, 3.0f) &&
          nearf(ct->delta_dmg, 160.0f),
          "Chilling Touch self buff 3s +160 magic attack damage");
    float hp0 = env.heroes[5].hp;
    float dealt = d2_hero_aa_chilling_touch_attack(&env, &ext, 0, 5, 100.0f);
    CHECK(nearf(dealt, 220.0f, 0.01f) &&
          nearf(hp0 - env.heroes[5].hp, 220.0f, 0.01f),
          "Chilling Touch attack helper 100 phys + 160 magic*0.75 = 220");
    D2Modifier *cts = find_mod(&ext, 5, D2_MOD_AA_CHILLING_TOUCH_SLOW);
    CHECK(cts != nullptr && nearf(cts->duration, 1.0f) &&
          nearf(cts->delta_ms_pct, -1.0f) &&
          (cts->flags & D2_MOD_FLAG_DEBUFF) != 0u,
          "Chilling Touch 100% slow for 1.0s at rank4");
    CHECK(nearf(d2_hero_aa_chilling_touch_damage(1), 40.0f) &&
          nearf(d2_hero_aa_chilling_touch_damage(2), 80.0f) &&
          nearf(d2_hero_aa_chilling_touch_damage(3), 120.0f) &&
          nearf(d2_hero_aa_chilling_touch_damage(4), 160.0f) &&
          nearf(d2_hero_aa_chilling_touch_slow_duration(1), 0.7f) &&
          nearf(d2_hero_aa_chilling_touch_slow_duration(4), 1.0f) &&
          nearf(d2_hero_aa_chilling_touch_attack_range_bonus(4), 150.0f),
          "Chilling Touch rank tables");

    /* R Ice Blast: global wave + zone thinker + BKB-piercing frostbite */
    init_duel(&env, &ext, 68, 500.0f);
    env.heroes[5].bkb_timer = 5.0f;
    ok = d2_hero_ancient_apparition_cast(&env, &ext, nullptr, 0, 3,
                                         500.0f, 0.0f, 5);
    CHECK(ok == 1, "Ancient Apparition R Ice Blast cast succeeds");
    D2LinearWave *ibw = find_wave(&ext, D2_FX_AA_ICE_BLAST);
    CHECK(ibw != nullptr && nearf(std::hypot(ibw->vx, ibw->vy), 1500.0f) &&
          nearf(ibw->start_radius, 300.0f) &&
          nearf(ibw->end_radius, 1000.0f) &&
          ibw->max_dist >= 10000.0f && ibw->pierces_bkb == 1 &&
          ibw->dmg_type == D2_DMG_MAGICAL &&
          ibw->apply_mod_id == D2_MOD_AA_ICE_BLAST_FROSTBITE &&
          nearf(ibw->apply_mod_dur, 12.0f),
          "Ice Blast global 1500 u/s BKB-piercing wave, 300->1000 radius");
    D2Thinker *ibz = find_thinker(&ext, D2_FX_AA_ICE_BLAST_ZONE);
    CHECK(ibz != nullptr && nearf(ibz->x, 500.0f) &&
          nearf(ibz->radius, 300.0f) && nearf(ibz->duration, 12.0f) &&
          nearf(ibz->interval, 1.0f) && nearf(ibz->dmg, 36.0f) &&
          ibz->pierces_bkb == 1,
          "Ice Blast 300u zone D2Thinker 36 magic DPS for 12s");
    D2Modifier *fb = find_mod(&ext, 5, D2_MOD_AA_ICE_BLAST_FROSTBITE);
    CHECK(fb != nullptr && nearf(fb->duration, 12.0f) &&
          nearf(fb->tick_interval, 1.0f) && nearf(fb->dot_dmg, 36.0f) &&
          fb->dot_dmg_type == D2_DMG_MAGICAL &&
          (fb->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
          (fb->flags & D2_MOD_FLAG_DEBUFF) != 0u &&
          (fb->flags & D2_MOD_FLAG_DISPELLABLE) == 0u,
          "Ice Blast frostbite rank3 36 DPS 12s, undispellable, pierces BKB");
    CHECK(d2_hero_aa_ice_blast_heal_prevented(&ext, 5) == 1,
          "Ice Blast frostbite prevents healing");
    CHECK(d2_hero_aa_ice_blast_frostbite_rank(&ext, 5) == 3,
          "Ice Blast frostbite rank helper detects rank3");
    env.heroes[5].hp = 700.0f; /* > 14% of 5620 (786.8)? 700 < 786.8 */
    int shattered = d2_hero_aa_ice_blast_shatter_check(&env, &ext, 0, 5);
    CHECK(shattered == 1 && env.heroes[5].alive == 0 &&
          nearf(env.heroes[5].hp, 0.0f),
          "Ice Blast shatters target below 14% max HP threshold");
    CHECK(nearf(d2_hero_aa_ice_blast_shatter_pct(1), 0.12f) &&
          nearf(d2_hero_aa_ice_blast_shatter_pct(2), 0.13f) &&
          nearf(d2_hero_aa_ice_blast_shatter_pct(3), 0.14f) &&
          nearf(d2_hero_aa_ice_blast_dps(1), 12.0f) &&
          nearf(d2_hero_aa_ice_blast_dps(2), 24.0f) &&
          nearf(d2_hero_aa_ice_blast_dps(3), 36.0f) &&
          nearf(d2_hero_aa_ice_blast_frostbite_duration(1), 10.0f) &&
          nearf(d2_hero_aa_ice_blast_frostbite_duration(2), 11.0f) &&
          nearf(d2_hero_aa_ice_blast_frostbite_duration(3), 12.0f),
          "Ice Blast rank tables");

    /* Shatter must not trigger above threshold. */
    init_duel(&env, &ext, 68, 500.0f);
    d2_hero_aa_ice_blast_frostbite_apply(&env, &ext, 0, 5, 3);
    env.heroes[5].hp = 1200.0f; /* above 786.8 threshold */
    CHECK(d2_hero_aa_ice_blast_shatter_check(&env, &ext, 0, 5) == 0 &&
          env.heroes[5].alive == 1,
          "Ice Blast does not shatter target above threshold");
}

/* ===================== Doom (69) ===================== */
static void test_doom_bringer() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Devour: self +6 armor, +10 HP/s regen for 20s */
    init_duel(&env, &ext, 69, 200.0f);
    int ok = d2_hero_doom_bringer_cast(&env, &ext, nullptr, 0, 0,
                                       200.0f, 0.0f, 5);
    CHECK(ok == 1, "Doom Q Devour cast succeeds");
    D2Modifier *dv = find_mod(&ext, 0, D2_MOD_DOOM_DEVOUR);
    CHECK(dv != nullptr && nearf(dv->delta_armor, 6.0f) &&
          nearf(dv->duration, 20.0f) && nearf(dv->tick_interval, 1.0f) &&
          nearf(dv->dot_dmg, -10.0f) &&
          dv->dot_dmg_type == D2_DMG_MAGICAL,
          "Devour rank4 +6 armor and 10 HP/s regen for 20s");
    CHECK(nearf(d2_hero_doom_bringer_devour_bonus_armor(1), 3.0f) &&
          nearf(d2_hero_doom_bringer_devour_bonus_armor(2), 4.0f) &&
          nearf(d2_hero_doom_bringer_devour_bonus_armor(3), 5.0f) &&
          nearf(d2_hero_doom_bringer_devour_bonus_armor(4), 6.0f) &&
          nearf(d2_hero_doom_bringer_devour_hp_regen(1), 4.0f) &&
          nearf(d2_hero_doom_bringer_devour_hp_regen(4), 10.0f),
          "Devour rank tables");

    /* W Scorched Earth: 666u thinker 50 DPS 16s + +10% MS/+6.66 regen */
    init_duel(&env, &ext, 69, 300.0f);
    ok = d2_hero_doom_bringer_cast(&env, &ext, nullptr, 0, 1,
                                   0.0f, 0.0f, -1);
    CHECK(ok == 1, "Doom W Scorched Earth cast succeeds");
    D2Modifier *se = find_mod(&ext, 0, D2_MOD_DOOM_SCORCHED_EARTH);
    CHECK(se != nullptr && nearf(se->duration, 16.0f) &&
          nearf(se->delta_ms_pct, 0.10f) &&
          nearf(se->tick_interval, 1.0f) &&
          nearf(se->dot_dmg, -6.66f, 0.01f) &&
          se->dot_dmg_type == D2_DMG_MAGICAL,
          "Scorched Earth rank4 +10% MS and +6.66 HP/s for 16s");
    D2Thinker *st = find_thinker(&ext, D2_FX_DOOM_SCORCHED_EARTH);
    CHECK(st != nullptr && nearf(st->radius, 666.0f) &&
          nearf(st->duration, 16.0f) && nearf(st->interval, 1.0f) &&
          nearf(st->dmg, 50.0f) && st->dmg_type == D2_DMG_MAGICAL,
          "Scorched Earth 666u D2Thinker 50 magic DPS for 16s");
    CHECK(nearf(d2_hero_doom_bringer_scorched_earth_dps(1), 20.0f) &&
          nearf(d2_hero_doom_bringer_scorched_earth_dps(2), 30.0f) &&
          nearf(d2_hero_doom_bringer_scorched_earth_dps(3), 40.0f) &&
          nearf(d2_hero_doom_bringer_scorched_earth_dps(4), 50.0f) &&
          nearf(d2_hero_doom_bringer_scorched_earth_duration(1), 10.0f) &&
          nearf(d2_hero_doom_bringer_scorched_earth_duration(2), 12.0f) &&
          nearf(d2_hero_doom_bringer_scorched_earth_duration(3), 14.0f) &&
          nearf(d2_hero_doom_bringer_scorched_earth_duration(4), 16.0f) &&
          nearf(d2_hero_doom_bringer_scorched_earth_ms_pct(1), 0.07f) &&
          nearf(d2_hero_doom_bringer_scorched_earth_ms_pct(4), 0.10f),
          "Scorched Earth rank tables");

    /* E Infernal Blade: 0.66s mini-stun + 4s max-HP% magic burn */
    init_duel(&env, &ext, 69, 150.0f);
    ok = d2_hero_doom_bringer_cast(&env, &ext, nullptr, 0, 2,
                                   150.0f, 0.0f, 5);
    CHECK(ok == 1, "Doom E Infernal Blade cast succeeds");
    D2Modifier *ministun = find_mod(&ext, 5, D2_MOD_DOOM_INFERNAL_BLADE);
    CHECK(ministun != nullptr && nearf(ministun->duration, 0.66f) &&
          (ministun->state_mask & D2_STATE_STUNNED) != 0u &&
          nearf(env.heroes[5].stun_timer, 0.66f),
          "Infernal Blade 0.66s mini-stun");
    D2Modifier *burn = find_mod(&ext, 5, D2_MOD_DOOM_INFERNAL_BLADE_DOT);
    float burn_total = 66.0f + 0.0425f * 5620.0f; /* 304.85 */
    CHECK(burn != nullptr && nearf(burn->duration, 4.0f) &&
          nearf(burn->tick_interval, 1.0f) &&
          nearf(burn->dot_dmg, burn_total / 4.0f, 0.01f) &&
          burn->dot_dmg_type == D2_DMG_MAGICAL &&
          nearf(d2_hero_doom_bringer_infernal_blade_burn_total(4, 5620.0f),
                burn_total, 0.01f),
          "Infernal Blade 4s burn = (66 + 4.25% max HP)/4 per tick");
    CHECK(nearf(d2_hero_doom_bringer_infernal_blade_burn_damage(1), 18.0f) &&
          nearf(d2_hero_doom_bringer_infernal_blade_burn_damage(2), 34.0f) &&
          nearf(d2_hero_doom_bringer_infernal_blade_burn_damage(3), 50.0f) &&
          nearf(d2_hero_doom_bringer_infernal_blade_burn_damage(4), 66.0f) &&
          nearf(d2_hero_doom_bringer_infernal_blade_burn_pct(1), 0.005f) &&
          nearf(d2_hero_doom_bringer_infernal_blade_burn_pct(2), 0.0175f) &&
          nearf(d2_hero_doom_bringer_infernal_blade_burn_pct(3), 0.030f) &&
          nearf(d2_hero_doom_bringer_infernal_blade_burn_pct(4), 0.0425f),
          "Infernal Blade rank tables");

    /* R Doom: BKB-piercing pure 66 DPS for 16s + silence + mute */
    init_duel(&env, &ext, 69, 300.0f);
    env.heroes[5].bkb_timer = 5.0f;
    ok = d2_hero_doom_bringer_cast(&env, &ext, nullptr, 0, 3,
                                   300.0f, 0.0f, 5);
    CHECK(ok == 1, "Doom R Doom cast succeeds on BKB target");
    D2Modifier *dm = find_mod(&ext, 5, D2_MOD_DOOM_DOOM);
    CHECK(dm != nullptr && nearf(dm->duration, 16.0f) &&
          nearf(dm->tick_interval, 1.0f) && nearf(dm->dot_dmg, 66.0f) &&
          dm->dot_dmg_type == D2_DMG_PURE &&
          dm->state_mask == (D2_STATE_SILENCED | D2_STATE_MUTED) &&
          (dm->flags & D2_MOD_FLAG_DEBUFF) != 0u &&
          (dm->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
          (dm->flags & D2_MOD_FLAG_DISPELLABLE) == 0u,
          "Doom BKB-piercing pure 66 DPS 16s, silenced and muted");
    CHECK(nearf(env.heroes[5].silence_timer, 16.0f),
          "Doom mirrors 16s silence_timer");
    CHECK(nearf(d2_hero_doom_bringer_doom_dps(1), 22.0f) &&
          nearf(d2_hero_doom_bringer_doom_dps(2), 44.0f) &&
          nearf(d2_hero_doom_bringer_doom_dps(3), 66.0f) &&
          nearf(d2_hero_doom_bringer_doom_duration(1), 12.0f) &&
          nearf(d2_hero_doom_bringer_doom_duration(2), 14.0f) &&
          nearf(d2_hero_doom_bringer_doom_duration(3), 16.0f),
          "Doom rank tables");

    /* Doom tick bank emits 66 pure DPS. */
    float pd = 0.0f, md = 0.0f, pu = 0.0f, hl = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 1.0f, &pd, &md, &pu, &hl);
    CHECK(nearf(pd, 0.0f) && nearf(md, 0.0f) && nearf(pu, 66.0f) &&
          nearf(hl, 0.0f),
          "Doom modifier tick bank outputs 66 pure damage per second");
}

int main() {
    test_broodmother();
    test_weaver();
    test_batrider();
    test_chen();
    test_ancient_apparition();
    test_doom_bringer();
    std::printf("Wave 3C heroes: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
