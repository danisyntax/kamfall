import FreefallClient
import FreefallCore
import SwiftUI

/// Kamfall's main window: command input, voice, Start/Pause/Resume/Stop,
/// live status, provider summary, automation mode, execution timeline,
/// recent tasks, settings and permission/connection indicators.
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
                VStack(alignment: .leading, spacing: 14) {
                    commandCard
                    statusRow
                    timelineCard
                    recentCard
                }
                .padding(18)
            }
            Divider().overlay(P.hairline)
            footer
        }
        .background(P.surface)
        .frame(minWidth: 680, idealWidth: 820, minHeight: 520, idealHeight: 640)
        .onAppear { command = state.draft; inputFocused = true }
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 10) {
            DropMark(size: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text("Kamfall").font(.system(size: 17, weight: .semibold)).foregroundStyle(P.ink)
                Text("\(state.provider) · \(state.model)")
                    .font(T.caption).foregroundStyle(P.ink2).lineLimit(1)
            }
            Spacer()
            connectionPill
            permissionPill
            Button(action: openSettings) {
                Label("Settings", systemImage: "gearshape")
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
            .keyboardShortcut(",", modifiers: .command)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(P.surfaceSunken)
    }

    private var connectionPill: some View {
        let (text, color): (String, Color) = {
            switch state.status {
            case .connected: return ("Connected", P.landed)
            case .connecting: return ("Connecting", P.hold)
            case .unreachable: return ("Not reachable", P.cutaway)
            case .off: return ("Offline", P.ink3)
            }
        }()
        return HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(T.caption).foregroundStyle(P.ink2)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Capsule().fill(P.surface))
        .overlay(Capsule().stroke(P.hairline, lineWidth: 0.5))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Brain connection: \(text)")
    }

    private var permissionPill: some View {
        let p = state.currentPermissions()
        let ok = p.screenRecordingWorks && p.accessibility && p.microphone == .allowed
        return HStack(spacing: 4) {
            Image(systemName: ok ? "checkmark.shield.fill" : "exclamationmark.shield")
                .font(.system(size: 10))
            Text(ok ? "Permissions OK" : "Check permissions").font(T.caption)
        }
        .foregroundStyle(ok ? P.landed : P.hold)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Capsule().fill(P.surface))
        .overlay(Capsule().stroke(P.hairline, lineWidth: 0.5))
        .help("Screen Recording: \(p.screenRecordingWorks ? "on" : "off"), Accessibility: \(p.accessibility ? "on" : "off"), Microphone: \(p.microphone.rawValue). Open Settings > Privacy to fix.")
    }

    // MARK: command

    private var commandCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button {
                    state.listening ? state.stopListening() : state.startListening()
                } label: {
                    Image(systemName: state.listening ? "stop.circle.fill" : "mic.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(state.listening ? P.cutaway : P.sky))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(state.listening ? "Stop voice input" : "Voice input")
                .help(state.listening ? "Stop listening" : "Hold \(state.companion.talk.display) or click to talk")
                TextField("Tell Kamfall what to do…", text: $command)
                    .textFieldStyle(.plain)
                    .font(T.body)
                    .foregroundStyle(P.ink)
                    .focused($inputFocused)
                    .onSubmit { start() }
                Button("Start") { start() }.buttonStyle(PrimaryButton())
                    .disabled(command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || state.isRunning)
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.field).fill(P.surfaceSunken))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.field)
                .stroke(inputFocused ? P.sky.opacity(0.7) : P.hairline, lineWidth: inputFocused ? 1.5 : 0.5))

            HStack(spacing: 8) {
                Button("Start") { start() }.buttonStyle(PrimaryButton())
                    .disabled(command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || state.isRunning)
                Button("Pause") { state.pauseAutomation() }.buttonStyle(SecondaryButton())
                    .disabled(!state.isRunning)
                    .help("Stop the active plan immediately; Resume asks again from the fresh screen.")
                Button("Resume") { state.resumeAutomation() }.buttonStyle(SecondaryButton())
                    .disabled(!state.isPaused)
                Button {
                    state.stopAutomation()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .buttonStyle(DangerButton())
                .keyboardShortcut(".", modifiers: .command)
                .help("Emergency stop: cancels the plan, stops capture/mic, releases held keys and dismisses overlays (Esc twice also stops).")
                Spacer()
                Text("Stop shortcut: Esc Esc\(state.companion.stop.map { " or \($0.display)" } ?? "")")
                    .font(T.caption).foregroundStyle(P.ink3)
            }
            HStack(spacing: 8) {
                Text("Mode").font(T.caption).foregroundStyle(P.ink3)
                ModeSegments(mode: $state.mode, driveAllowed: state.driveConsent).frame(width: 330)
                Spacer()
                if let paused = state.pausedTaskTitle {
                    Text("Paused: \(paused)").font(T.caption).foregroundStyle(P.hold).lineLimit(1)
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(P.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(P.hairline, lineWidth: 0.5))
    }

    // MARK: live status

    private var statusRow: some View {
        HStack(spacing: 10) {
            statusChip(icon: "eye.fill", title: "Observing screen", on: state.status == .connected)
            statusChip(icon: "mic.fill", title: "Listening to microphone", on: state.listening || state.live)
            statusChip(icon: "cursorarrow.rays", title: "Controlling computer",
                       on: state.isRunning && (state.label == .working || state.label == .thinking))
            Spacer()
            if let label = state.label.word.isEmpty ? nil : state.label.word {
                Text(label).font(T.caption).foregroundStyle(P.ink2)
            }
        }
    }

    private func statusChip(icon: String, title: String, on: Bool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10, weight: .semibold))
            Text(title).font(T.caption)
        }
        .foregroundStyle(on ? .white : P.ink2)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background(Capsule().fill(on ? P.sky : P.surfaceSunken))
        .overlay(Capsule().stroke(on ? Color.clear : P.hairline, lineWidth: 0.5))
        .accessibilityLabel("\(title): \(on ? "active" : "inactive")")
    }

    // MARK: timeline / recent

    private var timelineCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(text: "LIVE TASK", trailing: state.current.map { AnyView(Text($0.state).font(T.caption).foregroundStyle(P.ink3)) })
            if let t = state.current {
                Text(t.title).font(T.headline).foregroundStyle(P.ink)
                if t.steps.isEmpty {
                    Text("Planning…").font(T.callout).foregroundStyle(P.ink3)
                } else {
                    VStack(spacing: 6) {
                        ForEach(Array(t.steps.enumerated()), id: \.1.id) { i, s in
                            HStack(alignment: .top, spacing: 8) {
                                StepGlyph(status: s.status)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("\(i + 1). \(s.text)").font(T.callout).foregroundStyle(P.ink).lineLimit(2)
                                    Text(s.line).font(T.mono).foregroundStyle(P.ink3).lineLimit(1)
                                }
                                Spacer()
                                if s.totalMs > 0 {
                                    Text(String(format: "%.2fs", s.totalMs / 1000))
                                        .font(T.mono).foregroundStyle(P.ink3)
                                }
                            }
                        }
                    }
                }
            } else if let a = state.answer {
                Text(a).font(T.callout).foregroundStyle(state.answerIsProblem ? P.cutaway : P.ink)
                    .textSelection(.enabled)
            } else {
                Text(state.isPaused ? "Paused. Press Resume to continue from the current screen." : "No active task. Type a command or use Voice input.")
                    .font(T.callout).foregroundStyle(P.ink3)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(P.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).stroke(P.hairline, lineWidth: 0.5))
    }

    private var recentCard: some View {
        VStack(alignment: .leading, spacing: 8) {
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
                        Spacer()
                        Text(t.mode).font(T.caption).foregroundStyle(P.ink3)
                        Text(t.started.formatted(date: .omitted, time: .shortened))
                            .font(T.caption).foregroundStyle(P.ink3)
                    }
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
            Text(state.sendingText).font(T.caption).foregroundStyle(P.ink2).lineLimit(1)
            Spacer()
            Button("Command box") { state.openCommandBox?() }.buttonStyle(LinkButton())
            if state.keepRunningOnClose {
                Label("Runs in background while window is closed", systemImage: "eye.fill")
                    .font(T.caption).foregroundStyle(P.hold)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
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

/// Red emergency stop button (conventional danger colour, never the sky accent).
struct DangerButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.button)
                .fill(configuration.isPressed ? Color.red.opacity(0.75) : Color.red))
    }
}
