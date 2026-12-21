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

    // Send public catalog terms only. Watch history stays in the local ranker.
    static func fetch() async -> (home: [Video], music: [Video]) {
        let queries = topics.filter { $0.name != "Music" }.shuffled().prefix(3).map(\.name)
        let params = FlowSearchPolicy.params(content: "VIDEOS", date: "THIS_WEEK")
        async let music = showcase()
        let home = await withTaskGroup(of: (Int, [Video]).self) { group in
            for (index, query) in queries.enumerated() {
                group.addTask {
                    let page = try? await YouTubeCatalog.search(query, params: params)
                    return (index, page?.videos ?? [])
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
        if more && (topicID != topic?.id || loading || next == nil) { return }
        if !more, !refresh, let topic, topicID == topic.id, !videos.isEmpty,
           let cached = pages[topic.id], Date().timeIntervalSince(cached.at) < 1800 { return }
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
        if !more, !refresh, let cached = pages[topic.id], Date().timeIntervalSince(cached.at) < 1800 {
            videos = cached.page.videos
            next = cached.page.continuation
            return
        }
        loading = true
        defer { if revision == operation { loading = false } }
        do {
            let params = FlowSearchPolicy.params(content: "VIDEOS")
            let page = try await YouTubeCatalog.search(topic.name, params: params, continuation: token)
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
