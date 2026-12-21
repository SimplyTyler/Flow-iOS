// SPDX-License-Identifier: GPL-3.0-only
// Maps Flow's validated import results to the iOS Video and Channel models.
@file:OptIn(kotlin.js.ExperimentalJsExport::class)

import io.github.aedev.flow.data.backup.*
import io.github.aedev.flow.data.playlist.*
import kotlin.js.json

@JsExport
fun flowLibrary(input: String): String {
    val request = JSON.parse<dynamic>(input)
    val text = request.text as String
    val invalid = json("error" to "invalid")
    val result = when (request.kind) {
        "subscriptions" -> {
            val entries = NewPipeSubscriptionCodec.decode(text).getOrNull() ?: return JSON.stringify(invalid)
            val channels = entries.mapNotNull {
                // The iOS feed reader requires a channel ID.
                val id = (it.ref as? NewPipeChannelRef.Id)?.channelId ?: return@mapNotNull null
                json("id" to id, "name" to it.name.ifBlank { id })
            }
            json("channels" to channels.toTypedArray(), "skipped" to entries.size - channels.size)
        }
        "playlist" -> when (val read = PlaylistFileCodec.decode(text)) {
            PlaylistFileRead.NotAPlaylist -> invalid
            PlaylistFileRead.TooNew -> json("error" to "version")
            is PlaylistFileRead.Read -> {
                val header = read.file.playlist
                val videos = read.file.videos.map {
                    json(
                        "id" to it.id, "title" to it.title.ifBlank { it.id },
                        "channel" to it.channelName.ifBlank { "YouTube" },
                        "channelID" to it.channelId.takeIf(NewPipeSubscriptionCodec.ChannelIdPattern::matches),
                        "published" to it.publishedAt.takeIf { value -> value > 0 }?.toDouble(),
                    )
                }
                json(
                    "name" to header.name.trim(), "description" to header.description,
                    "isMusic" to header.isMusic, "kind" to PlaylistFileKind.of(read.file)?.wire,
                    "videos" to videos.toTypedArray(),
                )
            }
        }
        else -> invalid
    }
    return JSON.stringify(result)
}
