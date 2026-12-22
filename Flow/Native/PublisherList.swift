// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct PublisherCredit: View {
    let source: PublisherMedia

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: source.title + " · " + source.author)
                .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            HStack(spacing: 18) {
                Link("Publisher", destination: source.page)
                Link("CC BY \(source.license)", destination: source.licenseURL)
            }
            .font(.footnote).buttonStyle(.borderless)
        }
    }
}

struct PublisherList: View {
    @EnvironmentObject private var library: Library

    var body: some View {
        List {
            Section {
                Text("These publishers share the same works on their own sites. Tap a title to play their edition in Flow. It may differ from the YouTube version.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            entries("Films", audio: false)
            entries("Music", audio: true)
        }
        .navigationTitle("Publisher streams")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func entries(_ heading: String, audio: Bool) -> some View {
        Section {
            ForEach(PublisherMedia.all.filter { $0.asset.isAudio == audio }) { source in
                VStack(alignment: .leading, spacing: 5) {
                    Button {
                        // This is an explicit request for this publisher's edition.
                        library.playPublisher(source)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "play.circle.fill").font(.title2)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(source.title).font(.headline).foregroundStyle(.primary)
                                Text(source.author).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }.frame(minHeight: 46).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    HStack(spacing: 18) {
                        Link("Publisher", destination: source.page)
                        Link("CC BY \(source.license)", destination: source.licenseURL)
                        Link("YouTube", destination: source.video.url)
                    }
                    .font(.caption).buttonStyle(.borderless)
                }.padding(.vertical, 4)
            }
        } header: { Text(heading) }
    }
}
