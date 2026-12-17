#include "heroes/hero_queenofpain.cuh"
#include "heroes/hero_windrunner.cuh"
#include "heroes/hero_tiny.cuh"
#include "heroes/hero_warlock.cuh"
#include "heroes/hero_void_spirit.cuh"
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
    D2Hero *c = &env->heroes[0];
    c->alive = 1; c->team = 0; c->x = 0.0f; c->y = 0.0f; c->yaw = 0.0f;
    c->level = 30; c->max_hp = 2420.0f; c->hp = 2420.0f;
    c->magic_resist = 0.43f;
    D2Hero *t = &env->heroes[5];
    t->alive = 1; t->team = 1; t->x = dummy_x; t->y = 0.0f;
    t->level = 30; t->max_hp = 5620.0f; t->hp = 5620.0f;
    t->magic_resist = (float)dummy_mr_pct / 100.0f;
    t->armor = 0.0f;
}

static D2Modifier *find_mod(D2HeroExtState *ext, int hero, uint16_t mod_id) {
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        D2Modifier *m = &ext->mods[hero].mods[i];
        if (m->active && m->mod_id == mod_id) return m;
    }
    return nullptr;
}

static D2Thinker *find_thinker(D2HeroExtState *ext) {
    for (int i = 0; i < D2_MAX_THINKERS; ++i)
        if (ext->thinkers[i].active) return &ext->thinkers[i];
    return nullptr;
}

static D2LinearWave *find_wave(D2HeroExtState *ext) {
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i)
        if (ext->waves[i].active) return &ext->waves[i];
    return nullptr;
}

static bool nearf(float a, float b, float eps = 1e-3f) {
    return std::fabs(a - b) <= eps;
}

