import FreefallClient
import FreefallCore
import SwiftUI

/// Kamfall's main window: one command bar, honest controls and a compact
/// activity list. Starting a task steps this window aside so the model sees
/// the real screen; it returns when the task is done or stopped.
struct MainWindowView: View {
    @ObservedObject var state: AppState
    var openSettings: () -> Void = {}
    var openHistory: () -> Void = {}
    @ViewState private var command: String = ""
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(P.hairline)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    composerCard
                    activityCard
                    recentCard
                }
                .padding(16)
                .frame(maxWidth: 780)
                .frame(maxWidth: .infinity)
            }
            Divider().overlay(P.hairline)
            footer
        }
        .background(P.surface)
        .frame(minWidth: 680, idealWidth: 720, minHeight: 540, idealHeight: 580)
        .onAppear { command = state.draft; inputFocused = true }
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 10) {
            DropMark(size: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text("Kamfall").font(.system(size: 16, weight: .semibold)).foregroundStyle(P.ink)
                Text("\(state.provider) · \(state.model)")
                    .font(T.caption).foregroundStyle(P.ink2).lineLimit(1)
            }
            Spacer()
            HStack(spacing: 5) {
                Circle().fill(statusColor).frame(width: 7, height: 7)
                Text(statusText).font(T.caption).foregroundStyle(P.ink2).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Status: \(statusText)")
            if !permissionsOK {
                Button(action: openSettings) {
                    Label("Permissions", systemImage: "exclamationmark.shield")
                        .font(T.caption).foregroundStyle(P.hold)
                }
                .buttonStyle(.plain)
                .help(permissionHelp)
            }
            Button(action: openSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 14)).foregroundStyle(P.ink2)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
            .keyboardShortcut(",", modifiers: .command)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(P.surfaceSunken)
    }

    private var permissionsOK: Bool {
        let p = state.currentPermissions()
        return p.screenRecordingWorks && p.accessibility && p.microphone == .allowed
    }

    private var permissionHelp: String {
        let p = state.currentPermissions()
        return "Screen Recording: \(p.screenRecordingWorks ? "on" : "off"), Accessibility: \(p.accessibility ? "on" : "off"), Microphone: \(p.microphone.rawValue). Open Settings > Privacy to fix."
    }

    private var statusColor: Color {
        switch state.status {
        case .connected:
            if state.isPaused { return P.hold }
            if state.current != nil { return P.sky }
            if state.transcribing { return P.sky }
            return P.landed
        case .connecting: return P.hold
        case .unreachable: return P.cutaway
        case .off: return P.ink3
        }
    }

    private var statusText: String {
        switch state.status {
        case .off: return "Offline"
        case .connecting: return "Connecting…"
        case .unreachable: return "Not reachable"
        case .connected:
            if state.transcribing { return "Transcribing…" }
            if state.isPaused { return "Paused" }
            if state.current != nil {
                switch state.label {
                case .waiting: return "Waiting for you"
                case .working: return "Working"
                case .thinking: return "Thinking"
                case .listening: return "Listening"
                default: return "Running"
                }
            }
            return "Ready"
        }
    }

    // MARK: composer & controls

    private var hasActiveWork: Bool {
        state.isRunning || state.listening || state.transcribing || state.isPaused
    }

    private var trimmedCommand: String {
        command.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var composerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    state.listening ? state.stopListening() : state.startListening()
                } label: {
                    Image(systemName: state.listening ? "stop.fill" : "mic.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(state.listening ? P.cutaway : P.sky))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(state.listening ? "Stop voice input" : "Voice input")
                .help(state.listening ? "Stop listening" : "Click or hold \(state.companion.talk.display) to talk")

                TextField("Tell Kamfall what to do…", text: $command)
                    .textFieldStyle(.plain)
                    .font(T.body)
                    .foregroundStyle(P.ink)
                    .focused($inputFocused)
                    .onSubmit { start() }

                Button("Start") { start() }
                    .buttonStyle(PrimaryButton())
                    .disabled(trimmedCommand.isEmpty || state.isRunning)
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(7)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.field).fill(P.surfaceSunken))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.field)
                .stroke(inputFocused ? P.sky.opacity(0.65) : P.hairline, lineWidth: inputFocused ? 1.5 : 0.5))

            HStack(spacing: 8) {
                ModeSegments(mode: $state.mode, driveAllowed: state.driveConsent)
                    .frame(minWidth: 320, maxWidth: 380)
                Spacer(minLength: 8)
                Button {
                    state.stopAutomation()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .buttonStyle(DangerButton(urgent: hasActiveWork))
                .keyboardShortcut(".", modifiers: .command)
                .help("Emergency stop: cancels the plan, releases held keys, stops capture/mic and dismisses overlays.")
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(P.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(P.hairline, lineWidth: 0.5))
    }

    // MARK: activity

    private var activityCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            if hasActiveWork || state.heardText != nil {
                HStack(spacing: 12) {
                    indicator("Screen", on: state.status == .connected)
                    indicator("Mic", on: state.listening || state.live)
                    indicator("Acting", on: state.isRunning && (state.label == .working || state.label == .thinking))
                    Spacer()
                    if let heard = state.heardText, !heard.isEmpty, state.transcribing || state.current != nil {
                        Text("Heard: \(heard)")
                            .font(T.caption).foregroundStyle(P.ink3).lineLimit(1)
                            .help(heard)
                    }
                }
                Divider().overlay(P.hairline)
            }
            activityBody
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(P.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(P.hairline, lineWidth: 0.5))
    }

    private func indicator(_ title: String, on: Bool) -> some View {
        HStack(spacing: 5) {
            Circle().fill(on ? P.sky : P.ink3.opacity(0.35)).frame(width: 6, height: 6)
            Text(title).font(T.caption).foregroundStyle(on ? P.ink : P.ink3)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title): \(on ? "active" : "inactive")")
    }

    @ViewBuilder private var activityBody: some View {
        if let t = state.current {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.title).font(T.headline).foregroundStyle(P.ink).lineLimit(2)
                        Text(t.steps.isEmpty ? "Planning…" : "\(t.steps.count) step\(t.steps.count == 1 ? "" : "s")")
                            .font(T.caption).foregroundStyle(P.ink3)
                    }
                    Spacer(minLength: 8)
                    Button("Pause") { state.pauseAutomation() }
                        .buttonStyle(SecondaryButton())
                        .help("Pause this task and keep it ready to resume from a fresh screen.")
                }
                if !t.steps.isEmpty {
                    VStack(spacing: 4) {
                        ForEach(Array(t.steps.enumerated()), id: \.1.id) { i, s in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                StepGlyph(status: s.status)
                                Text("\(i + 1). \(s.text)").font(T.callout).foregroundStyle(P.ink).lineLimit(2)
                                Spacer(minLength: 8)
                                if s.totalMs > 0 {
                                    Text(String(format: "%.1f s", s.totalMs / 1000))
                                        .font(T.mono.monospacedDigit()).foregroundStyle(P.ink3)
                                }
                            }
                            .help(s.line)
                        }
                    }
                }
            }
        } else if state.transcribing {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Transcribing your voice…").font(T.callout).foregroundStyle(P.ink2)
            }
        } else if state.isPaused, let title = state.pausedTaskTitle {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Paused: \(title)").font(T.headline).foregroundStyle(P.hold).lineLimit(2)
                    Text("Resume continues from the current screen, or clear it to start fresh.")
                        .font(T.caption).foregroundStyle(P.ink3)
                }
                Spacer(minLength: 8)
                Button("Clear") { state.stopAutomation() }
                    .buttonStyle(SecondaryButton())
                Button("Resume") { state.resumeAutomation() }
                    .buttonStyle(PrimaryButton())
            }
        } else if let a = state.answer {
            Text(a).font(T.callout).foregroundStyle(state.answerIsProblem ? P.cutaway : P.ink)
                .textSelection(.enabled)
        } else {
            Text("Ready. Type a command, or hold \(state.companion.talk.display) to talk.")
                .font(T.callout).foregroundStyle(P.ink3)
        }
    }

    // MARK: recent

    private var recentCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionHeader(text: "RECENT TASKS")
                Button("History", action: openHistory).buttonStyle(LinkButton())
            }
            if state.recent.isEmpty {
                Text("Finished tasks appear here.").font(T.callout).foregroundStyle(P.ink3)
            } else {
                ForEach(state.recent) { t in
                    HStack(spacing: 8) {
                        StepGlyph(status: t.landed ? .done : .failed)
                        Text(t.title).font(T.callout).foregroundStyle(P.ink).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(t.mode).font(T.caption).foregroundStyle(P.ink3)
                        Text(t.started.formatted(date: .omitted, time: .shortened))
                            .font(T.caption).foregroundStyle(P.ink3)
                    }
                    .frame(height: 22)
                    .contentShape(Rectangle())
                    .onTapGesture { command = t.title; inputFocused = true }
                    .help("Click to put this task in the command field.")
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(P.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(P.hairline, lineWidth: 0.5))
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(state.sendingText + ".")
                .font(T.caption).foregroundStyle(P.ink2).lineLimit(1)
                .help(state.sendingText)
            Spacer(minLength: 8)
            Button("Command box") { state.openCommandBox?() }.buttonStyle(LinkButton())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(P.surfaceSunken)
    }

    private func start() {
        let text = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        state.draft = text
        state.startAutomation(text)
        command = ""
    }
}

/// Emergency stop button: calm subtle outline when idle, bold red when active.
struct DangerButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var urgent: Bool = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(urgent ? Color.white : P.cutaway)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background {
                if urgent {
                    RoundedRectangle(cornerRadius: Theme.Radius.button)
                        .fill(configuration.isPressed ? Color.red.opacity(0.78) : Color.red.opacity(enabled ? 0.96 : 0.4))
                } else {
                    RoundedRectangle(cornerRadius: Theme.Radius.button)
                        .fill(configuration.isPressed ? P.cutaway.opacity(0.16) : P.surface)
                }
            }
            .overlay {
                if !urgent {
                    RoundedRectangle(cornerRadius: Theme.Radius.button)
                        .stroke(P.cutaway.opacity(0.42), lineWidth: 0.75)
                }
            }
    }
}
