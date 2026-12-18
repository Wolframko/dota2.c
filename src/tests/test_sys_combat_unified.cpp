#include "systems/sys_combat_unified.cuh"
#include <cstdio>
#include <cmath>

static int passed, failed;
#define CHECK(condition) do { \
    if (condition) ++passed; \
    else { std::fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #condition); ++failed; } \
} while (0)

static bool near(float x, float y) { return std::fabs(x - y) < 0.0005f; }

static D2EnvState env;
static D2CombatUnifiedState cb;
static D2Hero &a = env.heroes[0], &b = env.heroes[5];

static D2Hero &spawn(int slot, float x, float y = 0) {
    D2Hero &h = env.heroes[slot];
    h.alive = 1;
    h.team = slot >= 5;
    h.hp = h.max_hp = 2000;
    h.mp = h.max_mp = 500;
    h.x = x;
    h.y = y;
    h.level = 1;
    return h;
}

static void reset(int hero = 0) {
    env = {};
    cb = {};
    env.rng_state = 303u;
    spawn(0, 0);
    spawn(5, 100);
    a.hero_id = hero;
    a.hp = 500;
    for (int i = 0; i < 4; ++i) env.ext.ability_lvl[0][i] = (i == 3) ? 3 : 4;
}

static D2Modifier &mod(int slot, int id, uint32_t state, int flags = 0) {
    D2Modifier m{};
    m.mod_id = (uint16_t)id;
    m.state_mask = state;
    m.duration = 2;
    m.flags = (uint8_t)flags;
    d2_mod_apply(&env.ext.mods[slot], &m, 0, 0);
    return *d2_combat_find(&env.ext.mods[slot], 0, id);
}

static D2SpellProj missile() {
    D2SpellProj p{};
    p.caster_slot = 0;
    p.target_slot = 5;
    p.speed = 1000;
    p.dmg = 200;
    p.dmg_type = D2_DMG_MAGICAL;
    p.disjointable = 1;
    p.apply_mod_id = 123;
    p.apply_mod_dur = 2;
    p.apply_state_mask = D2_STATE_STUNNED;
    return p;
}

static float hit(float raw = 100, int target = 5) {
    return d2_combat_on_hero_attack_hit(&cb, &env, 0, target, raw);
}

static float damage(float raw, int type, int pierce = 0, int flags = 0) {
    return d2_combat_apply_damage_ext(&cb, &env, 5, 0, raw, type, pierce, flags);
}

