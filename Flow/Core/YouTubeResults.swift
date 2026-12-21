// SPDX-License-Identifier: GPL-3.0-only
// iOS adaptation of Flow Android Client's SearchPageParser, FeedItemParsers,
// ShelfParser and LockupItemParser. © 2025–2026 Flow | A-EDev and contributors.
// https://github.com/Flow-Tube/Flow/tree/e3c0725/app/src/main/java/io/github/aedev/flow/innertube/pages
import Foundation

struct YouTubeResults: Sendable {
    struct Detail: Sendable {
        var duration: String?
        var views: String?
        var published: String?
        var captions = false
        var live = false
    }

    var videos = [Video]()
    var continuation: String?
    var correction: String?
    var details = [String: Detail]()
    var ageGated = false

    static func parse(_ data: Data) throws -> YouTubeResults {
        guard !data.isEmpty, data.count <= 32 * 1024 * 1024 else { throw YouTube.LookupError.invalidResponse }
        let json = try metadataJSON(data)
        guard let root = try? JSONSerialization.jsonObject(with: json) as? ResultNode else {
            throw YouTube.LookupError.invalidResponse
        }
        var reader = ResultReader()
        return try reader.read(root)
    }

    // The public search page includes a JSON object in a script. Read that
    // literal only. Quoted braces and escape sequences can occur in titles.
    private static func metadataJSON(_ data: Data) throws -> Data {
        if data.first(where: { $0 > 32 }) == 123 { return data }
        guard let html = String(data: data, encoding: .utf8),
              let marker = html.range(
                of: #"(?:\bytInitialData|window\s*\[\s*["']ytInitialData["']\s*\])\s*=\s*(?=\{)"#,
                options: .regularExpression
              ) else { throw YouTube.LookupError.invalidResponse }
        let bytes = html[marker.upperBound...].utf8
        var depth = 0, quoted = false, escaped = false
        for index in bytes.indices {
            let byte = bytes[index]
            if quoted {
                if escaped { escaped = false }
                else if byte == 92 { escaped = true }
                else if byte == 34 { quoted = false }
            } else if byte == 34 {
                quoted = true
            } else if byte == 123 {
                depth += 1
            } else if byte == 125 {
                depth -= 1
                if depth == 0 { return Data(bytes[...index]) }
            }
        }
        throw YouTube.LookupError.invalidResponse
    }
}

private typealias ResultNode = [String: Any]

private extension Dictionary where Key == String, Value == Any {
    func node(_ keys: String...) -> ResultNode {
        var child = self
        for key in keys {
            guard let next = child[key] as? ResultNode else { return [:] }
            child = next
        }
        return child
    }

    func rows(_ key: String) -> [ResultNode] {
        (self[key] as? [Any])?.compactMap { $0 as? ResultNode } ?? []
    }

    func string(_ key: String) -> String? {
        guard let value = (self[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return nil }
        return value
    }

    func text(_ field: String) -> String? {
        if let value = string(field) { return value }
        let label = node(field)
        if let value = label.string("simpleText") ?? label.string("content") { return value }
        let joined = label.rows("runs").compactMap { $0["text"] as? String }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
    }

    var channelID: String? {
        let endpoint = node("browseEndpoint")
        guard let id = endpoint.string("browseId"), id.hasPrefix("UC"), YouTube.channelID(id) == id else { return nil }
        return id
    }
}

private struct ResultReader {
    private var page = YouTubeResults()
    private var seen = Set<String>()

