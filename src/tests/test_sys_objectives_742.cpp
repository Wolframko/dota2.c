#include "systems/sys_objectives_742.cuh"

#include <cmath>
#include <cstdio>
#include <type_traits>

static_assert(std::is_trivial<D2ObjectivesState>::value &&
              std::is_standard_layout<D2ObjectivesState>::value, "Objective state must be POD");

static int passed = 0;
static int failed = 0;

#define CHECK(condition) do { \
    if (condition) { \
        ++passed; \
    } else { \
        ++failed; \
        std::fprintf(stderr, "%s:%d: %s\n", __FILE__, __LINE__, #condition); \
    } \
} while (0)

static bool near(float actual, float expected) {
    return std::fabs(actual - expected) < 0.001f;
}

struct Match {
    D2EnvState env{};
    D2ObjectivesState obj{};

    explicit Match(uint32_t seed = 2, const D2ObjLayout742 *layout = nullptr) {
        for (int i = 0; i < D2_MAX_HEROES; ++i) {
            D2Hero &hero = env.heroes[i];
            hero.team = static_cast<uint8_t>(i / 5);
            hero.alive = 1;
            hero.level = 1;
            hero.hp = hero.max_hp = 2000.0f;
            hero.mp = hero.max_mp = 1000.0f;
        }
        d2_obj_init(&obj, seed, layout);
    }

    void at(float time) {
        env.game_time = time;
        d2_obj_tick(&obj, &env);
    }

    void place(int slot, D2ObjPoint pos) {
        env.heroes[slot].x = pos.x;
        env.heroes[slot].y = pos.y;
    }

    int pickup(int slot, int rune, D2ObjGrantXp grant_xp = nullptr) {
        place(slot, obj.runes[rune].pos);
        return d2_obj_pickup_rune(&obj, &env, slot, rune, grant_xp);
    }
};

