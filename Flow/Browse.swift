import SwiftUI
import UniformTypeIdentifiers

struct ChannelLink: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    let channel: Channel
    @State private var writing = false
    @State private var recent = [Video]()
    @State private var loading = false
    @State private var failed = false

    private func requestUploads() async {
        loading = true
        defer { loading = false }
        do {
            let received = try await YouTube.feed(for: channel.id)
            guard !Task.isCancelled else { return }
            recent = received.filter { library.showShorts || $0.isShort != true }
            failed = false
        } catch { if !Task.isCancelled { failed = true } }
    }

    var body: some View {
        NavigationLink {
            List {
                Section {
                    Button(library.follows(channel) ? "Unsubscribe" : "Subscribe") { library.toggleFollow(channel) }
                    Button { writing = true } label: { Label("Note", systemImage: "note.text") }
                    if let url = URL(string: "https://www.youtube.com/channel/\(channel.id)") {
                        Link("Open in YouTube", destination: url)
                    }
                }
                Section("Latest uploads") {
                    let videos = recent.isEmpty ? library.videos(from: [channel]) : recent
                    if videos.isEmpty {
                        if loading { ProgressView() }
                        else {
                            Text(failed ? "Couldn’t load uploads." : "No recent videos.")
                            Button("Refresh feed") { Task { await requestUploads() } }
                        }
                    }
                    ForEach(videos) { video in VideoRow(video: video, asMusic: Catalog.music.contains(channel)) }
                }
            }
            .task(id: channel.id) { if library.videos(from: [channel]).isEmpty { await requestUploads() } }
            .refreshable { await requestUploads() }
            .sheet(isPresented: $writing) { FlowNoteEditor(channel: channel) }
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

struct SubscriptionManager: View {
    @EnvironmentObject private var library: Library
    @State private var query = ""
    @State private var entering = false
    @State private var address = ""
    @State private var adding = false
    @State private var importPage = 3

    private var matches: [Channel] {
        library.data.following.filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        List {
            Section {
                Button { entering = true } label: {
                    Label("Subscribe by link or channel ID", systemImage: "plus")
                }.disabled(adding)
                if adding { ProgressView("Adding channel…") }
            }
            Section("Subscriptions") {
                if matches.isEmpty {
                    Text(query.isEmpty ? "No subscriptions yet" : "No matching channels").foregroundStyle(.secondary)
                }
                ForEach(matches) { channel in
                    ChannelLink(channel: channel)
                        .swipeActions {
                            Button("Unsubscribe", role: .destructive) { library.toggleFollow(channel) }
                        }
                }
            }
        }
        .navigationTitle("Channels")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Find channels")
        .toolbar { LibraryImportMenu(page: $importPage) }
        .alert("Subscribe to a channel", isPresented: $entering) {
            TextField("Channel ID or link", text: $address).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Subscribe") {
                let input = address
                address = ""
                Task {
                    adding = true
                    defer { adding = false }
                    await library.addChannel(input)
                }
            }
        } message: { Text("Paste a UC channel ID or a youtube.com/channel/ link.") }
    }
}

/// Files explicitly imported into Flow or already downloaded are available in
/// Local media. Downloads keeps remote links, live transfers and completed copies.
struct AssetCollection: View {
    @EnvironmentObject private var media: MediaStore
    @EnvironmentObject private var playback: NativePlayback
    @State private var importing = false
    @State private var picking = false
    @State private var adding = false
    @State private var problem: String?
    @State private var query = ""
    @State private var kind = 0
    let local: Bool

    private var current: [MediaAsset] {
        media.assets.filter { asset in
            let included = local ? asset.isOffline : asset.remoteURL != nil
            let matches = query.isEmpty || asset.title.localizedCaseInsensitiveContains(query)
            let type = kind == 0 || (local
                ? (kind == 1 ? !asset.isAudio : asset.isAudio)
                : (kind == 1 ? asset.isOffline : media.progress[asset.id] != nil))
            return included && matches && type
        }
    }

    private var action: String { local ? "Import from Files" : "Add media link" }

    private func add() {
        if local { picking = true } else { adding = true }
    }

    var body: some View {
        let assets = current
        List {
            Picker("Filter", selection: $kind) {
                Text("All").tag(0)
                Text(local ? "Videos" : "Offline").tag(1)
                Text(local ? "Music" : "Downloading").tag(2)
            }
            .pickerStyle(.segmented).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            if importing { ProgressView("Importing…") }
            if let message = problem ?? media.issue {
                Section {
                    Label(message, systemImage: "exclamationmark.circle")
                    Button("Dismiss") { problem = nil; media.issue = nil }
                }
            }
            if assets.isEmpty {
                if !query.isEmpty || kind != 0 {
                    Text("No matching media").foregroundStyle(.secondary)
                } else {
                    EmptyPanel(icon: local ? "photo.on.rectangle" : "arrow.down.to.line",
                               title: local ? "No local media" : "No downloads yet",
                               detail: local ? "Import a video or song from Files. Flow keeps a copy on this device." :
                                   "Add a direct video or audio link you have permission to use. YouTube videos play online.")
                }
                Button(action: add) { Label(action, systemImage: "plus") }.disabled(importing)
            } else {
                if let first = assets.first {
                    HStack {
                        Button { playback.play(first, queue: assets) } label: { Label("Play all", systemImage: "play.fill") }
                        Spacer()
                        Button { shuffle(assets) } label: { Label("Shuffle", systemImage: "shuffle") }
                            .disabled(assets.count < 2)
                    }.buttonStyle(.borderless)
                }
                ForEach(assets) { item in
                    HStack(spacing: 12) {
                        Button { playback.play(item, queue: assets) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: playback.current?.id == item.id ? "waveform" : item.symbol)
                                    .font(.title3).frame(width: 36, height: 48)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title).font(.body).lineLimit(2)
                                    Text(item.subtitle).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if !local { MediaDownloadButton(asset: item) }
                    }
                }
            }
            NavigationLink("Manage all files and links") { MediaLibraryScreen() }
        }
        .navigationTitle(local ? "Local media" : "Downloads")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Find music and videos")
        .toolbar { Button(action: add) { Label(action, systemImage: "plus") }.disabled(importing) }
        .sheet(isPresented: $adding) { AddMedia(video: nil) { kind = 0; query = "" } }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio, .movie]) { result in
            Task {
                importing = true
                defer { importing = false }
                do {
                    _ = try await media.importFile(result.get(), title: "")
                    kind = 0
                    query = ""
                } catch { problem = error.localizedDescription }
            }
        }
    }

    private func shuffle(_ items: [MediaAsset]) {
        guard let start = items.indices.randomElement() else { return }
        let shuffled = NativePolicy.shuffle(count: items.count, current: start).map { items[$0] }
        if let first = shuffled.first { playback.play(first, queue: shuffled) }
    }
}
