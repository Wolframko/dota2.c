#!/usr/bin/env python3
"""
Lightweight stdlib-only .d2rep v1 trace loader & 30 Hz Replay Parity engine
for the live Ghost-Overlay Viewer in web/play_server.py + web/index.html.

Byte-exact mirror of tools/replay_extract/src/main.rs:
  HeroTick        = 112 B
  BuildingState   =  12 B
  RoshanState     =  20 B
  TickRecord      = 1448 B  (20 B header + 20 B roshan + 10*112 B heroes + 24*12 B buildings)
  CreepRecord     =  24 B
  OrderRecord     =  36 B
  CombatLogRecord =  24 B
"""

from __future__ import annotations

import json
import math
import mmap
import struct
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

OVERVIEW_SCALE_U_PER_PX = 18.5  # 1024x1024 Dota 2 overview map: 1 px = 18.5 Dota world units

_TICK_HDR_STRUCT = struct.Struct("<IfB3xIH2x")       # 20 B: tick, game_time, game_state, creep_off, creep_cnt
_ROSH_STRUCT = struct.Struct("<B3xffff")             # 20 B: alive, x, y, hp, max_hp
_HERO_STRUCT = struct.Struct("<10f2I2i4IB3xiQ4f4B4x")  # 112 B
_BLDG_STRUCT = struct.Struct("<ffB3x")               # 12 B
_CREEP_STRUCT = struct.Struct("<IBBBxffff")          # 24 B
_ORDER_STRUCT = struct.Struct("<IifffiiHbbbB2x")     # 36 B

assert _TICK_HDR_STRUCT.size == 20
assert _ROSH_STRUCT.size == 20
assert _HERO_STRUCT.size == 112
assert _BLDG_STRUCT.size == 12
assert _CREEP_STRUCT.size == 24
assert _ORDER_STRUCT.size == 36
TICK_RECORD_SIZE = 20 + 20 + 10 * 112 + 24 * 12
assert TICK_RECORD_SIZE == 1448


def _wrap_angle(a: float) -> float:
    while a > math.pi:
        a -= 2.0 * math.pi
    while a < -math.pi:
        a += 2.0 * math.pi
    return a


