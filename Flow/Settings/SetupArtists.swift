// SPDX-License-Identifier: GPL-3.0-only
// Flow's ArtistsStep. Selections are committed by the last setup page.
import SwiftUI

struct SetupArtists: View {
    @Environment(\.flowColors) private var colors
    @Binding var selection: [YouTubeCharts.Item]
    @State private var text = ""
    @State private var submitted = ""
    @State private var results: [YouTubeCharts.Item] = []
    @State private var loading = false
    @State private var failed = false
    @State private var searchID = UUID()
    @FocusState private var editing: Bool

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(colors.subtle)
                TextField("Search artists", text: $text)
                    .focused($editing).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .submitLabel(.search).onSubmit(submit)
                if !text.isEmpty {
                    Button { text = "" } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Clear search")
                    Button(action: submit) { Image(systemName: "arrow.right.circle.fill").font(.title2) }
                        .accessibilityLabel("Search")
                }
            }
            .padding(.horizontal, 18).frame(minHeight: 44).background(colors.surfaceHigh, in: Capsule())
            if !selection.isEmpty {
                TopicLineLayout {
                    ForEach(selection) { artist in
                        Button { toggle(artist) } label: {
                            HStack(spacing: 6) {
                                Text(artist.title).lineLimit(1)
                                Image(systemName: "xmark").font(.caption)
                            }
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(colors.surfaceHighest, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(artist.title)")
                    }
                }
            }
            if loading {
                ProgressView("Loading artists…").frame(maxWidth: .infinity).padding(24)
            } else if failed {
                Text("Couldn’t load artists from YouTube Music.").foregroundStyle(colors.subtle)
                Button("Try again") { searchID = UUID() }
            } else if results.isEmpty {
                Text("No artists found. Try a different name.").font(.subheadline).foregroundStyle(colors.subtle)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(submitted.isEmpty ? "Popular now" : "Artists")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(colors.primary).padding(.horizontal, 18)
                    LazyVStack(spacing: 2) {
                        ForEach(results) { artist in artistRow(artist) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                }
                .padding(.top, 16)
            }
        }
        .task(id: searchID) { await load() }
        .onChange(of: text) { value in
            if value.isEmpty && !submitted.isEmpty { submit() }
        }
    }

    private func artistRow(_ artist: YouTubeCharts.Item) -> some View {
        let chosen = selection.contains { $0.id == artist.id }
        return Button { toggle(artist) } label: {
            HStack(spacing: 14) {
                AsyncImage(url: artist.thumbnail) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    colors.surfaceHighest.overlay(Text(String(artist.title.prefix(1))).font(.title3.bold()))
                }
                .frame(width: 54, height: 54).clipShape(SetupBadge(petals: 9, depth: 0.045))
                Text(artist.title).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: chosen ? "checkmark" : "plus")
                    .font(.title3)
                    .foregroundColor(chosen ? colors.onPrimary : colors.label)
                    .frame(width: 40, height: 40)
                    .background(chosen ? colors.primary : colors.surfaceHighest, in: Circle())
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(colors.surfaceHigh, in: RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func toggle(_ artist: YouTubeCharts.Item) {
        if selection.contains(where: { $0.id == artist.id }) {
            selection.removeAll { $0.id == artist.id }
        } else {
            selection.append(artist)
        }
    }

    private func submit() {
        editing = false
        submitted = text.trimmingCharacters(in: .whitespacesAndNewlines)
        searchID = UUID()
    }

    @MainActor private func load() async {
        let token = searchID
        failed = false
        loading = true
        do {
            let items: [YouTubeCharts.Item]
            if submitted.isEmpty {
                let chart = try await YouTubeCharts.load()
                items = chart.artists
            } else {
                items = try await YouTubeCharts.searchArtists(submitted)
            }
            guard !Task.isCancelled && token == searchID else { return }
            var ids = Set<String>()
            results = items.filter { ids.insert($0.id).inserted }
            loading = false
        } catch {
            guard !Task.isCancelled && token == searchID else { return }
            failed = true
            loading = false
        }
    }
}

struct FavouriteArtistsScreen: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    var body: some View {
        ScrollView {
            SetupArtists(selection: Binding(
                get: { library.data.favoriteArtists ?? [] },
                set: { library.data.favoriteArtists = $0 }
            ))
            .padding(18)
        }
        .background(colors.background)
        .navigationTitle("Favorite artists").navigationBarTitleDisplayMode(.inline)
    }
}
