"""Exercise local and distribution paths without credentials or network access."""
from contextlib import redirect_stderr, redirect_stdout
import io
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import ios


class IosRelease(unittest.TestCase):
    team = "TESTTEAM01"

    def test_requires_explicit_distribution_inputs(self):
        for args in (["testflight"], ["testflight", "--team", self.team],
                     ["testflight", "--build", "2", "--team", ios.UNSIGNED],
                     ["testflight", "--build", "0", "--team", self.team],
                     ["testflight", "--build", "1", "--team", "BAD"],
                     ["archive", "--team", self.team], ["device", "--bundle-id", ""],
                     ["archive", "--skate-preview", "--rear-preview"]):
            with self.subTest(args=args), redirect_stderr(io.StringIO()), self.assertRaises(SystemExit):
                ios.parse_args(args)

    def test_rankings_and_optional_stats_privacy(self):
        functionality = "NSPrivacyCollectedDataTypePurposeAppFunctionality"
        analytics = "NSPrivacyCollectedDataTypePurposeAnalytics"
        disclosures = [
            {"NSPrivacyCollectedDataType": "NSPrivacyCollectedDataType" + name,
             "NSPrivacyCollectedDataTypeLinked": True, "NSPrivacyCollectedDataTypeTracking": False,
             "NSPrivacyCollectedDataTypePurposes": [functionality, analytics]
                if name in ("GameplayContent", "UserID") else [analytics]}
            for name in ["GameplayContent", "UserID", "DeviceID", "ProductInteraction", "CoarseLocation"]
        ]
        valid = {"NSPrivacyTracking": False, "NSPrivacyCollectedDataTypes": disclosures}
        ios.verify_privacy(valid)
        for change in ({"NSPrivacyTracking": True}, {"NSPrivacyTrackingDomains": ["example.test"]},
                       {"NSPrivacyCollectedDataTypes": []}, {"NSPrivacyCollectedDataTypes": disclosures[:-1]}):
            with self.subTest(change=change), self.assertRaises(RuntimeError):
                ios.verify_privacy(valid | change)
        for i in range(len(disclosures)):
            for change in ({"NSPrivacyCollectedDataTypeTracking": True},
                           {"NSPrivacyCollectedDataTypeLinked": False},
                           {"NSPrivacyCollectedDataTypePurposes": [functionality]},
                           {"NSPrivacyCollectedDataTypePurposes": ["NSPrivacyCollectedDataTypePurposeDeveloperAdvertising"]}):
                items = disclosures.copy()
                items[i] = items[i] | change
                with self.subTest(index=i, change=change), self.assertRaises(RuntimeError):
                    ios.verify_privacy(valid | {"NSPrivacyCollectedDataTypes": items})

    def run_build(self, action, archive_team=None, fail_verify=False):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        args = ["ios.py", action]
        if action == "testflight":
            args.extend(["--team", self.team, "--build", "7"])
        calls = []

        def xcode(command, log, timeout, env):
            if "-exportArchive" in command:
                self.assertEqual(env["PATH"], "/usr/bin:/bin:/usr/sbin:/sbin")
            calls.append(command)
            if command[-1] == "archive":
                archive = Path(command[command.index("-archivePath") + 1])
                archive.mkdir()
                (archive / "Info.plist").write_bytes(plistlib.dumps({
                    "ApplicationProperties": {"Team": archive_team or ""}
                }))
            return 0

        with (redirect_stdout(io.StringIO()),
              patch.object(ios, "OUTPUT", root),
              patch.object(sys, "argv", args),
              patch.object(ios, "prepare_project", return_value=root / "SideSkate.xcodeproj"),
              patch.object(ios, "verify_app", side_effect=RuntimeError("bad pack") if fail_verify else None),
              patch.object(ios.subprocess, "run") as sign_check,
              patch.object(ios.check, "run", side_effect=xcode)):
            self.calls = calls
            ios.main()
            self.assertEqual(sign_check.called, action == "testflight")
        return calls

    def test_local_builds_never_provision_or_upload(self):
        for action in ("device", "simulator", "archive"):
            with self.subTest(action=action):
                command, = self.run_build(action)
                self.assertIn("CODE_SIGNING_ALLOWED=NO", command)
                self.assertNotIn("-allowProvisioningUpdates", command)
                self.assertEqual(command[-1], "archive" if action == "archive" else "build")

    def test_upload_uses_verified_archive_and_explicit_team(self):
        build, upload = self.run_build("testflight", self.team)
        self.assertEqual(build[-1], "archive")
        self.assertIn("-allowProvisioningUpdates", build)
        self.assertEqual(build[build.index("-archivePath") + 1], upload[upload.index("-archivePath") + 1])
        options = plistlib.loads(Path(upload[upload.index("-exportOptionsPlist") + 1]).read_bytes())
        self.assertEqual(options["destination"], "upload")
        self.assertEqual(options["method"], "app-store-connect")
        self.assertEqual(options["teamID"], self.team)
        self.assertFalse(options["manageAppVersionAndBuildNumber"])

    def test_mismatched_team_or_bad_package_blocks_upload(self):
        for team, bad_pack in [("OTHERTEAM2", False), (self.team, True)]:
            with self.subTest(team=team):
                with self.assertRaises(RuntimeError):
                    self.run_build("testflight", team, bad_pack)
                self.assertEqual(len(self.calls), 1)
