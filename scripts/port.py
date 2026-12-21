"""Build the pinned Android sources into an offline JavaScriptCore resource."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build"
PIN = "e3c0725cd3d94a1a1cb802499f0de82ebeb81596"
VERSION = "2.4.10"
DIGEST = "473dd66c7a3ef4b182065b3da670466c1bf2773a9dbb0ed8b33a39fe9d4f876d"
MODULES = ("Neuro", "Music", "Player", "Theme", "Library", "Shorts", "Playback", "Search")


def compiler():
    tools = BUILD / "tools"
    tools.mkdir(exist_ok=True, parents=True)
    archive = tools / f"kotlin-compiler-{VERSION}.zip"
    if not archive.is_file():
        url = f"https://github.com/JetBrains/kotlin/releases/download/v{VERSION}/{archive.name}"
        urllib.request.urlretrieve(url, archive)
    if hashlib.sha256(archive.read_bytes()).hexdigest() != DIGEST:
        raise SystemExit("Kotlin compiler checksum mismatch")
    lib = tools / "kotlinc" / "lib"
    if not (lib / "kotlin-compiler.jar").is_file():
        with zipfile.ZipFile(archive) as z:
            z.extractall(tools)
    java = Path(os.environ["JAVA_HOME"]) / "bin" / "java" if "JAVA_HOME" in os.environ else "java"
    return [str(java), "-Xmx3g", "-Dfile.encoding=UTF-8", "-cp", str(lib / "*"),
            "org.jetbrains.kotlin.cli.js.K2JSCompiler", "-kotlin-home", str(lib.parent),
            "-libraries", str(lib / "kotlin-stdlib-js.klib"), "-ir-output-name", "AndroidFlow",
            "-opt-in=kotlin.js.ExperimentalJsExport", "-target", "es2015", "-module-kind", "plain"]


def prepare(name, stage, upstream):
    module = ROOT / "Port" / name
    folder = stage / name
    folder.mkdir()
    for line in (module / "sources.txt").read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        source = (upstream / line).resolve()
        if upstream not in source.parents or source.suffix != ".kt":
            raise ValueError(f"Bad Android source path {line}")
        if (folder / source.name).exists():
            raise ValueError(f"Duplicate source file {line}")
        shutil.copyfile(source, folder / source.name)
    if (module / "prepare.py").exists():
        subprocess.run([sys.executable, str(module / "prepare.py"), str(folder)],
                       check=True, env=dict(os.environ, FLOW_ANDROID_ROOT=str(upstream)))
    for path in module.glob("*.kt"):
        shutil.copyfile(path, folder / path.name)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("module", nargs="?", choices=MODULES)
    parser.add_argument("--android", type=Path)
    parser.add_argument("--compile-only", action="store_true", help="Skip JS linking and tests")
    args = parser.parse_args()
    modules = [args.module] if args.module else list(MODULES)
    upstream = args.android or ROOT / "Vendor" / "Flow"
    if not args.android and not (upstream / "app").exists():
        upstream = ROOT.parent / "Flow-Android"
    upstream = upstream.resolve()
    if (upstream / ".git").exists():
        git = ["git", "-C", str(upstream)]
        if subprocess.check_output(git + ["rev-parse", "HEAD"], text=True).strip() != PIN:
            raise SystemExit("Unexpected Flow revision. Run git submodule update --init.")
        subprocess.run(git + ["diff", "--quiet", "HEAD", "--", "app/src/main"], check=True)
    else:
        manifest = json.loads((upstream.parent / "source.json").read_text())
        if manifest["revision"] != PIN:
            raise SystemExit("Wrong Android source archive")
        for path, digest in manifest["files"].items():
            if hashlib.sha256((upstream / path).read_bytes()).hexdigest() != digest:
                raise SystemExit("Changed Android source: " + path)
    cmd = compiler()
    with TemporaryDirectory(dir=BUILD, prefix="port-") as work:
        stage = Path(work)
        for name in modules:
            prepare(name, stage, upstream)
        files = sorted(str(path) for path in stage.rglob("*.kt"))
        print("Compiling", len(files), "files for", ", ".join(modules), flush=True)
        subprocess.run(cmd + ["-Xir-produce-klib-file", "-ir-output-dir", str(stage / "lib")] + files, check=True)
        if args.compile_only:
            return
        subprocess.run(cmd + ["-Xir-produce-js", "-Xir-dce", "-main", "noCall",
                              "-Xinclude=" + str(stage / "lib" / "AndroidFlow.klib"),
                              "-ir-output-dir", str(stage / "js")], check=True)
        js = stage / "js" / "AndroidFlow.js"
        subprocess.run(["node", str(ROOT / "Tests" / "android.cjs"), str(js)] + modules, check=True)
        out = BUILD / (args.module + ".js") if args.module else ROOT / "Flow" / "AndroidFlow.txt"
        shutil.copyfile(js, out)
        print(out, out.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