    mutating func read(_ root: ResultNode) throws -> YouTubeResults {
        let contents = root.node("contents")
        if let search = contents["twoColumnSearchResultsRenderer"] as? ResultNode {
            visit(search.node("primaryContents"))
        } else if let watch = contents["twoColumnWatchNextResults"] as? ResultNode {
            // The primary column describes the video already playing.
            for recommendation in watch.node("secondaryResults", "secondaryResults").rows("results") {
                visit(recommendation)
            }
        } else if let browse = (contents["twoColumnBrowseResultsRenderer"]
                    ?? contents["singleColumnBrowseResultsRenderer"]) as? ResultNode {
            let tabs = browse.rows("tabs").map { $0.node("tabRenderer") }
            let selected = tabs.first { $0["selected"] as? Bool == true } ?? tabs.first
            if let selected { visit(selected.node("content")) }
        } else if !contents.isEmpty {
            visit(contents)
        } else if root["onResponseReceivedCommands"] != nil || root["onResponseReceivedActions"] != nil {
            for command in root.rows("onResponseReceivedCommands") + root.rows("onResponseReceivedActions") {
                for key in ["appendContinuationItemsAction", "reloadContinuationItemsCommand"] {
                    for item in command.node(key).rows("continuationItems") { visit(item) }
                }
            }
        } else if let continuation = root["continuationContents"] as? ResultNode {
            for key in ["sectionListContinuation", "itemSectionContinuation", "richGridContinuation"] {
                for item in continuation.node(key).rows("contents") { visit(item) }
            }
        } else {
            throw YouTube.LookupError.invalidResponse
        }
        return page
    }

    // As in Flow, walk only known result containers. A recursive search for
    // videoId would include ads, menus, secondary panels and playlist previews.
    private mutating func visit(_ entry: ResultNode, depth: Int = 0, shelf: Bool = false) {
        guard depth <= 16, page.videos.count < 500 else { return }
        if let promo = entry["backgroundPromoRenderer"] as? ResultNode {
            if promo.node("ctaButton", "buttonRenderer", "navigationEndpoint")["signInEndpoint"] != nil {
                page.ageGated = true
            }
            return
        }
        if let next = entry["continuationItemRenderer"] as? ResultNode {
            if !shelf, let token = next.node("continuationEndpoint", "continuationCommand").string("token") {
                page.continuation = token
            }
            return
        }
        if let correction = (entry["showingResultsForRenderer"] ?? entry["didYouMeanRenderer"]) as? ResultNode {
            if page.correction == nil {
                page.correction = correction.node("correctedQueryEndpoint", "searchEndpoint").string("query")
                    ?? correction.text("correctedQuery")
            }
            return
        }
        for key in ["videoRenderer", "gridVideoRenderer", "compactVideoRenderer", "videoWithContextRenderer",
                    "playlistVideoRenderer", "reelItemRenderer", "shortsLockupViewModel", "lockupViewModel"] {
            if let card = entry[key] as? ResultNode {
                add(card, kind: key)
                return
            }
        }
        for key in ["richItemRenderer", "richSectionRenderer", "shelfRenderer"] {
            if let holder = entry[key] as? ResultNode {
                visit(holder.node("content"), depth: depth + 1, shelf: shelf || key != "richItemRenderer")
                return
            }
        }
        let lists = ["sectionListRenderer", "itemSectionRenderer", "richGridRenderer", "gridRenderer"]
        let shelves = ["richShelfRenderer", "reelShelfRenderer", "gridShelfViewModel", "horizontalListRenderer",
                       "verticalListRenderer", "expandedShelfContentsRenderer"]
        for key in lists + shelves {
            if let list = entry[key] as? ResultNode {
                let children = list.rows(list["contents"] == nil ? "items" : "contents")
                for child in children { visit(child, depth: depth + 1, shelf: shelf || shelves.contains(key)) }
                return
            }
        }
    }

