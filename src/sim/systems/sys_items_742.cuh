#ifndef DOTA2_SYS_ITEMS_742_CUH
#define DOTA2_SYS_ITEMS_742_CUH

#include "dota2_items_742.h"
#ifndef DOTA_HD_NOINLINE
#ifdef __CUDACC__
#define DOTA_HD_NOINLINE __host__ __device__ __noinline__ static
#else
#define DOTA_HD_NOINLINE static inline
#endif
#endif

/* Slots 0..5, 6..8, 9..14 are main, backpack and stash respectively.
 * Item cooldown travels with the item. Unlock time is independent of it.
 * Percentages use gamedata units (15 means 15 percent). */
#ifndef D2_REAL_STATE_TYPES_DEFINED
typedef struct {
    int32_t main_slots[6];
    float main_cd[6];
    int32_t main_charges[6];
    float main_buy_time[6], main_unlock_cd[6];
    int32_t backpack[3];
    float backpack_cd[3];
    int32_t backpack_charges[3];
    float backpack_buy_time[3];
    int32_t stash[6], stash_charges[6];
    float stash_cd[6], stash_buy_time[6], stash_unlock_cd[6];
    int32_t neutral_artifact, neutral_enchant;
    float neutral_cd;
    int32_t madstones;
    uint8_t pt_attr, armlet_on, smoke_active;
    float smoke_timer, tango_timer;
    uint8_t tango_iron_branch;
    float clarity_timer, salve_timer, bottle_timer, dust_reveal_timer;
    float pending_hp, dust_cd, grenade_cd, lotus_cd, smoke_cd;
    int32_t arcane_recipes, lance_recipes;
} D2Inventory742;
#endif

typedef struct {
    int32_t id, charges;
    float cd, bought, unlock;
} D2Slot742;

DOTA_HD D2Slot742 d2_inv742_read(const D2Inventory742 *v, int i) {
    if (i < 6) {
        D2Slot742 x = {v->main_slots[i], v->main_charges[i], v->main_cd[i],
                       v->main_buy_time[i], v->main_unlock_cd[i]};
        return x;
    }
    if (i < 9) {
        i -= 6;
        D2Slot742 x = {v->backpack[i], v->backpack_charges[i], v->backpack_cd[i],
                       v->backpack_buy_time[i], 0};
        return x;
    }
    i -= 9;
    D2Slot742 x = {v->stash[i], v->stash_charges[i], v->stash_cd[i],
                   v->stash_buy_time[i], v->stash_unlock_cd[i]};
    return x;
}

DOTA_HD void d2_inv742_write(D2Inventory742 *v, int i, D2Slot742 x) {
    if (i < 6) {
        v->main_slots[i] = x.id;
        v->main_charges[i] = x.charges;
        v->main_cd[i] = x.cd;
        v->main_buy_time[i] = x.bought;
        v->main_unlock_cd[i] = x.unlock;
    } else if (i < 9) {
        i -= 6;
        v->backpack[i] = x.id;
        v->backpack_charges[i] = x.charges;
        v->backpack_cd[i] = x.cd;
        v->backpack_buy_time[i] = x.bought;
    } else {
        i -= 9;
        v->stash[i] = x.id;
        v->stash_charges[i] = x.charges;
        v->stash_cd[i] = x.cd;
        v->stash_buy_time[i] = x.bought;
        v->stash_unlock_cd[i] = x.unlock;
    }
}

DOTA_HD void d2_inv742_remove(D2Inventory742 *v, int slot) {
    if (slot < 6 && v->main_slots[slot] == D2_ITEM742_ARMLET && v->armlet_on) {
        v->armlet_on = 0;
        v->pending_hp -= 550;
    }
    const D2Slot742 empty = {0, 0, 0, 0, 0};
    d2_inv742_write(v, slot, empty);
}

DOTA_HD int d2_inv742_ready(const D2Inventory742 *v, int i) {
    return i >= 0 && i < 6 && v->main_slots[i] && v->main_cd[i] <= 0 && v->main_unlock_cd[i] <= 0;
}

