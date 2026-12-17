#include "heroes/hero_dragon_knight.cuh"
#include "heroes/hero_ursa.cuh"
#include "heroes/hero_morphling.cuh"
#include "heroes/hero_jakiro.cuh"
#include "heroes/hero_razor.cuh"
#include "heroes/hero_death_prophet.cuh"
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

static void reset_all(D2EnvState *env, D2HeroExtState *ext) {
    std::memset(env, 0, sizeof(*env));
    std::memset(ext, 0, sizeof(*ext));
    env->rng_state = 0x1234567u;
}

static void setup_caster(D2EnvState *env, int slot, int32_t hero_id,
                         float x, float y, float yaw) {
    D2Hero *h = &env->heroes[slot];
    h->alive = 1; h->team = 0; h->hero_id = hero_id;
    h->x = x; h->y = y; h->z = 0.0f; h->yaw = yaw;
    h->level = 30;
    h->max_hp = 2420.0f; h->hp = 2420.0f;
    h->max_mp = 1167.0f; h->mp = 1167.0f;
    h->move_speed = 280.0f;
    h->magic_resist = 0.25f;
    h->armor = 0.0f;
    h->base_dmg = 100.0f;
    h->attack_range = 150.0f;
}

static void setup_enemy(D2EnvState *env, int slot, float x, float y) {
    D2Hero *h = &env->heroes[slot];
    h->alive = 1; h->team = 1;
    h->x = x; h->y = y; h->z = 0.0f;
    h->level = 1;
    h->max_hp = 5620.0f; h->hp = 5620.0f;
    h->move_speed = 270.0f;
    h->magic_resist = 0.25f;
    h->armor = 0.0f;
    h->base_dmg = 100.0f;
}

static const D2Modifier *find_mod(const D2HeroExtState *ext, int slot, uint16_t mod_id) {
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        const D2Modifier *m = &ext->mods[slot].mods[i];
        if (m->active && m->mod_id == mod_id) return m;
    }
    return 0;
}

static const D2Thinker *find_thinker(const D2HeroExtState *ext, uint16_t effect_id) {
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        const D2Thinker *t = &ext->thinkers[i];
        if (t->active && t->effect_id == effect_id) return t;
    }
    return 0;
}

static const D2LinearWave *find_wave(const D2HeroExtState *ext, uint16_t effect_id) {
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i) {
        const D2LinearWave *w = &ext->waves[i];
        if (w->active && w->effect_id == effect_id) return w;
    }
    return 0;
}

