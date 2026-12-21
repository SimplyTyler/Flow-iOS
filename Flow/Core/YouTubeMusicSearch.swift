// SPDX-License-Identifier: GPL-3.0-only
// Swift port of Flow's InnerTube.search, YouTube.search/searchContinuation,
// SearchPage.toYTItem and WebClientVersion. © Flow | A-EDev and contributors.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Anonymous catalog requests. No login, saved cookies, or playback requests.
enum YouTubeMusicSearch {
    enum Kind: String, CaseIterable, Sendable {
        case songs, videos

        // YouTube.SearchFilter.FILTER_SONG and FILTER_VIDEO. They arrive in JSON
        // already escaped, not in the request's query string.
        fileprivate var params: String {
            switch self {
            case .songs: return "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D"
            case .videos: return "EgWKAQIQAWoKEAkQChAFEAMQBA%3D%3D"
            }
        }
    }

    private static let origin = "https://music.youtube.com"
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 20
        return URLSession(configuration: config)
    }()
    private static let versions = Versions()

    // Flow's WebClients.current starts with its pinned version, then refreshes
    // once per process. Read just the version string, never execute remote JS.
    private actor Versions {
        private var live: String?
        private var retryAfter = Date.distantPast

        func current() -> String {
            if let live { return live }
            if Date() >= retryAfter {
                retryAfter = Date().addingTimeInterval(600)
                Task { await refresh() }
            }
            return "1.20261122.17.00"
        }

        private func refresh() async {
            let request = URLRequest(url: URL(string: origin + "/sw.js")!, timeoutInterval: 5)
            guard let (data, response) = try? await session.data(for: request),
                  let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url?.scheme == "https", http.url?.host == "music.youtube.com", data.count < 4_000_000,
                  let body = String(data: data, encoding: .utf8) else { return }
            live = parseVersion(body)
        }
    }

    static func parseVersion(_ body: String) -> String? {
        func capture(_ pattern: String) -> String? {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
                  let range = Range(match.range(at: 1), in: body) else { return nil }
            return String(body[range])
        }
        if let name = capture(#""INNERTUBE_CLIENT_NAME":"([A-Z_]+)""#), name != "WEB_REMIX" { return nil }
        return capture(#"(?i)"innertube_context_client_version":"([0-9]+(?:\.[0-9]+)+)""#)
            ?? capture(#"client\.version=([0-9]+(?:\.[0-9]+)+)"#)
    }

    static func search(_ query: String, kind: Kind = .songs,
                       continuation: String? = nil) async throws -> YouTubeResults {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return YouTubeResults() }
        try Task.checkCancellation()
        let version = await versions.current()
        let request = try makeRequest(text, kind: kind, continuation: continuation, version: version)
        let data = try await load(request)
        var result = try parse(data)
        if result.continuation == continuation { result.continuation = nil }
        return result
    }

    static func catalog(browseID: String? = nil, query: String? = nil,
                        params: String? = nil, country: String? = nil) async throws -> Data {
        let version = await versions.current()
        var fields = [String: Any]()
        if let browseID { fields["browseId"] = browseID }
        if let query { fields["query"] = query }
        if let params { fields["params"] = params }
        if let country { fields["formData"] = ["selectedValues": [country]] }
        let request = try makeRequest(path: browseID == nil ? "search" : "browse",
                                      fields: fields, continuation: nil, version: version)
        return try await load(request)
    }

    private static func load(_ request: URLRequest) async throws -> Data {
        try Task.checkCancellation()
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.url?.scheme == "https", http.url?.host == "music.youtube.com",
              data.count < 8_000_000 else { throw YouTube.LookupError.invalidResponse }
        guard http.statusCode == 200 else { throw YouTube.LookupError.http(http.statusCode) }
        return data
    }

    static func makeRequest(_ query: String, kind: Kind, continuation: String?,
                            version: String) throws -> URLRequest {
        let fields = continuation == nil ? ["query": query, "params": kind.params] : [:]
        return try makeRequest(path: "search", fields: fields, continuation: continuation, version: version)
    }

    private static func makeRequest(path: String, fields: [String: Any], continuation: String?,
                                    version: String) throws -> URLRequest {
        var parts = URLComponents(string: origin + "/youtubei/v1/" + path)!
        let client = ["clientName": "WEB_REMIX", "clientVersion": version, "hl": "en",
                      "gl": YouTubeCatalog.country]
        var body = fields
        body["context"] = ["client": client]
        var items = [URLQueryItem(name: "prettyPrint", value: "false")]
        if let continuation {
            items.append(URLQueryItem(name: "continuation", value: continuation))
            items.append(URLQueryItem(name: "ctoken", value: continuation))
        }
        parts.queryItems = items
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { throw YouTube.LookupError.invalidResponse }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.allHTTPHeaderFields = [
            "Content-Type": "application/json", "User-Agent": "Flow-iOS",
            "X-Goog-Api-Format-Version": "1", "X-YouTube-Client-Name": "67",
            "X-YouTube-Client-Version": version, "X-Origin": origin, "Referer": origin + "/"
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private typealias Object = [String: Any]

    private static func node(_ object: Object, _ keys: String...) -> Object {
        keys.reduce(object) { $0[$1] as? Object ?? [:] }
    }

    static func parse(_ data: Data) throws -> YouTubeResults {
        guard data.count < 8_000_000, let root = try JSONSerialization.jsonObject(with: data) as? Object else {
            throw YouTube.LookupError.invalidResponse
        }
        let shelf: Object
        if let page = node(root, "continuationContents")["musicShelfContinuation"] as? Object {
            shelf = page
        } else {
            let results = node(root, "contents", "tabbedSearchResultsRenderer")
            guard let tabs = results["tabs"] as? [Object], let first = tabs.first,
                  let sections = node(first, "tabRenderer", "content", "sectionListRenderer")["contents"] as? [Object]
            else { throw YouTube.LookupError.invalidResponse }
            // Flow uses the first music shelf. Corrections and message rows can
            // appear on either side of the shelf.
            guard let songs = sections.compactMap({ $0["musicShelfRenderer"] as? Object }).first else {
                if sections.contains(where: { $0["messageRenderer"] != nil || $0["itemSectionRenderer"] != nil }) {
                    return YouTubeResults()
                }
                throw YouTube.LookupError.invalidResponse
            }
            shelf = songs
        }
        guard let rows = shelf["contents"] as? [Object] else { throw YouTube.LookupError.invalidResponse }
        var result = YouTubeResults()
        for row in rows {
            guard let renderer = row["musicResponsiveListItemRenderer"] as? Object,
                  let (video, detail) = track(renderer), result.details[video.id] == nil else { continue }
            result.videos.append(video)
            result.details[video.id] = detail
        }
        let continuations = shelf["continuations"] as? [Object] ?? []
        result.continuation = continuations.compactMap { node($0, "nextContinuationData")["continuation"] as? String }
            .first { !$0.isEmpty && $0.utf8.count < 16_384 }
        return result
    }

    static func track(_ row: [String: Any]) -> (Video, YouTubeResults.Detail)? {
        let endpoint = node(row, "navigationEndpoint")
        guard endpoint["browseEndpoint"] == nil else { return nil }
        let play = node(row, "overlay", "musicItemThumbnailOverlayRenderer", "content",
                        "musicPlayButtonRenderer", "playNavigationEndpoint", "watchEndpoint")
        // MusicResponsiveListItemRenderer.videoId also handles reduced results
        // where playlistItemData is missing.
        let candidate = (node(row, "playlistItemData")["videoId"] as? String)
            ?? (play["videoId"] as? String) ?? (node(endpoint, "watchEndpoint")["videoId"] as? String)
        guard let id = candidate, YouTube.videoID(id) == id,
              let columns = row["flexColumns"] as? [Object], columns.count >= 2 else { return nil }
        func runs(_ column: Object) -> [Object] {
            node(column, "musicResponsiveListItemFlexColumnRenderer", "text")["runs"] as? [Object] ?? []
        }
        let title = runs(columns[0]).compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let metadata = runs(columns[1])
        let credits = metadata.prefix { run in
            let text = (run["text"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            return text != "•" && text != "·"
        }
        let artist = credits.compactMap { $0["text"] as? String }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        let channelID = credits.compactMap { node($0, "navigationEndpoint", "browseEndpoint")["browseId"] as? String }
            .first { YouTube.channelID($0) == $0 }
        // WEB_REMIX playlist and album pages place durations in a fixed column.
        let fixed = (row["fixedColumns"] as? [Object] ?? []).flatMap {
            node($0, "musicResponsiveListItemFixedColumnRenderer", "text")["runs"] as? [Object] ?? []
        }
        let fields = (metadata + fixed).compactMap { $0["text"] as? String }
        let duration = fields.last { $0.range(of: #"^\d{1,3}(:[0-5]\d){1,2}$"#, options: .regularExpression) != nil }
        let views = fields.first { $0.lowercased().hasSuffix(" views") || $0.lowercased().hasSuffix(" view") }
        var video = Video(id: id, title: title, channel: artist.isEmpty ? "YouTube Music" : artist, channelID: channelID)
        let detail = YouTubeResults.Detail(duration: duration, views: views, published: nil, captions: false, live: false)
        video.apply(detail)
        return (video, detail)
    }
}
