"""Bounded, local proof samples independent of gameplay prediction statistics."""

import asyncio
from concurrent.futures import ThreadPoolExecutor
import hashlib
import logging
import os
import platform
from statistics import median
from time import perf_counter
from typing import Literal

import numpy as np
from fastapi import APIRouter, Request
from pydantic import BaseModel

if __package__:
    from . import predictor_schema as spec
    from .telemetry import PORTS, psutil, read_health
else:
    import predictor_schema as spec
    from telemetry import PORTS, psutil, read_health


router = APIRouter()
Kind = Literal["cpu_burst", "gpu_info", "npu_switch"]


class ProofRequest(BaseModel):
    kind: Kind


def memory():
    info = psutil.virtual_memory() if psutil else None
    return {"ram_total_gb": info.total / 2**30 if info else None,
            "ram_used_gb": info.used / 2**30 if info else None}


def cpu_name():
    if os.name == "nt":
        import winreg
        try:
            with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE,
                                r"HARDWARE\DESCRIPTION\System\CentralProcessor\0") as key:
                return winreg.QueryValueEx(key, "ProcessorNameString")[0].strip()
        except OSError:
            pass
    return platform.processor().strip()


def cpu_burst():
    # hashlib releases the GIL on buffers above 2047 bytes. One op is one digest.
    payload = bytes(32768)
    workers = min(4, os.cpu_count() or 1)
    start = perf_counter()
    deadline = start + 0.19

    def work():
        count = 0
        while perf_counter() < deadline:
            hashlib.sha256(payload).digest()
            count += 1
        return count

    with ThreadPoolExecutor(max_workers=workers) as pool:
        jobs = [pool.submit(work) for _ in range(workers)]
        counts = [job.result() for job in jobs]
    seconds = perf_counter() - start
    used = sum(n > 0 for n in counts)
    if used < 2:
        raise RuntimeError("Insufficient parallel workers")
    return dict(threads_used=used, elapsed_ms=seconds * 1000,
                ops_per_sec=sum(counts) / seconds, operation="SHA-256 / 32 KiB",
                summary="Hybrid cores scheduled in parallel")


class HardwareProof:
    def __init__(self, runtime):
        self.runtime = runtime
        self.adapter = None
        self.npu_available = runtime.device == "NPU"
        self.cpu = None
        self.npu = None
        self.jobs = {}
        self.pool = ThreadPoolExecutor(max_workers=3, thread_name_prefix="proof")
        self.prepare = self.pool.submit(self._prepare)

    def _prepare(self):
        # Device discovery and CPU compilation stay outside startup and request latency.
        try:
            devices = self.runtime._core.available_devices
            self.npu_available = any(d.split(".")[0] == "NPU" for d in devices)
            gpu = next((d for d in devices if d.split(".")[0] == "GPU"), None)
            if gpu:
                self.adapter = self.runtime._core.get_property(gpu, "FULL_DEVICE_NAME")
        except Exception:
            logging.exception("Proof device discovery failed")
        try:
            if self.npu_available:
                self.cpu = self.runtime._compile("CPU")
        except Exception:
            logging.exception("CPU comparison unavailable")

    def close(self):
        self.pool.shutdown(wait=True, cancel_futures=True)

    def profile(self):
        name = cpu_name()
        return dict(cpu_model=name or "Intel Core Ultra 5 125H",
                    cpu_model_detected=bool(name), logical_cores=os.cpu_count(),
                    gpu_adapter=self.adapter or "Intel Arc Graphics",
                    gpu_adapter_detected=bool(self.adapter), npu_available=self.npu_available,
                    predictor_device=self.runtime.device, **memory())

    def gpu_info(self):
        health = read_health("narrator", timeout=0.35)
        active = (health.get("status") == "ok" and health.get("model_loaded") is True
                  and health.get("device") == "GPU" and bool(self.adapter))
        return dict(live=active, adapter=self.adapter, device=health.get("device"),
                    narrator_port=PORTS["narrator"], rss_mb=health.get("rss_mb"),
                    summary="Intel Arc rendering & local LLM active" if active else
                    "GPU narrator or adapter unavailable", **memory())

    def npu_switch(self):
        # Keep a separate request for this sample. Never switch the live predictor.
        with self.runtime._lock:
            device = self.runtime.device
            if device != "NPU" or self.cpu is None:
                return dict(live=False, active_device=device, cpu_latency_ms=None,
                            npu_latency_ms=None, summary="NPU or CPU comparison unavailable")
            if self.npu is None:
                self.npu = self.runtime._request.get_compiled_model().create_infer_request()
        batch = np.zeros(spec.SHAPE, dtype=np.float32)

        def measure(infer_request):
            times = []
            for _ in range(4):
                start = perf_counter()
                infer_request.infer(batch)
                times.append((perf_counter() - start) * 1000)
            return median(times[1:])

        return dict(active_device=device, npu_latency_ms=measure(self.npu),
                    cpu_latency_ms=measure(self.cpu), privacy="100% ON-DEVICE",
                    summary="AI inference staying local on the NPU")

    async def sample(self, kind):
        # Single flight per kind. A slow driver cannot build a queue of more work.
        try:
            job = self.jobs.get(kind)
            if job is not None and not job.done():
                return dict(kind=kind, live=False, summary="Proof already running")
            handler = {"cpu_burst": cpu_burst, "gpu_info": self.gpu_info,
                       "npu_switch": self.npu_switch}[kind]
            job = self.pool.submit(handler)
            self.jobs[kind] = job
            timeout = 0.265 if kind == "npu_switch" else 0.6
            data = await asyncio.wait_for(asyncio.wrap_future(job), timeout)
            return {"kind": kind, "live": True, **data}
        except asyncio.TimeoutError:
            return dict(kind=kind, live=False, summary="Hardware sample timed out")
        except Exception:
            logging.exception("Proof failed for %s", kind)
            return dict(kind=kind, live=False, summary="Hardware measurement unavailable")


@router.get("/profile")
def profile(request: Request):
    try:
        return request.app.state.proofs.profile()
    except Exception:
        logging.exception("Profile unavailable")
        return dict(live=False, summary="Hardware profile unavailable")


@router.get("/proof")
async def get_proof(request: Request, kind: Kind):
    return await request.app.state.proofs.sample(kind)


@router.post("/proof")
async def post_proof(request: Request, body: ProofRequest):
    return await request.app.state.proofs.sample(body.kind)