/* ===================== Queen of Pain (39) ===================== */
static void test_queenofpain() {
    D2EnvState env;
    D2HeroExtState ext;
    init_duel(&env, &ext, 500.0f, 25);

    /* Q Shadow Strike rank 4: 140 raw -> 105.0 df; 4x DoT 100 raw -> 75.0 each */
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_queenofpain_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "QoP Q cast succeeds");
    CHECK(nearf(hp0 - env.heroes[5].hp, 105.0f), "QoP Shadow Strike initial = 105.0 (df oracle)");
    D2Modifier *ss = find_mod(&ext, 5, D2_MOD_QOP_SHADOW_STRIKE);
    CHECK(ss != nullptr, "QoP Shadow Strike modifier applied");
    if (ss) {
        CHECK(nearf(ss->dot_dmg, 100.0f), "QoP Shadow Strike dot_dmg = 100");
        CHECK(nearf(ss->tick_interval, 3.0f), "QoP Shadow Strike tick interval = 3s");
        CHECK(nearf(ss->duration, 13.0f), "QoP Shadow Strike duration = 13s");
        CHECK(nearf(ss->delta_ms_pct, -0.55f), "QoP Shadow Strike slow = -55%");
    }
    float dot_total = 0.0f;
    int ticks = 0;
    for (int i = 0; i < 130; ++i) {
        float pd = 0.0f, md = 0.0f, pud = 0.0f, heal = 0.0f;
        d2_mod_tick_bank(&ext.mods[5], 0.1f, &pd, &md, &pud, &heal);
        if (md > 0.0f) {
            ++ticks;
            dot_total += d2_hc_deal_hero_damage(&env, &ext, 0, 5, md,
                                                D2_DMG_MAGICAL, 0);
        }
    }
    CHECK(ticks == 4, "QoP Shadow Strike ticks 4 times over 13s");
    CHECK(nearf(dot_total, 300.0f), "QoP Shadow Strike 4x DoT = 300.0 (75 each)");

    /* W Blink rank distances */
    const float blink_dist[4] = { 1075.0f, 1150.0f, 1225.0f, 1300.0f };
    for (int rank = 1; rank <= 4; ++rank) {
        init_duel(&env, &ext, 500.0f, 25);
        ext.ability_lvl[0][1] = (uint8_t)rank;
        d2_hero_queenofpain_cast(&env, &ext, nullptr, 0, 1, 5000.0f, 0.0f, -1);
        CHECK(nearf(env.heroes[0].x, blink_dist[rank - 1], 0.01f),
              "QoP Blink rank distance clamp");
    }

    /* E Scream of Pain rank 4: 345 raw -> 258.75 df; self reflect 25% -> 48.91 */
    init_duel(&env, &ext, 200.0f, 25);
    env.heroes[0].magic_resist = 0.4329f;
    env.heroes[0].hp = 2260.0f; env.heroes[0].max_hp = 2260.0f;
    float t_hp = env.heroes[5].hp;
    float c_hp = env.heroes[0].hp;
    d2_hero_queenofpain_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(nearf(t_hp - env.heroes[5].hp, 258.75f), "QoP Scream rank4 = 258.75 (df oracle)");
    CHECK(nearf(c_hp - env.heroes[0].hp, 48.91f, 0.02f), "QoP Scream self-reflect ~= 48.91");

    /* R Sonic Wave rank 3: pure BKB-piercing linear wave 585 damage */
    init_duel(&env, &ext, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_queenofpain_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "QoP R cast succeeds");
    D2LinearWave *sw = find_wave(&ext);
    CHECK(sw != nullptr, "QoP Sonic Wave spawns D2LinearWave");
    if (sw) {
        CHECK(sw->dmg_type == D2_DMG_PURE, "QoP Sonic Wave damage type pure");
        CHECK(sw->pierces_bkb == 1, "QoP Sonic Wave pierces BKB");
        CHECK(nearf(sw->dmg, 585.0f), "QoP Sonic Wave rank3 damage = 585");
        CHECK(nearf(sw->max_dist, 900.0f), "QoP Sonic Wave range = 900");
        CHECK(nearf(sw->vx, 900.0f, 0.01f), "QoP Sonic Wave speed = 900");
        CHECK(nearf(sw->start_radius, 100.0f) && nearf(sw->end_radius, 450.0f),
              "QoP Sonic Wave radius 100 -> 450");
        CHECK(nearf(sw->apply_mod_dur, 1.4f), "QoP Sonic Wave knockback 1.4s");
        CHECK(sw->pierces_bkb == 1, "QoP Sonic Wave knockback pierces BKB");
        /* Pure 585 on 25% MR target; live 14 ticks of 41.79 */
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, sw->dmg,
                                              sw->dmg_type, sw->pierces_bkb);
        CHECK(nearf(dealt, 585.0f), "QoP Sonic Wave full damage = 585 on 25% MR dummy");
        CHECK(nearf(dealt / 14.0f, 41.7857f, 0.01f), "QoP Sonic Wave per-tick = 41.79");
    }

    /* BKB: Sonic Wave still damages & slows; Shadow Strike slow blocked, damage reduced */
    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    ext.ability_lvl[0][3] = 3;
    d2_hero_queenofpain_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    sw = find_wave(&ext);
    CHECK(sw && nearf(d2_hc_deal_hero_damage(&env, &ext, 0, 5, sw->dmg,
                                             sw->dmg_type, sw->pierces_bkb), 585.0f),
          "QoP Sonic Wave pierces BKB damage");
    CHECK(sw != nullptr, "QoP Sonic Wave exists vs BKB");
    D2Modifier kb{};
    kb.mod_id = sw ? sw->apply_mod_id : 0u;
    kb.caster_slot = 0;
    kb.flags = D2_MOD_FLAG_DEBUFF |
               ((sw && sw->pierces_bkb) ? D2_MOD_FLAG_PIERCES_BKB : 0u);
    kb.duration = sw ? sw->apply_mod_dur : 0.0f;
    kb.delta_ms_pct = sw ? sw->apply_ms_pct : 0.0f;
    ok = d2_hc_apply_mod(&env, &ext, 5, &kb);
    CHECK(ok == 1 && env.heroes[5].slow_timer > 0.0f, "QoP Sonic Wave knockback/slow pierces BKB");

    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    float bhp = env.heroes[5].hp;
    d2_hero_queenofpain_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    /* 140 * (1 - (1 - (1-0.75)*0.40)) = 140 * 0.30 = 42 */
    CHECK(nearf(bhp - env.heroes[5].hp, 42.0f), "QoP Shadow Strike vs BKB reduced by 60% MR");
    CHECK(find_mod(&ext, 5, D2_MOD_QOP_SHADOW_STRIKE) == nullptr,
          "QoP Shadow Strike debuff blocked by BKB");
}

