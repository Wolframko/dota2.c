#include "heroes/hero_rubick.cuh"
#include "heroes/hero_kez.cuh"
#include "heroes/hero_enigma.cuh"
#include "heroes/hero_magnataur.cuh"
#include "heroes/hero_necrolyte.cuh"
#include "heroes/hero_mirana.cuh"
#include <cstdio>
#include <cstring>
#include <cmath>

static int g_pass = 0, g_fail = 0;
#define CHECK(cond, msg) do { \
    if (cond) { ++g_pass; } \
    else { ++g_fail; std::fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); } \
} while (0)

static void init_duel(D2EnvState *env, D2HeroExtState *ext,
                      float dummy_x, int dummy_mr_pct) {
    std::memset(env, 0, sizeof(*env));
    std::memset(ext, 0, sizeof(*ext));
    env->rng_state = 0x1234567u;
    D2Hero *c = &env->heroes[0];
    c->alive = 1; c->team = 0; c->x = 0.0f; c->y = 0.0f; c->yaw = 0.0f;
    c->level = 30; c->max_hp = 2420.0f; c->hp = 2420.0f;
    c->magic_resist = 0.25f; c->armor = 0.0f; c->move_speed = 300.0f;
    c->base_dmg = 150.0f;
    D2Hero *t = &env->heroes[5];
    t->alive = 1; t->team = 1; t->x = dummy_x; t->y = 0.0f;
    t->level = 30; t->max_hp = 5620.0f; t->hp = 5620.0f;
    t->magic_resist = (float)dummy_mr_pct / 100.0f;
    t->armor = 0.0f; t->move_speed = 270.0f;
}

static void add_enemy(D2EnvState *env, int slot, float x, float y) {
    D2Hero *e = &env->heroes[slot];
    e->alive = 1; e->team = 1; e->x = x; e->y = y;
    e->level = 30; e->max_hp = 5620.0f; e->hp = 5620.0f;
    e->magic_resist = 0.25f; e->armor = 0.0f; e->move_speed = 270.0f;
}

static void add_ally(D2EnvState *env, int slot, float x, float y,
                     float hp, float max_hp, float base_dmg) {
    D2Hero *a = &env->heroes[slot];
    a->alive = 1; a->team = 0; a->x = x; a->y = y;
    a->level = 30; a->hp = hp; a->max_hp = max_hp;
    a->magic_resist = 0.25f; a->armor = 0.0f; a->move_speed = 300.0f;
    a->base_dmg = base_dmg;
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

static int count_waves(D2HeroExtState *ext, uint16_t effect_id) {
    int n = 0;
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i)
        if (ext->waves[i].active && ext->waves[i].effect_id == effect_id) ++n;
    return n;
}

static bool nearf(float a, float b, float eps = 1e-3f) {
    return std::fabs(a - b) <= eps;
}

