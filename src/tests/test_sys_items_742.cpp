#include "items/item_registry_ext.cuh"
#include "systems/sys_items_742.cuh"
#include <cmath>
#include <cstdio>
#include <cstring>

static int checks, failed, suites;
#define CHECK(expr) do { ++checks; if (!(expr)) { \
    std::fprintf(stderr, "%s:%d: %s\n", __func__, __LINE__, #expr); ++failed; } } while (0)
#define CLOSE(a,b) CHECK(std::fabs((a) - (b)) < 0.001f)
#define ITEM(name) D2_ITEM742_##name

static D2ItemStatTotals742 stats(const D2Inventory742 &v, int melee = 1) {
    D2ItemStatTotals742 result;
    d2_inv742_compute_stats(&v, melee, &result);
    return result;
}

static void registry() {
    const int dota_ids[] = {
        0, 63,50,180,48,36,73,75,77,178,569,102,263,100,610,254,92,267,79,231,90,
        242,229,226,37,256,1,600,603,604,152,249,147,123,116,154,273,277,151,252,939,
        174,1097,166,158,1466,145,137,168,141,135,139,160,156,114,112,119,96,98,250,
        225,208,110,204,176,235,121
    };
    static_assert(sizeof(dota_ids)/sizeof(int) == D2_NUM_ITEMS_EXT_742);
    for (int i = 1; i < D2_NUM_ITEMS_EXT_742; ++i) {
        int id = d2_item742_from_ext_id(i);
        CHECK(id == i && d2_item742_to_ext_id(id) == i);
        CHECK(d2_item742_spec(id)->dota_id == dota_ids[i]);
    }
    CHECK(!d2_item742_from_ext_id(-1) && !d2_item742_to_ext_id(67));
    CHECK(!d2_item742_spec(-1)->id && !d2_item742_spec(D2_NUM_ITEMS_742)->id);
    int artifacts = 0, enchants = 0, shop = 0, recipes = 0;
    for (int i = 1; i < D2_NUM_ITEMS_742; ++i) {
        auto s = d2_item742_spec(i);
        CHECK(s->id == i && s->dota_id > 0);
        CHECK(s->comp_count <= 4 && s->neutral_tier <= 4);
        artifacts += !!(s->flags & ITEM(NEUTRAL_ARTIFACT));
        enchants += !!(s->flags & ITEM(NEUTRAL_ENCHANT));
        int price = s->recipe_cost;
        for (int j = 0; j < 4; ++j) {
            CHECK(j < s->comp_count ? (s->comps[j] > 0 && s->comps[j] < D2_NUM_ITEMS_742) : !s->comps[j]);
            price += d2_item742_spec(s->comps[j])->cost;
        }
        D2Inventory742 v = {};
        float gold = 10000;
        if (s->flags & ITEM(NO_BUY)) {
            CHECK(!d2_inv742_buy(&v, &gold, i, 1, 1, 0) && gold == 10000);
        } else {
            ++shop;
            CHECK(d2_inv742_buy(&v, &gold, i, 0, 1, 0));
            CHECK(v.main_slots[0] == i && gold == 10000 - s->cost);
            if (s->comp_count) CHECK(price == s->cost);
        }
        if (s->comp_count) {
            ++recipes;
            v = {};
            for (int j = 0; j < s->comp_count; ++j) v.main_slots[j] = s->comps[j];
            gold = (float)s->recipe_cost;
            if (s->recipe_cost) CHECK(d2_inv742_buy(&v, &gold, i, 1, 0, 1));
            else CHECK(d2_inv742_try_combine(&v, 0) == 1);
            CHECK(v.main_slots[0] == i && gold == 0);
        }
    }
    CHECK(shop == 191 && shop == D2_NUM_SHOP_ITEMS_742);
    CHECK(artifacts == 48 && artifacts == D2_NUM_NEUTRAL_ARTIFACTS_742);
    CHECK(enchants == 34 && enchants == D2_NUM_NEUTRAL_ENCHANTS_742);
    CHECK(D2_NUM_ITEMS_742 - 1 - artifacts - enchants >= 200);
    CHECK(recipes == 120);
    std::printf("%d items (%d shop, %d non-shop, %d artifacts, %d enchants), %d recipes\n",
                D2_NUM_ITEMS_742-1, shop, D2_NUM_ITEMS_742-1-shop-artifacts-enchants, artifacts, enchants, recipes);
}

static void recipes() {
    struct Recipe { int id, cost, fee, count, a, b, c; };
    const Recipe expected[] = {
        {ITEM(BKB),4050,1450,2,ITEM(MITHRIL_HAMMER),ITEM(OGRE_AXE),0},
        {ITEM(MANTA),4550,1550,2,ITEM(YASHA),ITEM(DIADEM),0},
        {ITEM(POWER_TREADS),1400,0,3,ITEM(BOOTS),ITEM(GLOVES),ITEM(BELT_OF_STRENGTH)},
        {ITEM(DAEDALUS),5200,1000,2,ITEM(LESSER_CRIT),ITEM(DEMON_EDGE),0},
        {ITEM(BLINK),2250,0,0,0,0,0},
        {ITEM(SHIVAS_GUARD),4500,1250,3,ITEM(PLATEMAIL),ITEM(SPLINTMAIL),ITEM(CHASM_STONE)},
        {ITEM(DAGON_5),7400,1100,1,ITEM(DAGON_4),0,0},
        {ITEM(TRAVEL_BOOTS_2),4500,2000,1,ITEM(TRAVEL_BOOTS),0,0}
    };
    for (auto r : expected) {
        auto s = d2_item742_spec(r.id);
        CHECK(s->cost == r.cost && s->recipe_cost == r.fee && s->comp_count == r.count);
        CHECK(s->comps[0] == r.a && s->comps[1] == r.b && s->comps[2] == r.c);
    }
    CHECK(d2_item742_spec(ITEM(BLINK))->cast_range == 1200);
    CHECK(d2_item742_spec(ITEM(BKB))->mana_cost == 50);
    CHECK(d2_item742_spec(ITEM(DAGON_5))->cd == 15 && d2_item742_spec(ITEM(DAGON_5))->int_ == 10);
    CHECK(d2_item742_spec(ITEM(POWER_TREADS))->alt_comps[0][2] == ITEM(ROBE));
    CHECK(d2_item742_spec(ITEM(POWER_TREADS))->alt_comps[1][2] == ITEM(BOOTS_OF_ELVES));
}

static void upgrades() {
    D2Inventory742 v = {};
    float g = 4050;
    CHECK(d2_inv742_buy(&v, &g, ITEM(OGRE_AXE), 1, 0, 1));
    CHECK(d2_inv742_buy(&v, &g, ITEM(MITHRIL_HAMMER), 1, 0, 2));
    CHECK(g == 1450 && !d2_inv742_try_combine(&v, 1));
    auto before = v;
    g = 1449;
    CHECK(!d2_inv742_buy(&v, &g, ITEM(BKB), 1, 0, 3));
    CHECK(!std::memcmp(&v, &before, sizeof(v)) && g == 1449);
    g = 1450;
    CHECK(d2_inv742_buy(&v, &g, ITEM(BKB), 1, 0, 3));
    CHECK(g == 0 && v.main_slots[0] == ITEM(BKB) && !v.main_slots[1]);
    CHECK(v.main_buy_time[0] == 3);
    v = {};
    g = 4550;
    CHECK(d2_inv742_buy(&v, &g, ITEM(YASHA), 1, 0, 0));
    CHECK(g == 2550 && d2_inv742_buy(&v, &g, ITEM(MANTA), 1, 0, 2));
    CHECK(!g && v.main_slots[0] == ITEM(MANTA));
    v = {};
    g = 5200;
    CHECK(!d2_inv742_buy(&v, &g, ITEM(DEMON_EDGE), 1, 0, 0));
    CHECK(!d2_inv742_buy(&v, &g, ITEM(DAEDALUS), 1, 0, 0));
    CHECK(d2_inv742_buy(&v, &g, ITEM(DEMON_EDGE), 0, 1, 0));
    CHECK(d2_inv742_buy(&v, &g, ITEM(DAEDALUS), 1, 0, 0) && !g);
    v = {};
    g = 7400;
    CHECK(!d2_inv742_buy(&v, &g, ITEM(DAGON_5), 1, 0, 0));
    CHECK(d2_inv742_buy(&v, &g, ITEM(POINT_BOOSTER), 0, 1, 0));
    CHECK(d2_inv742_buy(&v, &g, ITEM(DAGON_5), 1, 0, 1) && !g);
    v = {};
    v.main_slots[1] = ITEM(MAGIC_STICK);
    v.main_charges[1] = 7;
    v.stash[3] = ITEM(BRANCHES);
    g = 205;
    CHECK(!d2_inv742_buy(&v, &g, ITEM(MAGIC_WAND), 0, 0, 1));
    CHECK(d2_inv742_buy(&v, &g, ITEM(MAGIC_WAND), 1, 0, 1));
    CHECK(!g && !v.stash[3] && v.main_charges[0] == 7);
    v = {};
    v.main_slots[3] = ITEM(SANGE);
    v.stash[5] = ITEM(YASHA);
    CHECK(!d2_inv742_try_combine(&v, 0));
    CHECK(d2_inv742_try_combine(&v, 1) && v.main_slots[3] == ITEM(SANGE_AND_YASHA) && !v.stash[5]);
    v = {};
    for (int &id : v.main_slots) id = ITEM(FAMANGO);
    CHECK(d2_inv742_try_combine(&v, 0) == 3);
    CHECK(v.main_slots[0] == ITEM(GREATER_FAMANGO) && v.main_charges[0] == 1);
}

static void toggles() {
    const int parts[] = {ITEM(BELT_OF_STRENGTH),ITEM(ROBE),ITEM(BOOTS_OF_ELVES)};
    for (int attr : parts) {
        D2Inventory742 v = {};
        float g = 1400;
        CHECK(d2_inv742_buy(&v, &g, ITEM(BOOTS), 1, 0, 0));
        CHECK(d2_inv742_buy(&v, &g, attr, 1, 0, 0));
        CHECK(d2_inv742_buy(&v, &g, ITEM(GLOVES), 1, 0, 0));
        CHECK(!g && v.main_slots[0] == ITEM(POWER_TREADS));
        CHECK(stats(v).str == 10 && stats(v).as == 25 && stats(v).ms_flat == 55 && stats(v,0).ms_flat == 45);
        CHECK(d2_inv742_toggle(&v,0) && v.pt_attr == 2 && stats(v).int_ == 10 && !stats(v).str);
        CHECK(d2_inv742_toggle(&v,0) && v.pt_attr == 1 && stats(v).agi == 10 && !stats(v).int_);
        CHECK(d2_inv742_toggle(&v,0) && !v.pt_attr && stats(v).str == 10);
        v = {};
        v.main_slots[0] = attr;
        g = 950;
        CHECK(d2_inv742_buy(&v,&g,ITEM(POWER_TREADS),1,0,0) && !g);
    }
    D2Inventory742 v = {};
    v.main_slots[3] = ITEM(ARMLET);
    float hp = 100;
    CHECK(d2_inv742_toggle_hp(&v,3,&hp) && hp == 650 && v.armlet_on);
    CHECK(stats(v).str == 25 && stats(v).armor == 10 && stats(v).dmg == 50);
    d2_inv742_tick(&v,1,&hp,1550,nullptr,0,0);
    CHECK(hp == 605);
    d2_inv742_tick(&v,30,&hp,1550,nullptr,0,0);
    CHECK(hp == 1);
    CHECK(d2_inv742_toggle_hp(&v,3,&hp) && hp == 1 && !v.armlet_on && !stats(v).str);
    CHECK(d2_inv742_toggle(&v,3));
    d2_inv742_tick(&v,0,&hp,1550,nullptr,0,0);
    CHECK(hp == 551);
    CHECK(d2_inv742_swap(&v,3,7,0) && !v.armlet_on);
    d2_inv742_tick(&v,0,&hp,1000,nullptr,0,0);
    CHECK(hp == 1);
}

static void slots() {
    D2Inventory742 v = {};
    float g = 5000;
    CHECK(d2_inv742_buy(&v,&g,ITEM(BKB),1,0,20));
    v.main_cd[0] = 15;
    v.main_charges[0] = 2;
    v.stash[1] = ITEM(BKB);
    CHECK(d2_inv742_swap(&v,0,8,0) && stats(v).str == 0);
    d2_inv742_tick(&v,4,nullptr,0,nullptr,0,0);
    CHECK(v.backpack_cd[2] == 13);
    CHECK(d2_inv742_swap(&v,8,4,0));
    CHECK(v.main_cd[4] == 13 && v.main_unlock_cd[4] == 6 && stats(v).str == 0);
    CHECK(v.main_charges[4] == 2 && v.main_buy_time[4] == 20);
    d2_inv742_tick(&v,5.75f,nullptr,0,nullptr,0,0);
    CHECK(!stats(v).str);
    d2_inv742_tick(&v,0.25f,nullptr,0,nullptr,0,0);
    CHECK(stats(v).str == 10 && v.main_cd[4] == 7);
    CHECK(d2_inv742_swap(&v,4,7,1) && d2_inv742_swap(&v,7,0,1));
    CHECK(!v.main_unlock_cd[0] && stats(v).str == 10 && v.main_cd[0] == 7);
    CHECK(d2_inv742_swap(&v,0,6,0) && d2_inv742_swap(&v,6,0,0));
    for (int frame=0; frame<179; ++frame) d2_inv742_tick(&v,1.0f/30,nullptr,0,nullptr,0,0);
    CHECK(v.main_unlock_cd[0] > 0 && !stats(v).str);
    d2_inv742_tick(&v,1.0f/30,nullptr,0,nullptr,0,0);
    CHECK(!v.main_unlock_cd[0] && stats(v).str == 10);
    CHECK(!d2_inv742_sell(&v,&g,0,0,30));
    CHECK(d2_inv742_sell(&v,&g,0,1,30) && g == 5000);
    CHECK(d2_inv742_buy(&v,&g,ITEM(BLINK),1,0,30));
    CHECK(d2_inv742_sell(&v,&g,0,1,40.01f) && g == 3875);
    CHECK(!d2_inv742_swap(&v,-1,6,0) && !d2_inv742_sell(&v,&g,15,1,0));
    v = {};
    for (int i=0; i<9; ++i) CHECK(d2_inv742_buy(&v,&g,ITEM(BRANCHES),1,0,2));
    for (int i=0; i<6; ++i) CHECK(d2_inv742_buy(&v,&g,ITEM(BRANCHES),0,0,2));
    CHECK(v.main_slots[5] && v.backpack[2] && v.stash[5]);
    float old = g;
    CHECK(!d2_inv742_buy(&v,&g,ITEM(BRANCHES),0,0,2) && old == g);
}

static void split() {
    const int ids[] = {ITEM(ARCANE_BOOTS),ITEM(ECHO_SABRE),ITEM(VANGUARD),ITEM(SANGE_AND_YASHA)};
    for (int id : ids) {
        D2Inventory742 v = {};
        v.main_slots[0] = id;
        for (int i=1; i<6; ++i) v.main_slots[i] = ITEM(BRANCHES);
        CHECK(d2_inv742_disassemble(&v,0));
        auto s = d2_item742_spec(id);
        CHECK(v.main_slots[0] == s->comps[0]);
        for (int j=1; j<s->comp_count; ++j) CHECK(v.backpack[j-1] == s->comps[j]);
        float g = 0;
        CHECK(d2_inv742_buy(&v,&g,id,1,0,1) && !g && v.main_slots[0] == id);
    }
    D2Inventory742 full = {};
    for (int &id : full.main_slots) id = ITEM(ECHO_SABRE);
    full.backpack[0] = full.backpack[1] = ITEM(BLINK);
    CHECK(!d2_inv742_disassemble(&full,0) && full.main_slots[0] == ITEM(ECHO_SABRE));
    CHECK(!d2_inv742_disassemble(&full,6));
}

struct Hero {
    D2Inventory742 v = {};
    float hp = 100, mp = 50, gold = 10000;
    D2ConsumableEffect742 fx = {};
    void tick(float dt, int hit = 0) { d2_inv742_tick(&v,dt,&hp,2000,&mp,2000,hit); }
    int use(int slot = 0, int branch = 0) {
        return d2_inv742_use_consumable(&v,slot,&hp,2000,&mp,2000,branch,&fx);
    }
    void buy(int id) { CHECK(d2_inv742_buy(&v,&gold,id,1,0,0)); }
};

static void regeneration() {
    Hero h;
    h.buy(ITEM(TANGO));
    CHECK(h.v.main_charges[0] == 3 && h.use() && h.fx.cut_tree);
    CHECK(h.v.tango_timer == 16 && !h.v.tango_iron_branch);
    h.tick(20,1);
    CHECK(h.hp == 212 && h.v.main_charges[0] == 2);
    CHECK(h.use(0,1) && h.v.tango_iron_branch && h.v.tango_timer == 32);
    h.tick(32);
    CHECK(h.hp == 436 && !h.v.tango_iron_branch);
    CHECK(h.use() && !h.v.main_slots[0]);
    h.buy(ITEM(SALVE));
    CHECK(h.use() && h.v.salve_timer == 13);
    h.buy(ITEM(CLARITY));
    CHECK(h.use() && h.v.clarity_timer == 25);
    h.tick(2);
    CHECK(h.hp == 510 && h.mp == 62);
    h.tick(1,1);
    CHECK(h.hp == 517 && h.mp == 62 && !h.v.salve_timer && !h.v.clarity_timer);
    h.tick(30);
    CHECK(h.hp == 608 && h.mp == 62);
    h.buy(ITEM(SALVE));
    CHECK(h.use());
    h.buy(ITEM(CLARITY));
    CHECK(h.use());
    h.tick(26);
    CHECK(h.hp == 998 && h.mp == 212);
    h.buy(ITEM(MANGO));
    CHECK(h.use() && h.mp == 312);
    h.buy(ITEM(FAERIE_FIRE));
    CHECK(h.use() && h.hp == 1083);
    h.hp = 1999;
    h.buy(ITEM(FAERIE_FIRE));
    CHECK(h.use() && h.hp == 2000);
    const int lotus[] = {ITEM(FAMANGO), ITEM(GREAT_FAMANGO), ITEM(GREATER_FAMANGO)};
    const int gain[] = {125,400,900};
    for (int i=0; i<3; ++i) {
        float hp = h.hp = 1, mp = h.mp = 0;
        h.v.main_slots[0] = lotus[i];
        h.v.main_charges[0] = 1;
        CHECK(h.use() && h.hp == hp + gain[i] && h.mp == mp + gain[i]);
        h.tick(5);
    }
}

static void bottle() {
    Hero h;
    h.buy(ITEM(BOTTLE));
    CHECK(h.v.main_charges[0] == 3 && h.use() && h.v.bottle_timer == 2.7f);
    CHECK(!h.use() && h.v.main_charges[0] == 2);
    h.tick(1.35f);
    CLOSE(h.hp,155);
    CLOSE(h.mp,80);
    h.tick(1.35f,1);
    CHECK(!h.v.bottle_timer && h.hp == 155 && h.mp == 80);
    CHECK(h.use());
    h.tick(4);
    CHECK(h.hp == 265 && h.mp == 140);
    CHECK(h.use());
    h.tick(2.7f);
    CHECK(!h.use() && h.v.main_slots[0] == ITEM(BOTTLE) && !h.v.main_charges[0]);
    CHECK(!d2_inv742_refill_bottle(&h.v,0,0));
    CHECK(d2_inv742_refill_bottle(&h.v,0,1) && h.v.main_charges[0] == 3);
    CHECK(h.use() && d2_inv742_refill_bottle(&h.v,1,0) && h.v.main_charges[0] == 3);
    CHECK(d2_inv742_swap(&h.v,0,6,0) && d2_inv742_swap(&h.v,0,6,0));
    h.tick(5.99f);
    CHECK(!h.use());
    h.tick(0.02f);
    CHECK(h.use());
}

static void area_effects() {
    Hero h, ally, enemy;
    h.buy(ITEM(DUST));
    CHECK(h.use() && h.fx.radius == 1050 && h.fx.slow_pct == 20);
    CHECK(!d2_inv742_apply_dust(&enemy.v,&h.fx,1051));
    CHECK(d2_inv742_apply_dust(&enemy.v,&h.fx,1050));
    CHECK(enemy.v.dust_reveal_timer == 12 && stats(enemy.v).ms_pct == -20);
    enemy.tick(12);
    CHECK(!enemy.v.dust_reveal_timer && !stats(enemy.v).ms_pct);
    h.buy(ITEM(DUST));
    CHECK(!h.use() && h.v.main_charges[0] == 1);
    h.tick(30);
    CHECK(h.use());
    h.buy(ITEM(SMOKE));
    CHECK(h.use() && h.v.smoke_active && stats(h.v).ms_pct == 15);
    CHECK(!d2_inv742_apply_smoke(&ally.v,&h.fx,1201));
    CHECK(d2_inv742_apply_smoke(&ally.v,&h.fx,1200) && ally.v.smoke_active);
    CHECK(!d2_inv742_break_smoke(&ally.v,1026));
    CHECK(d2_inv742_break_smoke(&ally.v,1025) && !ally.v.smoke_active && !stats(ally.v).ms_pct);
    h.tick(50);
    CHECK(!h.v.smoke_active && !h.v.smoke_timer);
    h.buy(ITEM(BLOOD_GRENADE));
    h.hp = 75;
    CHECK(!h.use());
    h.hp = 100;
    CHECK(h.use() && h.hp == 25);
    D2Grenade742 target = {};
    CHECK(!d2_inv742_hit_grenade(&target,&h.fx,301) && !target.remaining);
    CHECK(d2_inv742_hit_grenade(&target,&h.fx,300) == 50 && target.slow_pct == 15);
    CLOSE(d2_inv742_tick_grenade(&target,0.5f),7.5f);
    CLOSE(d2_inv742_tick_grenade(&target,7),67.5f);
    CHECK(!target.remaining && !target.slow_pct && !d2_inv742_tick_grenade(&target,1));
}

static void neutrals() {
    const int unlock[] = {0,0,900,1800,3000};
    const int a[] = {0,ITEM(POSSESSED_MASK),ITEM(PSYCHIC_HEADBAND),ITEM(PROPHETS_PENDULUM),ITEM(HELM_OF_THE_HIVEMIND)};
    const int e[] = {0,ITEM(ENHANCEMENT_QUICKENED_T1),ITEM(ENHANCEMENT_QUICKENED_T2),
                     ITEM(ENHANCEMENT_QUICKENED_T3),ITEM(ENHANCEMENT_VAMPIRIC_T4)};
    for (int tier=1; tier<=4; ++tier) {
        D2Inventory742 v = {};
        int cost = tier == 1 ? 5 : 10;
        v.madstones = cost - 1;
        CHECK(!d2_inv742_craft_neutral(&v,tier,a[tier],e[tier],unlock[tier]));
        v.madstones = cost;
        CHECK(!d2_inv742_craft_neutral(&v,tier,a[tier],e[tier],unlock[tier]-0.5f));
        CHECK(!d2_inv742_craft_neutral(&v,tier,a[tier],e[tier%4+1],4000));
        CHECK(!d2_inv742_craft_neutral(&v,tier,e[tier],a[tier],4000));
        CHECK(!v.neutral_artifact && !v.neutral_enchant && v.madstones == cost);
        CHECK(d2_inv742_craft_neutral(&v,tier,a[tier],e[tier],unlock[tier]));
        CHECK(!v.madstones && v.neutral_artifact == a[tier] && v.neutral_enchant == e[tier]);
        auto t = stats(v);
        if (tier == 1) CHECK(t.ms_flat == 14 && t.lifesteal == 7);
        if (tier == 2) CHECK(t.ms_flat == 22 && t.mp == 130);
        if (tier == 3) CHECK(t.ms_flat == 30 && t.mp == 200 && t.evasion == 15);
        if (tier == 4) CHECK(t.lifesteal == 30 && t.spell_lifesteal == 20 && t.cast_range_bonus == 80);
    }
    for (int i=1; i<D2_NUM_ITEMS_742; ++i) {
        auto s = d2_item742_spec(i);
        if (!s->neutral_tier) continue;
        int tier = s->neutral_tier;
        CHECK(s->min_time_sec == unlock[tier]);
        D2Inventory742 v = {};
        v.madstones = 10;
        CHECK(d2_inv742_craft_neutral(&v,tier,(s->flags & ITEM(NEUTRAL_ARTIFACT)) ? i : a[tier],
                                     (s->flags & ITEM(NEUTRAL_ENCHANT)) ? i : e[tier],unlock[tier]));
    }
    CHECK(d2_item742_spec(ITEM(ENHANCEMENT_GREEDY_T3))->dmg == -70);
    CHECK(d2_item742_spec(ITEM(ENHANCEMENT_HULKING_T4))->as == -30);
    CHECK(d2_item742_spec(ITEM(ENHANCEMENT_MYSTICAL_T3))->mr == 15);
}

int main() {
    const auto run = [](void (*test)()) { test(); ++suites; };
    run(registry); run(recipes); run(upgrades); run(toggles); run(slots); run(split);
    run(regeneration); run(bottle); run(area_effects); run(neutrals);
    std::printf("%d suites, %d/%d checks passed, %d failed\n",suites,checks-failed,checks,failed);
    return failed != 0;
}
