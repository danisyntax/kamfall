import CoreGraphics
import Foundation
import Testing
@testable import FreefallClient

@Test func transientUnknownFocusIsRetriedBeforeFailingClosed() {
    var reads = 0
    var slept: [useconds_t] = []
    let result = Executor.focusedWithRetry({
        reads += 1
        return reads < 3 ? .unknown : .none
    }, sleep: { slept.append($0) })
    #expect(result == .none && reads == 3 && slept.count == 2)

    var unknownReads = 0
    let stillUnknown = Executor.focusedWithRetry({
        unknownReads += 1
        return .unknown
    }, sleep: { _ in })
    #expect(stillUnknown == .unknown && unknownReads == 3)

    var secureReads = 0
    let secure = Executor.focusedWithRetry({
        secureReads += 1
        return .secure(CGRect(x: 1, y: 2, width: 3, height: 4))
    }, sleep: { _ in })
    #expect(secureReads == 1 && secure == .secure(CGRect(x: 1, y: 2, width: 3, height: 4)))
}

import FreefallCore

@Test func clicksOnKamfallsOwnWindowsAndPillsAreNotTakeovers() {
    let ownPID: pid_t = 100
    let p = CGPoint(x: 50, y: 50)
    func row(pid: pid_t, number: Int, layer: Int = 0, alpha: Double = 1, rect: [String: CGFloat] = ["X": 0, "Y": 0, "Width": 100, "Height": 100]) -> [String: Any] {
        [kCGWindowOwnerPID as String: NSNumber(value: pid), kCGWindowNumber as String: NSNumber(value: number),
         kCGWindowLayer as String: layer, kCGWindowAlpha as String: NSNumber(value: alpha),
         kCGWindowBounds as String: rect]
    }
    // Cursor window and a high-layer utility above our main window do not
    // stop the click from reaching our window.
    let cursor = row(pid: 411, number: 2, layer: 2_147_483_630)
    let utility = row(pid: 72472, number: 3, layer: 100)
    // Main window of ours on top: not a takeover.
    #expect(ClientSession.pointHitsOwnUI(p, ownPID: ownPID, own: ([], []),
                                        windows: [cursor, utility, row(pid: ownPID, number: 1)]))
    // Overlay pill rect still takes clicks: not a takeover.
    #expect(ClientSession.pointHitsOwnUI(p, ownPID: ownPID, own: ([], [CGRect(x: 40, y: 40, width: 20, height: 20)]),
                                        windows: [row(pid: ownPID, number: 2, layer: 1000, alpha: 0.01)]))
    // Click-through overlay panel skipped; another app underneath takes the click.
    #expect(!ClientSession.pointHitsOwnUI(p, ownPID: ownPID, own: ([2], []),
                                          windows: [row(pid: ownPID, number: 2, layer: 1000), row(pid: 200, number: 3)]))
    // Another app's window on top: takeover.
    #expect(!ClientSession.pointHitsOwnUI(p, ownPID: ownPID, own: ([], []), windows: [row(pid: 200, number: 3)]))
    // Outside the window: not ours.
    #expect(!ClientSession.pointHitsOwnUI(CGPoint(x: 10, y: 10), ownPID: ownPID, own: ([], []),
                                          windows: [row(pid: ownPID, number: 1, rect: ["X": 40, "Y": 40, "Width": 30, "Height": 30])]))
}
