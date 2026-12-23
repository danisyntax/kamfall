import CoreGraphics
import Foundation
import Testing
@testable import FreefallClient

@Suite struct ScreenOCRTests {
    @Test func ocrLinesAreSortedFormattedCappedAndQuoted() {
        let boxes: [(text: String, rect: CGRect)] = [
            ("Save", CGRect(x: 0.80, y: 0.70, width: 0.1, height: 0.05)),
            ("Search \"songs\"", CGRect(x: 0.10, y: 0.05, width: 0.3, height: 0.06)),
            ("   ", CGRect(x: 0.2, y: 0.2, width: 0.1, height: 0.05)),
            ("Mixer\nPanel", CGRect(x: 0.10, y: 0.06, width: 0.2, height: 0.05)),
        ]
        let lines = ScreenOCR.lines(from: boxes, width: 1000, height: 500)
        // Top row first: Search and Mixer share y; left to right.
        #expect(lines.count == 3)
        #expect(lines[0] == "T1 \"Search 'songs'\" @250,40")
        #expect(lines[1] == "T2 \"Mixer Panel\" @200,42")
        #expect(lines[2] == "T3 \"Save\" @850,363")
        let many = (0..<60).map { (text: "Item \($0)", rect: CGRect(x: 0.1, y: Double($0) / 60.0, width: 0.2, height: 0.01)) }
        #expect(ScreenOCR.lines(from: many, width: 100, height: 100).count == ScreenOCR.maxRegions)
        #expect(ScreenOCR.lines(from: boxes, width: 0, height: 100).isEmpty)
    }

    @Test func ocrThrottleRunsAtMostOncePerInterval() {
        ScreenOCR.resetThrottle()
        defer { ScreenOCR.resetThrottle() }
        ScreenOCR.clock = { 100.0 }
        #expect(ScreenOCR.shouldRun(now: 100.0))
        #expect(!ScreenOCR.shouldRun(now: 100.5))
        #expect(ScreenOCR.shouldRun(now: 101.0))
        #expect(!ScreenOCR.shouldRun(now: 101.5))
    }
}
