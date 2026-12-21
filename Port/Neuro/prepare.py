"""Adapt copies of Flow Android Client's recommendation sources for Kotlin/JS.

Line ranges refer to the exact Flow revision verified by scripts/port.py. Keep
all weights, training updates, feature extraction, scoring and diversity in
the upstream sources. Android's database, lifecycle and coroutine jobs are
replaced by replay of the iOS snapshot, on a single JavaScriptCore queue.
"""
import json
import os
from pathlib import Path
import re
import sys


stage = Path(sys.argv[1])
android = Path(os.environ["FLOW_ANDROID_ROOT"])


def read(name):
    return (stage / name).read_text(encoding="utf-8")


def write(name, source):
    (stage / name).write_text(source, encoding="utf-8")


def lines(source, first, last):
    return "".join(source.splitlines(keepends=True)[first - 1:last])


def adapt_models():
    # Video and VideoCollaborator don't need the Android serializer here.
    video = lines(read("Models.kt"), 1, 54)
    video = video.replace("import kotlinx.serialization.Serializable", "").replace("@Serializable", "")
    write("Models.kt", video.replace("System.currentTimeMillis()", "kotlin.js.Date.now().toLong()"))

    source = read("NeuroModels.kt")
    # Calendar -> Date. Keep Flow's bucket boundaries and persona names.
    names = re.findall(r"^    ([A-Z_]+)\(R\.string", source, re.M)
    models = (
        lines(source, 1, 16) + lines(source, 20, 51) + """
        fun at(ms: Long, hour: Int = kotlin.js.Date(ms.toDouble()).getHours()): TimeBucket {
            val day = kotlin.js.Date(ms.toDouble()).getDay()
            val isWeekend = day == 0 || day == 6
""" + lines(source, 59, 135)
        # Channel memory, display spellings, UI chips, schema migration and
        # Android resource IDs belong to app persistence and presentation.
        + lines(source, 142, 151) + lines(source, 153, 178)
        + "enum class FlowPersona { " + ", ".join(names) + " }\n"
        + lines(source, 195, None)
    )
    write("NeuroModels.kt", models)


def adapt_text():
    # JVM classpath dictionaries become read-only string constants, parsed
    # lazily by Flow's original frequency, stop-word and script-fold readers.
    resource_base = android / "app/src/main/resources"
    table = ["package io.github.aedev.flow.data.recommendation",
             "internal fun neuroResource(name: String): String? = when (name) {"]
    for path in Path(__file__).with_name("resources.txt").read_text().splitlines():
        file = android / path
        key = file.relative_to(resource_base).as_posix()
        value = json.dumps(file.read_text(encoding="utf-8"), ensure_ascii=False).replace("$", r"\$")
        table.append(f'    "/{key}" -> {value}')
    write("NeuroResources.kt", "\n".join(table + ["    else -> null", "}", ""]))

    for name in ("RankTrace.kt", "NeuroText.kt", "NeuroTokenizer.kt", "NeuroLanguages.kt", "NeuroSpecificity.kt"):
        source = read(name)
        if name == "NeuroText.kt":
            # PlatformWordBreaker lives in NeuroPlatform.kt.
            source = lines(source, 1, 17) + lines(source, 37, 189) + """
            c.category in markCategories
""" + lines(source, 194, None)
            source = re.sub(r"Normalizer\s*\.normalize\(marks, Normalizer.Form.NFKC\)",
                            '(marks.asDynamic().normalize("NFKC") as String)', source)
        if name == "NeuroTokenizer.kt":
            # JVM Snowball is unavailable in JSCore. Use the same normalized
            # lemma path as key spec 1, retaining newer phrase and Han handling.
            source = lines(source, 1, 922) + """
    fun keyOf(word: String): String = normalizeLemma(word)
""" + lines(source, 929, None)
        source = re.sub(r"^import java\..*\n", "", source, flags=re.M)
        source = re.sub(r"\w+::class.java.getResourceAsStream\(", "neuroResource(", source)
        source = source.replace("stream.bufferedReader(Charsets.UTF_8).useLines", "stream.lineSequence().let")
        source = source.replace("java.util.concurrent.ConcurrentHashMap", "ConcurrentHashMap")
        source = source.replace("ConcurrentHashMap.newKeySet()", "HashSet()")
        source = source.replace("ConcurrentHashMap", "HashMap").replace("@Volatile", "")
        write(name, source)


