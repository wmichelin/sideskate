"""Verify TestFlight release behavior without a key, network or Xcode."""
from contextlib import redirect_stdout
import io
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import testflight as tf


def resource(kind, identifier, **attrs):
    return dict(type=kind, id=identifier, attributes=attrs)


class TestFlight(unittest.TestCase):
    def setUp(self):
        self.enterContext(redirect_stdout(io.StringIO()))
        self.groups = [resource("betaGroups", str(i), name=name, isInternalGroup=internal)
                       for i, (name, internal) in enumerate(tf.GROUPS.items())]
        self.detail = resource("buildBetaDetails", "detail", internalBuildState=tf.LIVE,
                               externalBuildState="READY_FOR_BETA_SUBMISSION", autoNotifyEnabled=False)
        self.build = resource("builds", "build", version="36", expired=False, processingState="VALID")
        self.included = [self.detail]
        self.writes = []
        self.pending = []

    def api(self, path, method="GET", data=None):
        if method == "GET":
            if "betaReviewState" in path:
                return {"data": self.pending}
            if path.startswith("builds?"):
                self.assertIn("filter[version]=36", path)
                self.assertIn("filter[app]=" + tf.APP, path)
                return {"data": [self.build], "included": self.included}
            if path.startswith(f"apps/{tf.APP}/betaGroups?"):
                return {"data": self.groups}
            self.fail(path)
        self.writes.append((method, path))
        if path == "betaBuildLocalizations":
            self.assertEqual(data["relationships"]["build"]["data"]["id"], "build")
            self.included.append(resource("betaBuildLocalizations", "en", **data["attributes"]))
        elif path == "buildBetaDetails/detail":
            self.detail["attributes"].update(data["attributes"])
        elif path in ("betaGroups/0/relationships/builds", "betaGroups/1/relationships/builds"):
            self.assertEqual(data, [dict(type="builds", id="build")])
            self.included.append(self.groups[int(path.split("/")[1])])
        elif path == "betaAppReviewSubmissions":
            self.assertTrue(self.detail["attributes"]["autoNotifyEnabled"])
            self.assertEqual(data["relationships"]["build"]["data"]["id"], "build")
            self.detail["attributes"]["externalBuildState"] = "WAITING_FOR_BETA_REVIEW"
        else:
            self.fail(path)

    def test_assign_and_submit_then_resume_without_repeating_writes(self):
        tf.distribute(self.api, "36", "Play")
        self.assertEqual(self.writes, [
            ("POST", "betaBuildLocalizations"), ("PATCH", "buildBetaDetails/detail"),
            ("POST", "betaGroups/0/relationships/builds"), ("POST", "betaGroups/1/relationships/builds"),
            ("POST", "betaAppReviewSubmissions")])
        self.writes.clear()
        tf.distribute(self.api, "36", "Play")
        self.detail["attributes"]["externalBuildState"] = tf.LIVE
        tf.distribute(self.api, "36", "Play")
        self.assertFalse(self.writes)

    def test_pending_review_preserves_other_submission_and_finishes_internal(self):
        self.pending = [resource("builds", "older", version="35")]
        with self.assertRaisesRegex(RuntimeError, "35"):
            tf.distribute(self.api, "36", "Play")
        self.assertIn(self.groups[0], self.included)
        self.assertNotIn(self.groups[1], self.included)
        self.assertNotIn(("POST", "betaAppReviewSubmissions"), self.writes)

    def test_wrong_group_type_stops_before_external_assignment(self):
        self.groups[1]["attributes"]["isInternalGroup"] = True
        with self.assertRaisesRegex(RuntimeError, "SideSkate Beta"):
            tf.distribute(self.api, "36", "Play")
        self.assertNotIn(self.groups[1], self.included)

    def test_expired_build_cannot_be_distributed(self):
        self.build["attributes"]["expired"] = True
        with self.assertRaisesRegex(RuntimeError, "expired"):
            tf.distribute(self.api, "36", "Play")
        self.assertFalse(self.writes)

    def test_valid_build_with_delayed_beta_details(self):
        for detail in (None, self.detail):
            api = Mock(side_effect=[{"data": [self.build], "included": self.groups}, {"data": detail}])
            found = tf.find_build(api, "36")
            api.assert_called_with("builds/build/buildBetaDetail")
            if detail:
                self.assertEqual(found, ("build", detail, set(tf.GROUPS), None))
            else:
                self.assertIsNone(found)

    def test_playtests_require_explicit_deploy_flag(self):
        sha = "a" * 40
        for flags, feature in (([], None), (["--skate-preview"], "skate_preview"), (["--rear-preview"], "rear_preview")):
            argv = ["testflight.py", "deploy", "36", "--sha", sha, "--notes", "Play", *flags]
            with (self.subTest(flags=flags), patch.object(sys, "argv", argv),
                  patch.object(tf, "Connect"), patch.object(tf, "check_unused"),
                  patch.object(tf, "archive", side_effect=RuntimeError("stop before signing")) as archive,
                  self.assertRaisesRegex(RuntimeError, "stop before signing")):
                tf.main()
            archive.assert_called_once_with(sha, "36", feature)

    def test_upload_appearing_during_signing_stops_release(self):
        processing = {"data": [resource("buildUploads", "new", cfBundleVersion="36")]}
        api = Mock(side_effect=[{"data": []}] * 3 + [processing, {"data": []}])
        with patch.object(tf, "archive"), patch.object(tf, "sign"), patch.object(tf, "upload") as upload:
            with self.assertRaisesRegex(RuntimeError, "already used"):
                tf.deploy(api, "b" * 40, "36", "Play")
            upload.assert_not_called()

    def test_remote_must_match_before_archiving(self):
        sha = "a" * 40
        with patch.object(tf, "output", side_effect=["git@github.com:wmichelin/sideskate.git",
                                                     "main", sha, "b" * 40]):
            with self.assertRaisesRegex(RuntimeError, "Remote main changed"):
                tf.archive(sha, "36")

    def test_signing_check_exports_a_copy_and_never_uploads(self):
        with tempfile.TemporaryDirectory() as tmp:
            original = Path(tmp) / "SideSkate.xcarchive/Products/Applications/SideSkate.app"
            original.mkdir(parents=True)
            (original / "Info.plist").write_bytes(plistlib.dumps(dict(
                CFBundleIdentifier=tf.BUNDLE_ID, CFBundleShortVersionString=tf.VERSION, CFBundleVersion="36")))

            def export(command, **kwargs):
                self.assertEqual(command[:2], ["xcodebuild", "-exportArchive"])
                dest = command[command.index("-exportPath") + 1]
                self.assertNotEqual(dest.parent, Path(tmp))
                settings = plistlib.loads((dest.parent / "Export.plist").read_bytes())
                self.assertEqual(settings["destination"], "export")
                self.assertEqual(settings["signingStyle"], "manual")
                self.assertEqual(settings["teamID"], tf.TEAM)
                self.assertIn(tf.BUNDLE_ID, settings["provisioningProfiles"])
                dest.mkdir()
                (dest / "test.ipa").touch()
                return Mock(returncode=0)

            with patch.object(sys, "argv", ["testflight.py", "check-signing", tmp]), \
                    patch.object(tf.subprocess, "run", side_effect=export), patch.object(tf, "output"), \
                    patch.object(tf, "verify") as verify, patch.object(tf, "upload") as upload, \
                    patch.object(tf, "Connect") as connect:
                tf.main()
                verify.assert_called_once()
                upload.assert_not_called()
                connect.assert_not_called()
            self.assertEqual(list(Path(tmp).iterdir()), [Path(tmp) / "SideSkate.xcarchive"])
