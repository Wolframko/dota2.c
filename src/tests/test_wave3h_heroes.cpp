#include "heroes/hero_phoenix.cuh"
#include "heroes/hero_oracle.cuh"
#include "heroes/hero_winter_wyvern.cuh"
#include "heroes/hero_arc_warden.cuh"
#include "heroes/hero_monkey_king.cuh"
#include "heroes/hero_dark_willow.cuh"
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
                      float dummy_x, int dummy_mr_pct) {
    std::memset(env, 0, sizeof(*env));
    std::memset(ext, 0, sizeof(*ext));
    env->rng_state = 0x1234567u;
    D2Hero *c = &env->heroes[0];
    c->alive = 1; c->team = 0; c->hero_id = hero_id;
    c->x = 0.0f; c->y = 0.0f; c->z = 0.0f; c->yaw = 0.0f;
    c->level = 30; c->max_hp = 2420.0f; c->hp = 2420.0f;
    c->max_mp = 1500.0f; c->mp = 1500.0f;
    c->move_speed = 300.0f; c->attack_range = 150.0f;
    c->magic_resist = 0.25f; c->armor = 0.0f;
    c->base_dmg = 150.0f; c->bat = 1.7f;

    D2Hero *t = &env->heroes[5];
    t->alive = 1; t->team = 1; t->x = dummy_x; t->y = 0.0f; t->z = 0.0f;
    t->level = 1; t->max_hp = 5620.0f; t->hp = 5620.0f;
    t->max_mp = 5000.0f; t->mp = 5000.0f;
    t->move_speed = 270.0f; t->magic_resist = (float)dummy_mr_pct / 100.0f;
    t->armor = 0.0f; t->base_dmg = 0.0f;
}

static void add_enemy(D2EnvState *env, int slot, float x, float y,
                      float max_hp = 5620.0f) {
    D2Hero *e = &env->heroes[slot];
    e->alive = 1; e->team = 1; e->x = x; e->y = y;
    e->level = 1; e->max_hp = max_hp; e->hp = max_hp;
    e->max_mp = 5000.0f; e->mp = 5000.0f;
    e->move_speed = 270.0f; e->magic_resist = 0.25f;
    e->armor = 0.0f; e->base_dmg = 0.0f;
}

static void add_ally(D2EnvState *env, int slot, float x, float y,
                     float max_hp = 2420.0f, float hp = 2420.0f) {
    D2Hero *a = &env->heroes[slot];
    a->alive = 1; a->team = 0; a->x = x; a->y = y;
    a->level = 30; a->max_hp = max_hp; a->hp = hp;
    a->max_mp = 1500.0f; a->mp = 1500.0f;
    a->move_speed = 300.0f; a->magic_resist = 0.25f;
    a->armor = 0.0f; a->base_dmg = 100.0f;
}

static D2Modifier *find_mod(D2HeroExtState *ext, int hero, uint16_t mod_id) {
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == mod_id) return m;
    }
    return nullptr;
}

static int count_mod(D2HeroExtState *ext, int hero, uint16_t mod_id) {
    int n = 0;
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == mod_id) ++n;
    }
    return n;
}

static D2Thinker *find_thinker_effect(D2HeroExtState *ext, uint16_t effect_id) {
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        D2Thinker *t = &ext->thinkers[i];
        if (t->active && t->effect_id == effect_id) return t;
    }
    return nullptr;
}

static D2LinearWave *find_wave_effect(D2HeroExtState *ext, uint16_t effect_id) {
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i) {
        D2LinearWave *w = &ext->waves[i];
        if (w->active && w->effect_id == effect_id) return w;
    }
    return nullptr;
}

