// SPDX-License-Identifier: GPL-3.0-only
// Adapted from Flow's PersonaEntryCard, TasteComponents and TasteSections.
// Persona copy and emblems from NeuroModels.kt and Android's strings.xml.
import SwiftUI

private struct Persona {
    let emblem: String
    let title: String
    let description: String

    init(_ name: String) {
        switch name {
        case "INITIATE": (emblem, title, description) = ("🌱", "The Initiate", "Just getting started. Your profile is still forming.")
        case "AUDIOPHILE": (emblem, title, description) = ("🎧", "The Audiophile", "You use Flow mostly for Music. The vibe is everything.")
        case "LIVEWIRE": (emblem, title, description) = ("🔴", "The Livewire", "You love the raw energy of Livestreams and premieres.")
        case "NIGHT_OWL": (emblem, title, description) = ("🦉", "The Night Owl", "You thrive in the dark. Most watching happens after midnight.")
        case "BINGER": (emblem, title, description) = ("🍿", "The Binger", "Once you start, you can’t stop. Massive content waves.")
        case "SCHOLAR": (emblem, title, description) = ("🎓", "The Scholar", "High-complexity content. Here to grow, not just be entertained.")
        case "DEEP_DIVER": (emblem, title, description) = ("🤿", "The Deep Diver", "Long-form video essays and documentaries are your world.")
        case "SKIMMER": (emblem, title, description) = ("⚡", "The Skimmer", "Fast-paced, short content. Dopamine on demand.")
        case "SPECIALIST": (emblem, title, description) = ("🎯", "The Specialist", "Laser-focused on a few niches. You know what you like.")
        case "EXPLORER": (emblem, title, description) = ("🧭", "The Explorer", "Chaotic and beautiful. A bit of everything.")
        default: (emblem, title, description) = ("🌱", "Your profile", "See how Flow sees you")
        }
    }
}

struct TasteOverview: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    static let engine = FlowRanker()
    let compact: Bool
    var taste: FlowTaste?
    @State private var preview: FlowTaste?

    var body: some View {
        let profile = taste ?? preview
        let persona = Persona(profile?.persona ?? "")
        VStack(spacing: 18) {
            HStack(spacing: 16) {
                ZStack {
                    SetupBadge(petals: 8).fill(colors.primaryContainer)
                    Text(persona.emblem).font(.title3)
                }
                .frame(width: compact ? 56 : 68, height: compact ? 56 : 68)
                VStack(alignment: .leading, spacing: 4) {
                    if compact { Text("Your taste").font(.subheadline.weight(.medium)).foregroundStyle(colors.primary) }
                    Text(persona.title).font(compact ? .headline : .title2)
                    Text(persona.description).font(.subheadline).foregroundStyle(colors.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if compact { Image(systemName: "chevron.right").foregroundStyle(colors.subtle) }
            }
            if !compact, let profile {
                TasteMeter(name: "Profile maturity", value: profile.maturity)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(16).background(colors.surfaceHigh, in: RoundedRectangle(cornerRadius: 26))
        .task {
            if compact { preview = await Self.engine.taste(library.data) }
        }
    }
}

private struct TasteMeter: View {
    let name: String
    let value: Double
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(name)
                Spacer()
                Text(value.formatted(.percent.precision(.fractionLength(0)))).foregroundStyle(.secondary)
            }
            ProgressView(value: min(1, max(0, value)))
        }
    }
}

