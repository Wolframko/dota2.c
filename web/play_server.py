#!/usr/bin/env python3
"""Playable 2D browser client server for dota2.c (stdlib + ctypes only).

Runs a live 1v1 Mid Shadow Fiend match from `build/libdota2_cpu.so` at 30 Hz.
Human plays Radiant SF (hero slot 0); opponent is the Rule-Based Scripted SF
Bot (hero slot 5) or an optional PPO checkpoint if torch is available.
In spectator mode two AI SF bots duel live for browser viewing.

If `--map` is omitted, `build/dota_742.d2map` is auto-detected when present and
the synthetic mid arena is used otherwise.

Usage:
  python3 web/play_server.py --port 8765 [--map path.d2map] [--bot scripted|ppo|none] [--spectator]
Open http://127.0.0.1:8765/
"""

from __future__ import annotations

import argparse
import base64
import ctypes
import json
import math
import os
import signal
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_LIB = REPO_ROOT / "build" / "libdota2_cpu.so"
DEFAULT_MAP = REPO_ROOT / "build" / "dota_742.d2map"
WEB_DIR = Path(__file__).resolve().parent

# Engine constants (include/dota2.h)
D2_TICK_HZ = 30.0
D2_ACTION_REPEAT = 4
D2_MAP_HALF = 8192.0
D2_NAV_SIZE = 256
D2_MAX_HEROES = 10
D2_MAX_CREEPS = 64
D2_MAX_TOWERS = 24
D2_MAX_PROJ = 64
D2_MAX_RUNES = 4
D2_MAX_TREES = 2048
D2_OBS_DIM = 160

CMD_NOOP, CMD_MOVE, CMD_STOP, CMD_ATTACK_HERO, CMD_ATTACK_CREEP, CMD_ATTACK_TOWER = 0, 1, 2, 3, 4, 5
CMD_CAST_Q, CMD_CAST_W, CMD_CAST_E, CMD_CAST_R = 6, 7, 8, 9
CMD_USE_ITEM, CMD_BUY_ITEM = 10, 11

ITEM_SALVE, ITEM_MANGO, ITEM_FAERIE, ITEM_BOTTLE = 0, 1, 2, 3
SF_RAZE_RANGE = (200.0, 450.0, 700.0)
SF_RAZE_RADIUS = 250.0
SF_REQUIEM_RANGE = 700.0


# ---------------------------------------------------------------------------
# ctypes mirror of include/dota2.h (standalone, zero deps)
# ---------------------------------------------------------------------------
class D2Action(ctypes.Structure):
    _fields_ = [("cmd", ctypes.c_int32), ("tx", ctypes.c_float), ("ty", ctypes.c_float), ("target_idx", ctypes.c_int32)]


class D2MapData(ctypes.Structure):
    _fields_ = [
        ("magic", ctypes.c_uint32),
        ("version", ctypes.c_uint32),
        ("nav_size", ctypes.c_uint32),
        ("num_trees", ctypes.c_uint32),
        ("walk_grid", ctypes.c_uint8 * (D2_NAV_SIZE * D2_NAV_SIZE)),
        ("elev_grid", ctypes.c_int16 * (D2_NAV_SIZE * D2_NAV_SIZE)),
        ("tree_x", ctypes.c_float * D2_MAX_TREES),
        ("tree_y", ctypes.c_float * D2_MAX_TREES),
        ("rad_fountain_x", ctypes.c_float),
        ("rad_fountain_y", ctypes.c_float),
        ("dire_fountain_x", ctypes.c_float),
        ("dire_fountain_y", ctypes.c_float),
        ("rad_mid_t1_x", ctypes.c_float),
        ("rad_mid_t1_y", ctypes.c_float),
        ("dire_mid_t1_x", ctypes.c_float),
        ("dire_mid_t1_y", ctypes.c_float),
        ("rune_top_x", ctypes.c_float),
        ("rune_top_y", ctypes.c_float),
        ("rune_bot_x", ctypes.c_float),
        ("rune_bot_y", ctypes.c_float),
    ]


class D2Hero(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("z", ctypes.c_float), ("yaw", ctypes.c_float),
        ("hp", ctypes.c_float), ("max_hp", ctypes.c_float), ("mp", ctypes.c_float), ("max_mp", ctypes.c_float),
        ("move_speed", ctypes.c_float), ("base_dmg", ctypes.c_float), ("armor", ctypes.c_float),
        ("attack_range", ctypes.c_float), ("attack_cd", ctypes.c_float), ("attack_windup", ctypes.c_float),
        ("attack_target_kind", ctypes.c_int32), ("attack_target_idx", ctypes.c_int32),
        ("cast_windup", ctypes.c_float), ("cast_ability", ctypes.c_int32),
        ("cd_q", ctypes.c_float), ("cd_w", ctypes.c_float), ("cd_e", ctypes.c_float), ("cd_r", ctypes.c_float),
        ("raze_stack_timer", ctypes.c_float), ("raze_stacks", ctypes.c_int32),
        ("souls", ctypes.c_int32), ("level", ctypes.c_int32), ("xp", ctypes.c_float), ("gold", ctypes.c_float),
        ("cs", ctypes.c_int32), ("denies", ctypes.c_int32), ("kills", ctypes.c_int32), ("deaths", ctypes.c_int32),
        ("respawn_timer", ctypes.c_float), ("salve_timer", ctypes.c_float), ("bottle_timer", ctypes.c_float),
        ("items", ctypes.c_int32 * 6),
        ("move_tx", ctypes.c_float), ("move_ty", ctypes.c_float),
        ("moving", ctypes.c_uint8), ("alive", ctypes.c_uint8), ("team", ctypes.c_uint8), ("vis_mask", ctypes.c_uint8),
    ]