/* ===================== Rubick (86) ===================== */
static void test_rubick() {
    D2EnvState env;
    D2HeroExtState ext;

    init_duel(&env, &ext, 500.0f, 25);
    int ok = d2_hero_rubick_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Rubick Q Telekinesis cast succeeds");
    D2Modifier *tk = find_mod(&ext, 5, D2_MOD_RUBICK_TELEKINESIS);
    CHECK(tk != nullptr, "Rubick Telekinesis lift modifier applied");
    if (tk) {
        CHECK(nearf(tk->duration, 1.7f), "Rubick Telekinesis rank4 lift = 1.7s");
        CHECK((tk->state_mask & D2_STATE_STUNNED) != 0u, "Rubick Telekinesis stuns target");
    }
    CHECK(nearf(env.heroes[5].stun_timer, 1.7f), "Rubick Telekinesis stun_timer 1.7s");
    D2Thinker *land = find_thinker(&ext, D2_FX_RUBICK_TELEKINESIS_LAND);
    CHECK(land != nullptr, "Rubick Telekinesis landing AoE D2Thinker spawned");
    if (land) {
        CHECK(nearf(land->radius, 377.0f), "Rubick Telekinesis rank4 landing radius = 377");
        CHECK(nearf(land->delay, 1.7f), "Rubick Telekinesis landing delay = lift 1.7s");
        CHECK(land->apply_mod_id == D2_MOD_RUBICK_TELEKINESIS_LAND &&
              nearf(land->apply_mod_dur, 1.5f) &&
              (land->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Rubick Telekinesis landing AoE stun 1.5s");
        add_enemy(&env, 6, 650.0f, 0.0f);
        D2Modifier lm{};
        lm.mod_id = land->apply_mod_id;
        lm.caster_slot = 0;
        lm.flags = land->apply_mod_flags;
        lm.duration = land->apply_mod_dur;
        lm.state_mask = land->apply_state_mask;
        d2_hc_apply_mod(&env, &ext, 6, &lm);
        CHECK(nearf(env.heroes[6].stun_timer, 1.5f),
              "Rubick Telekinesis landing AoE stuns neighbor in 377u");
    }
    CHECK(nearf(d2_hero_rubick_telekinesis_lift(1), 0.95f) &&
          nearf(d2_hero_rubick_telekinesis_stun(4), 1.5f) &&
          nearf(d2_hero_rubick_telekinesis_radius(1), 302.0f),
          "Rubick Telekinesis helper tables");

    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[5].base_dmg = 100.0f;
    ok = d2_hero_rubick_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Rubick W Fade Bolt cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 243.75f),
          "Rubick Fade Bolt rank4 = 243.75 df (live oracle)");
    D2Modifier *fb = find_mod(&ext, 5, D2_MOD_RUBICK_FADE_BOLT_DEBUFF);
    CHECK(fb != nullptr, "Rubick Fade Bolt debuff applied");
    if (fb) {
        CHECK(nearf(fb->duration, 9.0f), "Rubick Fade Bolt debuff duration 9s");
        CHECK(nearf(fb->delta_dmg, -24.0f), "Rubick Fade Bolt -24% attack dmg on 100 base");
    }
    CHECK(nearf(d2_hero_rubick_fade_bolt_damage(1), 85.0f) &&
          nearf(d2_hero_rubick_fade_bolt_damage(4), 325.0f) &&
          nearf(d2_hero_rubick_fade_bolt_reduction_pct(4), 24.0f),
          "Rubick Fade Bolt damage/reduction tables");

    init_duel(&env, &ext, 500.0f, 25);
    add_enemy(&env, 6, 900.0f, 0.0f);
    add_enemy(&env, 7, 1300.0f, 0.0f);
    d2_hero_rubick_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(nearf(5620.0f - env.heroes[5].hp, 243.75f),
          "Rubick Fade Bolt bounce 1 = 243.75");
    CHECK(nearf(5620.0f - env.heroes[6].hp, 229.125f, 0.02f),
          "Rubick Fade Bolt bounce 2 = 229.125 (6% falloff)");
    CHECK(nearf(5620.0f - env.heroes[7].hp, 215.3775f, 0.03f),
          "Rubick Fade Bolt bounce 3 = 215.38");

    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_rubick_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(find_mod(&ext, 5, D2_MOD_RUBICK_FADE_BOLT_DEBUFF) == nullptr,
          "Rubick Fade Bolt debuff blocked by BKB");

    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_rubick_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Rubick E Arcane Supremacy cast succeeds");
    CHECK(find_mod(&ext, 0, D2_MOD_RUBICK_ARCANE_SUPREMACY) != nullptr,
          "Rubick Arcane Supremacy passive marker applied");
    CHECK(nearf(d2_hero_rubick_arcane_spell_amp(1), 9.0f) &&
          nearf(d2_hero_rubick_arcane_spell_amp(4), 21.0f) &&
          nearf(d2_hero_rubick_arcane_cast_range(4), 200.0f),
          "Rubick Arcane Supremacy tables 9..21% / 50..200 range");

    init_duel(&env, &ext, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_rubick_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Rubick R Spell Steal cast succeeds");
    D2Modifier *ss = find_mod(&ext, 0, D2_MOD_RUBICK_SPELL_STEAL);
    CHECK(ss != nullptr && nearf(ss->duration, 300.0f),
          "Rubick Spell Steal rank3 duration 300s");
    CHECK(nearf(d2_hero_rubick_spell_steal_duration(1), 180.0f) &&
          nearf(d2_hero_rubick_spell_steal_duration(2), 240.0f),
          "Rubick Spell Steal duration table 180/240/300");
}

/* ===================== Kez (145) ===================== */
static void test_kez() {
    D2EnvState env;
    D2HeroExtState ext;

    init_duel(&env, &ext, 200.0f, 25);
    env.heroes[0].base_dmg = 208.0f;
    int ok = d2_hero_kez_cast(&env, &ext, nullptr, 0, 0, 200.0f, 0.0f, 5);
    CHECK(ok == 1, "Kez Q Echo Slash cast succeeds");
    CHECK(count_waves(&ext, D2_FX_KEZ_ECHO_SLASH) == 2,
          "Kez Echo Slash spawns 2 multi-strike D2LinearWaves");
    D2LinearWave *ew = find_wave(&ext, D2_FX_KEZ_ECHO_SLASH);
    CHECK(ew != nullptr, "Kez Echo Slash wave present");
    if (ew) {
        CHECK(ew->dmg_type == D2_DMG_PHYSICAL, "Kez Echo Slash physical");
        CHECK(nearf(ew->dmg, 286.0f), "Kez Echo Slash rank4 = 130 + 75%*208 = 286");
        CHECK(nearf(ew->max_dist, 800.0f) && nearf(ew->start_radius, 200.0f),
              "Kez Echo Slash 800u long x 200u radius");
        CHECK(nearf(ew->vx, 1600.0f, 0.01f) && nearf(ew->vy, 0.0f, 0.01f),
              "Kez Echo Slash aims at target");
        CHECK(ew->apply_mod_id == D2_MOD_KEZ_ECHO_SLASH_SLOW &&
              nearf(ew->apply_mod_dur, 0.25f) &&
              nearf(ew->apply_ms_pct, -1.0f),
              "Kez Echo Slash slow -100% for 0.25s");
    }
    CHECK(nearf(d2_hero_kez_echo_strike_damage(4, 211.6667f), 288.75f, 0.01f),
          "Kez Echo Slash matches live 288.75 physical oracle at rank4");
    CHECK(nearf(d2_hero_kez_echo_strike_damage(1, 100.0f), 70.0f),
          "Kez Echo Slash rank1 = 40 + 30% attack");

    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[0].base_dmg = 207.0f;
    ok = d2_hero_kez_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Kez W Grappling Claw cast succeeds");
    CHECK(nearf(env.heroes[0].x, 425.0f, 0.01f),
          "Kez Grappling Claw stops 75u from target");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 207.0f),
          "Kez Grappling Claw rank4 full attack = 207 physical (live oracle)");
    D2Modifier *gs = find_mod(&ext, 5, D2_MOD_KEZ_GRAPPLE_SLOW);
    CHECK(gs != nullptr && nearf(gs->duration, 1.0f) &&
          nearf(gs->delta_ms_pct, -1.0f),
          "Kez Grappling Claw slow -100% for 1s");
    CHECK(nearf(env.heroes[5].slow_pct, 1.0f) &&
          nearf(env.heroes[5].slow_timer, 1.0f),
          "Kez Grappling Claw mirrors slow");
    CHECK(nearf(d2_hero_kez_grapple_range(1), 650.0f) &&
          nearf(d2_hero_kez_grapple_range(4), 950.0f) &&
          nearf(d2_hero_kez_grapple_slow_pct(4), 100.0f),
          "Kez Grappling Claw range/slow tables");

    init_duel(&env, &ext, 150.0f, 25);
    env.heroes[0].base_dmg = 100.0f;
    ok = d2_hero_kez_cast(&env, &ext, nullptr, 0, 2, 150.0f, 0.0f, 5);
    CHECK(ok == 1, "Kez E Kazurai Katana cast succeeds");
    CHECK(find_mod(&ext, 0, D2_MOD_KEZ_KATANA_PASSIVE) != nullptr,
          "Kez Kazurai Katana passive marker applied");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 100.0f),
          "Kez Kazurai Katana instant attack = 100 physical");
    D2Modifier *imp = find_mod(&ext, 5, D2_MOD_KEZ_KATANA_IMPALE);
    CHECK(imp != nullptr && nearf(imp->duration, 0.5f) &&
          (imp->state_mask & D2_STATE_ROOTED) != 0u,
          "Kez Kazurai Katana impales/roots 0.5s");
    D2Modifier *bleed = find_mod(&ext, 5, D2_MOD_KEZ_KATANA_BLEED);
    CHECK(bleed != nullptr, "Kez Kazurai Katana bleed modifier applied");
    if (bleed) {
        CHECK(nearf(bleed->dot_dmg, 12.0f), "Kez Katana rank4 bleed = 12%*100 = 12/s");
        CHECK(nearf(bleed->tick_interval, 1.0f) && nearf(bleed->duration, 7.0f),
              "Kez Katana bleed 7s, 1s ticks");
        CHECK(bleed->dot_dmg_type == D2_DMG_PHYSICAL, "Kez Katana bleed physical");
        CHECK((bleed->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
              "Kez Katana bleed pierces BKB");
    }
    d2_hero_kez_cast(&env, &ext, nullptr, 0, 2, 150.0f, 0.0f, 5);
    bleed = find_mod(&ext, 5, D2_MOD_KEZ_KATANA_BLEED);
    CHECK(bleed != nullptr && bleed->stacks == 2,
          "Kez Kazurai Katana bleed stacks to 2");
    float dot_total = 0.0f;
    int ticks = 0;
    for (int i = 0; i < 70; ++i) {
        float pd = 0.0f, md = 0.0f, pud = 0.0f, heal = 0.0f;
        d2_mod_tick_bank(&ext.mods[5], 0.1f, &pd, &md, &pud, &heal);
        if (pd > 0.0f) {
            ++ticks;
            dot_total += d2_hc_deal_hero_damage(&env, &ext, 0, 5, pd,
                                                D2_DMG_PHYSICAL, 0);
        }
    }
    CHECK(ticks == 7, "Kez Katana bleed ticks 7 times over 7s");
    CHECK(nearf(dot_total, 168.0f, 0.05f),
          "Kez Katana 2-stack bleed = 7 * 24 = 168 physical");

    init_duel(&env, &ext, 150.0f, 25);
    env.heroes[0].hp = 500.0f;
    float healed = d2_hero_kez_katana_lifesteal(&env, 0, 200.0f, 1);
    CHECK(nearf(healed, 200.0f) && nearf(env.heroes[0].hp, 700.0f),
          "Kez Katana lifesteal helper shard = 100% of 200");
    float no_heal = d2_hero_kez_katana_lifesteal(&env, 0, 200.0f, 0);
    CHECK(nearf(no_heal, 0.0f) && nearf(env.heroes[0].hp, 700.0f),
          "Kez Katana base lifesteal helper = 0%");
    CHECK(nearf(d2_hero_kez_katana_bleed_pct(1), 3.0f) &&
          nearf(d2_hero_kez_katana_bleed_pct(4), 12.0f),
          "Kez Katana bleed table 3..12%");

    init_duel(&env, &ext, 200.0f, 25);
    ext.ability_lvl[0][3] = 3;
    env.heroes[0].hp = 500.0f;
    ok = d2_hero_kez_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Kez R Raptor Dance cast succeeds");
    CHECK(nearf(d2_hero_kez_raptor_strike_damage(3, 5620.0f), 360.75f),
          "Kez Raptor Dance rank3 strike = 150 + 3.75%*5620 = 360.75");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 1443.0f, 0.05f),
          "Kez Raptor Dance 4 strikes = 1443 pure (live 4x360)");
    CHECK(nearf(env.heroes[0].hp, 1943.0f, 0.05f),
          "Kez Raptor Dance lifesteals 100% of 1443 dealt");
    D2Modifier *inv = find_mod(&ext, 0, D2_MOD_KEZ_RAPTOR_INVULN);
    CHECK(inv != nullptr && nearf(inv->duration, 0.2f) &&
          (inv->state_mask & D2_STATE_INVULN) != 0u,
          "Kez Raptor Dance invulnerability 0.2s");
    float blocked = d2_hc_deal_hero_damage(&env, &ext, 5, 0, 100.0f,
                                           D2_DMG_PURE, 1);
    CHECK(nearf(blocked, 0.0f), "Kez Raptor Dance invulnerability blocks damage");
    CHECK(nearf(d2_hero_kez_raptor_base_damage(1), 50.0f) &&
          nearf(d2_hero_kez_raptor_maxhp_pct(1), 2.75f) &&
          nearf(d2_hero_kez_raptor_maxhp_pct(3), 3.75f),
          "Kez Raptor Dance base/maxHP tables");

    init_duel(&env, &ext, 200.0f, 25);
    ext.ability_lvl[0][3] = 3;
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_kez_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(nearf(5620.0f - env.heroes[5].hp, 1443.0f, 0.05f),
          "Kez Raptor Dance pure max-HP strikes pierce BKB");
}