static void test_bounty_and_water() {
    Match match;
    const D2ObjPoint bounty_pos[] = {
        {-3900.0f, -1400.0f}, {3800.0f, 1300.0f}, {-1640.0f, 984.0f}, {1180.0f, -1220.0f}
    };
    for (int i = 0; i < D2_OBJ_RUNE_COUNT; ++i) {
        CHECK(match.obj.runes[i].type == (i < 4 ? D2_RUNE_BOUNTY : D2_RUNE_NONE));
        if (i < 4) {
            CHECK(match.obj.runes[i].pos.x == bounty_pos[i].x);
            CHECK(match.obj.runes[i].pos.y == bounty_pos[i].y);
        }
    }

    D2Hero &hero = match.env.heroes[0];
    match.obj.has_bottle[0] = 1;
    match.env.heroes[4].alive = 0;
    CHECK(d2_obj_pickup_rune(&match.obj, &match.env, 0, D2_OBJ_BOUNTY_RADIANT, nullptr) == D2_RUNE_NONE);
    CHECK(match.pickup(0, D2_OBJ_BOUNTY_RADIANT) == D2_RUNE_BOUNTY);
    CHECK(match.pickup(0, D2_OBJ_BOUNTY_RADIANT) == D2_RUNE_NONE);
    CHECK(hero.items[5] == 3);
    for (int i = 0; i < D2_MAX_HEROES; ++i) {
        CHECK(match.env.heroes[i].gold == (i < 5 ? 36.0f : 0.0f));
        CHECK(match.obj.reliable_gold[i] == match.env.heroes[i].gold);
    }

    match.at(119.99f);
    CHECK(match.obj.runes[D2_OBJ_RIVER_TOP].type == D2_RUNE_NONE);
    match.at(120.0f);
    CHECK(match.obj.runes[D2_OBJ_BOUNTY_TOP].type == D2_RUNE_BOUNTY);
    CHECK(match.obj.runes[D2_OBJ_BOUNTY_BOTTOM].type == D2_RUNE_BOUNTY);
    CHECK(match.obj.runes[D2_OBJ_RIVER_TOP].type == D2_RUNE_WATER);
    CHECK(match.obj.runes[D2_OBJ_RIVER_BOTTOM].type == D2_RUNE_WATER);
    CHECK(match.obj.runes[D2_OBJ_RIVER_TOP].pos.x == bounty_pos[2].x);
    CHECK(match.obj.runes[D2_OBJ_RIVER_BOTTOM].pos.y == bounty_pos[3].y);
    hero.hp = 1000.0f;
    hero.mp = 500.0f;
    hero.items[5] = 0;
    CHECK(match.pickup(0, D2_OBJ_RIVER_TOP) == D2_RUNE_WATER);
    CHECK(hero.hp == 1040.0f && hero.mp == 580.0f);
    CHECK(hero.items[5] == 2);

    match.at(179.99f);
    CHECK(match.obj.runes[D2_OBJ_BOUNTY_RADIANT].type == D2_RUNE_NONE);
    match.at(180.0f);
    CHECK(match.obj.runes[D2_OBJ_BOUNTY_DIRE].type == D2_RUNE_BOUNTY);
    CHECK(match.obj.runes[D2_OBJ_BOUNTY_DIRE].bounty_count == 2);
    CHECK(match.pickup(0, D2_OBJ_BOUNTY_RADIANT) == D2_RUNE_BOUNTY);
    CHECK(hero.items[5] == 3);
    for (int i = 0; i < 5; ++i) CHECK(match.obj.reliable_gold[i] == 36.0f + 45.0f);

    match.at(240.0f);
    hero.hp = hero.max_hp - 10.0f;
    hero.mp = hero.max_mp - 10.0f;
    CHECK(match.obj.runes[D2_OBJ_RIVER_TOP].type == D2_RUNE_WATER);
    CHECK(match.pickup(0, D2_OBJ_RIVER_BOTTOM) == D2_RUNE_WATER);
    CHECK(hero.hp == hero.max_hp && hero.mp == hero.max_mp && hero.items[5] == 3);
    CHECK(match.pickup(5, D2_OBJ_RIVER_TOP) == D2_RUNE_WATER);
    CHECK(match.env.heroes[5].items[5] == 0);

    match.at(360.0f);
    CHECK(match.pickup(0, D2_OBJ_BOUNTY_RADIANT) == D2_RUNE_BOUNTY);
    match.at(540.0f);
    float before = hero.gold;
    CHECK(match.pickup(0, D2_OBJ_BOUNTY_RADIANT) == D2_RUNE_BOUNTY);
    CHECK(hero.gold - before == 63.0f);
    for (int i = 0; i < 5; ++i) CHECK(match.obj.reliable_gold[i] == 36.0f + 45.0f + 54.0f + 63.0f);
    CHECK(match.env.heroes[5].gold == 0.0f);
    CHECK(match.obj.runes[D2_OBJ_BOUNTY_DIRE].bounty_count == 4);
    CHECK(match.pickup(5, D2_OBJ_BOUNTY_DIRE) == D2_RUNE_BOUNTY);
    CHECK(match.obj.runes[D2_OBJ_BOUNTY_DIRE].bounty_count == 3);
    CHECK(match.obj.runes[D2_OBJ_BOUNTY_DIRE].type == D2_RUNE_BOUNTY);
    CHECK(match.env.heroes[5].gold == 63.0f);
}

static void test_power_rune_schedule() {
    Match match;
    unsigned seen = 0;
    int last = D2_RUNE_NONE;
    int last_side = -1;
    for (int period = 3; period < 43; ++period) {
        match.at(static_cast<float>(period * 120));
        const int top = match.obj.runes[D2_OBJ_RIVER_TOP].type;
        const int bottom = match.obj.runes[D2_OBJ_RIVER_BOTTOM].type;
        const int side = top != D2_RUNE_NONE ? D2_OBJ_RIVER_TOP : D2_OBJ_RIVER_BOTTOM;
        const int type = match.obj.runes[side].type;
        CHECK((top == D2_RUNE_NONE) != (bottom == D2_RUNE_NONE));
        CHECK(type >= D2_RUNE_DOUBLE_DAMAGE && type <= D2_RUNE_ILLUSION);
        CHECK(type != last && side != last_side);
        seen |= 1u << type;
        const int result = type == D2_RUNE_ILLUSION ? static_cast<int>(D2_RUNE_SPAWN_ILLUSIONS) : type;
        CHECK(match.pickup(0, side) == result);
        CHECK(d2_obj_rune_active(&match.obj, 0, type));
        CHECK(match.obj.runes[side].type == D2_RUNE_NONE);
        last = type;
        last_side = side;
    }
    CHECK(seen == 0x3f8u);
    CHECK(D2_RUNE_ILLUSION_COUNT == 2);

    Match skipped;
    skipped.at(42.0f * 120.0f);
    CHECK(skipped.obj.rng_state == match.obj.rng_state);
    CHECK(skipped.obj.last_power_type == match.obj.last_power_type);
    CHECK(skipped.obj.next_power_side == match.obj.next_power_side);
}

