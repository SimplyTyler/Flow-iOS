import SwiftUI

final class FlowDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        MediaStore.shared.finishBackgroundEvents(identifier: identifier, completionHandler: completionHandler)
    }
}

@main
struct FlowApp: App {
    @UIApplicationDelegateAdaptor(FlowDelegate.self) private var delegate
    @StateObject private var library = Library()
    @StateObject private var media = MediaStore.shared
    @StateObject private var playback = NativePlayback()
    @Environment(\.scenePhase) private var phase
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("palette") private var palette = "default"
    @AppStorage("nativeBackground") private var background = true

    var body: some Scene {
        WindowGroup {
            let colors = FlowPalette.colors(id: palette, black: appearance == 3)
            RootView()
                .environmentObject(library)
                .environmentObject(media)
                .environmentObject(playback)
                .environment(\.flowColors, colors)
                .preferredColorScheme(appearance == 0 ? nil : (appearance == 1 ? .light : .dark))
                .tint(colors.primary)
                .onAppear {
                    playback.recordHistory = library.data.recordHistory
                    library.openCopy = { [weak media, weak playback] video in
                        guard let playback else { return false }
                        if UserDefaults.standard.object(forKey: "preferCopies") as? Bool != false,
                           let asset = media?.copyForVideo(video.id) {
                            playback.play(asset)
                            return true
                        }
                        if playback.current != nil { playback.stop() }
                        return false
                    }
                }
                .onChange(of: library.data.recordHistory) { playback.recordHistory = $0 }
                .onChange(of: phase) { newPhase in
                    if newPhase != .active { library.flush() }
                    playback.setBackground(newPhase == .background)
                }
                .onChange(of: background) { _ in playback.setBackground(phase == .background) }
                #if DEBUG && targetEnvironment(simulator)
                .task { await NativeSmoke.runIfNeeded(media: media, playback: playback) }
                #endif
        }
    }
}

struct SearchRequest: Identifiable {
    let id = UUID()
    let query: String
    let music: Bool
}

struct RootView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: NativePlayback
    @State private var request: SearchRequest?
    @State private var selectedID: String?
    @State private var selectedMusic = false
    @State private var selectedShort = false
    @State private var searchMusic = false
    @State private var showSettings = false
    @State private var tab = 0

    init() {
        #if DEBUG && targetEnvironment(simulator)
        if let phase = ProcessInfo.processInfo.environment["FLOW_SEARCH_TEST"] {
            _tab = State(initialValue: 1)
            _searchMusic = State(initialValue: phase == "music")
        }
        #endif
    }

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                HomeScreen(music: false, openSettings: { showSettings = true }, search: { searchMusic = false; tab = 1 })
            }
            .withAudioBar()
            .tabItem { Label("Home", systemImage: "house.fill") }.tag(0)
            NavigationStack {
                HomeScreen(music: true, openSettings: { showSettings = true }, search: { searchMusic = true; tab = 1 })
            }
            .withAudioBar()
            .tabItem { Label("Music", systemImage: "music.note") }.tag(4)
            NavigationStack { SearchScreen(request: $request, music: $searchMusic) }
                .withAudioBar()
                .tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(1)
            NavigationStack { FollowingScreen() }
                .withAudioBar()
                .tabItem { Label("Following", systemImage: "rectangle.stack.fill") }.tag(2)
            NavigationStack { LibraryScreen() }
                .withAudioBar()
                .tabItem { Label("Library", systemImage: "books.vertical.fill") }.tag(3)
        }
        .task { if library.feeds.isEmpty { await library.refresh() } }
        .sheet(isPresented: $showSettings) { Preferences() }
        .sheet(item: $request, onDismiss: {
            if let id = selectedID {
                selectedID = nil
                library.openVideo(id, asMusic: selectedMusic, isShort: selectedShort)
            }
        }) { search in
            YouTubeSearch(query: search.query, music: search.music) { id, isShort in
                selectedID = id
                selectedShort = isShort
                selectedMusic = search.music
                request = nil
            }
        }
        .sheet(isPresented: Binding(
            get: { library.current != nil || playback.presented },
            set: { if !$0 { library.current = nil; playback.presented = false } }
        ), onDismiss: { library.scheduleRanking() }) {
            PlayingSheet()
        }
        .alert("Flow", isPresented: Binding(
            get: { library.issue != nil },
            set: { if !$0 { library.issue = nil } }
        )) {
            Button("OK", role: .cancel) { library.issue = nil }
        } message: {
            Text(library.issue ?? "")
        }
    }
}

