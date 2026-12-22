import SwiftUI

enum Catalog {
    static let music = [
        Channel(id: "UC3I2GFN_F8WudD_2jUZbojA", name: "KEXP"),
        Channel(id: "UCSJ4gkVC6NrvII8umztf0Ow", name: "Lofi Girl"),
        Channel(id: "UCa10nxShhzNrCE1o2ZOPztg", name: "Trap Nation")
    ]
    static let starter = [
        Channel(id: "UCLA_DiR1FfKNvjuUpBHmylQ", name: "NASA"),
        Channel(id: "UCBJycsmduvYEL83R_U4JriQ", name: "Marques Brownlee"),
        Channel(id: "UCsXVk37bltHxD1rDPwtNM8Q", name: "Kurzgesagt"),
        Channel(id: "UCsooa4yRKGN_zEE8iknghZA", name: "TED-Ed"),
        Channel(id: "UCYO_jab_esuFRV4b17AJtAw", name: "3Blue1Brown")
    ] + music
}

@MainActor
final class Library: ObservableObject {
    @Published var data: CollectionState {
        didSet {
            save()
            if data.queue != oldValue.queue { playback?.syncWatchQueue() }
            if data.personalize != oldValue.personalize || data.saved != oldValue.saved ||
                data.following != oldValue.following || data.history != oldValue.history ||
                data.favoriteArtists != oldValue.favoriteArtists ||
                data.dismissedVideos != oldValue.dismissedVideos || data.blockedChannels != oldValue.blockedChannels ||
                data.preferredTopics != oldValue.preferredTopics || data.blockedTopics != oldValue.blockedTopics ||
                data.repetitiveVideos != oldValue.repetitiveVideos || data.likedVideos != oldValue.likedVideos ||
                data.dislikedVideos != oldValue.dislikedVideos {
                scheduleRanking()
            }
        }
    }
    @Published private(set) var feeds = [String: [Video]]()
    @Published private(set) var refreshing = false
    @Published private(set) var failed = Set<String>()
    @Published var current: Video?
    weak var playback: NativePlayback?
    @Published var issue: String?
    @Published var loadingLink = false
    @Published var surface: MusicSurface = .quick {
        didSet { scheduleRanking() }
    }
    @Published private(set) var recommendations = [Video]()
    @Published private(set) var homeChips = [HomeInterest]()
    @Published private(set) var music = [Video]()
    @Published private(set) var shorts = [Video]()
    @Published var showShorts = !UserDefaults.standard.bool(forKey: "hideShorts") {
        didSet {
            UserDefaults.standard.set(!showShorts, forKey: "hideShorts")
            scheduleRanking()
        }
    }
    @Published private(set) var rankingUnavailable = false
    private let ranker = FlowRanker()
    private var rankTask: Task<Void, Never>?
    private(set) var isMusicSelection = false
    @Published private(set) var discovery = [Video]()
    @Published private(set) var musicCatalog = [Video]()
    @Published private(set) var relatedVideos = [Video]()
    @Published private(set) var watchMetadata: WatchMetadata?
    private var upcoming = [Video]()

    private let file: URL
    private var linkTask: Task<Void, Never>?
    private var refreshID = UUID()
    private var refreshSeed = Int.random(in: 1...2_000_000_000)
    private var sessionRelated = [Video]()
    private var sessionMusic = [Video]()
    private var previousQueries = [String]()
    @Published private(set) var lastRefresh: Date?
    private var saveTask: Task<Void, Never>?

    let isFirstLaunch: Bool
    let profileID: String

    init() {
        let active = UserDefaults.standard.string(forKey: "activeProfileID") ?? "default"
        let identifier = UUID(uuidString: active)?.uuidString ?? "default"
        profileID = identifier
        let filename = identifier == "default" ? "Library.json" : "Library-" + identifier + ".json"
        let url = URL.applicationSupportDirectory.appendingPathComponent(filename)
        isFirstLaunch = !FileManager.default.fileExists(atPath: url.path)
        file = url
        do {
            if FileManager.default.fileExists(atPath: file.path) {
                data = try JSONDecoder().decode(CollectionState.self, from: Data(contentsOf: file))
            } else {
                data = CollectionState()
            }
        } catch {
            data = CollectionState()
            issue = "Your library couldn’t be read. The original file will be kept as a backup."
            try? FileManager.default.copyItem(at: file, to: file.appendingPathExtension("backup"))
        }
    }

