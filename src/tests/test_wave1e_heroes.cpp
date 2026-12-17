#include "heroes/hero_lich.cuh"
#include "heroes/hero_sniper.cuh"
#include "heroes/hero_phantom_assassin.cuh"
#include "heroes/hero_viper.cuh"
#include "heroes/hero_pudge.cuh"
#include <cstdio>
#include <cstring>
#include <cmath>

static int g_pass = 0, g_fail = 0;
#define CHECK(cond, msg) do { \
    if (cond) { ++g_pass; } \
    else { ++g_fail; std::fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); } \
} while (0)

static void reset_state(D2EnvState *env, D2HeroExtState *ext) {
    std::memset(env, 0, sizeof(*env));
    std::memset(ext, 0, sizeof(*ext));
    env->rng_state = 0x1234567u;
    D2Hero *c = &env->heroes[0];
    c->alive = 1; c->team = 0; c->level = 30;
    c->max_hp = 100000.0f; c->hp = 100000.0f;
    c->max_mp = 5000.0f; c->mp = 5000.0f;
    c->move_speed = 305.0f;
    c->base_dmg = 150.0f;
    c->armor = 0.0f;
    c->magic_resist = 0.25f;
    c->attack_range = 550.0f;
    c->yaw = 0.0f;
    D2Hero *t = &env->heroes[5];
    t->alive = 1; t->team = 1; t->level = 1;
    t->max_hp = 5620.0f; t->hp = 5620.0f;
    t->max_mp = 5000.0f; t->mp = 5000.0f;
    t->move_speed = 270.0f;
    t->base_dmg = 0.0f;
    t->armor = 0.0f;
    t->magic_resist = 0.25f;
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

static const D2LinearWave *find_wave(const D2HeroExtState *ext, uint16_t effect_id) {
    for (int i = 0; i < D2_MAX_LINEAR_WAVES; ++i) {
        const D2LinearWave *w = &ext->waves[i];
        if (w->active && w->effect_id == effect_id) return w;
    }
    return nullptr;
}

static bool nearf(float a, float b, float eps = 1e-3f) {
    return std::fabs(a - b) <= eps;
}

/* ===================== Lich (31) ===================== */
static void test_lich() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Frost Blast rank 4: primary 160 + AoE 200 magic -> 270.0 after 25% MR */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f;
    env.heroes[6].alive = 1; env.heroes[6].team = 1;
    env.heroes[6].max_hp = 5620.0f; env.heroes[6].hp = 5620.0f;
    env.heroes[6].magic_resist = 0.25f; env.heroes[6].armor = 0.0f;
    env.heroes[6].x = 650.0f; env.heroes[6].y = 0.0f;
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_lich_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Lich Q Frost Blast cast succeeded");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 270.0f), "Lich Q primary = (160+200)*0.75 = 270.0");
    CHECK(nearf(5620.0f - env.heroes[6].hp, 150.0f), "Lich Q secondary AoE = 200*0.75 = 150.0");
    const D2Modifier *fn = find_mod(&ext, 5, D2_MOD_LICH_FROST_NOVA);
    CHECK(fn != nullptr, "Lich Q Frost Blast slow modifier applied");
    if (fn) {
        CHECK(nearf(fn->duration, 4.0f), "Lich Q slow duration = 4s");
        CHECK(nearf(fn->delta_ms_pct, -0.25f), "Lich Q slow = -25% MS");
        CHECK(nearf(fn->delta_as, -60.0f), "Lich Q rank4 = -60 attack speed");
    }
    CHECK(nearf(env.heroes[5].slow_pct, 0.25f) && nearf(env.heroes[5].slow_timer, 4.0f),
          "Lich Q mirrors slow 25% / 4s onto hero");

    /* W Frost Shield rank 4: ally buff + 60 magic/s D2Thinker (45 df) + 0.5s 30% slow */
    reset_state(&env, &ext);
    D2Hero *ally = &env.heroes[1];
    ally->alive = 1; ally->team = 0; ally->level = 1;
    ally->max_hp = 2000.0f; ally->hp = 1000.0f;
    ally->x = 300.0f; ally->y = 200.0f;
    env.heroes[5].x = 500.0f; env.heroes[5].y = 0.0f;
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_lich_cast(&env, &ext, nullptr, 0, 1, 300.0f, 200.0f, 1);
    CHECK(ok == 1, "Lich W Frost Shield cast succeeded");
    const D2Thinker *fs = find_thinker(&ext, D2_MOD_LICH_FROST_SHIELD);
    CHECK(fs != nullptr, "Lich W spawns Frost Shield D2Thinker");
    if (fs) {
        CHECK(nearf(fs->radius, 600.0f), "Lich W thinker radius = 600");
        CHECK(nearf(fs->duration, 7.0f), "Lich W rank4 duration = 7s");
        CHECK(nearf(fs->interval, 1.0f), "Lich W tick interval = 1s");
        CHECK(nearf(fs->dmg, 60.0f), "Lich W rank4 tick raw = 60 magic");
        CHECK(fs->dmg_type == D2_DMG_MAGICAL, "Lich W thinker magical");
        CHECK(nearf(fs->x, 300.0f) && nearf(fs->y, 200.0f), "Lich W thinker centered on ally");
        CHECK(nearf(fs->apply_ms_pct, -0.30f), "Lich W slow = -30%");
        CHECK(nearf(fs->apply_mod_dur, 0.5f), "Lich W slow duration = 0.5s");
        CHECK(nearf(d2_hc_mitigate_damage(fs->dmg, fs->dmg_type, 0.0f, 0.25f, 0, 0), 45.0f),
              "Lich W tick = 45.0 vs 25% MR");
    }
    const D2Modifier *fb = find_mod(&ext, 1, D2_MOD_LICH_FROST_SHIELD);
    CHECK(fb != nullptr && nearf(fb->duration, 7.0f), "Lich W ally buff duration = 7s");
    if (fb) {
        CHECK(nearf(fb->delta_armor, 15.0f), "Lich W rank4 = 60% reduction (15 equiv armor)");
    }
    const D2Modifier *fss = find_mod(&ext, 5, D2_MOD_LICH_FROST_SHIELD_SLOW);
    CHECK(fss != nullptr, "Lich W slow modifier applied to enemy in 600u");
    if (fss) {
        CHECK(nearf(fss->duration, 0.5f) && nearf(fss->delta_ms_pct, -0.30f),
              "Lich W slow 30% for 0.5s");
    }

    /* E Sinister Gaze rank 4: 2s disable, pull 50%, 25%/s mana drain */
    reset_state(&env, &ext);
    env.heroes[0].mp = 1000.0f;
    env.heroes[5].x = 500.0f;
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_lich_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Lich E Sinister Gaze cast succeeded");
    CHECK(nearf(env.heroes[5].x, 250.0f), "Lich E pulls target 50% toward Lich");
    CHECK(nearf(env.heroes[5].mp, 4875.0f), "Lich E drains 125 mana on first 0.1s tick");
    CHECK(nearf(env.heroes[0].mp, 1125.0f), "Lich E transfers 125 mana to caster");
    const D2Modifier *sg = find_mod(&ext, 5, D2_MOD_LICH_SINISTER_GAZE);
    CHECK(sg != nullptr, "Lich E disable modifier applied");
    if (sg) {
        CHECK(nearf(sg->duration, 2.0f), "Lich E rank4 channel = 2s");
        CHECK((sg->state_mask & D2_STATE_STUNNED) != 0u, "Lich E applies STUNNED state");
        CHECK((sg->state_mask & D2_STATE_SILENCED) != 0u, "Lich E applies SILENCED state");
        CHECK((sg->state_mask & D2_STATE_DISARMED) != 0u, "Lich E applies DISARMED state");
        CHECK((sg->state_mask & D2_STATE_MUTED) != 0u, "Lich E applies MUTED state");
        CHECK((sg->state_mask & D2_STATE_FEARED) != 0u, "Lich E applies FEARED state");
    }
    float drained = d2_hero_lich_sinister_gaze_drain(&env, &ext, 0, 5, 1.0f);
    CHECK(nearf(drained, 1218.75f, 0.02f), "Lich E drains 25% current mana per second");

    /* R Chain Frost rank 3: 500 magic -> 375 df, bounce +20 -> 390 df, -65% slow */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f;
    env.heroes[6].alive = 1; env.heroes[6].team = 1;
    env.heroes[6].max_hp = 5620.0f; env.heroes[6].hp = 5620.0f;
    env.heroes[6].magic_resist = 0.25f; env.heroes[6].armor = 0.0f;
    env.heroes[6].x = 900.0f; env.heroes[6].y = 0.0f;
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_lich_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Lich R Chain Frost cast succeeded");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 375.0f), "Lich R rank3 primary = 375.0");
    CHECK(nearf(5620.0f - env.heroes[6].hp, 390.0f), "Lich R first bounce = (500+20)*0.75 = 390.0");
    const D2Modifier *cf = find_mod(&ext, 5, D2_MOD_LICH_CHAIN_FROST);
    CHECK(cf != nullptr, "Lich R slow modifier applied");
    if (cf) {
        CHECK(nearf(cf->duration, 2.5f), "Lich R slow duration = 2.5s");
        CHECK(nearf(cf->delta_ms_pct, -0.65f), "Lich R slow = -65% MS");
        CHECK(nearf(cf->delta_as, -65.0f), "Lich R slow = -65 AS");
    }
    const D2Modifier *cfb = find_mod(&ext, 5, D2_MOD_LICH_CHAIN_FROST_BOUND);
    CHECK(cfb != nullptr && nearf(cfb->duration, 2.0f), "Lich R frostbound = 2s");
}

