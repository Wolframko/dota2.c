#include "heroes/hero_bane.cuh"
#include "heroes/hero_bloodseeker.cuh"
#include "heroes/hero_shadow_shaman.cuh"
#include "heroes/hero_riki.cuh"
#include "heroes/hero_pugna.cuh"
#include "heroes/hero_leshrac.cuh"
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
                      float enemy_x, int enemy_mr_pct) {
    std::memset(env, 0, sizeof(*env));
    std::memset(ext, 0, sizeof(*ext));
    env->rng_state = 0x1234567u;
    D2Hero *c = &env->heroes[0];
    c->alive = 1; c->team = 0; c->hero_id = hero_id;
    c->x = 0.0f; c->y = 0.0f; c->z = 0.0f; c->yaw = 0.0f;
    c->level = 30; c->max_hp = 3520.0f; c->hp = 3520.0f;
    c->max_mp = 1383.0f; c->mp = 1383.0f;
    c->move_speed = 300.0f; c->attack_range = 150.0f;
    c->magic_resist = 0.25f; c->armor = 0.0f; c->base_dmg = 200.0f;

    D2Hero *t = &env->heroes[5];
    t->alive = 1; t->team = 1; t->x = enemy_x; t->y = 0.0f; t->z = 0.0f;
    t->level = 1; t->max_hp = 5620.0f; t->hp = 5620.0f;
    t->max_mp = 5000.0f; t->mp = 5000.0f;
    t->move_speed = 270.0f; t->magic_resist = (float)enemy_mr_pct / 100.0f;
    t->armor = 0.0f; t->base_dmg = 0.0f;
}

static void add_enemy(D2EnvState *env, int slot, float x, float y, float hp) {
    D2Hero *e = &env->heroes[slot];
    e->alive = 1; e->team = 1; e->x = x; e->y = y; e->z = 0.0f;
    e->level = 1; e->max_hp = hp; e->hp = hp;
    e->max_mp = 5000.0f; e->mp = 5000.0f;
    e->move_speed = 270.0f; e->magic_resist = 0.25f;
    e->armor = 0.0f; e->base_dmg = 0.0f;
}

static const D2Modifier *find_mod(const D2HeroExtState *ext, int hero, uint16_t mod_id) {
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == mod_id) return m;
    }
    return nullptr;
}

static const D2Thinker *find_thinker(const D2HeroExtState *ext, uint16_t effect_id) {
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        const D2Thinker *t = &ext->thinkers[i];
        if (t->active && t->effect_id == effect_id) return t;
    }
    return nullptr;
}

