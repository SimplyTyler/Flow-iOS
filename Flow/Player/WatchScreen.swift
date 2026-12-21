import SwiftUI

struct WatchScreen: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    @State private var generation = 0
    @State private var finished = false
    let video: Video

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        YouTubePlayer(
                            videoID: video.id,
                            start: library.data.recordHistory ? library.data.positions[video.id]?.seconds ?? 0 : 0,
                            onProgress: { seconds, duration in
                                finished = false
                                library.data.record(video, seconds: seconds, duration: duration)
                            },
                            onEnded: {
                                if library.data.recordHistory { library.data.positions.removeValue(forKey: video.id) }
                                finished = true
                            },
                            onError: { error = $0 }
                        )
                        .id(generation)
                        .frame(height: max(200, min(proxy.size.width, 760) * 9 / 16))

                        VStack(alignment: .leading, spacing: 14) {
                            if let error {
                                Label(error, systemImage: "exclamationmark.circle")
                                    .font(.callout)
                                Button("Retry player") {
                                    self.error = nil
                                    generation += 1
                                }
                            }
                            Text(video.title).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                            HStack {
                                Text(video.channel).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                                Spacer()
                                if let id = video.channelID {
                                    let channel = Channel(id: id, name: video.channel)
                                    Button(library.follows(channel) ? "Following" : "Follow") { library.toggleFollow(channel) }
                                        .buttonStyle(.bordered)
                                }
                            }
                            HStack(spacing: 18) {
                                Button { library.toggleSave(video) } label: {
                                    Label(library.isSaved(video) ? "Saved" : "Save",
                                          systemImage: library.isSaved(video) ? "bookmark.fill" : "bookmark")
                                }
                                ShareLink(item: video.url)
                                Spacer()
                                Link("YouTube ↗", destination: video.url).accessibilityLabel("Open in YouTube")
                            }
                            .font(.subheadline.bold())
                            Divider()
                            if let next = library.data.queue.first {
                                Text("Up next").font(.headline)
                                if finished { Button("Continue queue") { library.play(next) }.buttonStyle(.borderedProminent) }
                                ForEach(library.data.queue.prefix(5)) { item in VideoRow(video: item) }
                            } else {
                                Text("More to watch").font(.headline)
                                ForEach(library.recommendations.filter { $0.id != video.id }.prefix(6)) { item in
                                    VideoRow(video: item)
                                }
                            }
                        }
                        .padding(.horizontal, 18)
                    }
                    .padding(.bottom, 30)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Now playing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
