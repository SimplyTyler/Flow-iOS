// SPDX-License-Identifier: GPL-3.0-only
// Adapts Flow's bottom navigation order, icon states, badge and top app bar.
import SwiftUI

private struct HomeVisibleKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var homeVisible: Bool {
        get { self[HomeVisibleKey.self] }
        set { self[HomeVisibleKey.self] = newValue }
    }
}

struct FlowNavigation: View {
    @Environment(\.flowColors) private var colors
    @EnvironmentObject private var library: Library
    @Binding var selection: Int
    private let items = [(0, "Home", "house"), (5, "Shorts", "Reel"), (4, "Music", "music.note"),
                         (2, "Subs", "play.rectangle.on.rectangle"), (3, "Library", "rectangle.stack.play")]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { index in
                let item = items[index]
                if item.0 != 5 || library.showShorts {
                    let active = selection == item.0
                    Button { selection = item.0 } label: {
                        VStack(spacing: 3) {
                            Group {
                                if item.0 == 5 {
                                    Image(active ? "ReelFilled" : "Reel").renderingMode(.template)
                                        .resizable().scaledToFit().frame(width: 21, height: 21)
                                } else {
                                    Image(systemName: item.2).symbolVariant(active ? .fill : .none)
                                        .font(.system(size: 19, weight: .medium))
                                }
                            }
                            .frame(width: 54, height: 31)
                            .background(active ? colors.label.opacity(0.19) : Color.clear, in: Capsule())
                            Text(item.1).font(.caption.weight(active ? .medium : .regular)).lineLimit(1)
                        }
                        .foregroundColor(active ? colors.label : colors.subtle)
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }
        .padding(.top, 6).padding(.bottom, 4)
        .background(colors.background)
        .overlay(alignment: .top) { Divider().opacity(0.4) }
        .onAppear { if !library.showShorts && selection == 5 { selection = 0 } }
        .onChange(of: library.showShorts) { if !$0 && selection == 5 { selection = 0 } }
    }
}

struct FlowHeader: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    @AppStorage("deepFlowUntil") private var privateUntil = 0.0
    @Environment(\.colorScheme) private var scheme
    @AppStorage("seenUploads") private var seen = 0.0
    let title: String
    let search: () -> Void
    let settings: () -> Void
    var add: (() -> Void)? = nil
    private var uploads: [Video] { library.videos(from: library.data.following) }
    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                if title == "FLOW" {
                    let mark = Image("FlowLogo").resizable().scaledToFit()
                        .frame(width: 30, height: 30).saturation(0).contrast(2.6)
                    if scheme == .dark { mark.colorInvert() } else { mark }
                }
                Text(title).font(.system(.title3, design: .rounded).weight(title == "FLOW" ? .bold : .medium))
                    .lineLimit(1).minimumScaleFactor(0.75)
                if privateUntil > Date().timeIntervalSince1970 {
                    Image(systemName: "moon.fill").font(.subheadline).accessibilityLabel("Deep Flow")
                }
            }
            .padding(.leading, 12)
            .onLongPressGesture { DeepFlow.setEnabled(!DeepFlow.active) }
            .accessibilityAction(named: "Toggle Deep Flow") { DeepFlow.setEnabled(!DeepFlow.active) }
            Spacer(minLength: 2)
            if let add {
                Button(action: add) { Image(systemName: "plus").frame(width: 40, height: 44) }
                    .accessibilityLabel("Add channel")
            }
            Button(action: search) { Image(systemName: "magnifyingglass").frame(width: 44, height: 44) }
                .accessibilityLabel("Search")
            NavigationLink {
                List {
                    if uploads.isEmpty {
                        EmptyPanel(icon: "bell", title: "No notifications",
                                   detail: "New uploads from your subscriptions will appear here.")
                    }
                    ForEach(uploads) { VideoRow(video: $0) }
                }
                .navigationTitle("Notifications")
                .navigationBarTitleDisplayMode(.inline)
                .onAppear { seen = Date().timeIntervalSince1970 }
            } label: {
                Image(systemName: "bell").frame(width: 44, height: 44)
                    .overlay(alignment: .topTrailing) {
                        if let day = uploads.first?.published, day.timeIntervalSince1970 > seen {
                            Circle().fill(Color.red).frame(width: 7, height: 7).padding(9)
                        }
                    }
            }.accessibilityLabel("Notifications")
            Button(action: settings) { Image(systemName: "gearshape").frame(width: 44, height: 44) }
                .accessibilityLabel("Settings")
        }
        .font(.system(size: 20, weight: .regular))
        .padding(.trailing, 5).frame(minHeight: 58).foregroundColor(colors.label)
    }
}

struct FlowPill: View {
    @Environment(\.flowColors) private var colors
    let name: String
    let selected: Bool
    let select: () -> Void
    var body: some View {
        Button(action: select) {
            HStack(spacing: 5) {
                if selected { Image(systemName: "checkmark").font(.caption) }
                Text(name).lineLimit(1).font(.subheadline)
            }
            .padding(.horizontal, 13).padding(.vertical, 8)
            .background(selected ? colors.label.opacity(0.2) : .clear)
            .clipShape(RoundedRectangle(cornerRadius: selected ? 20 : 11))
            .overlay { if !selected { RoundedRectangle(cornerRadius: 11).stroke(colors.subtle.opacity(0.32), lineWidth: 1) } }
            .padding(.vertical, 5).foregroundColor(colors.label)
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}
