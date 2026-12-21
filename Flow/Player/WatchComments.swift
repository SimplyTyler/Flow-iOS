// SPDX-License-Identifier: GPL-3.0-only
// Adapts the pinned Flow CommentsPreview and video comments panel to SwiftUI.
import SwiftUI

struct WatchAvatar: View {
    let url: URL?
    let name: String
    let size: CGFloat
    @Environment(\.flowColors) private var colors

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                Circle().fill(colors.primary.opacity(0.14))
                    .overlay(Text(name.prefix(1).uppercased()).font(.headline).foregroundColor(colors.primary))
            }
        }
        .frame(width: size, height: size).clipShape(Circle()).accessibilityHidden(true)
    }
}

@MainActor
private final class Comments: ObservableObject {
    @Published private(set) var page = CommentPage()
    @Published private(set) var loading = false
    @Published private(set) var failed = false
    private var seen = Set<String>()
    private var request: Task<Void, Never>?
    private var last: (String, Bool)?

    func first(_ token: String) {
        guard last == nil else { return }
        load(token)
    }

    func retry() {
        if let last { load(last.0, append: last.1) }
    }

    func load(_ token: String, append: Bool = false) {
        if append && (loading || seen.contains(token)) { return }
        request?.cancel()
        last = (token, append)
        failed = false
        loading = true
        if !append { seen.removeAll() }
        request = Task { [weak self] in
            do {
                let result = try await CommentPage.load(token)
                guard !Task.isCancelled, let self else { return }
                var page = append ? self.page : CommentPage()
                var ids = Set(page.entries.map(\.id))
                page.entries += result.entries.filter { ids.insert($0.id).inserted }
                page.count = result.count ?? self.page.count
                if !result.sorts.isEmpty { page.sorts = result.sorts }
                else if !append { page.sorts = self.page.sorts }
                self.seen.insert(token)
                page.next = result.next.flatMap { self.seen.contains($0) ? nil : $0 }
                self.page = page
                self.loading = false
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.loading = false
                self.failed = true
            }
        }
    }

    deinit { request?.cancel() }
}

struct WatchComments: View {
    let token: String
    @Binding var showComments: Bool
    @Environment(\.flowColors) private var colors
    @AppStorage("commentsPreviewEnabled") private var preview = true
    @StateObject private var model = Comments()

    var body: some View {
        Button {
            model.first(token)
            showComments = true
        } label: {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 5) {
                    Text("Comments").fontWeight(.medium)
                    if let count = model.page.count { Text("· " + count).foregroundColor(colors.subtle) }
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundColor(colors.subtle)
                }
                if preview, let first = model.page.entries.first {
                    HStack(spacing: 12) {
                        WatchAvatar(url: first.avatar, name: first.author, size: 28)
                        Text(first.text).font(.subheadline).lineLimit(2).multilineTextAlignment(.leading)
                    }
                }
            }
            .font(.body).padding(13).frame(maxWidth: .infinity, alignment: .leading)
            .background(colors.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .task(id: token) { if preview { model.first(token) } }
        .sheet(isPresented: $showComments) {
            NavigationStack {
                CommentList(model: model)
                    .navigationTitle(model.page.count.map { "Comments · \($0)" } ?? "Comments")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Done") { showComments = false } }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }
}

private struct CommentList: View {
    @ObservedObject var model: Comments
    @Environment(\.flowColors) private var colors

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if !model.page.sorts.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(model.page.sorts) { sort in
                            Button { model.load(sort.id) } label: {
                                Text(sort.title).font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 16).padding(.vertical, 8)
                                    .foregroundColor(sort.selected ? colors.background : colors.label)
                                    .background(sort.selected ? colors.label : colors.surface, in: Capsule())
                            }
                        }
                    }
                }
                ForEach(model.page.entries) { entry in
                    CommentRow(entry: entry)
                }
                if model.loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if model.failed {
                    Button("Couldn’t load comments. Retry") { model.retry() }
                } else if let token = model.page.next {
                    Button("Load more") { model.load(token, append: true) }.buttonStyle(.bordered)
                } else if model.page.entries.isEmpty {
                    Text("No comments available.").foregroundColor(colors.subtle)
                }
            }
            .padding(16)
        }
        .background(colors.background.ignoresSafeArea())
    }
}

private struct CommentRow: View {
    let entry: FlowComment
    @Environment(\.flowColors) private var colors
    @State private var expanded = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            WatchAvatar(url: entry.avatar, name: entry.author, size: 34)
            VStack(alignment: .leading, spacing: 6) {
                if let pinned = entry.pinned {
                    Label(pinned, systemImage: "pin.fill").font(.caption).foregroundColor(colors.subtle)
                }
                Text([entry.author, entry.published].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption.weight(.medium)).foregroundColor(colors.subtle)
                Text(entry.text).lineLimit(expanded ? nil : 5).font(.subheadline).textSelection(.enabled)
                if entry.text.count > 170 || entry.text.filter({ $0 == "\n" }).count > 4 {
                    Button(expanded ? "Show less" : "Read more") { expanded.toggle() }
                        .font(.caption.weight(.semibold))
                }
                HStack(spacing: 24) {
                    if let count = entry.likes, count != "0" {
                        Label(count, systemImage: "hand.thumbsup").foregroundColor(colors.subtle)
                    }
                    if let token = entry.replyToken {
                        NavigationLink {
                            Replies(token: token)
                        } label: {
                            Label(entry.replies.map { "\($0) replies" } ?? "Replies", systemImage: "arrowshape.turn.up.left")
                        }
                    }
                }
                .font(.caption.weight(.medium))
            }
        }
    }
}

private struct Replies: View {
    let token: String
    @StateObject private var model = Comments()
    var body: some View {
        CommentList(model: model)
            .navigationTitle("Replies")
            .task { model.first(token) }
    }
}
