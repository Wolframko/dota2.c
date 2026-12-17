#include "heroes/hero_beastmaster.cuh"
#include "heroes/hero_shadow_demon.cuh"
#include "heroes/hero_lone_druid.cuh"
#include "heroes/hero_meepo.cuh"
#include "heroes/hero_treant.cuh"
#include "heroes/hero_ogre_magi.cuh"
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

static void init_duel_level(D2EnvState *env, D2HeroExtState *ext,
                            int32_t hero_id, float dummy_x, int dummy_mr_pct,
                            int hero_level) {
    std::memset(env, 0, sizeof(*env));
    std::memset(ext, 0, sizeof(*ext));
    env->rng_state = 0x1234567u;
    D2Hero *c = &env->heroes[0];
    c->alive = 1; c->team = 0; c->hero_id = hero_id;
    c->x = 0.0f; c->y = 0.0f; c->z = 0.0f; c->yaw = 0.0f;
    c->level = hero_level;
    c->max_hp = 2420.0f; c->hp = 2420.0f;
    c->max_mp = 1500.0f; c->mp = 1500.0f;
    c->move_speed = 300.0f; c->attack_range = 150.0f;
    c->magic_resist = 0.25f; c->armor = 0.0f;
    c->base_dmg = 150.0f;
    c->bat = 1.7f;

    D2Hero *t = &env->heroes[5];
    t->alive = 1; t->team = 1;
    t->x = dummy_x; t->y = 0.0f; t->z = 0.0f;
    t->level = 1; t->max_hp = 5620.0f; t->hp = 5620.0f;
    t->max_mp = 5000.0f; t->mp = 5000.0f;
    t->move_speed = 270.0f;
    t->magic_resist = (float)dummy_mr_pct / 100.0f;
    t->armor = 0.0f; t->base_dmg = 0.0f;
}

static void init_duel(D2EnvState *env, D2HeroExtState *ext, int32_t hero_id,
                      float dummy_x, int dummy_mr_pct) {
    init_duel_level(env, ext, hero_id, dummy_x, dummy_mr_pct, 30);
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
                     float hp = 1000.0f, float max_hp = 2000.0f) {
    D2Hero *a = &env->heroes[slot];
    a->alive = 1; a->team = 0; a->x = x; a->y = y;
    a->level = 30; a->max_hp = max_hp; a->hp = hp;
    a->max_mp = 1500.0f; a->mp = 1000.0f;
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

static D2Thinker *find_thinker_effect(D2HeroExtState *ext, uint16_t effect_id) {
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
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i) {
        const D2LinearWave *w = &ext->waves[i];
        if (w->active && w->effect_id == effect_id) ++n;
    }
    return n;
}

