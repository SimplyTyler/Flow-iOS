// SPDX-License-Identifier: GPL-3.0-only
// iOS adapter for the Flow Android Client, https://github.com/Flow-Tube/Flow
import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.recommendation.*
import io.github.aedev.flow.ui.screens.home.*
import io.github.aedev.flow.ui.screens.home.chips.*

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
    val byline = channel.trim().lowercase()
    val fallback = if (byline in setOf("", "youtube", "youtube music", "youtube shorts")) id else byline
    return Video(
        id = id,
        title = item.title as String,
        channelName = channel,
        channelId = (item.channelID as? String)?.takeIf { it.isNotBlank() }
            ?: fallback,
        thumbnailUrl = "",
        isShort = item.isShort as? Boolean ?: false,
        duration = (item.duration as? Double)?.toInt()?.coerceAtLeast(0) ?: 0,
        viewCount = (item.viewCount as? Double)?.toLong()?.coerceAtLeast(0L) ?: 0L,
        isLive = item.isLive as? Boolean ?: false,
        uploadDate = item.uploadDate as? String ?: uploadAge(now, published),
        timestamp = ((published ?: now) * 1000).toLong(),
        timestampIsExact = published != null,
    )
}

private fun entries(value: dynamic): Array<dynamic> =
    if (value == null) emptyArray() else value.unsafeCast<Array<dynamic>>()

private fun names(value: dynamic): Set<String> = entries(value).mapTo(HashSet()) { it as String }

private fun entry(item: dynamic) = FeedEntry(
    lastShown = ((item.lastShown as Double) * 1000).toLong(),
    showCount = item.showCount as Int,
)

/** Called only when a card has been visible for the dwell interval. */
@JsExport
fun flowImpression(input: String): String {
    val data = JSON.parse<dynamic>(input)
    val id = data.id as String
    val history = if (data.previous == null) emptyMap() else mapOf(id to entry(data.previous))
    val now = ((data.now as Double) * 1000).toLong()
    val fresh = FeedImpressionLedger.countable(listOf(id), history, now)
    return if (fresh.isEmpty()) "0" else ((history[id]?.showCount ?: 0) + 1).toString()
}

private fun lane(source: String?) = when (source) {
    "related" -> FeedSource.RELATED
    "subs", "subscription" -> FeedSource.SUBS
    else -> FeedSource.DISCOVERY
}

/** Reconstruct Flow's local profile from the device snapshot without retaining it between users. */
private fun replay(data: dynamic, tokenizer: NeuroTokenizer, ledger: Map<String, FeedEntry>): FlowNeuroEngine {
    val now = data.now as Double
    val engine = FlowNeuroEngine(tokenizer)
    engine.initialize(names(data.preferredTopics), names(data.blockedTopics), names(data.blockedChannels), ledger)
    for (item in entries(data.saved).take(50).asReversed()) {
        engine.learn(neuroVideo(item, now), InteractionType.SAVED, 0f, (now * 1000).toLong())
    }
    for (item in entries(data.history).take(150).asReversed()) {
        val fraction = (item.fraction as? Double)?.coerceIn(0.0, 1.0)?.toFloat() ?: 0f
        val played = item.played as? Double ?: now
        val interaction = if (fraction > 0f) InteractionType.WATCHED else InteractionType.CLICK
        engine.learn(neuroVideo(item, now), interaction, fraction, (played * 1000).toLong())
    }
    for (item in entries(data.liked).take(60).asReversed()) {
        engine.learn(neuroVideo(item, now), InteractionType.LIKED, 0f, (now * 1000).toLong())
    }
    for (item in entries(data.disliked).take(60).asReversed()) {
        engine.learn(neuroVideo(item, now), InteractionType.DISLIKED, 0f, (now * 1000).toLong())
    }
    for (item in entries(data.dismissed).take(150).asReversed()) {
        engine.reject(neuroVideo(item, now), ((item.played as? Double ?: now) * 1000).toLong())
    }
    return engine
}

@JsExport
fun flowTaste(input: String): String {
    val data = JSON.parse<dynamic>(input)
    val engine = replay(data, NeuroTokenizer(), emptyMap())
    val brain = engine.profile
    val result = js("({})")
    val clusters = NeuroClusters.buildClusters(
        brain.globalVector.topics, brain.topicAffinities, brain.channelTopicProfiles,
        NeuroTopicCatalog.TOPIC_CATEGORIES, { it.lowercase() },
    )
    val groups = InterestChips.groups(clusters, { brain.totalInteractions >= 3 })
    val set = InterestChips.stable(InterestChipSet(), groups, ((data.now as Double) * 1000).toLong())
    val interests = InterestChips.chips(set, groups)
    val chips = visibleChips(interests, emptySet(), false, entries(data.history).size >= 4, "all")
    result.chips = chips.map { chip ->
        val row = js("({})")
        row.key = chip.key
        row.ttl = chip.ttlMs.toDouble() / 1000.0
        if (chip is HomeChip.Interest) {
            row.label = chip.interest.label
            row.queries = interestQueries(chip.interest).toTypedArray()
        }
        row
    }.toTypedArray()
    result.persona = engine.persona.name
    result.maturity = (brain.totalInteractions / MATURE_INTERACTIONS).coerceIn(0f, 1f)
    result.profile = brain.globalVector.traits().values.toTypedArray()
    val bucket = TimeBucket.at(((data.now as Double) * 1000).toLong(), data.hour as Int)
    result.now = (brain.timeVectors[bucket] ?: ContentVector()).traits().values.toTypedArray()
    return JSON.stringify(result)
}