/* ===================== Sniper (35) ===================== */
static void test_sniper() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Shrapnel rank 4: delay 1.2s, 10s, 1s ticks, 475u, 75 magic (56.25 df), 25% slow */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f;
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_sniper_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Sniper Q Shrapnel cast succeeded");
    const D2Thinker *sh = find_thinker(&ext, D2_MOD_SNIPER_SHRAPNEL);
    CHECK(sh != nullptr, "Sniper Q spawns Shrapnel D2Thinker");
    if (sh) {
        CHECK(nearf(sh->delay, 1.2f), "Sniper Q damage delay = 1.2s");
        CHECK(nearf(sh->duration, 10.0f), "Sniper Q duration = 10s");
        CHECK(nearf(sh->interval, 1.0f), "Sniper Q tick interval = 1s");
        CHECK(nearf(sh->radius, 475.0f), "Sniper Q rank4 radius = 475");
        CHECK(nearf(sh->dmg, 75.0f), "Sniper Q rank4 raw = 75 magic/tick");
        CHECK(sh->dmg_type == D2_DMG_MAGICAL, "Sniper Q damage type magical");
        CHECK(nearf(sh->apply_ms_pct, -0.25f), "Sniper Q slow = -25%");
        CHECK(nearf(d2_hc_mitigate_damage(sh->dmg, sh->dmg_type, 0.0f, 0.25f, 0, 0), 56.25f),
              "Sniper Q tick = 56.25 vs 25% MR");
    }
    const D2Modifier *ss = find_mod(&ext, 5, D2_MOD_SNIPER_SHRAPNEL_SLOW);
    CHECK(ss != nullptr, "Sniper Q slow modifier applied");
    if (ss) {
        CHECK(nearf(ss->duration, 2.0f) && nearf(ss->delta_ms_pct, -0.25f),
              "Sniper Q slow 25% for 2s");
    }

    /* W Headshot rank 4: 40% PRD proc for +110 physical & -100 AS/100% MS slow */
    reset_state(&env, &ext);
    env.heroes[5].x = 300.0f;
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_sniper_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Sniper W Headshot passive slot succeeded");
    CHECK(find_mod(&ext, 0, D2_MOD_SNIPER_HEADSHOT) != nullptr,
          "Sniper W passive marker applied");
    int hprocs = 0, hbad = 0;
    for (int i = 0; i < 10000; ++i) {
        float bonus = -1.0f;
        int p = d2_hero_sniper_headshot_roll(&env, &ext, 0, 4, 5, &bonus);
        if (p) {
            ++hprocs;
            if (!nearf(bonus, 110.0f)) ++hbad;
        } else if (!nearf(bonus, 0.0f)) {
            ++hbad;
        }
    }
    CHECK(hprocs > 3600 && hprocs < 4400, "Sniper W PRD 40% proc near 4000/10000");
    CHECK(hbad == 0, "Sniper W rank4 proc bonus exactly 110 physical");
    const D2Modifier *hs = find_mod(&ext, 5, D2_MOD_SNIPER_HEADSHOT_SLOW);
    CHECK(hs != nullptr, "Sniper W Headshot slow modifier applied on proc");
    if (hs) {
        CHECK(nearf(hs->duration, 0.5f), "Sniper W rank4 slow duration = 0.5s");
        CHECK(nearf(hs->delta_ms_pct, -1.0f), "Sniper W slow = -100% MS");
        CHECK(nearf(hs->delta_as, -100.0f), "Sniper W slow = -100 AS");
    }

    /* E Take Aim rank 4: +400 passive +300 active range, -65% self MS for 3s */
    reset_state(&env, &ext);
    env.heroes[0].attack_range = 550.0f;
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_sniper_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Sniper E Take Aim cast succeeded");
    CHECK(nearf(env.heroes[0].attack_range, 1250.0f), "Sniper E range = 550+400+300 = 1250");
    CHECK(find_mod(&ext, 0, D2_MOD_SNIPER_TAKE_AIM_PASSIVE) != nullptr,
          "Sniper E passive +400 range marker applied");
    const D2Modifier *ta = find_mod(&ext, 0, D2_MOD_SNIPER_TAKE_AIM);
    CHECK(ta != nullptr, "Sniper E active buff modifier applied");
    if (ta) {
        CHECK(nearf(ta->duration, 3.0f), "Sniper E active duration = 3s");
        CHECK(nearf(ta->delta_ms_pct, -0.65f), "Sniper E active = -65% self MS");
    }

    /* R Assassinate rank 3: 500 magic (375 df) + 50% bonus attack (225) + 0.01s stun */
    reset_state(&env, &ext);
    env.heroes[0].base_dmg = 150.0f;
    env.heroes[5].x = 500.0f;
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_sniper_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Sniper R Assassinate cast succeeded");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 600.0f, 0.01f),
          "Sniper R rank3 = 375 magic + 225 physical = 600");
    const D2Modifier *as = find_mod(&ext, 5, D2_MOD_SNIPER_ASSASSINATE);
    CHECK(as != nullptr, "Sniper R mini-stun modifier applied");
    if (as) {
        CHECK(nearf(as->duration, 0.01f), "Sniper R mini-stun = 0.01s");
        CHECK((as->state_mask & D2_STATE_STUNNED) != 0u, "Sniper R applies STUNNED state");
    }
}

