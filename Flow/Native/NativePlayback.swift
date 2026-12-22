// SPDX-License-Identifier: GPL-3.0-only
// iOS playback adapter for Flow Android Client, https://github.com/Flow-Tube/Flow
import AVFoundation
import Combine
import Foundation
import MediaPlayer
import Network

/// One session for the full player, mini player, and lock screen. Its lifetime is
/// independent of the view presenting a particular AVPlayerViewController.
@MainActor
final class NativePlayback: NSObject, ObservableObject {
    let player = AVPlayer()
    @Published private(set) var current: MediaAsset?
    @Published private(set) var seconds = 0.0
    @Published private(set) var duration = 0.0
    @Published private(set) var playing = false
    @Published private(set) var loading = false
    @Published private(set) var issue: String?
    @Published private(set) var liveQualityHeight: Int?
    @Published private(set) var recentBitrate: Double = 0
    private let pathMonitor = NWPathMonitor()
    private var connection = 0
    private var failedSongs = [Bool]()
    private var lastSize: CGSize = .zero
    @Published var presented = false
    @Published var recordHistory = true
    @Published var repeatAll = false {
        didSet { updateNowPlaying() }
    }
    @Published private var queue = [MediaAsset]()

    private weak var library: Library?
    private var watchVideos = [UUID: Video]()
    private var musicSelection = false
    private var lastVisited = 0
    private var positionKey = "nativePositions"
    var completed: Bool { finished }
    @Published private var positions = [String: Double]() {
        didSet { UserDefaults.standard.set(positions, forKey: positionKey) }
    }
    var hasHistory: Bool { !positions.isEmpty }

    private var index = 0
    private var nextIndex: Int? {
        guard !queue.isEmpty else { return nil }
        return NativePolicy.nextIndex(count: queue.count, current: index, loop: repeatAll)
    }
    var canNext: Bool { nextIndex != nil }
    var canPrevious: Bool { queue.indices.contains(index - 1) }

    private var background = false
    private var handoffTime: Double?
    var playingLocalFile: Bool {
        (player.currentItem?.asset as? AVURLAsset)?.url.isFileURL == true
    }
    private var backgroundAllowed = false
    private var resumeOnInterruptionEnd = false
    private var pausedAt: Date?
    private var wantsPlay = false
    private var ready = false
    @Published private var finished = false
    private var lastSave = Date.distantPast
    private var playerObservation: NSKeyValueObservation?
    private var itemObservation: NSKeyValueObservation?
    private var periodic: Any?
    private var commands = [(MPRemoteCommand, Any)]()
    private var notifications = [NSObjectProtocol]()

