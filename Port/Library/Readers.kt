// SPDX-License-Identifier: GPL-3.0-only
package io.github.aedev.flow.ios

import io.github.aedev.flow.data.backup.NewPipeSubscriptionCodec.ImportItem
import io.github.aedev.flow.data.playlist.*

// JavaScriptCore lacks both java.net.URI and the browser URL API. Accept only web
// links without credentials or custom ports. The Android codec checks the host.
private val webLink = Regex("""https?://([a-z0-9.-]+)(/[^?#\s\\]*)?([?#].*)?""", RegexOption.IGNORE_CASE)
private external fun decodeURIComponent(value: String): String

internal class URI(input: String) {
    private val parts = requireNotNull(webLink.matchEntire(input)).groupValues
    val host: String? = parts[1]
    val path: String? = decodeURIComponent(parts[2])
}

// Mirror kotlinx.serialization's required fields and defaults. Ignore extra keys.
private inline fun <reified T> field(value: dynamic, fallback: T? = null): T {
    if (value === undefined && fallback != null) return fallback
    require(value is T)
    return value
}

private fun rows(value: dynamic): List<dynamic> {
    require(value is Array<*>)
    return value.unsafeCast<Array<dynamic>>().onEach {
        require(it != null && jsTypeOf(it) == "object" && it !is Array<*>)
    }.asList()
}

internal fun readSubscriptions(text: String): List<ImportItem> =
    rows(JSON.parse<dynamic>(text).subscriptions).map {
        ImportItem(integer(it.service_id, 0), field(it.url, ""), field(it.name, ""))
    }

private fun integer(value: dynamic, fallback: Int? = null): Int {
    val number = field<Double>(value, fallback?.toDouble())
    require(number.toInt().toDouble() == number)
    return number.toInt()
}

private fun longField(value: dynamic, fallback: Long? = null): Long {
    val number = field<Double>(value, fallback?.toDouble())
    require(number.isFinite() && number.toLong().toDouble() == number)
    return number.toLong()
}

internal fun readPlaylist(text: String): PlaylistFile {
    val file = JSON.parse<dynamic>(text)
    val header = file.playlist
    return PlaylistFile(
        format = field(file.format), version = integer(file.version), exportedAt = longField(file.exportedAt),
        playlist = PlaylistFileHeader(
            name = field(header.name), description = field(header.description, ""),
            isMusic = field(header.isMusic, false), kind = if (header.kind == null) null else field<String>(header.kind),
        ),
        videos = rows(file.videos).map {
            PlaylistFileVideo(
                id = field(it.id), title = field(it.title, ""),
                channelName = field(it.channelName, ""), channelId = field(it.channelId, ""),
                channelThumbnailUrl = field(it.channelThumbnailUrl, ""), thumbnailUrl = field(it.thumbnailUrl, ""),
                durationSeconds = integer(it.durationSeconds, 0), viewCount = longField(it.viewCount, 0L),
                uploadDate = field(it.uploadDate, ""), publishedAt = longField(it.publishedAt, 0L),
                description = field(it.description, ""), isMusic = field(it.isMusic, false),
                addedAt = if (it.addedAt == null) null else longField(it.addedAt),
            )
        },
    )
}