/* ===================== Beastmaster (38) ===================== */
static void test_beastmaster() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Wild Axes rank4: two 175u waves, 165 magic per hit, 2 amp stacks */
    init_duel(&env, &ext, 38, 500.0f, 25);
    ext.ability_lvl[0][0] = 4;
    float hp0 = env.heroes[5].hp;
    int ok = d2_hero_beastmaster_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, -1);
    CHECK(ok == 1, "Beastmaster Q cast succeeds");
    CHECK(count_waves(&ext, D2_FX_BEASTMASTER_WILD_AXES) == 2,
          "Beastmaster Wild Axes spawns 2 linear waves (2-hit)");
    D2LinearWave *w = find_wave(&ext, D2_FX_BEASTMASTER_WILD_AXES);
    CHECK(w != nullptr, "Beastmaster Wild Axes wave locatable");
    if (w) {
        CHECK(nearf(w->dmg, 165.0f) && w->dmg_type == D2_DMG_MAGICAL &&
              w->pierces_bkb == 0u,
              "Beastmaster Wild Axes rank4 = 165 magic, non-piercing");
        CHECK(nearf(w->vx, 1500.0f, 0.01f) && nearf(w->vy, 0.0f, 0.01f),
              "Beastmaster Wild Axes speed = 1500 u/s");
        CHECK(nearf(w->start_radius, 175.0f) && nearf(w->end_radius, 175.0f) &&
              nearf(w->max_dist, 1500.0f),
              "Beastmaster Wild Axes 175u radius, 1500u range");
        CHECK(w->apply_mod_id == D2_MOD_BEASTMASTER_WILD_AXES_STACK &&
              nearf(w->apply_mod_dur, 13.0f),
              "Beastmaster Wild Axes applies 13s amp stack debuff");
    }
    CHECK(nearf(d2_hero_beastmaster_wild_axes_damage(1), 45.0f) &&
          nearf(d2_hero_beastmaster_wild_axes_damage(4), 165.0f) &&
          nearf(d2_hero_beastmaster_wild_axes_amp_pct(1), 4.0f) &&
          nearf(d2_hero_beastmaster_wild_axes_amp(4), 0.07f) &&
          nearf(d2_hero_beastmaster_wild_axes_duration(1), 10.0f) &&
          nearf(d2_hero_beastmaster_wild_axes_duration(4), 13.0f),
          "Beastmaster Wild Axes rank tables");
    CHECK(d2_hero_beastmaster_wild_axes_hits() == 2 &&
          nearf(d2_hero_beastmaster_wild_axes_radius(), 175.0f) &&
          nearf(d2_hero_beastmaster_wild_axes_range(), 1500.0f) &&
          nearf(d2_hero_beastmaster_wild_axes_speed(), 1500.0f) &&
          nearf(d2_hero_beastmaster_wild_axes_spread(), 450.0f) &&
          nearf(d2_hero_beastmaster_wild_axes_min_throw_duration(), 0.4f) &&
          nearf(d2_hero_beastmaster_wild_axes_max_throw_duration(), 1.0f),
          "Beastmaster Wild Axes geometry constants");
    CHECK(d2_hero_beastmaster_wild_axes_stacks(&ext, 5) == 2,
          "Beastmaster Wild Axes applies 2 amp stacks");
    CHECK(nearf(d2_hero_beastmaster_wild_axes_amp_multiplier(&ext, 5), 1.14f),
          "Beastmaster Wild Axes 2 stacks = +14% damage amp");
    CHECK(nearf(d2_hero_beastmaster_wild_axes_amp_multiplier(&ext, 0), 1.0f),
          "Beastmaster Wild Axes amp only on debuffed target");
    CHECK(nearf(env.heroes[5].hp, hp0), "Beastmaster Wild Axes damage arrives on wave hit");

    /* W Call of the Wild rank4: boar summon marker + boar poison burst */
    init_duel(&env, &ext, 38, 200.0f, 25);
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_beastmaster_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Beastmaster W cast succeeds");
    D2Modifier *cw = find_mod(&ext, 0, D2_MOD_BEASTMASTER_CALL_OF_THE_WILD);
    CHECK(cw != nullptr && nearf(cw->duration, 60.0f) && cw->stacks == 4,
          "Beastmaster Call of the Wild 60s rank4 boar summon");
    CHECK(nearf(d2_hero_beastmaster_boar_hp(1), 300.0f) &&
          nearf(d2_hero_beastmaster_boar_hp(4), 750.0f) &&
          nearf(d2_hero_beastmaster_boar_damage(1), 24.0f) &&
          nearf(d2_hero_beastmaster_boar_damage(4), 75.0f) &&
          nearf(d2_hero_beastmaster_boar_movespeed(1), 320.0f) &&
          nearf(d2_hero_beastmaster_boar_movespeed(4), 350.0f) &&
          nearf(d2_hero_beastmaster_boar_slow_pct(1), 0.10f) &&
          nearf(d2_hero_beastmaster_boar_slow_pct(4), 0.34f) &&
          nearf(d2_hero_beastmaster_boar_poison_duration(), 3.0f) &&
          nearf(d2_hero_beastmaster_call_duration(), 60.0f) &&
          nearf(d2_hero_beastmaster_call_cooldown(), 30.0f) &&
          nearf(d2_hero_beastmaster_call_mana(), 60.0f),
          "Beastmaster Call of the Wild boar rank tables");
    float hp1 = env.heroes[5].hp;
    float dealt = d2_hero_beastmaster_call_of_the_wild_burst(&env, &ext, 0, 5, 4);
    CHECK(nearf(dealt, 75.0f) && nearf(hp1 - env.heroes[5].hp, 75.0f),
          "Beastmaster boar burst deals 75 physical at rank4");
    D2Modifier *bp = find_mod(&ext, 5, D2_MOD_BEASTMASTER_BOAR_POISON);
    CHECK(bp != nullptr && nearf(bp->duration, 3.0f) &&
          nearf(bp->delta_ms_pct, -0.34f) && nearf(bp->delta_as, -34.0f),
          "Beastmaster boar poison -34% MS/AS slow for 3s");

    /* E Inner Beast aura rank: 1200u, +97 AS at level30, ally only in range */
    init_duel(&env, &ext, 38, 500.0f, 25);
    add_ally(&env, 1, 500.0f, 0.0f);
    add_ally(&env, 2, 1300.0f, 0.0f);
    ok = d2_hero_beastmaster_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Beastmaster E cast succeeds");
    D2Modifier *ib = find_mod(&ext, 0, D2_MOD_BEASTMASTER_INNER_BEAST);
    D2Modifier *ib1 = find_mod(&ext, 1, D2_MOD_BEASTMASTER_INNER_BEAST);
    CHECK(ib != nullptr && nearf(ib->delta_as, 97.0f) &&
          nearf(ib->duration, 0.5f),
          "Beastmaster Inner Beast self +97 AS at level30");
    CHECK(ib1 != nullptr && nearf(ib1->delta_as, 97.0f) &&
          d2_hero_beastmaster_inner_beast_active(&ext, 1),
          "Beastmaster Inner Beast buffs ally within 1200u");
    CHECK(find_mod(&ext, 2, D2_MOD_BEASTMASTER_INNER_BEAST) == nullptr &&
          find_mod(&ext, 5, D2_MOD_BEASTMASTER_INNER_BEAST) == nullptr,
          "Beastmaster Inner Beast skips far ally and enemies");
    CHECK(nearf(d2_hero_beastmaster_inner_beast_attack_speed(1), 10.0f) &&
          nearf(d2_hero_beastmaster_inner_beast_attack_speed(30), 97.0f) &&
          nearf(d2_hero_beastmaster_inner_beast_radius(), 1200.0f) &&
          nearf(d2_hero_beastmaster_inner_beast_damage(30), 0.0f),
          "Beastmaster Inner Beast level scaling (7 + 3*level)");
    D2Modifier *rap = find_mod(&ext, 0, D2_MOD_BEASTMASTER_SUMMON_RAPTOR);
    CHECK(rap != nullptr && nearf(rap->duration, 25.0f) && rap->stacks == 2,
          "Beastmaster E also summons 2 raptors for 25s");
    CHECK(d2_hero_beastmaster_hawk_count() == 2 &&
          nearf(d2_hero_beastmaster_raptor_dive_damage(1), 70.0f) &&
          nearf(d2_hero_beastmaster_raptor_dive_damage(4), 190.0f) &&
          nearf(d2_hero_beastmaster_raptor_dive_root(1), 0.4f) &&
          nearf(d2_hero_beastmaster_raptor_dive_root(4), 1.0f) &&
          nearf(d2_hero_beastmaster_raptor_duration(), 25.0f) &&
          nearf(d2_hero_beastmaster_raptor_radius(), 500.0f),
          "Beastmaster Raptor dive rank tables");
    init_duel(&env, &ext, 38, 500.0f, 25);
    float dhp = env.heroes[5].hp;
    float ddive = d2_hero_beastmaster_raptor_dive(&env, &ext, 0, 5, 4);
    CHECK(nearf(ddive, 142.5f) && nearf(dhp - env.heroes[5].hp, 142.5f),
          "Beastmaster Raptor dive rank4 = 142.5 magic df on 25% MR");
    D2Modifier *rr = find_mod(&ext, 5, D2_MOD_BEASTMASTER_RAPTOR_ROOT);
    CHECK(rr != nullptr && nearf(rr->duration, 1.0f) &&
          (rr->state_mask & D2_STATE_ROOTED) != 0u,
          "Beastmaster Raptor dive roots for 1s at rank4");

    /* R Primal Roar rank3: 225 df nuke, 4s BKB-piercing stun, side slow/push */
    init_duel(&env, &ext, 38, 500.0f, 25);
    add_enemy(&env, 6, 600.0f, 0.0f);
    add_enemy(&env, 7, 900.0f, 0.0f);
    ok = d2_hero_beastmaster_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Beastmaster R cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 225.0f, 0.01f),
          "Beastmaster Primal Roar rank3 = 225.0 magic");
    D2Modifier *st = find_mod(&ext, 5, D2_MOD_BEASTMASTER_PRIMAL_ROAR_STUN);
    CHECK(st != nullptr && nearf(st->duration, 4.0f) &&
          (st->state_mask & D2_STATE_STUNNED) != 0u &&
          (st->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
          nearf(env.heroes[5].stun_timer, 4.0f),
          "Beastmaster Primal Roar 4s BKB-piercing stun");
    CHECK(nearf(5620.0f - env.heroes[6].hp, 225.0f, 0.01f),
          "Beastmaster Primal Roar side target takes 225.0 magic");
    D2Modifier *sl = find_mod(&ext, 6, D2_MOD_BEASTMASTER_PRIMAL_ROAR_SLOW);
    CHECK(sl != nullptr && nearf(sl->duration, 4.0f) &&
          nearf(sl->delta_ms_pct, -0.60f) && nearf(sl->delta_as, -60.0f),
          "Beastmaster Primal Roar side slow -60% MS / -60 AS for 4s");
    CHECK(nearf(env.heroes[6].x, 1050.0f, 0.01f) &&
          nearf(env.heroes[6].y, 0.0f, 0.01f),
          "Beastmaster Primal Roar knocks side target 450u away");
    CHECK(find_mod(&ext, 7, D2_MOD_BEASTMASTER_PRIMAL_ROAR_SLOW) == nullptr &&
          nearf(env.heroes[7].hp, 5620.0f),
          "Beastmaster Primal Roar ignores target outside 300u side radius");
    D2Modifier *sp = find_mod(&ext, 0, D2_MOD_BEASTMASTER_PRIMAL_ROAR_SPEED);
    CHECK(sp != nullptr && nearf(sp->duration, 2.0f) &&
          nearf(sp->delta_ms_pct, 0.40f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).ms_pct, 0.40f),
          "Beastmaster Primal Roar self +40% MS for 2s");
    CHECK(nearf(d2_hero_beastmaster_primal_roar_damage(1), 150.0f) &&
          nearf(d2_hero_beastmaster_primal_roar_damage(2), 225.0f) &&
          nearf(d2_hero_beastmaster_primal_roar_damage(3), 300.0f) &&
          nearf(d2_hero_beastmaster_primal_roar_side_damage(3), 300.0f) &&
          nearf(d2_hero_beastmaster_primal_roar_duration(1), 3.0f) &&
          nearf(d2_hero_beastmaster_primal_roar_duration(2), 3.5f) &&
          nearf(d2_hero_beastmaster_primal_roar_duration(3), 4.0f) &&
          nearf(d2_hero_beastmaster_primal_roar_side_radius(), 300.0f) &&
          nearf(d2_hero_beastmaster_primal_roar_slow_pct(), 0.60f) &&
          nearf(d2_hero_beastmaster_primal_roar_push_distance(), 450.0f) &&
          nearf(d2_hero_beastmaster_primal_roar_push_duration(), 1.0f) &&
          nearf(d2_hero_beastmaster_primal_roar_cast_range(), 600.0f) &&
          nearf(d2_hero_beastmaster_primal_roar_move_speed_pct(), 0.40f) &&
          nearf(d2_hero_beastmaster_primal_roar_move_speed_duration(), 2.0f),
          "Beastmaster Primal Roar rank tables");

    /* R BKB target: stun still lands (BKB piercing) */
    init_duel(&env, &ext, 38, 500.0f, 25);
    env.heroes[5].bkb_timer = 5.0f;
    ok = d2_hero_beastmaster_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1 && find_mod(&ext, 5, D2_MOD_BEASTMASTER_PRIMAL_ROAR_STUN) != nullptr &&
          nearf(env.heroes[5].stun_timer, 4.0f),
          "Beastmaster Primal Roar stun pierces BKB");
    init_duel(&env, &ext, 38, 700.0f, 25);
    CHECK(d2_hero_beastmaster_cast(&env, &ext, nullptr, 0, 3, 700.0f, 0.0f, 5) == 0,
          "Beastmaster Primal Roar rejects target outside 600 range");
}

