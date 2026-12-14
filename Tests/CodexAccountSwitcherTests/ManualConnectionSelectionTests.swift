import Foundation
import SwitcherCore
import Testing

@testable import CodexAccountSwitcher

@MainActor
struct ManualConnectionSelectionTests {
    @Test(arguments: [ManualConnectionMode.routing, .direct])
    func returningToLoginRestoresOfficialConfigurationAndRefreshesFiveHourQuota(mode: ManualConnectionMode) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "selection-quota-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "active")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let auth = home.appending(path: "auth.json")
        let config = home.appending(path: "config.toml")
        let official = Data(#"{"auth_mode":"chatgpt","tokens":{"account_id":"official"}}"#.utf8)
        let originalConfig = Data("model = \"official-model\"\ncli_auth_credentials_store = \"file\"\n".utf8)
        try official.write(to: auth)
        try originalConfig.write(to: config)
        let store = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: home)
        let browser = try #require(try await store.syncActiveCredential().accounts.first)
        try await store.cacheWeeklyUsage(WeeklyUsage(remainingPercent: 100, resetsAt: Date(),
            fiveHourRemainingPercent: 100), profileID: browser.id)
        try await store.addManualConfiguration(name: "API", domain: "example.test", key: "key", connectionMode: mode)
        let manual = try #require(try await store.loadRegistry().accounts.last)
        let desktop = SelectionDesktop(configURL: config, authURL: auth)
        let models = SelectionModels()
        let router = LocalRoutingCoordinator(store: store, manualConfigurationClient: models)
        let client = SelectionUsageClient()
        let model = AppModel(store: store, codex: client,
            switchService: SwitchService(desktop: desktop, store: store, codex: CredentialIdentity(), restartDesktop: false),
            routing: router, desktop: desktop, manualConfigurationClient: models)
        await model.start()
        #expect(model.displayedRemainingPercent == 100)
        await model.switchAccount(to: manual.id)
        await model.waitForWeeklyUsageRefresh()
        #expect(model.visibleError == nil)
        #expect(model.displayedRemainingPercent == nil)

        await client.setRemaining(17)
        await model.switchAccount(to: browser.id)
        await model.waitForWeeklyUsageRefresh()
        #expect(model.visibleError == nil)
        #expect(model.displayedActiveAccountID == browser.id)
        #expect(model.displayedRemainingPercent == 17)
        #expect(try Data(contentsOf: config) == originalConfig)
        #expect(try Data(contentsOf: auth) == official)
        #expect(await desktop.credentialsAtOpen.last == official)
        #expect(await desktop.configurationsAtOpen.last == originalConfig)

