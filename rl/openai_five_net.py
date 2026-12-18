"""Entity-attention actor-critic for the observation ABI in dota2_entity_obs.h."""

import torch
from torch import nn
from torch.distributions import Categorical, Independent, Normal


D2_ENTITY_MAX = 128
D2_ENTITY_FEAT = 48
D2_GLOBAL_FEAT = 64
D2_ENTITY_OBS_DIM = D2_GLOBAL_FEAT + D2_ENTITY_MAX * D2_ENTITY_FEAT
NUM_CMD_FULL = 24
NUM_AIM8 = 8
NUM_TARGET_FULL = D2_ENTITY_MAX


def _masked_attention(layer, query, keys, key_padding_mask):
    if query.shape[0] == 0:
        return query
    output, _ = layer(
        query, keys, keys, key_padding_mask=key_padding_mask, need_weights=False,
    )
    return output


class _ResidualBlock(nn.Module):
    def __init__(self, width):
        super().__init__()
        self.mlp = nn.Sequential(
            nn.LayerNorm(width), nn.Linear(width, width), nn.SiLU(),
            nn.Linear(width, width),
        )

    def forward(self, x):
        return x + self.mlp(x)


class _PointerHead(nn.Module):
    def __init__(self, d_model):
        super().__init__()
        self.query = nn.Linear(d_model, d_model, bias=False)
        self.key = nn.Linear(d_model, d_model, bias=False)
        self.index_bias = nn.Parameter(torch.zeros(NUM_TARGET_FULL))
        self.scale = d_model ** -0.5

    def forward(self, actor, entities, ent_mask):
        query = self.query(actor).unsqueeze(-1)
        scores = torch.bmm(self.key(entities), query).squeeze(-1)
        # Item and ability commands can use an index even if its entity slot is empty.
        return (scores.float() * self.scale).masked_fill(~ent_mask, 0.0) + self.index_bias