class D2Creep(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("z", ctypes.c_float),
        ("hp", ctypes.c_float), ("max_hp", ctypes.c_float), ("dmg", ctypes.c_float),
        ("armor", ctypes.c_float), ("attack_range", ctypes.c_float), ("attack_cd", ctypes.c_float),
        ("aggro_timer", ctypes.c_float), ("aggro_hero", ctypes.c_int32),
        ("alive", ctypes.c_uint8), ("team", ctypes.c_uint8), ("is_ranged", ctypes.c_uint8), ("vis_mask", ctypes.c_uint8),
    ]


class D2Tower(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("z", ctypes.c_float),
        ("hp", ctypes.c_float), ("max_hp", ctypes.c_float), ("dmg", ctypes.c_float),
        ("armor", ctypes.c_float), ("attack_range", ctypes.c_float), ("attack_cd", ctypes.c_float),
        ("target_kind", ctypes.c_int32), ("target_idx", ctypes.c_int32),
        ("alive", ctypes.c_uint8), ("team", ctypes.c_uint8), ("tier", ctypes.c_uint8), ("_pad", ctypes.c_uint8),
    ]


class D2Projectile(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("speed", ctypes.c_float), ("dmg", ctypes.c_float),
        ("src_kind", ctypes.c_int32), ("src_idx", ctypes.c_int32),
        ("dst_kind", ctypes.c_int32), ("dst_idx", ctypes.c_int32),
        ("active", ctypes.c_uint8), ("team", ctypes.c_uint8), ("is_deny", ctypes.c_uint8), ("highground_miss", ctypes.c_uint8),
    ]


class D2Rune(ctypes.Structure):
    _fields_ = [
        ("x", ctypes.c_float), ("y", ctypes.c_float), ("active", ctypes.c_uint8),
        ("rune_type", ctypes.c_uint8), ("_pad", ctypes.c_uint8 * 2),
    ]


class D2EnvState(ctypes.Structure):
    _fields_ = [
        ("rng_state", ctypes.c_uint32), ("tick", ctypes.c_int32), ("game_time", ctypes.c_float),
        ("mode", ctypes.c_int32), ("next_wave_tick", ctypes.c_int32), ("winner", ctypes.c_int32),
        ("num_heroes", ctypes.c_int32), ("num_towers", ctypes.c_int32),
        ("heroes", D2Hero * D2_MAX_HEROES),
        ("creeps", D2Creep * D2_MAX_CREEPS),
        ("towers", D2Tower * D2_MAX_TOWERS),
        ("projs", D2Projectile * D2_MAX_PROJ),
        ("runes", D2Rune * D2_MAX_RUNES),
        ("step_reward", ctypes.c_float * 2),
        ("raze_fx_x", ctypes.c_float * 2),
        ("raze_fx_y", ctypes.c_float * 2),
        ("raze_fx_timer", ctypes.c_float * 2),
    ]


assert ctypes.sizeof(D2Hero) == 176
assert ctypes.sizeof(D2Creep) == 48
assert ctypes.sizeof(D2Tower) == 48
assert ctypes.sizeof(D2Projectile) == 36
assert ctypes.sizeof(D2Rune) == 12
assert ctypes.sizeof(D2EnvState) == 8400


# ---------------------------------------------------------------------------
# Scripted Shadow Fiend bot (pure Python on full D2EnvState)
# ---------------------------------------------------------------------------
def _clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else hi if v > hi else v


