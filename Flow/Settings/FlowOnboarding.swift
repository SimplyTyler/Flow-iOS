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
                            case 0, 4:
                                bookend(height: proxy.size.height)
                            case 1:
                                interestsStep
                            case 2:
                                intro("Find channels", "Search for channels you already follow and subscribe in one tap.")
                                SetupChannels(selected: $selected)
                            default:
                                privacy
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
            .background(colors.background.ignoresSafeArea())
            .foregroundStyle(colors.label)
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                guard !initialized else { return }
                initialized = true
                interests = Set(library.data.preferredTopics ?? [])
                personalized = library.data.personalize
                history = library.data.recordHistory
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

    private var topBar: some View {
        HStack(spacing: 22) {
            if (1...3).contains(step) {
                HStack(spacing: 5) {
                    ForEach(1...3, id: \.self) { index in
                        Capsule().fill(index <= step ? colors.primary : colors.surface)
                        if index == step { Capsule().fill(colors.primary).padding(.leading, -8) }
                    }
                }
                .frame(height: 5).accessibilityElement().accessibilityLabel("Step \(step) of 3")
            } else { Spacer() }
            if step < 4 {
                Button("Skip") {
                    if step == 0 { dismiss() }
                    else { move(step + 1) }
                }
                .font(.subheadline.weight(.medium))
                .frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 24).frame(minHeight: 48)
    }

    private func bookend(height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            ZStack {
                SetupHero(step: step, width: 220, selected: interests.count)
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
                    .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                Text(step == 0 ? "Videos and music around what you love. Setup takes a minute." :
                        "Your feed is ready. You can change these choices in Settings.")
                    .font(.body).foregroundStyle(colors.subtle)
                if step == 4 {
                    TopicLineLayout {
                        summary("\(interests.count) interests", icon: "heart", page: 1)
                        summary("\(selected.count + library.data.following.count) channels", icon: "play.rectangle.on.rectangle", page: 2)
                        summary("Privacy", icon: "hand.raised", page: 3)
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
                .padding(.vertical, 10).padding(.horizontal, 14).background(colors.surface, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func intro(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SetupHero(step: step, width: 72, selected: interests.count)
                .accessibilityHidden(true)
            Text(title).font(.title.bold())
            Text(subtitle).font(.body).foregroundStyle(colors.subtle)
        }
    }

    private var interestsStep: some View {
        LazyVStack(alignment: .leading, spacing: 24) {
            intro("What do you enjoy?", interests.count < 3 ?
                  "Pick a few topics to personalize Home. Selected topics can be sent to YouTube to find videos." :
                  "Great selection. You can always update this later in Settings.")
            ForEach(Discovery.topics) { category in
                VStack(alignment: .leading, spacing: 12) {
                    Text(category.name).font(.headline)
                    TopicLineLayout {
                        ForEach(category.topics, id: \.self) { name in
                            interest(name)
                        }
                    }
                }
            }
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
            .padding(.vertical, 10).padding(.horizontal, 14)
            .background(chosen ? colors.primary : colors.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var privacy: some View {
        VStack(alignment: .leading, spacing: 20) {
            intro("History & privacy", "Set how Flow remembers your activity on this device.")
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
        HStack(spacing: 14) {
            if step == 0 {
                Button("Restore a backup") { restoring = true }
                    .font(.subheadline.weight(.medium))
            } else {
                Button { move(step - 1) } label: {
                    Image(systemName: "arrow.left").font(.title3)
                        .frame(width: 54, height: 54).background(colors.surface, in: Circle())
                }
                .accessibilityLabel("Back")
            }
            Button {
                if step == 4 { finish() }
                else { move(step + 1) }
            } label: {
                HStack(spacing: 9) {
                    if step == 4 { Image(systemName: "play.fill") }
                    Text(step == 0 ? "Get started" : (step == 4 ? "Start watching" : "Continue"))
                    if step != 4 { Image(systemName: "arrow.right") }
                }
                .font(.body.weight(.semibold)).foregroundColor(colors.onPrimary)
                .frame(maxWidth: .infinity, minHeight: 54)
                .background(colors.primary, in: Capsule())
            }
            .buttonStyle(.plain)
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
        data.personalize = personalized
        data.recordHistory = history
        var known = Set(data.following.map(\.id))
        data.following += selected.filter { known.insert($0.id).inserted }
        library.data = data
        library.flush()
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
    @State private var avatars: [String: URL] = [:]
    @State private var loading = false
    @State private var failed = false
    @FocusState private var editing: Bool

    private var visible: [Channel] {
        if !query.isEmpty { return channels }
        var ids = Set<String>()
        return (selected + Catalog.starter).filter { ids.insert($0.id).inserted }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(colors.subtle)
                TextField("Search channels", text: $text)
                    .focused($editing).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .submitLabel(.search).onSubmit(submit)
                if !text.isEmpty {
                    Button { text = ""; query = "" } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Clear")
                    Button(action: submit) { Image(systemName: "arrow.right.circle.fill").font(.title2) }
                        .accessibilityLabel("Search")
                }
            }
            .padding(.horizontal, 18).frame(minHeight: 52).background(colors.surface, in: Capsule())
            if loading { ProgressView("Searching YouTube…") }
            else if failed { Text("Couldn’t load channels. Try searching again.").foregroundStyle(colors.subtle) }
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
        let icon = ["", "square.grid.2x2", "play.rectangle.on.rectangle", "hand.raised", "checkmark"][step]
        let petals = [18, 4 + min(selected, 3), 9, 6, 12][step]
        ZStack {
            SetupBadge(petals: petals).fill(colors.primary.opacity(0.19))
            if step == 0 {
                Image("FlowLogo").resizable().scaledToFit().frame(width: width * 0.46)
            } else {
                Image(systemName: icon).font(.system(size: width * 0.42, weight: .medium))
                    .foregroundStyle(colors.primary)
            }
        }
        .frame(width: width, height: width)
        .accessibilityHidden(true)
    }
}

// Radial, rounded approximations of Flow's Material soft burst and cookie shapes.
private struct SetupBadge: Shape {
    let petals: Int
    func path(in rect: CGRect) -> Path {
        if petals == 0 { return Path(ellipseIn: rect) }
        var path = Path()
        let radius = min(rect.width, rect.height) / 2
        for sample in 0...240 {
            let angle = Double(sample) / 240 * .pi * 2
            let distance = radius * (0.93 + 0.07 * CGFloat(cos(Double(petals) * angle)))
            let point = CGPoint(x: rect.midX + distance * CGFloat(cos(angle)), y: rect.midY + distance * CGFloat(sin(angle)))
            if sample == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}
