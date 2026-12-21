import SwiftUI

struct FollowingScreen: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    @State private var input = ""
    @State private var enterChannel = false
    @State private var selected: Channel?
    let openSettings: () -> Void
    let search: () -> Void

    private var channels: [Channel] {
        library.data.following.isEmpty ? Catalog.starter : library.data.following
    }

    var body: some View {
        let feed = library.videos(from: selected.map { [$0] } ?? library.data.following)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                FlowHeader(title: "Subscriptions", search: search, settings: openSettings, add: { enterChannel = true })
                Text(library.data.following.isEmpty ? "Suggested channels" : "Quick access")
                    .font(.subheadline.weight(.medium)).padding(12)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(channels) { channel in
                            Button { selected = selected?.id == channel.id ? nil : channel } label: {
                                VStack(spacing: 6) {
                                    ChannelPortrait(name: channel.name, url: avatar(channel), size: 55)
                                        .overlay { if channel.id == selected?.id { Circle().stroke(colors.primary, lineWidth: 2) } }
                                    Text(channel.name).lineLimit(1).font(.caption)
                                }.frame(width: 70)
                            }
                        }
                    }.padding(.horizontal, 12)
                }
                Divider().padding(.vertical, 12)
                HStack {
                    FlowPill(name: "All", selected: selected == nil) { selected = nil }
                    if let selected {
                        Button(library.follows(selected) ? "Unsubscribe" : "Subscribe") {
                            library.toggleFollow(selected)
                            self.selected = nil
                        }.buttonStyle(.bordered)
                    }
                    Spacer()
                    NavigationLink {
                        List(channels) { channel in ChannelLink(channel: channel) }.navigationTitle("Channels")
                    } label: { Image(systemName: "list.bullet").frame(width: 44, height: 44) }
                        .accessibilityLabel("Manage channels")
                }.padding(.horizontal, 12)
                if let last = library.lastRefresh {
                    HStack(spacing: 4) { Text("Last refreshed"); Text(last, style: .relative); Text("ago") }
                        .font(.caption).foregroundStyle(.secondary).padding(12)
                }
                if feed.isEmpty && !library.refreshing {
                    EmptyPanel(icon: "play.rectangle.on.rectangle", title: "Find your channels",
                               detail: "Choose a channel above or subscribe from any video’s menu.")
                    Button("Search YouTube", action: search).buttonStyle(.bordered).frame(maxWidth: .infinity)
                }
                if library.refreshing { ProgressView().frame(maxWidth: .infinity).padding() }
                ForEach(feed) { FeedVideo(video: $0) }
            }.frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(colors.background.ignoresSafeArea()).foregroundColor(colors.label)
        .buttonStyle(.plain).toolbar(.hidden, for: .navigationBar)
        .refreshable { await library.refresh() }
        .alert("Subscribe to a channel", isPresented: $enterChannel) {
            TextField("Channel ID or link", text: $input).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Subscribe") {
                let value = input
                input = ""
                Task { await library.addChannel(value) }
            }
        } message: { Text("Paste the UC channel ID or the youtube.com/channel/ link.") }
    }

    private func avatar(_ channel: Channel) -> URL? {
        let known = library.data.history + library.data.saved + library.discovery
        return known.first { $0.channelID == channel.id && $0.avatarURL != nil }?.avatarURL
    }
}