/* ===================== Bane (3) ===================== */
static void test_bane() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Enfeeble rank4: 30 pure/s for 9s, -70% enemy dmg, -30% cast range, pierces BKB */
    init_duel(&env, &ext, 3, 500.0f, 25);
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_bane_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Bane Q Enfeeble cast succeeds");
    const D2Modifier *enf = find_mod(&ext, 5, D2_MOD_BANE_ENFEEBLE);
    CHECK(enf != nullptr, "Bane Q Enfeeble modifier applied");
    if (enf) {
        CHECK(nearf(enf->duration, 9.0f) && nearf(enf->tick_interval, 1.0f),
              "Bane Q Enfeeble 9s duration, 1s tick");
        CHECK(nearf(enf->dot_dmg, 30.0f) && enf->dot_dmg_type == D2_DMG_PURE,
              "Bane Q rank4 = 30 pure per tick");
        CHECK(nearf(enf->delta_dmg, -70.0f), "Bane Q rank4 -70% enemy damage");
        CHECK((enf->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
              "Bane Q Enfeeble pierces BKB");
    }
    float pd = 0.0f, md = 0.0f, pud = 0.0f, heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 1.0f, &pd, &md, &pud, &heal);
    CHECK(nearf(pud, 30.0f) && nearf(md, 0.0f),
          "Bane Q Enfeeble 1s tick emits 30 pure");
    CHECK(nearf(d2_hero_bane_enfeeble_damage_reduction(1), 55.0f) &&
          nearf(d2_hero_bane_enfeeble_damage_reduction(4), 70.0f) &&
          nearf(d2_hero_bane_enfeeble_cast_reduction(4), 30.0f) &&
          nearf(d2_hero_bane_enfeeble_tick_damage(2), 18.0f),
          "Bane Q Enfeeble helper tables");
    /* BKB target still debuffed (piercing) */
    init_duel(&env, &ext, 3, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    ext.ability_lvl[0][0] = 4;
    d2_hero_bane_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(find_mod(&ext, 5, D2_MOD_BANE_ENFEEBLE) != nullptr,
          "Bane Q Enfeeble applies through BKB");

    /* W Brain Sap rank4: 300 pure + equal self heal */
    init_duel(&env, &ext, 3, 500.0f, 25);
    env.heroes[0].hp = 1000.0f;
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_bane_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Bane W Brain Sap cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 300.0f),
          "Bane W rank4 = 300 pure (live)");
    CHECK(nearf(env.heroes[0].hp, 1300.0f),
          "Bane W heals caster for 300 (equal to damage dealt)");
    CHECK(nearf(d2_hero_bane_brain_sap_damage(1), 90.0f) &&
          nearf(d2_hero_bane_brain_sap_damage(4), 300.0f),
          "Bane W Brain Sap damage table 90..300");

    /* E Nightmare rank4: 6s sleep stun + 1s invuln + 50 pure/s DoT */
    init_duel(&env, &ext, 3, 500.0f, 25);
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_bane_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Bane E Nightmare cast succeeds");
    const D2Modifier *nm = find_mod(&ext, 5, D2_MOD_BANE_NIGHTMARE);
    const D2Modifier *ninv = find_mod(&ext, 5, D2_MOD_BANE_NIGHTMARE_INVULN);
    CHECK(nm != nullptr && ninv != nullptr,
          "Bane E Nightmare sleep + invuln modifiers applied");
    if (nm) {
        CHECK(nearf(nm->duration, 6.0f) && nearf(nm->tick_interval, 1.0f),
              "Bane E Nightmare 6s sleep, 1s tick");
        CHECK(nearf(nm->dot_dmg, 50.0f) && nm->dot_dmg_type == D2_DMG_PURE,
              "Bane E Nightmare periodic 50 pure");
        CHECK((nm->state_mask & (D2_STATE_STUNNED | D2_STATE_ROOTED | D2_STATE_DISARMED)) ==
              (D2_STATE_STUNNED | D2_STATE_ROOTED | D2_STATE_DISARMED),
              "Bane E Nightmare stun/root/disarm sleep state");
    }
    if (ninv) {
        CHECK(nearf(ninv->duration, 1.0f) &&
              (ninv->state_mask & D2_STATE_INVULN) != 0u,
              "Bane E Nightmare 1s invulnerability");
    }
    CHECK(nearf(env.heroes[5].stun_timer, 6.0f), "Bane E Nightmare stun_timer 6s");
    CHECK(nearf(d2_hc_deal_hero_damage(&env, &ext, 0, 5, 100.0f, D2_DMG_PURE, 1), 0.0f),
          "Bane E Nightmare target invulnerable during first second");
    CHECK(nearf(d2_hero_bane_nightmare_duration(1), 3.0f) &&
          nearf(d2_hero_bane_nightmare_duration(4), 6.0f) &&
          nearf(d2_hero_bane_nightmare_invuln_duration(4), 1.0f),
          "Bane E Nightmare helper tables");

    /* R Fiend's Grip rank3: BKB-piercing 75 pure/0.5s, 5.75s stun, mana drain 5%/s */
    init_duel(&env, &ext, 3, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    env.heroes[0].mp = 1000.0f;
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_bane_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Bane R Fiend's Grip cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 75.0f),
          "Bane R rank3 immediate 75 pure through BKB");
    CHECK(nearf(env.heroes[5].mp, 4875.0f) && nearf(env.heroes[0].mp, 1125.0f),
          "Bane R mana drain 125 = 2.5% max mana per 0.5s tick");
    const D2Modifier *fg = find_mod(&ext, 5, D2_MOD_BANE_FIENDS_GRIP);
    CHECK(fg != nullptr && nearf(fg->duration, 5.75f) &&
          (fg->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
          (fg->state_mask & D2_STATE_STUNNED) != 0u &&
          nearf(env.heroes[5].stun_timer, 5.75f),
          "Bane R BKB-piercing stun 5.75s");
    const D2Thinker *fgt = find_thinker(&ext, D2_FX_BANE_FIENDS_GRIP);
    CHECK(fgt != nullptr, "Bane R spawns D2Thinker");
    if (fgt) {
        CHECK(nearf(fgt->dmg, 75.0f) && fgt->dmg_type == D2_DMG_PURE &&
              fgt->pierces_bkb == 1,
              "Bane R thinker 75 pure BKB-piercing");
        CHECK(nearf(fgt->duration, 5.75f) && nearf(fgt->interval, 0.5f) &&
              nearf(fgt->delay, 0.0f) && nearf(fgt->radius, 1.0f) &&
              nearf(fgt->x, 500.0f),
              "Bane R thinker 5.75s, 0.5s tick at target");
        CHECK(fgt->apply_state_mask == D2_STATE_STUNNED &&
              nearf(fgt->apply_mod_dur, 0.5f),
              "Bane R thinker reapplies stun");
    }
    CHECK(nearf(d2_hero_bane_fiends_grip_dps(1), 70.0f) &&
          nearf(d2_hero_bane_fiends_grip_dps(3), 150.0f) &&
          nearf(d2_hero_bane_fiends_grip_duration(2), 5.25f) &&
          nearf(d2_hero_bane_fiends_grip_tick_damage(3), 75.0f) &&
          nearf(d2_hero_bane_fiends_grip_mana_drain_pct_per_sec(3), 0.05f),
          "Bane R Fiend's Grip helper tables");
    init_duel(&env, &ext, 3, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    float drained = d2_hero_bane_fiends_grip_drain_mana(&env, &ext, 0, 5, 1.0f);
    CHECK(nearf(drained, 250.0f) && nearf(env.heroes[5].mp, 4750.0f),
          "Bane R drain helper = 250 mana over 1s");
}

/* ===================== Bloodseeker (4) ===================== */
static void test_bloodseeker() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Bloodrage rank4: +130 AS, +24% spell amp, 1.2% max HP/s pure drain */
    init_duel(&env, &ext, 4, 500.0f, 25);
    env.heroes[0].max_hp = 2520.0f; env.heroes[0].hp = 2520.0f;
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_bloodseeker_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Bloodseeker Q Bloodrage cast succeeds");
    const D2Modifier *br = find_mod(&ext, 0, D2_MOD_BLOODSEEKER_BLOODRAGE);
    CHECK(br != nullptr, "Bloodseeker Q Bloodrage modifier applied");
    if (br) {
        CHECK(nearf(br->duration, 8.0f) && nearf(br->tick_interval, 0.75f),
              "Bloodseeker Q rank4 8s duration, 0.75s drain tick");
        CHECK(nearf(br->dot_dmg, 22.68f, 0.01f) && br->dot_dmg_type == D2_DMG_PURE,
              "Bloodseeker Q drain = 1.2% * 2520 * 0.75 = 22.68 pure");
        CHECK(nearf(br->delta_as, 130.0f), "Bloodseeker Q rank4 +130 AS");
    }
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.as, 130.0f), "Bloodseeker Q aggregate AS +130");
    float pd = 0.0f, md = 0.0f, pud = 0.0f, heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[0], 8.0f, &pd, &md, &pud, &heal);
    CHECK(nearf(pud, 226.8f, 0.1f) && nearf(heal, 0.0f),
          "Bloodseeker Q drains 10 ticks = 226.8 pure over 8s");
    CHECK(nearf(d2_hero_bloodseeker_bloodrage_as_bonus(1), 55.0f) &&
          nearf(d2_hero_bloodseeker_bloodrage_as_bonus(4), 130.0f) &&
          nearf(d2_hero_bloodseeker_bloodrage_spell_amp(1), 0.12f) &&
          nearf(d2_hero_bloodseeker_bloodrage_spell_amp(4), 0.24f),
          "Bloodseeker Q helper tables");

    /* W Blood Rite rank4: delayed 2.6s 600 AoE 265 pure thinker + 6s silence */
    init_duel(&env, &ext, 4, 500.0f, 25);
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_bloodseeker_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Bloodseeker W Blood Rite cast succeeds");
    CHECK(nearf(env.heroes[5].hp, 5620.0f), "Bloodseeker W damage is delayed");
    const D2Thinker *brt = find_thinker(&ext, D2_FX_BLOODSEEKER_BLOOD_RITE);
    CHECK(brt != nullptr, "Bloodseeker W spawns D2Thinker");
    if (brt) {
        CHECK(nearf(brt->delay, 2.6f) && nearf(brt->radius, 600.0f) &&
              nearf(brt->dmg, 265.0f) && brt->dmg_type == D2_DMG_PURE &&
              brt->pierces_bkb == 0,
              "Bloodseeker W rank4 2.6s delay, 600u, 265 pure");
        CHECK(nearf(brt->duration, 0.0f) && nearf(brt->interval, 0.0f) &&
              nearf(brt->x, 500.0f) && nearf(brt->y, 0.0f),
              "Bloodseeker W one-shot thinker at target point");
        CHECK(brt->apply_state_mask == D2_STATE_SILENCED &&
              nearf(brt->apply_mod_dur, 6.0f),
              "Bloodseeker W applies 6s silence");
    }
    CHECK(nearf(d2_hero_bloodseeker_blood_rite_damage(1), 100.0f) &&
          nearf(d2_hero_bloodseeker_blood_rite_damage(4), 265.0f) &&
          nearf(d2_hero_bloodseeker_blood_rite_silence(4), 6.0f) &&
          nearf(d2_hero_bloodseeker_blood_rite_delay(4), 2.6f),
          "Bloodseeker W helper tables");

    /* E Thirst: low-HP enemy scaling MS + lifesteal helpers */
    init_duel(&env, &ext, 4, 500.0f, 25);
    env.heroes[5].hp = 1405.0f; /* 25% of 5620 => full Thirst bonus */
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_bloodseeker_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Bloodseeker E Thirst cast succeeds");
    const D2Modifier *th = find_mod(&ext, 0, D2_MOD_BLOODSEEKER_THIRST);
    CHECK(th != nullptr && nearf(th->duration, -1.0f),
          "Bloodseeker E Thirst passive marker applied");
    if (th) {
        CHECK(nearf(th->delta_ms_pct, 0.36f), "Bloodseeker E rank4 +36% MS at <=25% HP");
    }
    agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.ms_pct, 0.36f), "Bloodseeker E aggregate MS +36%");
    CHECK(nearf(d2_hero_bloodseeker_thirst_ms_pct(4, 1.0f), 0.0f) &&
          nearf(d2_hero_bloodseeker_thirst_ms_pct(4, 0.625f), 0.18f) &&
          nearf(d2_hero_bloodseeker_thirst_ms_pct(4, 0.25f), 0.36f) &&
          nearf(d2_hero_bloodseeker_thirst_lifesteal_pct(4, 0.25f), 0.20f),
          "Bloodseeker E Thirst scaling tables");
    CHECK(nearf(d2_hero_bloodseeker_lowest_enemy_hp_pct(&env, 0), 0.25f),
          "Bloodseeker E lowest enemy HP fraction = 0.25");

    /* R Rupture rank3: BKB-piercing 10% current HP initial pure + move-debuff */
    init_duel(&env, &ext, 4, 500.0f, 25);
    env.heroes[5].hp = 4215.0f; /* 75% of max */
    env.heroes[5].bkb_timer = 5.0f;
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_bloodseeker_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Bloodseeker R Rupture cast succeeds");
    CHECK(nearf(4215.0f - env.heroes[5].hp, 421.5f, 0.01f),
          "Bloodseeker R rank3 initial 10% current HP pure through BKB");
    const D2Modifier *rup = find_mod(&ext, 5, D2_MOD_BLOODSEEKER_RUPTURE);
    CHECK(rup != nullptr && nearf(rup->duration, 11.0f) &&
          (rup->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
          "Bloodseeker R BKB-piercing 11s move-damage debuff");
    CHECK(nearf(d2_hero_bloodseeker_rupture_move_pct(1), 0.45f) &&
          nearf(d2_hero_bloodseeker_rupture_move_pct(3), 0.55f) &&
          nearf(d2_hero_bloodseeker_rupture_move_damage(3, 100.0f), 55.0f) &&
          nearf(d2_hero_bloodseeker_rupture_move_damage(3, 1000.0f), 200.0f) &&
          nearf(d2_hero_bloodseeker_rupture_hp_pct(3), 0.10f) &&
          nearf(d2_hero_bloodseeker_rupture_duration(3), 11.0f),
          "Bloodseeker R helper tables");
    float before = env.heroes[5].hp;
    float moved = d2_hero_bloodseeker_rupture_apply_move(&env, &ext, 0, 5, 100.0f);
    CHECK(nearf(moved, 55.0f) && nearf(before - env.heroes[5].hp, 55.0f, 0.02f),
          "Bloodseeker R movement 100u deals 55 pure");
}

