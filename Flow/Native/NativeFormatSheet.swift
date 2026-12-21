// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AVFoundation
import CoreMedia

/// Reports formats supplied by AVFoundation. Adaptive streams may omit tracks.
struct NativeFormatSheet: View {
    let player: AVPlayer
    @Environment(\.dismiss) private var dismiss
    @State private var tracks: [String]?
    @State private var networkRate: String?
    @State private var resolution: String?

    var body: some View {
        NavigationStack {
            List {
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
                    if let networkRate { LabeledContent("Observed bitrate", value: networkRate) }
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
        .task { await inspect() }
    }

    @MainActor private func inspect() async {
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
        tracks = labels
    }
}
