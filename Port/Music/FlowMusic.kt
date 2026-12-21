/*
 * SPDX-License-Identifier: GPL-3.0-only
 * MusicBrain session and backfill adapter for iOS, adapted from MusicBrainEngine.kt
 * and MusicBrainBackfill.kt in the Flow Android Client (C) 2025–2026 Flow | A-EDev.
 * https://github.com/Flow-Tube/Flow
 */
@file:OptIn(kotlin.js.ExperimentalJsExport::class)

import io.github.aedev.flow.data.recommendation.music.*
import kotlin.js.JsExport
import kotlin.js.JSON

private class MusicRow(val row: dynamic) {
    val id: String = row.id
    val artist: String = row.channel
    val nameKey = musicArtistKey(null, artist)
    val channelID: String? = row.channelID as? String
    val playedMs: Long? = (row.played as? Double)?.let { (it * 1000).toLong() }
    val fraction = (row.fraction as? Double ?: MusicBrainParams.BACKFILL_UNKNOWN_PROGRESS)
        .coerceIn(0.0, 1.0)
}

private fun musicRows(rows: dynamic): List<MusicRow> {
    if (rows == null) return emptyList()
    return List(rows.length as Int) { i -> MusicRow(rows[i]) }.filter { it.id.isNotBlank() }
}

@JsExport
fun flowMusic(input: String): String {
    val payload = JSON.parse<dynamic>(input)
    val now = ((payload.now as Double) * 1000).toLong()
    val surface = payload.surface as? String ?: MusicBrainRanker.SURFACE_QUICK_PICKS
    val candidates = musicRows(payload.candidates).distinctBy { it.id }
    val history = musicRows(payload.history).take(MusicBrainParams.BACKFILL_MAX_ROWS)
    val saved = musicRows(payload.saved)

    // oEmbed can omit the channel ID. Only pair a display name with an unambiguous ID.
    val ids = (candidates + history + saved)
        .filter { it.nameKey.isNotEmpty() && !it.channelID.isNullOrBlank() }
        .groupBy { it.nameKey }
        .mapValues { (_, tracks) -> tracks.mapNotNull { it.channelID }.distinct().singleOrNull() }
    fun artistKey(track: MusicRow): String =
        musicArtistKey(track.channelID ?: ids[track.nameKey], track.artist)

    // Rebuild from the iOS library on each request. Clearing history removes all learned state.
    val brain = MusicBrain()
    var lastCounted: Pair<String, Long>? = null
    for (track in history.asReversed()) {
        val key = artistKey(track)
        val crossed = MusicBrainLearn.newlyCrossed(0.0, track.fraction)
        if (key.isEmpty() || crossed.isEmpty()) continue
        val signal = MusicSignal(
            trackId = track.id,
            artistKey = key,
            artistDisplay = track.artist,
            percentPlayed = track.fraction,
            title = track.row.title,
        )
        val played = track.playedMs?.takeIf { it in 1L..now }
        val coArtist = lastCounted?.takeIf {
            played != null && played - it.second in 0L until MusicBrainParams.SESSION_GAP_MS && it.first != key
        }?.first
        if (MusicBrainLearn.applyMusicSignal(brain, signal, crossed, played ?: now, coArtist)) {
            lastCounted = played?.let { key to it }
        }
    }
    MusicBrainLearn.decayRotationIfDue(brain, now)
    for (track in saved) {
        MusicBrainLearn.setFavouriteArtist(brain, artistKey(track), track.artist, true)
    }

    val result = when (surface) {
        "on_repeat" -> MusicBrainRanker.heavyRotation(brain, now, history.size)
        "time_of_day" -> MusicBrainRanker.timeOfDayRotation(brain, now, history.size)
        "rediscover" -> MusicBrainRanker.rediscover(brain, now, history.size)
        "daily_mix" -> MusicBrainMixes.dailyMixes(brain, now, 1).firstOrNull()?.seedTrackIds.orEmpty()
        else -> {
            val tracks = candidates.map { MusicRankInput(it.id, artistKey(it)) }
            MusicBrainRanker.rank(brain, tracks, surface, now).map { tracks[it].trackId }
        }
    }
    return JSON.stringify(result.toTypedArray())
}
