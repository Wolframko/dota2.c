/* Two existing hero cast handlers leave their coordinate parameters unused. */
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-parameter"
#include "dota_sim.cuh"
#pragma GCC diagnostic pop
#include "systems/sys_summons_talents.cuh"

#include <cassert>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <type_traits>

static_assert(std::is_trivial<D2Summon>::value && std::is_standard_layout<D2Summon>::value);
static_assert(std::is_trivial<D2SummonTalentState>::value && std::is_standard_layout<D2SummonTalentState>::value);

static bool near(float actual, float expected) {
    return std::fabs(actual - expected) < 0.001f;
}

static D2Hero &setup_hero(D2EnvState &env, int slot, int id, int team, float x = 0.0f) {
    D2Hero &h = env.heroes[slot];
    h = {};
    h.hero_id = id;
    h.team = static_cast<uint8_t>(team);
    h.alive = 1;
    h.hp = 500;
    h.max_hp = 600;
    h.mp = 200;
    h.max_mp = 300;
    h.base_dmg = 100;
    h.armor = 10;
    h.magic_resist = 0.25f;
    h.attack_range = 150;
    h.bat = 1.5f;
    h.move_speed = 325;
    h.level = 1;
    h.x = x;
    return h;
}

static void test_data() {
    unsigned heroes = 0, talents = 0, templates = 0, modifiers = 0, grants = 0;
    int previous_id = 0;
    for (int i = 0; i < D2_ALL_HEROES_742_COUNT; ++i) {
        const D2HeroBase742 &base = D2_ALL_HEROES_742[i];
        const D2HeroMeta742 *meta = d2_find_hero_meta_742(base.hero_id);
        assert(meta && meta == &d2_hero_meta_742_table()[i]);
        assert(meta->hero_id > previous_id);
        previous_id = meta->hero_id;
        assert(meta->vis_day == base.day_vision);
        assert(meta->vis_night == (base.hero_id == 48 ? 1200 : base.night_vision));
        assert(meta->hull_radius <= 128);
        assert(meta->has_scepter_ability <= 1 && meta->has_shard_ability <= 1);
        const uint8_t flags[] = {meta->has_scepter_ability, meta->has_shard_ability};
        for (const D2TalentSpec742 &talent : meta->talents) {
            assert(talent.kind > D2_TALENT_NONE_742 && talent.kind < D2_TALENT_KIND_COUNT_742);
            assert(std::isfinite(talent.value));
            assert(talent.target_slot >= -1);
            assert((talent.kind == D2_TALENT_ABILITY_742) == (talent.modifier_count > 0));
            assert(talent.first_modifier == modifiers);
            modifiers += talent.modifier_count;
            ++talents;
        }
        for (int iup = 0; iup < 2; ++iup) {
            const D2UpgradeSpec742 &upgrade = meta->upgrades[iup];
            assert(flags[iup] == (upgrade.modifier_count > 0 || upgrade.grant_count > 0));
            assert(upgrade.first_modifier == modifiers && upgrade.first_grant == grants);
            modifiers += upgrade.modifier_count;
            grants += upgrade.grant_count;
        }
        ++heroes;
    }
    assert(heroes == 127 && talents == 1016 && modifiers == 2106 && grants == 104);
    for (unsigned i = 0; i < modifiers; ++i) {
        const D2AbilityModifier742 &mod = d2_ability_modifiers_742_table()[i];
        assert(mod.ability_id > 0 && mod.op <= D2_VALUE_PERCENT_742);
        for (float v : mod.value) assert(std::isfinite(v));
    }
    for (unsigned i = 0; i < grants; ++i) {
        const D2GrantedAbility742 &grant = d2_granted_abilities_742_table()[i];
        assert(grant.ability_id > 0 && grant.castable <= 1);
        for (float cd : grant.cooldown) assert(std::isfinite(cd) && cd >= 0.0f);
    }
    assert(!d2_find_hero_meta_742(-1) && !d2_find_hero_meta_742(127) && !d2_find_hero_meta_742(999));

    assert(d2_find_hero_meta_742(60)->vis_day == 800 && d2_find_hero_meta_742(60)->vis_night == 1800);
    assert(d2_find_hero_meta_742(93)->vis_day == 1800 && d2_find_hero_meta_742(93)->vis_night == 1800);
    assert(d2_find_hero_meta_742(11)->vis_day == 1800 && d2_find_hero_meta_742(11)->vis_night == 800);
    assert(d2_find_hero_meta_742(48)->vis_day == 1800 && d2_find_hero_meta_742(48)->vis_night == 1200);
    assert(d2_find_hero_meta_742(11)->hull_radius == 24 && d2_find_hero_meta_742(12)->hull_radius == 8);

    const float base_hp[] = {550, 200, 325, 325, 1500, 500, 300, 150, 4, 150, 2, 1500, 5, 135, 4, 20};
    assert(!d2_summon_template_742(0) && !d2_summon_template_742(17));
    for (int kind = 1; kind <= D2_SUMMON_TEMPLATE_742_COUNT; ++kind) {
        const D2SummonTemplate742 *spec = d2_summon_template_742(kind);
        assert(spec && spec->hp == base_hp[kind - 1] && spec->hull_radius <= 128);
        assert(spec->dmg >= 0 && spec->mp >= 0 && spec->mr >= 0 && spec->mr <= 1);
        assert(spec->bat > 0 && spec->proj_speed >= 0);
        assert(spec->bounty_gold >= 0 && spec->bounty_xp >= 0);
        ++templates;
    }
    assert(templates == 16);
    assert(d2_summon_template_742(D2_SUMMON_SERPENT_WARD_742)->is_ward_unit == 1);
    assert(d2_summon_template_742(D2_SUMMON_VISAGE_FAMILIAR_742)->flying == 1);
    std::printf("PASS data: %u heroes, %u talents, %u summon templates, %u modifiers, %u grants\n",
                heroes, talents, templates, modifiers, grants);
}

