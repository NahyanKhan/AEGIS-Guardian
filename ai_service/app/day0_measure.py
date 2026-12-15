"""Run from the repository root with python ai_service/app/day0_measure.py."""

import argparse
import ctypes
from datetime import datetime
import gc
import json
import math
from pathlib import Path
import platform
import re
import subprocess
import sys
from time import perf_counter

import numpy as np
import openvino as ov

try:
    import psutil
except ImportError:
    psutil = None


MODELS = Path("ai_service/models")
CACHE = Path("ai_service/cache")
REPORT = Path("contract/benchmark.json")
SHAPE = (8, 32, 16)
PROMPT = "Give a brief tactical update. Eight drones approach the plaza. Six civilians need a safe route to shelter."


def raise_priority():
    if sys.platform != "win32":
        return
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.GetCurrentProcess.restype = ctypes.c_void_p
    kernel.SetPriorityClass.argtypes = [ctypes.c_void_p, ctypes.c_uint32]
    ABOVE_NORMAL_PRIORITY_CLASS = 0x00008000
    if not kernel.SetPriorityClass(kernel.GetCurrentProcess(), ABOVE_NORMAL_PRIORITY_CLASS):
        print("Priority unchanged:", ctypes.WinError(ctypes.get_last_error()), file=sys.stderr)


def start_battery_query():
    if sys.platform != "win32":
        return None
    command = (
        r"Get-CimInstance -Namespace root\wmi -ClassName BatteryStatus -OperationTimeoutSec 2 "
        "| Select-Object -First 1 PowerOnline,Charging,Discharging,RemainingCapacity "
        "| ConvertTo-Json -Compress"
    )
    try:
        return subprocess.Popen(
            ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", command],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, creationflags=subprocess.CREATE_NO_WINDOW,
        )
    except OSError:
        return None


def battery_result(query):
    if query is None:
        return None
    try:
        output, _ = query.communicate(timeout=0.2)
        return json.loads(output) if output.strip() else None
    except subprocess.TimeoutExpired:
        query.kill()
        query.communicate()
    except (ValueError, OSError):
        pass
    return None


def predictor_model():
    path = MODELS / "predictor_day0.xml"
    if not (path.is_file() and path.with_suffix(".bin").is_file()):
        import torch
        from torch import nn

        torch.manual_seed(0)

        class Predictor(nn.Module):
            def __init__(self):
                super().__init__()
                self.network = nn.Sequential(
                    nn.Conv1d(16, 32, 3, padding=1), nn.ReLU(),
                    nn.Conv1d(32, 32, 3, padding=1), nn.ReLU(),
                    nn.AdaptiveAvgPool1d(1), nn.Flatten(), nn.Linear(32, 12),
                )

            def forward(self, batch):
                logits = self.network(batch.transpose(1, 2))
                return logits[:, :6], logits[:, 6:]

        example = torch.zeros(SHAPE, dtype=torch.float32)
        model = ov.convert_model(Predictor().eval(), example_input=example)
        model.reshape({0: list(SHAPE)})
        ov.save_model(model, path)
    return path


def measure_predictor(core, path, dev, runs, batch):
    config = {"CACHE_DIR": str(CACHE / f"pred_{dev.lower()}")}
    start = perf_counter()
    compiled = core.compile_model(str(path), dev, config)
    load = perf_counter() - start
    if tuple(compiled.input().shape) != SHAPE or compiled.input().element_type != ov.Type.f32:
        raise ValueError("Expected a static float32 [8,32,16] predictor input")
    request = compiled.create_infer_request()
    for _ in range(20):
        request.infer(batch)
    samples = []
    for _ in range(runs):
        start = perf_counter()
        request.infer(batch)
        samples.append((perf_counter() - start) * 1000)
    return dict(compile_load_s=load, runs=runs, mean_ms=float(np.mean(samples)),
                p50_ms=float(np.percentile(samples, 50)), p95_ms=float(np.percentile(samples, 95)))


