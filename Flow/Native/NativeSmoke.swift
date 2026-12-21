// SPDX-License-Identifier: GPL-3.0-only
#if DEBUG && targetEnvironment(simulator)
import AVFoundation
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

    static func runIfNeeded(media: MediaStore, playback: NativePlayback) async {
        let env = ProcessInfo.processInfo.environment
        guard !started, let phase = env["FLOW_SMOKE_PHASE"], ["download", "offline"].contains(phase),
              let revision = env["FLOW_SMOKE_REVISION"],
              revision.range(of: "^[0-9a-f]{40}$", options: .regularExpression) != nil else { return }
        started = true
        let directory = URL.documentsDirectory
        let report = directory.appendingPathComponent("smoke-\(phase).txt")
        let remote = "https://raw.githubusercontent.com/SimplyTyler/Flow-iOS/\(revision)/Tests/Media/fixture.wav"
        var step = "starting"
        func status(_ message: String) {
            try? message.write(to: report, atomically: true, encoding: .utf8)
        }
        @MainActor func wait(_ name: String, timeout: TimeInterval = 45, until: () -> Bool) async throws {
            step = name
            status("RUN \(name)")
            let end = Date().addingTimeInterval(timeout)
            while true {
                if let message = media.issue ?? playback.issue { throw Failure(message) }
                if until() { return }
                guard Date() < end else {
                    throw Failure("Timed out at \(playback.player.currentTime().seconds)s, rate \(playback.player.rate)")
                }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        do {
            if phase == "download" {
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
                let link = try media.add(url: remote, title: "Offline test recording")
                media.download(link)
                try await wait("download and validate", timeout: 180) {
                    media.assets.contains { $0.id == link.id && $0.isOffline && $0.transferID == nil }
                }
                guard try Data(contentsOf: link.localURL) == original else {
                    throw Failure("Downloaded bytes differ from the fixture")
                }
                status("PASS import, play, pause, seek, resume, download and byte comparison")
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
