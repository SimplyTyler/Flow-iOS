// SPDX-License-Identifier: GPL-3.0-only
// iOS transport for Flow Android Client's InnerTube.webSearch and related listings.
// Public catalog metadata only. No accounts, API keys or persistent web sessions.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum YouTubeCatalog {
    private static let origin = "https://www.youtube.com"
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 20
        config.httpMaximumConnectionsPerHost = 5
        return URLSession(configuration: config)
    }()

    // Flow's WebClientVersion strategy. Refresh asynchronously using only the
    // public version field. The upstream version handles cold launches.
    private actor Version {
        private var live: String?
        private var nextRefresh = Date.distantPast

        func current() -> String {
            if let live { return live }
            if Date() >= nextRefresh {
                nextRefresh = Date().addingTimeInterval(600)
                Task { await refresh() }
            }
            return "2.20261123.08.00"
        }

        private func refresh() async {
            let request = URLRequest(url: URL(string: origin + "/sw.js")!, timeoutInterval: 5)
            guard let data = try? await load(request), data.count <= 4_000_000,
                  let body = String(data: data, encoding: .utf8),
                  let match = body.range(of: #"(?i)(?<="INNERTUBE_CONTEXT_CLIENT_VERSION":")2\.[0-9.]{5,24}(?=")"#,
                                         options: .regularExpression) else { return }
            live = String(body[match])
        }
    }

    private static let version = Version()
    private static var language: String { Locale.preferredLanguages.first?.components(separatedBy: "-").first ?? "en" }
    static var country: String {
        if let country = UserDefaults.standard.string(forKey: "contentCountry"), country.count == 2,
           country.allSatisfy({ $0.isASCII && $0.isLetter }) { return country.uppercased() }
        return Locale.current.region?.identifier ?? "US"
    }

    static func request(path: String, fields: [String: String], version: String) throws -> URLRequest {
        guard ["search", "next", "browse"].contains(path),
              let url = URL(string: origin + "/youtubei/v1/" + path + "?prettyPrint=false") else {
            throw YouTube.LookupError.invalidResponse
        }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue(origin + "/", forHTTPHeaderField: "Referer")
        request.setValue("1", forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(version, forHTTPHeaderField: "X-YouTube-Client-Version")
        var body: [String: Any] = fields
        let client = ["clientName": "WEB", "clientVersion": version, "hl": language, "gl": country]
        body["context"] = ["client": client]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private static func load(_ request: URLRequest) async throws -> Data {
        try Task.checkCancellation()
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.url?.scheme == "https",
              http.url?.host == request.url?.host else { throw YouTube.LookupError.invalidResponse }
        guard http.statusCode == 200 else { throw YouTube.LookupError.http(http.statusCode) }
        return data
    }

    static func search(_ query: String, params: String? = nil, continuation: String? = nil) async throws -> YouTubeResults {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return YouTubeResults() }
        var fields = ["query": text]
        fields["params"] = params
        if let continuation { fields = ["continuation": continuation] }
        do {
            let req = try await request(path: "search", fields: fields, version: version.current())
            var results = try YouTubeResults.parse(await load(req))
            if results.continuation == continuation { results.continuation = nil }
            return results
        } catch {
            try Task.checkCancellation()
            guard continuation == nil else { throw error }
            // A change in the JSON endpoint can leave the regular public page
            // intact. Read only the initial result object, without running scripts.
            if case YouTube.LookupError.http(let code) = error, [401, 403, 429].contains(code) { throw error }
            let web = try searchPage(text, params: params)
            return try YouTubeResults.parse(await load(web))
        }
    }

    static func searchPage(_ query: String, params: String?) throws -> URLRequest {
        var components = URLComponents(string: origin + "/results")!
        components.queryItems = [URLQueryItem(name: "search_query", value: query),
                                 URLQueryItem(name: "sp", value: params?.removingPercentEncoding)]
            .filter { $0.value != nil }
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { throw YouTube.LookupError.invalidResponse }
        return URLRequest(url: url, timeoutInterval: 9)
    }

    static func watchData(_ fields: [String: String]) async throws -> Data {
        let req = try await request(path: "next", fields: fields, version: version.current())
        return try await load(req)
    }

    static func related(to id: String) async throws -> YouTubeResults {
        guard YouTube.videoID(id) == id else { throw YouTube.LookupError.invalidVideo }
        let req = try await request(path: "next", fields: ["videoId": id], version: version.current())
        var page = try YouTubeResults.parse(await load(req))
        page.videos.removeAll { $0.id == id }
        return page
    }

    static func musicShowcase() async throws -> YouTubeResults {
        let req = try await request(path: "browse", fields: ["browseId": "UC-9-kyTW8ZkZNDHQJ6FgpwQ"],
                                    version: version.current())
        return try YouTubeResults.parse(await load(req))
    }

    static func suggest(_ query: String) async throws -> [String] {
        guard query.count >= 2 else { return [] }
        var url = URLComponents(string: "https://suggestqueries-clients6.youtube.com/complete/search")!
        let params = ["client": "youtube", "ds": "yt", "hl": language, "gl": country, "q": query]
        url.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let address = url.url else { return [] }
        let data = try await load(URLRequest(url: address, timeoutInterval: 2))
        return suggestions(data)
    }

    static func suggestions(_ data: Data) -> [String] {
        guard data.count < 256_000,
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              let start = text.firstIndex(of: "["), let end = text.lastIndex(of: "]"), start <= end,
              let array = try? JSONSerialization.jsonObject(with: Data(text[start...end].utf8)) as? [Any],
              array.count >= 2, let rows = array[1] as? [Any] else { return [] }
        var seen = Set<String>()
        return Array(rows.compactMap { item -> String? in
            let value = (item as? String) ?? ((item as? [Any])?.first as? String)
            guard let value, !value.isEmpty, seen.insert(value.lowercased()).inserted else { return nil }
            return value
        }.prefix(10))
    }
}
