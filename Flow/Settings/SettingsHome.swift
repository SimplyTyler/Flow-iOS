// SPDX-License-Identifier: GPL-3.0-only
// iOS implementation of Flow's SettingsHomeContent, SettingsHomeIcons and DestinationIndex.
import SwiftUI

enum DeepFlow {
    static var active: Bool {
        UserDefaults.standard.double(forKey: "deepFlowUntil") > Date().timeIntervalSince1970
    }

    static func setEnabled(_ enabled: Bool) {
        let hours = (UserDefaults.standard.object(forKey: "deepFlowHours") as? Int) ?? 4
        let expiration = hours > 0 ? Date().addingTimeInterval(Double(hours) * 3600) : Date.distantFuture
        UserDefaults.standard.set(enabled ? expiration.timeIntervalSince1970 : 0.0, forKey: "deepFlowUntil")
    }
}

struct DeepFlowSwitch: View {
    @AppStorage("deepFlowUntil") private var until = 0.0
    @Environment(\.flowColors) private var colors

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { timeline in
            let active = until > timeline.date.timeIntervalSince1970
            Toggle(isOn: Binding(get: { active }, set: DeepFlow.setEnabled)) {
                HStack(spacing: 16) {
                    Image(systemName: "eye.slash").font(.title3).frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Deep Flow Mode").font(.body)
                        if active && until < Date.distantFuture.timeIntervalSince1970 {
                            Text("Resumes \(Date(timeIntervalSince1970: until), style: .relative) from now")
                                .font(.subheadline).foregroundStyle(colors.subtle)
                        } else {
                            Text(active ? "Learning and history paused" : "Pause learning and search history")
                                .font(.subheadline).foregroundStyle(colors.subtle)
                        }
                    }
                }
            }
        }
    }
}

private struct SettingPage: Identifiable, Encodable {
    let id: String
    let icon: String
    let title: String
    let summary: String
    let group: String
    let keywords: [String]

    init(_ id: String, _ icon: String, _ title: String, _ summary: String, _ group: String, _ terms: String) {
        self.id = id
        self.icon = icon
        self.title = title
        self.summary = summary
        self.group = group
        self.keywords = terms.components(separatedBy: ", ")
    }

    static let pages = [
        SettingPage("taste", "brain", "Your taste", "How Flow learns from you", "Flow Engine",
                    "personalization, profile, reset, hidden, blocked channels, impressions, feedback, recommendations"),
        SettingPage("deep", "eye.slash", "Deep Flow Mode", "Pause learning and search history", "Flow Engine",
                    "private, timer, duration, auto-disable, incognito, show on search"),
        SettingPage("topics", "line.3.horizontal.decrease", "Interests & blocked topics", "Topics you follow and topics you hide", "Flow Engine",
                    "filters, hidden content, preferences, categories, recommendations"),
        SettingPage("appearance", "paintpalette", "Appearance", "Theme, layout and navigation", "Look & feel",
                    "light, dark, amoled, palette, compact feed, color, start tab, homepage"),
        SettingPage("region", "globe", "Language & region", "Content country and device language", "Look & feel",
                    "location, discovery, search, music"),
        SettingPage("playback", "play.circle", "Player & playback", "Autoplay, background audio and speed", "Watching",
                    "seek, rewind, skip, prefer my media copies, files, buffer, play next, embedded, YouTube, native"),
        SettingPage("quality", "4k.tv", "Quality", "Resolution and adaptive bitrate", "Watching",
                    "bandwidth, data, native media, HD, HLS, network, buffer"),
        SettingPage("content", "rectangle.grid.1x2", "Feeds & content", "Home, Shorts, comments and related videos", "Watching",
                    "notifications, alerts, history, preview, up next, watched, search, music, continue watching, topics, chips, library"),
        SettingPage("integrations", "puzzlepiece.extension", "Integrations", "SponsorBlock and DeArrow", "Watching",
                    "segments, skip sponsors, titles, thumbnails, branding"),
        SettingPage("profiles", "person.2", "Profiles", "Switch local profiles", "Your data", "users, accounts, local data"),
        SettingPage("history", "clock.arrow.circlepath", "History & privacy", "Search and watch history, suggestions", "Your data",
                    "clear, remember, resume, positions, delete, local results"),
        SettingPage("downloads", "arrow.down.circle", "Downloads & storage", "Offline files and local media", "Your data",
                    "media, cache, manage, space, import, storage"),
        SettingPage("backup", "icloud.and.arrow.up", "Backup & restore", "Save and merge your Flow library", "Your data",
                    "export, import, subscriptions, playlists, saved, transfer, json"),
        SettingPage("about", "info.circle", "About Flow", "Version, license and contributors", "About",
                    "updates, sidestore, source, terms, privacy, github")
    ]

    static func search(_ query: String) -> [Self] {
        struct Request: Encodable {
            let action = "settings"
            let query: String
            let entries: [SettingPage]
        }
        let request = Request(query: query, entries: pages)
        guard let bytes = AndroidFlow.call("flowSearch", input: request),
              let order = try? JSONDecoder().decode([String].self, from: bytes) else {
            return pages.filter { $0.title.localizedCaseInsensitiveContains(query) }
        }
        return order.compactMap { id in pages.first { $0.id == id } }
    }
}

