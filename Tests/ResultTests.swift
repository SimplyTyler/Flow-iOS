import Foundation

@main
enum ResultTests {
    private typealias Node = [String: Any]
    private static let owner = "UC1234567890123456789012"
    private static let first = "1234567890a"
    private static let second = "abcdefghi_j"
    private static let third = "0abc4567-90"

    static func main() throws {
        try search()
        try mobileAndPaging()
        try home()
        try related()
        for value in ["<html>Sign in</html>", "var ytInitialData = {", "{}", "[1,2,3]"] {
            precondition((try? YouTubeResults.parse(Data(value.utf8))) == nil)
        }
        for path in CommandLine.arguments.dropFirst() {
            let page = try YouTubeResults.parse(Data(contentsOf: URL(fileURLWithPath: path)))
            let count = page.videos.filter { $0.isShort == true }.count
            print("Decoded \(page.videos.count) items including \(count) Shorts. More pages: \(page.continuation != nil)")
            precondition(!page.videos.isEmpty && Set(page.videos.map(\.id)).count == page.videos.count)
        }
        print("YouTube result parser tests passed")
    }

    private static func video(_ id: String) -> Node {
        ["videoId": id, "title": ["simpleText": "Episode"]]
    }

    private static func more(_ token: String) -> Node {
        ["continuationItemRenderer": ["continuationEndpoint": ["continuationCommand": ["token": token]]]]
    }

    private static func parse(_ object: Node, marker: String? = nil) throws -> YouTubeResults {
        let body = try JSONSerialization.data(withJSONObject: object)
        guard let marker else { return try YouTubeResults.parse(body) }
        let html = "<script>\(marker) = \(String(decoding: body, as: UTF8.self)); unrelated({});</script>"
        return try YouTubeResults.parse(Data(html.utf8))
    }

    private static func search() throws {
        let run: Node = ["text": "Public channel", "navigationEndpoint": ["browseEndpoint": ["browseId": owner]]]
        let title = "Space } and \"stars\" { \\ 🌎"
        let card: Node = [
            "videoId": first, "title": ["runs": [["text": title], ["text": " (HD)"]]],
            "ownerText": ["runs": [run]], "viewCountText": ["simpleText": "22 views"],
            "lengthText": ["simpleText": "4:40"], "publishedTimeText": ["simpleText": "2 days ago"],
            "badges": [["metadataBadgeRenderer": ["label": "CC"]]]
        ]
        let reel: Node = [
            "onTap": ["innertubeCommand": ["reelWatchEndpoint": ["videoId": second]]],
            "overlayMetadata": ["primaryText": ["content": "Launch"], "secondaryText": ["content": "4K views"]]
        ]
        let entries: [Node] = [
            ["didYouMeanRenderer": ["correctedQuery": ["runs": [["text": "Moon "], ["text": "landing"]]]]],
            ["videoRenderer": card],
            ["adSlotRenderer": ["videoRenderer": video(third)]],
            ["lockupViewModel": ["contentType": "LOCKUP_CONTENT_TYPE_PLAYLIST", "contentId": third,
                                  "metadata": ["lockupMetadataViewModel": ["title": ["content": "Mix"]]]]],
            ["gridShelfViewModel": ["contents": [["shortsLockupViewModel": reel], more("shelf")]]],
            ["videoRenderer": video(first)], ["videoRenderer": video("bad!")], ["videoRenderer": ["videoId": third]]
        ]
        let feed: [Node] = [["itemSectionRenderer": ["contents": entries]], more("page 2")]
        let search: Node = ["primaryContents": ["sectionListRenderer": ["contents": feed]],
                            "secondaryContents": ["videoRenderer": video(third)]]
        let page = try parse(["contents": ["twoColumnSearchResultsRenderer": search]], marker: "var ytInitialData")
        precondition(page.videos.map(\.id) == [first, second])
        precondition(page.videos[0].title == title + " (HD)" && page.videos[0].channel == "Public channel")
        precondition(page.videos[0].channelID == owner && page.videos[1].isShort == true)
        precondition(page.details[first]?.duration == "4:40" && page.details[first]?.captions == true)
        precondition(page.details[first]?.published == "2 days ago" && page.details[second]?.views == "4K views")
        precondition(page.continuation == "page 2" && page.correction == "Moon landing" && !page.ageGated)
    }

