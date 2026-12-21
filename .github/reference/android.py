"""Capture first-run behavior on a disposable emulator. No account or media playback."""
from pathlib import Path
import re
import subprocess
import time
import xml.etree.ElementTree as ET

out = Path("reference")
out.mkdir(exist_ok=True)

def adb(*args):
    return subprocess.check_output(["adb", *args], timeout=40)

def snapshot(name):
    time.sleep(3)
    (out/f"{name}.png").write_bytes(adb("exec-out", "screencap", "-p"))
    for attempt in range(4):
        adb("shell", "uiautomator", "dump", "/sdcard/view.xml")
        data = adb("exec-out", "cat", "/sdcard/view.xml")
        if data.startswith(b"<?xml"):
            break
        time.sleep(1)
    (out/f"{name}.xml").write_bytes(data)
    nodes = list(ET.fromstring(data).iter("node"))
    print(name, [(e.get("text") or e.get("content-desc"))[:44] for e in nodes if e.get("text") or e.get("content-desc")][:18])
    return nodes

def tap(nodes, *labels):
    for label in labels:
        for e in nodes:
            if label.lower() in [e.get(k,"").lower() for k in ["text","content-desc"]] and e.get("enabled")=="true":
                l,t,r,b=map(int,re.findall(r"\d+",e.get("bounds")))
                adb("shell","input","tap",str((l+r)//2),str((t+b)//2))
                return True
    return False

time.sleep(6)
for index in range(11):
    ui = snapshot(f"setup{index}")
    if not tap(ui, "Skip", "Get started", "Start watching", "Not now", "Maybe later", "Next", "Continue", "Don't allow", "Got it"):
        break
time.sleep(7)
ui = snapshot("home")
for name, label in [("music","Music"),("subscriptions","Subs"),("library","Library"),("settings","Settings")]:
    if tap(ui,label):
        ui = snapshot(name)
