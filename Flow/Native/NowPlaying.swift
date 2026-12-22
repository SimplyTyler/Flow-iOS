// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import AVKit

struct MoviePlayer: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.updatesNowPlayingInfoCenter = false
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = false
        controller.player = player
        return controller
    }

    func updateUIViewController(_ view: AVPlayerViewController, context: Context) {
        if view.player !== player { view.player = player }
    }

    static func dismantleUIViewController(_ view: AVPlayerViewController, coordinator: ()) {
        view.player = nil
    }
}

private struct OutputPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView { AVRoutePickerView() }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {
        view.tintColor = .label
        view.activeTintColor = .systemBlue
    }
}

extension View {
    func withAudioBar() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { NativeAudioBar() }
    }
}

private struct NativeAudioBar: View {
    @EnvironmentObject private var playback: NativePlayback
    @Environment(\.flowColors) private var colors

    var body: some View {
        if let asset = playback.current, !playback.presented {
            VStack(spacing: 0) {
                if playback.duration > 0 {
                    ProgressView(value: min(1, max(0, playback.seconds / playback.duration)))
                        .progressViewStyle(.linear)
                } else { Divider() }
                HStack(spacing: 4) {
                    Button { playback.presented = true } label: {
                        HStack(spacing: 12) {
                            if let id = asset.videoID {
                                NativeArtwork(videoID: id, symbol: asset.symbol, compact: true)
                                    .frame(width: 54, height: 38)
                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                            } else {
                                Image(systemName: asset.symbol)
                                    .frame(width: 38, height: 38)
                                    .background(colors.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                                    .foregroundColor(colors.primary)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(asset.title).font(.subheadline.bold()).lineLimit(1)
                                Text(playback.issue == nil ? asset.subtitle : "Playback error")
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    if playback.loading { ProgressView() }
                    Button(action: playback.toggle) {
                        Image(systemName: playback.playing ? "pause.fill" : "play.fill")
                            .frame(width: 40, height: 46)
                    }
                    .accessibilityLabel(playback.playing ? "Pause" : "Play")
                    if playback.canNext {
                        Button(action: playback.next) {
                            Image(systemName: "forward.end.fill").frame(width: 38, height: 46)
                        }
                        .accessibilityLabel("Next")
                    }
                    Button(action: playback.stop) {
                        Image(systemName: "xmark").frame(width: 40, height: 46)
                    }
                    .accessibilityLabel("Stop and close")
                }
                .padding(.vertical, 5).padding(.leading, 16).padding(.trailing, 6)
                .buttonStyle(.plain)
            }
            .foregroundColor(colors.label)
            .background(colors.surface)
        }
    }
}

struct NativeNowPlaying: View {
    @EnvironmentObject private var playback: NativePlayback
    @EnvironmentObject private var media: MediaStore
    @Environment(\.flowColors) private var colors
    @Environment(\.dismiss) private var dismiss
    @State private var showFormats = false
    let asset: MediaAsset

    private var item: MediaAsset { media.assets.first { $0.id == asset.id } ?? asset }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if asset.isAudio {
                        cover
                    } else {
                        MoviePlayer(player: playback.player)
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .frame(minHeight: 195)
                            .background(.black)
                    }
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(asset.title).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                                Text(item.subtitle).font(.subheadline).foregroundColor(colors.subtle)
                            }
                            Spacer(minLength: 0)
                            MediaDownloadButton(asset: item)
                        }
                        NativePlaybackNotice()
                        NativeTransport(audio: asset.isAudio)
                        HStack {
                            RepeatButton()
                            Button { showFormats = true } label: {
                                Image(systemName: "waveform.path.ecg").frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Playback information")
                            Spacer()
                            if let id = asset.videoID {
                                Link("Open in YouTube", destination: YouTube.watchURL(for: id))
                            }
                            Spacer()
                            OutputPicker().frame(width: 44, height: 44)
                        }
                    }
                    .padding(.horizontal, 24).padding(.bottom, 18)
                }
                .frame(maxWidth: 760).frame(maxWidth: .infinity)
            }
            .background(colors.background.ignoresSafeArea())
            .foregroundColor(colors.label)
            .sheet(isPresented: $showFormats) {
                NativeFormatSheet()
            }
            .navigationTitle("Now playing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { dismiss() } label: { Label("Minimize", systemImage: "chevron.down") }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Stop", action: playback.stop)
                }
            }
        }
    }

    private var cover: some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous)
            .fill(LinearGradient(colors: [colors.primary, colors.primary.opacity(0.62)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                Image(systemName: "waveform").font(.system(size: 90, weight: .medium))
                    .foregroundColor(colors.onPrimary)
            }
            .frame(maxWidth: 295).frame(maxWidth: .infinity)
            .padding(.top, 16).padding(.horizontal, 36)
            .accessibilityHidden(true)
    }
}

