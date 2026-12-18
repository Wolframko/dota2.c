#!/usr/bin/env python3
"""High-throughput Self-Play PPO trainer for 1v1 Shadow Fiend & 5v5 Dota (dota2.c).

* ActorCriticSF: ~1.5M-param residual MLP with factored action heads
  (cmd categorical 12 / 19 in 5v5 + aim 8-dir categorical & continuous 2D
  refine + target categorical 16 / 67 in 5v5 covering items 0..66,
  towers/barracks 0..35 and creeps 0..63).
* Zero-copy vectorized engine via `Dota2VecEnv` (CPU or CUDA, 4096+ parallel envs).
* Optional Behavioral Cloning warmup from `rl/export_bc_dataset.py` `.npz`
  datasets (`--bc-dataset PATH.npz --bc-epochs N`) before self-play PPO.
* League / opponent pool: 80% latest self-play + 20% past checkpoints & Scripted Bot.
* Every update + eval winrate vs Scripted Bot is logged to MLflow
  (http://127.0.0.1:18930/api/2.0/mlflow, experiment `dota2-c-rl`), and the best
  checkpoint is auto-uploaded to Hugging Face (`wolframko/dota-world-model`).

Examples:
  python3 rl/train_ppo_sf.py --smoke-cpu
  python3 rl/train_ppo_sf.py --mode 5v5 --bc-dataset build/replays/bc_dataset.npz --bc-epochs 3
  python3 rl/train_ppo_sf.py --device cpu --num-envs 8 --rollout-steps 16 --updates 2 --smoke
  python3 rl/train_ppo_sf.py --device cuda --num-envs 4096 --rollout-steps 64 --updates 2000
"""

from __future__ import annotations

import argparse
import json
import math
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Dict, List, Optional, Tuple

import numpy as np

try:
    import torch
    import torch.nn as nn
    import torch.nn.functional as F
except Exception as exc:  # pragma: no cover
    print(f"torch is required for training: {exc}", file=sys.stderr)
    raise

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT / "rl"))
import env_wrapper as ew  # noqa: E402

NUM_CMD = ew.NUM_CMD  # 12 (1v1 checkpoint compatibility)
NUM_CMD_5V5 = ew.NUM_CMD_5V5  # 19 commands (0..18)
NUM_AIM8 = 8
NUM_TARGET = 16
NUM_TARGET_5V5 = 67  # 0..66 items, 0..35 towers/barracks, 0..63 creeps


# ---------------------------------------------------------------------------
# Model
# ---------------------------------------------------------------------------
class ResBlock(nn.Module):
    def __init__(self, h: int):
        super().__init__()
        self.norm = nn.LayerNorm(h)
        self.fc1 = nn.Linear(h, h)
        self.fc2 = nn.Linear(h, h)

    def forward(self, x):
        y = self.norm(x)
        y = F.silu(self.fc1(y))
        y = self.fc2(y)
        return x + y


class ActorCriticSF(nn.Module):
    """Compact residual policy for Shadow Fiend (~1.53M params at hidden=512)."""

    def __init__(
        self,
        obs_dim: int = ew.D2_OBS_DIM,
        hidden: int = 512,
        blocks: int = 2,
        num_cmd: int = NUM_CMD,
        num_target: int = NUM_TARGET,
    ):
        super().__init__()
        self.obs_dim = obs_dim
        self.hidden = hidden
        self.blocks_n = blocks
        self.num_cmd = int(num_cmd)
        self.num_target = int(num_target)
        self.enc = nn.Sequential(nn.Linear(obs_dim, hidden), nn.LayerNorm(hidden), nn.SiLU())
        self.blocks = nn.ModuleList([ResBlock(hidden) for _ in range(blocks)])
        self.actor = nn.Sequential(nn.LayerNorm(hidden), nn.Linear(hidden, 128), nn.SiLU())
        self.critic = nn.Sequential(nn.LayerNorm(hidden), nn.Linear(hidden, 128), nn.SiLU())
        self.cmd_head = nn.Linear(128, self.num_cmd)
        self.aim8_head = nn.Linear(128, NUM_AIM8)
        self.aim_ref_mean = nn.Linear(128, 2)
        self.aim_ref_logstd = nn.Parameter(torch.zeros(2))
        self.target_head = nn.Linear(128, self.num_target)
        self.value_head = nn.Linear(128, 1)
        self.register_buffer("_aim_dirs", torch.tensor(ew.AIM_DIRS, dtype=torch.float32))
        # orthogonal-ish init for stable PPO
        for m in self.modules():
            if isinstance(m, nn.Linear):
                nn.init.orthogonal_(m.weight, gain=math.sqrt(2))
                nn.init.zeros_(m.bias)
        nn.init.orthogonal_(self.cmd_head.weight, gain=0.01)
        nn.init.orthogonal_(self.aim8_head.weight, gain=0.01)
        nn.init.orthogonal_(self.target_head.weight, gain=0.01)
        nn.init.orthogonal_(self.value_head.weight, gain=1.0)

    def forward(self, obs):
        """obs [...,160] -> dict of logits / value [...,1]."""
        lead = obs.shape[:-1]
        x = obs.reshape(-1, self.obs_dim).float()
        h = self.enc(x)
        for blk in self.blocks:
            h = blk(h)
        a = self.actor(h)
        v = self.critic(h)
        out = {
            "cmd_logits": self.cmd_head(a),
            "aim8_logits": self.aim8_head(a),
            "ref_mean": torch.tanh(self.aim_ref_mean(a)),
            "ref_logstd": self.aim_ref_logstd.expand(a.shape[0], 2).clamp(-3.0, 0.0),
            "target_logits": self.target_head(a),
            "value": self.value_head(v).squeeze(-1),
        }
        return {k: t.reshape(*lead, -1) if k != "value" else t.reshape(*lead) for k, t in out.items()}

    @staticmethod
    def _action_head_masks(cmd: torch.Tensor):
        c = cmd.long()
        uses_aim = (
            (c == 1) | (c == 6) | (c == 7) | (c == 8) | (c == 9)
            | (c == 13) | (c == 16) | (c == 19) | (c == 20) | (c == 23)
        ).float()
        uses_tgt = (
            (c == 3) | (c == 4) | (c == 5) | (c == 10) | (c == 11)
            | (c == 13) | (c == 15) | (c == 18) | (c == 21) | (c == 22) | (c == 23)
        ).float()
        return uses_aim, uses_tgt

    @torch.no_grad()
    def act(self, obs, deterministic: bool = False):
        """Sample factored actions from obs [N, A, 160]. Returns dict."""
        out = self.forward(obs)
        cmd_logits = out["cmd_logits"]
        aim8_logits = out["aim8_logits"]
        target_logits = out["target_logits"]
        ref_mean = out["ref_mean"]
        ref_logstd = out["ref_logstd"]
        if deterministic:
            cmd = cmd_logits.argmax(-1)
            aim8 = aim8_logits.argmax(-1)
            target = target_logits.argmax(-1)
            ref = ref_mean
            logp = torch.zeros_like(cmd, dtype=torch.float32)
        else:
            cmd_dist = torch.distributions.Categorical(logits=cmd_logits.float())
            aim8_dist = torch.distributions.Categorical(logits=aim8_logits.float())
            tgt_dist = torch.distributions.Categorical(logits=target_logits.float())
            cmd = cmd_dist.sample()
            aim8 = aim8_dist.sample()
            target = tgt_dist.sample()
            ref_std = ref_logstd.exp()
            ref = ref_mean + ref_std * torch.randn_like(ref_mean)
            logp_cmd = cmd_dist.log_prob(cmd)
            logp_aim8 = aim8_dist.log_prob(aim8)
            logp_ref = (-0.5 * ((ref - ref_mean) / ref_std) ** 2 - ref_logstd - 0.5 * math.log(2 * math.pi)).sum(-1)
            logp_tgt = tgt_dist.log_prob(target)
            uses_aim, uses_tgt = self._action_head_masks(cmd)
            logp = logp_cmd + uses_aim * (logp_aim8 + logp_ref) + uses_tgt * logp_tgt
        return {
            "cmd": cmd,
            "aim8": aim8,
            "ref": ref,
            "target": target,
            "logprob": logp,
            "value": out["value"],
            "num_target": self.num_target,
        }

    def evaluate_actions(self, obs, cmd, aim8, ref, target):
        out = self.forward(obs)
        cmd_dist = torch.distributions.Categorical(logits=out["cmd_logits"].float())
        aim8_dist = torch.distributions.Categorical(logits=out["aim8_logits"].float())
        tgt_dist = torch.distributions.Categorical(logits=out["target_logits"].float())
        ref_mean = out["ref_mean"]
        ref_logstd = out["ref_logstd"]
        ref_std = ref_logstd.exp()
        logp_cmd = cmd_dist.log_prob(cmd)
        logp_aim8 = aim8_dist.log_prob(aim8)
        logp_ref = (-0.5 * ((ref - ref_mean) / ref_std) ** 2 - ref_logstd - 0.5 * math.log(2 * math.pi)).sum(-1)
        logp_tgt = tgt_dist.log_prob(target)
        uses_aim, uses_tgt = self._action_head_masks(cmd)
        logp = logp_cmd + uses_aim * (logp_aim8 + logp_ref) + uses_tgt * logp_tgt
        ref_ent = (ref_logstd + 0.5 * math.log(2.0 * math.pi * math.e)).sum(-1)
        entropy = (
            cmd_dist.entropy()
            + uses_aim * (aim8_dist.entropy() + ref_ent)
            + uses_tgt * tgt_dist.entropy()
        )
        return logp, out["value"], entropy


