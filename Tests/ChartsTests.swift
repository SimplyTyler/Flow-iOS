// SPDX-License-Identifier: GPL-3.0-only
import Foundation

@main
enum ChartsTests {
    typealias Object = [String: Any]

    static func columns(_ values: String...) -> [Object] {
        values.map { value in
            ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": [["text": value]]]]]
        }
    }

    static func endpoint(_ id: String, _ kind: String) -> Object {
        let config = ["browseEndpointContextMusicConfig": ["pageType": "MUSIC_PAGE_TYPE_" + kind]]
        let browse: Object = ["browseId": id, "browseEndpointContextSupportedConfigs": config]
        return ["browseEndpoint": browse]
    }

    static func data(_ sections: [Object], secondary: Bool = false) throws -> Data {
        let content = ["sectionListRenderer": ["contents": sections]]
        var renderer: Object = ["tabs": [["tabRenderer": ["content": secondary ? [:] : content]]]]
        if secondary { renderer["secondaryContents"] = content }
        let key = secondary ? "twoColumnBrowseResultsRenderer" : "singleColumnBrowseResultsRenderer"
        return try JSONSerialization.data(withJSONObject: ["contents": [key: renderer]])
    }

    static func main() async throws {
        let key = Data("explore_charts_country_menu_123US".utf8).base64EncodedString()
        let option: Object = ["formItemEntityKey": key, "title": ["runs": [["text": "United States"]]]]
        let menu = ["musicMultiSelectMenuRenderer": ["options": [["musicMultiSelectMenuItemRenderer": option]]]]
        let button = ["musicSortFilterButtonRenderer": ["menu": menu]]
        let header = ["musicSideAlignedItemRenderer": ["startItems": [button]]]
        let country: Object = ["musicShelfRenderer": ["subheaders": [header]]]
        let channel = "UCabcdefghijklmnopqrstuv"
        let artist: Object = ["flexColumns": columns("Singer"), "navigationEndpoint": endpoint(channel, "ARTIST")]
        let cover = ["thumbnail": ["thumbnails": [["url": "https://yt3.googleusercontent.com/art"]]]]
        let chart: Object = [
            "title": ["runs": [["text": "Top 100"]]],
            "subtitle": ["runs": [["text": "Chart"], ["text": " • "], ["text": "YouTube Charts"]]],
            "navigationEndpoint": endpoint("VLPL123", "PLAYLIST"),
            "thumbnailRenderer": ["musicThumbnailRenderer": cover]
        ]
        let album: Object = ["flexColumns": columns("Album"), "navigationEndpoint": endpoint("MPRE1", "ALBUM")]
        let entries = [
            ["musicResponsiveListItemRenderer": artist], ["musicResponsiveListItemRenderer": artist],
            ["musicTwoRowItemRenderer": chart], ["musicResponsiveListItemRenderer": album]
        ]
        let fixture = try data([country, ["musicCarouselShelfRenderer": ["contents": entries]]])
        let charts = try YouTubeCharts.parseCharts(fixture, country: "US")
        precondition(charts.countryName == "United States")
        precondition(charts.artists.map(\.id) == [channel] && charts.playlists.map(\.title) == ["Top 100"])
        precondition(charts.playlists.first?.thumbnail != nil && charts.playlists.first?.subtitle == "YouTube Charts")
        let other = try YouTubeCharts.parseCharts(fixture, country: "ZZ")
        precondition(other.countryName == nil)
        let mood: Object = [
            "buttonText": ["runs": [["text": "Chill"]]],
            "clickCommand": ["browseEndpoint": ["browseId": "FEmusic_moods_and_genres_category", "params": "key"]]
        ]
        let moodRow = ["musicNavigationButtonRenderer": mood]
        let grid = try data([["gridRenderer": ["items": [moodRow, moodRow]]]])
        let moods = try YouTubeCharts.parseMoods(grid)
        precondition(moods.map(\.title) == ["Chill"] && moods.first?.moodParams == "key")
        let duration = ["musicResponsiveListItemFixedColumnRenderer": ["text": ["runs": [["text": "3:12"]]]]]
        let song: Object = ["flexColumns": columns("Song", "Singer"), "playlistItemData": ["videoId": "abcdefghijk"],
                            "fixedColumns": [duration]]
        let songs = ["contents": [["musicResponsiveListItemRenderer": song]]]
        let playlist = try data([["musicPlaylistShelfRenderer": songs]], secondary: true)
        let page = try YouTubeCharts.parsePage(playlist)
        precondition(page.songs.map(\.title) == ["Song"] && page.songs.first?.durationSeconds == 192)
        precondition((try? YouTubeCharts.parsePage(Data("{}".utf8))) == nil)
        print("Chart, mood, artist and playlist tests passed.")

        guard CommandLine.arguments.contains("--live") else { return }
        let live = try await YouTubeCharts.load()
        let categories = try await YouTubeCharts.moods()
        let artists = try await YouTubeCharts.searchArtists("Dua Lipa")
        guard let chart = live.playlists.first, let mood = categories.first, let artist = artists.first else {
            throw YouTube.LookupError.invalidResponse
        }
        let tracks = try await YouTubeCharts.browse(chart)
        let suggestions = try await YouTubeCharts.browse(mood)
        let songsByArtist = try await YouTubeCharts.browse(artist)
        precondition(!tracks.songs.isEmpty && !suggestions.collections.isEmpty && !songsByArtist.songs.isEmpty)
        print("\(live.playlists.count) charts, \(live.artists.count) artists and \(categories.count) moods and genres")
    }
}