/* ===================== Phoenix (110) ===================== */
static void test_phoenix() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Icarus Dive rank4: 15% current HP cost, dash 1400, 4s 80/s burn + 25% slow. */
    init_duel(&env, &ext, 110, 500.0f, 25);
    int ok = d2_hero_phoenix_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Phoenix Q Icarus Dive cast succeeds");
    CHECK(nearf(env.heroes[0].hp, 2057.0f, 0.01f),
          "Phoenix Icarus Dive costs 15% current HP (363)");
    CHECK(nearf(env.heroes[0].x, 500.0f, 0.01f),
          "Phoenix Icarus Dive dashes to target point");
    D2Modifier *burn = find_mod(&ext, 5, D2_MOD_PHOENIX_ICARUS_BURN);
    CHECK(burn != nullptr && nearf(burn->duration, 4.0f) &&
          nearf(burn->tick_interval, 0.2f) &&
          nearf(burn->dot_dmg, 16.0f) &&
          burn->dot_dmg_type == D2_DMG_MAGICAL &&
          nearf(burn->delta_ms_pct, -0.25f),
          "Phoenix Icarus Dive burn 80/s magic (16 per 0.2s) + -25% slow");
    float total = 0.0f;
    for (int k = 0; k < 20; ++k) {
        float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
        d2_mod_tick_bank(&ext.mods[5], 0.2f, &pd, &md, &pur, &heal);
        total += md;
    }
    CHECK(nearf(total, 320.0f, 0.02f),
          "Phoenix Icarus Dive burn totals 4 x 80 = 320 magic");
    init_duel(&env, &ext, 110, 3000.0f, 25);
    CHECK(d2_hero_phoenix_cast(&env, &ext, nullptr, 0, 0, 3000.0f, 0.0f, 5) == 1 &&
          nearf(env.heroes[0].x, 1400.0f, 0.01f),
          "Phoenix Icarus Dive rank4 clamps dash at 1400");
    CHECK(nearf(d2_hero_phoenix_icarus_dive_damage(1), 20.0f) &&
          nearf(d2_hero_phoenix_icarus_dive_damage(4), 80.0f) &&
          nearf(d2_hero_phoenix_icarus_dive_dash_length(4), 1400.0f) &&
          nearf(d2_hero_phoenix_icarus_dive_hp_cost_pct(), 15.0f),
          "Phoenix Icarus Dive rank helpers");

    /* W Fire Spirits rank4: 200u 80/s magic DoT + -140 AS. */
    init_duel(&env, &ext, 110, 500.0f, 25);
    ok = d2_hero_phoenix_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Phoenix W Fire Spirits cast succeeds");
    D2Thinker *fs = find_thinker_effect(&ext, D2_FX_PHOENIX_FIRE_SPIRITS);
    CHECK(fs != nullptr && nearf(fs->x, 500.0f) && nearf(fs->y, 0.0f) &&
          nearf(fs->radius, 200.0f) && nearf(fs->duration, 4.0f) &&
          nearf(fs->interval, 0.2f) && nearf(fs->dmg, 16.0f) &&
          fs->dmg_type == D2_DMG_MAGICAL,
          "Phoenix Fire Spirits thinker 200u, 4s, 16 magic per 0.2s");
    D2Modifier *sp = find_mod(&ext, 5, D2_MOD_PHOENIX_FIRE_SPIRIT);
    CHECK(sp != nullptr && nearf(sp->duration, 4.0f) &&
          nearf(sp->delta_as, -140.0f) &&
          nearf(sp->dot_dmg, 16.0f) &&
          nearf(sp->tick_interval, 0.2f),
          "Phoenix Fire Spirits rank4 -140 AS + 80/s magic DoT");
    CHECK(nearf(d2_hero_phoenix_fire_spirits_attack_slow(1), 65.0f) &&
          nearf(d2_hero_phoenix_fire_spirits_attack_slow(4), 140.0f) &&
          nearf(d2_hero_phoenix_fire_spirits_damage(4), 80.0f) &&
          nearf(d2_hero_phoenix_fire_spirits_radius(), 200.0f) &&
          d2_hero_phoenix_fire_spirits_count() == 5,
          "Phoenix Fire Spirits rank helpers");

    /* E Sun Ray rank4: pure max-HP% thinker + ally HoT. */
    init_duel(&env, &ext, 110, 500.0f, 25);
    env.heroes[0].hp = 1000.0f;
    ok = d2_hero_phoenix_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Phoenix E Sun Ray cast succeeds");
    float exp_tick = (35.0f + 5620.0f * 0.06f) * 0.2f;
    D2Thinker *sr = find_thinker_effect(&ext, D2_FX_PHOENIX_SUN_RAY);
    CHECK(sr != nullptr && nearf(sr->x, 500.0f) && nearf(sr->y, 0.0f) &&
          nearf(sr->radius, 130.0f) && nearf(sr->duration, 6.0f) &&
          nearf(sr->interval, 0.2f) && nearf(sr->dmg, exp_tick, 0.02f) &&
          sr->dmg_type == D2_DMG_PURE && sr->pierces_bkb != 0u,
          "Phoenix Sun Ray pure max-HP% thinker 74.44 per 0.2s");
    CHECK(find_mod(&ext, 0, D2_MOD_PHOENIX_SUN_RAY) != nullptr &&
          nearf(find_mod(&ext, 0, D2_MOD_PHOENIX_SUN_RAY)->duration, 6.0f),
          "Phoenix Sun Ray self channel modifier 6s");
    D2Modifier *hot = find_mod(&ext, 0, D2_MOD_PHOENIX_SUN_RAY_HEAL);
    CHECK(hot != nullptr && hot->dot_dmg < -10.0f &&
          nearf(hot->duration, 6.0f) && nearf(hot->tick_interval, 0.2f),
          "Phoenix Sun Ray applies ally HoT modifier");
    float heal_tot = 0.0f;
    for (int k = 0; k < 5; ++k) {
        float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
        d2_mod_tick_bank(&ext.mods[0], 0.2f, &pd, &md, &pur, &heal);
        heal_tot += heal;
    }
    float exp_heal = (16.0f + 2420.0f * 0.016f);
    CHECK(nearf(heal_tot, exp_heal, 0.05f),
          "Phoenix Sun Ray HoT heals 54.72 in the first second");
    CHECK(nearf(d2_hero_phoenix_sun_ray_base_damage(4), 35.0f) &&
          nearf(d2_hero_phoenix_sun_ray_hp_damage_pct(4), 6.0f) &&
          nearf(d2_hero_phoenix_sun_ray_base_heal(1), 7.0f) &&
          nearf(d2_hero_phoenix_sun_ray_radius(), 130.0f),
          "Phoenix Sun Ray rank helpers");

    /* R Supernova rank3: 6s 1200u magic thinker + BKB-piercing stun + refresh. */
    init_duel(&env, &ext, 110, 400.0f, 25);
    env.heroes[0].hp = 100.0f;
    env.heroes[0].mp = 100.0f;
    ok = d2_hero_phoenix_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Phoenix R Supernova cast succeeds");
    D2Modifier *sn = find_mod(&ext, 0, D2_MOD_PHOENIX_SUPERNOVA);
    CHECK(sn != nullptr && nearf(sn->duration, 6.0f) &&
          (sn->state_mask & D2_STATE_INVULN) != 0u &&
          (sn->state_mask & D2_STATE_ROOTED) != 0u,
          "Phoenix Supernova self INVULN|ROOTED 6s");
    D2Thinker *snt = find_thinker_effect(&ext, D2_FX_PHOENIX_SUPERNOVA);
    CHECK(snt != nullptr && nearf(snt->radius, 1200.0f) &&
          nearf(snt->duration, 6.0f) && nearf(snt->interval, 0.2f) &&
          nearf(snt->dmg, 22.0f) && snt->dmg_type == D2_DMG_MAGICAL &&
          snt->apply_mod_id == D2_MOD_PHOENIX_SUPERNOVA_STUN &&
          nearf(snt->apply_mod_dur, 2.4f) &&
          (snt->apply_state_mask & D2_STATE_STUNNED) != 0u &&
          (snt->apply_mod_flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
          "Phoenix Supernova 1200u thinker, 110/s magic, 2.4s BKB-pierce stun");
    CHECK(nearf(d2_hc_deal_hero_damage(&env, &ext, 5, 0, 100.0f,
                                       D2_DMG_MAGICAL, 1), 0.0f),
          "Phoenix Supernova invulnerability blocks damage");
    CHECK(d2_hero_phoenix_supernova_end(&env, &ext, 0) == 1 &&
          nearf(env.heroes[0].hp, 2420.0f) &&
          nearf(env.heroes[0].mp, 1500.0f) &&
          find_mod(&ext, 0, D2_MOD_PHOENIX_SUPERNOVA) == nullptr,
          "Phoenix Supernova end refreshes full HP/MP");
    CHECK(nearf(d2_hero_phoenix_supernova_dps(3), 110.0f) &&
          nearf(d2_hero_phoenix_supernova_stun(1), 1.8f) &&
          nearf(d2_hero_phoenix_supernova_stun(3), 2.4f) &&
          nearf(d2_hero_phoenix_supernova_radius(), 1200.0f),
          "Phoenix Supernova rank helpers");
}

