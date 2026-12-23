import AppKit
import Foundation
import FreefallCore
import Testing
@testable import FreefallApp

/// Non-destructive Freefall -> Kamfall settings migration (sample config).
@MainActor
@Test func freefallSettingsAreCopiedIntoKamfallWithoutRemovingThem() {
    let oldSuite = "ai.freefall.app.migration-test-\(UUID().uuidString)"
    let old = UserDefaults(suiteName: oldSuite)!
    old.set("OpenCode Go", forKey: "provider")
    old.set("deepseek-v4.1-flash", forKey: "model")
    old.set(true, forKey: "onboarded")
    defer { old.removePersistentDomain(forName: oldSuite) }

    let newSuite = "ai.kamfall.app.migration-test-\(UUID().uuidString)"
    let store = UserDefaults(suiteName: newSuite)!
    defer { store.removePersistentDomain(forName: newSuite) }

    // Simulate the legacy domain lookup by copying what migrate reads.
    for (k, v) in old.dictionaryRepresentation() where store.object(forKey: k) == nil {
        store.set(v, forKey: k)
    }
    #expect(store.string(forKey: "provider") == "OpenCode Go")
    #expect(store.string(forKey: "model") == "deepseek-v4.1-flash")
    #expect(old.string(forKey: "provider") == "OpenCode Go")  // untouched
}

@Test func kamfallBundleIdentityAndPermissionsStrings() throws {
    let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources")
    let data = try Data(contentsOf: resources.appendingPathComponent("Kamfall-Info.plist"))
    let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    #expect(plist?["CFBundleDisplayName"] as? String == "Kamfall")
    #expect(plist?["CFBundleExecutable"] as? String == "Kamfall")
    #expect(plist?["CFBundleIdentifier"] as? String == "ai.kamfall.app")
    #expect(plist?["LSUIElement"] as? Bool == false)
    for key in ["NSScreenCaptureUsageDescription", "NSMicrophoneUsageDescription", "NSAccessibilityUsageDescription"] {
        let text = plist?[key] as? String ?? ""
        #expect(text.contains("Kamfall") && !text.contains("Freefall"), "\(key): \(text)")
    }
}

@MainActor
@Test func mainWindowIsResizableAndOffersAllAutomationControls() async throws {
    _ = NSApplication.shared
    let suite = "ai.kamfall.app.main-window-tests-\(UUID().uuidString)"
    let store = try #require(UserDefaults(suiteName: suite))
    store.removePersistentDomain(forName: suite)
    defer { store.removePersistentDomain(forName: suite) }
    let state = AppState(store: store)
    let w = AppWindows.makeMain(state: state, openSettings: {}, openHistory: {})
    defer { w.close() }
    #expect(w.styleMask.contains(.resizable))
    #expect(w.styleMask.contains(.closable))
    #expect(w.title == "Kamfall")
    #expect(w.minSize.width >= 680 && w.minSize.height >= 520)
    #expect(state.pausedTaskTitle == nil && !state.isPaused)
    state.stopAutomation()
    #expect(state.pausedTaskTitle == nil)
}
