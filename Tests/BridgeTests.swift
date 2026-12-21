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
        let categories = try JSONSerialization.jsonObject(with: options) as? [String: Any]
        precondition(categories?["categories"] != nil)
        let branded = runtime.invoke("flowBranding", input: [
            "videoID": sample[0].id, "payload": #"{"titles":[{"title":">Test","votes":1}]}"#
        ])!
        let result = try JSONSerialization.jsonObject(with: branded) as? [String: Any]
        precondition(result?["title"] as? String == "Test")
        print("Android Kotlin modules loaded in JavaScriptCore")
    }
}