/* ===================== Dragon Knight (49) ===================== */
static void test_dragon_knight() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Breathe Fire rank 4: 320 magic -> 240 df, -32% enemy dmg for 11s */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 49, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 500.0f, 0.0f);
    ext.ability_lvl[0][0] = 4;
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_dragon_knight_cast(&env, &ext, 0, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "DK Q cast succeeds");
    const D2LinearWave *bf = find_wave(&ext, D2_FX_DK_BREATHE_FIRE);
    CHECK(bf != 0, "DK Q spawns D2LinearWave");
    if (bf) {
        CHECK(nearf(bf->dmg, 320.0f), "DK Q rank4 raw = 320");
        CHECK(bf->dmg_type == D2_DMG_MAGICAL && bf->pierces_bkb == 0,
              "DK Q magical non-piercing");
        CHECK(nearf(bf->max_dist, 750.0f) && nearf(bf->vx, 1050.0f, 1e-2f),
              "DK Q range 750 / speed 1050");
        CHECK(nearf(bf->start_radius, 150.0f) && nearf(bf->end_radius, 250.0f),
              "DK Q radius 150 -> 250");
        CHECK(bf->apply_mod_id == D2_MOD_DK_BREATHE_FIRE &&
              nearf(bf->apply_mod_dur, 11.0f), "DK Q wave carries reduction 11s");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, bf->dmg,
                                             bf->dmg_type, bf->pierces_bkb);
        CHECK(nearf(dealt, 240.0f), "DK Q rank4 vs 25% MR = 240 (live df)");
        CHECK(nearf(hp0 - env.heroes[5].hp, 240.0f), "DK Q applied damage = 240");
    }
    const D2Modifier *red = find_mod(&ext, 5, D2_MOD_DK_BREATHE_FIRE);
    CHECK(red != 0, "DK Q reduction modifier applied");
    if (red) {
        CHECK(nearf(red->duration, 11.0f), "DK Q reduction lasts 11s");
        CHECK(nearf(red->delta_dmg, -32.0f), "DK Q rank4 -32% of 100 base dmg");
    }
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(agg.dmg, -32.0f), "DK Q enemy aggregate damage -32");

    /* Q blocked by BKB */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 49, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 500.0f, 0.0f);
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_dragon_knight_cast(&env, &ext, 0, 0, 0, 500.0f, 0.0f, 5);
    CHECK(find_mod(&ext, 5, D2_MOD_DK_BREATHE_FIRE) == 0,
          "DK Q reduction blocked by BKB");

    /* W Dragon Tail rank 4: 150 magic -> 112.5 df + 2.4s stun */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 49, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 150.0f, 0.0f);
    ext.ability_lvl[0][1] = 4;
    hp0 = env.heroes[5].hp;
    ok = d2_hero_dragon_knight_cast(&env, &ext, 0, 0, 1, 150.0f, 0.0f, 5);
    CHECK(ok == 1, "DK W cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 112.5f),
          "DK W rank4 150 magic = 112.5 df (live)");
    CHECK(nearf(env.heroes[5].stun_timer, 2.4f), "DK W stun = 2.4s (live)");
    const D2Modifier *tail = find_mod(&ext, 5, D2_MOD_DK_DRAGON_TAIL);
    CHECK(tail && (tail->state_mask & D2_STATE_STUNNED) != 0u,
          "DK W applies STUNNED modifier");

    /* E Wyrm's Wrath / Dragon Blood: 40 magic proc, frost/corrosive, level armor */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 49, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 150.0f, 0.0f);
    ext.ability_lvl[0][2] = 4;
    ext.ability_lvl[0][3] = 3;
    CHECK(nearf(d2_hero_dragon_knight_dragon_blood_armor(&env, &ext, 0), 17.0f),
          "DK Dragon Blood lvl30 = +17 armor");
    CHECK(nearf(d2_hero_dragon_knight_wyrms_wrath_damage(&env, &ext, 0), 40.0f),
          "DK Wyrm's Wrath rank4 = 40 magic");
    CHECK(nearf(d2_hero_dragon_knight_wyrms_wrath_bonus_aoe(&env, &ext, 0), 100.0f),
          "DK Wyrm's Wrath rank4 bonus AoE = 100");
    hp0 = env.heroes[5].hp;
    ok = d2_hero_dragon_knight_cast(&env, &ext, 0, 0, 2, 150.0f, 0.0f, 5);
    CHECK(ok == 1, "DK E passive helper succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 30.0f),
          "DK E rank4 attack proc 40 magic -> 30 df (live)");
    const D2Modifier *fc = find_mod(&ext, 5, D2_MOD_DK_FROST_CORROSIVE);
    CHECK(fc != 0, "DK E frost/corrosive applied");
    if (fc) {
        CHECK(nearf(fc->duration, 3.0f) && nearf(fc->tick_interval, 1.0f) &&
              nearf(fc->dot_dmg, 25.0f), "DK corrosive 25/s for 3s");
        CHECK(nearf(fc->delta_as, -50.0f) && nearf(fc->delta_ms_pct, -0.30f),
              "DK rank3 frost -50 AS / -30% MS");
    }
    CHECK(find_mod(&ext, 0, D2_MOD_DK_DRAGON_BLOOD) != 0,
          "DK Dragon Blood passive modifier present");

    /* R Elder Dragon Form rank 3: +350 range, +35 MS, 75% splash in 375 */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 49, 0.0f, 0.0f, 0.0f);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_dragon_knight_cast(&env, &ext, 0, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "DK R cast succeeds");
    const D2Modifier *edf = find_mod(&ext, 0, D2_MOD_DK_ELDER_DRAGON_FORM);
    CHECK(edf && nearf(edf->duration, 60.0f), "DK R lasts 60s");
    agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.ms_flat, 35.0f), "DK R rank3 +35 flat MS");
    CHECK(nearf(env.heroes[0].attack_range, 500.0f), "DK R +350 attack range");
    CHECK(nearf(d2_hero_dragon_knight_dragon_blood_armor(&env, &ext, 0), 25.5f),
          "DK Dragon Blood x1.5 during dragon form");
    CHECK(nearf(d2_hero_dragon_knight_elder_splash_pct(&env, &ext, 0), 0.75f) &&
          nearf(d2_hero_dragon_knight_elder_splash_radius(&env, &ext, 0), 375.0f),
          "DK R rank3 splash 75% / 375 radius");
    d2_hero_dragon_knight_cast(&env, &ext, 0, 0, 3, 0.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[0].attack_range, 500.0f),
          "DK R refresh does not stack range");
}

