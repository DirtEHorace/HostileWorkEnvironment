#!/usr/bin/env python3
"""Headless component, gameplay, and multiplayer checks; optionally name individual suites."""

import argparse
import os
from pathlib import Path
import re
import selectors
import subprocess
import tempfile
import time


ROOT = Path(__file__).resolve().parents[1]
SCRIPT_CHECKS = {
    "catalog": ("component_catalog.gd", b"COMPONENT CATALOG: PASS"),
    "projectiles": ("component_projectile.gd", b"COMPONENT PROJECTILE: 0 failures"),
    "arena": ("component_arena.gd", b"COMPONENT ARENA PASS"),
    "components": ("component_integration.gd", b"COMPONENT INTEGRATION PASS"),
    "drops": ("remake_drops.gd", b"REMAKE DROPS PASS"),
    "bot-components": ("bot_components.gd", b"Bot component checks: PASS"),
}
SUITES = (*SCRIPT_CHECKS, "gameplay", "bots", "network", "network-state")
ERROR = re.compile(rb"\b(?:SCRIPT ERROR|ERROR|Parse Error)\b")


def run_suite(name, args):
    started = time.monotonic()
    processes, output = {}, {}
    failure = None
    complete = False
    joined_at = None
    paired = name in ("network", "network-state")
    scripted = name in SCRIPT_CHECKS or name in ("gameplay", "bots", "network-state")
    base = ["--script", "res://tests/remake_smoke.gd"] if scripted else ["remake/Rumble.tscn"]
    marker = b"REMAKE TEST PASS" if scripted else b"RUMBLE SMOKE PASS"
    if name in SCRIPT_CHECKS:
        filename, marker = SCRIPT_CHECKS[name]
        base = ["--script", "res://tests/" + filename]
    with tempfile.TemporaryDirectory(prefix="remake-tests-") as user_dir, selectors.DefaultSelector() as selector:
        def launch(role, flags):
            process = subprocess.Popen(
                [args.godot, "--headless", "--path", ".", *base, "--", *flags],
                cwd=ROOT, env=dict(os.environ, XDG_DATA_HOME=str(Path(user_dir) / role)),
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            )
            processes[role] = process
            output[role] = bytearray()
            os.set_blocking(process.stdout.fileno(), False)
            selector.register(process.stdout, selectors.EVENT_READ, role)

        def drain(wait):
            for key, _ in selector.select(wait):
                chunk = os.read(key.fd, 65536)
                if chunk:
                    output[key.data].extend(chunk)
                else:
                    selector.unregister(key.fileobj)

        try:
            flags = ["--dedicated-server", f"--port={args.port}"] if paired else (["--test-bots"] if name == "bots" else [])
            launch("server" if paired else "standalone", flags)
            while time.monotonic() - started < args.timeout:
                drain(0.05)
                if any(ERROR.search(data) for data in output.values()):
                    failure = "Godot emitted errors"
                    break
                if paired and len(processes) == 1 and b"Dedicated server ready on UDP" in output["server"]:
                    launch("client", ["--test-client" if scripted else "--join=127.0.0.1", f"--port={args.port}"])
                if name == "network":
                    if b"Rumble joined:" in output.get("client", b"") and joined_at is None:
                        joined_at = time.monotonic()
                    if any(process.poll() is not None for process in processes.values()):
                        failure = "network peer exited before observation completed"
                        break
                    if joined_at is not None and time.monotonic() - joined_at >= 10.0:
                        complete = True
                        break
                else:
                    exited = [role for role, process in processes.items() if process.poll() is not None]
                    if exited:
                        drain(0)
                        if any(processes[role].returncode != 0 or marker not in output[role] for role in exited):
                            failure = "process exited without zero status and success marker"
                            break
                        if len(exited) == (2 if paired else 1):
                            complete = True
                            break
            if not complete and failure is None:
                failure = f"wall-clock timeout ({args.timeout:g}s)"
        except OSError as error:
            failure = str(error)
        finally:
            for process in processes.values():
                if process.poll() is None:
                    process.terminate()
            deadline = time.monotonic() + 3.0
            while any(process.poll() is None for process in processes.values()) and time.monotonic() < deadline:
                drain(0.05)
            for process in processes.values():
                if process.poll() is None:
                    process.kill()
                    failure = "forced kill after shutdown timeout"
                process.wait()
            while selector.get_map():
                drain(0.05)
            for process in processes.values():
                process.stdout.close()
        if any(ERROR.search(data) for data in output.values()):
            failure = "Godot emitted errors (including shutdown)"
        if any(process.returncode > 0 for process in processes.values()):
            failure = failure or "nonzero process exit"
        passed = complete and failure is None
        print(f"{'PASS' if passed else 'FAIL'} {name} ({time.monotonic() - started:.1f}s)" + (f": {failure}" if failure else ""), flush=True)
        if args.verbose or not passed:
            for role, data in output.items():
                print(f"--- {name}/{role} ---\n{data.decode('utf-8', errors='replace')}")
        return passed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("suites", nargs="*", metavar="SUITE")
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    parser.add_argument("--port", type=int, default=17877)
    parser.add_argument("--timeout", type=float, default=90.0)
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args()
    if not 1024 <= args.port <= 65535:
        parser.error("--port must be between 1024 and 65535")
    if not 0 < args.timeout < float("inf"):
        parser.error("--timeout must be finite and positive")
    if any(name not in SUITES for name in args.suites):
        parser.error("suites: " + ", ".join(SUITES))
    try:
        results = [run_suite(name, args) for name in args.suites or SUITES]
    except KeyboardInterrupt:
        return 130
    print(f"{sum(results)}/{len(results)} suites passed")
    return 0 if all(results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
