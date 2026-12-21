import SwiftUI

@main
struct FlowApp: App {
    @StateObject private var library = Library()
    @Environment(\.scenePhase) private var phase
    @AppStorage("appearance") private var appearance = 0

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .preferredColorScheme(appearance == 0 ? nil : (appearance == 1 ? .light : .dark))
                .tint(.flow)
                .onChange(of: phase) { if $0 != .active { library.flush() } }
        }
    }
}

extension Color {
    static let flow = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.35, green: 0.93, blue: 0.79, alpha: 1)
            : UIColor(red: 0.01, green: 0.44, blue: 0.37, alpha: 1)
    })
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
    @State private var showSettings = false
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                HomeScreen(openSettings: { showSettings = true }, search: { tab = 1 })
            }
            .tabItem { Label("Home", systemImage: "house.fill") }.tag(0)
            NavigationStack { SearchScreen(request: $request) }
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
                library.openVideo(id)
            }
        }) { search in
            YouTubeSearch(query: search.query, music: search.music) { id in
                selectedID = id
                request = nil
            }
        }
        .sheet(item: $library.current) { video in
            WatchScreen(video: video)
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

struct Preferences: View {
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appearance") private var appearance = 0
    @State private var confirm = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Appearance", selection: $appearance) {
                        Text("System").tag(0)
                        Text("Light").tag(1)
                        Text("Dark").tag(2)
                    }
                }
                Section {
                    Toggle("Watch history and resume", isOn: $library.data.recordHistory)
                    Toggle("Personalized Home", isOn: $library.data.personalize)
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
                    Link("Source and releases", destination: URL(string: "https://github.com/SimplyTyler/Flow-iOS")!)
                } header: {
                    Text("About Flow")
                } footer: {
                    Text("An independent iOS project inspired by Flow. Search, thumbnails, feeds and playback contact YouTube. Your library stays on this device. By using YouTube here you agree to its terms.")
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