static void test_talents() {
    D2SummonTalentState st = {};
    D2EnvState env = {};
    D2Hero &hero = setup_hero(env, 0, 11, 0);
    hero.skill_points = 4;
    assert(!d2_talent_can_learn(&st, -1, 30, 0, 0));
    assert(!d2_talent_can_learn(&st, 0, 30, -1, 0));
    assert(!d2_talent_can_learn(&st, 0, 30, 0, 2));
    for (int tier = 0; tier < 4; ++tier) {
        int first_level = 10 + 5 * tier;
        int side = tier % 2;
        hero.level = first_level - 1;
        assert(!d2_talent_learn(&st, 0, &hero, tier, side));
        hero.level = first_level;
        assert(d2_talent_can_learn(&st, 0, hero.level, tier, 0));
        assert(d2_talent_can_learn(&st, 0, hero.level, tier, 1));
        assert(d2_talent_learn(&st, 0, &hero, tier, side));
        assert(!d2_talent_learn(&st, 0, &hero, tier, side));
        assert(!d2_talent_learn(&st, 0, &hero, tier, 1 - side));
        assert(!d2_talent_can_learn(&st, 0, 12, tier, 1 - side));
    }
    assert(hero.skill_points == 4);
    hero.skill_points = 0;
    for (int tier = 0; tier < 4; ++tier) {
        int side = 1 - tier % 2;
        hero.level = 26 + tier;
        assert(!d2_talent_learn(&st, 0, &hero, tier, side));
        ++hero.level;
        assert(d2_talent_learn(&st, 0, &hero, tier, side));
    }
    assert(st.talent_mask[0] == 255 && st.talent_mask[1] == 0 && hero.skill_points == 0);
    assert(d2_talent_learn(&st, 1, &hero, 0, 0));
    assert(hero.skill_points == 0);

    D2TalentAggregate742 sf = d2_talent_aggregate(&st, 0, 11);
    uint32_t field = d2_ability_field_id_742("stack_bonus_damage");
    assert(d2_talent_ability_value_742(&sf, 5059, field, 1, 20) == 50);
    assert(d2_talent_ability_value_742(&sf, 5060, field, 4, 80) == 110);
    assert(d2_talent_ability_value_742(&sf, 5061, field, 4, 80) == 110);
    assert(d2_talent_ability_value_742(&sf, 5061, field, 0, 80) == 80);

    st.talent_mask[1] = 1u << 6;
    D2TalentAggregate742 luna = d2_talent_aggregate(&st, 1, 48);
    assert(d2_talent_ability_value_742(&luna, 5224, d2_ability_field_id_742("bonus_damage"), 1, 0) == 25);
    assert(d2_talent_ability_value_742(&luna, 5224, d2_ability_field_id_742("self_bonus_damage"), 1, 0) == 50);
    st.talent_mask[1] = 255;
    D2TalentAggregate742 ns = d2_talent_aggregate(&st, 1, 60);
    assert(ns.stats[D2_TALENT_STRENGTH_742] == 15);
    D2TalentAggregate742 beastmaster = d2_talent_aggregate(&st, 1, 38);
    assert(beastmaster.stats[D2_TALENT_MOVE_SPEED_742] == 15);
    assert(beastmaster.stats[D2_TALENT_HP_742] == 300);
    setup_hero(env, 1, 38, 0);
    int boar = d2_summon_spawn_unit(&env, &st, 1, D2_SUMMON_BEASTMASTER_BOAR_742, 0, 0, 0, 60);
    assert(st.summons[boar].max_hp == 600 && st.summons[boar].move_speed == 335);
    std::puts("PASS talent gates, slot isolation, stats and multi-field modifiers");
}

