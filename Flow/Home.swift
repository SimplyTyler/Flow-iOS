// SPDX-License-Identifier: GPL-3.0-only
// Adaptation of the official HomeScreen, VideoCard, interest filters and history rail.
import SwiftUI

extension Video {
    var credit: String {
        let count = viewText ?? viewCount.map { $0.formatted(.number.notation(.compactName)) + " views" }
        return [channel, count, uploadDate].compactMap { $0 }.joined(separator: " · ")
    }
}

struct ChannelPortrait: View {
    @Environment(\.flowColors) private var colors
    var name: String
    var url: URL?
    var size: CGFloat = 40
    var body: some View {
        AsyncImage(url: url) { phase in
            if case let .success(image) = phase { image.resizable().scaledToFill() }
            else {
                colors.label.opacity(0.15).overlay {
                    Text(String(name.prefix(1)).uppercased()).font(.system(size: size * 0.46, weight: .medium))
                }
            }
        }
        .frame(width: size, height: size).clipShape(Circle()).accessibilityHidden(true)
    }
}

struct VideoStamp: View {
    let video: Video
    @ViewBuilder var body: some View {
        if video.isLive == true || video.durationText != nil || video.isShort == true {
            Text(video.isLive == true ? "LIVE" : video.durationText ?? "Shorts")
                .font(.caption.weight(.medium)).monospacedDigit().foregroundColor(.white)
                .padding(.horizontal, 5).padding(.vertical, 2)
                .background(video.isLive == true ? .red : Color.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 4))
                .padding(7)
        }
    }
}

struct FeedVideo: View {
    @EnvironmentObject private var library: Library
    let video: Video
    var body: some View {
        BrandedVideo(video: video) { title, branding in
            VStack(alignment: .leading, spacing: 0) {
                Button { library.play(video) } label: {
                    Thumbnail(video: video, branding: branding, radius: 15)
                        .overlay(alignment: .bottomTrailing) { VideoStamp(video: video) }
                }.accessibilityLabel("Play \(title)")
                HStack(alignment: .top, spacing: 10) {
                    Button { library.play(video) } label: {
                        HStack(alignment: .top, spacing: 12) {
                            ChannelPortrait(name: video.channel, url: video.avatarURL)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(title).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                                Credit(video: video)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }.contentShape(Rectangle())
                    }
                    VideoMenu(video: video).offset(y: -8)
                }
                .padding(.top, 12).padding(.leading, 12).padding(.trailing, 3).padding(.bottom, 20)
            }.buttonStyle(.plain)
        }
    }
}

private struct Impression: ViewModifier {
    @Environment(\.homeVisible) private var visible
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var library: Library
    let item: Video
    let height: CGFloat
    func body(content: Content) -> some View {
        content.background {
            GeometryReader { proxy in
                let rect = proxy.frame(in: .named("home-feed"))
                let amount = min(height, rect.maxY) - max(0, rect.minY)
                let showing = visible && phase == .active && amount >= rect.height / 2 && rect.height > 1
                Color.clear.task(id: showing) {
                    guard showing else { return }
                    do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                    guard !Task.isCancelled, library.data.recordHistory, library.data.personalize, !DeepFlow.active else { return }
                    library.data.noteImpression(item)
                }
            }
        }
    }
}