struct Preferences: View {
    @Environment(\.flowColors) private var colors
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [SettingPage] = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Button { dismiss() } label: {
                        Image(systemName: "arrow.left").font(.title3)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel("Close settings")
                    Text("Settings").font(.headline)
                    Spacer()
                }
                .padding(.horizontal, 8).frame(height: 56)
                ScrollView {
                    VStack(alignment: .leading, spacing: 26) {
                        searchField.padding(.bottom, -18)
                        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            NavigationLink(value: "taste") {
                                TasteOverview(compact: true)
                            }
                            .buttonStyle(.plain)
                            ForEach(["Flow Engine", "Look & feel", "Watching", "Your data", "About"], id: \.self) { group in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(group).font(.subheadline.weight(.semibold)).foregroundStyle(colors.primary).padding(.horizontal, 16)
                                    VStack(spacing: 2) {
                                        if group == "Flow Engine" { DeepFlowRows() }
                                        ForEach(SettingPage.pages.filter { $0.group == group && !["deep", "taste"].contains($0.id) }) {
                                            row($0)
                                        }
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    if group == "Flow Engine" {
                                        Text("Long-press the Flow logo or name on Home to switch Deep Flow")
                                            .font(.caption).foregroundStyle(colors.subtle).padding(.horizontal, 16)
                                    }
                                }
                            }
                        } else if results.isEmpty {
                            Text("No matching settings").foregroundStyle(colors.subtle).padding(.horizontal)
                        } else {
                            VStack(spacing: 2) {
                                ForEach(results) { row($0) }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 24)
                    .frame(maxWidth: 760).frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .background(colors.background.ignoresSafeArea())
            .toggleStyle(FlowSettingSwitch())
            .foregroundStyle(colors.label)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in destination(id).toolbar(.visible, for: .navigationBar) }
        }
    }

    private var searchField: some View {
        HStack(spacing: 14) {
            Image(systemName: "magnifyingglass").foregroundStyle(colors.subtle)
            TextField("Search settings…", text: $query)
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                .onChange(of: query) { results = SettingPage.search($0) }
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark") }
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 18).frame(minHeight: 44).background(colors.surfaceHigh, in: Capsule())
    }

    private func row(_ item: SettingPage) -> some View {
        NavigationLink(value: item.id) {
            HStack(spacing: 16) {
                Image(systemName: item.icon).font(.title3).frame(width: 24)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title).font(.body)
                    Text(item.summary).font(.subheadline).foregroundStyle(colors.subtle)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.subheadline).foregroundStyle(colors.subtle)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(colors.surfaceHigh, in: RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func destination(_ id: String) -> some View {
        switch id {
        case "taste": TasteScreen()
        case "topics": TopicPreferencesScreen()
        case "deep":
            VStack {
                VStack(spacing: 2) { DeepFlowRows() }
                    .clipShape(RoundedRectangle(cornerRadius: 22)).padding()
                Spacer()
            }
            .navigationTitle("Deep Flow Mode")
            .toggleStyle(FlowSettingSwitch())
        case "profiles": FlowProfiles()
        case "backup": LibraryBackupScreen()
        default: PreferenceDetails(page: id, title: SettingPage.pages.first { $0.id == id }?.title ?? "Settings")
        }
    }
}

private struct DeepFlowRows: View {
    @Environment(\.flowColors) private var colors
    @AppStorage("deepFlowHours") private var hours = 4
    @AppStorage("deepFlowOnSearch") private var showOnSearch = false

    var body: some View {
        DeepFlowSwitch().padding(16).background(colors.surfaceHigh)
        Menu {
            Picker("Pause duration", selection: $hours) {
                Text("Never").tag(0)
                Text("1 hour").tag(1)
                ForEach([2, 4, 6, 8, 12, 24], id: \.self) { value in
                    Text("\(value) hours").tag(value)
                }
            }
        } label: {
            HStack(spacing: 16) {
                Image(systemName: "timer").font(.title3).frame(width: 24)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Auto-disable after")
                    Text(hours == 0 ? "Never" : (hours == 1 ? "1 hour" : "\(hours) hours"))
                        .font(.subheadline).foregroundStyle(colors.subtle)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.subheadline)
            }
            .padding(16).background(colors.surfaceHigh)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onChange(of: hours) { _ in if DeepFlow.active { DeepFlow.setEnabled(true) } }
        Toggle(isOn: $showOnSearch) {
            HStack(spacing: 16) {
                Image(systemName: "magnifyingglass").font(.title3).frame(width: 24)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Show on search")
                    Text("A Deep Flow switch above recent searches").font(.subheadline).foregroundStyle(colors.subtle)
                }
            }
        }
        .padding(16).background(colors.surfaceHigh)
    }
}

// Mirrors FlowSwitchRow's Material track and thumb glyphs. Preserve a
// native toggle representation for VoiceOver and Switch Control.
struct FlowSettingSwitch: ToggleStyle {
    @Environment(\.flowColors) private var colors
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isOn
        return Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                configuration.isOn.toggle()
            }
        } label: {
            HStack(spacing: 12) {
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                ZStack(alignment: on ? .trailing : .leading) {
                    Capsule().fill(on ? colors.primary : colors.surfaceHighest)
                        .overlay(Capsule().stroke(on ? Color.clear : colors.label.opacity(0.4), lineWidth: 2))
                    Circle().fill(on ? colors.onPrimary : colors.label.opacity(0.4))
                        .frame(width: 24, height: 24)
                        .overlay {
                            Image(systemName: on ? "checkmark" : "xmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(on ? colors.primary : colors.surfaceHighest)
                        }
                        .padding(.horizontal, 4)
                }
                .frame(width: 52, height: 32)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: Binding(get: { configuration.isOn }, set: { configuration.isOn = $0 })) {
                configuration.label
            }.toggleStyle(.switch)
        }
    }
}
