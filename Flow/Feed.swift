import SwiftUI

struct HomeScreen: View {
    @EnvironmentObject private var library: Library
    let openSettings: () -> Void
    let search: () -> Void
    @State private var music = false

    var body: some View {
        let items = music ? library.videos(from: Catalog.music) : library.recommendations
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 16) {
                    Image(systemName: "waveform").font(.title.weight(.bold)).foregroundColor(.flow)
                    Text("Flow").font(.system(.largeTitle, design: .rounded).weight(.bold))
                    Spacer()
                    Button(action: search) { Image(systemName: "magnifyingglass") }.accessibilityLabel("Search")
                    Button(action: openSettings) { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("Settings")
                }
                .font(.title3.weight(.semibold))
                Picker("Feed", selection: $music) {
                    Text(library.data.personalize ? "For you" : "Latest").tag(false)
                    Text("Music").tag(true)
                }
                .pickerStyle(.segmented)

                if !music && library.data.recordHistory {
                    let resume = library.data.history.filter { library.data.positions[$0.id] != nil }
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

                if let top = items.first {
                    Spotlight(video: top)
                    HStack {
                        Text(music ? "More music" : "More to explore").font(.title2.bold())
                        Spacer()
                        if library.refreshing { ProgressView() }
                    }
                    ForEach(items.dropFirst()) { video in
                        VideoRow(video: video)
                    }
                } else if library.refreshing {
                    ProgressView("Loading YouTube feeds…").frame(maxWidth: .infinity).padding(.vertical, 70)
                } else {
                    EmptyPanel(icon: "rectangle.stack", title: "No new uploads", detail: "Refresh your feeds or search YouTube for a video.")
                    Button("Search YouTube", action: search).buttonStyle(.bordered)
                }
                if !library.failed.isEmpty && !library.refreshing {
                    Button("Some feeds didn’t load. Retry") { Task { await library.refresh() } }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await library.refresh() }
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct Thumbnail: View {
    @EnvironmentObject private var library: Library
    let video: Video
    var body: some View {
        Color(uiColor: .secondarySystemFill)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                AsyncImage(url: video.thumbnail) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "play.rectangle").foregroundStyle(.secondary)
                }
                .allowsHitTesting(false)
            }
            .clipped()
            .overlay(alignment: .bottom) {
                if library.data.recordHistory, let point = library.data.positions[video.id] {
                    ProgressView(value: point.fraction).tint(.mint).background(.black.opacity(0.5))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct Spotlight: View {
    @EnvironmentObject private var library: Library
    let video: Video

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { library.play(video) } label: {
                Thumbnail(video: video)
                    .overlay(alignment: .bottomLeading) {
                        Image(systemName: "play.fill").font(.title3)
                            .foregroundColor(.black)
                            .frame(width: 46, height: 46)
                            .background(.mint, in: Circle())
                            .padding(14)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play \(video.title)")
            HStack(alignment: .top) {
                Button { library.play(video) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(video.title).font(.title3.bold()).lineLimit(3).multilineTextAlignment(.leading)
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
    var body: some View {
        HStack(spacing: 4) {
            Button { library.play(video) } label: {
                HStack(spacing: 12) {
                    Thumbnail(video: video).frame(width: 112)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(video.title).font(.subheadline.weight(.semibold)).lineLimit(3).multilineTextAlignment(.leading)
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
            Image(systemName: icon).font(.largeTitle).foregroundColor(.flow)
            Text(title).font(.title3.bold())
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }
}
