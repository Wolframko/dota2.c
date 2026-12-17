#!/usr/bin/env python3
"""Export an OpenAI Five parity Behavioral Cloning (BC) dataset from .d2rep traces.

Replays one or more 30 Hz ``.d2rep`` v1 traces through ``libdota2_cpu.so``
(``D2_MODE_5V5``) using the shared snapshot loader from
``src/tools/verify_replay_parity.py``.  At every agent decision step
(default ``--action-repeat 4`` = 7.5 Hz, OpenAI Five parity, configurable):

* Loads the exact ground-truth tick snapshot into the engine environment.
* Reads the exact simulator observation ``obs[t, agent, D2_OBS_DIM]`` from
  ``d2_get_obs_ptr`` (including true per-team fog-of-war masking computed by
  ``d2_sim_build_obs``).
* Collects every ``OrderRecord`` in the 4-tick decision window and maps it to
  a simulator ``D2Action`` via ``OrderMapper``, prioritizing
  ``CAST_* > ATTACK_* > STOP > MOVE > NOOP`` (latest order wins inside the
  winning priority tier).
* Stores the BC action targets ``(cmd, aim_bin_8, aim_dx, aim_dy, target_idx,
  raw_tx, raw_ty)`` matching ``ActorCriticSF``'s factored heads
  (``rl/train_ppo_sf.py``), plus ``has_order``, ``alive``, ``hero_id``,
  ``team``, ``game_time`` and ``value_target`` (normalized future team
  net-worth + XP + tower advantage).

Output is a compressed ``.npz`` ready for PyTorch BC pretraining.

Example:
    python3 rl/export_bc_dataset.py \
      --trace build/replays/9145684445_laning_30hz.d2rep \
      --lib build/libdota2_cpu.so --map build/dota_742.d2map \
      --out /tmp/a4_bc_9145684445.npz
"""

from __future__ import annotations

import argparse
import ctypes
import json
import math
import sys
import time
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT / "src" / "tools"))
sys.path.insert(0, str(REPO_ROOT / "rl"))

import verify_replay_parity as vp  # noqa: E402

try:
    import env_wrapper as ew
    AIM_DIRS = np.asarray(ew.AIM_DIRS, dtype=np.float32)
    NUM_AIM_DIRS = int(ew.NUM_AIM_DIRS)
except Exception:  # pragma: no cover - fallback matching env_wrapper.AIM_DIRS
    AIM_DIRS = np.array(
        [
            [0.0, 1.0], [1.0, 0.0], [0.0, -1.0], [-1.0, 0.0],
            [0.70710678, 0.70710678], [0.70710678, -0.70710678],
            [-0.70710678, -0.70710678], [-0.70710678, 0.70710678],
        ],
        dtype=np.float32,
    )
    NUM_AIM_DIRS = 8

DEFAULT_TRACE = REPO_ROOT / "build" / "replays" / "9145684445_laning_30hz.d2rep"
DEFAULT_LIB = REPO_ROOT / "build" / "libdota2_cpu.so"
DEFAULT_MAP = REPO_ROOT / "build" / "dota_742.d2map"
DEFAULT_OUT = REPO_ROOT / "build" / "replays" / "bc_dataset.npz"

# Ground-truth action priority tiers (lower number = higher priority).
# CAST_* > ATTACK_* > STOP > MOVE > NOOP.
TIER_CAST = 0
TIER_ATTACK = 1
TIER_STOP = 2
TIER_MOVE = 3

ORDERS_CAST = {
    vp.DOTA_UNIT_ORDER_CAST_POSITION,
    vp.DOTA_UNIT_ORDER_CAST_TARGET,
    vp.DOTA_UNIT_ORDER_CAST_TARGET_TREE,
    vp.DOTA_UNIT_ORDER_CAST_NO_TARGET,
    vp.DOTA_UNIT_ORDER_CAST_TOGGLE,
    vp.DOTA_UNIT_ORDER_CAST_TOGGLE_AUTO,
}
ORDERS_ATTACK = {
    vp.DOTA_UNIT_ORDER_ATTACK_MOVE,
    vp.DOTA_UNIT_ORDER_ATTACK_TARGET,
}
ORDERS_STOP = {
    vp.DOTA_UNIT_ORDER_HOLD_POSITION,
    vp.DOTA_UNIT_ORDER_STOP,
}
ORDERS_MOVE = {
    vp.DOTA_UNIT_ORDER_MOVE_TO_POSITION,
    vp.DOTA_UNIT_ORDER_MOVE_TO_TARGET,
}

