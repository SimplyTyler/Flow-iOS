// SPDX-License-Identifier: GPL-3.0-only
// Flow's Speed dial, personalized shelves and MusicBrain selection surfaces.
import SwiftUI

struct MusicHub: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    let openSettings: () -> Void
    let search: () -> Void
    @State private var picks = [Video]()

    private var history: [Video] {
        guard library.data.personalize, !DeepFlow.active else { return [] }
        return library.data.history.filter { library.data.musicIDs?.contains($0.id) == true }
    }

    private var tracks: [Video] {
        if !picks.isEmpty { return picks }
        let ranked = library.surface == .quick ? library.music : library.musicCatalog
        return ranked.isEmpty ? library.musicCatalog : ranked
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
            LazyVStack(alignment: .leading, spacing: 20) {
                if list.isEmpty {
                    if library.refreshing { ProgressView("Loading music…").frame(maxWidth: .infinity) }
                    else { Button("Search YouTube Music", action: search).buttonStyle(.bordered) }
                } else {
                    speedDial(list)
                    shelf(history.isEmpty ? Array(list.dropFirst(min(5, list.count / 2))) : history)
                    artists(history + list)
                    quick
                }
            }.padding(.horizontal, 12)
        }
        .refreshable { await library.refresh() }
        .onChange(of: library.music) { if library.surface == .quick && !$0.isEmpty { picks = $0 } }
        .onChange(of: library.data.personalize) { _ in picks = [] }
        .background(colors.background.ignoresSafeArea()).foregroundColor(colors.label)
        .buttonStyle(.plain).toolbar(.hidden, for: .navigationBar)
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