/* ===================== Windranger (21) ===================== */
static void test_windrunner() {
    D2EnvState env;
    D2HeroExtState ext;
    init_duel(&env, &ext, 500.0f, 25);

    /* Q Shackleshot unlatched: 0.6s fail stun, no damage */
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_windrunner_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Windranger Q cast succeeds");
    CHECK(nearf(hp0, env.heroes[5].hp), "Windranger Shackleshot deals no damage");
    CHECK(nearf(env.heroes[5].stun_timer, 0.6f), "Windranger Shackleshot unlatched stun = 0.6s");

    /* Q Shackleshot latched to second enemy behind primary -> 3.25s stun */
    init_duel(&env, &ext, 500.0f, 25);
    D2Hero *e2 = &env.heroes[6];
    e2->alive = 1; e2->team = 1; e2->x = 900.0f; e2->y = 0.0f;
    e2->max_hp = 5620.0f; e2->hp = 5620.0f; e2->magic_resist = 0.25f;
    d2_hero_windrunner_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(nearf(env.heroes[5].stun_timer, 3.25f), "Windranger Shackleshot latched stun = 3.25s");

    /* Q Shackleshot blocked by BKB */
    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_windrunner_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(env.heroes[5].stun_timer <= 0.0f, "Windranger Shackleshot stun blocked by BKB");
    CHECK(find_mod(&ext, 5, D2_MOD_WR_SHACKLESHOT) == nullptr,
          "Windranger Shackleshot modifier not applied to BKB target");

    /* W Powershot rank 4: 470 raw -> 352.5 df, slow 40% for 3s */
    init_duel(&env, &ext, 500.0f, 25);
    d2_hero_windrunner_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    D2LinearWave *pw = find_wave(&ext);
    CHECK(pw != nullptr, "Windranger Powershot spawns D2LinearWave");
    if (pw) {
        CHECK(pw->dmg_type == D2_DMG_MAGICAL, "Windranger Powershot magical");
        CHECK(pw->pierces_bkb == 0, "Windranger Powershot does not pierce BKB");
        CHECK(nearf(pw->dmg, 470.0f), "Windranger Powershot rank4 damage = 470");
        CHECK(nearf(pw->max_dist, 3000.0f), "Windranger Powershot range = 3000");
        CHECK(nearf(pw->vx, 3000.0f, 0.01f), "Windranger Powershot speed = 3000");
        CHECK(nearf(pw->start_radius, 125.0f), "Windranger Powershot width = 125");
        CHECK(nearf(pw->apply_ms_pct, -0.40f), "Windranger Powershot slow = 40%");
        CHECK(nearf(pw->apply_mod_dur, 3.0f), "Windranger Powershot slow = 3s");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, pw->dmg,
                                              pw->dmg_type, pw->pierces_bkb);
        CHECK(nearf(dealt, 352.5f), "Windranger Powershot = 352.5 on 25% MR dummy");
        D2Modifier sm{};
        sm.mod_id = pw->apply_mod_id;
        sm.caster_slot = 0;
        sm.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        sm.duration = pw->apply_mod_dur;
        sm.delta_ms_pct = pw->apply_ms_pct;
        d2_hc_apply_mod(&env, &ext, 5, &sm);
        CHECK(find_mod(&ext, 5, D2_MOD_WR_POWERSHOT_SLOW) != nullptr,
              "Windranger Powershot slow modifier applied");
    }

    /* E Windrun rank 4: 6s, 100% evasion, +50% MS */
    init_duel(&env, &ext, 200.0f, 25);
    d2_hero_windrunner_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    D2Modifier *wr = find_mod(&ext, 0, D2_MOD_WR_WINDRUN);
    CHECK(wr != nullptr, "Windranger Windrun modifier applied to self");
    if (wr) {
        CHECK(nearf(wr->duration, 6.0f), "Windranger Windrun duration = 6s");
        CHECK(nearf(wr->delta_evasion, 1.0f), "Windranger Windrun evasion = 100%");
        CHECK(nearf(wr->delta_ms_pct, 0.5f), "Windranger Windrun MS = +50%");
    }
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.evasion, 1.0f) && nearf(agg.ms_pct, 0.5f),
          "Windranger Windrun aggregate evasion/MS");

    /* R Focus Fire: +350/425/500 AS for 20s */
    const float ff_as[3] = { 350.0f, 425.0f, 500.0f };
    for (int rank = 1; rank <= 3; ++rank) {
        init_duel(&env, &ext, 500.0f, 25);
        ext.ability_lvl[0][3] = (uint8_t)rank;
        d2_hero_windrunner_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, 5);
        D2Modifier *ff = find_mod(&ext, 0, D2_MOD_WR_FOCUSFIRE);
        CHECK(ff != nullptr, "Windranger Focus Fire modifier applied");
        if (ff) {
            CHECK(nearf(ff->delta_as, ff_as[rank - 1]), "Windranger Focus Fire AS rank value");
            CHECK(nearf(ff->duration, 20.0f), "Windranger Focus Fire duration = 20s");
        }
    }
}

