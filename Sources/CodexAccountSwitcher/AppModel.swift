import SwitcherCore
import Combine
import Foundation
import ServiceManagement
import AppKit
import UserNotifications

enum ManualQuitChoice {
    case cancel
    case quit
    case restoreAndRestart
}

enum LaunchAtLoginState: Equatable {
    case disabled
    case enabled
    case requiresApproval
    case unavailable

    init(status: SMAppService.Status) {
        switch status {
        case .notRegistered:
            self = .disabled
        case .enabled:
            self = .enabled
        case .requiresApproval:
            self = .requiresApproval
        case .notFound:
            self = .unavailable
        @unknown default:
            self = .unavailable
        }
    }

    var isOn: Bool {
        self == .enabled || self == .requiresApproval
    }
}

@MainActor
final class AppModel: AccountController, @MainActor ObservableObject {
    @Published private(set) var launchAtLoginState: LaunchAtLoginState = .disabled
    @Published private(set) var recoveryNotice: String?
    @Published var toolProfiles: [ExternalTool: [ToolAccountProfile]] = [:]
    @Published var toolActiveProfileIDs: [ExternalTool: UUID] = [:]
    @Published var toolLiveIdentities: [ExternalTool: String] = [:]
    @Published var toolNotice: String?
    @Published var isToolBusy = false
    var toolAccountService: ToolAccountService?
    // Account pages share this selection. Settings has its own navigation.
    private let clientDefaults: UserDefaults
    @Published var selectedClientTool: SwitcherClientTool = .codex {
        didSet {
            toolNotice = nil
            refreshAppliedConfiguration()
        }
    }
    @Published var clientConfigurations: [ClientConfiguration] = []
    @Published var appliedClientIDs: [SwitcherClientTool: UUID] = [:]
    static let pinLimit = 3
    @Published private(set) var pinnedClients: [SwitcherClientTool] {
        didSet { clientDefaults.set(pinnedClients.map(\.rawValue), forKey: "pinnedClients") }
    }

    var clientShortcuts: [SwitcherClientTool] {
        pinnedClients.filter { $0 != selectedClientTool }
    }

    func togglePin(_ client: SwitcherClientTool) {
        if pinnedClients.contains(client) {
            pinnedClients.removeAll { $0 == client }
        } else if pinnedClients.count < Self.pinLimit {
            pinnedClients.append(client)
        }
    }

    func accountCount(for client: SwitcherClientTool) -> Int {
        if client == .codex { return accounts.count }
        let logins = client.externalTool.flatMap { toolProfiles[$0]?.count } ?? 0
        return logins + clientConfigurations.filter { $0.client == client }.count
    }

    @Published var toolClientSettings: ToolClientSettings = .default
    @Published var claudeManualAPIConfiguration: ClaudeManualAPIConfiguration = .init()
    private var routing: LocalRoutingCoordinator?
    private var selectionDesktop: (any DesktopControlling)?
    private let selectionModelClient: any ModelListFetching
    @Published private var isSelectingConfiguration = false
    @Published private var isEditingManualConfiguration = false { didSet { onSettledChange?() } }
    private var didCheckLegacyRoute = false
    private var routingPrepared = false
    private var routingPreparation: Task<Void, Never>?
    var hasActiveManualConfiguration: Bool {
        routingTarget != nil || accounts.contains { $0.id == activeAccountID && $0.isManualConfiguration }
    }
    /// Whether at least one saved (non-manual) Codex login account exists,
    /// i.e. there is a Codex login to switch back to on quit.
    var hasSavedCodexLogin: Bool {
        accounts.contains { !$0.isManualConfiguration }
    }
    var routingTarget: AccountProfile? { routing?.target }
    var isRoutingBusy: Bool { isSelectingConfiguration || isEditingManualConfiguration || (routing?.isBusy ?? false) }
    var displayedRemainingPercent: Int? { routingTarget == nil ? activeRemainingPercent : nil }
    var displayedActiveAccountID: UUID? { routingTarget?.id ?? activeAccountID }
    var onSettledChange: (@MainActor () -> Void)?

