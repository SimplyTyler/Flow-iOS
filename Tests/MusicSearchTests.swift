import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@main
enum MusicSearchTests {
    typealias Object = [String: Any]

    static func main() async throws {
        try testRequests()
        try testResults()
        if CommandLine.arguments.contains("--live") {
            // Explicit opt-in so a network outage cannot prevent offline builds.
            for kind in YouTubeMusicSearch.Kind.allCases {
                let first = try await YouTubeMusicSearch.search("Miles Davis", kind: kind)
                guard let token = first.continuation, !first.videos.isEmpty else { fatalError("Expected a paged music result") }
                let next = try await YouTubeMusicSearch.search("Miles Davis", kind: kind, continuation: token)
                let seen = Set(first.videos.map(\.id))
                precondition(next.videos.contains { !seen.contains($0.id) })
                print("YouTube Music \(kind): \(first.videos.count) results and \(next.videos.count) on the next page")
            }
        }
        print("YouTube Music search tests passed.")
    }

    static func testRequests() throws {
        let version = "1.20261122.17.00"
        let worker = #"{"INNERTUBE_CLIENT_NAME":"WEB_REMIX","INNERTUBE_CONTEXT_CLIENT_VERSION":"1.20261122.17.00"}"#
        precondition(YouTubeMusicSearch.parseVersion(worker) == version)
        precondition(YouTubeMusicSearch.parseVersion(worker.replacingOccurrences(of: "WEB_REMIX", with: "WEB")) == nil)
        precondition(YouTubeMusicSearch.parseVersion("client.version=1.20261122.17.00") == version)
        precondition(YouTubeMusicSearch.parseVersion("no data") == nil)

        let query = "Björk + 坂本龍一 & Friends"
        let songs = try YouTubeMusicSearch.makeRequest(query, kind: .songs, continuation: nil, version: version)
        let videos = try YouTubeMusicSearch.makeRequest(query, kind: .videos, continuation: nil, version: version)
        precondition(songs.url?.host == "music.youtube.com" && songs.httpMethod == "POST")
        precondition(songs.url?.absoluteString.contains("key=") == false)
        precondition(songs.value(forHTTPHeaderField: "Authorization") == nil)
        let body = try JSONSerialization.jsonObject(with: songs.httpBody!) as! Object
        let other = try JSONSerialization.jsonObject(with: videos.httpBody!) as! Object
        precondition(body["query"] as? String == query)
        precondition(body["params"] as? String == "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D")
        precondition(other["params"] as? String == "EgWKAQIQAWoKEAkQChAFEAMQBA%3D%3D")

        let token = "test+query&tail%3D=="
        let next = try YouTubeMusicSearch.makeRequest(query, kind: .songs, continuation: token, version: version)
        let values = URLComponents(url: next.url!, resolvingAgainstBaseURL: false)!.queryItems!
        precondition(values.first { $0.name == "ctoken" }?.value == token)
        precondition(values.first { $0.name == "continuation" }?.value == token)
        precondition(next.url!.absoluteString.contains("%2B"))
        let nextBody = try JSONSerialization.jsonObject(with: next.httpBody!) as! Object
        precondition(nextBody["query"] == nil && nextBody["params"] == nil)
    }

    static func testResults() throws {
        let firstID = "abc-123_456", secondID = "def-123_456", thirdID = "ghi-123_456"
        let channelID = "UC1111111111111111111111"
        let artist: Object = ["text": "Artist", "navigationEndpoint": ["browseEndpoint": ["browseId": channelID]]]
        let meta: [Object] = [artist, ["text": " & "], ["text": "Guest"], ["text": " • "],
                              ["text": "12K views"], ["text": " • "], ["text": "1:32:10"]]
        func column(_ runs: [Object]) -> Object {
            ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": runs]]]
        }
        func song(_ fields: Object) -> Object {
            var row = fields
            row["flexColumns"] = [column([["text": "Echoes"]]), column(meta)]
            return ["musicResponsiveListItemRenderer": row]
        }
        let normal = song(["playlistItemData": ["videoId": firstID]])
        let play: Object = ["playNavigationEndpoint": ["watchEndpoint": ["videoId": secondID]]]
        let overlay: Object = ["musicItemThumbnailOverlayRenderer": ["content": ["musicPlayButtonRenderer": play]]]
        let reduced = song(["overlay": overlay])
        let direct = song(["navigationEndpoint": ["watchEndpoint": ["videoId": thirdID]]])
        let album = song(["overlay": overlay, "navigationEndpoint": ["browseEndpoint": ["browseId": "MPREalbum"]]])
        let invalid = song(["playlistItemData": ["videoId": "invalid"]])
        let items: [Object] = [normal, normal, album, invalid, reduced, direct, ["adSlotRenderer": [:] as Object]]
        let shelf: Object = ["contents": items, "continuations": [["nextContinuationData": ["continuation": "next"]]]]
        let sections: [Object] = [["messageRenderer": [:] as Object], ["musicShelfRenderer": shelf], ["messageRenderer": [:] as Object]]
        let tabs: [Object] = [["tabRenderer": ["content": ["sectionListRenderer": ["contents": sections]]]]]
        let page: Object = ["contents": ["tabbedSearchResultsRenderer": ["tabs": tabs]]]
        let more: Object = ["continuationContents": ["musicShelfContinuation": shelf]]
        for value in [page, more] {
            let result = try YouTubeMusicSearch.parse(JSONSerialization.data(withJSONObject: value))
            precondition(result.videos.map(\.id) == [firstID, secondID, thirdID])
            precondition(result.videos[0].title == "Echoes")
            precondition(result.videos[0].channel == "Artist & Guest")
            precondition(result.videos[0].channelID == channelID)
            precondition(result.details[firstID]?.duration == "1:32:10")
            precondition(result.details[firstID]?.views == "12K views")
            precondition(result.continuation == "next")
        }
        precondition((try? YouTubeMusicSearch.parse(Data("{}".utf8))) == nil)
        precondition((try? YouTubeMusicSearch.parse(Data("<html/>".utf8))) == nil)
    }
}
