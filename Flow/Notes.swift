// SPDX-License-Identifier: GPL-3.0-only
// One note per video or channel, following Flow's NotesFiltering.kt and NotesViewModel.kt.
import SwiftUI
import Combine

private enum NoteSubject: Codable, Identifiable {
    case video(Video)
    case channel(Channel)

    var id: String {
        switch self {
        case .video(let video): return "video-" + video.id
        case .channel(let channel): return "channel-" + channel.id
        }
    }

    var title: String {
        switch self {
        case .video(let video): return video.title
        case .channel(let channel): return channel.name
        }
    }

    var channelName: String {
        if case .video(let video) = self { return video.channel }
        return title
    }

    var link: String {
        switch self {
        case .video(let video): return video.url.absoluteString
        case .channel(let channel): return "https://www.youtube.com/channel/" + channel.id
        }
    }

    var isVideo: Bool {
        if case .video = self { return true }
        return false
    }
}

private struct FlowNote: Codable, Identifiable {
    let subject: NoteSubject
    let text: String
    let modified: Date
    var id: String { subject.id }
    var shareText: String { [subject.title, subject.link, text].joined(separator: "\n") }
}

private enum NoteArchive {
    static let changed = Notification.Name("FlowNotesChanged")
    static func file(_ profile: String) throws -> URL {
        guard !profile.isEmpty, profile.utf8.count <= 128,
              profile.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        return URL.applicationSupportDirectory.appendingPathComponent("Notes-\(profile).json")
    }

    static func read(_ profile: String) throws -> [FlowNote] {
        let url = try file(profile)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([FlowNote].self, from: Data(contentsOf: url))
    }

    static func update(_ profile: String, id: String, note: FlowNote?) throws {
        var all = try read(profile)
        if let index = all.firstIndex(where: { $0.id == id }) {
            if let note { all[index] = note } else { all.remove(at: index) }
        } else if let note { all.insert(note, at: 0) }
        try save(all, profile: profile)
    }

    static func save(_ all: [FlowNote], profile: String) throws {
        let url = try file(profile)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(all).write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
        NotificationCenter.default.post(name: changed, object: profile)
    }
}

struct FlowNotesScreen: View {
    @EnvironmentObject private var library: Library
    @State private var notes = [FlowNote]()
    @State private var query = ""
    @State private var kind = 0
    @State private var adding = false
    @State private var editing: FlowNote?
    @State private var deleting: FlowNote?
    @State private var problem: String?
    @AppStorage("notesSort") private var sort = 0

    private var visible: [FlowNote] {
        let words = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let filtered = notes.filter { note in
            guard kind == 0 || (kind == 1) == note.subject.isVideo else { return false }
            let text = [note.text, note.subject.title, note.subject.channelName].joined(separator: " ")
            return words.allSatisfy { text.localizedStandardContains($0) }
        }
        switch sort {
        case 1: return filtered.sorted { $0.modified < $1.modified }
        case 2: return filtered.sorted { $0.subject.title.localizedStandardCompare($1.subject.title) == .orderedAscending }
        case 3: return filtered
        default: return filtered.sorted { $0.modified > $1.modified }
        }
    }

    private var canReorder: Bool { sort == 3 && kind == 0 && query.isEmpty && notes.count > 1 }

    private func reorder(_ source: IndexSet, _ destination: Int) {
        guard canReorder else { return }
        var reordered = notes
        reordered.move(fromOffsets: source, toOffset: destination)
        do { try NoteArchive.save(reordered, profile: library.profileID) }
        catch { problem = "Couldn’t update the order of your notes." }
    }

    var body: some View {
        let shown = visible
        List {
            Picker("Notes", selection: $kind) {
                Text("All").tag(0)
                Text("Videos").tag(1)
                Text("Channels").tag(2)
            }
            .pickerStyle(.segmented).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            if let problem {
                Text(problem).foregroundStyle(.secondary)
            } else if shown.isEmpty {
                EmptyPanel(icon: "note.text", title: notes.isEmpty ? "No notes yet" : "No matching notes",
                           detail: notes.isEmpty ? "Add a note to a video or channel. Notes are saved with this profile on this device." :
                               "Try another search or filter.")
                Button { adding = true } label: { Label("Add note", systemImage: "plus") }
            }
            ForEach(shown) { note in
                noteRow(note)
                .moveDisabled(!canReorder)
            }
            .onMove(perform: reorder)
        }
        .navigationTitle("Notes")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Search notes")
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if canReorder { EditButton() }
                Menu {
                    Picker("Sort by", selection: $sort) {
                        Text("Recent").tag(0)
                        Text("Oldest").tag(1)
                        Text("Title").tag(2)
                        Text("Custom").tag(3)
                    }
                    if !shown.isEmpty { ShareLink(item: shown.map(\.shareText).joined(separator: "\n\n")) }
                } label: { Label("Sort and share", systemImage: "arrow.up.arrow.down") }
                Button { adding = true } label: { Label("Add note", systemImage: "plus") }
            }
        }
        .task(id: library.profileID) { reload() }
        .onReceive(NotificationCenter.default.publisher(for: NoteArchive.changed)) { change in
            if change.object as? String == library.profileID { reload() }
        }
        .onAppear { reload() }
        .sheet(isPresented: $adding, onDismiss: reload) { FlowNoteEditor() }
        .sheet(item: $editing, onDismiss: reload) { note in
            switch note.subject {
            case .video(let video): FlowNoteEditor(video: video)
            case .channel(let channel): FlowNoteEditor(channel: channel)
            }
        }
        .confirmationDialog("Delete this note?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible, presenting: deleting) { note in
            Button("Delete note", role: .destructive) {
                do {
                    try NoteArchive.update(library.profileID, id: note.id, note: nil)
                    reload()
                } catch { problem = error.localizedDescription }
            }
        }
    }

    private func noteRow(_ note: FlowNote) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            switch note.subject {
            case .video(let video):
                VideoRow(video: video, asMusic: library.data.musicIDs?.contains(video.id) == true)
            case .channel(let channel):
                ChannelLink(channel: channel).buttonStyle(.plain)
            }
            Button { editing = note } label: {
                Text(note.text).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain)
            HStack(spacing: 18) {
                Text(note.modified, style: .date).font(.caption).foregroundStyle(.secondary)
                Spacer()
                ShareLink(item: note.shareText).labelStyle(.iconOnly)
                Button { editing = note } label: { Label("Edit", systemImage: "pencil") }.labelStyle(.iconOnly)
                Button(role: .destructive) { deleting = note } label: {
                    Label("Delete", systemImage: "trash")
                }.labelStyle(.iconOnly)
            }.buttonStyle(.borderless)
        }.padding(.vertical, 6)
    }

    private func reload() {
        do {
            notes = try NoteArchive.read(library.profileID)
            problem = nil
        } catch {
            notes = []
            problem = "Couldn’t open the notes for this profile."
        }
    }
}

