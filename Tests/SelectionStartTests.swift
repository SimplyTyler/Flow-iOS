// SPDX-License-Identifier: GPL-3.0-only
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@main
enum SelectionStartTests {
    static func main() {
        let frame = CGRect(x: 20, y: 10, width: 320, height: 200)
        let half = CGRect(x: 20, y: 110, width: 320, height: 100)
        let majority = CGRect(x: 20, y: 109, width: 320, height: 101)
        let screen = CGRect(x: 0, y: 0, width: 390, height: 844)
        precondition(SelectionStart.canStart(frame: frame, visible: screen))
        precondition(SelectionStart.canStart(frame: frame, visible: majority))
        precondition(!SelectionStart.canStart(frame: frame, visible: half))
        // A large clipping rect can still intersect only a sliver of the player.
        precondition(!SelectionStart.canStart(frame: frame, visible: screen.offsetBy(dx: 300, dy: 0)))
        precondition(!SelectionStart.canStart(frame: frame, visible: screen.offsetBy(dx: 400, dy: 0)))
        let invalid: [CGRect] = [
            .zero, .null, .infinite,
            CGRect(x: 20, y: 10, width: 0, height: 200),
            CGRect(x: 340, y: 10, width: -320, height: 200),
            CGRect(x: CGFloat.nan, y: 10, width: 320, height: 200),
            CGRect(x: 20, y: 10, width: 320, height: CGFloat.infinity)
        ]
        for rect in invalid {
            precondition(!SelectionStart.canStart(frame: rect, visible: screen))
            precondition(!SelectionStart.canStart(frame: frame, visible: rect))
        }

        var start = SelectionStart()
        precondition(start.step(now: 0, visible: true) == .stop)
        start.initialReady(now: 1)
        precondition(start.step(now: 1, visible: false) == .wait)
        precondition(start.step(now: 1.1, visible: SelectionStart.canStart(frame: frame, visible: half)) == .wait)
        precondition(start.step(now: 1.2, visible: SelectionStart.canStart(frame: frame, visible: majority)) == .request)
        start.initialReady(now: 1.3)
        precondition(start.step(now: 1.4, visible: true) == .stop)
        start.resolve(documentHidden: true)
        precondition(start.step(now: 1.5, visible: true) == .request)
        start.resolve(documentHidden: false)
        start.resolve(documentHidden: true)
        start.initialReady(now: 2)
        precondition(start.step(now: 2, visible: true) == .stop)

        var timeout = SelectionStart()
        timeout.initialReady(now: 10)
        timeout.initialReady(now: 12)
        precondition(timeout.step(now: 12.99, visible: true) == .request)
        timeout.resolve(documentHidden: true)
        precondition(timeout.step(now: 13, visible: true) == .expired)
        timeout.initialReady(now: 14)
        precondition(timeout.step(now: 14, visible: true) == .stop)

        var hidden = SelectionStart()
        hidden.initialReady(now: 0)
        precondition(hidden.step(now: 4, visible: false) == .expired)
        precondition(hidden.step(now: 5, visible: true) == .stop)

        // Cancellation is final, even with a late ready event or JS callback.
        var cancelled = SelectionStart()
        cancelled.cancel()
        cancelled.initialReady(now: 1)
        precondition(cancelled.step(now: 1, visible: true) == .stop)
        for visible in [false, true] {
            var pending = SelectionStart()
            pending.initialReady(now: 1)
            precondition(pending.step(now: 1, visible: visible) == (visible ? .request : .wait))
            pending.cancel()
            pending.resolve(documentHidden: true)
            pending.initialReady(now: 2)
            precondition(pending.step(now: 2, visible: true) == .stop)
        }

        for invalidTime in [TimeInterval.nan, TimeInterval.infinity, -1] {
            var invalidClock = SelectionStart()
            invalidClock.initialReady(now: 0)
            precondition(invalidClock.step(now: invalidTime, visible: true) == .expired)
            precondition(invalidClock.step(now: 1, visible: true) == .stop)
        }
        print("Initial selection, visibility, timeout and cancellation checks passed.")
    }
}
