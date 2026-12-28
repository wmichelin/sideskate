#!/usr/bin/env python3
"""Generate SideSkate's Xcode project and compile a native Release app on macOS."""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import os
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
DISPLAY_NAME = "slashFM skateboarding"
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


def prepare_project(team: str, bundle_id: str, build: str, simulator: bool, preview: str | None) -> Path:
    engine = godot.resolve()
    version = godot.engine_version(engine)
    template = godot.template_dir(version) / "ios.zip"
    if not template.is_file():
        raise RuntimeError(f"Install matching Godot iOS export templates. Missing {template}")
    env = godot.engine_env()
    check.import_project(engine, LOGS, 180, env)
    features = []
    if simulator:
        features.append("ios_simulator")
    if preview:
        features.append(preview)
    project = OUTPUT / "project"
    with check.staged_export(project) as stage:
        check.export_release(engine, env, 180, LOGS, "iOS Prod", stage / "SideSkate.ipa",
                             (team or UNSIGNED, bundle_id, build, ",".join(features)))
        check.audit_package(engine, env, 180, LOGS, stage / "SideSkate.pck")
        if simulator:
            prepare_simulator(stage, version)
        # The stock template inserts empty permission descriptions. SideSkate
        # doesn't request any of these capabilities.
        info = stage / "SideSkate/SideSkate-Info.plist"
        metadata = plistlib.loads(info.read_bytes())
        metadata["CFBundleDisplayName"] = DISPLAY_NAME
        metadata["CFBundleName"] = "slashFM"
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


def verify_privacy(manifest: dict) -> None:
    # A player's posted score and inputs are linked to their day-specific alias.
    # Validate the built plist, including any changes to the exporter bit masks.
    if manifest.get("NSPrivacyTracking") is not False or manifest.get("NSPrivacyTrackingDomains"):
        raise RuntimeError("Unexpected tracking declaration")
    disclosures = manifest.get("NSPrivacyCollectedDataTypes", [])
    functionality = "NSPrivacyCollectedDataTypePurposeAppFunctionality"
    analytics = "NSPrivacyCollectedDataTypePurposeAnalytics"
    # Separate opt-in stats ID per installation. Include the approximate
    # region the collector may infer from the relay's connection.
    expected = {
        "NSPrivacyCollectedDataTypeGameplayContent": {functionality, analytics},
        "NSPrivacyCollectedDataTypeUserID": {functionality, analytics},
        "NSPrivacyCollectedDataTypeDeviceID": {analytics},
        "NSPrivacyCollectedDataTypeProductInteraction": {analytics},
        "NSPrivacyCollectedDataTypeCoarseLocation": {analytics},
    }
    if len(disclosures) != len(expected) or {item.get("NSPrivacyCollectedDataType") for item in disclosures} != set(expected):
        raise RuntimeError("Expected Daily Spot and optional play stats disclosures")
    for item in disclosures:
        kind = item["NSPrivacyCollectedDataType"]
        if (item.get("NSPrivacyCollectedDataTypeLinked") is not True
                or item.get("NSPrivacyCollectedDataTypeTracking") is not False
                or set(item.get("NSPrivacyCollectedDataTypePurposes", [])) != expected[kind]):
            raise RuntimeError(f"Unexpected privacy declaration for {kind}")


def verify_app(app: Path, platform: str, bundle_id: str, build: str) -> None:
    info = plistlib.loads((app / "Info.plist").read_bytes())
    orientations = {"UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"}
    for key in ("UISupportedInterfaceOrientations", "UISupportedInterfaceOrientations~ipad"):
        if set(info.get(key, [])) != orientations:
            raise RuntimeError(f"Expected both landscape orientations in {key}")
    expected = {"CFBundleIdentifier": bundle_id, "CFBundleVersion": build,
                "CFBundleDisplayName": DISPLAY_NAME, "CFBundleName": "slashFM",
                "DTPlatformName": platform, "UIDeviceFamily": [1, 2]}
    for key, value in expected.items():
        if info.get(key) != value:
            raise RuntimeError(f"{key}: expected {value}, got {info.get(key)}")
    for asset in ("SideSkate", "Assets.car", "PrivacyInfo.xcprivacy", "SideSkate.pck"):
        if not (app / asset).stat().st_size:
            raise RuntimeError(f"Empty app asset: {asset}")
    verify_privacy(plistlib.loads((app / "PrivacyInfo.xcprivacy").read_bytes()))
    if godot.file_hash(app / "SideSkate.pck") != godot.file_hash(OUTPUT / "project/SideSkate.pck"):
        raise RuntimeError("Built game pack differs from the audited export")
    print(f"PASS: {info['CFBundleShortVersionString']} ({build}) {app}")