@JsExport
fun flowNeuro(input: String): String {
    val data = JSON.parse<dynamic>(input)
    val now = data.now as Double
    val at = (now * 1000).toLong()
    val following = names(data.following)
    val history = entries(data.history)
    val seen = history.mapTo(HashSet()) { it.id as String }
    entries(data.dismissed).forEach { seen += it.id as String }
    entries(data.disliked).forEach { seen += it.id as String }
    val origin = mutableMapOf<String, FeedSource>()
    val candidates = entries(data.candidates)
        .filter { seen.add(it.id as String) }
        .map {
            val video = neuroVideo(it, now)
            origin[video.id] = if (video.channelId in following) FeedSource.SUBS else lane(it.source as? String)
            video
        }
    if (candidates.isEmpty()) return "[]"

    val cutoff = at - NeuroScoring.FEED_HISTORY_EXPIRY_DAYS * 86_400_000L
    val ledger = mutableMapOf<String, FeedEntry>()
    val shown = mutableMapOf<FeedSource, Int>()
    for (item in entries(data.impressions)) {
        val impression = entry(item)
        if (impression.lastShown <= cutoff) continue
        ledger[item.id as String] = impression
        val source = lane(item.source as? String)
        shown[source] = (shown[source] ?: 0) + impression.showCount
    }
    var laneYield = HomeLaneYield().plusShown(shown)
    for (item in history) {
        if (item.id as String in ledger) {
            val source = if (item.channelID as? String in following) FeedSource.SUBS else lane(item.source as? String)
            laneYield = laneYield.plusOpened(source)
        }
    }
    val tokenizer = NeuroTokenizer()
    val engine = replay(data, tokenizer, ledger)
    val ranked = engine.rank(candidates, following, at, data.hour as Int, data.seed as? Int)
    if (ranked.isEmpty()) return "[]"

    // Android's strongest-topic fallback for subjects that lack title markup.
    var cooled = emptyMap<String, Long>()
    for (item in entries(data.repetitive).reversed()) {
        val vector = tokenizer.extractFeatures(neuroVideo(item, now), IdfSnapshot(emptyMap(), 0))
        val key = NeuroCooldown.subjectOf(vector) ?: continue
        cooled = NeuroCooldown.cool(cooled, key, ((item.played as? Double ?: now) * 1000).toLong())
    }
    val resting = CooledSubjects(NeuroCooldown.active(cooled, at), NeuroCardSubjects(tokenizer)::keysIn)
    val taste = feedTasteProfile(engine.profile, engine.persona)
    val subs = ranked.filter { origin[it.id] == FeedSource.SUBS }
    val fresh = subs.filter { it.timestampIsExact && !it.isShort && isFreshSubscribedCandidate(it, at) }
        .filter { (ledger[it.id]?.showCount ?: 0) < FRESH_UPLOAD_MAX_SIGHTINGS }
        .sortedByDescending { it.timestamp }.distinctBy { it.channelId }
    val (shownFresh, unseen) = fresh.partition { NeuroScoring.isRecentlySeen(ledger[it.id], at) }
    val pinned = unseen.take(dynamicFreshSubSlots(following.size))
    val freshIds = (pinned + shownFresh).mapTo(HashSet()) { it.id }
    fun suggestions(source: FeedSource) =
        demoteByFit(ranked.filter { origin[it.id] == source }, taste).restingLast(resting)
    val lanes = HomeFeedLanes(
        pinnedFresh = pinned.take(2), overflowFresh = pinned.drop(2), shownFresh = shownFresh,
        bestSubs = subs.filterNot { it.id in freshIds }, bestDiscovery = suggestions(FeedSource.DISCOVERY),
        bestMemory = emptyList(), bestNeighbours = emptyList(), relevantNeighbourChannels = emptySet(),
        bestRelated = suggestions(FeedSource.RELATED), subsByRecency = subs,
        subsPoolSize = subs.size, discoveryPoolSize = ranked.size - subs.size, memoryPoolSize = 0,
    )
    val mix = assembleHomeFeed(lanes, emptySet(), following.size, engine.profile.totalInteractions, laneMix = laneYield.mix())
    val mixed = rhythmBySource(mix.videos, { it.channelId in following }, { origin[it.id] }, keepTop = mix.freshAdded)
    // iOS displays subsequent candidates in the same scroll, keeping each only once.
    val combined = (mixed + ranked).distinctBy { it.id }.restingLast(resting)
    val ordered = spaceBySubject(
        combined, { video -> engine.topics[video.id]?.let { setOf(it) } ?: emptySet() },
        gap = CHANNEL_GAP, exemptTop = mix.freshAdded,
    )
    return JSON.stringify(ordered.map { it.id }.toTypedArray())
}