    private func save() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
            self?.flush()
        }
    }

    func flush() {
        do {
            var folder = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try folder.setResourceValues(flags)
            try JSONEncoder().encode(data).write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])
        } catch {
            issue = "Your last changes couldn’t be saved. Check the free space on this device."
        }
    }

    var sources: [Channel] {
        var known = Set<String>()
        return (data.following + Catalog.starter).filter { known.insert($0.id).inserted }
    }

    func videos(from channels: [Channel]) -> [Video] {
        var ids = Set<String>()
        return channels.flatMap { feeds[$0.id] ?? [] }
            .filter { (showShorts || $0.isShort != true) && ids.insert($0.id).inserted }
            .sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
    }

    private func merge(_ first: [Video], _ second: [Video]) -> [Video] {
        var seen = Set<String>()
        return (first + second).filter { (showShorts || $0.isShort != true) && seen.insert($0.id).inserted }
    }

    func scheduleRanking() {
        rankTask?.cancel()
        let personal = data.personalize && !DeepFlow.active
        let fresh = merge(personal ? sessionRelated : [], discovery)
        let subscriptions = videos(from: data.following)
        // Starter channels are an outage fallback, never a standing advantage in Home.
        let pool = merge(fresh, subscriptions)
        let home = (pool.isEmpty ? videos(from: sources) : pool).filter { data.allowsRecommendation($0) }
        let shortPool = merge(home, videos(from: sources))
        shorts = AndroidFlow.orderShorts(shortPool.filter { $0.isShort == true && data.allowsRecommendation($0) })
        let catalog = merge(personal ? sessionMusic : [], musicCatalog)
        let tracks = (catalog.isEmpty ? videos(from: Catalog.music) : catalog).filter { data.allowsRecommendation($0) }
        rankingUnavailable = false
        guard personal else {
            homeChips = []
            recommendations = home
            music = tracks
            return
        }
        let snapshot = data
        let selected = surface
        let seed = refreshSeed
        rankTask = Task { [weak self, ranker] in
            do { try await Task.sleep(nanoseconds: 120_000_000) } catch { return }
            let main = await ranker.rank(home, using: snapshot, seed: seed)
            guard !Task.isCancelled else { return }
            let watched = Set(snapshot.history.map(\.id))
            self?.recommendations = main ?? home.filter { !watched.contains($0.id) }
            let profile = await ranker.taste(snapshot)
            guard !Task.isCancelled else { return }
            self?.homeChips = profile?.chips ?? []
            let mix = await ranker.rank(tracks, using: snapshot, music: selected)
            guard !Task.isCancelled else { return }
            self?.music = mix ?? tracks
            self?.rankingUnavailable = main == nil || mix == nil
        }
    }

    func refresh() async {
        let request = UUID()
        refreshID = request
        refreshSeed = Int.random(in: 1...2_000_000_000)
        refreshing = true
        failed.removeAll()
        defer {
            if refreshID == request {
                refreshing = false
                scheduleRanking()
            }
        }
        let interests = data.personalize && !DeepFlow.active ? data.preferredTopics ?? [] : []
        let queries = Discovery.queries(interests, excluding: previousQueries)
        previousQueries = queries
        // Fetch discovery separately so a slow feed cannot hold up the first screen.
        async let catalog: Void = refreshDiscovery(queries, request: request)
        let channels = sources
        // Limit fan-out for very large libraries. Keep the last successful response on failure.
        for offset in stride(from: 0, to: channels.count, by: 5) {
            guard request == refreshID, !Task.isCancelled else { return }
            await withTaskGroup(of: (String, [Video]?).self) { group in
                for channel in channels.dropFirst(offset).prefix(5) {
                    group.addTask { (channel.id, try? await YouTube.feed(for: channel.id)) }
                }
                for await (id, result) in group {
                    guard request == refreshID, !Task.isCancelled else { continue }
                    if let videos = result { feeds[id] = videos } else { failed.insert(id) }
                }
            }
            if offset == 0, request == refreshID, !data.following.isEmpty { scheduleRanking() }
        }
        await catalog
        if request == refreshID { lastRefresh = Date() }
    }

    private func refreshDiscovery(_ queries: [String], request: UUID) async {
        let artists = data.personalize && !DeepFlow.active ? data.favoriteArtists ?? [] : []
        async let favorites = Discovery.artistTracks(artists)
        let fresh = await Discovery.fetch(queries)
        let songs = await favorites
        guard request == refreshID, !Task.isCancelled else { return }
        if !fresh.home.isEmpty { discovery = fresh.home }
        if !fresh.music.isEmpty || !songs.isEmpty { musicCatalog = merge(songs, fresh.music) }
        scheduleRanking()
    }

    func follows(_ channel: Channel) -> Bool { data.following.contains { $0.id == channel.id } }
    func toggleFollow(_ channel: Channel) {
        if follows(channel) {
            data.following.removeAll { $0.id == channel.id }
        } else {
            data.following.append(channel)
            if feeds[channel.id] == nil {
                Task { await addChannel(channel.id) }
            }
        }
    }

    func addChannel(_ input: String) async {
        guard let id = YouTube.channelID(input) else {
            issue = "Use a channel link containing /channel/UC… or paste the channel ID. Handles aren’t supported."
            return
        }
        do {
            let items = try await YouTube.feed(for: id)
            guard let first = items.first else {
                issue = "This channel has no public uploads in its feed."
                return
            }
            feeds[id] = items
            failed.remove(id)
            let channel = Channel(id: id, name: first.channel)
            if !follows(channel) { data.following.append(channel) }
            scheduleRanking()
        } catch { issue = error.localizedDescription }
    }

    func isSaved(_ video: Video) -> Bool { data.saved.contains { $0.id == video.id } }
    func toggleSave(_ video: Video) {
        if isSaved(video) { data.saved.removeAll { $0.id == video.id } }
        else { data.saved.insert(video, at: 0) }
    }

    func isQueued(_ video: Video) -> Bool { data.queue.contains { $0.id == video.id } }
    func toggleQueue(_ video: Video) {
        if isQueued(video) { data.queue.removeAll { $0.id == video.id } }
        else { data.queue.append(video) }
    }

    var upNext: [Video] {
        var seen = Set(data.queue.map(\.id))
        if let current { seen.insert(current.id) }
        // Keep nearby search results available without crowding out related picks.
        let context = Array(upcoming.prefix(4)) + relatedVideos + Array(upcoming.dropFirst(4))
        return context.filter { (showShorts || $0.isShort != true) && seen.insert($0.id).inserted }
    }

    func loadRelated(_ id: String) async {
        guard current?.id == id, let page = try? await WatchMetadata.load(id),
              !Task.isCancelled, current?.id == id else { return }
        watchMetadata = page
        relatedVideos = page.related
        if !DeepFlow.active, data.recordHistory, data.history.first?.id == id { learnRelated() }
    }

    func play(_ video: Video, asMusic: Bool = false, from results: [Video]? = nil) {
        linkTask?.cancel()
        loadingLink = false
        let list = results ?? (current == nil ? [] : upcoming)
        if let index = list.firstIndex(where: { $0.id == video.id }) {
            upcoming = Array(list.dropFirst(index + 1).prefix(20))
        } else if current == nil || !isQueued(video) {
            upcoming = []
        }
        if let asset = preferredCopy(for: video.id), let playback {
            playback.play(asset, watching: video, asMusic: asMusic)
        } else {
            playback?.stop()
            selectVideo(video, asMusic: asMusic)
        }
    }

    // The full watch screen and the minimized audio session share one selection.
    // A local copy can be used even if the original watch page is unreachable.
    func preferredCopy(for id: String) -> MediaAsset? {
        let prefs = UserDefaults.standard
        guard prefs.object(forKey: "preferCopies") as? Bool != false ||
                prefs.object(forKey: "useEmbeddedPlayer") as? Bool == false else { return nil }
        let publisherEnabled = prefs.object(forKey: "publisherStreams") as? Bool != false
        if let attached = MediaStore.shared.copyForVideo(id, includePublisher: publisherEnabled) {
            return attached
        }
        return publisherEnabled ? PublisherMedia.match(id)?.asset : nil
    }

    func playPublisher(_ source: PublisherMedia) {
        upcoming = []
        let copies = MediaStore.shared.assets.filter {
            $0.videoID == source.id && PublisherMedia.credit(for: $0)?.id == source.id
        }
        let copy = copies.first(where: { $0.isOffline }) ?? copies.first ?? source.asset
        playback?.play(copy, watching: source.video, asMusic: source.asset.isAudio)
    }

    /// Explicit fallback from a failed attached source. Keep queue and music
    /// context for this selection without changing future source preferences.
    func useYouTube(for video: Video) {
        guard current?.id == video.id, playback?.current?.videoID == video.id,
              UserDefaults.standard.object(forKey: "useEmbeddedPlayer") as? Bool != false else { return }
        cancelOpening()
        playback?.stop()
        // Keep metadata and Up next for the same watch screen.
        current = video
    }

    func playNative(_ asset: MediaAsset, for video: Video) {
        guard asset.videoID == video.id, asset.playbackURL != nil else { return }
        linkTask?.cancel()
        loadingLink = false
        playback?.play(asset, watching: video, asMusic: isMusicSelection)
    }

    func selectVideo(_ video: Video, asMusic: Bool) {
        if let index = upcoming.firstIndex(where: { $0.id == video.id }) {
            upcoming = Array(upcoming.dropFirst(index + 1))
        }
        if video.id != current?.id {
            relatedVideos = []
            watchMetadata = nil
        }
        isMusicSelection = asMusic
        current = video
        if isQueued(video) { data.queue.removeAll { $0.id == video.id } }
    }

    func nextNativePick(excluding played: Set<String>) -> (Video, MediaAsset)? {
        let prefs = UserDefaults.standard
        guard data.queue.isEmpty, prefs.bool(forKey: "playNext"),
              prefs.object(forKey: "relatedEnabled") as? Bool != false else { return nil }
        let hide = prefs.bool(forKey: "hideWatchedRelated")
        let history = Set(data.history.map(\.id))
        guard let pick = upNext.first(where: {
            !played.contains($0.id) && (!hide || !history.contains($0.id)) && data.allowsRecommendation($0)
        }), let asset = preferredCopy(for: pick.id) else { return nil }
        return (pick, asset)
    }

    private func learnRelated() {
        let fresh = relatedVideos.prefix(16).map { item -> Video in
            var copy = item
            copy.feedSource = "related"
            return copy
        }
        if isMusicSelection { sessionMusic = Array(merge(fresh, sessionMusic).prefix(60)) }
        else { sessionRelated = Array(merge(fresh, sessionRelated).prefix(60)) }
    }

    func record(_ video: Video, seconds: Double, duration: Double) {
        guard data.recordHistory, !DeepFlow.active else { return }
        if data.history.first?.id != video.id { learnRelated() }
        if isMusicSelection {
            if data.musicIDs == nil { data.musicIDs = [] }
            if data.musicIDs?.contains(video.id) == false { data.musicIDs?.insert(video.id) }
        }
        data.record(video, seconds: seconds, duration: duration)
    }

    func cancelOpening() {
        linkTask?.cancel()
        linkTask = nil
        loadingLink = false
    }

    func openVideo(_ id: String, asMusic: Bool = false, isShort: Bool = false) {
        linkTask?.cancel()
        let known = data.saved + data.history + data.queue + feeds.values.flatMap { $0 }
        if var match = known.first(where: { $0.id == id }) {
            if isShort { match.isShort = true }
            play(match, asMusic: asMusic)
            return
        }
        if let asset = preferredCopy(for: id) {
            let credit = PublisherMedia.credit(for: asset)
            play(Video(id: id, title: asset.title, channel: credit?.author ?? "Personal copy", isShort: isShort),
                 asMusic: asMusic || credit?.asset.isAudio == true)
            return
        }
        loadingLink = true
        linkTask = Task {
            let result = try? await YouTube.metadata(for: id)
            guard !Task.isCancelled else { return }
            // oEmbed can fail independently of the player. Keep the watch link usable.
            var video = result ?? Video(id: id, title: "YouTube video", channel: "YouTube")
            if isShort { video.isShort = true }
            play(video, asMusic: asMusic)
        }
    }

    func clearHistory() {
        sessionRelated = []
        sessionMusic = []
        data.clearImpressions()
        data.history.removeAll()
        data.positions.removeAll()
        data.events = nil
        data.musicIDs = nil
    }
}