static void test_flight() {
    struct Flight { float origin, distance, speed; };
    const Flight flights[] = {{0, 1000, 1000}, {0, 1001, 1000}, {0, 350, 700},
                              {100, 225, 1350}, {-7500, 1000, 500}, {0, 900, 1200},
                              {0, 6000, 1000}, {0, 300.01f, 900}};
    for (const Flight &f : flights) {
        reset();
        a.x = f.origin;
        b.x = a.x + f.distance;
        b.magic_resist = 0.25f;
        mod(5, 12, 0).delta_status_res = 0.5f;
        D2SpellProj p = missile();
        p.speed = f.speed;
        int tick = (int)std::ceil(f.distance / (f.speed * D2_DT));
        CHECK(d2_combat_spawn_spell_proj(&cb, &env, &p) == 0);
        for (int i = 1; i < tick; ++i) d2_combat_tick_spell_projs(&cb, &env, D2_DT);
        CHECK(cb.spell_projs[0].active && b.hp == b.max_hp && b.stun_timer == 0);
        d2_combat_tick_spell_projs(&cb, &env, D2_DT);
        CHECK(!cb.spell_projs[0].active && near(b.hp, 1850) && near(b.stun_timer, 1));
        const D2Modifier *m = d2_combat_find(&env.ext.mods[5], 0, 123);
        CHECK(m && near(m->remaining, 1) && (m->state_mask & D2_STATE_STUNNED));
        d2_combat_tick_spell_projs(&cb, &env, D2_DT);
        CHECK(near(b.hp, 1850));
    }

    reset();
    D2SpellProj p = missile();
    b.x = 300;
    b.y = 400;
    b.bkb_timer = 3;
    p.pierces_bkb = 1;
    p.apply_ms_pct = -0.25f;
    mod(5, 11, 0).delta_status_res = -0.25f;
    d2_combat_spawn_spell_proj(&cb, &env, &p);
    for (int i = 0; i < 14; ++i) d2_combat_tick_spell_projs(&cb, &env, D2_DT);
    CHECK(cb.spell_projs[0].active && b.hp == 2000);
    d2_combat_tick_spell_projs(&cb, &env, D2_DT);
    CHECK(near(b.hp, 1800) && near(b.stun_timer, 2.5f));
    CHECK(near(b.slow_pct, 0.25f) && near(b.slow_timer, 2.5f));

    reset();
    p = missile();
    b.x = 500;
    p.aoe_radius = 100;
    d2_combat_spawn_spell_proj(&cb, &env, &p);
    d2_combat_tick_spell_projs(&cb, &env, 0.1f);
    CHECK(near(cb.spell_projs[0].x, 100));
    b.x = 100;
    b.y = 200;
    spawn(1, 100, 200);
    spawn(6, 100, 300);
    spawn(7, 201, 200);
    spawn(8, 100, 201).bkb_timer = 2;
    spawn(9, 100, 202);
    mod(9, 10, D2_STATE_INVULN);
    cb.magic_barrier[6] = 75;
    cb.spell_lifesteal_pct[0] = 0.2f;
    d2_combat_tick_spell_projs(&cb, &env, 0.1f);
    CHECK(near(cb.spell_projs[0].x, 100) && near(cb.spell_projs[0].y, 100));
    d2_combat_tick_spell_projs(&cb, &env, 0.1f);
    CHECK(b.hp == 1800 && env.heroes[6].hp == 1875 && env.heroes[6].stun_timer == 2);
    CHECK(env.heroes[7].hp == 2000 && env.heroes[1].hp == 2000);
    CHECK(env.heroes[8].hp == 2000 && env.heroes[8].stun_timer == 0);
    CHECK(env.heroes[9].hp == 2000 && env.heroes[9].stun_timer == 0);
    CHECK(near(a.hp, 565));

    reset();
    p = missile();
    bool filled = true;
    for (int i = 0; i < 32; ++i) filled &= d2_combat_spawn_spell_proj(&cb, &env, &p) == i;
    CHECK(filled && d2_combat_spawn_spell_proj(&cb, &env, &p) == -1);
    b.alive = 0;
    d2_combat_tick_spell_projs(&cb, &env, D2_DT);
    CHECK(!cb.spell_projs[0].active && !cb.spell_projs[31].active);
    b.alive = 1;
    CHECK(d2_combat_spawn_spell_proj(&cb, &env, &p) == 0);
    mod(5, 1, D2_STATE_INVULN);
    d2_combat_tick_spell_projs(&cb, &env, 0.2f);
    CHECK(!cb.spell_projs[0].active && b.hp == 2000 && b.stun_timer == 0);
    p.target_slot = -1;
    CHECK(d2_combat_spawn_spell_proj(&cb, &env, &p) == -1);
}

static void test_disjoint() {
    reset();
    D2SpellProj p = missile();
    d2_combat_spawn_spell_proj(&cb, &env, &p);
    for (int i = 0; i < 3; ++i) {
        env.projs[i].active = 1;
        env.projs[i].dst_kind = i == 1 ? 2 : 1;
        env.projs[i].dst_idx = i == 2 ? 6 : 5;
    }
    d2_combat_disjoint_hero(&cb, &env, 5);
    CHECK(!env.projs[0].active && env.projs[1].active && env.projs[2].active);
    d2_combat_tick_spell_projs(&cb, &env, 1);
    CHECK(!cb.spell_projs[0].active && b.hp == 2000 && b.stun_timer == 0);
    d2_combat_spawn_spell_proj(&cb, &env, &p);
    p.disjointable = 0;
    d2_combat_spawn_spell_proj(&cb, &env, &p);
    d2_combat_disjoint_hero(&cb, &env, 5);
    CHECK(!cb.spell_projs[0].active && cb.spell_projs[1].active);
    b.x = 1500;
    d2_combat_tick_spell_projs(&cb, &env, 1);
    CHECK(b.hp == 2000 && cb.spell_projs[1].active);
    d2_combat_tick_spell_projs(&cb, &env, 0.5f);
    CHECK(b.hp == 1800 && b.stun_timer == 2);
}

