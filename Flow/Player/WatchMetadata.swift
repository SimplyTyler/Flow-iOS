// SPDX-License-Identifier: GPL-3.0-only
// Swift adaptation of Flow Android Client's VideoCommentsPage.kt and CommentsParsing.kt.
// © Flow | A-EDev and contributors. Only public watch metadata is requested.
import Foundation

private typealias WatchObject = [String: Any]

private extension Dictionary where Key == String, Value == Any {
    func object(_ keys: String...) -> WatchObject {
        var value = self
        for key in keys {
            guard let child = value[key] as? WatchObject else { return [:] }
            value = child
        }
        return value
    }

    func array(_ key: String) -> [WatchObject] { self[key] as? [WatchObject] ?? [] }

    func label(_ key: String) -> String? {
        let node = object(key)
        let raw = self[key] as? String ?? node["simpleText"] as? String ?? node["content"] as? String
        let value = raw ?? node.array("runs").compactMap { $0["text"] as? String }.joined()
        return value.isEmpty ? nil : value
    }

    func imageURL(_ key: String) -> URL? {
        guard let value = self[key] as? String,
              let url = URL(string: value.hasPrefix("//") ? "https:" + value : value),
              url.scheme == "https", url.user == nil, url.password == nil,
              let host = url.host?.lowercased(),
              host == "yt3.ggpht.com" || host.hasSuffix(".googleusercontent.com") ||
              host.hasSuffix(".ytimg.com") else { return nil }
        return url
    }

    var pageToken: String? {
        object("continuationItemRenderer", "continuationEndpoint", "continuationCommand").label("token")
    }
}

private func watchJSON(_ data: Data) throws -> WatchObject {
    guard data.count <= 24 * 1024 * 1024,
          let root = try JSONSerialization.jsonObject(with: data) as? WatchObject else {
        throw YouTube.LookupError.invalidResponse
    }
    return root
}

struct WatchMetadata: Sendable {
    let videoID: String
    var views: String?
    var date: String?
    var posted: String?
    var likes: String?
    var subscribers: String?
    var channelID: String?
    var channel: String?
    var avatar: URL?
    var description: String?
    var mediaLinks = [URL]()
    var commentsToken: String?
    var commentsOff = false
    var related = [Video]()

    // Visible description text only. Discovering a link never contacts its host
    // and does not imply the uploader grants permission to download it.
    static func mediaLinks(in text: String) -> [URL] {
        let sample = String(text.prefix(12_000))
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        let matches = detector.matches(in: sample, range: NSRange(sample.startIndex..., in: sample))
        var links = [URL]()
        for match in matches {
            guard let url = match.url, let host = url.host, host.contains("."), !host.hasSuffix(".local"),
                  !host.allSatisfy({ $0.isNumber || $0 == "." }),
                  url.fragment == nil, !links.contains(url),
                  (try? MediaAsset(source: url, title: "", videoID: nil)) != nil else { continue }
            links.append(url)
            if links.count == 6 { break }
        }
        return links
    }

    static func load(_ id: String) async throws -> WatchMetadata {
        guard YouTube.videoID(id) == id else { throw YouTube.LookupError.invalidVideo }
        let data = try await YouTubeCatalog.watchData(["videoId": id])
        return try parse(data, id: id)
    }

    static func parse(_ data: Data, id: String) throws -> WatchMetadata {
        let root = try watchJSON(data)
        var result = WatchMetadata(videoID: id)
        let primary = root.object("contents", "twoColumnWatchNextResults", "results", "results")
        for item in primary.array("contents") {
            if let info = item["videoPrimaryInfoRenderer"] as? WatchObject {
                let views = info.object("viewCount", "videoViewCountRenderer")
                result.views = views.label("shortViewCount") ?? views.label("viewCount")
                result.date = info.label("dateText")
                result.posted = info.label("relativeDateText") ?? result.date
                for button in info.object("videoActions", "menuRenderer").array("topLevelButtons") {
                    let toggle = button.object("segmentedLikeDislikeButtonViewModel", "likeButtonViewModel",
                                               "likeButtonViewModel", "toggleButtonViewModel", "toggleButtonViewModel")
                    if let likes = toggle.object("defaultButtonViewModel", "buttonViewModel").label("title") {
                        result.likes = likes
                    }
                }
            }
            if let info = item["videoSecondaryInfoRenderer"] as? WatchObject {
                let owner = info.object("owner", "videoOwnerRenderer")
                result.channel = owner.label("title")
                if let channel = owner.object("navigationEndpoint", "browseEndpoint").label("browseId"),
                   channel.hasPrefix("UC"), YouTube.channelID(channel) == channel {
                    result.channelID = channel
                }
                result.subscribers = owner.label("subscriberCountText")
                result.avatar = owner.object("thumbnail").array("thumbnails").last?.imageURL("url")
                result.description = info.label("attributedDescription") ?? info.label("description")
                if let text = result.description { result.mediaLinks = mediaLinks(in: text) }
            }
            let section = item.object("itemSectionRenderer")
            if section.label("sectionIdentifier") == "comment-item-section" {
                let entries = section.array("contents")
                result.commentsToken = entries.compactMap { $0.pageToken }.first
                result.commentsOff = result.commentsToken == nil && entries.contains { $0["messageRenderer"] != nil }
            }
        }
        result.related = (try? YouTubeResults.parse(data))?.videos.filter { $0.id != id } ?? []
        return result
    }
}