static void test_power_rune_effects() {
    const float durations[] = {35.0f, 22.0f, 30.0f, 45.0f, 50.0f, 75.0f, 75.0f};
    for (int type = D2_RUNE_DOUBLE_DAMAGE; type <= D2_RUNE_ILLUSION; ++type) {
        Match match;
        match.at(360.0f);
        match.obj.runes[D2_OBJ_RIVER_TOP].type = static_cast<uint8_t>(type);
        int result = type == D2_RUNE_ILLUSION ? static_cast<int>(D2_RUNE_SPAWN_ILLUSIONS) : type;
        CHECK(match.pickup(0, D2_OBJ_RIVER_TOP) == result);
        CHECK(d2_obj_rune_active(&match.obj, 0, type));
        CHECK(!d2_obj_rune_active(&match.obj, 5, type));

        D2Hero &hero = match.env.heroes[0];
        switch (type) {
        case D2_RUNE_DOUBLE_DAMAGE:
            CHECK(near(d2_obj_rune_attack_bonus(&match.obj, 0, 100.0f), 80.0f));
            CHECK(near(d2_obj_rune_spell_amp(&match.obj, 0), 0.15f));
            break;
        case D2_RUNE_HASTE:
            hero.slow_timer = 5.0f;
            hero.slow_pct = 0.8f;
            CHECK(d2_obj_rune_move_speed(&match.obj, 0, 60.0f) == 550.0f);
            break;
        case D2_RUNE_REGENERATION:
            hero.hp = 250.0f;
            hero.mp = 100.0f;
            match.at(361.0f);
            CHECK(near(hero.hp, 370.0f) && near(hero.mp, 160.0f));
            CHECK(d2_obj_on_hero_damage(&match.obj, 0, 10.0f, 0) == 10.0f);
            CHECK(d2_obj_rune_active(&match.obj, 0, type));
            CHECK(d2_obj_on_hero_damage(&match.obj, 0, 10.0f, 1) == 10.0f);
            CHECK(!d2_obj_rune_active(&match.obj, 0, type));
            match.at(362.0f);
            CHECK(near(hero.hp, 370.0f) && near(hero.mp, 160.0f));
            match.obj.runes[D2_OBJ_RIVER_TOP].type = D2_RUNE_REGENERATION;
            CHECK(match.pickup(0, D2_OBJ_RIVER_TOP) == D2_RUNE_REGENERATION);
            break;
        case D2_RUNE_INVISIBILITY:
            CHECK(near(d2_obj_on_hero_damage(&match.obj, 0, 100.0f, 1), 75.0f));
            d2_obj_on_attack_or_cast(&match.obj, 0);
            CHECK(!d2_obj_rune_active(&match.obj, 0, type));
            CHECK(d2_obj_on_hero_damage(&match.obj, 0, 100.0f, 1) == 100.0f);
            match.obj.runes[D2_OBJ_RIVER_TOP].type = D2_RUNE_INVISIBILITY;
            CHECK(match.pickup(0, D2_OBJ_RIVER_TOP) == D2_RUNE_INVISIBILITY);
            break;
        case D2_RUNE_ARCANE:
            CHECK(d2_obj_rune_cooldown_mana_multiplier(&match.obj, 0) == 0.75f);
            break;
        case D2_RUNE_SHIELD:
            CHECK(match.obj.shield_barrier[0] == hero.max_hp * 0.5f);
            CHECK(d2_obj_on_hero_damage(&match.obj, 0, 200.0f, 1) == 0.0f);
            CHECK(match.obj.shield_barrier[0] == 800.0f);
            CHECK(d2_obj_on_hero_damage(&match.obj, 0, 825.0f, 1) == 25.0f);
            CHECK(match.obj.shield_barrier[0] == 0.0f);
            match.obj.runes[D2_OBJ_RIVER_TOP].type = D2_RUNE_SHIELD;
            CHECK(match.pickup(0, D2_OBJ_RIVER_TOP) == D2_RUNE_SHIELD);
            break;
        default:
            break;
        }

        const float expires = match.obj.game_time + durations[type - D2_RUNE_DOUBLE_DAMAGE];
        match.at(expires - 0.03125f);
        CHECK(d2_obj_rune_active(&match.obj, 0, type));
        match.at(expires);
        CHECK(!d2_obj_rune_active(&match.obj, 0, type));
        CHECK(match.obj.shield_barrier[0] == 0.0f);
    }

    Match crossing;
    crossing.at(360.0f);
    crossing.obj.runes[D2_OBJ_RIVER_TOP].type = D2_RUNE_REGENERATION;
    CHECK(crossing.pickup(0, D2_OBJ_RIVER_TOP) == D2_RUNE_REGENERATION);
    D2Hero &hero = crossing.env.heroes[0];
    crossing.at(389.0f);
    hero.hp = 500.0f;
    hero.mp = 250.0f;
    crossing.at(391.0f);
    CHECK(near(hero.hp, 620.0f) && near(hero.mp, 310.0f));
}

