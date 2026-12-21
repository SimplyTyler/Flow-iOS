// SPDX-License-Identifier: GPL-3.0-only
// iOS adaptation of Flow Android Client's HomeSearchPages and HomeWave2Discovery.
// https://github.com/Flow-Tube/Flow
import SwiftUI

@MainActor
enum Discovery {
    static let topics: [FlowTopic] = {
        guard let data = AndroidFlow.call("flowTopics", input: "") else { return [] }
        return (try? JSONDecoder().decode([FlowTopic].self, from: data)) ?? []
    }()

    static func queries(_ preferred: [String], excluding previous: [String]) -> [String] {
        let catalog = topics.filter { $0.name != "Music" }.flatMap(\.topics)
        let terms = preferred.filter { !$0.isEmpty && $0.count <= 100 }
        var chosen = Array(terms.shuffled().prefix(2))
        let extras = catalog.filter { !previous.contains($0) && !chosen.contains($0) }
        chosen += extras.shuffled().prefix(4 - chosen.count)
        return chosen.isEmpty ? ["science", "gaming", "travel", "technology"] : chosen
    }

    static func fetch(_ queries: [String]) async -> (home: [Video], music: [Video]) {
        let params = FlowSearchPolicy.params(content: "VIDEOS", date: "THIS_WEEK")
        let shorts = FlowSearchPolicy.params(content: "SHORTS")
        async let music = showcase()
        let home = await withTaskGroup(of: (Int, [Video]).self) { group in
            for (index, query) in queries.enumerated() {
                group.addTask {
                    let filter = index == 3 ? shorts : (index == 0 ? nil : params)
                    let page = try? await YouTubeCatalog.search(query, params: filter)
                    let entries = (page?.videos ?? []).map { video -> Video in
                        var copy = video
                        copy.feedSource = "discovery"
                        return copy
                    }
                    return (index, entries)
                }
            }
            var pages = Array(repeating: [Video](), count: queries.count)
            for await (index, items) in group { pages[index] = items }
            // Alternate topics before ranking, including when personalization is off.
            var ids = Set<String>()
            var output = [Video]()
            for index in 0..<(pages.map(\.count).max() ?? 0) {
                for page in pages where page.indices.contains(index) {
                    if ids.insert(page[index].id).inserted { output.append(page[index]) }
                }
            }
            return output
        }
        return (home, await music)
    }

    static func artistTracks(_ favorite: [YouTubeCharts.Item]) async -> [Video] {
        await withTaskGroup(of: [Video].self) { group in
            for artist in favorite.shuffled().prefix(3) {
                group.addTask {
                    let page = try? await YouTubeMusicSearch.search(artist.title)
                    return Array((page?.videos ?? []).prefix(8))
                }
            }
            var result: [Video] = []
            for await songs in group { result.append(contentsOf: songs) }
            return result
        }
    }

    private static func showcase() async -> [Video] {
        let page = try? await YouTubeCatalog.musicShowcase()
        return page?.videos ?? []
    }
}

@MainActor
final class TopicFeed: ObservableObject {
    @Published private(set) var topicID = ""
    @Published private(set) var videos = [Video]()
    @Published private(set) var loading = false
    @Published private(set) var failed = false
    @Published private(set) var next: String?
    private var revision = UUID()
    private var usedTokens = Set<String>()
    // One initial page per Flow topic. Flow's 30-minute cache keeps only productive requests.
    private var pages = [String: (at: Date, page: YouTubeResults)]()

    func select(_ topic: FlowTopic?, refresh: Bool = false, more: Bool = false) async {
        let ttl = topic?.ttl ?? 1800
        if more && (topicID != topic?.id || loading || next == nil) { return }
        if !more, !refresh, let topic, topicID == topic.id, !videos.isEmpty,
           let cached = pages[topic.id], Date().timeIntervalSince(cached.at) < ttl { return }
        let operation = UUID()
        revision = operation
        let token = more ? next : nil
        failed = false
        loading = false
        if !more {
            usedTokens.removeAll()
            next = nil
            if topicID != topic?.id || !refresh { videos = [] }
            topicID = topic?.id ?? ""
        }
        guard let topic else { return }
        if !more, !refresh, let cached = pages[topic.id], Date().timeIntervalSince(cached.at) < ttl {
            videos = cached.page.videos
            next = cached.page.continuation
            return
        }
        loading = true
        defer { if revision == operation { loading = false } }
        do {
            let params = FlowSearchPolicy.params(content: topic.name == "Live" ? "LIVE" : "VIDEOS")
            let page = try await YouTubeCatalog.search(topic.query ?? topic.name, params: params, continuation: token)
            guard revision == operation, !Task.isCancelled else { return }
            if let token {
                usedTokens.insert(token)
                var ids = Set(videos.map(\.id))
                videos.append(contentsOf: page.videos.filter { ids.insert($0.id).inserted })
            } else {
                videos = page.videos
                if !page.videos.isEmpty { pages[topic.id] = (Date(), page) }
                else { pages[topic.id] = nil }
            }
            next = page.continuation.flatMap { usedTokens.contains($0) ? nil : $0 }
        } catch {
            if revision == operation && !Task.isCancelled { failed = true }
        }
    }
}