static void test_upgrades() {
    D2SummonTalentState st = {};
    D2EnvState env = {};
    auto cast = [&](int hero, int upgrade, int id = 0, int rank = 1) {
        return d2_upgrade_start_cooldown_742(&st, 0, hero, upgrade, id, rank);
    };
    assert(!cast(84, D2_UPGRADE_SCEPTER_742) && !cast(84, D2_UPGRADE_SHARD_742));
    st.has_scepter[0] = 1;
    assert(cast(84, D2_UPGRADE_SCEPTER_742)->ability_id == 5466);
    assert(st.cd_d[0] == 7 && st.cd_f[0] == 0);
    assert(!cast(84, D2_UPGRADE_SCEPTER_742) && !cast(84, D2_UPGRADE_SHARD_742));
    st.has_shard[0] = 1;
    assert(!cast(84, D2_UPGRADE_SHARD_742, 12345));
    assert(cast(84, D2_UPGRADE_SHARD_742)->ability_id == 648);
    assert(st.cd_d[0] == 7 && st.cd_f[0] == 15);
    d2_summon_tick_all(&env, &st, nullptr, 7);
    assert(st.cd_d[0] == 0 && st.cd_f[0] == 8);
    assert(cast(84, D2_UPGRADE_SCEPTER_742) && !cast(84, D2_UPGRADE_SHARD_742));
    d2_summon_tick_all(&env, &st, nullptr, 8);
    assert(st.cd_d[0] == 0 && st.cd_f[0] == 0 && st.cd_d[1] == 0);

    st.talent_mask[0] = 1u << 3;
    assert(cast(77, D2_UPGRADE_SCEPTER_742, 333, 2)->ability_id == 333);
    assert(st.cd_d[0] == 80);
    D2TalentAggregate742 abaddon = d2_talent_aggregate(&st, 0, 102);
    assert(abaddon.has_scepter && abaddon.has_shard);
    assert(d2_talent_ability_value_742(&abaddon, 5585, 0, 1, 0) == 1);
    assert(d2_talent_ability_value_742(&abaddon, 5585, d2_ability_field_id_742("effect_radius"), 1, 0) == 400);
    assert(d2_talent_ability_value_742(&abaddon, 5586, d2_ability_field_id_742("absorb_to_damage"), 1, 0) == 75);
    st.has_scepter[0] = 0;
    abaddon = d2_talent_aggregate(&st, 0, 102);
    assert(d2_talent_ability_value_742(&abaddon, 5585, d2_ability_field_id_742("effect_radius"), 1, 0) == 0);
    std::puts("PASS Scepter and Shard upgrades, granted abilities and independent D/F cooldowns");
}