/* ===================== Phantom Assassin (44) ===================== */
static void test_phantom_assassin() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Stifling Dagger rank 4: 80 + 75% * 170 = 207.5 physical, -50% slow 3s */
    reset_state(&env, &ext);
    env.heroes[0].base_dmg = 170.0f;
    env.heroes[5].x = 500.0f;
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_phantom_assassin_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "PA Q Stifling Dagger cast succeeded");
    CHECK(nearf(5620.0f - env.heroes[5].hp, 207.5f, 0.01f),
          "PA Q rank4 = 80 + 0.75*170 = 207.5 physical");
    const D2Modifier *sd = find_mod(&ext, 5, D2_MOD_PA_STIFLING_DAGGER);
    CHECK(sd != nullptr, "PA Q slow modifier applied");
    if (sd) {
        CHECK(nearf(sd->duration, 3.0f), "PA Q rank4 slow duration = 3.0s");
        CHECK(nearf(sd->delta_ms_pct, -0.50f), "PA Q slow = -50% MS");
    }

    /* W Phantom Strike rank 4: blink to target + +200 AS for 3s */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f;
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_phantom_assassin_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "PA W Phantom Strike cast succeeded");
    CHECK(nearf(env.heroes[0].x, 500.0f, 0.01f), "PA W blinks to target position");
    const D2Modifier *ps = find_mod(&ext, 0, D2_MOD_PA_PHANTOM_STRIKE);
    CHECK(ps != nullptr, "PA W attack speed buff applied");
    if (ps) {
        CHECK(nearf(ps->duration, 3.0f), "PA W buff duration = 3s");
        CHECK(nearf(ps->delta_as, 200.0f), "PA W rank4 = +200 attack speed");
    }

    /* E Blur rank 4: 50% evasion passive + 20s active +24% MS invis/phased */
    reset_state(&env, &ext);
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_phantom_assassin_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "PA E Blur cast succeeded");
    const D2Modifier *blur = find_mod(&ext, 0, D2_MOD_PA_BLUR);
    CHECK(blur != nullptr, "PA E passive Blur modifier applied");
    if (blur) {
        CHECK(nearf(blur->delta_evasion, 0.50f), "PA E rank4 evasion = 50%");
    }
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.evasion, 0.50f), "PA E aggregate evasion = 0.50");
    const D2Modifier *ba = find_mod(&ext, 0, D2_MOD_PA_BLUR_ACTIVE);
    CHECK(ba != nullptr, "PA E Blur active modifier applied");
    if (ba) {
        CHECK(nearf(ba->duration, 20.0f), "PA E active duration = 20s");
        CHECK(nearf(ba->delta_ms_pct, 0.24f), "PA E active = +24% MS");
        CHECK((ba->state_mask & D2_STATE_INVIS) != 0u, "PA E active grants INVIS");
        CHECK((ba->state_mask & D2_STATE_PHASED) != 0u, "PA E active grants PHASED");
    }

    /* R Coup de Grace rank 3: 17% PRD crit for 450% total damage */
    reset_state(&env, &ext);
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_phantom_assassin_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "PA R Coup de Grace passive slot succeeded");
    CHECK(find_mod(&ext, 0, D2_MOD_PA_COUP_DE_GRACE) != nullptr,
          "PA R passive marker applied");
    int crits = 0, bad_mult = 0;
    for (int i = 0; i < 10000; ++i) {
        float out = 0.0f;
        int c = d2_hero_phantom_assassin_coup_de_grace_roll(&env, &ext, 0, 3, 170.0f, &out);
        if (c) {
            ++crits;
            if (!nearf(out, 765.0f)) ++bad_mult;
        } else if (!nearf(out, 170.0f)) {
            ++bad_mult;
        }
    }
    CHECK(crits > 1400 && crits < 2000, "PA R PRD 17% crit near 1700/10000");
    CHECK(bad_mult == 0, "PA R rank3 crit = 170 * 450% = 765");
    CHECK(nearf(d2_hero_phantom_assassin_stifling_dagger_damage(4, 170.0f), 207.5f),
          "PA Q damage helper rank4 = 207.5");
    for (int rank = 1; rank <= 3; ++rank) {
        const float expect[3] = { 200.0f, 325.0f, 450.0f };
        int saw_crit = 0, bad = 0;
        for (int i = 0; i < 5000; ++i) {
            float out = 0.0f;
            int c = d2_hero_phantom_assassin_coup_de_grace_roll(&env, &ext, 0, rank, 100.0f, &out);
            if (c) {
                ++saw_crit;
                if (!nearf(out, expect[rank - 1])) ++bad;
            } else if (!nearf(out, 100.0f)) {
                ++bad;
            }
        }
        CHECK(saw_crit > 0 && bad == 0, "PA R crit multiplier table rank value");
    }
}

