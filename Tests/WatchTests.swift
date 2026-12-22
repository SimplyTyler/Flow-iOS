import Foundation

@main
enum WatchTests {
    typealias Object = [String: Any]
    static func main() async throws {
        let info: Object = [
            "viewCount": ["videoViewCountRenderer": ["shortViewCount": ["simpleText": "2M views"]]],
            "relativeDateText": ["simpleText": "1 year ago"]
        ]
        let owner: Object = [
            "thumbnail": ["thumbnails": [["url": "https://untrusted.invalid/image"]]],
            "title": ["runs": [["text": "Example"]]]
        ]
        let secondary: Object = ["owner": ["videoOwnerRenderer": owner], "attributedDescription": ["content": "Demo"]]
        let token: Object = ["continuationItemRenderer": ["continuationEndpoint": ["continuationCommand": ["token": "test"]]]]
        let section: Object = ["sectionIdentifier": "comment-item-section", "contents": [token]]
        let elements: [Object] = [
            ["videoPrimaryInfoRenderer": info], ["videoSecondaryInfoRenderer": secondary], ["itemSectionRenderer": section]
        ]
        let root: Object = ["contents": ["twoColumnWatchNextResults": ["results": ["results": ["contents": elements]]]]]
        let meta = try WatchMetadata.parse(JSONSerialization.data(withJSONObject: root), id: "M7lc1UVf-VE")
        precondition(meta.channel == "Example" && meta.description == "Demo" && meta.avatar == nil)
        precondition(meta.posted == "1 year ago" && meta.views == "2M views" && meta.commentsToken == "test")
        let links = WatchMetadata.mediaLinks(in: """
            Stream https://media.example.com/episode/master.m3u8 or https://media.example.com/audio.m4a
            https://www.youtube.com/test.mp4 https://media.example.com/audio.m4a https://media.example.com/notes.pdf
            http://example.com/file.mp3 https://127.0.0.1/test.mp4
            """)
        precondition(links.map(\.lastPathComponent) == ["master.m3u8", "audio.m4a"])
        try testDescriptionMedia()
        let payload: Object = [
            "key": "one", "author": ["displayName": "Example", "avatarThumbnailUrl": "https://yt3.ggpht.com/avatar"],
            "properties": ["commentId": "ID", "content": ["content": "An example"]]
        ]
        let thread: Object = ["commentThreadRenderer": ["commentViewModel": ["commentViewModel": ["commentKey": "one"]]]]
        let updated: Object = ["payload": ["commentEntityPayload": payload]]
        let comments: Object = [
            "onResponseReceivedEndpoints": [["reloadContinuationItemsCommand": ["continuationItems": [thread, thread, token]]]],
            "frameworkUpdates": ["entityBatchUpdate": ["mutations": [updated]]]
        ]
        let page = try CommentPage.parse(JSONSerialization.data(withJSONObject: comments))
        precondition(page.entries.count == 1 && page.entries.first?.text == "An example" && page.next == "test")
        precondition(page.entries.first?.avatar?.host == "yt3.ggpht.com")
        let reply: Object = ["commentViewModel": ["commentKey": "one"]]
        let response: Object = [
            "onResponseReceivedEndpoints": [["appendContinuationItemsAction": ["continuationItems": [reply]]]],
            "frameworkUpdates": ["entityBatchUpdate": ["mutations": [updated]]]
        ]
        let replies = try CommentPage.parse(JSONSerialization.data(withJSONObject: response))
        precondition(replies.entries.first?.id == "ID" && replies.next == nil)
        if CommandLine.arguments.contains("--live") {
            let actual = try await WatchMetadata.load("M7lc1UVf-VE")
            precondition(actual.channel != nil && !actual.related.isEmpty)
            if let token = actual.commentsToken {
                let first = try await CommentPage.load(token)
                precondition(!first.entries.isEmpty)
                print("Live comments returned \(first.entries.count) threads.")
            }
        }
        print("Watch metadata and comment tests passed.")
    }