/* ===================== Ursa (70) ===================== */
static void test_ursa() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Earthshock rank 4: hop 250, 260 magic -> 195 df, -40% MS for 3.5s */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 70, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 200.0f, 0.0f);
    setup_enemy(&env, 6, 2000.0f, 0.0f);
    env.heroes[5].move_speed = 270.0f;
    ext.ability_lvl[0][0] = 4;
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_ursa_cast(&env, &ext, 0, 0, 0, 200.0f, 0.0f, 5);
    CHECK(ok == 1, "Ursa Q cast succeeds");
    CHECK(nearf(env.heroes[0].x, 250.0f, 1e-2f), "Ursa Q hops 250u");
    CHECK(nearf(hp0 - env.heroes[5].hp, 195.0f),
          "Ursa Q rank4 260 magic = 195 df (live)");
    CHECK(nearf(env.heroes[6].hp, 5620.0f), "Ursa Q 385 AoE excludes far enemy");
    const D2Modifier *es = find_mod(&ext, 5, D2_MOD_URSA_EARTHSHOCK);
    CHECK(es != 0, "Ursa Q slow modifier applied");
    if (es) {
        CHECK(nearf(es->duration, 3.5f), "Ursa Q slow lasts 3.5s");
        CHECK(nearf(es->delta_ms_pct, -0.40f), "Ursa Q rank4 -40% MS");
    }
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(agg.ms_pct, -0.40f), "Ursa Q aggregate MS -40%");
    CHECK(nearf(270.0f * (1.0f + agg.ms_pct), 162.0f),
          "Ursa Q target MS 270 -> 162 (live)");

    /* W Overpower rank 4: +400 AS, 6 attacks, 20s */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 70, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 200.0f, 0.0f);
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_ursa_cast(&env, &ext, 0, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Ursa W cast succeeds");
    const D2Modifier *op = find_mod(&ext, 0, D2_MOD_URSA_OVER_POWER);
    CHECK(op && nearf(op->duration, 20.0f), "Ursa W lasts 20s");
    CHECK(op && op->stacks == 6, "Ursa W rank4 6 attacks (live stacks)");
    CHECK(nearf(d2_hero_ursa_overpower_max_attacks(&env, &ext, 0), 6.0f),
          "Ursa W rank4 max attacks helper = 6");
    agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.as, 400.0f), "Ursa W aggregate AS +400");

    /* E Fury Swipes rank 4: 36 physical per stack, 20s reset window */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 70, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 150.0f, 0.0f);
    env.heroes[0].base_dmg = 200.0f;
    ext.ability_lvl[0][2] = 4;
    float ehp = env.heroes[5].hp;
    ok = d2_hero_ursa_cast(&env, &ext, 0, 0, 2, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Ursa E helper cast succeeds");
    CHECK(nearf(ehp - env.heroes[5].hp, 200.0f),
          "Ursa E attack 1 = 200 physical (0 prior stacks)");
    ehp = env.heroes[5].hp;
    d2_hero_ursa_cast(&env, &ext, 0, 0, 2, 0.0f, 0.0f, 5);
    CHECK(nearf(ehp - env.heroes[5].hp, 236.0f),
          "Ursa E attack 2 = 200 + 36 physical");
    ehp = env.heroes[5].hp;
    d2_hero_ursa_cast(&env, &ext, 0, 0, 2, 0.0f, 0.0f, 5);
    CHECK(nearf(ehp - env.heroes[5].hp, 272.0f),
          "Ursa E attack 3 = 200 + 72 physical");
    const D2Modifier *fs = find_mod(&ext, 5, D2_MOD_URSA_FURY_SWIPES);
    CHECK(fs && fs->stacks == 3 && nearf(fs->duration, 20.0f),
          "Ursa E 3 stacks refreshed to 20s");
    agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(agg.dmg, 108.0f), "Ursa E aggregate bonus = 3 * 36");

    /* R Enrage rank 3: 80% damage reduction + 50% status res for 5s */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 70, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 200.0f, 0.0f);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_ursa_cast(&env, &ext, 0, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Ursa R cast succeeds");
    const D2Modifier *en = find_mod(&ext, 0, D2_MOD_URSA_ENRAGE);
    CHECK(en && nearf(en->duration, 5.0f), "Ursa R rank3 lasts 5s");
    agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.status_res, 0.50f), "Ursa R +50% status resistance");
    CHECK(nearf(d2_hero_ursa_enrage_damage_reduction(&ext, 0), 0.80f),
          "Ursa R 80% damage reduction helper");
    CHECK(nearf(d2_hero_ursa_enrage_mitigate(&ext, 0, 1000.0f), 200.0f),
          "Ursa R 1000 incoming -> 200 after 80% reduction");
}