/* ===================== Viper (47) ===================== */
static void test_viper() {
    D2EnvState env;
    D2HeroExtState ext;

    /* Q Poison Attack rank 4: stacks up to 6, 16 magic DPS, -10% MR, -12% MS */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f;
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_viper_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Viper Q Poison Attack cast succeeded");
    const D2Modifier *pa = find_mod(&ext, 5, D2_MOD_VIPER_POISON_ATTACK);
    CHECK(pa != nullptr, "Viper Q poison modifier applied");
    if (pa) {
        CHECK(pa->stacks == 1, "Viper Q first cast 1 stack");
        CHECK(nearf(pa->dot_dmg, 16.0f), "Viper Q rank4 dot = 16 magic/stack");
        CHECK(pa->dot_dmg_type == D2_DMG_MAGICAL, "Viper Q damage type magical");
        CHECK(nearf(pa->tick_interval, 1.0f), "Viper Q tick interval = 1s");
        CHECK(nearf(pa->duration, 4.0f), "Viper Q duration = 4s");
        CHECK(pa->max_stacks == 6, "Viper Q max stacks = 6");
        CHECK(nearf(pa->delta_mr, -0.10f), "Viper Q rank4 = -10% magic resistance");
        CHECK(nearf(pa->delta_ms_pct, -0.12f), "Viper Q rank4 = -12% MS");
    }
    float pd = 0.0f, md = 0.0f, pud = 0.0f, heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 1.0f, &pd, &md, &pud, &heal);
    CHECK(nearf(md, 16.0f), "Viper Q emits 16 raw magic on 1st stack tick");
    CHECK(nearf(d2_hc_deal_hero_damage(&env, &ext, 0, 5, md, D2_DMG_MAGICAL, 0), 13.2f),
          "Viper Q 1 stack tick = 13.2 with -10% MR applied");
    for (int i = 0; i < 5; ++i) {
        d2_hero_viper_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    }
    pa = find_mod(&ext, 5, D2_MOD_VIPER_POISON_ATTACK);
    CHECK(pa != nullptr, "Viper Q refreshed modifier present");
    if (pa) {
        CHECK(pa->stacks == 6, "Viper Q stacks to 6 on repeated casts");
    }
    CHECK(nearf(env.heroes[5].slow_pct, 0.72f), "Viper Q stacks mirror 72% slow");
    D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
    CHECK(nearf(agg.mr, -0.60f, 1e-3f), "Viper Q 6 stacks aggregate -60% MR");
    md = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 1.0f, &pd, &md, &pud, &heal);
    CHECK(nearf(md, 96.0f), "Viper Q 6 stacks tick = 96 raw magic");

    /* W Nethertoxin rank 4: 400u periodic magic thinker ramp 22.5..62.5/tick + BREAK */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f;
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_viper_cast(&env, &ext, nullptr, 0, 1, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Viper W Nethertoxin cast succeeded");
    const D2Thinker *nt = find_thinker(&ext, D2_MOD_VIPER_NETHERTOXIN);
    CHECK(nt != nullptr, "Viper W spawns Nethertoxin D2Thinker");
    if (nt) {
        CHECK(nearf(nt->delay, 500.0f / 2400.0f, 1e-3f), "Viper W projectile delay = 0.208s");
        CHECK(nearf(nt->duration, 8.0f), "Viper W rank4 duration = 8s");
        CHECK(nearf(nt->interval, 0.5f), "Viper W tick interval = 0.5s");
        CHECK(nearf(nt->radius, 400.0f), "Viper W radius = 400");
        CHECK(nearf(nt->dmg, 22.5f), "Viper W initial tick raw = 45/2 = 22.5");
        CHECK(nt->dmg_type == D2_DMG_MAGICAL, "Viper W damage type magical");
        CHECK((nt->apply_state_mask & D2_STATE_BROKEN) != 0u, "Viper W thinker applies BREAK state");
        CHECK(nearf(nt->apply_mod_dur, 8.0f), "Viper W debuff duration = 8s");
    }
    const D2Modifier *ntb = find_mod(&ext, 5, D2_MOD_VIPER_NETHERTOXIN);
    CHECK(ntb != nullptr, "Viper W BREAK debuff applied to enemy");
    if (ntb) {
        CHECK((ntb->state_mask & D2_STATE_BROKEN) != 0u, "Viper W applies D2_STATE_BROKEN");
        CHECK(nearf(ntb->delta_as, -60.0f), "Viper W rank4 = -60 AS");
        CHECK(nearf(ntb->duration, 8.0f), "Viper W debuff duration = 8s");
    }
    CHECK(nearf(d2_hero_viper_nethertoxin_tick_damage(4, 0), 22.5f) &&
          nearf(d2_hero_viper_nethertoxin_tick_damage(4, 1), 27.5f) &&
          nearf(d2_hero_viper_nethertoxin_tick_damage(4, 8), 62.5f) &&
          nearf(d2_hero_viper_nethertoxin_tick_damage(4, 15), 62.5f),
          "Viper W damage ramp 22.5 -> 62.5 per tick capped at 4s");
    CHECK(nearf(22.5f * 0.75f, 16.875f) && nearf(62.5f * 0.75f, 46.875f),
          "Viper W post-25% MR oracle samples 16.88 / 46.88");

    /* E Corrosive Skin rank 4: +25% MR passive + retaliatory 25 magic/s DoT */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f;
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_viper_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Viper E Corrosive Skin cast succeeded");
    const D2Modifier *cs = find_mod(&ext, 0, D2_MOD_VIPER_CORROSIVE_SKIN);
    CHECK(cs != nullptr, "Viper E passive modifier applied to self");
    if (cs) {
        CHECK(nearf(cs->delta_mr, 0.25f), "Viper E rank4 = +25% magic resistance");
        CHECK(nearf(cs->duration, -1.0f), "Viper E passive duration = permanent");
    }
    agg = d2_mod_aggregate(&ext.mods[0]);
    CHECK(nearf(agg.mr, 0.25f), "Viper E aggregate MR = +25%");
    int ret = d2_hero_viper_corrosive_skin_retaliate(&env, &ext, 0, 5, 4);
    CHECK(ret == 1, "Viper E retaliate applies to attacker within 1200u");
    const D2Modifier *csd = find_mod(&ext, 5, D2_MOD_VIPER_CORROSIVE_SKIN_DOT);
    CHECK(csd != nullptr, "Viper E retaliatory DoT modifier applied");
    if (csd) {
        CHECK(nearf(csd->duration, 4.0f), "Viper E retaliatory DoT duration = 4s");
        CHECK(nearf(csd->tick_interval, 1.0f), "Viper E retaliatory tick = 1s");
        CHECK(nearf(csd->dot_dmg, 25.0f), "Viper E rank4 retaliatory = 25 magic/s");
        CHECK(csd->dot_dmg_type == D2_DMG_MAGICAL, "Viper E retaliatory magical");
        CHECK(nearf(csd->delta_as, -36.0f), "Viper E rank4 = -36 attacker AS");
    }
    pd = md = pud = heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 4.0f, &pd, &md, &pud, &heal);
    CHECK(nearf(md, 100.0f), "Viper E 4s retaliatory total = 100 raw magic");
    CHECK(nearf(d2_hc_deal_hero_damage(&env, &ext, 0, 5, md, D2_DMG_MAGICAL, 0), 75.0f),
          "Viper E total = 75.0 after 25% MR");

    /* R Viper Strike rank 3: BKB-piercing 6s DoT 150 magic/s, -80% MS, -180 AS, BREAK */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f;
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_viper_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Viper R Viper Strike cast succeeded");
    const D2Modifier *vs = find_mod(&ext, 5, D2_MOD_VIPER_VIPER_STRIKE);
    CHECK(vs != nullptr, "Viper R modifier applied");
    if (vs) {
        CHECK(nearf(vs->duration, 6.0f), "Viper R duration = 6s");
        CHECK(nearf(vs->tick_interval, 1.0f), "Viper R tick interval = 1s");
        CHECK(nearf(vs->dot_dmg, 150.0f), "Viper R rank3 = 150 magic per tick");
        CHECK(vs->dot_dmg_type == D2_DMG_MAGICAL, "Viper R magical DoT");
        CHECK((vs->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u, "Viper R pierces BKB");
        CHECK((vs->state_mask & D2_STATE_BROKEN) != 0u, "Viper R applies BREAK state");
        CHECK(nearf(vs->delta_ms_pct, -0.80f), "Viper R rank3 = -80% MS");
        CHECK(nearf(vs->delta_as, -180.0f), "Viper R rank3 = -180 AS");
    }
    pd = md = pud = heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 6.0f, &pd, &md, &pud, &heal);
    CHECK(nearf(md, 900.0f), "Viper R 6 ticks = 900 raw magic");
    CHECK(nearf(d2_hc_deal_hero_damage(&env, &ext, 0, 5, md, D2_DMG_MAGICAL, 0), 675.0f),
          "Viper R total = 675.0 after 25% MR");

    /* R vs BKB: debuff applies and piercing damage ignores BKB MR bonus */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f;
    env.heroes[5].bkb_timer = 5.0f;
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_viper_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Viper R cast on BKB target succeeds");
    vs = find_mod(&ext, 5, D2_MOD_VIPER_VIPER_STRIKE);
    CHECK(vs != nullptr, "Viper R BKB-piercing debuff applied through BKB");
    if (vs) {
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, vs->dot_dmg,
                                             vs->dot_dmg_type, 1);
        CHECK(nearf(dealt, 112.5f), "Viper R BKB-piercing tick = 112.5 vs 25% MR");
    }
}

