// SPDX-License-Identifier: GPL-3.0-only
// iOS adapter for the Flow Android Client, https://github.com/Flow-Tube/Flow
import Foundation
import JavaScriptCore

/// Only the resource compiled from the pinned Kotlin sources is evaluated.
/// All user text and network responses are passed as string arguments.
final class AndroidFlow {
    static let packaged = Bundle.main.url(forResource: "AndroidFlow", withExtension: "txt")
    private static let foreground = AndroidFlow(resource: packaged)
    private let context: JSContext
    private let module: JSValue

    init?(resource: URL?) {
        guard let resource, let code = try? String(contentsOf: resource, encoding: .utf8),
              let context = JSContext() else { return nil }
        context.evaluateScript(code, withSourceURL: resource)
        guard context.exception == nil,
              let exports = context.objectForKeyedSubscript("AndroidFlow"),
              exports.isObject else { return nil }
        self.context = context
        self.module = exports
    }

    static func call<T: Encodable>(_ name: String, input: T) -> Data? {
        foreground?.invoke(name, input: input)
    }

    static func orderShorts(_ videos: [Video]) -> [Video] {
        struct Reel: Encodable {
            let id: String
            let channelID: String?
        }
        guard videos.count > 1 else { return videos }
        let items = videos.map { Reel(id: $0.id, channelID: $0.channelID) }
        guard let bytes = call("flowShorts", input: ["items": items]),
              let ids = try? JSONDecoder().decode([String].self, from: bytes) else { return videos }
        var lookup = Dictionary(videos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ordered = ids.compactMap { lookup.removeValue(forKey: $0) }
        return lookup.isEmpty ? ordered : videos
    }

    func invoke<T: Encodable>(_ name: String, input: T) -> Data? {
        guard let payload = try? JSONEncoder().encode(input),
              let json = String(data: payload, encoding: .utf8) else { return nil }
        context.exception = nil
        guard let result = module.invokeMethod(name, withArguments: [json]),
              context.exception == nil, result.isString, let text = result.toString() else { return nil }
        return Data(text.utf8)
    }
}

enum MusicSurface: String, CaseIterable, Identifiable {
    case quick = "quick_picks", discover, radio, repeatList = "on_repeat", mix = "daily_mix"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .quick: return "Quick picks"
        case .discover: return "Discover"
        case .radio: return "Radio"
        case .repeatList: return "On repeat"
        case .mix: return "Daily mix"
        }
    }
    var usesHistory: Bool { self == .mix || self == .repeatList }
}

struct HomeInterest: Decodable, Sendable, Equatable {
    let key: String
    let ttl: Double
    let label: String?
    let queries: [String]?
}

struct FlowTaste: Decodable, Sendable {
    let chips: [HomeInterest]
    let persona: String
    let maturity: Double
    let profile: [Double]
    let now: [Double]
}

