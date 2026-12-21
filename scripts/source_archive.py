"""Ship the corresponding sources, including the submodule GitHub's default archives omit."""
import json
import hashlib
from pathlib import Path
from subprocess import check_output
from zipfile import ZipFile, ZIP_DEFLATED
from port import ROOT, PIN

upstream = ROOT / "Vendor" / "Flow"


def files(repo):
    result = check_output(["git", "-C", repo, "ls-files", "-z"]).decode("utf8")
    return [repo / f for f in result.split("\0") if f and (repo / f).is_file()]


def main():
    target = ROOT / "dist" / "Flow-source.zip"
    target.parent.mkdir(exist_ok=True)
    if check_output(["git", "-C", upstream, "rev-parse", "HEAD"], text=True).strip() != PIN:
        raise SystemExit("Wrong Android revision")
    manifest = {}
    with ZipFile(target, "w", compression=ZIP_DEFLATED, compresslevel=4) as z:
        for path in files(ROOT) + files(upstream):
            name = path.relative_to(ROOT).as_posix()
            z.write(path, "Flow-iOS/" + name)
            if path.is_relative_to(upstream) and path.suffix in (".kt", ".txt", ".xml"):
                manifest[path.relative_to(upstream).as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
        z.writestr("Flow-iOS/Vendor/source.json", json.dumps({"revision": PIN, "files": manifest}))


if __name__ == "__main__":
    main()