/* ===================== Morphling (10) ===================== */
static void test_morphling() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Waveform rank 4: 300 magic -> 225 df, 925 range, 1250 speed, width 200 */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 10, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 500.0f, 0.0f);
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_morphling_cast(&env, &ext, 0, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Morph Q cast succeeds");
    const D2LinearWave *wf = find_wave(&ext, D2_FX_MORPH_WAVEFORM);
    CHECK(wf != 0, "Morph Q spawns D2LinearWave");
    if (wf) {
        CHECK(nearf(wf->dmg, 300.0f), "Morph Q rank4 raw = 300");
        CHECK(wf->dmg_type == D2_DMG_MAGICAL && wf->pierces_bkb == 0,
              "Morph Q magical non-piercing");
        CHECK(nearf(wf->vx, 1250.0f, 1e-2f) && nearf(wf->vy, 0.0f),
              "Morph Q speed 1250 along aim");
        CHECK(nearf(wf->start_radius, 100.0f) && nearf(wf->end_radius, 100.0f),
              "Morph Q width 200 (radius 100)");
        CHECK(nearf(wf->max_dist, 500.0f), "Morph Q wave length = cast distance");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, wf->dmg,
                                             wf->dmg_type, wf->pierces_bkb);
        CHECK(nearf(dealt, 225.0f), "Morph Q rank4 vs 25% MR = 225 (live)");
    }
    CHECK(nearf(env.heroes[0].x, 500.0f, 1e-2f) && nearf(env.heroes[0].y, 0.0f, 1e-2f),
          "Morph Q blinks to target point");
    /* range clamp rank4 = 925 */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 10, 0.0f, 0.0f, 0.0f);
    ext.ability_lvl[0][0] = 4;
    d2_hero_morphling_cast(&env, &ext, 0, 0, 0, 5000.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[0].x, 925.0f, 1e-2f), "Morph Q rank4 range clamps 925");

    /* W Adaptive Strike rank 4: AGI/STR scaling, stun, knockback */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 10, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 500.0f, 0.0f);
    ext.ability_lvl[0][1] = 4;
    float agi = 0.0f, str = 0.0f;
    d2_hero_morphling_attrs(&env, &ext, 0, &agi, &str);
    CHECK(nearf(agi, 168.8f, 1e-2f) && nearf(str, 111.2f, 1e-2f),
          "Morph lvl30 attributes 168.8 AGI / 111.2 STR");
    float exp_stun = 0.5f, exp_kb = 50.0f;
    float raw = d2_hero_morphling_adaptive_strike_calc(&env, &ext, 0, &exp_stun, &exp_kb);
    CHECK(nearf(raw, 532.0f, 0.5f), "Morph W rank4 raw ~= 110 + 2.5 * 168.8");
    CHECK(nearf(exp_stun, 0.8335f, 1e-2f), "Morph W baseline stun ~= 0.83s (live)");
    CHECK(nearf(exp_kb, 97.64f, 0.1f), "Morph W baseline knockback ~= 98u (live)");
    float hp0 = env.heroes[5].hp;
    ok = d2_hero_morphling_cast(&env, &ext, 0, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Morph W cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, raw * 0.75f, 0.5f),
          "Morph W damage ~= 399 df (live 398.25)");
    CHECK(nearf(env.heroes[5].stun_timer, exp_stun, 1e-2f),
          "Morph W stun matches STR/AGI interpolation");
    CHECK(nearf(env.heroes[5].x, 500.0f + exp_kb, 0.1f),
          "Morph W knocks target back along aim");
    CHECK(find_mod(&ext, 5, D2_MOD_MORPH_ADAPTIVE_STRIKE) != 0 &&
          find_mod(&ext, 5, D2_MOD_MORPH_ADAPTIVE_KNOCKBACK) != 0,
          "Morph W stun + knockback modifiers applied");
    /* STR-heavy target-side scaling: shifting 16 points into STR raises stun */
    float agi2 = 0.0f, str2 = 0.0f;
    d2_hero_morphling_attribute_shift(&env, &ext, 0, 0, 1.0f);
    d2_hero_morphling_attrs(&env, &ext, 0, &agi2, &str2);
    float stun2 = 0.0f, kb2 = 0.0f;
    float raw2 = d2_hero_morphling_adaptive_strike_calc(&env, &ext, 0, &stun2, &kb2);
    CHECK(raw2 < raw && stun2 > exp_stun && kb2 > exp_kb,
          "Morph W AGI->STR shift lowers dmg and raises stun/knockback");

    /* E Attribute Shift rank 4: 4/8/12/16 points/s, stat toggle */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 10, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 200.0f, 0.0f);
    env.heroes[0].attack_range = 150.0f;
    env.heroes[0].max_hp = 2420.0f; env.heroes[0].hp = 2420.0f;
    ext.ability_lvl[0][2] = 4;
    int pts = d2_hero_morphling_attribute_shift(&env, &ext, 0, 1, 1.0f);
    CHECK(pts == 16, "Morph E rank4 shifts 16 points/s");
    CHECK(nearf(env.heroes[0].max_hp, 2100.0f) && nearf(env.heroes[0].hp, 2100.0f),
          "Morph E 16 STR->AGI loses 320 max/current HP");
    CHECK(nearf(env.heroes[0].attack_range, 154.0f),
          "Morph E +0.25 range per shifted point");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.armor, 16.0f / 6.0f, 1e-3f), "Morph E +1/6 armor per point");
    CHECK(nearf(agg.as, 16.0f), "Morph E +1 AS per point");
    CHECK(nearf(agg.dmg, 16.0f), "Morph E +1 damage per point");
    CHECK(nearf(agg.ms_flat, 2.4f), "Morph E +0.15 MS per point");
    d2_hero_morphling_attrs(&env, &ext, 0, &agi2, &str2);
    CHECK(nearf(agi2, 184.8f, 1e-2f) && nearf(str2, 95.2f, 1e-2f),
          "Morph E attributes now 184.8 AGI / 95.2 STR");
    int pts_back = d2_hero_morphling_attribute_shift(&env, &ext, 0, 0, 0.5f);
    CHECK(pts_back == -8, "Morph E reverse shift 8 points in 0.5s");
    CHECK(nearf(env.heroes[0].max_hp, 2260.0f), "Morph E reverse restores 160 HP");
    /* cast slot 2 defaults to 1-point STR->AGI shift */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 10, 0.0f, 0.0f, 0.0f);
    env.heroes[0].max_hp = 2420.0f; env.heroes[0].hp = 2420.0f;
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_morphling_cast(&env, &ext, 0, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && nearf(env.heroes[0].max_hp, 2400.0f),
          "Morph E cast shifts 1 point to AGI");

    /* R Morph/Replicate rank 3: 24s utility buff + target mark */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 10, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 500.0f, 0.0f);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_morphling_cast(&env, &ext, 0, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Morph R cast succeeds");
    const D2Modifier *rep = find_mod(&ext, 0, D2_MOD_MORPH_REPLICATE);
    const D2Modifier *rep_t = find_mod(&ext, 5, D2_MOD_MORPH_REPLICATE_TARGET);
    CHECK(rep && nearf(rep->duration, 24.0f), "Morph R self buff lasts 24s");
    CHECK(rep_t && nearf(rep_t->duration, 24.0f), "Morph R target mark lasts 24s");
}

