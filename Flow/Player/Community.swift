import CryptoKit
import SwiftUI

struct FlowBranding: Decodable {
    let title: String?
    let thumbnailUrl: URL?
    let youTubeFrames: Bool
}

/// The iOS transport for Flow's Android SponsorBlockRepository and DeArrowRepository.
/// AndroidFlow contains the original policies. Requests here have no persistent cookies or cache.
@MainActor
enum Community {
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 10
        configuration.httpMaximumConnectionsPerHost = 4
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    private struct Cached {
        let branding: FlowBranding
        let date: Date
    }
    private static var cache = [String: Cached]()

    static func branding(_ id: String) async -> FlowBranding? {
        guard UserDefaults.standard.bool(forKey: "deArrow"), YouTube.videoID(id) == id else { return nil }
        let known = cache[id]
        if let known, known.date.timeIntervalSinceNow > -3600 { return known.branding }
        guard let url = URL(string: "https://sponsor.ajay.app/api/branding?videoID=\(id)"),
              let (body, response) = try? await session.data(from: url),
              let status = (response as? HTTPURLResponse)?.statusCode,
              status == 200 || status == 404, body.count < 512_000,
              let payload = String(data: body, encoding: .utf8),
              !Task.isCancelled, UserDefaults.standard.bool(forKey: "deArrow"),
              let answer = AndroidFlow.call("flowBranding", input: ["videoID": id, "payload": payload]),
              let branding = try? JSONDecoder().decode(FlowBranding.self, from: answer) else {
            if let known, known.date.timeIntervalSinceNow > -86_400 { return known.branding }
            return nil
        }
        if cache.count >= 1_000, let oldest = cache.min(by: { $0.value.date < $1.value.date }) {
            cache.removeValue(forKey: oldest.key)
        }
        cache[id] = Cached(branding: branding, date: Date())
        return branding
    }

    struct Segment: Codable {
        let UUID: String
        let category: String
        let actionType: String
        let segment: [Double]
    }

    private struct HashedVideo: Decodable {
        let videoID: String
        let segments: [Segment]
    }

    struct Catalog: Decodable {
        let categories: [String]
        let actionTypes: [String]
        let defaults: [String: String]
    }

    static let catalog: Catalog? = {
        guard let data = AndroidFlow.call("flowSegments", input: [String: String]()) else { return nil }
        return try? JSONDecoder().decode(Catalog.self, from: data)
    }()

    static func segments(_ id: String) async -> [Segment] {
        guard UserDefaults.standard.bool(forKey: "sponsorBlock"),
              YouTube.videoID(id) == id, let catalog else { return [] }
        let fields = ["categories": catalog.categories, "actionTypes": catalog.actionTypes]
        // Flow sends only the first four hexadecimal characters of the video's SHA-256.
        let prefix = SHA256.hash(data: Data(id.utf8)).prefix(2).map { String(format: "%02x", $0) }.joined()
        var url = URLComponents(string: "https://sponsor.ajay.app/api/skipSegments/\(prefix)")
        url?.queryItems = fields.compactMap { name, values in
            guard let encoded = try? JSONEncoder().encode(values) else { return nil }
            return URLQueryItem(name: name, value: String(decoding: encoded, as: UTF8.self))
        }
        guard let request = url?.url, let (body, response) = try? await session.data(from: request),
              (response as? HTTPURLResponse)?.statusCode == 200, body.count < 4_000_000,
              !Task.isCancelled, UserDefaults.standard.bool(forKey: "sponsorBlock"),
              let videos = try? JSONDecoder().decode([HashedVideo].self, from: body) else { return [] }
        return videos.first { $0.videoID == id }?.segments ?? []
    }

    struct Position: Encodable {
        let segments: [Segment]
        let position: Double
        let handled: [String]
        let once: [String]
        let overrides: [String: String]
        let rewound: Bool
    }
    struct Manual: Decodable, Equatable {
        let category: String
        let target: Double
    }
    struct Decision: Decodable {
        let target: Double?
        let mute: Bool
        let manual: Manual?
        let once: [String]
        let handled: [String]
    }

    static func decide(_ input: Position) -> Decision? {
        guard let data = AndroidFlow.call("flowSegments", input: input) else { return nil }
        return try? JSONDecoder().decode(Decision.self, from: data)
    }
}

/// Keep original metadata in the saved library. Only the visible card adopts community branding.
struct BrandedVideo<Content: View>: View {
    let video: Video
    @ViewBuilder let content: (String, FlowBranding?) -> Content
    @AppStorage("deArrow") private var enabled = false
    @State private var loaded: (id: String, branding: FlowBranding?)?

    var body: some View {
        let branding = enabled && loaded?.id == video.id ? loaded?.branding : nil
        content(branding?.title ?? video.title, branding)
            .task(id: enabled ? video.id : "") {
                guard enabled else { loaded = nil; return }
                let result = await Community.branding(video.id)
                if !Task.isCancelled { loaded = (video.id, result) }
            }
    }
}
