"""Train and export the Day 0 tactical model using synthetic encounter histories."""

from datetime import datetime
import json
from time import perf_counter

import numpy as np
import openvino as ov
import torch
from torch import nn

if __package__:
    from . import predictor_schema as spec
else:
    import predictor_schema as spec


class TacticalPredictorCNN(nn.Module):
    def __init__(self):
        super().__init__()
        self.encoder = nn.Sequential(
            nn.Conv1d(spec.NUM_FEATURES, 48, 3, padding=1), nn.ReLU(),
            nn.Conv1d(48, 64, 3, padding=1), nn.ReLU(),
            nn.AdaptiveAvgPool1d(1), nn.Flatten(),
        )
        self.action_head = nn.Linear(64, len(spec.ACTIONS))
        self.intent_head = nn.Linear(64, len(spec.INTENTS))

    def forward(self, history):
        encoded = self.encoder(history.transpose(1, 2))
        return self.action_head(encoded), self.intent_head(encoded)


def encounters():
    rng = np.random.default_rng(42)
    count = 10_000
    ticks = spec.SEQ_LEN
    x = np.zeros((count, ticks, spec.NUM_FEATURES), dtype=np.float32)
    archetype = rng.integers(4, size=count)  # Drone, Vanguard, Titan Grunt, Saboteur
    intent = rng.integers(6, size=count)
    time = np.linspace(-1, 1, ticks)

    def trajectory(center, slope=0.0):
        base = np.broadcast_to(center, (count,)) + rng.uniform(-0.075, 0.075, count)
        noise = rng.normal(0, 0.025, (count, ticks))
        return (base[:, None] + np.asarray(slope).reshape(-1, 1) * time + noise).clip(0, 1)

    def flags(probability):
        return rng.random((count, ticks)) < probability[:, None]

    x[:, :, 0] = trajectory(np.choose(intent, [.16, .82, .4, .46, .72, .54]),
                            np.choose(intent, [-.09, .02, 0, .06, .13, -.03]))
    angle = rng.uniform(-np.pi, np.pi, (count, 1)) + rng.uniform(-.5, .5, (count, 1)) * time
    x[:, :, 1] = np.sin(angle)
    x[:, :, 2] = np.cos(angle)
    x[:, :, 3] = trajectory(np.where(intent == 4, .13, rng.uniform(.52, .95, count)))
    x[:, :, 4] = trajectory(np.choose(intent, [.7, .68, .5, .34, .23, .84]), -.08)
    injured = rng.random(count) < .18
    x[:, :, 5] = trajectory(np.where(injured, .13, rng.uniform(.55, .95, count)), -.06)
    cooldown = rng.random(count) < .32
    x[:, :, 6] = trajectory(np.where(cooldown, .83, .17), -.12)
    x[:, :, 7] = flags(np.where(intent <= 1, .74, .04))
    x[:, :, 8] = flags(np.where(intent == 3, .72, .045))
    x[:, :, 9] = flags(np.where(intent == 2, .83, .025))
    x[:, :, 10] = flags(np.choose(archetype, [.25, .22, .08, .66]))
    near = rng.random(count) < np.choose(archetype, [.1, .12, .14, .72])
    x[:, :, 11] = trajectory(np.where(near, .12, .75), -.05)
    x[:, :, 12] = trajectory(rng.random(count))
    x[:, :, 13:] = np.eye(3)[np.choose(archetype, [0, 1, 1, 2])][:, None, :]

    # Priority order: survival, objective defense, countering blocks, then positioning.
    action = np.select(
        [injured, near, (intent == 2) & cooldown, intent == 2,
         archetype == 0, cooldown, archetype == 3],
        [3, 5, 4, 1, 2, 4, 1], default=0,
    )
    return torch.from_numpy(x), torch.tensor(action, dtype=torch.long), torch.tensor(intent)


def train():
    start = perf_counter()
    torch.manual_seed(42)
    torch.set_num_threads(4)
    torch.use_deterministic_algorithms(True)
    x, actions, intents = encounters()
    split = 8000
    model = TacticalPredictorCNN()
    optimizer = torch.optim.Adam(model.parameters(), lr=.004)
    loss = nn.CrossEntropyLoss()
    for _ in range(12):
        for ids in torch.randperm(split).split(128):
            a, i = model(x[ids])
            objective = loss(a, actions[ids]) + loss(i, intents[ids])
            optimizer.zero_grad(set_to_none=True)
            objective.backward()
            optimizer.step()
    model.eval()
    with torch.no_grad():
        a, i = model(x[split:])
        metrics = {
            "action_accuracy": (a.argmax(1) == actions[split:]).sum().item() / 2000,
            "intent_accuracy": (i.argmax(1) == intents[split:]).sum().item() / 2000,
            "training_s": perf_counter() - start,
        }
    print(metrics, flush=True)
    if min(metrics["action_accuracy"], metrics["intent_accuracy"]) <= .85:
        raise RuntimeError("Validation gate failed")
    return model, x[split:], metrics


def export(model, validation, metrics):
    path = spec.MODEL_PATH
    path.parent.mkdir(exist_ok=True, parents=True)
    ir = ov.convert_model(model, example_input=torch.zeros(spec.SHAPE, dtype=torch.float32),
                          input=list(spec.SHAPE))
    for output, name in zip(ir.outputs, ("action_logits", "intent_logits")):
        output.tensor.set_names({name})
    ov.save_model(ir, path, compress_to_fp16=False)
    compiled = ov.Core().compile_model(str(path), "CPU", {"INFERENCE_PRECISION_HINT": "f32"})
    if tuple(compiled.input().shape) != spec.SHAPE or compiled.input().element_type != ov.Type.f32:
        raise RuntimeError("IR input does not match the static float32 contract")
    diff = 0.0
    with torch.no_grad():
        for batch in validation.split(spec.BATCH_SIZE):
            actual = compiled(batch.numpy())
            for index, expected in enumerate(model(batch)):
                error = float(np.abs(actual[index] - expected.numpy()).max())
                if not error < 1e-4:
                    raise RuntimeError(f"CPU parity failed: {error}")
                diff = max(diff, error)
    metadata = dict(metrics, max_abs_diff=diff, feature_names=spec.FEATURE_NAMES,
                    actions=spec.ACTIONS, intents=spec.INTENTS, input_shape=spec.SHAPE,
                    timestamp=datetime.now().astimezone().isoformat(), seed=42,
                    training_samples=8000, validation_samples=2000, dataset="synthetic")
    path.with_name("enemy_predictor_meta.json").write_text(
        json.dumps(metadata, indent=2) + "\n", encoding="utf-8"
    )
    print("CPU parity max_abs_diff:", diff)


if __name__ == "__main__":
    spec.raise_priority()
    export(*train())