static void test_pool_and_damage() {
    D2SummonTalentState st = {};
    D2EnvState env = {};
    setup_hero(env, 0, 11, 0);
    setup_hero(env, 5, 93, 1);
    assert(d2_summon_spawn_unit(&env, &st, 1, D2_SUMMON_TREANT_742, 0, 0, 0, 30) < 0);
    int illusion = d2_summon_spawn_illusion(&env, &st, 0, 5, 0, 0, 0, 30, 0.4f, 3, 20, 25);
    int clone = d2_summon_spawn_clone(&env, &st, 0, 0, 0, 0, 0, 30, 50, 30);
    assert(illusion == 0 && clone == 1);
    D2Summon &ill = st.summons[illusion];
    D2Summon &copy = st.summons[clone];
    assert(ill.is_illusion && !ill.is_clone && ill.team == 0 && ill.owner_slot == 0 && ill.vis_day == 800 && ill.vis_night == 400);
    assert(ill.hp == 500 && ill.max_hp == 600 && ill.mp == 200 && ill.max_mp == 300 && ill.mr == 0.25f);
    assert(copy.is_clone && !copy.is_illusion && copy.vis_night == 800);
    float gold = 0, xp = 0;
    assert(!d2_summon_apply_damage(&ill, 10, D2_SUMMON_DAMAGE_NORMAL, &gold, &xp));
    assert(ill.hp == 470 && gold == 0 && xp == 0);
    assert(!d2_summon_apply_damage(&copy, 10, D2_SUMMON_DAMAGE_HEX, &gold, &xp));
    assert(copy.hp == 490);
    assert(d2_summon_apply_damage(&ill, 0, D2_SUMMON_DAMAGE_HEX, &gold, &xp));
    assert(gold == 20 && xp == 25 && ill.hp == 0 && !ill.alive && !ill.vis_mask);
    assert(!d2_summon_apply_damage(&ill, 100, D2_SUMMON_DAMAGE_DAGON, &gold, &xp));
    assert(gold == 0 && xp == 0);
    const int instant_kills[] = {D2_SUMMON_DAMAGE_MANA_DRAIN, D2_SUMMON_DAMAGE_DAGON};
    for (int effect : instant_kills) {
        assert(d2_summon_spawn_illusion(&env, &st, 0, 0, 0, 0, 0, 30, 0.4f, 3, 0, 0) == illusion);
        assert(d2_summon_apply_damage(&ill, 0, effect, nullptr, nullptr));
    }
    assert(d2_summon_spawn_unit(&env, &st, 0, D2_SUMMON_HEALING_WARD_742, 0, 0, 0, 1) == illusion);
    assert(ill.is_ward_unit && !ill.is_illusion && !ill.is_clone && ill.dmg == 0);
    for (int i = 2; i < D2_MAX_SUMMONS; ++i)
        assert(d2_summon_spawn_unit(&env, &st, 0, D2_SUMMON_SPIRIT_BEAR_742, 0, 0, 0, 0) == i);
    assert(d2_summon_spawn_unit(&env, &st, 0, D2_SUMMON_TREANT_742, 0, 0, 0, 30) == -1);
    d2_summon_tick_all(&env, &st, nullptr, 1);
    assert(!ill.alive && ill.lifetime == 0 && copy.lifetime == 29 && st.summons[31].alive);
    assert(d2_summon_spawn_unit(&env, &st, 0, D2_SUMMON_TREANT_742, 0, 0, 0, 1) == illusion);
    assert(!ill.is_ward_unit && ill.hp == 550);
    std::puts("PASS 32-slot pool, lifetime, clone snapshot, damage multipliers, bounties and instant kills");
}

