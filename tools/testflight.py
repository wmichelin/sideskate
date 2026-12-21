#!/usr/bin/env python3
"""Release slashFM skateboarding to its existing TestFlight groups."""
from __future__ import annotations

import argparse
import base64
import json
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

from ios import BUNDLE_ID, OUTPUT
from recover_testflight import SYSTEM, identity, output, require, upload, verify

APP = "6846348986"
TEAM = "4U3KE7SEG5"
VERSION = "1.0.0"
GROUPS = {"SideSkate Internal": True, "SideSkate Beta": False}
CONFIG = Path.home() / ".appstoreconnect/slashfm-testflight.json"
LIVE = "IN_BETA_TESTING"
PENDING = {"WAITING_FOR_BETA_REVIEW", "IN_BETA_REVIEW"}


def encode(value):
    return base64.urlsafe_b64encode(value).rstrip(b"=")


class Connect:
    def __init__(self, config):
        self.config = config
        key = json.loads(config.read_text())
        self.kid, self.issuer = key["keyID"], key["issuerID"]
        require(re.fullmatch("[A-Z0-9]{10}", self.kid), "Invalid Apple key ID")
        self.path = config.parent / "private_keys" / f"AuthKey_{self.kid}.p8"
        require(self.path.stat().st_mode & 0o077 == 0, "Private key must be owner-only")
        data = self(f"apps/{APP}?fields[apps]=bundleId")["data"]
        require(data["attributes"]["bundleId"] == BUNDLE_ID, "Unexpected app")

    def token(self):
        from cryptography.hazmat.primitives import hashes, serialization
        from cryptography.hazmat.primitives.asymmetric import ec, utils
        now = int(time.time())
        header = {"alg": "ES256", "kid": self.kid, "typ": "JWT"}
        claims = {"iss": self.issuer, "iat": now - 5, "exp": now + 300, "aud": "appstoreconnect-v1"}
        message = b".".join(encode(json.dumps(x).encode()) for x in (header, claims))
        key = serialization.load_pem_private_key(self.path.read_bytes(), password=None)
        signature = key.sign(message, ec.ECDSA(hashes.SHA256()))
        raw = b"".join(n.to_bytes(32, "big") for n in utils.decode_dss_signature(signature))
        return (message + b"." + encode(raw)).decode()

    def __call__(self, path, method="GET", data=None):
        request = urllib.request.Request(
            "https://api.appstoreconnect.apple.com/v1/" + path, method=method,
            headers={"Authorization": "Bearer " + self.token(), "Content-Type": "application/json"},
            data=None if data is None else json.dumps({"data": data}).encode())
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                return json.loads(response.read() or b"{}")
        except urllib.error.HTTPError as error:
            messages = [e.get("detail", e["code"]) for e in json.load(error)["errors"]]
            raise RuntimeError(f"Apple {error.code} {method} {path}: {' '.join(messages)}") from None


def find_build(api, number):
    result = api(f"builds?filter[app]={APP}&filter[version]={number}"
                 f"&filter[preReleaseVersion.platform]=IOS&filter[preReleaseVersion.version]={VERSION}"
                 "&include=buildBetaDetail,betaBuildLocalizations,betaGroups"
                 "&fields[betaGroups]=name,isInternalGroup&limit=2")
    if not result["data"]:
        return None
    require(len(result["data"]) == 1, "Ambiguous build")
    build = result["data"][0]
    attrs = build["attributes"]
    state = attrs["processingState"]
    print(f"iOS {VERSION} ({number}) {state}", flush=True)
    require(attrs["version"] == number and not attrs["expired"], "Wrong or expired build")
    if state == "PROCESSING":
        return None
    require(state == "VALID", f"Apple processing failed: {state}")
    included = result.get("included", [])
    details = [x for x in included if x["type"] == "buildBetaDetails"]
    require(len(details) <= 1, "Ambiguous beta details")
    # A newly valid build can expose the detail endpoint before the list includes it.
    detail = details[0] if details else api(f"builds/{build['id']}/buildBetaDetail")["data"]
    if not detail:
        return None
    groups = {x["attributes"]["name"] for x in included if x["type"] == "betaGroups"
              and GROUPS.get(x["attributes"]["name"]) == x["attributes"]["isInternalGroup"]}
    english = next((x for x in included if x["type"] == "betaBuildLocalizations"
                    and x["attributes"]["locale"] == "en-US"), None)
    print("Groups", sorted(groups), detail["attributes"], flush=True)
    return build["id"], detail, groups, english


def upload_state(api, number):
    uploads = api(f"apps/{APP}/buildUploads?filter[platform]=IOS&filter[cfBundleVersion]={number}"
                  f"&filter[cfBundleShortVersionString]={VERSION}&limit=1&sort=-uploadedDate")["data"]
    return uploads[0]["attributes"]["state"]["state"] if uploads else None


