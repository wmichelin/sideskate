#!/usr/bin/env python3
"""Generate SideSkate's Xcode project and compile a native Release app on macOS."""
from __future__ import annotations

import argparse
import platform
import plistlib
from pathlib import Path
import re
import subprocess
import sys

import check
import godot

OUTPUT = check.ROOT / "build/ios"
LOGS = check.ROOT / "artifacts/checks/ios"
# Godot requires a team field even for a local project-only export.
UNSIGNED = "UNSIGNED00"
BUNDLE_ID = "com.wmichelin.sideskate"


def prepare_simulator(stage: Path, version: str) -> None:
    # Check the actual archive. The 4.7.1 XCFramework manifest lists arm64
    # even when the simulator directory contains only x86_64 code.
    folder = stage / "SideSkate.xcframework"
    library, = folder.glob("ios-*-simulator/libgodot.a")
    arch = platform.machine()
    if arch in subprocess.check_output(["xcrun", "lipo", "-archs", library], text=True).split():
        return
    release = version.split(".stable")[0]
    native = OUTPUT / f"libgodot-{release}-simulator.a"
    if not native.is_file():
        raise RuntimeError(f"Missing {native}. For 4.7.1 run ./tools/ios_simulator_lib.sh first.")
    subprocess.run(["xcrun", "lipo", "-verify_arch", arch, native], check=True)
    subprocess.run(["xcrun", "lipo", "-create", library, native, "-output", library.with_suffix(".fat")],
                   check=True)
    library.with_suffix(".fat").replace(library)


def prepare_project(team: str, bundle_id: str, build: str, simulator: bool) -> Path:
    engine = godot.resolve()
    version = godot.engine_version(engine)
    template = godot.template_dir(version) / "ios.zip"
    if not template.is_file():
        raise RuntimeError(f"Install matching Godot iOS export templates. Missing {template}")
    env = godot.engine_env()
    check.import_project(engine, LOGS, 180, env)
    project = OUTPUT / "project"
    with check.staged_export(project) as stage:
        check.export_release(engine, env, 180, LOGS, "iOS Prod", stage / "SideSkate.ipa",
                             (team or UNSIGNED, bundle_id, build, "simulator" if simulator else "device"))
        check.audit_package(engine, env, 180, LOGS, stage / "SideSkate.pck")
        if simulator:
            prepare_simulator(stage, version)
        # The stock template inserts empty permission descriptions. SideSkate
        # doesn't request any of these capabilities.
        info = stage / "SideSkate/SideSkate-Info.plist"
        metadata = plistlib.loads(info.read_bytes())
        for key in ("NSCameraUsageDescription", "NSMicrophoneUsageDescription", "NSPhotoLibraryUsageDescription"):
            if metadata.get(key) == "":
                del metadata[key]
        info.write_bytes(plistlib.dumps(metadata))
        # Use Xcode for signing. Discard Godot's legacy IPA export settings.
        (stage / "SideSkate/export_options.plist").unlink(missing_ok=True)
        pbx = stage / "SideSkate.xcodeproj/project.pbxproj"
        if not team:
            pbx.write_text(pbx.read_text().replace(UNSIGNED, '""'))
        subprocess.run(["plutil", "-lint", str(pbx), str(info), str(stage / "PrivacyInfo.xcprivacy")], check=True)
    return project / "SideSkate.xcodeproj"


def verify_app(app: Path, platform: str, bundle_id: str, build: str) -> None:
    info = plistlib.loads((app / "Info.plist").read_bytes())
    orientations = {"UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"}
    for key in ("UISupportedInterfaceOrientations", "UISupportedInterfaceOrientations~ipad"):
        if set(info.get(key, [])) != orientations:
            raise RuntimeError(f"Expected both landscape orientations in {key}")
    expected = {"CFBundleIdentifier": bundle_id, "CFBundleVersion": build,
                "DTPlatformName": platform, "UIDeviceFamily": [1, 2]}
    for key, value in expected.items():
        if info.get(key) != value:
            raise RuntimeError(f"{key}: expected {value}, got {info.get(key)}")
    for asset in ("SideSkate", "Assets.car", "PrivacyInfo.xcprivacy", "SideSkate.pck"):
        if not (app / asset).stat().st_size:
            raise RuntimeError(f"Empty app asset: {asset}")
    if godot.file_hash(app / "SideSkate.pck") != godot.file_hash(OUTPUT / "project/SideSkate.pck"):
        raise RuntimeError("Built game pack differs from the audited export")
    print(f"PASS: {info['CFBundleShortVersionString']} ({build}) {app}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["device", "simulator"])
    parser.add_argument("--bundle-id", default=BUNDLE_ID)
    parser.add_argument("--build", default="1")
    args = parser.parse_args()
    if not re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", args.bundle_id):
        parser.error("Expected a reverse-DNS bundle identifier")
    if not re.fullmatch(r"[1-9][0-9]*", args.build):
        parser.error("Use a positive integer build number")
    simulator = args.action == "simulator"
    project = prepare_project("", args.bundle_id, args.build, simulator)
    print(f"Xcode project: {project}", flush=True)
    sdk = "iphonesimulator" if simulator else "iphoneos"
    destination = "generic/platform=iOS Simulator" if simulator else "generic/platform=iOS"
    data = OUTPUT / "DerivedData"
    command = ["xcodebuild", "-project", str(project), "-scheme", "SideSkate", "-configuration", "Release",
               "-destination", destination, "-derivedDataPath", str(data), "CODE_SIGNING_ALLOWED=NO", "build"]
    log = LOGS / f"{args.action}.log"
    if check.run(command, log, 600, godot.engine_env()):
        raise RuntimeError(f"Xcode build failed. See {log}")
    app = data / "Build/Products" / f"Release-{sdk}" / "SideSkate.app"
    verify_app(app, sdk, args.bundle_id, args.build)


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, subprocess.SubprocessError, plistlib.InvalidFileException) as error:
        sys.exit(f"FAIL: {error}")