private struct RepeatButton: View {
    @EnvironmentObject private var playback: NativePlayback
    @Environment(\.flowColors) private var colors

    var body: some View {
        Button { playback.repeatAll.toggle() } label: {
            Image(systemName: "repeat")
                .foregroundColor(playback.repeatAll ? colors.primary : colors.subtle)
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel("Repeat queue")
        .accessibilityValue(playback.repeatAll ? "On" : "Off")
    }
}

private struct NativePlaybackNotice: View {
    @EnvironmentObject private var playback: NativePlayback
    @EnvironmentObject private var media: MediaStore

    @ViewBuilder var body: some View {
        if let item = playback.current, !playback.playingLocalFile, !playback.completed,
           media.assets.contains(where: { $0.id == item.id && $0.isOffline }) {
            Button(action: playback.useDownload) {
                Label("Switch to downloaded copy", systemImage: "arrow.down.circle.fill")
            }
            .font(.subheadline.weight(.semibold))
        }
        if let issue = playback.issue {
            Label(issue, systemImage: "exclamationmark.circle").font(.callout)
            Button("Retry", action: playback.retry).buttonStyle(.bordered)
        } else if playback.loading {
            ProgressView("Loading media…")
        }
        if let error = media.issue {
            Button { media.issue = nil } label: {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.callout).multilineTextAlignment(.leading)
            }
        }
    }
}

extension NativePlayback {
    // Seekable intervals may be disjoint. The newest valid interval contains
    // the live edge. Its start need not be zero, even after a fresh tune-in.
    var liveWindow: CMTimeRange? {
        guard current?.isHLS == true, !playingLocalFile, issue == nil, !completed,
              let item = player.currentItem, item.status == .readyToPlay,
              item.duration.isIndefinite else { return nil }
        return item.seekableTimeRanges.map(\.timeRangeValue).filter {
            $0.isValid && $0.start.seconds.isFinite && $0.end.seconds.isFinite &&
                $0.duration.seconds.isFinite && $0.duration.seconds > 0
        }.max { $0.end.seconds < $1.end.seconds }
    }
}

private struct NativeTransport: View {
    @EnvironmentObject private var playback: NativePlayback
    @Environment(\.flowColors) private var colors
    @State private var scrubbing: Double?
    @AppStorage("seekInterval") private var seekInterval = 10
    let audio: Bool
    var onNext: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            if playback.liveWindow != nil {
                // The broadcast advances even if the viewer has paused.
                TimelineView(.periodic(from: .now, by: 1)) { _ in liveStatus }
            }
            if audio && playback.duration > 0 { timeline }
            transport
        }
    }

    @ViewBuilder private var liveStatus: some View {
        let position = playback.player.currentTime().seconds
        if let window = playback.liveWindow, let id = playback.current?.id, position.isFinite {
            // A paused playhead may have fallen behind the moving window.
            let origin = min(position, window.start.seconds)
            let edge = NativePolicy.liveEdge(position: position - origin, duration: window.end.seconds - origin)
            if edge.atEdge {
                Label {
                    Text("LIVE").font(.caption.bold())
                } icon: {
                    Circle().fill(.red).frame(width: 8, height: 8)
                }
                .accessibilityLabel("Live")
            } else {
                Button { goLive(id) } label: {
                    HStack(spacing: 12) {
                        Text("\(time(edge.behind)) behind").monospacedDigit().foregroundColor(colors.subtle)
                        Label("Go live", systemImage: "forward.end.fill").fontWeight(.semibold)
                    }
                    .font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Go live")
                .accessibilityValue("\(time(edge.behind)) behind live")
            }
        }
    }

    private func goLive(_ id: UUID) {
        // Re-read the interval on tap. Its upper bound is exclusive.
        guard playback.current?.id == id, let window = playback.liveWindow else { return }
        let seconds = window.end.seconds - min(2, window.duration.seconds / 2)
        let target = CMTime(seconds: seconds, preferredTimescale: 600)
        guard target.seconds >= window.start.seconds, target.seconds < window.end.seconds else { return }
        playback.player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        if !playback.playing && !playback.loading { playback.toggle() }
    }

    private var timeline: some View {
        VStack(spacing: 3) {
            Slider(value: Binding(
                get: { min(playback.duration, scrubbing ?? playback.seconds) },
                set: { scrubbing = $0 }
            ), in: 0...max(1, playback.duration), onEditingChanged: { editing in
                if !editing, let target = scrubbing {
                    playback.seek(to: target)
                    scrubbing = nil
                }
            })
            .accessibilityLabel("Playback position")
            HStack {
                Text(time(scrubbing ?? playback.seconds))
                Spacer()
                Text(time(playback.duration))
            }
            .font(.caption.monospacedDigit()).foregroundColor(colors.subtle)
        }
    }

    private func time(_ seconds: Double) -> String {
        let value = Int(min(max(0, seconds), 315_576_000))
        if value >= 3600 { return String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60) }
        return String(format: "%d:%02d", value / 60, value % 60)
    }

    private var transport: some View {
        HStack(spacing: 0) {
            Button(action: playback.previous) { Image(systemName: "backward.end.fill").frame(width: 42, height: 46) }
                .accessibilityLabel("Previous").disabled(!playback.canPrevious)
            Spacer(minLength: 0)
            Button { playback.seek(to: playback.seconds - Double(seekInterval)) } label: {
                Image(systemName: "gobackward.\(seekInterval)").frame(width: 42, height: 46)
            }
            .accessibilityLabel("Back \(seekInterval) seconds").disabled(playback.duration <= 0)
            Spacer(minLength: 0)
            Button(action: playback.toggle) {
                Image(systemName: playback.completed ? "arrow.counterclockwise" : (playback.playing ? "pause.fill" : "play.fill"))
                    .font(.title2).foregroundColor(colors.onPrimary)
                    .frame(width: 56, height: 56).background(colors.primary, in: Circle())
            }
            .accessibilityLabel(playback.completed ? "Replay" : (playback.playing ? "Pause" : "Play"))
            Spacer(minLength: 0)
            Button { playback.seek(to: playback.seconds + Double(seekInterval)) } label: {
                Image(systemName: "goforward.\(seekInterval)").frame(width: 42, height: 46)
            }
            .accessibilityLabel("Forward \(seekInterval) seconds").disabled(playback.duration <= 0)
            Spacer(minLength: 0)
            Button {
                if playback.canNext { playback.next() }
                else { onNext?() }
            } label: {
                Image(systemName: "forward.end.fill").frame(width: 42, height: 46)
            }
            .accessibilityLabel("Next").disabled(!playback.canNext && onNext == nil)
        }
        .font(.title3.bold())
        .buttonStyle(.plain)
    }
}