def measure_narrator(dev):
    import openvino_genai as genai

    path = MODELS / ("qwen_1.5b_int4" if dev == "GPU" else "qwen_1.5b_npu")
    if not path.is_dir():
        raise FileNotFoundError(str(path))
    pipeline_config = {"CACHE_DIR": str(CACHE / f"llm_{dev.lower()}")}
    if dev == "NPU":
        pipeline_config.update(MAX_PROMPT_LEN=512, MIN_RESPONSE_LEN=64)
    start = perf_counter()
    pipe = genai.LLMPipeline(str(path), dev, pipeline_config)
    load = perf_counter() - start
    try:
        pipe.generate([PROMPT], max_new_tokens=40, do_sample=False)
        samples = []
        for _ in range(3):
            result = pipe.generate([PROMPT], max_new_tokens=40, do_sample=False)
            metrics = result.perf_metrics
            samples.append({
                "ttft_ms": metrics.get_ttft().mean,
                "tpot_ms": metrics.get_tpot().mean,
                "tokens_per_s": metrics.get_throughput().mean,
                "generate_ms": metrics.get_generate_duration().mean,
            })
        means = {key: sum(row[key] for row in samples) / len(samples) for key in samples[0]}
        if not all(math.isfinite(value) and value > 0 for value in means.values()):
            raise ValueError(f"Invalid generation metrics: {means}")
        rss = psutil.Process().memory_info().rss / 2**20 if psutil else None
        return dict(load_s=load, runs=len(samples), rss_mb=rss, **means)
    finally:
        del pipe


def benchmark_devices(devices, measure):
    results = {}
    for dev in devices:
        print(f"Measuring {dev} ...", flush=True)
        try:
            results[dev] = measure(dev)
        except Exception as exc:
            message = re.sub(r"(?i)[a-z]:[\\/][^\r\n]*", "<local path>", str(exc))
            results[dev] = {"error": f"{type(exc).__name__}: {message}"}
            print(dev, results[dev]["error"], file=sys.stderr)
        gc.collect()
    return results


def summary(role, results, fields, rank):
    if not results:
        return
    print(f"\n{role:<12}" + "".join(f"{key:>14}" for key in fields))
    successful = {}
    for dev, data in results.items():
        if "error" in data:
            print(f"{dev:<12} failed")
            continue
        successful[dev] = data
        print(f"{dev:<12}" + "".join(
            f"{data[key]:14.3f}" if data[key] is not None else f"{'n/a':>14}" for key in fields
        ))
    if successful:
        best = min(successful, key=lambda dev: successful[dev][rank])
        print(f"Recommended {role}: {best} (lowest measured {rank})")
    else:
        print(f"No successful {role} measurement.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--skip-llm", action="store_true")
    parser.add_argument("--skip-predictor", action="store_true")
    parser.add_argument("--runs", type=int, default=2000)
    args = parser.parse_args()
    if args.runs < 1 or (args.skip_llm and args.skip_predictor):
        parser.error("Select at least one benchmark and a positive run count.")
    if not Path("contract/config.json").is_file():
        parser.error("Run from the repository root.")
    raise_priority()
    MODELS.mkdir(exist_ok=True)
    CACHE.mkdir(exist_ok=True)
    query = start_battery_query()
    core = ov.Core()
    memory = psutil.virtual_memory() if psutil else None
    report = {
        "measured_at": datetime.now().astimezone().isoformat(),
        "machine": platform.node(),
        "devices": core.available_devices,
        "ram_gb": {"total": memory.total / 2**30, "free": memory.available / 2**30} if memory else None,
        "predictor": {}, "narrator": {},
    }
    print(report["machine"], report["measured_at"], report["devices"], flush=True)
    if not args.skip_predictor:
        print("Predictor", flush=True)
        try:
            path = predictor_model()
            batch = np.random.default_rng(0).standard_normal(SHAPE, dtype=np.float32)
            report["predictor"] = benchmark_devices(
                ["CPU", "GPU", "NPU"], lambda dev: measure_predictor(core, path, dev, args.runs, batch)
            )
        except Exception as exc:
            report["predictor"] = {"setup": {"error": str(exc)}}
            print("Predictor setup failed:", exc, file=sys.stderr)
    if not args.skip_llm:
        print("Narrator", flush=True)
        report["narrator"] = benchmark_devices(["GPU", "NPU"], measure_narrator)
    report["battery_status"] = battery_result(query)
    previous = json.loads(REPORT.read_text(encoding="utf-8")) if REPORT.exists() else {}
    previous.update(report)
    temporary = REPORT.with_suffix(".json.tmp")
    temporary.write_text(json.dumps(previous, indent=2, allow_nan=False) + "\n", encoding="utf-8")
    temporary.replace(REPORT)
    summary("predictor", report["predictor"], ["compile_load_s", "mean_ms", "p50_ms", "p95_ms"], "p95_ms")
    summary("narrator", report["narrator"],
            ["load_s", "ttft_ms", "tpot_ms", "tokens_per_s", "generate_ms", "rss_mb"], "generate_ms")


if __name__ == "__main__":
    main()