def adapt_engine():
    source = read("FlowNeuroEngine.kt")

    def take(first, last):
        return lines(source, first, last)

    engine = source.split("package ")[0] + """package io.github.aedev.flow.data.recommendation

import io.github.aedev.flow.data.model.Video
import kotlin.math.*

internal class FlowNeuroEngine(private val tokenizer: NeuroTokenizer) {
    companion object {
""" + take(89, 89) + take(106, 106) + take(114, 114) + """
    }
    private var currentUserBrain = UserBrain()
    private val watchHistory = mutableMapOf<String, WatchEntry>()
    private val countedDocuments = mutableMapOf<String, Unit>()
    private val idfWordFrequency = mutableMapOf<String, Int>()
    private var idfTotalDocuments = 0
    private fun takeIdfSnapshot() = IdfSnapshot(idfWordFrequency, idfTotalDocuments)
    private val recentInteractions = mutableListOf<MomentumEntry>()
    private val sessionTopicHistory = mutableListOf<String>()
    private var sessionVideoCount = 0
    private var eventMs = 0L
"""
    # Topic evidence, unique document accounting, and persona classification.
    engine += take(1296, 1426) + take(1631, 1645) + take(3345, 3437)
    engine += """
    fun learn(video: Video, interactionType: InteractionType, percentWatched: Float, playedAt: Long) {
        eventMs = playedAt
        val idfSnapshot = takeIdfSnapshot()
        val videoVector = tokenizer.extractFeatures(video, idfSnapshot)
"""
    # Engagement and maturity, long-term, recent, time, channel and topic
    # updates. iOS snapshots don't carry impression latency or co-watch edges.
    engine += take(2585, 2629) + take(2633, 2641) + take(2667, 2704)
    engine += "            val categoryId = NeuroCategories.idOf(video.category)\n"
    engine += take(2716, 2843) + take(2889, 2916)
    engine += """
            if (learningRate > 0) countDocument(video.id) { tokenizer.documentTerms(video, videoVector) }
"""
    # Persona, session, channel profile, momentum, watch history, language
    # voting and updated brain. Skip logcat and Android-only persistence.
    engine += take(2927, 3011) + take(3017, 3053) + take(3055, 3088) + take(3106, 3108)
    engine += """
                )
    }

    fun rank(gated: List<Video>, userSubs: Set<String>, now: Long, hour: Int): List<Video> {
            val brain = currentUserBrain
            val bucket = TimeBucket.at(now, hour)
            val sessionTopics = sessionTopicHistory
            val impressionSnapshot = emptyMap<String, ImpressionEntry>()
            val watchHistorySnapshot = watchHistory
            val recentInteractionsSnapshot = recentInteractions
"""
    # Flow's scoring weights and exploration policy. Omit transient random
    # jitter so re-rendering the same SwiftUI snapshot keeps the list stable.
    engine += take(2404, 2457) + """
                )
            val snapshot = takeIdfSnapshot()
            val scored = gated.map { video ->
                val vector = tokenizer.extractFeatures(video, snapshot, brain.channelTopicProfiles[video.channelId])
                ScoredVideo(video, NeuroScoring.scoreCandidate(video, vector, scoringParams), vector)
            }.toMutableList()
"""
    engine += take(2490, 2514).replace("return@withContext", "return").replace("trace,", "null,").replace("minRelevance > 0.0", "false")
    engine += "}\n"
    engine = engine.replace("System.currentTimeMillis()", "eventMs").replace("TimeBucket.current()", "TimeBucket.at(eventMs)")
    write("FlowNeuroEngine.kt", engine)


adapt_models()
adapt_text()
adapt_engine()
