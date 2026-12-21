import SwiftUI

struct WatchScreen: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    @State private var generation = 0
    @State private var watchPage = false
    @State private var finished = false
    @AppStorage("playNext") private var autoplay = false
    @Environment(\.scenePhase) private var phase
    @AppStorage("sponsorBlock") private var sponsorBlock = false
    @StateObject private var controls = SponsorControls()
    @State private var loaded: (id: String, segments: [Community.Segment])?
    let video: Video

    private var resumeFrom: Double {
        guard library.data.recordHistory, let point = library.data.positions[video.id] else { return 0 }
        return NativePolicy.start(position: point.seconds, duration: point.duration, audio: false)
    }

    private func playerHeight(_ size: CGSize) -> CGFloat {
        let width = min(size.width, 760)
        if video.isShort == true {
            return max(200, min(size.height * 0.72, width * 16 / 9))
        }
        return min(max(200, width * 9 / 16), max(200, size.height * 0.68))
    }

    @ViewBuilder
    private var player: some View {
        YouTubePlayer(
            videoID: video.id,
            suspended: watchPage,
            start: resumeFrom,
            segments: sponsorBlock && loaded?.id == video.id ? loaded?.segments ?? [] : [],
            controls: controls,
            onProgress: { seconds, duration in
                finished = false
                library.record(video, seconds: seconds, duration: duration)
            },
            onEnded: {
                if library.data.recordHistory { library.data.positions.removeValue(forKey: video.id) }
                guard library.current?.id == video.id, !finished else { return }
                finished = true
                if autoplay, !watchPage, phase == .active, let next = nextVideo {
                    library.play(next, asMusic: library.isMusicSelection)
                }
            },
            onError: { error = $0 }
        )
        .id(generation)
    }

    @ViewBuilder
    private var videoInfo: some View {
        BrandedVideo(video: video) { title, _ in
            Text(title).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
            if title != video.title {
                DisclosureGroup("Original title") { Text(video.title) }.font(.caption)
            }
        }
        HStack {
            Text(video.channel).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            Spacer()
            if let id = video.channelID {
                let channel = Channel(id: id, name: video.channel)
                Button(library.follows(channel) ? "Following" : "Follow") { library.toggleFollow(channel) }
                    .buttonStyle(.bordered)
            }
        }
        HStack(spacing: 18) {
            Button { library.toggleSave(video) } label: {
                Label(library.isSaved(video) ? "Saved" : "Save",
                      systemImage: library.isSaved(video) ? "bookmark.fill" : "bookmark")
            }
            ShareLink(item: video.url).labelStyle(.iconOnly)
            PlaylistButton(video: video).labelStyle(.iconOnly)
            Spacer()
            Menu {
                Button { watchPage = true } label: {
                    Label("View watch page here", systemImage: "safari")
                }
                Link(destination: video.url) { Label("Open in YouTube", systemImage: "arrow.up.right.square") }
            } label: {
                Label("YouTube", systemImage: "chevron.down")
            }
        }
        .font(.subheadline.bold())
    }

    private var nextVideo: Video? { library.data.queue.first ?? library.upNext.first }

    @ViewBuilder
    private var relatedVideos: some View {
        let items = library.upNext
        let music = library.isMusicSelection
        HStack {
            Text("Up next").font(.headline)
            Spacer()
            Toggle("Autoplay", isOn: $autoplay).fixedSize().font(.subheadline)
        }
        if let next = nextVideo, finished {
            Button { library.play(next, asMusic: music) } label: {
                Label("Play next", systemImage: "forward.end.fill")
            }
            .buttonStyle(.borderedProminent)
        }
        ForEach(library.data.queue.prefix(8)) { item in VideoRow(video: item, asMusic: music) }
        ForEach(items.prefix(20)) { item in VideoRow(video: item, asMusic: music) }
        if items.isEmpty && library.data.queue.isEmpty {
            let fallback = music ? library.music : library.recommendations
            ForEach(fallback.filter { $0.id != video.id }.prefix(6)) { item in
                VideoRow(video: item, asMusic: music)
            }
        }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                VStack(spacing: 0) {
                    player
                        .frame(height: playerHeight(proxy.size))
                        .background(.black)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            if video.isShort == true && library.showShorts {
                                ShortControls(video: video)
                            }
                            if sponsorBlock, let offer = controls.offer {
                                Button(action: controls.skip) {
                                    Label("Skip \(SponsorOptions.labels[offer.category] ?? offer.category)", systemImage: "forward.end.fill")
                                }
                                .buttonStyle(.bordered)
                            }
                            if let error {
                                Label(error, systemImage: "exclamationmark.circle")
                                    .font(.callout)
                                Button { watchPage = true } label: {
                                    Label("View watch page here", systemImage: "safari")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                HStack {
                                    Button("Retry player") {
                                        self.error = nil
                                        generation += 1
                                    }
                                    Link("Open in YouTube", destination: video.url)
                                }
                                .buttonStyle(.bordered)
                            }
                            videoInfo
                            DisclosureGroup("Personal copy") {
                                MediaCopyControls(video: video)
                            }
                            .font(.subheadline)
                            Divider()
                            relatedVideos
                        }
                        .padding(18)
                        .padding(.bottom, 12)
                    }
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle(video.isShort == true ? "Shorts" : "Now playing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .fullScreenCover(isPresented: $watchPage) {
            // Safari handles the entire page, including any account interaction.
            // No sign-in data passes through the embedded player's bridge.
            YouTubeBrowser(url: video.url).ignoresSafeArea()
        }
        .task(id: video.id) { await library.loadRelated(video.id) }
        .task(id: sponsorBlock ? video.id : "") {
            guard sponsorBlock else { loaded = nil; return }
            let result = await Community.segments(video.id)
            if !Task.isCancelled { loaded = (video.id, result) }
        }
    }
}

private struct ShortControls: View {
    @EnvironmentObject private var library: Library
    let video: Video

    var body: some View {
        let reels = library.shorts
        let index = reels.firstIndex { $0.id == video.id } ?? -1
        if reels.count > 1 || (index == -1 && !reels.isEmpty) {
            HStack {
                if index > 0 {
                    Button { library.play(reels[index - 1]) } label: {
                        Label("Previous", systemImage: "chevron.up")
                    }
                }
                Spacer()
                if index >= 0 {
                    Text("\(index + 1) of \(reels.count)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if index + 1 < reels.count {
                    Button { library.play(reels[index + 1]) } label: {
                        Label("Next", systemImage: "chevron.down")
                    }
                }
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.bordered)
        }
    }
}
