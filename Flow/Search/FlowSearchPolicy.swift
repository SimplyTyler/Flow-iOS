// SPDX-License-Identifier: GPL-3.0-only
// Search options, history and matching use Flow's original Kotlin implementations.
import Foundation

@MainActor
enum FlowSearchPolicy {
    private struct Request: Encodable {
        let action: String
        var query: String?
        var items: [String]?
        var history: [String]?
        var showAll: Bool?
        var content: String?
        var duration: String?
        var date: String?
        var sort: String?
        var features: [String]?
        var exact: Bool?
    }

    private static func run<T: Decodable>(_ request: Request, as type: T.Type) -> T? {
        guard let bytes = AndroidFlow.call("flowSearch", input: request) else { return nil }
        return try? JSONDecoder().decode(type, from: bytes)
    }

    /// Android's search parameter is already percent encoded. A default search omits it.
    static func params(content: String = "ALL", duration: String = "ANY", date: String = "ANY",
                       sort: String = "RELEVANCE", features: [String] = [], exact: Bool = false) -> String? {
        let request = Request(action: "params", content: content, duration: duration, date: date,
                              sort: sort, features: features, exact: exact)
        return run(request, as: String.self)
    }

    static func recording(_ query: String, in history: [String]) -> [String] {
        run(Request(action: "record", query: query, history: history), as: [String].self) ?? history
    }

    static func recent(_ history: [String], matching query: String, showAll: Bool = false) -> [String] {
        let request = Request(action: "recent", query: query, history: history, showAll: showAll)
        return run(request, as: [String].self) ?? []
    }

    static func suggestions(_ items: [String], excluding shown: [String]) -> [String] {
        run(Request(action: "suggestions", items: items, history: shown), as: [String].self) ?? items
    }

    static func local(_ items: [Video], matching query: String) -> [Video] {
        var seen = Set<String>()
        let unique = items.filter { seen.insert($0.id).inserted }
        let request = Request(action: "local", query: query, items: unique.map { $0.title + " " + $0.channel })
        guard let indices = run(request, as: [Int].self) else {
            return unique.filter { ($0.title + " " + $0.channel).localizedCaseInsensitiveContains(query) }
        }
        return indices.compactMap { unique.indices.contains($0) ? unique[$0] : nil }
    }
}
