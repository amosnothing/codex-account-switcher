import Combine
import Foundation
import SwiftUI
import SwitcherCore

@MainActor
final class ManualConfigurationDraft: ObservableObject {
    @Published var name = ""
    @Published var note = ""
    private(set) var loadedDetails: ManualConfigurationDetails?
    @Published var connectionMode: ManualConnectionMode = .routing
    @Published var compatibleOpenAISessions = false
    @Published var format: UpstreamAPIFormat = .responses
    @Published var domain = "" {
        didSet { if domain != oldValue { invalidateModels() } }
    }
    @Published var key = "" {
        didSet { if key != oldValue { invalidateModels() } }
    }
    @Published var selectedModel = ""
    @Published private(set) var models: [String] = []
    @Published var selectedModels: Set<String> = []
    @Published var modelSearch = ""
    @Published private(set) var isFetching = false
    @Published private(set) var fetchError: ModelListError?
    @Published private(set) var isFetchingFreeModels = false
    @Published var isOpenRouterPreset = false
    private let client: any ModelListFetching
    private var fetchTask: Task<Void, Never>?
    private var generation = UUID()

    init(client: any ModelListFetching = ModelListClient()) { self.client = client }

    static func openRouter(client: any ModelListFetching = ModelListClient()) -> ManualConfigurationDraft {
        let draft = ManualConfigurationDraft(client: client)
        draft.name = "OpenRouter"
        draft.domain = "https://openrouter.ai/"
        draft.format = .responses
        draft.connectionMode = .direct
        draft.isOpenRouterPreset = true
        return draft
    }

    var usesOpenRouter: Bool {
        domain.lowercased().contains("openrouter.ai")
    }

    /// Models currently checked in the single shared list, in upstream order.
    /// The first one is used as the default model ID when saving.
    var selectedModelList: [String] {
        models.filter { selectedModels.contains($0) }
    }

    /// Catalog persisted for a direct connection: checked models in upstream
    /// order, with a hand-typed model (even one absent from the fetched list)
    /// first so it stays selectable as the default model.
    var modelsToSave: [String] {
        var result = selectedModelList
        if let manualModelID, !result.contains(manualModelID) {
            result.insert(manualModelID, at: 0)
        }
        return result
    }

    /// Model ID persisted as the profile default: the hand-typed value wins,
    /// otherwise the first checked model, otherwise no override.
    var defaultModelIDToSave: String? {
        manualModelID ?? selectedModelList.first
    }

    /// Keeps a hand-typed model ID when the checked set changes; only a
    /// value that came from the fetched list (or an empty field) tracks the
    /// first checked model.
    private func syncSelectedModelFromSelection() {
        let current = selectedModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard current.isEmpty || models.contains(current) else { return }
        selectedModel = selectedModelList.first ?? ""
    }

    /// Models shown in the list after the search filter is applied.
    var filteredModels: [String] {
        let query = modelSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return models }
        return models.filter { $0.lowercased().contains(query) }
    }

    var canFetch: Bool {
        !domain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The model exactly as the user typed or picked it; nil means "no override".
    /// Unlike the fetched suggestions, this text survives endpoint/key edits and
    /// failed fetches, mirroring cc-switch's free-text model input.
    var manualModelID: String? {
        let trimmed = selectedModel.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    var isModelIDValid: Bool {
        manualModelID.map(ManualAPIConfiguration.validModelID) ?? true
    }

    var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && canFetch && isModelIDValid
            && !isFetching && !isFetchingFreeModels
    }

    @discardableResult
    func fetchModels() -> Task<Void, Never>? {
        guard canFetch, !isFetching, !isFetchingFreeModels else { return nil }
        let requestID = UUID()
        generation = requestID
        let domain = domain
        let key = key
        fetchError = nil
        models = []
        isFetching = true
        let task = Task { [weak self, client] in
            do {
                let models = try await client.fetchModels(domain: domain, key: key)
                guard let self, !Task.isCancelled, generation == requestID else { return }
                self.models = models
                self.selectedModels = []
                isFetching = false
                fetchTask = nil
            } catch {
                guard let self, !Task.isCancelled, generation == requestID else { return }
                isFetching = false
                fetchTask = nil
                if !(error is CancellationError) {
                    fetchError = error as? ModelListError ?? .requestFailed
                }
            }
        }
        fetchTask = task
        return task
    }

    @discardableResult
    func fetchFreeModels() -> Task<Void, Never>? {
        guard canFetch, !isFetching, !isFetchingFreeModels else { return nil }
        let requestID = UUID()
        generation = requestID
        let domain = domain
        let key = key
        fetchError = nil
        isFetchingFreeModels = true
        let task = Task { [weak self, client] in
            do {
                let all = try await client.fetchModels(domain: domain, key: key)
                let free = all.filter { $0.lowercased().hasSuffix(":free") }
                guard let self, !Task.isCancelled, generation == requestID else { return }
                self.models = free
                self.selectedModels = Set(free.filter(Self.isDefaultFreeModel))
                self.syncSelectedModelFromSelection()
                self.isFetchingFreeModels = false
            } catch {
                guard let self, !Task.isCancelled, generation == requestID else { return }
                self.isFetchingFreeModels = false
                if !(error is CancellationError) {
                    self.fetchError = error as? ModelListError ?? .requestFailed
                }
            }
        }
        fetchTask = task
        return task
    }

    static func isDefaultFreeModel(_ id: String) -> Bool {
        let lower = id.lowercased()
        return ["google/", "meta", "openai/", "deepseek/", "qwen/", "nvidia/"].contains { lower.hasPrefix($0) }
    }

    func selectAllModels() {
        selectedModels = Set(models)
        syncSelectedModelFromSelection()
    }

    func clearModels() {
        selectedModels = []
        syncSelectedModelFromSelection()
    }

    func setModel(_ id: String, selected: Bool) {
        if selected { selectedModels.insert(id) } else { selectedModels.remove(id) }
        syncSelectedModelFromSelection()
    }

    func load(_ details: ManualConfigurationDetails) {
        let profile = details.profile
        domain = profile.apiBaseURL ?? ""
        key = details.key
        name = profile.displayName
        note = profile.note ?? ""
        format = profile.upstreamAPIFormat ?? .responses
        connectionMode = profile.resolvedConnectionMode
        compatibleOpenAISessions = profile.reusesOpenAISessions
        selectedModel = profile.modelID ?? ""
        loadedDetails = details
    }

    func clearSensitiveData() {
        invalidateModels()
        selectedModel = ""
        key = ""
        loadedDetails = nil
    }

    private func invalidateModels() {
        generation = UUID()
        fetchTask?.cancel()
        fetchTask = nil
        models = []
        selectedModels = []
        fetchError = nil
        isFetching = false
        isFetchingFreeModels = false
    }
}