/* ===================== Jakiro (64) ===================== */
static void test_jakiro() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Dual Breath rank 4: 80 DPS (40 per 0.5s tick) for 5s + -40% MS/AS */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 64, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 500.0f, 0.0f);
    env.heroes[5].move_speed = 270.0f;
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_jakiro_cast(&env, &ext, 0, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Jakiro Q cast succeeds");
    const D2LinearWave *db = find_wave(&ext, D2_FX_JAKIRO_DUAL_BREATH);
    CHECK(db != 0, "Jakiro Q spawns D2LinearWave");
    if (db) {
        CHECK(nearf(db->dmg, 0.0f), "Jakiro Q direct hit = 0 (live)");
        CHECK(db->dmg_type == D2_DMG_MAGICAL && db->pierces_bkb == 0,
              "Jakiro Q magical non-piercing");
        CHECK(nearf(db->max_dist, 850.0f) && nearf(db->vx, 1050.0f, 1e-2f),
              "Jakiro Q range 850 / speed 1050");
        CHECK(nearf(db->start_radius, 150.0f) && nearf(db->end_radius, 275.0f),
              "Jakiro Q radius 150 -> 275");
        CHECK(nearf(db->apply_ms_pct, -0.40f) && nearf(db->apply_mod_dur, 5.0f),
              "Jakiro Q wave carries 40% slow for 5s");
    }
    const D2Modifier *dbl = find_mod(&ext, 5, D2_MOD_JAKIRO_DUAL_BREATH);
    CHECK(dbl != 0, "Jakiro Q burn/slow modifier applied");
    if (dbl) {
        CHECK(nearf(dbl->tick_interval, 0.5f) && nearf(dbl->dot_dmg, 40.0f),
              "Jakiro Q burn 40 raw per 0.5s tick");
        CHECK(nearf(dbl->delta_ms_pct, -0.40f) && nearf(dbl->delta_as, -40.0f),
              "Jakiro Q -40% MS / -40 AS");
        CHECK(dbl->dot_dmg_type == D2_DMG_MAGICAL, "Jakiro Q burn magical");
    }
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(agg.ms_pct, -0.40f) && nearf(270.0f * (1.0f + agg.ms_pct), 162.0f),
          "Jakiro Q target MS 270 -> 162");
    CHECK(nearf(env.heroes[5].slow_timer, 5.0f), "Jakiro Q slow lasts 5s");
    float pd = 0.0f, md = 0.0f, pud = 0.0f, heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 1.0f, &pd, &md, &pud, &heal);
    CHECK(nearf(md, 80.0f), "Jakiro Q 2 ticks over 1s = 80 raw");
    float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, md, D2_DMG_MAGICAL, 0);
    CHECK(nearf(dealt, 60.0f), "Jakiro Q 1s burn = 60 df");

    /* W Ice Path rank 4: 0.2s delayed 150 AoE, 50 magic -> 37.5 df, 2s stun */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 64, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 500.0f, 0.0f);
    ext.ability_lvl[0][1] = 4;
    float hp0 = env.heroes[5].hp;
    ok = d2_hero_jakiro_cast(&env, &ext, 0, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Jakiro W cast succeeds");
    const D2Thinker *ip = find_thinker(&ext, D2_FX_JAKIRO_ICE_PATH);
    CHECK(ip != 0, "Jakiro W spawns D2Thinker");
    if (ip) {
        CHECK(nearf(ip->delay, 0.2f), "Jakiro W 0.2s path delay");
        CHECK(nearf(ip->radius, 150.0f), "Jakiro W path radius 150");
        CHECK(nearf(ip->dmg, 50.0f) && ip->dmg_type == D2_DMG_MAGICAL,
              "Jakiro W 50 magic damage");
        CHECK(nearf(ip->apply_mod_dur, 2.0f) &&
              ip->apply_state_mask == D2_STATE_STUNNED,
              "Jakiro W 2.0s stun state");
        CHECK(nearf(ip->duration, 4.5f), "Jakiro W path persists 4.5s");
        CHECK(nearf(d2_hc_mitigate_damage(ip->dmg, ip->dmg_type, 0.0f, 0.25f, 0, 0),
                    37.5f), "Jakiro W 50 magic -> 37.5 df (live)");
        D2Modifier st{};
        st.mod_id = ip->apply_mod_id;
        st.caster_slot = 0;
        st.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        st.duration = ip->apply_mod_dur;
        st.state_mask = ip->apply_state_mask;
        d2_hc_apply_mod(&env, &ext, 5, &st);
    }
    CHECK(nearf(env.heroes[5].hp, hp0), "Jakiro W damage is delayed in D2Thinker");
    CHECK(nearf(env.heroes[5].stun_timer, 2.0f), "Jakiro W stun timer 2.0s");

    /* E Liquid Fire rank 4: 300 AoE 48 DPS (24/tick) + -60 AS for 5s */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 64, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 500.0f, 0.0f);
    setup_enemy(&env, 6, 600.0f, 0.0f);
    setup_enemy(&env, 7, 1200.0f, 0.0f);
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_jakiro_cast(&env, &ext, 0, 0, 2, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Jakiro E Liquid Fire cast succeeds");
    const D2Modifier *lf = find_mod(&ext, 5, D2_MOD_JAKIRO_LIQUID_FIRE);
    const D2Modifier *lf2 = find_mod(&ext, 6, D2_MOD_JAKIRO_LIQUID_FIRE);
    CHECK(lf != 0 && lf2 != 0, "Jakiro E hits both enemies in 300 radius");
    CHECK(find_mod(&ext, 7, D2_MOD_JAKIRO_LIQUID_FIRE) == 0,
          "Jakiro E excludes enemy outside 300 radius");
    if (lf) {
        CHECK(nearf(lf->duration, 5.0f) && nearf(lf->tick_interval, 0.5f),
              "Jakiro E 5s duration / 0.5s ticks");
        CHECK(nearf(lf->dot_dmg, 24.0f) && lf->dot_dmg_type == D2_DMG_MAGICAL,
              "Jakiro E rank4 24 raw per tick (48 DPS)");
        CHECK(nearf(lf->delta_as, -60.0f), "Jakiro E rank4 -60 AS");
    }
    float lhp = env.heroes[5].hp;
    d2_mod_tick_bank(&ext.mods[5], 5.0f, &pd, &md, &pud, &heal);
    CHECK(nearf(md, 240.0f), "Jakiro E 10 ticks = 240 raw magic");
    d2_hc_deal_hero_damage(&env, &ext, 0, 5, md, D2_DMG_MAGICAL, 0);
    CHECK(nearf(lhp - env.heroes[5].hp, 180.0f), "Jakiro E total = 180 df");
    /* Liquid Frost helper rank 4: 32 DPS (16/tick) + -30% MS */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 64, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 500.0f, 0.0f);
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_jakiro_liquid_ice_apply(&env, &ext, 0, 5);
    const D2Modifier *li = find_mod(&ext, 5, D2_MOD_JAKIRO_LIQUID_ICE);
    CHECK(ok == 1 && li != 0, "Jakiro Liquid Frost helper applies modifier");
    if (li) {
        CHECK(nearf(li->dot_dmg, 16.0f), "Jakiro Liquid Frost rank4 16 per tick");
        CHECK(nearf(li->delta_ms_pct, -0.30f), "Jakiro Liquid Frost -30% MS");
        CHECK(nearf(li->tick_interval, 0.5f) && nearf(li->duration, 5.0f),
              "Jakiro Liquid Frost 0.5s ticks for 5s");
    }

    /* R Macropyre rank 3: 180 DPS (90/tick) every 0.5s for 10s + 1s linger */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 64, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 500.0f, 0.0f);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_jakiro_cast(&env, &ext, 0, 0, 3, 500.0f, 0.0f, -1);
    CHECK(ok == 1, "Jakiro R cast succeeds");
    const D2Thinker *mp = find_thinker(&ext, D2_FX_JAKIRO_MACROPYRE);
    CHECK(mp != 0, "Jakiro R spawns D2Thinker");
    if (mp) {
        CHECK(nearf(mp->dmg, 90.0f) && mp->dmg_type == D2_DMG_MAGICAL,
              "Jakiro R rank3 90 magic per tick");
        CHECK(nearf(mp->interval, 0.5f), "Jakiro R burn interval 0.5s");
        CHECK(nearf(mp->duration, 11.0f), "Jakiro R 10s + 1s linger = 11s");
        CHECK(nearf(mp->radius, 250.0f), "Jakiro R 500u path width -> radius 250");
        CHECK(nearf(mp->x, 500.0f) && nearf(mp->y, 0.0f),
              "Jakiro R placed at target point");
        CHECK(nearf(d2_hc_mitigate_damage(mp->dmg, mp->dmg_type, 0.0f, 0.25f, 0, 0),
                    67.5f), "Jakiro R tick = 67.5 df (live)");
    }
}

