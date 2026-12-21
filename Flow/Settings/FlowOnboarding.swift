// SPDX-License-Identifier: GPL-3.0-only
// iOS adaptation of Flow's ui/screens/onboarding/WelcomeStep, OnboardingHero,
// OnboardingScaffold, InterestsStep, ChannelsStep and ReadyStep.
import SwiftUI

struct FlowOnboarding: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("recordQueries") private var recordQueries = true
    @AppStorage("suggestQueries") private var suggestQueries = true

    @AppStorage("newVideoAlerts") private var videoAlerts = true
    @State private var alerts = true
    @State private var artists: [YouTubeCharts.Item] = []
    @State private var imported: Set<String> = []
    @State private var step = 0
    @State private var interests: Set<String> = []
    @State private var selected: [Channel] = []
    @State private var personalized = true
    @State private var history = true
    @State private var remember = true
    @State private var suggest = true
    @State private var initialized = false
    @State private var restoring = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                topBar
                GeometryReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            switch step {
                            case 0, 6:
                                bookend(height: proxy.size.height)
                            case 1:
                                interestsStep
                            case 2:
                                intro("Find channels", "Search for channels you already follow and subscribe in one tap.")
                                SetupChannels(selected: $selected)
                            case 3:
                                intro("Pick some artists", "Your music picks start from them. Skip it if you like.")
                                SetupArtists(selection: $artists)
                            case 4:
                                alertsStep
                            default:
                                intro("Import your data", "Bring subscriptions and playlists into Flow. Everything is optional.")
                                SetupImports(imported: $imported)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 8)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .id(step)
                    .transition(.opacity)
                }
                bottomBar
            }
            .frame(maxWidth: 680).frame(maxWidth: .infinity)
            .background { backdrop }
            .background(colors.background.ignoresSafeArea())
            .toggleStyle(FlowSettingSwitch())
            .foregroundStyle(colors.label)
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                guard !initialized else { return }
                initialized = true
                interests = Set(library.data.preferredTopics ?? [])
                personalized = library.data.personalize
                history = library.data.recordHistory
                artists = library.data.favoriteArtists ?? []
                alerts = videoAlerts
                remember = recordQueries
                suggest = suggestQueries
            }
            .sheet(isPresented: $restoring) {
                NavigationStack {
                    LibraryBackupScreen()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { restoring = false }
                            }
                        }
                }
            }
        }
    }

    private var backdrop: some View {
        GeometryReader { proxy in
            let size = min(410, proxy.size.width)
            let near = [8, 8, 9, 6, 10, 4, 12][step]
            let far = [6, 4, 10, 8, 12, 4, 8][step]
            ZStack {
                colors.background
                SetupBadge(petals: near, depth: 0.12)
                    .fill(colors.label.opacity(0.065))
                    .frame(width: size * 0.95, height: size * 0.95)
                    .rotationEffect(.degrees(40)).position(x: proxy.size.width, y: 0)
                SetupBadge(petals: far, depth: 0.12)
                    .fill(colors.label.opacity(0.065))
                    .frame(width: size * 0.7, height: size * 0.7)
                    .rotationEffect(.degrees(-30)).position(x: 0, y: proxy.size.height)
            }.clipped()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var topBar: some View {
        HStack(spacing: 24) {
            if (1...5).contains(step) {
                GeometryReader { proxy in
                    let unit = max(0, (proxy.size.width - 16) / 6.4)
                    HStack(spacing: 4) {
                        ForEach(1...5, id: \.self) { index in
                            Capsule().fill(index <= step ? colors.primary : colors.surfaceHighest)
                                .frame(width: unit * (index == step ? 2.4 : 1))
                        }
                    }
                }
                .frame(height: 6)
                .accessibilityElement().accessibilityLabel("Step \(step) of 5")
            } else { Spacer() }
            if step < 6 {
                Button("Skip") {
                    if step == 0 { dismiss() }
                    else { move(step + 1) }
                }
                .font(.subheadline.weight(.medium))
                .frame(minWidth: 44, minHeight: 44)
                .foregroundColor(colors.primary)
            }
        }
        .padding(.horizontal, 24).frame(minHeight: 60)
    }

    private func bookend(height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            ZStack {
                SetupHero(step: step, width: step == 0 ? 220 : 182, selected: interests.count)
                if step == 0 {
                    satellite("music.note", size: 64, petals: 6).offset(x: -112, y: -96)
                    satellite("play.rectangle", size: 56, petals: 4).offset(x: 116, y: -104)
                    satellite("play.circle", size: 60, petals: 0).offset(x: 118, y: 96)
                }
            }
            .frame(width: 300, height: 300)
            .frame(maxWidth: .infinity).padding(.top, 24)
            .accessibilityHidden(true)
            Spacer(minLength: 4)
            VStack(alignment: .leading, spacing: 10) {
                if step == 0 {
                    HStack(spacing: 8) {
                        Image("FlowLogo").resizable().scaledToFit().frame(width: 26)
                        Text("Flow").font(.headline).foregroundStyle(colors.primary)
                    }.frame(height: 28)
                }
                Text(step == 0 ? "Make Flow yours" : "You’re all set")
                    .font(.largeTitle.weight(.bold))
                Text(step == 0 ? "Videos and music around what you love. Setup takes a minute." :
                        "Your feed is ready. It gets sharper as you watch.")
                    .font(.body).foregroundStyle(colors.subtle)
                if step == 6 {
                    TopicLineLayout {
                        summary("\(interests.count) interests", icon: "heart", page: 1)
                        summary("\(Set((selected + library.data.following).map(\.id)).count) channels", icon: "play.rectangle.on.rectangle", page: 2)
                        if !artists.isEmpty { summary("\(artists.count) artists", icon: "music.note", page: 3) }
                        if !imported.isEmpty { summary("\(imported.count) imports", icon: "tray.and.arrow.down", page: 5) }
                    }.padding(.top, 8)
                }
            }
        }
        .frame(minHeight: max(0, height - 16))
    }

    private func satellite(_ icon: String, size: CGFloat, petals: Int) -> some View {
        SetupBadge(petals: petals)
            .fill(colors.label.opacity(0.13))
            .overlay(Image(systemName: icon).font(.title2))
            .frame(width: size, height: size)
    }

    private func summary(_ label: String, icon: String, page: Int) -> some View {
        Button { move(page) } label: {
            Label(label, systemImage: icon).font(.subheadline)
                .padding(.vertical, 7).padding(.horizontal, 12).background(colors.surfaceHighest, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
    }

    private func intro(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SetupHero(step: step, width: 72, selected: interests.count)
                .accessibilityHidden(true)
            Text(title).font(.title3.bold())
            Text(subtitle).font(.body).foregroundStyle(colors.subtle)
        }
    }

    private var interestsStep: some View {
        LazyVStack(alignment: .leading, spacing: 28) {
            intro("What do you enjoy?", interests.count < 3 ?
                  "Pick at least 3 topics to personalise your feed. \(3 - interests.count) more to go." :
                  "Great selection. Flow can use these topics in YouTube searches for your feed.")
            ForEach(Discovery.topics) { category in
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Image(systemName: topicSymbol(category.name)).foregroundStyle(colors.primary)
                        Text(category.name.uppercased()).tracking(1.0).foregroundStyle(colors.subtle)
                    }
                    .font(.subheadline.weight(.semibold))
                    TopicLineLayout(rowSpacing: 20) {
                        ForEach(category.topics, id: \.self) { name in
                            interest(name)
                        }
                    }
                }
            }
        }
    }

    private func topicSymbol(_ name: String) -> String {
        switch name {
        case "Gaming": return "gamecontroller"
        case "Music": return "music.note"
        case "Technology": return "desktopcomputer"
        case "Entertainment": return "film"
        case "Education": return "graduationcap"
        case "Health & Fitness": return "heart"
        case "Lifestyle": return "sun.max"
        case "Creative": return "paintpalette"
        case "Science & Nature": return "atom"
        default: return "newspaper"
        }
    }

    private func interest(_ name: String) -> some View {
        let chosen = interests.contains(name)
        return Button {
            if chosen { interests.remove(name) }
            else { interests.insert(name) }
        } label: {
            HStack(spacing: 4) {
                if chosen { Image(systemName: "checkmark").font(.caption) }
                Text(name).font(.subheadline.weight(.medium))
            }
            .foregroundColor(chosen ? colors.onPrimary : colors.label)
            .padding(.vertical, 8).padding(.horizontal, 15)
            .background(chosen ? colors.primary : Color.clear, in: Capsule())
            .overlay(Capsule().stroke(chosen ? Color.clear : colors.label.opacity(0.19), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var alertsStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            intro("Never miss an upload", "Get a heads up when your channels post.")
            VStack(spacing: 2) {
                Toggle(isOn: $alerts) {
                    HStack(spacing: 16) {
                        Image(systemName: "bell").font(.title3)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("New video alerts")
                            Text("Show a badge in Flow for new uploads from subscriptions")
                                .font(.subheadline).foregroundStyle(colors.subtle)
                        }
                    }
                }
                .padding(16).background(colors.surfaceHigh)
                DisclosureGroup {
                    privacy
                } label: {
                    Label("History & privacy", systemImage: "hand.raised")
                }
                .padding(16).background(colors.surfaceHigh)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18))
            Text("You can change these any time in Settings.")
                .font(.caption).foregroundStyle(colors.subtle).padding(.horizontal, 16)
        }
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Set how Flow remembers your activity on this device.")
            VStack(spacing: 2) {
                privacyOption("Personalized Home and Music", $personalized)
                privacyOption("Watch history and resume", $history)
                privacyOption("Remember searches", $remember)
                privacyOption("YouTube suggestions", $suggest)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22))
            Text("Flow ranks recommendations on this device. YouTube receives searches, selected topics and requests for feeds and playback. Suggestions send partial searches as you type.")
                .font(.subheadline).foregroundStyle(colors.subtle)
            Link("YouTube Terms of Service", destination: URL(string: "https://www.youtube.com/t/terms")!)
            Link("Google Privacy Policy", destination: URL(string: "https://policies.google.com/privacy")!)
        }
    }

    private func privacyOption(_ name: String, _ setting: Binding<Bool>) -> some View {
        Toggle(name, isOn: setting).padding(16).background(colors.surface)
    }

    private var bottomBar: some View {
        let remaining = max(0, 3 - interests.count)
        let mustChoose = step == 1 && remaining > 0
        let title = step == 0 ? "Get started" : (step == 6 ? "Start watching" : "Continue")
        return HStack(spacing: 14) {
            if step == 0 {
                Button("Restore a backup") { restoring = true }
                    .font(.subheadline.weight(.medium)).foregroundColor(colors.primary)
            } else {
                Button { move(step - 1) } label: {
                    Image(systemName: "arrow.left").font(.title3)
                        .frame(width: 56, height: 56).background(colors.surfaceHighest, in: Circle())
                }
                .accessibilityLabel("Back")
            }
            Button {
                if step == 6 { finish() }
                else { move(step + 1) }
            } label: {
                HStack(spacing: 9) {
                    if step == 6 { Image(systemName: "play.fill") }
                    Text(mustChoose ? "Pick \(remaining) more" : title)
                    if step != 6 && !mustChoose { Image(systemName: "arrow.right") }
                }
                .font(.body.weight(.semibold))
                .foregroundColor(mustChoose ? colors.subtle.opacity(0.5) : colors.onPrimary)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(mustChoose ? colors.surface : colors.primary, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(mustChoose)
        }
        .padding(20)
    }

    private func move(_ next: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { step = next }
    }

    private func finish() {
        var data = library.data
        let preferred = interests.sorted()
        if !interests.isEmpty || data.preferredTopics != nil { data.preferredTopics = preferred }
        let keys = Set(interests.map { $0.lowercased() })
        data.blockedTopics?.removeAll { keys.contains($0.lowercased()) }
        data.favoriteArtists = artists
        data.personalize = personalized
        data.recordHistory = history
        var known = Set(data.following.map(\.id))
        data.following += selected.filter { known.insert($0.id).inserted }
        library.data = data
        library.flush()
        videoAlerts = alerts
        recordQueries = remember
        suggestQueries = suggest
        // RootView refreshes once after dismissal, including a skipped setup.
        dismiss()
    }
}

private struct SetupChannels: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    @Binding var selected: [Channel]
    @State private var text = ""
    @State private var query = ""
    @State private var channels: [Channel] = []
    @State private var showSuggestions = false
    @State private var avatars: [String: URL] = [:]
    @State private var loading = false
    @State private var failed = false
    @FocusState private var editing: Bool

    private var visible: [Channel] {
        if !query.isEmpty { return channels }
        var ids = Set<String>()
        return (selected + (showSuggestions ? Catalog.starter : [])).filter { ids.insert($0.id).inserted }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(colors.subtle)
                TextField("Search channels…", text: $text)
                    .focused($editing).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .submitLabel(.search).onSubmit(submit)
                if !text.isEmpty {
                    Button { text = ""; query = "" } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Clear")
                    Button(action: submit) { Image(systemName: "arrow.right.circle.fill").font(.title2) }
                        .accessibilityLabel("Search")
                }
            }
            .padding(.horizontal, 18).frame(minHeight: 44).background(colors.surfaceHigh, in: Capsule())
            if loading { ProgressView("Searching YouTube…") }
            else if failed { Text("Couldn’t load channels. Try searching again.").foregroundStyle(colors.subtle) }
            else if visible.isEmpty && query.isEmpty {
                VStack(spacing: 12) {
                    Text("Type a channel name to search").font(.subheadline).foregroundStyle(colors.subtle)
                    Button("Show suggested channels") { showSuggestions = true }
                        .font(.subheadline.weight(.medium))
                }
                .frame(maxWidth: .infinity).padding(24)
            }
            else if visible.isEmpty { Text("No channels found for “\(query)”").foregroundStyle(colors.subtle) }
            else {
                Text(query.isEmpty ? "Suggested channels" : "Channels from video results")
                    .font(.subheadline.weight(.medium))
                ForEach(visible) { item in channelRow(item) }
            }
        }
        .task(id: query) { await search() }
        .onChange(of: text) { value in if value.isEmpty { query = "" } }
    }

    private func submit() {
        editing = false
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if term == query && failed { Task { await search() } }
        else { query = term }
    }

    private func channelRow(_ channel: Channel) -> some View {
        let subscribed = library.follows(channel)
        let picked = subscribed || selected.contains { $0.id == channel.id }
        return HStack(spacing: 12) {
            ChannelPortrait(name: channel.name, url: avatars[channel.id], size: 44)
            Text(channel.name).font(.body.weight(.medium)).lineLimit(2)
            Spacer(minLength: 0)
            Button {
                if picked { selected.removeAll { $0.id == channel.id } }
                else { selected.append(channel) }
            } label: {
                Text(picked ? "Subscribed" : "Subscribe").font(.subheadline.weight(.semibold))
                    .foregroundColor(picked ? colors.label : colors.onPrimary)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(picked ? colors.surface : colors.primary, in: Capsule())
            }
            .buttonStyle(.plain).disabled(subscribed)
        }
        .padding(.vertical, 4)
    }

    @MainActor private func search() async {
        let term = query
        failed = false
        loading = !term.isEmpty
        guard !term.isEmpty else { return }
        do {
            let page = try await YouTubeCatalog.search(term, params: FlowSearchPolicy.params(content: "VIDEOS"))
            guard !Task.isCancelled, query == term else { return }
            var ids = Set<String>()
            var matches: [Channel] = []
            for video in page.videos {
                guard let id = video.channelID, ids.insert(id).inserted else { continue }
                matches.append(Channel(id: id, name: video.channel))
                if let url = video.avatarURL { avatars[id] = url }
            }
            channels = matches
            loading = false
        } catch {
            guard !Task.isCancelled, query == term else { return }
            failed = true
            loading = false
        }
    }
}

