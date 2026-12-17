#include "heroes/hero_tidehunter.cuh"
#include "heroes/hero_bounty_hunter.cuh"
#include "heroes/hero_sand_king.cuh"
#include "heroes/hero_bristleback.cuh"
#include "heroes/hero_techies.cuh"
#include <cstdio>
#include <cstring>
#include <cmath>

static int g_pass = 0, g_fail = 0;
#define CHECK(cond, msg) do { \
    if (cond) { ++g_pass; } \
    else { ++g_fail; std::fprintf(stderr, "FAIL [%s:%d]: %s\n", __FILE__, __LINE__, msg); } \
} while (0)

static void reset_all(D2EnvState *env, D2HeroExtState *ext) {
    std::memset(env, 0, sizeof(*env));
    std::memset(ext, 0, sizeof(*ext));
}

static void setup_caster(D2EnvState *env, int slot, int32_t hero_id,
                         float x, float y, float yaw) {
    D2Hero *h = &env->heroes[slot];
    h->alive = 1; h->team = 0; h->hero_id = hero_id;
    h->x = x; h->y = y; h->z = 0.0f; h->yaw = yaw;
    h->level = 30;
    h->max_hp = 2360.0f; h->hp = 2360.0f;
    h->max_mp = 1479.0f; h->mp = 1479.0f;
    h->move_speed = 270.0f;
    h->magic_resist = 0.25f;
    h->armor = 0.0f;
    h->base_dmg = 0.0f;
    h->gold = 0.0f;
}

static void setup_enemy(D2EnvState *env, int slot, float x, float y,
                        float max_hp) {
    D2Hero *h = &env->heroes[slot];
    h->alive = 1; h->team = 1;
    h->x = x; h->y = y; h->z = 0.0f;
    h->level = 1;
    h->max_hp = max_hp; h->hp = max_hp;
    h->move_speed = 270.0f;
    h->magic_resist = 0.25f;
    h->armor = 0.0f;
    h->base_dmg = 0.0f;
    h->gold = 0.0f;
}

static const D2Modifier *find_mod(const D2HeroExtState *ext, int slot, uint16_t mod_id) {
    const D2HeroModBank *bank = &ext->mods[slot];
    for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
        if (bank->mods[i].active && bank->mods[i].mod_id == mod_id) return &bank->mods[i];
    }
    return nullptr;
}

static const D2Thinker *find_thinker(const D2HeroExtState *ext, uint16_t effect_id) {
    for (int i = 0; i < D2_MAX_THINKERS; ++i) {
        if (ext->thinkers[i].active && ext->thinkers[i].effect_id == effect_id) {
            return &ext->thinkers[i];
        }
    }
    return nullptr;
}

