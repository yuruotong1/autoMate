import base64
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("update_feed", ROOT / "mac/update_feed.py")
feed = importlib.util.module_from_spec(spec)
spec.loader.exec_module(feed)


class UpdatesTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.folder = Path(self.temp.name)
        self.plist = self.folder / "Info.plist"
        self.plist.write_bytes((ROOT / "mac/Info.plist").read_bytes())
        self.public = base64.b64encode(bytes(range(32))).decode()
        self.signature = base64.b64encode(bytes(range(64))).decode()

    def configured(self, version="0.4.5", build="18"):
        feed.configure(self.plist, {"AUTOMATE_VERSION": version, "AUTOMATE_BUILD": build,
                                   "AUTOMATE_UPDATE_PUBLIC_KEY": self.public})
        return plistlib.loads(self.plist.read_bytes())

    def write_feed(self, version, build):
        info = self.configured(version, build)
        archive = self.folder / feed.metadata(info)["archive"]
        archive.write_bytes(b"test archive")
        path = self.folder / f"{version}-{build}.xml"
        path.write_bytes(feed.appcast(info, archive, self.signature, "owner/repo", '修复 <截图> & "粘贴"\n第二行'))
        return path

    def test_source_build_needs_no_signing_secret(self):
        feed.configure(self.plist, {})
        info = plistlib.loads(self.plist.read_bytes())
        self.assertNotIn("SUPublicEDKey", info)
        self.assertEqual(info["CFBundleIdentifier"], "local.tongmu.mini")
        self.assertFalse(info["SUAllowsAutomaticUpdates"])

    def test_signed_release_configuration(self):
        info = self.configured("0.5.0", "27")
        self.assertEqual(feed.metadata(info), {"version":"0.5.0", "build":"27",
                         "tag":"desktop-v0.5.0-27", "archive":"autoMate-0.5.0-27-mac-arm64.zip"})
        self.assertEqual(info["SUPublicEDKey"], self.public)
        self.assertTrue(info["SUVerifyUpdateBeforeExtraction"])
        self.assertTrue(info["SURequireSignedFeed"])
        self.assertTrue(info["SURequireFeedBundleIdentifier"])
        self.assertFalse(info["SUAllowsPackageUpdates"])

    def test_reject_invalid_configuration(self):
        original = self.plist.read_bytes()
        for env in [{"AUTOMATE_VERSION":"../bad"}, {"AUTOMATE_VERSION":"1.0"},
                    {"AUTOMATE_BUILD":"-1"}, {"AUTOMATE_BUILD":"1.5"},
                    {"AUTOMATE_UPDATE_PUBLIC_KEY":"bad"},
                    {"AUTOMATE_UPDATE_FEED_URL":"http://example.com/update.xml"},
                    {"AUTOMATE_UPDATE_FEED_URL":"https://name:password@example.com/update.xml"}]:
            with self.subTest(env=env), self.assertRaises(ValueError):
                feed.configure(self.plist, env)
            self.assertEqual(self.plist.read_bytes(), original)

    def test_feed_matches_archive_and_escapes_notes(self):
        root = ET.parse(self.write_feed("0.4.5", "18"))
        item = root.find("./channel/item")
        self.assertEqual(item.findtext("description"), '修复 <截图> & "粘贴"\n第二行')
        self.assertEqual(item.findtext(f"{{{feed.SPARKLE}}}version"), "18")
        self.assertEqual(item.findtext(f"{{{feed.SPARKLE}}}hardwareRequirements"), "arm64")
        self.assertEqual(item.findtext(f"{{{feed.SPARKLE}}}minimumSystemVersion"), "14.0")
        enclosure = item.find("enclosure")
        self.assertEqual(enclosure.get("length"), "12")
        self.assertEqual(enclosure.get("url"), "https://github.com/owner/repo/releases/download/desktop-v0.4.5-18/autoMate-0.4.5-18-mac-arm64.zip")
        self.assertEqual(enclosure.get(f"{{{feed.SPARKLE}}}edSignature"), self.signature)

    def test_refuse_mismatched_archive_and_invalid_signature(self):
        info = self.configured()
        archive = self.folder / "wrong.zip"
        archive.write_bytes(b"data")
        with self.assertRaises(ValueError):
            feed.appcast(info, archive, self.signature, "owner/repo", "notes")
        archive = archive.rename(self.folder / feed.metadata(info)["archive"])
        with self.assertRaises(ValueError):
            feed.appcast(info, archive, "missing", "owner/repo", "notes")

    def test_download_page_follows_exact_release_and_excludes_untrusted_notes(self):
        mac = self.write_feed("0.6.1", "29")
        windows = self.folder / "windows.json"
        details = {"version": "0.6.1", "build": 29, "repo": "owner/repo", "notes": "[Download](https://example.org)"}
        windows.write_text(json.dumps(details))
        page = feed.download_page(mac, windows, "owner/repo")
        for asset in ["autoMate-0.6.1-29-mac-arm64.zip", "Tongmu-0.6.1-29-win-x64.exe", "SHA256SUMS"]:
            self.assertIn("https://github.com/owner/repo/releases/download/desktop-v0.6.1-29/" + asset, page)
        self.assertNotIn("example.org", page)
        self.assertIn("尚未公证", page)
        self.assertNotIn("尚未公证", feed.download_page(mac, windows, "owner/repo", signed=True))
        for mismatch in [{"build": 28}, {"version": "0.6.2"}, {"repo": "other/repo"}]:
            windows.write_text(json.dumps({**details, **mismatch}))
            with self.assertRaises(ValueError):
                feed.download_page(mac, windows, "owner/repo")

    def test_only_advance_published_versions(self):
        previous = self.write_feed("0.4.5", "20")
        feed.check_newer(self.write_feed("0.4.5", "21"), previous)
        feed.check_newer(self.write_feed("0.5.0", "22"), previous)
        for version, build in [("0.4.5", "19"), ("0.4.5", "20"), ("0.4.4", "25")]:
            with self.subTest(version=version, build=build), self.assertRaises(ValueError):
                feed.check_newer(self.write_feed(version, build), previous)

    def test_refuse_another_product_or_empty_feed(self):
        previous = self.write_feed("0.4.5", "18")
        current = self.write_feed("0.4.6", "19")
        previous.write_text(previous.read_text().replace("local.tongmu.mini", "other.product"))
        with self.assertRaises(ValueError):
            feed.check_newer(current, previous)
        previous.write_text('<rss><channel><title>Empty</title></channel></rss>')
        with self.assertRaises(ValueError):
            feed.check_newer(current, previous)

    def test_key_backup_cannot_be_overwritten(self):
        key = self.folder / "update.key"
        def run(command):
            return subprocess.run(["node", str(ROOT / "mac/update-key.mjs"), command, str(key)],
                                  capture_output=True, text=True)
        generated = run("generate")
        self.assertEqual(generated.returncode, 0, generated.stderr)
        self.assertEqual(run("public").stdout, generated.stdout)
        self.assertEqual(len(base64.b64decode(generated.stdout)), 32)
        original = key.read_bytes()
        self.assertNotEqual(run("generate").returncode, 0)
        self.assertEqual(key.read_bytes(), original)
        self.assertEqual(os.stat(key).st_mode & 0o777, 0o600)
        self.assertNotIn(original.decode().strip(), generated.stdout)


if __name__ == "__main__":
    unittest.main()
