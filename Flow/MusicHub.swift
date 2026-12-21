// SPDX-License-Identifier: GPL-3.0-only
// Adapted from Flow's MusicHomeFeed, MusicHomeSections and MusicMoodButton.
import SwiftUI

struct MusicHub: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    let openSettings: () -> Void
    let search: () -> Void
    @State private var picks = [Video]()
    @AppStorage("contentCountry") private var country = ""
    @State private var charts = YouTubeCharts()
    @State private var moods = [YouTubeCharts.Item]()
    @State private var featured = [YouTubeCharts.Item]()
    @State private var loading = true
    @State private var requestID = UUID()
    @State private var loadedCountry: String?

    private var history: [Video] {
        guard library.data.personalize, !DeepFlow.active else { return [] }
        return library.data.history.filter { library.data.musicIDs?.contains($0.id) == true }
    }

    private var tracks: [Video] {
        if !picks.isEmpty { return picks }
        let ranked = library.surface == .quick ? library.music : library.musicCatalog
        return ranked.isEmpty ? library.musicCatalog : ranked
    }

    private var favorites: [YouTubeCharts.Item] {
        guard library.data.personalize, !DeepFlow.active else { return [] }
        return library.data.favoriteArtists ?? []
    }

    @MainActor private func loadCatalog() async {
        let token = UUID()
        requestID = token
        loading = true
        async let regional = try? YouTubeCharts.load()
        async let categories = try? YouTubeCharts.moods()
        // Keep watch history and favorite artists local. Use Flow's guest query.
        async let mixes = try? YouTubeCharts.featured()
        let response = await regional
        guard !Task.isCancelled, token == requestID else { return }
        if let response {
            charts = response
            loadedCountry = country
        }
        let tiles = await categories
        guard !Task.isCancelled, token == requestID else { return }
        if let tiles { moods = tiles }
        let playlists = await mixes
        guard !Task.isCancelled, token == requestID else { return }
        if let playlists { featured = playlists }
        loading = false
    }

    @ViewBuilder private var chartShelves: some View {
        let region = charts.countryName.map { " in " + $0 } ?? ""
        let blocked = Set(library.data.blockedChannels?.map(\.id) ?? [])
        let visibleArtists = charts.artists.filter { !blocked.contains($0.id) }
        if !charts.playlists.isEmpty {
            MusicCollectionShelf(title: "Charts" + region, items: charts.playlists)
        }
        if !visibleArtists.isEmpty {
            MusicCollectionShelf(title: "Top artists" + region, items: visibleArtists, artists: true)
        }
        if !moods.isEmpty { MoodShelf(moods: moods) }
        if !featured.isEmpty { MusicCollectionShelf(title: "Mixed for you", items: featured) }
        if !favorites.isEmpty { MusicCollectionShelf(title: "Favorite artists", items: favorites, artists: true) }
    }

    private func play(_ video: Video, list: [Video]) {
        library.play(video, asMusic: true, from: list)
    }

    private func speedDial(_ list: [Video]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Speed dial").font(.title3.weight(.medium))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHGrid(rows: Array(repeating: GridItem(.fixed(62)), count: 3), spacing: 8) {
                    Button {
                        let mix = list.shuffled()
                        if let first = mix.first { play(first, list: mix) }
                    } label: {
                        HStack {
                            Image(systemName: "shuffle").font(.title3).frame(width: 57)
                            Text("Shuffle play").font(.subheadline.weight(.medium))
                        }.frame(width: 181, height: 62, alignment: .leading)
                            .background(colors.label.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
                    }
                    ForEach(list.prefix(11)) { track in
                        Button { play(track, list: list) } label: {
                            HStack(spacing: 7) {
                                MusicArt(video: track, size: 62)
                                credits(track)
                            }.frame(width: 181, height: 62, alignment: .leading)
                                .background(colors.surface, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
            }
        }
    }

    private func credits(_ video: Video) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(video.title).font(.subheadline.weight(.medium)).lineLimit(1)
            Text(video.channel).font(.caption).foregroundColor(colors.subtle).lineLimit(1)
        }.padding(.trailing, 5)
    }

    private func shelf(_ list: [Video]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(history.isEmpty ? "Discover" : "Rediscover").font(.title3.weight(.medium))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(list.prefix(12)) { track in
                        Button { play(track, list: list) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                MusicArt(video: track, size: 126)
                                credits(track)
                            }.frame(width: 126)
                        }
                    }
                }
            }
        }
    }

    private func artists(_ list: [Video]) -> some View {
        var seen = Set<String>()
        let choices = list.filter { !$0.channel.isEmpty && seen.insert($0.channel).inserted }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Artists for you").font(.title3.weight(.medium))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    ForEach(choices.prefix(16)) { track in
                        NavigationLink {
                            ArtistTracks(name: track.channel)
                        } label: {
                            VStack(spacing: 6) {
                                MusicArt(video: track, size: 77, artist: true).clipShape(Circle())
                                Text(track.channel).font(.caption).lineLimit(1)
                            }.frame(width: 78)
                        }
                    }
                }
            }
        }
    }

    private var quick: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(library.surface.title).font(.title3.weight(.medium))
                Spacer()
                Button {
                    if let first = library.music.first { play(first, list: library.music) }
                } label: {
                    Label("Play all", systemImage: "play.fill").font(.subheadline)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(colors.label.opacity(0.17), in: Capsule())
                }.disabled(library.music.isEmpty)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(MusicSurface.allCases) { surface in
                        FlowPill(name: surface.title, selected: library.surface == surface) { library.surface = surface }
                    }
                }
            }
            if library.music.isEmpty && !library.refreshing {
                Text("Listen to a few songs to build this mix.").foregroundStyle(.secondary)
            }
            ForEach(library.music) { track in
                HStack {
                    Button { play(track, list: library.music) } label: {
                        HStack(spacing: 12) {
                            MusicArt(video: track, size: 54)
                            credits(track)
                            Spacer()
                            if let duration = track.durationText { Text(duration).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    VideoMenu(video: track)
                }
            }
        }
    }

    var body: some View {
        let list = tracks
        ScrollView {
            FlowHeader(title: "MUSIC", search: search, settings: openSettings)
            LazyVStack(alignment: .leading, spacing: 13) {
                if !history.isEmpty && !list.isEmpty { speedDial(list) }
                chartShelves
                if charts.playlists.isEmpty && charts.artists.isEmpty {
                    if loading { ProgressView("Loading music…").frame(maxWidth: .infinity) }
                    else {
                        HStack {
                            Button("Search YouTube Music", action: search)
                            Spacer()
                            Button("Retry charts") { Task { await loadCatalog() } }
                        }.buttonStyle(.bordered)
                    }
                }
                if !list.isEmpty && (!loading || !history.isEmpty || !charts.playlists.isEmpty) {
                    if history.isEmpty { speedDial(list) }
                    shelf(history.isEmpty ? Array(list.dropFirst(min(5, list.count / 2))) : history)
                    artists(history + list)
                    quick
                }
            }.padding(.horizontal, 12).padding(.bottom, 16)
        }
        .task(id: country) {
            if loadedCountry == country && !loading { return }
            if loadedCountry != country {
                charts = YouTubeCharts()
                moods = []
                featured = []
                loadedCountry = nil
            }
            await loadCatalog()
        }
        .refreshable {
            async let catalog: Void = loadCatalog()
            await library.refresh()
            await catalog
        }
        .onChange(of: library.music) { if library.surface == .quick && !$0.isEmpty { picks = $0 } }
        .onChange(of: library.data.personalize) { _ in picks = [] }
        .background(colors.background.ignoresSafeArea()).foregroundColor(colors.label)
        .buttonStyle(.plain).toolbar(.hidden, for: .navigationBar)
    }
}