/* ===================== Razor (15) ===================== */
static void test_razor() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Plasma Field rank 4: outer edge 185 raw -> 138.75 df, 40% slow 1.5s */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 15, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 700.0f, 0.0f);
    env.heroes[5].move_speed = 270.0f;
    ext.ability_lvl[0][0] = 4;
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_razor_cast(&env, &ext, 0, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Razor Q cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 138.75f),
          "Razor Q rank4 max 185 magic = 138.75 df");
    const D2Modifier *ps = find_mod(&ext, 5, D2_MOD_RAZOR_PLASMA_SLOW);
    CHECK(ps && nearf(ps->duration, 1.5f) && nearf(ps->delta_ms_pct, -0.40f),
          "Razor Q edge slow -40% for 1.5s");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(270.0f * (1.0f + agg.ms_pct), 162.0f),
          "Razor Q edge slow MS 270 -> 162");
    const D2Thinker *pf = find_thinker(&ext, D2_FX_RAZOR_PLASMA_FIELD);
    CHECK(pf != 0, "Razor Q spawns contracting D2Thinker");
    if (pf) {
        CHECK(nearf(pf->radius, 700.0f) && nearf(pf->delay, 2.2f),
              "Razor Q 700 radius, contraction delay 2.2s");
        CHECK(nearf(pf->dmg, 185.0f) && pf->dmg_type == D2_DMG_MAGICAL,
              "Razor Q contracting hit 185 magic");
        CHECK(nearf(pf->apply_ms_pct, -0.40f) && nearf(pf->apply_mod_dur, 1.5f),
              "Razor Q thinker slow -40% for 1.5s");
    }
    /* Inner target at 200u scales damage and slow */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 15, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 200.0f, 0.0f);
    ext.ability_lvl[0][0] = 4;
    hp0 = env.heroes[5].hp;
    d2_hero_razor_cast(&env, &ext, 0, 0, 0, 0.0f, 0.0f, -1);
    float exp_q = (50.0f + (185.0f - 50.0f) * (200.0f / 700.0f)) * 0.75f;
    CHECK(nearf(hp0 - env.heroes[5].hp, exp_q, 1e-2f),
          "Razor Q distance scaling at 200u");
    ps = find_mod(&ext, 5, D2_MOD_RAZOR_PLASMA_SLOW);
    float exp_slow = (5.0f + (40.0f - 5.0f) * (200.0f / 700.0f)) * 0.01f;
    CHECK(ps && nearf(ps->delta_ms_pct, -exp_slow, 1e-3f),
          "Razor Q slow scales with distance");

    /* W Static Link rank 4: +24 damage caster / -24 target for 18s */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 15, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 500.0f, 0.0f);
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_razor_cast(&env, &ext, 0, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Razor W cast succeeds");
    const D2Modifier *lb = find_mod(&ext, 0, D2_MOD_RAZOR_STATIC_LINK_BUFF);
    const D2Modifier *ld = find_mod(&ext, 5, D2_MOD_RAZOR_STATIC_LINK_DEBUFF);
    CHECK(lb && nearf(lb->duration, 18.0f) && nearf(lb->delta_dmg, 24.0f),
          "Razor W buff +24 dmg for 18s");
    CHECK(ld && nearf(ld->duration, 18.0f) && nearf(ld->delta_dmg, -24.0f),
          "Razor W debuff -24 dmg for 18s");
    agg = d2_mod_aggregate(&ext.mods[0]);
    D2ModAggStats tagg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(agg.dmg, 24.0f) && nearf(tagg.dmg, -24.0f),
          "Razor W aggregate drain +24 / -24");
    CHECK(nearf(d2_hero_razor_static_link_drain_rate(&env, &ext, 0), 24.0f),
          "Razor W drain rate helper = 24");

    /* E Storm Surge rank 4: +1% MS/lvl (lvl30 = 30%), 280 -> 364 */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 15, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 200.0f, 0.0f);
    env.heroes[0].move_speed = 280.0f;
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_razor_cast(&env, &ext, 0, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Razor E passive cast succeeds");
    const D2Modifier *ss = find_mod(&ext, 0, D2_MOD_RAZOR_STORM_SURGE);
    CHECK(ss && nearf(ss->delta_ms_pct, 0.30f), "Razor E lvl30 +30% MS");
    agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(280.0f * (1.0f + agg.ms_pct), 364.0f),
          "Razor E MS 280 -> 364 (live)");
    CHECK(nearf(d2_hero_razor_storm_surge_ms_pct(&env, 0), 0.30f),
          "Razor E MS passive helper = 30%");
    /* Retaliatory zap helper: 170 magic -> 127.5 df, up to 3 targets, slow 40% */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 15, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 150.0f, 0.0f);
    setup_enemy(&env, 6, 300.0f, 0.0f);
    setup_enemy(&env, 7, 1200.0f, 0.0f);
    ext.ability_lvl[0][2] = 4;
    hp0 = env.heroes[5].hp;
    float h6 = env.heroes[6].hp;
    int hits = d2_hero_razor_storm_surge_zap(&env, &ext, 0, 5, 1);
    CHECK(hits == 2, "Razor E zap strikes 2 enemies within 700u");
    CHECK(nearf(hp0 - env.heroes[5].hp, 127.5f) &&
          nearf(h6 - env.heroes[6].hp, 127.5f),
          "Razor E rank4 zap 170 magic = 127.5 df each");
    CHECK(nearf(env.heroes[7].hp, 5620.0f), "Razor E zap excludes far enemy");
    const D2Modifier *zs = find_mod(&ext, 5, D2_MOD_RAZOR_STORM_SURGE_SLOW);
    CHECK(zs && nearf(zs->duration, 1.0f) && nearf(zs->delta_ms_pct, -0.40f),
          "Razor E zap slow -40% for 1s");

    /* R Eye of the Storm rank 3: 0.5s strikes, 90 physical, stacking -1 armor */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 15, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 200.0f, 0.0f);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_razor_cast(&env, &ext, 0, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Razor R cast succeeds");
    const D2Modifier *eye = find_mod(&ext, 0, D2_MOD_RAZOR_EYE);
    CHECK(eye && nearf(eye->duration, 30.0f), "Razor R self eye lasts 30s");
    const D2Thinker *eot = find_thinker(&ext, D2_FX_RAZOR_EYE_OF_THE_STORM);
    CHECK(eot != 0, "Razor R spawns D2Thinker");
    if (eot) {
        CHECK(nearf(eot->radius, 500.0f) && nearf(eot->duration, 30.0f),
              "Razor R 500 radius for 30s");
        CHECK(nearf(eot->interval, 0.5f), "Razor R rank3 strike interval 0.5s");
        CHECK(nearf(eot->dmg, 90.0f) && eot->dmg_type == D2_DMG_PHYSICAL,
              "Razor R strikes 90 physical");
    }
    float ehp = env.heroes[5].hp;
    int hit1 = d2_hero_razor_eye_of_the_storm_strike(&env, &ext, 0);
    CHECK(hit1 == 1, "Razor R strike helper hits lowest-hp enemy");
    CHECK(nearf(ehp - env.heroes[5].hp, 95.093f, 0.01f),
          "Razor R strike 1: 90 * armor(-1) = 95.09 (live)");
    const D2Modifier *am = find_mod(&ext, 5, D2_MOD_RAZOR_EYE_ARMOR);
    CHECK(am && am->stacks == 1 && nearf(am->delta_armor, -1.0f),
          "Razor R first strike adds -1 armor stack");
    ehp = env.heroes[5].hp;
    d2_hero_razor_eye_of_the_storm_strike(&env, &ext, 0);
    CHECK(nearf(ehp - env.heroes[5].hp, 99.643f, 0.01f),
          "Razor R strike 2 at -2 armor = 99.64 (live)");
    am = find_mod(&ext, 5, D2_MOD_RAZOR_EYE_ARMOR);
    CHECK(am && am->stacks == 2, "Razor R stacks to -2 armor");
    ehp = env.heroes[5].hp;
    d2_hero_razor_eye_of_the_storm_strike(&env, &ext, 0);
    CHECK(nearf(ehp - env.heroes[5].hp, 103.729f, 0.01f),
          "Razor R strike 3 at -3 armor = 103.73 (live)");
}