/* ===================== Shadow Demon (79) ===================== */
static void test_shadow_demon() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Disruption rank4: 2.75s INVULN + STUNNED banish within 675 */
    init_duel(&env, &ext, 79, 500.0f, 25);
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_shadow_demon_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Shadow Demon Q cast succeeds");
    D2Modifier *dis = find_mod(&ext, 5, D2_MOD_SD_DISRUPTION);
    CHECK(dis != nullptr && nearf(dis->duration, 2.75f) &&
          (dis->state_mask & D2_STATE_INVULN) != 0u &&
          (dis->state_mask & D2_STATE_STUNNED) != 0u &&
          (dis->flags & D2_MOD_FLAG_DEBUFF) != 0u,
          "Shadow Demon Disruption 2.75s INVULN|STUNNED debuff");
    CHECK(nearf(env.heroes[5].stun_timer, 2.75f),
          "Shadow Demon Disruption mirrors 2.75s stun_timer");
    float blocked = d2_hc_deal_hero_damage(&env, &ext, 0, 5, 500.0f,
                                           D2_DMG_MAGICAL, 1);
    CHECK(nearf(blocked, 0.0f) && nearf(env.heroes[5].hp, 5620.0f),
          "Shadow Demon Disruption invulnerability blocks damage");
    CHECK(nearf(d2_hero_shadow_demon_disruption_duration(), 2.75f) &&
          nearf(d2_hero_shadow_demon_disruption_range(), 675.0f) &&
          d2_hero_shadow_demon_disruption_illusion_count() == 2 &&
          nearf(d2_hero_shadow_demon_disruption_illusion_duration(1), 8.0f) &&
          nearf(d2_hero_shadow_demon_disruption_illusion_duration(4), 14.0f) &&
          nearf(d2_hero_shadow_demon_disruption_illusion_outgoing(1), 0.20f) &&
          nearf(d2_hero_shadow_demon_disruption_illusion_outgoing(4), 0.50f) &&
          nearf(d2_hero_shadow_demon_disruption_illusion_flat(1), 20.0f) &&
          nearf(d2_hero_shadow_demon_disruption_illusion_flat(4), 65.0f) &&
          nearf(d2_hero_shadow_demon_disruption_illusion_incoming(), 2.0f),
          "Shadow Demon Disruption illusion rank tables");
    init_duel(&env, &ext, 79, 700.0f, 25);
    CHECK(d2_hero_shadow_demon_cast(&env, &ext, nullptr, 0, 0, 700.0f, 0.0f, 5) == 0,
          "Shadow Demon Disruption rejects target outside 675 range");

    /* W Disseminate rank4: 40% share for 6s in 675 radius */
    init_duel(&env, &ext, 79, 500.0f, 25);
    ext.ability_lvl[0][1] = 4;
    add_enemy(&env, 6, 600.0f, 0.0f);
    add_enemy(&env, 7, 1500.0f, 0.0f);
    ok = d2_hero_shadow_demon_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Shadow Demon W cast succeeds");
    D2Modifier *dm = find_mod(&ext, 5, D2_MOD_SD_DISSEMINATE);
    CHECK(dm != nullptr && nearf(dm->duration, 6.0f) &&
          (dm->flags & D2_MOD_FLAG_DEBUFF) != 0u &&
          d2_hero_shadow_demon_disseminate_active(&ext, 5),
          "Shadow Demon Disseminate 6s share modifier");
    CHECK(nearf(d2_hero_shadow_demon_disseminate_share_pct(1), 0.16f) &&
          nearf(d2_hero_shadow_demon_disseminate_share_pct(4), 0.40f) &&
          nearf(d2_hero_shadow_demon_disseminate_share(4), 0.40f) &&
          nearf(d2_hero_shadow_demon_disseminate_radius(), 675.0f) &&
          nearf(d2_hero_shadow_demon_disseminate_duration(), 6.0f) &&
          nearf(d2_hero_shadow_demon_disseminate_cast_range(1), 700.0f) &&
          nearf(d2_hero_shadow_demon_disseminate_cast_range(4), 925.0f),
          "Shadow Demon Disseminate rank tables");
    CHECK(nearf(d2_hero_shadow_demon_disseminate_shared_damage(&ext, 5, 4, 200.0f),
                80.0f) &&
          nearf(d2_hero_shadow_demon_disseminate_active_share(&ext, 5, 4), 0.40f),
          "Shadow Demon Disseminate shares 40% of 200 = 80");
    float h5 = env.heroes[5].hp, h6 = env.heroes[6].hp, h7 = env.heroes[7].hp;
    int hits = d2_hero_shadow_demon_disseminate_spread(&env, &ext, 0, 5, 4,
                                                        100.0f, D2_DMG_MAGICAL);
    CHECK(hits == 2 && nearf(h5 - env.heroes[5].hp, 30.0f, 0.01f) &&
          nearf(h6 - env.heroes[6].hp, 30.0f, 0.01f) &&
          nearf(env.heroes[7].hp, h7),
          "Shadow Demon Disseminate spread hits target+enemy within 675 at 40%");
    CHECK(nearf(d2_hero_shadow_demon_disseminate_shared_damage(&ext, 6, 4, 200.0f),
                0.0f),
          "Shadow Demon Disseminate inactive target shares 0");

    /* E Shadow Poison rank4: 1500u wave, 60 magic, exponential 1x..16x burst */
    init_duel(&env, &ext, 79, 500.0f, 25);
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_shadow_demon_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, -1);
    CHECK(ok == 1, "Shadow Demon E cast succeeds");
    D2LinearWave *pw = find_wave(&ext, 49011u);
    CHECK(pw != nullptr, "Shadow Demon Shadow Poison spawns D2LinearWave");
    if (pw) {
        CHECK(nearf(pw->dmg, 60.0f) && pw->dmg_type == D2_DMG_MAGICAL &&
              pw->pierces_bkb == 0u,
              "Shadow Demon Shadow Poison rank4 hit = 60 magic");
        CHECK(nearf(pw->vx, 1200.0f, 0.01f) && nearf(pw->vy, 0.0f, 0.01f) &&
              nearf(pw->start_radius, 200.0f) && nearf(pw->end_radius, 200.0f) &&
              nearf(pw->max_dist, 1500.0f),
              "Shadow Demon Shadow Poison 1200 u/s, 200u radius, 1500u range");
        CHECK(pw->apply_mod_id == D2_MOD_SD_SHADOW_POISON &&
              nearf(pw->apply_mod_dur, 10.0f),
              "Shadow Demon Shadow Poison applies 10s stack debuff");
    }
    CHECK(nearf(d2_hero_shadow_demon_shadow_poison_damage(1), 24.0f) &&
          nearf(d2_hero_shadow_demon_shadow_poison_damage(4), 60.0f) &&
          d2_hero_shadow_demon_shadow_poison_max_stacks() == 5 &&
          nearf(d2_hero_shadow_demon_shadow_poison_bonus_stack_damage(), 60.0f) &&
          nearf(d2_hero_shadow_demon_shadow_poison_duration(), 10.0f) &&
          nearf(d2_hero_shadow_demon_shadow_poison_radius(), 200.0f) &&
          nearf(d2_hero_shadow_demon_shadow_poison_speed(), 1200.0f) &&
          nearf(d2_hero_shadow_demon_shadow_poison_cast_range(), 1500.0f),
          "Shadow Demon Shadow Poison constants");
    CHECK(d2_hero_shadow_demon_shadow_poison_multiplier(1) == 1 &&
          d2_hero_shadow_demon_shadow_poison_multiplier(2) == 2 &&
          d2_hero_shadow_demon_shadow_poison_multiplier(3) == 4 &&
          d2_hero_shadow_demon_shadow_poison_multiplier(4) == 8 &&
          d2_hero_shadow_demon_shadow_poison_multiplier(5) == 16 &&
          d2_hero_shadow_demon_shadow_poison_multiplier(0) == 0,
          "Shadow Demon Shadow Poison 1x/2x/4x/8x/16x multipliers");
    CHECK(nearf(d2_hero_shadow_demon_shadow_poison_burst_raw(4, 1), 60.0f) &&
          nearf(d2_hero_shadow_demon_shadow_poison_burst_raw(4, 2), 120.0f) &&
          nearf(d2_hero_shadow_demon_shadow_poison_burst_raw(4, 3), 240.0f) &&
          nearf(d2_hero_shadow_demon_shadow_poison_burst_raw(4, 4), 480.0f) &&
          nearf(d2_hero_shadow_demon_shadow_poison_burst_raw(4, 5), 960.0f) &&
          nearf(d2_hero_shadow_demon_shadow_poison_burst_raw(4, 6), 1020.0f),
          "Shadow Demon Shadow Poison burst formula +60 extra stack");
    for (int k = 0; k < 5; ++k) {
        d2_hero_shadow_demon_shadow_poison_stack_apply(&env, &ext, 0, 5, 4);
    }
    CHECK(d2_hero_shadow_demon_shadow_poison_stacks(&ext, 5) == 5,
          "Shadow Demon Shadow Poison stacks up to 5");
    D2Modifier *pm = find_mod(&ext, 5, D2_MOD_SD_SHADOW_POISON);
    CHECK(pm != nullptr && nearf(pm->duration, 10.0f) && pm->stacks == 5,
          "Shadow Demon Shadow Poison 10s 5-stack debuff");
    float hp_before = env.heroes[5].hp;
    float released = d2_hero_shadow_demon_shadow_poison_release(&env, &ext, 0, 5, 4);
    CHECK(nearf(released, 720.0f, 0.01f) &&
          nearf(hp_before - env.heroes[5].hp, 720.0f, 0.01f),
          "Shadow Demon Shadow Poison 5-stack release = 960*0.75 = 720");
    CHECK(find_mod(&ext, 5, D2_MOD_SD_SHADOW_POISON) == nullptr &&
          nearf(d2_hero_shadow_demon_shadow_poison_release(&env, &ext, 0, 5, 4), 0.0f),
          "Shadow Demon Shadow Poison release consumes modifier");

    /* R Demonic Purge rank3: dispel, 5s heavy BKB-piercing slow, 5s delayed 550 nuke */
    init_duel(&env, &ext, 79, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    D2Modifier buff{};
    buff.mod_id = 49999u;
    buff.caster_slot = 5;
    buff.flags = D2_MOD_FLAG_DISPELLABLE;
    buff.duration = 10.0f;
    d2_hc_apply_mod(&env, &ext, 5, &buff);
    CHECK(find_mod(&ext, 5, 49999u) != nullptr,
          "Shadow Demon Purge test buff applied");
    ok = d2_hero_shadow_demon_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Shadow Demon R cast succeeds");
    CHECK(find_mod(&ext, 5, 49999u) == nullptr,
          "Shadow Demon Demonic Purge dispels positive buff");
    D2Modifier *ps = find_mod(&ext, 5, D2_MOD_SD_DEMONIC_PURGE);
    CHECK(ps != nullptr && nearf(ps->duration, 5.0f) &&
          nearf(ps->delta_ms_pct, -1.0f) &&
          (ps->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u &&
          nearf(env.heroes[5].slow_pct, 1.0f) &&
          nearf(env.heroes[5].slow_timer, 5.0f),
          "Shadow Demon Demonic Purge 5s BKB-piercing 100% slow");
    D2Thinker *pt = find_thinker_effect(&ext, D2_FX_SD_DEMONIC_PURGE);
    CHECK(pt != nullptr, "Shadow Demon Demonic Purge spawns delayed burst thinker");
    if (pt) {
        CHECK(nearf(pt->delay, 5.0f) && nearf(pt->dmg, 550.0f) &&
              pt->dmg_type == D2_DMG_MAGICAL && pt->pierces_bkb == 1u &&
              nearf(pt->x, 500.0f) && nearf(pt->y, 0.0f) &&
              nearf(pt->radius, 200.0f) && pt->interval == 0.0f,
              "Shadow Demon Demonic Purge 5s delay, 550 BKB-piercing magic");
    }
    CHECK(nearf(d2_hero_shadow_demon_demonic_purge_damage(1), 300.0f) &&
          nearf(d2_hero_shadow_demon_demonic_purge_damage(2), 425.0f) &&
          nearf(d2_hero_shadow_demon_demonic_purge_damage(3), 550.0f) &&
          nearf(d2_hero_shadow_demon_demonic_purge_duration(), 5.0f) &&
          nearf(d2_hero_shadow_demon_demonic_purge_cast_range(), 800.0f) &&
          nearf(d2_hero_shadow_demon_demonic_purge_max_slow(), 1.0f) &&
          nearf(d2_hero_shadow_demon_demonic_purge_min_slow(), 0.20f) &&
          nearf(d2_hero_shadow_demon_demonic_purge_slow_at(0.0f), 1.0f) &&
          nearf(d2_hero_shadow_demon_demonic_purge_slow_at(2.5f), 0.60f) &&
          nearf(d2_hero_shadow_demon_demonic_purge_slow_at(5.0f), 0.20f),
          "Shadow Demon Demonic Purge rank tables + slow decay");
    CHECK(d2_hero_shadow_demon_demonic_purge_dispel(&ext, 5) == 1,
          "Shadow Demon Demonic Purge continuous dispel helper");

    /* R vs BKB target: slow + delayed burst still apply */
    init_duel(&env, &ext, 79, 500.0f, 25);
    ext.ability_lvl[0][3] = 3;
    env.heroes[5].bkb_timer = 5.0f;
    ok = d2_hero_shadow_demon_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1 && find_mod(&ext, 5, D2_MOD_SD_DEMONIC_PURGE) != nullptr &&
          nearf(env.heroes[5].slow_timer, 5.0f),
          "Shadow Demon Demonic Purge slow pierces BKB");
    init_duel(&env, &ext, 79, 900.0f, 25);
    ext.ability_lvl[0][3] = 3;
    CHECK(d2_hero_shadow_demon_cast(&env, &ext, nullptr, 0, 3, 900.0f, 0.0f, 5) == 0,
          "Shadow Demon Demonic Purge rejects target outside 800 range");
}

