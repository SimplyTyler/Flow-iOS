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


def adapt_home():
    # Preserve Flow's pure cluster algorithm, chip order, TTLs and query selection.
    src = read("NeuroClusters.kt")
    write("NeuroClusters.kt", src + """
private fun MutableMap<String, Double>.merge(key: String, value: Double, combine: (Double, Double) -> Double) {
    this[key] = this[key]?.let { combine(it, value) } ?: value
}
""")
    src = read("NeuroDisplayForms.kt")
    model = src[src.index("data class DisplayForm("):src.index("/**", src.index("data class DisplayForm("))]
    labels = src[src.index("    fun label("):src.index("    /**", src.index("    fun capitalized"))]
    write("NeuroDisplayForms.kt", "package io.github.aedev.flow.data.recommendation\n" + model +
          "internal object NeuroDisplayForms {\n" + labels + "\n}\n")
    src = read("HomeChip.kt").split("/** A mix:")[0]
    write("HomeChip.kt", src)
    src = read("HomeChipPolicies.kt").split("/** Only channels")[0]
    write("HomeChipPolicies.kt", src.replace("import io.github.aedev.flow.data.local.VideoHistoryEntry", ""))

    # Android's Your Taste chart and its numeric scales, without Hilt/Compose.
    taste = read("TasteViewModel.kt")
    write("TasteViewModel.kt", "package io.github.aedev.flow.data.recommendation\n" +
          lines(taste, 43, 51) + lines(taste, 358, 365).replace("private fun", "internal fun") +
          lines(taste, 368, 369))
    # Select pure ranking passes. Room, GraphCandidate metadata and coroutines
    # stay on Android. Kotlin's portable deque replaces java.util.ArrayDeque.
    for name, spans in {
        "FeedExclusions.kt": [(1, 2), (68, 81)],
        "NeuroCardSubject.kt": [(1, 12), (31, 33), (68, 78), (100, 100), (106, 106), (108, 109)],
        "HomeSubjectSpacing.kt": [(1, 11), (31, 82)],
        "HomeFeedAssembly.kt": [(1, 3), (7, 24), (50, 60), (63, 76), (272, 368)],
        "HomeFeedFilters.kt": [(1, 6), (80, 107)],
        "HomeFeedMixer.kt": [(1, 3), (6, 89), (114, 214)],
        "HomeFeedRanking.kt": [(1, 5), (7, 134)],
    }.items():
        source = read(name)
        selected = "".join(lines(source, start, end) for start, end in spans)
        selected = selected.replace("java.util.ArrayDeque", "ArrayDeque").replace(".pollFirst()", ".removeFirstOrNull()")
        write(name, selected)


def adapt_engine():
    source = read("FlowNeuroEngine.kt")

    def take(first, last):
        return lines(source, first, last)

    engine = source.split("package ")[0] + """package io.github.aedev.flow.data.recommendation

import io.github.aedev.flow.data.model.Video
import kotlin.math.*

internal class FlowNeuroEngine(private val tokenizer: NeuroTokenizer) {
    companion object {
""" + take(89, 89) + take(97, 106) + take(114, 114) + """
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
    private val impressionCache = mutableMapOf<String, ImpressionEntry>()
"""
    # Topic evidence, unique document accounting, and persona classification.
    engine += take(1296, 1426) + take(1631, 1645) + take(3345, 3437)
    engine += """
    fun initialize(
        preferredTopics: Set<String>, blockedTopics: Set<String>, blockedChannels: Set<String>,
        feedHistory: Map<String, FeedEntry>,
    ) {
        currentUserBrain = UserBrain(feedHistory = feedHistory)
        for ((id, entry) in feedHistory.entries.sortedByDescending { it.value.lastShown }.take(NeuroScoring.IMPRESSION_CACHE_MAX)) {
            impressionCache[id] = ImpressionEntry(entry.showCount, entry.lastShown)
        }
""" + take(1171, 1200) + """
    }

    fun reject(video: Video, playedAt: Long) {
        eventMs = playedAt
        val videoVector = tokenizer.extractFeatures(video, takeIdfSnapshot())
""" + take(1661, 1718) + take(1720, 1722) + """
    }
""" + take(1763, 1779) + """
    fun learn(video: Video, interactionType: InteractionType, percentWatched: Float, playedAt: Long) {
        eventMs = playedAt
        val idfSnapshot = takeIdfSnapshot()
        val videoVector = tokenizer.extractFeatures(video, idfSnapshot)
"""
    # Engagement and maturity, long-term, recent, time, channel and topic
    # updates including impression-to-click timing.
    engine += take(2585, 2629) + take(2633, 2704)
    engine += "            val categoryId = NeuroCategories.idOf(video.category)\n"
    engine += take(2716, 2843) + take(2889, 2916)
    engine += """
            if (learningRate > 0) countDocument(video.id) { tokenizer.documentTerms(video, videoVector) }
"""
    # Persona, session, channel profile, momentum, watch history, language
    # voting and updated brain. Skip logcat and Android-only persistence.
    engine += take(2927, 3053) + take(3055, 3088) + take(3106, 3108) + take(3110, 3110)
    engine += """
                )
    }

    val profile: UserBrain get() = currentUserBrain
    val persona: FlowPersona get() = getPersona(currentUserBrain)
    var topics: Map<String, String> = emptyMap()
        private set

    fun rank(candidates: List<Video>, userSubs: Set<String>, now: Long, hour: Int, seed: Int?): List<Video> {
            val brain = currentUserBrain
            val bucket = TimeBucket.at(now, hour)
            val sessionTopics = sessionTopicHistory
            val impressionSnapshot = impressionCache
            val watchHistorySnapshot = watchHistory
            val recentInteractionsSnapshot = recentInteractions
            val idfSnapshot = takeIdfSnapshot()
            val minRelevance = 0.0
            val random = kotlin.random.Random(seed ?: 0)
"""
    # Restore overlap, suppression, seen gate, topic filtering and median-
    # relative jitter. The caller keeps a seed for one explicit refresh.
    engine += take(2295, 2325) + take(2329, 2331) + take(2333, 2334) + take(2336, 2392)
    engine += """
            topics = vectorFiltered.mapNotNull { (video, vector) ->
                vector.topics.maxByOrNull { it.value }?.key?.let { video.id to NeuroScoring.stripDomainTag(it) }
            }.toMap()
"""
    engine += take(2404, 2457) + take(2460, 2514)
    engine = engine.replace("return@withContext", "return").replace("trace,", "null,")
    engine = engine.replace("getOrExtractFeatures(video, idfSnapshot, channelProfile)",
                            "tokenizer.extractFeatures(video, idfSnapshot, channelProfile)")
    engine = engine.replace("val jitterUnit = jitterMagnitude * medianScore",
                            "val jitterUnit = if (seed == null) 0.0 else jitterMagnitude * medianScore")
    engine += "}\n"
    engine = engine.replace("System.currentTimeMillis()", "eventMs").replace("TimeBucket.current()", "TimeBucket.at(eventMs)")
    write("FlowNeuroEngine.kt", engine)


adapt_models()
adapt_text()
adapt_home()
adapt_engine()
