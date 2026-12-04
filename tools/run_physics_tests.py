#!/usr/bin/env python3
"""Run physical-contract suites with isolated settings and bounded process lifetimes."""

import argparse
import math
import os
from pathlib import Path
import re
import signal
import subprocess
import tempfile
import time


ROOT = Path(__file__).resolve().parents[1]
SUITES = {
    "catalog": ("physics_catalog.gd", rb"PHYSICS CATALOG: PASS \(0 failures\)"),
    "actor": ("active_ragdoll.gd", rb"ACTIVE_RAGDOLL failures=0"),
    "furniture": ("physical_furniture.gd", rb"PHYSICAL FURNITURE: PASS \(0 failures; .*\)"),
    "projectiles": ("rigid_projectiles.gd", rb"RIGID PROJECTILES: 0 failures"),
    "integration": ("physics_integration.gd", rb"PHYSICS INTEGRATION: PASS \(\d+ checks, 0 failures\)"),
    "nav": ("physical_navigation.gd", rb"PHYSICAL NAVIGATION: 0 failures"),
    "replication": ("physics_replication.gd", rb"PHYSICS REPLICATION: PASS \(0 failures\)"),
    "minimap": ("minimap_geometry.gd", rb"MINIMAP GEOMETRY: PASS \(0 failures\)"),
    "floor_manager": ("floor_manager.gd", rb"FLOOR MANAGER: PASS \(\d+ checks, 0 failures\)"),
    "killstreaks": ("killstreaks.gd", rb"KILLSTREAKS: PASS \(0 failures\)"),
    "roof": ("roof_access.gd", rb"ROOF ACCESS: 0 failures"),
}
ERROR = re.compile(rb"\b(?:ERROR|SCRIPT ERROR|Parse Error)\b", re.IGNORECASE)


def terminate_tree(process):
    """Terminate the process and any children that inherited output pipes."""
    if os.name == "nt":
        subprocess.run(
            ["taskkill", "/PID", str(process.pid), "/T", "/F"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
        return
    try:
        os.killpg(process.pid, signal.SIGTERM)
    except ProcessLookupError:
        pass


def stop(process):
    terminate_tree(process)
    try:
        return process.communicate(timeout=3)[0]
    except subprocess.TimeoutExpired:
        if os.name != "nt":
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
        return process.communicate()[0]


def run_suite(name, args):
    filename, marker = SUITES[name]
    started = time.monotonic()
    output = b""
    failure = None
    process = None
    with tempfile.TemporaryDirectory(prefix="physics-tests-") as temporary:
        env = dict(os.environ)
        for kind in ("DATA", "CONFIG", "CACHE", "STATE", "RUNTIME"):
            directory = Path(temporary) / kind.lower()
            directory.mkdir(mode=0o700)
            env[f"XDG_{kind}_HOME" if kind != "RUNTIME" else "XDG_RUNTIME_DIR"] = str(directory)
        try:
            popen_options = {} if os.name == "nt" else {"start_new_session": True}
            process = subprocess.Popen(
                [args.godot, "--headless", "--path", str(ROOT),
                 "--script", "res://tests/" + filename],
                cwd=ROOT, env=env, stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT, **popen_options,
            )
            # A pass marker is insufficient: the script must explicitly quit zero.
            output = process.communicate(timeout=args.timeout)[0]
            if process.returncode != 0:
                failure = f"exit status {process.returncode}"
        except subprocess.TimeoutExpired:
            failure = f"wall-clock timeout ({args.timeout:g}s); explicit quit required"
        except OSError as error:
            failure = str(error)
        finally:
            if process is not None:
                if process.poll() is None or failure is not None:
                    output = stop(process)
                else:
                    # Also clean up descendants after a normally exiting parent.
                    if os.name == "nt":
                        subprocess.run(
                            ["taskkill", "/PID", str(process.pid), "/T", "/F"],
                            stdout=subprocess.DEVNULL,
                            stderr=subprocess.DEVNULL,
                            check=False,
                        )
                    else:
                        try:
                            os.killpg(process.pid, signal.SIGKILL)
                        except ProcessLookupError:
                            pass
                process.stdout.close()
        if ERROR.search(output):
            failure = (failure + "; " if failure else "") + "Godot emitted ERROR (including shutdown)"
        if not re.search(rb"(?m)^" + marker + rb"\r?$", output):
            failure = (failure + "; " if failure else "") + "missing exact pass marker"
        print(f"{'FAIL' if failure else 'PASS'} {name} ({time.monotonic() - started:.1f}s)"
              + (f": {failure}" if failure else ""), flush=True)
        if args.verbose or failure:
            print(output.decode("utf-8", errors="replace"), end="" if output.endswith(b"\n") else "\n", flush=True)
    return failure is None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("suites", nargs="*", metavar="SUITE", help=", ".join(SUITES))
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    parser.add_argument("--timeout", type=float, default=180.0)
    parser.add_argument("--verbose", action="store_true")
    args = parser.parse_args()
    if not math.isfinite(args.timeout) or args.timeout <= 0:
        parser.error("--timeout must be finite and positive")
    if any(name not in SUITES for name in args.suites):
        parser.error("available suites: " + ", ".join(SUITES))
    try:
        results = [run_suite(name, args) for name in args.suites or SUITES]
    except KeyboardInterrupt:
        return 130
    print(f"{sum(results)}/{len(results)} suites passed")
    return 0 if all(results) else 1


if __name__ == "__main__":
    raise SystemExit(main())