/* ===================== Oracle (111) ===================== */
static void test_oracle() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Fortune's End rank4: 350u 280 magic + basic dispel + 2.75s root. */
    init_duel(&env, &ext, 111, 500.0f, 25);
    D2Modifier buff{};
    buff.mod_id = 9911u;
    buff.caster_slot = 0;
    buff.flags = D2_MOD_FLAG_DISPELLABLE;
    buff.duration = 5.0f;
    d2_hc_apply_mod(&env, &ext, 5, &buff);
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_oracle_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Oracle Q Fortune's End cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 210.0f, 0.01f),
          "Oracle Fortune's End rank4 280 magic -> 210 df");
    D2Modifier *root = find_mod(&ext, 5, D2_MOD_ORACLE_FORTUNES_END_ROOT);
    CHECK(root != nullptr && nearf(root->duration, 2.75f) &&
          (root->state_mask & D2_STATE_ROOTED) != 0u &&
          (root->flags & D2_MOD_FLAG_DEBUFF) != 0u,
          "Oracle Fortune's End applies 2.75s D2_STATE_ROOTED");
    CHECK(count_mod(&ext, 5, 9911u) == 0,
          "Oracle Fortune's End basic dispel removes enemy buff");
    CHECK(nearf(d2_hero_oracle_fortunes_end_damage(1), 100.0f) &&
          nearf(d2_hero_oracle_fortunes_end_damage(4), 280.0f) &&
          nearf(d2_hero_oracle_fortunes_end_radius(), 350.0f) &&
          nearf(d2_hero_oracle_fortunes_end_root_duration(), 2.75f),
          "Oracle Fortune's End rank helpers");

    /* W Fate's Edict rank4: 5s disarm + 100% magic resistance. */
    init_duel(&env, &ext, 111, 500.0f, 25);
    ok = d2_hero_oracle_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Oracle W Fate's Edict cast succeeds");
    D2Modifier *ed = find_mod(&ext, 5, D2_MOD_ORACLE_FATES_EDICT);
    CHECK(ed != nullptr && nearf(ed->duration, 5.0f) &&
          (ed->state_mask & D2_STATE_DISARMED) != 0u &&
          nearf(ed->delta_mr, 1.0f),
          "Oracle Fate's Edict rank4 5s disarm + 100% MR");
    CHECK(nearf(d2_mod_aggregate(&ext.mods[5]).mr, 1.0f) &&
          nearf(d2_hc_deal_hero_damage(&env, &ext, 0, 5, 100.0f,
                                       D2_DMG_MAGICAL, 1), 1.0f, 0.01f),
          "Oracle Fate's Edict 100% MR caps magical damage to 1%");
    CHECK(nearf(d2_hero_oracle_fates_edict_duration(1), 3.5f) &&
          nearf(d2_hero_oracle_fates_edict_duration(4), 5.0f) &&
          nearf(d2_hero_oracle_fates_edict_magic_resist(), 1.0f),
          "Oracle Fate's Edict rank helpers");

    /* E Purifying Flames rank4: 360 magic instant + 45 HP/s for 10s HoT. */
    init_duel(&env, &ext, 111, 500.0f, 25);
    hp0 = env.heroes[5].hp;
    ok = d2_hero_oracle_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Oracle E Purifying Flames cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 270.0f, 0.01f),
          "Oracle Purifying Flames rank4 360 magic -> 270 df");
    D2Modifier *pf = find_mod(&ext, 5, D2_MOD_ORACLE_PURIFYING_FLAMES);
    CHECK(pf != nullptr && nearf(pf->duration, 10.0f) &&
          nearf(pf->tick_interval, 1.0f) &&
          nearf(pf->dot_dmg, -45.0f) &&
          pf->dot_dmg_type == D2_DMG_PURE,
          "Oracle Purifying Flames 10s 45 HP/s HoT modifier");
    float heal_sum = 0.0f;
    for (int k = 0; k < 10; ++k) {
        float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
        d2_mod_tick_bank(&ext.mods[5], 1.0f, &pd, &md, &pur, &heal);
        heal_sum += heal;
    }
    CHECK(nearf(heal_sum, 450.0f, 0.02f),
          "Oracle Purifying Flames HoT ticks 10 x 45 = 450");
    CHECK(nearf(d2_hero_oracle_purifying_flames_damage(4), 360.0f) &&
          nearf(d2_hero_oracle_purifying_flames_heal_per_second(1), 15.0f) &&
          nearf(d2_hero_oracle_purifying_flames_heal_per_second(4), 45.0f) &&
          nearf(d2_hero_oracle_purifying_flames_duration(), 10.0f),
          "Oracle Purifying Flames rank helpers");

    /* R False Promise rank3: strong dispel + 10s invuln + 2x heal + delayed dmg. */
    init_duel(&env, &ext, 111, 500.0f, 25);
    add_ally(&env, 1, 100.0f, 0.0f, 2420.0f, 1000.0f);
    D2Modifier debuff{};
    debuff.mod_id = 9912u;
    debuff.caster_slot = 0;
    debuff.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    debuff.duration = 3.0f;
    debuff.state_mask = D2_STATE_STUNNED;
    d2_hc_apply_mod(&env, &ext, 1, &debuff);
    CHECK(env.heroes[1].stun_timer > 0.0f, "Oracle test setup applied stun");
    ok = d2_hero_oracle_cast(&env, &ext, nullptr, 0, 3, 100.0f, 0.0f, 1);
    CHECK(ok == 1, "Oracle R False Promise cast succeeds");
    CHECK(find_mod(&ext, 1, 9912u) == nullptr &&
          nearf(env.heroes[1].stun_timer, 0.0f),
          "Oracle False Promise strong dispel clears debuff and stun");
    D2Modifier *fp = find_mod(&ext, 1, D2_MOD_ORACLE_FALSE_PROMISE);
    CHECK(fp != nullptr && nearf(fp->duration, 10.0f) &&
          (fp->state_mask & D2_STATE_INVULN) != 0u,
          "Oracle False Promise 10s INVULN buff");
    CHECK(nearf(d2_hc_deal_hero_damage(&env, &ext, 5, 1, 100.0f,
                                       D2_DMG_MAGICAL, 1), 0.0f),
          "Oracle False Promise blocks incoming damage while active");
    CHECK(d2_hero_oracle_false_promise_active(&ext, 1) == 1,
          "Oracle False Promise active helper");
    float healed = d2_hero_oracle_false_promise_heal(&env, &ext, 1, 100.0f);
    CHECK(nearf(healed, 200.0f, 0.01f) &&
          nearf(env.heroes[1].hp, 1200.0f, 0.01f),
          "Oracle False Promise doubles heals (100 -> 200)");
    float resolved = d2_hero_oracle_false_promise_resolve_damage(
        &env, &ext, 0, 1, 200.0f);
    CHECK(nearf(resolved, 200.0f, 0.01f) &&
          nearf(env.heroes[1].hp, 1000.0f, 0.01f) &&
          d2_hero_oracle_false_promise_active(&ext, 1) == 0,
          "Oracle False Promise resolves delayed damage on end");
    CHECK(nearf(d2_hero_oracle_false_promise_duration(1), 7.0f) &&
          nearf(d2_hero_oracle_false_promise_duration(3), 10.0f) &&
          nearf(d2_hero_oracle_false_promise_cast_range(3), 900.0f) &&
          nearf(d2_hero_oracle_false_promise_heal_amp_pct(), 100.0f),
          "Oracle False Promise rank helpers");
}

