import SwiftUI

struct ChannelLink: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    let channel: Channel
    var body: some View {
        NavigationLink {
            List {
                Section {
                    Button(library.follows(channel) ? "Unfollow" : "Follow") { library.toggleFollow(channel) }
                }
                Section("Latest uploads") {
                    let videos = library.videos(from: [channel])
                    if videos.isEmpty {
                        if library.refreshing { ProgressView() }
                        else { Button("Refresh feed") { Task { await library.refresh() } } }
                    }
                    ForEach(videos) { video in VideoRow(video: video, asMusic: Catalog.music.contains(channel)) }
                }
            }
            .refreshable { await library.refresh() }
            .navigationTitle(channel.name)
            .navigationBarTitleDisplayMode(.inline)
        } label: {
            HStack(spacing: 12) {
                Text(String(channel.name.prefix(1))).font(.headline).foregroundColor(colors.primary)
                    .frame(width: 34, height: 34).background(colors.primary.opacity(0.14), in: Circle())
                Text(channel.name).lineLimit(1)
                Spacer()
                if library.follows(channel) {
                    Image(systemName: "checkmark").foregroundColor(colors.primary).accessibilityLabel("Following")
                }
            }
        }
    }
}

struct LibraryCollection: View {
    @EnvironmentObject private var library: Library
    @State var page: Int
    var body: some View {
        List {
            if page == 0 {
                if library.data.saved.isEmpty {
                    EmptyPanel(icon: "bookmark", title: "Save it for later", detail: "Choose Save video from a video’s menu to keep its link here.")
                }
                ForEach(library.data.saved) { video in VideoRow(video: video) }
                    .onDelete { library.data.saved.remove(atOffsets: $0) }
            } else if page == 1 {
                if let first = library.data.queue.first {
                    Button { library.play(first) } label: { Label("Start queue", systemImage: "play.fill") }
                } else {
                    EmptyPanel(icon: "text.badge.plus", title: "Your queue is empty", detail: "Choose Add to queue from a video’s menu to line up your next watch.")
                }
                ForEach(library.data.queue) { video in VideoRow(video: video) }
                    .onMove { library.data.queue.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { library.data.queue.remove(atOffsets: $0) }
            } else if page == 2 {
                if !library.data.recordHistory { Text("Watch history is paused.").foregroundStyle(.secondary) }
                if library.data.history.isEmpty {
                    EmptyPanel(icon: "clock", title: "No watch history", detail: "Videos appear here once playback starts.")
                }
                ForEach(library.data.history) { video in VideoRow(video: video) }
                    .onDelete { indices in
                        for index in indices {
                            let id = library.data.history[index].id
                            library.data.removeProgress(id)
                        }
                        library.data.history.remove(atOffsets: indices)
                    }
            } else {
                PlaylistRows()
            }
        }
        .navigationTitle(["Watch Later", "Queue", "History", "Playlists"][page])
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if page == 1 && !library.data.queue.isEmpty { EditButton() }
                LibraryImportMenu(page: $page)
            }
        }
    }
}
