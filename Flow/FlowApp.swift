import SwiftUI

@main
struct FlowApp: App {
    @StateObject private var library = Library()
    @Environment(\.scenePhase) private var phase
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("palette") private var palette = "default"

    var body: some Scene {
        WindowGroup {
            let colors = FlowPalette.colors(id: palette, black: appearance == 3)
            RootView()
                .environmentObject(library)
                .environment(\.flowColors, colors)
                .preferredColorScheme(appearance == 0 ? nil : (appearance == 1 ? .light : .dark))
                .tint(colors.primary)
                .onChange(of: phase) { if $0 != .active { library.flush() } }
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
    @State private var request: SearchRequest?
    @State private var selectedID: String?
    @State private var selectedMusic = false
    @State private var selectedShort = false
    @State private var searchMusic = false
    @State private var showSettings = false
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                HomeScreen(music: false, openSettings: { showSettings = true }, search: { searchMusic = false; tab = 1 })
            }
            .tabItem { Label("Home", systemImage: "house.fill") }.tag(0)
            NavigationStack {
                HomeScreen(music: true, openSettings: { showSettings = true }, search: { searchMusic = true; tab = 1 })
            }
            .tabItem { Label("Music", systemImage: "music.note") }.tag(4)
            NavigationStack { SearchScreen(request: $request, music: $searchMusic) }
                .tabItem { Label("Search", systemImage: "magnifyingglass") }.tag(1)
            NavigationStack { FollowingScreen() }
                .tabItem { Label("Following", systemImage: "rectangle.stack.fill") }.tag(2)
            NavigationStack { LibraryScreen() }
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
            get: { library.current != nil },
            set: { if !$0 { library.current = nil } }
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

    var body: some View {
        if let video = library.current {
            WatchScreen(video: video).id(video.id)
        }
    }
}

struct Preferences: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("palette") private var palette = "default"
    @AppStorage("sponsorBlock") private var sponsorBlock = false
    @AppStorage("deArrow") private var deArrow = false
    @State private var confirm = false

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
                        .disabled(library.data.history.isEmpty)
                } header: {
                    Text("On this device")
                } footer: {
                    Text("Home ranks uploads from your channels and a starter selection using titles and creators you’ve watched or saved. Turn personalization off to sort by date. Pausing history keeps existing entries.")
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
                Button("Clear history", role: .destructive) { library.clearHistory() }
            }
        }
    }
}
