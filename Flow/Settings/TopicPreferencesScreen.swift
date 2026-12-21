// SPDX-License-Identifier: GPL-3.0-only
// Flow's settings/topics/TopicPreferencesScreen and TopicPreferencesViewModel.
import SwiftUI

struct TopicPreferencesScreen: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    @Environment(\.dismiss) private var dismiss
    @State private var blocking = false
    @State private var text = ""

    private var selected: [String] {
        blocking ? (library.data.blockedTopics ?? []) : (library.data.preferredTopics ?? [])
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                Picker("Mode", selection: $blocking) {
                    Text("Interests").tag(false)
                    Text("Blocked").tag(true)
                }
                .pickerStyle(.segmented)
                Text(blocking ? "Hide matching topics from recommendations. Tap a blocked topic again to allow it." :
                        "Choose interests for Home. Flow can send selected interests to YouTube as search terms to find recommendations.")
                    .font(.subheadline).foregroundStyle(colors.subtle)
                HStack {
                    TextField("Type a topic", text: $text)
                        .submitLabel(.done).onSubmit { add() }
                    Button(action: add) { Image(systemName: "plus.circle.fill").font(.title2) }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityLabel(blocking ? "Block topic" : "Add interest")
                }
                .padding(14).background(colors.surface, in: Capsule())
                if !selected.isEmpty {
                    Text(blocking ? "Blocked topics" : "Your interests").font(.headline)
                    chips(selected)
                }
                ForEach(Discovery.topics) { category in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(category.name).font(.headline)
                        chips(category.topics)
                    }
                }
            }
            .padding(16).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(colors.background)
        .navigationTitle("Interests & blocked topics")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
    }

    private func chips(_ items: [String]) -> some View {
        TopicLineLayout {
            ForEach(items, id: \.self) { item in
                let chosen = selected.contains { $0.caseInsensitiveCompare(item) == .orderedSame }
                Button { change(item, remove: chosen) } label: {
                    HStack(spacing: 5) {
                        if chosen { Image(systemName: blocking ? "xmark" : "checkmark").font(.caption) }
                        Text(item).lineLimit(2)
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(chosen ? colors.onPrimary : colors.label)
                    .padding(.vertical, 9).padding(.horizontal, 14)
                    .background(chosen ? colors.primary : colors.surface, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
    }

    private func add() {
        let value = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        guard !value.isEmpty else { return }
        change(value, remove: false)
        text = ""
    }

    private func change(_ item: String, remove: Bool) {
        var data = library.data
        var interests = (data.preferredTopics ?? []).filter { $0.caseInsensitiveCompare(item) != .orderedSame }
        var blocked = (data.blockedTopics ?? []).filter { $0.caseInsensitiveCompare(item) != .orderedSame }
        if !remove {
            if blocking { blocked.append(item.lowercased()) }
            else { interests.append(item) }
        }
        data.preferredTopics = interests.sorted()
        data.blockedTopics = blocked.sorted()
        library.data = data
    }
}

struct TopicLineLayout: Layout {
    var rowSpacing: CGFloat = 8
    private func positions(_ views: Subviews, width: CGFloat) -> ([CGRect], CGFloat) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var bottom: CGFloat = 0
        var frames = [CGRect]()
        for view in views {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0 && x + size.width > width {
                x = 0
                y = bottom + rowSpacing
            }
            frames.append(CGRect(x: x, y: y, width: size.width, height: size.height))
            bottom = max(bottom, y + size.height)
            x += size.width + 8
        }
        return (frames, bottom)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 320
        return CGSize(width: width, height: positions(subviews, width: width).1)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = positions(subviews, width: bounds.width).0
        for (view, frame) in zip(subviews, frames) {
            let point = CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY)
            view.place(at: point, anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }
}
