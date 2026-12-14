import Foundation
import SwitcherCore
import Testing

@testable import CodexAccountSwitcher

@MainActor
struct ManualConfigurationDraftTests {
    @Test func modelSelectionIsOptionalAndFetchedModelsRemainAvailableAsDefaults() async {
        let draft = ManualConfigurationDraft(client: ImmediateModels())
        #expect(!draft.canFetch && !draft.canSave)
        draft.domain = "example.test"
        draft.key = "key"
        draft.name = "Work"
        #expect(draft.canFetch && draft.canSave)
        let task = draft.fetchModels()
        #expect(draft.isFetching && !draft.canSave)
        await task?.value
        #expect(draft.models == ["model-a", "model-b"])
        #expect(draft.selectedModels.isEmpty && draft.selectedModel.isEmpty)
        #expect(draft.canSave)
        draft.setModel("model-b", selected: true)
        #expect(draft.selectedModel == "model-b")
        #expect(draft.selectedModelList == ["model-b"])
        draft.setModel("model-b", selected: false)
        #expect(draft.selectedModel == "" && draft.selectedModelList.isEmpty)
        draft.selectedModel = "model-b"
        #expect(draft.canSave)
        draft.domain = "other.example.test"
        #expect(draft.models.isEmpty && draft.selectedModel == "model-b" && draft.canSave)
    }

    @Test func openRouterPresetAndFreeModelSelection() async {
        let draft = ManualConfigurationDraft.openRouter(client: FreeModels())
        #expect(draft.name == "OpenRouter")
        #expect(draft.domain == "https://openrouter.ai/")
        #expect(draft.format == .responses)
        #expect(draft.connectionMode == .direct)
        #expect(draft.isOpenRouterPreset && draft.usesOpenRouter)
        draft.key = "fixture-key"
        await draft.fetchFreeModels()?.value
        #expect(draft.models == [
            "google/gemini:free", "meta-llama/llama:free", "openai/gpt-oss:free",
            "deepseek/r1:free", "qwen/qwen3:free", "nvidia/nemotron:free",
            "anthropic/claude:free",
        ])
        #expect(draft.selectedModels == [
            "google/gemini:free", "meta-llama/llama:free", "openai/gpt-oss:free",
            "deepseek/r1:free", "qwen/qwen3:free", "nvidia/nemotron:free",
        ])
        #expect(draft.selectedModel == "google/gemini:free")
        #expect(!draft.selectedModels.contains("anthropic/claude:free"))
        draft.selectAllModels()
        #expect(draft.selectedModels.count == draft.models.count)
        draft.clearModels()
        #expect(draft.selectedModels.isEmpty)
    }

    @Test func handTypedModelWinsOverCheckedSelectionAndSurvivesToggles() async {
        let draft = ManualConfigurationDraft(client: ImmediateModels())
        draft.domain = "example.test"
        draft.key = "key"
        draft.name = "Work"
        await draft.fetchModels()?.value
        // Type a model the endpoint never listed, then check a listed one:
        // the hand-typed value must stay the default and join the catalog.
        draft.selectedModel = "hand/typed-model"
        draft.setModel("model-b", selected: true)
        #expect(draft.selectedModel == "hand/typed-model")
        #expect(draft.defaultModelIDToSave == "hand/typed-model")
        #expect(draft.modelsToSave == ["hand/typed-model", "model-b"])
        draft.setModel("model-b", selected: false)
        #expect(draft.selectedModel == "hand/typed-model")
        #expect(draft.modelsToSave == ["hand/typed-model"])
        // Clearing the text falls back to the first checked model again.
        draft.setModel("model-a", selected: true)
        draft.selectedModel = ""
        #expect(draft.defaultModelIDToSave == "model-a")
        #expect(draft.modelsToSave == ["model-a"])
    }

    @Test func editingLoadsExistingFieldsAndClearsTheSecretOnClose() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "editor-draft-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: root.appending(path: "active"))
        try await store.addManualConfiguration(
            name: "Existing", domain: "example.test", key: "fixture-secret", modelID: "model-b",
            upstreamAPIFormat: .chatCompletions)
        let profile = try #require(try await store.loadRegistry().accounts.first)
        let details = try await store.manualConfigurationDetails(id: profile.id)
        let draft = ManualConfigurationDraft(client: ImmediateModels())
        draft.load(details)
        #expect(draft.name == "Existing")
        #expect(draft.domain == "https://example.test/v1")
        #expect(draft.key == "fixture-secret")
        #expect(draft.selectedModel == "model-b")
        #expect(draft.format == .chatCompletions)
        #expect(draft.canSave)
        #expect(draft.loadedDetails?.profile.id == profile.id)
        draft.clearSensitiveData()
        #expect(draft.key.isEmpty && draft.loadedDetails == nil)
    }

    @Test func typedModelIsTrimmedValidatedAndOptional() {
        let draft = ManualConfigurationDraft(client: ImmediateModels())
        draft.name = "Work"
        draft.domain = "example.test"
        draft.key = "key"
        #expect(draft.manualModelID == nil && draft.canSave)
        draft.selectedModel = "  provider/model-x  "
        #expect(draft.manualModelID == "provider/model-x" && draft.isModelIDValid && draft.canSave)
        draft.selectedModel = String(repeating: "m", count: 513)
        #expect(!draft.isModelIDValid && !draft.canSave)
        draft.selectedModel = "bad\nmodel"
        #expect(!draft.isModelIDValid && !draft.canSave)
        draft.selectedModel = "   "
        #expect(draft.manualModelID == nil && draft.isModelIDValid && draft.canSave)
    }

    @Test func editingCredentialsCancelsFetchAndDiscardsLateResults() async {
        let client = PausedModels()
        let draft = ManualConfigurationDraft(client: client)
        draft.domain = "example.test"
        draft.key = "key"
        let task = draft.fetchModels()
        await client.waitForRequest()
        draft.key = "new-key"
        #expect(!draft.isFetching && draft.models.isEmpty)
        // This fixture intentionally ignores cancellation to exercise the stale-result guard.
        await client.complete()
        await task?.value
        #expect(draft.models.isEmpty && draft.fetchError == nil)
    }

    @Test func failureAllowsManualEntryAndRetry() async {
        let client = RetryModels()
        let draft = ManualConfigurationDraft(client: client)
        draft.name = "Work"
        draft.domain = "example.test"
        draft.key = "key"
        await draft.fetchModels()?.value
        #expect(draft.fetchError == .authentication && !draft.isFetching && draft.canSave)
        draft.selectedModel = "manual-model"
        #expect(draft.canSave)
        await draft.fetchModels()?.value
        #expect(draft.models == ["retried"] && draft.fetchError == nil)
        #expect(draft.selectedModel == "manual-model")
        draft.clearSensitiveData()
        #expect(draft.key.isEmpty && draft.models.isEmpty && draft.selectedModel.isEmpty)
    }
}