class OpenAIFiveNet(nn.Module):
    """Factored PPO policy with the same output contract as ActorCriticSF."""

    def __init__(self, d_model: int = 192, num_heads: int = 6, hidden: int = 640):
        super().__init__()
        self.obs_dim = D2_ENTITY_OBS_DIM
        self.num_cmd = NUM_CMD_FULL
        self.num_target = NUM_TARGET_FULL
        self.global_encoder = nn.Sequential(
            nn.Linear(D2_GLOBAL_FEAT, d_model), nn.LayerNorm(d_model), nn.SiLU(),
        )
        self.entity_encoder = nn.Sequential(
            nn.Linear(D2_ENTITY_FEAT, d_model), nn.LayerNorm(d_model), nn.SiLU(),
        )
        self.entity_attention = nn.MultiheadAttention(d_model, num_heads, batch_first=True)
        self.entity_ffn = nn.Sequential(
            nn.LayerNorm(d_model),
            nn.Linear(d_model, 4 * d_model),
            nn.SiLU(),
            nn.Linear(4 * d_model, d_model),
        )
        self.entity_norm = nn.LayerNorm(d_model)
        self.global_attention = nn.MultiheadAttention(d_model, num_heads, batch_first=True)
        self.trunk = nn.Sequential(
            nn.Linear(2 * d_model, hidden), nn.LayerNorm(hidden), nn.SiLU(),
            _ResidualBlock(hidden), _ResidualBlock(hidden),
        )
        self.actor = nn.Sequential(nn.LayerNorm(hidden), nn.Linear(hidden, d_model), nn.SiLU())
        self.critic = nn.Sequential(nn.LayerNorm(hidden), nn.Linear(hidden, d_model), nn.SiLU())
        self.cmd_head = nn.Linear(d_model, self.num_cmd)
        self.aim8_head = nn.Linear(d_model, NUM_AIM8)
        self.aim_ref_mean = nn.Linear(d_model, 2)
        self.aim_ref_logstd = nn.Parameter(torch.zeros(2))
        self.target_head = _PointerHead(d_model)
        self.value_head = nn.Linear(d_model, 1)

    def forward(self, obs):
        """Map observations of shape [..., 6208] to factored logits and values."""
        lead = obs.shape[:-1]
        flat = obs.reshape(-1, obs.shape[-1])
        global_x, entities = flat.split((D2_GLOBAL_FEAT, D2_ENTITY_MAX * D2_ENTITY_FEAT), dim=-1)
        entities = entities.reshape(-1, D2_ENTITY_MAX, D2_ENTITY_FEAT)
        ent_mask = entities[..., 0] > 0.5
        hidden_slots = ~ent_mask.unsqueeze(-1)
        dtype = self.global_encoder[0].weight.dtype
        global_q = self.global_encoder(global_x.to(dtype)).unsqueeze(1)
        entities = self.entity_encoder(entities.masked_fill(hidden_slots, 0.0).to(dtype))
        entities = entities.masked_fill(hidden_slots, 0.0)

        # A zero sentinel gives empty observations a legal key without exposing any entity slot.
        has_entities = ent_mask.any(dim=-1, keepdim=True)
        key_padding_mask = torch.cat((~ent_mask, has_entities), dim=-1)
        sentinel = entities.new_zeros((entities.shape[0], 1, entities.shape[-1]))
        keys = torch.cat((entities, sentinel), dim=1)
        entities = entities + _masked_attention(self.entity_attention, entities, keys, key_padding_mask)
        entities = self.entity_norm(entities + self.entity_ffn(entities))
        entities = entities.masked_fill(hidden_slots, 0.0)

        keys = torch.cat((entities, sentinel), dim=1)
        context = _masked_attention(self.global_attention, global_q, keys, key_padding_mask)
        context = context.squeeze(1).masked_fill(~has_entities, 0.0)
        features = self.trunk(torch.cat((global_q.squeeze(1), context), dim=-1))
        actor = self.actor(features)
        return {
            "cmd_logits": self.cmd_head(actor).reshape(*lead, self.num_cmd),
            "aim8_logits": self.aim8_head(actor).reshape(*lead, NUM_AIM8),
            "ref_mean": self.aim_ref_mean(actor).float().tanh().reshape(*lead, 2),
            "ref_logstd": self.aim_ref_logstd.float().clamp(-3.0, 0.0).expand(*lead, 2),
            "target_logits": self.target_head(actor, entities, ent_mask).reshape(*lead, self.num_target),
            "value": self.value_head(self.critic(features)).reshape(lead),
        }

    @staticmethod
    def _action_head_masks(cmd: torch.Tensor):
        """Conditional OpenAI Five factored masks: only pay logp/entropy on active sub-heads."""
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

    @staticmethod
    def _distributions(out):
        ref_std = out["ref_logstd"].exp()
        return (
            Categorical(logits=out["cmd_logits"].float()),
            Categorical(logits=out["aim8_logits"].float()),
            Independent(Normal(out["ref_mean"], ref_std), 1),
            Categorical(logits=out["target_logits"].float()),
        )

    @torch.no_grad()
    def act(self, obs, deterministic: bool = False):
        out = self.forward(obs)
        if deterministic:
            cmd = out["cmd_logits"].argmax(dim=-1)
            aim8 = out["aim8_logits"].argmax(dim=-1)
            ref = out["ref_mean"]
            target = out["target_logits"].argmax(dim=-1)
            logp = torch.zeros_like(cmd, dtype=torch.float32)
        else:
            cmd_dist, aim8_dist, ref_dist, target_dist = self._distributions(out)
            cmd = cmd_dist.sample()
            aim8 = aim8_dist.sample()
            ref = ref_dist.sample()
            target = target_dist.sample()
            uses_aim, uses_tgt = self._action_head_masks(cmd)
            logp = (
                cmd_dist.log_prob(cmd)
                + uses_aim * (aim8_dist.log_prob(aim8) + ref_dist.log_prob(ref))
                + uses_tgt * target_dist.log_prob(target)
            )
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
        cmd_dist, aim8_dist, ref_dist, target_dist = self._distributions(out)
        uses_aim, uses_tgt = self._action_head_masks(cmd)
        logp = (
            cmd_dist.log_prob(cmd)
            + uses_aim * (aim8_dist.log_prob(aim8) + ref_dist.log_prob(ref))
            + uses_tgt * target_dist.log_prob(target)
        )
        entropy = (
            cmd_dist.entropy()
            + uses_aim * (aim8_dist.entropy() + ref_dist.entropy())
            + uses_tgt * target_dist.entropy()
        )
        return logp, out["value"], entropy


if __name__ == "__main__":
    torch.manual_seed(0)
    net = OpenAIFiveNet().eval()
    globals_ = torch.randn(2, 3, D2_GLOBAL_FEAT)
    entities = torch.randn(2, 3, D2_ENTITY_MAX, D2_ENTITY_FEAT)
    entities[..., 0] = 0.0
    entities[0, :, :5, 0] = 1.0
    perturbed = entities.clone()
    perturbed[..., 1:] = perturbed[..., 1:].masked_fill(entities[..., :1] == 0, float("nan"))
    obs = torch.cat((globals_, entities.flatten(-2)), dim=-1)
    perturbed_obs = torch.cat((globals_, perturbed.flatten(-2)), dim=-1)
    with torch.inference_mode():
        expected = net(obs)
        actual = net(perturbed_obs)
        for name, output in expected.items():
            assert torch.isfinite(output).all(), name
            assert torch.equal(
                output.contiguous().view(torch.uint8),
                actual[name].contiguous().view(torch.uint8),
            ), name
        actions = net.act(perturbed_obs)
        logp, value, entropy = net.evaluate_actions(
            obs, actions["cmd"], actions["aim8"], actions["ref"], actions["target"],
        )
        assert torch.equal(logp, actions["logprob"])
        assert torch.equal(value, actions["value"])
        assert torch.isfinite(entropy).all()
    print("Masked-entity and PPO action self-test passed.")
