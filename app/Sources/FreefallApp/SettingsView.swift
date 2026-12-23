import FreefallClient
import FreefallCore
import SwiftUI

/// Settings: resizable sidebar + grouped forms, organised into nine panes.
struct SettingsView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case general = "General", voice = "Voice", models = "Models", automation = "Automation"
        case safety = "Safety", shortcuts = "Shortcuts", privacy = "Privacy", advanced = "Advanced", about = "About"
        var id: String { rawValue }
        var icon: (String, Color) {
            switch self {
            case .general: return ("gearshape.fill", .gray)
            case .voice: return ("mic.fill", P.canopy)
            case .models: return ("cpu", P.sky)
            case .automation: return ("play.circle.fill", P.sky)
            case .safety: return ("shield.fill", P.hold)
            case .shortcuts: return ("command", .gray)
            case .privacy: return ("lock.fill", P.landed)
            case .advanced: return ("wrench.adjustable.fill", P.sky)
            case .about: return ("info", .gray)
            }
        }
    }

    @ObservedObject var state: AppState
    @ViewState var pane: Pane? = .general
    @StateObject var mic = MicrophonePermission()
    @StateObject var appNotes = AppNotesModel()
    @ViewState var reportNote: String?
    @ViewState var noteApp = ""
    @ViewState var noteText = ""
    /// The app whose notes Remove is about to delete (asks first).
    @ViewState var removeNotesApp: String?

    var body: some View {
        NavigationSplitView {
            List(Pane.allCases, selection: $pane) { p in
                Label {
                    Text(p.rawValue).font(T.body)
                } icon: {
                    Image(systemName: p.icon.0).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(RoundedRectangle(cornerRadius: 5).fill(p.icon.1.opacity(0.85)))
                }
                .tag(p)
            }
            .navigationSplitViewColumnWidth(min: 178, ideal: 190, max: 220)
        } detail: {
            Group {
                switch pane ?? .general {
                case .general: general
                case .models: models
                case .automation: automation
                case .safety: safety
                case .privacy: privacy
                case .shortcuts: shortcuts
                case .voice: voice
                case .advanced: advanced
                case .about: about
                }
            }
            .formStyle(.grouped)
            .toggleStyle(CanopySwitch())
            .safeAreaInset(edge: .top, spacing: 0) {
                Text((pane ?? .general).rawValue).font(T.title).foregroundStyle(P.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.top, 14)
            }
        }
        .tint(P.canopy)
        .frame(minWidth: 720, idealWidth: 800, minHeight: 520, idealHeight: 570)
    }

    var general: some View {
        Form {
            Section(header: FormHeader("Appearance")) {
                Toggle("Show the buddy", isOn: $state.showBuddy)
                Toggle("Follow my cursor when idle", isOn: $state.followCursor)
                LabeledContent("Pointer speed") {
                    Picker("Pointer speed", selection: $state.cursorSpeed) {
                        Text("Slow").tag(Theme.Buddy.Speed.slow)
                        Text("Normal").tag(Theme.Buddy.Speed.normal)
                        Text("Fast").tag(Theme.Buddy.Speed.fast)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                }
            }
            Section(header: FormHeader("Window & menu bar")) {
                Toggle("Show the menu-bar extra", isOn: $state.showMenuBarIcon)
                Toggle(isOn: $state.keepRunningOnClose) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Keep running when the main window closes")
                        Text("Off by default: closing the window stops automation. On: the menu-bar extra keeps a visible indicator and Esc twice still stops.").font(T.callout).foregroundStyle(P.ink2)
                    }
                }
            }
            startupSection
            Section(header: FormHeader("Setup")) {
                LabeledContent("Onboarding") {
                    Button("Run onboarding again") { state.runOnboarding() }
                        .accessibilityHint("Opens the first-run setup from the start. Your settings and consent stay.")
                }
            }
        }
    }

    var automation: some View {
        Form {
            Section(header: FormHeader("Input mode")) {
                LabeledContent("Mode") {
                    ModeSegments(mode: $state.mode, driveAllowed: state.driveConsent)
                        .frame(minWidth: 240, idealWidth: 310, maxWidth: 360)
                }
                Text(state.effectiveMode.note).font(T.callout).foregroundStyle(P.ink2)
            }
            Section(header: FormHeader("Speed & responsiveness")) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Speed").accessibilityHidden(true)
                        Spacer()
                        Text("Deliberate").font(T.caption).foregroundStyle(P.ink3)
                        Slider(value: $state.speed, in: 0...1, step: 0.5).frame(width: 150)
                            .accessibilityLabel("Speed")
                        Text("Fast").font(T.caption).foregroundStyle(P.ink3)
                    }
                    Text("Deliberate pauses briefly so you can follow along. Fast moves at full speed. Neither bypasses verification, cancellation or the safety gate.")
                        .font(T.callout).foregroundStyle(P.ink2)
                }
                LabeledContent("Pointer tolerance") {
                    Picker("Pointer tolerance", selection: $state.pointerTolerance) {
                        ForEach(PointerTolerance.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }
                Text(state.pointerTolerance.note + " Used in Drive and Dry-run.").font(T.callout).foregroundStyle(P.ink2)
                Toggle(isOn: $state.axFirst) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Fast AX-only mode")
                        Text("Skips screenshot uploads when the app provides a readable list of buttons and fields (Safari, Finder, Mail, Notes). Automatically attaches a screenshot for custom apps like FL Studio, retries, or when the model asks to look.")
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                LabeledContent("Screenshots") {
                    Picker("Screenshots", selection: $state.visionMode) {
                        Text("Auto (when they help)").tag("auto")
                        Text("Always").tag("always")
                        Text("Off (AX only)").tag("off")
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }
                Toggle(isOn: $state.ocrOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Read on-screen text for canvas apps")
                        Text("On-device OCR when Accessibility lists few controls (FL Studio and similar). The text is attached only with a screenshot; nothing else is sent.")
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
            }
            Section(header: FormHeader("Drawing on screen")) {
                Toggle(isOn: $state.drawingOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Let Kamfall draw on my screen")
                        Text("Boxes, arrows, numbered steps, notes and written answers. Esc clears them; click one to dismiss it.")
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Toggle(isOn: $state.drawingsVisible) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Let the model see its drawings")
                        Text("On: the drawings are in the screenshots, so the model can check where it drew. Private mode never includes them.")
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
            }
        }
    }

    var safetySection: some View {
        Section(header: FormHeader("Safety")) {
            Toggle(isOn: $state.confirmRisky) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ask before sending, deleting, paying or entering a password")
                    Text("Off: Kamfall asks only before quitting an app or closing a window or tab.").font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Stepper(value: $state.countdown, in: 3...10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack { Text("Countdown"); Spacer(); Text("\(state.countdown) s").font(T.mono.monospacedDigit()).foregroundStyle(P.ink2) }
                    Text("How long a confirmation waits. If you don't choose Now, Kamfall does not do it.").font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Toggle(isOn: $state.driveConsent) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Allow Drive mode")
                    Text("Drive uses your real mouse and keyboard. Press Esc twice to stop.").font(T.callout).foregroundStyle(P.ink2)
                }
            }
            LabeledContent("Stop") { Text("Esc twice, always on").foregroundStyle(P.ink2) }
        }
    }

    var brainSection: some View {
        Section(header: FormHeader("Brain")) {
            LabeledContent("Brain") {
                HStack(spacing: 8) {
                    statusDot
                    TextField("", text: $state.brainURL).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 230)
                    if case .unreachable = state.status { Button("Retry") { state.connect() } }
                }
            }
            if let note = state.brainNote {
                Text(note).font(T.callout).foregroundStyle(P.ink2).textSelection(.enabled)
            }
            Toggle(isOn: $state.autoStartBrain) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Start the brain automatically")
                    Text("When nothing answers at a local brain URL, Kamfall starts one with your model and keys.")
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            LabeledContent("Provider and model") {
                HStack {
                    Picker("", selection: Binding(get: { state.provider }, set: { name in
                        state.provider = name
                        state.model = ModelChoice.preselectedModel(provider: name)
                        state.brainSettingsChanged()
                    })) {
                        ForEach(BrainLaunch.providers, id: \.name) { Text($0.name).tag($0.name) }
                    }.labelsHidden().frame(width: 110)
                    TextField("", text: $state.model).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 130)
                        .onSubmit { state.brainSettingsChanged() }
                }
            }
            ModelPicksNote(provider: state.provider, model: state.model)
            ChatGPTPlanRow(state: state)
        }
    }

    var statusDot: some View {
        let (text, color): (String, Color) = {
            switch state.status {
            case .connected: return ("Connected", P.landed)
            case .connecting: return ("Connecting", P.hold)
            case .unreachable: return ("Not reachable", P.cutaway)
            case .off: return ("Not connected", P.ink3)
            }
        }()
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(T.caption).foregroundStyle(P.ink2)
        }
    }

    @ViewState var keyDraft = KeychainDraft()
    @StateObject var modelsModel = ModelsModel()
    @ViewState var revealKey = false
    @ViewState var baseURLDraft = ""
    @ViewState var connectionNote: String?
    @ViewState var keyAccount = "OPENAI_API_KEY"

    var currentProvider: BrainLaunch.Provider { BrainLaunch.provider(named: state.provider) }
    var currentAccount: String? { currentProvider.keyAccount }
    var currentModelInfo: ProviderModel? {
        modelsModel.models.first { $0.id == state.model } ?? ProviderModels.hints(model: state.model)
    }
    var supportsBaseURL: Bool {
        ["opencode-go", "opencode-zen", "opencode-compatible", "openai-compatible"].contains(currentProvider.vendor)
    }
    var supportsReasoning: Bool { currentProvider.vendor.hasPrefix("opencode") || currentProvider.vendor == "openai-compatible" || currentProvider.vendor == "openai" }

    var models: some View {
        Form {
            Section(header: FormHeader("Model")) {
                LabeledContent("Provider") {
                    Picker("Provider", selection: Binding(get: { state.provider }, set: { name in
                        state.provider = name
                        state.model = BrainLaunch.provider(named: name).defaultModel
                        modelsModel.clear()
                        keyDraft = KeychainDraft()
                        connectionNote = nil
                        loadBaseURL()
                        state.brainSettingsChanged()
                    })) {
                        ForEach(BrainLaunch.providers, id: \.name) { provider in
                            Text(provider.name).tag(provider.name)
                        }
                    }.labelsHidden().frame(width: 230)
                }
                if let info = currentModelInfo {
                    LabeledContent("Capabilities") {
                        HStack(spacing: 12) {
                            capability("eye", "Vision", info.vision)
                            capability("waveform", "Streaming", info.streaming && state.providerStreaming)
                            capability("brain", "Reasoning", info.reasoning)
                        }
                    }
                }
                HStack(spacing: 8) {
                    Picker("Model", selection: Binding(get: { state.model }, set: { state.model = $0; state.brainSettingsChanged() })) {
                        if modelsModel.models.isEmpty || !modelsModel.models.contains(where: { $0.id == state.model }) {
                            Text(state.model.isEmpty ? "Type a model ID" : state.model).tag(state.model)
                        }
                        ForEach(modelsModel.models) { m in
                            Text(m.name == m.id ? m.id : "\(m.name) — \(m.id)").tag(m.id)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 280)
                    Button(modelsModel.loading ? "Refreshing…" : "Refresh Models") { refreshModels() }
                        .disabled(modelsModel.loading || currentAccount == nil && !currentProvider.keyOptional && currentProvider.vendor != "ollama")
                }
                TextField("Model ID (free text)", text: Binding(get: { state.model }, set: { state.model = $0 }))
                    .font(T.mono).textFieldStyle(.roundedBorder)
                    .onSubmit { state.brainSettingsChanged() }
                if let error = modelsModel.error {
                    Text(error).font(T.callout).foregroundStyle(P.cutaway)
                } else if let when = modelsModel.lastRefreshed {
                    Text("Fetched \(modelsModel.models.count) model(s) at \(when.formatted(date: .omitted, time: .shortened)).")
                        .font(T.caption).foregroundStyle(P.ink3)
                }
                if supportsBaseURL {
                    HStack(spacing: 8) {
                        TextField("Base URL", text: $baseURLDraft)
                            .font(T.mono).textFieldStyle(.roundedBorder)
                        Button("Apply Base URL") {
                            let v = baseURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            if v.isEmpty { state.providerBaseURLs.removeValue(forKey: currentProvider.vendor) }
                            else { state.providerBaseURLs[currentProvider.vendor] = v }
                            connectionNote = nil
                            refreshModels()
                        }
                    }
                    Text(baseURLHint).font(T.caption).foregroundStyle(P.ink3)
                }
                if supportsReasoning {
                    Picker("Reasoning effort", selection: Binding(get: { state.reasoningEffort }, set: {
                        state.reasoningEffort = $0
                        state.brainSettingsChanged()
                    })) {
                        Text("Model default").tag("")
                        let efforts = currentModelInfo?.efforts ?? []
                        ForEach(efforts.isEmpty ? ["low", "medium", "high"] : efforts, id: \.self) { e in
                            Text(e).tag(e)
                        }
                    }
                    .disabled(currentModelInfo?.reasoning == false)
                }
            }
            if let account = currentAccount {
                Section(header: FormHeader("API key")) {
                    if KeychainStore.has(account: account) && !keyDraft.replacing {
                        LabeledContent("Saved in Keychain") {
                            HStack {
                                Text(account).font(T.mono).foregroundStyle(P.ink2)
                                Button("Replace") { keyDraft.beginReplacement() }
                            }
                        }
                    } else {
                        HStack(spacing: 6) {
                            if revealKey {
                                TextField("Paste the key", text: $keyDraft.value).font(T.mono)
                            } else {
                                SecureField("Paste the key", text: $keyDraft.value)
                            }
                            Button(revealKey ? "Hide" : "Show") { revealKey.toggle() }
                                .accessibilityLabel(revealKey ? "Hide API key" : "Show API key")
                            Button("Save") {
                                if keyDraft.save(using: { KeychainStore.save($0, account: account) }) {
                                    state.keySaved(account: account)
                                    connectionNote = "Saved in Keychain."
                                }
                            }.disabled(!keyDraft.canSave)
                        }
                    }
                    if keyDraft.saveFailed { Text("Could not save to Keychain. Try again.").foregroundStyle(P.cutaway) }
                    if currentProvider.keyOptional {
                        Text("Optional on a local server. Used as a Bearer token when saved; never written to files or logs.")
                            .font(T.caption).foregroundStyle(P.ink3)
                    }
                    Text(currentProvider.keyHint).font(T.caption).foregroundStyle(P.ink3)
                    HStack(spacing: 8) {
                        Button("Test Connection") { testConnection() }
                        if let note = connectionNote ?? state.diagnosticsNote {
                            Text(note).font(T.callout).foregroundStyle(note.lowercased().contains("failed") || note.lowercased().contains("refused") || note.lowercased().contains("unavailable") ? P.cutaway : P.ink2)
                                .lineLimit(2).textSelection(.enabled)
                        }
                    }
                    Text("Keys stay in your login Keychain. Kamfall hands the selected model's key (and the OpenAI key, for voice) only to the brain it starts on this Mac, as that process's environment: never to files or logs.")
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            brainSection
            Section(header: FormHeader("All API keys")) {
                Picker("Key", selection: $keyAccount) {
                    ForEach(BrainLaunch.keyAccounts, id: \.self) { Text($0).font(T.mono) }
                }
                .onChange(of: keyAccount) { _, _ in
                    keyDraft = KeychainDraft()
                }
                if KeychainStore.has(account: keyAccount) && !keyDraft.replacing {
                    LabeledContent("Saved in Keychain") {
                        Button("Replace") { keyDraft.beginReplacement() }
                    }
                } else {
                    HStack {
                        SecureField("Paste the key", text: $keyDraft.value)
                        Button("Save") {
                            if keyDraft.save(using: { KeychainStore.save($0, account: keyAccount) }) {
                                state.keySaved(account: keyAccount)
                            }
                        }.disabled(!keyDraft.canSave)
                    }
                }
                if keyDraft.saveFailed { Text("Could not save to Keychain. Try again.").foregroundStyle(P.cutaway) }
            }
        }
        .onAppear {
            loadBaseURL()
            if modelsModel.models.isEmpty { refreshModels() }
        }
    }

    var baseURLHint: String {
        switch currentProvider.vendor {
        case "opencode-go": return "Official OpenCode Go: https://opencode.ai/inference/go (leave blank for the official endpoint)."
        case "opencode-zen": return "Official OpenCode Zen/Console: https://opencode.ai/inference"
        default: return "OpenAI-compatible endpoint base, e.g. http://127.0.0.1:4096/v1 or https://gateway.example/v1"
        }
    }

    func loadBaseURL() {
        baseURLDraft = state.configuredBaseURL(vendor: currentProvider.vendor) ?? ""
    }

    func refreshModels() {
        let key = currentAccount.flatMap { KeychainStore.read(account: $0) }
        modelsModel.refresh(provider: currentProvider.name, vendor: currentProvider.vendor,
                            baseURL: baseURLDraft.isEmpty ? nil : baseURLDraft, key: key)
    }

    func testConnection() {
        connectionNote = "Testing \(currentProvider.name)…"
        state.testProviderConnection { note in connectionNote = note }
    }

    func capability(_ symbol: String, _ title: String, _ on: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: on ? symbol : "\(symbol).slash").font(.system(size: 10))
            Text(title).font(T.caption)
        }
        .foregroundStyle(on ? P.sky : P.ink3)
        .accessibilityLabel("\(title): \(on ? "supported" : "not supported")")
    }

    var safety: some View { Form { safetySection } }

    var advanced: some View {
        Form {
            Section(header: FormHeader("Planner limits")) {
                Stepper(value: $state.maxTurns, in: 1...100) {
                    LabeledContent("Maximum planner turns") { Text("\(state.maxTurns)").font(T.mono) }
                }
                Stepper(value: $state.modelTimeout, in: 10...600, step: 10) {
                    LabeledContent("Model response timeout") { Text("\(Int(state.modelTimeout)) s").font(T.mono) }
                }
                Stepper(value: $state.firstTokenTimeout, in: 3...60, step: 1) {
                    LabeledContent("First-token timeout") { Text("\(Int(state.firstTokenTimeout)) s").font(T.mono) }
                }
                Stepper(value: $state.connectTimeout, in: 5...120, step: 5) {
                    LabeledContent("Connection timeout") { Text("\(Int(state.connectTimeout)) s").font(T.mono) }
                }
                Stepper(value: $state.maxTransientRetries, in: 0...5) {
                    LabeledContent("Transient model retries") { Text("\(state.maxTransientRetries)").font(T.mono) }
                }
                Stepper(value: $state.maxNoProgress, in: 1...10) {
                    LabeledContent("No-progress attempts before breaker") { Text("\(state.maxNoProgress)").font(T.mono) }
                }
                Stepper(value: $state.maxOutputTokens, in: 0...32000, step: 500) {
                    LabeledContent("Max output tokens") { Text(state.maxOutputTokens == 0 ? "Planner default" : "\(state.maxOutputTokens)").font(T.mono) }
                }
                Toggle("Stream responses (recommended)", isOn: $state.providerStreaming)
                Text("Changes apply to the next task and restart the brain Kamfall started. Verification, cancellation and the safety gate are never bypassed by faster settings.")
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            Section(header: FormHeader("Diagnostics")) {
                HStack(spacing: 8) {
                    Button("View Logs") { state.viewLogs() }
                    Button("Export Sanitised Diagnostics") { _ = state.exportSanitisedDiagnostics() }
                    Button("Clear Logs") { state.clearLogs() }
                }
                HStack(spacing: 8) {
                    Button("Test Provider Connection") { state.testProviderConnection() }
                    Button("Check Permissions") { _ = state.checkPermissionsNow() }
                    Button("Restart Brain") { state.restartBrain() }
                }
                if let note = state.diagnosticsNote {
                    Text(note).font(T.callout).foregroundStyle(P.ink2).textSelection(.enabled)
                }
                Text("Logs are local and owner-only (last \(BrainLogs.kept + 1) brain logs kept). Typed text, screenshots, audio and API keys are never written by default; exported diagnostics are scrubbed of keys and quoted text.")
                    .font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }

    var privacy: some View {
        Form {
            Section(header: FormHeader("What leaves your Mac")) {
                Picker("Share", selection: $state.captureMode) {
                    Text("Whole screen").tag(CaptureMode.screen)
                    Text("Private mode: one app").tag(CaptureMode.app)
                }
                if state.captureMode == .app {
                    Picker("App to share", selection: $state.privateApp) {
                        Text("Pick an app").tag("")
                        ForEach(Self.appChoices(state.privateApp), id: \.self) { Text($0).tag($0) }
                    }
                }
                Text(state.sendingText + ".").font(T.callout).foregroundStyle(P.ink2)
                Text(state.captureMode == .screen
                     ? "Every window on the display you are using streams to the model while Kamfall runs, plus your voice and the text of the app you are using."
                     : "Only that app's windows are sent; everything else is blacked out, and Kamfall reads and acts in that app only.")
                    .font(T.callout).foregroundStyle(P.ink2)
                if state.companion.memoryEnabled {
                    Text(state.shownRecipients.isEmpty ? Disclosure.memoryLocal : Disclosure.memorySent)
                        .font(T.callout).foregroundStyle(P.ink2)
                }
                if appNotes.answer.enabled, !appNotes.answer.apps.isEmpty {
                    Text(Disclosure.appNotesLine(recipient: state.notesRecipient))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Section(header: FormHeader("What the model sees")) {
                Toggle("Let the model see Kamfall", isOn: $state.letModelSeeFreefall)
                Text("Off: the buddy, pills, popover and windows are hidden from screen capture. Leave off for reliable screen reading; on includes Kamfall's overlay in screenshots.").font(T.callout).foregroundStyle(P.ink2)
                Toggle("Hide password managers", isOn: $state.hidePasswordManagers)
                Text("On: the visible part of 1Password, Bitwarden, KeePassXC, Dashlane, LastPass, Proton Pass, Keychain Access, Passwords and password prompt windows is black in every frame. Browser extension popups are not covered.")
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            memorySection
            appNotesSection
            Section(header: FormHeader("Permissions")) {
                let granted = state.currentPermissions()
                permissionRow("Screen Recording", granted.screenRecordingWorks) {
                    PermissionsModel.open("Privacy_ScreenCapture")
                }
                permissionRow(ControlPermission.name(), granted.accessibility) {
                    PermissionsModel.open("Privacy_Accessibility")
                }
                if let note = ControlPermission.note() {
                    Text(note).font(T.callout).foregroundStyle(P.ink2)
                }
                if let stale = InputReadiness.staleGrantNote(granted) {
                    Text(stale).font(T.callout).foregroundStyle(P.ink2)
                }
                permissionRow("Microphone", mic.status == .authorized,
                              button: mic.status == .notDetermined ? "Allow" : "Open") {
                    Task { await mic.resolve { PermissionsModel.open("Privacy_Microphone") } }
                }
                .disabled(mic.requesting)
                .onAppear { mic.refresh() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    mic.refresh()
                }
            }
        }
    }

    /// Running apps for the Private mode picker, keeping the saved one listed.
    static func appChoices(_ saved: String) -> [String] {
        var apps = AppState.shareableApps()
        if !saved.isEmpty, !apps.contains(saved) { apps.insert(saved, at: 0) }
        return apps
    }

    func permissionRow(_ name: String, _ ok: Bool, button: String = "Open", action: @escaping () -> Void) -> some View {
        LabeledContent(name) {
            HStack {
                Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(ok ? P.landed : P.ink3)
                Button(button, action: action)
            }
        }
    }

    var shortcuts: some View {
        Form {
            Section(header: FormHeader("Keys")) {
                LabeledContent("Push to talk (hold)") {
                    ShortcutRecorder(current: state.companion.talk, others: [state.companion.stop, state.companion.open],
                                     clearable: false) { s in
                        if let s { state.companion.talk = s }
                    }
                }
                LabeledContent("Open the command box") {
                    ShortcutRecorder(current: state.companion.open, others: [state.companion.talk, state.companion.stop],
                                     clearable: true) { s in
                        state.companion.open = s
                    }
                }
                if let note = state.openShortcutNote { Text(note).font(T.callout).foregroundStyle(P.cutaway) }
                LabeledContent("Stop everything") { Keycap(text: "Esc Esc") }
                LabeledContent("Also stop with") {
                    ShortcutRecorder(current: state.companion.stop, others: [state.companion.talk, state.companion.open],
                                     clearable: true) { s in
                        state.companion.stop = s
                    }
                }
                LabeledContent("Confirm / cancel") { HStack { Keycap(text: "Return"); Keycap(text: "Esc") } }
                if let note = state.shortcutNote { Text(note).font(T.callout).foregroundStyle(P.cutaway) }
                Text("Esc twice always stops everything and cannot be changed. Shortcuts macOS already uses (Spotlight, screenshots, app switching and others) are refused.")
                    .font(T.callout).foregroundStyle(P.ink2)
                if state.companion.talk != .defaultTalk {
                    Button("Restore ⌃Space") { state.companion.talk = .defaultTalk }.buttonStyle(LinkButton())
                }
            }
        }
    }

    @ViewState var microphoneList: [AudioInputDevice] = []

    var voice: some View {
        Form {
            Section(header: FormHeader("Voice")) {
                Picker("Microphone", selection: Binding(get: { state.companion.microphoneUID ?? "" },
                                                        set: { state.companion.microphoneUID = $0.isEmpty ? nil : $0 })) {
                    Text("System default").tag("")
                    ForEach(microphoneList) { Text($0.name).tag($0.uid) }
                    if let uid = state.companion.microphoneUID, MicrophoneChoice.resolve(uid: uid, in: microphoneList) == nil {
                        Text("Not connected (system default)").tag(uid)
                    }
                }
                LabeledContent("Format") { Text("24 kHz mono, 40 ms chunks").font(T.mono).foregroundStyle(P.ink2) }
                Text("The microphone opens while you hold the talk keys, and stays open while Live is on. A chosen microphone that is unplugged falls back to the system default.")
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            Section(header: FormHeader("Speech to text")) {
                Toggle(isOn: Binding(get: { state.voiceLocal }, set: { on in state.setVoiceLocal(on) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Voice stays on this Mac")
                        Text("Your speech is turned into text by a Whisper server on this Mac (\(BrainLaunch.Voice.localURL)), never sent to a cloud service. The text of your request still goes to the model you picked. Live mode stays off while this is on, because it streams your voice to its model. Set up the server once: the README section Voice that stays on your Mac.")
                            .font(T.callout).foregroundStyle(P.ink2)
                        if let m = LocalSpeechModel.named(state.speechModel) {
                            // The model wins over this switch, so off here does not mean Live can start.
                            Text("\(m.name) is picked below, in Speech recognition. Live mode stays off while it is, even with this switch off.")
                                .font(T.callout).foregroundStyle(P.ink2)
                        }
                    }
                }
                Picker("Language", selection: Binding(get: { state.voiceLanguage }, set: { code in
                    state.voiceLanguage = code
                    state.brainSettingsChanged()
                })) {
                    ForEach(BrainLaunch.Voice.languages, id: \.code) { Text($0.name).tag($0.code) }
                }
                Text("The language you speak. It goes to speech to text and tells the model how to read your request. Applies to the brain Kamfall starts.")
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            SpeechRecognitionSection(state: state)
            Section(header: FormHeader("Captions under the pointer")) {
                Toggle(isOn: $state.captionsOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Show captions under the pointer")
                        Text("Your words while you speak, the step in progress, and the answer or outcome line.")
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Toggle(isOn: $state.liveCaptionsOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Live captions while holding the key")
                        Text("Partial words appear while you speak (local speech models). Turns off for the session if a pass is slow.")
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                .disabled(!state.captionsOn)
            }
            Section(header: FormHeader("Spoken replies")) {
                Toggle(isOn: $state.voiceOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Speak replies")
                        Text("Off by default. Answers are always written on screen; this reads them out loud too.")
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Picker("Voice engine", selection: $state.voiceEngine) {
                    Text("On this Mac").tag(SpeechSettings.Engine.system)
                    Text("OpenAI (cloud)").tag(SpeechSettings.Engine.openai)
                }
                .disabled(!state.voiceOn)
                .onChange(of: state.voiceEngine) { _, _ in state.voiceName = "" }
                Picker("Voice", selection: $state.voiceName) {
                    Text("Default").tag("")
                    if state.voiceEngine == .system {
                        ForEach(SystemSpeech.voices, id: \.id) { v in Text(v.name).tag(v.id) }
                    } else {
                        ForEach(SpeechSettings.cloudVoices, id: \.self) { Text($0.capitalized).tag($0) }
                    }
                }
                .disabled(!state.voiceOn)
                HStack {
                    Text("Rate").accessibilityHidden(true)
                    Spacer()
                    Text("Slow").font(T.caption).foregroundStyle(P.ink3)
                    Slider(value: $state.voiceRate, in: 0...1).frame(width: 150)
                        .accessibilityLabel("Speech rate")
                    Text("Fast").font(T.caption).foregroundStyle(P.ink3)
                }
                .disabled(!state.voiceOn)
                LabeledContent("Test") {
                    Button("Play a test reply") { state.playTestReply() }
                        .accessibilityHint("Speaks one sample line in the chosen voice. No microphone needed.")
                }
                .disabled(!state.voiceOn)
                Text(state.voiceEngine == .system
                     ? "Spoken on this Mac: no key, nothing leaves your computer. The talk keys or Esc stop it at once."
                     : (KeychainStore.has(account: "OPENAI_API_KEY")
                        ? "Each reply's text goes to OpenAI with your OpenAI key and plays as it streams. The talk keys or Esc stop it at once."
                        : "Needs an OpenAI key (Settings > Models). Until then replies are spoken on this Mac."))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
        }
        .onAppear { microphoneList = state.microphones.inputDevices() }
    }

    @ViewState var launchAtLogin = false
    @ViewState var launchNote: String?

    var startupSection: some View {
        Section(header: FormHeader("Startup")) {
            Toggle(isOn: Binding(get: { launchAtLogin }, set: { on in
                state.loginItem.set(on)
                launchAtLogin = state.loginItem.isOn
                launchNote = state.loginItem.note
            })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Open Kamfall at login")
                    if let launchNote {
                        Text(launchNote).font(T.callout).foregroundStyle(P.ink2)
                    }
                }
            }
            Toggle(isOn: $state.updateDaily) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Check for updates once a day")
                    Text("Asks GitHub for a newer signed release and only tells you; nothing downloads without your OK. Off: Kamfall checks only when you pick Check for Updates in the menu-bar icon's right-click menu.")
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
        }
        .onAppear {
            launchAtLogin = state.loginItem.isOn
            launchNote = state.loginItem.note
        }
    }

    @ViewState var memoryContents = MemoryStore.Contents()

    var memorySection: some View {
        Section(header: FormHeader("Memory")) {
            Toggle(isOn: $state.companion.memoryEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Remember my recent tasks and preferences")
                    Text("Kept only on this Mac in ~/.freefall/memory.json (readable by you alone). A short summary goes to the model you picked with each request, so it plans with your context. Nothing else leaves the Mac.")
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            if memoryContents.isEmpty {
                Text("Nothing remembered yet.").font(T.callout).foregroundStyle(P.ink3)
            } else {
                ForEach(memoryContents.preferences) { e in
                    LabeledContent("Preference") { Text(e.text).font(T.callout).lineLimit(2).textSelection(.enabled) }
                }
                ForEach(memoryContents.tasks) { e in
                    LabeledContent("Task") { Text(e.text).font(T.callout).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
                }
            }
            Button("Clear memory") {
                state.clearMemory()
                memoryContents = state.memory.load()
            }
            .disabled(memoryContents.isEmpty)
        }
        .onAppear { memoryContents = state.memory.load() }
    }

    /// Per-app notes (#143): the brain keeps them and sends an app's notes
    /// only while that app is the one Freefall works in or the one in front.
    var appNotesSection: some View {
        Section(header: FormHeader("Notes for one app")) {
            Text("Instructions the model follows in one app only, such as how to sign emails in your mail app. An app's notes are sent only with requests while that app is the one Kamfall works in or the one in front, never for other apps. They never turn confirmations off.")
                .font(T.callout).foregroundStyle(P.ink2)
            Text(Disclosure.appNotesLine(recipient: state.notesRecipient)).font(T.callout).foregroundStyle(P.ink2)
            if !appNotes.answer.enabled {
                Text("Notes are off in the brain's config (app_notes = false), so none are sent.")
                    .font(T.callout).foregroundStyle(P.ink3)
            }
            ForEach(appNotes.answer.appNames, id: \.self) { app in
                LabeledContent(app) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            // Keyed by position, never by the text: two equal notes
                            // would make SwiftUI log a fault that quotes them.
                            ForEach(Array((appNotes.answer.apps[app] ?? []).enumerated()), id: \.offset) { _, line in
                                Text(line).font(T.callout).lineLimit(2).textSelection(.enabled)
                            }
                        }
                        Button("Remove") { removeNotesApp = app }
                            .disabled(appNotes.working)
                    }
                }
            }
            Picker("App", selection: $noteApp) {
                Text("Choose a running app").tag("")
                ForEach(appNotes.choices, id: \.self) { Text($0).tag($0) }
            }
            TextField("Note", text: $noteText, prompt: Text("One line, up to 200 characters"))
            Button("Add note") {
                appNotes.add(app: noteApp, note: noteText) { ok in if ok { noteText = "" } }
            }
            .disabled(appNotes.working || noteApp.isEmpty || noteText.trimmingCharacters(in: .whitespaces).isEmpty)
            if let why = appNotes.error { Text(why).font(T.callout).foregroundStyle(.red) }
        }
        .confirmationDialog(
            "Remove all notes for \(removeNotesApp ?? "this app")?",
            isPresented: Binding(get: { removeNotesApp != nil }, set: { if !$0 { removeNotesApp = nil } }),
            titleVisibility: .visible
        ) {
            Button("Remove all notes", role: .destructive) {
                if let app = removeNotesApp { appNotes.remove(app: app) }
                removeNotesApp = nil
            }
            Button("Cancel", role: .cancel) { removeNotesApp = nil }
        } message: {
            Text("Every note for this app is deleted. This cannot be undone.")
        }
        .onAppear {
            appNotes.refreshChoices()
            appNotes.refresh()
        }
    }

    var about: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    DropMark(size: 36)
                    VStack(alignment: .leading) {
                        Text("Kamfall").font(T.title)
                        Text("Version \(Freefall.version). Local-first, model-agnostic. Based on Freefall (MIT).").font(T.callout).foregroundStyle(P.ink2)
                    }
                }
            }
            Section(header: FormHeader("Something not working?")) {
                HStack {
                    Button("Copy a report") { reportNote = state.pasteboard.write(state.diagnosticReport()) ? "Copied" : "Could not copy" }
                    if let reportNote { Text(reportNote).font(T.caption).foregroundStyle(P.ink2) }
                }
                Text(DiagnosticReport.contents).font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }
}
