#!/usr/bin/env python3
"""Package an unsigned Flow device build for distribution via SideStore."""

import argparse
import hashlib
import json
import plistlib
import re
import shutil
import stat
import zipfile
from datetime import datetime, timezone
from pathlib import Path
from tempfile import TemporaryDirectory
from xml.parsers.expat import ExpatError


ICON = Path(__file__).resolve().parents[1] / "Flow/Assets.xcassets/AppIcon.appiconset/AppIcon.png"


def read_info(app):
    if app.name != "Flow.app" or not app.is_dir():
        raise ValueError("Expected an unsigned Flow.app directory")
    with (app / "Info.plist").open("rb") as file:
        info = plistlib.load(file)
    if not isinstance(info, dict):
        raise ValueError("Expected a dictionary in Info.plist")
    expected = {
        "CFBundleIdentifier": "io.github.simplytyler.flow",
        "CFBundleName": "Flow",
        "CFBundleExecutable": "Flow",
        "CFBundlePackageType": "APPL",
        "CFBundleSupportedPlatforms": ["iPhoneOS"],
        "MinimumOSVersion": "16.0",
        "UIBackgroundModes": ["audio"],
    }
    for key, value in expected.items():
        if info.get(key) != value:
            raise ValueError(f"Expected {key} = {value!r}, got {info.get(key)!r}")
    if info.get("CFBundleDisplayName", "Flow") != "Flow":
        raise ValueError("Expected CFBundleDisplayName = Flow")
    if info.get("DTPlatformName", "iphoneos") != "iphoneos":
        raise ValueError("Expected DTPlatformName = iphoneos")
    for key in ("CFBundleShortVersionString", "CFBundleVersion"):
        value = info.get(key)
        if not isinstance(value, str) or not re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", value):
            raise ValueError(f"Expected a numeric version string for {key}")
    for key in info:
        if "UsageDescription" in key:
            raise ValueError(f"Declare {key} in the source before releasing this app")
    executable = app / info["CFBundleExecutable"]
    if not executable.is_file() or not executable.stat().st_size:
        raise ValueError(f"Missing or empty app executable at {executable}")
    return info


def write_ipa(app, ipa):
    with zipfile.ZipFile(ipa, "w") as archive:
        for path in sorted(app.rglob("*")):
            if path.is_symlink():
                raise ValueError(f"Unexpected symlink in bundle at {path}")
            if path.name in {"embedded.mobileprovision", "_CodeSignature"}:
                raise ValueError(f"Expected an unsigned bundle, found {path.name}")
            if path.suffix in {".appex", ".entitlements", ".xcent"}:
                raise ValueError(f"Review app permissions before including {path.name}")
            if path.is_dir():
                continue
            name = "Payload/Flow.app/" + path.relative_to(app).as_posix()
            entry = zipfile.ZipInfo.from_file(path, name)
            # Store Unix executable bits even when packaging a copied bundle on Windows.
            executable = path == app / "Flow" or path.stat().st_mode & 0o111
            entry.create_system = 3
            entry.external_attr = (stat.S_IFREG | (0o755 if executable else 0o644)) << 16
            entry.compress_type = zipfile.ZIP_DEFLATED
            with path.open("rb") as src, archive.open(entry, "w") as dst:
                shutil.copyfileobj(src, dst)


def make_source(info, repo, size):
    project = f"https://github.com/{repo}"
    version = info["CFBundleShortVersionString"]
    assets = f"{project}/releases/download/v{version}"
    date = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    release = {
        "version": version,
        "date": date,
        "downloadURL": f"{assets}/Flow.ipa",
        "size": size,
        "minOSVersion": info["MinimumOSVersion"],
    }
    # SideStore treats marketplaceID and buildVersion as notarized app metadata.
    app = {
        "name": info["CFBundleName"],
        "bundleIdentifier": info["CFBundleIdentifier"],
        "developerName": repo.split("/")[0],
        "localizedDescription": (
            "Browse a personalized Home, Shorts, Music, subscriptions and your library. Tune recommendations with Your taste and searchable settings. YouTube uses an optional embedded player. Publisher streams play 10 open works natively from Blender and Incompetech. "
            "Attach your files or direct streams for native playback, background audio and a shared watch queue. Download supported files and eligible on-demand HLS streams for offline use. "
            "This partial iOS port of the Flow Android Client by A-EDev ranks new uploads "
            "with FlowNeuro and MusicBrain on your device. https://github.com/Flow-Tube/Flow"
        ),
        "category": "entertainment",
        "iconURL": f"{assets}/icon.png",
        "appPermissions": {"entitlements": [], "privacy": {}},
        "versions": [release],
        # Older clients read the latest version directly from the app listing.
        "version": version,
        "versionDate": date,
        "downloadURL": release["downloadURL"],
        "size": size,
    }
    return {
        "name": app["name"],
        "identifier": app["bundleIdentifier"] + ".source",
        "sourceURL": f"{project}/releases/latest/download/source.json",
        "website": project,
        "iconURL": app["iconURL"],
        "apps": [app],
        "news": [],
    }


def package(app, output, repo):
    if not re.fullmatch(r"[A-Za-z0-9-]+/[A-Za-z0-9_.-]+", repo) or repo.split("/")[1] in {".", ".."}:
        raise ValueError("Expected --repo OWNER/REPOSITORY")
    if app == output or app in output.parents:
        raise ValueError("Output directory must be outside the app bundle")
    info = read_info(app)
    icon = ICON.read_bytes()
    if not icon.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError(f"Expected a PNG icon at {ICON}")

    output.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=output) as tmp:
        staging = Path(tmp)
        ipa = staging / "Flow.ipa"
        write_ipa(app, ipa)
        source = make_source(info, repo, ipa.stat().st_size)
        (staging / "source.json").write_text(json.dumps(source, indent=2) + "\n", encoding="utf-8")
        (staging / "icon.png").write_bytes(icon)
        names = ["Flow.ipa", "source.json", "icon.png"]
        with (staging / "SHA256SUMS").open("w", encoding="ascii", newline="\n") as sums:
            for name in names:
                digest = hashlib.sha256((staging / name).read_bytes()).hexdigest()
                sums.write(f"{digest}  {name}\n")
        for name in names + ["SHA256SUMS"]:
            (staging / name).replace(output / name)
    print(source["sourceURL"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path, help="Path to the built Flow.app")
    parser.add_argument("output", type=Path, help="Directory for release assets")
    parser.add_argument("--repo", required=True, help="GitHub OWNER/REPOSITORY")
    args = parser.parse_args()
    try:
        package(args.app.resolve(), args.output.resolve(), args.repo)
    except (OSError, ValueError, plistlib.InvalidFileException, ExpatError) as error:
        parser.error(str(error))