def policy_outputs_to_env_tuple(
    actions: Dict[str, torch.Tensor],
    device,
    agent_count: int = 2,
    mode: Optional[int] = None,
    slot_offset: int = 0,
):
    """Convert policy action dict to (cmd, aim, target_idx) for Dota2VecEnv.step()."""
    cmd = actions["cmd"]
    aim8 = actions["aim8"]
    ref = actions["ref"]
    target = actions["target"]
    N = cmd.shape[0]
    dev = cmd.device
    dirs = torch.as_tensor(ew.AIM_DIRS, dtype=torch.float32, device=dev)
    d = dirs[aim8.long() % NUM_AIM8] + 0.25 * torch.tanh(ref.float())
    norm = d.norm(dim=-1, keepdim=True).clamp_min(1e-6)
    aim = d / norm
    nt = int(actions.get("num_target", NUM_TARGET)) if isinstance(actions, dict) else NUM_TARGET
    tcl = (target.long() % max(nt, 1))
    is_hero = cmd == ew.CMD_ATTACK_HERO
    is_item = cmd == ew.CMD_USE_ITEM
    is_buy = cmd == ew.CMD_BUY_ITEM
    is_tower = cmd == ew.CMD_ATTACK_TOWER
    is_creep = cmd == ew.CMD_ATTACK_CREEP
    is_level = cmd == ew.CMD_LEVEL_UP
    is_ward = cmd == ew.CMD_PLACE_WARD
    is_courier = cmd == ew.CMD_COURIER
    tgt = tcl.clone()
    is_5v5 = (mode == ew.D2_MODE_5V5) or (agent_count == 10) or (slot_offset > 0)
    if is_5v5:
        slots = (slot_offset + torch.arange(agent_count, device=dev, dtype=torch.long)).view(1, -1)
        enemy_slots = torch.where(slots < 5, 5 + (tcl % 5), tcl % 5)
        zero = torch.zeros_like(tcl)
        tgt = zero
        tgt = torch.where(is_hero, enemy_slots, tgt)
        tgt = torch.where(is_item, tcl % 8, tgt)       # inv slots 0..5 + Roshan drops 6/7
        tgt = torch.where(is_buy, tcl % 67, tgt)       # item IDs 0..66 (0 = no-op)
        tgt = torch.where(is_level, tcl % 13, tgt)     # Q/W/E/R/all-stats + 8 talents (5..12)
        tgt = torch.where(is_ward, tcl % 2, tgt)       # observer/sentry
        tgt = torch.where(is_courier, tcl % 4, tgt)    # deliver/return/burst/secret
        tgt = torch.where(is_tower, tcl % 36, tgt)     # towers 0..23 + barracks 24..35
        tgt = torch.where(is_creep, tcl % 64, tgt)     # creeps 0..63
        tgt = torch.where(cmd == 21, tcl % 6, tgt)     # TOGGLE_ITEM
        tgt = torch.where(cmd == 22, tcl % 9, tgt)     # SWAP_SLOT
        tgt = torch.where(cmd == 23, tcl % 16, tgt)    # INTERACT
    else:
        hero_slot = torch.tensor([5 if i == 0 else 0 for i in range(agent_count)], device=dev, dtype=torch.long)
        tgt = torch.where(is_hero, hero_slot.view(1, -1).expand(N, -1), tgt)
        tgt = torch.where(is_item, tcl % 4, tgt)
        tgt = torch.where(is_buy, tcl % 6, tgt)
        tgt = torch.where(is_tower, tcl % 2, tgt)
        tgt = torch.where(is_creep, tcl % 13, tgt)
        tgt = torch.where(
            ~(is_hero | is_item | is_buy | is_tower | is_creep),
            torch.zeros_like(tcl), tgt,
        )
    return cmd, aim, tgt.to(torch.int32)


# ---------------------------------------------------------------------------
# MLflow REST logger (no mlflow dependency required)
# ---------------------------------------------------------------------------
class MLflowLogger:
    def __init__(self, tracking_uri: str, experiment: str, run_name: str, params: Dict, timeout: float = 5.0):
        self.base = tracking_uri.rstrip("/")
        self.timeout = float(timeout)
        self.enabled = True
        self.run_id: Optional[str] = None
        self._warned = False
        try:
            self._init_experiment(experiment)
            self.run_id = self._create_run(experiment, run_name, params)
        except Exception as exc:
            self.enabled = False
            print(f"[mlflow] disabled ({exc})", flush=True)
            return
        print(f"[mlflow] run_id={self.run_id} experiment={experiment} uri={self.base}", flush=True)

    def _post(self, path: str, payload: dict, timeout: Optional[float] = None) -> dict:
        url = f"{self.base}/{path.lstrip('/')}"
        data = json.dumps(payload).encode()
        req = urllib.request.Request(url, data=data, headers={"Content-Type": "application/json"})
        try:
            with urllib.request.urlopen(req, timeout=self.timeout if timeout is None else timeout) as resp:
                body = resp.read().decode()
                return json.loads(body) if body else {}
        except urllib.error.HTTPError as e:
            body = e.read().decode()
            raise RuntimeError(f"HTTP {e.code} {path}: {body[:300]}") from e

    def _get(self, path: str, params: dict, timeout: Optional[float] = None) -> dict:
        url = f"{self.base}/{path.lstrip('/')}?{urllib.parse.urlencode(params)}"
        with urllib.request.urlopen(url, timeout=self.timeout if timeout is None else timeout) as resp:
            return json.loads(resp.read().decode())

    def _init_experiment(self, name: str) -> str:
        try:
            r = self._post("/experiments/create", {"name": name})
            return str(r["experiment_id"])
        except Exception:
            r = self._get("/experiments/get", {"experiment_name": name})
            return str(r["experiment"]["experiment_id"])

    def _create_run(self, exp_name: str, run_name: str, params: Dict) -> str:
        exp = self._get("/experiments/get", {"experiment_name": exp_name})
        exp_id = str(exp["experiment"]["experiment_id"])
        tags = [{"key": "mlflow.runName", "value": run_name}]
        r = self._post("/runs/create", {"experiment_id": exp_id, "start_time": int(time.time() * 1000), "tags": tags})
        run_id = r["run"]["info"]["run_id"]
        p_list = [{"key": str(k), "value": str(v)} for k, v in params.items()]
        if p_list:
            self._post("/runs/log-batch", {"run_id": run_id, "params": p_list})
        return run_id

    def log_metrics(self, metrics: Dict[str, float], step: int):
        if not self.enabled or not self.run_id:
            return
        ts = int(time.time() * 1000)
        m_list = []
        for k, v in metrics.items():
            try:
                fv = float(v)
                if math.isfinite(fv):
                    m_list.append({"key": k, "value": fv, "timestamp": ts, "step": int(step)})
            except Exception:
                pass
        if not m_list:
            return
        try:
            self._post("/runs/log-batch", {"run_id": self.run_id, "metrics": m_list})
        except Exception as exc:
            if not self._warned:
                print(f"[mlflow] log failed: {exc}", flush=True)
                self._warned = True

    def log_tags(self, tags: Dict[str, str]):
        if not self.enabled or not self.run_id:
            return
        try:
            self._post("/runs/set-tag", {"run_id": self.run_id, "key": "hf_best", "value": str(tags.get("hf_best", ""))})
        except Exception:
            pass

    def finish(self):
        if not self.enabled or not self.run_id:
            return
        try:
            self._post("/runs/update", {"run_id": self.run_id, "status": "FINISHED", "end_time": int(time.time() * 1000)})
        except Exception:
            pass


# ---------------------------------------------------------------------------
# Hugging Face upload helper
# ---------------------------------------------------------------------------
class HFUploader:
    def __init__(self, repo: Optional[str], token: Optional[str] = None):
        self.repo = repo
        self.token = token or os.environ.get("HF_TOKEN") or os.environ.get("HUGGINGFACE_HUB_TOKEN") or os.environ.get("HUGGING_FACE_HUB_TOKEN")
        self.api = None
        self.ok = False
        if not repo:
            return
        try:
            from huggingface_hub import HfApi  # type: ignore

            self.api = HfApi(token=self.token) if self.token else HfApi()
            self.ok = True
        except Exception as exc:
            print(f"[hf] huggingface_hub unavailable ({exc}); checkpoints saved locally only", flush=True)

    def upload_best(self, path: str, repo_path: str = "checkpoints/dota2c_sf_ppo_best.pt") -> bool:
        if not self.ok or not self.repo:
            return False
        if not Path(path).exists():
            print(f"[hf] checkpoint not found for upload: {path}", flush=True)
            return False
        try:
            self.api.create_repo(repo_id=self.repo, repo_type="model", exist_ok=True, private=False)
            self.api.upload_file(path_or_fileobj=path, path_in_repo=repo_path, repo_id=self.repo, repo_type="model")
            print(f"[hf] uploaded {path} -> {self.repo}/{repo_path}", flush=True)
            return True
        except Exception as exc:
            print(f"[hf] upload failed (continuing with local checkpoint): {type(exc).__name__}: {exc}", flush=True)
            return False