private struct ImmediateModels: ModelListFetching {
    func fetchModels(domain: String, key: String) async throws -> [String] { ["model-a", "model-b"] }
}

private struct FreeModels: ModelListFetching {
    func fetchModels(domain: String, key: String) async throws -> [String] {
        [
            "google/gemini:free", "meta-llama/llama:free", "openai/gpt-oss:free",
            "deepseek/r1:free", "qwen/qwen3:free", "nvidia/nemotron:free",
            "anthropic/claude:free", "openai/gpt-4o", "nvidia/nemotron-paid",
        ]
    }
}

private actor PausedModels: ModelListFetching {
    private var pending: CheckedContinuation<[String], Never>?
    private var started: CheckedContinuation<Void, Never>?
    func fetchModels(domain: String, key: String) async throws -> [String] {
        await withCheckedContinuation { continuation in
            pending = continuation
            started?.resume()
            started = nil
        }
    }
    func waitForRequest() async {
        if pending != nil { return }
        await withCheckedContinuation { started = $0 }
    }
    func complete() {
        pending?.resume(returning: ["old-model"])
        pending = nil
    }
}

private actor RetryModels: ModelListFetching {
    private var fails = true
    func fetchModels(domain: String, key: String) async throws -> [String] {
        if fails {
            fails = false
            throw ModelListError.authentication
        }
        return ["retried"]
    }
}