struct HomeScreen: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    @AppStorage("compactFeed") private var compact = false
    @AppStorage("showTopicChips") private var chips = true
    @AppStorage("showContinueWatching") private var resume = true
    @State private var selection = "All"
    @StateObject private var topicFeed = TopicFeed()
    let openSettings: () -> Void
    let search: () -> Void

    private var topics: [String] {
        var seen = Set<String>()
        let allowed = library.data.personalize && !DeepFlow.active
        let custom = allowed ? library.data.preferredTopics ?? [] : []
        let learned = allowed ? library.homeChips.compactMap(\.label) : []
        let focus = (custom + learned).filter { seen.insert($0.lowercased()).inserted }
        let watched = allowed && library.homeChips.contains { $0.key == "watched" } ? ["Watched"] : []
        let base = ["All", "New to you", "Recently uploaded", "Live", "Watched"]
        return ["All"] + Array(focus.filter { !base.contains($0) }.prefix(4)) +
            ["New to you", "Recently uploaded", "Live"] + watched
    }
    private var topic: FlowTopic? {
        guard !["All", "New to you", "Recently uploaded", "Live", "Watched"].contains(selection) else { return nil }
        let item = library.homeChips.first { $0.label == selection }
        var topic = Discovery.topics.first { $0.name == selection } ?? FlowTopic(name: selection, topics: [selection])
        topic.query = item?.queries?.first
        topic.ttl = item?.ttl ?? 7200
        return topic
    }

    private var items: [Video] {
        let feed = library.recommendations.filter { $0.isShort != true }
        if selection == "Watched" { return library.data.history.filter { $0.isShort != true } }
        if selection == "Recently uploaded" { return library.videos(from: library.sources).filter { library.data.allowsRecommendation($0) } }
        if selection == "New to you" {
            let known = Set(library.data.history.map(\.channel) + library.data.following.map(\.name))
            var seen = known
            return feed.filter { seen.insert($0.channel).inserted }
        }
        if selection == "Live" { return topicFeed.topicID == "Live" ? topicFeed.videos : feed.filter { $0.isLive == true } }
        if let topic {
            if topicFeed.topicID == selection && !topicFeed.videos.isEmpty {
                return topicFeed.videos.filter { library.data.allowsRecommendation($0) }
            }
            return feed.filter(topic.matches)
        }
        return feed
    }
    private var remote: FlowTopic? { selection == "Live" ? FlowTopic(name: "Live", topics: [], ttl: 600) : topic }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(topics, id: \.self) { title in
                    FlowPill(name: title, selected: title == selection) { selection = title }
                }
            }.padding(.horizontal, 12)
        }.padding(.bottom, 6)
    }

    @ViewBuilder private var continueWatching: some View {
        if resume && !DeepFlow.active && library.data.recordHistory {
            let history = library.data.history.filter { library.data.positions[$0.id] != nil && $0.isShort != true }
            if !history.isEmpty {
                NavigationLink {
                    List(history) { VideoRow(video: $0) }.navigationTitle("Continue Watching")
                } label: {
                    HStack {
                        Label("Continue Watching", systemImage: "play.circle.fill")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }.font(.headline).padding(.horizontal, 13)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(history.prefix(10)) { item in
                            VStack(alignment: .leading, spacing: 4) {
                                Button { library.play(item) } label: {
                                    Thumbnail(video: item).overlay(alignment: .bottomTrailing) { VideoStamp(video: item) }
                                }.accessibilityLabel(item.title)
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title).font(.subheadline).lineLimit(1)
                                        Text(item.channel).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button { library.data.positions.removeValue(forKey: item.id) } label: {
                                        Image(systemName: "xmark").frame(width: 36, height: 42)
                                    }.accessibilityLabel("Remove from Continue Watching")
                                }
                            }.frame(width: 292)
                        }
                    }.padding(.horizontal, 12)
                }.padding(.top, 10).padding(.bottom, 18)
            }
        }
    }

    @ViewBuilder private var shorts: some View {
        if library.showShorts && !library.shorts.isEmpty {
            Label("Shorts", image: "ReelFilled").font(.headline).padding(.leading, 12)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(library.shorts.prefix(10)) { video in
                        Button { library.play(video) } label: {
                            ShortPoster(video: video).frame(width: 150, height: 252)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }.padding(.horizontal, 12)
            }.padding(.vertical, 12)
        }
    }

    private func cards(height: CGFloat) -> some View {
        let videos = items
        let loading = library.refreshing || topicFeed.loading
        return LazyVStack(alignment: .leading, spacing: 0) {
            FlowHeader(title: "FLOW", search: search, settings: openSettings)
            if chips { filters }
            if videos.isEmpty {
                if loading {
                    ProgressView("Loading videos…").frame(maxWidth: .infinity).padding(.top, 85)
                } else {
                    EmptyPanel(icon: "play.rectangle", title: "No videos to show", detail: "Pull down to refresh or try another topic.")
                    Button("Search YouTube", action: search).frame(maxWidth: .infinity)
                }
            }
            ForEach(videos) { video in
                Group {
                    if compact { VideoRow(video: video).padding(.horizontal, 12).padding(.bottom, 12) }
                    else { FeedVideo(video: video) }
                }.modifier(Impression(item: video, height: height))
                if selection == "All" {
                    if video.id == videos.first?.id { continueWatching }
                    if video.id == videos.dropFirst(2).first?.id { shorts }
                }
            }
            if let remote, topicFeed.next != nil || topicFeed.failed {
                Button(topicFeed.failed ? "Try again" : "Show more") {
                    Task { await topicFeed.select(remote, refresh: true, more: topicFeed.next != nil) }
                }.buttonStyle(.bordered).padding()
            }
            if !videos.isEmpty && loading { ProgressView().frame(maxWidth: .infinity).padding() }
        }
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
    }

    var body: some View {
        GeometryReader { proxy in
            ScrollView { cards(height: proxy.size.height) }
                .coordinateSpace(name: "home-feed")
                .refreshable {
                    if let remote { await topicFeed.select(remote, refresh: true) }
                    else { await library.refresh() }
                }
        }
        .onChange(of: topics) { if !$0.contains(selection) { selection = "All" } }
        .onChange(of: chips) { if !$0 { selection = "All" } }
        .task(id: selection) { await topicFeed.select(remote) }
        .background(colors.background.ignoresSafeArea())
        .foregroundColor(colors.label).buttonStyle(.plain)
        .toolbar(.hidden, for: .navigationBar)
    }
}
