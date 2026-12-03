#!/usr/bin/env python3
"""Finite real-ENet dedicated test; default two clients, --clients 8 for full capacity."""

import argparse
import heapq
import os
from pathlib import Path
import re
import random
import select
import socket
import subprocess
import tempfile
import threading
import time

ROOT = Path(__file__).resolve().parents[1]
ERROR = re.compile(r"\b(?:SCRIPT ERROR|ERROR|Parse Error)\b")


class ImpairedLink(threading.Thread):
    """One UDP endpoint per client; impair both directions including ENet ACKs."""

    def __init__(self, server_port, seed):
        super().__init__(daemon=True)
        self.server = ("127.0.0.1", server_port)
        self.sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.sock.bind(("127.0.0.1", 0))
        self.port = self.sock.getsockname()[1]
        self.random = random.Random(seed)
        self.done = threading.Event()

    def run(self):
        client, queue = None, []
        with self.sock:
            while not self.done.is_set():
                now = time.monotonic()
                while queue and queue[0][0] <= now:
                    _, dest, data = heapq.heappop(queue)
                    self.sock.sendto(data, dest)
                delay = min(0.05, max(0, queue[0][0] - now)) if queue else 0.05
                if select.select([self.sock], [], [], delay)[0]:
                    data, source = self.sock.recvfrom(65535)
                    if source != self.server:
                        client = source
                    dest = client if source == self.server else self.server
                    if dest and self.random.random() >= 0.02:
                        due = time.monotonic() + self.random.uniform(0.035, 0.045)
                        heapq.heappush(queue, (due, dest, data))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    parser.add_argument("--clients", type=int, choices=range(2, 9), default=2)
    parser.add_argument("--port", type=int, default=17977)
    parser.add_argument("--timeout", type=float, default=80)
    parser.add_argument("--impaired", action="store_true", help="simulate ~80 ms RTT, jitter and 2%% packet loss")
    args = parser.parse_args()
    if not 1024 <= args.port <= 65535 or not 0 < args.timeout < float("inf"):
        parser.error("valid port and finite positive timeout required")
    processes, logs, streams = {}, {}, {}
    links = []
    peak_kib = 0
    failure = None
    started = time.monotonic()
    with tempfile.TemporaryDirectory(prefix="remake-dedicated-") as directory:
        def launch(role, flags):
            port = args.port
            if args.impaired and role.startswith("client-"):
                link = ImpairedLink(port, len(links))
                links.append(link)
                link.start()
                port = link.port
            path = Path(directory) / (role + ".log")
            stream = path.open("wb")
            streams[role] = stream
            logs[role] = path
            processes[role] = subprocess.Popen(
                [args.godot, "--headless", "--path", str(ROOT), "--script",
                 "res://tests/remake_dedicated.gd", "--", f"--port={port}",
                  f"--clients={args.clients}", f"--release={directory}/release", *flags], cwd=ROOT,
                env=dict(os.environ, XDG_DATA_HOME=str(Path(directory) / role)),
                stdout=stream, stderr=subprocess.STDOUT,
            )

        try:
            launch("server", ["--dedicated-server"])
            last_sample = 0
            while time.monotonic() - started < args.timeout:
                output = {role: path.read_text(errors="replace") for role, path in logs.items()}
                if any(ERROR.search(text) for text in output.values()):
                    failure = failure or "Godot emitted errors"
                if all("CLIENT READY" in output.get(f"client-{i}", "") for i in range(1, args.clients + 1)):
                    (Path(directory) / "release.begin").touch()
                if all("OBSERVED" in output.get(f"client-{i}", "") for i in range(1, args.clients + 1)):
                    (Path(directory) / "release").touch()
                for role, process in processes.items():
                    if process.poll() is not None and (process.returncode != 0 or "DEDICATED PASS" not in output[role]):
                        raise RuntimeError(f"{role} exited without successful test completion")
                if "DEDICATED READY" in output["server"] and "bad-version" not in processes:
                    launch("bad-version", ["--bad-version", "--host"])
                if "REJECTION CLEAN" in output["server"] and "client-1" not in processes:
                    if processes["bad-version"].poll() == 0:
                        launch("client-1", [])
                if "ACTIVE ROUND" in output["server"] and "client-2" not in processes:
                    for index in range(2, args.clients + 1):
                        launch(f"client-{index}", ["--late"])
                if time.monotonic() - last_sample > 1:
                    last_sample = time.monotonic()
                    pids = [str(p.pid) for p in processes.values() if p.poll() is None]
                    if pids:
                        try:
                            sample = subprocess.run(["ps", "-o", "rss=", "-p", ",".join(pids)], capture_output=True, text=True, timeout=3)
                        except (FileNotFoundError, OSError):
                            # RSS sampling is optional on platforms without ps.
                            pass
                        else:
                            peak_kib = max(peak_kib, sum(int(n) for n in sample.stdout.split()))
                if len(processes) == args.clients + 2 and all(p.poll() == 0 for p in processes.values()):
                    rosters = [re.findall(r"^ROSTER (.+)$", output[role], re.M) for role in processes if role != "bad-version"]
                    if any(len(r) != 1 for r in rosters) or len({r[0] for r in rosters}) != 1:
                        raise RuntimeError("server/client snapshot rosters differ")
                    exercise = re.findall(r"^EXERCISE (.+)$", output["server"], re.M)
                    if len(exercise) != 1 or "LIFECYCLE CLEAN" not in output["server"]:
                        raise RuntimeError("server physics lifecycle did not complete")
                    for index in range(1, args.clients + 1):
                        received = re.findall(r"^PHYSICS CLEAN (.+)$", output[f"client-{index}"], re.M)
                        if received != exercise:
                            raise RuntimeError(f"client-{index} did not observe selected chair/KO actor")
                    break
                time.sleep(0.05)
            else:
                raise RuntimeError("wall-clock timeout")
        except (OSError, RuntimeError, subprocess.TimeoutExpired, KeyboardInterrupt) as error:
            failure = str(error) or type(error).__name__
        finally:
            for link in links:
                link.done.set()
                link.join()
            for process in processes.values():
                if process.poll() is None:
                    process.terminate()
            for process in processes.values():
                try:
                    process.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
                    failure = failure or "forced kill during cleanup"
            for stream in streams.values():
                stream.close()
        for role, path in logs.items():
            text = path.read_text(errors="replace")
            print(f"--- {role} ---\n{text}", end="")
            if ERROR.search(text):
                failure = failure or "Godot shutdown errors"
        print(f"{'FAIL' if failure else 'PASS'} dedicated/{args.clients} clients: "
              f"{time.monotonic() - started:.1f}s; peak sampled Godot RSS {peak_kib / 1024:.1f} MiB"
              + (f"; {failure}" if failure else ""))
    return 1 if failure else 0


if __name__ == "__main__":
    raise SystemExit(main())
