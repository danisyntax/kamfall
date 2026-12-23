import CoreGraphics
import Foundation
import ImageIO
import QuartzCore
import Vision

/// On-device OCR (Apple Vision, fast, Neural Engine) for canvas/custom apps
/// whose accessibility tree has almost no actionable elements (FL Studio and
/// similar). Never sends pixels anywhere: the texts travel as frame metadata
/// next to the screenshot. Runs at most once per `minInterval` seconds.
public enum ScreenOCR {
    public static let minInterval: TimeInterval = 0.8
    public static let maxRegions = 40

    private static let lock = NSLock()
    private static var lastRun: TimeInterval = -.infinity

    /// Test hooks.
    nonisolated(unsafe) public static var clock: () -> TimeInterval = { CACurrentMediaTime() }

    public static func resetThrottle() {
        lock.lock(); defer { lock.unlock() }
        lastRun = -.infinity
    }

    /// True when an OCR pass may run now. Marks it as run when it does.
    public static func shouldRun(now: TimeInterval? = nil) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let t = now ?? clock()
        guard t - lastRun >= minInterval else { return false }
        lastRun = t
        return true
    }

    /// Pure formatting used by tests: up to `maxRegions` lines of
    /// `T1 "Search" @120,44`, sorted top-to-bottom then left-to-right.
    public static func lines(from boxes: [(text: String, rect: CGRect)], width: Int, height: Int) -> [String] {
        guard width > 0, height > 0 else { return [] }
        let picked = boxes.compactMap { box -> (String, CGRect)? in
            let t = box.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, box.rect.width > 0, box.rect.height > 0 else { return nil }
            return (t, box.rect)
        }
        let sorted = picked.sorted { a, b in
            let ay = a.1.minY, by = b.1.minY
            if abs(ay - by) > 0.015 { return ay < by }
            return a.1.minX < b.1.minX
        }
        return sorted.prefix(maxRegions).enumerated().map { i, item in
            let t = item.0.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\"", with: "'")
            let text = String(t.prefix(60))
            let x = Int((item.1.midX * CGFloat(width)).rounded())
            let y = Int((item.1.midY * CGFloat(height)).rounded())
            return "T\(i + 1) \"\(text)\" @\(x),\(y)"
        }
    }

    /// Recognize text regions in a JPEG frame. Returns protocol lines, or []
    /// when nothing was read. Blocking: call only when `shouldRun()` allows.
    public static func recognize(jpeg: Data, width: Int, height: Int) -> [String] {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil else { return [] }
        let boxes: [(text: String, rect: CGRect)] = (request.results ?? []).compactMap { obs in
            guard let top = obs.topCandidates(1).first else { return nil }
            return (top.string, obs.boundingBox)
        }
        // Vision uses bottom-left origin; our formulas expect top-left for sort.
        let flipped = boxes.map { (text: $0.text, rect: CGRect(x: $0.rect.minX, y: 1 - $0.rect.maxY,
                                                              width: $0.rect.width, height: $0.rect.height)) }
        return lines(from: flipped, width: width, height: height)
    }
}