private struct PlayingSheet: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: NativePlayback

    var body: some View {
        if playback.presented, let item = playback.current {
            NativeNowPlaying(asset: item).id(item.id)
        } else if let video = library.current {
            WatchScreen(video: video).id(video.id)
        }
    }
}

struct Preferences: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: NativePlayback
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("palette") private var palette = "default"
    @AppStorage("sponsorBlock") private var sponsorBlock = false
    @AppStorage("deArrow") private var deArrow = false
    @AppStorage("nativeBackground") private var background = true
    @AppStorage("preferCopies") private var preferCopies = true
    @AppStorage("resumeRewind") private var rewind = 0
    @AppStorage("recordQueries") private var recordQueries = true
    @AppStorage("suggestQueries") private var suggestQueries = true
    @State private var confirm = false
    @State private var clearQueries = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Appearance", selection: $appearance) {
                        Text("System").tag(0)
                        Text("Light").tag(1)
                        Text("Dark").tag(2)
                        Text("AMOLED").tag(3)
                    }
                    Picker("Palette", selection: $palette) {
                        ForEach(FlowPalette.all) { item in
                            Text(item.name).tag(item.id)
                        }
                    }
                    Toggle("Show Shorts in feeds", isOn: $library.showShorts)
                }
                Section {
                    Toggle("Background audio", isOn: $background)
                    Toggle("Prefer my media copies", isOn: $preferCopies)
                    Picker("Rewind after a pause", selection: $rewind) {
                        Text("Off").tag(0)
                        ForEach([5, 10, 15, 30], id: \.self) { value in Text("\(value) seconds").tag(value) }
                    }
                } header: {
                    Text("Native player")
                } footer: {
                    Text("For files and direct media links in Library. Rewind applies after 30 seconds on pause. When a video has a copy you added, Flow can play it instead of the YouTube embed.")
                }
                Section {
                    Toggle("YouTube suggestions", isOn: $suggestQueries)
                    Toggle("Remember searches", isOn: $recordQueries)
                    Button("Clear search history", role: .destructive) { clearQueries = true }
                        .disabled(library.data.videoQueries?.isEmpty != false && library.data.musicQueries?.isEmpty != false)
                        .confirmationDialog("Clear video and music searches?", isPresented: $clearQueries, titleVisibility: .visible) {
                            Button("Clear searches", role: .destructive) {
                                library.data.videoQueries = nil
                                library.data.musicQueries = nil
                            }
                        }
                } header: {
                    Text("Search")
                } footer: {
                    Text("Suggestions send partial searches to YouTube as you type. Recent searches are saved on this device.")
                }
                Section {
                    Toggle("SponsorBlock", isOn: $sponsorBlock)
                    if sponsorBlock {
                        NavigationLink("Segment actions") { SponsorSettings() }
                    }
                    Toggle("DeArrow titles and thumbnails", isOn: $deArrow)
                } header: {
                    Text("Community features")
                } footer: {
                    Text("SponsorBlock sends a short hash prefix of the playing video ID to sponsor.ajay.app. DeArrow sends video IDs for visible titles and thumbnails to the branding and thumbnail services.")
                }
                Section {
                    Toggle("Watch history and resume", isOn: $library.data.recordHistory)
                    Toggle("Personalized Home and Music", isOn: $library.data.personalize)
                    Button("Clear watch history", role: .destructive) { confirm = true }
                        .disabled(library.data.history.isEmpty && !playback.hasHistory)
                } header: {
                    Text("On this device")
                } footer: {
                    Text("Home ranks public YouTube results and uploads from your channels using titles and creators you’ve watched or saved. Turn personalization off to use the original results. Pausing history keeps existing entries.")
                }
                Section {
                    Link("YouTube Terms of Service", destination: URL(string: "https://www.youtube.com/t/terms")!)
                    Link("Google Privacy Policy", destination: URL(string: "https://policies.google.com/privacy")!)
                    Link("Flow Android Client by A-EDev", destination: URL(string: "https://github.com/Flow-Tube/Flow")!)
                    Link("iOS source and releases · GPLv3", destination: URL(string: "https://github.com/SimplyTyler/Flow-iOS")!)
                } header: {
                    Text("About Flow")
                } footer: {
                    Text("Independent iOS port of Flow. Search, thumbnails, feeds and playback contact YouTube. Your library stays on this device. By using YouTube here you agree to its terms.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .confirmationDialog("Clear history and all resume positions?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Clear history", role: .destructive) {
                    library.clearHistory()
                    playback.clearHistory()
                }
            }
        }
    }
}