VALUE_TARGET_FORMULA = (
    "team_adv = (d_net_worth / 1000.0) + 0.5 * (d_xp / 1000.0) "
    "+ 2.0 * d_towers_alive; value_team = tanh(team_adv / 10.0); "
    "Radiant=+value_team, Dire=-value_team evaluated at t+horizon"
)


def _order_tier(order_type: int) -> Optional[int]:
    if order_type in ORDERS_CAST:
        return TIER_CAST
    if order_type in ORDERS_ATTACK:
        return TIER_ATTACK
    if order_type in ORDERS_STOP:
        return TIER_STOP
    if order_type in ORDERS_MOVE:
        return TIER_MOVE
    return None


def _unit_dir(dx: float, dy: float) -> Tuple[float, float, int]:
    d = math.hypot(dx, dy)
    if not (math.isfinite(dx) and math.isfinite(dy)) or d < 1e-6:
        return 0.0, 0.0, 0
    ux, uy = dx / d, dy / d
    dots = AIM_DIRS[:, 0] * ux + AIM_DIRS[:, 1] * uy
    bin_idx = int(np.argmax(dots)) % NUM_AIM_DIRS
    return float(ux), float(uy), bin_idx


def _compute_value_targets(
    trace: vp.D2RepTrace,
    decision_indices: Sequence[int],
    horizon_sec: float,
    tick_rate: float,
) -> np.ndarray:
    """Normalized future team net-worth + XP + tower advantage [T, 10]."""
    n = trace.num_ticks
    horizon_ticks = max(1, int(round(float(horizon_sec) * float(tick_rate))))
    hero_nw = trace.heroes["net_worth"].astype(np.float64)  # [n, 10]
    hero_xp = trace.heroes["xp"].astype(np.float64)
    tower_alive = trace.towers["alive"].astype(np.float64)  # [n, 24]
    teams = np.asarray(trace.hero_teams, dtype=np.int32)  # 0=Radiant, 1=Dire
    mask0 = teams == 0
    mask1 = teams == 1
    tw0 = tower_alive[:, :12].sum(axis=1)
    tw1 = tower_alive[:, 12:24].sum(axis=1)

    out = np.zeros((len(decision_indices), vp.D2_MAX_HEROES), dtype=np.float32)
    for row, idx in enumerate(decision_indices):
        fi = min(n - 1, int(idx) + horizon_ticks)
        d_nw = hero_nw[fi, mask0].sum() - hero_nw[fi, mask1].sum()
        d_xp = hero_xp[fi, mask0].sum() - hero_xp[fi, mask1].sum()
        d_tw = tw0[fi] - tw1[fi]
        adv = (d_nw / 1000.0) + 0.5 * (d_xp / 1000.0) + 2.0 * d_tw
        val0 = math.tanh(adv / 10.0)
        for s in range(vp.D2_MAX_HEROES):
            out[row, s] = val0 if teams[s] == 0 else -val0
    return out


def _collect_window_actions(
    trace: vp.D2RepTrace,
    engine: vp.ParityEngine,
    mapper: vp.OrderMapper,
    env: vp.D2EnvState,
    decision_idx: int,
    action_repeat: int,
    creep_map: Dict[int, int],
) -> Tuple[Dict[int, Tuple[Tuple[int, float, float, int], int, int]], int]:
    """Pick the winning mapped action per slot over [idx, idx+action_repeat).

    Returns slot -> (action_tuple, order_type, window_tick_offset) and the
    number of orders inspected in the window.
    """
    n = trace.num_ticks
    best: Dict[int, Tuple[Tuple[int, float, float, int], int, int]] = {}
    best_tier: Dict[int, int] = {}
    inspected = 0
    for off in range(int(action_repeat)):
        j = decision_idx + off
        if j >= n:
            break
        tick_rec_j = trace.tick_at(j)
        orders_j = tick_rec_j.orders
        if len(orders_j) == 0:
            continue
        for o in orders_j:
            inspected += 1
            slot = int(o["slot"])
            if slot < 0 or slot >= vp.D2_MAX_HEROES:
                continue
            tier = _order_tier(int(o["order_type"]))
            if tier is None:
                continue
            if int(o["queue"]):
                continue
            act, ot = mapper.map_order(o, tick_rec_j, env, creep_map, count=False)
            if act is None:
                continue
            prev_tier = best_tier.get(slot)
            # Highest priority tier wins; latest order wins inside a tier.
            if prev_tier is None or tier <= prev_tier:
                best[slot] = (act, int(ot), off)
                best_tier[slot] = tier
    return best, inspected


