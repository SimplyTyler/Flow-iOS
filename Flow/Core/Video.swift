import Foundation

struct Video: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let channel: String
    let channelID: String?
    let published: Date?

    init(id: String, title: String, channel: String, channelID: String? = nil, published: Date? = nil) {
        self.id = id
        self.title = title
        self.channel = channel
        self.channelID = channelID
        self.published = published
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
