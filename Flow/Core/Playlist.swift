// SPDX-License-Identifier: GPL-3.0-only
// Local equivalents of PlaylistRepository and PlaylistTransfer from Flow-Tube/Flow.
import Foundation

struct LocalPlaylist: Identifiable, Codable, Sendable {
    let id: UUID
    var name: String
    let detail: String
    let isMusic: Bool
    var videos: [Video]

    init(name: String, detail: String = "", isMusic: Bool = false, videos: [Video] = []) {
        self.id = UUID()
        self.name = name
        self.detail = detail
        self.isMusic = isMusic
        self.videos = videos
    }

    mutating func toggle(_ video: Video) {
        if let index = videos.firstIndex(where: { $0.id == video.id }) {
            videos.remove(at: index)
        } else {
            videos.append(video)
        }
    }

    // Play the playlist first, then continue with any unrelated queued items.
    func remainingQueue(_ queue: [Video]) -> [Video] {
        let ids = Set(videos.map(\.id))
        return Array(videos.dropFirst()) + queue.filter { !ids.contains($0.id) }
    }
}

extension CollectionState {
    mutating func addPlaylist(_ playlist: LocalPlaylist) {
        if playlists == nil { playlists = [] }
        playlists?.insert(playlist, at: 0)
    }

    mutating func editPlaylist(_ id: UUID, _ change: (inout LocalPlaylist) -> Void) {
        guard let index = playlists?.firstIndex(where: { $0.id == id }) else { return }
        change(&playlists![index])
    }
}

struct LibraryFileError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

// The Android codecs already check the file version, channel hosts, video IDs and
// duplicate entries. Here we compare the result with this device's library.
struct LibraryFile: Decodable, Sendable {
    let error: String?
    let channels: [Channel]?
    let skipped: Int?
    let name: String?
    let description: String?
    let isMusic: Bool?
    let kind: String?
    let videos: [Video]?

    static func decode(_ data: Data) throws -> LibraryFile {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode(LibraryFile.self, from: data)
    }

    func preview(in state: CollectionState) throws -> LibraryImport {
        if error == "version" { throw LibraryFileError("This playlist needs a newer version of Flow.") }
        if let channels {
            let known = Set(state.following.map(\.id))
            let additions = channels.filter { !known.contains($0.id) }
            guard !additions.isEmpty else {
                throw LibraryFileError("No new subscriptions with YouTube channel IDs were found. Handles and custom links are skipped.")
            }
            return .subscriptions(additions, skipped: skipped ?? 0)
        }
        guard let videos, let name else {
            throw LibraryFileError("Check that you picked the matching JSON export from Flow or NewPipe.")
        }
        guard !videos.isEmpty else { throw LibraryFileError("The playlist contains no YouTube videos.") }
        if kind == "watch_later" {
            let saved = Set(state.saved.map(\.id))
            let additions = videos.filter { !saved.contains($0.id) }
            guard !additions.isEmpty else { throw LibraryFileError("All these videos are already saved.") }
            return .saved(additions)
        }
        return .playlist(LocalPlaylist(name: name.isEmpty ? "Imported playlist" : name,
                                       detail: description ?? "", isMusic: isMusic ?? false, videos: videos))
    }
}

enum LibraryImport {
    case subscriptions([Channel], skipped: Int)
    case saved([Video])
    case playlist(LocalPlaylist)

    var message: String {
        switch self {
        case .subscriptions(let channels, let skipped):
            var text = "Add \(channels.count) new \(channels.count == 1 ? "channel" : "channels") to Following and refresh their YouTube feeds?"
            if skipped > 0 { text += "\n\nSkipped \(skipped) without a channel ID." }
            return text
        case .saved(let videos):
            return "Add \(videos.count) from Watch later to Saved?"
        case .playlist(let list):
            return "Create “\(list.name)” with \(list.videos.count) \(list.videos.count == 1 ? "video" : "videos")?"
        }
    }
}