/* ===================== Winter Wyvern (112) ===================== */
static void test_winter_wyvern() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Arctic Burn rank4: +325 range 10s flying, current-HP% DoT + slow. */
    init_duel(&env, &ext, 112, 500.0f, 25);
    env.heroes[0].attack_range = 450.0f;
    int ok = d2_hero_winter_wyvern_cast(&env, &ext, nullptr, 0, 0,
                                        500.0f, 0.0f, 5);
    CHECK(ok == 1, "Winter Wyvern Q Arctic Burn cast succeeds");
    CHECK(nearf(env.heroes[0].attack_range, 775.0f, 0.01f),
          "Winter Wyvern Arctic Burn rank4 +325 attack range");
    D2Modifier *flight = find_mod(&ext, 0, D2_MOD_WW_ARCTIC_BURN_FLIGHT);
    CHECK(flight != nullptr && nearf(flight->duration, 10.0f) &&
          (flight->state_mask & D2_STATE_PHASED) != 0u,
          "Winter Wyvern Arctic Burn 10s flying/phased buff");
    D2Modifier *ab = find_mod(&ext, 5, D2_MOD_WW_ARCTIC_BURN_DEBUFF);
    CHECK(ab != nullptr && nearf(ab->duration, 3.0f) &&
          nearf(ab->tick_interval, 0.5f) &&
          nearf(ab->dot_dmg, 281.0f, 0.02f) &&
          ab->dot_dmg_type == D2_DMG_MAGICAL &&
          nearf(ab->delta_ms_pct, -0.30f),
          "Winter Wyvern Arctic Burn 10% current-HP/s magic + -30% slow");
    CHECK(nearf(d2_hero_winter_wyvern_arctic_burn_range_bonus(4), 325.0f) &&
          nearf(d2_hero_winter_wyvern_arctic_burn_damage_pct(1), 4.0f) &&
          nearf(d2_hero_winter_wyvern_arctic_burn_damage_pct(4), 10.0f) &&
          nearf(d2_hero_winter_wyvern_arctic_burn_slow_pct(4), 30.0f),
          "Winter Wyvern Arctic Burn rank helpers");

    /* W Splinter Blast rank4: 500u around primary 320 magic + 36% slow 4s. */
    init_duel(&env, &ext, 112, 500.0f, 25);
    add_enemy(&env, 6, 800.0f, 0.0f);
    add_enemy(&env, 7, 1500.0f, 0.0f);
    float h5 = env.heroes[5].hp, h6 = env.heroes[6].hp, h7 = env.heroes[7].hp;
    ok = d2_hero_winter_wyvern_cast(&env, &ext, nullptr, 0, 1,
                                    500.0f, 0.0f, 5);
    CHECK(ok == 1, "Winter Wyvern W Splinter Blast cast succeeds");
    CHECK(nearf(h5 - env.heroes[5].hp, 240.0f, 0.01f) &&
          nearf(h6 - env.heroes[6].hp, 240.0f, 0.01f) &&
          nearf(env.heroes[7].hp, h7),
          "Winter Wyvern Splinter Blast 500u AoE 320 magic -> 240 df");
    D2Modifier *sp5 = find_mod(&ext, 5, D2_MOD_WW_SPLINTER_BLAST_SLOW);
    D2Modifier *sp6 = find_mod(&ext, 6, D2_MOD_WW_SPLINTER_BLAST_SLOW);
    CHECK(sp5 != nullptr && sp6 != nullptr &&
          nearf(sp5->duration, 4.0f) && nearf(sp5->delta_ms_pct, -0.36f) &&
          count_mod(&ext, 7, D2_MOD_WW_SPLINTER_BLAST_SLOW) == 0,
          "Winter Wyvern Splinter Blast -36% slow 4s in 500u only");
    CHECK(nearf(d2_hero_winter_wyvern_splinter_blast_damage(4), 320.0f) &&
          nearf(d2_hero_winter_wyvern_splinter_blast_slow_pct(1), 27.0f) &&
          nearf(d2_hero_winter_wyvern_splinter_blast_radius(), 500.0f) &&
          nearf(d2_hero_winter_wyvern_splinter_blast_cast_range(), 1150.0f),
          "Winter Wyvern Splinter Blast rank helpers");

    /* E Cold Embrace rank4: ally stun + invuln + max-HP% HoT 4s. */
    init_duel(&env, &ext, 112, 500.0f, 25);
    add_ally(&env, 1, 100.0f, 0.0f, 2420.0f, 500.0f);
    ok = d2_hero_winter_wyvern_cast(&env, &ext, nullptr, 0, 2,
                                    100.0f, 0.0f, 1);
    CHECK(ok == 1, "Winter Wyvern E Cold Embrace cast succeeds");
    D2Modifier *ce = find_mod(&ext, 1, D2_MOD_WW_COLD_EMBRACE);
    CHECK(ce != nullptr && nearf(ce->duration, 4.0f) &&
          (ce->state_mask & D2_STATE_STUNNED) != 0u &&
          (ce->state_mask & D2_STATE_INVULN) != 0u &&
          nearf(ce->tick_interval, 0.25f) &&
          nearf(ce->dot_dmg, -41.225f, 0.02f),
          "Winter Wyvern Cold Embrace 4s STUNNED|INVULN + 41.225/tick HoT");
    CHECK(nearf(env.heroes[1].stun_timer, 4.0f) &&
          nearf(d2_hc_deal_hero_damage(&env, &ext, 5, 1, 100.0f,
                                       D2_DMG_PHYSICAL, 1), 0.0f),
          "Winter Wyvern Cold Embrace stuns and blocks physical damage");
    float cold_heal = 0.0f;
    for (int k = 0; k < 16; ++k) {
        float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
        d2_mod_tick_bank(&ext.mods[1], 0.25f, &pd, &md, &pur, &heal);
        cold_heal += heal;
    }
    CHECK(nearf(cold_heal, 659.6f, 0.05f),
          "Winter Wyvern Cold Embrace HoT totals 4 x (56 + 4.5% maxHP)");
    CHECK(nearf(d2_hero_winter_wyvern_cold_embrace_heal_additive(4), 56.0f) &&
          nearf(d2_hero_winter_wyvern_cold_embrace_heal_pct(4), 4.5f) &&
          nearf(d2_hero_winter_wyvern_cold_embrace_cast_range(4), 1000.0f) &&
          nearf(d2_hero_winter_wyvern_cold_embrace_duration(), 4.0f),
          "Winter Wyvern Cold Embrace rank helpers");

    /* R Winter's Curse rank3: BKB-pierce 2s stun + nearby +80 AS taunt. */
    init_duel(&env, &ext, 112, 500.0f, 25);
    add_enemy(&env, 6, 700.0f, 0.0f);
    add_enemy(&env, 7, 1500.0f, 0.0f);
    ok = d2_hero_winter_wyvern_cast(&env, &ext, nullptr, 0, 3,
                                    500.0f, 0.0f, 5);
    CHECK(ok == 1, "Winter Wyvern R Winter's Curse cast succeeds");
    D2Modifier *wc = find_mod(&ext, 5, D2_MOD_WW_WINTERS_CURSE);
    CHECK(wc != nullptr && nearf(wc->duration, 2.0f) &&
          (wc->state_mask & D2_STATE_STUNNED) != 0u &&
          (wc->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
          nearf(env.heroes[5].stun_timer, 2.0f),
          "Winter Wyvern Winter's Curse 2s BKB-piercing stun");
    D2Modifier *taunt = find_mod(&ext, 6, D2_MOD_WW_WINTERS_CURSE_TAUNT);
    CHECK(taunt != nullptr && nearf(taunt->duration, 2.0f) &&
          nearf(taunt->delta_as, 80.0f) &&
          count_mod(&ext, 7, D2_MOD_WW_WINTERS_CURSE_TAUNT) == 0,
          "Winter Wyvern Winter's Curse +80 AS on nearby enemy only");
    CHECK(nearf(d2_hero_winter_wyvern_winters_curse_as_bonus(1), 50.0f) &&
          nearf(d2_hero_winter_wyvern_winters_curse_as_bonus(3), 80.0f) &&
          nearf(d2_hero_winter_wyvern_winters_curse_radius(), 525.0f) &&
          nearf(d2_hero_winter_wyvern_winters_curse_duration(), 2.0f),
          "Winter Wyvern Winter's Curse rank helpers");
}