class D2RepLoader:
    """Memory-mapped .d2rep v1 reader (<15 ms startup for 8,101 ticks / 30 MB)."""

    def __init__(self, path: str | Path):
        self.path = Path(path)
        self._fp = open(self.path, "rb")
        self._mm = mmap.mmap(self._fp.fileno(), 0, access=mmap.ACCESS_READ)
        magic, ver, hlen = struct.unpack_from("<4sII", self._mm, 0)
        if magic != b"D2RP" or ver != 1:
            raise ValueError(f"Unsupported .d2rep header: magic={magic!r}, ver={ver}")
        self.header: Dict[str, Any] = json.loads(self._mm[12 : 12 + hlen].decode("utf-8"))
        self.match_id: int = int(self.header["match_id"])
        self.num_ticks: int = int(self.header["num_ticks"])
        self.num_creeps: int = int(self.header["num_creeps"])
        self.num_orders: int = int(self.header["num_orders"])
        self.ticks_offset: int = int(self.header["ticks_offset"])
        self.creeps_offset: int = int(self.header["creeps_offset"])
        self.orders_offset: int = int(self.header["orders_offset"])
        self.heroes_meta: List[Dict[str, Any]] = list(self.header.get("heroes", []))
        self.lineup: List[int] = [int(h["hero_id"]) for h in self.heroes_meta[:10]]
        while len(self.lineup) < 10:
            self.lineup.append(11)
        self.strings: List[str] = list(self.header.get("strings", []))

        # Index orders by server tick for O(1) lookup per tick
        self.orders_by_tick: Dict[int, List[Dict[str, Any]]] = {}
        off = self.orders_offset
        for _ in range(self.num_orders):
            (
                tick,
                otype,
                tx,
                ty,
                tz,
                tent,
                aent,
                aname_id,
                slot,
                tslot,
                aslot,
                queue,
            ) = _ORDER_STRUCT.unpack_from(self._mm, off)
            off += _ORDER_STRUCT.size
            if 0 <= slot < 10:
                self.orders_by_tick.setdefault(tick, []).append(
                    {
                        "tick": tick,
                        "order_type": otype,
                        "tx": tx,
                        "ty": ty,
                        "tz": tz,
                        "target_ent": tent,
                        "ability_ent": aent,
                        "ability_name": self.strings[aname_id] if aname_id < len(self.strings) else "",
                        "slot": slot,
                        "target_slot": tslot,
                        "ability_slot": aslot,
                        "queue": bool(queue),
                    }
                )
        self.slot_orders: List[List[Tuple[int, Dict[str, Any]]]] = [[] for _ in range(10)]
        for t_k in sorted(self.orders_by_tick.keys()):
            for o in self.orders_by_tick[t_k]:
                self.slot_orders[int(o["slot"])].append((t_k, o))

    def close(self) -> None:
        try:
            self._mm.close()
        finally:
            self._fp.close()

    def read_tick(self, idx: int, max_creeps: int = 64) -> Dict[str, Any]:
        idx = max(0, min(self.num_ticks - 1, int(idx)))
        base = self.ticks_offset + idx * TICK_RECORD_SIZE
        tick, gtime, gstate, creep_off, creep_cnt = _TICK_HDR_STRUCT.unpack_from(self._mm, base)
        rosh_alive, rx, ry, rhp, rmhp = _ROSH_STRUCT.unpack_from(self._mm, base + 20)
        heroes = []
        hoff = base + 40
        for slot in range(10):
            u = _HERO_STRUCT.unpack_from(self._mm, hoff)
            hoff += 112
            heroes.append(
                {
                    "slot": slot,
                    "hero_id": self.lineup[slot],
                    "team": 0 if slot < 5 else 1,
                    "x": u[0],
                    "y": u[1],
                    "z": u[2],
                    "yaw": u[3],
                    "hp": u[4],
                    "max_hp": u[5],
                    "mp": u[6],
                    "max_mp": u[7],
                    "armor": u[8],
                    "move_speed": u[9],
                    "level": u[10],
                    "xp": u[11],
                    "gold": u[12],
                    "net_worth": u[13],
                    "cs": u[14],
                    "denies": u[15],
                    "kills": u[16],
                    "deaths": u[17],
                    "alive": u[18],
                    "respawn_sec": u[19],
                    "unit_state64": u[20],
                    "cd": [u[21], u[22], u[23], u[24]],
                    "ability_lvl": [u[25], u[26], u[27], u[28]],
                }
            )
        buildings = []
        boff = base + 40 + 10 * 112
        for bi in range(24):
            bhp, bmhp, balive = _BLDG_STRUCT.unpack_from(self._mm, boff)
            boff += 12
            buildings.append({"slot": bi, "hp": bhp, "max_hp": bmhp, "alive": balive})

        creeps = []
        take = min(int(creep_cnt), max_creeps)
        coff = self.creeps_offset + int(creep_off) * _CREEP_STRUCT.size
        for _ in range(take):
            if coff + _CREEP_STRUCT.size > len(self._mm):
                break
            ent_i, team, is_n, is_r, cx, cy, chp, cmhp = _CREEP_STRUCT.unpack_from(self._mm, coff)
            coff += _CREEP_STRUCT.size
            creeps.append(
                {
                    "ent": ent_i,
                    "team": 0 if team == 2 else (1 if team == 3 else 2),
                    "is_neutral": int(is_n),
                    "is_ranged": int(is_r),
                    "x": round(cx, 1),
                    "y": round(cy, 1),
                    "hp": round(chp, 1),
                    "max_hp": round(cmhp, 1),
                }
            )

        return {
            "idx": idx,
            "tick": tick,
            "game_time": gtime,
            "game_state": gstate,
            "roshan": {"alive": rosh_alive, "x": rx, "y": ry, "hp": rhp, "max_hp": rmhp},
            "heroes": heroes,
            "buildings": buildings,
            "creeps": creeps,
            "orders": self.orders_by_tick.get(tick, []),
        }


