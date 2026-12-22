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
}