/* ===================== Shadow Shaman (27) ===================== */
static void test_shadow_shaman() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Ether Shock rank4: multi-target 320 magic -> 240 df, 0.5s marker */
    init_duel(&env, &ext, 27, 500.0f, 25);
    add_enemy(&env, 6, 400.0f, 100.0f, 5620.0f);
    add_enemy(&env, 7, 1600.0f, 0.0f, 5620.0f);
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_shadow_shaman_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Shadow Shaman Q Ether Shock cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 240.0f),
          "Shadow Shaman Q rank4 = 320 magic -> 240 df");
    CHECK(nearf(5620.0f - env.heroes[6].hp, 240.0f),
          "Shadow Shaman Q multi-target hits second enemy in wave");
    CHECK(nearf(env.heroes[7].hp, 5620.0f),
          "Shadow Shaman Q excludes enemy outside 600u");
    const D2Modifier *esh = find_mod(&ext, 5, D2_MOD_SS_ETHERSHOCK);
    CHECK(esh != nullptr && nearf(esh->duration, 0.5f),
          "Shadow Shaman Q applies 0.5s Ether Shock marker");
    CHECK(nearf(d2_hero_shadow_shaman_ether_shock_damage(1), 125.0f) &&
          nearf(d2_hero_shadow_shaman_ether_shock_damage(4), 320.0f) &&
          d2_hero_shadow_shaman_ether_shock_targets(1) == 3 &&
          d2_hero_shadow_shaman_ether_shock_targets(4) == 9 &&
          nearf(d2_hero_shadow_shaman_ether_shock_start_radius(4), 200.0f) &&
          nearf(d2_hero_shadow_shaman_ether_shock_end_radius(4), 300.0f),
          "Shadow Shaman Q helper tables");

    /* W Hex rank4: 2.9s HEX+SILENCE+DISARM+MUTE, target MS 100 */
    init_duel(&env, &ext, 27, 500.0f, 25);
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_shadow_shaman_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Shadow Shaman W Hex cast succeeds");
    const D2Modifier *hex = find_mod(&ext, 5, D2_MOD_SS_HEX);
    CHECK(hex != nullptr && nearf(hex->duration, 2.9f),
          "Shadow Shaman W rank4 Hex lasts 2.9s");
    if (hex) {
        CHECK((hex->state_mask & (D2_STATE_HEXED | D2_STATE_SILENCED |
                                  D2_STATE_DISARMED | D2_STATE_MUTED)) ==
              (D2_STATE_HEXED | D2_STATE_SILENCED |
               D2_STATE_DISARMED | D2_STATE_MUTED),
              "Shadow Shaman W applies HEX/SILENCE/DISARM/MUTE");
        CHECK(nearf(hex->delta_ms_flat, -170.0f),
              "Shadow Shaman W rank4 sets MS 270 -> 100");
    }
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(env.heroes[5].move_speed + agg.ms_flat, 100.0f) &&
          nearf(env.heroes[5].slow_pct, 1.0f - 100.0f / 270.0f) &&
          nearf(env.heroes[5].stun_timer, 2.9f) &&
          nearf(env.heroes[5].silence_timer, 2.9f),
          "Shadow Shaman W Hex mirrors timers and slow");
    CHECK(nearf(d2_hero_shadow_shaman_hex_duration(1), 2.0f) &&
          nearf(d2_hero_shadow_shaman_hex_duration(4), 2.9f) &&
          nearf(d2_hero_shadow_shaman_hex_target_ms(4), 100.0f),
          "Shadow Shaman W helper tables");

    /* E Shackles rank4: 280 total magic in 0.1s ticks over 4.2s + stun + heal */
    init_duel(&env, &ext, 27, 400.0f, 25);
    env.heroes[0].hp = 1000.0f;
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_shadow_shaman_cast(&env, &ext, nullptr, 0, 2, 400.0f, 0.0f, 5);
    CHECK(ok == 1, "Shadow Shaman E Shackles cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 5.0f, 0.01f),
          "Shadow Shaman E immediate tick = 6.6667 raw * 0.75 = 5 df");
    const D2Modifier *sh = find_mod(&ext, 5, D2_MOD_SS_SHACKLES);
    CHECK(sh != nullptr && nearf(sh->duration, 4.2f) &&
          (sh->state_mask & D2_STATE_STUNNED) != 0u &&
          nearf(env.heroes[5].stun_timer, 4.2f),
          "Shadow Shaman E 4.2s stun");
    const D2Thinker *sht = find_thinker(&ext, D2_FX_SS_SHACKLES);
    CHECK(sht != nullptr, "Shadow Shaman E spawns D2Thinker");
    if (sht) {
        CHECK(nearf(sht->dmg, 6.6667f, 0.01f) && sht->dmg_type == D2_DMG_MAGICAL,
              "Shadow Shaman E thinker 6.6667 magic per 0.1s");
        CHECK(nearf(sht->duration, 4.2f) && nearf(sht->interval, 0.1f) &&
              nearf(sht->radius, 1.0f) && nearf(sht->x, 400.0f) &&
              sht->apply_state_mask == D2_STATE_STUNNED,
              "Shadow Shaman E thinker 4.2s, 0.1s tick, stun");
    }
    const D2Modifier *heal = find_mod(&ext, 0, D2_MOD_SS_SHACKLES_HEAL);
    CHECK(heal != nullptr && nearf(heal->duration, 4.2f) &&
          nearf(heal->tick_interval, 0.1f) &&
          nearf(heal->dot_dmg, -6.6667f, 0.01f),
          "Shadow Shaman E self heal 6.6667 per 0.1s");
    float pd = 0.0f, md = 0.0f, pud = 0.0f, hl = 0.0f;
    d2_mod_tick_bank(&ext.mods[0], 0.1f, &pd, &md, &pud, &hl);
    CHECK(nearf(hl, 6.6667f, 0.01f), "Shadow Shaman E heal tick emits 6.6667");
    CHECK(nearf(d2_hero_shadow_shaman_shackles_total_damage(1), 100.0f) &&
          nearf(d2_hero_shadow_shaman_shackles_total_damage(4), 280.0f) &&
          nearf(d2_hero_shadow_shaman_shackles_channel_time(4), 4.2f) &&
          nearf(d2_hero_shadow_shaman_shackles_heal_pct(4), 1.0f),
          "Shadow Shaman E helper tables");

    /* R Mass Serpent Ward rank3: periodic physical AoE D2Thinker */
    init_duel(&env, &ext, 27, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_shadow_shaman_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Shadow Shaman R Mass Serpent Ward cast succeeds");
    CHECK(nearf(env.heroes[5].hp, 5620.0f),
          "Shadow Shaman R damage is periodic (no immediate hit)");
    const D2Modifier *wdm = find_mod(&ext, 0, D2_MOD_SS_SERPENT_WARD);
    CHECK(wdm != nullptr && nearf(wdm->duration, 45.0f),
          "Shadow Shaman R self marker lasts 45s");
    const D2Thinker *wd = find_thinker(&ext, D2_FX_SS_SERPENT_WARD);
    CHECK(wd != nullptr, "Shadow Shaman R spawns D2Thinker");
    if (wd) {
        CHECK(wd->dmg_type == D2_DMG_PHYSICAL && wd->pierces_bkb == 1,
              "Shadow Shaman R physical BKB-piercing ward volley");
        CHECK(nearf(wd->dmg, 600.0f, 0.01f) && nearf(wd->radius, 600.0f),
              "Shadow Shaman R rank3 volley = 10 x 60 = 600 physical in 600u");
        CHECK(nearf(wd->duration, 45.0f) && nearf(wd->interval, 1.6f) &&
              nearf(wd->delay, 0.0f) && nearf(wd->x, 500.0f),
              "Shadow Shaman R 45s, 1.6s volley at cast point");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, wd->dmg,
                                              wd->dmg_type, wd->pierces_bkb);
        CHECK(nearf(dealt, 600.0f), "Shadow Shaman R volley 600 physical vs 0 armor");
    }
    CHECK(nearf(d2_hero_shadow_shaman_serpent_ward_ward_damage(1), 50.0f) &&
          nearf(d2_hero_shadow_shaman_serpent_ward_ward_damage(3), 120.0f) &&
          nearf(d2_hero_shadow_shaman_serpent_ward_mega_damage(3), 480.0f) &&
          d2_hero_shadow_shaman_serpent_ward_count(3) == 10 &&
          nearf(d2_hero_shadow_shaman_serpent_ward_duration(3), 45.0f) &&
          nearf(d2_hero_shadow_shaman_serpent_ward_spawn_radius(3), 150.0f),
          "Shadow Shaman R helper tables");
}

