// SPDX-License-Identifier: GPL-3.0-only
// The playback decisions run in the original Flow Android Client Kotlin policies.
import Foundation

@MainActor
enum NativePolicy {
    private struct Request: Encodable {
        let action: String
        var position: Double?
        var duration: Double?
        var audio: Bool?
        var paused: Double?
        var seconds: Double?
        var isLive: Bool?
        var enabled: Bool?
        var active: Bool?
        var count: Int?
        var current: Int?
        var loop: Bool?
        var speed: Double?
        var normalMusic: Bool?
        var fps: Int?
        var height: Int?
        var codec: String?
        var loading: Bool?
        var requestedID: String?
        var playerID: String?
        var globalID: String?
        var prepared: Bool?
        var videoID: String?
        var pickID: String?
        var pickHeight: Int?
        var offered: [Int]?
        var portrait: Bool?
        var errorIndex: Int?
        var ids: [String]?
        var failures: [Bool]?
        var seeds: String?
        var network: Int?
        var bps: Double?
        var now: Double?
    }

    private static func result<T: Decodable>(_ request: Request, as type: T.Type) -> T? {
        guard let data = AndroidFlow.call("flowPlayback", input: request) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    // Indefinite AVFoundation times must never enter the JSON encoder.
    private static func time(_ value: Double) -> Double {
        value.isFinite ? max(0, value) : 0
    }

    static func delayMetadata(loading: Bool, playerID: String?, requestedID: String) -> Bool {
        let request = Request(action: "startup", loading: loading, requestedID: requestedID, playerID: playerID)
        return result(request, as: Bool.self) ?? false
    }

    static func acceptLoad(requested: UUID, player: UUID?, selected: UUID?, prepared: Bool) -> Bool {
        let request = Request(action: "load", requestedID: requested.uuidString, playerID: player?.uuidString,
                              globalID: selected?.uuidString, prepared: prepared)
        if let decision = result(request, as: String.self) { return decision == "COMMIT" }
        return player == requested && selected == requested && !prepared
    }

    static func liveEdge(position: Double, duration: Double) -> (atEdge: Bool, behind: Double) {
        struct Edge: Decodable { let atEdge: Bool; let behind: Double }
        let request = Request(action: "liveEdge", position: time(position), duration: time(duration))
        guard let edge = result(request, as: Edge.self) else {
            let delay = max(0, time(duration) - time(position))
            return (delay <= 20, delay)
        }
        return (edge.atEdge, edge.behind)
    }

    static func liveQuality(videoID: String, pickID: String?, pickHeight: Int?, height: Int,
                            offered: [Int], portrait: Bool) -> (height: Int, width: Int, maxHeight: Int) {
        struct Size: Decodable { let height: Int; let width: Int; let maxHeight: Int }
        let request = Request(action: "liveQuality", height: height, videoID: videoID, pickID: pickID,
                              pickHeight: pickHeight, offered: offered, portrait: portrait)
        guard let size = result(request, as: Size.self) else { return (0, 0, 0) }
        return (size.height, size.width, size.maxHeight)
    }

    static func canSkipFailedSong(index: Int, position: Double, ids: [String], failures: [Bool]) -> Bool {
        struct Decision: Decodable { let index: Int; let mediaID: String; let skip: Bool }
        let request = Request(action: "musicFailure", position: time(position), current: index,
                              errorIndex: index, ids: ids, failures: failures)
        guard ids.indices.contains(index), let decision = result(request, as: Decision.self),
              decision.index == index, decision.mediaID == ids[index] else { return false }
        return decision.skip
    }

    static func bandwidth(network: Int, sample: Double? = nil) -> Double {
        struct Estimate: Decodable { let seeds: String; let bps: Double }
        guard network > 0 else { return 0 }
        let prefs = UserDefaults.standard
        let key = "nativeBandwidthSeeds"
        let saved = prefs.string(forKey: key) ?? ""
        let request = Request(action: "bandwidth", seeds: saved, network: network,
                              bps: sample.map { time($0) }, now: Date().timeIntervalSince1970)
        guard let estimate = result(request, as: Estimate.self) else { return 0 }
        if estimate.seeds != saved { prefs.set(estimate.seeds, forKey: key) }
        return estimate.bps
    }

    static func start(position: Double, duration: Double, audio: Bool) -> Double {
        let request = Request(action: "start", position: time(position), duration: time(duration), audio: audio)
        return result(request, as: Double.self) ?? 0
    }

    static func seek(position: Double, duration: Double) -> Double {
        let request = Request(action: "seek", position: time(position), duration: time(duration))
        let fallback = time(duration) > 0 ? min(time(position), duration) : time(position)
        return result(request, as: Double.self) ?? fallback
    }

    static func keepBackground(enabled: Bool, active: Bool) -> Bool {
        let request = Request(action: "background", enabled: enabled, active: active)
        return result(request, as: Bool.self) ?? (enabled && active)
    }

    static func rewind(position: Double, paused: Double, seconds: Double, isLive: Bool) -> Double {
        let request = Request(action: "rewind", position: time(position), paused: time(paused),
                              seconds: time(seconds), isLive: isLive)
        return result(request, as: Double.self) ?? time(position)
    }

    static func nextIndex(count: Int, current: Int, loop: Bool) -> Int? {
        let request = Request(action: "next", count: count, current: current, loop: loop)
        guard let index = result(request, as: Int.self), index >= 0, index < count else { return nil }
        return index
    }

    static func playbackRate(music: Bool) -> Double {
        let prefs = UserDefaults.standard
        let speed = prefs.double(forKey: "playbackSpeed")
        let rate = speed.isFinite && (0.5...2.0).contains(speed) ? speed : 1
        let normal = prefs.bool(forKey: "musicAtNormalSpeed")
        let request = Request(action: "speed", audio: music, speed: rate, normalMusic: normal)
        return result(request, as: Double.self) ?? (music && normal ? 1 : rate)
    }

    static func quality(height: Int, fps: Int) -> String {
        result(Request(action: "quality", fps: fps, height: height), as: String.self) ?? "\(height)p"
    }

    static func codec(_ key: String) -> String {
        result(Request(action: "codec", codec: key), as: String.self) ?? key.uppercased()
    }

    static func shuffle(count: Int, current: Int) -> [Int] {
        guard count > 0 else { return [] }
        let request = Request(action: "shuffle", count: count, current: current)
        guard let indices = result(request, as: [Int].self),
              indices.count == count, Set(indices) == Set(0..<count) else { return Array(0..<count) }
        return indices
    }
}