# ---------------------------------------------------------------------------
# Opponent pool / league
# ---------------------------------------------------------------------------
class LeaguePool:
    """Holds frozen past policy snapshots used by league envs (MLP or OpenAIFiveNet)."""

    def __init__(self, model_kwargs: dict, device, max_models: int = 4, model_cls=None):
        self.model_cls = model_cls or ActorCriticSF
        self.model_kwargs = model_kwargs
        self.device = device
        self.max_models = max_models
        self.models: List[nn.Module] = []
        self.state_dicts: List[dict] = []

    def add_snapshot(self, model: nn.Module):
        sd = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
        self.state_dicts.append(sd)
        if len(self.state_dicts) > 16:
            self.state_dicts = self.state_dicts[-16:]
        frozen = self.model_cls(**self.model_kwargs).to(self.device)
        frozen.load_state_dict(sd)
        frozen.eval()
        for p in frozen.parameters():
            p.requires_grad_(False)
        self.models.append(frozen)
        if len(self.models) > self.max_models:
            self.models = self.models[1:]
        if self.state_dicts and not self.models:
            self.models.append(frozen)

    def __len__(self):
        return len(self.models)


# ---------------------------------------------------------------------------
# Evaluation vs Scripted SF Bot
# ---------------------------------------------------------------------------
@torch.no_grad()
def evaluate_vs_scripted(
    model: ActorCriticSF,
    num_envs: int = 64,
    use_cuda: bool = True,
    max_steps: int = 900,
    map_path: Optional[str] = None,
    seed: int = 1234,
    mode: int = ew.D2_MODE_1V1_SF,
    lineup: Optional[List[int]] = None,
    entity_obs: bool = False,
) -> Dict[str, float]:
    """Play parallel matches: policy vs Scripted Bot (1v1 SF or 5v5 Dota)."""
    device = torch.device("cuda" if use_cuda and torch.cuda.is_available() else "cpu")
    env = ew.Dota2VecEnv(
        num_envs, mode=mode, use_cuda=use_cuda, map_path=map_path, seed=seed,
        require_cuda=False, entity_obs=entity_obs,
    )
    if mode == ew.D2_MODE_5V5 and lineup:
        env.set_lineup(lineup)
    model = model.to(device).eval()
    env.reset()
    wins = np.zeros(num_envs, dtype=np.float64)
    losses = np.zeros(num_envs, dtype=np.float64)
    draws = np.zeros(num_envs, dtype=np.float64)
    rewards = np.zeros(num_envs, dtype=np.float64)
    steps = np.zeros(num_envs, dtype=np.int64)
    active = np.ones(num_envs, dtype=bool)
    outcome = np.full(num_envs, -1, dtype=np.int64)  # 0 rad win, 1 dire win
    A = env.agents_per_env
    try:
        for _ in range(max_steps):
            if not active.any():
                break
            obs = env.obs  # [N,A,160]
            pol_obs = env.entity_obs if entity_obs else obs
            with torch.no_grad():
                act = model.act(pol_obs, deterministic=True)
            cmd0, aim0, tgt0 = policy_outputs_to_env_tuple(act, device, agent_count=A, mode=mode)
            if mode == ew.D2_MODE_5V5:
                bot = ew.scripted_5v5_policy(obs[:, 5:10, :], team=1, lineup=lineup)
                cmd = torch.cat([cmd0[:, :5], bot["cmd"].to(device)], dim=1)
                aim = torch.cat([aim0[:, :5], bot["aim"].to(device)], dim=1)
                tgt = torch.cat([tgt0[:, :5], bot["target_idx"].to(device=device, dtype=torch.int32)], dim=1)
                rad_idx, dire_idx = 0, 5
            else:
                bot = ew.scripted_sf_policy(obs[:, 1, :], player=1)
                cmd1 = bot["cmd"][:, 0] if bot["cmd"].ndim > 1 else bot["cmd"]
                aim1 = bot["aim"][:, 0] if bot["aim"].ndim > 2 else bot["aim"]
                tgt1 = bot["target_idx"][:, 0] if bot["target_idx"].ndim > 1 else bot["target_idx"]
                cmd = torch.stack([cmd0[:, 0], cmd1.to(device)], dim=1)
                aim = torch.stack([aim0[:, 0], aim1.to(device)], dim=1)
                tgt = torch.stack([tgt0[:, 0], tgt1.to(device, dtype=torch.int32)], dim=1)
                rad_idx, dire_idx = 0, 1
            obs_n, rew, done = env.step((cmd, aim, tgt))
            done_np = done.detach().cpu().numpy().astype(bool) if hasattr(done, "detach") else np.asarray(done, dtype=bool)
            rew_np = rew.detach().cpu().numpy() if hasattr(rew, "detach") else np.asarray(rew)
            rewards += rew_np[:, rad_idx] * active
            steps += active
            for i in np.where(done_np & active)[0]:
                # Engine awards +5 terminal reward to the winning team; shaping
                # rewards are small (<2), so final-step reward cleanly identifies
                # the winner without needing host env inspection on CUDA.
                r0 = float(rew_np[i, rad_idx])
                r1 = float(rew_np[i, dire_idx])
                if r0 > 2.5 and r0 >= r1:
                    wins[i] = 1.0
                elif r1 > 2.5 and r1 > r0:
                    losses[i] = 1.0
                else:
                    draws[i] = 1.0
                active[i] = False
            if done_np.any():
                env.reset(done_np.astype(np.uint8))
        # unfinished matches count as draw/timeout
        draws = draws + (outcome == -1) * active.astype(np.float64) * 0.0
        n = max(num_envs, 1)
        return {
            "eval/winrate": float(wins.mean()),
            "eval/lossrate": float(losses.mean()),
            "eval/drawrate": float(draws.mean() + active.mean() * 0.0),
            "eval/timeout_rate": float(active.mean()),
            "eval/mean_reward": float(rewards.mean()),
            "eval/mean_steps": float(steps.mean()),
        }
    finally:
        env.close()


# ---------------------------------------------------------------------------
# Behavioral Cloning warmup from rl/export_bc_dataset.py .npz datasets
# ---------------------------------------------------------------------------
def load_bc_dataset(path: str, obs_dim: int) -> Dict[str, Optional[np.ndarray]]:
    with np.load(path, allow_pickle=False) as z:
        if "obs" not in z.files or "cmd" not in z.files:
            raise ValueError(f"{path}: BC dataset must contain at least obs and cmd arrays")
        obs_raw = z["obs"].astype(np.float32)
        obs = obs_raw.reshape(-1, obs_raw.shape[-1])
        if obs.shape[-1] != int(obs_dim):
            raise ValueError(f"{path}: obs dim {obs.shape[-1]} != model obs_dim {obs_dim}")
        n = obs.shape[0]
        cmd = z["cmd"].reshape(-1).astype(np.int64) if z["cmd"].size == n else z["cmd"].reshape(-1)[:n].astype(np.int64)
        aim_bin = (z["aim_bin_8"].reshape(-1).astype(np.int64)
                   if "aim_bin_8" in z.files else np.zeros(n, dtype=np.int64))
        aim_dx = (z["aim_dx"].reshape(-1).astype(np.float32)
                  if "aim_dx" in z.files else None)
        aim_dy = (z["aim_dy"].reshape(-1).astype(np.float32)
                  if "aim_dy" in z.files else None)
        target_idx = (z["target_idx"].reshape(-1).astype(np.int64)
                      if "target_idx" in z.files else np.zeros(n, dtype=np.int64))
        has_order = (z["has_order"].reshape(-1).astype(bool)
                     if "has_order" in z.files else np.ones(n, dtype=bool))
        alive = (z["alive"].reshape(-1).astype(bool)
                 if "alive" in z.files else np.ones(n, dtype=bool))
        value_target = (z["value_target"].astype(np.float32)
                        if "value_target" in z.files else None)
    if value_target is not None:
        value_target = value_target.reshape(n) if value_target.size == n else None
    return {
        "obs": obs,
        "cmd": cmd,
        "aim_bin_8": aim_bin,
        "aim_dx": aim_dx,
        "aim_dy": aim_dy,
        "target_idx": target_idx,
        "has_order": has_order,
        "alive": alive,
        "value_target": value_target,
    }


