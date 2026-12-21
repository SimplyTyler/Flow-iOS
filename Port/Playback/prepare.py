"""Keep the upstream speed decisions and quality labels, excluding Android-only types."""
from pathlib import Path
import sys

root = Path(sys.argv[1])
speed = root / "PlaybackSpeedPolicy.kt"
source = speed.read_text(encoding="utf-8")
package = source.splitlines()[0]
body = source[source.index("internal sealed interface SpeedDecision"):source.index("/** What the screen already knows")]
speed.write_text(package + '\n\nprivate const val MUSIC_VIDEO_TYPE_PODCAST_EPISODE = "MUSIC_VIDEO_TYPE_PODCAST_EPISODE"\n\n' + body, encoding="utf-8")

codec = root / "VideoCodecUtils.kt"
source = codec.read_text(encoding="utf-8")
parts = [
    source.splitlines()[0], "object VideoCodecUtils {",
    next(line for line in source.splitlines() if "private const val HIGH_FRAME_RATE_FPS =" in line),
    source[source.index("    fun codecLabelFromKey"):source.index("    /**\n     * Composite key")],
    source[source.index("    fun qualityLabelWithFrameRate"):source.index("    fun playbackCodecRank")],
    "}",
]
codec.write_text("\n".join(parts) + "\n", encoding="utf-8")