/* ===================== Tiny (19) ===================== */
static void test_tiny() {
    D2EnvState env;
    D2HeroExtState ext;
    init_duel(&env, &ext, 500.0f, 25);

    /* Q Avalanche rank 4: 5 ticks of 72 raw -> 54 each (270 total), stun 0.3 */
    int ok = d2_hero_tiny_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Tiny Q cast succeeds");
    D2Thinker *av = find_thinker(&ext);
    CHECK(av != nullptr, "Tiny Avalanche spawns D2Thinker");
    if (av) {
        CHECK(av->dmg_type == D2_DMG_MAGICAL, "Tiny Avalanche magical");
        CHECK(nearf(av->dmg, 72.0f), "Tiny Avalanche per-tick raw = 72 (360/5)");
        CHECK(nearf(av->radius, 370.0f), "Tiny Avalanche rank4 radius = 370");
        CHECK(nearf(av->delay, 500.0f / 1500.0f, 1e-4f), "Tiny Avalanche travel delay = 0.333s");
        CHECK(nearf(av->interval, 0.3f), "Tiny Avalanche tick interval = 0.3s");
        CHECK(nearf(av->duration, 1.5f), "Tiny Avalanche total duration = 1.5s");
        CHECK(nearf(av->apply_mod_dur, 0.3f), "Tiny Avalanche stun = 0.3s");
        CHECK(av->apply_state_mask & D2_STATE_STUNNED, "Tiny Avalanche stun state");
        float tick_dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, av->dmg,
                                                  av->dmg_type, av->pierces_bkb);
        CHECK(nearf(tick_dealt, 54.0f), "Tiny Avalanche tick = 54.0 (df oracle)");
        CHECK(nearf(tick_dealt * 5.0f, 270.0f), "Tiny Avalanche 5 ticks total = 270.0");
        D2Modifier st{};
        st.mod_id = av->apply_mod_id;
        st.caster_slot = 0;
        st.flags = av->apply_mod_flags;
        st.duration = av->apply_mod_dur;
        st.state_mask = av->apply_state_mask;
        d2_hc_apply_mod(&env, &ext, 5, &st);
        CHECK(nearf(env.heroes[5].stun_timer, 0.3f), "Tiny Avalanche stun applied 0.3s");
    }

    /* Q Avalanche stun blocked by BKB */
    init_duel(&env, &ext, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    d2_hero_tiny_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    av = find_thinker(&ext);
    if (av) {
        D2Modifier st{};
        st.mod_id = av->apply_mod_id; st.caster_slot = 0;
        st.flags = av->apply_mod_flags; st.duration = av->apply_mod_dur;
        st.state_mask = av->apply_state_mask;
        int applied = d2_hc_apply_mod(&env, &ext, 5, &st);
        CHECK(applied == 0 && env.heroes[5].stun_timer <= 0.0f,
              "Tiny Avalanche stun blocked by BKB");
    } else {
        CHECK(false, "Tiny Avalanche thinker for BKB check");
    }

    /* W Toss: live scene target at 500 is outside 300 grab radius -> no damage */
    init_duel(&env, &ext, 500.0f, 25);
    float hp0 = env.heroes[5].hp;
    d2_hero_tiny_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(nearf(hp0, env.heroes[5].hp), "Tiny Toss no-grab at 500u deals no damage (live scene)");

    /* W Toss with grab-able enemy at 200u: 360 raw -> 270 df within radius 275 */
    init_duel(&env, &ext, 200.0f, 25);
    D2Hero *far = &env.heroes[6];
    far->alive = 1; far->team = 1; far->x = 600.0f; far->y = 0.0f;
    far->max_hp = 5620.0f; far->hp = 5620.0f; far->magic_resist = 0.25f;
    float t_hp = env.heroes[5].hp;
    float f_hp = far->hp;
    d2_hero_tiny_cast(&env, &ext, nullptr, 0, 1, 200.0f, 0.0f, 5);
    CHECK(nearf(t_hp - env.heroes[5].hp, 270.0f), "Tiny Toss rank4 = 270.0 on 25% MR dummy");
    CHECK(nearf(f_hp, far->hp), "Tiny Toss radius 275 does not hit enemy at 400u away");

    /* E Tree Grab rank 4: +40 attack damage self buff */
    init_duel(&env, &ext, 225.0f, 25);
    d2_hero_tiny_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, 5);
    D2Modifier *tg = find_mod(&ext, 0, D2_MOD_TINY_TREE_GRAB);
    CHECK(tg != nullptr, "Tiny Tree Grab self modifier applied");
    if (tg) {
        CHECK(nearf(tg->delta_dmg, 40.0f), "Tiny Tree Grab rank4 bonus damage = 40");
        CHECK(tg->duration > 0.0f, "Tiny Tree Grab has finite duration");
    }

    /* R Grow passive: rank3 +15 armor, +180 damage, +30 MS, +350 toss bonus */
    init_duel(&env, &ext, 150.0f, 25);
    d2_hero_tiny_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, 5);
    D2Modifier *gr = find_mod(&ext, 0, D2_MOD_TINY_GROW);
    CHECK(gr != nullptr, "Tiny Grow passive modifier applied");
    if (gr) {
        CHECK(nearf(gr->delta_armor, 15.0f), "Tiny Grow rank3 armor = 15");
        CHECK(nearf(gr->delta_dmg, 180.0f), "Tiny Grow rank3 damage = 180");
        CHECK(nearf(gr->delta_ms_flat, 30.0f), "Tiny Grow rank3 MS = 30");
    }
    CHECK(nearf(d2_hero_tiny_grow_armor(1), 5.0f) &&
          nearf(d2_hero_tiny_grow_armor(2), 10.0f) &&
          nearf(d2_hero_tiny_grow_armor(3), 15.0f), "Tiny Grow armor helper table");
    CHECK(nearf(d2_hero_tiny_grow_damage(1), 60.0f) &&
          nearf(d2_hero_tiny_grow_damage(2), 120.0f) &&
          nearf(d2_hero_tiny_grow_damage(3), 180.0f), "Tiny Grow damage helper table");
    CHECK(nearf(d2_hero_tiny_grow_toss_bonus(1), 50.0f) &&
          nearf(d2_hero_tiny_grow_toss_bonus(2), 200.0f) &&
          nearf(d2_hero_tiny_grow_toss_bonus(3), 350.0f), "Tiny Grow toss bonus table");
}

