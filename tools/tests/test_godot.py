"""Engine resolution must honor explicit choices and skip incompatible defaults."""
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import godot


@unittest.skipUnless(os.name == "posix", "POSIX executable fixture")
class EngineResolution(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.folder = Path(self.temporary.name)
        self.old = self.binary(self.folder / "bin/godot4", "4.6.stable.official.test")
        self.supported = self.binary(self.folder / godot.RELEASE / godot.ASSETS["Linux"][2], "4.7.stable.official.test")

    def tearDown(self):
        self.temporary.cleanup()

    def binary(self, path, version):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("#!/bin/sh\nprintf '%s\\n' '" + version + "'\n")
        path.chmod(0o755)
        return path

    def test_wrong_path_version_falls_back_to_pinned_cache(self):
        with patch.dict(os.environ, {"PATH": str(self.old.parent)}, clear=True), patch.object(godot, "CACHE", self.folder), patch("godot.platform.system", return_value="Linux"):
            self.assertEqual(godot.resolve(), str(self.supported.resolve()))

    def test_explicit_incompatible_engine_is_rejected(self):
        with patch.dict(os.environ, {"GODOT": str(self.old)}, clear=True), patch.object(godot, "CACHE", self.folder):
            with self.assertRaisesRegex(RuntimeError, "4.6"):
                godot.resolve()

    def test_explicit_command_can_resolve_on_path(self):
        selected = self.binary(self.old.parent / "my-godot", "4.7.stable.official.test")
        with patch.dict(os.environ, {"PATH": str(selected.parent), "GODOT": "my-godot"}, clear=True):
            self.assertEqual(godot.resolve(), str(selected.resolve()))

    def test_mac_web_selects_an_installed_engine_template_pair(self):
        app = self.binary(self.folder / "Applications/Godot", "4.7.1.stable.official.test")
        pinned = self.binary(self.folder / godot.RELEASE / godot.ASSETS["Darwin"][2], "4.7.stable.official.test")
        with patch.dict(os.environ, {"PATH": ""}, clear=True), patch.object(godot, "CACHE", self.folder), \
                patch.object(godot, "MACOS_APPLICATION", str(app)), patch("godot.platform.system", return_value="Darwin"), \
                patch("godot.Path.home", return_value=self.folder):
            installed = godot.template_dir("4.7.1.stable.official.test")
            self.assertEqual(installed, self.folder / "Library/Application Support/Godot/export_templates/4.7.1.stable")
            installed.mkdir(parents=True)
            (installed / "web_nothreads_release.zip").touch()
            self.assertEqual(godot.resolve(), str(pinned.resolve()))
            self.assertEqual(godot.resolve(web=True), str(app.resolve()))
            with patch.dict(os.environ, {"GODOT": str(pinned)}):
                with self.assertRaisesRegex(RuntimeError, "4.7.stable/"):
                    godot.resolve(web=True)
