import AppKit
import Foundation
import SwitcherCore

extension AppModel {
    /// Service used by the Other Tools page. `live()` wires it to the Codex
    /// store's base directory; tests that build AppModel without `live()`
    /// get the same default location AccountStore uses on macOS.
    var resolvedToolAccountService: ToolAccountService {
        if let toolAccountService { return toolAccountService }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let service = ToolAccountService(
            baseURL: support.appending(path: "Codex Account Switcher", directoryHint: .isDirectory)
        )
        toolAccountService = service
        return service
    }

    func loadToolAccounts() {
        let service = resolvedToolAccountService
        for tool in ExternalTool.allCases {
            toolProfiles[tool] = (try? service.profiles(tool: tool)) ?? []
            toolActiveProfileIDs[tool] = (try? service.activeProfileID(tool: tool)) ?? nil
            if tool == .claudeCode { toolClientSettings = (try? service.loadClientSettings()) ?? .default }
            if tool == .claudeCode { claudeManualAPIConfiguration = (try? service.loadClaudeManualAPIConfiguration()) ?? .init() }
            if let identity = service.liveIdentity(tool: tool) {
                toolLiveIdentities[tool] = identity.email ?? identity.accountID ?? tool.displayName
            } else {
                toolLiveIdentities.removeValue(forKey: tool)
            }
        }
    }

    func saveCurrentToolAccount(_ tool: ExternalTool) async {
        guard !isToolBusy else { return }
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
        guard !isToolBusy else { return }
        isToolBusy = true
        defer { isToolBusy = false }
        let service = resolvedToolAccountService

        // Antigravity keeps its login in memory/shared state while running;
        // writing underneath it would be overwritten on exit. Quit it first
        // and reopen afterwards (only if it was running).
        var reopenAntigravity = false
        if profile.tool == .antigravity {
            reopenAntigravity = await quitAntigravityIfRunning()
        }

        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try service.switchTo(tool: profile.tool, id: profile.id)
            }.value
            if reopenAntigravity, toolClientSettings.antigravityReopenAfterSwitch { relaunchAntigravity() }
            let hint = text(profile.tool == .claudeCode ? "claude_restart_hint" : "antigravity_restart_hint")
            if result.warnings.contains("claude_keychain_write_failed")
                || result.warnings.contains("antigravity_keychain_write_failed")
                || result.warnings.contains("claude_credentials_file_not_mirrored") {
                toolNotice = String(format: text("tool_switched"), result.profile.displayTitle, text("tool_keychain_warning"))
            } else {
                toolNotice = String(format: text("tool_switched"), result.profile.displayTitle, hint)
            }
            loadToolAccounts()
        } catch {
            if reopenAntigravity, toolClientSettings.antigravityReopenAfterSwitch { relaunchAntigravity() }
            reportError(error)
        }
    }

    func deleteToolAccount(_ profile: ToolAccountProfile) async {
        guard !isToolBusy else { return }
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
        try? resolvedToolAccountService.saveClientSettings(toolClientSettings)
    }

    func setClaudeConfigDirOverride(_ value: String) {
        toolClientSettings.claudeConfigDirOverride = value.trimmingCharacters(in: .whitespacesAndNewlines)
        try? resolvedToolAccountService.saveClientSettings(toolClientSettings)
        loadToolAccounts()
    }

    func setAntigravityReopenAfterSwitch(_ enabled: Bool) {
        toolClientSettings.antigravityReopenAfterSwitch = enabled
        try? resolvedToolAccountService.saveClientSettings(toolClientSettings)
    }

    func setAntigravityGeminiDirOverride(_ value: String) {
        toolClientSettings.antigravityGeminiDirOverride = value.trimmingCharacters(in: .whitespacesAndNewlines)
        try? resolvedToolAccountService.saveClientSettings(toolClientSettings)
        loadToolAccounts()
    }

    /// Persists the Claude Code manual API override into its settings.json
    /// and refreshes the visible fields from disk.
    func saveClaudeManualAPIConfiguration(_ configuration: ClaudeManualAPIConfiguration) {
        do {
            try resolvedToolAccountService.saveClaudeManualAPIConfiguration(configuration)
            claudeManualAPIConfiguration = (try? resolvedToolAccountService.loadClaudeManualAPIConfiguration()) ?? configuration
            toolNotice = text("tool_claude_manual_saved")
        } catch {
            reportError(error)
        }
    }

    var resolvedClaudeConfigDirPath: String { resolvedToolAccountService.displayClaudeConfigDir().path }
    var resolvedGeminiDirPath: String { resolvedToolAccountService.displayGeminiDir().path }

    /// Returns true if Antigravity was running (and is now quit).
    private func quitAntigravityIfRunning() async -> Bool {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.antigravity")
        guard !apps.isEmpty else { return false }
        for app in apps { app.terminate() }
        for _ in 0..<50 {
            if NSRunningApplication.runningApplications(withBundleIdentifier: "com.google.antigravity").isEmpty {
                return true
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return true
    }

    private func relaunchAntigravity() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.antigravity") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
    }
}
