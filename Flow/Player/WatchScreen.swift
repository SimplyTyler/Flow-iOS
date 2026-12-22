import SwiftUI

struct WatchScreen: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: NativePlayback
    @EnvironmentObject private var media: MediaStore
    @AppStorage("useEmbeddedPlayer") private var useEmbeddedPlayer = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.flowColors) private var colors
    @State private var commentsOpen = false
    @State private var detailsOpen = false
    @State private var mediaOpen = false
    @State private var formatsOpen = false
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

    private var linked: MediaAsset? {
        guard let item = playback.current, item.videoID == video.id else { return nil }
        return item
    }

    private var embedded: Bool { useEmbeddedPlayer && linked == nil && !NativeArtwork.fixture }
    private var monitorSegments: Bool { embedded && sponsorBlock }
    private var activeSelection: Bool { phase == .active && !covered && library.current?.id == video.id }

    @ViewBuilder
    private var player: some View {
        if let linked {
            if linked.isAudio {
                Button(action: playback.toggle) {
                    NativeArtwork(videoID: video.id, symbol: "waveform")
                        .overlay {
                            if !playback.playing && !playback.loading {
                                Image(systemName: playback.completed ? "arrow.counterclockwise" : "play.fill")
                                    .font(.title2).foregroundColor(.white)
                                    .frame(width: 56, height: 56)
                                    .background(.black.opacity(0.7), in: Circle())
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(playback.playing ? "Pause" : "Play")
            } else {
                MoviePlayer(player: playback.player)
            }
        } else if embedded {
            youtube
        } else {
            alternateSource
        }
    }

    private var alternateSource: some View {
        ZStack {
            NativeArtwork(videoID: video.id, symbol: "play.rectangle")
            Color.black.opacity(0.55)
            VStack(spacing: 14) {
                if let copy = media.copyForVideo(video.id) {
                    Button { library.playNative(copy, for: video) } label: {
                        Label(copy.isOffline ? "Play offline copy" : "Play my link", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Text("YouTube player is off").font(.headline)
                    Button { mediaOpen = true } label: {
                        Label("Attach my copy", systemImage: "paperclip")
                    }
                    .buttonStyle(.borderedProminent)
                }
                Link(destination: video.url) {
                    Label("Open in YouTube", systemImage: "arrow.up.right.square")
                        .font(.subheadline.weight(.semibold)).foregroundColor(.white)
                }
            }
            .foregroundColor(.white)
        }
    }

    private var youtube: some View {
        YouTubePlayer(
            videoID: video.id,
            suspended: covered,
            start: resumeFrom,
            music: library.isMusicSelection,
            segments: monitorSegments && loaded?.id == video.id ? loaded?.segments ?? [] : [],
            controls: controls,
            onProgress: { seconds, duration in
                guard embedded else { return }
                finished = false
                library.record(video, seconds: seconds, duration: duration)
            },
            onEnded: {
                guard embedded else { return }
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

    private var covered: Bool { watchPage || detailsOpen || mediaOpen || commentsOpen || formatsOpen }
    private var info: WatchMetadata? { library.watchMetadata?.videoID == video.id ? library.watchMetadata : nil }

    private var suggestions: [Video] {
        guard related else { return [] }
        let history = Set(library.data.history.map(\.id))
        return library.upNext.filter { item in
            (!hideWatched || !history.contains(item.id)) && library.data.allowsRecommendation(item)
        }
    }

    private var nextVideo: Video? { library.data.queue.first ?? suggestions.first }

    private var advance: (() -> Void)? {
        guard let next = nextVideo else { return nil }
        return {
            guard activeSelection else { return }
            library.play(next, asMusic: library.isMusicSelection)
        }
    }

    // The native queue handles its own copies. Only hand off an explicitly
    // queued web item if this watch screen is still visible at completion.
    private func continueQueue(_ completed: Bool) {
        guard completed, playback.completed, playback.presented, linked != nil, activeSelection,
              autoplay, useEmbeddedPlayer, playback.issue == nil, !playback.canNext,
              let next = library.data.queue.first, next.id != video.id,
              library.preferredCopy(for: next.id) == nil else { return }
        library.play(next, asMusic: library.isMusicSelection)
    }

    private var queueHeading: some View {
        HStack(spacing: 8) {
            Text("Up next").font(.headline).accessibilityAddTraits(.isHeader)
            if embedded, let next = nextVideo {
                Button {
                    guard activeSelection else { return }
                    library.play(next, asMusic: library.isMusicSelection)
                } label: {
                    Label("Next", systemImage: "forward.end.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12).frame(minHeight: 34)
                        .background(colors.surface, in: Capsule())
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Play next, \(next.title)")
                .disabled(!activeSelection)
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder private var autoplayToggle: some View {
        if embedded || linked != nil {
            let queuedNative = linked != nil && playback.canNext && !library.data.queue.isEmpty
            Toggle(queuedNative ? "Autoplay picks" : "Autoplay", isOn: $autoplay).font(.subheadline)
        }
    }

    @ViewBuilder private var relatedVideos: some View {
        let items = suggestions
        let music = library.isMusicSelection
        if !library.data.queue.isEmpty || related {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    queueHeading
                    autoplayToggle.fixedSize()
                }
                VStack(alignment: .leading, spacing: 6) {
                    queueHeading
                    autoplayToggle
                }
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

    @ViewBuilder private var recoveryActions: some View {
        Button("Watch page") { watchPage = true }.buttonStyle(.borderedProminent)
            .accessibilityLabel("View watch page here")
        Button("Retry") { error = nil; generation += 1 }
            .frame(minHeight: 44)
        Link("YouTube ↗", destination: video.url)
            .frame(minHeight: 44)
            .accessibilityLabel("Open in YouTube")
    }

    @ViewBuilder private var notices: some View {
        if video.isShort == true && library.showShorts { ShortControls(video: video) }
        if monitorSegments, let offer = controls.offer {
            Button(action: controls.skip) {
                Label("Skip \(SponsorOptions.labels[offer.category] ?? offer.category)", systemImage: "forward.end.fill")
            }
            .buttonStyle(.bordered)
        }
        if embedded, let error {
            if error == YouTubePlayer.playHint {
                Label(error, systemImage: "play.circle")
                    .font(.subheadline).foregroundColor(colors.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 9) {
                    Label(error, systemImage: "exclamationmark.circle").font(.subheadline)
                    if let copy = media.copyForVideo(video.id) {
                        Button {
                            guard activeSelection else { return }
                            self.error = nil
                            finished = false
                            library.playNative(copy, for: video)
                        } label: {
                            Label(copy.isOffline ? "Play offline copy" : "Play my link", systemImage: "play.fill")
                        }
                        .frame(minHeight: 44)
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) { recoveryActions }
                        VStack(alignment: .leading, spacing: 6) { recoveryActions }
                    }
                    .font(.subheadline.weight(.medium))
                }
                .padding(12).background(colors.surface, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private var feed: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 17) {
                if linked == nil, let links = info?.mediaLinks, !links.isEmpty {
                    DescriptionMedia(video: video, links: links, inline: true)
                        .disabled(!activeSelection)
                }
                notices
                WatchHeader(video: video, info: info, details: $detailsOpen, minimizes: linked != nil)
                if let linked {
                    LinkedPlaybackControls(formats: $formatsOpen, asset: linked, onNext: advance).id(linked.id)
                    if let credit = PublisherMedia.credit(for: linked) {
                        PublisherCredit(source: credit)
                    }
                    if (playback.issue != nil || PublisherMedia.credit(for: linked) != nil),
                       useEmbeddedPlayer, !NativeArtwork.fixture {
                        Button {
                            guard activeSelection, playback.presented, playback.current?.id == linked.id else { return }
                            error = nil
                            finished = false
                            library.useYouTube(for: video)
                        } label: {
                            Label("Play on YouTube", systemImage: "play.rectangle")
                                .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                        }
                        .accessibilityHint("Use the YouTube player in Flow for this video")
                        .disabled(!activeSelection)
                    }
                }
                WatchActions(video: video, info: info, media: $mediaOpen, watchPage: $watchPage)
                if comments, let token = info?.commentsToken {
                    WatchComments(token: token, showComments: $commentsOpen)
                } else if comments, info?.commentsOff == true {
                    Text("Comments are turned off.").font(.subheadline).foregroundColor(colors.subtle)
                        .padding(13).frame(maxWidth: .infinity, alignment: .leading)
                        .background(colors.surface, in: RoundedRectangle(cornerRadius: 13))
                }
                if !NativeArtwork.fixture { relatedVideos }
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
        .onChange(of: playback.completed, perform: continueQueue)
        .onChange(of: watchPage) { opened in
            if opened && linked != nil { playback.pause() }
        }
        .fullScreenCover(isPresented: $watchPage) {
            YouTubeBrowser(url: video.url).ignoresSafeArea()
        }
        .sheet(isPresented: $detailsOpen) {
            WatchDescription(video: video, info: info)
        }
        .sheet(isPresented: $mediaOpen) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(video.title).font(.headline)
                        Text("Files and links you attach play in Flow’s native player. Flow prefers offline copies.")
                            .font(.subheadline).foregroundColor(colors.subtle)
                        MediaCopyControls(video: video)
                        if let links = info?.mediaLinks, !links.isEmpty {
                            DescriptionMedia(video: video, links: links)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
                }
                .navigationTitle("Personal copy")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { mediaOpen = false } }
            }
            .presentationDetents([.medium, .large])
        }
        .task(id: video.id) {
            guard !NativeArtwork.fixture else { return }
            // Give native preparation priority over secondary watch-page requests.
            for _ in 0..<12 {
                guard NativePolicy.delayMetadata(loading: playback.loading,
                    playerID: playback.current?.videoID, requestedID: video.id) else { break }
                do { try await Task.sleep(nanoseconds: 100_000_000) } catch { return }
            }
            guard !Task.isCancelled, library.current?.id == video.id else { return }
            await library.loadRelated(video.id)
        }
        // An attached file can have different edits or a different time base.
        // Segment data belongs only to the original YouTube presentation.
        .task(id: monitorSegments ? video.id : "") {
            guard monitorSegments else { loaded = nil; return }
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
    let minimizes: Bool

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
                .accessibilityLabel(minimizes ? "Minimize" : "Close video")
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
    @AppStorage("useEmbeddedPlayer") private var useEmbeddedPlayer = true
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
                        Label(info?.mediaLinks.isEmpty == false ? "Media sources" : "Personal copy",
                              systemImage: "arrow.down.to.line")
                    }.modifier(WatchPill())
                    ShareLink(item: video.url).modifier(WatchPill())
                    PlaylistButton(video: video).modifier(WatchPill())
                    Menu {
                        if useEmbeddedPlayer {
                            Button { watchPage = true } label: { Label("View watch page here", systemImage: "safari") }
                        }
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
