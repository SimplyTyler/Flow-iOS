import Foundation

struct Video: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let channel: String
    let channelID: String?
    let published: Date?
    var isShort: Bool?
    var durationSeconds: Int?
    var viewCount: Int?
    var uploadDate: String?
    var isLive: Bool?
    var feedSource: String?
    var avatarURL: URL?
    var viewText: String?
    var durationText: String?

    mutating func apply(_ detail: YouTubeResults.Detail) {
        uploadDate = detail.published
        isLive = detail.live
        durationText = detail.duration
        viewText = detail.views
        if let clock = detail.duration {
            let parts = clock.split(separator: ":")
            let values = parts.compactMap { Int($0) }
            if values.count == parts.count, (2...3).contains(values.count),
               values.allSatisfy({ (0...9999).contains($0) }) {
                durationSeconds = values.reduce(0) { $0 * 60 + $1 }
            }
        }
        if let label = detail.views, let word = label.split(separator: " ").first {
            let number = word.uppercased().replacingOccurrences(of: ",", with: "")
            let scales: [Character: Double] = ["K": 1e3, "M": 1e6, "B": 1e9]
            let scale = number.last.flatMap { scales[$0] } ?? 1
            if let count = Double(scale > 1 ? String(number.dropLast()) : number),
               count >= 0, count * scale < 1e15 { viewCount = Int(count * scale) }
        }
    }

    static func avatar(_ text: String?) -> URL? {
        guard let text, let url = URL(string: text), let host = url.host?.lowercased(),
              url.scheme == "https", host.hasSuffix(".ytimg.com") || host.hasSuffix(".ggpht.com") ||
                host.hasSuffix(".googleusercontent.com") else { return nil }
        return url
    }

    init(id: String, title: String, channel: String, channelID: String? = nil, published: Date? = nil, isShort: Bool? = nil) {
        self.id = id
        self.title = title
        self.channel = channel
        self.channelID = channelID
        self.published = published
        self.isShort = isShort
    }

    var url: URL { YouTube.watchURL(for: id) }

    var thumbnail: URL {
        URL(string: "https://i.ytimg.com/vi")!
            .appendingPathComponent(id)
            .appendingPathComponent("hqdefault.jpg")
    }
}

struct Channel: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
}
