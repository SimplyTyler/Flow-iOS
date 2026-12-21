import SwiftUI

struct SearchScreen: View {
    @EnvironmentObject private var library: Library
    @Binding var request: SearchRequest?
    @State private var text = ""
    @Binding var music: Bool
    @FocusState private var editing: Bool

    private var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var matches: [Video] {
        let sources = music ? Catalog.music : library.sources
        let local = library.data.saved + library.data.queue + library.videos(from: sources)
        var ids = Set<String>()
        return local.filter { item in
            (item.title + " " + item.channel).localizedCaseInsensitiveContains(query) && ids.insert(item.id).inserted
        }
    }

    var body: some View {
        List {
            Section {
                Picker("Search in", selection: $music) {
                    Text("YouTube").tag(false)
                    Text("YouTube Music").tag(true)
                }
                .pickerStyle(.segmented)
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search or paste a video link", text: $text)
                        .focused($editing).autocorrectionDisabled().textInputAutocapitalization(.never)
                        .submitLabel(.search).onSubmit(submit)
                    if !text.isEmpty {
                        Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel("Clear")
                    }
                }
                if library.loadingLink {
                    ProgressView("Opening video…")
                } else if !query.isEmpty {
                    Button(action: submit) {
                        if query.contains("/"), YouTube.videoID(query) != nil {
                            Label("Open video", systemImage: "play.fill")
                        } else {
                            Label("Search \(music ? "YouTube Music" : "YouTube") for “\(query)”", systemImage: "arrow.up.right")
                        }
                    }
                    if !query.contains("/"), let id = YouTube.videoID(query) {
                        Button("Open as a video ID") { library.openVideo(id, asMusic: music) }
                    }
                }
            } footer: {
                Text("Typing filters your videos here. Submit to open YouTube results or play a link.")
            }
            if query.isEmpty {
                Section("Explore channels") {
                    ForEach(music ? Catalog.music : Catalog.starter) { channel in
                        ChannelLink(channel: channel)
                    }
                }
            } else {
                Section("On this device") {
                    if matches.isEmpty { Text("No local matches").foregroundStyle(.secondary) }
                    ForEach(matches) { video in VideoRow(video: video, asMusic: music) }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Search")
    }

    private func submit() {
        guard !query.isEmpty, !library.loadingLink else { return }
        editing = false
        if query.contains("/"), let id = YouTube.videoID(query) {
            library.openVideo(id, asMusic: music || URL(string: query)?.host == "music.youtube.com",
                              isShort: YouTube.shortID(query) == id)
        } else {
            request = SearchRequest(query: query, music: music)
        }
    }
}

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

struct FollowingScreen: View {
    @EnvironmentObject private var library: Library
    @State private var input = ""
    @State private var enterChannel = false
    @State private var loading = false

    var body: some View {
        List {
            if loading { ProgressView("Looking up channel…") }
            if library.data.following.isEmpty {
                Section {
                    EmptyPanel(icon: "rectangle.stack", title: "Build your feed",
                               detail: "Pick a channel below to follow its uploads, or add a channel ID with the plus button.")
                }
                Section("Suggested channels") {
                    ForEach(Catalog.starter) { channel in ChannelLink(channel: channel) }
                }
            } else {
                Section("Channels") {
                    ForEach(library.data.following) { channel in
                        ChannelLink(channel: channel)
                            .swipeActions {
                                Button("Unfollow", role: .destructive) { library.toggleFollow(channel) }
                            }
                    }
                }
                Section("Latest uploads") {
                    if library.data.following.contains(where: { library.failed.contains($0.id) }) {
                        Button("A channel failed to load. Retry") { Task { await library.refresh() } }
                    }
                    ForEach(library.videos(from: library.data.following)) { video in VideoRow(video: video) }
                }
            }
        }
        .navigationTitle("Following")
        .refreshable { await library.refresh() }
        .toolbar {
            Button { enterChannel = true } label: { Label("Add channel", systemImage: "plus") }
                .disabled(loading)
        }
        .alert("Follow a channel", isPresented: $enterChannel) {
            TextField("Channel ID or link", text: $input).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Cancel", role: .cancel) {}
            Button("Follow") {
                let value = input
                input = ""
                loading = true
                Task {
                    await library.addChannel(value)
                    loading = false
                }
            }
        } message: {
            Text("Paste the ID starting with UC or a youtube.com/channel/ link. @handles don’t include a channel ID.")
        }
    }
}

struct LibraryScreen: View {
    @EnvironmentObject private var library: Library
    @State private var page = 0
    var body: some View {
        List {
            MediaLibraryLink()
            Picker("Collection", selection: $page) {
                Text("Saved").tag(0)
                Text("Queue").tag(1)
                Text("History").tag(2)
                Text("Playlists").tag(3)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))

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
        .navigationTitle("Library")
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if page == 1 && !library.data.queue.isEmpty { EditButton() }
                LibraryImportMenu(page: $page)
            }
        }
    }
}
