#!/usr/bin/env python3
"""Finish a cloud-signed Organizer export after the rsync Symbols copy failed."""
from __future__ import annotations

import argparse
import filecmp
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile

from ios import BUNDLE_ID

SYSTEM = {**os.environ, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"}
APP = "SideSkate.app"


def require(condition, reason):
    if not condition:
        raise RuntimeError(reason)


def output(*command):
    return subprocess.check_output(command, env=SYSTEM, text=True, stderr=subprocess.STDOUT)


def identity(app):
    info = plistlib.loads((app / "Info.plist").read_bytes())
    return tuple(info[key] for key in ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion"))


def binary_uuid(app):
    return output("xcrun", "dwarfdump", "--uuid", app / "SideSkate").split()[1]


def verify(original, packaged, team):
    require(identity(original)[0] == BUNDLE_ID and identity(original) == identity(packaged),
            "App identifier, version or build differs from the archive")
    require(binary_uuid(original) == binary_uuid(packaged), "Executable UUID mismatch")
    require(filecmp.cmp(original / "SideSkate.pck", packaged / "SideSkate.pck", shallow=False),
            "Game pack mismatch")
    output("codesign", "--verify", "--strict", "--deep", packaged)
    signature = output("codesign", "-dv", "--verbose=4", packaged)
    require(f"TeamIdentifier={team}" in signature.splitlines()
            and "Authority=Apple Distribution:" in signature, "Wrong signing team or identity")


def package(release, pipeline, destination):
    archive = release / "SideSkate.xcarchive"
    original = archive / "Products/Applications" / APP
    options = plistlib.loads((release / "Upload.plist").read_bytes())
    team = options["teamID"]
    require(options.get("testFlightInternalTestingOnly") is False,
            "This recovery path is for App Store Connect distribution only")
    require(not destination.exists(), "Choose a new output path")
    with tempfile.TemporaryDirectory(dir=release) as tmp:
        work = Path(tmp)
        root = work / "Root"
        output("ditto", pipeline / "Root", root)
        require(list((root / "Payload").iterdir()) == [root / "Payload" / APP], "Unexpected payload")
        verify(original, root / "Payload" / APP, team)
        output("rsync", "-8aE", pipeline / "Symbols", root)
        require((root / "Symbols" / (binary_uuid(original) + ".symbols")).is_file(), "Missing symbols")
        ipa = work / "signed.ipa"
        output("ditto", "-c", "-k", "--norsrc", "--noextattr", root, ipa)
        output("ditto", "-xk", ipa, work / "check")
        verify(original, work / "check/Payload" / APP, team)
        ipa.rename(destination)
    print("Verified", *identity(original), destination, flush=True)


def upload(release, ipa, config):
    sha = (release / "commit.txt").read_text().strip()
    require(re.fullmatch("[a-f0-9]{40}", sha), "Invalid release SHA")
    require(output("git", "remote", "get-url", "origin").strip().removesuffix(".git") in
            ("git@github.com:wmichelin/sideskate", "https://github.com/wmichelin/sideskate"),
            "Unexpected repository")
    for log in release.glob("*upload*.log"):
        text = log.read_text(errors="replace")
        require(not any(mark in text for mark in ("UPLOAD SUCCEEDED", "EXPORT SUCCEEDED", "Delivery UUID:")),
                "Upload already recorded. Check Apple processing and tester groups.")
    key = json.loads(config.read_text())
    command = ["xcrun", "altool", "--upload-app", "-f", ipa, "--type", "ios",
               "--apiKey", key["keyID"], "--apiIssuer", key["issuerID"]]
    remote = output("git", "ls-remote", "--exit-code", "origin", "refs/heads/main").split()[0]
    require(sha == remote, "Remote main changed. Rebuild before uploading.")
    # Exclusive creation also prevents concurrent retries after an ambiguous response.
    log = release / "altool-upload.log"
    with log.open("x") as stream:
        print(f"Verified origin/main {sha}", file=stream, flush=True)
        print("Upload log", log, flush=True)
        subprocess.run(command, env=SYSTEM, stdout=stream, stderr=subprocess.STDOUT, check=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("release", type=Path, help="Release directory with commit.txt and Upload.plist")
    parser.add_argument("pipeline", type=Path, help="Exact XcodeDistPipeline directory from the failed copy log")
    parser.add_argument("--upload", action="store_true", help="Upload after verifying Apple has no accepted upload")
    parser.add_argument("--config", type=Path, default=Path.home() / ".appstoreconnect/slashfm.json")
    args = parser.parse_args()
    release = args.release.resolve()
    ipa = release / ("recovered.ipa" if args.upload else "verified-only.ipa")
    package(release, args.pipeline.resolve(), ipa)
    if args.upload:
        upload(release, ipa, args.config)


if __name__ == "__main__":
    main()
