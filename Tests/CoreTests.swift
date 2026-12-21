import Foundation

// Run from the repository root with
// swiftc -swift-version 5 Flow/Core/*.swift Tests/CoreTests.swift -o /tmp/FlowCoreTests && /tmp/FlowCoreTests
@main
enum CoreTests {
    private static let videoID = "Ab2_cd-Ef90"
    private static let channelID = "UC" + String(repeating: "Q", count: 22)

    static func main() throws {
        checkLinks()
        try checkMetadata()
        try checkFeed()
        checkRecommendations()
        try checkLibrary()
        print("Flow core tests passed.")
    }

    private static func checkLibrary() throws {
        let film = Video(id: videoID, title: "In orbit", channel: "Space")
        var state = CollectionState()
        state.record(film, seconds: 12, duration: 60)
        state.record(film, seconds: 30, duration: 60)
        precondition(state.history == [film] && state.positions[videoID]?.fraction == 0.5)
        state.recordHistory = false
        state.record(film, seconds: 59, duration: 60)
        precondition(state.positions[videoID]?.seconds == 30)
        state.saved = [film]
        state.queue = [film]
        let snapshot = try JSONEncoder().encode(state)
        var restored = try JSONDecoder().decode(CollectionState.self, from: snapshot)
        precondition(restored.queue == [film] && restored.saved == [film] && !restored.recordHistory)
        restored.recordHistory = true
        restored.record(film, seconds: 59, duration: 60)
        precondition(restored.positions.isEmpty)
        for i in 0...200 {
            restored.record(Video(id: String(i), title: "Entry", channel: "Test"), seconds: 2, duration: 10)
        }
        precondition(restored.history.count == 200 && restored.positions.count == 200)
        precondition(restored.positions["0"] == nil && restored.history.first?.id == "200")
    }

    private static func checkLinks() {
        let valid = [
            "  \(videoID)\n",
            "youtu.be/\(videoID)?si=token&t=42",
            "//www.youtube.com/watch?list=playlist&v=\(videoID)#t=60",
            "https://m.youtube.com/shorts/\(videoID)/",
            "https://music.youtube.com/watch?v=\(videoID)&list=album",
            "https://WWW.YOUTUBE.COM/live/\(videoID)?feature=share",
            "http://youtube.com/v/\(videoID)",
            "https://www.youtube-nocookie.com/embed/\(videoID)?start=30"
        ]
        for input in valid {
            precondition(YouTube.videoID(input) == videoID, "Unrecognized video link \(input)")
        }
        let invalid = [
            "", "short", "1234567890$", videoID + "x", channelID,
            "https://youtube.com.example.org/watch?v=\(videoID)",
            "https://someone@youtube.com/watch?v=\(videoID)",
            "https://www.youtube.com/playlist?v=\(videoID)",
            "https://youtu.be/\(videoID)/extra",
            "https://www.youtube.com/watch?v=\(videoID)%26oops",
            "ftp://youtube.com/watch?v=\(videoID)"
        ]
        for input in invalid {
            precondition(YouTube.videoID(input) == nil, "Accepted invalid link \(input)")
        }
        for input in [
            channelID, "youtube.com/channel/\(channelID)/videos",
            "https://music.youtube.com/browse/\(channelID)",
            "https://www.youtube.com/feeds/videos.xml?channel_id=\(channelID)"
        ] {
            precondition(YouTube.channelID(input) == channelID)
        }
        for input in [videoID, channelID + "Q", "youtube.com/@name", "example.org/channel/\(channelID)"] {
            precondition(YouTube.channelID(input) == nil)
        }
    }