DOTA_HD int d2_inv742_find(const D2Inventory742 *v, int id, int used, int shop, int backpack) {
    for (int i = 0; i < (shop ? 15 : 9); ++i) {
        if (!backpack && i >= 6 && i < 9) continue;
        if (!(used & (1 << i)) && d2_inv742_read(v, i).id == id) return i;
    }
    return -1;
}

/* Consume the reserved slots only after the entire transaction has succeeded. */
DOTA_HD void d2_inv742_assemble(D2Inventory742 *v, const D2ItemSpec742 *s,
                                int used, int dst, float bought) {
    D2Slot742 x = {s->id, s->initial_charges, 0, bought, 0};
    for (int i = 0; i < 15; ++i) {
        if (!(used & (1 << i))) continue;
        D2Slot742 p = d2_inv742_read(v, i);
        if (p.cd > x.cd) x.cd = p.cd;
        if (p.unlock > x.unlock) x.unlock = p.unlock;
        if (p.bought > x.bought) x.bought = p.bought;
        if (p.id == D2_ITEM742_MAGIC_STICK || p.id == D2_ITEM742_MAGIC_WAND)
            x.charges = p.charges;
        d2_inv742_remove(v, i);
    }
    d2_inv742_write(v, dst, x);
}

DOTA_HD_NOINLINE int d2_inv742_try_combine(D2Inventory742 *v, int near_shop) {
    int count = 0;
    /* Each automatic recipe consumes at least two slots, so chains terminate. */
    for (int r = 0; r < D2_NUM_AUTO_RECIPES_742; ++r) {
#ifdef __CUDA_ARCH__
        const int id = D2_AUTO_RECIPES_742_DEV[r];
#else
        const int id = D2_AUTO_RECIPES_742_HOST[r];
#endif
        const D2ItemSpec742 *s = d2_item742_spec(id);
        for (int alt = 0; alt < 3; ++alt) {
            const uint16_t *parts = alt ? s->alt_comps[alt-1] : s->comps;
            if (!parts[0]) break;
            int used = 0, dst = 15;
            for (int j = 0; j < s->comp_count; ++j) {
                int i = d2_inv742_find(v, parts[j], used, near_shop, 0);
                if (i < 0) { used = 0; break; }
                used |= 1 << i;
                if (i < dst) dst = i;
            }
            if (!used || dst >= 15) continue;
            d2_inv742_assemble(v, s, used, dst, d2_inv742_read(v, dst).bought);
            ++count;
            r = -1;
            break;
        }
    }
    return count;
}

/* Expand missing intermediate components iteratively. An owned component covers
 * its whole subtree, including any secret-shop purchases and recipe fees. */
DOTA_HD_NOINLINE int d2_inv742_quote(const D2Inventory742 *v, const D2ItemSpec742 *s,
                            const uint16_t *parts, int shop, int secret, int *used) {
    int todo[16], n = 0, cost = s->cost;
    *used = 0;
    if ((s->flags & D2_ITEM742_SECRET_SHOP) && !secret) return -1;
    for (int j = 0; j < s->comp_count; ++j) todo[n++] = parts[j];
    while (n) {
        int id = todo[--n];
        int i = d2_inv742_find(v, id, *used, shop, 1);
        const D2ItemSpec742 *p = d2_item742_spec(id);
        if (i >= 0) {
            *used |= 1 << i;
            cost -= p->cost;
        } else {
            if ((!secret && (p->flags & D2_ITEM742_SECRET_SHOP)) || n + p->comp_count > 16)
                return -1;
            for (int j = 0; j < p->comp_count; ++j) todo[n++] = p->comps[j];
        }
    }
    return cost;
}

/* Paid recipes have no item ID. Buying the finished item with all components
 * present buys just the recipe. A disassembled scroll is retained as a credit. */