class ReplayParityController:
    """Drives a live GameSession env in lockstep against a .d2rep ground-truth trace."""

    def __init__(self, trace_path: str | Path):
        self.loader = D2RepLoader(trace_path)
        self.enabled: bool = False
        self.playing: bool = True
        self.parity_mode: str = "open_loop"  # "open_loop" or "teacher_forced"
        self.tick_idx: int = min(900, max(0, self.loader.num_ticks - 1))  # start near 0:00 game start
        self.anchor_idx: int = self.tick_idx
        self.last_orders: List[Optional[Tuple[int, float, float, int]]] = [None] * 10
        self.creep_ent_to_idx: Dict[int, int] = {}
        self.last_gt: Optional[Dict[str, Any]] = None
        self.last_metrics: Dict[str, Any] = {
            "delta_px_mean": 0.0,
            "delta_px_median": 0.0,
            "delta_px_max": 0.0,
            "delta_pos_u_mean": 0.0,
            "delta_yaw_deg_mean": 0.0,
            "delta_hp_mean": 0.0,
            "delta_mp_mean": 0.0,
            "orders_this_tick": 0,
            "ticks_since_anchor": 0,
        }

    def close(self) -> None:
        self.loader.close()

    def sync_env_to_tick(self, env: Any, idx: int) -> Dict[str, Any]:
        gt = self.loader.read_tick(idx)
        env.tick = int(gt["tick"])
        env.game_time = float(gt["game_time"])
        env.winner = -1
        for slot in range(10):
            gh = gt["heroes"][slot]
            h = env.heroes[slot]
            h.hero_id = int(gh["hero_id"])
            h.team = 0 if slot < 5 else 1
            h.x = float(gh["x"])
            h.y = float(gh["y"])
            h.z = float(gh["z"])
            h.yaw = float(gh["yaw"])
            h.hp = float(gh["hp"])
            h.max_hp = max(1.0, float(gh["max_hp"]))
            h.mp = float(gh["mp"])
            h.max_mp = max(1.0, float(gh["max_mp"]))
            h.armor = float(gh["armor"])
            h.move_speed = max(100.0, float(gh["move_speed"]))
            h.level = max(1, int(gh["level"]))
            h.xp = float(gh["xp"])
            h.gold = float(gh["gold"])
            h.cs = int(gh["cs"])
            h.denies = int(gh["denies"])
            h.kills = int(gh["kills"])
            h.deaths = int(gh["deaths"])
            h.alive = int(gh["alive"])
            h.respawn_timer = float(max(0, gh["respawn_sec"]))
            h.cd_q = float(gh["cd"][0])
            h.cd_w = float(gh["cd"][1])
            h.cd_e = float(gh["cd"][2])
            h.cd_r = float(gh["cd"][3])
            h.moving = 0
            h.attack_target_kind = 0
            h.cast_windup = 0.0
            h.cast_ability = 0
            h.stun_timer = 0.0
            h.silence_timer = 0.0
            h.slow_timer = 0.0
            h.slow_pct = 0.0
        # Sync alive towers
        for bi in range(min(24, int(env.num_towers))):
            gb = gt["buildings"][bi]
            if gb["max_hp"] > 0:
                env.towers[bi].hp = float(gb["hp"])
                env.towers[bi].max_hp = float(gb["max_hp"])
                env.towers[bi].alive = int(gb["alive"])
        # Sync active creeps (up to 64) and record ent_index -> creep slot for ATTACK_TARGET orders
        self.creep_ent_to_idx.clear()
        for ci in range(64):
            env.creeps[ci].alive = 0
        for ci, gc in enumerate(gt["creeps"][:64]):
            c = env.creeps[ci]
            c.x = float(gc["x"])
            c.y = float(gc["y"])
            c.z = 128.0
            c.hp = max(1.0, float(gc["hp"]))
            c.max_hp = max(1.0, float(gc["max_hp"]))
            c.alive = 1 if gc["hp"] > 0 else 0
            c.team = int(gc["team"]) if gc["team"] in (0, 1) else 2
            c.is_neutral = int(gc["is_neutral"])
            c.is_ranged = int(gc["is_ranged"])
            c.attack_range = 500.0 if c.is_ranged else 100.0
            c.dmg = 24.0 if c.is_ranged else 21.0
            c.armor = 0.0 if c.is_ranged else 2.0
            self.creep_ent_to_idx[int(gc["ent"])] = ci
        self.last_orders = [None] * 10
        # Restore each hero's active move/attack order ONLY if the hero is actually moving at anchor tick
        cur_tick = int(gt["tick"])
        next_gt = self.loader.read_tick(min(idx + 2, self.loader.num_ticks - 1), max_creeps=0)
        for slot in range(10):
            gh0 = gt["heroes"][slot]
            gh1 = next_gt["heroes"][slot]
            if math.hypot(gh1["x"] - gh0["x"], gh1["y"] - gh0["y"]) < 1.0:
                continue  # Hero already arrived / stationary at anchor tick
            hist = self.loader.slot_orders[slot]
            for t_o, o in reversed(hist):
                if t_o >= cur_tick:
                    continue
                if cur_tick - t_o > 300:
                    break
                ot = int(o["order_type"])
                if ot in (1, 2, 3):
                    self.last_orders[slot] = (1, float(o["tx"]), float(o["ty"]), -1)
                    break
                if ot in (10, 21):
                    self.last_orders[slot] = None
                    break
        self.anchor_idx = idx
        self.last_gt = gt
        self._compute_metrics(env, gt, 0)
        return gt

    def build_actions_for_tick(self, gt: Dict[str, Any], action_cls: Any) -> Tuple[Any, int]:
        """Translate real .dem CDOTAUserMsgSpectatorPlayerUnitOrders into 10 D2Actions.
        Orders are sent ONCE on the exact tick they occur (engine persists moving/attack state)."""
        orders = gt["orders"]
        arr = (action_cls * 10)()
        # First apply any pending one-time anchor orders seeded at sync_env_to_tick()
        for slot in range(10):
            act = self.last_orders[slot]
            if act is not None:
                arr[slot].cmd = int(act[0])
                arr[slot].tx = float(act[1])
                arr[slot].ty = float(act[2])
                arr[slot].target_idx = int(act[3])
                self.last_orders[slot] = None

        for o in orders:
            slot = int(o["slot"])
            if not (0 <= slot < 10):
                continue
            ot = int(o["order_type"])
            tx, ty = float(o["tx"]), float(o["ty"])
            tslot = int(o["target_slot"])
            aslot = int(o["ability_slot"])
            if ot in (1, 3):  # MOVE_TO_POSITION, ATTACK_MOVE
                arr[slot].cmd = 1
                arr[slot].tx = tx
                arr[slot].ty = ty
                arr[slot].target_idx = -1
            elif ot == 2:  # MOVE_TO_TARGET (resolve target hero/creep coords, never walk to 0,0!)
                if 0 <= tslot < 10:
                    th = gt["heroes"][tslot]
                    arr[slot].cmd = 1
                    arr[slot].tx = float(th["x"])
                    arr[slot].ty = float(th["y"])
                    arr[slot].target_idx = -1
                else:
                    cidx = self.creep_ent_to_idx.get(int(o["target_ent"]), -1)
                    if 0 <= cidx < len(gt["creeps"]):
                        gc = gt["creeps"][cidx]
                        arr[slot].cmd = 1
                        arr[slot].tx = float(gc["x"])
                        arr[slot].ty = float(gc["y"])
                        arr[slot].target_idx = -1
            elif ot == 4:  # ATTACK_TARGET (hero OR lane/neutral creep!)
                if 0 <= tslot < 10:
                    arr[slot].cmd = 3
                    arr[slot].tx = float(gt["heroes"][tslot]["x"])
                    arr[slot].ty = float(gt["heroes"][tslot]["y"])
                    arr[slot].target_idx = tslot
                else:
                    cidx = self.creep_ent_to_idx.get(int(o["target_ent"]), -1)
                    if 0 <= cidx < 64:
                        arr[slot].cmd = 4
                        arr[slot].tx = tx
                        arr[slot].ty = ty
                        arr[slot].target_idx = cidx
                    else:
                        arr[slot].cmd = 2
            elif ot in (5, 6, 8) and 0 <= aslot <= 3:  # CAST_POSITION / TARGET / NO_TARGET
                arr[slot].cmd = 6 + aslot
                if ot == 6 and 0 <= tslot < 10:
                    arr[slot].tx = float(gt["heroes"][tslot]["x"])
                    arr[slot].ty = float(gt["heroes"][tslot]["y"])
                else:
                    arr[slot].tx = tx
                    arr[slot].ty = ty
                arr[slot].target_idx = tslot if tslot >= 0 else 0
            elif ot in (10, 21):  # HOLD_POSITION / STOP
                arr[slot].cmd = 2
            elif ot == 24:  # BUYBACK
                arr[slot].cmd = 12
        return arr, len(orders)

    def _compute_metrics(self, env: Any, gt: Dict[str, Any], orders_n: int) -> None:
        dpos_list: List[float] = []
        dyaw_list: List[float] = []
        dhp_list: List[float] = []
        dmp_list: List[float] = []
        for slot in range(10):
            gh = gt["heroes"][slot]
            if not gh["alive"]:
                continue
            h = env.heroes[slot]
            dp = math.hypot(float(h.x) - float(gh["x"]), float(h.y) - float(gh["y"]))
            dy = abs(math.degrees(_wrap_angle(float(h.yaw) - float(gh["yaw"]))))
            dhp = abs(float(h.hp) - float(gh["hp"]))
            dmp = abs(float(h.mp) - float(gh["mp"]))
            dpos_list.append(dp)
            dyaw_list.append(dy)
            dhp_list.append(dhp)
            dmp_list.append(dmp)
        if dpos_list:
            dpx = sorted(d / OVERVIEW_SCALE_U_PER_PX for d in dpos_list)
            mid = len(dpx) // 2
            med = dpx[mid] if len(dpx) % 2 == 1 else 0.5 * (dpx[mid - 1] + dpx[mid])
            self.last_metrics = {
                "delta_px_mean": round(sum(dpx) / len(dpx), 3),
                "delta_px_median": round(med, 3),
                "delta_px_max": round(dpx[-1], 3),
                "delta_pos_u_mean": round(sum(dpos_list) / len(dpos_list), 2),
                "delta_yaw_deg_mean": round(sum(dyaw_list) / len(dyaw_list), 2),
                "delta_hp_mean": round(sum(dhp_list) / len(dhp_list), 2),
                "delta_mp_mean": round(sum(dmp_list) / len(dmp_list), 2),
                "orders_this_tick": orders_n,
                "ticks_since_anchor": max(0, self.tick_idx - self.anchor_idx),
            }

    def step_one_tick(self, lib: Any, batch: Any, env: Any, action_cls: Any) -> Dict[str, Any]:
        if self.tick_idx >= self.loader.num_ticks - 1:
            self.tick_idx = min(900, max(0, self.loader.num_ticks - 1))
            self.sync_env_to_tick(env, self.tick_idx)
            return self.last_gt

        if self.parity_mode == "teacher_forced":
            self.sync_env_to_tick(env, self.tick_idx)

        cur_gt = self.loader.read_tick(self.tick_idx)
        actions, n_ord = self.build_actions_for_tick(cur_gt, action_cls)
        # Step exact 1 tick @ 30 Hz (action_repeat = 1)!
        lib.d2_step_batch(batch, actions, 1)

        self.tick_idx += 1
        next_gt = self.loader.read_tick(self.tick_idx)
        self.last_gt = next_gt
        self._compute_metrics(env, next_gt, n_ord)
        return next_gt

    def payload(self, env: Any) -> Dict[str, Any]:
        gt = self.last_gt or self.loader.read_tick(self.tick_idx)
        ghost_heroes = []
        for slot in range(10):
            gh = gt["heroes"][slot]
            h = env.heroes[slot]
            dp = math.hypot(float(h.x) - float(gh["x"]), float(h.y) - float(gh["y"]))
            ghost_heroes.append(
                {
                    "slot": slot,
                    "hero_id": gh["hero_id"],
                    "team": gh["team"],
                    "x": round(float(gh["x"]), 1),
                    "y": round(float(gh["y"]), 1),
                    "yaw": round(float(gh["yaw"]), 3),
                    "hp": round(float(gh["hp"]), 1),
                    "max_hp": round(float(gh["max_hp"]), 1),
                    "mp": round(float(gh["mp"]), 1),
                    "max_mp": round(float(gh["max_mp"]), 1),
                    "alive": int(gh["alive"]),
                    "delta_px": round(dp / OVERVIEW_SCALE_U_PER_PX, 2),
                    "delta_hp": round(abs(float(h.hp) - float(gh["hp"])), 1),
                }
            )
        return {
            "enabled": self.enabled,
            "playing": self.playing,
            "parity_mode": self.parity_mode,
            "match_id": self.loader.match_id,
            "tick_idx": self.tick_idx,
            "num_ticks": self.loader.num_ticks,
            "server_tick": int(gt["tick"]),
            "game_time": round(float(gt["game_time"]), 2),
            "metrics": self.last_metrics,
            "ghost_heroes": ghost_heroes,
            "ghost_creeps": gt["creeps"][:48],
        }
