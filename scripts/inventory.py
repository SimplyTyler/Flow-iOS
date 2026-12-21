"""Inventory every upstream file and identify the exact Kotlin inputs used by the iOS build."""
from collections import Counter
from hashlib import sha256
from pathlib import Path
from subprocess import check_output
import json
import re

root = Path(__file__).resolve().parents[1]
up = root / "Vendor" / "Flow"
modules = {}
for manifest in (root/"Port").glob("*/sources.txt"):
    for row in manifest.read_text(encoding="utf8").splitlines():
        if row.strip() and not row.startswith("#"):
            modules[row.strip()] = manifest.parent.name

def run():
    report = {"revision": check_output(["git","-C",str(up),"rev-parse","HEAD"],text=True).strip()}
    paths = check_output(["git","-C",str(up),"ls-files","-z"]).decode("utf8").strip("\0").split("\0")
    records = []
    screens = Counter()
    group = "app/src/main/java/io/github/aedev/flow/"
    for path in paths:
        blob = (up/path).read_bytes()
        entry = dict(path=path, bytes=len(blob), sha256=sha256(blob).hexdigest())
        if path.endswith(".kt"):
            text = blob.decode("utf-8-sig")
            entry["lines"] = len(text.splitlines())
            entry["composables"] = len(re.findall(r"@Composable\b", text))
            entry["tests"] = len(re.findall(r"@Test\b", text))
            if path.startswith(group+"ui/screens/"):
                screens[path[len(group+"ui/screens/"):].split("/")[0]] += 1
            module = modules.get(path.removeprefix(group)) or modules.get(path)
            if module:
                entry["port"] = module
        records.append(entry)
    report["totals"] = {
        "files":len(records),
        "Kotlin":sum(r["path"].endswith(".kt") for r in records),
        "mainKotlin":sum(r["path"].endswith(".kt") and r["path"].startswith("app/src/main/") for r in records),
        "tests":sum(r.get("tests",0) for r in records),
        "screens":dict(screens),
        "compiledInputs":dict(Counter(r["port"] for r in records if "port" in r)),
    }
    print(json.dumps(report, indent=2))
    report["files"] = records
    (root/"dist").mkdir(exist_ok=True)
    (root/"dist"/"upstream-inventory.json").write_text(json.dumps(report, indent=2), encoding="utf8")

if __name__ == "__main__":
    run()
