"""Swap the two JVM-only dependencies in the staged MusicBrain model."""

import sys
from pathlib import Path


model = Path(sys.argv[1]) / "MusicBrainModels.kt"
source = model.read_text(encoding="utf-8")
for android, ios in [
    ("import java.util.Calendar\nimport java.util.EnumMap", "import kotlin.js.Date"),
    ("EnumMap(MusicTimeBucket::class.java)", "HashMap()"),
    (
        """val cal = Calendar.getInstance().apply { timeInMillis = timestampMs }
            val day = cal.get(Calendar.DAY_OF_WEEK)
            val isWeekend = day == Calendar.SATURDAY || day == Calendar.SUNDAY
            return fromParts(cal.get(Calendar.HOUR_OF_DAY), isWeekend)""",
        """val local = Date(timestampMs.toDouble())
            val day = local.getDay()
            return fromParts(local.getHours(), day == 0 || day == 6)""",
    ),
]:
    if source.count(android) != 1:
        raise ValueError(f"Review upstream MusicBrainModels.kt for {android!r}")
    source = source.replace(android, ios)
model.write_text(source, encoding="utf-8")