/* ===================== Death Prophet (43) ===================== */
static void test_death_prophet() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Crypt Swarm rank 4: 325 magic -> 243.75 df, speed 1100, range 900 */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 43, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 500.0f, 0.0f);
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_death_prophet_cast(&env, &ext, 0, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "DP Q cast succeeds");
    const D2LinearWave *cs = find_wave(&ext, D2_FX_DP_CRYPT_SWARM);
    CHECK(cs != 0, "DP Q spawns D2LinearWave");
    if (cs) {
        CHECK(nearf(cs->dmg, 325.0f), "DP Q rank4 raw = 325");
        CHECK(cs->dmg_type == D2_DMG_MAGICAL && cs->pierces_bkb == 0,
              "DP Q magical non-piercing");
        CHECK(nearf(cs->max_dist, 900.0f) && nearf(cs->vx, 1100.0f, 1e-2f),
              "DP Q range 900 / speed 1100");
        CHECK(nearf(cs->start_radius, 110.0f) && nearf(cs->end_radius, 300.0f),
              "DP Q radius 110 -> 300");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, cs->dmg,
                                             cs->dmg_type, cs->pierces_bkb);
        CHECK(nearf(dealt, 243.75f), "DP Q rank4 vs 25% MR = 243.75 (live)");
    }

    /* W Silence rank 4: 450 AoE, 5s SILENCE, 0 dmg */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 43, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 500.0f, 0.0f);
    setup_enemy(&env, 6, 1100.0f, 0.0f);
    setup_enemy(&env, 7, 200.0f, 0.0f);
    ext.ability_lvl[0][1] = 4;
    float hp5 = env.heroes[5].hp;
    ok = d2_hero_death_prophet_cast(&env, &ext, 0, 0, 1, 500.0f, 0.0f, -1);
    CHECK(ok == 1, "DP W cast succeeds");
    CHECK(nearf(env.heroes[5].silence_timer, 5.0f),
          "DP W rank4 silence 5.0s (live)");
    CHECK(nearf(env.heroes[7].silence_timer, 5.0f),
          "DP W 450 AoE includes enemy near target");
    CHECK(env.heroes[6].silence_timer == 0.0f,
          "DP W excluded enemy outside 450 radius");
    CHECK(nearf(env.heroes[5].hp, hp5), "DP W Silence deals no damage");
    const D2Modifier *sil = find_mod(&ext, 5, D2_MOD_DP_SILENCE);
    CHECK(sil && (sil->state_mask & D2_STATE_SILENCED) != 0u &&
          nearf(sil->duration, 5.0f), "DP W SILENCED modifier 5s");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK((agg.state_mask & D2_STATE_SILENCED) != 0u,
          "DP W aggregate has SILENCED state");

    /* E Spirit Siphon rank 4: 100 DPS (25/tick 0.25s), 25% heal, 20% slow 6s */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 43, 0.0f, 0.0f, 0.0f);
    env.heroes[0].max_hp = 2000.0f; env.heroes[0].hp = 1000.0f;
    setup_enemy(&env, 5, 450.0f, 0.0f);
    env.heroes[5].move_speed = 270.0f;
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_death_prophet_cast(&env, &ext, 0, 0, 2, 450.0f, 0.0f, 5);
    CHECK(ok == 1, "DP E cast succeeds");
    const D2Modifier *drain = find_mod(&ext, 5, D2_MOD_DP_SPIRIT_SIPHON);
    const D2Modifier *dheal = find_mod(&ext, 0, D2_MOD_DP_SPIRIT_SIPHON_HEAL);
    CHECK(drain && nearf(drain->duration, 6.0f) &&
          nearf(drain->tick_interval, 0.25f), "DP E 6s / 0.25s ticks");
    CHECK(drain && nearf(drain->dot_dmg, 25.0f) &&
          drain->dot_dmg_type == D2_DMG_MAGICAL,
          "DP E rank4 25 raw magic per tick (100 DPS)");
    CHECK(drain && nearf(drain->delta_ms_pct, -0.20f),
          "DP E applies 20% MS slow");
    CHECK(dheal && nearf(dheal->dot_dmg, -6.25f) &&
          nearf(dheal->tick_interval, 0.25f),
          "DP E self heal 6.25 per 0.25s tick (25%)");
    CHECK(nearf(env.heroes[5].slow_timer, 6.0f), "DP E slow lasts 6s");
    float pd = 0.0f, md = 0.0f, pud = 0.0f, heal = 0.0f;
    float thp = env.heroes[5].hp;
    float chp = env.heroes[0].hp;
    d2_mod_tick_bank(&ext.mods[5], 6.0f, &pd, &md, &pud, &heal);
    CHECK(nearf(md, 600.0f) && nearf(heal, 0.0f),
          "DP E 24 target ticks = 600 raw magic");
    float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, md, D2_DMG_MAGICAL, 0);
    CHECK(nearf(dealt, 450.0f), "DP E total target damage = 450 df (live)");
    d2_mod_tick_bank(&ext.mods[0], 6.0f, &pd, &md, &pud, &heal);
    CHECK(nearf(heal, 150.0f), "DP E 24 self heal ticks = 150");
    float healed = d2_hc_heal(&env, 0, heal);
    CHECK(nearf(healed, 150.0f) && nearf(env.heroes[0].hp, chp + 150.0f),
          "DP E heals 150 HP over 6s");
    CHECK(nearf(thp - env.heroes[5].hp, 450.0f),
          "DP E applied damage matches");

    /* R Exorcism rank 3: 700 radius, 0.25s ticks, 71 physical per spirit */
    reset_all(&env, &ext);
    setup_caster(&env, 0, 43, 0.0f, 0.0f, 0.0f);
    setup_enemy(&env, 5, 200.0f, 0.0f);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_death_prophet_cast(&env, &ext, 0, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "DP R cast succeeds");
    const D2Modifier *exo = find_mod(&ext, 0, D2_MOD_DP_EXORCISM);
    CHECK(exo && nearf(exo->duration, 40.0f), "DP R self marker lasts 40s");
    const D2Thinker *et = find_thinker(&ext, D2_FX_DP_EXORCISM);
    CHECK(et != 0, "DP R spawns D2Thinker");
    if (et) {
        CHECK(nearf(et->radius, 700.0f), "DP R radius 700");
        CHECK(nearf(et->interval, 0.25f), "DP R ghost spawn rate 0.25s");
        CHECK(nearf(et->duration, 40.0f), "DP R duration 40s");
        CHECK(nearf(et->dmg, 71.0f) && et->dmg_type == D2_DMG_PHYSICAL,
              "DP R rank3 71 physical per spirit");
        CHECK(nearf(d2_hc_mitigate_damage(et->dmg, et->dmg_type, 0.0f, 0.25f, 0, 0),
                    71.0f), "DP R physical hit on 0 armor = 71 (live avg)");
    }
}

int main() {
    test_dragon_knight();
    test_ursa();
    test_morphling();
    test_jakiro();
    test_razor();
    test_death_prophet();
    std::printf("wave2b heroes: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
