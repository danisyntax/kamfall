import Foundation
import FreefallClient
import FreefallCore
import Testing
@testable import FreefallApp
@testable import FreefallClient
@testable import FreefallCore

@MainActor
private func controlState(_ suite: String = "ai.kamfall.app.control-tests-\(UUID().uuidString)") -> (AppState, () -> Void) {
    let store = UserDefaults(suiteName: suite)!
    store.removePersistentDomain(forName: suite)
    let s = AppState(store: store)
    s.historyPersistenceEnabled = false
    s.keyIsSaved = { _ in true }
    s.chatgptSignIn = .missing
    s.readPermissions = { .init(screenRecording: true, accessibility: true, microphone: .allowed) }
    s.recordReadiness = { _ in }
    s.startAudioWatch = { _ in { } }
    s.consent = Disclosure.Consent(accepted: Set(s.recipients(includeLive: true)))
    s.status = .connected
    s.brainSession = "s_now"
    s.session = ClientSession(config: SessionConfig())
    return (s, { store.removePersistentDomain(forName: suite) })
}

@MainActor @Test func confirmationCountdownNeverDropsBelowThreeSeconds() {
    let suite = "ai.kamfall.app.control-countdown-\(UUID().uuidString)"
    let store = UserDefaults(suiteName: suite)!
    store.removePersistentDomain(forName: suite)
    defer { store.removePersistentDomain(forName: suite) }
    store.set(1, forKey: "countdown")
    let state = AppState(store: store)
    #expect(state.countdown == 3)
    state.countdown = 1
    #expect(state.countdown == 3)
    state.countdown = 10
    #expect(state.countdown == 10)
}

@MainActor @Test func pauseRemembersTheActiveTaskAndResumeClearsIt() {
    let (state, cleanup) = controlState()
    defer { cleanup() }
    state.tasks = []
    state.taskUpdated(TaskUpdated(taskID: "1", state: "active", title: "Close FL Studio"))
    #expect(state.isRunning && !state.isPaused)
    state.pauseAutomation()
    #expect(state.pausedTaskTitle == "Close FL Studio")
    state.taskUpdated(TaskUpdated(taskID: "1", state: "stopped", title: "Close FL Studio"))
    #expect(!state.isRunning && state.isPaused)
    state.resumeAutomation()
    #expect(state.pausedTaskTitle == nil && !state.isPaused)
}

@MainActor @Test func staleActiveTaskFromAnEarlierSessionDoesNotBlockControls() {
    let (state, cleanup) = controlState()
    defer { cleanup() }
    state.tasks = [
        TaskRecord(id: "old", run: "s_before/3", title: "Old run", state: "active", started: Date(), mode: "drive"),
    ]
    #expect(state.current == nil && !state.isRunning && !state.isPaused)
    state.taskUpdated(TaskUpdated(taskID: "1", state: "active", title: "New task"))
    #expect(state.current?.title == "New task" && state.isRunning)
}

@MainActor @Test func windowsStepAsideBeforeSendingAndStayAsideWhenTargetAppFinishes() {
    let (state, cleanup) = controlState()
    defer { cleanup() }
    var cfg = SessionConfig()
    cfg.captureEnabled = false
    state.session = ClientSession(config: cfg)
    state.provider = "OpenAI"
    state.model = "gpt-6-luna"
    state.consent = Disclosure.Consent(accepted: Set(state.recipients(includeLive: true)))
    state.driveConsent = true
    state.mode = .drive
    state.tasks = []
    var prepared = 0
    var restored = 0
    state.prepareForTask = { prepared += 1; return true }
    state.restoreAfterTask = { restored += 1 }
    state.startAutomation("Open FL Studio")
    #expect(prepared == 1 && restored == 0)
    #expect(state.draft.isEmpty)
    state.taskUpdated(TaskUpdated(taskID: "1", state: "active", title: "Open FL Studio"))
    #expect(restored == 0)
    // Clean completion in Drive/Background keeps the user in the opened app.
    state.taskUpdated(TaskUpdated(taskID: "1", state: "done", title: "Open FL Studio"))
    #expect(restored == 0)
    // Stopping/pausing restores the main window so the user sees what happened.
    state.startAutomation("Open Safari")
    #expect(prepared == 2)
    state.taskUpdated(TaskUpdated(taskID: "2", state: "active", title: "Open Safari"))
    state.taskUpdated(TaskUpdated(taskID: "2", state: "stopped", title: "Open Safari"))
    #expect(restored == 1)
    state.stopAutomation()
    #expect(restored == 1, "restored only once")
}