/* ===================== Lone Druid (80) ===================== */
static void test_lone_druid() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Summon Spirit Bear */
    init_duel(&env, &ext, 80, 200.0f, 25);
    ext.ability_lvl[0][0] = 1;
    int ok = d2_hero_lone_druid_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Lone Druid Q cast succeeds");
    D2Modifier *bear = find_mod(&ext, 0, D2_MOD_LD_SPIRIT_BEAR);
    CHECK(bear != nullptr && nearf(bear->duration, 120.0f) &&
          d2_hero_lone_druid_spirit_bear_active(&ext, 0),
          "Lone Druid Summon Spirit Bear marker active");
    CHECK(nearf(d2_hero_lone_druid_spirit_bear_hp(), 1500.0f) &&
          nearf(d2_hero_lone_druid_spirit_bear_armor(), -1.0f) &&
          nearf(d2_hero_lone_druid_spirit_bear_ms(), 310.0f) &&
          nearf(d2_hero_lone_druid_spirit_bear_bat(), 1.5f) &&
          nearf(d2_hero_lone_druid_spirit_bear_mr(), 0.25f) &&
          nearf(d2_hero_lone_druid_spirit_bear_backlash_pct(), 0.20f) &&
          nearf(d2_hero_lone_druid_spirit_bear_cooldown(), 120.0f) &&
          nearf(d2_hero_lone_druid_spirit_bear_mana(), 100.0f),
          "Lone Druid Spirit Bear constants");

    /* W Spirit Link rank4: +60 MS/+60 AS and 60% shared lifesteal */
    init_duel(&env, &ext, 80, 500.0f, 25);
    add_ally(&env, 1, 100.0f, 0.0f, 1000.0f, 2000.0f);
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_lone_druid_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Lone Druid W cast succeeds");
    D2Modifier *link = find_mod(&ext, 0, D2_MOD_LD_SPIRIT_LINK);
    CHECK(link != nullptr && nearf(link->duration, -1.0f) &&
          nearf(link->delta_ms_flat, 60.0f) &&
          nearf(link->delta_as, 60.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).ms_flat, 60.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).as, 60.0f),
          "Lone Druid Spirit Link rank4 +60 MS / +60 AS");
    CHECK(find_mod(&ext, 1, D2_MOD_LD_SPIRIT_LINK) != nullptr &&
          d2_hero_lone_druid_spirit_link_active(&ext, 1) &&
          find_mod(&ext, 5, D2_MOD_LD_SPIRIT_LINK) == nullptr,
          "Lone Druid Spirit Link buffs allies only");
    CHECK(nearf(d2_hero_lone_druid_spirit_link_ms(1), 15.0f) &&
          nearf(d2_hero_lone_druid_spirit_link_ms(4), 60.0f) &&
          nearf(d2_hero_lone_druid_spirit_link_ms_bear(1), 20.0f) &&
          nearf(d2_hero_lone_druid_spirit_link_ms_bear(4), 80.0f) &&
          nearf(d2_hero_lone_druid_spirit_link_lifesteal(1), 0.15f) &&
          nearf(d2_hero_lone_druid_spirit_link_lifesteal(4), 0.60f) &&
          nearf(d2_hero_lone_druid_spirit_link_lifesteal_pct(4), 0.60f) &&
          nearf(d2_hero_lone_druid_spirit_link_attack_speed(4), 60.0f) &&
          nearf(d2_hero_lone_druid_spirit_link_duration(), 20.0f) &&
          nearf(d2_hero_lone_druid_spirit_link_active_bonus(), 0.35f),
          "Lone Druid Spirit Link rank tables");
    env.heroes[0].hp = 1000.0f;
    float healed = d2_hero_lone_druid_spirit_link_lifesteal_heal(&env, &ext, 0, 4, 200.0f);
    CHECK(nearf(healed, 120.0f, 0.01f) && nearf(env.heroes[0].hp, 1120.0f, 0.01f),
          "Lone Druid Spirit Link shared lifesteal heals 60% of 200 = 120");

    /* E Savage Roar rank4: 350u AoE fear/stun for 2s + +20% flee MS */
    init_duel(&env, &ext, 80, 200.0f, 25);
    add_enemy(&env, 6, 500.0f, 0.0f);
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_lone_druid_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Lone Druid E cast succeeds");
    D2Modifier *roar = find_mod(&ext, 5, D2_MOD_LD_SAVAGE_ROAR);
    CHECK(roar != nullptr && nearf(roar->duration, 2.0f) &&
          (roar->state_mask & D2_STATE_FEARED) != 0u &&
          (roar->state_mask & D2_STATE_STUNNED) != 0u &&
          (roar->state_mask & D2_STATE_SILENCED) != 0u &&
          (roar->state_mask & D2_STATE_DISARMED) != 0u &&
          nearf(roar->delta_ms_pct, 0.20f) &&
          nearf(env.heroes[5].stun_timer, 2.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[5]).ms_pct, 0.20f),
          "Lone Druid Savage Roar 2s fear/stun + +20% MS within 350u");
    CHECK(find_mod(&ext, 6, D2_MOD_LD_SAVAGE_ROAR) == nullptr,
          "Lone Druid Savage Roar skips enemy outside 350u");
    CHECK(nearf(d2_hero_lone_druid_savage_roar_radius(), 350.0f) &&
          nearf(d2_hero_lone_druid_savage_roar_duration(1), 1.1f) &&
          nearf(d2_hero_lone_druid_savage_roar_duration(2), 1.4f) &&
          nearf(d2_hero_lone_druid_savage_roar_duration(3), 1.7f) &&
          nearf(d2_hero_lone_druid_savage_roar_duration(4), 2.0f) &&
          nearf(d2_hero_lone_druid_savage_roar_bonus_speed(), 0.20f) &&
          nearf(d2_hero_lone_druid_savage_roar_shard_radius(), 700.0f) &&
          nearf(d2_hero_lone_druid_savage_roar_shard_duration(), 4.0f) &&
          nearf(d2_hero_lone_druid_savage_roar_shard_ms_pct(), 0.10f) &&
          nearf(d2_hero_lone_druid_savage_roar_shard_as(), 40.0f),
          "Lone Druid Savage Roar rank tables");

    /* R True Form rank3: +1500 max HP, +20 armor, +130 dmg, melee 225 / 1.5 BAT */
    init_duel(&env, &ext, 80, 200.0f, 25);
    env.heroes[0].max_hp = 2440.0f; env.heroes[0].hp = 2440.0f;
    env.heroes[0].attack_range = 550.0f;
    env.heroes[0].proj_speed = 1125.0f;
    env.heroes[0].bat = 1.6f;
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_lone_druid_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Lone Druid R cast succeeds");
    D2Modifier *tf = find_mod(&ext, 0, D2_MOD_LD_TRUE_FORM);
    CHECK(tf != nullptr && nearf(tf->duration, 25.0f) &&
          nearf(tf->delta_armor, 20.0f) && nearf(tf->delta_dmg, 130.0f) &&
          d2_hero_lone_druid_true_form_active(&ext, 0) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).armor, 20.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[0]).dmg, 130.0f),
          "Lone Druid True Form rank3 +20 armor / +130 damage 25s");
    D2Modifier *tr = find_mod(&ext, 0, D2_MOD_LD_TRUE_FORM_TRANSFORM);
    CHECK(tr != nullptr && nearf(tr->duration, 1.933f) &&
          (tr->state_mask & D2_STATE_STUNNED) != 0u,
          "Lone Druid True Form 1.933s transform stun");
    CHECK(nearf(env.heroes[0].max_hp, 3940.0f) &&
          nearf(env.heroes[0].hp, 3940.0f) &&
          nearf(env.heroes[0].attack_range, 225.0f) &&
          nearf(env.heroes[0].proj_speed, 0.0f) &&
          nearf(env.heroes[0].bat, 1.5f),
          "Lone Druid True Form +1500 HP, melee 225 range, 1.5 BAT");
    CHECK(nearf(d2_hero_lone_druid_true_form_bonus_hp(1), 500.0f) &&
          nearf(d2_hero_lone_druid_true_form_bonus_hp(2), 1000.0f) &&
          nearf(d2_hero_lone_druid_true_form_bonus_hp(3), 1500.0f) &&
          nearf(d2_hero_lone_druid_true_form_bonus_armor(1), 10.0f) &&
          nearf(d2_hero_lone_druid_true_form_bonus_armor(3), 20.0f) &&
          nearf(d2_hero_lone_druid_true_form_bonus_damage(1), 50.0f) &&
          nearf(d2_hero_lone_druid_true_form_bonus_damage(3), 130.0f) &&
          nearf(d2_hero_lone_druid_true_form_duration(), 25.0f) &&
          nearf(d2_hero_lone_druid_true_form_transform_time(), 1.933f) &&
          nearf(d2_hero_lone_druid_true_form_bat(), 1.5f) &&
          nearf(d2_hero_lone_druid_true_form_attack_range(), 225.0f) &&
          nearf(d2_hero_lone_druid_true_form_cooldown(1), 60.0f) &&
          nearf(d2_hero_lone_druid_true_form_cooldown(2), 55.0f) &&
          nearf(d2_hero_lone_druid_true_form_cooldown(3), 50.0f),
          "Lone Druid True Form rank tables");
    ok = d2_hero_lone_druid_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && nearf(env.heroes[0].max_hp, 3940.0f),
          "Lone Druid True Form re-cast does not stack max HP");
}