/* ===================== Riki (32) ===================== */
static void test_riki() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Smoke Screen rank4: 400u AoE 6s silence + 70% miss D2Thinker */
    init_duel(&env, &ext, 32, 500.0f, 25);
    add_enemy(&env, 6, 1500.0f, 0.0f, 5620.0f);
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_riki_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Riki Q Smoke Screen cast succeeds");
    const D2Modifier *sm = find_mod(&ext, 5, D2_MOD_RIKI_SMOKE);
    CHECK(sm != nullptr && nearf(sm->duration, 6.0f),
          "Riki Q Smoke Screen 6s duration");
    if (sm) {
        CHECK((sm->state_mask & D2_STATE_SILENCED) != 0u &&
              nearf(sm->delta_evasion, -0.70f),
              "Riki Q applies silence + -70% evasion (70% miss)");
    }
    CHECK(nearf(env.heroes[5].silence_timer, 6.0f),
          "Riki Q silence_timer 6s");
    CHECK(find_mod(&ext, 6, D2_MOD_RIKI_SMOKE) == nullptr,
          "Riki Q excludes enemy outside 400u radius");
    const D2Thinker *smt = find_thinker(&ext, D2_FX_RIKI_SMOKE);
    CHECK(smt != nullptr, "Riki Q Smoke Screen spawns D2Thinker");
    if (smt) {
        CHECK(nearf(smt->radius, 400.0f) && nearf(smt->duration, 6.0f) &&
              nearf(smt->interval, 0.5f) && nearf(smt->x, 500.0f) &&
              smt->apply_state_mask == D2_STATE_SILENCED &&
              nearf(smt->dmg, 0.0f),
              "Riki Q thinker 400u, 6s, 0.5s silence ticks");
    }
    CHECK(nearf(d2_hero_riki_smoke_miss(1), 0.55f) &&
          nearf(d2_hero_riki_smoke_miss(4), 0.70f) &&
          nearf(d2_hero_riki_smoke_radius(4), 400.0f) &&
          nearf(d2_hero_riki_smoke_duration(4), 6.0f),
          "Riki Q helper tables");

    /* W Blink Strike rank4: blink 55u behind target, 137+55=192 physical, 75% slow */
    init_duel(&env, &ext, 32, 500.0f, 25);
    env.heroes[0].base_dmg = 137.0f;
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_riki_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Riki W Blink Strike cast succeeds");
    CHECK(nearf(env.heroes[0].x, 555.0f, 0.01f) && nearf(env.heroes[0].y, 0.0f, 0.01f),
          "Riki W blinks behind target to x=555 (live)");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 192.0f),
          "Riki W rank4 physical = 137 + 55 = 192");
    const D2Modifier *slow = find_mod(&ext, 5, D2_MOD_RIKI_BLINK_SLOW);
    CHECK(slow != nullptr && nearf(slow->duration, 0.75f) &&
          nearf(slow->delta_ms_pct, -0.75f) &&
          nearf(env.heroes[5].slow_timer, 0.75f) &&
          nearf(env.heroes[5].slow_pct, 0.75f),
          "Riki W applies 75% slow for 0.75s");
    CHECK(nearf(d2_hero_riki_blink_range(1), 600.0f) &&
          nearf(d2_hero_riki_blink_range(4), 900.0f) &&
          nearf(d2_hero_riki_blink_bonus_damage(1), 25.0f) &&
          nearf(d2_hero_riki_blink_bonus_damage(4), 55.0f) &&
          nearf(d2_hero_riki_blink_slow_pct(4), 0.75f) &&
          nearf(d2_hero_riki_blink_behind_offset(4), 55.0f),
          "Riki W helper tables");

    /* E Tricks of the Trade rank4: invuln 2s + 4 strikes x 100 physical in 425u */
    init_duel(&env, &ext, 32, 300.0f, 25);
    add_enemy(&env, 6, 900.0f, 0.0f, 5620.0f);
    env.heroes[0].base_dmg = 137.0f;
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_riki_cast(&env, &ext, nullptr, 0, 2, 300.0f, 0.0f, 5);
    CHECK(ok == 1, "Riki E Tricks of the Trade cast succeeds");
    const D2Modifier *ph = find_mod(&ext, 0, D2_MOD_RIKI_TRICKS_PHASE);
    CHECK(ph != nullptr && nearf(ph->duration, 2.0f) &&
          (ph->state_mask & D2_STATE_INVULN) != 0u &&
          (ph->state_mask & D2_STATE_PHASED) != 0u,
          "Riki E grants 2s invuln/phased state");
    CHECK(nearf(d2_hc_deal_hero_damage(&env, &ext, 5, 0, 500.0f, D2_DMG_MAGICAL, 0),
                0.0f),
          "Riki E invulnerability blocks incoming damage");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 100.0f),
          "Riki E immediate strike = 100 physical (live oracle)");
    CHECK(nearf(env.heroes[6].hp, 5620.0f),
          "Riki E excludes enemy outside 425u radius");
    const D2Thinker *tr = find_thinker(&ext, D2_FX_RIKI_TRICKS);
    CHECK(tr != nullptr, "Riki E spawns D2Thinker");
    if (tr) {
        CHECK(tr->dmg_type == D2_DMG_PHYSICAL && tr->pierces_bkb == 1 &&
              nearf(tr->dmg, 100.0f) && nearf(tr->radius, 425.0f),
              "Riki E thinker 100 physical BKB-piercing in 425u");
        CHECK(nearf(tr->duration, 2.0f) && nearf(tr->interval, 0.5f) &&
              nearf(tr->x, 300.0f) && nearf(tr->y, 0.0f),
              "Riki E thinker 2s, 0.5s x 4 strikes at point");
    }
    CHECK(nearf(d2_hero_riki_tricks_attack_damage(1), 25.0f) &&
          nearf(d2_hero_riki_tricks_attack_damage(4), 100.0f) &&
          d2_hero_riki_tricks_attack_count(4) == 4 &&
          nearf(d2_hero_riki_tricks_radius(4), 425.0f) &&
          nearf(d2_hero_riki_tricks_duration(4), 2.0f) &&
          nearf(d2_hero_riki_tricks_interval(4), 0.5f),
          "Riki E helper tables");

    /* R Cloak and Dagger rank3: permanent invis + backstab physical helper */
    init_duel(&env, &ext, 32, 150.0f, 25);
    env.heroes[0].base_dmg = 137.0f;
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_riki_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Riki R Cloak and Dagger cast succeeds");
    const D2Modifier *cl = find_mod(&ext, 0, D2_MOD_RIKI_CLOAK);
    CHECK(cl != nullptr && nearf(cl->duration, -1.0f) &&
          (cl->state_mask & D2_STATE_INVIS) != 0u,
          "Riki R grants permanent INVIS");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK((agg.state_mask & D2_STATE_INVIS) != 0u, "Riki R aggregate INVIS state");
    CHECK(nearf(d2_hero_riki_backstab_bonus(137.0f), 95.9f, 0.01f) &&
          nearf(d2_hero_riki_backstab_attack_damage(137.0f), 232.9f, 0.01f) &&
          nearf(d2_hero_riki_backstab_bonus_from_agi(113.6f), 68.16f, 0.01f) &&
          nearf(d2_hero_riki_cloak_fade_delay(1), 4.0f) &&
          nearf(d2_hero_riki_cloak_fade_delay(3), 2.0f) &&
          nearf(d2_hero_riki_cloak_bonus_xp_kill(3), 390.0f),
          "Riki R backstab/fade helper tables");
    float before = env.heroes[5].hp;
    float bs = d2_hero_riki_backstab_hit(&env, &ext, 0, 5, 137.0f);
    CHECK(nearf(bs, 95.9f, 0.01f) && nearf(before - env.heroes[5].hp, 95.9f, 0.02f),
          "Riki R backstab helper deals 95.9 physical bonus");
}

