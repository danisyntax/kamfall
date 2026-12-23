import Foundation
import Testing
@testable import FreefallCore

@Suite struct ProviderModelsTests {
    @Test func documentedModelListURLs() {
        let go = ProviderModels.modelsURL(vendor: "opencode-go", baseURL: nil)?.absoluteString
        let zen = ProviderModels.modelsURL(vendor: "opencode-zen", baseURL: nil)?.absoluteString
        let server = ProviderModels.modelsURL(vendor: "opencode-compatible", baseURL: "http://127.0.0.1:4096/v1")?.absoluteString
        let custom = ProviderModels.modelsURL(vendor: "openai-compatible", baseURL: "https://gw.example/v1/")?.absoluteString
        let responses = ProviderModels.modelsURL(vendor: "openai-compatible", baseURL: "https://gw.example/openai/v1")?.absoluteString
        #expect(go == "https://opencode.ai/inference/go/v1/models")
        #expect(zen == "https://opencode.ai/inference/v1/models")
        #expect(server == "http://127.0.0.1:4096/v1/models")
        #expect(custom == "https://gw.example/v1/models")
        #expect(responses == "https://gw.example/v1/models")
    }

    @Test func parsesCapabilitiesFromModelList() throws {
        let json = """
        {"object":"list","data":[
          {"id":"vision-model","name":"Vision Model","modalities":{"input":["text","image/png"],"output":["text"]},
           "capabilities":{"reasoning":{"supported":true,"effort":["low","high"]}},"limit":{"context":100000,"output":8192}},
          {"id":"text-only","modalities":{"input":["text"]}},
          {"id":"img-model","type":"image"},
          {"name":"missing id"}
        ]}
        """
        let models = try #require(ProviderModels.parse(Data(json.utf8)))
        #expect(models.map(\.id) == ["text-only", "vision-model"])
        let vision = try #require(models.first { $0.id == "vision-model" })
        #expect(vision.vision && vision.reasoning && vision.efforts == ["low", "high"])
        #expect(vision.context == 100000 && vision.output == 8192)
        #expect(ProviderModels.parse(Data("not json".utf8)) == nil)
    }
}
