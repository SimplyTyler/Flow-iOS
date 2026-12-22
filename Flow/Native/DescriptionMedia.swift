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

    var body: some View {
        let choices = links.filter { link in
            !media.assets.contains { $0.remoteURL == link && $0.videoID == video.id }
        }
        if !choices.isEmpty {
            Divider()
            Text("Links in the description").font(.headline)
            Text("These external links may lead to different recordings. Only attach media you have permission to use.")
                .font(.footnote).foregroundStyle(.secondary)
            ForEach(choices, id: \.self) { url in
                Button { selected = url } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "link")
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: url.host ?? "").font(.subheadline.bold())
                            Text(verbatim: url.lastPathComponent).font(.caption).lineLimit(2)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .multilineTextAlignment(.leading).frame(minHeight: 44)
                }
            }
            .alert("Attach and play this link?", isPresented: Binding(
                get: { selected != nil }, set: { if !$0 { selected = nil } }
            ), presenting: selected) { url in
                Button("Attach and play") { attach(url) }
                Button("Cancel", role: .cancel) {}
            } message: { url in
                Text(verbatim: url.absoluteString)
            }
        }
    }

    private func attach(_ url: URL) {
        do {
            let asset: MediaAsset
            if let existing = media.assets.first(where: { $0.remoteURL == url }) {
                guard existing.videoID == nil || existing.videoID == video.id else {
                    media.issue = "This link is attached to another video. Choose it from Downloads & files to move it."
                    return
                }
                asset = try media.associate(existing, with: video.id)
            } else {
                asset = try media.add(url: url.absoluteString, title: video.title, videoID: video.id)
            }
            dismiss()
            library.playNative(asset, for: video)
        } catch { media.issue = error.localizedDescription }
    }
}