DOTA_HD int32_t *d2_inv742_recipe_credit(D2Inventory742 *v, int id) {
    if (id == D2_ITEM742_ARCANE_BOOTS) return &v->arcane_recipes;
    if (id == D2_ITEM742_DRAGON_LANCE) return &v->lance_recipes;
    return 0;
}

DOTA_HD_NOINLINE int d2_inv742_buy(D2Inventory742 *v, float *gold, int id, int base, int secret, float now) {
    const D2ItemSpec742 *s = d2_item742_spec(id);
    if (!s->id || (s->flags & D2_ITEM742_NO_BUY)) return 0;
    const int shop = base || secret;
    int used = 0, cost = -1;
    for (int alt = 0; alt < 3; ++alt) {
        const uint16_t *parts = alt ? s->alt_comps[alt-1] : s->comps;
        if (alt && !parts[0]) break;
        int mask;
        int price = d2_inv742_quote(v, s, parts, shop, secret, &mask);
        if (price >= 0 && (cost < 0 || price < cost)) { cost = price; used = mask; }
    }
    if (cost < 0) return 0;
    int32_t *credit = d2_inv742_recipe_credit(v, id);
    if (credit && *credit) cost -= s->recipe_cost;
    if (*gold < cost) return 0;
    int dst = shop ? 0 : 9;
    int dst_end = shop ? 9 : 15;
    while (dst < dst_end && !(used & (1 << dst)) && d2_inv742_read(v, dst).id) ++dst;
    if (dst == dst_end) return 0;
    if (credit && *credit) --*credit;
    *gold -= cost;
    d2_inv742_assemble(v, s, used, dst, now);
    d2_inv742_try_combine(v, shop);
    return 1;
}

DOTA_HD int d2_inv742_sell(D2Inventory742 *v, float *gold, int slot, int near_shop, float now) {
    if (!near_shop || slot < 0 || slot >= 15) return 0;
    D2Slot742 x = d2_inv742_read(v, slot);
    const D2ItemSpec742 *s = d2_item742_spec(x.id);
    if (!s->id || (s->flags & D2_ITEM742_NO_BUY)) return 0;
    float price = (float)s->cost;
    if (s->initial_charges > 1 && x.id != D2_ITEM742_BOTTLE)
        price *= (float)x.charges / s->initial_charges;
    *gold += price * (now >= x.bought && now - x.bought <= 10.0f ? 1.0f : 0.5f);
    d2_inv742_remove(v, slot);
    return 1;
}

DOTA_HD int d2_inv742_disassemble(D2Inventory742 *v, int slot) {
    if (slot < 0 || slot >= 9) return 0;
    D2Slot742 x = d2_inv742_read(v, slot);
    const D2ItemSpec742 *s = d2_item742_spec(x.id);
    if (!(s->flags & D2_ITEM742_DISASSEMBLABLE) || !s->comp_count) return 0;
    int dst[4] = {slot}, count = 1;
    for (int i = 0; i < 9 && count < s->comp_count; ++i)
        if (!d2_inv742_read(v, i).id) dst[count++] = i;
    if (count < s->comp_count) return 0;
    int32_t *credit = d2_inv742_recipe_credit(v, x.id);
    if (credit) ++*credit;
    for (int j = 0; j < count; ++j) {
        x.id = s->comps[j];
        x.charges = d2_item742_spec(x.id)->initial_charges;
        d2_inv742_write(v, dst[j], x);
    }
    return 1;
}

DOTA_HD int d2_inv742_swap(D2Inventory742 *v, int a, int b, int near_shop) {
    if (a < 0 || a >= 9 || b < 0 || b >= 9 || a == b) return 0;
    if (b < a) { int tmp = a; a = b; b = tmp; }
    D2Slot742 x = d2_inv742_read(v, a), y = d2_inv742_read(v, b);
    if (a < 6 && b >= 6) {
        d2_inv742_remove(v, a);
        y.unlock = y.id && !near_shop ? 6.0f : 0.0f;
    }
    d2_inv742_write(v, a, y);
    d2_inv742_write(v, b, x);
    return 1;
}