/* ===================== Meepo (82) ===================== */
static void test_meepo() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Earthbind rank4: 1200 range clamped net, 220u AoE, 2s root thinker */
    init_duel(&env, &ext, 82, 500.0f, 25);
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_meepo_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, -1);
    CHECK(ok == 1, "Meepo Q cast succeeds");
    D2Thinker *eb = find_thinker_effect(&ext, D2_FX_MEEPO_EARTHBIND);
    CHECK(eb != nullptr, "Meepo Earthbind spawns D2Thinker");
    if (eb) {
        CHECK(nearf(eb->x, 500.0f) && nearf(eb->y, 0.0f) &&
              nearf(eb->radius, 220.0f) &&
              nearf(eb->delay, 500.0f / 1200.0f, 0.001f) &&
              eb->duration == 0.0f && eb->interval == 0.0f &&
              nearf(eb->dmg, 0.0f) &&
              eb->apply_mod_id == D2_MOD_MEEPO_EARTHBIND_ROOT &&
              nearf(eb->apply_mod_dur, 2.0f) &&
              (eb->apply_state_mask & D2_STATE_ROOTED) != 0u &&
              eb->pierces_bkb == 0u,
              "Meepo Earthbind 220u, 2s root, 500/1200s delay");
    }
    CHECK(nearf(d2_hero_meepo_earthbind_cast_range(1), 750.0f) &&
          nearf(d2_hero_meepo_earthbind_cast_range(4), 1200.0f) &&
          nearf(d2_hero_meepo_earthbind_radius(), 220.0f) &&
          nearf(d2_hero_meepo_earthbind_duration(), 2.0f) &&
          nearf(d2_hero_meepo_earthbind_speed(), 1200.0f),
          "Meepo Earthbind rank tables");
    D2Modifier root{};
    root.mod_id = D2_MOD_MEEPO_EARTHBIND_ROOT;
    root.caster_slot = 0;
    root.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    root.duration = 2.0f;
    root.state_mask = D2_STATE_ROOTED;
    d2_hc_apply_mod(&env, &ext, 5, &root);
    CHECK(find_mod(&ext, 5, D2_MOD_MEEPO_EARTHBIND_ROOT) != nullptr &&
          (d2_mod_aggregate(&ext.mods[5]).state_mask & D2_STATE_ROOTED) != 0u,
          "Meepo Earthbind applies ROOTED for 2s");
    init_duel(&env, &ext, 82, 500.0f, 25);
    ext.ability_lvl[0][0] = 4;
    ok = d2_hero_meepo_cast(&env, &ext, nullptr, 0, 0, 5000.0f, 0.0f, -1);
    D2Thinker *ebc = find_thinker_effect(&ext, D2_FX_MEEPO_EARTHBIND);
    CHECK(ok == 1 && ebc != nullptr && nearf(ebc->x, 1200.0f),
          "Meepo Earthbind clamps cast point to 1200 range");

    /* W Poof rank4: 400u 1.5s delayed 140 magic + self blink */
    init_duel(&env, &ext, 82, 500.0f, 25);
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_meepo_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, -1);
    CHECK(ok == 1, "Meepo W cast succeeds");
    D2Thinker *pf = find_thinker_effect(&ext, D2_FX_MEEPO_POOF);
    CHECK(pf != nullptr, "Meepo Poof spawns D2Thinker");
    if (pf) {
        CHECK(nearf(pf->x, 500.0f) && nearf(pf->y, 0.0f) &&
              nearf(pf->radius, 400.0f) &&
              nearf(pf->delay, 1.5f) &&
              nearf(pf->dmg, 140.0f) &&
              pf->dmg_type == D2_DMG_MAGICAL &&
              pf->pierces_bkb == 0u &&
              pf->duration == 0.0f && pf->interval == 0.0f,
              "Meepo Poof 400u, 1.5s delay, 140 magic");
    }
    CHECK(nearf(env.heroes[0].x, 500.0f, 0.01f) &&
          nearf(env.heroes[0].y, 0.0f, 0.01f),
          "Meepo Poof blinks caster to target point");
    CHECK(nearf(d2_hero_meepo_poof_damage(1), 50.0f) &&
          nearf(d2_hero_meepo_poof_damage(4), 140.0f) &&
          nearf(d2_hero_meepo_poof_radius(), 400.0f) &&
          nearf(d2_hero_meepo_poof_cast_duration(), 1.5f) &&
          nearf(d2_hero_meepo_poof_cast_range(), 2000.0f),
          "Meepo Poof rank tables");
    init_duel(&env, &ext, 82, 500.0f, 25);
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_meepo_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 5);
    CHECK(ok == 1 && nearf(env.heroes[0].x, 500.0f, 0.01f) &&
          find_thinker_effect(&ext, D2_FX_MEEPO_POOF) != nullptr,
          "Meepo Poof accepts unit target position when point is zero");

    /* E Ransack rank4: passive pure 16 steal + heal */
    init_duel(&env, &ext, 82, 150.0f, 25);
    ext.ability_lvl[0][2] = 4;
    env.heroes[0].max_hp = 2000.0f; env.heroes[0].hp = 1000.0f;
    ok = d2_hero_meepo_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Meepo E cast succeeds");
    D2Modifier *rs = find_mod(&ext, 0, D2_MOD_MEEPO_RANSACK);
    CHECK(rs != nullptr && nearf(rs->duration, -1.0f) && rs->stacks == 4 &&
          d2_hero_meepo_ransack_active(&ext, 0),
          "Meepo Ransack passive rank4 marker");
    CHECK(nearf(d2_hero_meepo_ransack_steal(1), 7.0f) &&
          nearf(d2_hero_meepo_ransack_steal(2), 10.0f) &&
          nearf(d2_hero_meepo_ransack_steal(3), 13.0f) &&
          nearf(d2_hero_meepo_ransack_steal(4), 16.0f),
          "Meepo Ransack 7/10/13/16 pure steal");
    float h0 = env.heroes[5].hp;
    float stolen = d2_hero_meepo_ransack_attack(&env, &ext, 0, 5, 0);
    CHECK(nearf(stolen, 16.0f) &&
          nearf(h0 - env.heroes[5].hp, 16.0f) &&
          nearf(env.heroes[0].hp, 1016.0f, 0.01f),
          "Meepo Ransack rank4 steals 16 pure HP and heals caster");
    env.heroes[5].bkb_timer = 5.0f;
    float hb = env.heroes[5].hp;
    stolen = d2_hero_meepo_ransack_attack(&env, &ext, 0, 5, 4);
    CHECK(nearf(stolen, 16.0f) && nearf(hb - env.heroes[5].hp, 16.0f),
          "Meepo Ransack pure steal pierces BKB");

    /* R Divided We Stand rank4: 4 clones, 5 total, 0.20 damage multiplier */
    init_duel(&env, &ext, 82, 150.0f, 25);
    ext.ability_lvl[0][3] = 4;
    ok = d2_hero_meepo_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Meepo R cast succeeds");
    D2Modifier *dw = find_mod(&ext, 0, D2_MOD_MEEPO_DIVIDED_WE_STAND);
    CHECK(dw != nullptr && nearf(dw->duration, -1.0f) && dw->stacks == 4 &&
          d2_hero_meepo_divided_we_stand_active(&ext, 0),
          "Meepo Divided We Stand passive rank4 marker");
    CHECK(d2_hero_meepo_divided_we_stand_clones(1) == 1 &&
          d2_hero_meepo_divided_we_stand_clones(2) == 2 &&
          d2_hero_meepo_divided_we_stand_clones(3) == 3 &&
          d2_hero_meepo_divided_we_stand_clones(4) == 4 &&
          d2_hero_meepo_divided_we_stand_total(1) == 2 &&
          d2_hero_meepo_divided_we_stand_total(4) == 5 &&
          nearf(d2_hero_meepo_divided_we_stand_penalty_pct(1), 50.0f) &&
          nearf(d2_hero_meepo_divided_we_stand_penalty_pct(4), 80.0f) &&
          nearf(d2_hero_meepo_divided_we_stand_multiplier(1), 0.50f) &&
          nearf(d2_hero_meepo_divided_we_stand_multiplier(2), 0.34f) &&
          nearf(d2_hero_meepo_divided_we_stand_multiplier(3), 0.25f) &&
          nearf(d2_hero_meepo_divided_we_stand_multiplier(4), 0.20f) &&
          nearf(d2_hero_meepo_divided_we_stand_damage_multiplier(4), 0.20f),
          "Meepo Divided We Stand clone/stat multiplier tables");
}