private struct MusicCollectionShelf: View {
    @Environment(\.flowColors) private var colors
    let title: String
    let items: [YouTubeCharts.Item]
    var artists = false

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(title).font(.headline.weight(.semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(items) { item in
                        NavigationLink {
                            MusicBrowse(item: item)
                        } label: {
                            VStack(alignment: artists ? .center : .leading, spacing: 6) {
                                MusicCover(item: item, size: artists ? 84 : 128, artist: artists)
                                VStack(alignment: artists ? .center : .leading, spacing: 0) {
                                    Text(item.title).font(.subheadline.weight(.medium))
                                    if !artists, let subtitle = item.subtitle {
                                        Text(subtitle).font(.caption).foregroundColor(colors.subtle)
                                    }
                                }.lineLimit(1)
                            }.frame(width: artists ? 84 : 128)
                        }
                    }
                }.padding(.horizontal, 12)
            }.padding(.horizontal, -12)
        }
    }
}

private struct MusicCover: View {
    @Environment(\.flowColors) private var colors
    let item: YouTubeCharts.Item
    let size: CGFloat
    let artist: Bool

    var body: some View {
        let image = AsyncImage(url: item.thumbnail) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            colors.surfaceHigh.overlay(Image(systemName: artist ? "person.fill" : "music.note.list"))
        }.frame(width: size, height: size).accessibilityHidden(true)
        if artist { image.clipShape(SetupBadge(petals: 9, depth: 0.045)) }
        else { image.clipShape(RoundedRectangle(cornerRadius: min(size / 5, 18))) }
    }
}

private struct MoodShelf: View {
    @Environment(\.flowColors) private var colors
    let moods: [YouTubeCharts.Item]