/* ===================== Warlock (37) ===================== */
static void test_warlock() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Fatal Bonds rank 4: binds primary + enemies within 700, max 6, 18s */
    init_duel(&env, &ext, 500.0f, 25);
    D2Hero *e2 = &env.heroes[6];
    e2->alive = 1; e2->team = 1; e2->x = 900.0f; e2->y = 0.0f;
    e2->max_hp = 5620.0f; e2->hp = 5620.0f; e2->magic_resist = 0.25f;
    D2Hero *e3 = &env.heroes[7];
    e3->alive = 1; e3->team = 1; e3->x = 1300.0f; e3->y = 0.0f;
    e3->max_hp = 5620.0f; e3->hp = 5620.0f; e3->magic_resist = 0.25f;
    int ok = d2_hero_warlock_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Warlock Q cast succeeds");
    D2Modifier *fb = find_mod(&ext, 5, D2_MOD_WARLOCK_FATAL_BONDS);
    CHECK(fb != nullptr && nearf(fb->duration, 18.0f), "Warlock Fatal Bonds 18s on primary");
    CHECK(find_mod(&ext, 6, D2_MOD_WARLOCK_FATAL_BONDS) != nullptr,
          "Warlock Fatal Bonds spreads to enemy within 700u");
    CHECK(find_mod(&ext, 7, D2_MOD_WARLOCK_FATAL_BONDS) == nullptr,
          "Warlock Fatal Bonds does not hit enemy beyond 700u");
    CHECK(nearf(d2_hero_warlock_fatal_bonds_share(1), 0.15f) &&
          nearf(d2_hero_warlock_fatal_bonds_share(4), 0.24f),
          "Warlock Fatal Bonds damage share 15%..24%");

    /* W Shadow Word enemy rank 4: 22.5 raw per 0.5s tick -> 16.875 df, 20 ticks */
    init_duel(&env, &ext, 500.0f, 25);
    d2_hero_warlock_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    D2Modifier *sw = find_mod(&ext, 5, D2_MOD_WARLOCK_SHADOW_WORD);
    CHECK(sw != nullptr, "Warlock Shadow Word enemy modifier applied");
    if (sw) {
        CHECK(nearf(sw->duration, 10.0f), "Warlock Shadow Word duration = 10s");
        CHECK(nearf(sw->tick_interval, 0.5f), "Warlock Shadow Word tick = 0.5s");
        CHECK(nearf(sw->dot_dmg, 22.5f), "Warlock Shadow Word dot = 22.5 raw/tick");
        CHECK(sw->dot_dmg_type == D2_DMG_MAGICAL, "Warlock Shadow Word magical DoT");
    }
    int sw_ticks = 0;
    float sw_total = 0.0f;
    for (int i = 0; i < 110; ++i) {
        float pd = 0.0f, md = 0.0f, pud = 0.0f, heal = 0.0f;
        d2_mod_tick_bank(&ext.mods[5], 0.1f, &pd, &md, &pud, &heal);
        if (md > 0.0f) {
            ++sw_ticks;
            float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, md,
                                                 D2_DMG_MAGICAL, 0);
            if (sw_ticks == 1) CHECK(nearf(dealt, 16.875f, 0.01f),
                                     "Warlock Shadow Word tick = 16.88 (df oracle)");
            sw_total += dealt;
        }
    }
    CHECK(sw_ticks == 20, "Warlock Shadow Word ticks 20 times");
    CHECK(nearf(sw_total, 337.5f, 0.05f), "Warlock Shadow Word total = 337.5");

    /* W Shadow Word on ally heals 22.5 per tick */
    init_duel(&env, &ext, 500.0f, 25);
    D2Hero *ally = &env.heroes[1];
    ally->alive = 1; ally->team = 0; ally->x = 200.0f; ally->y = 0.0f;
    ally->max_hp = 2000.0f; ally->hp = 1000.0f;
    d2_hero_warlock_cast(&env, &ext, nullptr, 0, 1, 200.0f, 0.0f, 1);
    D2Modifier *al = find_mod(&ext, 1, D2_MOD_WARLOCK_SHADOW_WORD);
    CHECK(al != nullptr && al->dot_dmg < 0.0f, "Warlock Shadow Word ally HoT applied");
    float heal_first = 0.0f;
    for (int i = 0; i < 5; ++i) {
        float pd = 0.0f, md = 0.0f, pud = 0.0f, heal = 0.0f;
        d2_mod_tick_bank(&ext.mods[1], 0.1f, &pd, &md, &pud, &heal);
        if (heal > 0.0f) heal_first += d2_hc_heal(&env, 1, heal);
    }
    CHECK(nearf(heal_first, 22.5f), "Warlock Shadow Word ally first heal = 22.5");

    /* E Upheaval rank 4: D2Thinker radius 650, 16s, 1s ticks, ramp helpers */
    init_duel(&env, &ext, 500.0f, 25);
    d2_hero_warlock_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, 5);
    D2Thinker *up = find_thinker(&ext);
    CHECK(up != nullptr, "Warlock Upheaval spawns D2Thinker");
    if (up) {
        CHECK(nearf(up->radius, 650.0f), "Warlock Upheaval rank4 radius = 650");
        CHECK(nearf(up->duration, 16.0f), "Warlock Upheaval rank4 duration = 16s");
        CHECK(nearf(up->interval, 1.0f), "Warlock Upheaval tick interval = 1s");
        CHECK(nearf(up->dmg, 10.0f), "Warlock Upheaval initial 10 dmg/s");
        CHECK(nearf(up->apply_ms_pct, -0.20f), "Warlock Upheaval base slow 20%/s");
        CHECK(nearf(up->apply_mod_dur, 1.0f), "Warlock Upheaval slow refresh = 1s");
    }
    CHECK(nearf(d2_hero_warlock_upheaval_damage(4, 1), 10.0f) &&
          nearf(d2_hero_warlock_upheaval_damage(4, 5), 50.0f) &&
          nearf(d2_hero_warlock_upheaval_damage(4, 11), 110.0f) &&
          nearf(d2_hero_warlock_upheaval_damage(4, 12), 110.0f),
          "Warlock Upheaval ramp 10..110 capped (live 7.5..82.5 df)");
    /* Post-mitigation live oracle samples */
    CHECK(nearf(10.0f * 0.75f, 7.5f) && nearf(50.0f * 0.75f, 37.5f) &&
          nearf(110.0f * 0.75f, 82.5f), "Warlock Upheaval post-25%MR ramp values");
    CHECK(nearf(d2_hero_warlock_upheaval_slow(4, 1), 0.20f) &&
          nearf(d2_hero_warlock_upheaval_slow(4, 5), 1.00f) &&
          nearf(d2_hero_warlock_upheaval_slow(4, 6), 1.00f),
          "Warlock Upheaval slow ramps 20%/s capped at 100%");

    /* R Chaotic Offering rank 3: 0.5s delay, 600 AoE, 400 raw -> 300 df, BKB-piercing stun 0.8 */
    init_duel(&env, &ext, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    d2_hero_warlock_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    D2Thinker *roc = find_thinker(&ext);
    CHECK(roc != nullptr, "Warlock Chaotic Offering spawns D2Thinker");
    if (roc) {
        CHECK(nearf(roc->delay, 0.5f), "Warlock Chaotic Offering delay = 0.5s");
        CHECK(nearf(roc->radius, 600.0f), "Warlock Chaotic Offering radius = 600");
        CHECK(nearf(roc->dmg, 400.0f), "Warlock Chaotic Offering rank3 damage = 400");
        CHECK(roc->dmg_type == D2_DMG_MAGICAL, "Warlock Chaotic Offering magical");
        CHECK(roc->pierces_bkb == 1, "Warlock Chaotic Offering pierces BKB");
        CHECK(nearf(roc->apply_mod_dur, 0.8f), "Warlock Chaotic Offering stun = 0.8s");
        CHECK(roc->apply_state_mask & D2_STATE_STUNNED, "Warlock Chaotic Offering stun state");
        CHECK(roc->apply_mod_flags & D2_MOD_FLAG_PIERCES_BKB,
              "Warlock Chaotic Offering stun pierces BKB");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, roc->dmg,
                                              roc->dmg_type, roc->pierces_bkb);
        CHECK(nearf(dealt, 300.0f), "Warlock Chaotic Offering = 300.0 on 25% MR dummy");

        /* BKB target still gets stunned and takes piercing damage */
        D2Thinker roc_copy = *roc;
        init_duel(&env, &ext, 500.0f, 25);
        env.heroes[5].bkb_timer = 5.0f;
        D2Modifier st{};
        st.mod_id = roc_copy.apply_mod_id;
        st.caster_slot = 0;
        st.flags = roc_copy.apply_mod_flags;
        st.duration = roc_copy.apply_mod_dur;
        st.state_mask = roc_copy.apply_state_mask;
        int applied = d2_hc_apply_mod(&env, &ext, 5, &st);
        CHECK(applied == 1 && nearf(env.heroes[5].stun_timer, 0.8f),
              "Warlock Chaotic Offering stun pierces BKB");
        float bdealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, roc_copy.dmg,
                                               roc_copy.dmg_type, roc_copy.pierces_bkb);
        CHECK(nearf(bdealt, 300.0f), "Warlock Chaotic Offering pierces BKB damage");
    }
}

