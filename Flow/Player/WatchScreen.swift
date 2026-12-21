import SwiftUI

struct WatchScreen: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @Environment(\.flowColors) private var colors
    @State private var commentsOpen = false
    @State private var detailsOpen = false
    @State private var mediaOpen = false
    @AppStorage("commentsEnabled") private var comments = true
    @AppStorage("relatedEnabled") private var related = true
    @AppStorage("hideWatchedRelated") private var hideWatched = false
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
        guard library.data.recordHistory, !DeepFlow.active, let point = library.data.positions[video.id] else { return 0 }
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
            suspended: covered,
            start: resumeFrom,
            music: library.isMusicSelection,
            segments: sponsorBlock && loaded?.id == video.id ? loaded?.segments ?? [] : [],
            controls: controls,
            onProgress: { seconds, duration in
                finished = false
                library.record(video, seconds: seconds, duration: duration)
            },
            onEnded: {
                if library.data.recordHistory, !DeepFlow.active { library.data.positions.removeValue(forKey: video.id) }
                guard library.current?.id == video.id, !finished else { return }
                finished = true
                if autoplay, !covered, phase == .active, let next = nextVideo {
                    library.play(next, asMusic: library.isMusicSelection)
                }
            },
            onError: { error = $0 }
        )
        .id(generation)
    }

    private var covered: Bool { watchPage || detailsOpen || mediaOpen || commentsOpen }
    private var info: WatchMetadata? { library.watchMetadata?.videoID == video.id ? library.watchMetadata : nil }

    private var suggestions: [Video] {
        guard related else { return [] }
        let history = Set(library.data.history.map(\.id))
        return library.upNext.filter { item in
            (!hideWatched || !history.contains(item.id)) && library.data.allowsRecommendation(item)
        }
    }

    private var nextVideo: Video? { library.data.queue.first ?? suggestions.first }

    @ViewBuilder private var relatedVideos: some View {
        let items = suggestions
        let music = library.isMusicSelection
        if !library.data.queue.isEmpty || related {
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
            ForEach(items.prefix(24)) { item in VideoRow(video: item, asMusic: music) }
            if related && items.isEmpty && library.data.queue.isEmpty {
                let candidates = music ? library.music : library.recommendations
                let history = Set(library.data.history.map(\.id))
                let fallback = candidates.filter {
                    $0.id != video.id && (!hideWatched || !history.contains($0.id)) && library.data.allowsRecommendation($0)
                }
                ForEach(fallback.prefix(6)) { item in VideoRow(video: item, asMusic: music) }
            }
        }
    }

    @ViewBuilder private var notices: some View {
        if video.isShort == true && library.showShorts { ShortControls(video: video) }
        if sponsorBlock, let offer = controls.offer {
            Button(action: controls.skip) {
                Label("Skip \(SponsorOptions.labels[offer.category] ?? offer.category)", systemImage: "forward.end.fill")
            }
            .buttonStyle(.bordered)
        }
        if let error {
            VStack(alignment: .leading, spacing: 9) {
                Label(error, systemImage: "exclamationmark.circle").font(.subheadline)
                HStack {
                    Button("Watch page") { watchPage = true }.buttonStyle(.borderedProminent)
                        .accessibilityLabel("View watch page here")
                    Button("Retry") { self.error = nil; generation += 1 }
                    Spacer()
                    Link("YouTube ↗", destination: video.url)
                }
                .font(.subheadline.weight(.medium))
            }
            .padding(12).background(colors.surface, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private var feed: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 17) {
                notices
                WatchHeader(video: video, info: info, details: $detailsOpen)
                WatchActions(video: video, info: info, media: $mediaOpen, watchPage: $watchPage)
                if comments, let token = info?.commentsToken {
                    WatchComments(token: token, showComments: $commentsOpen)
                } else if comments, info?.commentsOff == true {
                    Text("Comments are turned off.").font(.subheadline).foregroundColor(colors.subtle)
                        .padding(13).frame(maxWidth: .infinity, alignment: .leading)
                        .background(colors.surface, in: RoundedRectangle(cornerRadius: 13))
                }
                relatedVideos
            }
            .padding(.horizontal, 13).padding(.top, 14).padding(.bottom, 28)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: 0) {
                player.frame(height: playerHeight(proxy.size)).background(.black)
                feed
            }
            .frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .foregroundColor(colors.label)
        .background(colors.background.ignoresSafeArea())
        .presentationDragIndicator(.hidden)
        .accessibilityAction(.escape) { dismiss() }
        .fullScreenCover(isPresented: $watchPage) {
            YouTubeBrowser(url: video.url).ignoresSafeArea()
        }
        .sheet(isPresented: $detailsOpen) {
            WatchDescription(video: video, info: info)
        }
        .sheet(isPresented: $mediaOpen) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 16) {
                    Text(video.title).font(.headline)
                    Text("For offline playback, attach your own file or a direct media link. YouTube videos play online.")
                        .font(.subheadline).foregroundColor(colors.subtle)
                    MediaCopyControls(video: video)
                    Spacer()
                }
                .padding()
                .navigationTitle("Personal copy")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { mediaOpen = false } }
            }
            .presentationDetents([.medium, .large])
        }
        .task(id: video.id) { await library.loadRelated(video.id) }
        .task(id: sponsorBlock ? video.id : "") {
            guard sponsorBlock else { loaded = nil; return }
            let result = await Community.segments(video.id)
            if !Task.isCancelled { loaded = (video.id, result) }
        }
    }
}