static void test_damage() {
    CHECK(d2_combat_from_sim_damage_type(0) == D2_DMG_PHYSICAL);
    CHECK(d2_combat_from_sim_damage_type(1) == D2_DMG_MAGICAL);
    CHECK(d2_combat_from_sim_damage_type(2) == D2_DMG_PURE);
    reset();
    b.armor = 10;
    b.magic_resist = 0.25f;
    cb.phys_barrier[5] = 80;
    cb.magic_barrier[5] = 100;
    cb.all_barrier[5] = 60;
    CHECK(near(damage(160, D2_DMG_PHYSICAL), 0));
    CHECK(near(cb.phys_barrier[5], 0) && near(cb.all_barrier[5], 40) && cb.magic_barrier[5] == 100);
    CHECK(near(damage(200, D2_DMG_MAGICAL), 10));
    CHECK(near(b.hp, 1990) && cb.magic_barrier[5] == 0 && cb.all_barrier[5] == 0);
    cb.all_barrier[5] = 25;
    cb.phys_barrier[5] = 10;
    CHECK(near(damage(100, D2_DMG_PURE), 75) && cb.phys_barrier[5] == 10);
    b.armor = -10;
    CHECK(near(damage(100, D2_DMG_PHYSICAL), 127.5f));
    D2Modifier &m = mod(5, 70, D2_STATE_BKB);
    CHECK(damage(100, D2_DMG_MAGICAL) == 0);
    CHECK(near(damage(100, D2_DMG_MAGICAL, 1), 75));
    CHECK(near(damage(100, D2_DMG_PURE), 100));
    CHECK(near(damage(100, D2_DMG_PHYSICAL), 137.5f));
    m.state_mask = D2_STATE_ETHEREAL;
    CHECK(damage(100, D2_DMG_PHYSICAL) == 0);
    CHECK(near(damage(100, D2_DMG_MAGICAL), 105));
    m.state_mask = D2_STATE_INVULN;
    cb.all_barrier[5] = 50;
    CHECK(damage(200, D2_DMG_PURE, 1) == 0 && cb.all_barrier[5] == 50);
    m.state_mask = 0;
    cb.spell_lifesteal_pct[0] = 0.5f;
    b.hp = 25;
    CHECK(near(damage(500, D2_DMG_MAGICAL, 0, D2_COMBAT_SPELL), 25));
    CHECK(!b.alive && b.hp == 0 && near(a.hp, 512.5f) && a.kills == 1);
    CHECK(damage(100, D2_DMG_PHYSICAL) == 0 && a.kills == 1);
    reset();
    b.has_aegis = 1;
    CHECK(damage(3000, D2_DMG_PURE) == 2000 && b.alive && b.hp == b.max_hp);
    CHECK(!b.has_aegis && damage(100, D2_DMG_PURE) == 0 && a.kills == 0);
}

static void test_dispel_and_evasion() {
    reset();
    CHECK(near(d2_combat_scale_debuff_duration(2, 0.5f, 1), 1));
    CHECK(near(d2_combat_scale_debuff_duration(2, 0.95f, 1), 0.4f));
    CHECK(near(d2_combat_scale_debuff_duration(2, -0.7f, 1), 3));
    CHECK(near(d2_combat_scale_debuff_duration(2, 0.5f, 0), 2));
    int flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
    mod(5, 1, D2_STATE_SILENCED, flags);
    mod(5, 2, D2_STATE_ROOTED, flags);
    mod(5, 3, 0, flags).delta_ms_pct = -0.3f;
    mod(5, 4, D2_STATE_STUNNED, flags);
    mod(5, 5, D2_STATE_HEXED, flags);
    mod(5, 6, D2_STATE_BROKEN, D2_MOD_FLAG_DEBUFF);
    mod(5, 7, D2_STATE_PHASED, D2_MOD_FLAG_DISPELLABLE);
    b.stun_timer = b.silence_timer = b.slow_timer = 2;
    b.slow_pct = 0.3f;
    d2_combat_dispel(&env, 5, 0);
    D2ModAggStats s = d2_mod_aggregate(&env.ext.mods[5]);
    CHECK(s.state_mask == (D2_STATE_STUNNED | D2_STATE_HEXED | D2_STATE_BROKEN | D2_STATE_PHASED));
    CHECK(b.stun_timer == 2 && !b.silence_timer && !b.slow_timer && !b.slow_pct && !s.ms_pct);
    d2_combat_dispel(&env, 5, 1);
    CHECK(!b.stun_timer && d2_mod_aggregate(&env.ext.mods[5]).state_mask == (D2_STATE_BROKEN | D2_STATE_PHASED));

    int misses = 0, mkb = 0, true_strike = 0;
    for (int i = 0; i < 100000; ++i) {
        misses += d2_combat_roll_evasion(&env.rng_state, 0.5f, 0, 0);
        mkb += d2_combat_roll_evasion(&env.rng_state, 0.5f, 0, 0.8f);
        true_strike += d2_combat_roll_evasion(&env.rng_state, 1, 1, 0);
    }
    CHECK(misses > 49500 && misses < 50500);
    CHECK(mkb > 9500 && mkb < 10500);
    CHECK(true_strike == 0);
    CHECK(!d2_combat_roll_evasion(&env.rng_state, 1, 0, 1));
}