static void test_wisdom() {
    Match match;
    match.env.heroes[0].xp = 10.0f;
    match.env.heroes[1].xp = 80.0f;
    match.env.heroes[1].alive = 0;
    match.env.heroes[2].xp = 100.0f;
    match.env.heroes[3].level = 2;
    match.env.heroes[4].level = 2;
    CHECK(match.obj.runes[D2_OBJ_WISDOM_RADIANT].pos.x == -6500.0f);
    CHECK(match.obj.runes[D2_OBJ_WISDOM_RADIANT].pos.y == 3900.0f);
    CHECK(match.obj.runes[D2_OBJ_WISDOM_DIRE].pos.x == 6500.0f);
    CHECK(match.obj.runes[D2_OBJ_WISDOM_DIRE].pos.y == -3900.0f);
    match.at(419.99f);
    CHECK(match.pickup(0, D2_OBJ_WISDOM_RADIANT) == D2_RUNE_NONE);
    match.at(420.0f);
    CHECK(match.obj.runes[D2_OBJ_WISDOM_DIRE].type == D2_RUNE_WISDOM);
    CHECK(match.pickup(0, D2_OBJ_WISDOM_RADIANT) == D2_RUNE_WISDOM);
    CHECK(match.env.heroes[0].xp == 290.0f);
    CHECK(match.env.heroes[1].xp == 360.0f);
    CHECK(match.env.heroes[2].xp == 100.0f && match.env.heroes[3].xp == 0.0f);
    CHECK(match.env.heroes[5].xp == 0.0f);

    match.at(840.0f);
    auto credit = [](D2Hero *hero, float xp) {
        hero->xp += xp;
        ++hero->skill_points;
    };
    CHECK(match.pickup(0, D2_OBJ_WISDOM_RADIANT, credit) == D2_RUNE_WISDOM);
    CHECK(match.env.heroes[0].xp == 850.0f && match.env.heroes[0].skill_points == 1);
    CHECK(match.env.heroes[2].xp == 660.0f && match.env.heroes[2].skill_points == 1);
    CHECK(match.env.heroes[1].xp == 360.0f && match.env.heroes[1].skill_points == 0);
}

