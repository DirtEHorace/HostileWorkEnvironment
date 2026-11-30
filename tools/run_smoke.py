#!/usr/bin/env python3
"""Run headless Godot smoke suites, retaining all process output in memory.

Usage: python3 tools/run_smoke.py [spawns map-layout audio chaos listen dedicated polish]
Network smoke flags select fixed UDP ports 7778 (listen) and 7779 (dedicated).
Exit codes: 0 passed, 1 suite failure, 2 invalid arguments, 130 interrupted.
"""

import argparse
import os
from pathlib import Path
import re
import selectors
import subprocess
import sys
import tempfile
import time


ROOT = Path(__file__).resolve().parents[1]
SUITES = {
    "spawns": ("--smoke-spawns", "Spawn smoke test skipped the blocked marker and selected"),
    "map-layout": ("--smoke-map-layout", "Map layout smoke reached four stalls, sealed office corners, and validated 32 removable lights"),
    "audio": ("--smoke-audio", "Audio smoke test loaded the library and exercised local, spatial, and looping playback"),
    "chaos": ("--smoke-chaos", "Chaos smoke applied and restored blackout, sprinklers, low gravity, and mass policy"),
    "listen": ("--host-network-smoke", "Network round smoke synchronized recap, reset, countdown, and automatic restart"),
    "dedicated": ("--dedicated-network-smoke", "Dedicated network smoke passed without a local server player"),
    "polish": (None, "Polish smoke passed"),
}
ERROR = re.compile(rb"\b(?:SCRIPT ERROR|ERROR)\b")


def run_suite(name, godot, timeout, verbose):
    flag, success = SUITES[name]
    processes = []
    output = {}
    failure = None
    completed = False
    success_since = None
    started = time.monotonic()
    # Settings writes from UI tests must not touch the developer's saved preferences.
    with tempfile.TemporaryDirectory(prefix="hwe-smoke-") as user_dir, selectors.DefaultSelector() as selector:
        def launch(role, arguments):
            env = dict(os.environ, XDG_DATA_HOME=str(Path(user_dir) / role))
            process = subprocess.Popen(
                [godot, "--headless", "--path", str(ROOT), *arguments],
                cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            )
            processes.append((role, process))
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
            paired = name in ("listen", "dedicated")
            launch("host" if paired else "standalone", ["--", flag] if flag else ["--script", "res://tests/polish_smoke.gd"])
            while True:
                drain(0.05)
                if any(ERROR.search(data) for data in output.values()):
                    failure = "Godot emitted SCRIPT ERROR or ERROR"
                    break
                if time.monotonic() - started >= timeout:
                    failure = f"wall-clock timeout ({timeout:g}s)"
                    break
                if paired and len(processes) == 1:
                    ready = b"Hosting Hostile Work Environment listen server on UDP" if name == "listen" else b"Dedicated server ready on"
                    if ready in output["host"]:
                        join = "--join-network-smoke=127.0.0.1" if name == "listen" else "--join-dedicated-network-smoke=127.0.0.1"
                        launch("client", ["--", join])
                role = "host" if name == "dedicated" else "client" if paired else "standalone"
                marker_seen = success.encode() in output.get(role, b"")
                if name == "dedicated":
                    marker_seen = marker_seen and b"Dedicated smoke client highlighted and picked up an authoritative prop" in output.get("client", b"")
                if marker_seen and success_since is None:
                    success_since = time.monotonic()
                bad_exits = [(label, process.returncode) for label, process in processes if process.poll() not in (None, 0)]
                if bad_exits:
                    failure = f"nonzero process exit: {bad_exits}"
                    break
                # The --script test promises an explicit zero exit, not just a marker.
                if marker_seen and time.monotonic() - success_since >= 0.15 and (name != "polish" or processes[0][1].poll() == 0):
                    completed = True
                    break
                exited = [(role, process.returncode) for role, process in processes if process.poll() is not None]
                if exited:
                    # Drain any last buffered bytes before judging an early exit.
                    drain(0)
                    if any(ERROR.search(data) for data in output.values()):
                        failure = "Godot emitted SCRIPT ERROR or ERROR"
                    elif not paired and exited[0][1] == 0 and success.encode() in output[role]:
                        completed = True
                    else:
                        failure = f"process exited before completion: {exited}"
                    break
        except OSError as error:
            failure = str(error)
        finally:
            # Signal both peers before waiting, so one cannot run on after its partner.
            for _, process in processes:
                if process.poll() is None:
                    process.terminate()
            deadline = time.monotonic() + 3.0
            while any(process.poll() is None for _, process in processes) and time.monotonic() < deadline:
                drain(0.05)
            for _, process in processes:
                if process.poll() is None:
                    process.kill()
                    failure = "process required forced kill after shutdown grace period"
                process.wait()
            while selector.get_map():
                drain(0.05)
            for _, process in processes:
                process.stdout.close()
        if any(ERROR.search(data) for data in output.values()):
            failure = "Godot emitted SCRIPT ERROR or ERROR (including shutdown)"
        if any(process.returncode > 0 for _, process in processes):
            failure = failure or "nonzero process exit during shutdown"
        passed = completed and failure is None
        print(f"{'PASS' if passed else 'FAIL'} {name} ({time.monotonic() - started:.1f}s)" + (f": {failure}" if failure else ""), flush=True)
        if verbose or not passed:
            for role, data in output.items():
                print(f"--- {name}/{role} ---")
                print(data.decode("utf-8", errors="replace"), end="\n")
        return passed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("suites", nargs="*", metavar="SUITE", help="selected suites: " + ", ".join(SUITES))
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"), help="Godot executable (default: GODOT or godot)")
    parser.add_argument("--timeout", type=float, default=90.0, help="wall-clock seconds per suite, including both peers (default: 90)")
    parser.add_argument("--verbose", action="store_true", help="print captured output on success too")
    args = parser.parse_args()
    if not 0 < args.timeout < float("inf"):
        parser.error("--timeout must be finite and positive")
    for suite in args.suites:
        if suite not in SUITES:
            parser.error(f"unknown suite: {suite}")
    results = []
    try:
        for suite in args.suites or SUITES:
            results.append(run_suite(suite, args.godot, args.timeout, args.verbose))
    except KeyboardInterrupt:
        return 130
    print(f"{sum(results)}/{len(results)} suites passed")
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main())
