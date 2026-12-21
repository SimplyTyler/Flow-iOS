import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum YouTube {
    private static let hosts = ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com"]
    private static let session = URLSession(configuration: .ephemeral)

    static func videoID(_ input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if validID(text, length: 11) { return text }
        guard let link = webLink(text), let host = link.host?.lowercased() else { return nil }
        let path = link.path.split(separator: "/")
        let id: String?
        if host == "youtu.be" || host == "www.youtu.be" {
            id = path.count == 1 ? String(path[0]) : nil
        } else if host == "www.youtube-nocookie.com" || host == "youtube-nocookie.com" {
            id = path.count == 2 && path[0] == "embed" ? String(path[1]) : nil
        } else if hosts.contains(host) {
            if path == ["watch"] {
                id = link.queryItems?.first { $0.name == "v" }?.value
            } else if path.count == 2, ["shorts", "live", "embed", "v"].contains(String(path[0])) {
                id = String(path[1])
            } else {
                return nil
            }
        } else {
            return nil
        }
        guard let id = id, validID(id, length: 11) else { return nil }
        return id
    }

    static func shortID(_ input: String) -> String? {
        guard webLink(input)?.path.hasPrefix("/shorts/") == true else { return nil }
        return videoID(input)
    }

    static func channelID(_ input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if validChannelID(text) { return text }
        guard let link = webLink(text), let host = link.host?.lowercased(), hosts.contains(host)
        else { return nil }
        let path = link.path.split(separator: "/")
        if path.count >= 2, path[0] == "channel" || (host == "music.youtube.com" && path[0] == "browse") {
            let id = String(path[1])
            return validChannelID(id) ? id : nil
        }
        if link.path == "/feeds/videos.xml" || link.path == "/xml/feeds/videos.xml" {
            guard let id = link.queryItems?.first(where: { $0.name == "channel_id" })?.value,
                  validChannelID(id) else { return nil }
            return id
        }
        // A custom URL or @handle doesn't encode the ID required by the feed.
        return nil
    }

    private static func validChannelID(_ value: String) -> Bool {
        value.hasPrefix("UC") && validID(value, length: 24)
    }

    private static func validID(_ value: String, length: Int) -> Bool {
        value.utf8.count == length && value.utf8.allSatisfy { byte in
            switch byte {
            case 65...90, 97...122, 48...57, 45, 95: return true // A-Z a-z 0-9 - _
            default: return false
            }
        }
    }

    private static func webLink(_ text: String) -> URLComponents? {
        let address: String
        if text.hasPrefix("//") {
            address = "https:" + text
        } else {
            address = text.contains("://") ? text : "https://" + text
        }
        guard let url = URLComponents(string: address), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == (scheme == "https" ? 443 : 80) else { return nil }
        return url
    }

    static func watchURL(for id: String) -> URL {
        endpoint("/watch", query: [URLQueryItem(name: "v", value: id)])
    }

    static func metadata(for id: String) async throws -> Video {
        guard let videoID = Self.videoID(id) else { throw LookupError.invalidVideo }
        let url = endpoint("/oembed", query: [
            URLQueryItem(name: "url", value: watchURL(for: videoID).absoluteString),
            URLQueryItem(name: "format", value: "json")
        ])
        let data = try await fetch(url)
        return try decodeMetadata(data, for: videoID)
    }

    static func feed(for channelID: String) async throws -> [Video] {
        guard let id = Self.channelID(channelID) else { throw LookupError.invalidChannel }
        let url = endpoint("/feeds/videos.xml", query: [URLQueryItem(name: "channel_id", value: id)])
        let data = try await fetch(url)
        return try ChannelFeed.decode(data, for: id)
    }

    private static func endpoint(_ path: String, query: [URLQueryItem]) -> URL {
        var url = URLComponents()
        url.scheme = "https"
        url.host = "www.youtube.com"
        url.path = path
        url.queryItems = query
        return url.url!
    }

    private static func fetch(_ url: URL) async throws -> Data {
        let request = URLRequest(url: url, timeoutInterval: 15)
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw LookupError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw LookupError.http(http.statusCode) }
        return data
    }

    static func decodeMetadata(_ data: Data, for id: String) throws -> Video {
        struct Details: Decodable {
            let title: String
            let authorName: String
            let authorUrl: String?
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let details = try? decoder.decode(Details.self, from: data) else {
            throw LookupError.invalidResponse
        }
        let title = details.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let channel = details.authorName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !channel.isEmpty else { throw LookupError.invalidResponse }
        return Video(id: id, title: title, channel: channel, channelID: details.authorUrl.flatMap(channelID))
    }

    enum LookupError: LocalizedError {
        case invalidVideo, invalidChannel, invalidResponse, http(Int)

        var errorDescription: String? {
            switch self {
            case .invalidVideo:
                return "Enter a YouTube video link or video ID."
            case .invalidChannel:
                return "Enter a channel ID starting with UC or a youtube.com/channel/ link."
            case .invalidResponse:
                return "YouTube returned an unreadable response. Try again later."
            case .http(401), .http(403), .http(404):
                return "YouTube couldn’t find this item or it isn’t public."
            case .http(429):
                return "YouTube is limiting requests. Try again in a few minutes."
            case .http(let status):
                return "YouTube returned error \(status). Try again later."
            }
        }
    }
}
