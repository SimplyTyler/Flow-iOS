// SPDX-License-Identifier: GPL-3.0-only
// iOS equivalents of Flow's LocalMediaItem, LocalCopySource and DownloadSpace.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct MediaAsset: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let title: String
    let remoteURL: URL?
    let videoID: String?
    let fileExtension: String
    var isAudio: Bool
    var byteCount: Int64 = 0
    var transferID: UUID?

    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Media", isDirectory: true)
    private static let audioTypes: Set<String> = ["mp3", "m4a", "aac", "wav", "aif", "aiff", "caf", "flac"]
    private static let fileTypes: Set<String> = audioTypes.union(["mp4", "m4v", "mov"])

    // Keep absolute sandbox paths out of the catalog. They can change after an app update.
    var localURL: URL {
        Self.directory.appendingPathComponent(id.uuidString).appendingPathExtension(fileExtension)
    }

    var isOffline: Bool { byteCount > 0 && FileManager.default.fileExists(atPath: localURL.path) }
    var canDownload: Bool { remoteURL != nil && fileExtension != "m3u8" && !isOffline }
    var playbackURL: URL? { isOffline ? localURL : remoteURL }

    init(source: URL, title: String, videoID: String?) throws {
        let ext = source.pathExtension.lowercased()
        if !source.isFileURL { try Self.checkHost(source) }
        guard Self.fileTypes.contains(ext) || (ext == "m3u8" && !source.isFileURL) else {
            throw MediaError.unsupported
        }
        if let videoID, YouTube.videoID(videoID) != videoID { throw MediaError.badAssociation }
        id = UUID()
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = source.deletingPathExtension().lastPathComponent
        self.title = name.isEmpty ? fallback : name
        self.videoID = videoID
        remoteURL = source.isFileURL ? nil : source
        fileExtension = ext
        isAudio = Self.audioTypes.contains(ext)
    }

    static func link(_ input: String) throws -> URL {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.contains("\\"), let url = URL(string: text) else { throw MediaError.invalidLink }
        try checkHost(url)
        return url
    }

    // Check both the request and the final response. Background URLSession follows redirects.
    private static func checkHost(_ url: URL) throws {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              let raw = url.host, !raw.isEmpty else { throw MediaError.invalidLink }
        let host = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let reserved = ["youtube.com", "youtu.be", "youtube-nocookie.com", "googlevideo.com", "ytimg.com"]
        guard !host.isEmpty, !reserved.contains(where: { host == $0 || host.hasSuffix("." + $0) })
        else { throw MediaError.invalidLink }
    }

    static func checkResponse(_ response: URLResponse?, bytes: Int64? = nil) throws {
        guard let http = response as? HTTPURLResponse, let url = http.url else { throw MediaError.invalidResponse }
        try checkHost(url)
        guard http.statusCode == 200 else { throw MediaError.server(http.statusCode) }
        let mime = (http.mimeType ?? "").lowercased()
        let acceptable = ["", "application/octet-stream", "binary/octet-stream", "application/mp4"]
        guard (mime.hasPrefix("audio/") || mime.hasPrefix("video/") || acceptable.contains(mime)),
              !mime.contains("mpegurl"), url.pathExtension.lowercased() != "m3u8" else {
            throw MediaError.invalidResponse
        }
        guard let bytes else { return }
        let length = http.value(forHTTPHeaderField: "Content-Length").flatMap { Int64($0) }
            ?? http.expectedContentLength
        guard bytes > 0, length < 0 || length == bytes else {
            throw MediaError.incomplete
        }
    }

    static func checkSpace(available: Int64?, remaining: Int64) throws {
        // Preserve the same space reserve as Flow's data/video/downloader/work/DownloadSpace.kt.
        let reserve: Int64 = 50 * 1024 * 1024
        guard let available else { return }
        guard available >= reserve, available - reserve >= max(remaining, 0) else {
            throw MediaError.diskFull
        }
    }
}

enum MediaError: LocalizedError {
    case unsupported, invalidLink, badAssociation, invalidResponse, incomplete, unreadable, diskFull, storage
    case server(Int)

    var errorDescription: String? {
        switch self {
        case .unsupported: return "Choose a supported audio or video file. Direct links need a file extension such as .mp4, .mp3 or .m3u8."
        case .invalidLink: return "Use a direct HTTPS media link. Open YouTube links in Search."
        case .badAssociation: return "This video ID is invalid."
        case .invalidResponse: return "The server didn’t return a downloadable audio or video file."
        case .incomplete: return "The file is empty or incomplete. Try again."
        case .unreadable: return "This device couldn’t play the file. Check its format and try again."
        case .diskFull: return "Free up space for this file and 50 MB of spare storage."
        case .storage: return "The media library couldn’t be saved. Check your storage and try again."
        case .server(let status): return "The server returned HTTP \(status). Check the media link and try again."
        }
    }
}