    func redeemDisplayedAccountReset(id: UUID) async {
        guard !isRoutingBusy, !hasActiveManualConfiguration else { return }
        await redeemResetForCurrentAccount(id: id)
    }

    init(
        store: AccountStore, codex: any AccountClient, switchService: any SwitchServicing,
        subscriptionClient: (any SubscriptionClient)? = nil, desktop: (any DesktopControlling)? = nil,
        manualConfigurationClient: any ModelListFetching = ModelListClient(),
        clientDefaults: UserDefaults = .standard
    ) {
        self.clientDefaults = clientDefaults
        let saved = clientDefaults.stringArray(forKey: "pinnedClients") ?? SwitcherClientTool.allCases.map(\.rawValue)
        var pins: [SwitcherClientTool] = []
        for raw in saved {
            if let client = SwitcherClientTool(rawValue: raw), !pins.contains(client) {
                pins.append(client)
                if pins.count == Self.pinLimit { break }
            }
        }
        pinnedClients = pins
        selectionModelClient = manualConfigurationClient
        selectionDesktop = desktop
        super.init(store: store, codex: codex, switchService: switchService, subscriptionClient: subscriptionClient, manualConfigurationClient: manualConfigurationClient)
        onWillChange = { [weak self] in self?.objectWillChange.send() }
        onChange = { [weak self] in self?.onSettledChange?() }
        refreshLaunchAtLoginStatus()
    }

    convenience init(store: AccountStore, codex: any AccountClient, switchService: any SwitchServicing,
                     routing: LocalRoutingCoordinator, desktop: (any DesktopControlling)? = nil, manualConfigurationClient: any ModelListFetching = ModelListClient()) {
        self.init(store: store, codex: codex, switchService: switchService, desktop: desktop, manualConfigurationClient: manualConfigurationClient)
        self.routing = routing
    }

    static func live() -> AppModel {
        let store = AccountStore()
        let codex = CodexClient()
        let model = AppModel(
            store: store,
            codex: codex,
            switchService: SwitchService(desktop: DesktopController(), store: store, codex: CredentialIdentity(), restartDesktop: false),
            subscriptionClient: LiveSubscriptionClient(), desktop: DesktopController()
        )
        model.toolAccountService = ToolAccountService(
            baseURL: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appending(path: "Codex Account Switcher", directoryHint: .isDirectory)
        )
        let routing = LocalRoutingCoordinator(store: store, beforeUpdatingProfile: { home in
            try await codex.stopUsageSession(profileHome: home)
        })
        model.routing = routing
        model.onManualConfigurationFailure = { [weak model] in
            guard let model else { return false }
            do { try await model.performOfficialRecovery(); return true }
            catch { model.reportError(error); return false }
        }
        routing.onAuthenticationFailure = { [weak model] failedTarget in
            guard let model, !model.isMutating, !model.isRoutingBusy else { return }
            let failedID = model.routingTarget?.id
            Task {
                guard let failedID, model.routingTarget?.id == failedID, model.routing?.currentUpstream == failedTarget, !model.isMutating, !model.isRoutingBusy else { return }
                do { try await model.performOfficialRecovery() }
                catch { model.reportError(error) }
            }
        }
        routing.onChange = { [weak model] in
            if model?.routing?.requiresManualRestart == true {
                model?.recoveryNotice = model?.text("manual_restart_required")
            }
            model?.objectWillChange.send()
            model?.onSettledChange?()
        }
        return model
    }

    override func start() async {
        if !routingPrepared {
            routingPrepared = true
            routingPreparation = Task { [weak self] in
                guard let self else { return }
                do { try await routing?.resume() }
                catch {
                    reportError(error)
                    do { try await performOfficialRecovery() } catch { reportError(error) }
                }
            }
        }
        await routingPreparation?.value
        routingPreparation = nil
        await super.start()
        if !didCheckLegacyRoute, routing != nil {
            didCheckLegacyRoute = true
            if routingTarget == nil, let active = accounts.first(where: { $0.id == activeAccountID }),
               active.isManualConfiguration, active.resolvedConnectionMode == .routing {
                await startRouting(to: active.id)
            }
        }
    }

