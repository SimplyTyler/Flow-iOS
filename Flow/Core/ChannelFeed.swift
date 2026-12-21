import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// One delegate per response so multiple channel refreshes can run concurrently.
final class ChannelFeed: NSObject, XMLParserDelegate {
    private struct Entry {
        var views: Int?
        var videoID = ""
        var shortID: String?
        var channelID = ""
        var title = ""
        var author = ""
        var published: Date?
    }

    private let channelID: String
    private let seconds = ISO8601DateFormatter()
    private let fractions = ISO8601DateFormatter()
    private var path: [String] = []
    private var text = ""
    private var isFeed = false
    private var feedAuthor = ""
    private var entry = Entry()
    private var ids = Set<String>()
    private var videos: [Video] = []

    private init(channelID: String) {
        self.channelID = channelID
        super.init()
        fractions.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    }

    static func decode(_ data: Data, for channelID: String) throws -> [Video] {
        let feed = ChannelFeed(channelID: channelID)
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.delegate = feed
        guard parser.parse(), parser.parserError == nil, feed.isFeed, feed.path.isEmpty else {
            throw YouTube.LookupError.invalidResponse
        }
        return feed.videos
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        if path.isEmpty {
            isFeed = elementName == "feed" && namespaceURI == "http://www.w3.org/2005/Atom"
        }
        path.append(elementName)
        text = ""
        if path == ["feed", "entry", "group", "community", "statistics"],
           let raw = attributeDict["views"] { entry.views = Int(raw) }
        if path == ["feed", "entry"] { entry = Entry() }
        if path == ["feed", "entry", "link"], attributeDict["rel"] == "alternate",
           let href = attributeDict["href"] {
            entry.shortID = YouTube.shortID(href)
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text.append(string)
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        // Match the full path. Media groups repeat the title and include unrelated fields.
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch path {
        case ["feed", "author", "name"]:
            feedAuthor = value
        case ["feed", "entry", "videoId"]:
            entry.videoID = value
        case ["feed", "entry", "channelId"]:
            entry.channelID = value
        case ["feed", "entry", "title"]:
            entry.title = value
        case ["feed", "entry", "author", "name"]:
            entry.author = value
        case ["feed", "entry", "published"]:
            entry.published = fractions.date(from: value) ?? seconds.date(from: value)
        case ["feed", "entry"]:
            appendEntry()
        default:
            break
        }
        path.removeLast()
        text = ""
    }

    private func appendEntry() {
        let author = entry.author.isEmpty ? feedAuthor : entry.author
        guard !entry.title.isEmpty, !author.isEmpty,
              entry.channelID.isEmpty || entry.channelID == channelID,
              YouTube.videoID(entry.videoID) == entry.videoID,
              ids.insert(entry.videoID).inserted else { return }
        videos.append(Video(id: entry.videoID, title: entry.title, channel: author,
                            channelID: channelID, published: entry.published,
                            isShort: entry.shortID == entry.videoID ? true : nil))
        let last = videos.count - 1
        videos[last].viewCount = entry.views
    }
}