def _extract_action_fields(
    trace: vp.D2RepTrace,
    tick_rec: vp.TickRecordView,
    env: vp.D2EnvState,
    slot: int,
    chosen: Optional[Tuple[Tuple[int, float, float, int], int, int]],
) -> Tuple[int, int, float, float, int, float, float, bool]:
    """Convert a mapped D2Action tuple into BC target fields for one slot."""
    if chosen is None:
        return 0, 0, 0.0, 0.0, 0, 0.0, 0.0, False
    act, order_type, _off = chosen
    cmd = int(act[0])
    raw_tx = float(act[1])
    raw_ty = float(act[2])
    target_idx = int(act[3])
    hx = float(tick_rec.heroes[slot]["x"])
    hy = float(tick_rec.heroes[slot]["y"])

    tx, ty = raw_tx, raw_ty
    if cmd in (vp.D2_CMD_ATTACK_HERO, vp.D2_CMD_ATTACK_CREEP, vp.D2_CMD_ATTACK_TOWER,
               vp.D2_CMD_ATTACK_ROSHAN):
        # Mapped attack actions carry no coordinates; aim at the target.
        if vp.D2_CMD_ATTACK_HERO == cmd and 0 <= target_idx < vp.D2_MAX_HEROES:
            tx = float(tick_rec.heroes[target_idx]["x"])
            ty = float(tick_rec.heroes[target_idx]["y"])
        elif vp.D2_CMD_ATTACK_CREEP == cmd and 0 <= target_idx < vp.D2_MAX_CREEPS:
            c = env.creeps[target_idx]
            if int(c.alive):
                tx, ty = float(c.x), float(c.y)
            else:
                tx, ty = hx, hy
        elif vp.D2_CMD_ATTACK_TOWER == cmd and 0 <= target_idx < vp.D2_MAX_TOWERS:
            tw = env.towers[target_idx]
            tx, ty = float(tw.x), float(tw.y)
        elif vp.D2_CMD_ATTACK_ROSHAN == cmd:
            tx, ty = float(env.roshan.x), float(env.roshan.y)
        else:
            tx, ty = hx, hy
    elif cmd in (vp.D2_CMD_CAST_Q, vp.D2_CMD_CAST_W, vp.D2_CMD_CAST_E, vp.D2_CMD_CAST_R):
        # No-target casts are anchored to the caster; keep aim zeroed for them.
        if order_type == vp.DOTA_UNIT_ORDER_CAST_NO_TARGET:
            tx, ty = hx, hy
        elif math.hypot(tx - hx, ty - hy) < 1e-3 and 0 <= target_idx < vp.D2_MAX_HEROES:
            tx = float(tick_rec.heroes[target_idx]["x"])
            ty = float(tick_rec.heroes[target_idx]["y"])

    aim_dx, aim_dy, aim_bin = _unit_dir(tx - hx, ty - hy)
    return cmd, aim_bin, aim_dx, aim_dy, target_idx, raw_tx, raw_ty, True