struct TasteScreen: View {
    @EnvironmentObject private var library: Library
    @Environment(\.flowColors) private var colors
    @State private var taste: FlowTaste?
    @State private var reset = false
    @State private var clearSeen = false
    private let names = ["Pacing", "Complexity", "Duration preference", "Live affinity", "Topic breadth"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TasteOverview(compact: false, taste: taste)
                Toggle("Personalized Home and Music", isOn: $library.data.personalize)
                    .padding(16).background(colors.surface, in: RoundedRectangle(cornerRadius: 20))
                if let taste, taste.profile.count == 5, taste.now.count == 5 {
                    Text("Taste shape").font(.headline).padding(.horizontal, 16)
                    chart(taste)
                }
                feedback
            }
            .padding(16)
        }
        .background(colors.background)
        .navigationTitle("Your taste").navigationBarTitleDisplayMode(.inline)
        .task { await update() }
    }

    private func update() async {
        taste = await TasteOverview.engine.taste(library.data)
    }

    private func chart(_ taste: FlowTaste) -> some View {
        VStack(spacing: 2) {
            VStack(spacing: 12) {
                ZStack {
                    ForEach(1...4, id: \.self) { ring in
                        TasteShape(values: Array(repeating: Double(ring) / 4, count: 5))
                            .stroke(colors.label.opacity(0.15), lineWidth: 1)
                    }
                    TasteShape(values: taste.now).fill(colors.subtle.opacity(0.25))
                    TasteShape(values: taste.now).stroke(colors.subtle, lineWidth: 1.5)
                    TasteShape(values: taste.profile).fill(colors.primary.opacity(0.18))
                    TasteShape(values: taste.profile).stroke(colors.primary, lineWidth: 2)
                }
                .aspectRatio(1, contentMode: .fit).frame(maxWidth: 280).accessibilityHidden(true)
                HStack(spacing: 18) {
                    Label("Profile", systemImage: "circle.fill").foregroundStyle(colors.primary)
                    Label("Now", systemImage: "circle.fill").foregroundStyle(colors.subtle)
                }.font(.caption)
                Text("Your profile against what you watch at this time of day")
                    .font(.caption).foregroundStyle(colors.subtle).multilineTextAlignment(.center)
            }
            .padding(16).frame(maxWidth: .infinity).background(colors.surface)
            ForEach(names.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: 7) {
                    TasteMeter(name: names[index], value: taste.profile[index])
                    Text("Now \(taste.now[index].formatted(.percent.precision(.fractionLength(0))))")
                        .font(.subheadline).foregroundStyle(colors.subtle)
                }
                .padding(16).background(colors.surface)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }

    private var feedback: some View {
        VStack(alignment: .leading, spacing: 18) {
            NavigationLink { TopicPreferencesScreen() } label: {
                Label("Interests & blocked topics", systemImage: "line.3.horizontal.decrease")
            }
            NavigationLink { FavouriteArtistsScreen() } label: {
                Label("Favorite artists", systemImage: "music.mic")
            }
            NavigationLink { HiddenContentScreen() } label: {
                Label("Hidden content", systemImage: "eye.slash")
            }
            Divider()
            Button("Clear recommendation impressions") { clearSeen = true }
                .confirmationDialog("Allow previously shown recommendations to appear again?", isPresented: $clearSeen, titleVisibility: .visible) {
                    Button("Clear impressions", role: .destructive) {
                        library.data.clearImpressions()
                        library.scheduleRanking()
                    }
                }
            Button("Reset recommendation feedback", role: .destructive) { reset = true }
                .confirmationDialog("Clear topic choices, hidden content, likes, dislikes and impressions?", isPresented: $reset, titleVisibility: .visible) {
                    Button("Reset feedback", role: .destructive) {
                        library.data.clearRecommendationFeedback()
                        library.scheduleRanking()
                        Task { await update() }
                    }
                }
            Text("Resetting feedback keeps your watch history, subscriptions and saved videos.")
                .font(.caption).foregroundStyle(colors.subtle)
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.surface, in: RoundedRectangle(cornerRadius: 24))
    }
}

private struct TasteShape: Shape {
    let values: [Double]
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let radius = min(rect.width, rect.height) * 0.46
        for (index, value) in values.enumerated() {
            let angle = Double(index) * .pi * 2 / Double(values.count) - .pi / 2
            let distance = radius * CGFloat(min(max(value, 0), 1))
            let point = CGPoint(x: rect.midX + CGFloat(cos(angle)) * distance, y: rect.midY + CGFloat(sin(angle)) * distance)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}

private struct HiddenContentScreen: View {
    @EnvironmentObject private var library: Library
    var body: some View {
        let channels = library.data.blockedChannels ?? []
        let hidden = library.data.dismissedVideos ?? []
        let repetitive = library.data.repetitiveVideos ?? []
        let disliked = library.data.dislikedVideos ?? []
        List {
            if channels.isEmpty && hidden.isEmpty && repetitive.isEmpty && disliked.isEmpty {
                Text("No hidden videos or channels").foregroundStyle(.secondary)
            }
            if !channels.isEmpty {
                Section("Channels") {
                    ForEach(channels) { channel in
                        HStack {
                            Text(channel.name)
                            Spacer()
                            Button("Unblock") { library.data.unblockRecommendations(channel) }
                        }
                    }
                }
            }
            if !hidden.isEmpty {
                videos(hidden, title: "Not interested") { library.data.restoreRecommendation($0) }
            }
            if !repetitive.isEmpty {
                videos(repetitive, title: "Repetitive") { video in
                    library.data.repetitiveVideos?.removeAll { $0.id == video.id }
                    library.data.repetitiveAt?.removeValue(forKey: video.id)
                }
            }
            if !disliked.isEmpty {
                videos(disliked, title: "Disliked") { library.data.toggleDislike($0) }
            }
        }
        .navigationTitle("Hidden content")
    }

    private func videos(_ items: [Video], title: String, restore: @escaping (Video) -> Void) -> some View {
        Section(title) {
            ForEach(items) { video in
                HStack {
                    Text(video.title).lineLimit(2)
                    Spacer()
                    Button("Restore") { restore(video) }
                }
            }
        }
    }
}