int main() {
    D2EnvState env;
    D2HeroExtState ext;

    /* ============================ Tidehunter (29) ============================ */
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 29, 0.0f, 0.0f, 0.0f);
        setup_enemy(&env, 5, 500.0f, 0.0f, 5620.0f);
        env.heroes[5].move_speed = 270.0f;
        ext.ability_lvl[0][0] = 4;

        float hp0 = env.heroes[5].hp;
        int ok = d2_hero_tidehunter_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
        float dmg = hp0 - env.heroes[5].hp;
        D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
        std::printf("[tide] Q Gush rank4: dmg=%.2f armor=%.1f ms=%.1f\n",
                    dmg, agg.armor, 270.0f * (1.0f + agg.ms_pct));
        CHECK(ok == 1, "Tidehunter Gush cast succeeds");
        CHECK(std::fabs(dmg - 210.0f) < 1e-3f, "Gush rank4 deals 280*0.75=210 mag dmg (live)");
        CHECK(std::fabs(agg.armor - (-6.0f)) < 1e-3f, "Gush rank4 applies -6 armor (live)");
        CHECK(std::fabs(agg.ms_pct - (-0.40f)) < 1e-3f, "Gush rank4 applies -40% MS (live)");
        CHECK(std::fabs(270.0f * (1.0f + agg.ms_pct) - 162.0f) < 1e-3f,
              "Gush rank4 target MS 270 -> 162 (live)");
        CHECK(std::fabs(env.heroes[5].slow_timer - 4.0f) < 1e-3f,
              "Gush modifier duration 4s (live)");
    }
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 29, 0.0f, 0.0f, 0.0f);
        env.heroes[0].move_speed = 300.0f;
        ext.ability_lvl[0][1] = 4;

        D2Modifier deb{};
        deb.mod_id = 9999u;
        deb.caster_slot = 5;
        deb.flags = D2_MOD_FLAG_DEBUFF | D2_MOD_FLAG_DISPELLABLE;
        deb.duration = 2.0f;
        deb.state_mask = D2_STATE_STUNNED;
        d2_hc_apply_mod(&env, &ext, 0, &deb);
        CHECK(env.heroes[0].stun_timer > 1.9f, "Precondition: dispellable stun active");

        int ok = d2_hero_tidehunter_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
        D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
        std::printf("[tide] W Kraken Shell active: ms_pct=%.2f passive=%.2f active=%.2f thr=%.0f\n",
                    agg.ms_pct,
                    d2_hero_tidehunter_kraken_shell_passive(&env, &ext, 0),
                    d2_hero_tidehunter_kraken_shell_reduction(&env, &ext, 0),
                    d2_hero_tidehunter_kraken_shell_threshold(&env, &ext, 0));
        CHECK(ok == 1, "Kraken Shell active cast succeeds");
        CHECK(find_mod(&ext, 0, D2_MOD_TH_KRAKEN_ACTIVE) != nullptr,
              "Kraken Shell active modifier applied");
        CHECK(std::fabs(agg.ms_pct - (-0.40f)) < 1e-3f,
              "Kraken Shell active applies -40% self MS (live 300 -> 180)");
        CHECK(std::fabs(300.0f * (1.0f + agg.ms_pct) - 180.0f) < 1e-3f,
              "Kraken Shell active MS 300 -> 180 (live)");
        CHECK(std::fabs(d2_hero_tidehunter_kraken_shell_passive(&env, &ext, 0) - 0.75f) < 1e-3f,
              "Kraken Shell rank4 passive 75% reduction");
        CHECK(std::fabs(d2_hero_tidehunter_kraken_shell_reduction(&env, &ext, 0) - 1.50f) < 1e-3f,
              "Kraken Shell active 200% effectiveness = 150%");
        CHECK(std::fabs(d2_hero_tidehunter_kraken_shell_threshold(&env, &ext, 0) - 450.0f) < 1e-3f,
              "Kraken Shell rank4 cleanse threshold 450");
        CHECK((agg.state_mask & D2_STATE_STUNNED) == 0u, "Kraken Shell strong dispels stun");
        CHECK(env.heroes[0].stun_timer == 0.0f, "Kraken Shell clears stun_timer mirror");

        /* Remove active modifier and confirm passive-only reduction. */
        for (int i = 0; i < D2_MAX_MODS_PER_HERO; ++i) {
            if (ext.mods[0].mods[i].active &&
                ext.mods[0].mods[i].mod_id == D2_MOD_TH_KRAKEN_ACTIVE) {
                ext.mods[0].mods[i].active = 0;
            }
        }
        CHECK(std::fabs(d2_hero_tidehunter_kraken_shell_reduction(&env, &ext, 0) - 0.75f) < 1e-3f,
              "Kraken Shell passive-only reduction = 75%");
    }
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 29, 0.0f, 0.0f, 0.0f);
        env.heroes[0].base_dmg = 177.0f;
        setup_enemy(&env, 5, 200.0f, 0.0f, 5620.0f);
        setup_enemy(&env, 6, 500.0f, 0.0f, 5620.0f);
        ext.ability_lvl[0][2] = 4;

        float hp5 = env.heroes[5].hp;
        float hp6 = env.heroes[6].hp;
        int ok = d2_hero_tidehunter_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
        float dmg = hp5 - env.heroes[5].hp;
        D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
        std::printf("[tide] E Anchor Smash rank4: dmg=%.2f enemy_dmg_delta=%.1f\n",
                    dmg, agg.dmg);
        CHECK(ok == 1, "Anchor Smash cast succeeds");
        CHECK(std::fabs(dmg - 377.0f) < 1e-3f,
              "Anchor Smash rank4 deals 177+200=377 physical (live)");
        CHECK(env.heroes[6].hp == hp6, "Anchor Smash radius 375 excludes far enemy");
        CHECK(find_mod(&ext, 5, D2_MOD_TH_ANCHOR_SMASH) != nullptr,
              "Anchor Smash debuff applied");
        CHECK(std::fabs(find_mod(&ext, 5, D2_MOD_TH_ANCHOR_SMASH)->duration - 6.0f) < 1e-3f,
              "Anchor Smash debuff lasts 6s (live)");
        CHECK(std::fabs(agg.dmg - (-40.0f)) < 1e-3f,
              "Anchor Smash rank4 -40% enemy attack damage delta");
    }
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 29, 0.0f, 0.0f, 0.0f);
        setup_enemy(&env, 5, 200.0f, 0.0f, 5620.0f);
        setup_enemy(&env, 6, 1300.0f, 0.0f, 5620.0f);
        ext.ability_lvl[0][3] = 3;

        float hp5 = env.heroes[5].hp;
        float hp6 = env.heroes[6].hp;
        int ok = d2_hero_tidehunter_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
        float dmg = hp5 - env.heroes[5].hp;
        D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
        std::printf("[tide] R Ravage rank3: dmg=%.2f stun=%.2f\n",
                    dmg, env.heroes[5].stun_timer);
        CHECK(ok == 1, "Ravage cast succeeds");
        CHECK(std::fabs(dmg - 341.25f) < 1e-3f,
              "Ravage rank3 deals 455*0.75=341.25 mag dmg (live)");
        CHECK(env.heroes[6].hp == hp6, "Ravage 1250u radius excludes 1300u enemy");
        CHECK(std::fabs(env.heroes[5].stun_timer - 2.4f) < 1e-3f,
              "Ravage rank3 stun 2.4s (live)");
        CHECK((agg.state_mask & D2_STATE_STUNNED) != 0u,
              "Ravage applies STUNNED state");
    }

    /* ============================ Bounty Hunter (62) ============================ */
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 62, 0.0f, 0.0f, 0.0f);
        setup_enemy(&env, 5, 475.0f, 0.0f, 5620.0f);
        env.heroes[5].move_speed = 270.0f;
        ext.ability_lvl[0][0] = 4;

        float hp0 = env.heroes[5].hp;
        int ok = d2_hero_bounty_hunter_cast(&env, &ext, nullptr, 0, 0, 475.0f, 0.0f, 5);
        float dmg = hp0 - env.heroes[5].hp;
        D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
        std::printf("[bounty] Q Shuriken rank4: dmg=%.2f stun=%.2f slow=%.1f\n",
                    dmg, env.heroes[5].stun_timer, agg.ms_pct);
        CHECK(ok == 1, "Shuriken Toss cast succeeds");
        CHECK(std::fabs(dmg - 232.5f) < 1e-3f,
              "Shuriken rank4 deals 310*0.75=232.5 mag dmg (live)");
        CHECK(std::fabs(env.heroes[5].stun_timer - 0.35f) < 1e-3f,
              "Shuriken mini-stun 0.35s");
        CHECK(std::fabs(agg.ms_pct - (-1.0f)) < 1e-3f,
              "Shuriken applies 100% slow for 0.35s (live)");
        CHECK((agg.state_mask & D2_STATE_STUNNED) != 0u,
              "Shuriken applies STUNNED state");
    }
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 62, 0.0f, 0.0f, 0.0f);
        env.heroes[0].base_dmg = 147.0f;
        setup_enemy(&env, 5, 150.0f, 0.0f, 5620.0f);
        env.heroes[5].gold = 1000.0f;
        ext.ability_lvl[0][1] = 4;

        float hp0 = env.heroes[5].hp;
        int ok = d2_hero_bounty_hunter_cast(&env, &ext, nullptr, 0, 1, 150.0f, 0.0f, 5);
        float dmg = hp0 - env.heroes[5].hp;
        D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
        std::printf("[bounty] W Jinada rank4: dmg=%.2f self_dmg=%.1f steal=%.0f\n",
                    dmg, agg.dmg, env.heroes[0].gold);
        CHECK(ok == 1, "Jinada cast succeeds");
        CHECK(std::fabs(dmg - 322.0f) < 1e-3f,
              "Jinada rank4 physical attack 147+175=322");
        CHECK(std::fabs(env.heroes[0].gold - 36.0f) < 1e-3f,
              "Jinada rank4 steals 36 gold");
        CHECK(std::fabs(env.heroes[5].gold - 964.0f) < 1e-3f,
              "Jinada deducts 36 gold from target");
        CHECK(std::fabs(agg.dmg - 175.0f) < 1e-3f,
              "Jinada self buff +175 bonus damage (live 147 -> 322)");
    }
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 62, 0.0f, 0.0f, 0.0f);
        env.heroes[0].move_speed = 325.0f;
        ext.ability_lvl[0][2] = 4;

        int ok = d2_hero_bounty_hunter_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1);
        D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
        const D2Modifier *m = find_mod(&ext, 0, D2_MOD_BH_WIND_WALK);
        float ms = 325.0f * (1.0f + agg.ms_pct);
        std::printf("[bounty] E Shadow Walk rank4: ms=%.1f invis=%d dur=%.0f\n",
                    ms, (agg.state_mask & D2_STATE_INVIS) ? 1 : 0,
                    m ? m->duration : 0.0f);
        CHECK(ok == 1, "Shadow Walk cast succeeds");
        CHECK(std::fabs(agg.ms_pct - 0.18f) < 1e-3f,
              "Shadow Walk rank4 +18% MS (live 325 -> 383.5)");
        CHECK(std::fabs(ms - 383.5f) < 1e-3f, "Shadow Walk MS 325 -> 383.5 (live)");
        CHECK((agg.state_mask & D2_STATE_INVIS) != 0u, "Shadow Walk grants INVIS state");
        CHECK(m != nullptr && std::fabs(m->duration - 35.0f) < 1e-3f,
              "Shadow Walk rank4 duration 35s (live)");
    }
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 62, 0.0f, 0.0f, 0.0f);
        setup_enemy(&env, 5, 500.0f, 0.0f, 5620.0f);
        ext.ability_lvl[0][3] = 3;

        int ok = d2_hero_bounty_hunter_cast(&env, &ext, nullptr, 0, 3, 500.0f, 0.0f, 5);
        const D2Modifier *m = find_mod(&ext, 5, D2_MOD_BH_TRACK);
        float amp = d2_hero_bounty_hunter_track_amp(&ext, 5);
        std::printf("[bounty] R Track rank3: dur=%.0f amp=%.2f\n",
                    m ? m->duration : 0.0f, amp);
        CHECK(ok == 1, "Track cast succeeds");
        CHECK(m != nullptr && std::fabs(m->duration - 25.0f) < 1e-3f,
              "Track duration 25s (live)");
        CHECK(m != nullptr && (m->flags & D2_MOD_FLAG_DEBUFF) != 0,
              "Track applies debuff modifier");
        CHECK(std::fabs(amp - 0.14f) < 1e-3f, "Track rank3 damage amp 14% (live)");
        CHECK(env.heroes[5].hp == 5620.0f, "Track deals no direct damage");
    }

    /* ============================ Sand King (16) ============================ */
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 16, 0.0f, 0.0f, 0.0f);
        setup_enemy(&env, 5, 500.0f, 0.0f, 5620.0f);
        setup_enemy(&env, 6, 250.0f, 0.0f, 5620.0f);
        setup_enemy(&env, 7, 500.0f, 400.0f, 5620.0f);
        ext.ability_lvl[0][0] = 4;

        float hp5 = env.heroes[5].hp;
        float hp6 = env.heroes[6].hp;
        float hp7 = env.heroes[7].hp;
        int ok = d2_hero_sand_king_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
        float dmg5 = hp5 - env.heroes[5].hp;
        float dmg6 = hp6 - env.heroes[6].hp;
        D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
        std::printf("[sandking] Q Burrowstrike rank4: x=%.1f dmg=%.2f mid=%.2f stun=%.2f\n",
                    env.heroes[0].x, dmg5, dmg6, env.heroes[5].stun_timer);
        CHECK(ok == 1, "Burrowstrike cast succeeds");
        CHECK(std::fabs(env.heroes[0].x - 500.0f) < 1e-3f, "Burrowstrike blinks to target x=500");
        CHECK(std::fabs(dmg5 - 217.5f) < 1e-3f,
              "Burrowstrike rank4 deals 290*0.75=217.5 mag dmg (live)");
        CHECK(std::fabs(dmg6 - 217.5f) < 1e-3f, "Burrowstrike hits enemy along 150u line");
        CHECK(env.heroes[7].hp == hp7, "Burrowstrike misses enemy outside 150u width");
        CHECK(std::fabs(env.heroes[5].stun_timer - 1.8f) < 1e-3f,
              "Burrowstrike rank4 stun 1.8s (live)");
        CHECK((agg.state_mask & D2_STATE_STUNNED) != 0u,
              "Burrowstrike applies STUNNED state");
    }
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 16, 0.0f, 0.0f, 0.0f);
        setup_enemy(&env, 5, 200.0f, 0.0f, 5620.0f);
        ext.ability_lvl[0][1] = 4;

        int ok = d2_hero_sand_king_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
        const D2Thinker *th = find_thinker(&ext, 1602u);
        D2ModAggStats agg = d2_mod_aggregate(&ext.mods[0]);
        float tick_mit = d2_hc_mitigate_damage(th ? th->dmg : 0.0f, D2_DMG_MAGICAL,
                                               0.0f, 0.25f, 0, 0);
        std::printf("[sandking] W Sand Storm rank4: radius=%.0f dur=%.0f interval=%.2f tick_dmg=%.2f tick_live=%.2f invis=%d\n",
                    th ? th->radius : 0.0f, th ? th->duration : 0.0f,
                    th ? th->interval : 0.0f, th ? th->dmg : 0.0f,
                    tick_mit, (agg.state_mask & D2_STATE_INVIS) ? 1 : 0);
        CHECK(ok == 1, "Sand Storm cast succeeds");
        CHECK(th != nullptr, "Sand Storm spawns periodic D2Thinker");
        CHECK(th && std::fabs(th->radius - 700.0f) < 1e-3f, "Sand Storm rank4 radius 700");
        CHECK(th && std::fabs(th->duration - 28.0f) < 1e-3f, "Sand Storm rank4 duration 28s");
        CHECK(th && std::fabs(th->interval - 0.2f) < 1e-3f, "Sand Storm tick interval 0.2s");
        CHECK(th && std::fabs(th->dmg - 18.0f) < 1e-3f,
              "Sand Storm rank4 tick raw dmg 90*0.2=18");
        CHECK(std::fabs(tick_mit - 13.5f) < 1e-3f,
              "Sand Storm rank4 live mitigated tick 13.5");
        CHECK((agg.state_mask & D2_STATE_INVIS) != 0u, "Sand Storm grants self INVIS");
        CHECK(find_mod(&ext, 0, D2_MOD_SK_SAND_STORM) != nullptr,
              "Sand Storm invis modifier applied");
    }
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 16, 0.0f, 0.0f, 0.0f);
        env.heroes[0].base_dmg = 154.0f;
        setup_enemy(&env, 5, 150.0f, 0.0f, 5620.0f);
        setup_enemy(&env, 6, 420.0f, 0.0f, 5620.0f);
        env.heroes[5].move_speed = 270.0f;
        ext.ability_lvl[0][2] = 4;

        float hp5 = env.heroes[5].hp;
        float hp6 = env.heroes[6].hp;
        int ok = d2_hero_sand_king_cast(&env, &ext, nullptr, 0, 2, 150.0f, 0.0f, 5);
        float dmg5 = hp5 - env.heroes[5].hp;
        float dmg6 = hp6 - env.heroes[6].hp;
        D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
        float ms = 270.0f * (1.0f + agg.ms_pct);
        std::printf("[sandking] E Stinger rank4: inner=%.2f outer=%.2f slow=%.2f ms=%.1f\n",
                    dmg5, dmg6, agg.ms_pct, ms);
        CHECK(ok == 1, "Stinger cast succeeds");
        CHECK(std::fabs(dmg5 - 355.6f) < 1e-2f,
              "Stinger rank4 inner dmg 154*1.4+140=355.6 (live)");
        CHECK(std::fabs(dmg6 - 294.0f) < 1e-3f,
              "Stinger rank4 outer dmg 154+140=294");
        CHECK(std::fabs(agg.ms_pct - (-0.16f)) < 1e-3f,
              "Stinger rank4 16% slow (live)");
        CHECK(std::fabs(ms - 226.8f) < 1e-3f, "Stinger slow 270 -> 226.8 (live)");
        CHECK(std::fabs(env.heroes[5].slow_timer - 5.0f) < 1e-3f,
              "Stinger slow lasts 5s (live)");
    }
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 16, 0.0f, 0.0f, 0.0f);
        setup_enemy(&env, 5, 200.0f, 0.0f, 5620.0f);
        ext.ability_lvl[0][3] = 3;

        int ok = d2_hero_sand_king_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
        const D2Thinker *th = find_thinker(&ext, 1604u);
        D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
        float hp0 = env.heroes[5].hp;
        d2_hc_deal_hero_damage(&env, &ext, 0, 5, th ? th->dmg : 0.0f,
                               D2_DMG_MAGICAL, 0);
        float pulse_dmg = hp0 - env.heroes[5].hp;
        std::printf("[sandking] R Epicenter rank3: pulses=%.0f interval=%.3f dmg=%.2f pulse_live=%.2f slow=%.2f as=%.1f\n",
                    th ? th->duration / th->interval : 0.0f,
                    th ? th->interval : 0.0f, th ? th->dmg : 0.0f,
                    pulse_dmg, agg.ms_pct, agg.as);
        CHECK(ok == 1, "Epicenter cast succeeds");
        CHECK(th != nullptr, "Epicenter spawns periodic D2Thinker");
        CHECK(th && std::fabs(th->duration - 6.0f) < 1e-3f, "Epicenter duration 6s");
        CHECK(th && std::fabs(th->interval - 0.3f) < 1e-3f,
              "Epicenter rank3 20 pulses -> 0.3s interval");
        CHECK(th && std::fabs(th->duration / th->interval - 20.0f) < 1e-3f,
              "Epicenter rank3 has 20 pulses");
        CHECK(th && std::fabs(th->dmg - 80.0f) < 1e-3f, "Epicenter rank3 raw dmg 80");
        CHECK(std::fabs(pulse_dmg - 60.0f) < 1e-3f,
              "Epicenter rank3 pulse 80*0.75=60 (live)");
        CHECK(std::fabs(agg.ms_pct - (-0.50f)) < 1e-3f,
              "Epicenter rank3 -50% MS slow (live 270 -> 135)");
        CHECK(std::fabs(270.0f * (1.0f + agg.ms_pct) - 135.0f) < 1e-3f,
              "Epicenter rank3 target MS 270 -> 135 (live)");
        CHECK(std::fabs(agg.as - (-50.0f)) < 1e-3f,
              "Epicenter rank3 -50 attack speed (live 100 -> 50)");
        CHECK(std::fabs(d2_hero_sand_king_epicenter_radius(3, 0) - 450.0f) < 1e-3f,
              "Epicenter base radius 450");
        CHECK(std::fabs(d2_hero_sand_king_epicenter_radius(3, 19) - 697.0f) < 1e-3f,
              "Epicenter radius grows +13/pulse to 697");
    }

    /* ============================ Bristleback (99) ============================ */
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 99, 0.0f, 0.0f, 0.0f);
        setup_enemy(&env, 5, 500.0f, 0.0f, 5620.0f);
        env.heroes[5].move_speed = 270.0f;
        ext.ability_lvl[0][0] = 4;

        float hp0 = env.heroes[5].hp;
        int ok = d2_hero_bristleback_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
        D2ModAggStats agg1 = d2_mod_aggregate(&ext.mods[5]);
        float ms1 = 270.0f * (1.0f + agg1.ms_pct);
        std::printf("[bristle] Q Goo stack1 rank4: armor=%.1f ms=%.1f slow_pct=%.2f\n",
                    agg1.armor, ms1, env.heroes[5].slow_pct);
        CHECK(ok == 1, "Viscous Nasal Goo cast succeeds");
        CHECK(env.heroes[5].hp == hp0, "Goo deals no damage");
        CHECK(std::fabs(agg1.armor - (-8.0f)) < 1e-3f,
              "Goo rank4 stack1 -8 armor (live base4+per4)");
        CHECK(std::fabs(agg1.ms_pct - (-0.24f)) < 1e-3f,
              "Goo rank4 stack1 -24% MS (live base12+per12)");
        CHECK(std::fabs(ms1 - 205.2f) < 1e-3f, "Goo rank4 stack1 MS 270 -> 205.2 (live)");
        CHECK(std::fabs(env.heroes[5].slow_timer - 5.0f) < 1e-3f,
              "Goo modifier lasts 5s (live)");

        d2_hero_bristleback_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
        D2ModAggStats agg2 = d2_mod_aggregate(&ext.mods[5]);
        const D2Modifier *st = find_mod(&ext, 5, D2_MOD_BB_GOO_STACK);
        std::printf("[bristle] Q Goo stack2: stacks=%u armor=%.1f ms_pct=%.2f slow_pct=%.2f\n",
                    st ? (unsigned)st->stacks : 0u, agg2.armor, agg2.ms_pct,
                    env.heroes[5].slow_pct);
        CHECK(st && st->stacks == 2u, "Goo stack count increments to 2");
        CHECK(std::fabs(agg2.armor - (-12.0f)) < 1e-3f, "Goo stack2 -12 armor");
        CHECK(std::fabs(agg2.ms_pct - (-0.36f)) < 1e-3f, "Goo stack2 -36% MS");
        CHECK(std::fabs(env.heroes[5].slow_pct - 0.36f) < 1e-3f,
              "Goo stack2 slow_pct mirror 0.36");

        for (int k = 0; k < 6; ++k) {
            d2_hero_bristleback_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
        }
        st = find_mod(&ext, 5, D2_MOD_BB_GOO_STACK);
        D2ModAggStats agg8 = d2_mod_aggregate(&ext.mods[5]);
        CHECK(st && st->stacks == 6u, "Goo caps at stack_limit 6");
        CHECK(std::fabs(agg8.armor - (-28.0f)) < 1e-3f,
              "Goo at 6 stacks total armor = -(4 + 4*6) = -28");
        CHECK(std::fabs(agg8.ms_pct - (-0.84f)) < 1e-3f,
              "Goo at 6 stacks total slow = 12 + 12*6 = 84%");
    }
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 99, 0.0f, 0.0f, 0.0f);
        setup_enemy(&env, 5, 200.0f, 0.0f, 5620.0f);
        setup_enemy(&env, 6, 800.0f, 0.0f, 5620.0f);
        ext.ability_lvl[0][1] = 4;

        float hp5 = env.heroes[5].hp;
        float hp6 = env.heroes[6].hp;
        d2_hero_bristleback_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
        float d1 = hp5 - env.heroes[5].hp;
        const D2Modifier *q1 = find_mod(&ext, 5, D2_MOD_BB_QUILL_STACK);
        CHECK(std::fabs(d1 - 85.0f) < 1e-3f, "Quill Spray rank4 base dmg 85 (live)");
        CHECK(env.heroes[6].hp == hp6, "Quill Spray 700u radius excludes 800u enemy");
        CHECK(q1 && q1->stacks == 1u, "Quill Spray applies 1 stack");
        CHECK(q1 && std::fabs(q1->duration - 14.0f) < 1e-3f,
              "Quill Spray stack duration 14s (live)");

        hp5 = env.heroes[5].hp;
        d2_hero_bristleback_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
        float d2 = hp5 - env.heroes[5].hp;
        const D2Modifier *q2 = find_mod(&ext, 5, D2_MOD_BB_QUILL_STACK);
        std::printf("[bristle] W Quill Spray: cast1=85 cast2=%.2f cast3=", d2);
        CHECK(std::fabs(d2 - 115.0f) < 1e-3f,
              "Quill Spray 2nd cast = 85 + 30*1 = 115");
        CHECK(q2 && q2->stacks == 2u, "Quill Spray stack count 2");

        hp5 = env.heroes[5].hp;
        d2_hero_bristleback_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
        float d3 = hp5 - env.heroes[5].hp;
        const D2Modifier *q3 = find_mod(&ext, 5, D2_MOD_BB_QUILL_STACK);
        std::printf("%.2f total=%.2f\n", d3, 85.0f + d2 + d3);
        CHECK(std::fabs(d3 - 145.0f) < 1e-3f,
              "Quill Spray 3rd cast = 85 + 30*2 = 145");
        CHECK(q3 && q3->stacks == 3u, "Quill Spray stack count 3");
    }
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 99, 0.0f, 0.0f, 0.0f);
        ext.ability_lvl[0][2] = 4;
        float back = d2_hero_bristleback_damage_reduction(&env, &ext, 0, -100.0f, 0.0f);
        float side = d2_hero_bristleback_damage_reduction(&env, &ext, 0, 0.0f, 100.0f);
        float front = d2_hero_bristleback_damage_reduction(&env, &ext, 0, 100.0f, 0.0f);
        float mit = d2_hero_bristleback_mitigate(&env, &ext, 0, -100.0f, 0.0f, 100.0f);
        std::printf("[bristle] E Bristleback rank4: back=%.2f side=%.2f front=%.2f mit=%.1f\n",
                    back, side, front, mit);
        CHECK(std::fabs(back - 0.40f) < 1e-3f, "Bristleback rear reduction 40% rank4");
        CHECK(std::fabs(side - 0.20f) < 1e-3f, "Bristleback side reduction 20% rank4");
        CHECK(std::fabs(front - 0.0f) < 1e-3f, "Bristleback front has no reduction");
        CHECK(std::fabs(mit - 60.0f) < 1e-3f, "Bristleback mitigates rear 100 -> 60");
        CHECK(d2_hero_bristleback_cast(&env, &ext, nullptr, 0, 2, 0.0f, 0.0f, -1) == 1,
              "Bristleback passive E cast hook succeeds");
    }
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 99, 0.0f, 0.0f, 0.0f);
        env.heroes[0].move_speed = 295.0f;
        ext.ability_lvl[0][3] = 3;

        int ok = d2_hero_bristleback_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
        const D2Modifier *w1 = find_mod(&ext, 0, D2_MOD_BB_WARPATH);
        D2ModAggStats agg1 = d2_mod_aggregate(&ext.mods[0]);
        std::printf("[bristle] R Warpath rank3 stack1: stacks=%u dmg=%.1f ms_pct=%.3f dur=%.0f\n",
                    w1 ? (unsigned)w1->stacks : 0u, agg1.dmg, agg1.ms_pct,
                    w1 ? w1->duration : 0.0f);
        CHECK(ok == 1, "Warpath cast hook succeeds");
        CHECK(w1 && w1->stacks == 1u, "Warpath gains stack 1 on cast");
        CHECK(w1 && w1->max_stacks == 12u, "Warpath rank3 max stacks 12");
        CHECK(w1 && std::fabs(w1->duration - 20.0f) < 1e-3f,
              "Warpath rank3 stack duration 20s");
        CHECK(std::fabs(agg1.dmg - 20.0f) < 1e-3f,
              "Warpath rank3 +20 dmg at 1 stack");
        CHECK(std::fabs(agg1.ms_pct - 0.03f) < 1e-3f,
              "Warpath rank3 +3% MS at 1 stack");

        d2_hero_bristleback_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
        const D2Modifier *w2 = find_mod(&ext, 0, D2_MOD_BB_WARPATH);
        D2ModAggStats agg2 = d2_mod_aggregate(&ext.mods[0]);
        std::printf("[bristle] R Warpath rank3 stack2: stacks=%u dmg=%.1f ms_pct=%.3f\n",
                    w2 ? (unsigned)w2->stacks : 0u, agg2.dmg, agg2.ms_pct);
        CHECK(w2 && w2->stacks == 2u, "Warpath stacks to 2");
        CHECK(std::fabs(agg2.dmg - 40.0f) < 1e-3f, "Warpath 2 stacks = +40 dmg");
        CHECK(std::fabs(agg2.ms_pct - 0.06f) < 1e-3f, "Warpath 2 stacks = +6% MS");

        for (int k = 0; k < 14; ++k) {
            d2_hero_bristleback_cast(&env, &ext, nullptr, 0, 3, 0.0f, 0.0f, -1);
        }
        const D2Modifier *wm = find_mod(&ext, 0, D2_MOD_BB_WARPATH);
        D2ModAggStats aggm = d2_mod_aggregate(&ext.mods[0]);
        CHECK(wm && wm->stacks == 12u, "Warpath caps at 12 stacks rank3");
        CHECK(std::fabs(aggm.dmg - 240.0f) < 1e-3f,
              "Warpath 12 stacks = +240 dmg");
        CHECK(std::fabs(aggm.ms_pct - 0.36f) < 1e-3f,
              "Warpath 12 stacks = +36% MS");
    }

    /* ============================ Techies (105) ============================ */
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 105, 0.0f, 0.0f, 0.0f);
        setup_enemy(&env, 5, 500.0f, 0.0f, 5620.0f);
        env.heroes[5].move_speed = 270.0f;
        ext.ability_lvl[0][0] = 4;

        float hp0 = env.heroes[5].hp;
        int ok = d2_hero_techies_cast(&env, &ext, nullptr, 0, 0, 500.0f, 0.0f, 5);
        const D2Thinker *th = find_thinker(&ext, 1051u);
        const D2Modifier *slow = find_mod(&ext, 5, D2_MOD_TECH_STICKY_SLOW);
        D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
        float ms = 270.0f * (1.0f + agg.ms_pct);
        float dmg_live = d2_hc_mitigate_damage(th ? th->dmg : 0.0f, D2_DMG_MAGICAL,
                                               0.0f, 0.25f, 0, 0);
        std::printf("[techies] Q Sticky Bomb rank4: delay=%.1f radius=%.0f raw=%.0f live_dmg=%.1f slow=%.1f ms=%.1f\n",
                    th ? th->delay : 0.0f, th ? th->radius : 0.0f,
                    th ? th->dmg : 0.0f, dmg_live,
                    slow ? -slow->delta_ms_pct : 0.0f, ms);
        CHECK(ok == 1, "Sticky Bomb cast succeeds");
        CHECK(env.heroes[5].hp == hp0, "Sticky Bomb damage is delayed in D2Thinker");
        CHECK(th != nullptr, "Sticky Bomb spawns D2Thinker");
        CHECK(th && std::fabs(th->delay - 2.7f) < 1e-3f,
              "Sticky Bomb delay = duration 1.2 + countdown 1.5 = 2.7s");
        CHECK(th && std::fabs(th->radius - 350.0f) < 1e-3f,
              "Sticky Bomb explosion radius 350");
        CHECK(th && std::fabs(th->dmg - 320.0f) < 1e-3f,
              "Sticky Bomb rank4 raw damage 320");
        CHECK(std::fabs(dmg_live - 240.0f) < 1e-3f,
              "Sticky Bomb rank4 live dmg 320*0.75=240");
        CHECK(slow && std::fabs(slow->duration - 1.5f) < 1e-3f,
              "Sticky Bomb main slow duration 1.5s");
        CHECK(slow && std::fabs(slow->delta_ms_pct - (-0.55f)) < 1e-3f,
              "Sticky Bomb rank4 -55% slow (live 270 -> 121.5)");
        CHECK(std::fabs(ms - 121.5f) < 1e-3f, "Sticky Bomb slow MS 270 -> 121.5 (live)");
        CHECK(th && std::fabs(th->apply_ms_pct - (-0.45f)) < 1e-3f,
              "Sticky Bomb secondary slow 45%");
        CHECK(th && std::fabs(th->apply_mod_dur - 3.0f) < 1e-3f,
              "Sticky Bomb secondary slow duration 3s");
        CHECK(std::fabs(270.0f * (1.0f - 0.45f) - 148.5f) < 1e-3f,
              "Sticky Bomb secondary slow MS 270 -> 148.5 (live)");
    }
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 105, 0.0f, 0.0f, 0.0f);
        /* Ally slot1 at (300,200), enemy slot5 at (500,0) as in live Tazer scene. */
        D2Hero *ally = &env.heroes[1];
        ally->alive = 1; ally->team = 0; ally->x = 300.0f; ally->y = 200.0f;
        ally->level = 1; ally->max_hp = 5620.0f; ally->hp = 5620.0f;
        ally->move_speed = 270.0f; ally->magic_resist = 0.25f;
        setup_enemy(&env, 5, 500.0f, 0.0f, 5620.0f);
        ext.ability_lvl[0][1] = 4;

        float hp0 = env.heroes[5].hp;
        int ok = d2_hero_techies_cast(&env, &ext, nullptr, 0, 1, 300.0f, 200.0f, 1);
        D2ModAggStats ally_agg = d2_mod_aggregate(&ext.mods[1]);
        D2ModAggStats enemy_agg = d2_mod_aggregate(&ext.mods[5]);
        const D2Modifier *buff = find_mod(&ext, 1, D2_MOD_TECH_TAZER);
        const D2Modifier *dis = find_mod(&ext, 5, D2_MOD_TECH_TAZER_DISARM);
        float dmg = hp0 - env.heroes[5].hp;
        std::printf("[techies] W Reactive Tazer rank4: ally_ms_pct=%.2f ally_ms=%.1f dmg=%.2f disarmed=%d dis=%.2fs\n",
                    ally_agg.ms_pct, 270.0f * (1.0f + ally_agg.ms_pct), dmg,
                    (enemy_agg.state_mask & D2_STATE_DISARMED) ? 1 : 0,
                    dis ? dis->duration : 0.0f);
        CHECK(ok == 1, "Reactive Tazer cast succeeds");
        CHECK(buff && std::fabs(buff->duration - 6.0f) < 1e-3f,
              "Reactive Tazer buff lasts 6s (live)");
        CHECK(std::fabs(ally_agg.ms_pct - 0.30f) < 1e-3f,
              "Reactive Tazer rank4 +30% MS (live 270 -> 351)");
        CHECK(std::fabs(270.0f * (1.0f + ally_agg.ms_pct) - 351.0f) < 1e-3f,
              "Reactive Tazer ally MS 270 -> 351 (live)");
        CHECK(std::fabs(dmg - 157.5f) < 1e-3f,
              "Reactive Tazer rank4 live dmg 210*0.75=157.5");
        CHECK((enemy_agg.state_mask & D2_STATE_DISARMED) != 0u,
              "Reactive Tazer applies DISARMED state");
        CHECK(dis && std::fabs(dis->duration - 3.0f) < 1e-3f,
              "Reactive Tazer rank4 disarm 3s (live)");

        /* Self-cast variant grants the caster the MS buff too. */
        reset_all(&env, &ext);
        setup_caster(&env, 0, 105, 0.0f, 0.0f, 0.0f);
        setup_enemy(&env, 5, 300.0f, 0.0f, 5620.0f);
        ext.ability_lvl[0][1] = 4;
        ok = d2_hero_techies_cast(&env, &ext, nullptr, 0, 1, 0.0f, 0.0f, -1);
        D2ModAggStats self_agg = d2_mod_aggregate(&ext.mods[0]);
        D2ModAggStats e2 = d2_mod_aggregate(&ext.mods[5]);
        CHECK(ok == 1, "Reactive Tazer self cast succeeds");
        CHECK(std::fabs(self_agg.ms_pct - 0.30f) < 1e-3f,
              "Reactive Tazer self +30% MS");
        CHECK((e2.state_mask & D2_STATE_DISARMED) != 0u,
              "Reactive Tazer self-cast disarms enemy within 400u");
    }
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 105, 0.0f, 0.0f, 0.0f);
        env.heroes[0].max_hp = 2360.0f;
        env.heroes[0].hp = 2360.0f;
        setup_enemy(&env, 5, 500.0f, 0.0f, 5620.0f);
        ext.ability_lvl[0][2] = 4;

        float hp0 = env.heroes[5].hp;
        int ok = d2_hero_techies_cast(&env, &ext, nullptr, 0, 2, 500.0f, 0.0f, 5);
        float dmg = hp0 - env.heroes[5].hp;
        D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
        std::printf("[techies] E Blast Off rank4: x=%.1f dmg=%.2f self_hp=%.1f stun=%.2f sil=%.2f\n",
                    env.heroes[0].x, dmg, env.heroes[0].hp,
                    env.heroes[5].stun_timer, env.heroes[5].silence_timer);
        CHECK(ok == 1, "Blast Off cast succeeds");
        CHECK(std::fabs(env.heroes[0].x - 500.0f) < 1e-3f,
              "Blast Off leaps/blinks to target point x=500");
        CHECK(std::fabs(dmg - 375.0f) < 1e-3f,
              "Blast Off rank4 live dmg 500*0.75=375");
        CHECK(std::fabs(env.heroes[5].stun_timer - 1.4f) < 1e-3f,
              "Blast Off rank4 stun 1.4s (live)");
        CHECK(std::fabs(env.heroes[5].silence_timer - 1.4f) < 1e-3f,
              "Blast Off rank4 silence 1.4s");
        CHECK((agg.state_mask & (D2_STATE_STUNNED | D2_STATE_SILENCED)) ==
              (D2_STATE_STUNNED | D2_STATE_SILENCED),
              "Blast Off applies STUNNED + SILENCED states");
        CHECK(std::fabs(env.heroes[0].hp - 1888.0f) < 1e-3f,
              "Blast Off self HP cost 20% of 2360 = 472 (live)");
        CHECK(env.heroes[0].alive == 1, "Blast Off caster survives full-HP cost");
    }
    {
        reset_all(&env, &ext);
        setup_caster(&env, 0, 105, 0.0f, 0.0f, 0.0f);
        setup_enemy(&env, 5, 400.0f, 0.0f, 5620.0f);
        ext.ability_lvl[0][3] = 3;

        float hp0 = env.heroes[5].hp;
        int ok = d2_hero_techies_cast(&env, &ext, nullptr, 0, 3, 400.0f, 0.0f, 5);
        const D2Thinker *th = find_thinker(&ext, 1054u);
        const D2Modifier *mr = find_mod(&ext, 5, D2_MOD_TECH_MINES_MR);
        D2ModAggStats agg = d2_mod_aggregate(&ext.mods[5]);
        float hp_after_cast = env.heroes[5].hp;
        /* Simulate the delayed mine detonation against the MR-shrunk target. */
        d2_hc_deal_hero_damage(&env, &ext, 0, 5, th ? th->dmg : 0.0f,
                               D2_DMG_MAGICAL, 0);
        float dmg = hp_after_cast - env.heroes[5].hp;
        std::printf("[techies] R Proximity Mines rank3: delay=%.1f radius=%.0f raw=%.0f mres=%.2f live_dmg=%.1f\n",
                    th ? th->delay : 0.0f, th ? th->radius : 0.0f,
                    th ? th->dmg : 0.0f, agg.mr, dmg);
        CHECK(ok == 1, "Proximity Mines cast succeeds");
        CHECK(hp_after_cast == hp0, "Proximity Mines damage is delayed in D2Thinker");
        CHECK(th != nullptr, "Proximity Mines spawns D2Thinker");
        CHECK(th && std::fabs(th->delay - 1.0f) < 1e-3f,
              "Proximity Mines activation delay 1s");
        CHECK(th && std::fabs(th->radius - 500.0f) < 1e-3f,
              "Proximity Mines radius 500");
        CHECK(th && std::fabs(th->dmg - 700.0f) < 1e-3f,
              "Proximity Mines rank3 raw damage 700");
        CHECK(mr && std::fabs(mr->duration - 4.0f) < 1e-3f,
              "Proximity Mines MR reduction lasts 4s");
        CHECK(mr && std::fabs(mr->delta_mr - (-0.20f)) < 1e-3f,
              "Proximity Mines rank3 -20% MR");
        CHECK(std::fabs(agg.mr - (-0.20f)) < 1e-3f,
              "Proximity Mines aggregate MR delta -0.20");
        CHECK(std::fabs(dmg - 630.0f) < 1e-3f,
              "Proximity Mines rank3 live dmg 700 * (1 - 0.10 MR) = 630");
        CHECK(std::fabs(env.heroes[5].hp - 4990.0f) < 1e-3f,
              "Proximity Mines HP 5620 -> 4990 (live)");
    }

    std::printf("[test_wave1b_heroes] %d passed, %d failed\n", g_pass, g_fail);
    return g_fail ? 1 : 0;
}