def export_bc_from_trace(
    trace: vp.D2RepTrace,
    *,
    lib_path: Path,
    map_path: Path,
    action_repeat: int,
    value_horizon_sec: float,
    dtype: np.dtype,
    min_time_sec: Optional[float] = None,
    max_time_sec: Optional[float] = None,
    max_steps: Optional[int] = None,
    verbose: bool = True,
) -> Dict[str, Any]:
    """Replay one trace and return per-decision-step BC dataset arrays."""
    t0 = time.perf_counter()
    engine = vp.ParityEngine(trace, lib_path, map_path)
    engine.lib.d2_get_obs_ptr.argtypes = [ctypes.c_void_p]
    engine.lib.d2_get_obs_ptr.restype = ctypes.c_void_p
    agents = int(engine.lib.d2_batch_agents_per_env(engine.batch))
    if agents != vp.D2_MAX_HEROES:
        engine.destroy()
        raise RuntimeError(f"D2_MODE_5V5 agents_per_env={agents}, expected {vp.D2_MAX_HEROES}")
    obs_ptr = engine.lib.d2_get_obs_ptr(engine.batch)
    if not obs_ptr:
        engine.destroy()
        raise RuntimeError("d2_get_obs_ptr returned NULL")
    obs_view = np.ctypeslib.as_array(
        ctypes.cast(obs_ptr, ctypes.POINTER(ctypes.c_float)),
        shape=(agents * vp.D2_OBS_DIM,),
    ).reshape(agents, vp.D2_OBS_DIM)

    mapper = vp.OrderMapper(trace)
    n = trace.num_ticks
    start_idx = 0
    end_idx = n - 1  # need tick idx at least
    if min_time_sec is not None:
        start_idx = int(np.searchsorted(
            trace.ticks["game_time_sec"], float(min_time_sec), side="left"
        ))
    if max_time_sec is not None:
        end_idx = int(np.searchsorted(
            trace.ticks["game_time_sec"], float(max_time_sec), side="right"
        ))
        end_idx = min(end_idx, n) - 1
    start_idx = max(0, min(start_idx, n - 1))
    end_idx = max(start_idx, min(end_idx, n - 1))
    decision_indices = list(range(start_idx, end_idx + 1, int(action_repeat)))
    if max_steps is not None and len(decision_indices) > int(max_steps):
        decision_indices = decision_indices[: int(max_steps)]
    T = len(decision_indices)

    value_target = _compute_value_targets(
        trace, decision_indices, value_horizon_sec, trace.tick_rate
    )

    obs_arr = np.zeros((T, agents, vp.D2_OBS_DIM), dtype=np.float32)
    cmd_arr = np.zeros((T, agents), dtype=np.int16)
    aim_bin_arr = np.zeros((T, agents), dtype=np.int8)
    aim_dx_arr = np.zeros((T, agents), dtype=np.float32)
    aim_dy_arr = np.zeros((T, agents), dtype=np.float32)
    target_arr = np.zeros((T, agents), dtype=np.int32)
    raw_tx_arr = np.zeros((T, agents), dtype=np.float32)
    raw_ty_arr = np.zeros((T, agents), dtype=np.float32)
    has_order_arr = np.zeros((T, agents), dtype=bool)
    alive_arr = np.zeros((T, agents), dtype=bool)
    order_type_arr = np.zeros((T, agents), dtype=np.int16)
    game_time_arr = np.zeros(T, dtype=np.float32)
    tick_arr = np.zeros(T, dtype=np.int32)

    hero_ids = np.asarray(trace.hero_ids, dtype=np.int32)
    teams = np.asarray(trace.hero_teams, dtype=np.uint8)
    hero_id_arr = np.broadcast_to(hero_ids[None, :], (T, agents)).copy()
    team_arr = np.broadcast_to(teams[None, :], (T, agents)).copy()

    total_orders_inspected = 0
    for row, idx in enumerate(decision_indices):
        tick_rec = trace.tick_at(idx)
        env_ptr = engine.env_ptr
        vp.load_snapshot(
            env_ptr, tick_rec,
            map_z=engine.map_z,
            respawn_timers=trace.respawn_timers[idx].tolist(),
            reset_actions=True,
            sync_creeps=True,
            next_wave_tick=vp.NO_WAVE_SENTINEL,
        )
        env = env_ptr.contents
        env.next_wave_tick = vp.NO_WAVE_SENTINEL
        env.winner = 0
        # winner>=0 short-circuits d2_sim_step_env after d2_sim_build_obs:
        # refreshes batch->obs with true team FoW without advancing the state.
        engine.lib.d2_step_batch(engine.batch, None, 1)
        env.winner = -1
        obs_arr[row] = obs_view

        creep_map = {
            int(cr["ent_index"]): ci
            for ci, cr in enumerate(tick_rec.creeps[: vp.D2_MAX_CREEPS])
        }
        chosen_by_slot, n_insp = _collect_window_actions(
            trace, engine, mapper, env, idx, action_repeat, creep_map
        )
        total_orders_inspected += n_insp

        for s in range(agents):
            alive = bool(int(env.heroes[s].alive))
            alive_arr[row, s] = alive
            chosen = chosen_by_slot.get(s) if alive else None
            cmd, aim_bin, aim_dx, aim_dy, tgt, rtx, rty, has = _extract_action_fields(
                trace, tick_rec, env, s, chosen
            )
            cmd_arr[row, s] = cmd
            aim_bin_arr[row, s] = aim_bin
            aim_dx_arr[row, s] = aim_dx
            aim_dy_arr[row, s] = aim_dy
            target_arr[row, s] = tgt
            raw_tx_arr[row, s] = rtx
            raw_ty_arr[row, s] = rty
            has_order_arr[row, s] = has
            if chosen is not None:
                order_type_arr[row, s] = int(chosen[1])

        game_time_arr[row] = float(tick_rec.game_time_sec)
        tick_arr[row] = int(tick_rec.tick)
        if verbose and T >= 500 and (row + 1) % 500 == 0:
            print(f"  [{trace.path.name}] {row + 1}/{T} decision steps "
                  f"({100.0 * (row + 1) / T:.0f}%)", flush=True)

    engine.destroy()
    elapsed = time.perf_counter() - t0
    return {
        "obs": obs_arr.astype(dtype, copy=False),
        "cmd": cmd_arr,
        "aim_bin_8": aim_bin_arr,
        "aim_dx": aim_dx_arr,
        "aim_dy": aim_dy_arr,
        "target_idx": target_arr,
        "raw_tx": raw_tx_arr,
        "raw_ty": raw_ty_arr,
        "has_order": has_order_arr,
        "alive": alive_arr,
        "order_type": order_type_arr,
        "hero_id": hero_id_arr,
        "team": team_arr,
        "game_time": game_time_arr,
        "tick": tick_arr,
        "value_target": value_target,
        "match_id": np.full(T, int(trace.match_id), dtype=np.int64),
        "decision_indices": np.asarray(decision_indices, dtype=np.int32),
        "elapsed_sec": elapsed,
        "total_orders_inspected": int(total_orders_inspected),
    }


