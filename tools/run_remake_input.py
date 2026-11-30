#!/usr/bin/env python3
"""Run rendered input checks without reading or overwriting player settings."""

import os
from pathlib import Path
import subprocess
import tempfile


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    with tempfile.TemporaryDirectory(prefix="hwe-input-") as scratch:
        environment = dict(
            os.environ,
            HWE_INPUT_TEST="1",
            XDG_DATA_HOME=str(Path(scratch) / "data"),
            XDG_CONFIG_HOME=str(Path(scratch) / "config"),
        )
        result = subprocess.run(
            [os.environ.get("GODOT", "godot"), "--path", str(root),
             "--audio-driver", "Dummy", "--script", "res://tests/remake_input.gd"],
            env=environment, timeout=90, check=False,
        )
        raise SystemExit(result.returncode)
