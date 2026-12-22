// SPDX-License-Identifier: GPL-3.0-only
// Flow's SettingsDestination pages, backed by the iOS library and player.
import SwiftUI

struct PreferenceDetails: View {
    let page: String
    let title: String
    @Environment(\.flowColors) private var colors
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: NativePlayback
    @EnvironmentObject private var media: MediaStore
    @AppStorage("appearance") private var appearance = 2
    @AppStorage("palette") private var palette = "default"
    @AppStorage("startTab") private var startTab = 0
    @AppStorage("contentCountry") private var country = ""
    @AppStorage("showTopicChips") private var showChips = true
    @AppStorage("compactFeed") private var compact = false
    @AppStorage("showContinueWatching") private var showResume = true
    @AppStorage("showLocalResults") private var localResults = true
    @AppStorage("newVideoAlerts") private var alerts = true
    @AppStorage("commentsEnabled") private var comments = true
    @AppStorage("commentsPreviewEnabled") private var preview = true
    @AppStorage("relatedEnabled") private var related = true
    @AppStorage("hideWatchedRelated") private var hideWatched = false
    @AppStorage("sponsorBlock") private var sponsorBlock = false
    @AppStorage("deArrow") private var deArrow = false
    @AppStorage("recordQueries") private var recordQueries = true
    @AppStorage("suggestQueries") private var suggestQueries = true
    @State private var clearWatch = false
    @State private var clearSearch = false
    @State private var clearCache = false