private struct WatchHeader: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    @Environment(\.dismiss) private var dismiss
    let video: Video
    let info: WatchMetadata?
    @Binding var details: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 21) {
            HStack(alignment: .top, spacing: 6) {
                Button { details = true } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        BrandedVideo(video: video) { title, _ in
                            Text(title).font(.title3.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
                        }
                        HStack(spacing: 5) {
                            Text([info?.views, info?.posted].compactMap { $0 }.joined(separator: " · "))
                                .foregroundColor(colors.subtle).lineLimit(1)
                            Text("…more").fontWeight(.semibold)
                        }.font(.caption)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                Button { dismiss() } label: {
                    Image(systemName: "chevron.down").frame(width: 38, height: 38)
                }
                .accessibilityLabel("Close video")
            }
            HStack(spacing: 11) {
                let creator = info?.channel ?? video.channel
                WatchAvatar(url: info?.avatar, name: creator, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(creator).font(.body.weight(.semibold)).lineLimit(2)
                    if let followers = info?.subscribers {
                        Text(followers).font(.caption).foregroundColor(colors.subtle).lineLimit(1)
                    }
                }
                Spacer(minLength: 2)
                if let id = info?.channelID ?? video.channelID {
                    let channel = Channel(id: id, name: creator)
                    let following = library.follows(channel)
                    Button { library.toggleFollow(channel) } label: {
                        HStack(spacing: 6) {
                            if following { Image(systemName: "checkmark") }
                            Text(following ? "Subscribed" : "Subscribe")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(following ? colors.label : colors.background)
                        .padding(.horizontal, 15).frame(minHeight: 40)
                        .background(following ? colors.surface : colors.label, in: Capsule())
                    }
                    .accessibilityHint("Manages subscriptions in Flow on this device")
                }
            }
        }
        .buttonStyle(.plain)
    }
}

private struct WatchActions: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    let video: Video
    let info: WatchMetadata?
    @Binding var media: Bool
    @Binding var watchPage: Bool
    @State private var notice: String?

    private var liked: Bool { library.data.likedVideos?.contains { $0.id == video.id } == true }
    private var disliked: Bool { library.data.dislikedVideos?.contains { $0.id == video.id } == true }
    private var saved: Bool { library.isSaved(video) }

    private func changePreference(_ positive: Bool) {
        if positive { library.data.toggleLike(video) } else { library.data.toggleDislike(video) }
        notice = liked || disliked ? "Feedback saved in Flow on this device." : "Feedback removed."
        library.scheduleRanking()
    }

    private var reactions: some View {
        HStack(spacing: 0) {
            Button { changePreference(true) } label: {
                Label(info?.likes ?? "Like", systemImage: liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                    .padding(.horizontal, 14).frame(height: 42)
            }
            .accessibilityLabel(liked ? "Remove like in Flow" : "Like in Flow")
            .foregroundColor(liked ? colors.primary : colors.label)
            Divider().frame(height: 23)
            Button { changePreference(false) } label: {
                Image(systemName: disliked ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                    .frame(width: 48, height: 42)
            }
            .accessibilityLabel(disliked ? "Remove dislike in Flow" : "Dislike in Flow")
            .foregroundColor(disliked ? colors.primary : colors.label)
        }
        .background(colors.surface, in: Capsule())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    reactions
                    Button { library.toggleSave(video) } label: {
                        Label(saved ? "Saved" : "Save", systemImage: saved ? "bookmark.fill" : "bookmark")
                    }.modifier(WatchPill())
                    Button { media = true } label: {
                        Label("Personal copy", systemImage: "arrow.down.to.line")
                    }.modifier(WatchPill())
                    ShareLink(item: video.url).modifier(WatchPill())
                    PlaylistButton(video: video).modifier(WatchPill())
                    Menu {
                        Button { watchPage = true } label: { Label("View watch page here", systemImage: "safari") }
                        Link(destination: video.url) { Label("Open in YouTube", systemImage: "arrow.up.right.square") }
                    } label: { Label("YouTube", systemImage: "chevron.down") }
                    .modifier(WatchPill())
                }
                .buttonStyle(.plain).font(.subheadline.weight(.medium))
            }
            if let notice {
                Text(notice).font(.caption).foregroundColor(colors.subtle)
                    .task(id: notice) {
                        do { try await Task.sleep(nanoseconds: 2_300_000_000) } catch { return }
                        self.notice = nil
                    }
            }
        }
    }
}

private struct WatchPill: ViewModifier {
    @Environment(\.flowColors) private var colors
    func body(content: Content) -> some View {
        content.padding(.horizontal, 15).frame(height: 42).background(colors.surface, in: Capsule())
    }
}

private struct WatchDescription: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.flowColors) private var colors
    let video: Video
    let info: WatchMetadata?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    Text(video.title).font(.title3.bold())
                    Text([info?.channel ?? video.channel, info?.views, info?.date].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundColor(colors.subtle)
                    if let text = info?.description { Text(text).font(.body).textSelection(.enabled) }
                    Link("Open in YouTube", destination: video.url)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            }
            .navigationTitle("Description")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .presentationDetents([.medium, .large])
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
