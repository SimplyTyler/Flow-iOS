import SwiftUI
import WebKit

enum SponsorOptions {
    static let key = "sponsorActions"
    static var stored: [String: String] {
        UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
    }
    static let labels = [
        "sponsor": "Sponsor", "intro": "Intro", "outro": "Outro",
        "selfpromo": "Self-promotion", "interaction": "Interaction",
        "music_offtopic": "Non-music", "filler": "Filler",
        "preview": "Preview", "hook": "Hook"
    ]
}

struct SponsorSettings: View {
    @State private var actions = SponsorOptions.stored

    var body: some View {
        Form {
            if let catalog = Community.catalog {
                Section {
                    ForEach(catalog.categories.filter { SponsorOptions.labels[$0] != nil }, id: \.self) { key in
                        Picker(SponsorOptions.labels[key] ?? key, selection: selection(key)) {
                            Text(catalog.defaults[key] == "SKIP" ? "Default (skip)" : "Default (ignore)").tag("")
                            Text("Skip").tag("SKIP")
                            Text("Skip once").tag("SKIP_ONCE")
                            Text("Show button").tag("SKIP_BUTTON")
                            Text("Mute").tag("MUTE")
                            Text("Off").tag("DISABLED")
                        }
                    }
                } footer: {
                    Text("Uses Flow’s category defaults. Segments submitted as mute stay muted when the category is set to skip. Manual buttons appear below the video.")
                }
                Button("Restore defaults") {
                    actions = [:]
                    UserDefaults.standard.removeObject(forKey: SponsorOptions.key)
                }
                .disabled(actions.isEmpty)
            } else {
                Text("SponsorBlock settings are unavailable in this build.")
            }
        }
        .navigationTitle("SponsorBlock")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func selection(_ key: String) -> Binding<String> {
        Binding(get: { actions[key] ?? "" }, set: { value in
            actions[key] = value.isEmpty ? nil : value
            UserDefaults.standard.set(actions, forKey: SponsorOptions.key)
        })
    }
}

@MainActor
final class SponsorControls: ObservableObject {
    @Published private(set) var offer: Community.Manual?
    private weak var view: WKWebView?

    func update(_ manual: Community.Manual?, in webView: WKWebView) {
        view = webView
        if offer != manual { offer = manual }
    }

    func skip() {
        guard let offer, offer.target.isFinite, offer.target > 0 else { return }
        view?.evaluateJavaScript("skipManually(\(offer.target))", completionHandler: nil)
        self.offer = nil
    }
}
