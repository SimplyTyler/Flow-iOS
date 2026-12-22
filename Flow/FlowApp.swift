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
    @StateObject private var media = MediaStore.shared
    @StateObject private var playback = NativePlayback()
    @AppStorage("activeProfileID") private var activeProfile = "default"

    var body: some Scene {
        WindowGroup {
            ProfileWindow()
                .id(activeProfile)
                .environmentObject(media)
                .environmentObject(playback)
        }
    }
}

private struct ProfileWindow: View {
    @StateObject private var library = Library()
    @EnvironmentObject private var media: MediaStore
    @EnvironmentObject private var playback: NativePlayback
    @Environment(\.scenePhase) private var phase
    @AppStorage("appearance") private var appearance = 2
    @AppStorage("palette") private var palette = "default"
    @AppStorage("deepFlowUntil") private var privateUntil = 0.0
    @AppStorage("publisherStreams") private var publisherStreams = true
    @AppStorage("preferCopies") private var preferCopies = true
    @AppStorage("useEmbeddedPlayer") private var useEmbeddedPlayer = true
    @AppStorage("nativeBackground") private var background = true

    var body: some View {
        let colors = FlowPalette.colors(id: palette, black: appearance == 3)
        RootView()
            .environmentObject(library)
            .environmentObject(media)
            .environmentObject(playback)
            .environment(\.flowColors, colors)
            .preferredColorScheme(appearance == 0 ? nil : (appearance == 1 ? .light : .dark))
            .tint(colors.primary)
            .onAppear {
                playback.recordHistory = library.data.recordHistory && !DeepFlow.active
                library.playback = playback
                playback.bind(to: library)
            }
            .onChange(of: media.assets) { _ in playback.syncWatchQueue() }
            .onChange(of: publisherStreams) { _ in playback.syncWatchQueue() }
            .onChange(of: preferCopies) { _ in playback.syncWatchQueue() }
            .onChange(of: useEmbeddedPlayer) { _ in playback.syncWatchQueue() }
            .onChange(of: library.data.recordHistory) { playback.recordHistory = $0 && !DeepFlow.active }
            .task(id: privateUntil) {
                library.scheduleRanking()
                playback.recordHistory = library.data.recordHistory && !DeepFlow.active
                let delay = privateUntil - Date().timeIntervalSince1970
                guard delay > 0, delay < 86400 * 7 else { return }
                do { try await Task.sleep(nanoseconds: UInt64(delay * 1e9) + 100_000_000) } catch { return }
                if !DeepFlow.active { privateUntil = 0 }
            }
            .onChange(of: phase) { newPhase in
                if newPhase != .active { library.flush() }
                playback.setBackground(newPhase == .background)
            }
            .onChange(of: background) { _ in playback.setBackground(phase == .background) }
            #if DEBUG && targetEnvironment(simulator)
            .task { await NativeSmoke.runIfNeeded(media: media, playback: playback, library: library) }
            #endif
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
    @State private var searching = false
    @State private var onboarding = false
    @AppStorage("completedSetup") private var completedSetup = false
    @AppStorage("contentCountry") private var country = ""
    @Environment(\.flowColors) private var colors

    init() {
        let first = UserDefaults.standard.integer(forKey: "startTab")
        _tab = State(initialValue: [0, 2, 3, 4, 5].contains(first) ? first : 0)
        _searching = State(initialValue: first == 1)
        #if DEBUG && targetEnvironment(simulator)
        if let phase = ProcessInfo.processInfo.environment["FLOW_SEARCH_TEST"] {
            _searching = State(initialValue: true)
            _searchMusic = State(initialValue: phase == "music")
        }
        if let screen = ProcessInfo.processInfo.environment["FLOW_SCREEN_TEST"] {
            _tab = State(initialValue: Int(screen) ?? 0)
            _showSettings = State(initialValue: screen == "settings")
        }
        #endif
    }

    private func search(_ music: Bool = false) {
        searchMusic = music
        searching = true
    }

    private var showingPlayer: Bool {
        playback.current != nil ? playback.presented : library.current != nil
    }

    private var pages: some View {
        TabView(selection: $tab) {
            NavigationStack {
                HomeScreen(openSettings: { showSettings = true }, search: { search() })
            }.toolbar(.hidden, for: .tabBar).tag(0)
            NavigationStack {
                ShortFeed(search: { search() }, active: !searching && tab == 5 && !showingPlayer)
            }.toolbar(.hidden, for: .tabBar).tag(5)
            NavigationStack {
                MusicHub(openSettings: { showSettings = true }, search: { search(true) })
            }.toolbar(.hidden, for: .tabBar).tag(4)
            NavigationStack {
                FollowingScreen(openSettings: { showSettings = true }, search: { search() })
            }.toolbar(.hidden, for: .tabBar).tag(2)
            NavigationStack {
                LibraryScreen(openSettings: { showSettings = true }, search: { search() })
            }.toolbar(.hidden, for: .tabBar).tag(3)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                pages.opacity(searching ? 0 : 1).allowsHitTesting(!searching).accessibilityHidden(searching)
                if searching {
                    NavigationStack {
                        SearchScreen(request: $request, music: $searchMusic) { searching = false }
                    }
                }
            }
            .environment(\.homeVisible, !searching && tab == 0 && !showSettings && !showingPlayer)
            .withAudioBar()
            if !searching { FlowNavigation(selection: $tab) }
        }
        .background(colors.background.ignoresSafeArea())
        .onChange(of: country) { _ in Task { await library.refresh() } }
        .task(id: (library.data.preferredTopics ?? []) + (library.data.favoriteArtists ?? []).map { $0.id }) {
            if library.lastRefresh != nil {
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                guard !onboarding else { return }
                await library.refresh()
            }
        }
        .task {
            #if DEBUG && targetEnvironment(simulator)
            completedSetup = true
            if ProcessInfo.processInfo.environment["FLOW_SMOKE_PHASE"] != nil { return }
            if ProcessInfo.processInfo.environment["FLOW_SCREEN_TEST"] == "onboarding" {
                onboarding = true
                return
            }
            #endif
            if !completedSetup && library.isFirstLaunch { onboarding = true }
            else if library.feeds.isEmpty { await library.refresh() }
        }
        .fullScreenCover(isPresented: $onboarding, onDismiss: {
            completedSetup = true
            Task { await library.refresh() }
        }) { FlowOnboarding() }
        .fullScreenCover(isPresented: $showSettings) { Preferences() }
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
            get: { showingPlayer },
            set: { visible in
                guard !visible else { return }
                if playback.current == nil { library.current = nil }
                playback.presented = false
            }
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
        if let video = library.current {
            WatchScreen(video: video).id(video.id)
        } else if playback.presented, let item = playback.current {
            NativeNowPlaying(asset: item).id(item.id)
        }
    }
}
