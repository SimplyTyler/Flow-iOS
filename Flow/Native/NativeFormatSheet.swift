// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AVFoundation
import CoreMedia

/// Reports formats supplied by AVFoundation. Adaptive streams may omit tracks.
struct NativeFormatSheet: View {
    @EnvironmentObject private var playback: NativePlayback
    @Environment(\.dismiss) private var dismiss
    @AppStorage("nativeResolution") private var defaultHeight = 0
    @State private var tracks: [String]?
    @State private var networkRate: String?
    @State private var resolution: String?
    @State private var offered = [Int]()

    private var player: AVPlayer { playback.player }

    var body: some View {
        NavigationStack {
            List {
                liveQuality
                if let asset = playback.current, let credit = PublisherMedia.credit(for: asset) {
                    Section("Publisher") {
                        PublisherCredit(source: credit)
                    }
                }
                Section("Formats") {
                    if let tracks {
                        if tracks.isEmpty { Text("Track details are unavailable for this item.") }
                        ForEach(tracks.indices, id: \.self) { index in Text(tracks[index]).textSelection(.enabled) }
                    } else {
                        ProgressView("Reading track details…")
                    }
                }
                Section("Playback") {
                    LabeledContent("Player", value: "AVPlayer")
                    if let resolution { LabeledContent("Picture size", value: resolution) }
                    if let networkRate {
                        LabeledContent("Observed bitrate", value: networkRate)
                    } else if playback.liveWindow != nil, playback.recentBitrate.isFinite, playback.recentBitrate > 0 {
                        LabeledContent("Last network estimate",
                                       value: String(format: "%.2f Mbps", playback.recentBitrate / 1_000_000))
                    }
                    if player.rate > 0 {
                        LabeledContent("Speed", value: "\(player.rate.formatted())×")
                    }
                }
            }
            .navigationTitle("Playback information")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
        .task(id: player.currentItem.map { ObjectIdentifier($0) }) { await inspect() }
        .task(id: playback.liveWindow == nil ? nil : player.currentItem.map { ObjectIdentifier($0) }) {
            await loadLiveHeights()
        }
    }

    @ViewBuilder private var liveQuality: some View {
        if playback.liveWindow != nil, let item = player.currentItem, let asset = playback.current,
           !offered.isEmpty || item.presentationSize.width > 0 {
            let id = asset.id.uuidString
            let pick = playback.liveQualityHeight
            let size = item.presentationSize
            let selection = NativePolicy.liveQuality(videoID: id, pickID: pick == nil ? nil : id, pickHeight: pick,
                                                     height: defaultHeight, offered: offered, portrait: size.height > size.width)
            let heights = offered.isEmpty ? [2160, 1440, 1080, 720, 480, 360] : offered
            let choices = Set(heights + [selection.height]).filter { $0 > 0 }.sorted(by: >)
            Section {
                Picker("Maximum resolution", selection: Binding(
                    get: { selection.height },
                    set: { height in
                        guard item === player.currentItem, playback.current?.id == asset.id,
                              playback.liveWindow != nil else { return }
                        playback.setLiveQuality(height)
                    }
                )) {
                    Text("Auto").tag(0)
                    ForEach(choices, id: \.self) { height in Text(String(height) + "p").tag(height) }
                }
                .pickerStyle(.menu)
            } header: {
                Text("Live quality")
            } footer: {
                Text("This limit applies to the current stream. Picture quality can adapt to your connection.")
            }
        }
    }

    @MainActor private func loadLiveHeights() async {
        offered = []
        guard playback.liveWindow != nil, let item = player.currentItem,
              let asset = item.asset as? AVURLAsset, let variants = try? await asset.load(.variants),
              !Task.isCancelled, item === player.currentItem else { return }
        let heights = variants.compactMap { variant -> Int? in
            guard let size = variant.videoAttributes?.presentationSize,
                  size.width.isFinite, size.height.isFinite else { return nil }
            let height = min(size.width, size.height).rounded()
            guard height >= 1, height <= 4320 else { return nil }
            return Int(height)
        }
        offered = Set(heights).sorted(by: >)
    }

    @MainActor private func inspect() async {
        resolution = nil
        networkRate = nil
        tracks = nil
        guard let item = player.currentItem else { tracks = []; return }
        let size = item.presentationSize
        if size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 {
            resolution = "\(Int(size.width)) × \(Int(size.height))"
        }
        if let rate = item.accessLog()?.events.last?.observedBitrate, rate.isFinite, rate > 0 {
            networkRate = String(format: "%.2f Mbps", rate / 1_000_000)
        }
        var labels = [String]()
        let all = (try? await item.asset.load(.tracks)) ?? []
        for track in all where track.mediaType == .audio || track.mediaType == .video {
            guard !Task.isCancelled, let formats = try? await track.load(.formatDescriptions),
                  let format = formats.first else { continue }
            let code = CMFormatDescriptionGetMediaSubType(format)
            let bytes = [UInt8(code >> 24), UInt8(truncatingIfNeeded: code >> 16),
                         UInt8(truncatingIfNeeded: code >> 8), UInt8(truncatingIfNeeded: code)]
            let raw = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
            let names = ["avc1": "h264", "avc3": "h264", "hvc1": "hevc", "hev1": "hevc",
                         "vp09": "vp9", "vp08": "vp8", "av01": "av1", ".mp3": "mp3"]
            let codec = NativePolicy.codec(names[raw] ?? raw)
            if track.mediaType == .video {
                let dims = CMVideoFormatDescriptionGetDimensions(format)
                let fps = (try? await track.load(.nominalFrameRate)) ?? 0
                let rounded = fps.isFinite ? Int(min(1_000, max(0, fps.rounded()))) : 0
                let quality = NativePolicy.quality(height: Int(dims.height), fps: rounded)
                let extra = rounded > 0 ? " · \(rounded) fps" : ""
                labels.append("Video · \(codec) · \(quality)\(extra)")
            } else {
                var label = "Audio · \(codec)"
                if let info = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee {
                    label += " · \(info.mSampleRate.formatted()) Hz · \(info.mChannelsPerFrame) ch"
                }
                labels.append(label)
            }
        }
        guard !Task.isCancelled, item === player.currentItem else { return }
        tracks = labels
    }
}