/* ===================== Enigma (33) ===================== */
static void test_enigma() {
    D2EnvState env;
    D2HeroExtState ext;

    init_duel(&env, &ext, 500.0f, 25);
    int ok = d2_hero_enigma_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Enigma Q Malefice cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 75.0f),
          "Enigma Malefice rank4 first instance = 75 magic (live oracle)");
    D2Modifier *st = find_mod(&ext, 5, D2_MOD_ENIGMA_MALEFICE_STUN);
    CHECK(st != nullptr && nearf(st->duration, 0.9f) &&
          (st->state_mask & D2_STATE_STUNNED) != 0u,
          "Enigma Malefice rank4 stun 0.9s");
    CHECK(nearf(env.heroes[5].stun_timer, 0.9f),
          "Enigma Malefice stun_timer 0.9s");
    D2Modifier *mk = find_mod(&ext, 5, D2_MOD_ENIGMA_MALEFICE);
    CHECK(mk != nullptr && nearf(mk->duration, 4.0f),
          "Enigma Malefice marker duration 4s");
    D2Thinker *mt = find_thinker(&ext, D2_FX_ENIGMA_MALEFICE);
    CHECK(mt != nullptr, "Enigma Malefice periodic D2Thinker spawned");
    if (mt) {
        CHECK(mt->dmg_type == D2_DMG_MAGICAL && nearf(mt->dmg, 100.0f),
              "Enigma Malefice 100 magic per instance");
        CHECK(nearf(mt->interval, 2.0f) && nearf(mt->duration, 4.0f),
              "Enigma Malefice 2s tick, 2 remaining ticks over 4s");
        CHECK(mt->apply_mod_id == D2_MOD_ENIGMA_MALEFICE_STUN &&
              nearf(mt->apply_mod_dur, 0.9f) &&
              (mt->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Enigma Malefice thinker applies 0.9s stun");
    }
    CHECK(nearf(d2_hero_enigma_malefice_damage(1), 55.0f) &&
          nearf(d2_hero_enigma_malefice_damage(4), 100.0f) &&
          nearf(d2_hero_enigma_malefice_stun(4), 0.9f),
          "Enigma Malefice damage/stun tables 55..100 / 0.3..0.9");

    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_enigma_cast(&env, &ext, nullptr, 0, 1, 400.0f, 0.0f, -1);
    CHECK(ok == 1, "Enigma W Demonic Summoning cast succeeds");
    CHECK(nearf(env.heroes[0].hp, 2270.0f),
          "Enigma Demonic Summoning rank4 health cost = 150 (live oracle)");
    D2Modifier *dc = find_mod(&ext, 0, D2_MOD_ENIGMA_DEMONIC);
    CHECK(dc != nullptr && nearf(dc->duration, 40.0f),
          "Enigma Demonic Summoning marker duration 40s");
    CHECK(nearf(d2_hero_enigma_eidolon_hp(4), 240.0f) &&
          nearf(d2_hero_enigma_eidolon_damage(4), 51.0f) &&
          nearf(d2_hero_enigma_eidolon_ms(4), 370.0f) &&
          nearf(d2_hero_enigma_eidolon_mr(4), 60.0f) &&
          nearf(d2_hero_enigma_eidolon_range(4), 500.0f) &&
          nearf(d2_hero_enigma_health_cost(1), 75.0f),
          "Enigma Demonic Summoning eidolon tables");

    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_enigma_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Enigma E Midnight Pulse cast succeeds");
    D2Thinker *mp = find_thinker(&ext, D2_FX_ENIGMA_MIDNIGHT_PULSE);
    CHECK(mp != nullptr, "Enigma Midnight Pulse D2Thinker spawned");
    if (mp) {
        CHECK(mp->dmg_type == D2_DMG_MAGICAL, "Enigma Midnight Pulse magical");
        CHECK(nearf(mp->radius, 600.0f) && nearf(mp->duration, 12.0f),
              "Enigma Midnight Pulse 600u for 12s at rank4");
        CHECK(nearf(mp->interval, 0.5f) && nearf(mp->delay, 0.0f),
              "Enigma Midnight Pulse 0.5s tick");
        CHECK(nearf(mp->dmg, 291.0f, 0.01f),
              "Enigma Midnight Pulse tick = (20 + 10%*5620)*0.5 = 291 raw");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, mp->dmg,
                                              mp->dmg_type, mp->pierces_bkb);
        CHECK(nearf(dealt, 218.25f, 0.01f),
              "Enigma Midnight Pulse tick = 218.25 df (live oracle)");
    }
    CHECK(nearf(d2_hero_enigma_midnight_pulse_tick(1, 5620.0f), 114.9f, 0.01f) &&
          nearf(d2_hero_enigma_midnight_pulse_duration(1), 9.0f),
          "Enigma Midnight Pulse helper tables");

    init_duel(&env, &ext, 225.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_enigma_cast(&env, &ext, nullptr, 0, 3, 225.0f, 0.0f, 5);
    CHECK(ok == 1, "Enigma R Black Hole cast succeeds");
    D2Thinker *bh = find_thinker(&ext, D2_FX_ENIGMA_BLACK_HOLE);
    CHECK(bh != nullptr, "Enigma Black Hole D2Thinker spawned");
    if (bh) {
        CHECK(bh->dmg_type == D2_DMG_PURE && bh->pierces_bkb == 1,
              "Enigma Black Hole pure BKB-piercing");
        CHECK(nearf(bh->radius, 420.0f) && nearf(bh->duration, 4.0f),
              "Enigma Black Hole 420u for 4s");
        CHECK(nearf(bh->interval, 1.0f) && nearf(bh->dmg, 180.0f),
              "Enigma Black Hole 180 pure per second x 4");
        CHECK(bh->apply_mod_id == D2_MOD_ENIGMA_BLACK_HOLE_PULL &&
              (bh->apply_mod_flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
              (bh->apply_state_mask & (D2_STATE_STUNNED | D2_STATE_SILENCED)) ==
                  (D2_STATE_STUNNED | D2_STATE_SILENCED),
              "Enigma Black Hole applies BKB-piercing stun+silence pull");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, bh->dmg,
                                              bh->dmg_type, bh->pierces_bkb);
        CHECK(nearf(dealt, 180.0f), "Enigma Black Hole hit = 180 pure (live oracle)");
    }
    D2Modifier *bhs = find_mod(&ext, 5, D2_MOD_ENIGMA_BLACK_HOLE_STUN);
    CHECK(bhs != nullptr && nearf(bhs->duration, 4.0f) &&
          (bhs->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
          (bhs->state_mask & D2_STATE_STUNNED) != 0u,
          "Enigma Black Hole 4s BKB-piercing stun");
    CHECK(nearf(env.heroes[5].stun_timer, 4.0f),
          "Enigma Black Hole stun_timer 4.0s");

    init_duel(&env, &ext, 225.0f, 25);
    ext.ability_lvl[0][3] = 3;
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_enigma_cast(&env, &ext, nullptr, 0, 3, 225.0f, 0.0f, 5);
    CHECK(find_mod(&ext, 5, D2_MOD_ENIGMA_BLACK_HOLE_STUN) != nullptr &&
          nearf(env.heroes[5].stun_timer, 4.0f),
          "Enigma Black Hole stuns through BKB");
    CHECK(nearf(d2_hero_enigma_black_hole_damage(1), 90.0f) &&
          nearf(d2_hero_enigma_black_hole_damage(3), 180.0f),
          "Enigma Black Hole damage table 90/135/180");
}

/* ===================== Magnus (97) ===================== */
static void test_magnus() {
    D2EnvState env;
    D2HeroExtState ext;

    init_duel(&env, &ext, 500.0f, 25);
    int ok = d2_hero_magnataur_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Magnus Q Shockwave cast succeeds");
    D2LinearWave *sw = find_wave(&ext, D2_FX_MAGNUS_SHOCKWAVE);
    CHECK(sw != nullptr, "Magnus Shockwave spawns D2LinearWave");
    if (sw) {
        CHECK(sw->dmg_type == D2_DMG_MAGICAL && nearf(sw->dmg, 300.0f),
              "Magnus Shockwave rank4 = 300 magical");
        CHECK(nearf(sw->max_dist, 1200.0f) && nearf(sw->vx, 1200.0f, 0.01f),
              "Magnus Shockwave range 1200 at 1200u/s");
        CHECK(nearf(sw->start_radius, 200.0f) && nearf(sw->end_radius, 200.0f),
              "Magnus Shockwave width 200");
        CHECK(sw->apply_mod_id == D2_MOD_MAGNUS_SHOCKWAVE_SLOW &&
              nearf(sw->apply_mod_dur, 1.0f) &&
              nearf(sw->apply_ms_pct, -0.75f),
              "Magnus Shockwave applies -75% MS slow for 1s");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, sw->dmg,
                                              sw->dmg_type, sw->pierces_bkb);
        CHECK(nearf(dealt, 225.0f), "Magnus Shockwave = 225 df (live oracle)");
    }
    CHECK(nearf(env.heroes[5].x, 350.0f, 0.01f),
          "Magnus Shockwave pulls target 150u toward caster");
    D2Modifier *sp = find_mod(&ext, 5, D2_MOD_MAGNUS_SHOCKWAVE_PULL);
    CHECK(sp != nullptr && nearf(sp->duration, 0.2f),
          "Magnus Shockwave pull modifier 0.2s");
    D2Modifier *ss = find_mod(&ext, 5, D2_MOD_MAGNUS_SHOCKWAVE_SLOW);
    CHECK(ss != nullptr && nearf(ss->duration, 1.0f) &&
          nearf(ss->delta_ms_pct, -0.75f),
          "Magnus Shockwave slow modifier -75% for 1s");
    CHECK(nearf(d2_hero_magnus_shockwave_damage(1), 90.0f) &&
          nearf(d2_hero_magnus_shockwave_slow_duration(1), 0.55f),
          "Magnus Shockwave helper tables 90..300 / 0.55..1s");

    init_duel(&env, &ext, 500.0f, 25);
    add_ally(&env, 1, 100.0f, 0.0f, 2000.0f, 2000.0f, 100.0f);
    env.heroes[0].base_dmg = 176.0f;
    ok = d2_hero_magnataur_cast(&env, &ext, nullptr, 0, 1, 100.0f, 0.0f, 1);
    CHECK(ok == 1, "Magnus W Empower ally cast succeeds");
    D2Modifier *em = find_mod(&ext, 1, D2_MOD_MAGNUS_EMPOWER);
    CHECK(em != nullptr && nearf(em->duration, 39.0f) &&
          nearf(em->delta_dmg, 40.0f),
          "Magnus Empower ally rank4 +40 dmg for 39s");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[1]);
    CHECK(nearf(agg.dmg, 40.0f), "Magnus Empower ally aggregate +40 dmg");
    CHECK(nearf(d2_hero_magnus_empower_bonus_pct(1), 16.0f) &&
          nearf(d2_hero_magnus_empower_bonus_pct(4), 40.0f) &&
          nearf(d2_hero_magnus_empower_cleave_pct(4), 40.0f),
          "Magnus Empower bonus/cleave tables 16..40%");

    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[0].base_dmg = 176.0f;
    ok = d2_hero_magnataur_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Magnus W Empower self cast succeeds");
    D2Modifier *ems = find_mod(&ext, 0, D2_MOD_MAGNUS_EMPOWER_SELF);
    CHECK(ems != nullptr && nearf(ems->duration, 39.0f) &&
          nearf(ems->delta_dmg, 91.52f, 0.01f),
          "Magnus Empower self rank4 = 176 * 40% * 1.3 = 91.52");
    agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.dmg, 91.52f, 0.01f),
          "Magnus Empower self aggregate = +91.52 (176 -> 267.52 live 267)");

    init_duel(&env, &ext, 200.0f, 25);
    ok = d2_hero_magnataur_cast(&env, &ext, nullptr, 0, 2, 200.0f, 0.0f, 5);
    CHECK(ok == 1, "Magnus E Skewer cast succeeds");
    CHECK(nearf(env.heroes[0].x, 180.0f, 0.01f),
          "Magnus Skewer dash quantizes to 6 ticks = 180u (live oracle)");
    CHECK(nearf(env.heroes[5].x, 380.0f, 0.01f),
          "Magnus Skewer carries target +180u to x=380 (live oracle)");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 282.75f, 0.01f),
          "Magnus Skewer rank4 = (320 + 15%*380) * 0.75 = 282.75 (live oracle)");
    D2Modifier *sks = find_mod(&ext, 5, D2_MOD_MAGNUS_SKEWER_SLOW);
    CHECK(sks != nullptr && nearf(sks->duration, 3.25f) &&
          nearf(sks->delta_ms_pct, -0.50f),
          "Magnus Skewer slow -50% for 3.25s");
    D2Modifier *skm = find_mod(&ext, 0, D2_MOD_MAGNUS_SKEWER_MOVE);
    CHECK(skm != nullptr && nearf(skm->duration, 0.2f) &&
          (skm->state_mask & D2_STATE_STUNNED) != 0u &&
          (skm->state_mask & D2_STATE_DISARMED) != 0u,
          "Magnus Skewer self stun+disarm during 0.2s travel");
    CHECK(nearf(d2_hero_magnus_skewer_range(1), 800.0f) &&
          nearf(d2_hero_magnus_skewer_damage(4), 320.0f) &&
          nearf(d2_hero_magnus_skewer_distance_pct(4), 15.0f) &&
          nearf(d2_hero_magnus_skewer_slow_pct(1), 20.0f),
          "Magnus Skewer helper tables");

    init_duel(&env, &ext, 360.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_magnataur_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Magnus R Reverse Polarity cast succeeds");
    CHECK(nearf(env.heroes[5].x, 150.0f, 0.01f),
          "Magnus Reverse Polarity pulls target to 150u in front (live oracle)");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 225.0f, 0.01f),
          "Magnus Reverse Polarity rank3 = 300 * 0.75 = 225 (live oracle)");
    D2Modifier *rp = find_mod(&ext, 5, D2_MOD_MAGNUS_RP_STUN);
    CHECK(rp != nullptr && nearf(rp->duration, 3.5f) &&
          (rp->state_mask & D2_STATE_STUNNED) != 0u &&
          (rp->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
          "Magnus Reverse Polarity 3.5s BKB-piercing stun");
    CHECK(nearf(env.heroes[5].stun_timer, 3.5f),
          "Magnus Reverse Polarity stun_timer 3.5s");
    CHECK(nearf(d2_hero_magnus_reverse_polarity_damage(1), 100.0f) &&
          nearf(d2_hero_magnus_reverse_polarity_damage(3), 300.0f) &&
          nearf(d2_hero_magnus_reverse_polarity_stun(2), 3.0f),
          "Magnus Reverse Polarity damage/stun tables");

    init_duel(&env, &ext, 360.0f, 25);
    ext.ability_lvl[0][3] = 3;
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_magnataur_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, 5);
    CHECK(find_mod(&ext, 5, D2_MOD_MAGNUS_RP_STUN) != nullptr &&
          nearf(env.heroes[5].stun_timer, 3.5f),
          "Magnus Reverse Polarity stuns through BKB");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 225.0f, 0.01f),
          "Magnus Reverse Polarity magic damage pierces BKB");
}