struct ManualConfigurationForm: View {
    @ObservedObject var model: AppModel
    let onBack: () -> Void
    let editingID: UUID?
    @ViewState private var isLoading: Bool
    @ViewState private var loadFailed = false
    @StateObject private var draft: ManualConfigurationDraft
    @ViewState private var saveError: String?

    init(
        model: AppModel, draft: ManualConfigurationDraft = ManualConfigurationDraft(),
        editingID: UUID? = nil,
        onBack: @escaping () -> Void
    ) {
        self.model = model
        self.onBack = onBack
        self.editingID = editingID
        _isLoading = ViewState(initialValue: editingID != nil)
        _draft = StateObject(wrappedValue: draft)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    FormField(title: model.text("configuration_name")) {
                        TextField(model.text("configuration_name"), text: $draft.name)
                            .accessibilityLabel(model.text("configuration_name"))
                    }
                    FormField(title: model.text("api_base_url")) {
                        TextField(model.text("api_base_url"), text: $draft.domain)
                            .accessibilityLabel(model.text("api_base_url"))
                    }
                    FormField(title: model.text("api_key")) {
                        SecureField(model.text("api_key"), text: $draft.key)
                            .accessibilityLabel(model.text("api_key"))
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Button {
                                Task { await draft.fetchModels()?.value }
                            } label: {
                                Label(
                                    draft.isFetching ? model.text("fetching_models") : model.text("fetch_models"),
                                    systemImage: "arrow.down.circle")
                            }
                            .disabled(!draft.canFetch || draft.isFetching || draft.isFetchingFreeModels)
                            if draft.usesOpenRouter {
                                Button {
                                    Task { await draft.fetchFreeModels()?.value }
                                } label: {
                                    Label(
                                        draft.isFetchingFreeModels
                                            ? model.text("fetching_models") : model.text("fetch_free_models"),
                                        systemImage: "gift.fill")
                                }
                                .disabled(!draft.canFetch || draft.isFetching || draft.isFetchingFreeModels)
                            }
                            if !draft.models.isEmpty {
                                Spacer(minLength: 0)
                                Button(model.text("select_all_models")) { draft.selectAllModels() }
                                    .buttonStyle(.borderless)
                                Button(model.text("clear_models")) { draft.clearModels() }
                                    .buttonStyle(.borderless)
                            }
                        }
                        if !draft.models.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    Image(systemName: "magnifyingglass")
                                        .foregroundStyle(.secondary)
                                    TextField(model.text("search_models"), text: $draft.modelSearch)
                                        .textFieldStyle(.plain)
                                        .accessibilityLabel(model.text("search_models"))
                                    if !draft.modelSearch.isEmpty {
                                        Button {
                                            draft.modelSearch = ""
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))

                                ScrollView {
                                    VStack(alignment: .leading, spacing: 4) {
                                        ForEach(draft.filteredModels, id: \.self) { id in
                                            Toggle(isOn: Binding(
                                                get: { draft.selectedModels.contains(id) },
                                                set: { draft.setModel(id, selected: $0) }
                                            )) {
                                                Text(verbatim: id).font(.caption)
                                            }
                                            .toggleStyle(.checkbox)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .frame(maxHeight: 220)
                            }
                        }
                        if let fetchError = draft.fetchError {
                            Text(fetchError.message(language: model.settings.language))
                                .font(.caption).foregroundStyle(.red)
                        }
                        if !draft.isModelIDValid {
                            Text(model.text("invalid_model_id")).font(.caption).foregroundStyle(.red)
                        }
                        FormField(title: model.text("manual_model_id")) {
                            TextField(model.text("manual_model_id_placeholder"), text: $draft.selectedModel)
                                .accessibilityLabel(model.text("manual_model_id"))
                        }
                    }
                    Picker(model.text("upstream_format"), selection: $draft.format) {
                        Text("Responses").tag(UpstreamAPIFormat.responses)
                        Text("Chat Completions").tag(UpstreamAPIFormat.chatCompletions)
                    }
                    .disabled(draft.isOpenRouterPreset)
                    Picker(model.text("connection_mode"), selection: $draft.connectionMode) {
                        Text(model.text("connection_automatic_routing")).tag(ManualConnectionMode.routing)
                        if draft.format == .responses {
                            Text(model.text("connection_direct")).tag(ManualConnectionMode.direct)
                        }
                    }
                    .disabled(draft.isOpenRouterPreset)
                    .onChange(of: draft.format) { _, format in
                        if format == .chatCompletions { draft.connectionMode = .routing }
                    }
                    Toggle(model.text("compatible_openai_sessions"), isOn: $draft.compatibleOpenAISessions)
                        .disabled(draft.format == .chatCompletions)
                    if editingID != nil {
                        TextField(model.text("account_note"), text: $draft.note)
                            .accessibilityLabel(model.text("account_note"))
                    }
                    if let saveError { Text(saveError).font(.caption).foregroundStyle(.red) }
                }
                .padding(SwitcherDesign.inset)
            }
            .frame(height: 380)
            Divider()
            HStack {
                if model.isMutating || model.isRoutingBusy { ProgressView().controlSize(.small) }
                Spacer()
                Button(model.text("cancel")) {
                    draft.clearSensitiveData()
                    onBack()
                }
                Button(model.text("save_manual_configuration")) {
                    Task {
                        do {
                            let selectedModels = draft.modelsToSave
                            draft.selectedModel = draft.defaultModelIDToSave ?? "" 
                            let targetID: UUID
                            if let editingID {
                                targetID = editingID
                                try await model.updateManualConfiguration(
                                    id: editingID, name: draft.name,
                                    domain: draft.domain, key: draft.key, modelID: draft.manualModelID,
                                    upstreamAPIFormat: draft.format, note: draft.note, expected: draft.loadedDetails,
                                    connectionMode: draft.connectionMode, compatibleOpenAISessions: draft.compatibleOpenAISessions)
                            } else {
                                targetID = try await model.addManualConfiguration(
                                    name: draft.name, domain: draft.domain,
                                    key: draft.key, modelID: draft.manualModelID, upstreamAPIFormat: draft.format,
                                    connectionMode: draft.connectionMode, compatibleOpenAISessions: draft.compatibleOpenAISessions)
                            }
                            if draft.connectionMode == .direct, !selectedModels.isEmpty {
                                try await model.saveManualModelSelection(id: targetID, models: selectedModels)
                            }
                            draft.clearSensitiveData()
                            onBack()
                        } catch {
                            saveError =
                                (error as? ManualConfigurationError)?.message(language: model.settings.language)
                                ?? (error as? ModelListError)?.message(
                                    language: model.settings.language)
                                ?? error.localizedDescription
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!draft.canSave || isLoading || loadFailed)
            }
            .padding(SwitcherDesign.inset)
            .background(.regularMaterial)
        }
        .font(SwitcherDesign.body)
        .tint(SwitcherDesign.accent)
        .accentColor(SwitcherDesign.accent)
        .background(SwitcherDesign.canvas)
        .textFieldStyle(.roundedBorder)
        .disabled(model.isMutating || model.isRoutingBusy || isLoading)
        .overlay { if isLoading { ProgressView() } }
        .task(id: editingID) {
            guard let editingID else { return }
            do {
                let details = try await model.manualConfigurationDetails(id: editingID)
                try Task.checkCancellation()
                draft.load(details)
            } catch is CancellationError { return } catch {
                saveError = error.localizedDescription
                loadFailed = true
            }
            isLoading = false
        }
        .onDisappear { draft.clearSensitiveData() }
    }
}