def run_bc_warmup(
    model: ActorCriticSF,
    opt: torch.optim.Optimizer,
    dataset_path: str,
    epochs: int,
    batch_size: int,
    device,
    amp_ctx,
    mlf: "MLflowLogger",
    max_grad_norm: float = 0.5,
) -> Dict[str, float]:
    """Warm up ActorCriticSF with BC cross-entropy + aim regression before PPO."""
    data = load_bc_dataset(dataset_path, model.obs_dim)
    obs_np = data["obs"]
    cmd_np = data["cmd"]
    alive = data["alive"]
    finite = np.isfinite(obs_np).all(axis=1)
    cmd_valid = (cmd_np >= 0) & (cmd_np < model.num_cmd)
    keep = alive & finite & cmd_valid
    if not keep.any():
        raise SystemExit(f"BC dataset {dataset_path} has no valid alive samples for this model")
    idx = np.where(keep)[0]
    n = int(idx.shape[0])

    obs_t = torch.from_numpy(obs_np[idx]).float().to(device)
    cmd_t = torch.from_numpy(cmd_np[idx]).long().to(device)

    aim_bin_np = data["aim_bin_8"][idx]
    aim_bin_ok = (aim_bin_np >= 0) & (aim_bin_np < NUM_AIM8)
    has_order = data["has_order"][idx].astype(bool)
    aim_valid_np = has_order & aim_bin_ok
    aim_bin_safe = np.where(aim_bin_ok, aim_bin_np, 0).astype(np.int64)
    aim_mask_t = torch.from_numpy(aim_valid_np).to(device)
    aim_bin_t = torch.from_numpy(aim_bin_safe).long().to(device)

    dirs_np = np.asarray(ew.AIM_DIRS, dtype=np.float32)
    if data["aim_dx"] is not None and data["aim_dy"] is not None:
        aim_xy_np = np.stack([data["aim_dx"][idx], data["aim_dy"][idx]], axis=-1).astype(np.float32)
        bad = ~np.isfinite(aim_xy_np).all(axis=1)
        if bad.any():
            aim_xy_np[bad] = dirs_np[aim_bin_safe[bad]]
    else:
        aim_xy_np = dirs_np[aim_bin_safe]
    aim_xy_t = torch.from_numpy(aim_xy_np).float().to(device)
    dirs_t = torch.as_tensor(dirs_np, dtype=torch.float32, device=device)

    tgt_np = data["target_idx"][idx]
    tgt_valid_np = (has_order & aim_bin_ok & (tgt_np >= 0) & (tgt_np < model.num_target))
    tgt_mask_t = torch.from_numpy(tgt_valid_np).to(device)
    tgt_t = torch.from_numpy(np.where(tgt_valid_np, tgt_np, 0)).long().to(device)

    val_t = None
    val_mask_t = None
    if data["value_target"] is not None:
        val_np = data["value_target"][idx].astype(np.float32)
        val_mask_np = np.isfinite(val_np)
        val_t = torch.from_numpy(np.where(val_mask_np, val_np, 0.0)).float().to(device)
        val_mask_t = torch.from_numpy(val_mask_np).to(device)

    batch_size = max(1, min(int(batch_size), n))
    model.train()
    last_metrics: Dict[str, float] = {}
    print(
        f"[bc] dataset={dataset_path} samples={n:,} epochs={epochs} batch={batch_size} "
        f"cmd={model.num_cmd} target={model.num_target}",
        flush=True,
    )
    for epoch in range(1, max(0, int(epochs)) + 1):
        perm = torch.randperm(n, device=device)
        sum_loss = sum_cmd_l = sum_aim_l = sum_ref_l = sum_tgt_l = sum_val_l = 0.0
        sum_cmd_ok = sum_aim_ok = sum_tgt_ok = sum_top1_ok = 0.0
        aim_total = 0.0
        tgt_total = 0.0
        for s in range(0, n, batch_size):
            ii = perm[s : s + batch_size]
            nb = int(ii.shape[0])
            with amp_ctx():
                out = model(obs_t[ii])
                cmd_logits = out["cmd_logits"].float()
                loss_cmd = F.cross_entropy(cmd_logits, cmd_t[ii])
                pred_cmd = cmd_logits.argmax(dim=-1)
                cmd_ok = (pred_cmd == cmd_t[ii]).float()

                am = aim_mask_t[ii]
                aim_ok = torch.ones_like(cmd_ok)
                loss_aim = cmd_logits.sum() * 0.0
                loss_ref = cmd_logits.sum() * 0.0
                if bool(am.any().item()):
                    aim_logits = out["aim8_logits"].float()[am]
                    loss_aim = F.cross_entropy(aim_logits, aim_bin_t[ii][am])
                    aim_ok[am] = (aim_logits.argmax(dim=-1) == aim_bin_t[ii][am]).float()
                    base = dirs_t[aim_bin_t[ii][am]]
                    residual = ((aim_xy_t[ii][am] - base) / 0.25).clamp(-1.0, 1.0)
                    ref_pred = out["ref_mean"].float()[am]
                    loss_ref = F.mse_loss(ref_pred, residual)

                tm = tgt_mask_t[ii]
                tgt_ok = torch.ones_like(cmd_ok)
                loss_tgt = cmd_logits.sum() * 0.0
                if bool(tm.any().item()):
                    tgt_logits = out["target_logits"].float()[tm]
                    loss_tgt = F.cross_entropy(tgt_logits, tgt_t[ii][tm])
                    tgt_ok[tm] = (tgt_logits.argmax(dim=-1) == tgt_t[ii][tm]).float()

                loss_val = cmd_logits.sum() * 0.0
                if val_t is not None and val_mask_t is not None:
                    vm = val_mask_t[ii]
                    if bool(vm.any().item()):
                        loss_val = F.mse_loss(out["value"].float()[vm], val_t[ii][vm])

                loss = loss_cmd + 0.5 * loss_aim + loss_ref + 0.5 * loss_tgt + 0.1 * loss_val
            opt.zero_grad(set_to_none=True)
            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), max_grad_norm)
            opt.step()
            with torch.no_grad():
                top1_ok = cmd_ok * aim_ok * tgt_ok
                sum_loss += float(loss.item()) * nb
                sum_cmd_l += float(loss_cmd.item()) * nb
                sum_aim_l += float(loss_aim.item()) * nb
                sum_ref_l += float(loss_ref.item()) * nb
                sum_tgt_l += float(loss_tgt.item()) * nb
                sum_val_l += float(loss_val.item()) * nb
                sum_cmd_ok += float(cmd_ok.sum().item())
                sum_top1_ok += float(top1_ok.sum().item())
                n_am = int(am.sum().item())
                n_tm = int(tm.sum().item())
                if n_am > 0:
                    sum_aim_ok += float(aim_ok[am].sum().item())
                    aim_total += n_am
                if n_tm > 0:
                    sum_tgt_ok += float(tgt_ok[tm].sum().item())
                    tgt_total += n_tm
        metrics = {
            "bc/loss": sum_loss / max(n, 1),
            "bc/cmd_loss": sum_cmd_l / max(n, 1),
            "bc/aim_loss": sum_aim_l / max(n, 1),
            "bc/ref_loss": sum_ref_l / max(n, 1),
            "bc/target_loss": sum_tgt_l / max(n, 1),
            "bc/value_loss": sum_val_l / max(n, 1),
            "bc/cmd_acc": sum_cmd_ok / max(n, 1),
            "bc/aim_acc": sum_aim_ok / max(aim_total, 1.0),
            "bc/target_acc": sum_tgt_ok / max(tgt_total, 1.0),
            "bc/top1_action_acc": sum_top1_ok / max(n, 1),
            "bc/top1_acc": sum_top1_ok / max(n, 1),
        }
        last_metrics = metrics
        print(
            f"[bc {epoch:3d}/{epochs}] loss={metrics['bc/loss']:.4f} "
            f"cmd_l={metrics['bc/cmd_loss']:.4f} aim_l={metrics['bc/aim_loss']:.4f} "
            f"ref_l={metrics['bc/ref_loss']:.4f} tgt_l={metrics['bc/target_loss']:.4f} "
            f"cmd_acc={metrics['bc/cmd_acc']:.3f} aim_acc={metrics['bc/aim_acc']:.3f} "
            f"tgt_acc={metrics['bc/target_acc']:.3f} "
            f"top1_acc={metrics['bc/top1_action_acc']:.3f}",
            flush=True,
        )
        mlf.log_metrics(metrics, epoch)
    model.eval()
    return last_metrics


