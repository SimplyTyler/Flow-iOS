import SwiftUI

struct HomeScreen: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    let music: Bool
    let openSettings: () -> Void
    let search: () -> Void
    @State private var selection = ""
    @StateObject private var topicFeed = TopicFeed()

    private var selectedTopic: FlowTopic? { Discovery.topics.first { $0.id == selection } }
    private var loading: Bool {
        selectedTopic == nil ? library.refreshing : (topicFeed.topicID != selection || topicFeed.loading)
    }

    private var items: [Video] {
        if music { return library.music }
        if selection == "shorts" && library.showShorts { return library.shorts }
        if selection == "latest" { return library.videos(from: library.sources) }
        if selection == "explore" { return library.discovery.filter { library.showShorts || $0.isShort != true } }
        guard let topic = selectedTopic else { return library.recommendations }
        if topicFeed.topicID == selection, !topicFeed.videos.isEmpty {
            return topicFeed.videos.filter { library.showShorts || $0.isShort != true }
        }
        return library.recommendations.filter(topic.matches)
    }

    private func chip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
                .padding(.vertical, 9).padding(.horizontal, 15)
                .foregroundColor(active ? colors.background : colors.label)
                .background(active ? colors.label : colors.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if music && library.data.personalize {
                    ForEach(MusicSurface.allCases) { item in
                        chip(item.title, active: library.surface == item) { library.surface = item }
                    }
                } else if !music {
                    chip(library.data.personalize ? "For you" : "All", active: selection.isEmpty) { selection = "" }
                    if library.data.personalize {
                        chip("Latest", active: selection == "latest") { selection = "latest" }
                    }
                    if library.showShorts {
                        chip("Shorts", active: selection == "shorts") { selection = "shorts" }
                    }
                    chip("Explore", active: selection == "explore") { selection = "explore" }
                    ForEach(Discovery.topics) { topic in
                        chip(topic.name, active: selection == topic.id) { selection = topic.id }
                    }
                } else {
                    Text("Latest music").font(.headline)
                }
            }
        }
    }

    @ViewBuilder
    private var continueWatching: some View {
        if !music && selection.isEmpty && library.data.recordHistory {
            let resume = library.data.history.filter {
                library.data.positions[$0.id] != nil && (library.showShorts || $0.isShort != true)
            }
            if !resume.isEmpty {
                Text("Continue watching").font(.headline)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(resume.prefix(8)) { video in
                            Button { library.play(video) } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    Thumbnail(video: video)
                                    Text(video.title).font(.subheadline.bold()).lineLimit(2)
                                }
                                .frame(width: 184, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var header: some View {
        HStack(spacing: 16) {
            Image("FlowLogo").resizable().scaledToFit().frame(width: 36, height: 36).accessibilityHidden(true)
            Text(music ? "Music" : "Flow").font(.system(.title, design: .rounded).weight(.bold))
            Spacer()
            Button(action: search) { Image(systemName: "magnifyingglass") }.accessibilityLabel("Search")
            Button(action: openSettings) { Image(systemName: "gearshape") }.accessibilityLabel("Settings")
        }
        .font(.title3.weight(.semibold))
        .tint(colors.label)
    }

    var body: some View {
        let videos = items
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                header
                filters
                if library.rankingUnavailable && selection.isEmpty {
                    Text("Some recommendations are unavailable. Recent uploads are shown instead.")
                        .font(.caption).foregroundColor(colors.subtle)
                }

                continueWatching
                if let top = videos.first {
                    Spotlight(video: top, asMusic: music)
                    HStack {
                        if videos.count > 1 { Text(moreTitle).font(.title2.bold()) }
                        Spacer()
                        if loading { ProgressView() }
                    }
                    ForEach(videos.dropFirst()) { video in
                        VideoRow(video: video, asMusic: music)
                    }
                } else if loading {
                    ProgressView("Loading YouTube feeds…").frame(maxWidth: .infinity).padding(.vertical, 70)
                } else if music && library.data.personalize && library.surface.usesHistory {
                    EmptyPanel(icon: "music.note", title: "Start your mix", detail: "Listen to a few tracks with watch history enabled to fill this mix.")
                    Button("Find music", action: search).buttonStyle(.bordered)
                } else {
                    EmptyPanel(icon: "rectangle.stack", title: "No new uploads", detail: "Refresh your feeds or search YouTube for a video.")
                    Button("Search YouTube", action: search).buttonStyle(.bordered)
                }
                if let topic = selectedTopic, topicFeed.topicID == selection, !loading {
                    if topicFeed.failed {
                        Button("Couldn’t load YouTube results. Retry") {
                            Task { await topicFeed.select(topic, refresh: true, more: topicFeed.next != nil) }
                        }
                    } else if topicFeed.next != nil {
                        Button("Show more \(topic.name)") {
                            Task { await topicFeed.select(topic, more: true) }
                        }
                        .buttonStyle(.bordered)
                    }
                } else if selectedTopic == nil && !library.refreshing && (!library.failed.isEmpty || (selection == "explore" && library.discovery.isEmpty)) {
                    Button("Some feeds didn’t load. Retry") { Task { await library.refresh() } }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(colors.background.ignoresSafeArea())
        .foregroundColor(colors.label)
        .onChange(of: library.data.personalize) { _ in selection = "" }
        .onChange(of: library.showShorts) { if !$0 && selection == "shorts" { selection = "" } }
        .task(id: selection) { await topicFeed.select(selectedTopic) }
        .refreshable {
            if let topic = selectedTopic { await topicFeed.select(topic, refresh: true) }
            else { await library.refresh() }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private var moreTitle: String {
        if music { return "More music" }
        if let topic = selectedTopic { return "More in \(topic.name)" }
        return selection == "shorts" ? "More Shorts" : "More to explore"
    }
}

struct Thumbnail: View {
    @EnvironmentObject private var library: Library
    let video: Video
    var branding: FlowBranding? = nil

    private var placeholder: some View {
        Image(systemName: "play.rectangle").foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var art: some View {
        if let url = branding?.thumbnailUrl {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFill()
                case .failure: fallback
                default: placeholder
                }
            }
        } else {
            fallback
        }
    }

    private var fallback: some View {
        let url = branding?.youTubeFrames == true
            ? video.thumbnail.deletingLastPathComponent().appendingPathComponent("hq2.jpg")
            : video.thumbnail
        return AsyncImage(url: url) { image in
            image.resizable().scaledToFill()
        } placeholder: { placeholder }
    }

    var body: some View {
        Color(uiColor: .secondarySystemFill)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay { art.allowsHitTesting(false) }
            .clipped()
            .overlay(alignment: .bottom) {
                if library.data.recordHistory, let point = library.data.positions[video.id] {
                    ProgressView(value: point.fraction).background(.black.opacity(0.5))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct Spotlight: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    let video: Video
    var asMusic = false

    var body: some View {
        BrandedVideo(video: video) { title, branding in
            content(title: title, branding: branding)
        }
    }

    private func content(title: String, branding: FlowBranding?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { library.play(video, asMusic: asMusic) } label: {
                Thumbnail(video: video, branding: branding)
                    .overlay(alignment: .bottomLeading) {
                        Image(systemName: "play.fill").font(.title3)
                            .foregroundColor(colors.onPrimary)
                            .frame(width: 46, height: 46)
                            .background(colors.primary, in: Circle())
                            .padding(14)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play \(title)")
            HStack(alignment: .top) {
                Button { library.play(video, asMusic: asMusic) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title).font(.title3.bold()).lineLimit(3).multilineTextAlignment(.leading)
                        Credit(video: video)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                VideoMenu(video: video)
            }
        }
    }
}

struct Credit: View {
    let video: Video
    var body: some View {
        HStack(spacing: 4) {
            if video.isShort == true {
                Image(systemName: "rectangle.portrait.fill").accessibilityLabel("Short")
            }
            Text(video.channel)
            if let date = video.published {
                Text("·")
                Text(date, style: .relative)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}

struct VideoRow: View {
    @EnvironmentObject private var library: Library
    let video: Video
    var asMusic = false
    var body: some View {
        BrandedVideo(video: video) { title, branding in
            content(title: title, branding: branding)
        }
    }

    private func content(title: String, branding: FlowBranding?) -> some View {
        HStack(spacing: 4) {
            Button { library.play(video, asMusic: asMusic) } label: {
                HStack(spacing: 12) {
                    Thumbnail(video: video, branding: branding).frame(width: 112)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title).font(.subheadline.weight(.semibold)).lineLimit(3).multilineTextAlignment(.leading)
                        Credit(video: video)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            VideoMenu(video: video)
        }
    }
}

struct VideoMenu: View {
    @EnvironmentObject private var library: Library
    let video: Video
    var body: some View {
        Menu {
            Button { library.toggleSave(video) } label: {
                Label(library.isSaved(video) ? "Remove from saved" : "Save video", systemImage: "bookmark")
            }
            Button { library.toggleQueue(video) } label: {
                Label(library.isQueued(video) ? "Remove from queue" : "Add to queue", systemImage: "text.badge.plus")
            }
            PlaylistButton(video: video)
            if let id = video.channelID {
                let channel = Channel(id: id, name: video.channel)
                Button { library.toggleFollow(channel) } label: {
                    Label(library.follows(channel) ? "Unfollow \(video.channel)" : "Follow \(video.channel)", systemImage: "person.crop.circle")
                }
            }
            ShareLink(item: video.url)
            Link("Open in YouTube", destination: video.url)
        } label: {
            Image(systemName: "ellipsis").font(.body.bold())
                .frame(width: 36, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Options for \(video.title)")
    }
}

struct EmptyPanel: View {
    let icon: String
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.largeTitle).foregroundStyle(.tint)
            Text(title).font(.title3.bold())
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }
}