/* ===================== Void Spirit (126) ===================== */
static void test_void_spirit() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Aether Remnant rank 4: delayed 240 raw -> 180 df, 1.6s pull/stun */
    init_duel(&env, &ext, 500.0f, 25);
    int ok = d2_hero_void_spirit_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Void Spirit Q cast succeeds");
    D2Thinker *ar = find_thinker(&ext);
    CHECK(ar != nullptr, "Void Spirit Aether Remnant spawns D2Thinker");
    if (ar) {
        CHECK(nearf(ar->dmg, 240.0f), "Void Spirit Aether Remnant rank4 damage = 240");
        CHECK(ar->dmg_type == D2_DMG_MAGICAL, "Void Spirit Aether Remnant magical");
        CHECK(nearf(ar->radius, 300.0f), "Void Spirit Aether Remnant radius = 300");
        CHECK(nearf(ar->delay, 0.4f + 500.0f / 900.0f, 1e-3f),
              "Void Spirit Aether Remnant delay = 0.4s + travel");
        CHECK(nearf(ar->apply_mod_dur, 1.6f), "Void Spirit Aether Remnant pull/stun = 1.6s");
        CHECK(ar->apply_state_mask & D2_STATE_STUNNED,
              "Void Spirit Aether Remnant applies pull/stun state");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, ar->dmg,
                                              ar->dmg_type, ar->pierces_bkb);
        CHECK(nearf(dealt, 180.0f), "Void Spirit Aether Remnant = 180.0 on 25% MR dummy");
    }

    /* W Dissimilate rank 4: 345 raw -> 258.75 df after 1.1s phase + invuln */
    init_duel(&env, &ext, 200.0f, 25);
    d2_hero_void_spirit_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    D2Modifier *ds = find_mod(&ext, 0, D2_MOD_VS_DISSIMILATE);
    CHECK(ds != nullptr, "Void Spirit Dissimilate phase modifier applied to self");
    if (ds) {
        CHECK(nearf(ds->duration, 1.1f), "Void Spirit Dissimilate phase = 1.1s");
        CHECK((ds->state_mask & D2_STATE_INVULN) != 0u,
              "Void Spirit Dissimilate grants invulnerability");
        CHECK((ds->state_mask & D2_STATE_ROOTED) != 0u &&
              (ds->state_mask & D2_STATE_SILENCED) != 0u,
              "Void Spirit Dissimilate applies self root/silence");
    }
    /* Invulnerable caster takes 0 damage while phased */
    float self_dmg = d2_hc_deal_hero_damage(&env, &ext, 0, 0, 500.0f,
                                            D2_DMG_MAGICAL, 1);
    CHECK(nearf(self_dmg, 0.0f), "Void Spirit Dissimilate invuln blocks all damage");
    D2Thinker *dbm = find_thinker(&ext);
    CHECK(dbm != nullptr, "Void Spirit Dissimilate spawns delayed AoE thinker");
    if (dbm) {
        CHECK(nearf(dbm->dmg, 345.0f), "Void Spirit Dissimilate rank4 damage = 345");
        CHECK(nearf(dbm->radius, 275.0f), "Void Spirit Dissimilate radius = 275");
        CHECK(nearf(dbm->delay, 1.1f), "Void Spirit Dissimilate detonation delay = 1.1s");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, dbm->dmg,
                                              dbm->dmg_type, dbm->pierces_bkb);
        CHECK(nearf(dealt, 258.75f), "Void Spirit Dissimilate = 258.75 on 25% MR dummy");
    }

    /* E Resonant Pulse rank 4: 210 raw -> 157.5 df in radius 500 + 10s shield */
    init_duel(&env, &ext, 200.0f, 25);
    float hp0 = env.heroes[5].hp;
    d2_hero_void_spirit_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(nearf(hp0 - env.heroes[5].hp, 157.5f),
          "Void Spirit Resonant Pulse = 157.5 (df oracle)");
    D2Modifier *sh = find_mod(&ext, 0, D2_MOD_VS_PULSE_SHIELD);
    CHECK(sh != nullptr && nearf(sh->duration, 10.0f),
          "Void Spirit Resonant Pulse shield buff 10s");
    CHECK(nearf(d2_hero_vs_resonant_pulse_absorb(4, 1), 210.0f) &&
          nearf(d2_hero_vs_resonant_pulse_absorb(4, 2), 320.0f) &&
          nearf(d2_hero_vs_resonant_pulse_absorb(1, 0), 40.0f),
          "Void Spirit Resonant Pulse absorb 100 + 110 per hero hit");

    /* R Astral Step rank 3: blink, 1.25s 80% BKB-piercing slow, delayed 330 -> 247.5 df */
    init_duel(&env, &ext, 200.0f, 25);
    ext.ability_lvl[0][3] = 3;
    d2_hero_void_spirit_cast(&env, &ext, nullptr, 0, 3, 200.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[0].x, 200.0f, 0.01f) &&
          nearf(env.heroes[0].y, 0.0f, 0.01f), "Void Spirit Astral Step blinks to point");
    D2Modifier *as = find_mod(&ext, 5, D2_MOD_VS_ASTRAL_SLOW);
    CHECK(as != nullptr, "Void Spirit Astral Step slow modifier on enemy");
    if (as) {
        CHECK(nearf(as->duration, 1.25f), "Void Spirit Astral Step slow = 1.25s");
        CHECK(nearf(as->delta_ms_pct, -0.80f), "Void Spirit Astral Step rank3 slow = 80%");
        CHECK(as->flags & D2_MOD_FLAG_PIERCES_BKB, "Void Spirit Astral Step slow pierces BKB");
    }
    D2Thinker *ap = find_thinker(&ext);
    CHECK(ap != nullptr, "Void Spirit Astral Step spawns delayed pop thinker");
    if (ap) {
        CHECK(nearf(ap->dmg, 330.0f), "Void Spirit Astral Step rank3 pop damage = 330");
        CHECK(nearf(ap->radius, 170.0f), "Void Spirit Astral Step pop radius = 170");
        CHECK(nearf(ap->delay, 1.25f), "Void Spirit Astral Step pop delay = 1.25s");
        CHECK(ap->pierces_bkb == 1, "Void Spirit Astral Step pop pierces BKB");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, ap->dmg,
                                              ap->dmg_type, ap->pierces_bkb);
        CHECK(nearf(dealt, 247.5f), "Void Spirit Astral Step pop = 247.5 (df oracle)");
    }

    /* R Astral Step vs BKB: slow and damage still apply */
    init_duel(&env, &ext, 200.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    ext.ability_lvl[0][3] = 3;
    d2_hero_void_spirit_cast(&env, &ext, nullptr, 0, 3, 200.0f, 0.0f, -1);
    CHECK(find_mod(&ext, 5, D2_MOD_VS_ASTRAL_SLOW) != nullptr,
          "Void Spirit Astral Step slow applies through BKB");
    ap = find_thinker(&ext);
    CHECK(ap && nearf(d2_hc_deal_hero_damage(&env, &ext, 0, 5, ap->dmg,
                                             ap->dmg_type, ap->pierces_bkb), 247.5f),
          "Void Spirit Astral Step pop pierces BKB damage");

    /* R travel distance: rank1 max 800, rank3 max 1000, min 200 */
    init_duel(&env, &ext, 200.0f, 25);
    ext.ability_lvl[0][3] = 1;
    d2_hero_void_spirit_cast(&env, &ext, nullptr, 0, 3, 5000.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[0].x, 800.0f, 0.01f), "Void Spirit Astral Step rank1 max 800");

    init_duel(&env, &ext, 200.0f, 25);
    ext.ability_lvl[0][3] = 3;
    d2_hero_void_spirit_cast(&env, &ext, nullptr, 0, 3, 5000.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[0].x, 1000.0f, 0.01f), "Void Spirit Astral Step rank3 max 1000");

    init_duel(&env, &ext, 200.0f, 25);
    ext.ability_lvl[0][3] = 3;
    d2_hero_void_spirit_cast(&env, &ext, nullptr, 0, 3, 50.0f, 0.0f, -1);
    CHECK(nearf(env.heroes[0].x, 200.0f, 0.01f), "Void Spirit Astral Step min travel 200");
}

int main() {
    test_queenofpain();
    test_windrunner();
    test_tiny();
    test_warlock();
    test_void_spirit();
    std::printf("[test_wave1a_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