/// Public artwork is optional. The native playback fixture is a synthetic
/// association and must never trigger any requests for its placeholder ID.
struct NativeArtwork: View {
    @Environment(\.flowColors) private var colors
    let videoID: String
    let symbol: String
    var compact = false

    static let fixture: Bool = {
        #if DEBUG && targetEnvironment(simulator)
        return ProcessInfo.processInfo.environment["FLOW_SMOKE_PHASE"] != nil
        #else
        return false
        #endif
    }()

    var body: some View {
        colors.surface
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: compact ? 18 : 64, weight: .medium))
                    .foregroundColor(colors.primary)
            }
            .overlay {
                if !Self.fixture, YouTube.videoID(videoID) == videoID {
                    let cover = Video(id: videoID, title: "", channel: "").thumbnail
                    AsyncImage(url: cover) { phase in
                        if case let .success(image) = phase {
                            image.resizable().scaledToFill()
                        }
                    }
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// Shares the exact transport and AVPlayer instance used by Downloads & files.
/// A linked source keeps Flow's title, channel and recommendation UI around it.
struct LinkedPlaybackControls: View {
    @EnvironmentObject private var playback: NativePlayback
    @EnvironmentObject private var media: MediaStore
    @Environment(\.flowColors) private var colors
    @Binding var formats: Bool
    let asset: MediaAsset
    let onNext: (() -> Void)?

    private var item: MediaAsset { media.assets.first { $0.id == asset.id } ?? asset }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NativePlaybackNotice()
            NativeTransport(audio: asset.isAudio, onNext: onNext)
                .padding(.horizontal, 8)
            sourceRow
        }
        .sheet(isPresented: $formats) {
            NativeFormatSheet()
        }
    }

    private var sourceRow: some View {
        HStack(spacing: 0) {
            Button { formats = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.path.ecg")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(playback.playingLocalFile ? "Offline copy" :
                             (PublisherMedia.credit(for: asset) == nil ? "Direct stream" : "Publisher stream"))
                            .font(.subheadline.weight(.semibold))
                        Text(playback.playingLocalFile ? item.subtitle : asset.subtitle).lineLimit(1).font(.caption).foregroundColor(colors.subtle)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .frame(minHeight: 44)
            }
            .accessibilityLabel("Playback information")
            .accessibilityValue(item.subtitle)
            MediaDownloadButton(asset: item)
                .frame(minWidth: 36, minHeight: 44)
            RepeatButton()
            OutputPicker().frame(width: 42, height: 44)
            Button(action: playback.stop) {
                Image(systemName: "stop.fill").frame(width: 42, height: 44)
            }
            .accessibilityLabel("Stop and close")
        }
        .buttonStyle(.plain)
        .padding(.leading, 13).padding(.trailing, 3).padding(.vertical, 5)
        .background(colors.surface, in: RoundedRectangle(cornerRadius: 15))
    }
}