def scripted_bot_action(env: D2EnvState, my_slot: int, opp_slot: int, tick: int) -> D2Action:
    me = env.heroes[my_slot]
    opp = env.heroes[opp_slot]
    act = D2Action(CMD_NOOP, 0.0, 0.0, 0)
    if me.alive == 0 or me.cast_windup > 0.01:
        return act
    dx = opp.x - me.x
    dy = opp.y - me.y
    dist = math.hypot(dx, dy)
    ndx, ndy = (dx / dist, dy / dist) if dist > 1e-3 else (1.0, 0.0)
    opp_ok = bool(opp.alive) and bool(opp.vis_mask & (1 << int(me.team)))

    # Items: survive
    if me.hp / max(me.max_hp, 1.0) < 0.40 and me.salve_timer <= 0.01 and me.items[0] > 0:
        return D2Action(CMD_USE_ITEM, 0.0, 0.0, ITEM_SALVE)
    if me.mp / max(me.max_mp, 1.0) < 0.18 and me.items[1] > 0:
        return D2Action(CMD_USE_ITEM, 0.0, 0.0, ITEM_MANGO)
    if me.hp / max(me.max_hp, 1.0) < 0.22 and me.items[2] > 0:
        return D2Action(CMD_USE_ITEM, 0.0, 0.0, ITEM_FAERIE)
    if me.items[5] > 0 and me.hp / max(me.max_hp, 1.0) < 0.55 and me.bottle_timer <= 0.01:
        return D2Action(CMD_USE_ITEM, 0.0, 0.0, ITEM_BOTTLE)

    # Buy simple consumables when rich and out
    if me.gold >= 110 and me.items[0] == 0 and (tick % 8 == 0):
        return D2Action(CMD_BUY_ITEM, 0.0, 0.0, 0)
    if me.gold >= 300 and me.items[5] == 0 and me.items[4] == 0 and (tick % 16 == 4):
        return D2Action(CMD_BUY_ITEM, 0.0, 0.0, 5)

    if opp_ok and dist < 1600.0:
        ehp = opp.hp / max(opp.max_hp, 1.0)
        # Requiem all-in
        if me.cd_r <= 0.01 and dist < 620.0 and (ehp < 0.55 or opp.raze_stacks >= 2):
            return D2Action(CMD_CAST_R, ndx, ndy, 0)
        # Raze when enemy in radius
        best_k = -1
        best_err = 1e9
        for k, rng in enumerate(SF_RAZE_RANGE):
            cd = (me.cd_q, me.cd_w, me.cd_e)[k]
            if cd <= 0.01 and dist <= rng + 80.0 and dist > rng * 0.25:
                err = abs(dist - rng)
                if err < best_err:
                    best_err = err
                    best_k = k
        if best_k >= 0:
            return D2Action(CMD_CAST_Q + best_k, ndx, ndy, 0)
        # Auto attack enemy hero in range
        if me.attack_cd <= 0.01 and me.attack_windup <= 0.01 and dist <= me.attack_range + 50.0:
            return D2Action(CMD_ATTACK_HERO, ndx, ndy, opp_slot)
        # Approximate spacing / chase
        ideal = 480.0 if (me.hp / max(me.max_hp, 1.0) >= opp.hp / max(opp.max_hp, 1.0)) else 640.0
        if dist > ideal + 60.0:
            return D2Action(CMD_MOVE, me.x + ndx * 400.0, me.y + ndy * 400.0, 0)
        if dist < ideal - 120.0:
            return D2Action(CMD_MOVE, me.x - ndx * 350.0, me.y - ndy * 350.0, 0)

    # Last hit / deny enemy/ally creeps
    best_i = -1
    best_score = 1e9
    for i in range(D2_MAX_CREEPS):
        c = env.creeps[i]
        if c.alive == 0:
            continue
        cd = math.hypot(c.x - me.x, c.y - me.y)
        if cd > 1200.0:
            continue
        frac = c.hp / max(c.max_hp, 1.0)
        enemy_creep = (c.team != me.team)
        if (enemy_creep and frac < 0.55) or ((not enemy_creep) and frac < 0.30):
            score = cd - (1.0 - frac) * 450.0
            if score < best_score:
                best_score = score
                best_i = i
    if best_i >= 0:
        c = env.creeps[best_i]
        cd = math.hypot(c.x - me.x, c.y - me.y)
        if cd <= me.attack_range + 40.0 and me.attack_cd <= 0.01 and me.attack_windup <= 0.01:
            return D2Action(CMD_ATTACK_CREEP, c.x, c.y, best_i)
        if cd > 60.0:
            mx, my = me.x + (c.x - me.x) / cd * 400.0, me.y + (c.y - me.y) / cd * 400.0
            return D2Action(CMD_MOVE, mx, my, 0)

    # Otherwise farm toward mid lane / river where the creeps meet
    # Mid lane runs along y = x; walk toward nearest enemy creep, else toward map center.
    nearest = None
    nd = 1e18
    for i in range(D2_MAX_CREEPS):
        c = env.creeps[i]
        if c.alive == 0 or c.team == me.team:
            continue
        cd = math.hypot(c.x - me.x, c.y - me.y)
        if cd < nd:
            nd = cd
            nearest = c
    if nearest is not None and nd > 120.0:
        return D2Action(CMD_MOVE, me.x + (nearest.x - me.x) / nd * 400.0, me.y + (nearest.y - me.y) / nd * 400.0, 0)
    # Walk to lane midpoint between towers / toward 0,0
    vx, vy = -me.x, -me.y
    n = math.hypot(vx, vy)
    if n > 80.0:
        return D2Action(CMD_MOVE, me.x + vx / n * 400.0, me.y + vy / n * 400.0, 0)
    return act