struct FlowComment: Identifiable, Sendable {
    let id: String
    let author: String
    let avatar: URL?
    let text: String
    let published: String?
    let likes: String?
    let replies: String?
    let replyToken: String?
    let pinned: String?
}

struct CommentPage: Sendable {
    struct Sort: Identifiable, Sendable {
        let id: String
        let title: String
        let selected: Bool
    }
    var entries = [FlowComment]()
    var sorts = [Sort]()
    var count: String?
    var next: String?

    static func load(_ token: String) async throws -> CommentPage {
        guard !token.isEmpty, token.utf8.count < 32_768 else { throw YouTube.LookupError.invalidResponse }
        let data = try await YouTubeCatalog.watchData(["continuation": token])
        var page = try parse(data)
        if page.next == token { page.next = nil }
        return page
    }

    static func parse(_ data: Data) throws -> CommentPage {
        let root = try watchJSON(data)
        var page = CommentPage()
        var comments = [String: WatchObject]()
        var seen = Set<String>()
        for mutation in root.object("frameworkUpdates", "entityBatchUpdate").array("mutations") {
            let comment = mutation.object("payload", "commentEntityPayload")
            if let key = comment.label("key") ?? mutation.label("entityKey") { comments[key] = comment }
        }
        // Respect rendered thread order. Mutation order may include unrelated entities.
        let commands = root.array("onResponseReceivedEndpoints") + root.array("onResponseReceivedActions")
        guard !commands.isEmpty else { throw YouTube.LookupError.invalidResponse }
        for command in commands {
            let entries = command.object("reloadContinuationItemsCommand").array("continuationItems")
                + command.object("appendContinuationItemsAction").array("continuationItems")
            for item in entries {
                if let token = item.pageToken { page.next = token; continue }
                if let header = item["commentsHeaderRenderer"] as? WatchObject {
                    page.count = header.label("commentsCount") ?? header.label("countText")
                    for entry in header.object("sortMenu", "sortFilterSubMenuRenderer").array("subMenuItems") {
                        if let token = entry.object("serviceEndpoint", "continuationCommand").label("token"),
                           let title = entry.label("title") {
                            page.sorts.append(Sort(id: token, title: title, selected: entry["selected"] as? Bool == true))
                        }
                    }
                    continue
                }
                let thread = item["commentThreadRenderer"] as? WatchObject ?? item
                let container = thread.object("commentViewModel")
                let model = container["commentViewModel"] as? WatchObject ?? container
                guard let key = model.label("commentKey"), let entity = comments[key] else { continue }
                let properties = entity.object("properties")
                guard let id = properties.label("commentId"), let text = properties.label("content"),
                      seen.insert(id).inserted else { continue }
                let author = entity.object("author")
                let toolbar = entity.object("toolbar")
                let replies = thread.object("replies", "commentRepliesRenderer").array("contents")
                page.entries.append(FlowComment(id: id, author: author.label("displayName") ?? "YouTube",
                    avatar: author.imageURL("avatarThumbnailUrl"), text: text, published: properties.label("publishedTime"),
                    likes: toolbar.label("likeCountNotliked"), replies: toolbar.label("replyCount"),
                    replyToken: replies.compactMap { $0.pageToken }.first, pinned: model.label("pinnedText")))
            }
        }
        return page
    }
}