def wait_for_build(api, number, timeout=1200):
    end = time.monotonic() + timeout
    while True:
        found = find_build(api, number)
        if found:
            return found
        state = upload_state(api, number)
        print("Upload", state, flush=True)
        require(state not in {"FAILED", "INVALID"}, "Check Apple's processing errors")
        require(time.monotonic() < end, "Check upload status, then resume with distribute")
        time.sleep(15)


def update(api, resource, **values):
    api(f"{resource['type']}/{resource['id']}", "PATCH",
        dict(type=resource["type"], id=resource["id"], attributes=values))


def distribute(api, number, notes):
    bid, detail, groups, english = wait_for_build(api, number)
    build = dict(type="builds", id=bid)
    relationship = dict(build=dict(data=build))
    if english is None:
        api("betaBuildLocalizations", "POST", dict(type="betaBuildLocalizations",
            attributes=dict(locale="en-US", whatsNew=notes), relationships=relationship))
    elif english["attributes"]["whatsNew"] != notes:
        update(api, english, whatsNew=notes)

    state = detail["attributes"]["externalBuildState"]
    if not detail["attributes"]["autoNotifyEnabled"] and state != LIVE:
        update(api, detail, autoNotifyEnabled=True)
    pending = []
    if state == "READY_FOR_BETA_SUBMISSION":
        pending = api(f"builds?filter[app]={APP}&filter[preReleaseVersion.platform]=IOS"
                      "&filter[betaAppReviewSubmission.betaReviewState]=WAITING_FOR_REVIEW,IN_REVIEW")["data"]
    other = [x["attributes"]["version"] for x in pending if x["id"] != bid]
    if GROUPS.keys() - groups:
        available = api(f"apps/{APP}/betaGroups?fields[betaGroups]=name,isInternalGroup&limit=200")["data"]
        for name, internal in GROUPS.items():
            if name in groups or (other and not internal):
                continue
            matches = [g for g in available if g["attributes"]["name"] == name
                       and g["attributes"]["isInternalGroup"] == internal]
            require(len(matches) == 1, f"Expected exactly one group named {name}")
            api(f"betaGroups/{matches[0]['id']}/relationships/builds", "POST", [build])

    require(not other, f"Beta review already pending for {other}. Resume distribution later.")
    if state == "READY_FOR_BETA_SUBMISSION" and not pending:
        api("betaAppReviewSubmissions", "POST", dict(type="betaAppReviewSubmissions",
                                                    relationships=relationship))
    for attempt in range(7):
        _, current, names, saved = find_build(api, number)
        status = current["attributes"]
        external = status["externalBuildState"]
        if (GROUPS.keys() <= names and saved and saved["attributes"]["whatsNew"] == notes
                and status["internalBuildState"] == LIVE and external in PENDING | {LIVE}):
            print("Both groups testing" if external == LIVE else "Internal testing, external review pending")
            return
        if attempt < 6:
            time.sleep(5)
    raise RuntimeError("Distribution not confirmed. Check status before resuming.")


def verify_main(sha):
    require(re.fullmatch("[0-9a-f]{40}", sha), "Expected the reviewed full commit SHA")
    require(output("git", "remote", "get-url", "origin").strip().removesuffix(".git") in
            ("git@github.com:wmichelin/sideskate", "https://github.com/wmichelin/sideskate"),
            "Unexpected repository")
    require(output("git", "branch", "--show-current").strip() == "main"
            and output("git", "rev-parse", "HEAD").strip() == sha, "Expected reviewed main checkout")
    require(output("git", "ls-remote", "--exit-code", "origin", "refs/heads/main").split()[0] == sha,
            "Remote main changed. Rebuild the verified revision.")


def archive(sha, number, skate_preview=False):
    verify_main(sha)
    dest = OUTPUT / "archives" / f"testflight-{number}-{sha[:12]}"
    dest.mkdir(parents=True)  # Exclusive. Inspect previous attempts before retrying.
    (dest / "commit.txt").write_text(sha + "\n")
    print("Release directory", dest, flush=True)
    with tempfile.TemporaryDirectory() as tmp:
        stage = Path(tmp)
        source = stage / "source.tar"
        subprocess.run(["git", "archive", "-o", source, sha], check=True)
        subprocess.run(["tar", "-xf", source, "-C", stage], check=True)
        source.unlink()
        command = [sys.executable, "tools/ios.py", "archive", "--build", number]
        if skate_preview:
            command.append("--skate-preview")
        with (dest / "build.log").open("x") as log:
            subprocess.run(command, cwd=stage, stdout=log, stderr=subprocess.STDOUT, check=True)
        built, = (stage / "build/ios/archives").glob(f"archive-{number}-*")
        shutil.move(built / "SideSkate.xcarchive", dest / "SideSkate.xcarchive")
        shutil.copy(built / "archive.log", dest)
        shutil.copytree(stage / "artifacts/checks/ios", dest / "checks")
    return dest


