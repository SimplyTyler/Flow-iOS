"""Use Flow's authored palettes and color expansion without the Android UI layer."""

import json
import os
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET


folder = Path(sys.argv[1])
strings = Path(os.environ["FLOW_ANDROID_ROOT"]) / "app/src/main/res/values/strings.xml"
labels = {entry.attrib["name"]: entry.text for entry in ET.parse(strings).findall("string")}


def resource(match):
    text = labels[match.group(1)]
    return json.dumps(text, ensure_ascii=False).replace("$", r"\$")


def adapt(filename, before=None):
    path = folder / filename
    source = path.read_text(encoding="utf-8")
    if before:
        source = source[:source.index(before)]
    source = re.sub(r"^import (?!androidx\.compose\.ui\.graphics\.Color$).*\n", "", source, flags=re.M)
    source = source.replace("@Immutable\n", "")
    if filename == "ThemeCatalog.kt":
        # Resolve Android string resources at build time instead of shipping a resource loader.
        source = re.sub(r"@StringRes\s+", "", source).replace(": Int", ": String")
        source = re.sub(r"R\.string\.(theme_\w+)", resource, source)
    path.write_text(source.rstrip() + "\n", encoding="utf-8")


adapt("Theme.kt", "data class ExtendedColors(")
adapt("PaletteColors.kt", "/** [this] as it shows over [ground]")
adapt("CustomTheme.kt")
adapt("ThemeCatalog.kt")