DOTA_HD void d2_inv742_apply_hp(D2Inventory742 *v, float *hp) {
    if (v->pending_hp && hp) {
        if (*hp > 0) {
            *hp += v->pending_hp;
            if (*hp < 1) *hp = 1;
        }
        v->pending_hp = 0;
    }
}

/* The standalone inventory owns no hero pointer. Flush pending HP on the
 * action frame with toggle_hp, or at the start of tick (including dt=0). */
DOTA_HD int d2_inv742_toggle(D2Inventory742 *v, int slot) {
    if (!d2_inv742_ready(v, slot)) return 0;
    if (v->main_slots[slot] == D2_ITEM742_POWER_TREADS) {
        v->pt_attr = (uint8_t)((v->pt_attr + 2) % 3);
    } else if (v->main_slots[slot] == D2_ITEM742_ARMLET) {
        v->armlet_on ^= 1;
        v->pending_hp += v->armlet_on ? 550.0f : -550.0f;
    } else return 0;
    return 1;
}

DOTA_HD int d2_inv742_toggle_hp(D2Inventory742 *v, int slot, float *hp) {
    if (!d2_inv742_toggle(v, slot)) return 0;
    d2_inv742_apply_hp(v, hp);
    return 1;
}

DOTA_HD int d2_inv742_craft_neutral(D2Inventory742 *v, int tier, int artifact, int enchant, float now) {
    const D2ItemSpec742 *a = d2_item742_spec(artifact), *e = d2_item742_spec(enchant);
    int price = tier == 1 ? 5 : 10;
    if (tier < 1 || tier > 4 || v->madstones < price ||
        !(a->flags & D2_ITEM742_NEUTRAL_ARTIFACT) || !(e->flags & D2_ITEM742_NEUTRAL_ENCHANT) ||
        a->neutral_tier != tier || e->neutral_tier != tier || now < a->min_time_sec || now < e->min_time_sec)
        return 0;
    v->madstones -= price;
    v->neutral_artifact = artifact;
    v->neutral_enchant = enchant;
    v->neutral_cd = 0;
    return 1;
}

/* Area and tree effects are passed to the world layer. Distances for grenade
 * targets are measured from the impact point, for Smoke and Dust from caster. */
typedef struct {
    int32_t item_id;
    uint8_t cut_tree;
    float radius, duration, slow_pct, speed_pct, break_radius;
    float impact_damage, dot_dps;
} D2ConsumableEffect742;

DOTA_HD float d2_inv742_elapsed(float *timer, float dt) {
    float elapsed = *timer < dt ? *timer : dt;
    *timer -= elapsed;
    /* Repeated float subtraction at 30 Hz can leave a sub-millisecond
     * remainder at a tick boundary (e.g. 6 seconds after 180 frames). */
    if (dt == 1.0f / 30.0f && *timer < 0.0005f) *timer = 0;
    return elapsed;
}

DOTA_HD void d2_inv742_restore(float *pool, float cap, float amount) {
    if (pool && amount > 0 && *pool < cap) {
        *pool += amount;
        if (*pool > cap) *pool = cap;
    }
}

DOTA_HD int d2_inv742_refill_bottle(D2Inventory742 *v, int fountain, int rune) {
    if (!fountain && !rune) return 0;
    int filled = 0;
    for (int i = 0; i < 6; ++i) {
        if (v->main_slots[i] == D2_ITEM742_BOTTLE && v->main_unlock_cd[i] <= 0) {
            v->main_charges[i] = 3;
            ++filled;
            if (!fountain) break;
        }
    }
    return filled;
}

DOTA_HD int d2_inv742_apply_smoke(D2Inventory742 *ally, const D2ConsumableEffect742 *fx, float distance) {
    if (fx->item_id != D2_ITEM742_SMOKE || distance > fx->radius) return 0;
    ally->smoke_active = 1;
    ally->smoke_timer = fx->duration;
    return 1;
}

