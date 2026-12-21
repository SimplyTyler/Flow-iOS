@file:OptIn(ExperimentalJsExport::class)

import io.github.aedev.flow.data.local.SponsorBlockAction
import io.github.aedev.flow.data.model.DeArrowContent
import io.github.aedev.flow.data.model.DeArrowThumbnail
import io.github.aedev.flow.data.model.DeArrowTitle
import io.github.aedev.flow.data.model.SponsorBlockCategories
import io.github.aedev.flow.data.model.SponsorBlockSegment
import io.github.aedev.flow.data.repository.DeArrowBrandingPolicy
import io.github.aedev.flow.player.sponsorblock.SponsorBlockActionPolicy
import io.github.aedev.flow.player.sponsorblock.SponsorBlockSegmentResolver
import kotlin.js.json

private fun entries(value: dynamic): Array<dynamic> =
    if (js("Array.isArray(value)") as Boolean) value.unsafeCast<Array<dynamic>>() else emptyArray()

private fun nonnegative(value: dynamic): Double? =
    (value as? Double)?.takeIf { it.isFinite() && it >= 0.0 }

private fun segment(entry: dynamic): SponsorBlockSegment? {
    if (entry == null) return null
    val category = entry.category as? String ?: return null
    val action = entry.actionType as? String ?: return null
    val id = entry.UUID as? String ?: return null
    val times = entries(entry.segment)
    if (category !in SponsorBlockCategories.all || action !in SponsorBlockCategories.actionTypes ||
        id.isBlank() || times.size != 2) return null
    val start = nonnegative(times[0])?.toFloat() ?: return null
    val end = nonnegative(times[1])?.toFloat() ?: return null
    if (!end.isFinite() || end <= start || action == "full" || action == "poi") return null
    return SponsorBlockSegment(category, listOf(start, end), id, action)
}

@JsExport
fun flowSegments(input: String): String {
    val data = JSON.parse<dynamic>(input)
    if (data.segments == null) {
        val defaults = json()
        for (key in SponsorBlockCategories.all) defaults[key] = SponsorBlockCategories.defaultAction(key).name
        return JSON.stringify(json(
            "categories" to SponsorBlockCategories.all.toTypedArray(),
            "actionTypes" to SponsorBlockCategories.actionTypes.toTypedArray(),
            "defaults" to defaults
        ))
    }
    val segments = entries(data.segments).mapNotNull(::segment)
    val position = nonnegative(data.position)?.toFloat() ?: return "{}"
    val actions = mutableMapOf<String, SponsorBlockAction>()
    if (data.overrides != null) {
        for (category in SponsorBlockCategories.all) {
            val action = data.overrides[category] as? String ?: continue
            val allowed = SponsorBlockCategories.actionsFor(category)
            allowed.firstOrNull { it.name == action }?.let { actions[category] = it }
        }
    }
    val once = entries(data.once).mapNotNull { it as? String }.toMutableSet()
    val handled = entries(data.handled).mapNotNull { it as? String }.toMutableSet()
    if (data.rewound == true) {
        for (item in segments) {
            if (SponsorBlockSegmentResolver.isRewoundBefore(position, item)) handled.remove(item.uuid)
        }
    }
    val hit = SponsorBlockSegmentResolver.resolve(segments, position, actions, once, handled)
    val skip = hit?.takeIf { it.skipsAutomatically }
    skip?.covered?.mapTo(handled) { it.uuid }
    skip?.chain?.filter {
        SponsorBlockActionPolicy.actionFor(it, actions) == SponsorBlockAction.SKIP_ONCE
    }?.mapTo(once) { it.uuid }
    val manual = (hit ?: SponsorBlockSegmentResolver.resolve(segments, position, actions, once))
        ?.takeIf { SponsorBlockActionPolicy.showsSkipButton(it.action, it.segment.uuid in once) && !it.skipsAutomatically }
    return JSON.stringify(json(
        "target" to skip?.targetSec,
        "mute" to (hit?.action == SponsorBlockAction.MUTE),
        "manual" to manual?.let { json("category" to it.segment.category, "target" to it.targetSec) },
        "once" to once.toTypedArray(),
        "handled" to handled.toTypedArray()
    ))
}

@JsExport
fun flowBranding(input: String): String {
    val data = JSON.parse<dynamic>(input)
    val id = data.videoID as? String ?: return "{}"
    if (!Regex("^[A-Za-z0-9_-]{11}$").matches(id)) return "{}"
    val raw = JSON.parse<dynamic>(data.payload as String)
    if (raw == null) return "{}"
    val content = DeArrowContent(
        titles = entries(raw.titles).mapNotNull { title ->
            if (title == null) return@mapNotNull null
            DeArrowTitle(title.title as? String ?: "", title.votes as? Int ?: 0,
                title.locked == true, title.original == true)
        },
        thumbnails = entries(raw.thumbnails).mapNotNull { image ->
            if (image == null) return@mapNotNull null
            DeArrowThumbnail(nonnegative(image.timestamp), image.votes as? Int ?: 0,
                image.locked == true, image.original == true)
        },
        randomTime = nonnegative(raw.randomTime)?.takeIf { it <= 1 },
        videoDuration = nonnegative(raw.videoDuration)
    )
    val branding = DeArrowBrandingPolicy.resolve(
        content, id, fallbackDurationSeconds = 0, useRandomFrame = true, isLiveOrUpcoming = false
    )
    return JSON.stringify(json(
        "title" to branding?.title,
        "thumbnailUrl" to branding?.thumbnailUrl,
        "youTubeFrames" to (branding?.youTubeFrames ?: false)
    ))
}
