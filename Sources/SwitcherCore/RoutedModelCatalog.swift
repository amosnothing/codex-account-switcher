import Foundation

/// Codex reads model_catalog_json at app-server startup. A custom catalog replaces
/// its bundled picker entries; merely proxying /v1/models does not do that.
public enum RoutedModelCatalog {
    public static func data(models: [String]) throws -> Data {
        try data(models: models.map { RoutedModel(id: $0) })
    }

    public static func data(models: [RoutedModel]) throws -> Data {
        guard !models.isEmpty, models.allSatisfy({ ManualAPIConfiguration.validModelID($0.id) }),
            Set(models.map(\.id)).count == models.count,
            models.allSatisfy({ Set($0.reasoningLevels).count == $0.reasoningLevels.count })
        else { throw ModelListError.invalidResponse }
        let entries: [[String: Any]] = models.enumerated().map { index, model in
            let reasoningLevels = model.reasoningLevels.isEmpty
                ? ReasoningEffort.allCases
                : model.reasoningLevels
            return [
                "slug": model.id,
                "display_name": model.id,
                "base_instructions":
                    "You are Codex, a coding agent. Follow the user's instructions, use the available tools to complete the task, and verify your changes.",
                "supported_reasoning_levels": reasoningLevels.map {
                    ["effort": $0.rawValue, "description": $0.rawValue.capitalized]
                },
                "shell_type": "unified_exec",
                "visibility": "list",
                "supported_in_api": true,
                "priority": index,
                "support_verbosity": false,
                "truncation_policy": ["mode": "tokens", "limit": 10000],
                "experimental_supported_tools": [],
            ]
        }
        return try JSONSerialization.data(withJSONObject: ["models": entries], options: [.sortedKeys])
    }
}

/// Reasoning levels accepted by Codex model metadata and exposed by the local router.
public enum ReasoningEffort: String, CaseIterable, Sendable {
    case low
    case medium
    case high
    case xhigh
    case max
}

public struct RoutedModel: Equatable, Sendable {
    public let id: String
    public let reasoningLevels: [ReasoningEffort]

    public init(id: String, reasoningLevels: [ReasoningEffort] = []) {
        self.id = id
        self.reasoningLevels = reasoningLevels
    }
}
