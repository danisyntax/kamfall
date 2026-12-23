import Foundation

/// One model from a provider's model list (OpenAI list shape with
/// models.dev fields, as documented for OpenCode Console/Go and common
/// OpenAI-compatible servers).
public struct ProviderModel: Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let vision: Bool
    public let streaming: Bool
    public let reasoning: Bool
    public let efforts: [String]
    public let context: Int
    public let output: Int

    public init(id: String, name: String, vision: Bool, streaming: Bool, reasoning: Bool,
                efforts: [String] = [], context: Int = 0, output: Int = 0) {
        self.id = id
        self.name = name
        self.vision = vision
        self.streaming = streaming
        self.reasoning = reasoning
        self.efforts = efforts
        self.context = context
        self.output = output
    }
}

/// Pure parsing and endpoint helpers for the Models settings screen. Network
/// fetching lives in the app; this part is unit tested.
public enum ProviderModels {
    /// Documented model-list URL for a provider vendor and base URL.
    public static func modelsURL(vendor: String, baseURL: String?) -> URL? {
        let custom = (baseURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var base: String
        switch vendor {
        case "opencode-go": base = "https://opencode.ai/inference/go"
        case "opencode-zen", "opencode": base = "https://opencode.ai/inference"
        case "opencode-compatible": base = custom.isEmpty ? "http://127.0.0.1:4096/v1" : custom
        case "openai-compatible", "ollama", "lmstudio", "vllm":
            base = custom.isEmpty ? "http://localhost:8000/v1" : custom
        case "openai": base = "https://api.openai.com/v1"
        case "openrouter": base = "https://openrouter.ai/api/v1"
        case "vercel": base = "https://ai-gateway.vercel.sh/v1"
        case "deepseek": base = "https://api.deepseek.com"
        default: return nil
        }
        let b = base.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if b.hasSuffix("/chat/completions") {
            return URL(string: String(b.dropLast("/chat/completions".count)) + "/models")
        }
        if b.hasSuffix("/openai/v1") {
            return URL(string: String(b.dropLast("/openai/v1".count)) + "/v1/models")
        }
        if vendor == "deepseek" { return URL(string: b + "/models") }
        if b.hasSuffix("/v1") { return URL(string: b + "/models") }
        return URL(string: b + "/v1/models")
    }

    /// Parse a model list response. Entries without a string `id` are skipped.
    public static func parse(_ data: Data) -> [ProviderModel]? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = obj["data"] as? [[String: Any]] else { return nil }
        var out: [ProviderModel] = []
        for row in rows {
            guard let id = row["id"] as? String, !id.isEmpty else { continue }
            let name = (row["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id
            let type = (row["type"] as? String)?.lowercased()
            if let type, !["chat", "language", "text"].contains(type) { continue }
            var vision = false
            if let mods = row["modalities"] as? [String: Any], let inputs = mods["input"] as? [Any] {
                vision = inputs.contains { value in
                    let s = String(describing: value).lowercased()
                    return s.hasPrefix("image") || s == "vision"
                }
            }
            if (row["vision"] as? Bool) == true { vision = true }
            var reasoning = false
            var efforts: [String] = []
            if let caps = row["capabilities"] as? [String: Any] {
                if let r = caps["reasoning"] as? [String: Any] {
                    reasoning = (r["supported"] as? Bool) ?? ((r["effort"] as? [Any]) != nil)
                    if let list = r["effort"] as? [Any] {
                        efforts = list.compactMap { $0 as? String }
                    }
                } else if let r = caps["reasoning"] as? Bool {
                    reasoning = r
                }
            }
            if let r = row["reasoning"] as? Bool { reasoning = reasoning || r }
            if reasoning && efforts.isEmpty { efforts = [] }
            let limit = row["limit"] as? [String: Any]
            let context = (limit?["context"] as? NSNumber)?.intValue ?? 0
            let output = (limit?["output"] as? NSNumber)?.intValue ?? 0
            let streaming = (row["streaming"] as? Bool) ?? true
            out.append(ProviderModel(id: id, name: name, vision: vision, streaming: streaming,
                                     reasoning: reasoning, efforts: efforts, context: context, output: output))
        }
        return out.sorted { $0.id.localizedCaseInsensitiveCompare($1.id) == .orderedAscending }
    }

    /// Static capability hints for models whose catalog entry is not loaded
    /// (or that have no metadata yet): only well-known families.
    public static func hints(model id: String) -> ProviderModel {
        let lower = id.lowercased()
        let vision = ["gpt-4o", "gpt-5", "gpt-6", "claude", "gemini", "qwen3-vl", "qwen2.5vl",
                      "vl", "vision", "omni", "deepseek-v4", "glm-5", "kimi-k3"].contains { lower.contains($0) }
        let reasoning = ["o1", "o3", "o4", "gpt-5", "gpt-6", "claude", "gemini", "deepseek-v4",
                         "glm-5", "kimi-k3", "qwen3"].contains { lower.contains($0) }
        let efforts = reasoning ? ["low", "medium", "high"] : []
        return ProviderModel(id: id, name: id, vision: vision, streaming: true, reasoning: reasoning, efforts: efforts)
    }
}