/* ===================== Arc Warden (113) ===================== */
static void test_arc_warden() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Flux rank4: 60/s magic DoT + 35% slow, muted by nearby ally. */
    init_duel(&env, &ext, 113, 500.0f, 25);
    int ok = d2_hero_arc_warden_cast(&env, &ext, nullptr, 0, 0,
                                     500.0f, 0.0f, 5);
    CHECK(ok == 1, "Arc Warden Q Flux cast succeeds");
    D2Modifier *flux = find_mod(&ext, 5, D2_MOD_AW_FLUX);
    CHECK(flux != nullptr && nearf(flux->duration, 6.0f) &&
          nearf(flux->tick_interval, 0.5f) &&
          nearf(flux->dot_dmg, 30.0f) &&
          flux->dot_dmg_type == D2_DMG_MAGICAL &&
          nearf(flux->delta_ms_pct, -0.35f),
          "Arc Warden Flux 6s 60/s magic DoT + -35% slow");
    float flux_tot = 0.0f;
    for (int k = 0; k < 12; ++k) {
        float pd = 0.0f, md = 0.0f, pur = 0.0f, heal = 0.0f;
        d2_mod_tick_bank(&ext.mods[5], 0.5f, &pd, &md, &pur, &heal);
        flux_tot += md;
    }
    CHECK(nearf(flux_tot, 360.0f, 0.02f),
          "Arc Warden Flux ticks total 6 x 60 = 360 magic");
    init_duel(&env, &ext, 113, 500.0f, 25);
    add_enemy(&env, 6, 600.0f, 0.0f);
    CHECK(d2_hero_arc_warden_flux_muted(&env, 5) == 1,
          "Arc Warden Flux muted when enemy ally within 225u");
    ok = d2_hero_arc_warden_cast(&env, &ext, nullptr, 0, 0,
                                 500.0f, 0.0f, 5);
    CHECK(ok == 1 && count_mod(&ext, 5, D2_MOD_AW_FLUX) == 0,
          "Arc Warden Flux applies no debuff while muted");
    CHECK(nearf(d2_hero_arc_warden_flux_dps(4), 60.0f) &&
          nearf(d2_hero_arc_warden_flux_slow_pct(1), 20.0f) &&
          nearf(d2_hero_arc_warden_flux_range(4), 850.0f) &&
          nearf(d2_hero_arc_warden_flux_search_radius(), 225.0f),
          "Arc Warden Flux rank helpers");

    /* W Magnetic Field rank4: 300u zone 7s, 100% evasion + 120 AS. */
    init_duel(&env, &ext, 113, 500.0f, 25);
    add_ally(&env, 1, 100.0f, 0.0f);
    ok = d2_hero_arc_warden_cast(&env, &ext, nullptr, 0, 1,
                                 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Arc Warden W Magnetic Field cast succeeds");
    D2Thinker *mf = find_thinker_effect(&ext, D2_FX_AW_MAGNETIC_FIELD);
    CHECK(mf != nullptr && nearf(mf->x, 0.0f) && nearf(mf->y, 0.0f) &&
          nearf(mf->radius, 300.0f) && nearf(mf->duration, 7.0f) &&
          nearf(mf->interval, 1.0f) && nearf(mf->dmg, 0.0f),
          "Arc Warden Magnetic Field thinker 300u 7s");
    D2Modifier *mf0 = find_mod(&ext, 0, D2_MOD_AW_MAGNETIC_FIELD);
    D2Modifier *mf1 = find_mod(&ext, 1, D2_MOD_AW_MAGNETIC_FIELD);
    CHECK(mf0 != nullptr && mf1 != nullptr &&
          nearf(mf0->duration, 7.0f) && nearf(mf0->delta_evasion, 1.0f) &&
          nearf(mf0->delta_as, 120.0f) &&
          count_mod(&ext, 5, D2_MOD_AW_MAGNETIC_FIELD) == 0,
          "Arc Warden Magnetic Field grants allies 100% evasion + 120 AS");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.evasion, 1.0f) && nearf(agg.as, 120.0f),
          "Arc Warden Magnetic Field aggregate evasion/AS");
    CHECK(nearf(d2_hero_arc_warden_magnetic_field_as_bonus(4), 120.0f) &&
          nearf(d2_hero_arc_warden_magnetic_field_duration(1), 4.0f) &&
          nearf(d2_hero_arc_warden_magnetic_field_duration(4), 7.0f) &&
          nearf(d2_hero_arc_warden_magnetic_field_radius(), 300.0f),
          "Arc Warden Magnetic Field rank helpers");

    /* E Spark Wraith rank4: 1.5s delay point thinker 310 magic + 100% slow. */
    init_duel(&env, &ext, 113, 500.0f, 25);
    ok = d2_hero_arc_warden_cast(&env, &ext, nullptr, 0, 2,
                                 500.0f, 0.0f, -1);
    CHECK(ok == 1, "Arc Warden E Spark Wraith cast succeeds");
    D2Thinker *sw = find_thinker_effect(&ext, D2_FX_AW_SPARK_WRAITH);
    CHECK(sw != nullptr && nearf(sw->x, 500.0f) && nearf(sw->y, 0.0f) &&
          nearf(sw->radius, 375.0f) && nearf(sw->delay, 1.5f) &&
          nearf(sw->duration, 0.0f) && nearf(sw->dmg, 310.0f) &&
          sw->dmg_type == D2_DMG_MAGICAL &&
          sw->apply_mod_id == D2_MOD_AW_SPARK_WRAITH_SLOW &&
          nearf(sw->apply_mod_dur, 1.0f) &&
          nearf(sw->apply_ms_pct, -1.0f),
          "Arc Warden Spark Wraith 1.5s delay, 310 magic, 100% slow 1s");
    CHECK(nearf(d2_hero_arc_warden_spark_wraith_damage(1), 100.0f) &&
          nearf(d2_hero_arc_warden_spark_wraith_damage(4), 310.0f) &&
          nearf(d2_hero_arc_warden_spark_wraith_slow_duration(4), 1.0f) &&
          nearf(d2_hero_arc_warden_spark_wraith_radius(), 375.0f),
          "Arc Warden Spark Wraith rank helpers");

    /* R Tempest Double rank3: 24s buff + physical clone burst. */
    init_duel(&env, &ext, 113, 500.0f, 25);
    float thp = env.heroes[5].hp;
    ok = d2_hero_arc_warden_cast(&env, &ext, nullptr, 0, 3,
                                 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Arc Warden R Tempest Double cast succeeds");
    D2Modifier *td = find_mod(&ext, 0, D2_MOD_AW_TEMPEST_DOUBLE);
    CHECK(td != nullptr && nearf(td->duration, 24.0f) &&
          d2_hero_arc_warden_tempest_double_active(&ext, 0) == 1,
          "Arc Warden Tempest Double 24s self buff");
    CHECK(nearf(thp - env.heroes[5].hp, 150.0f, 0.01f),
          "Arc Warden Tempest Double clone burst 150 physical");
    float thp2 = env.heroes[5].hp;
    float dealt = d2_hero_arc_warden_tempest_double_strike(&env, &ext, 0, 5);
    CHECK(nearf(dealt, 150.0f, 0.01f) &&
          nearf(thp2 - env.heroes[5].hp, 150.0f, 0.01f),
          "Arc Warden Tempest Double strike helper deals 150 physical");
    CHECK(nearf(d2_hero_arc_warden_tempest_double_duration(1), 18.0f) &&
          nearf(d2_hero_arc_warden_tempest_double_duration(3), 24.0f) &&
          nearf(d2_hero_arc_warden_tempest_double_cast_range(), 700.0f),
          "Arc Warden Tempest Double rank helpers");
}

