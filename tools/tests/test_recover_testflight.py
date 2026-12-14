"""Release provenance and duplicate-upload checks. Never contact Apple."""
import json
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import recover_testflight as recovery


class Recovery(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.sha = "b" * 40
        (self.root / "commit.txt").write_text(self.sha)
        self.settings = self.root / "test.json"
        self.settings.write_text(json.dumps({"keyID": "example", "issuerID": "example"}))
        self.ipa = self.root / "app.ipa"
        self.apps = (self.root / "original", self.root / "signed")
        for app in self.apps:
            app.mkdir()
            (app / "Info.plist").write_bytes(plistlib.dumps({
                "CFBundleIdentifier": recovery.BUNDLE_ID, "CFBundleVersion": "26",
                "CFBundleShortVersionString": "1.0.0",
            }))
            (app / "SideSkate.pck").write_bytes(b"game")

    def test_changed_game_pack_rejected(self):
        (self.apps[1] / "SideSkate.pck").write_bytes(b"other")
        with patch.object(recovery, "binary_uuid", return_value="same"), self.assertRaisesRegex(RuntimeError, "pack"):
            recovery.verify(*self.apps, "TESTTEAM01")

    def test_wrong_executable_rejected(self):
        with patch.object(recovery, "binary_uuid", side_effect=["a", "b"]), self.assertRaisesRegex(RuntimeError, "UUID"):
            recovery.verify(*self.apps, "TESTTEAM01")

    def test_wrong_team_rejected(self):
        with patch.object(recovery, "binary_uuid", return_value="same"), \
                patch.object(recovery, "output", return_value="Authority=Apple Distribution: Test\nTeamIdentifier=OTHER"), \
                self.assertRaisesRegex(RuntimeError, "team"):
            recovery.verify(*self.apps, "TESTTEAM01")

    @patch.object(recovery.subprocess, "run")
    def test_upload_requires_exact_remote_and_cannot_repeat(self, run):
        url = "git@github.com:wmichelin/sideskate.git"
        with patch.object(recovery, "output", side_effect=[url, "a" * 40]), self.assertRaisesRegex(RuntimeError, "main"):
            recovery.upload(self.root, self.ipa, self.settings)
        run.assert_not_called()
        with patch.object(recovery, "output", side_effect=[url, self.sha]):
            recovery.upload(self.root, self.ipa, self.settings)
        run.assert_called_once()
        self.assertEqual(run.call_args.args[0][:4], ["xcrun", "altool", "--upload-app", "-f"])
        with patch.object(recovery, "output", side_effect=[url, self.sha]), self.assertRaises(FileExistsError):
            recovery.upload(self.root, self.ipa, self.settings)
        run.assert_called_once()

    @patch.object(recovery.subprocess, "run")
    def test_accepted_xcode_delivery_blocks_recovery(self, run):
        (self.root / "upload.log").write_text("** EXPORT SUCCEEDED **")
        with patch.object(recovery, "output", return_value="https://github.com/wmichelin/sideskate"), \
                self.assertRaisesRegex(RuntimeError, "already"):
            recovery.upload(self.root, self.ipa, self.settings)
        run.assert_not_called()
