import Foundation

/// Topics and labels come from Android's NeuroTopicCatalog through flowTopics().
struct FlowTopic: Decodable, Identifiable {
    let name: String
    let topics: [String]
    var query: String?
    var ttl: Double?
    var id: String { name }

    func matches(_ video: Video) -> Bool {
        let text = " " + (video.title + " " + video.channel).lowercased()
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
        return topics.contains { word in
            let normalized = word.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
            return text.contains(" \(normalized) ")
        }
    }
}
