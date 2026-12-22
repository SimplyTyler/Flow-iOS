// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// Exact catalog matches to independently published, unmodified CC releases.
/// Keep the video ID, publisher's source page and attribution together. Never
/// infer a match by title, artist, ISRC alone, a search ranking or a redirect.
struct PublisherMedia: Identifiable, Sendable {
    let id: String
    let title: String
    let author: String
    let page: URL
    let license: String
    // Same edition and credit, ordered from highest to lowest resolution.
    let renditions: [MediaAsset]
    var asset: MediaAsset { renditions[0] }

    func lowerQuality(after current: MediaAsset) -> MediaAsset? {
        guard current.videoID == id, !current.isOffline, !current.isAudio,
              let index = renditions.firstIndex(where: { $0.remoteURL == current.remoteURL }),
              renditions.indices.contains(index + 1) else { return nil }
        return renditions[index + 1]
    }

    var video: Video { Video(id: id, title: title, channel: author) }
    var licenseURL: URL { URL(string: "https://creativecommons.org/licenses/by/\(license)/")! }

    private init?(_ key: String, _ title: String, _ author: String, _ page: String, _ license: String, _ urls: [URL]) {
        guard let page = URL(string: page), !urls.isEmpty,
              let assets = try? urls.map({ try MediaAsset(source: $0, title: title, videoID: key) })
        else { return nil }
        id = key
        self.title = title
        self.author = author
        self.page = page
        self.license = license
        self.renditions = assets
    }

    private static func film(_ key: String, _ title: String, _ project: String, _ uuid: String) -> PublisherMedia? {
        let versions = [720, 480, 360].compactMap { height in
            URL(string: "https://video.blender.org/object-storage/web_videos/\(uuid)-\(height).mp4")
        }
        return PublisherMedia(key, title, "Blender Foundation", "https://\(project).blender.org/about/", "3.0", versions)
    }

    private static func song(_ key: String, _ title: String, _ recording: String) -> PublisherMedia? {
        let base = URL(string: "https://incompetech.com/music/royalty-free/mp3-royaltyfree/")!
        return PublisherMedia(key, title, "Kevin MacLeod (incompetech.com)",
            "https://incompetech.com/music/royalty-free/index.html?isrc=\(recording)", "4.0",
            [base.appendingPathComponent(title + ".mp3")])
    }

    static let all: [PublisherMedia] = [
        film("YE7VzlLtp-4", "Big Buck Bunny", "peach", "bf1f3fb5-b119-4f9f-9930-8e20e892b898"),
        film("eRsGyueVLvQ", "Sintel", "durian", "0eb052d0-fd51-43e6-aa33-ecdbf77a5d40"),
        film("R6MlUcmOul8", "Tears of Steel", "mango", "8533ea43-4271-4a57-9694-e9d0b35e1aa1"),
        song("2eZVbrO6Z1M", "Monkeys Spinning Monkeys", "USUAN1400011"),
        song("CJeGZaKESQs", "Fluffing a Duck", "USUAN1100768"),
        song("SgJ8dyD01I8", "Investigations", "USUAN1100646"),
        song("sMcWOaJFuw0", "Carefree", "USUAN1400037"),
        song("G6G3gB7DksA", "The Builder", "USUAN1400016"),
        song("npqWuio3Llg", "Life of Riley", "USUAN1400054"),
        song("EeXj4EEbU84", "Meatball Parade", "USUAN1500014")
    ].compactMap { $0 }

    static func match(_ id: String) -> PublisherMedia? { all.first { $0.id == id } }

    static func credit(for asset: MediaAsset) -> PublisherMedia? {
        guard let url = asset.remoteURL else { return nil }
        return all.first { $0.renditions.contains { $0.remoteURL == url } }
    }
}
