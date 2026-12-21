// SPDX-License-Identifier: GPL-3.0-only
// Port of Flow Android's ChartsPage, MoodAndGenres, BrowseResult and
// InnertubeMusicService.searchPlaylists. © Flow | A-EDev and contributors.
import Foundation

struct YouTubeCharts: Sendable {
    struct Item: Identifiable, Hashable, Codable, Sendable {
        let id: String
        let title: String
        let thumbnail: URL?
        var subtitle: String? = nil
        var moodParams: String? = nil
    }

    struct Page: Sendable {
        var collections = [Item]()
        var artists = [Item]()
        var songs = [Video]()
    }

    var countryName: String? = nil
    var playlists = [Item]()
    var artists = [Item]()

    static func load() async throws -> YouTubeCharts {
        let country = YouTubeCatalog.country
        let data = try await YouTubeMusicSearch.catalog(browseID: "FEmusic_charts",
                                                        params: "ggMGCgQIgAQ%3D", country: country)
        return try parseCharts(data, country: country)
    }

    static func moods() async throws -> [Item] {
        let data = try await YouTubeMusicSearch.catalog(browseID: "FEmusic_moods_and_genres")
        return try parseMoods(data)
    }

    static func searchArtists(_ query: String) async throws -> [Item] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        let data = try await YouTubeMusicSearch.catalog(query: text, params: "EgWKAQIgAWoKEAkQChAFEAMQBA%3D%3D")
        return try parsePage(data).artists
    }

    static func featured() async throws -> [Item] {
        let query = "curated music playlists \(Calendar(identifier: .gregorian).component(.year, from: Date()))"
        let data = try await YouTubeMusicSearch.catalog(query: query, params: "EgeKAQQoADgBagwQDhAKEAMQBRAJEAQ%3D")
        return Array(try parsePage(data).collections.prefix(10))
    }

    static func browse(_ item: Item) async throws -> Page {
        let id = item.moodParams == nil ? item.id : "FEmusic_moods_and_genres_category"
        let data = try await YouTubeMusicSearch.catalog(browseID: id, params: item.moodParams)
        return try parsePage(data)
    }

    private typealias Object = [String: Any]

    private static func node(_ object: Object, _ keys: String...) -> Object {
        keys.reduce(object) { $0[$1] as? Object ?? [:] }
    }

    private static func list(_ object: Object, _ key: String) -> [Object] {
        object[key] as? [Object] ?? []
    }

    private static func text(_ object: Object) -> String {
        list(object, "runs").compactMap { $0["text"] as? String }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func sections(_ data: Data) throws -> [Object] {
        guard data.count < 8_000_000,
              let root = try JSONSerialization.jsonObject(with: data) as? Object,
              let contents = root["contents"] as? Object,
              let renderer = (contents["singleColumnBrowseResultsRenderer"] ??
                              contents["twoColumnBrowseResultsRenderer"] ??
                              contents["tabbedSearchResultsRenderer"]) as? Object,
              let tab = list(renderer, "tabs").first else { throw YouTube.LookupError.invalidResponse }
        // On desktop WEB_REMIX the playlist songs are in the right column.
        return list(node(tab, "tabRenderer", "content", "sectionListRenderer"), "contents")
            + list(node(renderer, "secondaryContents", "sectionListRenderer"), "contents")
    }

    // Like ChartsPage.countryCodeFromFormItemKey, label the region only when
    // the chart menu advertises it. Unsupported selections fall back to global.
    private static func supportedRegion(_ shelf: Object, code: String) -> String? {
        guard code.count == 2, code.allSatisfy({ $0.isASCII && $0.isUppercase }) else { return nil }
        for header in list(shelf, "subheaders") {
            for button in list(node(header, "musicSideAlignedItemRenderer"), "startItems") {
                let menu = node(button, "musicSortFilterButtonRenderer", "menu", "musicMultiSelectMenuRenderer")
                for option in list(menu, "options") {
                    let item = node(option, "musicMultiSelectMenuItemRenderer")
                    guard let raw = item["formItemEntityKey"] as? String, raw.count < 1024,
                          let encoded = raw.removingPercentEncoding, let key = Data(base64Encoded: encoded),
                          String(decoding: key, as: UTF8.self).range(of: "country_menu_[0-9]+" + code,
                                                                   options: .regularExpression) != nil else { continue }
                    let name = text(node(item, "title"))
                    return name.isEmpty ? nil : name
                }
            }
        }
        return nil
    }

    static func parseCharts(_ data: Data, country: String) throws -> YouTubeCharts {
        let shelves = try sections(data)
        let name = shelves.lazy.compactMap { supportedRegion(node($0, "musicShelfRenderer"), code: country) }.first
        let page = parseRows(shelves)
        return YouTubeCharts(countryName: name, playlists: page.collections.filter { $0.id.hasPrefix("VL") },
                             artists: page.artists)
    }

    static func parseMoods(_ data: Data) throws -> [Item] {
        var seen = Set<String>()
        var result = [Item]()
        for section in try sections(data) {
            let grid = node(section, "gridRenderer")
            let group = text(node(grid, "header", "gridHeaderRenderer", "title"))
            for row in list(grid, "items") {
                let button = node(row, "musicNavigationButtonRenderer")
                let title = text(node(button, "buttonText"))
                let endpoint = node(button, "clickCommand", "browseEndpoint")
                guard endpoint["browseId"] as? String == "FEmusic_moods_and_genres_category",
                      let params = endpoint["params"] as? String, !params.isEmpty, params.utf8.count < 4096,
                      !title.isEmpty, seen.insert(title).inserted else { continue }
                result.append(Item(id: title, title: title, thumbnail: nil, subtitle: group, moodParams: params))
            }
        }
        return result
    }

    static func parsePage(_ data: Data) throws -> Page {
        parseRows(try sections(data))
    }

    private static func parseRows(_ sections: [Object]) -> Page {
        var result = Page()
        var seen = Set<String>()
        for section in sections {
            for key in ["musicCarouselShelfRenderer", "musicShelfRenderer", "musicPlaylistShelfRenderer", "gridRenderer"] {
                guard let shelf = section[key] as? Object else { continue }
                for entry in list(shelf, key == "gridRenderer" ? "items" : "contents") {
                    let row = node(entry, "musicResponsiveListItemRenderer")
                    if let item = collection(row.isEmpty ? node(entry, "musicTwoRowItemRenderer") : row) {
                        guard seen.insert(item.id).inserted else { continue }
                        if item.id.hasPrefix("UC") { result.artists.append(item) }
                        else { result.collections.append(item) }
                    } else if !row.isEmpty, let (song, _) = YouTubeMusicSearch.track(row), seen.insert(song.id).inserted {
                        result.songs.append(song)
                    }
                }
            }
        }
        return result
    }

    private static func collection(_ row: Object) -> Item? {
        let endpoint = node(row, "navigationEndpoint", "browseEndpoint")
        guard let id = endpoint["browseId"] as? String, id.utf8.count < 256 else { return nil }
        let type = node(endpoint, "browseEndpointContextSupportedConfigs", "browseEndpointContextMusicConfig")["pageType"] as? String
        switch type {
        case "MUSIC_PAGE_TYPE_ARTIST": guard YouTube.channelID(id) == id else { return nil }
        case "MUSIC_PAGE_TYPE_PLAYLIST": guard id.hasPrefix("VL") else { return nil }
        case "MUSIC_PAGE_TYPE_ALBUM": guard id.hasPrefix("MPRE") else { return nil }
        default: return nil
        }
        let columns = list(row, "flexColumns").map { node($0, "musicResponsiveListItemFlexColumnRenderer", "text") }
        let title = text(columns.first ?? node(row, "title"))
        guard !title.isEmpty else { return nil }
        let credits = columns.dropFirst().first ?? node(row, "subtitle")
        let labels = list(credits, "runs").compactMap { $0["text"] as? String }
        let subtitle = columns.isEmpty ? labels.last : labels.first
        let image = node(row, columns.isEmpty ? "thumbnailRenderer" : "thumbnail", "musicThumbnailRenderer", "thumbnail")
        let url = list(image, "thumbnails").reversed().compactMap { Video.avatar($0["url"] as? String) }.first
        return Item(id: id, title: title, thumbnail: url, subtitle: subtitle)
    }
}