def run_teacher_bc_warmup(
    model: nn.Module,
    env: "ew.Dota2VecEnv",
    mode_int: int,
    use_entity: bool,
    lineup: Optional[List[int]],
    bc_steps: int,
    bc_epochs: int,
    batch_size: int,
    lr: float,
    device,
    amp_ctx,
    mlf: MLflowLogger,
    max_grad_norm: float = 0.5,
) -> Dict[str, float]:
    """On-GPU Behavioral Cloning warm-start from the scripted teacher (1v1 or 5v5, MLP or Entity)."""
    N = int(env.num_envs)
    A = int(env.agents_per_env)
    obs_dim = ew.D2_ENTITY_OBS_DIM if use_entity else ew.D2_OBS_DIM
    t0 = time.time()
    env.reset()
    buf_dtype = torch.bfloat16 if device.type == "cuda" else torch.float32
    obs_chunks = []
    cmd_chunks = []
    aim_chunks = []
    tgt_chunks = []
    # Collect diverse trajectories across early & mid-game (skip 1st step at fountain)
    stride = 2 if bc_steps >= 64 else 1
    total_sim_steps = bc_steps * stride
    for s in range(total_sim_steps):
        obs_160 = env.obs
        pol_obs = env.entity_obs if use_entity else obs_160
        if mode_int == ew.D2_MODE_5V5:
            bot = ew.scripted_5v5_policy(obs_160, lineup=lineup)
            cmd = bot["cmd"].to(device=device, dtype=torch.long)
            aim = bot["aim"].to(device=device, dtype=torch.float32)
            tgt = bot["target_idx"].to(device=device, dtype=torch.long)
        else:
            b0 = ew.scripted_sf_policy(obs_160[:, 0, :], player=0)
            b1 = ew.scripted_sf_policy(obs_160[:, 1, :], player=1)
            c0 = b0["cmd"][:, 0] if b0["cmd"].ndim > 1 else b0["cmd"]
            c1 = b1["cmd"][:, 0] if b1["cmd"].ndim > 1 else b1["cmd"]
            a0 = b0["aim"][:, 0] if b0["aim"].ndim > 2 else b0["aim"]
            a1 = b1["aim"][:, 0] if b1["aim"].ndim > 2 else b1["aim"]
            t0_ = b0["target_idx"][:, 0] if b0["target_idx"].ndim > 1 else b0["target_idx"]
            t1_ = b1["target_idx"][:, 0] if b1["target_idx"].ndim > 1 else b1["target_idx"]
            cmd = torch.stack([c0, c1], dim=1).to(device=device, dtype=torch.long)
            aim = torch.stack([a0, a1], dim=1).to(device=device, dtype=torch.float32)
            tgt = torch.stack([t0_, t1_], dim=1).to(device=device, dtype=torch.long)
        if s % stride == 0:
            obs_chunks.append(pol_obs.to(buf_dtype).reshape(-1, obs_dim))
            cmd_chunks.append(cmd.reshape(-1).clamp(0, model.num_cmd - 1))
            aim_chunks.append(aim.reshape(-1, 2))
            # Convert 5v5 enemy hero slot (5..9 for Radiant, 0..4 for Dire) to relative index 0..4
            tgt_enc = tgt.clone()
            if mode_int == ew.D2_MODE_5V5:
                slots = torch.arange(A, device=device, dtype=torch.long).view(1, A)
                is_hero_cmd = (cmd == ew.CMD_ATTACK_HERO)
                rel_enemy = torch.where(slots < 5, (tgt - 5).clamp(0, 4), tgt.clamp(0, 4))
                tgt_enc = torch.where(is_hero_cmd, rel_enemy, tgt_enc)
            tgt_chunks.append(tgt_enc.reshape(-1).clamp(0, model.num_target - 1))
        _, _, done = env.step((cmd, aim, tgt.to(torch.int32)))
        done_t = done.float()
        if bool((done_t > 0.5).any().item()):
            env.reset(done.detach().cpu().numpy().astype(np.uint8))

    obs_all = torch.cat(obs_chunks, dim=0)
    cmd_all = torch.cat(cmd_chunks, dim=0)
    aim_all = torch.cat(aim_chunks, dim=0)
    tgt_all = torch.cat(tgt_chunks, dim=0)
    del obs_chunks, cmd_chunks, aim_chunks, tgt_chunks
    n = int(obs_all.shape[0])

    dirs_t = torch.as_tensor(ew.AIM_DIRS, dtype=torch.float32, device=device)  # [8, 2]
    aim_norm = aim_all / aim_all.norm(dim=-1, keepdim=True).clamp_min(1e-6)
    aim_bin_all = (aim_norm @ dirs_t.T).argmax(dim=-1)
    aim_res_all = ((aim_norm - dirs_t[aim_bin_all]) / 0.25).clamp(-1.0, 1.0)
    uses_aim_all, uses_tgt_all = model._action_head_masks(cmd_all)

    bc_opt = torch.optim.AdamW(model.parameters(), lr=lr, eps=1e-5, weight_decay=0.01)
    mb = max(1, min(int(batch_size), n))
    print(f"[teacher-bc] collected {n:,} transitions in {time.time()-t0:.1f}s ({bc_steps}x{N}x{A}), training {bc_epochs} epochs...", flush=True)
    model.train()
    last_metrics: Dict[str, float] = {}
    for ep in range(1, bc_epochs + 1):
        perm = torch.randperm(n, device=device)
        s_loss = s_cmd_ok = s_aim_ok = s_tgt_ok = s_aim_n = s_tgt_n = 0.0
        for i in range(0, n, mb):
            ii = perm[i : i + mb]
            with amp_ctx():
                out = model(obs_all[ii].float())
                cmd_l = F.cross_entropy(out["cmd_logits"].float(), cmd_all[ii])
                am = uses_aim_all[ii] > 0.5
                tm = uses_tgt_all[ii] > 0.5
                aim_l = cmd_l * 0.0
                ref_l = cmd_l * 0.0
                tgt_l = cmd_l * 0.0
                if bool(am.any().item()):
                    aim_l = F.cross_entropy(out["aim8_logits"].float()[am], aim_bin_all[ii][am])
                    ref_l = F.mse_loss(out["ref_mean"].float()[am], aim_res_all[ii][am])
                if bool(tm.any().item()):
                    tgt_l = F.cross_entropy(out["target_logits"].float()[tm], tgt_all[ii][tm])
                loss = cmd_l + 0.5 * aim_l + 0.5 * ref_l + 0.5 * tgt_l
            bc_opt.zero_grad(set_to_none=True)
            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), max_grad_norm)
            bc_opt.step()
            with torch.no_grad():
                bsz = float(ii.shape[0])
                s_loss += float(loss.item()) * bsz
                s_cmd_ok += float((out["cmd_logits"].argmax(-1) == cmd_all[ii]).float().sum().item())
                if bool(am.any().item()):
                    s_aim_ok += float((out["aim8_logits"].argmax(-1)[am] == aim_bin_all[ii][am]).float().sum().item())
                    s_aim_n += float(am.sum().item())
                if bool(tm.any().item()):
                    s_tgt_ok += float((out["target_logits"].argmax(-1)[tm] == tgt_all[ii][tm]).float().sum().item())
                    s_tgt_n += float(tm.sum().item())
        last_metrics = {
            "teacher_bc/loss": s_loss / max(n, 1),
            "teacher_bc/cmd_acc": s_cmd_ok / max(n, 1),
            "teacher_bc/aim_acc": s_aim_ok / max(s_aim_n, 1.0),
            "teacher_bc/tgt_acc": s_tgt_ok / max(s_tgt_n, 1.0),
        }
        print(
            f"[teacher-bc {ep:2d}/{bc_epochs}] loss={last_metrics['teacher_bc/loss']:.4f} "
            f"cmd_acc={last_metrics['teacher_bc/cmd_acc']:.3f} aim_acc={last_metrics['teacher_bc/aim_acc']:.3f} "
            f"tgt_acc={last_metrics['teacher_bc/tgt_acc']:.3f}",
            flush=True,
        )
        mlf.log_metrics(last_metrics, ep)
    del obs_all, cmd_all, aim_all, tgt_all, aim_bin_all, aim_res_all, uses_aim_all, uses_tgt_all
    if device.type == "cuda":
        torch.cuda.empty_cache()
    env.reset()
    model.eval()
    return last_metrics