    var body: some View {
        Form {
            switch page {
            case "appearance": theme
            case "region": region
            case "playback": PlayerPreferences()
            case "quality": QualityPreferences()
            case "content": content
            case "integrations": integrations
            case "history": history
            case "downloads": downloads
            default: about
            }
        }
        .scrollContentBackground(.hidden)
        .toggleStyle(FlowSettingSwitch())
        .background(colors.background)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var theme: some View {
        Section("Theme") {
            Picker("Appearance", selection: $appearance) {
                Text("System").tag(0)
                Text("Light").tag(1)
                Text("Dark").tag(2)
                Text("AMOLED").tag(3)
            }
            .pickerStyle(.segmented)
            NavigationLink {
                List(FlowPalette.all) { item in
                    let theme = FlowPalette.colors(id: item.id, black: appearance == 3)
                    Button {
                        palette = item.id
                    } label: {
                        HStack(spacing: 14) {
                            Circle().fill(theme.surface).frame(width: 40, height: 40)
                                .overlay(Circle().fill(theme.primary).padding(8))
                            Text(item.name).foregroundStyle(colors.label)
                            Spacer()
                            if item.id == palette { Image(systemName: "checkmark.circle.fill") }
                        }
                        .contentShape(Rectangle())
                    }
                    .listRowBackground(colors.background)
                }
                .listStyle(.plain)
                .navigationTitle("Theme")
            } label: {
                LabeledContent("Palette", value: FlowPalette.all.first { $0.id == palette }?.name ?? "Flow Default")
            }
        }
        Section("Layout and navigation") {
            Picker("Start page", selection: $startTab) {
                Text("Home").tag(0)
                Text("Shorts").tag(5)
                Text("Music").tag(4)
                Text("Subscriptions").tag(2)
                Text("Library").tag(3)
                Text("Search").tag(1)
            }
            Toggle("Compact feed", isOn: $compact)
        }
    }

    private var region: some View {
        Section {
            LabeledContent("Device language", value: Locale.current.localizedString(forLanguageCode:
                Locale.preferredLanguages.first?.components(separatedBy: "-").first ?? "en") ?? "System")
            NavigationLink {
                RegionPicker(selection: $country)
            } label: {
                LabeledContent("Content country", value: country.isEmpty ? "System" :
                                Locale.current.localizedString(forRegionCode: country) ?? country)
            }
        } footer: {
            Text("YouTube and YouTube Music use your chosen region for new searches and recommendations. The app interface is in English.")
        }
    }

    @ViewBuilder private var content: some View {
        Section("Home") {
            Toggle("Show topic chips", isOn: $showChips)
            Toggle("New video alerts in Flow", isOn: $alerts)
            Toggle("Show Shorts in feeds", isOn: $library.showShorts)
            Toggle("Continue watching", isOn: $showResume)
            NavigationLink("Interests & blocked topics") { TopicPreferencesScreen() }
        }
        Section("Watch page") {
            Toggle("Show comments", isOn: $comments)
            Toggle("Preview comments", isOn: $preview).disabled(!comments)
            Toggle("Show related videos", isOn: $related)
            Toggle("Hide watched recommendations", isOn: $hideWatched).disabled(!related)
        }
        Section("Search") {
            Toggle("Show library matches", isOn: $localResults)
        }
    }

    @ViewBuilder private var integrations: some View {
        Section {
            Toggle("SponsorBlock", isOn: $sponsorBlock)
            if sponsorBlock {
                NavigationLink("Segment actions") { SponsorSettings() }
            }
        } footer: {
            Text("SponsorBlock sends a short hash prefix of the playing video ID to sponsor.ajay.app to look up segments.")
        }
        Section {
            Toggle("DeArrow titles and thumbnails", isOn: $deArrow)
        } footer: {
            Text("DeArrow sends video IDs for visible items to the branding and thumbnail services.")
        }
    }

    @ViewBuilder private var history: some View {
        Section {
            Toggle("Watch history and resume", isOn: $library.data.recordHistory)
            Button("Clear watch history", role: .destructive) { clearWatch = true }
                .disabled(library.data.history.isEmpty && !playback.hasHistory)
                .confirmationDialog("Clear history and all resume positions?", isPresented: $clearWatch, titleVisibility: .visible) {
                    Button("Clear history", role: .destructive) {
                        library.clearHistory()
                        playback.clearHistory()
                    }
                }
        } footer: {
            Text("Pausing watch history keeps existing entries.")
        }
        Section {
            Toggle("YouTube suggestions", isOn: $suggestQueries)
            Toggle("Remember searches", isOn: $recordQueries)
            Button("Clear search history", role: .destructive) { clearSearch = true }
                .disabled(library.data.videoQueries?.isEmpty != false && library.data.musicQueries?.isEmpty != false)
                .confirmationDialog("Clear video and music searches?", isPresented: $clearSearch, titleVisibility: .visible) {
                    Button("Clear searches", role: .destructive) {
                        library.data.videoQueries = nil
                        library.data.musicQueries = nil
                    }
                }
        } header: { Text("Search") } footer: {
            Text("Suggestions send partial searches to YouTube as you type. Searches are saved on this device.")
        }
        Section("Recommendations") {
            Toggle("Personalized Home and Music", isOn: $library.data.personalize)
            NavigationLink("Your taste") { TasteScreen() }
        }
    }

    @ViewBuilder private var downloads: some View {
        let copies = media.assets.filter { $0.isOffline }
        let bytes = copies.reduce(Int64(0)) { $0 + $1.byteCount }
        Section {
            MediaLibraryLink()
            LabeledContent("Offline files", value: "\(copies.count)")
            LabeledContent("Offline storage", value: ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
            LabeledContent("Downloading", value: "\(media.progress.count)")
        } header: { Text("On device") } footer: {
            Text("Save supported files or unprotected, on-demand HLS streams from direct links you have permission to use. Live streams require a connection. Downloads can use cellular data.")
        }
        Section {
            Button("Clear HTTP cache", role: .destructive) { clearCache = true }
                .confirmationDialog("Clear cached web responses?", isPresented: $clearCache, titleVisibility: .visible) {
                    Button("Clear cache", role: .destructive) { URLCache.shared.removeAllCachedResponses() }
                }
        } footer: {
            Text("Clearing the shared HTTP cache keeps your downloads, library and watch history.")
        }
    }

    @ViewBuilder private var about: some View {
        Section {
            HStack(spacing: 16) {
                Image("FlowLogo").resizable().scaledToFit().frame(width: 52, height: 52)
                VStack(alignment: .leading) {
                    Text("Flow").font(.title2.bold())
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Link("Check for updates", destination: URL(string: "https://github.com/SimplyTyler/Flow-iOS/releases/latest")!)
            Link("Flow Android Client by A-EDev", destination: URL(string: "https://github.com/Flow-Tube/Flow")!)
            Link("iOS source and releases · GPLv3", destination: URL(string: "https://github.com/SimplyTyler/Flow-iOS")!)
        }
        Section {
            Link("YouTube Terms of Service", destination: URL(string: "https://www.youtube.com/t/terms")!)
            Link("Google Privacy Policy", destination: URL(string: "https://policies.google.com/privacy")!)
        } footer: {
            Text("Independent iOS port of Flow. Search, thumbnails, feeds and playback contact YouTube. By using YouTube here you agree to its terms.")
        }
    }
}

private struct PlayerPreferences: View {
    @AppStorage("nativeBackground") private var background = true
    @AppStorage("publisherStreams") private var publisherStreams = true
    @AppStorage("preferCopies") private var preferCopies = true
    @AppStorage("useEmbeddedPlayer") private var useEmbeddedPlayer = true
    @AppStorage("resumeRewind") private var rewind = 0
    @AppStorage("seekInterval") private var seek = 10
    @AppStorage("playbackSpeed") private var speed = 1.0
    @AppStorage("musicAtNormalSpeed") private var music = false
    @AppStorage("playNext") private var playNext = false

    var body: some View {
        Section("Playback") {
            Toggle("Autoplay next video", isOn: $playNext)
            Picker("Playback speed", selection: $speed) {
                ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { value in
                    Text("\(value.formatted())×").tag(value)
                }
            }
            Toggle("Always play music at 1×", isOn: $music)
        }
        Section {
            Toggle("Use YouTube’s embedded player", isOn: $useEmbeddedPlayer)
            if useEmbeddedPlayer {
                Toggle("Prefer my media copies", isOn: $preferCopies)
            }
            Toggle("Use publisher streams", isOn: $publisherStreams)
                .disabled(useEmbeddedPlayer && !preferCopies)
        } header: { Text("YouTube videos, music and Shorts") } footer: {
            Text("When available, Flow plays an independently published copy from Blender or Incompetech for an exact video ID. Check Downloads & files for the list.")
            if useEmbeddedPlayer {
                Text("Turn on “Prefer my media copies” to play attached files and direct links in Flow’s native player first.")
            } else {
                Text("Flow uses your attached files and direct links. Without a copy, you can attach one or tap to open YouTube from the watch page.")
            }
        }
        Section {
            Toggle("Background audio", isOn: $background)
            Picker("Seek interval", selection: $seek) {
                ForEach([5, 10, 15, 30], id: \.self) { value in Text("\(value) seconds").tag(value) }
            }
            Picker("Rewind after a pause", selection: $rewind) {
                Text("Off").tag(0)
                ForEach([5, 10, 15, 30], id: \.self) { value in Text("\(value) seconds").tag(value) }
            }
        } header: { Text("Native player") } footer: {
            Text("Background audio works with your files and direct media links, including HLS streams. Rewind applies after 30 seconds on pause.")
        }
    }
}

private struct QualityPreferences: View {
    @AppStorage("nativeResolution") private var resolution = 0
    @AppStorage("nativePeakBitRate") private var rate = 0
    @AppStorage("nativeBufferSeconds") private var buffer = 0

    var body: some View {
        Section {
            Picker("Maximum resolution", selection: $resolution) {
                Text("Auto").tag(0)
                ForEach([360, 480, 720, 1080, 1440, 2160], id: \.self) { value in Text(String(value) + "p").tag(value) }
            }
            Picker("Peak bitrate", selection: $rate) {
                Text("Auto").tag(0)
                ForEach([1, 3, 5, 10, 20], id: \.self) { value in Text("\(value) Mbps").tag(value) }
            }
            Picker("Buffer duration", selection: $buffer) {
                Text("Auto").tag(0)
                ForEach([5, 15, 30, 60], id: \.self) { value in Text("\(value) seconds").tag(value) }
            }
        } header: { Text("Adaptive streaming") } footer: {
            Text("These preferences apply to supported direct media streams in the native player. For YouTube videos, choose quality in the YouTube player.")
        }
    }
}

private struct RegionPicker: View {
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    private struct Region: Identifiable {
        let id: String
        let name: String
    }
    private static let regions = Locale.Region.isoRegions.compactMap { region -> Region? in
        guard let name = Locale.current.localizedString(forRegionCode: region.identifier) else { return nil }
        return Region(id: region.identifier, name: name)
    }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

    var body: some View {
        List {
            row(Region(id: "", name: "System"))
            ForEach(Self.regions.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { region in
                row(region)
            }
        }
        .searchable(text: $query, prompt: "Find a country")
        .navigationTitle("Content country")
    }

    private func row(_ region: Region) -> some View {
        Button { selection = region.id; dismiss() } label: {
            HStack {
                Text(region.name)
                Spacer()
                if selection == region.id { Image(systemName: "checkmark") }
            }
        }
    }
}
