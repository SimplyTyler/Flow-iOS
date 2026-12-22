// SPDX-License-Identifier: GPL-3.0-only
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// One initial playback request per player document. The caller supplies a
/// monotonic clock so layout and document visibility share the same deadline.
struct SelectionStart {
    enum Action: Equatable {
        case wait, request, expired, stop
    }

    private enum State {
        case unready
        case pending(since: TimeInterval)
        case inFlight(since: TimeInterval)
        case terminal
    }

    private var state: State = .unready

    init() {}

    mutating func initialReady(now: TimeInterval) {
        guard case .unready = state else { return }
        state = now.isFinite ? .pending(since: now) : .terminal
    }

    mutating func step(now: TimeInterval, visible: Bool) -> Action {
        guard case .pending(let start) = state else { return .stop }
        guard now.isFinite, now >= start, now - start < 3 else {
            state = .terminal
            return .expired
        }
        guard visible else { return .wait }
        state = .inFlight(since: start)
        return .request
    }

    /// Only a hidden document that issued no play command may try again.
    mutating func resolve(documentHidden: Bool) {
        guard case .inFlight(let start) = state else { return }
        state = documentHidden ? .pending(since: start) : .terminal
    }

    mutating func cancel() {
        state = .terminal
    }

    static func canStart(frame: CGRect, visible: CGRect) -> Bool {
        func valid(_ rect: CGRect) -> Bool {
            !rect.isNull && !rect.isInfinite &&
                rect.origin.x.isFinite && rect.origin.y.isFinite &&
                rect.size.width.isFinite && rect.size.width > 0 &&
                rect.size.height.isFinite && rect.size.height > 0 &&
                rect.maxX.isFinite && rect.maxY.isFinite
        }
        guard valid(frame), valid(visible) else { return false }
        let intersection = frame.intersection(visible)
        guard valid(intersection) else { return false }
        let area = frame.width * frame.height
        return area.isFinite && intersection.width * intersection.height > area / 2
    }
}
