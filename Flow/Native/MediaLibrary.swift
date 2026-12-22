// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import UniformTypeIdentifiers

extension MediaStore {
    func copyForVideo(_ id: String, includePublisher: Bool = true) -> MediaAsset? {
        let copies = assets.filter { $0.videoID == id }
        if let offline = copies.first(where: { $0.isOffline }) { return offline }
        if let personal = copies.first(where: {
            $0.playbackURL != nil && PublisherMedia.credit(for: $0) == nil
        }) { return personal }
        return includePublisher ? copies.first { $0.playbackURL != nil } : nil
    }

    // Finish the old watch session only after the new association is durable.
    // Stopping preserves resume progress and leaves unrelated playback alone.
    fileprivate func changeAttachment(_ asset: MediaAsset, to id: String?, playback: NativePlayback) throws {
        let previous = assets.first { $0.id == asset.id }?.videoID
        let updated = try associate(asset, with: id)
        if previous != nil, previous != updated.videoID, playback.current?.id == asset.id {
            playback.stop()
        }
    }
}

extension MediaAsset {
    var symbol: String { isAudio ? "music.note" : "play.rectangle.fill" }

    var subtitle: String {
        if isOffline {
            let size = ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
            let format = isHLS ? "HLS" : fileExtension.uppercased()
            return "On device · \(format) · \(size)"
        }
        if isHLS { return "HLS · \(remoteURL?.host ?? "Stream")" }
        return remoteURL?.host ?? "File unavailable"
    }
}

struct MediaLibraryLink: View {
    @EnvironmentObject private var media: MediaStore
    var body: some View {
        NavigationLink {
            MediaLibraryScreen()
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Downloads & files").font(.headline)
                    Text(status).font(.caption).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "arrow.down.circle.fill").font(.title2)
            }
        }
    }

    private var status: String {
        if !media.progress.isEmpty { return "Downloading \(media.progress.count)" }
        let count = media.assets.filter { $0.isOffline }.count
        return count > 0 ? "\(count) available offline" : "Import files or add a direct media link"
    }
}

struct MediaLibraryScreen: View {
    @EnvironmentObject private var media: MediaStore
    @EnvironmentObject private var playback: NativePlayback
    @State private var filter = 0
    @State private var query = ""
    @State private var adding = false
    @State private var deleting: MediaAsset?
    @State private var removeOnlyFile = false

    private var visible: [MediaAsset] {
        media.assets.filter { asset in
            guard query.isEmpty || asset.title.localizedCaseInsensitiveContains(query) else { return false }
            switch filter {
            case 1: return asset.isOffline
            case 2: return media.progress[asset.id] != nil
            default: return true
            }
        }
    }

