import SwiftUI

enum Catalog {
    static let music = [
        Channel(id: "UC3I2GFN_F8WudD_2jUZbojA", name: "KEXP"),
        Channel(id: "UCSJ4gkVC6NrvII8umztf0Ow", name: "Lofi Girl"),
        Channel(id: "UCa10nxShhzNrCE1o2ZOPztg", name: "Trap Nation")
    ]
    static let starter = [
        Channel(id: "UCLA_DiR1FfKNvjuUpBHmylQ", name: "NASA"),
        Channel(id: "UCBJycsmduvYEL83R_U4JriQ", name: "Marques Brownlee"),
        Channel(id: "UCsXVk37bltHxD1rDPwtNM8Q", name: "Kurzgesagt"),
        Channel(id: "UCsooa4yRKGN_zEE8iknghZA", name: "TED-Ed"),
        Channel(id: "UCYO_jab_esuFRV4b17AJtAw", name: "3Blue1Brown")
    ] + music
}

@MainActor
final class Library: ObservableObject {
    @Published var data: CollectionState {
        didSet { save() }
    }
    @Published private(set) var feeds = [String: [Video]]()
    @Published private(set) var refreshing = false
    @Published private(set) var failed = Set<String>()
    @Published var current: Video?
    @Published var issue: String?
    @Published var loadingLink = false

    private let file: URL
    private var linkTask: Task<Void, Never>?
    private var refreshID = UUID()
    private var saveTask: Task<Void, Never>?

    init() {
        file = URL.applicationSupportDirectory.appendingPathComponent("Library.json")
        do {
            if FileManager.default.fileExists(atPath: file.path) {
                data = try JSONDecoder().decode(CollectionState.self, from: Data(contentsOf: file))
            } else {
                data = CollectionState()
            }
        } catch {
            data = CollectionState()
            issue = "Your library couldn’t be read. The original file will be kept as a backup."
            try? FileManager.default.copyItem(at: file, to: file.appendingPathExtension("backup"))
        }
    }

    private func save() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 250_000_000) } catch { return }
            self?.flush()
        }
    }

    func flush() {
        do {
            var folder = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            try folder.setResourceValues(flags)
            try JSONEncoder().encode(data).write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])
        } catch {
            issue = "Your last changes couldn’t be saved. Check the free space on this device."
        }
    }

    var sources: [Channel] {
        var known = Set<String>()
        return (data.following + Catalog.starter).filter { known.insert($0.id).inserted }
    }

    func videos(from channels: [Channel]) -> [Video] {
        var ids = Set<String>()
        return channels.flatMap { feeds[$0.id] ?? [] }
            .filter { ids.insert($0.id).inserted }
            .sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
    }

    var recommendations: [Video] {
        let videos = videos(from: sources)
        guard data.personalize else { return videos }
        return Discovery.recommend(videos, history: data.history, saved: data.saved, limit: 60)
    }

    func refresh() async {
        let request = UUID()
        refreshID = request
        refreshing = true
        failed.removeAll()
        defer { if refreshID == request { refreshing = false } }
        let channels = sources
        // Limit fan-out for very large libraries. Keep the last successful response on failure.
        for offset in stride(from: 0, to: channels.count, by: 5) {
            guard request == refreshID, !Task.isCancelled else { return }
            await withTaskGroup(of: (String, [Video]?).self) { group in
                for channel in channels.dropFirst(offset).prefix(5) {
                    group.addTask { (channel.id, try? await YouTube.feed(for: channel.id)) }
                }
                for await (id, result) in group {
                    guard request == refreshID, !Task.isCancelled else { continue }
                    if let videos = result { feeds[id] = videos } else { failed.insert(id) }
                }
            }
        }
    }

    func follows(_ channel: Channel) -> Bool { data.following.contains { $0.id == channel.id } }
    func toggleFollow(_ channel: Channel) {
        if follows(channel) {
            data.following.removeAll { $0.id == channel.id }
        } else {
            data.following.append(channel)
            if feeds[channel.id] == nil {
                Task { await addChannel(channel.id) }
            }
        }
    }

    func addChannel(_ input: String) async {
        guard let id = YouTube.channelID(input) else {
            issue = "Use a channel link containing /channel/UC… or paste the channel ID. Handles aren’t supported."
            return
        }
        do {
            let items = try await YouTube.feed(for: id)
            guard let first = items.first else {
                issue = "This channel has no public uploads in its feed."
                return
            }
            feeds[id] = items
            failed.remove(id)
            let channel = Channel(id: id, name: first.channel)
            if !follows(channel) { data.following.append(channel) }
        } catch { issue = error.localizedDescription }
    }

    func isSaved(_ video: Video) -> Bool { data.saved.contains { $0.id == video.id } }
    func toggleSave(_ video: Video) {
        if isSaved(video) { data.saved.removeAll { $0.id == video.id } }
        else { data.saved.insert(video, at: 0) }
    }

    func isQueued(_ video: Video) -> Bool { data.queue.contains { $0.id == video.id } }
    func toggleQueue(_ video: Video) {
        if isQueued(video) { data.queue.removeAll { $0.id == video.id } }
        else { data.queue.append(video) }
    }

    func play(_ video: Video) {
        linkTask?.cancel()
        loadingLink = false
        data.queue.removeAll { $0.id == video.id }
        current = video
    }

    func openVideo(_ id: String) {
        linkTask?.cancel()
        let known = data.saved + data.history + data.queue + feeds.values.flatMap { $0 }
        if let match = known.first(where: { $0.id == id }) {
            play(match)
            return
        }
        loadingLink = true
        linkTask = Task {
            let result = try? await YouTube.metadata(for: id)
            guard !Task.isCancelled else { return }
            // oEmbed can fail independently of the player. Keep the watch link usable.
            play(result ?? Video(id: id, title: "YouTube video", channel: "YouTube"))
        }
    }

    func clearHistory() {
        data.history.removeAll()
        data.positions.removeAll()
    }
}