    func startRouting(to id: UUID) async {
        guard !isMutating, !isAddingAccount, let routing else { return }
        do { try await routing.route(to: id); visibleError = nil }
        catch {
            reportError(error)
            if let failure = error as? LocalRoutingError, case .unavailable = failure {
                do { try await performOfficialRecovery() } catch { reportError(error) }
            }
        }
    }

    func stopRouting() async {
        guard !isMutating, !isAddingAccount else { return }
        do { try await routing?.stop(); visibleError = nil }
        catch { reportError(error) }
    }

    override func switchAccount(to id: UUID) async {
        guard !isRoutingBusy, !isMutating, !isAddingAccount else { return }
        guard let account = accounts.first(where: { $0.id == id }) else { return }
        let wasManual = hasActiveManualConfiguration
        isSelectingConfiguration = true
        defer { isSelectingConfiguration = false }
        let desktop = account.isManualConfiguration || wasManual || id != activeAccountID ? selectionDesktop : nil
        do {
            // Validate before quitting. Apply only after the old client has exited,
            // so its shutdown cannot overwrite the new auth/configuration files.
            if account.isManualConfiguration && account.resolvedConnectionMode == .routing {
                guard let routing else { throw ManualConfigurationError.requiresRouting }
                try await routing.validateTarget(to: id)
            } else if account.isManualConfiguration {
                let details = try await manualConfigurationDetails(id: id)
                let domain = details.profile.apiBaseURL ?? ""
                if await selectionModelClient.responsesSupport(domain: domain, key: details.key) == .unsupported {
                    throw ManualConfigurationError.responsesUnsupported
                }
                _ = try await selectionModelClient.fetchModels(
                    domain: domain, key: details.key,
                    fallbackModelID: details.profile.modelID)
                let latest = try await manualConfigurationDetails(id: id)
                guard details.profile == latest.profile, details.key == latest.key else {
                    throw ManualConfigurationError.staleConfiguration
                }
            }
            if let desktop { try await desktop.closeDesktop() }
        } catch { reportError(error); return }

        var failure: (any Error)?
        do {
            if account.isManualConfiguration && account.resolvedConnectionMode == .routing {
                guard let routing else { throw ManualConfigurationError.requiresRouting }
                try await routing.route(to: id)
                visibleError = nil
            } else {
                if !account.isManualConfiguration && wasManual {
                    try await performOfficialRecovery()
                }
                if let routing, routing.target != nil { try await routing.stop() }
                await super.switchAccount(to: id, reapplyCurrent: account.isManualConfiguration)
                if let error = visibleError { throw error }
            }
        } catch { failure = error }
        if let desktop {
            do { try await desktop.reopenDesktop() }
            catch {
                let prior = failure.map { $0.localizedDescription + " " } ?? ""
                failure = OperationError.stage(.reopenDesktop,
                    NSError(domain: "SwitcherSelection", code: 1,
                            userInfo: [NSLocalizedDescriptionKey: prior + error.localizedDescription]))
            }
        }
        if let failure { reportError(failure) }
        else { visibleError = nil; recoveryNotice = nil }
    }

    override func updateManualConfiguration(id: UUID, name: String, domain: String, key: String,
        modelID: String?, upstreamAPIFormat: UpstreamAPIFormat, note: String? = nil,
        expected: ManualConfigurationDetails? = nil, connectionMode: ManualConnectionMode? = nil,
        compatibleOpenAISessions: Bool? = nil, appliesToActiveConfiguration: Bool = true) async throws {
        guard !isRoutingBusy, !isMutating, !isAddingAccount else { throw AccountStoreError.accountOperationInProgress }
        isEditingManualConfiguration = true
        defer { isEditingManualConfiguration = false }
        try await super.updateManualConfiguration(
            id: id, name: name, domain: domain, key: key, modelID: modelID,
            upstreamAPIFormat: upstreamAPIFormat, note: note, expected: expected,
            connectionMode: connectionMode, compatibleOpenAISessions: compatibleOpenAISessions,
            appliesToActiveConfiguration: false)
        recoveryNotice = text("manual_saved_select_to_apply")
    }

