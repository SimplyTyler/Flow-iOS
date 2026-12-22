// SPDX-License-Identifier: GPL-3.0-only
// Flow's vertical Shorts layout and actions, ordered by the Android ShortsFeedOrdering policy.
import SwiftUI

struct ShortPoster: View {
    let video: Video

    var body: some View {
        ShortImage(video: video)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(video.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                    if let views = video.viewText { Text(views).font(.caption).lineLimit(1) }
                }
                .multilineTextAlignment(.leading).foregroundColor(.white)
                .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.black.opacity(0.62))
            }
            .contentShape(Rectangle())
    }
}

private struct ShortImage: View {
    let video: Video
    var body: some View {
        Color.black.overlay {
            AsyncImage(url: video.thumbnail) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else if phase.error != nil {
                    Image("Reel").renderingMode(.template).foregroundColor(.white)
                } else { ProgressView().tint(.white) }
            }
        }.clipped()
    }
}

struct ShortFeed: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: NativePlayback
    @AppStorage("useEmbeddedPlayer") private var useEmbeddedPlayer = true
    @State private var clips = [Video]()
    @State private var index = 0
    @State private var playing: String?
    @State private var loading = false
    @State private var continuation: String?
    @State private var topic = ""
    @State private var failed = false
    @State private var deferredNext = false
    let search: () -> Void
    var active = true

    private var current: Video? { clips.indices.contains(index) ? clips[index] : nil }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 20) {
                Text("Shorts").font(.headline)
                if loading { ProgressView().tint(.white) }
                Spacer()
                Button {
                    playing = nil
                    search()
                } label: { Image(systemName: "magnifyingglass") }.accessibilityLabel("Search")
                Button { Task { await fetch(refresh: true) } } label: {
                    Image(systemName: "arrow.clockwise")
                }.disabled(loading).accessibilityLabel("Refresh Shorts")
            }
            .frame(height: 44).padding(.horizontal, 15)
            if let video = current {
                let showWatch = !useEmbeddedPlayer || library.preferredCopy(for: video.id) != nil
                ShortCard(video: video, inline: !showWatch && playing == video.id && active && playback.current == nil,
                          canPrevious: index > 0, retry: failed && index == clips.count - 1,
                          play: {
                              if showWatch {
                                  playing = nil
                                  library.play(video, from: clips)
                                  return
                              }
                              if playback.current != nil { playback.stop() }
                              playing = video.id
                          },
                          previous: { step(-1) }, next: { step(1) },
                          watch: {
                              playing = nil
                              library.play(video, from: clips)
                          })
                    .id(video.id)
                    .onChange(of: showWatch) { if $0 { playing = nil } }
                    .transition(.opacity)
                    .task(id: index) {
                        if index > 0, index + 4 >= clips.count { await fetch() }
                    }
            } else {
                Spacer()
                if loading || library.refreshing { ProgressView("Loading Shorts…").tint(.white) }
                else {
                    Text("No Shorts available").font(.headline)
                    Button("Try again") { Task { await fetch(refresh: true) } }.buttonStyle(.bordered)
                }
                Spacer()
            }
        }
        .buttonStyle(.plain)
        .foregroundColor(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: active) {
            guard active, library.showShorts else { playing = nil; return }
            if clips.isEmpty {
                clips = library.shorts
                if clips.count < 4 { await fetch() }
            }
        }
        .onChange(of: library.shorts) { shorts in
            if clips.isEmpty && active { clips = shorts }
        }
        .onDisappear { playing = nil }
    }

    private func step(_ amount: Int) {
        let target = index + amount
        if clips.indices.contains(target) {
            playing = nil
            withAnimation(.easeInOut(duration: 0.18)) { index = target }
        } else if amount > 0 {
            deferredNext = true
            if !loading { Task { await fetch() } }
        }
    }

    private func fetch(refresh: Bool = false) async {
        guard !loading, active, library.showShorts else { return }
        loading = true
        failed = false
        defer { loading = false; deferredNext = false }
        let token = refresh ? nil : continuation
        if token == nil {
            let preferences = library.data.personalize && !DeepFlow.active ? library.data.preferredTopics ?? [] : []
            topic = Discovery.queries(preferences, excluding: [topic]).first ?? "Shorts"
        }
        do {
            let options = FlowSearchPolicy.params(content: "SHORTS")
            let page = try await YouTubeCatalog.search(topic, params: options, continuation: token)
            guard !Task.isCancelled else { return }
            var ids = refresh ? Set<String>() : Set(clips.map(\.id))
            let fresh = page.videos.filter {
                $0.isShort == true && library.data.allowsRecommendation($0) && ids.insert($0.id).inserted
            }
            continuation = page.continuation
            guard !fresh.isEmpty else { failed = true; return }
            let ordered = AndroidFlow.orderShorts(fresh)
            if refresh {
                playing = nil
                index = 0
                clips = ordered
            } else {
                clips += ordered
                if deferredNext, index + 1 < clips.count { step(1) }
            }
        } catch { if !Task.isCancelled { failed = true } }
    }
}

