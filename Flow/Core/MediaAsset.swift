// SPDX-License-Identifier: GPL-3.0-only
// iOS equivalents of Flow's LocalMediaItem, LocalCopySource and DownloadSpace.
import Foundation
#if os(iOS)
import AVFoundation
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct MediaAsset: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let title: String
    let remoteURL: URL?
    private(set) var videoID: String?
    let fileExtension: String
    var isAudio: Bool
    var byteCount: Int64 = 0
    var transferID: UUID?
    // Relative to the current app's Library directory, never an absolute sandbox path.
    private(set) var hlsPackage: [String]?
    var isHLS: Bool { fileExtension == "m3u8" }

    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Media", isDirectory: true)
    private static let audioTypes: Set<String> = ["mp3", "m4a", "aac", "wav", "aif", "aiff", "caf", "flac"]
    private static let fileTypes: Set<String> = audioTypes.union(["mp4", "m4v", "mov"])

    // Keep absolute sandbox paths out of the catalog. They can change after an app update.
    var localURL: URL {
        if let package = packageURL { return package }
        let ext = Self.fileTypes.contains(fileExtension) ? fileExtension : "m3u8"
        return Self.directory.appendingPathComponent(id.uuidString).appendingPathExtension(ext)
    }

    var isOffline: Bool {
        guard byteCount > 0, transferID == nil else { return false }
        if !isHLS { return FileManager.default.fileExists(atPath: localURL.path) }
        #if os(iOS)
        guard let url = packageURL, FileManager.default.fileExists(atPath: url.path) else { return false }
        return AVURLAsset(url: url).assetCache?.isPlayableOffline == true
        #else
        return false
        #endif
    }

    var canDownload: Bool { remoteURL != nil && !isOffline }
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

    mutating func associate(with id: String?) throws {
        guard transferID == nil else { throw MediaError.inProgress }
        if let id, YouTube.videoID(id) != id { throw MediaError.badAssociation }
        videoID = id
    }

    private static var libraryRoot: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .standardizedFileURL.resolvingSymlinksInPath()
    }

    // The system chooses the package folder and name. Store the components
    // below this app's Library, never a device-specific container identifier.
    // Normalize directory suffixes and Foundation's /private/var aliases.
    private static func components(_ url: URL) -> [String] {
        url.standardizedFileURL.pathComponents.filter { $0 != "/" && !$0.isEmpty }
    }

    var packageURL: URL? {
        guard isHLS, let parts = hlsPackage, (2...12).contains(parts.count),
              parts.last?.lowercased().hasSuffix(".movpkg") == true else { return nil }
        var url = Self.libraryRoot
        for part in parts {
            guard !part.isEmpty, part != ".", part != "..", !part.contains("/"),
                  !part.contains("\\"), !part.contains("\0") else { return nil }
            url.appendPathComponent(part, isDirectory: true)
            guard Self.components(url.resolvingSymlinksInPath()) == Self.components(url) else { return nil }
        }
        return url
    }

    mutating func setPackage(_ location: URL?) throws {
        guard let location else { hlsPackage = nil; return }
        guard location.isFileURL, ["", "localhost"].contains(location.host ?? "") else {
            throw MediaError.packageLocation
        }
        let root = Self.components(Self.libraryRoot)
        let path = Self.components(location.standardizedFileURL.resolvingSymlinksInPath())
        guard path.starts(with: root) else { throw MediaError.packageLocation }
        let previous = hlsPackage
        hlsPackage = Array(path.dropFirst(root.count))
        guard let restored = packageURL, Self.components(restored) == path else {
            hlsPackage = previous
            throw MediaError.packageLocation
        }
    }

    // Validate provider playlists only. AVFoundation chooses the rendition and
    // handles the media. No media segments or protection data are downloaded here.
    static func hlsChildren(in text: String, at base: URL) throws -> [URL] {
        try checkHost(base)
        let lines = text.split(whereSeparator: { $0.isNewline }).map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.first == "#EXTM3U" else { throw MediaError.invalidResponse }
        var playlists = [URL]()
        var variant = false
        var segment = false
        var hasMedia = false
        func checked(_ value: String) throws -> URL {
            guard !value.contains("\\"), !value.contains("{$"),
                  let url = URL(string: value, relativeTo: base)?.absoluteURL else { throw MediaError.invalidLink }
            try checkHost(url)
            return url
        }
        for line in lines where !line.isEmpty {
            if line.hasPrefix("#EXT-X-KEY:") || line.hasPrefix("#EXT-X-SESSION-KEY:") ||
                line.hasPrefix("#EXT-X-CONTENT-STEERING:") || line.hasPrefix("#EXT-X-DEFINE:") ||
                line.hasPrefix("#EXT-X-PART:") || line.hasPrefix("#EXT-X-PLAYLIST-TYPE:EVENT") {
                throw MediaError.unsupportedHLS
            }
            if line.hasPrefix("#EXT-X-STREAM-INF:") || line.hasPrefix("#EXTINF:") {
                guard !variant, !segment else { throw MediaError.invalidResponse }
                segment = line.hasPrefix("#EXTINF:")
                variant = !segment
                continue
            }
            if !line.hasPrefix("#") {
                let url = try checked(line)
                if variant { playlists.append(url); variant = false }
                else if segment { hasMedia = true; segment = false }
                else { throw MediaError.invalidResponse }
            } else if line.hasPrefix("#EXT-X-"), let start = line.range(of: "URI=\"")?.upperBound {
                guard let end = line[start...].firstIndex(of: "\"") else { throw MediaError.invalidResponse }
                let url = try checked(String(line[start..<end]))
                if line.hasPrefix("#EXT-X-MEDIA:") || line.hasPrefix("#EXT-X-I-FRAME-STREAM-INF:") ||
                    line.hasPrefix("#EXT-X-IMAGE-STREAM-INF:") { playlists.append(url) }
            }
        }
        guard !variant, !segment, playlists.count <= 128 else { throw MediaError.unsupportedHLS }
        if hasMedia {
            guard playlists.isEmpty, lines.contains("#EXT-X-ENDLIST") else { throw MediaError.unsupportedHLS }
        } else if playlists.isEmpty { throw MediaError.unsupportedHLS }
        return playlists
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
    case inProgress, unsupportedHLS, packageLocation

    var errorDescription: String? {
        switch self {
        case .inProgress: return "Wait for the download to finish or cancel it before changing the attached video."
        case .packageLocation: return "Flow could not verify the location iOS assigned to this offline video."
        case .unsupportedHLS: return "Only unprotected, on-demand HLS from supported providers can be saved offline."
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
