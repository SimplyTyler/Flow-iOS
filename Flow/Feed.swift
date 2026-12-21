import SwiftUI

struct Thumbnail: View {
    @EnvironmentObject private var library: Library
    let video: Video
    var branding: FlowBranding? = nil
    var radius: CGFloat = 12

    private var placeholder: some View {
        Image(systemName: "play.rectangle").foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var art: some View {
        if let url = branding?.thumbnailUrl {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFill()
                case .failure: fallback
                default: placeholder
                }
            }
        } else {
            fallback
        }
    }

    private var fallback: some View {
        let url = branding?.youTubeFrames == true
            ? video.thumbnail.deletingLastPathComponent().appendingPathComponent("hq2.jpg")
            : video.thumbnail
        return AsyncImage(url: url) { image in
            image.resizable().scaledToFill()
        } placeholder: { placeholder }
    }

    var body: some View {
        Color(uiColor: .secondarySystemFill)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay { art.allowsHitTesting(false) }
            .clipped()
            .overlay(alignment: .bottom) {
                if library.data.recordHistory, let point = library.data.positions[video.id] {
                    ProgressView(value: point.fraction).background(.black.opacity(0.5))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct Credit: View {
    let video: Video
    var body: some View {
        HStack(spacing: 4) {
            if video.isShort == true {
                Image(systemName: "rectangle.portrait.fill").accessibilityLabel("Short")
            }
            Text(video.credit)
            if video.uploadDate == nil, let date = video.published {
                Text("·")
                Text(date, style: .relative)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }
}

struct VideoRow: View {
    @EnvironmentObject private var library: Library
    let video: Video
    var asMusic = false
    var body: some View {
        BrandedVideo(video: video) { title, branding in
            content(title: title, branding: branding)
        }
    }

    private func content(title: String, branding: FlowBranding?) -> some View {
        HStack(spacing: 4) {
            Button { library.play(video, asMusic: asMusic) } label: {
                HStack(spacing: 12) {
                    Thumbnail(video: video, branding: branding).frame(width: 112)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title).font(.subheadline.weight(.semibold)).lineLimit(3).multilineTextAlignment(.leading)
                        Credit(video: video)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            VideoMenu(video: video)
        }
    }
}

struct VideoMenu: View {
    @State private var addingNote = false
    @EnvironmentObject private var library: Library
    let video: Video
    var body: some View {
        Menu {
            Button { library.toggleSave(video) } label: {
                Label(library.isSaved(video) ? "Remove from saved" : "Save video", systemImage: "bookmark")
            }
            Button { library.toggleQueue(video) } label: {
                Label(library.isQueued(video) ? "Remove from queue" : "Add to queue", systemImage: "text.badge.plus")
            }
            PlaylistButton(video: video)
            Button { addingNote = true } label: { Label("Note", systemImage: "note.text") }
            Button { library.data.toggleLike(video) } label: {
                Label(library.data.likedVideos?.contains(where: { $0.id == video.id }) == true ? "Remove like" : "Like",
                      systemImage: "hand.thumbsup")
            }
            Section {
                Button { library.data.dismissRecommendation(video) } label: {
                    Label("Not interested", systemImage: "nosign")
                }
                Button { library.data.markRepetitive(video) } label: {
                    Label("Too repetitive", systemImage: "repeat")
                }
                Button { library.data.blockRecommendations(from: video) } label: {
                    Label("Don’t recommend channel", systemImage: "person.crop.circle.badge.minus")
                }
            }
            if let id = video.channelID {
                let channel = Channel(id: id, name: video.channel)
                Button { library.toggleFollow(channel) } label: {
                    Label(library.follows(channel) ? "Unfollow \(video.channel)" : "Follow \(video.channel)", systemImage: "person.crop.circle")
                }
            }
            ShareLink(item: video.url)
            Link("Open in YouTube", destination: video.url)
        } label: {
            Image(systemName: "ellipsis").font(.body.bold()).rotationEffect(.degrees(90))
                .frame(width: 36, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Options for \(video.title)")
        .sheet(isPresented: $addingNote) { FlowNoteEditor(video: video) }
    }
}

struct EmptyPanel: View {
    let icon: String
    let title: String
    let detail: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon).font(.largeTitle).foregroundStyle(.tint)
            Text(title).font(.title3.bold())
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }
}
