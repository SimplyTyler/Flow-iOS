"""Build the import side of Flow's file codecs with Kotlin/JS JSON and URL readers."""
from pathlib import Path
import re
import sys


folder = Path(sys.argv[1])


def cut(source, first, stop, replacement=""):
    start = source.index(first)
    return source[:start] + replacement + source[source.index(stop, start):]


def read(path):
    source = path.read_text(encoding="utf-8")
    source = re.sub(r"^import .*\n", "", source, flags=re.M)
    source = re.sub(r"@Serializable\n|@SerialName\(.+?\) ", "", source)
    return source.replace("\n\n", "\n\nimport io.github.aedev.flow.ios.*\n", 1)


newpipe = folder / "NewPipeSubscriptionCodec.kt"
text = read(newpipe)
text = cut(text, "data class NewPipeSubscriptionExport", "object NewPipeSubscriptionCodec")
text = cut(text, "    private val reader", "private data class ImportItem")
text = cut(text, "    fun encode(", "    /** Fails")
text = cut(text, "    /** A stored channel", "    private fun parseChannelUrl")
text = text.replace("private data class ImportItem", "    internal data class ImportItem")
text = text.replace("private val ChannelIdPattern", "internal val ChannelIdPattern")
text = cut(text, "            reader", "\n                .filter { it.serviceId", "            readSubscriptions(json)")
newpipe.write_text(text, encoding="utf-8")

playlist = folder / "PlaylistFile.kt"
text = read(playlist)
text = cut(text, "private const val MAX_FILE_NAME_LENGTH", "private val VideoIdPattern")
text = cut(text, "private val UnsafeFileNameChars", "/**")
text = cut(text, ") {\n    fun toVideo()", "/** What reading", ")\n\n")
text = cut(text, "    private val json", "    /** Reads")
text = text.replace("json.decodeFromString(PlaylistFile.serializer(), text)", "readPlaylist(text)")
text = text[:text.index("    /** A name for")] + "}\n"
playlist.write_text(text, encoding="utf-8")