        // A later successful query replaces both a nonzero value and an exhausted quota.
        for percent in [0, 83] {
            await client.setRemaining(percent)
            model.refreshWeeklyUsage()
            await model.waitForWeeklyUsageRefresh()
            #expect(model.displayedRemainingPercent == percent)
        }
        model.stopBackgroundUsageRefresh()
        await model.waitForWeeklyUsageRefresh()
    }

    @Test(arguments: [nil, "close", "open"] as [String?])
    func browserAccountSelectionRestartsAroundCredentialReplacement(failure: String?) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "browser-selection-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "active")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let auth = home.appending(path: "auth.json")
        let originalAuth = Data(#"{"tokens":{"account_id":"original"}}"#.utf8)
        let targetAuth = Data(#"{"tokens":{"account_id":"target"}}"#.utf8)
        try originalAuth.write(to: auth)
        let store = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: home)
        let original = try #require(try await store.syncActiveCredential().accounts.first)
        let target = AccountProfile(id: UUID(), displayName: "Target", email: nil,
                                    accountID: "target", createdAt: Date())
        let targetHome = try await store.createProfileDirectory(id: target.id)
        try targetAuth.write(to: targetHome.appending(path: "auth.json"))
        try await store.addProfile(target)
        let desktop = SelectionDesktop(authURL: auth, failure: failure)
        let model = AppModel(
            store: store, codex: SelectionClient(),
            switchService: SwitchService(desktop: desktop, store: store, codex: CredentialIdentity(), restartDesktop: false),
            desktop: desktop)
        await model.start()

        // Selecting the current login or an unknown ID must not interrupt Desktop.
        await model.switchAccount(to: original.id)
        await model.switchAccount(to: UUID())
        #expect(await desktop.calls.isEmpty)

        await model.switchAccount(to: target.id)
        #expect(await desktop.calls == (failure == "close" ? ["close"] : ["close", "open"]))
        #expect(await desktop.credentialsAtClose == [originalAuth])
        #expect(await desktop.credentialsAtOpen == (failure == "close" ? [] : [targetAuth]))
        let expectedID = failure == "close" ? original.id : target.id
        #expect(model.activeAccountID == expectedID)
        #expect(try await store.loadRegistry().activeAccountID == expectedID)
        #expect(try Data(contentsOf: auth) == (failure == "close" ? originalAuth : targetAuth))
        #expect((model.visibleError != nil) == (failure != nil))
        if failure == "open" {
            #expect(model.visibleError?.message.contains(SwitchStage.reopenDesktop.rawValue) == true)
        }
        #expect(!model.isRoutingBusy && !model.isMutating)
        model.stopBackgroundUsageRefresh()
        await model.waitForWeeklyUsageRefresh()
    }

    @Test(arguments: [ManualConnectionMode.routing, .direct], [true, false])
    func editsAreStagedAndSelectingAppliesAndRestarts(mode: ManualConnectionMode, compatibility: Bool) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "selection-modes-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "active")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let auth = home.appending(path: "auth.json")
        let config = home.appending(path: "config.toml")
        try Data(#"{"tokens":{"account_id":"official"}}"#.utf8).write(to: auth)
        let originalConfig = Data("model = \"original\"\n".utf8)
        try originalConfig.write(to: config)
        let store = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: home)
        _ = try await store.syncActiveCredential()
        try await store.addManualConfiguration(
            name: "API", domain: "old.example.test", key: "old-key", upstreamAPIFormat: .responses,
            connectionMode: mode, compatibleOpenAISessions: compatibility)
        let profile = try #require(try await store.loadRegistry().accounts.last)
        let desktop = SelectionDesktop(configURL: config)
        let models = SelectionModels()
        let router = LocalRoutingCoordinator(store: store, manualConfigurationClient: models)
        let model = AppModel(
            store: store, codex: SelectionClient(),
            switchService: SwitchService(desktop: desktop, store: store, codex: CredentialIdentity(), restartDesktop: false),
            routing: router, desktop: desktop, manualConfigurationClient: models)
        await model.start()
        await model.switchAccount(to: profile.id)
        #expect(model.visibleError == nil)
        #expect(await desktop.calls == ["close", "open"])
        let installedConfig = try Data(contentsOf: config)
        let installedAuth = try Data(contentsOf: auth)
        let configText = String(decoding: installedConfig, as: UTF8.self)
        #expect(configText.contains(compatibility ? "model_provider = \"openai\"" : "model_provider = \"switcher_"))
        #expect(configText.contains("model = \"model-z\""))
        #expect(configText.contains("model_catalog_json ="))
        #expect((router.target != nil) == (mode == .routing))
        if mode == .routing { #expect(router.modelIDs == ["model-z", "model-a"]) }

        try await model.updateManualConfiguration(
            id: profile.id, name: "Edited", domain: "new.example.test", key: "new-key", modelID: nil,
            upstreamAPIFormat: .responses, connectionMode: mode, compatibleOpenAISessions: !compatibility)
        #expect(await desktop.calls == ["close", "open"])
        #expect(try Data(contentsOf: config) == installedConfig)
        #expect(try Data(contentsOf: auth) == installedAuth)
        #expect(try await store.manualConfigurationDetails(id: profile.id).key == "new-key")

        // A current manual account must remain selectable after editing.
        await model.switchAccount(to: profile.id)
        #expect(model.visibleError == nil)
        #expect(await desktop.calls == ["close", "open", "close", "open"])
        let editedConfig = try String(contentsOf: config, encoding: .utf8)
        #expect(editedConfig.contains(!compatibility ? "model_provider = \"openai\"" : "model_provider = \"switcher_"))
        if mode == .routing {
            #expect(router.currentUpstream?.baseURL.absoluteString == "https://new.example.test/v1")
        } else {
            #expect(editedConfig.contains("https://new.example.test/v1"))
            #expect(try String(contentsOf: auth, encoding: .utf8).contains("new-key"))
        }
        let reopened = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: home)
        let saved = try await reopened.profile(id: profile.id)
        #expect(saved.resolvedConnectionMode == mode)
        #expect(saved.reusesOpenAISessions == !compatibility)
        let nextMode: ManualConnectionMode = mode == .routing ? .direct : .routing
        try await model.updateManualConfiguration(
            id: profile.id, name: "Edited", domain: "new.example.test", key: "new-key", modelID: nil,
            upstreamAPIFormat: .responses, connectionMode: nextMode)
        #expect(try Data(contentsOf: config) == Data(editedConfig.utf8))
        #expect(await desktop.calls == ["close", "open", "close", "open"])
        await model.switchAccount(to: profile.id)
        #expect(model.visibleError == nil)
        #expect((router.target != nil) == (nextMode == .routing))
        let transitionedConfig = try Data(contentsOf: config)
        let browser = try #require(model.accounts.first(where: { !$0.isManualConfiguration }))
        await model.switchAccount(to: browser.id)
        #expect(model.visibleError == nil)
        #expect(try Data(contentsOf: config) == originalConfig)
        #expect(await desktop.calls == ["close", "open", "close", "open", "close", "open", "close", "open"])
        #expect(await desktop.configurationsAtClose == [originalConfig, installedConfig, Data(editedConfig.utf8), transitionedConfig])
        try await router.stop()
        model.stopBackgroundUsageRefresh()
        await model.waitForWeeklyUsageRefresh()
    }

    @Test(arguments: [ManualConnectionMode.routing, .direct])
    func invalidSelectionDoesNotRestart(mode: ManualConnectionMode) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "selection-invalid-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: root.appending(path: "active"))
        try await store.addManualConfiguration(
            name: "Invalid", domain: "reject.example.test", key: "key", connectionMode: mode)
        let profile = try #require(try await store.loadRegistry().accounts.first)
        let desktop = SelectionDesktop()
        let models = SelectionModels()
        let router = LocalRoutingCoordinator(store: store, manualConfigurationClient: models)
        let model = AppModel(
            store: store, codex: SelectionClient(),
            switchService: SwitchService(desktop: desktop, store: store, codex: CredentialIdentity(), restartDesktop: false),
            routing: router, desktop: desktop, manualConfigurationClient: models)
        await model.start()
        await model.switchAccount(to: profile.id)
        #expect(model.visibleError != nil)
        #expect(await desktop.calls.isEmpty)
        #expect(!model.isRoutingBusy && !model.isMutating)
        #expect(try await store.loadRegistry().activeAccountID == nil)
        #expect(try await store.routingConfigurationState() == nil)
        model.stopBackgroundUsageRefresh()
        await model.waitForWeeklyUsageRefresh()
    }

    @Test func directSwitchIsBlockedWhenUpstreamHasNoResponsesEndpoint() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "direct-capability-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "active")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let auth = home.appending(path: "auth.json")
        let config = home.appending(path: "config.toml")
        let official = Data(#"{"tokens":{"account_id":"official"}}"#.utf8)
        let originalConfig = Data("model = \"official-model\"\n".utf8)
        try official.write(to: auth)
        try originalConfig.write(to: config)
        let store = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: home)
        _ = try await store.syncActiveCredential()
        try await store.addManualConfiguration(name: "Chat Only", domain: "unsupported.example.test",
            key: "key", upstreamAPIFormat: .responses, connectionMode: .direct)
        let profile = try #require(try await store.loadRegistry().accounts.last)
        let desktop = SelectionDesktop()
        let models = SelectionModels(support: .unsupported)
        let router = LocalRoutingCoordinator(store: store, manualConfigurationClient: models)
        let model = AppModel(
            store: store, codex: SelectionClient(),
            switchService: SwitchService(desktop: desktop, store: store, codex: CredentialIdentity(), restartDesktop: false),
            routing: router, desktop: desktop, manualConfigurationClient: models)
        await model.start()
        await model.switchAccount(to: profile.id)
        #expect(model.visibleError?.underlyingDescription?.contains("responsesUnsupported") == true)
        #expect(await desktop.calls.isEmpty)
        #expect(try Data(contentsOf: auth) == official)
        #expect(try Data(contentsOf: config) == originalConfig)
        #expect(model.activeAccountID != profile.id)
        #expect(try await store.routingConfigurationState() == nil)
        model.stopBackgroundUsageRefresh()
        await model.waitForWeeklyUsageRefresh()
    }

    @Test(arguments: [ManualConnectionMode.routing, .direct], [ManualQuitChoice.cancel, .quit, .restoreAndRestart])
    func quitChoicesPreserveOrRestoreAsRequested(mode: ManualConnectionMode, choice: ManualQuitChoice) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "quit-choice-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "active")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let auth = home.appending(path: "auth.json")
        let official = Data(#"{"tokens":{"account_id":"official"}}"#.utf8)
        try official.write(to: auth)
        let store = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: home)
        _ = try await store.syncActiveCredential()
        try await store.addManualConfiguration(name: "Manual", domain: "example.test", key: "key", connectionMode: mode)
        let profile = try #require(try await store.loadRegistry().accounts.last)
        let desktop = SelectionDesktop()
        let models = SelectionModels()
        let router = LocalRoutingCoordinator(store: store, manualConfigurationClient: models)
        let model = AppModel(
            store: store, codex: SelectionClient(),
            switchService: SwitchService(desktop: desktop, store: store, codex: CredentialIdentity(), restartDesktop: false),
            routing: router, desktop: desktop, manualConfigurationClient: models)
        await model.start()
        await model.switchAccount(to: profile.id)
        #expect(model.visibleError == nil)
        let before = try Data(contentsOf: auth)
        let allowed = await model.prepareForTermination(choice: choice)
        #expect(allowed == (choice != .cancel))
        if choice == .restoreAndRestart {
            #expect(try Data(contentsOf: auth) == official)
            #expect(!model.hasActiveManualConfiguration)
            #expect(try await store.routingConfigurationState() == nil)
            #expect(await desktop.calls == ["close", "open", "close", "open"])
        } else {
            #expect(await desktop.calls == ["close", "open"])
            if choice == .cancel || mode == .direct {
                #expect(try Data(contentsOf: auth) == before)
            } else {
                #expect(try await store.routingConfigurationState()?.suspended == true)
            }
        }
        try await router.stop()
        model.stopBackgroundUsageRefresh()
        await model.waitForWeeklyUsageRefresh()
    }

    @Test(arguments: [ManualConnectionMode.routing, .direct])
    func deletingTheSelectedConfigurationReturnsToLoginAndRemovesItsFiles(mode: ManualConnectionMode) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "delete-selected-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "active")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let official = Data(#"{"tokens":{"account_id":"official"}}"#.utf8)
        try official.write(to: home.appending(path: "auth.json"))
        let store = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: home)
        _ = try await store.syncActiveCredential()
        try await store.addManualConfiguration(name: "Manual", domain: "example.test", key: "key", connectionMode: mode)
        let profile = try #require(try await store.loadRegistry().accounts.last)
        let desktop = SelectionDesktop()
        let models = SelectionModels()
        let router = LocalRoutingCoordinator(store: store, manualConfigurationClient: models)
        let model = AppModel(
            store: store, codex: SelectionClient(),
            switchService: SwitchService(desktop: desktop, store: store, codex: CredentialIdentity(), restartDesktop: false),
            routing: router, desktop: desktop, manualConfigurationClient: models)
        await model.start()
        await model.switchAccount(to: profile.id)
        await model.removeAccount(id: profile.id)
        #expect(model.visibleError == nil)
        #expect(!model.accounts.contains { $0.id == profile.id })
        let directory = await store.profileHome(id: profile.id)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
        #expect(try Data(contentsOf: home.appending(path: "auth.json")) == official)
        #expect(await desktop.calls == ["close", "open", "close", "open"])
        #expect(try await store.routingConfigurationState() == nil)
        let catalogURL = await store.routingModelCatalogURL
        #expect(!FileManager.default.fileExists(atPath: catalogURL.path))
        let base = root.appending(path: "store")
        #expect(try FileManager.default.contentsOfDirectory(atPath: base.path).allSatisfy { !$0.hasPrefix("recovery-backup-") })
        model.stopBackgroundUsageRefresh()
        await model.waitForWeeklyUsageRefresh()
    }

    @Test(arguments: [ManualConnectionMode.routing, .direct])
    func aBrokenManualConnectionCanReturnToTheSavedLogin(mode: ManualConnectionMode) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "broken-manual-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "active")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let auth = home.appending(path: "auth.json")
        let config = home.appending(path: "config.toml")
        let official = Data(#"{"tokens":{"account_id":"official"}}"#.utf8)
        let originalConfig = Data("model = \"original\"\n".utf8)
        try official.write(to: auth)
        try originalConfig.write(to: config)
        let store = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: home)
        let browser = try #require(try await store.syncActiveCredential().accounts.first)
        try await store.addManualConfiguration(name: "Manual", domain: "example.test", key: "key", connectionMode: mode)
        let profile = try #require(try await store.loadRegistry().accounts.last)
        let desktop = SelectionDesktop()
        let models = SelectionModels()
        let router = LocalRoutingCoordinator(store: store, manualConfigurationClient: models)
        let model = AppModel(
            store: store, codex: SelectionClient(),
            switchService: SwitchService(desktop: desktop, store: store, codex: CredentialIdentity(), restartDesktop: false),
            routing: router, desktop: desktop, manualConfigurationClient: models)
        await model.start()
        await model.switchAccount(to: profile.id)
        #expect(model.visibleError == nil)
        try Data("broken credentials".utf8).write(to: auth)
        try Data("broken configuration".utf8).write(to: config)
        await model.switchAccount(to: browser.id)
        #expect(model.visibleError == nil)
        #expect(model.activeAccountID == browser.id && !model.hasActiveManualConfiguration)
        #expect(try Data(contentsOf: auth) == official)
        #expect(try Data(contentsOf: config) == originalConfig)
        #expect(await desktop.calls == ["close", "open", "close", "open"])
        #expect(try await store.manualConfigurationDetails(id: profile.id).key == "key")
        model.stopBackgroundUsageRefresh()
        await model.waitForWeeklyUsageRefresh()
    }

    @Test func defaultsAndUnsupportedDirectFormat() async throws {
        let draft = ManualConfigurationDraft()
        #expect(draft.connectionMode == .routing)
        #expect(!draft.compatibleOpenAISessions)
        let root = FileManager.default.temporaryDirectory.appending(path: "direct-validation-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: root.appending(path: "active"))
        await #expect(throws: ManualConfigurationError.requiresRouting) {
            try await store.addManualConfiguration(
                name: "Chat", domain: "example.test", key: "key", upstreamAPIFormat: .chatCompletions,
                connectionMode: .direct)
        }
        #expect(try await store.loadRegistry().accounts.isEmpty)
        try await store.addManualConfiguration(name: "Legacy", domain: "example.test", key: "key")
        let legacy = try #require(try await store.loadRegistry().accounts.first)
        #expect(legacy.resolvedConnectionMode == .routing)
        #expect(legacy.reusesOpenAISessions)
        draft.load(try await store.manualConfigurationDetails(id: legacy.id))
        #expect(draft.connectionMode == .routing && draft.compatibleOpenAISessions)
    }

    @Test func quitPromptOnlyOfferedWhenASavedCodexLoginExists() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "quit-prompt-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "active")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let store = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: home)
        let desktop = SelectionDesktop()
        let models = SelectionModels()
        let model = AppModel(
            store: store, codex: SelectionClient(),
            switchService: SwitchService(desktop: desktop, store: store, codex: CredentialIdentity(), restartDesktop: false),
            routing: LocalRoutingCoordinator(store: store, manualConfigurationClient: models),
            desktop: desktop, manualConfigurationClient: models)
        await model.start()

        // No accounts at all yet.
        #expect(!model.hasSavedCodexLogin)

        // A manual configuration alone is not a Codex login.
        _ = try await model.addManualConfiguration(name: "Manual", domain: "example.test", key: "key")
        #expect(!model.hasSavedCodexLogin)

        model.stopBackgroundUsageRefresh()
        await model.waitForWeeklyUsageRefresh()
    }
}

