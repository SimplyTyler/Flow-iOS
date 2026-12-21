import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// No network access unless the caller passes --live. The optional check only
/// requests public catalog metadata and never loads a player or media resource.
@main
enum CatalogTests {
    private static let title = #"Björk + 東京 | "Star & Sky" #1 — live 🎵"#
    private static let params = "EgIQAQ%3D%3D"
    private static let version = "2.20261123.08.00"

    static func main() async throws {
        try requests()
        try suggestions()
        try await guardrails()
        print("Catalog request and suggestion tests passed.")
        if CommandLine.arguments.contains("--live") { try await live() }
    }

    private static func requests() throws {
        let request = try YouTubeCatalog.request(path: "search", fields: ["query": title, "params": params],
                                                 version: version)
        precondition(request.url?.absoluteString == "https://www.youtube.com/youtubei/v1/search?prettyPrint=false")
        precondition(request.httpMethod == "POST")
        let headers = [
            "Content-Type": "application/json", "Origin": "https://www.youtube.com",
            "Referer": "https://www.youtube.com/", "X-YouTube-Client-Name": "1",
            "X-YouTube-Client-Version": version
        ]
        for (name, value) in headers { precondition(request.value(forHTTPHeaderField: name) == value) }
        precondition(request.value(forHTTPHeaderField: "Authorization") == nil)
        precondition(request.value(forHTTPHeaderField: "Cookie") == nil)

        let data = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
        precondition(data["query"] as? String == title && data["params"] as? String == params)
        let context = data["context"] as! [String: Any]
        let client = context["client"] as! [String: String]
        precondition(client["clientName"] == "WEB" && client["clientVersion"] == version)
        precondition(client["gl"]?.isEmpty == false && client["hl"]?.isEmpty == false)
        let more = try YouTubeCatalog.request(path: "search", fields: ["continuation": "a+/b=="], version: version)
        let next = try JSONSerialization.jsonObject(with: more.httpBody!) as! [String: Any]
        precondition(next["continuation"] as? String == "a+/b==" && next["query"] == nil && next["params"] == nil)
        for bad in ["", "../", "search?key=unexpected", "//example.com"] {
            precondition((try? YouTubeCatalog.request(path: bad, fields: [:], version: version)) == nil)
        }

        let web = try YouTubeCatalog.searchPage(title, params: params)
        let url = URLComponents(url: web.url!, resolvingAgainstBaseURL: false)!
        precondition(web.httpMethod == "GET" && url.scheme == "https" && url.host == "www.youtube.com")
        precondition(url.path == "/results" && url.fragment == nil)
        let encoded = url.percentEncodedQuery!
        precondition(encoded.contains("%2B") && encoded.contains("%26") && encoded.contains("%23"))
        precondition(!encoded.contains("%253D"))
        precondition(url.queryItems?.first { $0.name == "search_query" }?.value == title)
        precondition(url.queryItems?.first { $0.name == "sp" }?.value == "EgIQAQ==")
        let plain = try YouTubeCatalog.searchPage("A+B", params: nil)
        let simpleURL = URLComponents(url: plain.url!, resolvingAgainstBaseURL: false)
        precondition(simpleURL?.percentEncodedQuery == "search_query=A%2BB")
    }

    private static func suggestions() throws {
        let rows: [Any] = [["star wars", 0, [512]] as [Any], ["Star Wars"], "星空", [title],
                           [""], ["CAFÉ"], "café", [false], NSNull()]
        let json = try JSONSerialization.data(withJSONObject: ["star", rows, [:] as [String: String]] as [Any])
        let callback = "window.google.ac.h(\(String(decoding: json, as: UTF8.self)));"
        let expected = ["star wars", "星空", title, "CAFÉ"]
        precondition(YouTubeCatalog.suggestions(json) == expected)
        precondition(YouTubeCatalog.suggestions(Data(callback.utf8)) == expected)
        let many = (0 ..< 30).map { "Hint \($0)" }
        let options = try JSONSerialization.data(withJSONObject: ["a", many] as [Any])
        precondition(YouTubeCatalog.suggestions(options) == Array(many.prefix(10)))
        let latin1 = "[\"c\",[\"café\"]]".data(using: .isoLatin1)!
        precondition(YouTubeCatalog.suggestions(latin1) == ["café"])
        for broken in ["", "<html>Try later</html>", "callback([", "[]", "{}", "[1,2]", "[1,[null,{},[]]]"] {
            precondition(YouTubeCatalog.suggestions(Data(broken.utf8)).isEmpty)
        }
        let excessive = Data(repeating: 32, count: 256_000) + json
        precondition(YouTubeCatalog.suggestions(excessive).isEmpty)
    }

    private static func guardrails() async throws {
        let empty = try await YouTubeCatalog.search("  \n\t")
        let short = try await YouTubeCatalog.suggest("x")
        precondition(empty.videos.isEmpty && empty.continuation == nil && short.isEmpty)
        do {
            _ = try await YouTubeCatalog.related(to: "not a video ID")
            preconditionFailure("Accepted invalid video ID")
        } catch YouTube.LookupError.invalidVideo {}
        for document in ["null", "{\"error\":{\"code\":403}}", "var ytInitialData = {\"contents\":"] {
            precondition((try? YouTubeResults.parse(Data(document.utf8))) == nil)
        }
    }

    private static func live() async throws {
        let query = "space exploration"
        let page = try await YouTubeCatalog.search(query)
        try check(page, "search")
        guard let cursor = page.continuation else { throw YouTube.LookupError.invalidResponse }
        let next = try await YouTubeCatalog.search(query, continuation: cursor)
        try check(next, "search continuation")
        let firstIDs = Set(page.videos.map(\.id))
        guard next.continuation != cursor, next.videos.contains(where: { !firstIDs.contains($0.id) }) else {
            throw YouTube.LookupError.invalidResponse
        }
        let id = "jNQXAC9IVRw"
        let related = try await YouTubeCatalog.related(to: id)
        try check(related, "related")
        guard !related.videos.contains(where: { $0.id == id }) else { throw YouTube.LookupError.invalidResponse }
        let music = try await YouTubeCatalog.musicShowcase()
        try check(music, "music showcase")
    }

    private static func check(_ page: YouTubeResults, _ name: String) throws {
        print("Public \(name) returned \(page.videos.count) items.")
        let ids = Set(page.videos.map(\.id))
        guard !ids.isEmpty, ids.count == page.videos.count, ids.allSatisfy({ YouTube.videoID($0) == $0 }),
              page.videos.allSatisfy({ !$0.title.isEmpty && !$0.channel.isEmpty }) else {
            throw YouTube.LookupError.invalidResponse
        }
    }
}