/* ===================== Pudge (14) ===================== */
static void test_pudge() {
    D2EnvState env;
    D2HeroExtState ext;
    float pd = 0.0f, md = 0.0f, pud = 0.0f, heal = 0.0f;

    /* Q Meat Hook rank 4: 360 pure D2LinearWave, 1300 range, 1600 u/s, 100 width + pull */
    reset_state(&env, &ext);
    env.heroes[5].x = 500.0f;
    env.heroes[5].armor = 20.0f;
    ext.ability_lvl[0][0] = 4;
    int ok = d2_hero_pudge_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
    CHECK(ok == 1, "Pudge Q Meat Hook cast succeeded");
    const D2LinearWave *mh = find_wave(&ext, D2_MOD_PUDGE_MEAT_HOOK);
    CHECK(mh != nullptr, "Pudge Q spawns Meat Hook D2LinearWave");
    if (mh) {
        CHECK(nearf(mh->dmg, 360.0f), "Pudge Q rank4 = 360 pure damage");
        CHECK(mh->dmg_type == D2_DMG_PURE, "Pudge Q damage type PURE");
        CHECK(mh->pierces_bkb == 1, "Pudge Q pure damage pierces BKB");
        CHECK(nearf(mh->vx, 1600.0f, 0.01f) && nearf(mh->vy, 0.0f, 0.01f),
              "Pudge Q speed = 1600 u/s");
        CHECK(nearf(mh->max_dist, 1300.0f), "Pudge Q cast range = 1300");
        CHECK(nearf(mh->start_radius, 50.0f) && nearf(mh->end_radius, 50.0f),
              "Pudge Q width = 100 (radius 50)");
        CHECK(mh->apply_state_mask == D2_STATE_STUNNED, "Pudge Q applies STUNNED on hit");
        CHECK(mh->pierces_bkb == 1, "Pudge Q pull/stun pierces BKB");
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, mh->dmg,
                                             mh->dmg_type, mh->pierces_bkb);
        CHECK(nearf(dealt, 360.0f), "Pudge Q pure damage = 360 through 20 armor");
    }
    int pulled = d2_hero_pudge_meat_hook_pull(&env, &ext, 0, 5, 0.25f);
    CHECK(pulled == 1 && nearf(env.heroes[5].x, 100.0f, 0.01f),
          "Pudge Q pull helper drags target 400u toward Pudge");

    /* W Rot rank 4: 250u AoE, 24 magic per 0.2s tick, -32% slow, self-damage */
    reset_state(&env, &ext);
    env.heroes[0].max_hp = 2000.0f; env.heroes[0].hp = 2000.0f;
    env.heroes[5].x = 200.0f;
    env.heroes[6].alive = 1; env.heroes[6].team = 1;
    env.heroes[6].max_hp = 5620.0f; env.heroes[6].hp = 5620.0f;
    env.heroes[6].magic_resist = 0.25f; env.heroes[6].armor = 0.0f;
    env.heroes[6].x = 500.0f; env.heroes[6].y = 0.0f;
    ext.ability_lvl[0][1] = 4;
    ok = d2_hero_pudge_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Pudge W Rot toggle on succeeded");
    const D2Modifier *rot_c = find_mod(&ext, 0, D2_MOD_PUDGE_ROT);
    CHECK(rot_c != nullptr && nearf(rot_c->duration, -1.0f),
          "Pudge W self Rot marker permanent while toggled");
    if (rot_c) {
        CHECK(nearf(rot_c->tick_interval, 0.2f), "Pudge W tick interval = 0.2s");
        CHECK(nearf(rot_c->dot_dmg, 24.0f), "Pudge W rank4 = 120 DPS * 0.2 = 24 magic/tick");
        CHECK(rot_c->dot_dmg_type == D2_DMG_MAGICAL, "Pudge W magical DoT");
    }
    const D2Modifier *rot_t = find_mod(&ext, 5, D2_MOD_PUDGE_ROT);
    CHECK(rot_t != nullptr, "Pudge W Rot modifier applied to enemy in 250u");
    if (rot_t) {
        CHECK(nearf(rot_t->tick_interval, 0.2f) && nearf(rot_t->dot_dmg, 24.0f),
              "Pudge W enemy tick = 24 magic per 0.2s");
        CHECK(nearf(rot_t->delta_ms_pct, -0.32f), "Pudge W rank4 = -32% MS slow");
        CHECK(nearf(rot_t->duration, 0.5f), "Pudge W enemy slow refresh = 0.5s");
    }
    CHECK(find_mod(&ext, 6, D2_MOD_PUDGE_ROT) == nullptr,
          "Pudge W Rot does not hit enemy outside 250u");
    pd = md = pud = heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 0.2f, &pd, &md, &pud, &heal);
    CHECK(nearf(md, 24.0f), "Pudge W enemy emits 24 raw magic per 0.2s");
    CHECK(nearf(d2_hc_deal_hero_damage(&env, &ext, 0, 5, md, D2_DMG_MAGICAL, 0), 18.0f),
          "Pudge W enemy tick = 18.0 vs 25% MR");
    pd = md = pud = heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[0], 0.2f, &pd, &md, &pud, &heal);
    CHECK(nearf(md, 24.0f), "Pudge W self-damage emits 24 raw magic per 0.2s");
    ok = d2_hero_pudge_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Pudge W Rot toggle off succeeded");
    CHECK(find_mod(&ext, 0, D2_MOD_PUDGE_ROT) == nullptr &&
          find_mod(&ext, 5, D2_MOD_PUDGE_ROT) == nullptr,
          "Pudge W toggle off removes Rot modifiers");
    CHECK(nearf(env.heroes[5].slow_timer, 0.0f), "Pudge W toggle off clears slow");

    /* E Flesh Heap rank 4: 7s buff blocking 26 physical damage */
    reset_state(&env, &ext);
    ext.ability_lvl[0][2] = 4;
    ok = d2_hero_pudge_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
    CHECK(ok == 1, "Pudge E Flesh Heap cast succeeded");
    const D2Modifier *fh = find_mod(&ext, 0, D2_MOD_PUDGE_FLESH_HEAP);
    CHECK(fh != nullptr, "Pudge E Flesh Heap modifier applied");
    if (fh) {
        CHECK(nearf(fh->duration, 7.0f), "Pudge E rank4 duration = 7s");
        CHECK(nearf(fh->delta_armor, 26.0f), "Pudge E rank4 = 26 damage block");
    }
    CHECK(nearf(d2_hero_pudge_flesh_heap_block(1), 8.0f) &&
          nearf(d2_hero_pudge_flesh_heap_block(2), 14.0f) &&
          nearf(d2_hero_pudge_flesh_heap_block(3), 20.0f) &&
          nearf(d2_hero_pudge_flesh_heap_block(4), 26.0f),
          "Pudge E block table 8/14/20/26");
    CHECK(nearf(d2_hero_pudge_flesh_heap_mitigate(&env, &ext, 0, D2_DMG_PHYSICAL, 100.0f), 74.0f) &&
          nearf(d2_hero_pudge_flesh_heap_mitigate(&env, &ext, 0, D2_DMG_PHYSICAL, 10.0f), 0.0f) &&
          nearf(d2_hero_pudge_flesh_heap_mitigate(&env, &ext, 0, D2_DMG_MAGICAL, 100.0f), 100.0f),
          "Pudge E mitigates 26 physical, floors at 0, ignores magic");

    /* R Dismember rank 3: BKB-piercing 6 ticks of (120+0.7*STR)/6*2.75 magic + stun + heal */
    reset_state(&env, &ext);
    env.heroes[0].max_hp = 2720.0f;
    env.heroes[0].hp = 1000.0f;
    env.heroes[5].x = 150.0f;
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_pudge_cast(&env, &ext, nullptr, 0, 3, 150.0f, 0.0f, 5);
    CHECK(ok == 1, "Pudge R Dismember cast succeeded");
    CHECK(nearf(d2_hero_pudge_strength(30), 126.0f), "Pudge level30 strength = 126");
    const float expect_tick = (120.0f + 0.7f * 126.0f) * (2.75f / 6.0f);
    CHECK(nearf(expect_tick, 95.425f, 0.01f), "Pudge R tick formula = 95.425 raw");
    const D2Modifier *dm = find_mod(&ext, 5, D2_MOD_PUDGE_DISMEMBER);
    CHECK(dm != nullptr, "Pudge R Dismember modifier applied");
    if (dm) {
        CHECK(nearf(dm->duration, 2.75f), "Pudge R channel = 2.75s");
        CHECK(nearf(dm->tick_interval, 2.75f / 6.0f, 1e-3f), "Pudge R 6 ticks over 2.75s");
        CHECK(nearf(dm->dot_dmg, expect_tick, 0.01f), "Pudge R tick = 95.425 magic");
        CHECK(dm->dot_dmg_type == D2_DMG_MAGICAL, "Pudge R damage type magical");
        CHECK((dm->flags & D2_MOD_FLAG_PIERCES_BKB) != 0u, "Pudge R pierces BKB");
        CHECK((dm->state_mask & D2_STATE_STUNNED) != 0u, "Pudge R applies STUNNED state");
    }
    CHECK(nearf(env.heroes[5].stun_timer, 2.75f), "Pudge R stun lasts 2.75s");
    const float expect_heal = expect_tick * 6.0f * 0.5f;
    CHECK(nearf(env.heroes[0].hp, 1000.0f + expect_heal, 0.05f),
          "Pudge R self-heal = 50% of channel raw damage");
    pd = md = pud = heal = 0.0f;
    d2_mod_tick_bank(&ext.mods[5], 2.75f, &pd, &md, &pud, &heal);
    CHECK(nearf(md, expect_tick * 6.0f, 0.05f), "Pudge R emits 6 ticks = 572.55 raw");
    CHECK(nearf(d2_hc_deal_hero_damage(&env, &ext, 0, 5, md, D2_DMG_MAGICAL, 0), 429.41f, 0.05f),
          "Pudge R total = 429.41 vs 25% MR");

    /* R Dismember vs BKB: debuff still stuns through debuff immunity */
    reset_state(&env, &ext);
    env.heroes[5].x = 150.0f;
    env.heroes[5].bkb_timer = 5.0f;
    ext.ability_lvl[0][3] = 3;
    ok = d2_hero_pudge_cast(&env, &ext, nullptr, 0, 3, 150.0f, 0.0f, 5);
    CHECK(ok == 1, "Pudge R cast on BKB target succeeds");
    dm = find_mod(&ext, 5, D2_MOD_PUDGE_DISMEMBER);
    CHECK(dm != nullptr, "Pudge R BKB-piercing debuff applied through BKB");
    if (dm) {
        float dealt = d2_hc_deal_hero_damage(&env, &ext, 0, 5, dm->dot_dmg,
                                             dm->dot_dmg_type, 1);
        CHECK(nearf(dealt, expect_tick * 0.75f, 0.02f),
              "Pudge R BKB-piercing tick = 71.57 vs 25% MR");
    }
}

int main() {
    test_lich();
    test_sniper();
    test_phantom_assassin();
    test_viper();
    test_pudge();
    std::printf("[test_wave1e_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
