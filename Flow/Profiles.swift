// SPDX-License-Identifier: GPL-3.0-only
// Local profile selection follows ProfileRegistry's default profile, 20-profile
// limit and color seeds. Every profile uses a distinct, file-protected library.
import SwiftUI

private struct Viewer: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var color: Int
    static let first = Viewer(id: "default", name: "Default", color: 5)
    static let palette = [0x3B6FD8, 0x00897B, 0x43A047, 0xF2A900, 0xEF6C00, 0xD93F3F, 0xD6457F, 0x7E57C2]
    static func read(_ data: Data) -> [Viewer] {
        (try? JSONDecoder().decode([Viewer].self, from: data)) ?? [.first]
    }
    var tint: Color {
        let rgb = Self.palette[Self.palette.indices.contains(color) ? color : 5]
        return Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
    var avatar: some View {
        Text(String(name.prefix(1)).uppercased()).font(.subheadline.weight(.medium))
            .foregroundColor(.white).frame(width: 32, height: 32).background(tint.opacity(0.48), in: Circle())
    }
}

struct ProfileButton: View {
    @EnvironmentObject private var library: Library
    @AppStorage("localProfiles") private var data = Data()
    @State private var presented = false

    var body: some View {
        let profile = Viewer.read(data).first { $0.id == library.profileID } ?? Viewer.first
        Button { presented = true } label: { profile.avatar.frame(width: 44, height: 44) }
            .accessibilityLabel("Profiles, \(profile.name)")
            .sheet(isPresented: $presented) {
                NavigationStack {
                    FlowProfiles()
                        .toolbar { Button("Done") { presented = false } }
                }.presentationDetents([.medium, .large])
            }
    }
}

struct FlowProfiles: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var playback: NativePlayback
    @AppStorage("localProfiles") private var data = Data()
    @AppStorage("activeProfileID") private var selected = "default"
    @State private var editing: Viewer?
    @State private var name = ""
    @State private var tint = 5
    @State private var dialog = false

    private var profiles: [Viewer] { Viewer.read(data) }

    private func present(_ viewer: Viewer?) {
        editing = viewer
        name = viewer?.name ?? ""
        tint = viewer?.color ?? profiles.count % Viewer.palette.count
        dialog = true
    }

    private func switchTo(_ viewer: Viewer) {
        guard viewer.id != library.profileID else { return }
        library.flush()
        playback.stop()
        selected = viewer.id
    }

    private func save() {
        var list = profiles
        let viewer = Viewer(id: editing?.id ?? UUID().uuidString,
                            name: String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)), color: tint)
        if let index = list.firstIndex(where: { $0.id == viewer.id }) { list[index] = viewer }
        else if list.count < 20 { list.append(viewer) }
        guard let bytes = try? JSONEncoder().encode(list) else { return }
        data = bytes
        dialog = false
    }

    var body: some View {
        List {
            Section {
                ForEach(profiles) { profile in
                    HStack {
                        Button { switchTo(profile) } label: {
                            HStack(spacing: 13) {
                                profile.avatar
                                Text(profile.name).foregroundColor(.primary)
                                Spacer()
                                if profile.id == selected { Image(systemName: "checkmark") }
                            }.contentShape(Rectangle())
                        }
                        Button { present(profile) } label: {
                            Image(systemName: "pencil").frame(width: 40, height: 40)
                        }.accessibilityLabel("Edit \(profile.name)")
                    }.buttonStyle(.borderless)
                }
                Button { present(nil) } label: { Label("Add profile", systemImage: "plus") }
                    .disabled(profiles.count >= 20)
            } footer: {
                Text("Each profile has its own watch history, searches, subscriptions, playlists and recommendations. Settings and media files are shared on this device.")
            }
        }
        .navigationTitle("Profiles").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $dialog) {
            NavigationStack {
                Form {
                    TextField("Name", text: $name)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 52))]) {
                        ForEach(Viewer.palette.indices, id: \.self) { index in
                            let item = Viewer(id: "", name: name, color: index)
                            Button { tint = index } label: {
                                Circle().fill(item.tint).frame(width: 44, height: 44)
                                    .overlay { if tint == index { Image(systemName: "checkmark").foregroundStyle(.white) } }
                            }.buttonStyle(.plain).accessibilityLabel("Color \(index + 1)")
                        }
                    }
                }
                .navigationTitle(editing == nil ? "Add profile" : "Edit profile")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dialog = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }
}