DOTA_HD int d2_inv742_break_smoke(D2Inventory742 *v, float enemy_hero_or_tower_distance) {
    if (!v->smoke_active || enemy_hero_or_tower_distance > 1025.0f) return 0;
    v->smoke_active = 0;
    v->smoke_timer = 0;
    return 1;
}

DOTA_HD int d2_inv742_apply_dust(D2Inventory742 *enemy, const D2ConsumableEffect742 *fx, float distance) {
    if (fx->item_id != D2_ITEM742_DUST || distance > fx->radius) return 0;
    enemy->dust_reveal_timer = fx->duration;
    return 1;
}

typedef struct {
    float remaining, slow_pct, dot_dps;
} D2Grenade742;

DOTA_HD float d2_inv742_hit_grenade(D2Grenade742 *target, const D2ConsumableEffect742 *fx, float distance) {
    if (fx->item_id != D2_ITEM742_BLOOD_GRENADE || distance > fx->radius) return 0;
    target->remaining = fx->duration;
    target->slow_pct = fx->slow_pct;
    target->dot_dps = fx->dot_dps;
    return fx->impact_damage;
}

DOTA_HD float d2_inv742_tick_grenade(D2Grenade742 *target, float dt) {
    if (dt <= 0) return 0;
    float damage = target->dot_dps * d2_inv742_elapsed(&target->remaining, dt);
    if (target->remaining <= 0) target->slow_pct = 0;
    return damage;
}

DOTA_HD_NOINLINE int d2_inv742_use_consumable(D2Inventory742 *v, int slot, float *hp, float max_hp,
                                     float *mp, float max_mp, int planted_branch,
                                     D2ConsumableEffect742 *out) {
    D2ConsumableEffect742 fx = {0, 0, 0, 0, 0, 0, 0, 0, 0};
    if (out) *out = fx;
    if (!d2_inv742_ready(v, slot) || v->main_charges[slot] <= 0) return 0;
    fx.item_id = v->main_slots[slot];
    const D2ItemSpec742 *s = d2_item742_spec(fx.item_id);
    switch (fx.item_id) {
    case D2_ITEM742_TANGO:
        fx.cut_tree = 1;
        v->tango_iron_branch = planted_branch != 0;
        v->tango_timer = planted_branch ? 32.0f : 16.0f;
        break;
    case D2_ITEM742_SALVE: v->salve_timer = 13; break;
    case D2_ITEM742_CLARITY: v->clarity_timer = 25; break;
    case D2_ITEM742_MANGO: d2_inv742_restore(mp, max_mp, 100); break;
    case D2_ITEM742_FAERIE_FIRE: d2_inv742_restore(hp, max_hp, 85); break;
    case D2_ITEM742_BOTTLE: v->bottle_timer = 2.7f; break;
    case D2_ITEM742_SMOKE:
        if (v->smoke_cd > 0) return 0;
        fx.radius = 1200;
        fx.duration = 50;
        fx.speed_pct = 15;
        fx.break_radius = 1025;
        d2_inv742_apply_smoke(v, &fx, 0);
        v->smoke_cd = s->cd;
        break;
    case D2_ITEM742_DUST:
        if (v->dust_cd > 0) return 0;
        fx.radius = 1050;
        fx.duration = 12;
        fx.slow_pct = 20;
        v->dust_cd = s->cd;
        break;
    case D2_ITEM742_BLOOD_GRENADE:
        if (v->grenade_cd > 0 || !hp || *hp <= 75) return 0;
        *hp -= 75;
        fx.radius = 300;
        fx.duration = 5;
        fx.slow_pct = 15;
        fx.impact_damage = 50;
        fx.dot_dps = 15;
        v->grenade_cd = s->cd;
        break;
    case D2_ITEM742_FAMANGO:
    case D2_ITEM742_GREAT_FAMANGO:
    case D2_ITEM742_GREATER_FAMANGO: {
        if (v->lotus_cd > 0) return 0;
        float amount = fx.item_id == D2_ITEM742_FAMANGO ? 125 :
                       fx.item_id == D2_ITEM742_GREAT_FAMANGO ? 400 : 900;
        d2_inv742_restore(hp, max_hp, amount);
        d2_inv742_restore(mp, max_mp, amount);
        v->lotus_cd = s->cd;
        break;
    }
    default: return 0;
    }
    if (out) *out = fx;
    v->main_cd[slot] = s->cd;
    if (--v->main_charges[slot] == 0 && fx.item_id != D2_ITEM742_BOTTLE)
        d2_inv742_remove(v, slot);
    return 1;
}