def add_preview_flags(parser: argparse.ArgumentParser) -> None:
    previews = parser.add_mutually_exclusive_group()
    previews.add_argument("--skate-preview", dest="preview", action="store_const", const="skate_preview",
                          help="Start the High Pop playtest with separate saves")
    previews.add_argument("--rear-preview", dest="preview", action="store_const", const="rear_preview",
                          help="Try rear and side views in Skate Parks")


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["device", "simulator", "archive", "testflight"],
                        help="Local builds are unsigned. Only testflight signs and uploads to Apple.")
    parser.add_argument("--bundle-id", default=BUNDLE_ID)
    add_preview_flags(parser)
    parser.add_argument("--build", help="Positive build number. Required for TestFlight.")
    parser.add_argument("--team", default="", help="Apple Developer Program team ID for TestFlight")
    args = parser.parse_args(argv)
    if args.action == "testflight":
        if args.team == UNSIGNED or not re.fullmatch(r"[A-Z0-9]{10}", args.team):
            parser.error("TestFlight requires --team with your 10-character developer team ID")
        if args.build is None:
            parser.error("TestFlight requires an explicit --build number")
    elif args.team:
        parser.error("--team is only used with testflight")
    if args.build is None:
        args.build = "1"
    if not re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", args.bundle_id):
        parser.error("Expected a reverse-DNS bundle identifier")
    if not re.fullmatch(r"[1-9][0-9]*", args.build):
        parser.error("Use a positive integer build number")
    return args


def upload(archive: Path, team: str) -> None:
    options = archive.parent / "ExportOptions.plist"
    options.write_bytes(plistlib.dumps({
        "method": "app-store-connect",
        "destination": "upload",
        "signingStyle": "automatic",
        "teamID": team,
        "manageAppVersionAndBuildNumber": False,
        "uploadSymbols": True,
        "testFlightInternalTestingOnly": os.environ.get("TESTFLIGHT_INTERNAL_ONLY") == "1",
    }))
    command = ["xcodebuild", "-exportArchive", "-archivePath", str(archive),
               "-exportOptionsPlist", str(options), "-exportPath", str(archive.parent / "export"),
               "-allowProvisioningUpdates"]
    log = archive.parent / "upload.log"
    # Apple's rsync launches its peer through PATH. Homebrew rsync rejects
    # the extended-attributes option after cloud signing, during IPA creation.
    env = {**godot.engine_env(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"}
    if check.run(command, log, 1800, env):
        raise RuntimeError(f"Xcode upload failed. See {log}")
    print("Upload complete. Check processing status in App Store Connect → TestFlight.")


def main() -> None:
    args = parse_args()
    simulator = args.action == "simulator"
    publish = args.action == "testflight"
    project = prepare_project(args.team, args.bundle_id, args.build, simulator, args.preview)
    print(f"Xcode project: {project}", flush=True)
    sdk = "iphonesimulator" if simulator else "iphoneos"
    destination = "generic/platform=iOS Simulator" if simulator else "generic/platform=iOS"
    data = OUTPUT / "DerivedData"
    command = ["xcodebuild", "-project", str(project), "-scheme", "SideSkate", "-configuration", "Release",
               "-destination", destination, "-derivedDataPath", str(data)]
    command.append("-allowProvisioningUpdates" if publish else "CODE_SIGNING_ALLOWED=NO")
    log = LOGS / f"{args.action}.log"
    if args.action == "archive" or publish:
        stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        folder = OUTPUT / "archives" / f"{args.action}-{args.build}-{stamp}"
        folder.mkdir(parents=True)
        archive = folder / "SideSkate.xcarchive"
        command.extend(["-archivePath", str(archive), "archive"])
        app = archive / "Products/Applications/SideSkate.app"
        log = folder / "archive.log"
    else:
        command.append("build")
        app = data / "Build/Products" / f"Release-{sdk}" / "SideSkate.app"
    if check.run(command, log, 600, godot.engine_env()):
        raise RuntimeError(f"Xcode build failed. See {log}")
    verify_app(app, sdk, args.bundle_id, args.build)
    if publish:
        subprocess.run(["codesign", "--verify", "--strict", str(app)], check=True)
        properties = plistlib.loads((archive / "Info.plist").read_bytes())["ApplicationProperties"]
        if properties.get("Team") != args.team:
            raise RuntimeError("Archive team differs from the requested signing team")
        upload(archive, args.team)


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, subprocess.SubprocessError, plistlib.InvalidFileException) as error:
        sys.exit(f"FAIL: {error}")