/* ===================== Monkey King (114) ===================== */
static void test_monkey_king() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Boundless Strike rank4: 1100u physical crit wave 150% + 100. */
    init_duel(&env, &ext, 114, 500.0f, 25);
    env.heroes[0].base_dmg = 150.0f;
    int ok = d2_hero_monkey_king_cast(&env, &ext, nullptr, 0, 0,
                                      500.0f, 0.0f, 5);
    CHECK(ok == 1, "Monkey King Q Boundless Strike cast succeeds");
    D2LinearWave *w = find_wave_effect(&ext, D2_FX_MK_BOUNDLESS_STRIKE);
    CHECK(w != nullptr && nearf(w->max_dist, 1100.0f) &&
          nearf(w->start_radius, 150.0f) && nearf(w->end_radius, 150.0f) &&
          nearf(w->dmg, 325.0f) && w->dmg_type == D2_DMG_PHYSICAL &&
          w->apply_mod_id == D2_MOD_MK_BOUNDLESS_STUN &&
          nearf(w->apply_mod_dur, 1.5f) &&
          (w->apply_state_mask & D2_STATE_STUNNED) != 0u,
          "Monkey King Boundless Strike 325 physical wave + 1.5s stun");
    CHECK(nearf(d2_hero_monkey_king_boundless_damage(1, 100.0f), 145.0f) &&
          nearf(d2_hero_monkey_king_boundless_damage(4, 150.0f), 325.0f) &&
          nearf(d2_hero_monkey_king_boundless_stun(4), 1.5f) &&
          nearf(d2_hero_monkey_king_boundless_range(), 1100.0f),
          "Monkey King Boundless Strike rank helpers");

    /* W Tree Dance / Primal Spring rank4: leap 1000 + 375u 350 magic + 80% slow. */
    init_duel(&env, &ext, 114, 500.0f, 25);
    float hp5 = env.heroes[5].hp;
    ok = d2_hero_monkey_king_cast(&env, &ext, nullptr, 0, 1,
                                  500.0f, 0.0f, 5);
    CHECK(ok == 1, "Monkey King W Tree Dance cast succeeds");
    CHECK(nearf(env.heroes[0].x, 500.0f, 0.01f) &&
          find_mod(&ext, 0, D2_MOD_MK_TREE_DANCE) != nullptr,
          "Monkey King Tree Dance leaps to target and applies buff");
    CHECK(nearf(hp5 - env.heroes[5].hp, 262.5f, 0.02f),
          "Monkey King Tree Dance landing 350 magic -> 262.5 df");
    D2Modifier *ts = find_mod(&ext, 5, D2_MOD_MK_PRIMAL_SPRING_SLOW);
    CHECK(ts != nullptr && nearf(ts->duration, 3.0f) &&
          nearf(ts->delta_ms_pct, -0.80f),
          "Monkey King Tree Dance 80% slow for 3s");
    CHECK(nearf(d2_hero_monkey_king_tree_dance_damage(4), 350.0f) &&
          nearf(d2_hero_monkey_king_tree_dance_slow_pct(1), 20.0f) &&
          nearf(d2_hero_monkey_king_tree_dance_range(), 1000.0f),
          "Monkey King Tree Dance rank helpers");

    /* E Jingu Mastery: 4-hit counter -> 4-charge 35s buff, +180 dmg + 80% lifesteal. */
    init_duel(&env, &ext, 114, 150.0f, 25);
    env.heroes[0].base_dmg = 150.0f;
    ok = d2_hero_monkey_king_cast(&env, &ext, nullptr, 0, 2,
                                  0.0f, 0.0f, -1);
    CHECK(ok == 1 && find_mod(&ext, 0, D2_MOD_MK_JINGU_PASSIVE) != nullptr,
          "Monkey King E Jingu Mastery passive applied");
    for (int k = 0; k < 4; ++k) {
        float d = d2_hero_monkey_king_jingu_attack(&env, &ext, 0, 5, 150.0f);
        CHECK(nearf(d, 150.0f, 0.01f),
              "Monkey King Jingu Mastery first 4 hits deal 150 physical");
    }
    D2Modifier *jb = find_mod(&ext, 0, D2_MOD_MK_JINGU_BUFF);
    CHECK(jb != nullptr && jb->stacks == 4 && nearf(jb->duration, 35.0f) &&
          d2_hero_monkey_king_jingu_buff_stacks(&ext, 0) == 4 &&
          find_mod(&ext, 5, D2_MOD_MK_JINGU_COUNTER) == nullptr,
          "Monkey King Jingu Mastery 4 hits grants 4-charge 35s buff");
    env.heroes[0].hp = 1000.0f;
    float jhp = env.heroes[5].hp;
    float jd = d2_hero_monkey_king_jingu_attack(&env, &ext, 0, 5, 150.0f);
    CHECK(nearf(jd, 330.0f, 0.01f) &&
          nearf(jhp - env.heroes[5].hp, 330.0f, 0.01f) &&
          nearf(env.heroes[0].hp, 1264.0f, 0.02f) &&
          d2_hero_monkey_king_jingu_buff_stacks(&ext, 0) == 3,
          "Monkey King Jingu charged hit +180 dmg, 80% lifesteal (264)");
    CHECK(nearf(d2_hero_monkey_king_jingu_bonus_damage(1), 30.0f) &&
          nearf(d2_hero_monkey_king_jingu_bonus_damage(4), 180.0f) &&
          nearf(d2_hero_monkey_king_jingu_lifesteal_pct(4), 80.0f) &&
          d2_hero_monkey_king_jingu_required_hits() == 4,
          "Monkey King Jingu Mastery rank helpers");

    /* E point cast also mirrors Primal Spring: 800 range, 375u 380 magic + 60% slow. */
    init_duel(&env, &ext, 114, 500.0f, 25);
    hp5 = env.heroes[5].hp;
    ok = d2_hero_monkey_king_cast(&env, &ext, nullptr, 0, 2,
                                  500.0f, 0.0f, 5);
    CHECK(ok == 1 && nearf(env.heroes[0].x, 500.0f, 0.01f) &&
          nearf(hp5 - env.heroes[5].hp, 285.0f, 0.02f),
          "Monkey King Primal Spring leap 380 magic -> 285 df");
    D2Modifier *ps = find_mod(&ext, 5, D2_MOD_MK_PRIMAL_SPRING_SLOW);
    CHECK(ps != nullptr && nearf(ps->duration, 4.0f) &&
          nearf(ps->delta_ms_pct, -0.60f) &&
          nearf(d2_hero_monkey_king_primal_spring_damage(4), 380.0f) &&
          nearf(d2_hero_monkey_king_primal_spring_slow_pct(1), 30.0f),
          "Monkey King Primal Spring 60% slow 4s + rank helpers");

    /* R Wukong's Command rank3: 300u 14s physical thinker + 25 armor. */
    init_duel(&env, &ext, 114, 200.0f, 25);
    env.heroes[0].base_dmg = 150.0f;
    ok = d2_hero_monkey_king_cast(&env, &ext, nullptr, 0, 3,
                                  0.0f, 0.0f, -1);
    CHECK(ok == 1, "Monkey King R Wukong's Command cast succeeds");
    D2Thinker *wc = find_thinker_effect(&ext, D2_FX_MK_WUKONGS_COMMAND);
    CHECK(wc != nullptr && nearf(wc->radius, 300.0f) &&
          nearf(wc->duration, 14.0f) &&
          nearf(wc->interval, 0.25f) && nearf(wc->dmg, 150.0f) &&
          wc->dmg_type == D2_DMG_PHYSICAL,
          "Monkey King Wukong's Command 300u 14s 150 physical thinker");
    D2Modifier *armor = find_mod(&ext, 0, D2_MOD_MK_WUKONGS_COMMAND);
    CHECK(armor != nullptr && nearf(armor->duration, 14.0f) &&
          nearf(armor->delta_armor, 25.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).armor, 25.0f),
          "Monkey King Wukong's Command self +25 armor 14s");
    CHECK(nearf(d2_hero_monkey_king_wukongs_command_bonus_armor(3), 25.0f) &&
          nearf(d2_hero_monkey_king_wukongs_command_bonus_armor(1), 15.0f) &&
          nearf(d2_hero_monkey_king_wukongs_command_duration(), 14.0f),
          "Monkey King Wukong's Command rank helpers");
}

