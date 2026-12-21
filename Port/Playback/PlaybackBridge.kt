// SPDX-License-Identifier: GPL-3.0-only
// iOS time and preference adapter for the Flow Android Client.
@file:OptIn(ExperimentalJsExport::class)

import androidx.media3.common.C
import io.github.aedev.flow.player.BackgroundPlaybackPolicy
import io.github.aedev.flow.player.MusicResumePolicy
import io.github.aedev.flow.player.PlaybackResumePolicy
import io.github.aedev.flow.player.PlaylistQueueOrder
import io.github.aedev.flow.player.ResumeRewindPolicy
import io.github.aedev.flow.player.seekTarget
import io.github.aedev.flow.player.stream.VideoCodecUtils
import io.github.aedev.flow.ui.screens.player.PlaybackSpeedPolicy
import io.github.aedev.flow.ui.screens.player.SpeedDecision
import kotlin.math.roundToLong

private fun milliseconds(seconds: Double?): Long =
    if (seconds == null || !seconds.isFinite()) 0L else (seconds * 1000).roundToLong()

/** Swift and the IFrame player use seconds. Flow's Android policies use milliseconds. */
@JsExport
fun flowPlayback(input: String): String {
    val data = JSON.parse<dynamic>(input)
    val position = milliseconds(data.position as? Double)
    val duration = milliseconds(data.duration as? Double).takeIf { it > 0L } ?: C.TIME_UNSET
    val result = when (data.action as String) {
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
