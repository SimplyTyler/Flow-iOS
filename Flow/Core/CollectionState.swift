import Foundation

struct PlaybackEvent: Codable, Sendable {
    let fraction: Double
    let duration: Double
    let date: Date
}

struct FeedImpression: Codable, Sendable {
    let id: String
    let source: String?
    let lastShown: Double
    let showCount: Int
}

struct WatchPoint: Codable {
    let seconds: Double
    let duration: Double

    var fraction: Double {
        duration > 0 ? min(1, seconds / duration) : 0
    }
}

struct CollectionState: Codable {
    var saved = [Video]()
    var queue = [Video]()
    var history = [Video]()
    var positions = [String: WatchPoint]()
    var following = [Channel]()
    var playlists: [LocalPlaylist]?
    var events: [String: PlaybackEvent]?
    var musicIDs: Set<String>?
    var musicQueries: [String]?
    var videoQueries: [String]?
    // Optional for libraries saved before recommendation feedback existed.
    var favoriteArtists: [YouTubeCharts.Item]?
    var preferredTopics: [String]?
    var blockedTopics: [String]?
    var blockedChannels: [Channel]?
    var dismissedVideos: [Video]?
    var dismissedAt: [String: Date]?
    var repetitiveVideos: [Video]?
    var repetitiveAt: [String: Date]?
    var likedVideos: [Video]?
    var dislikedVideos: [Video]?
    var impressions: [String: FeedImpression]?
    var recordHistory = true
    var personalize = true

    /// Some public search results carry only a byline. Never combine all
    /// unknown creators or all Shorts into a single blockable "channel".
    static func creatorKey(_ video: Video) -> String {
        if let id = video.channelID, !id.isEmpty { return id }
        let name = video.channel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ["", "youtube", "youtube shorts", "youtube music"].contains(name) { return video.id }
        return name
    }

    func allowsRecommendation(_ video: Video) -> Bool {
        if dismissedVideos?.contains(where: { $0.id == video.id }) == true { return false }
        if dislikedVideos?.contains(where: { $0.id == video.id }) == true { return false }
        if let blockedChannels, !blockedChannels.isEmpty {
            let key = Self.creatorKey(video)
            if blockedChannels.contains(where: { $0.id == key }) { return false }
        }
        // Android's engine also checks phrases and the top topics in each
        // vector. Use word boundaries for unranked lists and offline fallback.
        if let blockedTopics, !blockedTopics.isEmpty {
            func words(_ value: String) -> String {
                " " + value.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
            }
            let content = words(video.title + " " + video.channel)
            if blockedTopics.contains(where: { content.contains(words($0)) }) { return false }
        }
        return true
    }

    mutating func dismissRecommendation(_ video: Video) {
        restoreRecommendation(video)
        if dismissedVideos == nil { dismissedVideos = [] }
        if dismissedAt == nil { dismissedAt = [:] }
        dismissedVideos?.insert(video, at: 0)
        dismissedAt?[video.id] = Date()
        if (dismissedVideos?.count ?? 0) > 5_000, let last = dismissedVideos?.popLast() {
            dismissedAt?.removeValue(forKey: last.id)
        }
    }

    mutating func restoreRecommendation(_ video: Video) {
        dismissedVideos?.removeAll { $0.id == video.id }
        dismissedAt?.removeValue(forKey: video.id)
    }

    mutating func blockRecommendations(from video: Video) {
        if blockedChannels == nil { blockedChannels = [] }
        let key = Self.creatorKey(video)
        guard blockedChannels?.contains(where: { $0.id == key }) != true else { return }
        blockedChannels?.insert(Channel(id: key, name: video.channel), at: 0)
    }

    mutating func unblockRecommendations(from video: Video) {
        blockedChannels?.removeAll { $0.id == Self.creatorKey(video) }
    }

    mutating func unblockRecommendations(_ channel: Channel) {
        blockedChannels?.removeAll { $0.id == channel.id }
    }

    mutating func markRepetitive(_ video: Video) {
        let cutoff = Date().addingTimeInterval(-7 * 86_400)
        let recent = repetitiveAt ?? [:]
        let rest = (repetitiveVideos ?? []).filter {
            $0.id != video.id && (recent[$0.id] ?? .distantPast) > cutoff
        }
        repetitiveVideos = [video] + Array(rest.prefix(39))
        let ids = Set(rest.prefix(39).map(\.id))
        repetitiveAt = recent.filter { ids.contains($0.key) }
        repetitiveAt?[video.id] = Date()
    }

    mutating func toggleLike(_ video: Video) {
        if likedVideos?.contains(where: { $0.id == video.id }) == true {
            likedVideos?.removeAll { $0.id == video.id }
        } else {
            dislikedVideos?.removeAll { $0.id == video.id }
            restoreRecommendation(video)
            if likedVideos == nil { likedVideos = [] }
            likedVideos?.insert(video, at: 0)
        }
    }

    mutating func toggleDislike(_ video: Video) {
        if dislikedVideos?.contains(where: { $0.id == video.id }) == true {
            dislikedVideos?.removeAll { $0.id == video.id }
        } else {
            likedVideos?.removeAll { $0.id == video.id }
            if dislikedVideos == nil { dislikedVideos = [] }
            dislikedVideos?.insert(video, at: 0)
        }
    }

    mutating func clearImpressions() {
        impressions = nil
    }

    mutating func clearRecommendationFeedback() {
        preferredTopics = nil
        blockedTopics = nil
        blockedChannels = nil
        dismissedVideos = nil
        dismissedAt = nil
        repetitiveVideos = nil
        repetitiveAt = nil
        likedVideos = nil
        dislikedVideos = nil
        clearImpressions()
    }

    mutating func record(_ video: Video, seconds: Double, duration: Double) {
        guard recordHistory else { return }
        if history.first?.id != video.id {
            history.removeAll { $0.id == video.id }
            history.insert(video, at: 0)
            if history.count > 200 {
                let id = history.removeLast().id
                removeProgress(id)
            }
        }
        if events == nil { events = [:] }
        if duration > 0 {
            events?[video.id] = PlaybackEvent(fraction: min(1, max(0, seconds / duration)), duration: duration, date: Date())
        }
        if seconds > 0, duration > 0, seconds < duration - 5 {
            positions[video.id] = WatchPoint(seconds: seconds, duration: duration)
        } else {
            positions.removeValue(forKey: video.id)
        }
    }

    mutating func removeProgress(_ id: String) {
        positions.removeValue(forKey: id)
        events?.removeValue(forKey: id)
        musicIDs?.remove(id)
    }
}