static void test_lotus_pools() {
    Match match;
    D2ObjLotusPool &top = match.obj.lotus_pools[0];
    D2ObjLotusPool &bottom = match.obj.lotus_pools[1];
    CHECK(top.pos.x == -6450.0f && top.pos.y == 4750.0f);
    CHECK(bottom.pos.x == 6450.0f && bottom.pos.y == -4750.0f);
    match.at(179.99f);
    CHECK(top.lotus_count == 0 && bottom.lotus_count == 0);
    CHECK(!d2_obj_interact_lotus(&match.obj, &match.env, 0, 0));
    match.at(180.0f);
    CHECK(top.lotus_count == 1 && bottom.lotus_count == 1);
    match.place(0, {top.pos.x + 251.0f, top.pos.y});
    CHECK(!d2_obj_interact_lotus(&match.obj, &match.env, 0, 0));
    match.place(0, {top.pos.x + 250.0f, top.pos.y});
    match.place(1, top.pos);
    CHECK(d2_obj_interact_lotus(&match.obj, &match.env, 0, 0));
    CHECK(!d2_obj_interact_lotus(&match.obj, &match.env, 0, 0));
    CHECK(d2_obj_interact_lotus(&match.obj, &match.env, 1, 0));
    match.at(180.99f);
    CHECK(top.lotus_count == 1 && d2_obj_take_lotus_pickups(&match.obj, 0) == 0);
    match.at(181.0f);
    CHECK(top.lotus_count == 0 && bottom.lotus_count == 1);
    CHECK(d2_obj_take_lotus_pickups(&match.obj, 0) == 1);
    CHECK(d2_obj_take_lotus_pickups(&match.obj, 1) == 0);
    CHECK(d2_obj_take_lotus_pickups(&match.obj, 0) == 0);
    CHECK(!d2_obj_interact_lotus(&match.obj, &match.env, 0, 0));

    D2Hero &hero = match.env.heroes[0];
    hero.hp = 300.0f;
    hero.mp = 150.0f;
    d2_obj_consume_healing_lotus(&hero);
    CHECK(hero.hp == 425.0f && hero.mp == 275.0f);

    match.at(900.0f);
    CHECK(top.lotus_count == 4 && bottom.lotus_count == 5);
    match.at(1440.0f);
    CHECK(top.lotus_count == 6 && bottom.lotus_count == 6);
    CHECK(d2_obj_interact_lotus(&match.obj, &match.env, 0, 0));
    match.env.heroes[0].moving = 1;
    match.at(1441.0f);
    CHECK(top.lotus_count == 6 && d2_obj_take_lotus_pickups(&match.obj, 0) == 0);
    CHECK(d2_obj_interact_lotus(&match.obj, &match.env, 0, 0));
    match.at(1620.0f);
    CHECK(top.lotus_count == 6 && d2_obj_take_lotus_pickups(&match.obj, 0) == 1);
}

static void test_twin_gates() {
    D2ObjLayout742 layout = D2_OBJ_LAYOUT_742_HOST[0];
    layout.twin_gate_elevation[0] = 128.0f;
    layout.twin_gate_elevation[1] = 256.0f;
    Match match(2, &layout);
    D2Hero &hero = match.env.heroes[0];
    const D2ObjPoint top = match.obj.twin_gates[0];
    const D2ObjPoint bottom = match.obj.twin_gates[1];
    CHECK(top.x == -6250.0f && top.y == 6250.0f);
    CHECK(bottom.x == 6250.0f && bottom.y == -6250.0f);
    match.place(0, {top.x + 301.0f, top.y});
    CHECK(!d2_obj_interact_twin_gate(&match.obj, &match.env, 0, 0));
    match.place(0, {top.x + 300.0f, top.y});
    hero.mp = 74.0f;
    CHECK(!d2_obj_interact_twin_gate(&match.obj, &match.env, 0, 0));
    hero.mp = 250.0f;
    CHECK(d2_obj_interact_twin_gate(&match.obj, &match.env, 0, 0));
    match.at(2.99f);
    CHECK(hero.x == top.x + 300.0f && hero.mp == 250.0f);
    hero.stun_timer = 0.2f;
    match.at(3.0f);
    hero.stun_timer = 0.0f;
    match.at(4.0f);
    CHECK(hero.x == top.x + 300.0f && hero.mp == 250.0f);
    CHECK(match.obj.channels[0].kind == D2_OBJ_CHANNEL_NONE);

    CHECK(d2_obj_interact_twin_gate(&match.obj, &match.env, 0, 0));
    hero.silence_timer = 0.5f;
    match.at(4.5f);
    hero.silence_timer = 0.0f;
    CHECK(d2_obj_interact_twin_gate(&match.obj, &match.env, 0, 0));
    hero.alive = 0;
    match.at(5.0f);
    hero.alive = 1;
    CHECK(hero.mp == 250.0f && hero.x == top.x + 300.0f);

    hero.moving = 1;
    hero.attack_target_kind = 1;
    CHECK(d2_obj_interact_twin_gate(&match.obj, &match.env, 0, 0));
    CHECK(!hero.moving && hero.attack_target_kind == 0);
    match.at(8.0f);
    CHECK(hero.x == bottom.x && hero.y == bottom.y && hero.z == 256.0f);
    CHECK(hero.move_tx == bottom.x && hero.move_ty == bottom.y && !hero.moving);
    CHECK(hero.mp == 175.0f);
    CHECK(d2_obj_interact_twin_gate(&match.obj, &match.env, 0, 1));
    hero.mp = 74.0f;
    match.at(11.0f);
    CHECK(hero.x == bottom.x && hero.mp == 74.0f);
    hero.mp = 75.0f;
    CHECK(d2_obj_interact_twin_gate(&match.obj, &match.env, 0, 1));
    match.at(14.0f);
    CHECK(hero.x == top.x && hero.y == top.y && hero.z == 128.0f && hero.mp == 0.0f);

    hero.mp = 100.0f;
    CHECK(d2_obj_interact_twin_gate(&match.obj, &match.env, 0, 0));
    D2Modifier stun{};
    stun.mod_id = 1;
    stun.duration = 1.0f;
    stun.state_mask = D2_STATE_STUNNED;
    CHECK(d2_mod_apply(&match.env.ext.mods[0], &stun, 0, 0.0f));
    match.at(14.5f);
    CHECK(match.obj.channels[0].kind == D2_OBJ_CHANNEL_NONE && hero.mp == 100.0f);
}

