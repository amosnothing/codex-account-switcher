import Foundation
import SwitcherCore

extension AppModel {
    var resolvedToolAccountService: ToolAccountService {
        if let toolAccountService { return toolAccountService }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let service = ToolAccountService(
            baseURL: support.appending(path: "Codex Account Switcher", directoryHint: .isDirectory)
        )
        toolAccountService = service
        return service
    }

    var configurationStore: ClientConfigurationStore {
        ClientConfigurationStore(service: resolvedToolAccountService)
    }

    func loadToolAccounts() {
        let service = resolvedToolAccountService
        do {
            toolProfiles[.claudeCode] = try service.profiles(tool: .claudeCode)
            toolActiveProfileIDs[.claudeCode] = try service.activeProfileID(tool: .claudeCode)
            toolClientSettings = try service.loadClientSettings()
            claudeManualAPIConfiguration = try service.loadClaudeManualAPIConfiguration()
            let identity = service.liveIdentity(tool: .claudeCode)
            toolLiveIdentities[.claudeCode] = identity?.email ?? identity?.accountID
        } catch { reportError(error) }
        refreshConfigurations()
    }

    func refreshConfigurations() {
        do {
            clientConfigurations = try configurationStore.profiles()
            appliedClientIDs = [:]
            refreshAppliedConfiguration()
        } catch { reportConfigurationError(error) }
    }

    func refreshAppliedConfiguration() {
        let client = selectedClientTool
        guard client != .codex else { return }
        do {
            appliedClientIDs[client] = try configurationStore.appliedID(for: client, profiles: clientConfigurations)
        } catch {
            appliedClientIDs[client] = nil
            reportConfigurationError(error)
        }
    }

    func reportConfigurationError(_ error: Error) {
        if let error = error as? ManualConfigurationError {
            reportError(error)
        } else {
            let message = text(error is ClientConfigError ? "client_model_conflict" : "client_write_error")
            reportError(
                NSError(domain: "UniSwitch.Configuration", code: 1, userInfo: [NSLocalizedDescriptionKey: message]))
        }
    }

    func applyConfiguration(_ profile: ClientConfiguration) {
        do {
            try configurationStore.apply(profile)
            loadToolAccounts()
            toolNotice = text(profile.client.applyHint)
        } catch { reportConfigurationError(error) }
    }

    func clearClaudeOverride() {
        guard !isToolBusy else { return }
        do {
            try configurationStore.setClaude(.init())
            loadToolAccounts()
            toolNotice = text("claude_restart_hint")
        } catch { reportConfigurationError(error) }
    }

    func saveCurrentToolAccount(_ tool: ExternalTool) async {
        guard !isToolBusy, tool == .claudeCode else { return }
        isToolBusy = true
        defer { isToolBusy = false }
        let service = resolvedToolAccountService
        do {
            let profile = try await Task.detached(priority: .userInitiated) {
                try service.saveCurrent(tool: tool)
            }.value
            toolNotice = format("tool_saved", profile.displayTitle)
            loadToolAccounts()
        } catch ToolAccountError.noLiveLogin {
            toolNotice = format("tool_no_live_login", tool.displayName)
        } catch {
            reportError(error)
        }
    }

    func switchToolAccount(_ profile: ToolAccountProfile) async {
        guard !isToolBusy, profile.tool == .claudeCode else { return }
        isToolBusy = true
        defer { isToolBusy = false }
        let service = resolvedToolAccountService

        do {
            let previous = try service.loadClaudeManualAPIConfiguration()
            try configurationStore.setClaude(.init())
            let result: ToolSwitchResult
            do {
                result = try await Task.detached(priority: .userInitiated) {
                    try service.switchTo(tool: profile.tool, id: profile.id)
                }.value
            } catch {
                if !previous.isEmpty { try service.saveClaudeManualAPIConfiguration(previous) }
                throw error
            }
            let hint = text("claude_restart_hint")
            if result.warnings.contains("claude_keychain_write_failed")
                || result.warnings.contains("claude_credentials_file_not_mirrored")
            {
                toolNotice = String(
                    format: text("tool_switched"), result.profile.displayTitle, text("tool_keychain_warning"))
            } else {
                toolNotice = String(format: text("tool_switched"), result.profile.displayTitle, hint)
            }
            loadToolAccounts()
        } catch {
            reportError(error)
        }
    }

    func deleteToolAccount(_ profile: ToolAccountProfile) async {
        guard !isToolBusy, profile.tool == .claudeCode else { return }
        isToolBusy = true
        defer { isToolBusy = false }
        let service = resolvedToolAccountService
        do {
            try await Task.detached(priority: .userInitiated) {
                try service.delete(tool: profile.tool, id: profile.id)
            }.value
            loadToolAccounts()
        } catch {
            reportError(error)
        }
    }

    func setClaudeMirrorCredentialsFile(_ enabled: Bool) {
        toolClientSettings.claudeMirrorCredentialsFile = enabled
        do { try resolvedToolAccountService.saveClientSettings(toolClientSettings) } catch {
            reportConfigurationError(error)
        }
    }

    func setClaudeConfigDirOverride(_ value: String) {
        toolClientSettings.claudeConfigDirOverride = value.trimmingCharacters(in: .whitespacesAndNewlines)
        do { try resolvedToolAccountService.saveClientSettings(toolClientSettings) } catch {
            reportConfigurationError(error)
        }
        loadToolAccounts()
    }

    var resolvedClaudeConfigDirPath: String { resolvedToolAccountService.displayClaudeConfigDir().path }
}

extension SwitcherClientTool {
    var applyHint: String {
        switch self {
        case .claudeCode: "client_claude_hint"
        case .deepSeek: "client_deepseek_hint"
        case .workBuddy: "client_workbuddy_hint"
        case .codex: "manual_restart_required"
        }
    }
}