    override init() {
        super.init()
        positions = UserDefaults.standard.dictionary(forKey: positionKey) as? [String: Double] ?? [:]
        // Store a recent estimate per connection type, never the network name.
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let type = path.usesInterfaceType(.wifi) ? 2 : path.usesInterfaceType(.cellular) ? 3 :
                path.usesInterfaceType(.wiredEthernet) ? 1 : 0
            DispatchQueue.main.async {
                self?.connection = type
                self?.recentBitrate = NativePolicy.bandwidth(network: type)
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "flow.playback.network"))
        // AVKit can change the rate and time directly through its transport controls.
        playerObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.transportChanged() }
        }
        periodic = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 600),
                                                  queue: .main) { [weak self] _ in
            DispatchQueue.main.async { self?.tick() }
        }
        observe(.AVPlayerItemDidPlayToEndTime) { playback, note in
            guard let item = note.object as? AVPlayerItem, item === playback.player.currentItem else { return }
            playback.ended()
        }
        observe(.AVPlayerItemNewAccessLogEntry) { playback, note in
            guard let item = note.object as? AVPlayerItem, item === playback.player.currentItem,
                  !playback.playingLocalFile, let sample = item.accessLog()?.events.last?.observedBitrate,
                  sample.isFinite, sample > 0 else { return }
            playback.recentBitrate = NativePolicy.bandwidth(network: playback.connection, sample: sample)
        }
        observe(.AVPlayerItemFailedToPlayToEndTime) { playback, note in
            guard let item = note.object as? AVPlayerItem, item === playback.player.currentItem else { return }
            playback.sourceFailed("Playback stopped. Check the media file or network connection and try again.")
        }
        observe(AVAudioSession.interruptionNotification) { playback, note in
            playback.interruption(note)
        }
        observe(AVAudioSession.routeChangeNotification) { playback, note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            if raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                playback.pause()
            }
        }
    }

    deinit {
        pathMonitor.cancel()
        if let periodic { player.removeTimeObserver(periodic) }
        for token in notifications { NotificationCenter.default.removeObserver(token) }
        for (command, token) in commands { command.removeTarget(token) }
    }

    private func observe(_ name: Notification.Name, action: @escaping @MainActor (NativePlayback, Notification) -> Void) {
        let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
            DispatchQueue.main.async {
                if let self { action(self, note) }
            }
        }
        notifications.append(token)
    }

    // MARK: - Transport

    func bind(to library: Library) {
        guard self.library !== library else { return }
        let old = self.library
        stop()
        old?.cancelOpening()
        old?.playback = nil
        old?.flush()
        self.library = library
        positionKey = library.profileID == "default" ? "nativePositions" : "nativePositions-" + library.profileID
        positions = UserDefaults.standard.dictionary(forKey: positionKey) as? [String: Double] ?? [:]
    }

    // Mirror Flow's LocalCopySource on queue changes and download completion.
    // Preserve previous/next navigation, but never jump over a web-only entry.
    func syncWatchQueue() {
        guard let current, watchVideos[current.id] != nil, let library else { return }
        let active = MediaStore.shared.assets
        var sources = Dictionary(active.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if UserDefaults.standard.object(forKey: "publisherStreams") as? Bool != false {
            for source in PublisherMedia.all {
                for item in source.renditions where sources[item.id] == nil { sources[item.id] = item }
            }
        }
        var resolved = [MediaAsset]()
        var currentIndex = 0
        let retained = library.data.queue.isEmpty ? lastVisited : index
        for (slot, item) in queue.prefix(retained + 1).enumerated() {
            if slot == index {
                currentIndex = resolved.count
                resolved.append(current)
            } else if let stored = sources[item.id], stored.videoID == item.videoID, stored.playbackURL != nil {
                resolved.append(stored)
            }
        }
        index = currentIndex
        lastVisited = max(0, resolved.count - 1)
        var videos = [UUID: Video]()
        for item in resolved { videos[item.id] = watchVideos[item.id] }
        for video in library.data.queue where video.id != current.videoID {
            guard let source = library.preferredCopy(for: video.id) else { break }
            // A viewer may explicitly add a previously played video again.
            resolved.append(source)
            videos[source.id] = video
        }
        watchVideos = videos
        if queue != resolved { queue = resolved }
        updateNowPlaying()
    }

    func play(_ asset: MediaAsset, queue items: [MediaAsset] = [],
              watching video: Video? = nil, asMusic: Bool = false) {
        library?.cancelOpening()
        failedSongs.removeAll()
        saveProgress()
        watchVideos = [:]
        if let video, asset.videoID == video.id { watchVideos[asset.id] = video }
        musicSelection = asMusic
        var seen = Set<UUID>()
        queue = items.filter { $0.playbackURL != nil && seen.insert($0.id).inserted }
        if let slot = queue.firstIndex(where: { $0.id == asset.id }) {
            queue[slot] = asset
            index = slot
        } else {
            queue.insert(asset, at: 0)
            index = 0
        }
        lastVisited = index
        presented = true
        if current?.id == asset.id, current?.playbackURL == asset.playbackURL,
           current?.videoID == asset.videoID, issue == nil {
            selectWatchVideo(asset)
            resume()
            updateNowPlaying()
        } else {
            loadCurrent(savePrevious: false)
        }
    }

    func next() {
        guard let slot = nextIndex, queue.indices.contains(slot) else { return }
        index = slot
        loadCurrent()
    }

    func previous() {
        guard canPrevious else { return }
        index -= 1
        loadCurrent()
    }

    func retry() {
        failedSongs.removeAll()
        if current != nil { loadCurrent() }
    }

    func setLiveQuality(_ height: Int) {
        guard (0...4320).contains(height), liveWindow != nil else { return }
        liveQualityHeight = height
        applyLiveQuality()
    }

    private func applyLiveQuality() {
        guard liveWindow != nil, let current, let item = player.currentItem else { return }
        let size = item.presentationSize
        lastSize = size
        let height = min(4320, max(0, UserDefaults.standard.integer(forKey: "nativeResolution")))
        let key = current.id.uuidString
        let limit = NativePolicy.liveQuality(videoID: key, pickID: liveQualityHeight == nil ? nil : key,
            pickHeight: liveQualityHeight, height: height, offered: [], portrait: size.height > size.width)
        // Bound the short edge as on Android. Never pass an unbounded Int32 to AVFoundation.
        item.preferredMaximumResolution = limit.height == 0 ? .zero :
            CGSize(width: CGFloat(min(limit.width, 16384)), height: CGFloat(min(limit.maxHeight, 16384)))
    }

    // Keep transport position and pause state when the user switches a running
    // stream to the verified local package. No new watch session or history read.
    func useDownload() {
        guard let current, !playingLocalFile, !finished,
              MediaStore.shared.assets.contains(where: { $0.id == current.id && $0.isOffline }) else { return }
        let time = player.currentTime().seconds
        let start = time.isFinite ? max(0, time) : seconds
        let shouldPlay = wantsPlay || playing
        loadCurrent()
        handoffTime = start
        wantsPlay = shouldPlay && (!background || backgroundAllowed)
    }

    func toggle() {
        if playing || wantsPlay { pause() } else { resume() }
    }

    func pause() {
        guard current != nil else { return }
        resumeOnInterruptionEnd = false
        wantsPlay = false
        if playing { pausedAt = Date() }
        player.pause()
        playing = false
        loading = !ready && issue == nil
        saveProgress()
        updateNowPlaying()
    }

    func seek(to position: Double) {
        guard ready, duration > 0, position.isFinite else { return }
        finished = false
        pausedAt = nil
        seconds = NativePolicy.seek(position: position, duration: duration)
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
        updateNowPlaying()
    }

    func stop() {
        guard current != nil else { return }
        saveProgress()
        detach()
        current = nil
        liveQualityHeight = nil
        failedSongs.removeAll()
        library?.current = nil
        watchVideos.removeAll()
        presented = false
        queue.removeAll()
        index = 0
        for (command, token) in commands { command.removeTarget(token) }
        commands.removeAll()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func forget(_ id: UUID) {
        if current?.id == id {
            stop()
        } else {
            for removed in queue.indices.reversed() where queue[removed].id == id {
                queue.remove(at: removed)
                if removed < index { index -= 1 }
                if removed <= lastVisited { lastVisited = max(0, lastVisited - 1) }
            }
            watchVideos[id] = nil
            updateNowPlaying()
        }
        positions.removeValue(forKey: id.uuidString)
    }

    func clearHistory() { positions.removeAll() }

    private func detach() {
        itemObservation = nil
        handoffTime = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        ready = false
        wantsPlay = false
        resumeOnInterruptionEnd = false
        finished = false
        playing = false
        loading = false
        issue = nil
        seconds = 0
        duration = 0
        pausedAt = nil
        lastSave = .distantPast
    }

    private func selectWatchVideo(_ asset: MediaAsset) {
        guard let video = watchVideos[asset.id], video.id == asset.videoID else {
            library?.current = nil
            return
        }
        library?.selectVideo(video, asMusic: musicSelection)
        syncWatchQueue()
    }

    private func loadCurrent(savePrevious: Bool = true) {
        guard queue.indices.contains(index) else { return }
        if savePrevious { saveProgress() }
        lastVisited = max(lastVisited, index)
        detach()
        // A queued link may have finished downloading during the previous item.
        let asset = MediaStore.shared.assets.first { $0.id == queue[index].id } ?? queue[index]
        queue[index] = asset
        if current?.id != asset.id { liveQualityHeight = nil }
        lastSize = .zero
        current = asset
        selectWatchVideo(asset)
        setBackground(background)
        guard let url = asset.playbackURL else {
            fail("This item is unavailable. Import it again or check its link.")
            return
        }
        installCommands()
        let item = AVPlayerItem(url: url)
        player.defaultRate = Float(NativePolicy.playbackRate(music: asset.isAudio || musicSelection))
        if !url.isFileURL {
            let prefs = UserDefaults.standard
            item.preferredForwardBufferDuration = min(120, max(0, prefs.double(forKey: "nativeBufferSeconds")))
            item.preferredPeakBitRate = min(200, max(0, prefs.double(forKey: "nativePeakBitRate"))) * 1_000_000
            let height = CGFloat(min(4320, max(0, prefs.integer(forKey: "nativeResolution"))))
            if height > 0 {
                item.preferredMaximumResolution = CGSize(width: (height * 16 / 9).rounded(), height: height)
            }
        }
        loading = true
        wantsPlay = !background || backgroundAllowed
        player.replaceCurrentItem(with: item)
        itemObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            DispatchQueue.main.async { self?.statusChanged(item, requested: asset.id) }
        }
        updateNowPlaying()
    }

    private func statusChanged(_ item: AVPlayerItem, requested: UUID) {
        guard item === player.currentItem else { return }
        if item.status == .failed {
            sourceFailed("This media couldn’t be opened. Check that the file or stream is available and supported on iOS.")
            return
        }
        guard item.status == .readyToPlay, let current, issue == nil,
              NativePolicy.acceptLoad(requested: requested, player: current.id,
                  selected: queue.indices.contains(index) ? queue[index].id : nil, prepared: ready) else { return }
        ready = true
        loading = false
        duration = item.duration.seconds.isFinite ? max(0, item.duration.seconds) : 0
        applyLiveQuality()
        let watchPosition = watchVideos[current.id].flatMap { library?.data.positions[$0.id]?.seconds }
        if let handoffTime {
            self.handoffTime = nil
            seek(to: handoffTime)
        } else if recordHistory, !DeepFlow.active, let position = positions[current.id.uuidString] ?? watchPosition {
            let start = NativePolicy.start(position: position, duration: duration, audio: current.isAudio)
            if start > 0 { seek(to: start) }
        }
        if wantsPlay { resume() }
        updateNowPlaying()
    }

    private func resume() {
        guard current != nil, !background || backgroundAllowed else { return }
        if issue != nil {
            retry()
            return
        }
        wantsPlay = true
        guard ready else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
        } catch {
            fail("Flow couldn’t start audio. Try again when the other audio session has ended.")
            return
        }
        if finished { seek(to: 0) }
        player.play()
        transportChanged()
    }

    private func transportChanged() {
        guard ready, issue == nil else { return }
        let active = player.timeControlStatus != .paused
        if active && background && !backgroundAllowed {
            pause()
            return
        }
        loading = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
        wantsPlay = active
        if active && !playing {
            finished = false
            if let pausedAt {
                let rewind = Double(UserDefaults.standard.integer(forKey: "resumeRewind"))
                let target = NativePolicy.rewind(position: seconds, paused: -pausedAt.timeIntervalSinceNow,
                                                 seconds: rewind, isLive: duration <= 0)
                if target < seconds { seek(to: target) }
            }
            self.pausedAt = nil
        } else if !active && playing {
            pausedAt = Date()
            saveProgress()
        }
        playing = active
        updateNowPlaying()
    }

    private func tick() {
        guard ready, let item = player.currentItem, issue == nil else { return }
        if current?.isHLS == true, item.duration.isIndefinite, item.presentationSize != lastSize {
            applyLiveQuality()
        }
        let time = item.currentTime().seconds
        if time.isFinite && time > 0 && player.timeControlStatus == .playing { failedSongs.removeAll() }
        if time.isFinite { seconds = max(0, time) }
        let total = item.duration.seconds
        if total.isFinite && duration != total {
            duration = max(0, total)
            updateNowPlaying()
        }
        if playing && Date().timeIntervalSince(lastSave) >= 5 {
            saveProgress()
            updateNowPlaying()
        }
    }

    private func saveProgress() {
        guard recordHistory, !DeepFlow.active, ready, !finished, duration > 0, let current else { return }
        let time = player.currentTime().seconds
        guard time.isFinite, time > 0 else { return }
        seconds = time
        lastSave = Date()
        if let video = watchVideos[current.id], video.id == current.videoID {
            library?.record(video, seconds: time, duration: duration)
        }
        // Unsaved publisher entries have a session-only asset ID. Their
        // watch history is already keyed by the durable video ID above.
        if PublisherMedia.credit(for: current) != nil,
           !MediaStore.shared.assets.contains(where: { $0.id == current.id }) { return }
        let saved = NativePolicy.start(position: time, duration: duration, audio: current.isAudio)
        if saved > 0 {
            positions[current.id.uuidString] = saved
        } else if positions[current.id.uuidString] != nil {
            positions.removeValue(forKey: current.id.uuidString)
        }
    }

    private func ended() {
        guard !finished, let current else { return }
        finished = true
        wantsPlay = false
        playing = false
        loading = false
        pausedAt = nil
        if recordHistory, !DeepFlow.active {
            positions.removeValue(forKey: current.id.uuidString)
            if let video = watchVideos[current.id], video.id == current.videoID, duration > 0 {
                library?.record(video, seconds: duration, duration: duration)
            }
        }
        syncWatchQueue()
        if canNext {
            next()
        } else if watchVideos[current.id] != nil,
                  let (video, asset) = library?.nextNativePick(excluding: Set(watchVideos.values.map(\.id))) {
            watchVideos[asset.id] = video
            queue.append(asset)
            next()
        } else {
            updateNowPlaying()
        }
    }

    private func sourceFailed(_ message: String) {
        guard issue == nil else { return }
        // Only switch between known MP4 editions from the same publisher.
        // The ordered list ends at 360p, so recovery cannot loop or switch hosts.
        if !playingLocalFile, !finished, let current, queue.indices.contains(index),
           queue[index].id == current.id, let source = PublisherMedia.credit(for: current),
           let lower = source.lowerQuality(after: current) {
            let target = handoffTime ?? (seconds > 0 ? seconds : nil)
            let playAfterLoad = wantsPlay || playing
            let alternative = MediaStore.shared.assets.first {
                $0.remoteURL == lower.remoteURL && $0.videoID == lower.videoID
            } ?? lower
            watchVideos[alternative.id] = watchVideos[current.id]
            queue[index] = alternative
            loadCurrent(savePrevious: false)
            handoffTime = target
            wantsPlay = playAfterLoad && (!background || backgroundAllowed)
            return
        }
        if musicSelection, wantsPlay, canNext, !finished, (!background || backgroundAllowed),
           UserDefaults.standard.bool(forKey: "playNext") {
            failedSongs.append(false)
            if NativePolicy.canSkipFailedSong(index: index, position: seconds, ids: queue.map { $0.id.uuidString },
                                              failures: failedSongs) {
                next()
                return
            }
        }
        fail(message)
    }

    private func fail(_ message: String) {
        issue = message
        loading = false
        pause()
    }

    // MARK: - Audio session

    func setBackground(_ background: Bool) {
        self.background = background
        let enabled = UserDefaults.standard.object(forKey: "nativeBackground") as? Bool ?? true
        backgroundAllowed = NativePolicy.keepBackground(enabled: enabled, active: current != nil)
        player.audiovisualBackgroundPlaybackPolicy = backgroundAllowed ? .continuesIfPossible : .pauses
        if background {
            saveProgress()
            if !backgroundAllowed { pause() }
        }
    }

    private func interruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let kind = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch kind {
        case .began:
            let resume = wantsPlay || playing
            pause()
            resumeOnInterruptionEnd = resume
        case .ended:
            let flags = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let shouldResume = AVAudioSession.InterruptionOptions(rawValue: flags).contains(.shouldResume)
            if resumeOnInterruptionEnd && shouldResume { resume() }
            resumeOnInterruptionEnd = false
        @unknown default:
            break
        }
    }

    // MARK: - Lock screen and headset controls

    private func installCommands() {
        guard commands.isEmpty else { return }
        let center = MPRemoteCommandCenter.shared()
        bind(center.playCommand) { engine, _ in engine.resume() }
        bind(center.pauseCommand) { engine, _ in engine.pause() }
        bind(center.togglePlayPauseCommand) { engine, _ in engine.toggle() }
        bind(center.nextTrackCommand) { engine, _ in engine.next() }
        bind(center.previousTrackCommand) { engine, _ in engine.previous() }
        bind(center.changePlaybackPositionCommand) { engine, event in
            if let seek = event as? MPChangePlaybackPositionCommandEvent { engine.seek(to: seek.positionTime) }
        }
    }

    private func bind(_ command: MPRemoteCommand, action: @escaping @MainActor (NativePlayback, MPRemoteCommandEvent) -> Void) {
        command.isEnabled = true
        let token = command.addTarget { [weak self] event in
            DispatchQueue.main.async {
                if let self { action(self, event) }
            }
            return .success
        }
        commands.append((command, token))
    }

    private func updateNowPlaying() {
        guard let current else { return }
        let center = MPRemoteCommandCenter.shared()
        center.nextTrackCommand.isEnabled = canNext
        center.previousTrackCommand.isEnabled = canPrevious
        center.changePlaybackPositionCommand.isEnabled = duration > 0
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: current.title,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: seconds,
            MPNowPlayingInfoPropertyPlaybackRate: playing && !loading ? Double(player.rate) : 0,
            MPNowPlayingInfoPropertyPlaybackQueueIndex: index,
            MPNowPlayingInfoPropertyPlaybackQueueCount: queue.count
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        if let video = watchVideos[current.id] {
            info[MPMediaItemPropertyTitle] = video.title
            info[MPMediaItemPropertyArtist] = video.channel
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