static void test_combat_and_orders() {
    D2SummonTalentState st = {};
    D2EnvState env = {};
    D2Hero &owner = setup_hero(env, 0, 11, 0);
    D2Hero &enemy = setup_hero(env, 5, 60, 1, 710);
    assert(d2_summon_spawn_illusion(&env, &st, 0, 0, 0, 0, 0, 30, 0.4f, 3, 0, 0) == 0);
    D2Summon &ill = st.summons[0];
    d2_summon_tick_all(&env, &st, nullptr, 0.25f);
    assert(ill.x == 0 && enemy.hp == 500 && ill.vis_mask == 3);
    enemy.x = 700;
    d2_summon_tick_all(&env, &st, nullptr, 0.25f);
    assert(near(ill.x, 81.25f) && enemy.hp == 500);
    enemy.x = 100;
    d2_summon_tick_all(&env, &st, nullptr, 0.25f);
    assert(near(enemy.hp, 475) && ill.attack_cd == 1.5f);
    d2_summon_tick_all(&env, &st, nullptr, 0.25f);
    assert(near(enemy.hp, 475) && near(ill.attack_cd, 1.25f));

    assert(d2_summon_spawn_unit(&env, &st, 0, D2_SUMMON_BEASTMASTER_BOAR_742, 0, 0, 0, 30) == 1);
    D2Summon &boar = st.summons[1];
    assert(d2_summon_spawn_unit(&env, &st, 5, D2_SUMMON_EIDOLON_742, 300, 0, 0, 30) == 2);
    D2Summon &eidolon = st.summons[2];
    d2_summon_issue_order(&st, 5, D2_CMD_STOP, 0, 0, 0, 0);
    d2_summon_issue_order(&st, 0, D2_CMD_ATTACK_HERO, 0, 0, D2_SUMMON_TARGET_SUMMON, 2);
    assert(eidolon.order_cmd == D2_CMD_STOP);
    assert(boar.order_target_idx == 2 && ill.order_target_idx == 2);
    float hp = eidolon.hp;
    d2_summon_tick_all(&env, &st, nullptr, 0.1f);
    assert(eidolon.hp == hp && boar.attack_cd > 0.0f && st.summon_projectiles[0].active);
    d2_summon_tick_all(&env, &st, nullptr, 0.5f);
    assert(eidolon.hp < hp && !st.summon_projectiles[0].active);
    eidolon.hp = 1;
    ill.attack_cd = 0;
    float gold = owner.gold;
    float xp = owner.xp;
    d2_summon_tick_all(&env, &st, nullptr, 0.05f);
    assert(!eidolon.alive && owner.gold == gold + eidolon.bounty_gold && owner.xp == xp + eidolon.bounty_xp);

    assert(d2_summon_spawn_unit(&env, &st, 5, D2_SUMMON_EIDOLON_742, 300, 0, 0, 30) == 2);
    d2_summon_issue_order(&st, 5, D2_CMD_STOP, 0, 0, 0, 0);
    d2_summon_issue_order(&st, 0, D2_CMD_ATTACK_HERO, 0, 0, D2_SUMMON_TARGET_SUMMON, 2);
    boar.attack_cd = 0;
    d2_summon_tick_all(&env, &st, nullptr, 0.05f);
    assert(st.summon_projectiles[0].active);
    assert(d2_summon_apply_damage(&eidolon, 1000, D2_SUMMON_DAMAGE_NORMAL, nullptr, nullptr));
    assert(d2_summon_spawn_unit(&env, &st, 5, D2_SUMMON_EIDOLON_742, 300, 0, 0, 30) == 2);
    assert(!st.summon_projectiles[0].active);
    assert(ill.order_target_idx == -1 && boar.order_target_idx == -1);

    D2MapData map = {};
    std::memset(map.walk_grid, 1, sizeof(map.walk_grid));
    map.elev_grid[d2_sim_cell_index(&map, 200, 200)] = 64;
    d2_summon_issue_order(&st, 0, D2_CMD_MOVE, 200, 200, 0, 0);
    d2_summon_tick_all(&env, &st, &map, 1);
    assert(near(ill.x, 200) && near(ill.y, 200) && ill.z == 64 && ill.order_cmd == D2_CMD_NOOP);
    assert(near(boar.x, 200) && near(boar.y, 200) && boar.z == 64);
    d2_summon_issue_order(&st, 0, D2_CMD_STOP, 0, 0, 0, 0);
    d2_summon_tick_all(&env, &st, &map, 0.1f);
    assert(near(ill.x, 200) && near(boar.x, 200) && ill.order_target_idx == -1);
    std::puts("PASS auto-assist, melee armor, ranged projectile travel, retarget safety and unified orders");
}

static void test_visibility() {
    D2SummonTalentState st = {};
    D2EnvState env = {};
    setup_hero(env, 0, 11, 0);
    D2Hero &enemy = setup_hero(env, 5, 60, 1, 1200);
    int index = d2_summon_spawn_unit(&env, &st, 0, D2_SUMMON_HEALING_WARD_742, 0, 0, 0, 0);
    D2Summon &ward = st.summons[index];
    D2MapData map = {};
    std::memset(map.walk_grid, 1, sizeof(map.walk_grid));
    d2_summon_tick_all(&env, &st, &map, D2_DT);
    assert(ward.vis_mask == 1);
    env.tick = D2_SIM_TICK_PER_DAY;
    d2_summon_tick_all(&env, &st, &map, D2_DT);
    assert(ward.vis_mask == 3);
    map.walk_grid[d2_sim_cell_index(&map, 600, 0)] = 2;
    d2_summon_tick_all(&env, &st, &map, D2_DT);
    assert(ward.vis_mask == 1);
    enemy.alive = 0;
    int wolf = d2_summon_spawn_unit(&env, &st, 5, D2_SUMMON_LYCAN_WOLF_742, 400, 0, 0, 0);
    assert(wolf >= 0);
    d2_summon_issue_order(&st, 5, D2_CMD_STOP, 0, 0, 0, 0);
    d2_summon_tick_all(&env, &st, &map, D2_DT);
    assert(ward.vis_mask == 3 && st.summons[wolf].vis_mask == 3);
    std::puts("PASS day/night vision, tree occlusion and summon vision sharing");
}

int main() {
    test_data();
    test_talents();
    test_upgrades();
    test_pool_and_damage();
    test_combat_and_orders();
    test_visibility();
    std::puts("PASS all 6 summons and talents test groups");
}
