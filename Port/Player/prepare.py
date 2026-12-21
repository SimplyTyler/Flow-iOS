"""Keep Flow's player policies, replacing JVM serializers and OkHttp URL construction only."""

from pathlib import Path
import re
import sys


root = Path(sys.argv[1])


def patch(name, transform):
    path = root / name
    source = path.read_text(encoding='utf-8')
    result = transform(source)
    if source == result:
        raise ValueError(f"Upstream format changed in {name}")
    path.write_text(result, encoding='utf-8')


def action_only(source):
    # The rest of the file is Android DataStore. Retain the action enum verbatim.
    start = source.index("enum class SponsorBlockAction {")
    end = source.index("\n}", start) + 2
    return source.split("\n", 1)[0] + "\n\n" + source[start:end] + "\n"


def replace_url_builder(source):
    # The adapter supplies an 11-character video ID and a nonnegative, finite timestamp.
    source = source.replace("import okhttp3.HttpUrl.Companion.toHttpUrl\n", "")
    start = source.index("        THUMBNAIL_URL\n")
    end = source.index("\n}", start)
    return source[:start] + '        "$THUMBNAIL_URL?videoID=$videoId&time=$timeSeconds"' + source[end:]


patch("PlayerPreferences.kt", action_only)
patch("SponsorBlockSegment.kt", lambda s: re.sub(
    r'@SerializedName\("\w+"\) ', '', s.replace("import com.google.gson.annotations.SerializedName\n", "")))
patch("DeArrowContent.kt", lambda s: s.replace(
    "import kotlinx.serialization.Serializable\n", "").replace("@Serializable\n", ""))
patch("DeArrowBrandingPolicy.kt", replace_url_builder)
