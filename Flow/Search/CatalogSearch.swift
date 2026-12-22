// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct SearchFilters: Equatable {
    var content = "ALL"
    var date = "ANY"
    var duration = "ANY"
    var sort = "RELEVANCE"
    var watched = "ANY"
    var captions = false
    var hd = false
    var exact = false

    @MainActor var params: String? {
        var features = [String]()
        if captions { features.append("SUBTITLES") }
        if hd { features.append("HD") }
        return FlowSearchPolicy.params(content: content, duration: duration, date: date,
                                       sort: sort, features: features, exact: exact)
    }
}

/// Keep one search session while a player covers the results. Each submit
/// invalidates outstanding requests, including the previous continuation.
@MainActor
final class CatalogSearch: ObservableObject {
    @Published var text = ""
    @Published var filters = SearchFilters()
    @Published var kind = YouTubeMusicSearch.Kind.songs
    @Published private(set) var submitted = ""
    @Published private(set) var results = YouTubeResults()
    @Published private(set) var loading = false
    @Published private(set) var problem: String?
    @Published private(set) var suggested = [String]()
    private var task: Task<Void, Never>?
    private var revision = UUID()
    private var seenTokens = Set<String>()

    var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var showing: Bool { !submitted.isEmpty && query == submitted }
    var linkedID: String? { query.contains("/") ? YouTube.videoID(query) : nil }

    var directSource: URL? {
        guard query.lowercased().hasPrefix("https://"), let url = try? MediaAsset.link(query),
              (try? MediaAsset(source: url, title: "", videoID: nil)) != nil else { return nil }
        return url
    }

    func clearResults() {
        task?.cancel()
        revision = UUID()
        seenTokens.removeAll()
        submitted = ""
        loading = false
        results = YouTubeResults()
        problem = nil
        suggested = []
    }

    func suggest(enabled: Bool) async {
        let phrase = query
        suggested = []
        guard enabled, !showing, phrase.count >= 2, phrase.count < 160, !phrase.contains("://"),
              !phrase.contains("/"), !phrase.contains("@"), linkedID == nil else { return }
        do {
            try await Task.sleep(nanoseconds: 280_000_000)
            let words = try await YouTubeCatalog.suggest(phrase)
            guard !Task.isCancelled, phrase == query, !showing else { return }
            suggested = words
        } catch { /* Search stays usable without typeahead. */ }
    }

    func run(music: Bool, append: Bool = false) {
        let phrase = query
        guard !phrase.isEmpty else { clearResults(); return }
        let token = append ? results.continuation : nil
        if append {
            guard showing, !loading, let token, !seenTokens.contains(token) else { return }
        } else {
            clearResults()
            submitted = phrase
        }
        loading = true
        problem = nil
        let operation = UUID()
        revision = operation
        let requestedKind = self.kind
        let params = music ? nil : filters.params
        task = Task { [weak self] in
            do {
                let page: YouTubeResults
                if music {
                    page = try await YouTubeMusicSearch.search(phrase, kind: requestedKind, continuation: token)
                } else {
                    page = try await YouTubeCatalog.search(phrase, params: params, continuation: token)
                }
                guard !Task.isCancelled, let self, self.revision == operation else { return }
                if let token { self.seenTokens.insert(token) }
                var next = self.results
                var ids = Set(next.videos.map(\.id))
                next.videos.append(contentsOf: page.videos.filter { ids.insert($0.id).inserted })
                next.details.merge(page.details) { _, new in new }
                next.correction = page.correction ?? next.correction
                next.ageGated = page.ageGated
                next.continuation = page.continuation.flatMap { self.seenTokens.contains($0) ? nil : $0 }
                self.results = next
                self.loading = false
            } catch {
                guard !Task.isCancelled, let self, self.revision == operation else { return }
                self.problem = error.localizedDescription
                self.loading = false
            }
        }
    }

    func visible(in data: CollectionState, music: Bool, shorts: Bool) -> [Video] {
        if music { return results.videos }
        let history = Set(data.history.map(\.id))
        return results.videos.filter { video in
            if !shorts && video.isShort == true && filters.content != "SHORTS" { return false }
            if filters.watched == "WATCHED" { return history.contains(video.id) }
            if filters.watched == "UNWATCHED" { return !history.contains(video.id) }
            return true
        }
    }
}

struct SearchOptions: View {
    @Environment(\.dismiss) private var dismiss
    @State var settings: SearchFilters
    let apply: (SearchFilters) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Picker("Sort by", selection: $settings.sort) {
                    Text("Relevance").tag("RELEVANCE")
                    Text("View count").tag("VIEW_COUNT")
                }
                Picker("Uploaded", selection: $settings.date) {
                    Text("Any time").tag("ANY")
                    Text("Last hour").tag("LAST_HOUR")
                    Text("Today").tag("TODAY")
                    Text("This week").tag("THIS_WEEK")
                    Text("This month").tag("THIS_MONTH")
                    Text("This year").tag("THIS_YEAR")
                }
                Picker("Duration", selection: $settings.duration) {
                    Text("Any length").tag("ANY")
                    Text("Under 3 minutes").tag("UNDER_3_MINUTES")
                    Text("3 to 20 minutes").tag("THREE_TO_20_MINUTES")
                    Text("Over 20 minutes").tag("OVER_20_MINUTES")
                }
                Picker("Watch history", selection: $settings.watched) {
                    Text("All").tag("ANY")
                    Text("Unwatched").tag("UNWATCHED")
                    Text("Watched").tag("WATCHED")
                }
                Toggle("Subtitles", isOn: $settings.captions)
                Toggle("HD", isOn: $settings.hd)
                Toggle("Search exactly as typed", isOn: $settings.exact)
                Button("Reset filters") { settings = SearchFilters() }
            }
            .navigationTitle("Search filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") { apply(settings); dismiss() }
                }
            }
        }
    }
}