    private static func mobileAndPaging() throws {
        let horizontal: Node = ["horizontalListRenderer": ["items": [["compactVideoRenderer": video(first)]]]]
        let vertical: Node = ["verticalListRenderer": ["items": [["gridVideoRenderer": video(second)]]]]
        let contents: [Node] = [
            ["shelfRenderer": ["content": horizontal]], ["shelfRenderer": ["content": vertical]],
            ["videoWithContextRenderer": video(third)]
        ]
        let page = try parse(["contents": ["sectionListRenderer": ["contents": contents]]],
                             marker: #"window["ytInitialData"]"#)
        precondition(page.videos.map(\.id) == [first, second, third])
        let action: Node = ["appendContinuationItemsAction": ["continuationItems": contents + [more("next")]]]
        let next = try parse(["onResponseReceivedCommands": [action]])
        precondition(next.videos == page.videos && next.continuation == "next")
        let signIn: Node = ["buttonRenderer": ["navigationEndpoint": ["signInEndpoint": [:] as Node]]]
        let promo: Node = ["backgroundPromoRenderer": ["ctaButton": signIn]]
        let age = try parse(["contents": ["sectionListRenderer": ["contents": [promo]]]])
        precondition(age.videos.isEmpty && age.ageGated)
    }

    private static func home() throws {
        let command: Node = ["onTap": ["innertubeCommand": ["browseEndpoint": ["browseId": owner]]]]
        let artist: Node = ["text": ["content": "Artist", "commandRuns": [command]]]
        let rows: [Node] = [["metadataParts": [artist]], ["metadataParts": [["text": ["content": "345 watching"]]]]]
        let metadata: Node = ["title": ["content": "Concert"], "metadata": ["contentMetadataViewModel": ["metadataRows": rows]]]
        let lockup: Node = ["contentType": "LOCKUP_CONTENT_TYPE_VIDEO", "contentId": second,
                            "metadata": ["lockupMetadataViewModel": metadata]]
        let rich: Node = ["richItemRenderer": ["content": ["lockupViewModel": lockup]]]
        let tabs: [Node] = [
            ["tabRenderer": ["content": ["videoRenderer": video(first)]]],
            ["tabRenderer": ["selected": true, "content": ["richGridRenderer": ["contents": [rich, more("more")]]]]]
        ]
        let page = try parse(["contents": ["twoColumnBrowseResultsRenderer": ["tabs": tabs]]])
        precondition(page.videos.map(\.id) == [second] && page.videos.first?.channelID == owner)
        precondition(page.details[second]?.live == true && page.continuation == "more")
    }

    private static func related() throws {
        let tap: Node = ["innertubeCommand": ["browseEndpoint": ["browseId": owner]]]
        let avatar: Node = ["rendererContext": ["commandContext": ["onTap": tap]]]
        let stats: [Node] = [["text": ["content": "74K"]], ["text": ["content": "3h ago"]]]
        let rows: [Node] = [["metadataParts": [["text": ["content": "Band"]]]], ["metadataParts": stats]]
        let metadata: Node = [
            "title": ["content": "Track"], "image": ["decoratedAvatarViewModel": avatar],
            "metadata": ["contentMetadataViewModel": ["metadataRows": rows]]
        ]
        let stamp: Node = ["thumbnailBadgeViewModel": ["text": "14:40"]]
        let overlay: Node = ["thumbnailBottomOverlayViewModel": ["badges": [stamp]]]
        let lockup: Node = [
            "contentType": "LOCKUP_CONTENT_TYPE_VIDEO", "contentId": first,
            "metadata": ["lockupMetadataViewModel": metadata],
            "contentImage": ["thumbnailViewModel": ["overlays": [overlay]]]
        ]
        let items: [Node] = [["lockupViewModel": lockup], more("related")]
        let watch: Node = ["secondaryResults": ["secondaryResults": ["results": items]],
                           "results": ["videoRenderer": video(second)]]
        let page = try parse(["contents": ["twoColumnWatchNextResults": watch]])
        precondition(page.videos.map(\.id) == [first] && page.videos.first?.channel == "Band")
        precondition(page.videos.first?.channelID == owner && page.details[first]?.duration == "14:40")
        precondition(page.details[first]?.views == "74K" && page.details[first]?.published == "3h ago")
        precondition(page.continuation == "related")
    }
}