DOTA_HD_NOINLINE void d2_inv742_tick(D2Inventory742 *v, float dt, float *hp, float max_hp,
                            float *mp, float max_mp, int took_hero_dmg) {
    if (dt < 0) return;
    d2_inv742_apply_hp(v, hp);
    for (int i = 0; i < 6; ++i) {
        d2_inv742_elapsed(&v->main_cd[i], dt);
        d2_inv742_elapsed(&v->main_unlock_cd[i], dt);
        d2_inv742_elapsed(&v->stash_cd[i], dt);
        d2_inv742_elapsed(&v->stash_unlock_cd[i], dt);
    }
    for (int i = 0; i < 3; ++i) d2_inv742_elapsed(&v->backpack_cd[i], dt * 0.5f);
    d2_inv742_elapsed(&v->neutral_cd, dt);
    d2_inv742_elapsed(&v->dust_cd, dt);
    d2_inv742_elapsed(&v->grenade_cd, dt);
    d2_inv742_elapsed(&v->lotus_cd, dt);
    d2_inv742_elapsed(&v->smoke_cd, dt);
    d2_inv742_elapsed(&v->smoke_timer, dt);
    d2_inv742_elapsed(&v->dust_reveal_timer, dt);
    if (!v->smoke_timer) v->smoke_active = 0;
    if (took_hero_dmg) v->salve_timer = v->clarity_timer = v->bottle_timer = 0;
    float tango = d2_inv742_elapsed(&v->tango_timer, dt);
    float salve = d2_inv742_elapsed(&v->salve_timer, dt);
    float clarity = d2_inv742_elapsed(&v->clarity_timer, dt);
    float bottle = d2_inv742_elapsed(&v->bottle_timer, dt) / 2.7f;
    if (!v->tango_timer) v->tango_iron_branch = 0;
    d2_inv742_restore(hp, max_hp, 7*tango + 30*salve + 110*bottle);
    d2_inv742_restore(mp, max_mp, 6*clarity + 60*bottle);
    if (v->armlet_on && hp && *hp > 0) {
        *hp -= 45 * dt;
        if (*hp < 1) *hp = 1;
    }
}

DOTA_HD void d2_inv742_compute_stats(const D2Inventory742 *v, int is_melee, D2ItemStatTotals742 *out) {
#ifdef __cplusplus
    const D2ItemStatTotals742 zero = {};
#else
    const D2ItemStatTotals742 zero = {0};
#endif
    *out = zero;
    for (int i = 0; i < 6; ++i) {
        int id = v->main_slots[i];
        if (!id || v->main_unlock_cd[i] > 0) continue;
        d2_item742_add_stats(d2_item742_spec(id), is_melee, out);
        if (id == D2_ITEM742_POWER_TREADS) {
            if (!v->pt_attr) out->str += 10;
            else if (v->pt_attr == 1) out->agi += 10;
            else out->int_ += 10;
        } else if (id == D2_ITEM742_ARMLET && v->armlet_on) {
            out->str += 25;
            out->dmg += 35;
            out->armor += 4;
        }
    }
    if (v->neutral_artifact) d2_item742_add_stats(d2_item742_spec(v->neutral_artifact), is_melee, out);
    if (v->neutral_enchant) d2_item742_add_stats(d2_item742_spec(v->neutral_enchant), is_melee, out);
    if (v->smoke_active) out->ms_pct += 15;
    if (v->dust_reveal_timer > 0) out->ms_pct -= 20;
}

#endif
