"""Exercise the public packaging command without a Mac or a signed app."""

import base64
import hashlib
import json
import plistlib
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
import zipfile
from datetime import datetime
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
REPO = "SimplyTyler/Flow-iOS"
PNG = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk"
    "+A8AAQUBAScY42YAAAAASUVORK5CYII="
)


class PackageTests(unittest.TestCase):
    def setUp(self):
        workspace = tempfile.TemporaryDirectory(dir=ROOT)
        self.addCleanup(workspace.cleanup)
        self.root = Path(workspace.name)
        self.app = self.root / "build" / "Flow.app"
        self.output = self.root / "dist"
        (self.root / "scripts").mkdir()
        shutil.copy(ROOT / "scripts" / "package.py", self.root / "scripts")
        icon_set = self.root / "Flow/Assets.xcassets/AppIcon.appiconset"
        icon_set.mkdir(parents=True)
        (icon_set / "AppIcon.png").write_bytes(PNG)
        (self.app / "en.lproj").mkdir(parents=True)
        (self.app / "en.lproj" / "Sample.strings").write_bytes(b"sample")
        (self.app / "Flow").write_bytes(b"test executable")
        self.plist = self.app / "Info.plist"
        self.info = {
            "CFBundleIdentifier": "io.github.simplytyler.flow",
            "CFBundleName": "Flow",
            "CFBundleExecutable": "Flow",
            "CFBundlePackageType": "APPL",
            "CFBundleSupportedPlatforms": ["iPhoneOS"],
            "MinimumOSVersion": "16.0",
            "UIBackgroundModes": ["audio"],
            "CFBundleShortVersionString": "2.4.1",
            "CFBundleVersion": "17",
        }
        self.plist.write_bytes(plistlib.dumps(self.info, fmt=plistlib.FMT_BINARY))

    def package(self, repo=REPO, output="dist", error=None):
        result = subprocess.run(
            [sys.executable, "scripts/package.py", "build/Flow.app", output, "--repo", repo],
            cwd=self.root, text=True, capture_output=True,
        )
        if error is None:
            self.assertEqual(result.returncode, 0, result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(error, result.stderr)
            self.assertFalse((self.output / "source.json").exists())

    def test_ipa_layout_and_executable_permissions(self):
        self.package()
        with zipfile.ZipFile(self.output / "Flow.ipa") as archive:
            prefix = "Payload/Flow.app/"
            self.assertIsNone(archive.testzip())
            self.assertEqual(set(archive.namelist()), {
                prefix + name for name in ("Flow", "Info.plist", "en.lproj/Sample.strings")
            })
            self.assertEqual(archive.read(prefix + "Info.plist"), self.plist.read_bytes())
            self.assertEqual(archive.read(prefix + "Flow"), b"test executable")
            binary = archive.getinfo(prefix + "Flow")
            self.assertEqual(binary.create_system, 3)
            self.assertEqual(stat.S_IMODE(binary.external_attr >> 16), 0o755)
            plist = archive.getinfo(prefix + "Info.plist")
            self.assertEqual(stat.S_IMODE(plist.external_attr >> 16), 0o644)

    def test_release_links_permissions_and_checksums(self):
        self.package()
        project = f"https://github.com/{REPO}/releases"
        assets = f"{project}/download/v2.4.1"
        source = json.loads((self.output / "source.json").read_bytes())
        self.assertEqual(source["sourceURL"], f"{project}/latest/download/source.json")
        app, = source["apps"]
        self.assertEqual(app["name"], "Flow")
        self.assertEqual(app["developerName"], "SimplyTyler")
        self.assertEqual(app["bundleIdentifier"], self.info["CFBundleIdentifier"])
        self.assertEqual(app["appPermissions"], {"entitlements": [], "privacy": {}})
        self.assertEqual(app["iconURL"], f"{assets}/icon.png")
        self.assertEqual((self.output / "icon.png").read_bytes(), PNG)
        release, = app["versions"]
        self.assertNotIn("marketplaceID", app)
        self.assertNotIn("buildVersion", release)
        self.assertEqual(release["version"], "2.4.1")
        self.assertEqual(release["minOSVersion"], "16.0")
        self.assertEqual(release["downloadURL"], f"{assets}/Flow.ipa")
        self.assertEqual(release["size"], (self.output / "Flow.ipa").stat().st_size)
        datetime.strptime(release["date"], "%Y-%m-%dT%H:%M:%SZ")
        self.assertEqual(app["versionDate"], release["date"])
        for key in ("version", "size", "downloadURL"):
            self.assertEqual(app[key], release[key])
        sums = (self.output / "SHA256SUMS").read_text().splitlines()
        self.assertCountEqual(sums, [
            hashlib.sha256((self.output / name).read_bytes()).hexdigest() + "  " + name
            for name in ("Flow.ipa", "icon.png", "source.json")
        ])

    def test_repackaging_uses_the_new_plist_and_repository(self):
        self.package()
        self.info["CFBundleShortVersionString"] = "3.0"
        self.plist.write_bytes(plistlib.dumps(self.info))
        self.package(repo="OtherOwner/Video")
        source = json.loads((self.output / "source.json").read_bytes())
        self.assertEqual(source["apps"][0]["versions"][0]["downloadURL"],
                         "https://github.com/OtherOwner/Video/releases/download/v3.0/Flow.ipa")

    def test_reject_incompatible_metadata(self):
        for key, invalid in {
            "CFBundleIdentifier": "io.github.simplytyler.Flow",
            "CFBundleExecutable": "../Flow",
            "CFBundleDisplayName": "Other",
            "CFBundleName": "Other",
            "CFBundlePackageType": "FMWK",
            "CFBundleSupportedPlatforms": ["iPhoneSimulator"],
            "DTPlatformName": "iphonesimulator",
            "MinimumOSVersion": "17.0",
            "UIBackgroundModes": [],
            "CFBundleShortVersionString": "1.0/other",
            "CFBundleVersion": 17,
            "NSCameraUsageDescription": "Record video",
        }.items():
            with self.subTest(key=key):
                self.plist.write_bytes(plistlib.dumps({**self.info, key: invalid}))
                self.package(error=key)

    def test_reject_signed_build_or_unexpected_entitlements(self):
        for name in ("embedded.mobileprovision", "_CodeSignature", "Flow.entitlements"):
            with self.subTest(name=name):
                path = self.app / name
                path.touch()
                self.package(error=name)
                self.assertFalse((self.output / "Flow.ipa").exists())
                path.unlink()

    def test_reject_empty_executable(self):
        (self.app / "Flow").write_bytes(b"")
        self.package(error="executable")

    def test_reject_invalid_destination(self):
        self.package(repo="owner/repo/extra", error="OWNER/REPOSITORY")
        self.package(output="build/Flow.app/dist", error="outside the app")


if __name__ == "__main__":
    unittest.main()
