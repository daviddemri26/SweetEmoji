"""Exercise the release sequence with no network, signing keys, Git writes or Apple uploads."""
import hashlib
import os
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
from unittest.mock import patch

from Tools import publish


class PublishTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.addCleanup(os.chdir, Path.cwd())
        os.chdir(temp.name)
        self.root = Path.cwd()
        Path("Resources").mkdir()
        Path("docs").mkdir()
        Path("Resources/Info.plist").write_bytes(plistlib.dumps({
            "CFBundleVersion": "3", "CFBundleShortVersionString": "1.1.0",
            "CFBundleIdentifier": "test", "SUPublicEDKey": "public",
            "SUFeedURL": publish.SITE + "appcast.xml",
        }))
        Path("ReleaseNotes.md").write_text("# SweetEmoji 1.1.0\n\nRelease changes")
        old = publish.DOWNLOAD + "v1.0.0/SweetEmoji-1.0.0.dmg"
        Path("README.md").write_text(old)
        Path("docs/index.html").write_text(old + '<p class="compatibility">v1.0.0 · macOS</p>')
        self.events = []
        self.uploaded = False

    def command(self, *args, **kwargs):
        if args[0] == publish.BIN / "generate_keys":
            return "public"
        if args[0] == "./Tools/build.sh":
            self.events.append("build")
            dmg = Path(".build/SweetEmoji-1.1.0.dmg")
            dmg.write_bytes(b"test")
            digest = hashlib.sha256(dmg.read_bytes()).hexdigest()
            dmg.with_suffix(".dmg.sha256").write_text(f"{digest}  {dmg.name}\n")
        if args[:3] == ("gh", "release", "create"):
            self.events.append("upload")
            self.uploaded = True
        if args[:3] == ("gh", "release", "view"):
            return "v1.1.0" if self.uploaded else "v1.0.0"
        if args[:2] == ("git", "ls-remote"):
            return "abc\trefs/heads/main" + ("\nabc\trefs/tags/v1.1.0" if self.uploaded else "")
        if args[:2] == ("git", "push"):
            self.events.append("push")
        if args[0] == "git":
            return {"rev-parse": "abc", "remote": f"https://{publish.REPO}.git", "branch": "main"}.get(args[1], "")

    def release(self, mode, fail=False):
        def download(url, expected, **kwargs):
            self.events.append("download" if url.startswith(publish.DOWNLOAD) else "pages")
            if fail:
                raise SystemExit("Unverified asset")

        with patch.object(publish, "ROOT", self.root), patch.object(publish, "run", self.command), \
                patch.object(publish, "verify_public", download), patch.object(publish, "appcast", return_value=b"signed"), \
                patch.object(sys, "argv", ["publish.py", mode]), patch("builtins.print"):
            publish.main()

    def test_failed_download_keeps_pages_intact_and_can_resume(self):
        with self.assertRaisesRegex(SystemExit, "Unverified asset"):
            self.release("--publish", fail=True)
        self.assertFalse(publish.FEED.exists())
        self.assertIn("1.0.0", Path("README.md").read_text())
        self.release("--resume")
        self.assertEqual(self.events, ["build", "upload", "download", "download", "download", "push", "pages", "pages"])
        self.assertEqual(publish.FEED.read_bytes(), b"signed")
        self.assertIn("SweetEmoji-1.1.0.dmg", Path("README.md").read_text())
        self.assertNotIn("1.0.0", Path("docs/index.html").read_text())

    def test_existing_tag_stops_before_build(self):
        self.uploaded = True
        with self.assertRaisesRegex(SystemExit, "Unexpected tag"):
            self.release("--publish")
        self.assertEqual(self.events, [])

    def test_both_versions_must_advance(self):
        publish.FEED.write_text(f'<rss xmlns:s="{publish.SPARKLE[1:-1]}"><channel><item>'
                                '<s:version>12</s:version><s:shortVersionString>1.9.0</s:shortVersionString>'
                                '</item></channel></rss>')
        for version, build in [("1.10.0", "12"), ("1.9.0", "13")]:
            with self.assertRaises(SystemExit):
                publish.check_version(version, build)
        self.assertEqual(publish.check_version("1.10.0", "13"), "v1.9.0")