    private func tile(_ index: Int) -> some View {
        let mood = moods[index]
        let tones = [colors.primaryContainer, colors.surfaceHighest, colors.surfaceHigh]
        return NavigationLink {
            MusicBrowse(item: mood)
        } label: {
            Text(mood.title).font(.subheadline.weight(.semibold)).lineLimit(1).padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(tones[index % 3], in: Capsule())
        }
    }

    private var allMoods: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                let groups = moods.compactMap(\.subtitle).reduce(into: [String]()) { names, name in
                    if !names.contains(name) { names.append(name) }
                }
                ForEach(groups, id: \.self) { group in
                    if !group.isEmpty { Text(group).font(.headline) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                        ForEach(moods.indices.filter { moods[$0].subtitle == group }, id: \.self) { index in
                            tile(index)
                        }
                    }
                }
            }.padding(12)
        }
        .navigationTitle("Mood and Genres").navigationBarTitleDisplayMode(.inline)
        .background(colors.background.ignoresSafeArea()).foregroundColor(colors.label).buttonStyle(.plain)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            NavigationLink {
                allMoods
            } label: {
                HStack {
                    Text("Mood and Genres").font(.headline)
                    Spacer()
                    Image(systemName: "arrow.right").foregroundColor(colors.subtle)
                }.contentShape(Rectangle())
            }
            GeometryReader { proxy in
                let columns: CGFloat = proxy.size.width > 840 ? 4 : proxy.size.width > 560 ? 3 : 2
                let width = max(1, (proxy.size.width + 12) / columns - 12)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHGrid(rows: Array(repeating: GridItem(.fixed(54), spacing: 12), count: 3), spacing: 12) {
                        ForEach(moods.indices, id: \.self) { index in tile(index).frame(width: width) }
                    }.padding(.horizontal, 12)
                }.padding(.horizontal, -12)
            }.frame(height: 186)
        }
    }
}

private struct MusicBrowse: View {
    @EnvironmentObject private var library: Library
    let item: YouTubeCharts.Item
    @State private var page = YouTubeCharts.Page()
    @State private var loading = true
    @State private var reload = UUID()

    var body: some View {
        List {
            if loading { ProgressView() }
            else if page.songs.isEmpty && page.collections.isEmpty {
                Text("No music available.").foregroundStyle(.secondary)
                Button("Try again") { reload = UUID() }
            }
            if let first = page.songs.first {
                Button {
                    library.play(first, asMusic: true, from: page.songs)
                } label: {
                    Label("Play all", systemImage: "play.fill")
                }
            }
            ForEach(page.songs) { song in
                let detail = YouTubeResults.Detail(duration: song.durationText, views: song.viewText,
                                                   published: nil, captions: false, live: false)
                SearchCard(video: song, detail: detail, music: true) {
                    library.play(song, asMusic: true, from: page.songs)
                }
            }
            ForEach(page.collections) { album in
                NavigationLink {
                    MusicBrowse(item: album)
                } label: {
                    HStack(spacing: 12) {
                        MusicCover(item: album, size: 64, artist: false)
                        VStack(alignment: .leading) {
                            Text(album.title).font(.subheadline.weight(.medium))
                            if let subtitle = album.subtitle {
                                Text(subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(item.title).navigationBarTitleDisplayMode(.inline)
        .task(id: reload) {
            loading = true
            var result = (try? await YouTubeCharts.browse(item)) ?? YouTubeCharts.Page()
            if result.songs.isEmpty, YouTube.channelID(item.id) == item.id, !Task.isCancelled {
                result.songs = (try? await YouTubeMusicSearch.search(item.title).videos) ?? []
            }
            guard !Task.isCancelled else { return }
            page = result
            loading = false
        }
    }
}

private struct MusicArt: View {
    let video: Video
    let size: CGFloat
    var artist = false
    var body: some View {
        AsyncImage(url: artist ? video.avatarURL ?? video.thumbnail : video.thumbnail) { image in
            image.resizable().scaledToFill()
        } placeholder: { Color.secondary.opacity(0.18) }
        .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: 11))
    }
}

private struct ArtistTracks: View {
    @EnvironmentObject private var library: Library
    let name: String
    @State private var songs = [Video]()
    @State private var loading = true
    var body: some View {
        List {
            if loading { ProgressView() }
            else if songs.isEmpty { Text("No tracks available.") }
            ForEach(songs) { track in
                SearchCard(video: track, detail: nil, music: true) {
                    library.play(track, asMusic: true, from: songs)
                }
            }
        }
        .navigationTitle(name)
        .task {
            songs = (try? await YouTubeMusicSearch.search(name).videos) ?? []
            loading = false
        }
    }
}
