import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@main
enum MediaTests {
    static func main() throws {
        let url = try MediaAsset.link("  https://example.com/album/Track%201.MP3?token=abc\n")
        let track = try MediaAsset(source: url, title: "", videoID: "abc-123_456")
        precondition(track.title == "Track 1" && track.isAudio)
        precondition(track.canDownload && !track.isOffline && track.playbackURL == url)
        precondition(track.fileExtension == "mp3")
        let encoded = try JSONEncoder().encode(track)
        let decoded = try JSONDecoder().decode(MediaAsset.self, from: encoded)
        precondition(decoded == track && decoded.videoID == "abc-123_456")
        let hls = try MediaAsset(source: MediaAsset.link("https://example.com/stream.m3u8"), title: "Live", videoID: nil)
        precondition(!hls.canDownload && hls.playbackURL == hls.remoteURL)
        let source = URL(fileURLWithPath: "/tmp/Demo.MOV")
        let local = try MediaAsset(source: source, title: "  ../../demo  ", videoID: nil)
        precondition(!local.canDownload && !local.isAudio && local.remoteURL == nil)
        precondition(local.localURL.lastPathComponent == "\(local.id.uuidString).mov")
        precondition(local.playbackURL == nil && !local.isOffline)
        precondition((try? MediaAsset(source: url, title: "", videoID: "invalid")) == nil)
        for invalid in ["file:///tmp/hello.mp3", "http://example.com/audio.wav", "ftp://example.com/a.mp4",
                        "https://youtube.com/film.mp4", "https://a.gooGleVideo.cOm./film.mp4",
                        "https://www.youtube-nocookie.com/test.mp4", "https://youtu.be/test.mp3",
                        "https://username:password@example.com/film.mp4", "https://example.com/index.html",
                        "https://example.com/?download=video.mp4", "https://example.com/stream.m3u8.exe"] {
            let result = try? MediaAsset(source: MediaAsset.link(invalid), title: "Test", videoID: nil)
            precondition(result == nil, "Accepted invalid media URL")
        }

        func response(_ type: String, _ status: Int = 200, _ address: URL? = nil) -> HTTPURLResponse {
            HTTPURLResponse(url: address ?? url, statusCode: status, httpVersion: "HTTP/1.1",
                            headerFields: ["Content-Type": type, "Content-Length": "1024"])!
        }
        try MediaAsset.checkResponse(response("audio/mpeg"), bytes: 1024)
        try MediaAsset.checkResponse(response("video/mp4"), bytes: 1024)
        try MediaAsset.checkResponse(response("application/octet-stream"), bytes: 1024)
        let redirected = URL(string: "https://x.googlevideo.com/video.mp4")!
        for rejected in [response("text/html"), response("audio/mpegurl"), response("audio/mpeg", 403),
                         response("audio/mpeg", 206), response("video/mp4", 200, redirected)] {
            precondition((try? MediaAsset.checkResponse(rejected, bytes: 1024)) == nil)
        }
        precondition((try? MediaAsset.checkResponse(response("video/mp4"), bytes: 1000)) == nil)
        precondition((try? MediaAsset.checkResponse(response("audio/mpeg"), bytes: 0)) == nil)
        let reserve: Int64 = 50 * 1024 * 1024
        try MediaAsset.checkSpace(available: reserve + 1, remaining: 1)
        try MediaAsset.checkSpace(available: nil, remaining: 1)
        precondition((try? MediaAsset.checkSpace(available: reserve, remaining: 1)) == nil)
        precondition((try? MediaAsset.checkSpace(available: reserve + 2, remaining: Int64.max)) == nil)
        print("Direct media, file identity, HTTP responses and disk reserve tests passed.")
    }
}
