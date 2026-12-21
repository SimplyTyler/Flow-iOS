// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import UniformTypeIdentifiers

struct PlaylistButton: View {
    @EnvironmentObject private var library: Library
    let video: Video

    var body: some View {
        Menu {
            if let lists = library.data.playlists, !lists.isEmpty {
                ForEach(lists) { list in
                    let included = list.videos.contains { $0.id == video.id }
                    Button {
                        library.data.editPlaylist(list.id) { $0.toggle(video) }
                    } label: {
                        Label(list.name, systemImage: included ? "checkmark" : "plus")
                    }
                    .accessibilityLabel(included ? "Remove from \(list.name)" : "Add to \(list.name)")
                }
            } else {
                Text("Create a playlist in Library first.")
            }
        } label: {
            Label("Playlists", systemImage: "music.note.list")
        }
    }
}

struct PlaylistRows: View {
    @EnvironmentObject private var library: Library
    @State private var creating = false
    @State private var name = ""
    @State private var deleting: LocalPlaylist?

    var body: some View {
        let lists = library.data.playlists ?? []
        Button {
            name = ""
            creating = true
        } label: {
            Label("New playlist", systemImage: "plus")
        }
        .alert("New playlist", isPresented: $creating) {
            TextField("Playlist name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                library.data.addPlaylist(LocalPlaylist(name: name.trimmingCharacters(in: .whitespacesAndNewlines)))
            }
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        if lists.isEmpty {
            EmptyPanel(icon: "music.note.list", title: "Make a playlist",
                       detail: "Create one here, then choose Playlists from any video’s menu. You can also import a Flow playlist using the import button.")
        }
        ForEach(lists) { list in
            NavigationLink {
                PlaylistScreen(id: list.id)
            } label: {
                HStack(spacing: 12) {
                    if let first = list.videos.first {
                        Thumbnail(video: first).frame(width: 84)
                    } else {
                        Image(systemName: "music.note.list").frame(width: 84, height: 48)
                    }
                    VStack(alignment: .leading) {
                        Text(list.name).font(.headline)
                        Text(list.videos.count == 1 ? "1 video" : "\(list.videos.count) videos")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .swipeActions {
                Button("Delete", role: .destructive) { deleting = list }
            }
        }
        .alert("Delete playlist?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { list in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { library.data.playlists?.removeAll { $0.id == list.id } }
        } message: { list in
            Text("“\(list.name)” will be removed. Saved videos and other playlists will stay.")
        }
    }
}

private struct PlaylistScreen: View {
    @EnvironmentObject private var library: Library
    let id: UUID
    @State private var renaming = false
    @State private var name = ""

    var body: some View {
        if let list = library.data.playlists?.first(where: { $0.id == id }) {
            List {
                if !list.detail.isEmpty { Text(list.detail).foregroundStyle(.secondary) }
                if let first = list.videos.first {
                    Button {
                        library.data.queue = list.remainingQueue(library.data.queue)
                        library.play(first, asMusic: list.isMusic)
                    } label: {
                        Label("Play all", systemImage: "play.fill")
                    }
                } else {
                    EmptyPanel(icon: "text.badge.plus", title: "Add videos",
                               detail: "Choose Playlists from any video’s menu, then select this playlist.")
                }
                ForEach(list.videos) { video in VideoRow(video: video, asMusic: list.isMusic) }
                    .onMove { offsets, target in
                        library.data.editPlaylist(id) { $0.videos.move(fromOffsets: offsets, toOffset: target) }
                    }
                    .onDelete { offsets in
                        library.data.editPlaylist(id) { $0.videos.remove(atOffsets: offsets) }
                    }
            }
            .navigationTitle(list.name)
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if !list.videos.isEmpty { EditButton() }
                    Button {
                        name = list.name
                        renaming = true
                    } label: {
                        Label("Rename playlist", systemImage: "pencil")
                    }
                }
            }
            .alert("Rename playlist", isPresented: $renaming) {
                TextField("Playlist name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button("Rename") {
                    library.data.editPlaylist(id) { $0.name = name.trimmingCharacters(in: .whitespacesAndNewlines) }
                }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}

struct LibraryImportMenu: View {
    @EnvironmentObject private var library: Library
    @Binding var page: Int
    @State private var kind = "playlist"
    @State private var choosing = false
    @State private var loading = false
    @State private var preview: LibraryImport?

    var body: some View {
        Menu {
            Button("Flow playlist (.json)") {
                kind = "playlist"
                choosing = true
            }
            Button("NewPipe subscriptions (.json)") {
                kind = "subscriptions"
                choosing = true
            }
        } label: {
            if loading { ProgressView("Reading file") }
            else { Label("Import", systemImage: "square.and.arrow.down") }
        }
        .disabled(loading)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.json]) { result in
            loading = true
            Task {
                defer { loading = false }
                do {
                    let file = try await readLibraryFile(result.get(), kind: kind)
                    preview = try file.preview(in: library.data)
                } catch {
                    library.issue = error.localizedDescription
                }
            }
        }
        .alert("Import into Flow?", isPresented: Binding(
            get: { preview != nil }, set: { if !$0 { preview = nil } }
        ), presenting: preview) { change in
            Button("Cancel", role: .cancel) {}
            Button("Import") {
                switch change {
                case .playlist(let list):
                    library.data.addPlaylist(list)
                    page = 3
                case .saved(let videos):
                    library.data.saved.append(contentsOf: videos)
                    page = 0
                case .subscriptions(let channels, _):
                    library.data.following.append(contentsOf: channels)
                    Task { await library.refresh() }
                }
            }
        } message: { change in Text(change.message) }
    }
}

private func readLibraryFile(_ url: URL, kind: String) async throws -> LibraryFile {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    let limit = 16 * 1024 * 1024 // PLAYLIST_FILE_MAX_BYTES in Flow's PlaylistArchive.kt
    let bytes = try file.read(upToCount: limit + 1) ?? Data()
    guard bytes.count <= limit else { throw LibraryFileError("Choose a JSON file up to 16 MB.") }
    guard let text = String(data: bytes, encoding: .utf8) else {
        throw LibraryFileError("Choose a UTF-8 JSON file.")
    }
    let runtime = AndroidFlow(resource: AndroidFlow.packaged)
    guard let result = runtime?.invoke("flowLibrary", input: ["text": text, "kind": kind]) else {
        throw LibraryFileError("Flow couldn’t read this file.")
    }
    return try LibraryFile.decode(result)
}
