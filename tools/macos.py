#!/usr/bin/env python3
"""Build and check the macOS trackpad extension and optional local app."""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import platform
import plistlib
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
NAME = "slashFM skateboarding"


def verify_universal(path: Path) -> None:
    architectures = subprocess.check_output(["xcrun", "lipo", "-archs", path], text=True).split()
    if not {"arm64", "x86_64"}.issubset(architectures):
        raise RuntimeError(f"Expected a universal binary at {path}, got {architectures}")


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
    verify_universal(BUILD / LIBRARY)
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


def export_app(engine: str, rear_preview: bool = False) -> None:
    template = godot.template_dir(godot.engine_version(engine)) / "macos.zip"
    if not template.is_file():
        raise RuntimeError(f"Install the matching Godot macOS export template at {template}")
    env = godot.engine_env()
    variant = "macos-rear" if rear_preview else "macos"
    destination = check.ROOT / "build" / variant
    logs = LOGS.with_name(variant)
    with check.staged_export(destination) as stage:
        app = stage / (NAME + ".app")
        check.export_release(engine, env, 180, logs, "macOS", app, (variant,))
        contents = app / "Contents"
        info = plistlib.loads((contents / "Info.plist").read_bytes())
        if info["CFBundleIdentifier"] != "com.wmichelin.sideskate" or info["CFBundleName"] != NAME:
            raise RuntimeError("Unexpected macOS app identity")
        binary = contents / "MacOS" / info["CFBundleExecutable"]
        resources = contents / "Resources"
        check.audit_package(engine, env, 180, logs, resources / (NAME + ".pck"))
        shutil.copy2(BUILD / "godot-cpp-license.txt", resources)
        library = contents / "Frameworks" / LIBRARY
        verify_universal(binary)
        verify_universal(library)
        for item in (library, app):
            subprocess.run(["codesign", "--force", "--sign", "-", "--timestamp=none", item], check=True)
        subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
        # A release template ignores external scripts. Check the real entry
        # point and confirm dyld loaded the copy from inside this app.
        log = logs / "launch.log"
        code = check.run([str(binary), "--headless", "--verbose", "--quit-after", "20"],
                         log, 45, dict(env, DYLD_PRINT_LIBRARIES="1"))
        output = log.read_text()
        scene = "res://scenes/main.tscn" if rear_preview else "res://scenes/start_menu.tscn"
        if code or check.log_errors(log) or scene not in output or str(library) not in output:
            raise RuntimeError(f"Failed to start the macOS release. See {log}")
        archive = stage / ("slashFM-skateboarding-Mac-rear.zip" if rear_preview else "slashFM-skateboarding-Mac.zip")
        subprocess.run(["ditto", "-c", "-k", "--keepParent", app, archive], check=True)
        with tempfile.TemporaryDirectory() as extracted:
            subprocess.run(["ditto", "-x", "-k", archive, extracted], check=True)
            subprocess.run(["codesign", "--verify", "--deep", "--strict", Path(extracted) / app.name], check=True)
    print(f"PASS: signed and verified local macOS build at {destination / app.name}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--export", action="store_true", help="Also build a universal, ad hoc signed app and ZIP")
    parser.add_argument("--rear-preview", action="store_true", help="Export the camera playtest to build/macos-rear")
    args = parser.parse_args()
    binary = godot.resolve()
    build_extension(binary)
    if args.export or args.rear_preview:
        export_app(binary, args.rear_preview)
