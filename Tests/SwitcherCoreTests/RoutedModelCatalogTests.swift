import Foundation
import Testing

@testable import SwitcherCore

struct RoutedModelCatalogTests {
    @Test func everyUpstreamIDIsVisibleInTheSameOrderWithoutBundledAdditions() throws {
        let ids = ["vendor/z", "vendor/a", "quoted-\"model"]
        let document = try #require(
            JSONSerialization.jsonObject(with: RoutedModelCatalog.data(models: ids)) as? [String: Any])
        let models = try #require(document["models"] as? [[String: Any]])
        #expect(models.compactMap { $0["slug"] as? String } == ids)
        #expect(models.compactMap { $0["display_name"] as? String } == ids)
        #expect(models.compactMap { $0["priority"] as? Int } == [0, 1, 2])
        #expect(models.allSatisfy { $0["visibility"] as? String == "list" && $0["supported_in_api"] as? Bool == true })
    }

    @Test func advertisesReasoningEffortsForModelsWithoutUpstreamMetadata() throws {
        let document = try #require(
            JSONSerialization.jsonObject(with: RoutedModelCatalog.data(models: ["gpt-6.1-sol"])) as? [String: Any])
        let model = try #require((document["models"] as? [[String: Any]])?.first)
        let levels = try #require(model["supported_reasoning_levels"] as? [[String: String]])
        #expect(levels.map { $0["effort"] } == ["low", "medium", "high", "xhigh", "max"])
        #expect(levels.allSatisfy { $0["description"]?.isEmpty == false })
    }

    @Test func preservesExplicitReasoningEffortsAsCodexPresets() throws {
        let document = try #require(
            JSONSerialization.jsonObject(with: RoutedModelCatalog.data(models: [
                RoutedModel(id: "reasoning-model", reasoningLevels: [.high, .low]),
            ])) as? [String: Any])
        let model = try #require((document["models"] as? [[String: Any]])?.first)
        let levels = try #require(model["supported_reasoning_levels"] as? [[String: String]])
        #expect(levels == [["effort": "high", "description": "High"], ["effort": "low", "description": "Low"]])
    }

    @Test(arguments: [[], ["same", "same"], [""], ["bad\nmodel"]] as [[String]])
    func invalidOrEmptyCatalogsAreRejected(models: [String]) {
        #expect(throws: ModelListError.invalidResponse) { try RoutedModelCatalog.data(models: models) }
    }
}