static void test_watchers() {
    Match match;
    D2ObjWatcher &watcher = match.obj.watchers[0];
    for (const D2ObjWatcher &site : match.obj.watchers) {
        CHECK(site.owner_team == -1 && site.active_timer == 0.0f && site.disabled_timer == 0.0f);
    }
    match.place(0, {watcher.x, watcher.y});
    match.place(5, {watcher.x, watcher.y});
    CHECK(!d2_obj_watcher_sees_point(&match.obj, 0, watcher.x, watcher.y));
    CHECK(d2_obj_interact_watcher(&match.obj, &match.env, 0, 0));
    CHECK(d2_obj_interact_watcher(&match.obj, &match.env, 5, 0));
    match.at(1.49f);
    CHECK(watcher.owner_team == -1);
    match.at(1.5f);
    CHECK(watcher.owner_team == 0 && watcher.active_timer == 420.0f);
    CHECK(watcher.disabled_timer == 0.0f);
    CHECK(d2_obj_watcher_sees_point(&match.obj, 0, watcher.x + 800.0f, watcher.y));
    CHECK(!d2_obj_watcher_sees_point(&match.obj, 0, watcher.x + 801.0f, watcher.y));
    CHECK(!d2_obj_watcher_sees_point(&match.obj, 1, watcher.x, watcher.y));
    CHECK(!d2_obj_interact_watcher(&match.obj, &match.env, 0, 0));
    match.at(421.49f);
    CHECK(d2_obj_watcher_sees_point(&match.obj, 0, watcher.x, watcher.y));
    match.at(421.5f);
    CHECK(watcher.owner_team == -1 && watcher.active_timer == 0.0f);

    CHECK(d2_obj_interact_watcher(&match.obj, &match.env, 0, 0));
    match.at(423.0f);
    CHECK(d2_obj_interact_watcher(&match.obj, &match.env, 5, 0));
    match.at(424.49f);
    CHECK(watcher.owner_team == 0);
    match.at(424.5f);
    CHECK(watcher.owner_team == -1 && watcher.active_timer == 0.0f && watcher.disabled_timer == 120.0f);
    CHECK(!d2_obj_watcher_sees_point(&match.obj, 0, watcher.x, watcher.y));
    CHECK(!d2_obj_interact_watcher(&match.obj, &match.env, 5, 0));
    match.at(544.49f);
    CHECK(!d2_obj_interact_watcher(&match.obj, &match.env, 0, 0));
    match.at(544.5f);
    CHECK(watcher.disabled_timer == 0.0f);
    CHECK(d2_obj_interact_watcher(&match.obj, &match.env, 5, 0));
    match.at(546.0f);
    CHECK(watcher.owner_team == 1 && d2_obj_watcher_sees_point(&match.obj, 1, watcher.x, watcher.y));
    CHECK(!d2_obj_watcher_sees_point(&match.obj, -1, watcher.x, watcher.y));
}