/* ===================== Necrophos (36) ===================== */
static void test_necrolyte() {
    D2EnvState env;
    D2HeroExtState ext;

    init_duel(&env, &ext, 200.0f, 25);
    add_ally(&env, 1, 100.0f, 0.0f, 500.0f, 1000.0f, 100.0f);
    add_enemy(&env, 6, 600.0f, 0.0f);
    env.heroes[0].hp = 1000.0f;
    int ok = d2_hero_necrolyte_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Necrophos Q Death Pulse cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 210.0f, 0.01f),
          "Necrophos Death Pulse rank4 = 210 df (live oracle)");
    CHECK(nearf(env.heroes[0].hp, 1130.0f, 0.01f),
          "Necrophos Death Pulse heals self 130");
    CHECK(nearf(env.heroes[1].hp, 630.0f, 0.01f),
          "Necrophos Death Pulse heals ally 130");
    CHECK(nearf(env.heroes[6].hp, 5620.0f),
          "Necrophos Death Pulse misses enemy outside 500u");
    CHECK(nearf(d2_hero_necrolyte_death_pulse_damage(1), 100.0f) &&
          nearf(d2_hero_necrolyte_death_pulse_damage(4), 280.0f) &&
          nearf(d2_hero_necrolyte_death_pulse_heal(4), 130.0f),
          "Necrophos Death Pulse damage/heal tables 100..280 / 70..130");

    init_duel(&env, &ext, 200.0f, 25);
    env.heroes[0].hp = 1000.0f;
    ok = d2_hero_necrolyte_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Necrophos W Ghost Shroud cast succeeds");
    D2Modifier *gs = find_mod(&ext, 0, D2_MOD_NECRO_GHOST_SHROUD);
    CHECK(gs != nullptr && nearf(gs->duration, 4.5f) &&
          (gs->state_mask & D2_STATE_DISARMED) != 0u &&
          nearf(gs->delta_mr, -0.20f),
          "Necrophos Ghost Shroud 4.5s ethereal disarm + 20% magic vuln");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK((agg.state_mask & D2_STATE_DISARMED) != 0u,
          "Necrophos Ghost Shroud aggregate DISARMED");
    float magic_taken = d2_hc_deal_hero_damage(&env, &ext, 5, 0, 100.0f,
                                                D2_DMG_MAGICAL, 0);
    CHECK(nearf(magic_taken, 90.0f, 0.01f),
          "Necrophos Ghost Shroud makes 100 magic deal 90 (+20%)");
    env.heroes[0].hp = 1000.0f;
    float healed = d2_hero_necrolyte_ghost_shroud_heal(&env, &ext, 0, 100.0f, 4);
    CHECK(nearf(healed, 175.0f, 0.01f) && nearf(env.heroes[0].hp, 1175.0f, 0.01f),
          "Necrophos Ghost Shroud heal amp rank4 = +75% -> 175");
    D2Modifier *gsl = find_mod(&ext, 5, D2_MOD_NECRO_GHOST_SLOW);
    CHECK(gsl != nullptr && nearf(gsl->delta_ms_pct, -0.25f) &&
          nearf(env.heroes[5].slow_pct, 0.25f),
          "Necrophos Ghost Shroud AoE slow -25%");
    CHECK(nearf(d2_hero_necrolyte_ghost_shroud_duration(1), 3.0f) &&
          nearf(d2_hero_necrolyte_ghost_shroud_heal_amp(1), 0.45f) &&
          nearf(d2_hero_necrolyte_ghost_shroud_slow_pct(1), 16.0f),
          "Necrophos Ghost Shroud helper tables");

    init_duel(&env, &ext, 150.0f, 25);
    add_enemy(&env, 6, 900.0f, 0.0f);
    ok = d2_hero_necrolyte_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Necrophos E Heartstopper Aura cast succeeds");
    CHECK(find_mod(&ext, 0, D2_MOD_NECRO_HEARTSTOPPER) != nullptr,
          "Necrophos Heartstopper Aura passive marker applied");
    float aura_dealt = d2_hero_necrolyte_heartstopper_aura_tick(&env, &ext, 0);
    CHECK(nearf(aura_dealt, 19.389f, 0.01f),
          "Necrophos Heartstopper rank4 tick = 5620*2.3%*0.2*0.75 = 19.39 (live oracle)");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 19.389f, 0.01f),
          "Necrophos Heartstopper aura damages target at 150u");
    CHECK(nearf(env.heroes[6].hp, 5620.0f),
          "Necrophos Heartstopper aura misses enemy at 900u");
    D2Modifier *he = find_mod(&ext, 5, D2_MOD_NECRO_HEART_EFFECT);
    CHECK(he != nullptr && nearf(he->duration, 0.5f),
          "Necrophos Heartstopper lingering marker 0.5s");
    CHECK(nearf(d2_hero_necrolyte_heartstopper_pct(1), 0.8f) &&
          nearf(d2_hero_necrolyte_heartstopper_pct(4), 2.3f) &&
          nearf(d2_hero_necrolyte_heartstopper_tick_damage(4, 5620.0f),
                25.852f, 0.01f),
          "Necrophos Heartstopper helper tables");

    init_duel(&env, &ext, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    env.heroes[5].hp = 2620.0f; /* 3000 missing HP */
    ok = d2_hero_necrolyte_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Necrophos R Reaper's Scythe cast succeeds");
    CHECK(nearf(env.heroes[5].hp, 2620.0f),
          "Necrophos Reaper's Scythe deals no immediate damage");
    D2Modifier *rs = find_mod(&ext, 5, D2_MOD_NECRO_REAPERS_STUN);
    CHECK(rs != nullptr && nearf(rs->duration, 1.55f) &&
          (rs->state_mask & D2_STATE_STUNNED) != 0u &&
          (rs->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
          "Necrophos Reaper's Scythe BKB-piercing stun 1.55s");
    CHECK(nearf(env.heroes[5].stun_timer, 1.55f),
          "Necrophos Reaper's Scythe stun_timer 1.55s");
    D2Thinker *rt = find_thinker(&ext, D2_FX_NECRO_REAPERS_SCYTHE);
    CHECK(rt != nullptr, "Necrophos Reaper's Scythe delayed D2Thinker spawned");
    if (rt) {
        CHECK(rt->dmg_type == D2_DMG_MAGICAL && rt->pierces_bkb == 1,
              "Necrophos Reaper's Scythe delayed magic BKB-piercing");
        CHECK(nearf(rt->delay, 1.5f), "Necrophos Reaper's Scythe delay 1.5s");
        CHECK(nearf(rt->dmg, 2700.0f, 0.01f),
              "Necrophos Reaper's Scythe rank3 = 90%*3000 missing = 2700 raw");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, rt->dmg,
                                              rt->dmg_type, rt->pierces_bkb);
        CHECK(nearf(dealt, 2025.0f, 0.01f),
              "Necrophos Reaper's Scythe execute = 2025 df (2700*0.75)");
    }
    CHECK(nearf(d2_hero_necrolyte_reapers_scythe_damage(1, 1000.0f), 700.0f) &&
          nearf(d2_hero_necrolyte_reapers_scythe_damage(3, 1000.0f), 900.0f),
          "Necrophos Reaper's Scythe missing-HP tables 70/80/90%");

    init_duel(&env, &ext, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    env.heroes[5].hp = 2620.0f;
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_necrolyte_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(find_mod(&ext, 5, D2_MOD_NECRO_REAPERS_STUN) != nullptr &&
          nearf(env.heroes[5].stun_timer, 1.55f),
          "Necrophos Reaper's Scythe stuns through BKB");
    D2Thinker *rtb = find_thinker(&ext, D2_FX_NECRO_REAPERS_SCYTHE);
    CHECK(rtb != nullptr &&
          nearf(d2_hc_deal_hero_damage(&env, &ext, 0, 5, rtb->dmg,
                                       rtb->dmg_type, rtb->pierces_bkb),
                2025.0f, 0.01f),
          "Necrophos Reaper's Scythe damage not reduced by BKB immunity");
}

/* ===================== Mirana (9) ===================== */
static void test_mirana() {
    D2EnvState env;
    D2HeroExtState ext;

    init_duel(&env, &ext, 200.0f, 25);
    int ok = d2_hero_mirana_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Mirana Q Starstorm cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 405.0f, 0.01f),
          "Mirana Starstorm rank4 single = 225 + 180 = 405 (live oracle)");
    CHECK(nearf(d2_hero_mirana_starfall_damage(1), 75.0f) &&
          nearf(d2_hero_mirana_starfall_damage(4), 300.0f) &&
          nearf(d2_hero_mirana_starfall_secondary_pct(), 0.80f),
          "Mirana Starstorm damage tables 75..300 / 80% second");

    init_duel(&env, &ext, 200.0f, 25);
    add_enemy(&env, 6, 100.0f, 0.0f);
    d2_hero_mirana_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(nearf(5620.0f - env.heroes[5].hp, 225.0f, 0.01f),
          "Mirana Starstorm main hit on target = 225");
    CHECK(nearf(5620.0f - env.heroes[6].hp, 405.0f, 0.01f),
          "Mirana Starstorm second star hits nearest enemy for +180");

    init_duel(&env, &ext, 500.0f, 25);
    ok = d2_hero_mirana_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Mirana W Sacred Arrow cast succeeds");
    D2LinearWave *ar = find_wave(&ext, D2_FX_MIRANA_ARROW);
    CHECK(ar != nullptr, "Mirana Sacred Arrow spawns D2LinearWave");
    if (ar) {
        CHECK(ar->dmg_type == D2_DMG_MAGICAL, "Mirana Sacred Arrow magical");
        CHECK(nearf(ar->dmg, 420.0f, 0.01f),
              "Mirana Sacred Arrow 500u rank4 = 360 + 180*(500/1500) = 420 raw");
        CHECK(nearf(ar->max_dist, 3000.0f) && nearf(ar->vx, 900.0f, 0.01f),
              "Mirana Sacred Arrow 3000u at 900u/s");
        CHECK(nearf(ar->start_radius, 115.0f) && nearf(ar->end_radius, 115.0f),
              "Mirana Sacred Arrow width 115");
        CHECK(ar->apply_mod_id == D2_MOD_MIRANA_ARROW_STUN &&
              nearf(ar->apply_mod_dur, 0.01f + 4.99f * (500.0f / 1500.0f), 0.001f) &&
              (ar->apply_state_mask & D2_STATE_STUNNED) != 0u,
              "Mirana Sacred Arrow stun = 1.673s at 500u");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, ar->dmg,
                                              ar->dmg_type, ar->pierces_bkb);
        CHECK(nearf(dealt, 315.0f, 0.01f),
              "Mirana Sacred Arrow 500u = 315 df (live 315.5 per arrow oracle)");
    }
    CHECK(nearf(d2_hero_mirana_arrow_damage(4, 1500.0f), 540.0f) &&
          nearf(d2_hero_mirana_arrow_damage(4, 2000.0f), 540.0f) &&
          nearf(d2_hero_mirana_arrow_stun(4, 1500.0f), 5.0f) &&
          nearf(d2_hero_mirana_arrow_stun(4, 0.0f), 0.01f),
          "Mirana Sacred Arrow distance scaling tables");

    init_duel(&env, &ext, 200.0f, 25);
    ok = d2_hero_mirana_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Mirana E Leap cast succeeds");
    CHECK(nearf(env.heroes[0].x, 650.0f, 0.01f) &&
          nearf(env.heroes[0].y, 0.0f, 0.01f),
          "Mirana Leap dashes 650u (live oracle)");
    D2Modifier *lm = find_mod(&ext, 0, D2_MOD_MIRANA_LEAP);
    CHECK(lm != nullptr && nearf(lm->duration, 5.0f) &&
          nearf(lm->delta_ms_pct, 0.24f) && nearf(lm->delta_as, 100.0f),
          "Mirana Leap rank4 buff +24% MS / +100 AS for 5s (live oracle)");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.ms_pct, 0.24f) && nearf(agg.as, 100.0f),
          "Mirana Leap aggregate +24% MS / +100 AS");
    CHECK(nearf(d2_hero_mirana_leap_bonus_pct(1), 6.0f) &&
          nearf(d2_hero_mirana_leap_bonus_as(1), 25.0f) &&
          nearf(d2_hero_mirana_leap_bonus_as(4), 100.0f),
          "Mirana Leap buff tables 6..24% / 25..100 AS");

    init_duel(&env, &ext, 200.0f, 25);
    add_ally(&env, 1, 1000.0f, 0.0f, 2000.0f, 2000.0f, 100.0f);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_mirana_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Mirana R Moonlight Shadow cast succeeds");
    D2Modifier *ms0 = find_mod(&ext, 0, D2_MOD_MIRANA_MOONLIGHT);
    CHECK(ms0 != nullptr && nearf(ms0->duration, 18.0f) &&
          (ms0->state_mask & D2_STATE_INVIS) != 0u &&
          nearf(ms0->delta_ms_pct, 0.15f),
          "Mirana Moonlight Shadow rank3 self invis +15% MS 18s");
    D2Modifier *ms1 = find_mod(&ext, 1, D2_MOD_MIRANA_MOONLIGHT);
    CHECK(ms1 != nullptr && (ms1->state_mask & D2_STATE_INVIS) != 0u &&
          nearf(ms1->delta_ms_pct, 0.15f),
          "Mirana Moonlight Shadow global ally invis +15% MS");
    CHECK(find_mod(&ext, 5, D2_MOD_MIRANA_MOONLIGHT) == nullptr,
          "Mirana Moonlight Shadow does not affect enemies");
    agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK((agg.state_mask & D2_STATE_INVIS) != 0u &&
          nearf(agg.ms_pct, 0.15f),
          "Mirana Moonlight Shadow aggregate INVIS +15% MS");
    CHECK(nearf(d2_hero_mirana_moonlight_ms_pct(1), 9.0f) &&
          nearf(d2_hero_mirana_moonlight_outgoing_pct(3), 15.0f) &&
          nearf(d2_hero_mirana_moonlight_fade_delay(1), 2.5f) &&
          nearf(d2_hero_mirana_moonlight_fade_delay(3), 1.5f),
          "Mirana Moonlight Shadow helper tables");
}

int main() {
    test_rubick();
    test_kez();
    test_enigma();
    test_magnus();
    test_necrolyte();
    test_mirana();
    std::printf("[test_wave2d_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