extension CollectionState {
    /// SwiftUI handles viewport geometry. The pinned Android ledger decides
    /// whether a one-second sighting counts across scrolls and app restarts.
    @MainActor mutating func noteImpression(_ video: Video, at date: Date = Date()) {
        guard recordHistory, personalize else { return }
        struct Request: Encodable {
            let id: String
            let previous: FeedImpression?
            let now: Double
        }
        let now = date.timeIntervalSince1970
        let cutoff = now - 14 * 86_400
        let previous = impressions?[video.id]
        let recent = (previous?.lastShown ?? 0) > cutoff ? previous : nil
        let request = Request(id: video.id, previous: recent, now: now)
        guard let bytes = AndroidFlow.call("flowImpression", input: request),
              let count = try? JSONDecoder().decode(Int.self, from: bytes), count > 0 else { return }
        if impressions == nil { impressions = [:] }
        let source = following.contains { $0.id == video.channelID } ? "subs" : video.feedSource
        impressions?[video.id] = FeedImpression(id: video.id, source: source, lastShown: now, showCount: count)
        if let all = impressions, all.count > 3_000 {
            let keep = all.values.filter { $0.lastShown > cutoff }.sorted { $0.lastShown > $1.lastShown }.prefix(3_000)
            impressions = Dictionary(keep.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
    }
}

/// Isolate expensive tokenization and learning from the player and the main thread.
actor FlowRanker {
    private lazy var runtime = AndroidFlow(resource: AndroidFlow.packaged)
    private struct Item: Encodable {
        let id: String
        let title: String
        let channel: String
        let channelID: String?
        let isShort: Bool
        let published: Double?
        let fraction: Double?
        let duration: Double?
        let played: Double?
        let viewCount: Int?
        let isLive: Bool?
        let uploadDate: String?
        let source: String?

        init(_ video: Video, _ event: PlaybackEvent? = nil, at date: Date? = nil) {
            id = video.id
            title = video.title
            channel = video.channel
            channelID = video.channelID
            isShort = video.isShort == true
            published = video.published?.timeIntervalSince1970
            fraction = event?.fraction
            duration = event?.duration ?? video.durationSeconds.map { Double($0) }
            played = (date ?? event?.date)?.timeIntervalSince1970
            viewCount = video.viewCount
            isLive = video.isLive
            uploadDate = video.uploadDate
            source = video.feedSource
        }
    }

    private struct Input: Encodable {
        let candidates: [Item]
        let history: [Item]
        let saved: [Item]
        let following: [String]
        let now = Date().timeIntervalSince1970
        let hour = Calendar.current.component(.hour, from: Date())
        let surface: String?
        var seed: Int?
        var impressions: [FeedImpression]?
        var liked: [Item]?
        var disliked: [Item]?
        var dismissed: [Item]?
        var repetitive: [Item]?
        var preferredTopics: [String]?
        var blockedTopics: [String]?
        var blockedChannels: [String]?
    }

    private func homeInput(_ candidates: [Video], _ profile: CollectionState, seed: Int?) -> Input {
        Input(
            candidates: candidates.map { Item($0) },
            history: profile.history.map { Item($0, profile.events?[$0.id]) },
            saved: profile.saved.prefix(50).map { Item($0) },
            following: profile.following.map(\.id), surface: nil, seed: seed,
            impressions: profile.impressions.map { Array($0.values) },
            liked: profile.likedVideos?.prefix(60).map { Item($0) },
            disliked: profile.dislikedVideos?.prefix(60).map { Item($0) },
            dismissed: profile.dismissedVideos?.prefix(150).map { Item($0, at: profile.dismissedAt?[$0.id]) },
            repetitive: profile.repetitiveVideos?.map { Item($0, at: profile.repetitiveAt?[$0.id]) },
            preferredTopics: profile.preferredTopics, blockedTopics: profile.blockedTopics,
            blockedChannels: profile.blockedChannels?.map(\.id)
        )
    }

    func taste(_ data: CollectionState) -> FlowTaste? {
        guard !Task.isCancelled,
              let result = runtime?.invoke("flowTaste", input: homeInput([], data, seed: nil)) else { return nil }
        return try? JSONDecoder().decode(FlowTaste.self, from: result)
    }

    func rank(_ candidates: [Video], using profile: CollectionState, music: MusicSurface? = nil, seed: Int = 0) -> [Video]? {
        guard !Task.isCancelled else { return nil }
        if music == nil {
            let input = homeInput(candidates, profile, seed: seed)
            guard let result = runtime?.invoke("flowNeuro", input: input),
                  let ids = try? JSONDecoder().decode([String].self, from: result) else { return nil }
            var pool = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return ids.compactMap { pool.removeValue(forKey: $0) }
        }
        let musicChannels = Set(candidates.compactMap(\.channelID))
        let musicians = Set(candidates.map(\.channel))
        func matches(_ video: Video) -> Bool {
            musicChannels.contains(video.channelID ?? "") || musicians.contains(video.channel)
                || profile.musicIDs?.contains(video.id) == true
        }
        let history = profile.history.filter(matches)
        let favorites = profile.favoriteArtists ?? []
        var artists = Set<String>()
        let seeds = candidates.filter { song in
            guard let artist = favorites.first(where: { $0.id == song.channelID || $0.title == song.channel }) else { return false }
            return artists.insert(artist.id).inserted
        }
        let input = Input(
            candidates: candidates.map { Item($0) },
            history: history.map { Item($0, profile.events?[$0.id]) },
            saved: (profile.saved.filter(matches) + seeds).map { Item($0) },
            following: profile.following.map(\.id), surface: music?.rawValue
        )
        guard let result = runtime?.invoke("flowMusic", input: input),
              let ids = try? JSONDecoder().decode([String].self, from: result) else { return nil }
        let pool = music?.usesHistory == true ? history : candidates
        var byID = Dictionary(pool.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID.removeValue(forKey: $0) }
    }
}
