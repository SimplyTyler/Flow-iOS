// SPDX-License-Identifier: GPL-3.0-only
// iOS adapter for the Flow Android Client, https://github.com/Flow-Tube/Flow
import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.recommendation.FlowNeuroEngine
import io.github.aedev.flow.data.recommendation.InteractionType
import io.github.aedev.flow.data.recommendation.NeuroTokenizer
import io.github.aedev.flow.data.recommendation.NeuroTopicCatalog

@JsExport
fun flowTopics(@Suppress("UNUSED_PARAMETER") input: String): String =
    JSON.stringify(NeuroTopicCatalog.TOPIC_CATEGORIES.map { category ->
        val item = js("({})")
        item.name = category.name
        item.topics = category.topics.toTypedArray()
        item
    }.toTypedArray())

// Android's TimeDecay reads relative dates on feed rows. iOS supplies Unix seconds.
private fun uploadAge(now: Double, published: Double?): String {
    if (published == null) return ""
    val hours = ((now - published) / 3600).toInt().coerceAtLeast(0)
    val days = hours / 24
    return when {
        days == 0 -> "$hours hours ago"
        days < 7 -> "$days days ago"
        days < 30 -> "${days / 7} weeks ago"
        days < 365 -> "${days / 30} months ago"
        else -> "${days / 365} years ago"
    }
}

private fun neuroVideo(item: dynamic, now: Double): Video {
    val published = item.published as? Double
    val channel = item.channel as String
    val id = item.id as String
    return Video(
        id = id,
        title = item.title as String,
        channelName = channel,
        channelId = (item.channelID as? String)?.takeIf { it.isNotBlank() }
            ?: channel.trim().lowercase().ifEmpty { id },
        thumbnailUrl = "",
        isShort = item.isShort as? Boolean ?: false,
        duration = (item.duration as? Double)?.toInt()?.coerceAtLeast(0) ?: 0,
        viewCount = 0,
        uploadDate = uploadAge(now, published),
        timestamp = ((published ?: now) * 1000).toLong(),
        timestampIsExact = published != null,
    )
}

/** Build the user's taste from local state. No profile data survives this call. */
@JsExport
fun flowNeuro(input: String): String {
    val data = JSON.parse<dynamic>(input)
    val now = data.now as Double
    val hour = data.hour as Int
    val history = data.history.unsafeCast<Array<dynamic>>()
    val saved = data.saved.unsafeCast<Array<dynamic>>()
    val following = data.following.unsafeCast<Array<String>>().toSet()
    val seen = history.mapTo(HashSet()) { it.id as String }
    val candidates = data.candidates.unsafeCast<Array<dynamic>>()
        .filter { seen.add(it.id as String) }
        .map { neuroVideo(it, now) }
    if (candidates.isEmpty()) return "[]"

    // Replay bounded, newest-first library snapshots from oldest to newest.
    // Use the full history above for exclusions, even beyond the replay window.
    val engine = FlowNeuroEngine(NeuroTokenizer())
    for (item in saved.take(50).asReversed()) {
        engine.learn(neuroVideo(item, now), InteractionType.SAVED, 0f, (now * 1000).toLong())
    }
    for (item in history.take(150).asReversed()) {
        val fraction = (item.fraction as? Double)?.coerceIn(0.0, 1.0)?.toFloat() ?: 0f
        val played = item.played as? Double ?: now
        val interaction = if (fraction > 0f) InteractionType.WATCHED else InteractionType.CLICK
        engine.learn(neuroVideo(item, now), interaction, fraction, (played * 1000).toLong())
    }
    val ranked = engine.rank(candidates, following, (now * 1000).toLong(), hour)
    return JSON.stringify(ranked.map { it.id }.toTypedArray())
}