static void test_tormentor() {
    Match match;
    const float net_worth[D2_MAX_HEROES] = {4200, 1600, 1000, 2200, 3200, 800, 800, 800, 800, 800};
    D2ObjTormentor &tormentor = match.obj.tormentor;
    match.at(1199.99f);
    CHECK(!tormentor.alive);
    CHECK(!d2_obj_damage_tormentor(&match.obj, &match.env, 0, 9999.0f,
                                  D2_DMG_PURE, net_worth, nullptr).killed);
    match.at(1200.0f);
    CHECK(tormentor.alive && tormentor.side == 0 && tormentor.hp == 1.0f && tormentor.max_hp == 1.0f);
    CHECK(tormentor.pos.x == match.obj.tormentor_pits[0].x);
    CHECK(tormentor.barrier == 2500.0f && tormentor.max_barrier == 2500.0f);
    CHECK(tormentor.barrier_regen == 100.0f && tormentor.armor == 20.0f && tormentor.mr == 0.55f);

    match.place(0, tormentor.pos);
    match.place(1, {tormentor.pos.x + 1200.0f, tormentor.pos.y});
    match.place(5, {tormentor.pos.x, tormentor.pos.y + 1000.0f});
    match.place(3, {tormentor.pos.x + 1201.0f, tormentor.pos.y});
    match.place(2, tormentor.pos);
    match.env.heroes[2].alive = 0;
    match.env.heroes[5].magic_resist = 0.25f;
    auto reflect = [](D2EnvState *env, int slot, float raw_magic) {
        D2Hero &hero = env->heroes[slot];
        hero.hp -= raw_magic * (1.0f - hero.magic_resist);
    };
    D2ObjTormentorHit hit =
        d2_obj_damage_tormentor(&match.obj, &match.env, 0, 220.0f, D2_DMG_PHYSICAL, net_worth, reflect);
    CHECK(!hit.killed && hit.reflected_hero_mask == ((1u << 0) | (1u << 1) | (1u << 5)));
    CHECK(near(hit.reflected_magic_per_hero, 66.0f));
    CHECK(near(match.env.heroes[0].hp, 1934.0f) && near(match.env.heroes[1].hp, 1934.0f));
    CHECK(match.env.heroes[2].hp == 2000.0f && match.env.heroes[3].hp == 2000.0f);
    CHECK(near(match.env.heroes[5].hp, 1950.5f));
    CHECK(near(tormentor.barrier, 2400.0f) && tormentor.hp == 1.0f);
    hit = d2_obj_damage_tormentor(&match.obj, &match.env, 0, 200.0f, D2_DMG_MAGICAL, net_worth, nullptr);
    CHECK(near(tormentor.barrier, 2310.0f) && near(hit.reflected_magic_per_hero, 60.0f));
    match.at(1201.0f);
    CHECK(near(tormentor.barrier, 2410.0f));
    match.at(1202.0f);
    CHECK(tormentor.barrier == 2500.0f);

    match.at(1500.0f);
    CHECK(tormentor.alive && tormentor.side == 1 && tormentor.pos.x == match.obj.tormentor_pits[1].x);
    match.place(0, tormentor.pos);
    match.obj.has_shard[2] = 1;
    hit = d2_obj_damage_tormentor(&match.obj, &match.env, 0, 2500.0f, D2_DMG_PURE, net_worth, nullptr);
    CHECK(!hit.killed && tormentor.barrier == 0.0f && tormentor.hp == 1.0f);
    hit = d2_obj_damage_tormentor(&match.obj, &match.env, 0, 1.0f, D2_DMG_PURE, net_worth, nullptr);
    CHECK(hit.killed && !tormentor.alive && tormentor.death_count == 1);
    CHECK(hit.shard_recipient == 1 && match.obj.has_shard[1] && !match.obj.has_shard[0]);
    CHECK(match.env.heroes[0].gold == 250.0f && match.env.heroes[1].gold == 0.0f);
    CHECK(match.env.heroes[5].gold == 0.0f);
    match.at(2099.99f);
    CHECK(!tormentor.alive);
    match.at(2100.0f);
    CHECK(tormentor.alive && tormentor.hp == 1.0f);
    CHECK(tormentor.barrier == 2700.0f && tormentor.barrier_regen == 200.0f);
    CHECK(tormentor.side == 1);
    match.place(1, tormentor.pos);
    hit = d2_obj_damage_tormentor(&match.obj, &match.env, 0, 100.0f, D2_DMG_PURE, net_worth, nullptr);
    CHECK(near(hit.reflected_magic_per_hero, 50.0f) && hit.reflected_hero_mask == 3u);
    match.at(2100.25f);
    CHECK(near(tormentor.barrier, 2650.0f));
    for (int i = 0; i < 5; ++i) match.obj.has_shard[i] = 1;
    hit = d2_obj_damage_tormentor(&match.obj, &match.env, 0, 5000.0f, D2_DMG_PURE, net_worth, nullptr);
    CHECK(hit.killed && hit.shard_recipient == -1 && tormentor.death_count == 2);
    CHECK(match.env.heroes[0].gold == 780.0f);
    for (int i = 1; i < 5; ++i) CHECK(match.env.heroes[i].gold == 280.0f);
    CHECK(match.env.heroes[5].gold == 0.0f);
}