def sign(dest, number):
    archive_path = dest / "SideSkate.xcarchive"
    original = archive_path / "Products/Applications/SideSkate.app"
    require(identity(original) == (BUNDLE_ID, VERSION, number), "Wrong app, version or build")
    options = dict(method="app-store-connect", destination="export", signingStyle="manual",
                   signingCertificate="Apple Distribution",
                   provisioningProfiles={BUNDLE_ID: "slashFM TestFlight CLI"},
                   teamID=TEAM, manageAppVersionAndBuildNumber=False, testFlightInternalTestingOnly=False,
                   uploadSymbols=True, stripSwiftSymbols=True, generateAppStoreInformation=False)
    plist = dest / "Export.plist"
    plist.write_bytes(plistlib.dumps(options))
    command = ["xcodebuild", "-exportArchive", "-archivePath", archive_path,
               "-exportOptionsPlist", plist, "-exportPath", dest / "signed"]
    print("Signing locally. If prompted, approve codesign in the login Keychain.", flush=True)
    with (dest / "sign.log").open("x") as log:
        if subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, env=SYSTEM).returncode:
            raise RuntimeError(f"Signing failed before upload. Inspect {log.name}")
    ipa, = (dest / "signed").glob("*.ipa")
    with tempfile.TemporaryDirectory() as tmp:
        output("ditto", "-xk", ipa, tmp)
        verify(original, Path(tmp) / "Payload/SideSkate.app", TEAM)
    print("Verified signed IPA", ipa, flush=True)
    return ipa


def next_number(api):
    # Include processing deliveries that are still missing from the Builds list.
    routes = [(f"apps/{APP}/buildUploads?filter[platform]=IOS&limit=200&sort=-uploadedDate",
               "cfBundleVersion"),
              (f"builds?filter[app]={APP}&filter[preReleaseVersion.platform]=IOS"
               "&limit=200&sort=-uploadedDate&fields[builds]=version", "version")]
    numbers = [0]
    for route, field in routes:
        entries = api(route)["data"]
        numbers.extend(int(x["attributes"][field]) for x in entries)
    return max(numbers) + 1


def check_unused(api, number):
    require(int(number) >= next_number(api) and upload_state(api, number) is None,
            "Build number already used or too low. Check status and resume with distribute.")


def deploy(api, sha, number, notes, skate_preview=False):
    check_unused(api, number)
    dest = archive(sha, number, skate_preview)
    ipa = sign(dest, number)
    check_unused(api, number)
    # upload rechecks the release commit against remote main just before altool.
    upload(dest, ipa, api.config)
    distribute(api, number, notes)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    probe = commands.add_parser("check-signing", help="Sign a copy of an existing archive without uploading")
    probe.add_argument("release", type=Path, help="Directory containing SideSkate.xcarchive")
    commands.add_parser("next", help="Suggest the next number from builds and uploads")
    for action in ("status", "distribute", "deploy"):
        command = commands.add_parser(action)
        command.add_argument("build", help="Positive integer iOS build number")
        if action == "deploy":
            command.add_argument("--sha", required=True, help="Reviewed commit on origin/main")
            command.add_argument("--skate-preview", action="store_true", help="Distribute the High Pop playtest")
        if action != "status":
            command.add_argument("--notes", required=True, help="English (US) What to Test text")
    args = parser.parse_args()
    if args.action == "check-signing":
        source = args.release / "SideSkate.xcarchive"
        number = identity(source / "Products/Applications/SideSkate.app")[2]
        with tempfile.TemporaryDirectory() as tmp:
            stage = Path(tmp)
            shutil.copytree(source, stage / source.name, symlinks=True)
            try:
                sign(stage, number)
            finally:
                if (stage / "sign.log").exists():
                    print((stage / "sign.log").read_text(errors="replace"))
        return
    if args.action == "next":
        print(next_number(Connect(CONFIG)))
        return
    if not re.fullmatch("[1-9][0-9]*", args.build):
        parser.error("Use a positive integer build number")
    if args.action != "status" and not 0 < len(args.notes.strip()) <= 4000:
        parser.error("Supply 1 to 4000 characters of testing notes")
    api = Connect(CONFIG)
    if args.action == "status":
        print("Upload", upload_state(api, args.build))
        found = find_build(api, args.build)
        if found and found[3]:
            print("What to Test", found[3]["attributes"]["whatsNew"])
    elif args.action == "distribute":
        distribute(api, args.build, args.notes.strip())
    else:
        deploy(api, args.sha, args.build, args.notes.strip(), args.skate_preview)


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, ValueError, ImportError, subprocess.SubprocessError) as error:
        sys.exit(f"FAIL: {error}")