def _cmd_name(cmd: int) -> str:
    return vp.CMD_NAMES.get(int(cmd), f"CMD_{int(cmd)}")


def main(argv: Optional[Sequence[str]] = None) -> int:
    p = argparse.ArgumentParser(
        description="Export an OpenAI Five parity Behavioral Cloning dataset from .d2rep traces"
    )
    p.add_argument("--trace", nargs="+", type=Path, default=[DEFAULT_TRACE],
                   help="One or more .d2rep v1 traces (default: laning trace)")
    p.add_argument("--lib", type=Path, default=DEFAULT_LIB,
                   help="Engine shared library (default: build/libdota2_cpu.so)")
    p.add_argument("--map", type=Path, default=DEFAULT_MAP,
                   help="Compiled map .d2map (default: build/dota_742.d2map)")
    p.add_argument("--out", type=Path, default=DEFAULT_OUT,
                   help="Output compressed .npz path (default: build/replays/bc_dataset.npz)")
    p.add_argument("--action-repeat", type=int, default=4,
                   help="Engine ticks per agent decision step (default: 4 -> 7.5 Hz)")
    p.add_argument("--value-horizon-sec", type=float, default=10.0,
                   help="Future look-ahead horizon in seconds for value_target (default: 10)")
    p.add_argument("--min-time-sec", type=float, default=None,
                   help="Optional minimum game time (s) included in the dataset")
    p.add_argument("--max-time-sec", type=float, default=None,
                   help="Optional maximum game time (s) included in the dataset")
    p.add_argument("--max-steps", type=int, default=None,
                   help="Optional cap on decision steps per trace (debug/smoke)")
    p.add_argument("--dtype", choices=["float32", "float16"], default="float32",
                   help="Stored observation dtype (default: float32)")
    args = p.parse_args(argv)

    action_repeat = max(1, int(args.action_repeat))
    out_dtype = np.float32 if args.dtype == "float32" else np.float16
    traces_in = [Path(t) for t in args.trace]
    t_all = time.perf_counter()
    parts: List[Dict[str, Any]] = []
    meta_traces: List[Dict[str, Any]] = []
    for ti, path in enumerate(traces_in):
        trace = vp.D2RepTrace(path)
        if args.out.exists() and path.resolve() == args.out.resolve():
            trace.close()
            raise SystemExit("--out must not overwrite an input trace")
        print(f"[export] trace {ti + 1}/{len(traces_in)}: {path.name} "
              f"(match {trace.match_id}, {trace.num_ticks} ticks @ {trace.tick_rate:.0f} Hz)")
        res = export_bc_from_trace(
            trace,
            lib_path=args.lib,
            map_path=args.map,
            action_repeat=action_repeat,
            value_horizon_sec=float(args.value_horizon_sec),
            dtype=out_dtype,
            min_time_sec=args.min_time_sec,
            max_time_sec=args.max_time_sec,
            max_steps=args.max_steps,
            verbose=True,
        )
        res["trace_index"] = np.full(len(res["game_time"]), ti, dtype=np.int16)
        parts.append(res)
        meta_traces.append({
            "path": str(path),
            "match_id": int(trace.match_id),
            "num_ticks": int(trace.num_ticks),
            "decision_steps": int(len(res["game_time"])),
            "first_tick": int(res["tick"][0]) if len(res["tick"]) else None,
            "last_tick": int(res["tick"][-1]) if len(res["tick"]) else None,
            "first_game_time_sec": float(res["game_time"][0]) if len(res["game_time"]) else None,
            "last_game_time_sec": float(res["game_time"][-1]) if len(res["game_time"]) else None,
            "hero_ids": [int(x) for x in trace.hero_ids],
            "hero_names": list(trace.hero_names),
            "teams": [int(x) for x in trace.hero_teams],
        })
        trace.close()

    cat_keys = (
        "obs", "cmd", "aim_bin_8", "aim_dx", "aim_dy", "target_idx",
        "raw_tx", "raw_ty", "has_order", "alive", "order_type", "hero_id",
        "team", "game_time", "tick", "value_target", "match_id",
        "decision_indices", "trace_index",
    )
    data: Dict[str, np.ndarray] = {
        k: np.concatenate([part[k] for part in parts], axis=0) for k in cat_keys
    }
    T = int(data["game_time"].shape[0])
    A = vp.D2_MAX_HEROES
    total_orders = int(sum(part["total_orders_inspected"] for part in parts))
    export_elapsed = time.perf_counter() - t_all

    meta = {
        "schema": "dota2.c.bc_dataset.v1",
        "generated_by": "rl/export_bc_dataset.py",
        "action_space": "factored ActorCriticSF (cmd, aim_bin_8, aim_dx, aim_dy, target_idx)",
        "action_repeat": action_repeat,
        "decision_hz": float(vp.D2_TICK_HZ / action_repeat),
        "obs_dim": vp.D2_OBS_DIM,
        "num_agents": A,
        "obs_dtype": str(out_dtype.__name__),
        "value_horizon_sec": float(args.value_horizon_sec),
        "value_target_formula": VALUE_TARGET_FORMULA,
        "order_priority": "CAST_* > ATTACK_* > STOP > MOVE > NOOP (latest wins in tier)",
        "traces": meta_traces,
    }
    data["meta"] = np.array(json.dumps(meta))

    # Numeric sanity: NaN/Inf check across every floating array.
    float_keys = [k for k in data if k != "meta" and data[k].dtype.kind == "f"]
    nan_count = 0
    inf_count = 0
    for k in float_keys:
        arr = data[k]
        nan_count += int(np.isnan(arr).sum())
        inf_count += int(np.isinf(arr).sum())
    nonfinite = nan_count + inf_count

    if args.out is not None:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        np.savez_compressed(args.out, **data)
        size_bytes = args.out.stat().st_size
    else:
        size_bytes = 0

    # ---- Dataset statistics ---------------------------------------------
    print("")
    print("=== BC Dataset Statistics ===")
    print(f"traces: {len(parts)} | decision steps: {T:,} | agents/step: {A} "
          f"| action_repeat: {action_repeat} ({vp.D2_TICK_HZ / action_repeat:.2f} Hz)")
    total_samples = T * A
    alive_samples = int(data["alive"].sum())
    ordered_samples = int((data["has_order"] & data["alive"]).sum())
    print(f"total samples [T,10]: {total_samples:,} | alive samples: {alive_samples:,} "
          f"| has_order (alive) samples: {ordered_samples:,} "
          f"| orders inspected in windows: {total_orders:,}")
    print(f"obs shape: {data['obs'].shape} dtype: {data['obs'].dtype} "
          f"| value_target mean {float(data['value_target'].mean()):.4f} "
          f"std {float(data['value_target'].std()):.4f}")
    hist = Counter(int(c) for c in data["cmd"].ravel().tolist())
    print("command histogram (all samples):")
    for c in sorted(hist.keys()):
        print(f"  {int(c):2d} {_cmd_name(c):14s} {hist[c]:8,d} "
              f"({100.0 * hist[c] / max(1, total_samples):5.2f}%)")
    alive_cmd = Counter(int(c) for c in data["cmd"][data["alive"]].ravel().tolist())
    non_noop = {c: n for c, n in alive_cmd.items() if c != vp.D2_CMD_NOOP}
    print("non-NOOP alive command breakdown:")
    if non_noop:
        for c in sorted(non_noop.keys()):
            print(f"  {int(c):2d} {_cmd_name(c):14s} {non_noop[c]:8,d} "
                  f"({100.0 * non_noop[c] / max(1, alive_samples):5.2f}% of alive)")
    else:
        print("  (none)")
    print(f"NaN/Inf check: nan={nan_count} inf={inf_count} total={nonfinite} "
          f"(expect 0)")
    print(f"order-type histogram (non-zero winner order_type):")
    oth = Counter(int(x) for x in data["order_type"][data["has_order"]].ravel().tolist())
    for ot in sorted(oth.keys()):
        name = vp.ORDER_TYPE_NAMES.get(ot, f"TYPE_{ot}")
        print(f"  {ot:2d} {name:24s} {oth[ot]:8,d}")
    if export_elapsed > 0:
        print(f"export time: {export_elapsed:.2f} s | "
              f"throughput: {total_samples / export_elapsed:,.0f} samples/s "
              f"({T / export_elapsed:.1f} decision-steps/s)")
    if args.out is not None:
        print(f"wrote {args.out} ({size_bytes / 1e6:.2f} MB compressed .npz)")

    # ---- Reload verification -------------------------------------------
    if args.out is not None:
        with np.load(args.out, allow_pickle=False) as z:
            reload_ok = True
            for k in cat_keys:
                if k not in z.files:
                    reload_ok = False
                    print(f"[reload] MISSING key {k}")
                    break
                if z[k].shape != data[k].shape:
                    reload_ok = False
                    print(f"[reload] SHAPE MISMATCH {k}: {z[k].shape} != {data[k].shape}")
                    break
            if reload_ok:
                r_obs = z["obs"]
                r_cmd = z["cmd"]
                r_has = z["has_order"]
                r_nan = int(np.isnan(r_obs.astype(np.float32)).sum())
                r_inf = int(np.isinf(r_obs.astype(np.float32)).sum())
                ok_finite = (r_nan == 0 and r_inf == 0)
                ok_counts = (int(r_has.sum()) == int(data["has_order"].sum())
                             and int(r_cmd.shape[0]) == T)
                ok_meta = json.loads(str(z["meta"].item())).get("schema") == meta["schema"]
                reload_ok = ok_finite and ok_counts and ok_meta
                print(f"[reload] {'OK' if reload_ok else 'FAILED'}: "
                      f"obs {r_obs.shape}/{r_obs.dtype} finite={ok_finite} "
                      f"has_order={int(r_has.sum()):,} meta={ok_meta} "
                      f"T={T:,}")
        if not reload_ok:
            return 1
    if nonfinite != 0:
        print("[error] dataset contains NaN/Inf values", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