static void test_break_and_passives() {
    const float mana_burn[] = {28, 40, 52, 64};
    const float feast[] = {35, 50, 65, 80};
    const float swipes[] = {10, 19, 28, 37};
    for (int i = 0; i < 4; ++i) {
        reset(1);
        env.ext.ability_lvl[0][0] = (uint8_t)(i + 1);
        CHECK(near(hit(), 100 + mana_burn[i] / 2) && near(b.mp, 500 - mana_burn[i]));
        reset(54);
        env.ext.ability_lvl[0][2] = (uint8_t)(i + 1);
        CHECK(near(hit(), 100 + feast[i]) && near(a.hp, 500 + feast[i]));
        reset(70);
        env.ext.ability_lvl[0][2] = (uint8_t)(i + 1);
        CHECK(near(hit(), 100 + swipes[i]) && near(hit(), 100 + 2*swipes[i]));
    }
    reset(44);
    env.ext.prd_streak[0][3] = 100;
    mod(0, 11, D2_STATE_BROKEN);
    CHECK(near(hit(), 100) && env.ext.prd_streak[0][3] == 100);
    env.ext.mods[0] = {};
    CHECK(near(hit(), 450) && env.ext.prd_streak[0][3] == 0);

    reset(28);
    b.bkb_timer = 10;
    mod(5, 10, 0).delta_status_res = 0.5f;
    for (int i = 0; i < 3; ++i) CHECK(hit() == 100 && !b.stun_timer);
    mod(0, 10, D2_STATE_BROKEN);
    CHECK(hit() == 100 && !b.stun_timer && cb.hit_counter[0] == 3);
    env.ext.mods[0] = {};
    CHECK(hit() == 300 && near(b.stun_timer, 0.55f) && cb.hit_counter[0] == 0);
    d2_combat_dispel(&env, 5, 1);
    CHECK(!b.stun_timer);

    reset(1);
    mod(0, 10, D2_STATE_BROKEN);
    CHECK(hit() == 100 && b.mp == 500);
    env.ext.mods[0] = {};
    CHECK(hit() == 132 && b.mp == 436);
    b.mp = 12;
    CHECK(hit() == 106 && b.mp == 0);
    CHECK(hit() == 100 && b.mp == 0);

    reset(18);
    D2Hero &front = spawn(6, 300, 20);
    front.armor = 10;
    spawn(7, -50);
    spawn(8, 300, 300);
    spawn(9, 701);
    spawn(1, 200);
    D2Creep &creep = env.creeps[0];
    creep.hp = creep.max_hp = 500;
    creep.alive = creep.team = 1;
    creep.x = 350;
    mod(0, 10, D2_STATE_BROKEN);
    CHECK(hit() == 100 && front.hp == 2000 && creep.hp == 500);
    env.ext.mods[0] = {};
    CHECK(hit() == 100 && b.hp == 1800 && near(front.hp, 1937.5f) && creep.hp == 400);
    CHECK(env.heroes[7].hp == 2000 && env.heroes[8].hp == 2000 && env.heroes[9].hp == 2000);
    CHECK(env.heroes[1].hp == 2000);
    CHECK(d2_combat_on_hero_attack_hit(&cb, &env, 0, d2_combat_creep(&creep), 100) == 100);
    CHECK(creep.hp == 300 && b.hp == 1700);

    reset(54);
    cb.lifesteal_pct[0] = 0.25f;
    CHECK(near(hit(), 180) && near(a.hp, 625));
    a.hp = 1990;
    CHECK(near(hit(), 180) && near(a.hp, 2000));

    reset(70);
    spawn(6, 200);
    CHECK(hit() == 137 && hit() == 174);
    CHECK(hit(100, 6) == 137 && hit() == 211);
    float phys, magic, pure, heal;
    d2_mod_tick_bank(&env.ext.mods[5], 21, &phys, &magic, &pure, &heal);
    CHECK(hit() == 137);

    reset(76);
    cb.lifesteal_pct[0] = 0.5f;
    b.armor = 10;
    b.magic_resist = 0.9f;
    cb.phys_barrier[5] = 12.5f;
    CHECK(near(hit(), 110) && near(a.hp, 525));
    CHECK(near(a.mp, 400) && near(hit(), 110.5f));
    cb.phys_barrier[5] = 999;
    CHECK(near(hit(), 38.4f) && near(a.hp, 556.25f));
}

