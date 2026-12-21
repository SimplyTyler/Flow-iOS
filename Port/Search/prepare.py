"""Compile Flow's search model, history and filter encoder on Kotlin/JS."""
from pathlib import Path
import re
import sys

stage = Path(sys.argv[1])


def adapt(name, change):
    path = stage / (name + ".kt")
    source = path.read_text(encoding="utf-8")
    updated = change(source)
    if source == updated:
        raise ValueError("Unexpected source for " + name)
    path.write_text(updated, encoding="utf-8")


def history(source):
    # Swift stores the words in separate video and music histories. Only the query
    # participates in ordering and matching, so there is no need for Android UUIDs.
    model = source[source.index("data class SearchHistoryItem("):source.index("enum class SearchHistoryScope")]
    model = model.replace("UUID.randomUUID().toString()", '""').replace("System.currentTimeMillis()", "0L")
    limit = re.search(r"const val DEFAULT_MAX_HISTORY_SIZE = \d+", source).group()
    return source.splitlines()[0] + "\n\n" + model + "internal " + limit + "\n"


def params(source):
    # Only the three non-alphanumeric characters in the standard Base64 alphabet
    # need escaping. Match the encoded token Android sends to YouTube.
    return (source.replace("import java.net.URLEncoder\n", "")
            .replace("import java.util.Base64", "import kotlin.io.encoding.Base64")
            .replace("URLEncoder.encode(Base64.getEncoder().encodeToString(request), Charsets.UTF_8.name())",
                     'Base64.encode(request).replace("+", "%2B").replace("/", "%2F").replace("=", "%3D")'))


def writer(source):
    return (source.replace("import java.io.ByteArrayOutputStream\n", "")
            .replace("value.toByteArray(Charsets.UTF_8)", "value.encodeToByteArray()")
            .replace("java.lang.Float.floatToIntBits(value)", "value.toBits()"))


def folding(source):
    return (source.replace("import java.text.Normalizer\n", "")
            .replace("Normalizer\n        .normalize(this, Normalizer.Form.NFD)", '(this.asDynamic().normalize("NFD") as String)'))


adapt("SearchHistoryRepository", history)
# The request timing and cancellation use Swift concurrency. Keep the duplicate filter.
adapt("SearchSuggestionPolicy", lambda source:
      source[:source.index("import kotlinx.coroutines")] + "\n" + source[source.index("fun <T> List<T>.withoutShownHistory"):])
adapt("YouTubeSearchParams", params)
adapt("ProtobufWriter", writer)
adapt("SearchFolding", folding)

# Android's SettingEntry holds Compose resource IDs. On iOS each hit carries
# the Swift page identifier. Kotlin/JS uses Unicode's punctuation category.
adapt("SettingsSearch", lambda source:
      source.replace("import io.github.aedev.flow.ui.components.settings.SettingEntry\n", "")
            .replace("val entry: SettingEntry,", "val entry: String,")
            .replace(r"\\p{Punct}", r"\\p{P}"))
