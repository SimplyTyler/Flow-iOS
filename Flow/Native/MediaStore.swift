// SPDX-License-Identifier: GPL-3.0-only
// Native counterparts to Flow's DownloadStaging, DownloadValidator and LocalCopySource.
import AVFoundation
import SwiftUI

@MainActor
final class MediaStore: NSObject, ObservableObject, URLSessionDownloadDelegate, AVAssetDownloadDelegate {
    static let shared = MediaStore()
    static let sessionIdentifier = (Bundle.main.bundleIdentifier ?? "io.github.simplytyler.flow") + ".downloads"
    static let hlsSessionIdentifier = sessionIdentifier + ".hls"

    @Published private(set) var assets: [MediaAsset] = []
    @Published private(set) var progress: [UUID: Double] = [:]
    @Published var issue: String?

    private let catalog = MediaAsset.directory.appendingPathComponent("Catalog.json")
    private var transfers: [UUID: URLSessionTask] = [:]
    private var validating = Set<UUID>()
    private var checkedBytes: [UUID: Int64] = [:]
    private var preparing: [UUID: Task<Void, Never>] = [:]
    private var eventsDelivered = Set<String>()
    private var completions: [String: [() -> Void]] = [:]
    private var readOnly = false

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
        config.sessionSendsLaunchEvents = true
        config.httpMaximumConnectionsPerHost = 3
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        // Callbacks on the serial main queue allow us to move Apple's temporary file
        // synchronously and keep the download catalog isolated to the main actor.
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    private lazy var hlsSession: AVAssetDownloadURLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.hlsSessionIdentifier)
        config.sessionSendsLaunchEvents = true
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        return AVAssetDownloadURLSession(configuration: config, assetDownloadDelegate: self, delegateQueue: .main)
    }()

    private override init() {
        super.init()
        do {
            var directory = MediaAsset.directory
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            if FileManager.default.fileExists(atPath: catalog.path) {
                assets = try JSONDecoder().decode([MediaAsset].self, from: Data(contentsOf: catalog))
            }
            for asset in assets where asset.transferID != nil { progress[asset.id] = 0 }
        } catch {
            readOnly = true
            issue = "Flow couldn’t open the media library. Existing files have been kept."
        }
        let direct = Set(assets.filter { !$0.isHLS }.compactMap(\.transferID))
        let hls = Set(assets.filter { $0.isHLS }.compactMap(\.transferID))
        session.getAllTasks { [weak self] tasks in
            DispatchQueue.main.async { self?.restore(tasks, pending: direct, hls: false) }
        }
        hlsSession.getAllTasks { [weak self] tasks in
            DispatchQueue.main.async { self?.restore(tasks, pending: hls, hls: true) }
        }
    }

    private func save(_ updated: [MediaAsset]) throws {
        guard !readOnly else { throw MediaError.storage }
        do {
            try JSONEncoder().encode(updated).write(to: catalog, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            assets = updated
        } catch { throw MediaError.storage }
    }

    private func upsert(_ asset: MediaAsset) throws {
        var updated = assets
        if let index = updated.firstIndex(where: { $0.id == asset.id }) {
            updated[index] = asset
        } else {
            updated.insert(asset, at: 0)
        }
        try save(updated)
    }

    @discardableResult
    func add(url: String, title: String, videoID: String? = nil) throws -> MediaAsset {
        let source = try MediaAsset.link(url)
        if let existing = assets.first(where: { $0.remoteURL == source && $0.videoID == videoID }) {
            return existing
        }
        let asset = try MediaAsset(source: source, title: title, videoID: videoID)
        try upsert(asset)
        return asset
    }

    @discardableResult
    func associate(_ asset: MediaAsset, with videoID: String?) throws -> MediaAsset {
        guard var current = assets.first(where: { $0.id == asset.id }) else { throw MediaError.unreadable }
        try current.associate(with: videoID)
        try upsert(current)
        return current
    }

    @discardableResult
    func importFile(_ url: URL, title: String, videoID: String? = nil) async throws -> MediaAsset {
        guard url.isFileURL else { throw MediaError.invalidLink }
        let asset = try MediaAsset(source: url, title: title, videoID: videoID)
        let staging = stagedURL(asset, token: UUID())
        defer { try? FileManager.default.removeItem(at: staging) }
        try await Self.copyFile(url, to: staging)
        let verified = try await Self.validate(asset, at: staging)
        try Task.checkCancellation()
        try commit(verified, from: staging)
        return verified
    }

    nonisolated private static func copyFile(_ url: URL, to target: URL) async throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var readError: Error?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { file in
            do {
                let info = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
                guard info.isRegularFile == true, info.isSymbolicLink != true else { throw MediaError.unreadable }
                try checkCapacity(remaining: Int64(info.fileSize ?? 0))
                try FileManager.default.copyItem(at: file, to: target)
            } catch { readError = error }
        }
        if let error = coordinationError { throw error }
        if let error = readError { throw error }
    }

    nonisolated private static func checkCapacity(remaining: Int64) throws {
        let values = try? MediaAsset.directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        try MediaAsset.checkSpace(available: values?.volumeAvailableCapacityForImportantUsage, remaining: remaining)
    }

    nonisolated private static func validate(_ asset: MediaAsset, at file: URL) async throws -> MediaAsset {
        let length = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard length > 0 else { throw MediaError.incomplete }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let prefix = try handle.read(upToCount: 64) ?? Data()
        // A renamed HLS playlist can appear playable online but won't work offline.
        let header = String(decoding: prefix, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !header.contains("#EXTM3U"), !header.hasPrefix("<") else { throw MediaError.invalidResponse }
        let item = AVURLAsset(url: file)
        let (playable, tracks, duration) = try await item.load(.isPlayable, .tracks, .duration)
        let video = tracks.contains { $0.mediaType == .video }
        let audio = tracks.contains { $0.mediaType == .audio }
        guard playable, audio || video, duration.seconds.isFinite, duration.seconds > 0 else {
            throw MediaError.unreadable
        }
        var verified = asset
        verified.isAudio = !video
        verified.byteCount = Int64(length)
        verified.transferID = nil
        return verified
    }

    private func stagedURL(_ asset: MediaAsset, token: UUID) -> URL {
        MediaAsset.directory.appendingPathComponent(token.uuidString + ".part")
            .appendingPathExtension(asset.fileExtension)
    }

    private func commit(_ asset: MediaAsset, from staging: URL) throws {
        let fm = FileManager.default
        try fm.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                             ofItemAtPath: staging.path)
        try fm.moveItem(at: staging, to: asset.localURL)
        do {
            try upsert(asset)
        } catch {
            try? fm.removeItem(at: asset.localURL)
            throw error
        }
    }

    func download(_ asset: MediaAsset) {
        // A bundled match stays out of the personal library until the viewer saves it.
        let publisher = PublisherMedia.credit(for: asset)?.asset
        guard var item = assets.first(where: { $0.id == asset.id }) ?? (publisher == asset ? publisher : nil),
              item.canDownload,
              item.transferID == nil, let url = item.remoteURL else { return }
        do {
            try Self.checkCapacity(remaining: 0)
            _ = try MediaAsset.link(url.absoluteString)
            if item.isHLS {
                try removePackage(item)
                try item.setPackage(nil)
                item.byteCount = 0
            }
            let token = UUID()
            item.transferID = token
            try upsert(item)
            if item.isHLS {
                prepareHLS(item, url: url, token: token)
                return
            }
            let task = session.downloadTask(with: url)
            task.taskDescription = token.uuidString
            transfers[token] = task
            progress[item.id] = 0
            task.resume()
        } catch { issue = error.localizedDescription }
    }

    private func prepareHLS(_ item: MediaAsset, url: URL, token: UUID) {
        progress[item.id] = 0
        preparing[token] = Task {
            defer { preparing[token] = nil }
            do {
                let asset = try await HLSStore.prepare(url)
                try Task.checkCancellation()
                guard assets.contains(where: { $0.transferID == token }) else { return }
                try Self.checkCapacity(remaining: 0)
                // The title becomes part of the system package filename. Keep the
                // filename independent of spaces, URL escapes and user input.
                let config = AVAssetDownloadConfiguration(asset: asset, title: item.id.uuidString)
                let task = hlsSession.makeAssetDownloadTask(downloadConfiguration: config)
                task.taskDescription = token.uuidString
                transfers[token] = task
                task.resume()
            } catch { endTransfer(token, error: error) }
        }
    }

    private func removePackage(_ item: MediaAsset) throws {
        guard let url = item.packageURL, FileManager.default.fileExists(atPath: url.path),
              !assets.contains(where: { $0.id != item.id && $0.packageURL == url }) else { return }
        try FileManager.default.removeItem(at: url)
    }

    func cancel(_ asset: MediaAsset) {
        if let token = assets.first(where: { $0.id == asset.id })?.transferID {
            endTransfer(token, error: nil)
        }
    }

    func remove(_ asset: MediaAsset) {
        guard let item = assets.first(where: { $0.id == asset.id }) else { return }
        do {
            try save(assets.filter { $0.id != item.id })
            if let token = item.transferID { clearTask(token, id: item.id) }
            if item.isHLS { try removePackage(item) }
            else if item.isOffline { try FileManager.default.removeItem(at: item.localURL) }
        } catch { issue = error.localizedDescription }
    }

    func removeDownload(_ asset: MediaAsset) {
        guard var item = assets.first(where: { $0.id == asset.id }), item.isOffline, item.remoteURL != nil else { return }
        do {
            if item.isHLS {
                try removePackage(item)
                try item.setPackage(nil)
            } else {
                try FileManager.default.removeItem(at: item.localURL)
            }
            item.byteCount = 0
            try upsert(item)
        } catch { issue = error.localizedDescription }
    }

    private func clearTask(_ token: UUID, id: UUID) {
        preparing.removeValue(forKey: token)?.cancel()
        transfers.removeValue(forKey: token)?.cancel()
        checkedBytes[token] = nil
        progress[id] = nil
    }

    private func endTransfer(_ token: UUID, error: Error?) {
        guard var item = assets.first(where: { $0.transferID == token }) else { return }
        clearTask(token, id: item.id)
        item.transferID = nil
        if item.isHLS {
            do {
                try removePackage(item)
                try item.setPackage(nil)
            } catch { issue = error.localizedDescription }
            item.byteCount = 0
        }
        if let error { issue = error.localizedDescription }
        do { try upsert(item) } catch { issue = error.localizedDescription }
    }

    private func restore(_ tasks: [URLSessionTask], pending: Set<UUID>, hls: Bool) {
        for task in tasks {
            guard let token = task.taskDescription.flatMap(UUID.init(uuidString:)),
                  let item = assets.first(where: { $0.transferID == token }), item.isHLS == hls,
                  !hls || (task as? AVAssetDownloadTask)?.urlAsset.url == item.remoteURL else {
                task.cancel()
                continue
            }
            transfers[token] = task
            progress[item.id] = max(0, min(1, task.progress.fractionCompleted))
            if task.state == .suspended { task.resume() }
        }
        for token in pending where transfers[token] == nil && !validating.contains(token) {
            guard let item = assets.first(where: { $0.transferID == token }) else { continue }
            if hls {
                validateHLS(item, token: token)
                continue
            }
            let staging = stagedURL(item, token: token)
            if FileManager.default.fileExists(atPath: staging.path) {
                validateTransfer(item, token: token, staging: staging)
            } else if FileManager.default.fileExists(atPath: item.localURL.path) {
                // The app stopped between moving the verified file and writing Catalog.json.
                validateTransfer(item, token: token, staging: item.localURL)
            } else {
                endTransfer(token, error: MediaError.incomplete)
            }
        }
    }

    private func received(_ task: URLSessionDownloadTask, at file: URL) {
        guard let token = task.taskDescription.flatMap(UUID.init(uuidString:)),
              let item = assets.first(where: { $0.transferID == token }) else { return }
        do {
            let bytes = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            try MediaAsset.checkResponse(task.response, bytes: Int64(bytes))
            let staging = stagedURL(item, token: token)
            try FileManager.default.moveItem(at: file, to: staging)
            validateTransfer(item, token: token, staging: staging)
        } catch { endTransfer(token, error: error) }
    }

    private func validateTransfer(_ item: MediaAsset, token: UUID, staging: URL) {
        guard validating.insert(token).inserted else { return }
        progress[item.id] = 1
        Task {
            var keepFile = false
            defer {
                if !keepFile { try? FileManager.default.removeItem(at: staging) }
                validating.remove(token)
                completeIfReady()
            }
            do {
                let verified = try await Self.validate(item, at: staging)
                guard assets.contains(where: { $0.transferID == token }) else { return }
                if staging == item.localURL {
                    try upsert(verified)
                } else {
                    try commit(verified, from: staging)
                }
                keepFile = true
                clearTask(token, id: item.id)
            } catch { endTransfer(token, error: error) }
        }
    }

    // Persist only AVFoundation's callback location. On iOS 18 the early callback
    // may arrive before the package exists. Neither callback alone proves completion.
    private func rememberPackage(_ task: AVAssetDownloadTask, location: URL) {
        guard let token = task.taskDescription.flatMap(UUID.init(uuidString:)),
              var item = assets.first(where: { $0.isHLS && $0.transferID == token }) else { return }
        do {
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.environment["FLOW_SMOKE_PHASE"] != nil {
                let report = URL.documentsDirectory.appendingPathComponent("package-location.txt")
                let components = location.pathComponents.suffix(4)
                let root = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].pathComponents.suffix(2)
                let detail = "File URL \(location.isFileURL), destination \(components), library \(root)"
                try? detail.write(to: report, atomically: true, encoding: .utf8)
            }
            #endif
            try item.setPackage(location)
            try upsert(item)
        } catch { endTransfer(token, error: error) }
    }

    private func validateHLS(_ item: MediaAsset, token: UUID) {
        guard validating.insert(token).inserted else { return }
        progress[item.id] = 1
        Task {
            defer {
                validating.remove(token)
                completeIfReady()
            }
            do {
                let verified = try await HLSStore.validate(item)
                guard assets.contains(where: { $0.transferID == token && $0.hlsPackage == item.hlsPackage })
                else { return }
                try upsert(verified)
                clearTask(token, id: item.id)
            } catch { endTransfer(token, error: error) }
        }
    }

    func finishBackgroundEvents(identifier: String, completionHandler: @escaping () -> Void) {
        guard identifier == Self.sessionIdentifier || identifier == Self.hlsSessionIdentifier
        else { completionHandler(); return }
        completions[identifier, default: []].append(completionHandler)
        completeIfReady()
    }

    private func completeIfReady() {
        guard validating.isEmpty else { return }
        for identifier in eventsDelivered.intersection(completions.keys) {
            eventsDelivered.remove(identifier)
            let handlers = completions.removeValue(forKey: identifier)
            handlers?.forEach { $0() }
        }
    }

    @available(iOS 18.0, *)
    nonisolated func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask,
                                willDownloadTo location: URL) {
        MainActor.assumeIsolated { rememberPackage(assetDownloadTask, location: location) }
    }

    nonisolated func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask,
                                didFinishDownloadingTo location: URL) {
        MainActor.assumeIsolated { rememberPackage(assetDownloadTask, location: location) }
    }

    nonisolated func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask,
                                didLoad timeRange: CMTimeRange, totalTimeRangesLoaded loadedTimeRanges: [NSValue],
                                timeRangeExpectedToLoad: CMTimeRange) {
        let expected = timeRangeExpectedToLoad.duration.seconds
        let loaded = loadedTimeRanges.reduce(0.0) { $0 + $1.timeRangeValue.duration.seconds }
        guard expected.isFinite, expected > 0, loaded.isFinite else { return }
        MainActor.assumeIsolated {
            guard let token = assetDownloadTask.taskDescription.flatMap(UUID.init(uuidString:)),
                  let item = assets.first(where: { $0.isHLS && $0.transferID == token }) else { return }
            let fraction = min(0.995, loaded / expected)
            guard fraction - (progress[item.id] ?? 0) >= 0.005 else { return }
            do {
                try Self.checkCapacity(remaining: 0)
                progress[item.id] = fraction
            } catch { endTransfer(token, error: error) }
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didFinishDownloadingTo location: URL) {
        MainActor.assumeIsolated { self.received(downloadTask, at: location) }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                                totalBytesExpectedToWrite: Int64) {
        MainActor.assumeIsolated {
            guard let token = downloadTask.taskDescription.flatMap(UUID.init(uuidString:)),
                  let item = assets.first(where: { $0.transferID == token }) else { return }
            do {
                if checkedBytes[token] == nil { try MediaAsset.checkResponse(downloadTask.response) }
                if checkedBytes[token] == nil || totalBytesWritten - (checkedBytes[token] ?? 0) >= 8 * 1024 * 1024 {
                    try Self.checkCapacity(remaining: max(0, totalBytesExpectedToWrite - totalBytesWritten))
                    checkedBytes[token] = totalBytesWritten
                }
                if totalBytesExpectedToWrite > 0 {
                    let fraction = min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
                    if fraction - (progress[item.id] ?? 0) >= 0.005 { progress[item.id] = fraction }
                }
            } catch { endTransfer(token, error: error) }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let token = task.taskDescription.flatMap(UUID.init(uuidString:)) else { return }
        MainActor.assumeIsolated {
            if let error { endTransfer(token, error: error) }
            else if task is AVAssetDownloadTask,
                    let item = assets.first(where: { $0.isHLS && $0.transferID == token }) {
                validateHLS(item, token: token)
            }
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated {
            guard let identifier = session.configuration.identifier else { return }
            eventsDelivered.insert(identifier)
            completeIfReady()
        }
    }
}