struct LibraryScreen: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var media: MediaStore
    @Environment(\.flowColors) private var colors
    let openSettings: () -> Void
    let search: () -> Void

    private func row<D: View>(_ icon: String, _ name: String, _ caption: String,
                              @ViewBuilder destination: () -> D) -> some View {
        NavigationLink(destination: destination()) {
            HStack(spacing: 16) {
                Image(systemName: icon).font(.title3).frame(width: 46, height: 46)
                    .background(colors.label.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(name).font(.body)
                    Text(caption).font(.subheadline).foregroundColor(colors.subtle)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.subheadline)
            }.padding(.vertical, 9).contentShape(Rectangle())
        }
    }

    private var personal: some View {
        let data = library.data
        let tracks = data.musicIDs ?? []
        let liked = data.likedVideos ?? []
        let songs = liked.filter { tracks.contains($0.id) }
        let videos = liked.filter { !tracks.contains($0.id) }
        let clips = data.saved.filter { $0.isShort == true }
        return VStack(alignment: .leading, spacing: 0) {
            Text("Your Content").font(.headline).padding(.vertical, 12)
            row("clock.arrow.circlepath", "History", "\(data.history.count) items") { LibraryCollection(page: 2) }
            row("music.note.list", "Playlists", "\(data.playlists?.count ?? 0) playlists") { LibraryCollection(page: 3) }
            row("clock", "Watch Later", "\(data.saved.count) videos") { LibraryCollection(page: 0) }
            row("hand.thumbsup", "Liked videos", "\(videos.count) videos") { Favorites(title: "Liked videos", items: videos) }
            row("heart", "Liked music", "\(songs.count) songs") { Favorites(title: "Liked music", items: songs, music: true) }
            row("arrow.down.to.line", "Downloads", "\(media.assets.filter { $0.isOffline }.count) downloads") { MediaLibraryScreen() }
            row("play.square.stack", "Saved Shorts", "\(clips.count) Shorts") { Favorites(title: "Saved Shorts", items: clips) }
            row("text.line.first.and.arrowtriangle.forward", "Queue", "\(data.queue.count) videos") { LibraryCollection(page: 1) }
        }
    }

    var body: some View {
        ScrollView {
            FlowHeader(title: "Library", search: search, settings: openSettings)
            VStack(alignment: .leading, spacing: 12) {
                NavigationLink {
                    RecapScreen()
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "chart.xyaxis.line").font(.title2).frame(width: 44, height: 44)
                            .background(colors.label, in: Circle()).foregroundColor(colors.background)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Flow Recap").font(.body.weight(.medium))
                            Text("What you watched and listened to, month by month").font(.subheadline).foregroundColor(colors.subtle)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.subheadline)
                    }
                    .multilineTextAlignment(.leading).padding(16)
                    .background(colors.surface, in: RoundedRectangle(cornerRadius: 23))
                }
                personal
                Text("Settings & Data").font(.headline).padding(.top, 12)
                row("brain", "Your taste", "How Flow learns from you") { TasteScreen() }
                row("icloud.and.arrow.up", "Backup & restore", "Playlists, subscriptions and saved videos") { LibraryBackupScreen() }
            }.padding(.horizontal, 20).frame(maxWidth: 680)
        }
        .background(colors.background.ignoresSafeArea()).foregroundColor(colors.label)
        .buttonStyle(.plain).toolbar(.hidden, for: .navigationBar)
    }
}

private struct Favorites: View {
    let title: String
    let items: [Video]
    var music = false
    var body: some View {
        List {
            if items.isEmpty { Text("Nothing here yet.").foregroundStyle(.secondary) }
            ForEach(items) { VideoRow(video: $0, asMusic: music) }
        }.navigationTitle(title)
    }
}

private struct RecapScreen: View {
    @EnvironmentObject private var library: Library
    var body: some View {
        let groups = Dictionary(grouping: library.data.history) { video -> Date in
            guard let date = library.data.events?[video.id]?.date else { return .distantPast }
            return Calendar.current.dateInterval(of: .month, for: date)?.start ?? .distantPast
        }
        List {
            if groups.isEmpty { Text("Watch or listen to something to start your recap.") }
            ForEach(groups.keys.sorted(by: >), id: \.self) { month in
                let items = groups[month] ?? []
                let music = items.filter { library.data.musicIDs?.contains($0.id) == true }.count
                let label = month == .distantPast ? "Earlier" : month.formatted(.dateTime.month(.wide).year())
                Section(label) {
                    Text("\(items.count - music) videos · \(music) songs").font(.headline)
                    ForEach(items) { VideoRow(video: $0) }
                }
            }
        }.navigationTitle("Flow Recap")
    }
}