@MainActor @Test func dryRunTaskRestoresMainWindowWhenFinished() {
    let (state, cleanup) = controlState()
    defer { cleanup() }
    var cfg = SessionConfig()
    cfg.captureEnabled = false
    state.session = ClientSession(config: cfg)
    state.mode = .dryRun
    state.tasks = []
    var restored = 0
    state.prepareForTask = { return true }
    state.restoreAfterTask = { restored += 1 }
    state.startAutomation("Open FL Studio")
    state.taskUpdated(TaskUpdated(taskID: "1", state: "active", title: "Open FL Studio"))
    state.taskUpdated(TaskUpdated(taskID: "1", state: "done", title: "Open FL Studio"))
    #expect(restored == 1)
}

@MainActor @Test func startPauseResumeAndStopSendTheRightWireEvents() throws {
    let store = try #require(UserDefaults(suiteName: "ai.kamfall.app.control-wire-\(UUID().uuidString)"))
    store.removePersistentDomain(forName: store.description)
    defer { store.removePersistentDomain(forName: store.description) }
    let state = AppState(store: store)
    state.historyPersistenceEnabled = false
    state.keyIsSaved = { _ in true }
    state.chatgptSignIn = .missing
    state.readPermissions = { .init(screenRecording: true, accessibility: true, microphone: .allowed) }
    state.recordReadiness = { _ in }
    state.startAudioWatch = { _ in { } }
    state.provider = "OpenAI"
    state.model = "gpt-6-luna"
    state.consent = Disclosure.Consent(accepted: Set(state.recipients(includeLive: true)))
    var cfg = SessionConfig()
    cfg.captureEnabled = false
    let s = ClientSession(config: cfg)
    state.session = s
    state.status = .connecting
    state.wire(s)
    var sent: [Envelope] = []
    s.connection.sentTap = { sent.append($0) }
    s.events.connected(SessionCreated(session: "s_now", provider: state.brainProviderSpec, decider: "local",
                                      stt: "off", voice_local: true))
    #expect(state.status == .connected && state.brainSession == "s_now")

    func texts() -> [InputTextAppend] {
        sent.compactMap { try? $0.payload(InputTextAppend.self) }
    }
    func nacks() -> [InputNack] {
        sent.compactMap { try? $0.payload(InputNack.self) }
    }

    state.tasks = []
    state.startAutomation("Close FL Studio")
    #expect(texts().last?.text == "Close FL Studio" && texts().last?.replay == nil)
    state.taskUpdated(TaskUpdated(taskID: "1", state: "active", title: "Close FL Studio"))
    #expect(state.isRunning)

    state.pauseAutomation()
    #expect(state.pausedTaskTitle == "Close FL Studio")
    #expect(nacks().last?.scope == .escape)
    state.taskUpdated(TaskUpdated(taskID: "1", state: "stopped", title: "Close FL Studio"))
    #expect(state.isPaused && !state.isRunning)

    state.resumeAutomation()
    #expect(state.pausedTaskTitle == nil)
    #expect(texts().last?.text == "Close FL Studio" && texts().last?.replay == true)
    state.taskUpdated(TaskUpdated(taskID: "2", state: "active", title: "Close FL Studio"))
    #expect(state.isRunning)

    state.stopAutomation()
    #expect(!state.isPaused && state.pausedTaskTitle == nil)
    #expect(nacks().last?.scope == .escape)
}

@MainActor @Test func pauseStillRemembersTheTaskIfUserInputStoppedItFirst() {
    let (state, cleanup) = controlState()
    defer { cleanup() }
    state.tasks = []
    state.taskUpdated(TaskUpdated(taskID: "1", state: "active", title: "Close FL Studio"))
    // A mouse move/click over our own UI used to interrupt the task before
    // the Pause button's action ran. Pause now falls back to the last active title.
    state.taskUpdated(TaskUpdated(taskID: "1", state: "stopped", title: "Close FL Studio"))
    state.pauseAutomation()
    #expect(state.pausedTaskTitle == "Close FL Studio" && state.isPaused)
    state.stopAutomation()
    #expect(state.pausedTaskTitle == nil)
}
