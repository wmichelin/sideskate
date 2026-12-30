#!/usr/bin/env python3
"""Build and check the optional macOS trackpad extension."""
from __future__ import annotations

import os
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile

import check
import godot

SOURCE = check.ROOT / "tools/macos"
BUILD = check.ROOT / "build/mac-trackpad"
PLUGIN = check.ROOT / "scripts/macos/bin"
LOGS = check.ROOT / "artifacts/checks/macos"
LIBRARY = "libSkateTrackpad.dylib"


def build_extension(engine: str) -> None:
    if platform.system() != "Darwin":
        raise RuntimeError("The trackpad extension requires macOS and the macOS SDK")
    BUILD.mkdir(parents=True, exist_ok=True)
    (BUILD.parent / ".gdignore").touch()
    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    env = dict(os.environ, SDKROOT=sdk)
    if not (BUILD / "Makefile").exists():
        subprocess.run(["cmake", "-G", "Unix Makefiles", "-S", SOURCE, "-B", BUILD,
                        "-DCMAKE_BUILD_TYPE=Release", "-DCMAKE_OSX_ARCHITECTURES=arm64;x86_64",
                        "-DCMAKE_OSX_DEPLOYMENT_TARGET=11.0"], env=env, check=True)
    subprocess.run(["cmake", "--build", BUILD, "--parallel", "6"], env=env, check=True)
    subprocess.run([BUILD / "trackpad_test"], check=True)
    for arch in ("arm64", "x86_64"):
        subprocess.run(["xcrun", "lipo", BUILD / LIBRARY, "-verify_arch", arch], check=True)
    # Replace files atomically in case an open editor has the old library mapped.
    PLUGIN.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=PLUGIN) as temporary:
        for name in (LIBRARY, "trackpad.gdextension"):
            copy = Path(temporary) / name
            shutil.copy2(BUILD / name, copy)
            copy.replace(PLUGIN / name)
    env = godot.engine_env()
    check.import_project(engine, LOGS, 180, env)
    log = LOGS / "extension.log"
    code = check.run([engine, "--headless", "--path", str(check.ROOT), "--script",
                      "res://tools/macos/verify_extension.gd"], log, 30, env)
    if code or check.log_errors(log) or "TRACKPAD_READY" not in log.read_text():
        raise RuntimeError(f"Godot could not load the trackpad extension. See {log}")
    print("PASS: Godot loaded the universal trackpad library")


if __name__ == "__main__":
    build_extension(godot.resolve())
