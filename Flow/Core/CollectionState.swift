import Foundation

struct PlaybackEvent: Codable, Sendable {
    let fraction: Double
    let duration: Double
    let date: Date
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
    var recordHistory = true
    var personalize = true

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
