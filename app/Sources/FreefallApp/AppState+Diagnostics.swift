import AppKit
import FreefallClient
import FreefallCore
import Foundation

/// Settings > Advanced diagnostics: real actions only (no mocks or fake progress).
extension AppState {
    var logFiles: [URL] {
        [brain.logURL] + BrainLogs.previous(brain.logURL)
    }

    /// Opens the brain log in the user's default text viewer.
    func viewLogs() {
        let url = brain.logURL
        if !FileManager.default.fileExists(atPath: url.path) {
            BrainLogs.rotate(url)
        }
        NSWorkspace.shared.open(url)
        diagnosticsNote = "Opened \(url.path) (owner-only, no keys, typed text redacted)."
    }

    /// Writes the sanitised diagnostic report to a file chosen by the user.
    @discardableResult
    func exportSanitisedDiagnostics() -> URL? {
        let panel = NSSavePanel()
        panel.title = "Export Sanitised Diagnostics"
        panel.nameFieldStringValue = "kamfall-diagnostics.txt"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let report = diagnosticReport()
        do {
            try report.write(to: url, atomically: true, encoding: .utf8)
            diagnosticsNote = "Exported sanitised diagnostics to \(url.path)"
            return url
        } catch {
            diagnosticsNote = "Could not export diagnostics: \(error.localizedDescription)"
            return nil
        }
    }

    /// Removes rotated logs and truncates the current one (never other files).
    func clearLogs() {
        let fm = FileManager.default
        var removed = 0
        for url in logFiles {
            if fm.fileExists(atPath: url.path) {
                try? fm.removeItem(at: url)
                removed += 1
            }
        }
        BrainLogs.rotate(brain.logURL)
        diagnosticsNote = "Cleared \(removed) brain log file(s)."
    }

    /// Re-checks Screen Recording, Accessibility and Microphone right now.
    func checkPermissionsNow() -> String {
        let p = currentPermissions()
        recordStatus(p)
        let screen = p.screenRecordingWorks ? "Screen Recording: on" : "Screen Recording: off"
        let ax = p.accessibility ? "Accessibility: on" : "Accessibility: off"
        let mic: String = switch p.microphone {
        case .allowed: "Microphone: on"
        case .denied: "Microphone: denied"
        case .restricted: "Microphone: restricted"
        case .notAsked: "Microphone: not asked yet"
        }
        diagnosticsNote = "\(screen) · \(ax) · \(mic)"
        return diagnosticsNote ?? ""
    }

    /// Stops the brain this app owns and connects again (picks up config/key changes).
    func restartBrain() {
        diagnosticsNote = "Restarting the brain…"
        stopOwnBrain()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.connect()
        }
    }

    /// Real provider connection test: a GET to the provider's documented model
    /// list endpoint with the saved Keychain key (never logged or echoed).
    func testProviderConnection(completion: @escaping (String) -> Void = { _ in }) {
        let p = BrainLaunch.provider(named: provider)
        let vendor = p.vendor
        let base = brainBaseURL(vendor: vendor) ?? configuredBaseURL(vendor: vendor)
        let key = p.keyAccount.flatMap { KeychainStore.read(account: $0) } ?? ""
        guard let url = ProviderModels.modelsURL(vendor: vendor, baseURL: base) else {
            let note = "\(p.name) has no model-list endpoint to test. Save a key or use Check Permissions / Restart Brain."
            diagnosticsNote = note
            completion(note)
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.httpMethod = "GET"
        req.setValue("Kamfall/0.1", forHTTPHeaderField: "User-Agent")
        if !key.isEmpty {
            switch vendor {
            case "anthropic", "claude":
                req.setValue(key, forHTTPHeaderField: "x-api-key")
                req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            case "gemini", "google":
                req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            default:
                req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
        }
        if vendor.hasPrefix("opencode") {
            req.setValue("ses_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(24),
                         forHTTPHeaderField: "x-opencode-session")
        }
        diagnosticsNote = "Testing \(p.name)…"
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        if let host = url.host, Disclosure.isLoopback(host: host) { config.connectionProxyDictionary = [:] }
        let session = URLSession(configuration: config)
        session.dataTask(with: req) { [weak self] data, response, error in
            let note: String
            if let error {
                note = "\(p.name): connection failed (\(type(of: error)): \(error.localizedDescription))"
            } else if let http = response as? HTTPURLResponse {
                let models = data.flatMap { ProviderModels.parse($0) }?.count
                switch http.statusCode {
                case 200..<300:
                    let n = models.map { "\($0) model(s)" } ?? "200 OK"
                    note = "\(p.name): connected — \(n)"
                case 401:
                    note = "\(p.name): authentication failed (HTTP 401). Check or replace the API key."
                case 403:
                    note = "\(p.name): access refused (HTTP 403). The key lacks access to this model or plan."
                case 404:
                    note = "\(p.name): endpoint not found (HTTP 404). Check the Base URL."
                case 429:
                    note = "\(p.name): rate limited (HTTP 429). Try again later."
                case 500..<600:
                    note = "\(p.name): provider unavailable (HTTP \(http.statusCode)). Try again in a minute."
                default:
                    note = "\(p.name): unexpected HTTP \(http.statusCode)."
                }
            } else {
                note = "\(p.name): no response from the server."
            }
            session.finishTasksAndInvalidate()
            DispatchQueue.main.async {
                self?.diagnosticsNote = note
                completion(note)
            }
        }.resume()
    }
}