private struct SetupHero: View {
    @Environment(\.flowColors) private var colors
    let step: Int
    let width: CGFloat
    let selected: Int

    var body: some View {
        let icon = ["", "square.grid.2x2", "play.rectangle.on.rectangle", "music.note.list", "bell.badge", "tray.and.arrow.down", "checkmark"][step]
        let petals = [10, 4 + min(selected, 3), 9, 6, 8, 4, 12][step]
        ZStack {
            SetupBadge(petals: petals, depth: step == 0 || step == 1 ? 0.12 : 0.05)
                .fill(colors.primaryContainer).rotationEffect(.degrees(step == 1 ? 45 : -90))
            if step == 0 {
                Image("FlowLogo").resizable().scaledToFit().frame(width: width * 0.46)
            } else {
                Image(systemName: icon).font(.system(size: width * 0.4, weight: .medium))
                    .foregroundStyle(colors.label)
            }
        }
        .frame(width: width, height: width)
        .accessibilityHidden(true)
    }
}

// Radial, rounded approximations of Flow's Material soft burst and cookie shapes.
struct SetupBadge: Shape {
    let petals: Int
    var depth: CGFloat = 0.07
    func path(in rect: CGRect) -> Path {
        if petals == 0 { return Path(ellipseIn: rect) }
        var path = Path()
        let radius = min(rect.width, rect.height) / 2
        for sample in 0...240 {
            let angle = Double(sample) / 240 * .pi * 2
            let distance = radius * (1 - depth + depth * CGFloat(cos(Double(petals) * angle)))
            let point = CGPoint(x: rect.midX + distance * CGFloat(cos(angle)), y: rect.midY + distance * CGFloat(sin(angle)))
            if sample == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}
