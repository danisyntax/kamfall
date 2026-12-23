import Foundation
import FreefallCore

/// Fetches and caches a provider's model list for Settings > Models. Real
/// network requests only; errors are shown verbatim (never a fake list).
final class ModelsModel: ObservableObject {
    @Published private(set) var models: [ProviderModel] = []
    @Published private(set) var loading = false
    @Published private(set) var error: String?
    @Published private(set) var lastRefreshed: Date?
    private var task: URLSessionDataTask?

    func clear() {
        task?.cancel()
        task = nil
        models = []
        error = nil
        loading = false
        lastRefreshed = nil
    }

    func refresh(provider: String, vendor: String, baseURL: String?, key: String?) {
        task?.cancel()
        error = nil
        guard let url = ProviderModels.modelsURL(vendor: vendor, baseURL: baseURL) else {
            models = []
            error = "\(provider) has no model list endpoint; type the Model ID manually."
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.httpMethod = "GET"
        req.setValue("Kamfall/0.1", forHTTPHeaderField: "User-Agent")
        if let key, !key.isEmpty {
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
        loading = true
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        if let host = url.host, Disclosure.isLoopback(host: host) { config.connectionProxyDictionary = [:] }
        let session = URLSession(configuration: config)
        task = session.dataTask(with: req) { [weak self] data, response, err in
            defer { session.finishTasksAndInvalidate() }
            var result: [ProviderModel] = []
            var message: String?
            if let err {
                message = "Could not fetch models: \(err.localizedDescription)"
            } else if let http = response as? HTTPURLResponse {
                switch http.statusCode {
                case 200..<300:
                    if let data, let parsed = ProviderModels.parse(data) { result = parsed }
                    else { message = "The server returned an unreadable model list." }
                case 401: message = "Authentication failed (HTTP 401). Check or save the API key."
                case 403: message = "Access refused (HTTP 403). This key cannot list models."
                case 404: message = "Model list not found (HTTP 404). Check the Base URL."
                case 429: message = "Rate limited (HTTP 429). Try again later."
                case 500..<600: message = "Provider unavailable (HTTP \(http.statusCode))."
                default: message = "Unexpected HTTP \(http.statusCode) from \(url.host ?? "server")."
                }
            } else {
                message = "No response from the server."
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.loading = false
                if let message {
                    self.error = message
                    self.models = []
                } else {
                    self.error = nil
                    self.models = result
                    self.lastRefreshed = Date()
                }
            }
        }
        task?.resume()
    }
}
