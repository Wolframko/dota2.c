#include "systems/sys_lane_rules.cuh"
#include <cstdio>
#include <type_traits>

static_assert(std::is_pod<D2LaneRulesState>::value, "Lane state must remain POD");
static int passed, failed;
#define CHECK(expr) do { if (expr) ++passed; else { ++failed; \
    std::fprintf(stderr, "FAIL %s:%d %s\n", __func__, __LINE__, #expr); } } while (0)

static D2Hero &hero(D2EnvState &e, int i, float x) {
    D2Hero &h = e.heroes[i];
    h.alive = 1;
    h.team = i >= 5;
    h.x = x;
    h.level = 1;
    h.vis_mask = 3;
    return h;
}

static D2Creep &creep(D2EnvState &e, int i, int team, float x) {
    D2Creep &c = e.creeps[i];
    c.alive = 1;
    c.team = team;
    c.x = x;
    c.aggro_hero = -1;
    return c;
}

static void test_aggro() {
    D2EnvState e = {};
    D2LaneRulesState lr = {};
    D2Hero &a = hero(e, 0, 100);
    hero(e, 1, 100);
    hero(e, 5, 7900);
    creep(e, 0, 1, 400).y = 400;
    creep(e, 1, 1, -399);
    creep(e, 2, 1, 601);
    creep(e, 3, 0, 100);
    creep(e, 4, 1, 100).is_neutral = 1;
    creep(e, 5, 1, 100).alive = 0;
    D2Action order = {D2_CMD_ATTACK_CREEP, 0, 0, 5};
    CHECK(!d2_lane_trigger_creep_aggro(&e, &lr, 0, &order));
    order.cmd = D2_CMD_ATTACK_HERO;
    order.target_idx = 1;
    CHECK(!d2_lane_trigger_creep_aggro(&e, &lr, 0, &order));
    order.target_idx = 5;
    a.vis_mask = 1;
    CHECK(!d2_lane_trigger_creep_aggro(&e, &lr, 0, &order) && !lr.hero_aggro_cd[0]);
    a.vis_mask = 2;
    CHECK(d2_lane_trigger_creep_aggro(&e, &lr, 0, &order) == 2);
    CHECK(e.creeps[0].aggro_hero == 0 && e.creeps[0].aggro_timer == 2.3f);
    CHECK(e.creeps[1].aggro_hero == 0 && lr.hero_aggro_cd[0] == 3);
    CHECK(e.creeps[2].aggro_hero == -1 && e.creeps[3].aggro_hero == -1);
    CHECK(e.creeps[4].aggro_hero == -1 && e.creeps[5].aggro_hero == -1);
    CHECK(d2_lane_trigger_creep_aggro(&e, &lr, 1, &order) == 2);
    for (int i = 0; i < 89; ++i) d2_lane_tick(&lr, i * D2_DT);
    CHECK(!d2_lane_trigger_creep_aggro(&e, &lr, 0, &order) && e.creeps[0].aggro_hero == 1);
    d2_lane_tick(&lr, 3);
    CHECK(d2_lane_trigger_creep_aggro(&e, &lr, 0, &order) == 2);
    order.target_idx = 0;
    CHECK(!d2_lane_trigger_creep_aggro(&e, &lr, 5, &order) && lr.hero_aggro_cd[5] == 3);
}

static void test_towers() {
    D2EnvState e = {};
    D2LaneRulesState lr = {};
    D2Tower &t = e.towers[1];
    t.alive = 1;
    t.attack_range = 700;
    hero(e, 0, -200);
    D2Hero &h = hero(e, 5, 700);
    h.attack_target_kind = 1;
    h.attack_target_idx = 0;
    D2Hero &other = hero(e, 6, 150);
    other.attack_target_kind = 3;
    other.attack_target_idx = 1;
    creep(e, 0, 0, 100);
    D2Creep &c = creep(e, 1, 1, 50);
    creep(e, 2, 1, 10);
    creep(e, 3, 1, 5);
    lr.creep[1].target_kind = 2;
    lr.creep[1].target_idx = 0;
    lr.creep[3].flags = D2_LANE_SIEGE;
    lr.creep[3].target_kind = 1;
    lr.creep[3].target_idx = 0;
    hero(e, 7, 25);
    CHECK(d2_lane_select_tower_target(&e, 1, &lr) == 1 && t.target_idx == 5);
    c.aggro_timer = 2;
    c.aggro_hero = 0;
    CHECK(d2_lane_select_tower_target(&e, 1, &lr) == 1 && t.target_idx == 5);
    t.target_kind = 0;
    CHECK(d2_lane_select_tower_target(&e, 1, &lr) == 2 && t.target_idx == 1);
    c.aggro_timer = 0;
    h.x = 701;
    CHECK(d2_lane_select_tower_target(&e, 1, &lr) == 2 && t.target_idx == 1);
    c.x = 701;
    CHECK(d2_lane_select_tower_target(&e, 1, &lr) == 1 && t.target_idx == 6);
    c.x = 50;
    D2Modifier &mod = e.ext.mods[6].mods[0];
    mod.active = 1;
    mod.state_mask = D2_STATE_INVULN;
    CHECK(d2_lane_select_tower_target(&e, 1, &lr) == 2 && t.target_idx == 1);
    lr.creep[1].flags = D2_LANE_INVULN;
    CHECK(d2_lane_select_tower_target(&e, 1, &lr) == 2 && t.target_idx == 2);
    e.creeps[2].alive = 0;
    CHECK(d2_lane_select_tower_target(&e, 1, &lr) == 1 && t.target_idx == 7);
    e.heroes[7].aegis_reincarnate_timer = 1;
    CHECK(d2_lane_select_tower_target(&e, 1, &lr) == 2 && t.target_idx == 3);
    t.target_kind = 0;
    e.creeps[2].alive = 1;
    lr.creep[3].target_kind = 3;
    lr.creep[3].target_idx = 1;
    CHECK(d2_lane_select_tower_target(&e, 1, &lr) == 2 && t.target_idx == 3);
    t.alive = 0;
    CHECK(!d2_lane_select_tower_target(&e, 1, &lr) && t.target_idx == -1);
}

static void test_deaggro() {
    D2EnvState e = {};
    D2LaneRulesState lr = {};
    D2Tower &t = e.towers[0];
    t.alive = 1;
    t.attack_range = 700;
    D2Hero &h = hero(e, 5, 500);
    CHECK(d2_lane_select_tower_target(&e, 0) == 1 && t.target_idx == 5);
    D2Creep &ally = creep(e, 0, 1, 701);
    h.attack_target_kind = 2;
    h.attack_target_idx = 0;
    CHECK(!d2_lane_tower_deaggro(&e, 0, 5) && t.target_kind == 1);
    ally.x = 700;
    ally.team = 0;
    CHECK(!d2_lane_tower_deaggro(&e, 0, 5));
    ally.team = 1;
    lr.creep[0].flags = D2_LANE_INVULN;
    CHECK(!d2_lane_tower_deaggro(&e, 0, 5, &lr) && t.target_idx == 5);
    lr.creep[0].flags = 0;
    CHECK(!d2_lane_tower_deaggro(&e, 0, 6));
    CHECK(d2_lane_tower_deaggro(&e, 0, 5) && t.target_kind == 2 && t.target_idx == 0);
    CHECK(!d2_lane_tower_deaggro(&e, 0, 5));
}

static void test_miss_and_vision() {
    uint32_t rng = 0;
    CHECK(!d2_lane_roll_uphill_miss(&rng, 0, 0, 100, 0));
    CHECK(!d2_lane_roll_uphill_miss(&rng, 900, 100, 132, 0));
    CHECK(!d2_lane_roll_uphill_miss(&rng, 900, 100, 0, 0));
    CHECK(!d2_lane_roll_uphill_miss(&rng, 900, 0, 100, 1) && rng == 0);
    CHECK(d2_lane_roll_uphill_miss(&rng, 900, 100, 132.01f, 0) && rng == 1013904223u);
    int misses = 0;
    for (int i = 0; i < 100000; ++i) misses += d2_lane_roll_uphill_miss(&rng, 900, 0, 128, 0);
    CHECK(misses > 24500 && misses < 25500);

    // Consecutive outputs bracketing the 25% threshold.
    rng = 0x66f5b720u;
    CHECK(d2_lane_roll_uphill_miss(&rng, 900, 0, 128, 0) && rng == 0x3fffffffu);
    rng = 0x65d60fe5u;
    CHECK(!d2_lane_roll_uphill_miss(&rng, 900, 0, 128, 0) && rng == 0x40000000u);

    D2LaneRulesState lr = {};
    CHECK(!d2_lane_is_night(&lr, 0) && !d2_lane_is_night(&lr, 299.99f));
    CHECK(d2_lane_is_night(&lr, 300) && d2_lane_is_night(&lr, 599.99f));
    CHECK(!d2_lane_is_night(&lr, 600) && d2_lane_is_night(&lr, 900));
    lr.forced_night_timer = 2 * D2_DT;
    CHECK(d2_lane_is_night(&lr, 10));
    CHECK(d2_lane_hero_vision_radius(&lr, 1800, 750) == 750);
    d2_lane_tick(&lr, 10);
    CHECK(lr.is_night && lr.forced_night && d2_lane_hero_vision_radius(&lr, 900, 1800) == 1800);
    d2_lane_tick(&lr, 10 + D2_DT);
    CHECK(!lr.is_night && !lr.forced_night && d2_lane_hero_vision_radius(&lr, 900, 1800) == 900);
    d2_lane_tick(&lr, 300);
    CHECK(d2_lane_hero_vision_radius(&lr, 1800, 800) == 800);
}

static void test_trees() {
    D2MapData m = {};
    D2LaneRulesState lr = {};
    D2EnvState e = {};
    m.num_trees = 3;
    m.tree_x[0] = 100;
    m.tree_x[1] = 200;
    m.tree_x[2] = 150;
    m.tree_y[2] = 33;
    CHECK(!d2_lane_tree_is_alive(&m, &lr, -1) && !d2_lane_cut_tree(&m, &lr, 3));
    CHECK(d2_lane_los_blocked_by_live_trees(&m, &lr, 0, 0, 300, 0));
    CHECK(!d2_lane_los_blocked_by_live_trees(&m, &lr, 0, 0, 50, 0));
    CHECK(d2_lane_cut_tree(&m, &lr, 0) && lr.tree_cut_mask[0] == 1);
    CHECK(!d2_lane_cut_tree(&m, &lr, 0) && lr.cut_count == 1 && lr.cut_tree_timer[0] == 300);
    CHECK(d2_lane_los_blocked_by_live_trees(&m, &lr, 300, 0, 0, 0));
    CHECK(d2_lane_cut_trees_in_radius(&m, &lr, 250, 0, 50) == 1);
    CHECK(!d2_lane_los_blocked_by_live_trees(&m, &lr, 0, 0, 300, 0));
    CHECK(d2_lane_los_blocked_by_live_trees(&m, &lr, 150, -100, 150, 100));
    for (int i = 0; i < 8999; ++i) d2_lane_tick_trees(&m, &lr, &e);
    CHECK(lr.cut_count == 2 && lr.tree_cut_mask[0] == 3);
    hero(e, 5, 264);
    hero(e, 0, 100).alive = 0;
    d2_lane_tick_trees(&m, &lr, &e);
    CHECK(lr.cut_count == 1 && lr.tree_cut_mask[0] == 2 && lr.cut_tree_idx[0] == 1);
    CHECK(d2_lane_los_blocked_by_live_trees(&m, &lr, 0, 0, 150, 0));
    d2_lane_tick_trees(&m, &lr, &e, 30);
    CHECK(!d2_lane_tree_is_alive(&m, &lr, 1));
    e.heroes[5].x += 0.01f;
    d2_lane_tick_trees(&m, &lr, &e);
    CHECK(lr.cut_count == 0 && lr.tree_cut_mask[0] == 0);

    m.num_trees = D2_MAX_TREES;
    CHECK(d2_lane_cut_tree(&m, &lr, 2047) && lr.tree_cut_mask[31] == (1ull << 63));
    CHECK(d2_lane_cut_trees_in_radius(&m, &lr, 0, 0, 0) == 63);
    CHECK(!d2_lane_cut_tree(&m, &lr, 1) && d2_lane_tree_is_alive(&m, &lr, 1));
    CHECK(!d2_lane_cut_tree(&m, &lr, 2048));
    d2_lane_tick_trees(&m, &lr, &e, 300);
    CHECK(lr.cut_count == 0 && lr.tree_cut_mask[31] == 0 && lr.tree_cut_mask[1] == 0);
    CHECK(d2_lane_cut_tree(&m, &lr, 64) && lr.tree_cut_mask[1] == 1);
}

static void test_camps() {
    D2EnvState e = {};
    D2LaneRulesState lr = {};
    const int centers[9][2] = {
        {4200,3000}, {3000,4200}, {3200,2200}, {2200,3200}, {5000,3600},
        {3600,5000}, {5200,4200}, {4200,5200}, {2000,3800}
    };
    for (int i = 0; i < D2_MAX_CAMPS; ++i) {
        int sign = i < 9 ? -1 : 1;
        const D2CampBox &b = D2_LANE_CAMP_BOXES[i];
        CHECK((b.min_x + b.max_x) == 2 * sign * centers[i%9][0] &&
              (b.min_y + b.max_y) == 2 * sign * centers[i%9][1]);
    }
    D2CampBox b = D2_LANE_CAMP_BOXES[17];
    CHECK(!d2_lane_should_spawn_camp(&e, &lr, -1) && !d2_lane_should_spawn_camp(&e, &lr, 18));
    CHECK(d2_lane_should_spawn_camp(&e, &lr, 17));
    D2Hero &h = hero(e, 9, b.min_x);
    h.y = b.max_y;
    CHECK(!d2_lane_should_spawn_camp(&e, &lr, 17));
    h.alive = 0;
    D2Creep &c = creep(e, 63, 0, b.max_x);
    c.y = b.min_y;
    CHECK(d2_lane_camp_box_blocked(&e, 17));
    c.is_neutral = 1;
    c.camp_id = 17;
    CHECK(d2_lane_camp_box_blocked(&e, 17));
    c.y -= 1;
    lr.camp_stack_count[17] = 3;
    CHECK(d2_lane_should_spawn_camp(&e, &lr, 17));
    D2Ward &w = e.wards[15];
    w.x = 2000;
    w.y = 3800;
    w.active = 1;
    CHECK(!d2_lane_should_spawn_camp(&e, &lr, 17));
    w.active = 0;
    CHECK(d2_lane_should_spawn_camp(&e, &lr, 17));
    lr.camp_stack_count[17] = 4;
    CHECK(!d2_lane_should_spawn_camp(&e, &lr, 17));
}

static void test_gold() {
    D2EnvState e = {};
    D2LaneRulesState lr = {};
    d2_lane_add_gold(&e, &lr, 0, 150, 1);
    d2_lane_add_gold(&e, &lr, 0, 100, 0);
    CHECK(e.heroes[0].gold == 250);
    CHECK(!d2_lane_spend_gold(&e, &lr, 0, 251) && e.heroes[0].gold == 250);
    CHECK(!d2_lane_spend_gold(&e, &lr, 0, -1));
    CHECK(d2_lane_spend_gold(&e, &lr, 0, 60) && lr.unreliable_gold[0] == 40 && lr.reliable_gold[0] == 150);
    CHECK(d2_lane_apply_death_gold_loss(&e, &lr, 0, 439) == 10 && e.heroes[0].gold == 180);
    CHECK(d2_lane_spend_gold(&e, &lr, 0, 45) && lr.reliable_gold[0] == 135 && !lr.unreliable_gold[0]);
    d2_lane_add_gold(&e, &lr, 0, 5, 0);
    CHECK(d2_lane_apply_death_gold_loss(&e, &lr, 0, 5000) == 5 && e.heroes[0].gold == 135);
    CHECK(d2_lane_apply_death_gold_loss(&e, &lr, 0, 5000) == 0 && lr.reliable_gold[0] == 135);
}

static void test_bounty() {
    D2EnvState e = {};
    D2LaneRulesState lr = {};
    hero(e, 0, 0);
    hero(e, 1, 1500);
    hero(e, 2, 1501);
    hero(e, 3, 100);
    hero(e, 4, 200).alive = 0;
    hero(e, 5, 0).level = 10;
    hero(e, 6, 20);
    lr.kill_streak[5] = 3;
    d2_lane_record_assist(&lr, 3, 5);
    CHECK(lr.assist_ticks[3][5] == 600);
    d2_lane_tick(&lr, 0);
    d2_lane_record_assist(&lr, 1, 5);
    for (int i = 0; i < 599; ++i) d2_lane_tick(&lr, (i + 1) * D2_DT);
    CHECK(lr.assist_ticks[1][5] == 1 && lr.assist_ticks[3][5] == 0);
    d2_lane_record_assist(&lr, 2, 5);
    d2_lane_record_assist(&lr, 4, 5);
    d2_lane_record_assist(&lr, 6, 5);
    d2_lane_record_assist(&lr, 1, 6);
    CHECK(d2_lane_award_kill_assist(&e, &lr, 0, 5, 10000, 8000) == 3);
    CHECK(lr.reliable_gold[0] == 265 && lr.kill_streak[0] == 1 && lr.kill_streak[5] == 0);
    CHECK(lr.unreliable_gold[0] == 225 && e.heroes[0].gold == 490 && e.heroes[1].gold == 225);
    CHECK(e.heroes[0].xp == 707.5f && e.heroes[1].xp == 707.5f);
    CHECK(!e.heroes[2].gold && !e.heroes[3].xp && !e.heroes[4].gold && !e.heroes[6].xp);
    CHECK(!lr.assist_ticks[1][5] && !lr.assist_ticks[2][5] && lr.assist_ticks[1][6] == 600);
    lr.kill_streak[5] = 20;
    e.heroes[0].x = 1600;
    CHECK(!d2_lane_award_kill_assist(&e, &lr, 0, 5, 0, 0) && lr.reliable_gold[0] == 1020);
    CHECK(!d2_lane_award_kill_assist(&e, &lr, 0, 1, 0, 0) && lr.kill_streak[0] == 2);
    e.heroes[0].x = 0;
    CHECK(d2_lane_award_kill_assist(&e, &lr, 0, 5, 0, 50000) == 1);
    CHECK(lr.reliable_gold[0] == 1225 && e.heroes[0].xp == 5565.5f);
}

static void test_waves() {
    CHECK(d2_lane_wave_composition(0).melee == 3 && d2_lane_wave_composition(0).ranged == 1);
    CHECK(!d2_lane_wave_composition(2).flagbearer && d2_lane_wave_composition(4).flagbearer);
    CHECK(!d2_lane_wave_composition(5).flagbearer && d2_lane_wave_composition(6).flagbearer);
    CHECK(!d2_lane_wave_composition(0).siege && !d2_lane_wave_composition(9).siege);
    CHECK(d2_lane_wave_composition(10).siege && !d2_lane_wave_composition(11).siege);
    CHECK(d2_lane_wave_composition(20).siege && d2_lane_wave_composition(20).flagbearer);
    CHECK(d2_lane_wave_composition(29).melee == 3 && d2_lane_wave_composition(30).melee == 4);
    CHECK(d2_lane_wave_composition(59).melee == 4 && d2_lane_wave_composition(60).melee == 5);
    CHECK(d2_lane_wave_composition(79).ranged == 1 && d2_lane_wave_composition(80).ranged == 2);
    CHECK(d2_lane_wave_composition(89).melee == 5 && d2_lane_wave_composition(90).melee == 6);
}

int main() {
    test_aggro();
    test_towers();
    test_deaggro();
    test_miss_and_vision();
    test_trees();
    test_camps();
    test_gold();
    test_bounty();
    test_waves();
    std::printf("Lane rules: %d passed, %d failed, state %zu bytes\n", passed, failed, sizeof(D2LaneRulesState));
    return failed ? 1 : 0;
}
