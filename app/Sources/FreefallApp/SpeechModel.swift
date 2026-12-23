import Foundation
import FreefallClient
import FreefallCore
import SwiftUI

/// The on-device speech models: asks the brain's `speech-model` command to
/// check, download or remove them, one at a time, and follows its output.
/// The states live in `SpeechInstall` (FreefallCore), which is tested.
/// Used by Settings > Voice and by the Voice step of onboarding.
final class SpeechModels: ObservableObject {
    @Published private(set) var flow = SpeechInstall()
    @Published var available = true
    @Published var needsRuntime = false  // this brain has no local-stt extra: nothing to download into
    @Published private(set) var removing: String?  // the model being removed
    @Published private(set) var removalErrors: [String: String] = [:]  // why the last remove failed, by model
    @Published private(set) var paused = false
    @Published private(set) var downloadDone: Double = 0
    @Published private(set) var downloadTotal: Double = 0
    @Published private(set) var downloadSpeed: Double = 0  // bytes per second
    @Published private(set) var downloadETA: Double = 0  // seconds
    @Published private(set) var storageBytes: Int64 = 0
    private var process: Process?
    /// The brain's command line for `speech-model ...`; a fake tool in tests.
    var tool: ([String]) throws -> (executable: String, arguments: [String]) = {
        let c = try BrainProcess.tool($0)
        return (c.executable, c.arguments)
    }

    init(preview: SpeechInstall? = nil) {
        if let preview { flow = preview }
    }

    func state(_ id: String) -> SpeechModelState { flow.state(id) }
    /// The model being downloaded or removed.
    var working: String? { flow.working ?? removing }

    func refresh() {
        needsRuntime = false
        run(["status"]) { [weak self] line in
            if line == "unavailable" { self?.available = false }
            if line == "needs-runtime" { self?.needsRuntime = true }
            if line.hasPrefix("storage "), let b = Int64(line.dropFirst(8)) { self?.storageBytes = b }
            if LocalSpeechModel.status(line: line) != nil { self?.available = true; self?.flow.status(line: line) }
        } end: { _ in }
    }

    /// Downloads one model (only when the user picked it); `done` gets it once ready.
    func install(_ id: String, then done: @escaping () -> Void) {
        guard process == nil, flow.begin(id) else { return }
        removalErrors[id] = nil
        paused = false
        downloadDone = 0; downloadTotal = 0; downloadSpeed = 0; downloadETA = 0
        run(["install", id]) { [weak self] line in
            guard let self else { return }
            if line.hasPrefix("stats ") {
                let f = line.split(separator: " ").dropFirst().compactMap { Double($0) }
                if f.count == 4 {
                    self.downloadDone = f[0]; self.downloadTotal = f[1]
                    self.downloadSpeed = f[2]; self.downloadETA = f[3]
                }
                return
            }
            self.flow.install(line: line)
        } end: { [weak self] _ in
            guard let self else { return }
            self.paused = false
            let ready = self.flow.ended()
            if ready == id {
                self.storageBytes += Int64(max(0, self.downloadTotal))
                done()
            }
        }
    }

    /// Pause the download process (SIGSTOP). Resume continues it; Cancel
    /// terminates it and leaves the verified-hash partial for the next attempt.
    func pause() {
        guard let p = process, !paused else { return }
        p.suspend()
        paused = true
    }

    func resume() {
        guard let p = process, paused else { return }
        p.resume()
        paused = false
    }

    func remove(_ id: String) {
        guard process == nil, working == nil else { return }
        removing = id
        removalErrors[id] = nil
        var output: [String] = []
        run(["remove", id]) { output.append($0) } end: { [weak self] ok in
            self?.removing = nil
            if let why = SpeechModelState.removalError(succeeded: ok, output: output) {
                // Files may remain: show why, and re-read what is really on disk.
                self?.removalErrors[id] = why
                self?.refresh()
            } else {
                self?.flow.removed(id)
            }
        }
    }

    func cancel() {
        if paused { process?.resume() }
        process?.terminate()
        process = nil
        removing = nil
        paused = false
        flow.cancel()
    }

    static func formatBytes(_ b: Double) -> String {
        if b >= 1_073_741_824 { return String(format: "%.2f GB", b / 1_073_741_824) }
        if b >= 1_048_576 { return String(format: "%.1f MB", b / 1_048_576) }
        if b >= 1024 { return String(format: "%.0f KB", b / 1024) }
        return String(format: "%.0f B", b)
    }

    static func formatETA(_ s: Double) -> String {
        guard s.isFinite, s > 0 else { return "—" }
        if s >= 60 { return String(format: "%dm %02ds", Int(s) / 60, Int(s) % 60) }
        return String(format: "%.0fs", s)
    }

