// SPDX-License-Identifier: GPL-3.0-only
// iOS equivalent of the Export and Import pages in Flow's BackupScreen.
import SwiftUI
import UniformTypeIdentifiers

private struct LibrarySnapshot: Codable, FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let format: String
    let subscriptions: [Channel]
    let playlists: [LocalPlaylist]
    let saved: [Video]

    init(_ library: CollectionState) {
        format = "flow-ios-library-v1"
        subscriptions = library.following
        playlists = library.playlists ?? []
        saved = library.saved
    }

    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self = try Self.decode(bytes)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let data = try JSONEncoder().encode(self)
        guard data.count <= 16 * 1024 * 1024 else { throw LibraryFileError("The library exceeds the 16 MB backup limit.") }
        return FileWrapper(regularFileWithContents: data)
    }

    static func read(_ url: URL) async throws -> Self {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return try decode(file.read(upToCount: 16 * 1024 * 1024 + 1) ?? Data())
    }

    static func decode(_ bytes: Data) throws -> Self {
        guard bytes.count <= 16 * 1024 * 1024,
              let snapshot = try? JSONDecoder().decode(Self.self, from: bytes),
              snapshot.format == "flow-ios-library-v1",
              snapshot.subscriptions.allSatisfy({ $0.id.hasPrefix("UC") && YouTube.channelID($0.id) == $0.id }) else {
            throw LibraryFileError("Choose a Flow iOS library backup up to 16 MB.")
        }
        let videos = snapshot.saved + snapshot.playlists.flatMap(\.videos)
        for video in videos {
            guard YouTube.videoID(video.id) == video.id,
                  video.channelID.map({ YouTube.channelID($0) == $0 }) ?? true,
                  Video.avatar(video.avatarURL?.absoluteString) == video.avatarURL else {
                throw LibraryFileError("The backup contains an invalid video or channel ID.")
            }
        }
        return snapshot
    }

    func merging(into data: CollectionState) -> CollectionState {
        var updated = data
        var channels = Set(data.following.map(\.id))
        updated.following += subscriptions.filter { channels.insert($0.id).inserted }
        var savedIDs = Set(data.saved.map(\.id))
        updated.saved += saved.filter { savedIDs.insert($0.id).inserted }
        var lists = data.playlists ?? []
        var index = [UUID: Int]()
        for (position, playlist) in lists.enumerated() { index[playlist.id] = position }
        for item in playlists {
            if let position = index[item.id] {
                var ids = Set(lists[position].videos.map(\.id))
                lists[position].videos += item.videos.filter { ids.insert($0.id).inserted }
            } else {
                var ids = Set<String>()
                var list = item
                list.videos = item.videos.filter { ids.insert($0.id).inserted }
                index[list.id] = lists.count
                lists.append(list)
            }
        }
        updated.playlists = lists
        return updated
    }
}

struct LibraryBackupScreen: View {
    @EnvironmentObject private var library: Library
    @State private var exporting = false
    @State private var importing = false
    @State private var pending: LibrarySnapshot?
    @State private var notice: String?
    @State private var reading = false
    @State private var tab = 0

    var body: some View {
        Form {
            Section {
                Button { exporting = true } label: {
                    Label("Export library", systemImage: "square.and.arrow.up")
                }
                LabeledContent("Subscriptions", value: "\(library.data.following.count)")
                LabeledContent("Playlists", value: "\(library.data.playlists?.count ?? 0)")
                LabeledContent("Saved videos", value: "\(library.data.saved.count)")
            } header: { Text("Export") } footer: {
                Text("This JSON file contains your subscriptions, playlists and saved videos. Watch history, preferences, downloads and media links stay on this device.")
            }
            Section {
                Button { importing = true } label: {
                    Label("Restore iOS library", systemImage: "icloud.and.arrow.down")
                }
                .disabled(reading)
                if reading { ProgressView("Reading library…") }
                LibraryImportMenu(page: $tab)
            } header: { Text("Import") } footer: {
                Text("Restore merges an iOS backup into this library. Use Import for Flow playlist files and NewPipe subscriptions.")
            }
            if let notice { Text(notice).font(.subheadline) }
        }
        .navigationTitle("Backup & restore").navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: $exporting, document: LibrarySnapshot(library.data), contentType: .json,
                      defaultFilename: "Flow-library") { result in
            switch result {
            case .success: notice = "Library exported."
            case .failure(let error): notice = error.localizedDescription
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            reading = true
            Task {
                defer { reading = false }
                do { pending = try await LibrarySnapshot.read(result.get()) }
                catch { notice = error.localizedDescription }
            }
        }
        .alert("Merge into your library?", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), presenting: pending) { snapshot in
            Button("Cancel", role: .cancel) {}
            Button("Merge") {
                library.data = snapshot.merging(into: library.data)
                library.flush()
                notice = "Library merged."
                Task { await library.refresh() }
            }
        } message: { snapshot in
            Text("This backup contains \(snapshot.subscriptions.count) subscriptions, \(snapshot.playlists.count) playlists and \(snapshot.saved.count) saved videos. Existing entries are kept.")
        }
    }
}