/* ===================== Pugna (45) ===================== */
static void test_pugna() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Nether Blast rank4: 0.8s delayed 400u 320 magic D2Thinker */
    init_duel(&env, &ext, 45, 500.0f, 25);
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_pugna_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Pugna Q Nether Blast cast succeeds");
    CHECK(nearf(env.heroes[5].hp, 5620.0f), "Pugna Q damage is delayed");
    const D2Thinker *nb = find_thinker(&ext, D2_FX_PUGNA_NETHER_BLAST);
    CHECK(nb != nullptr, "Pugna Q spawns D2Thinker");
    if (nb) {
        CHECK(nearf(nb->delay, 0.8f) && nearf(nb->radius, 400.0f) &&
              nearf(nb->dmg, 320.0f) && nb->dmg_type == D2_DMG_MAGICAL &&
              nb->pierces_bkb == 0,
              "Pugna Q rank4 0.8s delay, 400u, 320 magic");
        CHECK(nearf(nb->x, 500.0f) && nearf(nb->y, 0.0f) &&
              nearf(nb->duration, 0.0f) && nearf(nb->interval, 0.0f),
              "Pugna Q one-shot thinker at target point");
        CHECK(nearf(d2_hc_mitigate_damage(nb->dmg, nb->dmg_type, 0.0f, 0.25f, 0, 0),
                    240.0f),
              "Pugna Q 320 magic -> 240 df vs 25% MR");
    }
    CHECK(nearf(d2_hero_pugna_nether_blast_damage(1), 95.0f) &&
          nearf(d2_hero_pugna_nether_blast_damage(4), 320.0f) &&
          nearf(d2_hero_pugna_nether_blast_radius(4), 400.0f) &&
          nearf(d2_hero_pugna_nether_blast_delay(4), 0.8f),
          "Pugna Q helper tables");

    /* W Decrepify rank4: 3.5s ethereal/disarm, -60% MS, -40% MR (+40% magic) */
    init_duel(&env, &ext, 45, 500.0f, 25);
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_pugna_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Pugna W Decrepify cast succeeds");
    const D2Modifier *dec = find_mod(&ext, 5, D2_MOD_PUGNA_DECREPIFY);
    CHECK(dec != nullptr && nearf(dec->duration, 3.5f) &&
          (dec->state_mask & D2_STATE_DISARMED) != 0u &&
          (dec->state_mask & D2_STATE_PHASED) != 0u,
          "Pugna W 3.5s ethereal disarm");
    if (dec) {
        CHECK(nearf(dec->delta_ms_pct, -0.60f) && nearf(dec->delta_mr, -0.40f),
              "Pugna W rank4 -60% MS and -40% MR");
    }
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(agg.ms_pct, -0.60f) && nearf(agg.mr, -0.40f) &&
          nearf(env.heroes[5].slow_timer, 3.5f) &&
          nearf(env.heroes[5].slow_pct, 0.60f),
          "Pugna W aggregate slow/MR and hero slow mirror");
    float hp0 = env.heroes[5].hp;
    float amp = d2_hc_deal_hero_damage(&env, &ext, 0, 5, 100.0f, D2_DMG_MAGICAL, 0);
    CHECK(nearf(amp, 105.0f, 0.02f) && nearf(hp0 - env.heroes[5].hp, 105.0f, 0.02f),
          "Pugna W amplifies 100 magic -> 105 vs 25% MR (+40%)");
    CHECK(nearf(d2_hero_pugna_decrepify_slow_pct(1), 0.45f) &&
          nearf(d2_hero_pugna_decrepify_slow_pct(4), 0.60f) &&
          nearf(d2_hero_pugna_decrepify_spell_damage_amp(1), 0.16f) &&
          nearf(d2_hero_pugna_decrepify_spell_damage_amp(4), 0.40f) &&
          nearf(d2_hero_pugna_decrepify_mr_delta(4), -0.40f),
          "Pugna W helper tables");

    /* E Nether Ward rank4: 1400u aura + mana-spent magic zap helper */
    init_duel(&env, &ext, 45, 150.0f, 25);
    add_enemy(&env, 6, 2000.0f, 0.0f, 5620.0f);
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_pugna_cast(&env, &ext, nullptr, 0, 2, 150.0f, 0.0f, 5);
    CHECK(ok == 1, "Pugna E Nether Ward cast succeeds");
    const D2Modifier *wa = find_mod(&ext, 5, D2_MOD_PUGNA_NETHER_WARD);
    CHECK(wa != nullptr && nearf(wa->duration, 0.5f) &&
          (wa->flags & D2_MOD_FLAG_DEBUFF) != 0u,
          "Pugna E applies 0.5s ward aura to enemy in 1400u");
    CHECK(find_mod(&ext, 6, D2_MOD_PUGNA_NETHER_WARD) == nullptr,
          "Pugna E excludes enemy outside 1400u aura");
    CHECK(nearf(d2_hero_pugna_nether_ward_zap_damage(4, 100.0f), 270.0f) &&
          nearf(d2_hero_pugna_nether_ward_damage(1, 100.0f), 150.0f) &&
          nearf(d2_hero_pugna_nether_ward_base_damage(4), 110.0f) &&
          nearf(d2_hero_pugna_nether_ward_mana_multiplier(4), 1.6f) &&
          nearf(d2_hero_pugna_nether_ward_radius(4), 1400.0f) &&
          nearf(d2_hero_pugna_nether_ward_duration(4), 30.0f) &&
          d2_hero_pugna_nether_ward_attacks_to_destroy(4) == 6,
          "Pugna E helper tables");
    hp0 = env.heroes[5].hp;
    float zap = d2_hero_pugna_nether_ward_mana_burn(&env, &ext, 0, 5, 100.0f);
    CHECK(nearf(zap, 202.5f, 0.02f) && nearf(hp0 - env.heroes[5].hp, 202.5f, 0.02f),
          "Pugna E zap = (110 + 1.6*100) * 0.75 = 202.5 magic");
    CHECK(nearf(d2_hero_pugna_nether_ward_mana_burn(&env, &ext, 0, 6, 100.0f), 0.0f),
          "Pugna E mana burn requires ward aura");

    /* R Life Drain rank3: 350 magic DPS in 0.25s ticks (87.5) + 100% self heal */
    init_duel(&env, &ext, 45, 500.0f, 25);
    env.heroes[0].hp = 1000.0f;
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_pugna_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Pugna R Life Drain cast succeeds");
    CHECK(nearf(env.heroes[5].hp, 5620.0f), "Pugna R damage is periodic (no immediate tick)");
    const D2Modifier *ld = find_mod(&ext, 5, D2_MOD_PUGNA_LIFE_DRAIN);
    const D2Modifier *ldh = find_mod(&ext, 0, D2_MOD_PUGNA_LIFE_DRAIN_HEAL);
    CHECK(ld != nullptr && nearf(ld->duration, 10.0f) &&
          nearf(ld->tick_interval, 0.25f),
          "Pugna R target marker 10s / 0.25s");
    CHECK(ldh != nullptr && nearf(ldh->duration, 10.0f) &&
          nearf(ldh->tick_interval, 0.25f) &&
          nearf(ldh->dot_dmg, -87.5f),
          "Pugna R caster heal -87.5 per 0.25s tick");
    const D2Thinker *ldt = find_thinker(&ext, D2_FX_PUGNA_LIFE_DRAIN);
    CHECK(ldt != nullptr, "Pugna R spawns D2Thinker");
    if (ldt) {
        CHECK(nearf(ldt->dmg, 87.5f) && ldt->dmg_type == D2_DMG_MAGICAL &&
              ldt->pierces_bkb == 0,
              "Pugna R thinker 87.5 magic per 0.25s");
        CHECK(nearf(ldt->duration, 10.0f) && nearf(ldt->interval, 0.25f) &&
              nearf(ldt->radius, 1.0f) && nearf(ldt->x, 500.0f),
              "Pugna R thinker 10s at target");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, ldt->dmg,
                                              ldt->dmg_type, ldt->pierces_bkb);
        CHECK(nearf(dealt, 65.625f, 0.02f),
              "Pugna R rank3 tick = 65.625 df vs 25% MR (live)");
    }
    float pd = 0.0f, md = 0.0f, pud = 0.0f, hl = 0.0f;
    d2_mod_tick_bank(&ext.mods[0], 1.0f, &pd, &md, &pud, &hl);
    CHECK(nearf(hl, 350.0f, 0.02f),
          "Pugna R heals 350 over 1s (4 x 87.5)");
    float healed = d2_hc_heal(&env, 0, hl);
    CHECK(nearf(healed, 350.0f, 0.02f) && nearf(env.heroes[0].hp, 1350.0f, 0.02f),
          "Pugna R heal clamps/applies to caster HP");
    CHECK(nearf(d2_hero_pugna_life_drain_dps(1), 150.0f) &&
          nearf(d2_hero_pugna_life_drain_dps(3), 350.0f) &&
          nearf(d2_hero_pugna_life_drain_tick_damage(3), 87.5f) &&
          nearf(d2_hero_pugna_life_drain_duration(3), 10.0f) &&
          nearf(d2_hero_pugna_life_drain_tick_interval(3), 0.25f) &&
          nearf(d2_hero_pugna_life_drain_heal_pct(3), 1.0f),
          "Pugna R helper tables");
}