    /// Runs the tool off the main thread; `line` and `end` come on it, and
    /// not at all once cancelled.
    private func run(_ action: [String], line: @escaping (String) -> Void, end: @escaping (Bool) -> Void) {
        guard process == nil else { return }
        guard let cmd = try? tool(["speech-model"] + action) else {
            available = false
            return end(false)
        }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: cmd.executable)
        p.arguments = cmd.arguments
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        process = p
        let onMain: (@escaping () -> Void) -> Void = { [weak self] f in
            DispatchQueue.main.async { if self?.process === p { f() } }
        }
        let finish: (Bool) -> Void = { [weak self] ok in
            DispatchQueue.main.async {
                if self?.process === p { self?.process = nil }
                end(ok)
            }
        }
        DispatchQueue.global().async {
            var ok = false
            if (try? p.run()) != nil {
                var buffer = Data()
                while case let d = out.fileHandleForReading.availableData, !d.isEmpty {
                    buffer.append(d)
                    while let nl = buffer.firstIndex(of: 10) {
                        let text = String(decoding: buffer[..<nl], as: UTF8.self)
                        buffer.removeSubrange(...nl)
                        onMain { line(text) }
                    }
                }
                p.waitUntilExit()
                ok = p.terminationStatus == 0
            }
            finish(ok)
        }
    }
}

/// Settings > Voice: who turns speech into text.
struct SpeechRecognitionSection: View {
    @ObservedObject var state: AppState
    @StateObject private var models = SpeechModels()

    var body: some View {
        Section(header: FormHeader("Speech recognition")) {
            Picker("Understand speech with", selection: $state.speechModel) {
                Text("Cloud").tag("")
                ForEach(LocalSpeechModel.all.filter { models.state($0.id) == .ready || $0.id == state.speechModel }) {
                    Text($0.name + " (on this Mac)").tag($0.id)
                }
            }
            Text(note).font(T.callout).foregroundStyle(P.ink2)
        }
        .onAppear { models.refresh() }
        Section(header: FormHeader("Models on this Mac")) {
            if models.available {
                if models.needsRuntime {
                    Text("On-device speech is not part of this brain. A packaged Kamfall build includes it; for a source install with Python 3.12 or 3.13, run in the Kamfall folder: make app")
                        .font(T.callout).foregroundStyle(P.ink2)
                }
                ForEach(LocalSpeechModel.all) { row($0) }
                Text("Storage used: \(SpeechModels.formatBytes(Double(models.storageBytes)))")
                    .font(T.caption).foregroundStyle(P.ink3)
            } else {
                Text("On-device speech needs Python 3.12 or 3.13. Install Python 3.13, delete the .venv folder in the Kamfall folder, then run: make app")
                    .font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }

    func row(_ m: LocalSpeechModel) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(m.name)
                Text(m.size).font(T.caption).foregroundStyle(P.ink3)
                Spacer()
                switch models.state(m.id) {
                case .checking, .unavailable: ProgressView().controlSize(.small)
                case .missing, .failed:
                    Button("Download") { models.install(m.id) { state.speechModel = m.id } }
                        .disabled(models.working != nil || models.needsRuntime)
                case .downloading(let p):
                    ProgressView(value: p).frame(width: 110)
                    Text("\(Int(p * 100)) %").font(T.mono.monospacedDigit()).foregroundStyle(P.ink2)
                    if models.paused {
                        Button("Resume") { models.resume() }
                    } else {
                        Button("Pause") { models.pause() }
                    }
                    Button("Cancel") { models.cancel() }
                case .ready:
                    if state.speechModel == m.id { Text("In use").font(T.caption).foregroundStyle(P.landed) }
                    Button("Remove") {
                        if state.speechModel == m.id { state.speechModel = "" }
                        models.remove(m.id)
                    }
                    .disabled(models.working != nil)
                }
            }
            Text(m.note).font(T.callout).foregroundStyle(P.ink2)
            if case .downloading = models.state(m.id), models.downloadTotal > 0 {
                Text("\(SpeechModels.formatBytes(models.downloadDone)) of \(SpeechModels.formatBytes(models.downloadTotal)) · \(SpeechModels.formatBytes(models.downloadSpeed))/s · ETA \(SpeechModels.formatETA(models.downloadETA))")
                    .font(T.caption).foregroundStyle(P.ink3)
            }
            if case .failed(let why) = models.state(m.id) { Text(why).font(T.callout).foregroundStyle(.red) }
            if let why = models.removalErrors[m.id] { Text(why).font(T.callout).foregroundStyle(.red) }
        }
    }

    var note: String {
        state.speechModel.isEmpty
            ? "Your voice goes to a cloud service. Download a model below (from Hugging Face) to transcribe on this Mac instead, with no key."
            : "Used for the talk keys. Your voice stays on this Mac; the text of what you say still goes to your model. Live mode stays off while a model here is in use, because it streams your voice to its model."
    }
}
