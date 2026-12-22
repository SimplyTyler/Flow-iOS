// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

/// No request to a third-party host until the viewer explicitly selects it.
struct DescriptionMedia: View {
    @EnvironmentObject private var media: MediaStore
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var selected: URL?
    let video: Video
    let links: [URL]
    var inline = false
    @State private var problem: String?

    var body: some View {
        let choices = links.filter { link in
            !media.assets.contains { $0.remoteURL == link && $0.videoID == video.id }
        }
        if !choices.isEmpty {
            if !inline { Divider() }
            VStack(alignment: .leading, spacing: 6) {
                Text(inline ? "Play natively from the description" : "Links in the description").font(.subheadline.bold())
                if !inline {
                    Text("Only attach media you have permission to use.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let problem { Text(problem).font(.footnote).foregroundStyle(.secondary) }
                ForEach(choices, id: \.self) { url in
                    Button { selected = url } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "play.circle.fill").foregroundColor(.accentColor)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: url.host ?? "").font(.subheadline.bold())
                                Text(verbatim: url.lastPathComponent).font(.caption).lineLimit(2)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                        }
                        .multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(inline ? 12 : 0)
            .background(.secondary.opacity(inline ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 12))
            .alert("Attach and play this link?", isPresented: Binding(
                get: { selected != nil }, set: { if !$0 { selected = nil } }
            ), presenting: selected) { url in
                Button("Attach and play") { attach(url) }
                Button("Cancel", role: .cancel) {}
            } message: { url in
                Text(verbatim: "This external file may be a different recording. Flow will save the link for future playback.\n\n" + url.absoluteString)
            }
        }
    }

    private func attach(_ url: URL) {
        guard library.current?.id == video.id, let info = library.watchMetadata,
              info.videoID == video.id, info.mediaLinks.contains(url) else { return }
        do {
            let asset: MediaAsset
            if let existing = media.assets.first(where: { $0.remoteURL == url }) {
                guard existing.videoID == nil || existing.videoID == video.id else {
                    problem = "This link is attached to another video. Choose it from Downloads & files to move it."
                    return
                }
                asset = try media.associate(existing, with: video.id)
            } else {
                asset = try media.add(url: url.absoluteString, title: video.title, videoID: video.id)
            }
            if !inline { dismiss() }
            library.playNative(asset, for: video)
        } catch { problem = error.localizedDescription }
    }
}
