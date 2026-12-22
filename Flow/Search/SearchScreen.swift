// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct SearchScreen: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var media: MediaStore
    @EnvironmentObject private var playback: NativePlayback
    @State private var pendingStream: URL?
    @Environment(\.flowColors) private var colors
    @Binding var request: SearchRequest?
    @Binding var music: Bool
    var close: () -> Void = {}
    @AppStorage("showLocalResults") private var localResults = true
    @AppStorage("deepFlowOnSearch") private var privacySwitch = false
    @StateObject private var search = CatalogSearch()
    @State private var options = false
    @State private var showAll = false
    @FocusState private var editing: Bool
    @AppStorage("suggestQueries") private var suggestions = true
    @AppStorage("recordQueries") private var keepHistory = true

    private var history: [String] {
        (music ? library.data.musicQueries : library.data.videoQueries) ?? []
    }

    private var recent: [String] {
        FlowSearchPolicy.recent(history, matching: search.query, showAll: showAll)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                field
                Picker("Search in", selection: $music) {
                    Text("YouTube").tag(false)
                    Text("YouTube Music").tag(true)
                }
                .pickerStyle(.segmented)
                if !search.query.contains("://") && (search.showing || !search.query.isEmpty) { filters }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            List {
                if search.showing { results }
                else { typeahead }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .id(search.showing ? search.submitted : "")
        }
        .background(colors.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $options) {
            SearchOptions(settings: search.filters) { settings in
                search.filters = settings
                if search.showing { search.run(music: music) }
            }
        }
        .alert("Play in Flow?", isPresented: Binding(
            get: { pendingStream != nil }, set: { if !$0 { pendingStream = nil } }
        ), presenting: pendingStream) { url in
            Button("Add and play") { openStream(url) }
            Button("Cancel", role: .cancel) {}
        } message: { url in
            Text("Flow will save this link in Downloads & files on this device.\n\n\(url.absoluteString)")
        }
        .task(id: search.text) {
            await search.suggest(enabled: suggestions)
        }
        .onChange(of: search.text) { _ in
            if !search.showing && !search.submitted.isEmpty { search.clearResults() }
        }
        .onChange(of: music) { _ in
            if search.showing { submit(search.query) }
        }
        .onAppear {
            if search.text.isEmpty { editing = true }
        }
        .onDisappear { editing = false }
        #if DEBUG && targetEnvironment(simulator)
        .task { await runSearchTest() }
        #endif
    }

    #if DEBUG && targetEnvironment(simulator)
    @MainActor private func runSearchTest() async {
        guard let phase = ProcessInfo.processInfo.environment["FLOW_SEARCH_TEST"],
              ["video", "music", "player"].contains(phase), music == (phase == "music") else { return }
        try? await Task.sleep(nanoseconds: 500_000_000)
        guard !Task.isCancelled else { return }
        if phase == "player" {
            // The developer example in Google's IFrame API reference. This is an
            // explicit, one-shot test. It never plays a user or catalog selection.
            let id = "M7lc1UVf-VE"
            let file = URL.documentsDirectory.appendingPathComponent("search-player.txt")
            submit("https://www.youtube.com/watch?v=\(id)")
            let deadline = Date().addingTimeInterval(42)
            while Date() < deadline {
                if library.current?.id == id, let point = library.data.positions[id],
                   point.seconds >= 1, point.duration > point.seconds {
                    let status = "PASS \(Int(point.seconds)) seconds, \(library.relatedVideos.count) related"
                    try? status.write(to: file, atomically: true, encoding: .utf8)
                    return
                }
                do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
            }
            let status = "FAIL developer sample did not advance. \(library.relatedVideos.count) related"
            try? status.write(to: file, atomically: true, encoding: .utf8)
            return
        }
        submit(music ? "Miles Davis" : "space exploration")
        let deadline = Date().addingTimeInterval(36)
        while search.loading && Date() < deadline {
            do { try await Task.sleep(nanoseconds: 150_000_000) } catch { return }
        }
        let cards = search.visible(in: library.data, music: music, shorts: library.showShorts)
        let problem = search.problem ?? (search.loading ? "Timeout" : "No playable cards")
        let report = cards.isEmpty ? "FAIL \(problem)" : "PASS \(cards.count)"
        try? report.write(to: URL.documentsDirectory.appendingPathComponent("search-\(phase).txt"),
                          atomically: true, encoding: .utf8)
    }
    #endif

    private var field: some View {
        HStack(spacing: 12) {
            Button(action: close) {
                Image(systemName: "arrow.left").font(.title3).frame(width: 32, height: 44)
            }.accessibilityLabel("Back")
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(music ? "Search songs, artists and videos" : "Search YouTube", text: $search.text)
                    .focused($editing)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .submitLabel(.search).onSubmit { submit(search.query) }
                if !search.text.isEmpty {
                    Button {
                        search.clearResults()
                        search.text = ""
                        editing = true
                    } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 14).frame(minHeight: 45).background(colors.surface, in: Capsule())
            if !search.query.isEmpty {
                Button { submit(search.query) } label: {
                    Image(systemName: search.linkedID == nil && search.directSource == nil ? "arrow.right.circle.fill" : "play.circle.fill")
                        .font(.system(size: 32))
                }
                .accessibilityLabel(search.linkedID == nil && search.directSource == nil ? "Search" : "Open media")
            }
        }
    }

    private func chip(_ title: String, _ selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.medium))
                .padding(.vertical, 8).padding(.horizontal, 15)
                .foregroundColor(selected ? colors.background : colors.label)
                .background(selected ? colors.label : colors.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if music {
                    ForEach(YouTubeMusicSearch.Kind.allCases, id: \.rawValue) { kind in
                        chip(kind == .songs ? "Songs" : "Music videos", search.kind == kind) {
                            search.kind = kind
                            submit(search.query)
                        }
                    }
                } else {
                    Button { editing = false; options = true } label: {
                        Image(systemName: search.filters == SearchFilters() ? "slider.horizontal.3" : "line.3.horizontal.decrease.circle.fill")
                            .frame(width: 38, height: 34).background(colors.surface, in: Capsule())
                    }
                    .accessibilityLabel("Search filters")
                    ForEach(["All", "Videos", "Shorts", "Live"], id: \.self) { kind in
                        chip(kind, search.filters.content == kind.uppercased()) {
                            search.filters.content = kind.uppercased()
                            submit(search.query)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var typeahead: some View {
        if library.loadingLink { ProgressView("Opening video…") }
        if !search.query.isEmpty {
            Button { submit(search.query) } label: {
                if let host = search.directSource?.host {
                    Label("Play stream from \(host)", systemImage: "play.circle.fill").lineLimit(2)
                } else {
                    Label(search.linkedID == nil ? "Search for “\(search.query)”" : "Open video", systemImage: "magnifyingglass")
                        .lineLimit(2)
                }
            }
            if !search.query.contains("/"), let id = YouTube.videoID(search.query) {
                Button("Open as a video ID") { editing = false; library.openVideo(id, asMusic: music) }
            }
        }
        if privacySwitch && search.query.isEmpty { DeepFlowSwitch() }
        let matches = recent
        ForEach(matches, id: \.self) { term in
            termRow(term, recent: true)
                .swipeActions {
                    Button("Remove", role: .destructive) { setHistory(history.filter { $0 != term }) }
                }
        }
        if search.query.isEmpty && history.count > matches.count && !showAll {
            Button("All searches") { showAll = true }
        }
        if !search.query.isEmpty && suggestions {
            let words = FlowSearchPolicy.suggestions(search.suggested, excluding: matches)
            ForEach(words.prefix(10), id: \.self) { term in termRow(term, recent: false) }
        }
        if search.query.isEmpty {
            Section(music ? "Explore music" : "Explore YouTube") {
                ForEach(music ? ["New music", "Live sessions", "Jazz", "Piano", "Hip hop"] :
                            ["Science", "Gaming", "Film", "Cooking", "Sports", "Technology"], id: \.self) { term in
                    termRow(term, recent: false)
                }
            }
        } else {
            let local = FlowSearchPolicy.local(library.data.saved + library.data.queue + library.data.history,
                                              matching: search.query)
            if localResults && !local.isEmpty {
                Section("In your library") {
                    ForEach(local.prefix(6)) { video in VideoRow(video: video, asMusic: music) }
                }
            }
        }
    }

    private func termRow(_ term: String, recent: Bool) -> some View {
        HStack(spacing: 12) {
            Button { submit(term) } label: {
                HStack(spacing: 14) {
                    Image(systemName: recent ? "clock.arrow.circlepath" : "magnifyingglass")
                        .foregroundStyle(.secondary).frame(width: 24)
                    Text(term).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            Button { search.text = term; editing = true } label: {
                Image(systemName: "arrow.up.left").frame(width: 32, height: 34).foregroundStyle(.secondary)
            }.accessibilityLabel("Edit \(term)")
        }
        .buttonStyle(.plain)
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    @ViewBuilder private var results: some View {
        let items = search.visible(in: library.data, music: music, shorts: library.showShorts)
        if let corrected = search.results.correction, !music {
            Button("Showing results for “\(corrected)”. Search exactly as typed") {
                search.filters.exact = true
                search.run(music: false)
            }
        }
        ForEach(items) { video in
            SearchCard(video: video, detail: search.results.details[video.id], music: music) {
                editing = false
                library.play(video, asMusic: music, from: items)
            }
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 9, leading: 16, bottom: 9, trailing: 12))
            .listRowBackground(Color.clear)
            .onAppear {
                if video.id == items.last?.id, search.results.continuation != nil,
                   !search.loading, search.problem == nil {
                    search.run(music: music, append: true)
                }
            }
        }
        if search.loading {
            ProgressView(items.isEmpty ? "Searching…" : "Loading more…")
                .frame(maxWidth: .infinity).padding(.vertical, 24)
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
        } else {
            if let problem = search.problem {
                Label(problem, systemImage: "wifi.exclamationmark").font(.callout)
                Button("Try again") { search.run(music: music, append: !items.isEmpty && search.results.continuation != nil) }
            } else if items.isEmpty {
                EmptyPanel(icon: "magnifyingglass", title: search.results.ageGated ? "Sign-in required" : "No matching results",
                           detail: search.results.ageGated ? "Open YouTube to check this content." :
                              "Try another search or change the filters.")
                if !music && search.filters != SearchFilters() {
                    Button("Clear filters") { search.filters = SearchFilters(); search.run(music: false) }
                }
            }
            if search.results.continuation != nil {
                Button("Load more results") { search.run(music: music, append: true) }
            }
            if music && items.isEmpty {
                Button("Search all of YouTube") { music = false }
            }
            Button("Open web results") { request = SearchRequest(query: search.query, music: music) }
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func setHistory(_ words: [String]) {
        if music { library.data.musicQueries = words } else { library.data.videoQueries = words }
    }

    private func openStream(_ url: URL) {
        do {
            let asset: MediaAsset
            if let existing = media.assets.first(where: { $0.remoteURL == url }) {
                asset = existing
            } else {
                asset = try media.add(url: url.absoluteString, title: "")
            }
            search.clearResults()
            search.text = ""
            if let id = asset.videoID {
                let known = library.data.saved + library.data.history + library.data.queue
                let video = known.first { $0.id == id } ?? Video(id: id, title: asset.title, channel: "Personal copy")
                playback.play(asset, watching: video, asMusic: music)
            } else {
                playback.play(asset)
            }
        } catch { library.issue = error.localizedDescription }
    }

    private func submit(_ value: String) {
        let term = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        editing = false
        search.text = term
        if let id = search.linkedID {
            search.clearResults()
            library.openVideo(id, asMusic: music || URL(string: term)?.host == "music.youtube.com",
                              isShort: YouTube.shortID(term) == id)
            return
        }
        // Keep direct URLs, especially private query parameters, out of search requests.
        if let source = search.directSource {
            if media.assets.contains(where: { $0.remoteURL == source }) { openStream(source) }
            else { pendingStream = source }
            return
        }
        if term.contains("://") {
            library.issue = "Use a YouTube watch link or a direct HTTPS media link such as .mp4, .m4a or .m3u8."
            return
        }
        if keepHistory && !DeepFlow.active && term.count <= 256 && !term.contains("://") {
            setHistory(FlowSearchPolicy.recording(term, in: history))
        }
        search.run(music: music)
    }
}

struct SearchCard: View {
    @EnvironmentObject private var library: Library
    let video: Video
    let detail: YouTubeResults.Detail?
    let music: Bool
    let play: () -> Void

    var body: some View {
        BrandedVideo(video: video) { title, branding in
            HStack(alignment: .center, spacing: 4) {
                Button(action: play) {
                    HStack(spacing: 12) {
                        Thumbnail(video: video, branding: branding)
                            .frame(width: music ? 105 : 134)
                            .overlay(alignment: .bottomTrailing) { badge }
                        VStack(alignment: .leading, spacing: 5) {
                            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                .lineLimit(3).multilineTextAlignment(.leading)
                            Text(video.channel).lineLimit(1)
                            if let source = library.preferredCopy(for: video.id) {
                                Label(source.isOffline ? "Offline" : "Native stream",
                                      systemImage: source.isOffline ? "checkmark.circle.fill" : "play.circle.fill")
                                    .foregroundColor(.accentColor).lineLimit(1)
                            }
                            if !stats.isEmpty { Text(stats).lineLimit(1).minimumScaleFactor(0.82) }
                        }
                        .font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                VideoMenu(video: video)
            }
        }
    }

    private var stats: String {
        [detail?.views, detail?.published, detail?.captions == true ? "CC" : nil].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder private var badge: some View {
        if detail?.live == true || detail?.duration != nil || video.isShort == true {
            Text(detail?.live == true ? "LIVE" : detail?.duration ?? "Short")
                .font(.caption2.weight(.semibold)).foregroundColor(.white)
                .padding(.horizontal, 5).padding(.vertical, 3)
                .background(detail?.live == true ? Color.red : Color.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 4))
                .padding(6)
        }
    }
}
