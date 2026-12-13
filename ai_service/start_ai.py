"""Start and supervise the two local AEGIS inference services."""

import argparse
import ctypes
import os
import signal
import socket
import subprocess
import sys
from threading import Event, Thread
from time import monotonic

if __package__:
    from .app.telemetry import CONFIG, PORTS, ROOT, URLS, get_system_telemetry, read_health
else:
    from app.telemetry import CONFIG, PORTS, ROOT, URLS, get_system_telemetry, read_health


def ready(health):
    return health.get("status") == "ok" and health.get("model_loaded") is True


def guard_windows_children():
    """Keep the process tree together even if Windows forcibly terminates the launcher."""
    from ctypes import wintypes as win

    class BasicLimits(ctypes.Structure):
        _fields_ = [
            ("process_time", ctypes.c_int64), ("job_time", ctypes.c_int64),
            ("flags", win.DWORD), ("min_working_set", ctypes.c_size_t),
            ("max_working_set", ctypes.c_size_t), ("active_processes", win.DWORD),
            ("affinity", ctypes.c_size_t), ("priority", win.DWORD), ("scheduling", win.DWORD),
        ]

    class ExtendedLimits(ctypes.Structure):
        _fields_ = [
            ("basic", BasicLimits), ("io_counters", ctypes.c_uint64 * 6),
            ("memory_limits_and_peaks", ctypes.c_size_t * 4),
        ]

    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.CreateJobObjectW.restype = win.HANDLE
    kernel.SetInformationJobObject.argtypes = [win.HANDLE, ctypes.c_int, ctypes.c_void_p, win.DWORD]
    kernel.AssignProcessToJobObject.argtypes = [win.HANDLE, win.HANDLE]
    kernel.GetCurrentProcess.restype = win.HANDLE
    kernel.CloseHandle.argtypes = [win.HANDLE]
    job = kernel.CreateJobObjectW(None, None)
    if not job:
        raise ctypes.WinError(ctypes.get_last_error())
    limits = ExtendedLimits()
    limits.basic.flags = 0x2000  # JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
    if not (kernel.SetInformationJobObject(job, 9, ctypes.byref(limits), ctypes.sizeof(limits))
            and kernel.AssignProcessToJobObject(job, kernel.GetCurrentProcess())):
        error = ctypes.WinError(ctypes.get_last_error())
        kernel.CloseHandle(job)
        raise error
    # Children inherit job membership, but only this process owns the handle.
    # Windows closes it on exit, after the normal graceful shutdown path.


def check_ports():
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as probe:
        probe.bind((CONFIG["udp_predict_host"], CONFIG["udp_predict_port"]))
    if len(set(PORTS.values())) != len(PORTS):
        raise ValueError("Predictor and narrator require distinct ports")
    for name, port in PORTS.items():
        with socket.socket() as probe:
            if sys.platform == "win32":
                probe.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
            try:
                probe.bind(("127.0.0.1", port))
            except OSError as exc:
                raise OSError(f"{name} port {port} unavailable: {exc}") from exc


def print_banner(states):
    system = get_system_telemetry()
    ram = "unavailable"
    if system["ram_used_gb"] is not None:
        ram = f"{system['ram_used_gb']:.2f}/{system['ram_total_gb']:.2f} GiB"
    services = " | ".join(
        f"{name.capitalize()} {URLS[name]} ({state['device']})" for name, state in states.items()
    )
    udp = f"{CONFIG['udp_predict_host']}:{CONFIG['udp_predict_port']}"
    print(f"AEGIS AI READY | {services} | UDP {udp} | RAM {ram}", flush=True)


def stop_children(children):
    for child in children.values():
        if child.poll() is None:
            try:
                if sys.platform == "win32":
                    child.send_signal(signal.CTRL_BREAK_EVENT)
                else:
                    child.terminate()
            except OSError:
                # Windows console events are unavailable in some detached hosts.
                child.terminate()
    for child in children.values():
        try:
            child.wait(timeout=5)
        except subprocess.TimeoutExpired:
            child.kill()
            child.wait()


def supervise(stop):
    check_ports()
    if sys.platform == "win32":
        guard_windows_children()
    children = {}
    flags = subprocess.CREATE_NEW_PROCESS_GROUP if sys.platform == "win32" else 0
    try:
        for name in PORTS:
            if stop.is_set():
                return 0
            script = ROOT / "ai_service/app" / f"{name}_server.py"
            children[name] = subprocess.Popen(
                [sys.executable, str(script)], cwd=ROOT, creationflags=flags,
                stdin=subprocess.DEVNULL,
            )
        deadline = monotonic() + 45
        announced = False
        while not stop.is_set():
            for name, child in children.items():
                if child.poll() is not None:
                    raise RuntimeError(f"{name} exited with code {child.returncode}")
            if not announced:
                states = {}
                for name in PORTS:
                    remaining = deadline - monotonic()
                    if remaining <= 0:
                        raise TimeoutError("Services did not become ready within 45 seconds")
                    states[name] = read_health(name, min(0.5, remaining))
                if all(ready(state) for state in states.values()):
                    print_banner(states)
                    announced = True
            stop.wait(0.25)
        return 0
    finally:
        stop_children(children)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-only", action="store_true", help="Check existing services and exit.")
    parser.add_argument("--stop-on-eof", action="store_true",
                        help="Shut down when a supervising process closes stdin.")
    args = parser.parse_args()
    if args.check_only:
        states = {name: read_health(name) for name in PORTS}
        for name, state in states.items():
            print(name, URLS[name], "ready" if ready(state) else "unavailable")
        return 0 if all(ready(state) for state in states.values()) else 1

    stop = Event()
    for sig in (signal.SIGINT, signal.SIGTERM):
        signal.signal(sig, lambda *_: stop.set())
    if sys.platform == "win32":
        signal.signal(signal.SIGBREAK, lambda *_: stop.set())
    if args.stop_on_eof:
        def watch_parent():
            # Use an unbuffered descriptor so interpreter shutdown never waits on stdin.
            while os.read(sys.stdin.fileno(), 1):
                pass
            stop.set()

        Thread(target=watch_parent, daemon=True).start()
    try:
        return supervise(stop)
    except (RuntimeError, OSError, ValueError) as exc:
        print(f"AEGIS AI: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
