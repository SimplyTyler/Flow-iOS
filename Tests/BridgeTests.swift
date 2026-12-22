import Foundation

@main
enum BridgeTests {
    static func main() throws {
        let url = URL(fileURLWithPath: "Flow/AndroidFlow.txt")
        guard let runtime = AndroidFlow(resource: url) else { fatalError("Failed to load Kotlin in JavaScriptCore") }
        let sample = [Video(id: "12345678901", title: "Planets of the solar system", channel: "NASA")]
        struct Batch: Encodable {
            let candidates: [Video]
            let following: [String] = []
            let saved: [Video] = []
            let history: [Video] = []
            let now = Date().timeIntervalSince1970
            let hour = 12
        }
        for name in ["flowNeuro", "flowMusic"] {
            let bytes = runtime.invoke(name, input: Batch(candidates: sample))!
            let ids = try JSONDecoder().decode([String].self, from: bytes)
            precondition(ids == sample.map(\.id))
        }
        let tasteData = runtime.invoke("flowTaste", input: Batch(candidates: []))!
        let taste = try JSONDecoder().decode(FlowTaste.self, from: tasteData)
        precondition(taste.persona == "INITIATE" && taste.maturity == 0)
        precondition(taste.profile.count == 5 && taste.now.count == 5)
        let card = sample[0]
        let sighting = FeedImpression(id: card.id, source: "discovery", lastShown: 10, showCount: 1)
        struct Dwell: Encodable {
            let id: String
            let previous: FeedImpression
            let now: Double
        }
        for (time, expected) in [(1809.0, 0), (1810.0, 2)] {
            let payload = Dwell(id: card.id, previous: sighting, now: time)
            let count = try JSONDecoder().decode(Int.self, from: runtime.invoke("flowImpression", input: payload)!)
            precondition(count == expected)
        }
        var library = CollectionState()
        library.toggleLike(card)
        library.toggleDislike(card)
        precondition(library.likedVideos?.isEmpty == true && !library.allowsRecommendation(card))
        library.toggleDislike(card)
        library.dismissRecommendation(card)
        library.impressions = [card.id: sighting]
        let restored = try JSONDecoder().decode(CollectionState.self, from: JSONEncoder().encode(library))
        precondition(!restored.allowsRecommendation(card) && restored.impressions?[card.id]?.showCount == 1)
        library.restoreRecommendation(card)
        precondition(library.allowsRecommendation(card))
        library.blockRecommendations(from: card)
        precondition(!library.allowsRecommendation(Video(id: "abcdefg1234", title: "Orbit", channel: " nasa ")))
        library.clearRecommendationFeedback()
        precondition(library.impressions == nil && library.allowsRecommendation(card))
        for (name, count) in [("flowThemes", 26), ("flowTopics", 10)] {
            let bytes = runtime.invoke(name, input: "")!
            let values = try JSONSerialization.jsonObject(with: bytes) as? [Any]
            precondition(values?.count == count)
        }
        let options = runtime.invoke("flowSegments", input: [String: String]())!
        let reels = [["id": "a", "channelID": "1"], ["id": "b", "channelID": "1"],
                     ["id": "c", "channelID": "1"], ["id": "d", "channelID": "2"]]
        let order = runtime.invoke("flowShorts", input: ["items": reels])!
        let ordered = try JSONDecoder().decode([String].self, from: order)
        precondition(ordered == ["a", "b", "d", "c"])
        struct Playback: Encodable {
            let action: String
            var position: Double?
            var duration: Double?
            var audio: Bool?
            var enabled: Bool?
            var active: Bool?
            var count: Int?
            var current: Int?
        }
        let resume = Playback(action: "start", position: 23.75, duration: 900, audio: true)
        let start = try JSONDecoder().decode(Double.self, from: runtime.invoke("flowPlayback", input: resume)!)
        precondition(start == 23.75)
        let background = Playback(action: "background", enabled: true, active: true)
        let keep = try JSONDecoder().decode(Bool.self, from: runtime.invoke("flowPlayback", input: background)!)
        precondition(keep)
        let shuffle = Playback(action: "shuffle", count: 4, current: 2)
        let queue = try JSONDecoder().decode([Int].self, from: runtime.invoke("flowPlayback", input: shuffle)!)
        precondition(queue.first == 2 && queue.sorted() == [0, 1, 2, 3])
        try playbackPolicies(runtime)
        let live = runtime.invoke("flowSearch", input: ["action": "params", "content": "LIVE"])!
        let token = try JSONDecoder().decode(String.self, from: live)
        precondition(token == "EgQQAUAB")
        struct Search: Encodable {
            let action: String
            let query: String
            var history: [String]?
            var items: [String]?
        }
        let recent = Search(action: "recent", query: "News", history: ["World News", "News live", "Music"])
        let queries = try JSONDecoder().decode([String].self, from: runtime.invoke("flowSearch", input: recent)!)
        precondition(queries == ["News live", "World News"])
        let local = Search(action: "local", query: "tram cafe", items: ["Café on the tram", "Café"])
        let matches = try JSONDecoder().decode([Int].self, from: runtime.invoke("flowSearch", input: local)!)
        precondition(matches == [0])
        let categories = try JSONSerialization.jsonObject(with: options) as? [String: Any]
        precondition(categories?["categories"] != nil)
        let branded = runtime.invoke("flowBranding", input: [
            "videoID": sample[0].id, "payload": #"{"titles":[{"title":">Test","votes":1}]}"#
        ])!
        let result = try JSONSerialization.jsonObject(with: branded) as? [String: Any]
        precondition(result?["title"] as? String == "Test")
        print("Android Kotlin modules loaded in JavaScriptCore")
    }

    private static func playbackPolicies(_ runtime: AndroidFlow) throws {
        // Exercise JSONEncoder's omitted optionals and Kotlin Long conversion in JavaScriptCore.
        struct Selection: Encodable {
            let action: String
            let requestedID = "a", playerID = "a", globalID = "b"
            let loading = true, prepared = true
        }
        let delay = runtime.invoke("flowPlayback", input: Selection(action: "startup"))!
        let stale = runtime.invoke("flowPlayback", input: Selection(action: "load"))!
        let shouldDelay = try JSONDecoder().decode(Bool.self, from: delay)
        let decision = try JSONDecoder().decode(String.self, from: stale)
        precondition(shouldDelay && decision == "SKIP_STALE_REQUEST")

        struct Request: Encodable {
            let action: String
            let videoID = "a", height = 800, portrait = true, offered = [360, 720, 1080]
            let position = 7.25, duration = 30.0
            let ids = ["a", "b"], current = 0, errorIndex = 1, failures = [true, true]
            let now = 1_770_000_000.125, network = 2, seeds = ""
            var bps: Double?
        }
        func response(_ action: String, bps: Double? = nil) throws -> [String: Any] {
            let bytes = runtime.invoke("flowPlayback", input: Request(action: action, bps: bps))!
            return try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
        }
        let size = try response("liveQuality")
        precondition(size["height"] as? Int == 720 && size["width"] as? Int == 720)
        let edge = try response("liveEdge")
        precondition(edge["atEdge"] as? Bool == false && edge["behind"] as? Double == 22.75)
        let failure = try response("musicFailure")
        precondition(failure["mediaID"] as? String == "b" && failure["skip"] as? Bool == false)
        precondition(failure["index"] as? Int == 1 && failure["position"] as? Double == 0)
        let seed = try response("bandwidth", bps: 2_500_000)
        precondition(seed["seeds"] as? String == "2:2500000:1770000000125" && seed["bps"] as? Double == 2_500_000)
    }
}