static void test_outposts() {
    Match match;
    D2ObjLayout742 layout = D2_OBJ_LAYOUT_742_HOST[0];
    layout.outposts[0] = {-3100.0f, -4000.0f};
    d2_obj_init(&match.obj, 2, &layout);
    D2ObjPoint pos = match.obj.outposts[0].pos;
    CHECK(pos.x == -3100.0f && pos.y == -4000.0f);
    float x = 0.0f;
    float y = 0.0f;
    CHECK(d2_obj_outpost_tp_target(&match.obj, 0, 0, &x, &y));
    CHECK(x == pos.x && y == pos.y);
    CHECK(!d2_obj_outpost_tp_target(&match.obj, 1, 0, &x, &y));
    CHECK(!d2_obj_outpost_tp_target(&match.obj, 0, -1, &x, &y));
    CHECK(d2_obj_outpost_sees_point(&match.obj, 0, pos.x, pos.y + 700.0f));
    CHECK(!d2_obj_outpost_sees_point(&match.obj, 0, pos.x, pos.y + 701.0f));

    match.place(5, pos);
    match.env.num_towers = 2;
    match.env.towers[0].team = 0;
    match.env.towers[0].tier = 2;
    match.env.towers[0].alive = 1;
    match.env.towers[1].team = 1;
    match.env.towers[1].tier = 2;
    CHECK(!d2_obj_interact_outpost(&match.obj, &match.env, 5, 0));
    match.env.towers[0].alive = 0;
    CHECK(d2_obj_interact_outpost(&match.obj, &match.env, 5, 0));
    match.at(3.99f);
    CHECK(match.obj.outposts[0].owner_team == 0);
    match.at(4.0f);
    CHECK(match.obj.outposts[0].owner_team == 1);
    CHECK(!d2_obj_outpost_tp_target(&match.obj, 0, 0, &x, &y));
    CHECK(d2_obj_outpost_tp_target(&match.obj, 1, 0, &x, &y));
    CHECK(x == pos.x && y == pos.y);
    CHECK(d2_obj_outpost_sees_point(&match.obj, 1, pos.x, pos.y));
    CHECK(!d2_obj_outpost_sees_point(&match.obj, 0, pos.x, pos.y));

    match.place(0, pos);
    CHECK(d2_obj_interact_outpost(&match.obj, &match.env, 0, 0));
    d2_obj_interrupt_channel(&match.obj, 0);
    match.at(8.0f);
    CHECK(match.obj.outposts[0].owner_team == 1);
    CHECK(d2_obj_interact_outpost(&match.obj, &match.env, 0, 0));
    match.at(12.0f);
    CHECK(match.obj.outposts[0].owner_team == 0);
}

int main() {
    test_bounty_and_water();
    test_power_rune_schedule();
    test_power_rune_effects();
    test_wisdom();
    test_lotus_pools();
    test_twin_gates();
    test_watchers();
    test_tormentor();
    test_outposts();

    std::printf("Objective checks: %d passed, %d failed\n", passed, failed);
    return failed != 0;
}
