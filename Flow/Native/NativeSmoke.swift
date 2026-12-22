// SPDX-License-Identifier: GPL-3.0-only
#if DEBUG && targetEnvironment(simulator)
import AVFoundation
import UIKit
import Foundation

/// Runs only when the simulator workflow supplies both launch variables. No
/// fixture, test endpoint, or test entry point ships in the device build.
@MainActor
enum NativeSmoke {
    private static var started = false

    private struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    static func runIfNeeded(media: MediaStore, playback: NativePlayback, library: Library) async {
        let env = ProcessInfo.processInfo.environment
        guard !started, let phase = env["FLOW_SMOKE_PHASE"], ["tap", "download", "offline", "background", "stream", "saved", "video-background", "mixed", "publisher-film", "publisher-song"].contains(phase),
              let revision = env["FLOW_SMOKE_REVISION"],
              revision.range(of: "^[0-9a-f]{40}$", options: .regularExpression) != nil else { return }
        started = true
        let directory = URL.documentsDirectory
        let report = directory.appendingPathComponent("smoke-\(phase).txt")
        let remote = "https://raw.githubusercontent.com/SimplyTyler/Flow-iOS/\(revision)/Tests/Media/fixture.wav"
        let playlist = String(remote.dropLast("fixture.wav".count)) + "video.m3u8"
        let video = Video(id: "FlowTest001", title: "Signal test", channel: "Flow")
        let audio = Video(id: "FlowTest002", title: "Test recording", channel: "Flow")
        var step = "starting"
        func status(_ message: String) {
            try? message.write(to: report, atomically: true, encoding: .utf8)
        }
        @MainActor func wait(_ name: String, timeout: TimeInterval = 45, until: () -> Bool) async throws {
            step = name
            status("RUN \(name)")
            let end = Date().addingTimeInterval(timeout)
            while true {
                if let message = media.issue ?? playback.issue {
                    if phase.hasPrefix("publisher-"), let error = playback.player.currentItem?.error as NSError? {
                        let code = playback.player.currentItem?.errorLog()?.events.last?.errorStatusCode ?? 0
                        throw Failure(message + " " + error.domain + " " + String(error.code) + " status " + String(code))
                    }
                    throw Failure(message)
                }
                if until() { return }
                guard Date() < end else {
                    throw Failure("Timed out at \(playback.player.currentTime().seconds)s, rate \(playback.player.rate)")
                }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        do {
            library.playback = playback
            playback.bind(to: library)
            if phase == "tap" {
                step = "local WKWebView"
                status("RUN clipped and suspended player checks")
                try await PlayerStartSmoke.run()
                status("PASS WKWebView delayed visibility, exactly one start and suspension cancellation")
            } else if phase == "publisher-film" || phase == "publisher-song" {
                let song = phase == "publisher-song"
                let prefs = UserDefaults.standard
                defer {
                    prefs.removeObject(forKey: "publisherStreams")
                    prefs.removeObject(forKey: "useEmbeddedPlayer")
                }
                let matches = PublisherMedia.all.filter { $0.asset.isAudio == song }
                guard !matches.isEmpty else { throw Failure("No publisher entries") }
                prefs.set(false, forKey: "publisherStreams")
                guard matches.allSatisfy({ library.preferredCopy(for: $0.id) == nil }) else {
                    throw Failure("Ignored publisher preference")
                }
                prefs.set(true, forKey: "publisherStreams")
                prefs.set(false, forKey: "useEmbeddedPlayer")
                guard library.preferredCopy(for: "FlowTest004") == nil else { throw Failure("Unrelated match") }

                var confirmed = [String]()
                for match in matches {
                    library.play(match.video, asMusic: song, from: [match.video])
                    guard playback.current?.id == match.asset.id, playback.current?.isAudio == song,
                          library.isMusicSelection == song, library.current?.id == match.id,
                          let item = playback.player.currentItem,
                          (item.asset as? AVURLAsset)?.url == match.asset.remoteURL else {
                        throw Failure("Publisher source did not reach AVPlayer for " + match.id)
                    }
                    try await wait("play publisher edition " + match.title, timeout: 30) {
                        guard let active = playback.player.currentItem,
                              let url = (active.asset as? AVURLAsset)?.url,
                              playback.current?.videoID == match.id,
                              match.renditions.contains(where: { $0.remoteURL == url }) else { return false }
                        return active.currentTime().seconds > 1 && playback.duration > 60 &&
                            (song || active.presentationSize.width > 0)
                    }
                    playback.pause()
                    guard !media.assets.contains(where: { $0.id == match.asset.id }) else {
                        throw Failure("Playback saved a publisher item without a download request")
                    }
                    let size = playback.player.currentItem?.presentationSize.height ?? 0
                    let quality = song || !size.isFinite ? "" : " at " + String(Int(size)) + "p"
                    confirmed.append(match.id + " " + String(Int(playback.duration)) + "s" + quality)
                }
                status("PASS publisher AVPlayer " + confirmed.joined(separator: ", "))
            } else if phase == "mixed" {
                let prefs = UserDefaults.standard
                prefs.set(true, forKey: "playNext")
                prefs.set(false, forKey: "useEmbeddedPlayer")
                defer {
                    prefs.removeObject(forKey: "playNext")
                    prefs.removeObject(forKey: "useEmbeddedPlayer")
                }
                let web = Video(id: "FlowTest003", title: "Watch page", channel: "Flow")
                library.data.queue = [web, video]
                library.play(audio, asMusic: true)
                try await wait("native before mixed queue") {
                    playback.current?.videoID == audio.id && playback.player.currentTime().seconds > 0.1
                }
                library.useYouTube(for: audio)
                guard playback.current?.videoID == audio.id else { throw Failure("Disabled player was used") }
                prefs.set(true, forKey: "useEmbeddedPlayer")
                // The fixture suppresses all YouTube requests. Verify the real
                // watch screen hands control back to the correct library item.
                try await wait("continue to queued watch page") {
                    playback.current == nil && library.current?.id == web.id
                }
                guard library.isMusicSelection, library.data.queue.map(\.id) == [video.id] else {
                    throw Failure("Handoff lost the queue or music context")
                }
                library.play(video, asMusic: true)
                try await wait("return to the linked native player") {
                    playback.current?.videoID == video.id && playback.player.currentTime().seconds > 0.1
                }
                library.useYouTube(for: video)
                guard playback.current == nil, library.current?.id == video.id, library.isMusicSelection,
                      library.preferredCopy(for: video.id) != nil else { throw Failure("Fallback lost the native copy") }
                status("PASS mixed queue order, music selection, explicit fallback and disabled embed preference")
            } else if phase == "background" || phase == "video-background" {
                if phase == "video-background" {
                    let search = CatalogSearch()
                    search.text = playlist
                    guard let url = search.directSource, url.absoluteString == playlist, search.linkedID == nil else {
                        throw Failure("Search failed to recognize the direct stream")
                    }
                    let description = "Creator stream " + playlist
                    guard let published = WatchMetadata.mediaLinks(in: description).first,
                          published.absoluteString == playlist else { throw Failure("Missing creator link") }
                    let item = try media.add(url: published.absoluteString, title: video.title, videoID: video.id)
                    guard !item.isOffline else { throw Failure("Expected remote video") }
                    playback.recordHistory = false
                    library.play(video)
                } else {
                    guard let item = media.assets.first(where: { $0.isOffline && $0.isAudio }) else {
                        throw Failure("Missing on-device audio")
                    }
                    playback.play(item)
                }
                try await wait("play before background") { playback.player.currentTime().seconds > 0.15 }
                playback.setBackground(true)
                guard playback.playing else { throw Failure("Background audio was disabled by default") }
                playback.setBackground(false)
                playback.repeatAll = true
                try await wait("send Flow to background", timeout: 35) {
                    UIApplication.shared.applicationState == .background
                }
                let before = playback.player.currentTime().seconds
                try await wait("audio advancing in background", timeout: 20) {
                    UIApplication.shared.applicationState == .background && playback.player.rate > 0 &&
                        (playback.player.currentTime().seconds - before >= 0.65 ||
                         playback.player.currentTime().seconds < before - 1)
                }
                playback.pause()
                let kind = phase == "video-background" ? "HTTPS video" : "local audio"
                status("PASS iOS reported background state with \(kind) advancing")
            } else if phase == "stream" {
                step = "link test stream"
                let link = try media.add(url: playlist, title: video.title, videoID: video.id)
                let prefs = UserDefaults.standard
                prefs.set(false, forKey: "preferCopies")
                guard library.preferredCopy(for: video.id) == nil else { throw Failure("Preference ignored") }
                prefs.set(false, forKey: "useEmbeddedPlayer")
                defer {
                    prefs.removeObject(forKey: "preferCopies")
                    prefs.removeObject(forKey: "useEmbeddedPlayer")
                }
                guard library.preferredCopy(for: video.id)?.id == link.id else {
                    throw Failure("Native-only route unavailable")
                }
                library.openVideo(video.id)
                guard !library.loadingLink, library.current?.id == video.id, playback.current?.id == link.id,
                      (playback.player.currentItem?.asset as? AVURLAsset)?.url == link.remoteURL else {
                    throw Failure("Pasted ID did not route directly to the HTTPS stream")
                }
                try await wait("play HTTPS HLS video") {
                    playback.player.currentTime().seconds >= 0.5 &&
                        (playback.player.currentItem?.presentationSize.width ?? 0) > 0
                }
                playback.pause()
                guard library.data.history.first?.id == video.id else { throw Failure("No linked watch event") }
                media.download(link)
                try await wait("download on-demand HLS package", timeout: 155) {
                    media.assets.contains { $0.id == link.id && $0.isOffline && $0.transferID == nil }
                }
                let position = playback.player.currentTime().seconds
                playback.useDownload()
                try await wait("switch stream to offline package while paused") {
                    playback.playingLocalFile && !playback.playing &&
                        abs(playback.player.currentTime().seconds - position) < 0.25
                }
                status("PASS HTTPS HLS picture, native-only routing, offline package and paused handoff")
            } else if phase == "saved" {
                guard let local = media.copyForVideo(video.id), local.isOffline,
                      let package = local.packageURL, let second = media.copyForVideo(audio.id) else {
                    throw Failure("Missing downloaded HLS or audio after relaunch")
                }
                let missing = Video(id: "FlowTest003", title: "Web only", channel: "Flow")
                library.data.queue = [missing, audio]
                library.play(video, asMusic: true)
                guard !playback.canNext,
                      let asset = playback.player.currentItem?.asset as? AVURLAsset,
                      asset.url.isFileURL, asset.url.path == package.path else {
                    throw Failure("AVPlayer skipped the queue or opened a remote stream")
                }
                library.toggleQueue(missing)
                guard playback.canNext else { throw Failure("Native next item unavailable") }
                try await wait("play downloaded HLS package") {
                    playback.player.currentTime().seconds > 0.2 &&
                        (playback.player.currentItem?.presentationSize.width ?? 0) > 0
                }
                playback.presented = false
                try await wait("advance linked queue while minimized") {
                    playback.current?.id == second.id && playback.player.currentTime().seconds > 0.3
                }
                guard !playback.presented, library.current?.id == audio.id,
                      library.data.queue.isEmpty, library.data.events?[video.id]?.fraction == 1,
                      library.data.musicIDs?.contains(video.id) == true else {
                    throw Failure("Missing watch context, completion or music event")
                }
                library.toggleQueue(video)
                guard playback.canNext else { throw Failure("Re-queued video was lost") }
                library.toggleQueue(video)
                playback.previous()
                try await wait("previous linked item") {
                    playback.current?.id == local.id && playback.player.currentTime().seconds > 0.4
                }
                playback.presented = true
                playback.pause()
                try await Task.sleep(nanoseconds: 1_000_000_000)
                status("PASS offline HLS playback, queue edits, minimized advance, watch history and previous")
            } else if phase == "download" {
                step = "import"
                status("RUN \(step)")
                let source = directory.appendingPathComponent("fixture.wav")
                let original = try Data(contentsOf: source)
                let item = try await media.importFile(source, title: "Imported audio")
                guard item.isOffline, item.isAudio, try Data(contentsOf: item.localURL) == original else {
                    throw Failure("Imported audio differs from the fixture")
                }
                playback.play(item)
                try await wait("play imported audio") {
                    playback.player.currentTime().seconds >= 0.3 && abs(playback.duration - 4) < 0.1
                }
                playback.pause()
                playback.seek(to: 1.5)
                try await wait("pause and seek") {
                    !playback.playing && playback.player.rate == 0
                        && abs(playback.player.currentTime().seconds - 1.5) < 0.15
                }
                playback.toggle()
                try await wait("resume") { playback.player.currentTime().seconds > 1.9 }
                playback.stop()
                step = "add link"
                guard let published = WatchMetadata.mediaLinks(in: "Song " + remote).first,
                      published.absoluteString == remote else { throw Failure("Missing song link") }
                let link = try media.add(url: published.absoluteString, title: "Offline test recording")
                media.download(link)
                try await wait("download and validate", timeout: 180) {
                    media.assets.contains { $0.id == link.id && $0.isOffline && $0.transferID == nil }
                }
                guard try Data(contentsOf: link.localURL) == original else {
                    throw Failure("Downloaded bytes differ from the fixture")
                }
                let linked = try media.associate(link, with: audio.id)
                guard linked.id == link.id, media.copyForVideo(audio.id)?.localURL == link.localURL else {
                    throw Failure("Linking duplicated or lost a saved file")
                }
                status("PASS import, play, pause, seek, resume, download, byte comparison and linking")
            } else {
                step = "restore catalog"
                status("RUN \(step)")
                guard let copy = media.assets.first(where: { $0.remoteURL?.absoluteString == remote }),
                      let imported = media.assets.first(where: { $0.remoteURL == nil && $0.isOffline }),
                      copy.isOffline, copy.playbackURL == copy.localURL else {
                    throw Failure("The downloaded file was unavailable after relaunch")
                }
                playback.play(copy, queue: [copy, imported])
                guard let asset = playback.player.currentItem?.asset as? AVURLAsset, asset.url.isFileURL,
                      asset.url.lastPathComponent == copy.localURL.lastPathComponent else {
                    throw Failure("AVPlayer did not open the downloaded file")
                }
                try await wait("offline playback") {
                    playback.current?.id == copy.id && playback.player.currentTime().seconds >= 0.3
                }
                try await wait("auto-advance to imported audio") {
                    playback.current?.id == imported.id && playback.player.currentTime().seconds >= 0.2
                }
                playback.previous()
                try await wait("return to downloaded audio") {
                    playback.current?.id == copy.id && playback.player.currentTime().seconds >= 0.4
                }
                playback.pause()
                status("PASS catalog restore, local AVPlayer source, playback, auto-advance and previous")
            }
        } catch {
            status("FAIL \(step) — \(error.localizedDescription)")
        }
    }
}
#endif