struct FlowNoteEditor: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var subject: NoteSubject?
    @State private var query = ""
    @State private var text = ""
    @State private var problem: String?
    @State private var loading = false
    @State private var loaded = false
    @FocusState private var typing: Bool

    init(video: Video? = nil, channel: Channel? = nil) {
        _subject = State(initialValue: video.map(NoteSubject.video) ?? channel.map(NoteSubject.channel))
    }

    private var candidates: [Video] {
        let data = library.data
        var seen = Set<String>()
        let saved = data.saved + data.history + data.queue
        let likes = data.likedVideos ?? []
        let playlists = (data.playlists ?? []).flatMap(\.videos)
        let pool = saved + likes + playlists + library.recommendations + library.music
        let items = pool.filter { seen.insert($0.id).inserted }
        return query.isEmpty ? items : FlowSearchPolicy.local(items, matching: query)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let subject {
                    Form {
                        Section {
                            Text(subject.title).font(.headline)
                            if subject.isVideo { Text(subject.channelName).foregroundStyle(.secondary) }
                        }
                        Section("Note") {
                            TextEditor(text: $text).focused($typing).frame(minHeight: 170)
                                .disabled(!loaded).accessibilityLabel("Note text")
                        }
                        if let problem { Text(problem).foregroundStyle(.secondary) }
                    }
                    .task(id: subject.id) {
                        do {
                            let entries = try NoteArchive.read(library.profileID)
                            text = entries.first { $0.id == subject.id }?.text ?? ""
                            problem = nil
                            loaded = true
                            typing = true
                        } catch { problem = "Couldn’t open the existing note." }
                    }
                } else {
                    selector
                }
            }
            .navigationTitle(subject == nil ? "Choose a video or channel" : "Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if let subject {
                        Button("Save") { save(subject) }
                            .disabled(!loaded || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }

    private var selector: some View {
        let channels = library.data.following.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
        let videos = candidates
        return List {
            if let id = YouTube.videoID(query) {
                Button("Use YouTube video") {
                    Task {
                        loading = true
                        defer { loading = false }
                        let known = videos.first { $0.id == id }
                        if let known { subject = .video(known) }
                        else {
                            let video = try? await YouTube.metadata(for: id)
                            subject = .video(video ?? Video(id: id, title: "YouTube video · \(id)", channel: "YouTube"))
                        }
                    }
                }
            } else if let id = YouTube.channelID(query) {
                Button("Use YouTube channel") {
                    Task {
                        loading = true
                        defer { loading = false }
                        let name = try? await YouTube.feed(for: id).first?.channel
                        subject = .channel(Channel(id: id, name: name ?? id))
                    }
                }
            }
            if loading { ProgressView() }
            if !channels.isEmpty {
                Section("Channels") {
                    ForEach(channels) { channel in Button(channel.name) { subject = .channel(channel) } }
                }
            }
            Section("Videos") {
                if videos.isEmpty { Text("Paste a YouTube video or channel link above.").foregroundStyle(.secondary) }
                ForEach(videos.prefix(100)) { video in
                    Button { subject = .video(video) } label: {
                        HStack(spacing: 10) {
                            Thumbnail(video: video).frame(width: 86)
                            Text(video.title).multilineTextAlignment(.leading).lineLimit(3)
                        }
                    }.buttonStyle(.plain)
                }
            }
        }
        .disabled(loading)
        .searchable(text: $query, prompt: "Search your library or paste a link")
    }

    private func save(_ subject: NoteSubject) {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        do {
            let note = FlowNote(subject: subject, text: body, modified: Date())
            try NoteArchive.update(library.profileID, id: note.id, note: note)
            dismiss()
        } catch { problem = "Couldn’t save the note. \(error.localizedDescription)" }
    }
}