    private static func testDescriptionMedia() throws {
        func parse(_ secondary: Object) throws -> [URL] {
            let entries: [Object] = [["videoSecondaryInfoRenderer": secondary]]
            let root: Object = ["contents": ["twoColumnWatchNextResults": ["results": ["results": ["contents": entries]]]]]
            let data = try JSONSerialization.data(withJSONObject: root)
            return try WatchMetadata.parse(data, id: "M7lc1UVf-VE").mediaLinks
        }
        func endpoint(_ url: String) -> Object {
            ["urlEndpoint": ["url": url]]
        }
        func command(_ range: NSRange, _ target: Object) -> Object {
            ["startIndex": range.location, "length": range.length, "onTap": ["innertubeCommand": target]]
        }
        let audio = "https://media.example.com/full.m4a?track=1&part=2"
        let redirect = "/redirect?event=video_description&q=https%3A%2F%2Fmedia.example.com%2Ffull.m4a%3Ftrack%3D1%26part%3D2"
        let video = "https://video.example.org/clip.mp4"
        let hls = "https://media.example.com/master.m3u8"
        let label = "https://media.example.com/ful…"
        let content = "🎵 \(label)\nWatch here\n\(hls)\nMore"
        let visible = content as NSString
        let attributed: [Object] = [
            command(visible.range(of: "Watch here"), endpoint(video)),
            command(visible.range(of: label), endpoint("https://www.youtube.com" + redirect)),
            command(visible.range(of: "More"), endpoint(audio)),
            command(NSRange(location: visible.length + 1, length: 1), endpoint("https://hidden.example.com/hidden.mp4")),
            command(NSRange(location: 0, length: 1), endpoint("https://hidden.example.com/split-emoji.mp3"))
        ]
        let rich = try parse([
            "attributedDescription": ["content": content, "commandRuns": attributed],
            "description": ["runs": [["text": "https://stale.example.com/old.mp4"]]],
            "owner": ["navigationEndpoint": endpoint("https://unrelated.example.com/other.mp3")]
        ])
        precondition(rich.map(\.absoluteString) == [audio, video, hls], "Unexpected rich links \(String(describing: rich))")

        let legacy: [Object] = [
            ["text": "First track "], ["text": "Track 1", "navigationEndpoint": endpoint(redirect)],
            ["text": "\nClip", "navigationEndpoint": ["commandMetadata": ["webCommandMetadata": ["url": video]]]],
            ["text": "\nStream", "navigationEndpoint": endpoint(hls)],
            ["text": "\nReuse", "navigationEndpoint": endpoint(audio)],
            ["text": "  ", "navigationEndpoint": endpoint("https://hidden.example.com/secret.mp3")],
            ["text": "\nhttps://false.example.com/track.mp3", "navigationEndpoint": endpoint("https://example.com/notes.pdf")]
        ]
        let old = try parse(["description": ["runs": legacy]])
        precondition(old.map(\.absoluteString) == [audio, video, hls], "Unexpected old links \(String(describing: old))")
        let bareLink = command(NSRange(location: 0, length: 4), endpoint("youtube.com" + redirect))
        let malformed: Object = ["startIndex": 1, "length": Int.max, "onTap": ["innertubeCommand": endpoint(video)]]
        let bounded = try parse(["attributedDescription": ["content": "Song", "commandRuns": [malformed, bareLink]]])
        precondition(bounded.map(\.absoluteString) == [audio], "Unexpected bounded links \(String(describing: bounded))")

        let unsafe: [String] = [
            "http://media.example.org/test.mp4", "file://files.example.org/test.mp3", "//media.example.org/clip.mp4",
            "https://127.0.0.1/test.mp4", "https://[::1]/file.mp3", "https://localhost/track.m4a",
            "https://sub.localhost/file.mp3", "https://computer.LOCAL./file.mp3",
            "https://user:pass@media.example.org/clip.mp4", "https://media.example.org:8888/clip.mp4",
            "https://googlevideo.com/clip.mp4", "https://youtube.com.evil.example/clip.mp4",
            "https://youtube.com.evil.example" + redirect, "https://www.youtube.com/redirect?q=",
            "https://youtube.com" + redirect + "&q=" + video, "/redirect?q=http%3A%2F%2Fmedia.example.org%2Ftest.mp4",
            "/redirect?q=https%3A%2F%2Fwww.youtube.com%2Ftest.mp4",
            "/redirect?q=https%3A%2F%2F127.0.0.1%2Ftest.mp4", "https://media.example.org/index.html#clip.mp4"
        ]
        let badRuns: [Object] = unsafe.map { ["text": "Clip\n", "navigationEndpoint": endpoint($0)] }
        let rejected = try parse(["description": ["runs": badRuns]])
        precondition(rejected.isEmpty, "Unexpected unsafe links \(rejected)")
        let many = (0..<10).map { "https://media.example.org/\($0).mp3" }.joined(separator: "\n")
        precondition(WatchMetadata.mediaLinks(in: many).count == 6)
    }
}