    var body: some View {
        let items = visible
        List {
            Picker("Media", selection: $filter) {
                Text("All").tag(0)
                Text("Offline").tag(1)
                Text("Downloading").tag(2)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            if filter == 0 && query.isEmpty {
                NavigationLink {
                    PublisherList()
                } label: {
                    Label("Publisher streams", systemImage: "play.square.stack")
                }
            }
            if let issue = media.issue {
                Section {
                    Label(issue, systemImage: "exclamationmark.circle")
                        .font(.callout)
                    Button("Dismiss") { media.issue = nil }
                }
            }
            if items.isEmpty {
                empty
            } else {
                let queue = items.filter { $0.playbackURL != nil }
                if let first = queue.first, filter != 2 {
                    HStack(spacing: 20) {
                        Button { playback.play(first, queue: queue) } label: {
                            Label("Play all", systemImage: "play.fill")
                        }
                        Spacer()
                        Button { shuffle(queue) } label: {
                            Label("Shuffle", systemImage: "shuffle")
                        }
                        .disabled(queue.count < 2)
                    }
                    .buttonStyle(.borderless)
                }
                Section {
                    ForEach(items) { item in
                        mediaRow(item)
                    }
                } footer: {
                    let total = items.reduce(Int64(0)) { $0 + ($1.isOffline ? $1.byteCount : 0) }
                    if total > 0 { Text(ByteCountFormatter.string(fromByteCount: total, countStyle: .file) + " on this device") }
                }
            }
        }
        .searchable(text: $query, prompt: "Find music and videos")
        .navigationTitle("Downloads & files")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { adding = true } label: { Label("Add media", systemImage: "plus") }
        }
        .sheet(isPresented: $adding) { AddMedia(video: nil) { filter = 0; query = "" } }
        .confirmationDialog("Remove media?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), titleVisibility: .visible, presenting: deleting) { asset in
            Button(removeOnlyFile ? "Remove download" : "Remove from library", role: .destructive) {
                playback.forget(asset.id)
                if removeOnlyFile { media.removeDownload(asset) } else { media.remove(asset) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { asset in
            Text(removeOnlyFile ? "The offline copy of “\(asset.title)” will be deleted. The link will stay in Flow." :
                    "Flow will remove “\(asset.title)” and its offline copy. The original file outside Flow is unaffected.")
        }
    }

    private func shuffle(_ items: [MediaAsset]) {
        guard let start = items.indices.randomElement() else { return }
        let shuffled = NativePolicy.shuffle(count: items.count, current: start).map { items[$0] }
        if let first = shuffled.first { playback.play(first, queue: shuffled) }
    }

    @ViewBuilder private var empty: some View {
        if !query.isEmpty {
            Text("No matching media.").foregroundStyle(.secondary)
        } else if filter == 2 {
            Text("No downloads in progress.").foregroundStyle(.secondary)
        } else {
            EmptyPanel(icon: "arrow.down.circle", title: filter == 0 ? "Bring your media into Flow" : "Nothing saved offline",
                       detail: "Import a song or video from Files, or add a direct media link you have permission to use. Eligible on-demand HLS streams can be saved offline.")
            Button { adding = true } label: { Label("Add media", systemImage: "plus") }
        }
    }

    private func mediaRow(_ item: MediaAsset) -> some View {
        HStack(spacing: 14) {
            Button {
                playback.play(item, queue: visible.filter { $0.playbackURL != nil })
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: playback.current?.id == item.id ? "waveform" : item.symbol)
                        .font(.title3).foregroundStyle(.tint).frame(width: 36, height: 48)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                        Text(item.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        if item.videoID != nil {
                            Label("Attached to a video", systemImage: "paperclip")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let progress = media.progress[item.id] {
                            ProgressView(value: progress).accessibilityLabel("Download progress")
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(item.playbackURL == nil)
            MediaDownloadButton(asset: item)
            Menu {
                if let id = item.videoID {
                    Link("Open in YouTube", destination: YouTube.watchURL(for: id))
                    DetachMediaButton(asset: item)
                }
                if item.isOffline && item.remoteURL != nil {
                    Button("Remove download", role: .destructive) {
                        removeOnlyFile = true
                        deleting = item
                    }
                }
                Button("Remove from library", role: .destructive) {
                    removeOnlyFile = false
                    deleting = item
                }
            } label: {
                Image(systemName: "ellipsis").frame(width: 32, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Manage \(item.title)")
        }
    }
}

struct MediaDownloadButton: View {
    @EnvironmentObject private var media: MediaStore
    let asset: MediaAsset

    var body: some View {
        let item = media.assets.first { $0.id == asset.id } ?? asset
        if let progress = media.progress[asset.id] {
            Button { media.cancel(item) } label: {
                ZStack {
                    Circle().stroke(.secondary.opacity(0.3), lineWidth: 2)
                    Circle().trim(from: 0, to: CGFloat(progress)).stroke(lineWidth: 2).rotationEffect(.degrees(-90))
                    Image(systemName: "stop.fill").font(.caption)
                }.frame(width: 25, height: 25).padding(7)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Cancel download")
            .accessibilityValue(Text(progress, format: .percent.precision(.fractionLength(0))))
        } else if item.isOffline {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.secondary)
                .accessibilityLabel("Available offline")
        } else if item.canDownload {
            Button { media.download(item) } label: {
                Image(systemName: "arrow.down.circle").font(.title2).frame(width: 38, height: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Download \(item.title)")
        }
    }
}

struct MediaCopyControls: View {
    @EnvironmentObject private var media: MediaStore
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    let video: Video

    var body: some View {
        let copies = media.assets.filter { $0.videoID == video.id }
        let groups = Dictionary(grouping: copies, by: \.isOffline)
        let ordered = (groups[true] ?? []) + (groups[false] ?? [])
        VStack(alignment: .leading, spacing: 12) {
            ForEach(ordered) { copy in
                HStack(spacing: 10) {
                    Button {
                        dismiss()
                        library.playNative(copy, for: video)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "play.circle.fill").font(.title2)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(copy.title).lineLimit(2)
                                Text(copy.subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .disabled(copy.playbackURL == nil)
                    .accessibilityLabel("Play \(copy.title), \(copy.subtitle)")
                    MediaDownloadButton(asset: copy)
                    Menu {
                        DetachMediaButton(asset: copy)
                    } label: {
                        Image(systemName: "ellipsis").frame(width: 36, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Manage \(copy.title)")
                }
                Divider()
            }
            if let issue = media.issue {
                HStack {
                    Text(issue).font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    Button("Dismiss") { media.issue = nil }
                }
            }
            Button { adding = true } label: {
                Label(copies.isEmpty ? "Attach my copy" : "Attach another copy", systemImage: "paperclip")
                    .frame(minHeight: 44)
            }
        }
        .font(.subheadline.weight(.medium))
        .sheet(isPresented: $adding) { AddMedia(video: video) {} }
    }
}

private struct DetachMediaButton: View {
    @EnvironmentObject private var media: MediaStore
    @EnvironmentObject private var playback: NativePlayback
    let asset: MediaAsset
    var body: some View {
        Button {
            do { try media.changeAttachment(asset, to: nil, playback: playback) }
            catch { media.issue = error.localizedDescription }
        } label: {
            Label("Detach from video", systemImage: "minus.circle")
        }
        .disabled(asset.transferID != nil)
    }
}

struct AddMedia: View {
    @EnvironmentObject private var media: MediaStore
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var address = ""
    @State private var picking = false
    @State private var importing = false
    @State private var errorText: String?
    let video: Video?
    let didAdd: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                if let video {
                    Section {
                        Text(video.title).font(.headline)
                        Text("Attach a file or direct link you own or have permission to use. Flow can open your copy whenever you select this video.")
                            .font(.footnote).foregroundStyle(.secondary)
                        if media.assets.contains(where: { $0.videoID != video.id && ($0.remoteURL != nil || $0.isOffline) }) {
                            NavigationLink {
                                ExistingMediaPicker(video: video) {
                                    didAdd()
                                    dismiss()
                                }
                            } label: {
                                Label("Choose from Downloads & files", systemImage: "arrow.down.circle")
                            }
                        }
                    }
                }
                Section {
                    TextField("Title (optional)", text: $title)
                }
                Section {
                    Button { picking = true } label: { Label("Import from Files", systemImage: "folder") }
                    if importing { ProgressView("Importing…") }
                } footer: {
                    Text("Flow keeps a copy for offline playback. Removing it leaves the original in Files.")
                }
                Section {
                    TextField("https://example.org/video.mp4", text: $address, axis: .vertical)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        .lineLimit(1...3)
                    Button("Add link") { save(download: false) }.disabled(address.isEmpty)
                    Button("Add and download") { save(download: true) }.disabled(address.isEmpty)
                } header: {
                    Text("Direct media link")
                } footer: {
                    Text("Use a direct HTTPS link to a file such as MP4, M4A or MP3, or an HLS playlist (.m3u8). Only eligible, unprotected on-demand streams can be saved offline. Open YouTube watch links in Search. Links stay on this device.")
                }
                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.circle")
                        .font(.callout).foregroundColor(.red)
                }
            }
            .disabled(importing)
            .interactiveDismissDisabled(importing)
            .navigationTitle(video == nil ? "Add media" : "Attach my copy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(importing)
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.movie, .audio]) { result in
                Task {
                    importing = true
                    defer { importing = false }
                    do {
                        _ = try await media.importFile(result.get(), title: resolvedTitle, videoID: video?.id)
                        didAdd()
                        dismiss()
                    } catch {
                        errorText = error.localizedDescription
                    }
                }
            }
        }
    }

    private var resolvedTitle: String { title.isEmpty ? video?.title ?? "" : title }

    private func save(download: Bool) {
        do {
            let source = try MediaAsset.link(address)
            let existing = media.assets.filter { $0.remoteURL == source }
            let asset: MediaAsset
            if let match = existing.first(where: { $0.videoID == video?.id }) {
                asset = match
            } else if let video, let match = existing.first(where: { $0.videoID == nil }) {
                asset = try media.associate(match, with: video.id)
            } else if let match = existing.first {
                guard video == nil else {
                    errorText = "This link is attached to another video. Choose it from Downloads & files to move it."
                    return
                }
                asset = match
            } else {
                asset = try media.add(url: address, title: resolvedTitle, videoID: video?.id)
            }
            if download && asset.canDownload { media.download(asset) }
            didAdd()
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct ExistingMediaPicker: View {
    @EnvironmentObject private var media: MediaStore
    @EnvironmentObject private var playback: NativePlayback
    @State private var query = ""
    @State private var moving: MediaAsset?
    @State private var issue: String?
    let video: Video
    let didAttach: () -> Void

    private var matches: [MediaAsset] {
        media.assets.filter { item in
            item.videoID != video.id && (item.remoteURL != nil || item.isOffline) &&
                (query.isEmpty || item.title.localizedCaseInsensitiveContains(query) ||
                 item.remoteURL?.host?.localizedCaseInsensitiveContains(query) == true)
        }
    }

    var body: some View {
        let items = matches
        List {
            Section {
                if items.isEmpty { Text("No matching media.").foregroundStyle(.secondary) }
                ForEach(items) { item in
                    Button {
                        if item.videoID == nil { attach(item) }
                        else { moving = item }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: item.symbol).frame(width: 32)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(.body.weight(.medium)).lineLimit(2)
                                Text(item.subtitle).font(.caption).foregroundStyle(.secondary)
                                if item.transferID != nil {
                                    Text("Available when the download finishes").font(.caption)
                                } else if item.videoID != nil {
                                    Label("Attached to another video", systemImage: "paperclip").font(.caption)
                                }
                            }
                            Spacer()
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .disabled(item.transferID != nil)
                    .buttonStyle(.plain)
                }
            } footer: {
                Text("Attach a file or link to “\(video.title)” without creating a second copy. Detaching it keeps it in Downloads & files.")
            }
        }
        .navigationTitle("Downloads & files").navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Find a file or link")
        .confirmationDialog("Move attachment?", isPresented: Binding(
            get: { moving != nil }, set: { if !$0 { moving = nil } }
        ), titleVisibility: .visible, presenting: moving) { item in
            Button("Move attachment") { attach(item) }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text("“\(item.title)” will detach from the other video and attach to “\(video.title)”. Your file or link stays in Flow.")
        }
        .alert("Couldn’t attach media", isPresented: Binding(
            get: { issue != nil }, set: { if !$0 { issue = nil } }
        )) { Button("OK") { issue = nil } } message: { Text(issue ?? "") }
    }

    private func attach(_ item: MediaAsset) {
        do {
            try media.changeAttachment(item, to: video.id, playback: playback)
            didAttach()
        } catch { issue = error.localizedDescription }
    }
}
