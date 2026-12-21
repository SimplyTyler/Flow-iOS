// SPDX-License-Identifier: GPL-3.0-only
// Based on Flow's SubscriptionsEmptyState, LibraryScreen and LibrarySectionList.
import SwiftUI

struct FollowingScreen: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    @State private var selected: Channel?
    @AppStorage("subscriptionsFullWidth") private var grid = false
    let openSettings: () -> Void
    let search: () -> Void

    private var channels: [Channel] { library.data.following }
    private var current: Channel? { channels.first { $0.id == selected?.id } }

    var body: some View {
        VStack(spacing: 0) {
            FlowHeader(title: "Subscriptions", search: search, settings: openSettings, mode: $grid)
            if channels.isEmpty {
                Button(action: search) {
                    VStack(spacing: 0) {
                        VStack(spacing: 5) {
                            Rectangle().frame(width: 30, height: 5)
                            Rectangle().frame(width: 40, height: 5)
                            RoundedRectangle(cornerRadius: 5).frame(width: 50, height: 30)
                                .overlay(Image(systemName: "play.fill").font(.body).foregroundColor(colors.background))
                        }
                        .foregroundColor(colors.primary.opacity(0.5)).frame(width: 64, height: 64)
                        Text("No Subscriptions Yet").font(.title2.bold()).padding(.top, 16)
                        Text("Subscribe to channels to see their latest videos here")
                            .font(.system(size: 15)).foregroundColor(colors.subtle).padding(.top, 8)
                            .lineLimit(2).minimumScaleFactor(0.88)
                    }
                    .multilineTextAlignment(.center).padding(.horizontal, 8).padding(.top, 78)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .accessibilityHint("Search YouTube for a channel")
            } else {
                feed
            }
        }
        .background(colors.background.ignoresSafeArea()).foregroundColor(colors.label)
        .buttonStyle(.plain).toolbar(.hidden, for: .navigationBar)
        .onChange(of: library.profileID) { _ in selected = nil }
    }

    private var feed: some View {
        let videos = library.videos(from: current.map { [$0] } ?? channels)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                NavigationLink { SubscriptionManager() } label: {
                    HStack {
                        Text("Quick access").font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }.padding(12)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(channels) { channel in
                            Button { selected = current?.id == channel.id ? nil : channel } label: {
                                VStack(spacing: 6) {
                                    ChannelPortrait(name: channel.name, url: avatar(channel), size: 55)
                                        .overlay { if channel.id == current?.id { Circle().stroke(colors.primary, lineWidth: 2) } }
                                    Text(channel.name).lineLimit(1).font(.caption)
                                }.frame(width: 70)
                            }
                        }
                    }.padding(.horizontal, 12)
                }
                Divider().padding(.vertical, 12)
                HStack {
                    FlowPill(name: "All", selected: current == nil) { selected = nil }
                    if let current {
                        FlowPill(name: current.name, selected: true) { selected = nil }
                    }
                    NavigationLink { SubscriptionManager() } label: {
                        Image(systemName: "pencil").frame(width: 42, height: 42)
                    }.accessibilityLabel("Manage channels")
                    Spacer()
                    if library.refreshing { ProgressView() }
                }.padding(.horizontal, 12)
                if let last = library.lastRefresh {
                    HStack(spacing: 4) { Text("Last refreshed"); Text(last, style: .relative); Text("ago") }
                        .font(.caption).foregroundColor(colors.subtle).padding(12)
                }
                if videos.isEmpty && !library.refreshing {
                    EmptyPanel(icon: "play.rectangle.on.rectangle", title: "No recent uploads",
                               detail: "Pull down to refresh your subscriptions.")
                }
                if grid {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 340), spacing: 12)], spacing: 16) {
                        ForEach(videos) { FeedVideo(video: $0) }
                    }
                } else {
                    ForEach(videos) { VideoRow(video: $0).padding(.horizontal, 12).padding(.vertical, 8) }
                }
            }.frame(maxWidth: 960).frame(maxWidth: .infinity)
        }
        .refreshable { await library.refresh() }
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

    private var downloads: [MediaAsset] { media.assets.filter { $0.remoteURL != nil && $0.isOffline } }

    private var isEmpty: Bool {
        let data = library.data
        return data.history.isEmpty && data.playlists?.isEmpty != false && data.saved.isEmpty &&
            data.likedVideos?.isEmpty != false && downloads.isEmpty && media.progress.isEmpty && data.queue.isEmpty
    }

    private func label(_ icon: String, _ name: String, _ caption: String) -> some View {
        HStack(spacing: 15) {
            Image(systemName: icon).font(.system(size: 20)).frame(width: 46, height: 46)
                .background(colors.label.opacity(0.20), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 15, weight: .semibold))
                Text(caption).font(.system(size: 13)).lineLimit(1).foregroundColor(colors.subtle)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption.weight(.medium)).foregroundColor(colors.subtle)
        }
        .padding(.vertical, 11).padding(.trailing, 7).contentShape(Rectangle())
    }

    private func row<D: View>(_ icon: String, _ name: String, _ caption: String,
                              @ViewBuilder destination: () -> D) -> some View {
        NavigationLink(destination: destination()) { label(icon, name, caption) }
    }

    private func heading(_ name: String) -> some View {
        Text(name).font(.system(size: 15, weight: .medium)).foregroundColor(colors.primary)
            .padding(.vertical, 9)
    }

    private var downloadRow: some View {
        let count = downloads.count
        let subtitle = media.progress.isEmpty ? (count == 0 ? "No downloads yet" : "\(count) downloads") :
            "\(media.progress.count) downloading"
        return row("arrow.down.to.line", "Downloads", subtitle) { AssetCollection(local: false) }
    }

    private var personal: some View {
        let data = library.data
        let tracks = data.musicIDs ?? []
        let liked = data.likedVideos ?? []
        let songs = liked.filter { tracks.contains($0.id) }
        let videos = liked.filter { !tracks.contains($0.id) }
        let clips = data.saved.filter { $0.isShort == true }
        return VStack(alignment: .leading, spacing: 0) {
            heading("Your Content")
            row("clock.arrow.circlepath", "History", "\(data.history.count) items") { LibraryCollection(page: 2) }
            row("music.note.list", "Playlists", "\(data.playlists?.count ?? 0) playlists") { LibraryCollection(page: 3) }
            row("clock", "Watch Later", "\(data.saved.count) videos") { LibraryCollection(page: 0) }
            row("hand.thumbsup", "Liked videos", "\(videos.count) videos") { Favorites(title: "Liked videos", items: videos) }
            row("heart", "Liked music", "\(songs.count) songs") { Favorites(title: "Liked music", items: songs, music: true) }
            downloadRow
            if library.showShorts {
                row("play.rectangle", "Saved Shorts", "\(clips.count) Shorts") { Favorites(title: "Saved Shorts", items: clips) }
            }
            if !data.queue.isEmpty {
                row("list.bullet", "Queue", "\(data.queue.count) videos") { LibraryCollection(page: 1) }
            }
        }
    }

    private var recap: some View {
        NavigationLink {
            RecapScreen()
        } label: {
            HStack(spacing: 16) {
                Image(systemName: "chart.xyaxis.line").font(.title3.weight(.semibold))
                    .foregroundColor(colors.onPrimary)
                    .background { Image(systemName: "seal.fill").font(.system(size: 43)).foregroundColor(colors.primary) }
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Flow Recap").font(.system(size: 15, weight: .semibold))
                    Text("What you watched and listened to, month by month").font(.system(size: 13))
                        .lineSpacing(2).foregroundColor(colors.subtle)
                }
                Spacer(minLength: 3)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
            }
            .multilineTextAlignment(.leading).padding(.horizontal, 16).padding(.vertical, 14)
            .frame(minHeight: 82).background(colors.surface, in: RoundedRectangle(cornerRadius: 26))
        }
    }

    private var empty: some View {
        VStack(spacing: 0) {
            Image("FlowLibrary").renderingMode(.template).resizable().scaledToFit().frame(width: 42, height: 42)
                .foregroundColor(colors.subtle).frame(width: 88, height: 88)
                .background { Image(systemName: "seal.fill").font(.system(size: 84)).foregroundColor(colors.label.opacity(0.20)) }
            Text("Your library is empty").font(.system(size: 15)).padding(.top, 13)
            Text("Videos and music you watch, like, save or download will collect here.")
                .font(.system(size: 13)).lineSpacing(2).multilineTextAlignment(.center)
                .frame(maxWidth: 325).padding(.top, 9)
        }
        .foregroundColor(colors.subtle).frame(maxWidth: .infinity)
        .padding(.top, 52).padding(.bottom, 50)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("Settings & Data")
            if isEmpty { downloadRow }
            row("photo.on.rectangle", "Local media", "Play videos and music on this device") { AssetCollection(local: true) }
            row("note.text", "Notes", "Your notes on videos and channels") { FlowNotesScreen() }
            Button(action: openSettings) {
                label("gearshape", "Settings", "Playback, downloads, appearance and data")
            }
            if isEmpty {
                row("music.note.list", "Playlists", "Create or import a playlist") { LibraryCollection(page: 3) }
            }
            row("play.rectangle.on.rectangle", "Subscriptions", "Manage channels and imports") { SubscriptionManager() }
            row("brain", "Your taste", "How Flow learns from you") { TasteScreen() }
            row("icloud.and.arrow.up", "Backup & restore", "Playlists, subscriptions and saved videos") { LibraryBackupScreen() }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            FlowHeader(title: "Library", search: search, settings: openSettings)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    recap
                    if isEmpty { empty }
                    else { personal.padding(.vertical, 18).padding(.horizontal, 7) }
                    settings.padding(.horizontal, 7)
                }
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24).frame(maxWidth: 680)
            }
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