    func repairManualConfiguration(id: UUID) async {
        await switchAccount(to: id)
    }

    func recoverCodexAccount() async {
        guard !isMutating, !isRoutingBusy, !isAddingAccount else { return }
        do { try await performOfficialRecovery() }
        catch { reportError(error) }
    }

    private func performOfficialRecovery() async throws {
        guard !isEditingManualConfiguration else { throw AccountStoreError.accountOperationInProgress }
        isEditingManualConfiguration = true
        defer { isEditingManualConfiguration = false }
        try await restoreOfficialAccount()
        await routing?.stopAfterOfficialRecovery()
        recoveryNotice = text("official_account_restored")
    }

    override func removeAccount(id: UUID) async {
        if let account = accounts.first(where: { $0.id == id }), account.isManualConfiguration,
           id == displayedActiveAccountID {
            guard let browser = accounts.first(where: { !$0.isManualConfiguration }) else {
                reportError(CodexClientError.loginFailed(text("manual_delete_needs_login")))
                return
            }
            await switchAccount(to: browser.id)
            guard visibleError == nil, !hasActiveManualConfiguration else { return }
        }
        await super.removeAccount(id: id)
    }

    func prepareForTermination(choice: ManualQuitChoice = .quit) async -> Bool {
        guard !isRoutingBusy, !isMutating, choice != .cancel else { return false }
        if choice == .restoreAndRestart && hasActiveManualConfiguration {
            guard let browser = accounts.first(where: { !$0.isManualConfiguration }) else {
                reportError(CodexClientError.loginFailed(text("manual_recovery_needs_login")))
                return false
            }
            await switchAccount(to: browser.id)
            guard visibleError == nil, !hasActiveManualConfiguration else { return false }
        }
        cancelAddingAccount()
        stopBackgroundUsageRefresh()
        await waitForWeeklyUsageRefresh()
        do { try await routing?.suspendForTermination(); return true }
        catch { reportError(error); return false }
    }

    func chooseLowUsageThreshold(_ threshold: Int?) async {
        do {
            if threshold != nil, settings.lowUsageThreshold == nil {
                guard Bundle.main.bundleIdentifier != nil else {
                    showNotificationError(key: "low_usage_app_bundle")
                    return
                }
                let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
                guard granted else {
                    showNotificationError(key: "low_usage_permission")
                    return
                }
            }
            try await setLowUsageThreshold(threshold)
        } catch {
            reportError(error)
        }
    }

    func postLowUsageNotification(title: String, message: String) {
        Task {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = message
            do {
                try await UNUserNotificationCenter.current().add(
                    UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
                )
            } catch {
                reportError(error)
            }
        }
    }

    private func showNotificationError(key: String) {
        visibleError = OperationError(
            stage: nil,
            titleKey: "operation_failed",
            messageKey: key,
            message: text(key),
            underlyingDescription: nil
        )
    }

    var launchesAtLogin: Bool { launchAtLoginState.isOn }
    var launchAtLoginRequiresApproval: Bool { launchAtLoginState == .requiresApproval }
    var launchAtLoginUnavailable: Bool { launchAtLoginState == .unavailable }

    func refreshLaunchAtLoginStatus() {
        let next = LaunchAtLoginState(status: SMAppService.mainApp.status)
        if next != launchAtLoginState {
            launchAtLoginState = next
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            reportError(error)
        }
        refreshLaunchAtLoginStatus()
    }

    func openLoginItemsSettings() { SMAppService.openSystemSettingsLoginItems() }

    func revealResetExpiryLog() {
        if FileManager.default.fileExists(atPath: resetExpiryLogURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([resetExpiryLogURL])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([resetExpiryLogURL.deletingLastPathComponent()])
        }
    }
}