private actor SelectionDesktop: DesktopControlling {
    private(set) var calls: [String] = []
    private(set) var configurationsAtClose: [Data] = []
    private(set) var configurationsAtOpen: [Data] = []
    private(set) var credentialsAtClose: [Data] = []
    private(set) var credentialsAtOpen: [Data] = []
    let configURL: URL?
    let authURL: URL?
    let failure: String?
    init(configURL: URL? = nil, authURL: URL? = nil, failure: String? = nil) {
        self.configURL = configURL
        self.authURL = authURL
        self.failure = failure
    }
    func closeDesktop() async throws {
        calls.append("close")
        if let configURL { configurationsAtClose.append(try Data(contentsOf: configURL)) }
        if let authURL { credentialsAtClose.append(try Data(contentsOf: authURL)) }
        if failure == "close" { throw CodexClientError.identityUnavailable }
    }
    func reopenDesktop() async throws {
        calls.append("open")
        if let configURL { configurationsAtOpen.append(try Data(contentsOf: configURL)) }
        if let authURL { credentialsAtOpen.append(try Data(contentsOf: authURL)) }
        if failure == "open" { throw CodexClientError.identityUnavailable }
    }
}

private actor SelectionUsageClient: AccountClient {
    private var remaining = 100
    func setRemaining(_ value: Int) { remaining = value }
    func readIdentity(profileHome: URL) async throws -> AccountIdentity {
        try await CredentialIdentity().readIdentity(profileHome: profileHome)
    }
    func login(profileHome: URL) async throws -> AccountIdentity { throw CodexClientError.identityUnavailable }
    func readWeeklyUsage(profileHome: URL) async throws -> WeeklyUsage {
        WeeklyUsage(remainingPercent: 42, resetsAt: Date(timeIntervalSince1970: 2_000_000_000),
            fiveHourRemainingPercent: remaining, fiveHourResetsAt: Date(timeIntervalSince1970: 2_000_000_000))
    }
    func consumeResetCredit(profileHome: URL, creditID: String, idempotencyKey: String) async throws -> ResetCreditOutcome {
        throw CodexClientError.identityUnavailable
    }
}

private struct SelectionModels: ModelListFetching, ResponsesCapabilityChecking {
    var support: ResponsesEndpointSupport = .supported

    func responsesSupport(domain: String, key: String) async -> ResponsesEndpointSupport { support }

    func fetchModels(domain: String, key: String) async throws -> [String] {
        if domain.contains("reject.example.test") { throw ModelListError.authentication }
        return ["model-z", "model-a"]
    }
}

private struct SelectionClient: AccountClient {
    func readIdentity(profileHome: URL) async throws -> AccountIdentity {
        try await CredentialIdentity().readIdentity(profileHome: profileHome)
    }
    func login(profileHome: URL) async throws -> AccountIdentity { throw CodexClientError.identityUnavailable }
    func readWeeklyUsage(profileHome: URL) async throws -> WeeklyUsage { throw CodexClientError.identityUnavailable }
    func consumeResetCredit(profileHome: URL, creditID: String, idempotencyKey: String) async throws -> ResetCreditOutcome {
        throw CodexClientError.identityUnavailable
    }
}