# ---------------------------------------------------------------------------
# Game session (thread-safe, 30 Hz simulation)
# ---------------------------------------------------------------------------
class GameSession:
    def __init__(self, lib_path: str, map_path: Optional[str], bot_mode: str = "scripted", seed: int = 42,
                 ppo_checkpoint: Optional[str] = None, spectator: bool = False,
                 mode: Optional[str] = None):
        self.lock = threading.RLock()
        self.lib = ctypes.CDLL(str(lib_path))
        self._bind()
        self.map = D2MapData()
        # Resolve map: explicit path > auto-detected build/dota_742.d2map > synthetic
        requested_map = str(map_path) if map_path else None
        if requested_map is None and DEFAULT_MAP.exists():
            requested_map = str(DEFAULT_MAP)
        self.map_path: Optional[str] = None
        self.map_source = "synthetic"
        loaded = False
        if requested_map:
            try:
                rc = self.lib.d2_load_map(str(requested_map).encode(), ctypes.byref(self.map))
            except Exception as exc:
                rc = -1
                print(f"[warn] d2_load_map({requested_map}) raised {exc}; using synthetic mid arena", flush=True)
            if rc == 0:
                loaded = True
                self.map_path = requested_map
                if map_path:
                    self.map_source = str(requested_map)
                else:
                    try:
                        self.map_source = "auto:" + str(DEFAULT_MAP.relative_to(REPO_ROOT))
                    except ValueError:
                        self.map_source = "auto:" + str(DEFAULT_MAP)
            else:
                print(f"[warn] d2_load_map({requested_map}) failed rc={rc}; using synthetic mid arena", flush=True)
        if not loaded:
            self.lib.d2_init_synthetic_mid_map(ctypes.byref(self.map))
            self.map_source = "synthetic"
        self.seed = seed
        self.batch = self.lib.d2_create_batch(1, 0, ctypes.byref(self.map), ctypes.c_uint32(seed))
        if not self.batch:
            raise RuntimeError("d2_create_batch failed")
        if hasattr(self.lib, "d2_set_auto_reset"):
            self.lib.d2_set_auto_reset.argtypes = [ctypes.c_void_p, ctypes.c_int]
            self.lib.d2_set_auto_reset.restype = None
            self.lib.d2_set_auto_reset(self.batch, 0)
        self.lib.d2_reset_batch(self.batch, None)
        self.bot_mode = bot_mode
        self.ppo_bot = None
        self.ppo_checkpoint = ppo_checkpoint
        if bot_mode == "ppo":
            self._try_load_ppo(ppo_checkpoint)
        if mode is None or mode not in ("human_vs_bot", "bot_vs_bot"):
            mode = "bot_vs_bot" if spectator else "human_vs_bot"
        self.mode = mode
        self.spectator = self.mode == "bot_vs_bot"
        self.human_persistent = D2Action(CMD_NOOP, 0.0, 0.0, 0)
        self.human_queued: Optional[D2Action] = None
        self.bot_action = D2Action(CMD_NOOP, 0.0, 0.0, 0)
        self.bot_action0 = D2Action(CMD_NOOP, 0.0, 0.0, 0)
        self.frame = 0
        self.recent_world: List[List[float]] = []  # recent raze indicators for UI interpolation
        self.match_id = 1
        self.round_over_at: Optional[float] = None
        self.running = True
        self._stop_event = threading.Event()
        # Telemetry: nominal 30 Hz until sufficient tick samples are collected
        self._tick_times: List[float] = []
        self._sim_hz = D2_TICK_HZ
        self._step_ms = 1000.0 / D2_TICK_HZ
        self._step_compute_ms = 0.0
        self._thread = threading.Thread(target=self._loop, daemon=True)
        self._thread.start()

    def _bind(self):
        L = self.lib
        L.d2_init_synthetic_mid_map.argtypes = [ctypes.POINTER(D2MapData)]
        L.d2_load_map.argtypes = [ctypes.c_char_p, ctypes.POINTER(D2MapData)]
        L.d2_load_map.restype = ctypes.c_int
        L.d2_create_batch.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.POINTER(D2MapData), ctypes.c_uint32]
        L.d2_create_batch.restype = ctypes.c_void_p
        L.d2_destroy_batch.argtypes = [ctypes.c_void_p]
        L.d2_reset_batch.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint8)]
        L.d2_step_batch.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int]
        L.d2_get_env_ptr.argtypes = [ctypes.c_void_p, ctypes.c_int]
        L.d2_get_env_ptr.restype = ctypes.POINTER(D2EnvState)
        L.d2_get_obs_ptr.argtypes = [ctypes.c_void_p]
        L.d2_get_obs_ptr.restype = ctypes.c_void_p
        L.d2_get_done_ptr.argtypes = [ctypes.c_void_p]
        L.d2_get_done_ptr.restype = ctypes.c_void_p

    def _try_load_ppo(self, ckpt_path: Optional[str]) -> bool:
        try:
            import torch  # optional heavy dep
            import sys
            sys.path.insert(0, str(REPO_ROOT / "rl"))
            import numpy as np
            import env_wrapper as ew
            import train_ppo_sf as trainer
        except Exception as exc:
            print(f"[ppo] unavailable ({exc}); falling back to scripted bot")
            self.bot_mode = "scripted"
            return False
        path = Path(ckpt_path) if ckpt_path else REPO_ROOT / "checkpoints" / "dota2c_sf_ppo_best.pt"
        if not path.exists():
            print(f"[ppo] checkpoint not found: {path}; falling back to scripted bot")
            self.bot_mode = "scripted"
            return False
        try:
            ckpt = torch.load(str(path), map_location="cpu", weights_only=False)
            kwargs = ckpt.get("model_kwargs", {"obs_dim": D2_OBS_DIM, "hidden": 512, "blocks": 2})
            model = trainer.ActorCriticSF(**kwargs)
            model.load_state_dict(ckpt["model_state_dict"])
            model.eval()
            self.ppo_bot = {"torch": torch, "np": np, "ew": ew, "trainer": trainer, "model": model, "path": str(path)}
            print(f"[ppo] loaded checkpoint {path} (update {ckpt.get('update')}, eval_wr={ckpt.get('eval_winrate')})")
            return True
        except Exception as exc:
            print(f"[ppo] failed to load {path}: {exc}; falling back to scripted bot")
            self.bot_mode = "scripted"
            return False

    def _ppo_action(self, env_ptr) -> D2Action:
        info = self.ppo_bot
        torch, np, ew, trainer, model = info["torch"], info["np"], info["ew"], info["trainer"], info["model"]
        obs_ptr = self.lib.d2_get_obs_ptr(self.batch)
        obs_np = np.ctypeslib.as_array(ctypes.cast(obs_ptr, ctypes.POINTER(ctypes.c_float)), shape=(1 * 2 * D2_OBS_DIM,)).reshape(1, 2, D2_OBS_DIM)
        # Agent 1 (Dire) obs is slot 1 of the 1v1 layout; mirror self/enemy roles via policy
        with torch.no_grad():
            obs_t = torch.from_numpy(obs_np.astype(np.float32))
            # The network was trained with agent0-perspective features; use Dire obs
            # (its self block is Dire hero, enemy block is Radiant) directly.
            act = model.act(obs_t[:, 1:2, :], deterministic=True)
            cmd, aim, tgt = trainer.policy_outputs_to_env_tuple(act, torch.device("cpu"), agent_count=1)
            c = int(cmd[0, 0].item())
            d = aim[0, 0].numpy()
            t = int(tgt[0, 0].item())
        if c == CMD_ATTACK_HERO:
            t = 0
        if c == CMD_MOVE:
            me = env_ptr.contents.heroes[5]
            return D2Action(c, float(me.x + d[0] * 400.0), float(me.y + d[1] * 400.0), t)
        if c in (CMD_CAST_Q, CMD_CAST_W, CMD_CAST_E, CMD_CAST_R):
            return D2Action(c, float(d[0]), float(d[1]), t)
        return D2Action(c, float(d[0]), float(d[1]), t)

    def _loop(self):
        period = 1.0 / D2_TICK_HZ
        next_t = time.perf_counter()
        actions = (D2Action * 2)()
        while self.running and not self._stop_event.is_set():
            next_t += period
            now = time.perf_counter()
            if next_t < now - 0.25:
                next_t = now  # resync after stall
            t0 = time.perf_counter()
            try:
                self._tick(actions)
            except Exception as exc:
                print(f"[tick error] {exc}", flush=True)
                time.sleep(0.1)
            compute_ms = (time.perf_counter() - t0) * 1000.0
            done_t = time.perf_counter()
            with self.lock:
                self._step_compute_ms = (0.85 * self._step_compute_ms + 0.15 * compute_ms) if self._step_compute_ms > 0 else compute_ms
                self._tick_times.append(done_t)
                if len(self._tick_times) > 31:
                    del self._tick_times[: len(self._tick_times) - 31]
                if len(self._tick_times) >= 2:
                    span = self._tick_times[-1] - self._tick_times[0]
                    if span > 1e-6:
                        avg_dt = span / (len(self._tick_times) - 1)
                        self._step_ms = avg_dt * 1000.0
                        self._sim_hz = 1.0 / avg_dt
            sleep_for = next_t - time.perf_counter()
            if sleep_for > 0:
                self._stop_event.wait(sleep_for)

    def _tick(self, actions):
        with self.lock:
            if self.batch is None:
                return
            env_ptr = self.lib.d2_get_env_ptr(self.batch, 0)
            env: D2EnvState = env_ptr.contents
            done_ptr = self.lib.d2_get_done_ptr(self.batch)
            done = bool(done_ptr and ctypes.cast(done_ptr, ctypes.POINTER(ctypes.c_uint8))[0])
            winner = env.winner
            if done or winner >= 0:
                if self.round_over_at is None:
                    self.round_over_at = time.perf_counter()
                elif time.perf_counter() - self.round_over_at > 3.5:
                    self._reset_locked()
                return  # freeze terminal state for display
            # Bots decide at 7.5 Hz (every D2_ACTION_REPEAT ticks)
            if env.tick % D2_ACTION_REPEAT == 0:
                if self.mode == "bot_vs_bot":
                    # Spectator: two live AI SF bots duel (Radiant scripted; Dire scripted or PPO)
                    self.bot_action0 = scripted_bot_action(env, 0, 5, env.tick)
                    if self.bot_mode == "ppo" and self.ppo_bot is not None:
                        try:
                            self.bot_action = self._ppo_action(env_ptr)
                        except Exception as exc:
                            print(f"[ppo action error] {exc}; using scripted fallback", flush=True)
                            self.bot_action = scripted_bot_action(env, 5, 0, env.tick)
                    else:
                        self.bot_action = scripted_bot_action(env, 5, 0, env.tick)
                else:
                    self.bot_action0 = D2Action(CMD_NOOP, 0.0, 0.0, 0)
                    if self.bot_mode == "none":
                        self.bot_action = D2Action(CMD_NOOP, 0.0, 0.0, 0)
                    elif self.bot_mode == "ppo" and self.ppo_bot is not None:
                        try:
                            self.bot_action = self._ppo_action(env_ptr)
                        except Exception as exc:
                            print(f"[ppo action error] {exc}; using scripted fallback", flush=True)
                            self.bot_action = scripted_bot_action(env, 5, 0, env.tick)
                    else:
                        self.bot_action = scripted_bot_action(env, 5, 0, env.tick)
            if self.mode == "bot_vs_bot":
                ha = self.bot_action0
            else:
                # Human action (suppress persistent move/attack while a cast point is running)
                if self.human_queued is not None:
                    ha = self.human_queued
                    self.human_queued = None
                elif env.heroes[0].cast_windup > 0.01:
                    ha = D2Action(CMD_NOOP, 0.0, 0.0, 0)
                else:
                    ha = self.human_persistent
            # Shadowraze aims along the hero's facing yaw; apply cast aim direction
            # from the action's (tx, ty) vector before the cast action is consumed.
            for slot, act in ((0, ha), (5, self.bot_action)):
                if act.cmd in (CMD_CAST_Q, CMD_CAST_W, CMD_CAST_E) and (act.tx * act.tx + act.ty * act.ty) > 1e-4:
                    if env.heroes[slot].alive and env.heroes[slot].cast_windup <= 0.01:
                        env.heroes[slot].yaw = math.atan2(act.ty, act.tx)
            actions[0] = ha
            actions[1] = self.bot_action
            self.lib.d2_step_batch(self.batch, ctypes.cast(actions, ctypes.c_void_p), 1)
            self.frame += 1

    def _reset_locked(self):
        self.lib.d2_reset_batch(self.batch, None)
        self.human_persistent = D2Action(CMD_NOOP, 0.0, 0.0, 0)
        self.human_queued = None
        self.bot_action = D2Action(CMD_NOOP, 0.0, 0.0, 0)
        self.bot_action0 = D2Action(CMD_NOOP, 0.0, 0.0, 0)
        self.round_over_at = None
        self.match_id += 1

    # -- public API --------------------------------------------------------
    def reset(self):
        with self.lock:
            self._reset_locked()
        return {"ok": True}

    def set_action(self, payload: Dict[str, Any]):
        try:
            cmd = int(payload.get("cmd", 0))
            tx = float(payload.get("tx", 0.0))
            ty = float(payload.get("ty", 0.0))
            tgt = int(payload.get("target_idx", 0))
        except Exception:
            return {"ok": False, "error": "bad action"}
        cmd = max(0, min(11, cmd))
        a = D2Action(cmd, tx, ty, tgt)
        with self.lock:
            if cmd in (CMD_MOVE, CMD_ATTACK_HERO, CMD_ATTACK_CREEP, CMD_ATTACK_TOWER):
                self.human_persistent = a
                self.human_queued = None
            elif cmd == CMD_STOP:
                self.human_persistent = D2Action(CMD_NOOP, 0.0, 0.0, 0)
                self.human_queued = a
            else:
                # one-shot: casts, items, buy; keep existing move/attack after
                self.human_queued = a
        return {"ok": True}

    def set_bot(self, mode: str):
        if mode not in ("scripted", "ppo", "none"):
            return {"ok": False, "error": "unknown bot mode"}
        with self.lock:
            if mode == "ppo" and self.ppo_bot is None:
                if not self._try_load_ppo(self.ppo_checkpoint):
                    return {"ok": False, "error": "PPO checkpoint unavailable (install torch + checkpoint)"}
            self.bot_mode = mode
        return {"ok": True, "bot_mode": mode}

    def set_mode(self, mode: Optional[str] = None):
        """Toggle between human_vs_bot (play) and bot_vs_bot (spectator)."""
        with self.lock:
            if mode is None or str(mode).strip() == "":
                mode = "human_vs_bot" if self.mode == "bot_vs_bot" else "bot_vs_bot"
            else:
                m = str(mode).strip().lower()
                if m in ("spectator", "watch", "bot_vs_bot", "bot-vs-bot", "botvsbot"):
                    mode = "bot_vs_bot"
                elif m in ("play", "human_vs_bot", "human-vs-bot", "humanvsbot", "play_vs_bot"):
                    mode = "human_vs_bot"
                else:
                    return {"ok": False, "error": "unknown mode (expected human_vs_bot or bot_vs_bot)"}
            self.mode = mode
            self.spectator = mode == "bot_vs_bot"
            self.human_persistent = D2Action(CMD_NOOP, 0.0, 0.0, 0)
            self.human_queued = None
            self.bot_action0 = D2Action(CMD_NOOP, 0.0, 0.0, 0)
        return {"ok": True, "mode": mode, "spectator": self.spectator, "bot_mode": self.bot_mode}

    def bot_mode_json(self) -> Dict[str, Any]:
        with self.lock:
            return {
                "ok": True,
                "mode": self.mode,
                "spectator": self.spectator,
                "bot_mode": self.bot_mode,
                "types": ["human_vs_bot", "bot_vs_bot"],
            }

    def stop(self, timeout: float = 2.0):
        self.running = False
        self._stop_event.set()
        t = getattr(self, "_thread", None)
        if t is not None and t is not threading.current_thread():
            t.join(timeout=timeout)
        with self.lock:
            batch = getattr(self, "batch", None)
            if batch:
                self.batch = None
                try:
                    self.lib.d2_destroy_batch(batch)
                except Exception:
                    pass

    def map_json(self) -> Dict[str, Any]:
        m = self.map
        walk = bytes(m.walk_grid)
        elev = bytes(m.elev_grid)
        nt = min(int(m.num_trees), D2_MAX_TREES)
        trees_x = [round(float(m.tree_x[i]), 1) for i in range(nt)]
        trees_y = [round(float(m.tree_y[i]), 1) for i in range(nt)]
        return {
            "map_source": self.map_source,
            "nav_size": D2_NAV_SIZE,
            "map_half": D2_MAP_HALF,
            "walk_b64": base64.b64encode(walk).decode("ascii"),
            "elev_b64": base64.b64encode(elev).decode("ascii"),
            "trees_x": trees_x,
            "trees_y": trees_y,
            "landmarks": {
                "rad_fountain": [m.rad_fountain_x, m.rad_fountain_y],
                "dire_fountain": [m.dire_fountain_x, m.dire_fountain_y],
                "rad_mid_t1": [m.rad_mid_t1_x, m.rad_mid_t1_y],
                "dire_mid_t1": [m.dire_mid_t1_x, m.dire_mid_t1_y],
                "rune_top": [m.rune_top_x, m.rune_top_y],
                "rune_bot": [m.rune_bot_x, m.rune_bot_y],
            },
        }

    def state_json(self) -> Dict[str, Any]:
        with self.lock:
            ptr = self.lib.d2_get_env_ptr(self.batch, 0)
            if not ptr:
                return {"ok": False, "error": "no env state"}
            env: D2EnvState = ptr.contents
            heroes = []
            for i in range(D2_MAX_HEROES):
                h = env.heroes[i]
                if i not in (0, 5) and h.alive == 0 and h.max_hp <= 0:
                    continue
                heroes.append({
                    "slot": i, "x": h.x, "y": h.y, "z": h.z, "yaw": h.yaw,
                    "hp": h.hp, "max_hp": h.max_hp, "mp": h.mp, "max_mp": h.max_mp,
                    "alive": h.alive, "team": h.team, "vis_mask": h.vis_mask,
                    "level": h.level, "souls": h.souls, "gold": h.gold, "xp": h.xp,
                    "cs": h.cs, "denies": h.denies, "kills": h.kills, "deaths": h.deaths,
                    "raze_stacks": h.raze_stacks, "raze_stack_timer": h.raze_stack_timer,
                    "cd_q": h.cd_q, "cd_w": h.cd_w, "cd_e": h.cd_e, "cd_r": h.cd_r,
                    "attack_cd": h.attack_cd, "attack_windup": h.attack_windup,
                    "attack_range": h.attack_range, "attack_target_kind": h.attack_target_kind,
                    "attack_target_idx": h.attack_target_idx,
                    "cast_windup": h.cast_windup, "cast_ability": h.cast_ability,
                    "respawn_timer": h.respawn_timer, "salve_timer": h.salve_timer,
                    "bottle_timer": h.bottle_timer, "items": list(h.items),
                    "moving": h.moving, "move_tx": h.move_tx, "move_ty": h.move_ty,
                    "base_dmg": h.base_dmg, "move_speed": h.move_speed,
                })
            creeps = []
            for i in range(D2_MAX_CREEPS):
                c = env.creeps[i]
                if c.alive == 0 and c.max_hp <= 0:
                    continue
                creeps.append({
                    "idx": i, "x": c.x, "y": c.y, "hp": c.hp, "max_hp": c.max_hp,
                    "team": c.team, "alive": c.alive, "ranged": c.is_ranged,
                    "vis_mask": c.vis_mask, "aggro_hero": c.aggro_hero,
                })
            towers = []
            for i in range(D2_MAX_TOWERS):
                t = env.towers[i]
                if t.max_hp <= 0:
                    continue
                towers.append({
                    "idx": i, "x": t.x, "y": t.y, "hp": t.hp, "max_hp": t.max_hp,
                    "team": t.team, "alive": t.alive, "tier": t.tier,
                    "attack_range": t.attack_range,
                    "target_kind": t.target_kind, "target_idx": t.target_idx,
                })
            projs = []
            for i in range(D2_MAX_PROJ):
                p = env.projs[i]
                if p.active == 0:
                    continue
                projs.append({
                    "x": p.x, "y": p.y, "team": p.team, "speed": p.speed,
                    "src_kind": p.src_kind, "src_idx": p.src_idx,
                    "dst_kind": p.dst_kind, "dst_idx": p.dst_idx,
                    "is_deny": p.is_deny, "miss": p.highground_miss,
                })
            runes = []
            for i in range(D2_MAX_RUNES):
                r = env.runes[i]
                if r.active == 0:
                    continue
                runes.append({"x": r.x, "y": r.y, "type": r.rune_type})
            return {
                "ok": True,
                "tick": env.tick, "game_time": env.game_time, "winner": env.winner,
                "next_wave_tick": env.next_wave_tick,
                "match_id": self.match_id,
                "mode": self.mode,
                "spectator": self.spectator,
                "bot_mode": self.bot_mode,
                "map_source": self.map_source,
                "sim_hz": round(self._sim_hz, 3),
                "step_ms": round(self._step_ms, 3),
                "step_compute_ms": round(self._step_compute_ms, 4),
                "target_hz": D2_TICK_HZ,
                "heroes": heroes, "creeps": creeps, "towers": towers,
                "projs": projs, "runes": runes,
                "raze_fx": [
                    {"x": env.raze_fx_x[k], "y": env.raze_fx_y[k], "t": env.raze_fx_timer[k]}
                    for k in range(2)
                ],
                "step_reward": [env.step_reward[0], env.step_reward[1]],
            }


