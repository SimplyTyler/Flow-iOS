// SPDX-License-Identifier: GPL-3.0-only
import AVFoundation
import Foundation

/// Inspects provider manifests and completed packages. AVFoundation alone selects
/// renditions, fetches media and owns the download's location.
enum HLSStore {
    private final class RedirectCheck: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            guard let url = request.url, (try? MediaAsset.link(url.absoluteString)) != nil else {
                completionHandler(nil)
                return
            }
            completionHandler(request)
        }
    }

    static func prepare(_ url: URL) async throws -> AVURLAsset {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForResource = 30
        let session = URLSession(configuration: configuration, delegate: RedirectCheck(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        // Bound the work for a malformed or recursive set of playlists. Require
        // finite, unprotected media in every advertised variant and alternate.
        var pending = [url]
        var visited = Set<URL>()
        var budget = 8 * 1024 * 1024
        var foundMedia = false
        while let next = pending.popLast() {
            try Task.checkCancellation()
            guard visited.insert(next).inserted else { continue }
            guard visited.count <= 64 else { throw MediaError.unsupportedHLS }
            let (bytes, response) = try await session.bytes(from: next)
            guard let http = response as? HTTPURLResponse, let base = http.url else {
                throw MediaError.invalidResponse
            }
            guard http.statusCode == 200 else { throw MediaError.server(http.statusCode) }
            let limit = min(budget, 2 * 1024 * 1024)
            guard http.expectedContentLength <= Int64(limit) else { throw MediaError.unsupportedHLS }
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else { throw MediaError.unsupportedHLS }
                data.append(byte)
            }
            budget -= data.count
            guard let manifest = String(data: data, encoding: .utf8) else { throw MediaError.invalidResponse }
            let children = try MediaAsset.hlsChildren(in: manifest, at: base)
            if children.isEmpty { foundMedia = true }
            pending.append(contentsOf: children)
        }
        guard foundMedia else { throw MediaError.unsupportedHLS }
        let asset = AVURLAsset(url: url)
        try await checkMedia(asset)
        return asset
    }

    private static func checkMedia(_ asset: AVURLAsset) async throws {
        let (playable, protected, duration) = try await asset.load(.isPlayable, .hasProtectedContent, .duration)
        guard playable, !protected, duration.seconds.isFinite, duration.seconds > 0 else {
            throw MediaError.unsupportedHLS
        }
    }

    static func validate(_ item: MediaAsset) async throws -> MediaAsset {
        guard let url = item.packageURL else { throw MediaError.incomplete }
        let asset = AVURLAsset(url: url)
        guard asset.assetCache?.isPlayableOffline == true else { throw MediaError.incomplete }
        try await checkMedia(asset)
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey]
        guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        else { throw MediaError.incomplete }
        var length: Int64 = 0
        while let file = files.nextObject() as? URL {
            let values = try file.resourceValues(forKeys: keys)
            if values.isSymbolicLink == true { continue }
            if values.isRegularFile == true { length += Int64(values.fileSize ?? 0) }
        }
        guard length > 0 else { throw MediaError.incomplete }
        var verified = item
        if let tracks = try? await asset.load(.tracks), !tracks.isEmpty {
            verified.isAudio = !tracks.contains { $0.mediaType == .video }
        }
        verified.byteCount = length
        verified.transferID = nil
        return verified
    }
}
