import Foundation

// swiftc -swift-version 5 Flow/Core/*.swift Tests/PlaylistTests.swift -o /tmp/PlaylistTests && /tmp/PlaylistTests
@main
enum PlaylistTests {
    static func main() throws {
        let first = Video(id: "abc-123_456", title: "First", channel: "A")
        let second = Video(id: "xyz-123_456", title: "Second", channel: "B")
        let other = Video(id: "qrs-123_456", title: "Other", channel: "C")
        var state = CollectionState()
        let previous = try JSONEncoder().encode(state)
        state = try JSONDecoder().decode(CollectionState.self, from: previous)
        precondition(state.playlists == nil)

        let list = LocalPlaylist(name: "Live")
        state.addPlaylist(list)
        state.editPlaylist(list.id) {
            $0.toggle(first)
            $0.toggle(second)
            $0.toggle(Video(id: first.id, title: "Renamed", channel: "A"))
            $0.toggle(first)
        }
        let stored = try JSONEncoder().encode(state)
        let restored = try JSONDecoder().decode(CollectionState.self, from: stored)
        guard let loaded = restored.playlists?.first else { fatalError("Missing saved playlist") }
        precondition(loaded.id == list.id && loaded.videos == [second, first])
        precondition(loaded.remainingQueue([first, other, second]) == [first, other])

        func preview(_ json: String) throws -> LibraryImport {
            try LibraryFile.decode(Data(json.utf8)).preview(in: state)
        }
        state.saved = [first]
        let videos = #"[{"id":"abc-123_456","title":"First","channel":"A"},{"id":"xyz-123_456","title":"Second","channel":"B"}]"#
        guard case .saved(let added) = try preview(#"{"name":"Later","kind":"watch_later","videos":\#(videos)}"#)
        else { fatalError("Expected a Watch later merge") }
        precondition(added == [second])
        guard case .playlist(let imported) = try preview(#"{"name":"","isMusic":true,"videos":\#(videos)}"#)
        else { fatalError("Expected a regular playlist") }
        precondition(imported.isMusic && !imported.name.isEmpty && imported.videos == [first, second])
        state.following = [Channel(id: "UC1111111111111111111111", name: "Known")]
        let subscriptions = #"{"skipped":1,"channels":[{"id":"UC1111111111111111111111","name":"Known"},{"id":"UC2222222222222222222222","name":"New"}]}"#
        guard case .subscriptions(let channels, let skipped) = try preview(subscriptions)
        else { fatalError("Expected subscriptions") }
        precondition(skipped == 1 && channels.map(\.name) == ["New"])
        state.following += channels
        for bad in [subscriptions, #"{"error":"version"}"#, #"{"error":"invalid"}"#, #"{"name":"Empty","videos":[]}"#] {
            precondition((try? preview(bad)) == nil)
        }
        print("Flow playlist tests passed.")
    }
}