SESSION: Optional[GameSession] = None


class QuietThreadingHTTPServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def handle_error(self, request, client_address):
        exc = sys.exc_info()[1]
        if isinstance(exc, (BrokenPipeError, ConnectionResetError, TimeoutError)):
            return
        print(f"[http error] {exc}", flush=True)


class Handler(BaseHTTPRequestHandler):
    server_version = "dota2c-play/1.0"

    def log_message(self, fmt, *args):  # quieter logs
        pass

    def _write(self, data: bytes):
        try:
            self.wfile.write(data)
        except (BrokenPipeError, ConnectionResetError, TimeoutError, OSError):
            pass

    def _send_json(self, obj: Any, code: int = 200):
        try:
            body = json.dumps(obj, separators=(",", ":")).encode()
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self._write(body)
        except (BrokenPipeError, ConnectionResetError, TimeoutError, OSError):
            pass

    def _send_file(self, path: Path, ctype: str):
        try:
            data = path.read_bytes()
        except OSError:
            self._send_json({"ok": False, "error": "not found"}, 404)
            return
        try:
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Cache-Control", "no-store")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self._write(data)
        except (BrokenPipeError, ConnectionResetError, TimeoutError, OSError):
            pass

    def _read_json(self) -> Dict[str, Any]:
        try:
            n = int(self.headers.get("Content-Length", "0") or "0")
            if n <= 0 or n > 1_000_000:
                return {}
            raw = self.rfile.read(n)
            obj = json.loads(raw.decode("utf-8"))
            return obj if isinstance(obj, dict) else {}
        except Exception:
            return {}

    def _require_session(self) -> bool:
        if SESSION is None:
            self._send_json({"ok": False, "error": "session not ready"}, 503)
            return False
        return True

    def _do_get(self):
        path = self.path.split("?", 1)[0]
        if path in ("/", "/index.html"):
            return self._send_file(WEB_DIR / "index.html", "text/html; charset=utf-8")
        if not self._require_session():
            return
        if path == "/api/state":
            return self._send_json(SESSION.state_json())
        if path == "/api/map":
            return self._send_json(SESSION.map_json())
        if path == "/api/bot_mode":
            return self._send_json(SESSION.bot_mode_json())
        if path == "/api/health":
            return self._send_json({
                "ok": True,
                "mode": SESSION.mode,
                "spectator": SESSION.spectator,
                "bot_mode": SESSION.bot_mode,
                "ppo_available": SESSION.ppo_bot is not None,
                "map_source": SESSION.map_source,
                "sim_hz": round(SESSION._sim_hz, 3),
                "step_ms": round(SESSION._step_ms, 3),
            })
        return self._send_json({"ok": False, "error": "not found"}, 404)

    def do_GET(self):
        try:
            self._do_get()
        except Exception as exc:
            self._send_json({"ok": False, "error": f"internal error: {type(exc).__name__}"}, 500)

    def _do_post(self):
        path = self.path.split("?", 1)[0]
        payload = self._read_json()
        if not self._require_session():
            return
        if path == "/api/action":
            return self._send_json(SESSION.set_action(payload))
        if path == "/api/reset":
            return self._send_json(SESSION.reset())
        if path == "/api/bot":
            return self._send_json(SESSION.set_bot(str(payload.get("mode", "scripted"))))
        if path == "/api/bot_mode":
            if "mode" in payload:
                target = payload.get("mode")
            elif "spectator" in payload:
                target = "bot_vs_bot" if bool(payload.get("spectator")) else "human_vs_bot"
            else:
                target = None
            return self._send_json(SESSION.set_mode(target))
        return self._send_json({"ok": False, "error": "not found"}, 404)

    def do_POST(self):
        try:
            self._do_post()
        except Exception as exc:
            self._send_json({"ok": False, "error": f"internal error: {type(exc).__name__}"}, 500)

    def _method_not_allowed(self):
        self._send_json({"ok": False, "error": "method not allowed"}, 405)

    do_PUT = _method_not_allowed
    do_DELETE = _method_not_allowed
    do_PATCH = _method_not_allowed
    do_OPTIONS = _method_not_allowed
    do_HEAD = _method_not_allowed