/* ===================== Treant Protector (83) ===================== */
static void test_treant() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Nature's Grasp rank4: 135u point DoT thinker, 80 dps, -40% slow */
    init_duel(&env, &ext, 83, 500.0f, 25);
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_treant_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, -1);
    CHECK(ok == 1, "Treant Q cast succeeds");
    D2Thinker *grasp = find_thinker_effect(&ext, D2_FX_TREANT_NATURES_GRASP);
    CHECK(grasp != nullptr, "Treant Nature's Grasp spawns D2Thinker");
    if (grasp) {
        CHECK(nearf(grasp->x, 500.0f) && nearf(grasp->y, 0.0f) &&
              nearf(grasp->radius, 135.0f) &&
              nearf(grasp->delay, 0.3f) &&
              nearf(grasp->duration, 12.0f) &&
              nearf(grasp->interval, 0.25f) &&
              nearf(grasp->dmg, 20.0f) &&
              grasp->dmg_type == D2_DMG_MAGICAL &&
              grasp->pierces_bkb == 0u &&
              grasp->apply_mod_id == D2_MOD_TREANT_GRASP_SLOW &&
              nearf(grasp->apply_mod_dur, 0.5f) &&
              nearf(grasp->apply_ms_pct, -0.40f),
              "Treant Nature's Grasp 135u, 12s, 0.25s, 20 magic, -40% slow");
    }
    CHECK(nearf(d2_hero_treant_natures_grasp_dps(1), 35.0f) &&
          nearf(d2_hero_treant_natures_grasp_dps(4), 80.0f) &&
          nearf(d2_hero_treant_natures_grasp_slow_pct(1), 0.25f) &&
          nearf(d2_hero_treant_natures_grasp_slow_pct(4), 0.40f) &&
          nearf(d2_hero_treant_natures_grasp_duration(1), 9.0f) &&
          nearf(d2_hero_treant_natures_grasp_duration(4), 12.0f) &&
          nearf(d2_hero_treant_natures_grasp_tick_interval(), 0.25f) &&
          nearf(d2_hero_treant_natures_grasp_tick_damage(4), 20.0f) &&
          nearf(d2_hero_treant_natures_grasp_latch_radius(), 135.0f) &&
          nearf(d2_hero_treant_natures_grasp_cast_range(), 1500.0f) &&
          nearf(d2_hero_treant_natures_grasp_latch_delay(), 0.3f),
          "Treant Nature's Grasp rank tables");
    float df_tick = d2_hc_deal_hero_damage(&env, &ext, 0, 5, 20.0f,
                                           D2_DMG_MAGICAL, 0);
    CHECK(nearf(df_tick, 15.0f, 0.01f),
          "Treant Nature's Grasp tick 20 raw = 15 df on 25% MR");

    /* W Leech Seed rank4: 1.5s magic DoT, 25% slow, 650u allied AoE heal pulse */
    init_duel(&env, &ext, 83, 150.0f, 25);
    add_ally(&env, 1, 200.0f, 0.0f, 1000.0f, 2000.0f);
    add_ally(&env, 2, 2000.0f, 0.0f, 1000.0f, 2000.0f);
    env.heroes[0].hp = 1000.0f;
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_treant_cast(&env, &ext, nullptr, 0, 1, 150.0f, 0.0f, 5);
    CHECK(ok == 1, "Treant W cast succeeds");
    D2Modifier *ls = find_mod(&ext, 5, D2_MOD_TREANT_LEECH_SEED);
    CHECK(ls != nullptr && nearf(ls->duration, 1.5f) &&
          nearf(ls->tick_interval, 0.75f) &&
          nearf(ls->dot_dmg, 40.0f) &&
          ls->dot_dmg_type == D2_DMG_MAGICAL &&
          nearf(ls->delta_ms_pct, -0.25f) &&
          (ls->state_mask & D2_STATE_ROOTED) != 0u &&
          (ls->state_mask & D2_STATE_DISARMED) != 0u &&
          nearf(env.heroes[5].slow_pct, 0.25f),
          "Treant Leech Seed rank4 DoT 40x2 magic, 25% slow, root/disarm");
    float total_md = 0.0f;
    for (int k = 0; k < 2; ++k) {
        float pd = 0.0f, md = 0.0f, pu = 0.0f, hl = 0.0f;
        d2_mod_tick_bank(&ext.mods[5], 0.75f, &pd, &md, &pu, &hl);
        total_md += md;
    }
    CHECK(nearf(total_md, 80.0f, 0.01f),
          "Treant Leech Seed 2 ticks total 80 magic at rank4");
    CHECK(nearf(env.heroes[1].hp, 1065.0f, 0.01f) &&
          nearf(env.heroes[0].hp, 1065.0f, 0.01f) &&
          nearf(env.heroes[2].hp, 1000.0f, 0.01f),
          "Treant Leech Seed pulse heals allies within 650u for 65");
    CHECK(nearf(d2_hero_treant_leech_seed_damage(1), 20.0f) &&
          nearf(d2_hero_treant_leech_seed_damage(4), 80.0f) &&
          nearf(d2_hero_treant_leech_seed_heal(1), 10.0f) &&
          nearf(d2_hero_treant_leech_seed_heal(4), 25.0f) &&
          nearf(d2_hero_treant_leech_seed_flat_heal(1), 15.0f) &&
          nearf(d2_hero_treant_leech_seed_flat_heal(4), 45.0f) &&
          nearf(d2_hero_treant_leech_seed_duration(1), 0.75f) &&
          nearf(d2_hero_treant_leech_seed_duration(4), 1.5f) &&
          nearf(d2_hero_treant_leech_seed_slow_pct(), 0.25f) &&
          nearf(d2_hero_treant_leech_seed_radius(), 650.0f) &&
          d2_hero_treant_leech_seed_max_heal_units() == 5 &&
          d2_hero_treant_leech_seed_pulses() == 2 &&
          nearf(d2_hero_treant_leech_seed_cast_range(), 150.0f) &&
          nearf(d2_hero_treant_leech_seed_heal_per_pulse(4), 65.0f),
          "Treant Leech Seed rank tables + heal per pulse");
    init_duel(&env, &ext, 83, 400.0f, 25);
    ext.ability_lvl[0][1] = 4;
    CHECK(d2_hero_treant_cast(&env, &ext, nullptr, 0, 1, 400.0f, 0.0f, 5) == 0,
          "Treant Leech Seed rejects target outside 150 cast range");

    /* E Living Armor rank4: global ally +13 armor, +13 HP/s HoT 12s, 120 block */
    init_duel(&env, &ext, 83, 200.0f, 25);
    add_ally(&env, 1, 5000.0f, 0.0f, 1000.0f, 2000.0f);
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_treant_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, 1);
    CHECK(ok == 1, "Treant E cast succeeds");
    D2Modifier *la = find_mod(&ext, 1, D2_MOD_TREANT_LIVING_ARMOR);
    CHECK(la != nullptr && nearf(la->duration, 12.0f) &&
          nearf(la->delta_armor, 13.0f) &&
          nearf(la->dot_dmg, -13.0f) &&
          nearf(la->tick_interval, 1.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[1]).armor, 13.0f),
          "Treant Living Armor +13 armor, 13 HP/s HoT, 120 block, 12s");
    float pd = 0.0f, md = 0.0f, pu = 0.0f, hl = 0.0f;
    d2_mod_tick_bank(&ext.mods[1], 1.0f, &pd, &md, &pu, &hl);
    CHECK(nearf(hl, 13.0f, 0.01f),
          "Treant Living Armor HoT ticks 13 heal per second");
    CHECK(nearf(d2_hero_treant_living_armor_heal_per_sec(1), 4.0f) &&
          nearf(d2_hero_treant_living_armor_heal_per_sec(4), 13.0f) &&
          nearf(d2_hero_treant_living_armor_block(1), 60.0f) &&
          nearf(d2_hero_treant_living_armor_block(4), 120.0f) &&
          nearf(d2_hero_treant_living_armor_duration(), 12.0f) &&
          nearf(d2_hero_treant_living_armor_armor(1), 4.0f) &&
          nearf(d2_hero_treant_living_armor_armor(4), 13.0f),
          "Treant Living Armor rank tables");
    init_duel(&env, &ext, 83, 200.0f, 25);
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_treant_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1 && find_mod(&ext, 0, D2_MOD_TREANT_LIVING_ARMOR) != nullptr,
          "Treant Living Armor defaults to self without ally target");

    /* R Overgrowth rank3: global BKB-piercing root+disarm, 95 magic/s for 5s */
    init_duel(&env, &ext, 83, 200.0f, 25);
    add_enemy(&env, 6, 3000.0f, 0.0f);
    add_ally(&env, 1, 100.0f, 0.0f);
    ext.ability_lvl[0][3] = 3;
    env.heroes[5].bkb_timer = 5.0f;
    ok = d2_hero_treant_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Treant R cast succeeds");
    D2Modifier *og = find_mod(&ext, 5, D2_MOD_TREANT_OVERGROWTH);
    D2Modifier *og6 = find_mod(&ext, 6, D2_MOD_TREANT_OVERGROWTH);
    CHECK(og != nullptr && og6 != nullptr &&
          nearf(og->duration, 5.0f) &&
          nearf(og->tick_interval, 1.0f) &&
          nearf(og->dot_dmg, 95.0f) &&
          og->dot_dmg_type == D2_DMG_MAGICAL &&
          (og->state_mask & D2_STATE_ROOTED) != 0u &&
          (og->state_mask & D2_STATE_DISARMED) != 0u &&
          (og->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u,
          "Treant Overgrowth rank3 5s root+disarm magic DoT, BKB-piercing");
    CHECK(find_mod(&ext, 1, D2_MOD_TREANT_OVERGROWTH) == nullptr,
          "Treant Overgrowth affects enemies only (global)");
    env.heroes[5].bkb_timer = 0.0f;
    float og_hp = env.heroes[5].hp;
    for (int k = 0; k < 5; ++k) {
        float pd2 = 0.0f, md2 = 0.0f, pu2 = 0.0f, hl2 = 0.0f;
        d2_mod_tick_bank(&ext.mods[5], 1.0f, &pd2, &md2, &pu2, &hl2);
        float d = d2_hc_deal_hero_damage(&env, &ext, 0, 5, md2,
                                         D2_DMG_MAGICAL, 0);
        (void)d;
    }
    CHECK(nearf(og_hp - env.heroes[5].hp, 5.0f * 95.0f * 0.75f, 0.01f),
          "Treant Overgrowth ticks 5x95 magic = 356.25 df on 25% MR");
    CHECK(nearf(d2_hero_treant_overgrowth_duration(1), 3.0f) &&
          nearf(d2_hero_treant_overgrowth_duration(2), 4.0f) &&
          nearf(d2_hero_treant_overgrowth_duration(3), 5.0f) &&
          nearf(d2_hero_treant_overgrowth_damage(1), 95.0f) &&
          nearf(d2_hero_treant_overgrowth_radius(), 800.0f) &&
          nearf(d2_hero_treant_overgrowth_tick_interval(), 1.0f),
          "Treant Overgrowth rank tables");
}

