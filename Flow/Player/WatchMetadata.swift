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

/// Mirrors the public rich-text links in Flow's CommentsParsing.kt. Only read
/// the displayed description. A link is a candidate, never permission to play,
/// contact its host or save a copy.
private enum DescriptionLinks {
    private static let redirectHosts = ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com"]

    private static func candidate(_ raw: String, allowRedirect: Bool = true) -> URL? {
        guard raw.utf8.count <= 4096, !raw.contains("\\"),
              raw.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil else { return nil }
        let address: String
        if allowRedirect && raw.hasPrefix("/redirect?") { address = "https://www.youtube.com" + raw }
        else if allowRedirect, redirectHosts.contains(where: { raw.hasPrefix($0 + "/redirect?") }) {
            address = "https://" + raw
        } else if allowRedirect, redirectHosts.contains(where: { raw.hasPrefix("//" + $0 + "/redirect?") }) {
            address = "https:" + raw
        }
        else { address = raw }
        guard address.lowercased().hasPrefix("https://"),
              let parts = URLComponents(string: address), let host = parts.host?.lowercased(),
              parts.user == nil, parts.password == nil, parts.fragment == nil else { return nil }
        let authority = address.dropFirst(8).prefix { !"/?#".contains($0) }.lowercased()
        guard authority == host || authority == host + ":443" else { return nil }

        // Decode only a single explicit YouTube outbound link. Preserve query
        // parameters belonging to the destination and ignore the wrapper fields.
        if allowRedirect, redirectHosts.contains(host), parts.percentEncodedPath == "/redirect" {
            let targets = (parts.queryItems ?? []).filter { $0.name == "q" }
            guard targets.count == 1, let target = targets.first?.value else { return nil }
            return candidate(target, allowRedirect: false)
        }

        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, host.utf8.count <= 253, let suffix = labels.last,
              suffix.count >= 2, suffix.allSatisfy({ $0.isASCII && $0.isLetter }),
              !["localhost", "local", "internal", "lan", "onion", "arpa"].contains(String(suffix)),
              labels.allSatisfy({ label in
                  (1...63).contains(label.count) && !label.hasPrefix("-") && !label.hasSuffix("-")
                    && !label.hasPrefix("xn--")
                    && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
              }),
              !["youtube.com.", "youtube-nocookie.com.", "youtu.be.", "googlevideo.com.", "ytimg.com."].contains(where: {
                  host.hasPrefix($0) || host.contains("." + $0)
              }),
              let url = try? MediaAsset.link(address),
              (try? MediaAsset(source: url, title: "", videoID: nil)) != nil else { return nil }
        return url
    }

    static func read(_ text: String, attributed: WatchObject = [:], legacy: WatchObject = [:]) -> [URL] {
        let sample = String(text.prefix(12_000))
        let visible = sample as NSString
        var anchors = [NSRange]()
        var targets = [(offset: Int, raw: String)]()
        // Public anchor offsets count UTF-16 units. Never accept a boundary
        // inside a surrogate pair, even for NSString-backed JSON strings.
        func isBoundary(_ offset: Int) -> Bool {
            offset == visible.length || !(0xDC00...0xDFFF).contains(visible.character(at: offset))
        }
        func addAnchor(_ range: NSRange, _ command: WatchObject) {
            guard range.location >= 0, range.length > 0, range.location <= visible.length,
                  range.length <= visible.length - range.location,
                  isBoundary(range.location), isBoundary(range.location + range.length),
                  Range(range, in: sample) != nil,
                  !visible.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).isEmpty,
                  !anchors.contains(where: { NSIntersectionRange(range, $0).length > 0 }) else { return }
            // A printed URL may be truncated or point somewhere different.
            // Do not also treat the clickable label as a second destination.
            anchors.append(range)
            if let raw = command.object("urlEndpoint")["url"] as? String
                ?? command.object("commandMetadata", "webCommandMetadata")["url"] as? String {
                targets.append((range.location, raw))
            }
        }
        for run in attributed.array("commandRuns").prefix(256) {
            guard let start = run["startIndex"] as? Int, let length = run["length"] as? Int,
                  start >= 0, start < visible.length, length > 0, length <= visible.length - start else { continue }
            addAnchor(NSRange(location: start, length: length), run.object("onTap", "innertubeCommand"))
        }
        var offset = 0
        for run in legacy.array("runs").prefix(256) {
            guard let label = run["text"] as? String else { continue }
            let range = NSRange(location: offset, length: label.utf16.count)
            offset += range.length
            guard offset <= visible.length else { break }
            if let command = run["navigationEndpoint"] as? WatchObject,
               visible.substring(with: range) == label {
                addAnchor(range, command)
            }
        }
        // Match explicit HTTPS tokens in the original string. Natural-language
        // link detection may combine adjacent lines or include the clickable label.
        let pattern = #"(?i)(?:^|[\s(<\[{"])(https://[^\s<>"\u0000-\u001f]+)"#
        let detector = try? NSRegularExpression(pattern: pattern)
        let span = NSRange(location: 0, length: visible.length)
        for match in detector?.matches(in: sample, range: span) ?? [] {
            let range = match.range(at: 1)
            guard !anchors.contains(where: { NSIntersectionRange($0, range).length > 0 }) else { continue }
            let raw = visible.substring(with: range)
            let trailing = CharacterSet(charactersIn: ".,;!)]}")
            targets.append((range.location, raw.contains("?") ? raw : raw.trimmingCharacters(in: trailing)))
        }
        var links = [URL]()
        for item in targets.sorted(by: { $0.offset < $1.offset }) {
            guard let url = candidate(item.raw), !links.contains(url) else { continue }
            links.append(url)
            if links.count == 6 { break }
        }
        return links
    }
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

    static func mediaLinks(in text: String) -> [URL] {
        DescriptionLinks.read(text)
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
                if let text = info.label("attributedDescription") {
                    result.description = text
                    result.mediaLinks = DescriptionLinks.read(text, attributed: info.object("attributedDescription"))
                } else if let text = info.label("description") {
                    result.description = text
                    result.mediaLinks = DescriptionLinks.read(text, legacy: info.object("description"))
                }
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