/* ===================== Leshrac (52) ===================== */
static void test_leshrac() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Split Earth rank4: 0.35s delayed 223.2u 280 magic + 1.7s stun D2Thinker */
    init_duel(&env, &ext, 52, 500.0f, 25);
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_leshrac_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Leshrac Q Split Earth cast succeeds");
    CHECK(nearf(env.heroes[5].hp, 5620.0f), "Leshrac Q damage is delayed");
    const D2Thinker *se = find_thinker(&ext, D2_FX_LESHRAC_SPLIT_EARTH);
    CHECK(se != nullptr, "Leshrac Q spawns D2Thinker");
    if (se) {
        CHECK(nearf(se->delay, 0.35f) && nearf(se->radius, 223.2f) &&
              nearf(se->dmg, 280.0f) && se->dmg_type == D2_DMG_MAGICAL &&
              se->pierces_bkb == 0,
              "Leshrac Q rank4 0.35s delay, 223.2u, 280 magic");
        CHECK(se->apply_state_mask == D2_STATE_STUNNED &&
              nearf(se->apply_mod_dur, 1.7f) &&
              se->apply_mod_id == D2_MOD_LESHRAC_SPLIT_EARTH_STUN,
              "Leshrac Q applies 1.7s stun");
        CHECK(nearf(d2_hc_mitigate_damage(se->dmg, se->dmg_type, 0.0f, 0.25f, 0, 0),
                    210.0f),
              "Leshrac Q 280 magic -> 210 df (live)");
        D2Modifier st{};
        st.mod_id = se->apply_mod_id;
        st.caster_slot = 0;
        st.flags = se->apply_mod_flags;
        st.duration = se->apply_mod_dur;
        st.state_mask = se->apply_state_mask;
        d2_hc_apply_mod(&env, &ext, 5, &st);
        CHECK(nearf(env.heroes[5].stun_timer, 1.7f),
              "Leshrac Q stun_timer 1.7s");
    }
    CHECK(nearf(d2_hero_leshrac_split_earth_damage(1), 115.0f) &&
          nearf(d2_hero_leshrac_split_earth_damage(4), 280.0f) &&
          nearf(d2_hero_leshrac_split_earth_radius(1), 163.2f) &&
          nearf(d2_hero_leshrac_split_earth_radius(4), 223.2f) &&
          nearf(d2_hero_leshrac_split_earth_delay(4), 0.35f) &&
          nearf(d2_hero_leshrac_split_earth_stun(4), 1.7f),
          "Leshrac Q helper tables");

    /* W Diabolic Edict rank4: 40 pure explosions of 30 BKB-piercing in 463.2u */
    init_duel(&env, &ext, 52, 200.0f, 25);
    add_enemy(&env, 6, 900.0f, 0.0f, 5620.0f);
    env.heroes[5].bkb_timer = 5.0f;
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_leshrac_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Leshrac W Diabolic Edict cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 30.0f),
          "Leshrac W immediate explosion = 30 pure through BKB");
    CHECK(nearf(env.heroes[6].hp, 5620.0f),
          "Leshrac W excludes enemy outside 463.2u radius");
    const D2Modifier *edm = find_mod(&ext, 0, D2_MOD_LESHRAC_DIABOLIC_EDICT);
    CHECK(edm != nullptr && nearf(edm->duration, 8.0f),
          "Leshrac W caster marker lasts 8s");
    const D2Thinker *ed = find_thinker(&ext, D2_FX_LESHRAC_DIABOLIC_EDICT);
    CHECK(ed != nullptr, "Leshrac W spawns D2Thinker");
    if (ed) {
        CHECK(ed->dmg_type == D2_DMG_PURE && ed->pierces_bkb == 1,
              "Leshrac W pure BKB-piercing explosions");
        CHECK(nearf(ed->dmg, 30.0f) && nearf(ed->radius, 463.2f) &&
              nearf(ed->duration, 8.0f) && nearf(ed->interval, 0.2f) &&
              nearf(ed->delay, 0.0f) && nearf(ed->x, 0.0f) && nearf(ed->y, 0.0f),
              "Leshrac W rank4 30 pure, 463.2u, 8s, 0.2s at caster");
    }
    CHECK(nearf(d2_hero_leshrac_diabolic_edict_damage(1), 9.0f) &&
          nearf(d2_hero_leshrac_diabolic_edict_damage(4), 30.0f) &&
          d2_hero_leshrac_diabolic_edict_explosions(4) == 40 &&
          nearf(d2_hero_leshrac_diabolic_edict_interval(4), 0.2f) &&
          nearf(d2_hero_leshrac_diabolic_edict_duration(4), 8.0f) &&
          nearf(d2_hero_leshrac_diabolic_edict_radius(4), 463.2f),
          "Leshrac W helper tables");

    /* E Lightning Storm rank4: 240 magic chain jump + 75% slow for 1.2s */
    init_duel(&env, &ext, 52, 500.0f, 25);
    add_enemy(&env, 6, 800.0f, 0.0f, 5620.0f);
    add_enemy(&env, 7, 2000.0f, 0.0f, 5620.0f);
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_leshrac_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Leshrac E Lightning Storm cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 180.0f),
          "Leshrac E rank4 primary = 240 magic -> 180 df");
    CHECK(nearf(5620.0f - env.heroes[6].hp, 180.0f),
          "Leshrac E chain jumps to enemy within 463.2u");
    CHECK(nearf(env.heroes[7].hp, 5620.0f),
          "Leshrac E chain excludes enemy outside bounce radius");
    const D2Modifier *ls5 = find_mod(&ext, 5, D2_MOD_LESHRAC_LIGHTNING_SLOW);
    const D2Modifier *ls6 = find_mod(&ext, 6, D2_MOD_LESHRAC_LIGHTNING_SLOW);
    CHECK(ls5 != nullptr && ls6 != nullptr, "Leshrac E slow applied to chain targets");
    if (ls5) {
        CHECK(nearf(ls5->duration, 1.2f) && nearf(ls5->delta_ms_pct, -0.75f),
              "Leshrac E rank4 slow 75% for 1.2s");
    }
    CHECK(nearf(env.heroes[5].slow_timer, 1.2f) &&
          nearf(env.heroes[5].slow_pct, 0.75f),
          "Leshrac E mirrors slow timer/pct onto target");
    CHECK(nearf(d2_hero_leshrac_lightning_storm_damage(1), 90.0f) &&
          nearf(d2_hero_leshrac_lightning_storm_damage(4), 240.0f) &&
          d2_hero_leshrac_lightning_storm_jumps(1) == 5 &&
          d2_hero_leshrac_lightning_storm_jumps(4) == 11 &&
          nearf(d2_hero_leshrac_lightning_storm_slow_pct(4), 0.75f) &&
          nearf(d2_hero_leshrac_lightning_storm_slow_duration(4), 1.2f) &&
          nearf(d2_hero_leshrac_lightning_storm_jump_delay(4), 0.25f),
          "Leshrac E helper tables");

    /* R Pulse Nova rank3: toggle 513.2u 180 magic per 1s D2Thinker + immediate pulse */
    init_duel(&env, &ext, 52, 200.0f, 25);
    add_enemy(&env, 6, 800.0f, 0.0f, 5620.0f);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_leshrac_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Leshrac R Pulse Nova toggle on succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 135.0f),
          "Leshrac R immediate pulse = 180 magic -> 135 df (live)");
    CHECK(nearf(env.heroes[6].hp, 5620.0f),
          "Leshrac R excludes enemy outside 513.2u");
    const D2Modifier *pn = find_mod(&ext, 0, D2_MOD_LESHRAC_PULSE_NOVA);
    CHECK(pn != nullptr && pn->duration < 0.0f,
          "Leshrac R permanent toggle marker active");
    const D2Thinker *pnt = find_thinker(&ext, D2_FX_LESHRAC_PULSE_NOVA);
    CHECK(pnt != nullptr, "Leshrac R spawns D2Thinker");
    if (pnt) {
        CHECK(nearf(pnt->radius, 513.2f) && nearf(pnt->interval, 1.0f) &&
              nearf(pnt->dmg, 180.0f) && pnt->dmg_type == D2_DMG_MAGICAL &&
              pnt->pierces_bkb == 0 &&
              nearf(pnt->delay, 0.0f) && nearf(pnt->x, 0.0f) && nearf(pnt->y, 0.0f),
              "Leshrac R thinker 513.2u, 1s, 180 magic at caster");
    }
    CHECK(nearf(d2_hero_leshrac_pulse_nova_damage(1), 80.0f) &&
          nearf(d2_hero_leshrac_pulse_nova_damage(3), 180.0f) &&
          nearf(d2_hero_leshrac_pulse_nova_radius(3), 513.2f) &&
          nearf(d2_hero_leshrac_pulse_nova_interval(3), 1.0f) &&
          nearf(d2_hero_leshrac_pulse_nova_mana_per_sec(3), 60.0f),
          "Leshrac R helper tables");
    ok = d2_hero_leshrac_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && find_mod(&ext, 0, D2_MOD_LESHRAC_PULSE_NOVA) == nullptr &&
          find_thinker(&ext, D2_FX_LESHRAC_PULSE_NOVA) == nullptr,
          "Leshrac R toggle off removes marker and thinker");
}

int main() {
    test_bane();
    test_bloodseeker();
    test_shadow_shaman();
    test_riki();
    test_pugna();
    test_leshrac();
    std::printf("[test_wave2g_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
