import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

@main
enum MediaTests {
    static func main() throws {
        let catalog = PublisherMedia.all
        precondition(catalog.count == 10 && Set(catalog.map(\.id)).count == catalog.count)
        precondition(catalog.filter { $0.asset.isAudio }.count == 7)
        precondition(Set(catalog.compactMap { $0.asset.remoteURL }).count == catalog.count)
        for entry in catalog {
            precondition(entry.asset.videoID == entry.id && entry.video.id == entry.id)
            precondition(entry.page.scheme == "https" && entry.licenseURL.scheme == "https")
            precondition(entry.asset.remoteURL?.scheme == "https")
            precondition(entry.asset.remoteURL?.host == (entry.asset.isAudio ? "incompetech.com" : "video.blender.org"))
            precondition(PublisherMedia.match(entry.id)?.asset.id == entry.asset.id)
            precondition(PublisherMedia.credit(for: entry.asset)?.id == entry.id)
            precondition(entry.renditions.count == (entry.asset.isAudio ? 1 : 3))
            var choice: MediaAsset? = entry.asset
            for version in entry.renditions {
                precondition(version == choice && version.videoID == entry.id)
                precondition(PublisherMedia.credit(for: version)?.id == entry.id)
                choice = entry.lowerQuality(after: version)
            }
            precondition(choice == nil)
        }
        precondition(PublisherMedia.match("ye7vzlltp-4") == nil)
        precondition(PublisherMedia.match("Big Buck Bunny") == nil)
        precondition(PublisherMedia.match("2eZVbrO6Z1M")?.asset.remoteURL?.lastPathComponent == "Monkeys Spinning Monkeys.mp3")
        precondition(PublisherMedia.match("YE7VzlLtp-4")?.asset.fileExtension == "mp4")
        let url = try MediaAsset.link("  https://example.com/album/Track%201.MP3?token=abc\n")
        let track = try MediaAsset(source: url, title: "", videoID: "abc-123_456")
        precondition(track.title == "Track 1" && track.isAudio)
        precondition(track.canDownload && !track.isOffline && track.playbackURL == url)
        precondition(track.fileExtension == "mp3")
        let encoded = try JSONEncoder().encode(track)
        let decoded = try JSONDecoder().decode(MediaAsset.self, from: encoded)
        precondition(decoded == track && decoded.videoID == "abc-123_456")
        let hls = try MediaAsset(source: MediaAsset.link("https://example.com/stream.m3u8"), title: "Live", videoID: nil)
        precondition(hls.canDownload && !hls.isOffline && hls.playbackURL == hls.remoteURL)
        let base = hls.remoteURL!
        let master = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=500000\nlow.m3u8"
        let list = try MediaAsset.hlsChildren(in: master, at: base)
        precondition(list.map(\.absoluteString) == ["https://example.com/low.m3u8"])
        let media = "#EXTM3U\n#EXTINF:4,\nseg.ts\n#EXT-X-ENDLIST"
        let segments = try MediaAsset.hlsChildren(in: media, at: base)
        precondition(segments.isEmpty)
        for invalid in [
            "#EXTM3U\n#EXTINF:4,\nseg.ts", "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=3000",
            media.replacingOccurrences(of: "seg.ts", with: "https://www.youtube.com/seg.ts"),
            media.replacingOccurrences(of: "seg.ts", with: "http://example.com/clip.ts"),
            media.replacingOccurrences(of: "#EXTINF", with: "#EXT-X-KEY:METHOD=AES-128,URI=\"key\"\n#EXTINF")
        ] {
            precondition((try? MediaAsset.hlsChildren(in: invalid, at: base)) == nil)
        }
        var linked = decoded
        try linked.associate(with: nil)
        precondition(linked.videoID == nil && linked.id == decoded.id && linked.localURL == decoded.localURL)
        precondition((try? linked.associate(with: "not-a-video-id")) == nil)
        linked.transferID = UUID()
        precondition((try? linked.associate(with: "abc-123_456")) == nil)
        var unsafePackage = hls
        precondition((try? unsafePackage.setPackage(URL(fileURLWithPath: "/tmp/bad.movpkg"))) == nil)
        precondition(unsafePackage.packageURL == nil)
        let root = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let package = root.appendingPathComponent("com.apple.UserManagedAssets-Example/Offline clip.movpkg", isDirectory: true)
        try unsafePackage.setPackage(package)
        precondition(unsafePackage.hlsPackage == ["com.apple.UserManagedAssets-Example", "Offline clip.movpkg"])
        let restored = try JSONDecoder().decode(MediaAsset.self, from: JSONEncoder().encode(unsafePackage))
        precondition(restored.packageURL?.lastPathComponent == "Offline clip.movpkg")
        let earlyLocation = URL(fileURLWithPath: "/private/var/mobile/Containers/Data/Application/OLD/Library/com.apple.UserManagedAssets.DpCE8X/Signal%20test_68A3A4DD62FA9ED4.movpkg")
        try unsafePackage.setPackage(earlyLocation)
        precondition(unsafePackage.packageURL?.lastPathComponent == earlyLocation.lastPathComponent)
        precondition(unsafePackage.packageURL?.path.hasPrefix(root.path + "/") == true)
        let wrong = root.appendingPathComponent("com.apple.UserManagedAssets-Example/Notes.txt")
        precondition((try? unsafePackage.setPackage(wrong)) == nil)
        try unsafePackage.setPackage(nil)
        precondition(unsafePackage.packageURL == nil)
        let fixture = URL(fileURLWithPath: "Tests/Media", isDirectory: true)
        let masterFixture = try String(contentsOf: fixture.appendingPathComponent("video.m3u8"), encoding: .utf8)
        let childFixture = try String(contentsOf: fixture.appendingPathComponent("clip.m3u8"), encoding: .utf8)
        let renditions = try MediaAsset.hlsChildren(in: masterFixture, at: base)
        precondition(renditions.count == 1)
        let children = try MediaAsset.hlsChildren(in: childFixture, at: renditions[0])
        precondition(children.isEmpty)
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