# ---------------------------------------------------------------------------
# Main PPO training loop
# ---------------------------------------------------------------------------
def parse_args():
    p = argparse.ArgumentParser(description="Self-Play PPO trainer for 1v1 Shadow Fiend / 5v5 Dota (dota2.c)")
    p.add_argument("--device", choices=["cpu", "cuda"], default="cpu")
    p.add_argument("--num-envs", type=int, default=None, help="parallel envs (default 8 cpu / 4096 cuda)")
    p.add_argument("--rollout-steps", type=int, default=None, help="env steps per update (default 16 cpu / 64 cuda)")
    p.add_argument("--updates", type=int, default=100, help="number of PPO updates")
    p.add_argument("--epochs", type=int, default=3, help="PPO epochs per update")
    p.add_argument("--minibatch-size", type=int, default=2048)
    p.add_argument("--lr", type=float, default=3e-4)
    p.add_argument("--lr-final", type=float, default=None, help="optional cosine-annealed final LR")
    p.add_argument("--gamma", type=float, default=0.99)
    p.add_argument("--lam", type=float, default=0.95)
    p.add_argument("--clip", type=float, default=0.2)
    p.add_argument("--vf-coef", type=float, default=0.5)
    p.add_argument("--ent-coef", type=float, default=0.01)
    p.add_argument("--ent-coef-final", type=float, default=None, help="optional linearly annealed final ent_coef")
    p.add_argument("--max-grad-norm", type=float, default=0.5)
    p.add_argument("--bf16", action="store_true", help="use bfloat16 autocast on CUDA")
    p.add_argument("--compile", action="store_true", help="compile model.forward with torch.compile(dynamic=True)")
    p.add_argument("--seed", type=int, default=42)
    p.add_argument("--map-path", type=str, default=None,
                   help="optional .d2map path (default: auto-detect build/dota_742.d2map, else synthetic mid arena)")
    p.add_argument("--mode", type=str, choices=["1v1", "5v5"], default="1v1",
                   help="game mode: 1v1 Shadow Fiend or full 5v5 Dota")
    p.add_argument("--arch", type=str, choices=["mlp", "entity"], default="mlp",
                   help="policy architecture: flat 160-dim MLP or OpenAI Five 6208-dim Entity-Attention")
    p.add_argument("--lineup", type=str, default=None,
                   help="comma-separated 10 hero_ids for 5v5 (slot 0..4 Radiant, 5..9 Dire)")
    p.add_argument("--snapshot-interval", type=int, default=10, help="updates between league opponent snapshots")
    p.add_argument("--league-frac", type=float, default=0.20)
    p.add_argument("--scripted-share", type=float, default=0.50,
                   help="fraction of league envs facing scripted opponent (rest face frozen snapshots)")
    p.add_argument("--teacher-bc-steps", type=int, default=0,
                   help="on-GPU scripted teacher BC rollout steps before PPO (0=off)")
    p.add_argument("--teacher-bc-epochs", type=int, default=6)
    p.add_argument("--teacher-bc-lr", type=float, default=1e-3)
    p.add_argument("--critic-warmup", type=int, default=0,
                   help="number of initial PPO updates that train ONLY the value function (prevents BC->PPO value shock)")
    p.add_argument("--resume-ckpt", type=str, default=None, help="optional checkpoint to warm-start weights")
    p.add_argument("--eval-interval", type=int, default=5)
    p.add_argument("--eval-envs", type=int, default=32)
    p.add_argument("--eval-max-steps", type=int, default=1800)
    p.add_argument("--checkpoint-dir", type=str, default=str(REPO_ROOT / "checkpoints"))
    p.add_argument("--mlflow-uri", type=str, default=os.environ.get("MLFLOW_TRACKING_URI", "http://127.0.0.1:18930/api/2.0/mlflow"))
    p.add_argument("--mlflow-experiment", type=str, default="dota2-c-rl")
    p.add_argument("--hf-repo", type=str, default="wolframko/dota-world-model")
    p.add_argument("--hf-path", type=str, default="checkpoints/dota2c_sf_ppo_best.pt")
    p.add_argument("--no-hf", action="store_true")
    p.add_argument("--metrics-jsonl", type=str, default=None, help="optional local JSONL file to append per-update metrics")
    p.add_argument("--bc-dataset", type=str, default=None,
                   help="optional .npz Behavioral Cloning dataset from rl/export_bc_dataset.py")
    p.add_argument("--bc-epochs", type=int, default=3,
                   help="BC warmup epochs before self-play PPO (used with --bc-dataset)")
    p.add_argument("--bc-batch-size", type=int, default=4096)
    p.add_argument("--smoke", action="store_true", help="fast smoke test (tiny rollout, 1 eval env, 1 update)")
    p.add_argument("--smoke-cpu", action="store_true",
                   help="2 fast CPU PPO updates with num_envs=4, rollout_steps=16, graceful without MLflow/HF")
    return p.parse_args()