private struct ShortCard: View {
    @EnvironmentObject private var library: Library
    @StateObject private var controls = SponsorControls()
    @State private var error: String?
    @State private var ended = false
    @State private var openPage = false
    let video: Video
    let inline: Bool
    let canPrevious: Bool
    let retry: Bool
    let play: () -> Void
    let previous: () -> Void
    let next: () -> Void
    let watch: () -> Void

    private var liked: Bool { library.data.likedVideos?.contains { $0.id == video.id } == true }

    var body: some View {
        GeometryReader { geometry in
            let rail = geometry.size.width >= 260
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    if inline {
                        YouTubePlayer(videoID: video.id, suspended: openPage, start: 0, music: false,
                                      segments: [], controls: controls,
                                      onProgress: { seconds, duration in
                                          ended = false
                                          library.record(video, seconds: seconds, duration: duration)
                                      },
                                      onEnded: { ended = true },
                                      onError: { error = $0 })
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if let error {
                            if error == YouTubePlayer.playHint {
                                Label(error, systemImage: "play.circle")
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 12).padding(.top, 8)
                            } else {
                                Button { openPage = true } label: {
                                    Text(error + " · Watch page").font(.caption.weight(.medium))
                                        .lineLimit(3).multilineTextAlignment(.leading)
                                        .frame(minHeight: 44)
                                }.padding(.horizontal, 12)
                            }
                        }
                        footer
                    } else {
                        ShortImage(video: video)
                            .overlay {
                                Button(action: play) {
                                    Image(systemName: "play.fill").font(.title)
                                        .frame(width: 66, height: 66).background(.black.opacity(0.6), in: Circle())
                                }
                                .accessibilityLabel("Play Short")
                            }
                            .overlay(alignment: .bottomLeading) { footer }
                    }
                }
                if rail && inline { actions.frame(width: 56) }
            }
            .overlay(alignment: .trailing) {
                if !inline && rail { actions.padding(.trailing, 9) }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 32).onEnded { drag in
                let y = drag.translation.height
                guard abs(y) > max(54, abs(drag.translation.width) * 1.3) else { return }
                if y < 0 { next() } else if canPrevious { previous() }
            })
            .accessibilityAdjustableAction { direction in
                if direction == .increment { next() } else if canPrevious { previous() }
            }
        }
        .onChange(of: inline) { shown in
            if !shown { error = nil; ended = false }
        }
        .fullScreenCover(isPresented: $openPage) { YouTubeBrowser(url: video.url).ignoresSafeArea() }
    }

    private var actions: some View {
        VStack(spacing: 10) {
            Button {
                library.data.toggleLike(video)
                library.scheduleRanking()
            } label: { actionIcon(liked ? "hand.thumbsup.fill" : "hand.thumbsup") }
            .accessibilityLabel(liked ? "Remove like in Flow" : "Like in Flow")
            Button(action: watch) { actionIcon("bubble.left") }.accessibilityLabel("Watch page and comments")
            Button { library.toggleSave(video) } label: {
                actionIcon(library.isSaved(video) ? "bookmark.fill" : "bookmark")
            }.accessibilityLabel(library.isSaved(video) ? "Remove from saved" : "Save")
            ShareLink(item: video.url) { actionIcon("square.and.arrow.up") }.accessibilityLabel("Share")
            if canPrevious { Button(action: previous) { actionIcon("chevron.up") }.accessibilityLabel("Previous Short") }
            Button(action: next) { actionIcon(retry ? "arrow.clockwise" : "chevron.down") }
                .accessibilityLabel(retry ? "Retry" : "Next Short")
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 12)
    }

    private func actionIcon(_ name: String) -> some View {
        Image(systemName: name).font(.title3).frame(width: 43, height: 43)
            .background(Color(white: 0.08).opacity(0.73), in: Circle())
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if ended && inline { Button("Next Short", action: next).font(.headline) }
            Button(action: watch) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        WatchAvatar(url: video.avatarURL, name: video.channel, size: 34)
                        Text(video.channel).font(.subheadline.bold()).lineLimit(1)
                    }
                    Text(video.title).lineLimit(2).font(.subheadline).multilineTextAlignment(.leading)
                    let facts = [video.viewText, video.uploadDate].compactMap { $0 }.joined(separator: " · ")
                    if !facts.isEmpty { Text(facts).font(.caption) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityHint("Open video details and comments")
        }
        .padding(14).padding(.trailing, inline ? 0 : 49)
        .background(.black.opacity(0.65))
    }
}