    private static func checkMetadata() throws {
        let json = """
        {"title":" Song ","author_name":"A & B","author_url":"https://youtube.com/channel/\(channelID)"}
        """
        let video = try YouTube.decodeMetadata(Data(json.utf8), for: videoID)
        precondition(video == Video(id: videoID, title: "Song", channel: "A & B", channelID: channelID))
        precondition(video.url.absoluteString == "https://www.youtube.com/watch?v=\(videoID)")
        precondition(video.thumbnail.absoluteString == "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg")
        let encoded = try JSONEncoder().encode(video)
        let roundTrip = try JSONDecoder().decode(Video.self, from: encoded)
        precondition(roundTrip == video)
        let handle = #"{"title":"Song","author_name":"Band","author_url":"https://youtube.com/@band"}"#
        let withoutID = try YouTube.decodeMetadata(Data(handle.utf8), for: videoID)
        precondition(withoutID.channelID == nil && withoutID.channel == "Band")
        precondition((try? YouTube.decodeMetadata(Data("{}".utf8), for: videoID)) == nil)
    }

    private static func checkFeed() throws {
        let xml = """
        <feed xmlns="http://www.w3.org/2005/Atom"
              xmlns:y="http://www.youtube.com/xml/schemas/2015"
              xmlns:media="http://search.yahoo.com/mrss/">
          <title>Feed title</title>
          <author><name>Fallback channel</name></author>
          <entry>
            <y:videoId>\(videoID)</y:videoId><y:channelId>\(channelID)</y:channelId>
            <title>Birds &amp; bees</title><author><name>A &amp; B</name></author>
            <published>1970-01-01T01:00:00+01:00</published>
            <media:group><media:title>Ignored</media:title></media:group>
          </entry>
          <entry><y:videoId>\(videoID)</y:videoId><title>Duplicate</title></entry>
          <entry><y:videoId>bad</y:videoId><title>Invalid</title></entry>
          <entry>
            <y:videoId>00000000000</y:videoId><y:channelId>another-channel</y:channelId>
            <title>Other channel</title>
          </entry>
          <entry>
            <y:videoId>11111111111</y:videoId><title><![CDATA[Song <3]]></title>
            <published>1970-01-01T00:00:00.250Z</published>
          </entry>
        </feed>
        """
        let videos = try ChannelFeed.decode(Data(xml.utf8), for: channelID)
        precondition(videos.map(\.id) == [videoID, "11111111111"])
        precondition(videos[0].title == "Birds & bees" && videos[0].channel == "A & B")
        precondition(videos[0].published == Date(timeIntervalSince1970: 0))
        precondition(videos[1].title == "Song <3" && videos[1].channel == "Fallback channel")
        precondition(videos[1].channelID == channelID)
        precondition(abs((videos[1].published?.timeIntervalSince1970 ?? -1) - 0.25) < 0.001)

        let empty = #"<feed xmlns="http://www.w3.org/2005/Atom"/>"#
        let emptyFeed = try ChannelFeed.decode(Data(empty.utf8), for: channelID)
        precondition(emptyFeed.isEmpty)
        for invalid in ["<html/>", "<feed>", xml.replacingOccurrences(of: "</feed>", with: "")] {
            precondition((try? ChannelFeed.decode(Data(invalid.utf8), for: channelID)) == nil)
        }
    }

    private static func checkRecommendations() {
        let watched = Video(id: "w", title: "Forest birds", channel: "Nature", channelID: channelID)
        let saved = Video(id: "s", title: "Garden habitats", channel: "Gardens")
        let first = Video(id: "a", title: "Forest birds", channel: "Renamed", channelID: channelID)
        let next = Video(id: "b", title: "Forest", channel: "Renamed", channelID: channelID)
        let topic = Video(id: "c", title: "GARDEN tools", channel: "DIY")
        let other = Video(id: "d", title: "Cooking", channel: "Chef", published: Date())
        let old = Video(id: "e", title: "Markets", channel: "News", published: Date.distantPast)
        let pool = [watched, other, next, first, first, topic, old]
        let ranked = Discovery.recommend(pool, history: [watched], saved: [saved], limit: 10)
        precondition(ranked == [first, topic, other, old, next])
        precondition(Discovery.recommend([old, other], history: [], saved: [], limit: 1) == [other])
        precondition(Discovery.recommend([watched], history: [watched], saved: [], limit: 8).isEmpty)
        precondition(Discovery.recommend(pool, history: [], saved: [], limit: -1).isEmpty)
        precondition(Discovery.recommend([], history: [], saved: [], limit: 3).isEmpty)
    }
}
