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

        init(_ video: Video, _ event: PlaybackEvent? = nil) {
            id = video.id
            title = video.title
            channel = video.channel
            channelID = video.channelID
            isShort = video.isShort == true
            published = video.published?.timeIntervalSince1970
            fraction = event?.fraction
            duration = event?.duration
            played = event?.date.timeIntervalSince1970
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
    }

    func rank(_ candidates: [Video], using profile: CollectionState, music: MusicSurface? = nil) -> [Video]? {
        guard !Task.isCancelled else { return nil }
        let musicChannels = Set(candidates.compactMap(\.channelID))
        let musicians = Set(candidates.map(\.channel))
        func matches(_ video: Video) -> Bool {
            music == nil || musicChannels.contains(video.channelID ?? "") || musicians.contains(video.channel)
                || profile.musicIDs?.contains(video.id) == true
        }
        let history = profile.history.filter(matches)
        let input = Input(
            candidates: candidates.map { Item($0) },
            history: history.map { Item($0, profile.events?[$0.id]) },
            saved: profile.saved.filter(matches).map { Item($0) },
            following: profile.following.map(\.id), surface: music?.rawValue
        )
        guard let result = runtime?.invoke(music == nil ? "flowNeuro" : "flowMusic", input: input),
              let ids = try? JSONDecoder().decode([String].self, from: result) else { return nil }
        let pool = music?.usesHistory == true ? history : candidates
        var byID = Dictionary(pool.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byID.removeValue(forKey: $0) }
    }
}