/* ===================== Dark Willow (119) ===================== */
static void test_dark_willow() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Bramble Maze rank4: point 500u 12s 65/s magic DoT + 2.5s root thinker. */
    init_duel(&env, &ext, 119, 500.0f, 25);
    int ok = d2_hero_dark_willow_cast(&env, &ext, nullptr, 0, 0,
                                      500.0f, 0.0f, 5);
    CHECK(ok == 1, "Dark Willow Q Bramble Maze cast succeeds");
    D2Thinker *bm = find_thinker_effect(&ext, D2_FX_DW_BRAMBLE_MAZE);
    CHECK(bm != nullptr && nearf(bm->x, 500.0f) && nearf(bm->y, 0.0f) &&
          nearf(bm->radius, 500.0f) && nearf(bm->delay, 0.3f) &&
          nearf(bm->duration, 12.0f) && nearf(bm->interval, 1.0f) &&
          nearf(bm->dmg, 65.0f) && bm->dmg_type == D2_DMG_MAGICAL &&
          bm->apply_mod_id == D2_MOD_DW_BRAMBLE_ROOT &&
          nearf(bm->apply_mod_dur, 2.5f) &&
          (bm->apply_state_mask & D2_STATE_ROOTED) != 0u,
          "Dark Willow Bramble Maze 500u 12s 65/s magic + 2.5s root");
    CHECK(nearf(d2_hero_dark_willow_bramble_damage(1), 50.0f) &&
          nearf(d2_hero_dark_willow_bramble_damage(4), 65.0f) &&
          nearf(d2_hero_dark_willow_bramble_root_duration(4), 2.5f) &&
          nearf(d2_hero_dark_willow_bramble_cast_range(4), 1300.0f),
          "Dark Willow Bramble Maze rank helpers");

    /* W Shadow Realm rank4: 5s invuln/invis + up to 360 charged magic attack. */
    init_duel(&env, &ext, 119, 150.0f, 25);
    ok = d2_hero_dark_willow_cast(&env, &ext, nullptr, 0, 1,
                                  0.0f, 0.0f, -1);
    CHECK(ok == 1, "Dark Willow W Shadow Realm cast succeeds");
    D2Modifier *sr = find_mod(&ext, 0, D2_MOD_DW_SHADOW_REALM);
    CHECK(sr != nullptr && nearf(sr->duration, 5.0f) &&
          (sr->state_mask & D2_STATE_INVULN) != 0u &&
          (sr->state_mask & D2_STATE_INVIS) != 0u &&
          d2_hero_dark_willow_shadow_realm_active(&ext, 0) == 1,
          "Dark Willow Shadow Realm 5s INVULN|INVIS");
    CHECK(nearf(d2_hc_deal_hero_damage(&env, &ext, 5, 0, 100.0f,
                                       D2_DMG_MAGICAL, 1), 0.0f),
          "Dark Willow Shadow Realm untargetable/invuln blocks damage");
    CHECK(nearf(d2_hero_dark_willow_shadow_realm_bonus(4, 0.3f), 0.0f) &&
          nearf(d2_hero_dark_willow_shadow_realm_bonus(4, 3.0f), 360.0f) &&
          nearf(d2_hero_dark_willow_shadow_realm_bonus(1, 3.0f), 120.0f),
          "Dark Willow Shadow Realm charged bonus 120..360");
    float shp = env.heroes[5].hp;
    float sdmg = d2_hero_dark_willow_shadow_realm_attack(&env, &ext, 0, 5,
                                                         3.0f);
    CHECK(nearf(sdmg, 270.0f, 0.02f) &&
          nearf(shp - env.heroes[5].hp, 270.0f, 0.02f),
          "Dark Willow Shadow Realm charged attack 360 magic -> 270 df");

    /* E Cursed Crown rank4: 4s delayed 360u AoE 2.4s stun thinker. */
    init_duel(&env, &ext, 119, 500.0f, 25);
    ok = d2_hero_dark_willow_cast(&env, &ext, nullptr, 0, 2,
                                  500.0f, 0.0f, 5);
    CHECK(ok == 1, "Dark Willow E Cursed Crown cast succeeds");
    D2Modifier *cc = find_mod(&ext, 5, D2_MOD_DW_CURSED_CROWN);
    CHECK(cc != nullptr && nearf(cc->duration, 4.0f),
          "Dark Willow Cursed Crown 4s marker on target");
    D2Thinker *cct = find_thinker_effect(&ext, D2_FX_DW_CURSED_CROWN);
    CHECK(cct != nullptr && nearf(cct->x, 500.0f) && nearf(cct->y, 0.0f) &&
          nearf(cct->radius, 360.0f) && nearf(cct->delay, 4.0f) &&
          nearf(cct->dmg, 0.0f) &&
          cct->apply_mod_id == D2_MOD_DW_CURSED_CROWN_STUN &&
          nearf(cct->apply_mod_dur, 2.4f) &&
          (cct->apply_state_mask & D2_STATE_STUNNED) != 0u,
          "Dark Willow Cursed Crown 4s delay 360u AoE 2.4s stun thinker");
    CHECK(nearf(d2_hero_dark_willow_cursed_crown_stun(1), 1.5f) &&
          nearf(d2_hero_dark_willow_cursed_crown_stun(4), 2.4f) &&
          nearf(d2_hero_dark_willow_cursed_crown_delay(), 4.0f) &&
          nearf(d2_hero_dark_willow_cursed_crown_cast_range(), 700.0f),
          "Dark Willow Cursed Crown rank helpers");

    /* R Bedlam/Terrorize rank3: 150 magic every 0.25s + 550u 3.2s fear/silence. */
    init_duel(&env, &ext, 119, 500.0f, 25);
    ok = d2_hero_dark_willow_cast(&env, &ext, nullptr, 0, 3,
                                  500.0f, 0.0f, 5);
    CHECK(ok == 1, "Dark Willow R Bedlam/Terrorize cast succeeds");
    D2Thinker *bl = find_thinker_effect(&ext, D2_FX_DW_BEDLAM);
    CHECK(bl != nullptr && nearf(bl->x, 0.0f) && nearf(bl->y, 0.0f) &&
          nearf(bl->radius, 300.0f) && nearf(bl->duration, 5.5f) &&
          nearf(bl->interval, 0.25f) && nearf(bl->dmg, 150.0f) &&
          bl->dmg_type == D2_DMG_MAGICAL,
          "Dark Willow Bedlam 300u 5.5s 150 magic every 0.25s");
    D2Modifier *self_m = find_mod(&ext, 0, D2_MOD_DW_BEDLAM);
    CHECK(self_m != nullptr && nearf(self_m->duration, 5.5f) &&
          find_mod(&ext, 0, D2_MOD_DW_TERRORIZE) == nullptr,
          "Dark Willow Bedlam self marker only on caster");
    D2Modifier *fear = find_mod(&ext, 5, D2_MOD_DW_TERRORIZE);
    CHECK(fear != nullptr && nearf(fear->duration, 3.2f) &&
          (fear->state_mask & D2_STATE_FEARED) != 0u &&
          (fear->state_mask & D2_STATE_SILENCED) != 0u &&
          (fear->state_mask & D2_STATE_DISARMED) != 0u,
          "Dark Willow Terrorize AoE fear/silence/disarm 3.2s");
    CHECK(nearf(d2_hero_dark_willow_bedlam_damage(1), 70.0f) &&
          nearf(d2_hero_dark_willow_bedlam_damage(3), 150.0f) &&
          nearf(d2_hero_dark_willow_bedlam_interval(), 0.25f) &&
          nearf(d2_hero_dark_willow_terrorize_radius(3), 550.0f) &&
          nearf(d2_hero_dark_willow_terrorize_duration(3), 3.2f),
          "Dark Willow Bedlam/Terrorize rank helpers");
}

int main() {
    test_phoenix();
    test_oracle();
    test_winter_wyvern();
    test_arc_warden();
    test_monkey_king();
    test_dark_willow();
    std::printf("[test_wave3h_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
