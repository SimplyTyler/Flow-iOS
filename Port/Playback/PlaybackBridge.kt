// SPDX-License-Identifier: GPL-3.0-only
// iOS time and preference adapter for the Flow Android Client.
@file:OptIn(ExperimentalJsExport::class)

import androidx.media3.common.C
import io.github.aedev.flow.player.BackgroundPlaybackPolicy
import io.github.aedev.flow.player.MusicFailureStreak
import io.github.aedev.flow.player.MusicPlaybackRecoveryPlanner
import io.github.aedev.flow.player.MusicResumePolicy
import io.github.aedev.flow.player.PlaybackResumePolicy
import io.github.aedev.flow.player.PlaybackStartupPolicy
import io.github.aedev.flow.player.PlaylistQueueOrder
import io.github.aedev.flow.player.ResumeRewindPolicy
import io.github.aedev.flow.player.ServicePlaybackLoadPolicy
import io.github.aedev.flow.player.factory.BandwidthSeeds
import io.github.aedev.flow.player.live.LiveEdgePolicy
import io.github.aedev.flow.player.quality.LiveQualityPick
import io.github.aedev.flow.player.quality.LiveQualitySelection
import io.github.aedev.flow.player.seekTarget
import io.github.aedev.flow.player.stream.VideoCodecUtils
import io.github.aedev.flow.ui.screens.player.PlaybackSpeedPolicy
import io.github.aedev.flow.ui.screens.player.SpeedDecision
import kotlin.js.json
import kotlin.math.roundToLong

private fun milliseconds(seconds: Double?): Long =
    if (seconds == null || !seconds.isFinite()) 0L else (seconds * 1000).roundToLong()

private fun liveQuality(data: dynamic): String {
    val pickID = data.pickID as? String
    val pickHeight = data.pickHeight as? Int
    val pick = if (pickID != null && pickHeight != null) LiveQualityPick(pickID, pickHeight) else null
    val target = LiveQualitySelection.targetHeight(data.videoID as String, pick, data.height as Int)
    val offered = if (data.offered == null) emptyList()
        else data.offered.unsafeCast<Array<Int>>().filter { it > 0 }.sortedDescending()
    // Auto must stay unrestricted even when a fixed set of variants is known.
    val height = if (target > 0) LiveQualitySelection.snapToOffered(target, offered) ?: target else 0
    val (width, maxHeight) = if (height == 0) 0 to 0
        else LiveQualitySelection.maxVideoSize(height, data.portrait == true)
    return JSON.stringify(json("height" to height, "width" to width, "maxHeight" to maxHeight))
}

private fun musicFailure(data: dynamic, position: Long): String {
    val ids = data.ids.unsafeCast<Array<String>>().asList()
    val item = MusicPlaybackRecoveryPlanner.resolveFailedItem(
        data.errorIndex as Int, data.current as Int, position, ids
    ) ?: return "null"
    // Swift owns each queue's history, including this failure. Do not share a
    // mutable streak across playback sessions in the JavaScriptCore context.
    val streak = MusicFailureStreak()
    var skip = false
    for (gone in data.failures.unsafeCast<Array<Boolean>>()) {
        skip = streak.skipAfter(gone, ids.size)
        if (!skip) break
    }
    return JSON.stringify(json(
        "index" to item.index, "mediaID" to item.mediaId,
        "position" to item.resumePositionMs.toDouble() / 1000.0, "skip" to skip
    ))
}

private fun bandwidth(data: dynamic): String {
    val now = milliseconds(data.now as? Double)
    val network = data.network as Int
    val saved = BandwidthSeeds.decode(data.seeds as? String ?: "")
    val sample = (data.bps as? Double)?.takeIf { it.isFinite() }?.toLong()
    val updated = if (sample == null) saved else BandwidthSeeds.record(saved, network, sample, now)
    val estimate = BandwidthSeeds.fresh(updated, now)[network] ?: 0L
    return JSON.stringify(json("seeds" to BandwidthSeeds.encode(updated), "bps" to estimate.toDouble()))
}

/** Swift and the IFrame player use seconds. Flow's Android policies use milliseconds. */
@JsExport
fun flowPlayback(input: String): String {
    val data = JSON.parse<dynamic>(input)
    val position = milliseconds(data.position as? Double)
    val duration = milliseconds(data.duration as? Double).takeIf { it > 0L } ?: C.TIME_UNSET
    val result = when (data.action as String) {
        "startup" -> return JSON.stringify(PlaybackStartupPolicy.shouldDelaySecondaryContent(
            data.loading == true, data.playerID as? String, data.requestedID as String
        ))
        "load" -> return JSON.stringify(ServicePlaybackLoadPolicy.decide(
            data.requestedID as String, data.playerID as? String, data.globalID as? String, data.prepared == true
        ).name)
        "liveQuality" -> return liveQuality(data)
        "liveEdge" -> return JSON.stringify(json(
            "atEdge" to LiveEdgePolicy.isAtEdge(duration, position),
            "behind" to LiveEdgePolicy.behindLiveMs(duration, position).toDouble() / 1000.0
        ))
        "musicFailure" -> return musicFailure(data, position)
        "bandwidth" -> return bandwidth(data)
        "quality" -> return JSON.stringify(
            VideoCodecUtils.qualityLabelWithFrameRate(data.height as Int, data.fps as Int)
        )
        "codec" -> return JSON.stringify(VideoCodecUtils.codecLabelFromKey(data.codec as String))
        "speed" -> {
            val original = ((data.speed as? Double) ?: 1.0).toFloat()
            val choice = PlaybackSpeedPolicy.decide(
                isMusic = PlaybackSpeedPolicy.isMusic(null, null, data.audio == true),
                channelSpeed = null,
                musicAtNormalSpeed = data.normalMusic == true,
                rememberSpeed = true,
                rememberedSpeed = original,
            )
            return JSON.stringify(when (choice) {
                is SpeedDecision.Override -> choice.speed
                is SpeedDecision.Remembered -> choice.speed
                SpeedDecision.Normal -> 1f
            })
        }
        "next" -> return JSON.stringify(
            PlaylistQueueOrder.nextIndex(data.count as Int, data.current as Int, data.loop == true)
        )
        "shuffle" -> {
            val indices = (0 until (data.count as Int)).toList()
            val queue = PlaylistQueueOrder.shuffleFromCurrent(indices, data.current as Int)
            return JSON.stringify(queue.items.toTypedArray())
        }
        "start" -> if (data.audio == true) {
            MusicResumePolicy.startPosition(position, duration)
        } else {
            PlaybackResumePolicy.resolveStartPosition(position, duration, resumeAllowed = true)
        }
        "seek" -> seekTarget(position, duration, isLive = data.isLive == true, lengthSeconds = 0L)
        "rewind" -> ResumeRewindPolicy.target(
            positionMs = position,
            pausedForMs = milliseconds(data.paused as? Double),
            rewindMs = milliseconds(data.seconds as? Double),
            minPauseMs = 30_000L,
            isLive = data.isLive == true,
        ) ?: return JSON.stringify(data.position as? Double ?: 0.0)
        "background" -> return JSON.stringify(
            BackgroundPlaybackPolicy.shouldKeepPlaybackInBackground(
                backgroundPlaybackPreferenceEnabled = data.enabled == true,
                explicitBackgroundPlaybackActive = false,
                hasActiveVideo = data.active == true,
            )
        )
        else -> return "null"
    }
    return JSON.stringify(result.toDouble() / 1000.0)
}