def main():
    args = parse_args()
    torch.manual_seed(args.seed)
    np.random.seed(args.seed)

    if args.smoke_cpu:
        args.device = "cpu"
        args.num_envs = 4
        args.rollout_steps = 16
        args.updates = 2
        args.epochs = min(args.epochs, 1)
        args.eval_envs = min(args.eval_envs, 2)
        args.eval_max_steps = min(args.eval_max_steps, 180)
        args.eval_interval = 1

    use_cuda = args.device == "cuda"
    if use_cuda and not torch.cuda.is_available():
        print("CUDA requested but not available; falling back to CPU", flush=True)
        use_cuda = False
    device = torch.device("cuda" if use_cuda else "cpu")

    if args.smoke and not args.smoke_cpu:
        args.num_envs = args.num_envs if args.num_envs is not None else 4
        args.rollout_steps = args.rollout_steps if args.rollout_steps is not None else 8
        args.updates = min(args.updates, 2)
        args.epochs = min(args.epochs, 1)
        args.eval_envs = min(args.eval_envs, 2)
        args.eval_interval = 1
    if args.num_envs is None:
        args.num_envs = 4096 if use_cuda else 8
    if args.rollout_steps is None:
        args.rollout_steps = 64 if use_cuda else 16
    if use_cuda:
        args.bf16 = True
        torch.backends.cuda.matmul.allow_tf32 = True
        torch.backends.cudnn.allow_tf32 = True

    # Auto-detect build/dota_742.d2map when --map-path is not supplied
    if not args.map_path:
        auto_map = REPO_ROOT / "build" / "dota_742.d2map"
        if auto_map.exists():
            args.map_path = str(auto_map)
            print(f"[map] auto-detected {args.map_path}", flush=True)
        else:
            print("[map] build/dota_742.d2map not found; using synthetic mid arena", flush=True)
    elif not Path(args.map_path).exists():
        print(f"[warn] --map-path not found: {args.map_path}", flush=True)

    N = args.num_envs
    T = args.rollout_steps
    mode_int = ew.D2_MODE_5V5 if args.mode == "5v5" else ew.D2_MODE_1V1_SF
    lineup: Optional[List[int]] = None
    if args.lineup:
        try:
            lineup = [int(x.strip()) for x in str(args.lineup).split(",") if x.strip() != ""]
        except ValueError:
            raise SystemExit("--lineup must be 10 comma-separated integer hero ids")
        if len(lineup) != 10:
            raise SystemExit(f"--lineup needs 10 hero ids, got {len(lineup)}")
    elif mode_int == ew.D2_MODE_5V5:
        lineup = list(ew.DEFAULT_5V5_LINEUP)
    A = 10 if mode_int == ew.D2_MODE_5V5 else 2

    use_entity = (args.arch == "entity")
    obs_dim = ew.D2_ENTITY_OBS_DIM if use_entity else ew.D2_OBS_DIM
    if use_entity:
        import openai_five_net as o5  # noqa: E402
        model_kwargs = {"d_model": 192, "num_heads": 6, "hidden": 640}
        model = o5.OpenAIFiveNet(**model_kwargs).to(device)
    else:
        model_kwargs = {"obs_dim": ew.D2_OBS_DIM, "hidden": 512, "blocks": 2}
        if mode_int == ew.D2_MODE_5V5:
            model_kwargs.update(num_cmd=NUM_CMD_5V5, num_target=NUM_TARGET_5V5)
        model = ActorCriticSF(**model_kwargs).to(device)
    n_params = sum(p.numel() for p in model.parameters())
    if args.compile and device.type == "cuda":
        model.forward = torch.compile(model.forward, dynamic=True)  # type: ignore[method-assign]
        print("[init] torch.compile(model.forward, dynamic=True) enabled", flush=True)
    print(
        f"[init] {type(model).__name__} params={n_params:,} device={device} mode={args.mode} arch={args.arch} agents={A} "
        f"obs_dim={obs_dim} envs={N} rollout={T} updates={args.updates} lineup={lineup or 'default'} "
        f"{'smoke_cpu ' if args.smoke_cpu else ''}map={args.map_path or 'synthetic_mid'}",
        flush=True,
    )

    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, eps=1e-5, weight_decay=0.01)
    set_seed = args.seed
    env = ew.Dota2VecEnv(
        N, mode=mode_int, use_cuda=use_cuda, map_path=args.map_path,
        seed=set_seed, require_cuda=False, entity_obs=use_entity,
    )
    if mode_int == ew.D2_MODE_5V5 and lineup is not None:
        env.set_lineup(lineup)
    env.reset()
    if int(env.agents_per_env) != A:
        raise SystemExit(f"env agents_per_env={env.agents_per_env} does not match expected {A} for mode {args.mode}")

    ckpt_dir = Path(args.checkpoint_dir)
    ckpt_dir.mkdir(parents=True, exist_ok=True)
    if mode_int == ew.D2_MODE_5V5:
        best_path = ckpt_dir / "dota2c_5v5_ppo_best.pt"
        last_path = ckpt_dir / "dota2c_5v5_ppo_last.pt"
        if args.hf_path == "checkpoints/dota2c_sf_ppo_best.pt":
            args.hf_path = "checkpoints/dota2c_5v5_ppo_best.pt"
    else:
        best_path = ckpt_dir / "dota2c_sf_ppo_best.pt"
        last_path = ckpt_dir / "dota2c_sf_ppo_last.pt"

    run_params = {
        "algo": "selfplay_ppo_5v5" if mode_int == ew.D2_MODE_5V5 else "selfplay_ppo_sf",
        "mode": args.mode,
        "agents_per_env": A,
        "lineup": ",".join(str(x) for x in lineup) if lineup else "default",
        "device": str(device),
        "num_envs": N,
        "rollout_steps": T,
        "updates": args.updates,
        "lr": args.lr,
        "gamma": args.gamma,
        "lam": args.lam,
        "clip": args.clip,
        "n_params": n_params,
        "num_cmd": model.num_cmd,
        "num_target": model.num_target,
        "obs_dim": obs_dim,
        "arch": args.arch,
        "hidden": model_kwargs.get("hidden", model_kwargs.get("d_model", 192)),
        "blocks": model_kwargs.get("blocks", 2),
        "league_frac": args.league_frac,
        "seed": args.seed,
        "map_path": args.map_path or "synthetic_mid",
        "bc_dataset": args.bc_dataset or "",
        "bc_epochs": int(args.bc_epochs) if args.bc_dataset else 0,
        "smoke_cpu": bool(args.smoke_cpu),
    }
    mlf_timeout = 2.0 if args.smoke_cpu else 5.0
    mlf = MLflowLogger(
        args.mlflow_uri, args.mlflow_experiment,
        f"sf-ppo-{time.strftime('%Y%m%d-%H%M%S')}", run_params, timeout=mlf_timeout,
    )
    hf = HFUploader(None if args.no_hf else args.hf_repo)
    amp_ctx = (lambda: torch.autocast(device_type="cuda", dtype=torch.bfloat16)) if (use_cuda and args.bf16) else (lambda: _NullCtx())

    # Optional resume from checkpoint
    if args.resume_ckpt and Path(args.resume_ckpt).exists():
        ck = torch.load(args.resume_ckpt, map_location=device, weights_only=False)
        model.load_state_dict(ck["model_state_dict"], strict=True)
        print(f"[init] resumed weights from {args.resume_ckpt}", flush=True)

    # Optional Behavioral Cloning warmup BEFORE self-play PPO / league snapshot.
    if args.bc_dataset:
        if int(args.bc_epochs) <= 0:
            raise SystemExit("--bc-epochs must be > 0 when --bc-dataset is provided")
        if not Path(args.bc_dataset).exists():
            raise SystemExit(f"BC dataset not found: {args.bc_dataset}")
        run_bc_warmup(
            model, opt, args.bc_dataset, int(args.bc_epochs), int(args.bc_batch_size),
            device, amp_ctx, mlf, max_grad_norm=float(args.max_grad_norm),
        )

    if int(args.teacher_bc_steps) > 0:
        run_teacher_bc_warmup(
            model, env, mode_int, use_entity, lineup,
            bc_steps=int(args.teacher_bc_steps),
            bc_epochs=int(args.teacher_bc_epochs),
            batch_size=int(args.bc_batch_size),
            lr=float(args.teacher_bc_lr),
            device=device,
            amp_ctx=amp_ctx,
            mlf=mlf,
            max_grad_norm=float(args.max_grad_norm),
        )

    league_cls = type(model)
    league = LeaguePool(model_kwargs, device, max_models=4, model_cls=league_cls)
    league.add_snapshot(model)  # initial frozen copy (post-BC when BC warmup ran)

    # Per-env league assignment: (1-league_frac) self-play, league_frac vs scripted + frozen snapshots
    n_league = int(round(N * args.league_frac))
    if N >= 4 and args.league_frac > 0:
        n_league = max(1, n_league)
    else:
        n_league = 0
    selfplay_idx = np.arange(0, N - n_league)
    league_idx = np.arange(N - n_league, N)
    n_scripted_league = int(round(n_league * max(0.0, min(1.0, float(args.scripted_share)))))
    # league env opponent source: -1 = scripted bot, >=0 = frozen model index
    league_opp_src = np.full(N, -2, dtype=np.int64)  # -2 = self-play both
    if n_league > 0:
        for j, ei in enumerate(league_idx):
            league_opp_src[ei] = -1 if (j < n_scripted_league) else ((j - n_scripted_league) % max(len(league.models), 1))

    # Rollout buffers on GPU when possible
    buf_dtype = torch.bfloat16 if (use_cuda and args.bf16) else torch.float32
    obs_buf = torch.zeros((T, N, A, obs_dim), dtype=buf_dtype, device=device)
    cmd_buf = torch.zeros((T, N, A), dtype=torch.long, device=device)
    aim8_buf = torch.zeros((T, N, A), dtype=torch.long, device=device)
    ref_buf = torch.zeros((T, N, A, 2), dtype=torch.float32, device=device)
    tgt_buf = torch.zeros((T, N, A), dtype=torch.long, device=device)
    logp_buf = torch.zeros((T, N, A), dtype=torch.float32, device=device)
    val_buf = torch.zeros((T, N, A), dtype=torch.float32, device=device)
    rew_buf = torch.zeros((T, N, A), dtype=torch.float32, device=device)
    done_buf = torch.zeros((T, N), dtype=torch.float32, device=device)
    valid_buf = torch.zeros((T, N, A), dtype=torch.float32, device=device)

    best_metric = -1e9
    best_winrate = -1.0
    global_step = 0
    t_start = time.time()

    try:
        for update in range(1, args.updates + 1):
            frac = float(update - 1) / max(float(args.updates - 1), 1.0)
            cur_lr = float(args.lr)
            if args.lr_final is not None:
                cur_lr = float(args.lr_final) + 0.5 * (float(args.lr) - float(args.lr_final)) * (1.0 + math.cos(math.pi * frac))
                for pg_ in opt.param_groups:
                    pg_["lr"] = cur_lr
            cur_ent_coef = float(args.ent_coef)
            if args.ent_coef_final is not None:
                cur_ent_coef = float(args.ent_coef) + (float(args.ent_coef_final) - float(args.ent_coef)) * frac

            # refresh league opponent assignment at the start of each rollout
            if n_league > 0:
                L = len(league.models)
                for j, ei in enumerate(league_idx):
                    league_opp_src[ei] = -1 if (j < n_scripted_league) else ((j - n_scripted_league) % max(L, 1))

            model.eval()
            ep_rew_accum = torch.zeros(N, dtype=torch.float32, device=device)
            ep_done_accum = 0.0
            ep_count = 0.0

            for t in range(T):
                obs_160 = env.obs
                obs = env.entity_obs if use_entity else obs_160  # [N,A,obs_dim] zero-copy view
                with torch.no_grad(), amp_ctx():
                    act = model.act(obs)
                # Factorized env tuple from latest policy
                cmd, aim, tgt = policy_outputs_to_env_tuple(act, device, agent_count=A, mode=mode_int)

                valid = torch.ones((N, A), dtype=torch.float32, device=device)
                if n_league > 0:
                    li = torch.as_tensor(league_idx, dtype=torch.long, device=device)
                    if mode_int == ew.D2_MODE_5V5:
                        # League envs: Dire team (slots 5..9) is scripted or a frozen
                        # pool policy; only Radiant learner slots 0..4 are trained.
                        valid[li, 5:10] = 0.0
                        script_sel = np.where(league_opp_src[league_idx] == -1)[0]
                        if len(script_sel) > 0:
                            s_env = torch.as_tensor(league_idx[script_sel], dtype=torch.long, device=device)
                            bot = ew.scripted_5v5_policy(obs_160[s_env, 5:10, :], team=1, lineup=lineup)
                            cmd[s_env, 5:10] = bot["cmd"].to(device=device, dtype=cmd.dtype)
                            aim[s_env, 5:10] = bot["aim"].to(device=device, dtype=aim.dtype)
                            tgt[s_env, 5:10] = bot["target_idx"].to(device=device, dtype=tgt.dtype)
                        for mi, frozen in enumerate(league.models):
                            sel = np.where(league_opp_src[league_idx] == mi)[0]
                            if len(sel) == 0:
                                continue
                            s_env = torch.as_tensor(league_idx[sel], dtype=torch.long, device=device)
                            with torch.no_grad(), amp_ctx():
                                fact = frozen.act(obs[s_env, 5:10, :])
                            c2, a2, tg2 = policy_outputs_to_env_tuple(
                                fact, device, agent_count=5, mode=mode_int, slot_offset=5
                            )
                            cmd[s_env, 5:10] = c2.to(cmd.dtype)
                            aim[s_env, 5:10] = a2.to(aim.dtype)
                            tgt[s_env, 5:10] = tg2.to(tgt.dtype)
                    else:
                        # League envs: opponent (slot 1) is scripted or frozen pool model;
                        # only learner slot 0 transitions are trained.
                        valid[li, 1] = 0.0
                        # scripted bot for src == -1
                        script_sel = np.where(league_opp_src[league_idx] == -1)[0]
                        if len(script_sel) > 0:
                            s_env = torch.as_tensor(league_idx[script_sel], dtype=torch.long, device=device)
                            bot = ew.scripted_sf_policy(obs_160[s_env, 1, :], player=1)
                            cmd[s_env, 1] = bot["cmd"][:, 0].to(device=device, dtype=cmd.dtype)
                            aim[s_env, 1] = bot["aim"][:, 0].to(device=device, dtype=aim.dtype)
                            tgt[s_env, 1] = bot["target_idx"][:, 0].to(device=device, dtype=tgt.dtype)
                        # frozen pool models for src >= 0
                        for mi, frozen in enumerate(league.models):
                            sel = np.where(league_opp_src[league_idx] == mi)[0]
                            if len(sel) == 0:
                                continue
                            s_env = torch.as_tensor(league_idx[sel], dtype=torch.long, device=device)
                            with torch.no_grad(), amp_ctx():
                                fact = frozen.act(obs[s_env, 1:2, :])
                            c2, a2, tg2 = policy_outputs_to_env_tuple(fact, device, agent_count=1)
                            # slot 1 uses hero target 0 (enemy of Dire)
                            tg2 = tg2.clone()
                            tg2[fact["cmd"] == ew.CMD_ATTACK_HERO] = 0
                            cmd[s_env, 1] = c2[:, 0].to(cmd.dtype)
                            aim[s_env, 1] = a2[:, 0].to(aim.dtype)
                            tgt[s_env, 1] = tg2[:, 0].to(tgt.dtype)
                        # fix hero target for slot 0 stays 5
                obs_buf[t] = obs.to(buf_dtype)
                cmd_buf[t] = act["cmd"]
                aim8_buf[t] = act["aim8"]
                ref_buf[t] = act["ref"]
                tgt_buf[t] = act["target"]
                logp_buf[t] = act["logprob"].float()
                val_buf[t] = act["value"].float()
                valid_buf[t] = valid

                obs_next, rew, done = env.step((cmd, aim, tgt))
                rew_t = rew.float()
                done_t = done.float()
                rew_buf[t] = rew_t * valid
                done_buf[t] = done_t
                ep_rew_accum += rew_t[:, 0]
                ep_done_accum += float(done_t.sum().item())
                ep_count += float(done_t.sum().item())

                if bool((done_t > 0.5).any().item()):
                    done_np = done.detach().cpu().numpy().astype(np.uint8)
                    env.reset(done_np)

            # bootstrap value for GAE
            with torch.no_grad(), amp_ctx():
                next_val = model.forward(env.entity_obs if use_entity else env.obs)["value"].float()

            # GAE per slot
            adv_buf = torch.zeros((T, N, A), dtype=torch.float32, device=device)
            gae = torch.zeros((N, A), dtype=torch.float32, device=device)
            for t in reversed(range(T)):
                nonterminal = 1.0 - done_buf[t].unsqueeze(-1)
                next_v = next_val if t == T - 1 else val_buf[t + 1]
                delta = rew_buf[t] + args.gamma * next_v * nonterminal - val_buf[t]
                gae = delta + args.gamma * args.lam * nonterminal * gae
                adv_buf[t] = gae
            ret_buf = adv_buf + val_buf

            # flatten valid transitions
            mask = valid_buf.reshape(-1) > 0.5
            n_valid = int(mask.sum().item())
            if n_valid == 0:
                print("[warn] no valid transitions", flush=True)
                continue
            f_obs = obs_buf.reshape(-1, obs_dim)[mask]
            f_cmd = cmd_buf.reshape(-1)[mask]
            f_aim8 = aim8_buf.reshape(-1)[mask]
            f_ref = ref_buf.reshape(-1, 2)[mask]
            f_tgt = tgt_buf.reshape(-1)[mask]
            f_old_logp = logp_buf.reshape(-1)[mask]
            f_adv = adv_buf.reshape(-1)[mask]
            f_ret = ret_buf.reshape(-1)[mask]
            f_adv = (f_adv - f_adv.mean()) / (f_adv.std(unbiased=False) + 1e-8)

            model.train()
            mb = min(args.minibatch_size, max(1, n_valid))
            idx_all = torch.randperm(n_valid, device=device)
            total_pg = total_v = total_ent = total_kl = total_clip = 0.0
            nb = 0
            for _epoch in range(args.epochs):
                perm = idx_all[torch.randperm(n_valid, device=device)]
                for s in range(0, n_valid, mb):
                    ii = perm[s : s + mb]
                    with amp_ctx():
                        new_logp, new_val, ent = model.evaluate_actions(
                            f_obs[ii].float(), f_cmd[ii], f_aim8[ii], f_ref[ii], f_tgt[ii]
                        )
                        log_ratio = new_logp.float() - f_old_logp[ii]
                        ratio = log_ratio.exp()
                        surr1 = ratio * f_adv[ii]
                        surr2 = torch.clamp(ratio, 1.0 - args.clip, 1.0 + args.clip) * f_adv[ii]
                        policy_loss = -torch.min(surr1, surr2).mean()
                        v_loss = F.mse_loss(new_val.float(), f_ret[ii])
                        ent_mean = ent.float().mean()
                        if update <= int(args.critic_warmup):
                            loss = args.vf_coef * v_loss
                        else:
                            loss = policy_loss + args.vf_coef * v_loss - cur_ent_coef * ent_mean
                    opt.zero_grad(set_to_none=True)
                    loss.backward()
                    nn.utils.clip_grad_norm_(model.parameters(), args.max_grad_norm)
                    opt.step()
                    with torch.no_grad():
                        total_pg += float(policy_loss.item())
                        total_v += float(v_loss.item())
                        total_ent += float(ent_mean.item())
                        total_kl += float((f_old_logp[ii] - new_logp.float()).mean().item())
                        total_clip += float(((ratio - 1.0).abs() > args.clip).float().mean().item())
                    nb += 1

            global_step += 1
            dt = time.time() - t_start
            sps = (global_step * T * N) / max(dt, 1e-6)
            metrics = {
                "train/policy_loss": total_pg / max(nb, 1),
                "train/value_loss": total_v / max(nb, 1),
                "train/entropy": total_ent / max(nb, 1),
                "train/approx_kl": total_kl / max(nb, 1),
                "train/clip_frac": total_clip / max(nb, 1),
                "train/lr": cur_lr,
                "train/ent_coef": cur_ent_coef,
                "train/steps_per_sec": sps,
                "train/episodes_per_iter": ep_done_accum,
                "train/mean_ep_return_radiant": float(ep_rew_accum.mean().item()),
                "rollout/valid_transitions": n_valid,
            }

            # league / scripted snapshot stats
            if n_league > 0:
                league_ep_return = float(ep_rew_accum[league_idx].mean().item()) if ep_rew_accum.numel() > 0 else 0.0
                metrics["league/mean_return_learner"] = league_ep_return / max(args.rollout_steps, 1)

            eval_metrics = {}
            if update % max(args.eval_interval, 1) == 0 or update == args.updates or args.smoke:
                eval_metrics = evaluate_vs_scripted(
                    model,
                    num_envs=args.eval_envs,
                    use_cuda=use_cuda,
                    max_steps=args.eval_max_steps,
                    map_path=args.map_path,
                    seed=args.seed + 777 + update,
                    mode=mode_int,
                    lineup=lineup,
                    entity_obs=use_entity,
                )
                metrics.update(eval_metrics)
                winrate = eval_metrics["eval/winrate"]
                metric = 10.0 * winrate + 0.05 * eval_metrics["eval/mean_reward"] - 0.0001 * eval_metrics["eval/mean_steps"]
                if metric > best_metric:
                    best_metric = metric
                    best_winrate = winrate
                    ckpt = {
                        "model_state_dict": model.state_dict(),
                        "model_kwargs": model_kwargs,
                        "obs_layout": "dota2c_entity_obs_v1" if use_entity else "dota2c_obs_v1",
                        "update": update,
                        "global_step": global_step,
                        "eval_winrate": winrate,
                        "eval_mean_reward": eval_metrics["eval/mean_reward"],
                        "args": vars(args),
                    }
                    torch.save(ckpt, best_path)
                    if hf.upload_best(str(best_path), args.hf_path):
                        mlf.log_tags({"hf_best": f"{args.hf_repo}/{args.hf_path}@{update}"})

            mlf.log_metrics(metrics, update)
            if args.metrics_jsonl:
                try:
                    with open(args.metrics_jsonl, "a", encoding="utf-8") as mf:
                        mf.write(json.dumps({"step": update, **metrics}) + "\n")
                except Exception:
                    pass
            msg = (
                f"[upd {update:4d}/{args.updates}] sps={sps:8.0f} pg={metrics['train/policy_loss']:.4f} "
                f"vl={metrics['train/value_loss']:.4f} ent={metrics['train/entropy']:.3f} "
                f"kl={metrics['train/approx_kl']:.4f} clip={metrics['train/clip_frac']:.3f}"
            )
            if eval_metrics:
                msg += f" | eval_wr={eval_metrics['eval/winrate']:.3f} best_wr={best_winrate:.3f}"
            print(msg, flush=True)

            # checkpoint + league snapshot
            if update % args.snapshot_interval == 0 or update == args.updates:
                torch.save(
                    {
                        "model_state_dict": model.state_dict(),
                        "model_kwargs": model_kwargs,
                        "obs_layout": "dota2c_obs_v1",
                        "update": update,
                        "global_step": global_step,
                        "optimizer_state_dict": opt.state_dict(),
                        "args": vars(args),
                    },
                    last_path,
                )
                if league is not None:
                    league.add_snapshot(model)
    finally:
        try:
            env.close()
        except Exception:
            pass
        mlf.finish()
        print(f"[done] best_winrate={best_winrate:.3f} elapsed={time.time() - t_start:.1f}s", flush=True)


class _NullCtx:
    def __enter__(self):
        return None

    def __exit__(self, *a):
        return False


if __name__ == "__main__":
    main()
