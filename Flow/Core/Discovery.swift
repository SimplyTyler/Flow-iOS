import Foundation

enum Discovery {
    static func recommend(_ candidates: [Video], history: [Video], saved: [Video], limit: Int) -> [Video] {
        guard limit > 0 else { return [] }
        var profile = Profile()
        profile.add(history, weight: 1)
        profile.add(saved, weight: 1.5)

        let now = Date()
        var seen = Set(history.map(\.id))
        let ranked = candidates
            .filter { seen.insert($0.id).inserted }
            .map { (video: $0, score: profile.score($0, now: now)) }
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.video.id < rhs.video.id
            }

        // Give each channel one turn before showing its next highest ranked video.
        var counts: [String: Int] = [:]
        let turns = ranked.enumerated().map { index, item -> (round: Int, rank: Int) in
            let key = item.video.channelID ?? item.video.channel.lowercased()
            let round = counts[key, default: 0]
            counts[key] = round + 1
            return (round, index)
        }
        return turns.sorted { ($0.round, $0.rank) < ($1.round, $1.rank) }
            .prefix(limit).map { ranked[$0.rank].video }
    }

    private struct Profile {
        var channels: [String: Double] = [:]
        var terms: [String: Double] = [:]

        // Both lists are newest first. Bound the profile even for a large library.
        mutating func add(_ items: [Video], weight: Double) {
            for (index, video) in items.prefix(100).enumerated() {
                let contribution = weight / (1 + Double(index) / 20)
                if let id = video.channelID { channels[id, default: 0] += contribution }
                channels[video.channel.lowercased(), default: 0] += contribution
                for word in words(in: video.title) { terms[word, default: 0] += contribution }
            }
        }

        func score(_ video: Video, now: Date) -> Double {
            let byID = video.channelID.flatMap { channels[$0] } ?? 0
            let byName = channels[video.channel.lowercased(), default: 0]
            let channel = min(2, max(byID, byName).squareRoot())
            let matches = words(in: video.title).compactMap { terms[$0] }.sorted(by: >)
            let topic = min(2, matches.prefix(3).reduce(0, +).squareRoot())
            let freshness: Double = video.published.map { date in
                1 / (1 + max(0, now.timeIntervalSince(date)) / (7 * 86_400))
            } ?? 0
            return channel + topic + freshness
        }

        private func words(in title: String) -> Set<String> {
            let tokens = title.lowercased().split { !$0.isLetter && !$0.isNumber }
            return Set(tokens.filter { $0.count >= 3 }.map(String.init))
        }
    }
}