def main():
    global SESSION
    ap = argparse.ArgumentParser(description="dota2.c playable 2D browser server")
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8765)
    ap.add_argument("--lib", default=str(DEFAULT_LIB))
    ap.add_argument("--map", default=None,
                    help="optional .d2map binary (default: auto-detect build/dota_742.d2map, else synthetic mid arena)")
    ap.add_argument("--bot", choices=["scripted", "ppo", "none"], default="scripted")
    ap.add_argument("--spectator", action="store_true", help="start in bot_vs_bot spectator mode")
    ap.add_argument("--ppo-checkpoint", default=None)
    ap.add_argument("--seed", type=int, default=42)
    args = ap.parse_args()

    if not Path(args.lib).exists():
        raise SystemExit(f"Library not found: {args.lib}. Build it with `make cpu`.")
    SESSION = GameSession(
        args.lib, args.map, bot_mode=args.bot, seed=args.seed,
        ppo_checkpoint=args.ppo_checkpoint, spectator=args.spectator,
    )
    srv = QuietThreadingHTTPServer((args.host, args.port), Handler)
    shutting_down = {"flag": False}

    def _handle_signal(signum, frame):
        if shutting_down["flag"]:
            return
        shutting_down["flag"] = True
        # shutdown() must run outside the serve_forever thread
        threading.Thread(target=srv.shutdown, daemon=True).start()

    try:
        signal.signal(signal.SIGINT, _handle_signal)
        signal.signal(signal.SIGTERM, _handle_signal)
    except Exception:
        pass

    print(
        f"[dota2.c] playable client -> http://{args.host}:{args.port}/  "
        f"(lib={args.lib}, bot={SESSION.bot_mode}, mode={SESSION.mode}, map={SESSION.map_source})",
        flush=True,
    )
    try:
        srv.serve_forever(poll_interval=0.2)
    except KeyboardInterrupt:
        pass
    finally:
        shutting_down["flag"] = True
        try:
            srv.server_close()
        except Exception:
            pass
        SESSION.stop()
        print("[dota2.c] server stopped cleanly", flush=True)


if __name__ == "__main__":
    main()