    private mutating func add(_ card: ResultNode, kind: String) {
        let type = card.string("contentType")
        if kind == "lockupViewModel", let type,
           !["LOCKUP_CONTENT_TYPE_VIDEO", "LOCKUP_CONTENT_TYPE_SHORTS"].contains(type) { return }
        let lockup = card.node("metadata", "lockupMetadataViewModel")
        let overlay = card.node("overlayMetadata")
        let reel = card.node("onTap", "innertubeCommand", "reelWatchEndpoint")
        let endpoint = card.node("navigationEndpoint")
        let rawID = card.string("videoId") ?? card.string("contentId") ?? reel.string("videoId")
        let name = card.text("title") ?? card.text("headline") ?? lockup.text("title") ?? overlay.text("primaryText")
        guard let id = rawID, id.utf8.count == 11, YouTube.videoID(id) == id,
              let title = name, seen.insert(id).inserted else { return }

        let rows = lockup.node("metadata", "contentMetadataViewModel").rows("metadataRows")
        let parts = rows.flatMap { $0.rows("metadataParts") }
        let author = byline(card, lockup: lockup, parts: parts)
        let labels = parts.compactMap { $0.text("text") }.filter { $0 != author.name }
        let second = overlay.node("secondRow").rows("metadataParts").first?.text("text")
        let shortStats = second?.components(separatedBy: " · ") ?? []
        let videoViews = card.text("viewCountText") ?? card.text("shortViewCountText")
        let shortViews = overlay.text("secondaryText") ?? shortStats.first
        let views = videoViews ?? shortViews ?? labels.first
        let published = card.text("publishedTimeText") ?? shortStats.dropFirst().first ?? labels.dropFirst().first
        let badges = card.rows("badges").map { $0.node("metadataBadgeRenderer") }
        let times = card.rows("thumbnailOverlays").map { $0.node("thumbnailOverlayTimeStatusRenderer") }
        let decorations = card.node("contentImage", "thumbnailViewModel").rows("overlays")
        let badgeItems = decorations.flatMap { decoration in
            decoration.node("thumbnailOverlayBadgeViewModel").rows("thumbnailBadges")
                + decoration.node("thumbnailBottomOverlayViewModel").rows("badges")
        }
        let stamps = badgeItems.compactMap { $0.node("thumbnailBadgeViewModel").string("text") }
        let styles = (badges + times).compactMap { $0.string("style") }
        let short = kind == "reelItemRenderer" || kind == "shortsLockupViewModel"
            || type == "LOCKUP_CONTENT_TYPE_SHORTS" || endpoint["reelWatchEndpoint"] != nil || styles.contains("SHORTS")
        let live = styles.contains("LIVE") || styles.contains("BADGE_STYLE_TYPE_LIVE_NOW")
            || stamps.contains("LIVE") || views?.localizedCaseInsensitiveContains("watching") == true
        let rowBadges = rows.flatMap { $0.rows("badges") }
        let captions = badges.contains { $0.string("label") == "CC" || $0.node("icon").string("iconType") == "CC" }
            || rowBadges.contains { $0.node("badgeViewModel").string("badgeText") == "CC" }
        let clocks = times.compactMap { $0.text("text") } + stamps
        let duration = card.text("lengthText") ?? clocks.first { $0.contains(":") }
        let fallback = short ? "YouTube Shorts" : "YouTube"
        var video = Video(id: id, title: title, channel: author.name ?? fallback,
                          channelID: author.id, isShort: short ? true : nil)
        let channel = card.node("channelThumbnailSupportedRenderers", "channelThumbnailWithLinkRenderer",
                                "thumbnail").rows("thumbnails")
        let avatar = lockup.node("image", "decoratedAvatarViewModel", "avatar", "avatarViewModel", "image").rows("sources")
        let icon = (channel + avatar + card.node("channelThumbnail").rows("thumbnails")).last
        video.avatarURL = Video.avatar(icon?.string("url"))
        let detail = YouTubeResults.Detail(duration: live ? nil : duration, views: views,
                                           published: published, captions: captions, live: live)
        video.apply(detail)
        page.details[id] = detail
        page.videos.append(video)
    }

    private func byline(_ card: ResultNode, lockup: ResultNode, parts: [ResultNode]) -> (name: String?, id: String?) {
        var name: String?
        for field in ["ownerText", "shortBylineText", "longBylineText", "channelName"] {
            name = name ?? card.text(field)
            for run in card.node(field).rows("runs") {
                if let id = run.node("navigationEndpoint").channelID { return (name, id) }
            }
        }
        for part in parts {
            for run in part.node("text").rows("commandRuns") {
                if let id = run.node("onTap", "innertubeCommand").channelID { return (part.text("text"), id) }
            }
        }
        let avatar = lockup.node("image", "decoratedAvatarViewModel", "rendererContext", "commandContext",
                                "onTap", "innertubeCommand")
        let icon = card.node("channelThumbnailSupportedRenderers", "channelThumbnailWithLinkRenderer", "navigationEndpoint")
        if name == nil, parts.count >= 3 || avatar.channelID != nil { name = parts.first?.text("text") }
        return (name, avatar.channelID ?? icon.channelID)
    }
}