static void test_procs_and_cooldowns() {
    reset(8);
    env.ext.prd_streak[0][2] = 100;
    CHECK(near(hit(), 190));
    reset(42);
    CHECK(near(hit(), 270) && a.cd_e == 6 && near(hit(), 100));
    a.cd_e = 0;
    CHECK(near(hit(), 270));
    reset(81);
    env.ext.prd_streak[0][2] = 100;
    float crit = hit();
    CHECK(crit >= 120 && crit <= 270 && near(a.hp, 500 + 0.6f*crit));
    reset(6);
    b.armor = 100;
    env.ext.prd_streak[0][3] = 100;
    CHECK(near(hit(), 190));
    reset(35);
    env.ext.prd_streak[0][1] = 100;
    CHECK(near(hit(), 210) && b.x > 100 && b.y == 0);
    reset(41);
    mod(5, 12, D2_STATE_BKB);
    env.ext.prd_streak[0][2] = 100;
    CHECK(near(hit(), 200) && near(b.stun_timer, 0.5f));
    reset(71);
    b.bkb_timer = 5;
    a.move_speed = 400;
    env.ext.prd_streak[0][2] = 100;
    CHECK(near(hit(), 236) && near(b.stun_timer, 1.5f));
    reset(75);
    CHECK(near(hit(), 120));
    reset(62);
    b.gold = 25;
    CHECK(near(hit(), 275) && b.gold == 0 && a.gold == 25);
    CHECK(hit() == 100 && a.gold == 25);
    reset(23);
    spawn(6, 400);
    CHECK(near(hit(), 240) && env.heroes[6].hp == 1640);
    CHECK(hit() == 100 && env.heroes[6].hp == 1640);
    reset(11);
    a.souls = 5;
    b.armor = 7;
    CHECK(near(hit(), 110));
    b.hp = 5;
    CHECK(hit() == 5 && a.souls == 9);
    spawn(6, 1201);
    CHECK(hit(100, 6) == 118);
    mod(0, 1, D2_STATE_BROKEN);
    env.heroes[6].x = 100;
    CHECK(hit(100, 6) == 100);
}

static void test_stacks() {
    reset(47);
    hit();
    hit();
    float phys, magic, pure, heal;
    d2_mod_tick_bank(&env.ext.mods[5], 1, &phys, &magic, &pure, &heal);
    CHECK(magic == 32 && near(damage(100, D2_DMG_MAGICAL), 120));
    d2_combat_dispel(&env, 5, 0);
    d2_mod_tick_bank(&env.ext.mods[5], 1, &phys, &magic, &pure, &heal);
    CHECK(magic == 0 && near(damage(100, D2_DMG_MAGICAL), 100));
    reset(59);
    hit();
    hit();
    d2_mod_tick_bank(&env.ext.mods[5], 1, &phys, &magic, &pure, &heal);
    CHECK(magic == 52 && a.hp == 420);
    reset(114);
    spawn(6, 150);
    for (int i = 0; i < 3; ++i) hit();
    hit(100, 6);
    CHECK(hit() == 100 && a.hp == 500);
    for (int i = 0; i < 4; ++i) CHECK(hit() == 280);
    CHECK(near(a.hp, 1396) && hit() == 100);
    reset(102);
    for (int i = 0; i < 3; ++i) hit();
    CHECK(!b.silence_timer);
    hit();
    CHECK(near(b.silence_timer, 3) && near(b.slow_pct, 0.25f));
    reset(135);
    spawn(1, 150).hp = 500;
    for (int i = 0; i < 3; ++i) hit();
    CHECK(hit() == 200 && a.hp == 600 && env.heroes[1].hp == 550);

    reset(70);
    struct Summon {
        float x, y, hp, max_hp, armor, mr, mp, dmg_taken_mult;
        uint8_t alive, team;
    } unit{100, 0, 300, 300, 0, 0, 100, 1, 1, 1};
    D2HeroModBank mods{};
    D2CombatTarget summon = d2_combat_summon(&unit, &mods);
    CHECK(d2_combat_on_hero_attack_hit(&cb, &env, 0, summon, 100) == 137);
    CHECK(d2_combat_on_hero_attack_hit(&cb, &env, 0, summon, 100) == 163);
    CHECK(!unit.alive && unit.hp == 0 && b.hp == 2000);
    reset(1);
    unit.alive = 1;
    unit.hp = 300;
    unit.dmg_taken_mult = 2;
    CHECK(d2_combat_on_hero_attack_hit(&cb, &env, 0, d2_combat_summon(&unit), 100) == 264);
    CHECK(unit.hp == 36 && unit.mp == 36);
}

int main() {
    test_flight();
    test_disjoint();
    test_damage();
    test_dispel_and_evasion();
    test_break_and_passives();
    test_procs_and_cooldowns();
    test_stacks();
    std::printf("test_sys_combat_unified: %d passed, %d failed\n", passed, failed);
    return failed ? 1 : 0;
}