/* ===================== Ogre Magi (84) ===================== */
static void test_ogre_magi() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Fireblast rank4 (no ult): 250 magic + 1.2s stun within 525 */
    init_duel_level(&env, &ext, 84, 475.0f, 25, 1);
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_ogre_magi_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Ogre Magi Q cast succeeds");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 187.5f, 0.01f),
          "Ogre Magi Fireblast rank4 = 250 magic -> 187.5 df");
    D2Modifier *fs = find_mod(&ext, 5, D2_MOD_OGRE_FIREBLAST_STUN);
    CHECK(fs != nullptr && nearf(fs->duration, 1.2f) &&
          (fs->state_mask & D2_STATE_STUNNED) != 0u &&
          nearf(env.heroes[5].stun_timer, 1.2f),
          "Ogre Magi Fireblast 1.2s stun");
    CHECK(nearf(d2_hero_ogre_magi_fireblast_damage(1), 100.0f) &&
          nearf(d2_hero_ogre_magi_fireblast_damage(4), 250.0f) &&
          nearf(d2_hero_ogre_magi_fireblast_stun(), 1.2f) &&
          nearf(d2_hero_ogre_magi_fireblast_cast_range(), 525.0f),
          "Ogre Magi Fireblast rank tables");
    init_duel_level(&env, &ext, 84, 600.0f, 25, 1);
    ext.ability_lvl[0][0] = 4;
    CHECK(d2_hero_ogre_magi_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, 5) == 0,
          "Ogre Magi Fireblast rejects target outside 525 range");
    init_duel_level(&env, &ext, 84, 475.0f, 25, 1);
    ext.ability_lvl[0][0] = 4;
    env.heroes[5].bkb_timer = 5.0f;
    ok = d2_hero_ogre_magi_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, 5);
    CHECK(ok == 1 &&
          nearf(5620.0f - env.heroes[5].hp, 75.0f, 0.01f) &&
          find_mod(&ext, 5, D2_MOD_OGRE_FIREBLAST_STUN) == nullptr,
          "Ogre Magi Fireblast vs BKB: +60% MR nuke, stun blocked");

    /* W Ignite rank4: 55 magic/s for 7s + -25% slow */
    init_duel_level(&env, &ext, 84, 500.0f, 25, 1);
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_ogre_magi_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 5);
    CHECK(ok == 1, "Ogre Magi W cast succeeds");
    D2Modifier *ig = find_mod(&ext, 5, D2_MOD_OGRE_IGNITE);
    CHECK(ig != nullptr && nearf(ig->duration, 7.0f) &&
          nearf(ig->tick_interval, 1.0f) &&
          nearf(ig->dot_dmg, 55.0f) &&
          ig->dot_dmg_type == D2_DMG_MAGICAL &&
          nearf(ig->delta_ms_pct, -0.25f) &&
          nearf(env.heroes[5].slow_pct, 0.25f) &&
          nearf(env.heroes[5].slow_timer, 7.0f),
          "Ogre Magi Ignite rank4 55 magic/s 7s + 25% slow");
    float total_md = 0.0f;
    for (int k = 0; k < 7; ++k) {
        float pd = 0.0f, md = 0.0f, pu = 0.0f, hl = 0.0f;
        d2_mod_tick_bank(&ext.mods[5], 1.0f, &pd, &md, &pu, &hl);
        total_md += md;
    }
    CHECK(nearf(total_md, 385.0f, 0.01f),
          "Ogre Magi Ignite ticks 7x55 = 385 magic");
    init_duel_level(&env, &ext, 84, 500.0f, 25, 1);
    ext.ability_lvl[0][1] = 4;
    d2_hero_ogre_magi_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 5);
    d2_hero_ogre_magi_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 5);
    D2Modifier *ig2 = find_mod(&ext, 5, D2_MOD_OGRE_IGNITE);
    CHECK(ig2 != nullptr && nearf(ig2->remaining, 14.0f),
          "Ogre Magi Ignite second cast adds 7s burn duration");
    CHECK(nearf(d2_hero_ogre_magi_ignite_burn(1), 10.0f) &&
          nearf(d2_hero_ogre_magi_ignite_burn(4), 55.0f) &&
          nearf(d2_hero_ogre_magi_ignite_duration(), 7.0f) &&
          nearf(d2_hero_ogre_magi_ignite_slow_pct(), 0.25f) &&
          nearf(d2_hero_ogre_magi_ignite_cast_range(1), 700.0f) &&
          nearf(d2_hero_ogre_magi_ignite_cast_range(4), 1000.0f) &&
          nearf(d2_hero_ogre_magi_ignite_multicast_aoe(), 1400.0f),
          "Ogre Magi Ignite rank tables");
    init_duel_level(&env, &ext, 84, 1200.0f, 25, 1);
    ext.ability_lvl[0][1] = 4;
    CHECK(d2_hero_ogre_magi_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 5) == 0,
          "Ogre Magi Ignite rejects target outside 1000 range");

    /* E Bloodlust rank4: ally +80 AS/+12% MS; self +100 AS; 30s */
    init_duel_level(&env, &ext, 84, 500.0f, 25, 1);
    add_ally(&env, 1, 300.0f, 200.0f, 1500.0f, 2000.0f);
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_ogre_magi_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, 1);
    CHECK(ok == 1, "Ogre Magi E cast succeeds");
    D2Modifier *bl = find_mod(&ext, 1, D2_MOD_OGRE_BLOODLUST);
    CHECK(bl != nullptr && nearf(bl->duration, 30.0f) &&
          nearf(bl->delta_ms_pct, 0.12f) &&
          nearf(bl->delta_as, 80.0f) &&
          nearf(d2_mod_aggregate(&ext.mods[1]).ms_pct, 0.12f) &&
          nearf(d2_mod_aggregate(&ext.mods[1]).as, 80.0f),
          "Ogre Magi Bloodlust ally rank4 +80 AS / +12% MS 30s");
    CHECK(find_mod(&ext, 5, D2_MOD_OGRE_BLOODLUST) == nullptr,
          "Ogre Magi Bloodlust cannot buff enemy");
    init_duel_level(&env, &ext, 84, 500.0f, 25, 1);
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_ogre_magi_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, 0);
    D2Modifier *bs = find_mod(&ext, 0, D2_MOD_OGRE_BLOODLUST);
    CHECK(ok == 1 && bs != nullptr && nearf(bs->delta_as, 100.0f) &&
          nearf(bs->delta_ms_pct, 0.12f),
          "Ogre Magi Bloodlust self rank4 +100 AS / +12% MS");
    init_duel_level(&env, &ext, 84, 500.0f, 25, 1);
    add_ally(&env, 1, 1000.0f, 0.0f);
    ext.ability_lvl[0][2] = 4;
    CHECK(d2_hero_ogre_magi_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, 1) == 0,
          "Ogre Magi Bloodlust rejects ally outside 650 range");
    CHECK(nearf(d2_hero_ogre_magi_bloodlust_attack_speed(1), 35.0f) &&
          nearf(d2_hero_ogre_magi_bloodlust_attack_speed(4), 80.0f) &&
          nearf(d2_hero_ogre_magi_bloodlust_self_bonus(1), 40.0f) &&
          nearf(d2_hero_ogre_magi_bloodlust_self_bonus(4), 100.0f) &&
          nearf(d2_hero_ogre_magi_bloodlust_move_speed_pct(1), 0.06f) &&
          nearf(d2_hero_ogre_magi_bloodlust_move_speed_pct(4), 0.12f) &&
          nearf(d2_hero_ogre_magi_bloodlust_duration(), 30.0f) &&
          nearf(d2_hero_ogre_magi_bloodlust_cast_range(), 650.0f) &&
          nearf(d2_hero_ogre_magi_bloodlust_multicast_aoe(), 700.0f),
          "Ogre Magi Bloodlust rank tables");

    /* R Multicast rank3: PRD 2x/3x/4x chances + strength scaling */
    init_duel(&env, &ext, 84, 150.0f, 25);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_ogre_magi_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Ogre Magi R cast succeeds");
    D2Modifier *mc = find_mod(&ext, 0, D2_MOD_OGRE_MULTICAST);
    CHECK(mc != nullptr && nearf(mc->duration, -1.0f) && mc->stacks == 3 &&
          d2_hero_ogre_magi_multicast_active(&ext, 0),
          "Ogre Magi Multicast passive rank3 marker");
    CHECK(d2_hero_ogre_magi_strength(1) == 26 &&
          d2_hero_ogre_magi_strength(30) == 156,
          "Ogre Magi strength 26 + 4/level + bonus levels = 156 at L30");
    CHECK(nearf(d2_hero_ogre_magi_multicast_base_pct(1, 2), 75.0f) &&
          nearf(d2_hero_ogre_magi_multicast_base_pct(1, 3), 0.0f) &&
          nearf(d2_hero_ogre_magi_multicast_base_pct(2, 3), 30.0f) &&
          nearf(d2_hero_ogre_magi_multicast_base_pct(3, 4), 15.0f) &&
          nearf(d2_hero_ogre_magi_multicast_chance_pct(3, 156, 2), 84.75f) &&
          nearf(d2_hero_ogre_magi_multicast_chance_pct(3, 156, 3), 39.75f) &&
          nearf(d2_hero_ogre_magi_multicast_chance_pct(3, 156, 4), 24.75f) &&
          nearf(d2_hero_ogre_magi_multicast_chance(3, 156, 2), 0.8475f),
          "Ogre Magi Multicast 75/30/15% + strength/16 scaling");
    CHECK(d2_hero_ogre_magi_multicast_multiplier(3, 156, 0.10f) == 4 &&
          d2_hero_ogre_magi_multicast_multiplier(3, 156, 0.30f) == 3 &&
          d2_hero_ogre_magi_multicast_multiplier(3, 156, 0.60f) == 2 &&
          d2_hero_ogre_magi_multicast_multiplier(3, 156, 0.90f) == 1 &&
          d2_hero_ogre_magi_multicast_multiplier(1, 156, 0.10f) == 2 &&
          d2_hero_ogre_magi_multicast_multiplier(1, 156, 0.90f) == 1,
          "Ogre Magi Multicast multiplier from roll thresholds");

    /* Multicast triggers on Q with PRD streak forced */
    init_duel(&env, &ext, 84, 475.0f, 25);
    ext.ability_lvl[0][0] = 4;
    ext.ability_lvl[0][3] = 3;
    ext.prd_streak[0][0] = 100;
    uint32_t rs = env.rng_state;
    float u = d2_mod_rand01(&rs);
    int exp_mult = d2_hero_ogre_magi_multicast_multiplier(3, 156, u);
    ok = d2_hero_ogre_magi_cast(&env, &ext, nullptr, 0, 0, 0.0f, 0.0f, 5);
    CHECK(ok == 1 && exp_mult >= 2 &&
          nearf(5620.0f - env.heroes[5].hp, 187.5f * (float)exp_mult, 0.05f) &&
          ext.prd_streak[0][0] == 0,
          "Ogre Magi Q Fireblast multicast repeats nuke via PRD");

    /* Multicast triggers on W Ignite: forced proc adds burn duration */
    init_duel(&env, &ext, 84, 500.0f, 25);
    ext.ability_lvl[0][1] = 4;
    ext.ability_lvl[0][3] = 3;
    ext.prd_streak[0][1] = 100;
    rs = env.rng_state;
    u = d2_mod_rand01(&rs);
    exp_mult = d2_hero_ogre_magi_multicast_multiplier(3, 156, u);
    ok = d2_hero_ogre_magi_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, 5);
    D2Modifier *wig = find_mod(&ext, 5, D2_MOD_OGRE_IGNITE);
    CHECK(ok == 1 && exp_mult >= 2 && wig != nullptr &&
          nearf(wig->remaining, 7.0f * (float)exp_mult, 0.01f) &&
          ext.prd_streak[0][1] == 0,
          "Ogre Magi W Ignite multicast adds burn duration via PRD");

    /* Multicast triggers on E Bloodlust: forced proc buffs nearby ally */
    init_duel(&env, &ext, 84, 500.0f, 25);
    add_ally(&env, 1, 300.0f, 200.0f, 1500.0f, 2000.0f);
    ext.ability_lvl[0][2] = 4;
    ext.ability_lvl[0][3] = 3;
    ext.prd_streak[0][2] = 100;
    ok = d2_hero_ogre_magi_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, 0);
    CHECK(ok == 1 && find_mod(&ext, 0, D2_MOD_OGRE_BLOODLUST) != nullptr &&
          find_mod(&ext, 1, D2_MOD_OGRE_BLOODLUST) != nullptr &&
          ext.prd_streak[0][2] == 0,
          "Ogre Magi E Bloodlust multicast spreads to nearby ally via PRD");
}

int main() {
    test_beastmaster();
    test_shadow_demon();
    test_lone_druid();
    test_meepo();
    test_treant();
    test_ogre_magi();
    std::printf("Wave 3E tests: %d passed, %d failed\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}
