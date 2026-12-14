import Foundation
#if os(macOS)
import SQLite3
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif
#if canImport(Darwin)
import Darwin
#endif

// Account switching for third-party AI coding tools (Claude Code, Antigravity).
//
// Codex keeps its dedicated store/controller. These tools only swap the login
// artifacts the tool itself reads, captured as opaque secret bundles:
//
// - Claude Code: the Keychain item `Claude Code-credentials` takes precedence
//   on macOS (file fallback `~/.claude/.credentials.json`), plus the
//   `oauthAccount`/`userID` identity keys inside `~/.claude.json`. Everything
//   else in `~/.claude.json` (projects, MCP servers, history) stays shared.
// - Antigravity: the Keychain item `gemini`/`antigravity` shared by the CLI
//   (`agy`) and the 2.x app, its mirror token files under `~/.gemini`, and the
//   `antigravityUnifiedStateSync.*` rows of the editor's `state.vscdb`.

public enum ExternalTool: String, Codable, CaseIterable, Sendable {
    case claudeCode
    case antigravity

    public var displayName: String {
        switch self {
        case .claudeCode: return "Claude Code"
        case .antigravity: return "Antigravity"
        }
    }
}

public struct ToolAccountProfile: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let tool: ExternalTool
    public var email: String?
    public var accountID: String?
    public let createdAt: Date
    public var lastUsedAt: Date?

    public var displayTitle: String { email ?? accountID ?? tool.displayName }

    public init(
        id: UUID = UUID(), tool: ExternalTool, email: String? = nil,
        accountID: String? = nil, createdAt: Date = Date(), lastUsedAt: Date? = nil
    ) {
        self.id = id; self.tool = tool; self.email = email
        self.accountID = accountID; self.createdAt = createdAt; self.lastUsedAt = lastUsedAt
    }
}

public struct ToolSwitchResult: Equatable, Sendable {
    public var profile: ToolAccountProfile
    /// Non-fatal degradation (e.g. Keychain write failed, file mirror written).
    public var warnings: [String]
    public init(profile: ToolAccountProfile, warnings: [String] = []) {
        self.profile = profile; self.warnings = warnings
    }
}

public enum ToolAccountError: Error, Equatable, Sendable, CustomStringConvertible {
    case noLiveLogin(ExternalTool)
    case profileNotFound(UUID)
    case corruptedStore
    case applyFailed(ExternalTool)
    case invalidManualConfiguration

    public var description: String {
        switch self {
        case .noLiveLogin(let tool): return "No \(tool.displayName) login was found on this Mac."
        case .profileNotFound: return "That saved tool account no longer exists."
        case .corruptedStore: return "The saved tool account store is corrupted."
        case .applyFailed(let tool): return "Failed to apply the \(tool.displayName) login; the previous login was restored."
        case .invalidManualConfiguration:
            return "Enter a valid API base URL (http/https, no credentials), a whitespace-free API key, and a valid model ID."
        }
    }
}

/// Minimal Keychain abstraction so tests can inject an in-memory fake and
/// non-macOS platforms can run file-only.
public protocol ToolKeychainServicing: Sendable {
    func read(service: String, account: String?) throws -> Data?
    func write(service: String, account: String, secret: Data) throws
}

public struct ToolAccountBundle: Equatable, Sendable {
    public var slots: [String: Data]
    public var email: String?
    public var accountID: String?
    public init(slots: [String: Data], email: String? = nil, accountID: String? = nil) {
        self.slots = slots; self.email = email; self.accountID = accountID
    }
    public var isEmpty: Bool { slots.isEmpty }
}

private struct ToolAccountRegistry: Codable, Equatable {
    var profiles: [ToolAccountProfile] = []
    var activeByTool: [String: UUID] = [:]
}

/// Every client this app can switch accounts for. Codex is the original;
/// Claude Code and Antigravity get the same first-class treatment (own
/// account list in the popover/manage pages, own settings section).
public enum SwitcherClientTool: String, Codable, CaseIterable, Identifiable, Sendable {
    case codex
    case claudeCode
    case antigravity

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .codex: return "Codex"
        case .claudeCode: return "Claude Code"
        case .antigravity: return "Antigravity"
        }
    }

    public var systemImage: String {
        switch self {
        case .codex: return "terminal"
        case .claudeCode: return "sparkles"
        case .antigravity: return "rocket"
        }
    }

    public var externalTool: ExternalTool? {
        switch self {
        case .codex: return nil
        case .claudeCode: return .claudeCode
        case .antigravity: return .antigravity
        }
    }
}

/// Per-tool settings for Claude Code / Antigravity, shown in their own
/// Settings sections and applied by the switcher (not just stored).
public struct ToolClientSettings: Codable, Equatable, Sendable {
    /// Also write `~/.claude/.credentials.json` on switch (default on).
    /// Turn off to switch only the Keychain entry on macOS.
    public var claudeMirrorCredentialsFile: Bool = true
    /// Overrides `CLAUDE_CONFIG_DIR` / `~/.claude` when non-empty.
    public var claudeConfigDirOverride: String = ""
    /// Reopen Antigravity after a switch quit it (default on).
    public var antigravityReopenAfterSwitch: Bool = true
    /// Overrides `~/.gemini` when non-empty.
    public var antigravityGeminiDirOverride: String = ""

    public init(
        claudeMirrorCredentialsFile: Bool = true,
        claudeConfigDirOverride: String = "",
        antigravityReopenAfterSwitch: Bool = true,
        antigravityGeminiDirOverride: String = ""
    ) {
        self.claudeMirrorCredentialsFile = claudeMirrorCredentialsFile
        self.claudeConfigDirOverride = claudeConfigDirOverride
        self.antigravityReopenAfterSwitch = antigravityReopenAfterSwitch
        self.antigravityGeminiDirOverride = antigravityGeminiDirOverride
    }

    public static let `default` = ToolClientSettings()
}

/// Manual API override for Claude Code, persisted in the `env` block of
/// `~/.claude/settings.json` (ANTHROPIC_BASE_URL / ANTHROPIC_AUTH_TOKEN /
/// ANTHROPIC_MODEL) — the same mechanism Claude Code itself documents.
/// Empty fields remove the corresponding env key. Antigravity has no
/// equivalent public setting, so manual endpoints/models are Codex/Claude only.
public struct ClaudeManualAPIConfiguration: Codable, Equatable, Sendable {
    public var baseURL: String = ""
    public var authToken: String = ""
    public var modelID: String = ""

    public init(baseURL: String = "", authToken: String = "", modelID: String = "") {
        self.baseURL = baseURL; self.authToken = authToken; self.modelID = modelID
    }

    public var isEmpty: Bool {
        baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && authToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Trimmed copy with every field validated; throws on invalid input so a
    /// bad edit never half-writes settings.json.
    public func validated() throws -> ClaudeManualAPIConfiguration {
        let baseURL = self.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let authToken = self.authToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let modelID = self.modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        if !baseURL.isEmpty {
            guard let url = URLComponents(string: baseURL),
                  ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
                  let host = url.host, !host.isEmpty,
                  url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
                  !baseURL.contains(where: { $0.isWhitespace })
            else { throw ToolAccountError.invalidManualConfiguration }
        }
        if !authToken.isEmpty {
            guard authToken.utf8.count <= 16_384,
                  authToken.utf8.allSatisfy({ $0 > 32 && $0 < 127 })
            else { throw ToolAccountError.invalidManualConfiguration }
        }
        if !modelID.isEmpty && !ManualAPIConfiguration.validModelID(modelID) {
            throw ToolAccountError.invalidManualConfiguration
        }
        return ClaudeManualAPIConfiguration(baseURL: baseURL, authToken: authToken, modelID: modelID)
    }
}

public final class ToolAccountService: @unchecked Sendable {
    public let baseURL: URL
    public let homeDirectory: URL
    private let fileManager: FileManager
    private let keychain: (any ToolKeychainServicing)?
    private let lock = NSLock()

    public init(
        baseURL: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        keychain: (any ToolKeychainServicing)? = ToolAccountService.defaultKeychain(),
        fileManager: FileManager = .default
    ) {
        self.baseURL = baseURL
        self.homeDirectory = homeDirectory
        self.fileManager = fileManager
        self.keychain = keychain
    }

    public static func defaultKeychain() -> (any ToolKeychainServicing)? {
        #if os(macOS)
        return SecurityCLIKeychain()
        #else
        return nil
        #endif
    }

    // MARK: - Per-tool settings

    private var clientSettingsURL: URL { baseURL.appending(path: "tool-client-settings.json") }

    public func loadClientSettings() throws -> ToolClientSettings {
        guard fileManager.fileExists(atPath: clientSettingsURL.path) else { return .default }
        do {
            return try JSONDecoder().decode(ToolClientSettings.self, from: Data(contentsOf: clientSettingsURL))
        } catch {
            throw ToolAccountError.corruptedStore
        }
    }

    public func saveClientSettings(_ settings: ToolClientSettings) throws {
        try prepareDirectories()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try writeSecret(encoder.encode(settings), to: clientSettingsURL)
    }

    var effectiveClientSettings: ToolClientSettings {
        (try? loadClientSettings()) ?? .default
    }

    /// Directory shown in Claude Code settings (what switching will use).
    public func displayClaudeConfigDir() -> URL { claudeConfigDir }
    /// Directory shown in Antigravity settings (what switching will use).
    public func displayGeminiDir() -> URL { geminiDir }

    // MARK: - Claude Code manual API configuration

    private var claudeSettingsURL: URL { claudeConfigDir.appending(path: "settings.json") }

    /// Current manual override from `settings.json` `env`; absent file/keys
    /// read as empty (no override).
    public func loadClaudeManualAPIConfiguration() throws -> ClaudeManualAPIConfiguration {
        guard fileManager.fileExists(atPath: claudeSettingsURL.path) else { return ClaudeManualAPIConfiguration() }
        let data = try Data(contentsOf: claudeSettingsURL)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ToolAccountError.corruptedStore
        }
        let env = object["env"] as? [String: Any] ?? [:]
        return ClaudeManualAPIConfiguration(
            baseURL: env["ANTHROPIC_BASE_URL"] as? String ?? "",
            authToken: env["ANTHROPIC_AUTH_TOKEN"] as? String ?? "",
            modelID: env["ANTHROPIC_MODEL"] as? String ?? ""
        )
    }

    /// Merges the manual override into `settings.json`, preserving every
    /// other key (including unrelated `env` entries). Empty fields remove
    /// their env key; once `env` is empty the key itself is removed.
    public func saveClaudeManualAPIConfiguration(_ configuration: ClaudeManualAPIConfiguration) throws {
        let config = try configuration.validated()
        lock.lock(); defer { lock.unlock() }
        var object: [String: Any] = [:]
        if fileManager.fileExists(atPath: claudeSettingsURL.path) {
            let data = try Data(contentsOf: claudeSettingsURL)
            guard let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw ToolAccountError.corruptedStore
            }
            object = parsed
        }
        var env = object["env"] as? [String: Any] ?? [:]
        let envKeys: [(key: String, field: KeyPath<ClaudeManualAPIConfiguration, String>)] = [
            ("ANTHROPIC_BASE_URL", \ClaudeManualAPIConfiguration.baseURL),
            ("ANTHROPIC_AUTH_TOKEN", \ClaudeManualAPIConfiguration.authToken),
            ("ANTHROPIC_MODEL", \ClaudeManualAPIConfiguration.modelID),
        ]
        for entry in envKeys {
            let value = config[keyPath: entry.field]
            if value.isEmpty { env.removeValue(forKey: entry.key) } else { env[entry.key] = value }
        }
        if env.isEmpty { object.removeValue(forKey: "env") } else { object["env"] = env }
        let updated = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        try fileManager.createDirectory(at: claudeConfigDir, withIntermediateDirectories: true)
        try writeSecret(updated, to: claudeSettingsURL)
    }

    // MARK: - Registry

    private var registryURL: URL { baseURL.appending(path: "tool-accounts.json") }
    private func profileDirectory(tool: ExternalTool, id: UUID) -> URL {
        baseURL.appending(path: "tool-accounts/\(tool.rawValue)/\(id.uuidString)", directoryHint: .isDirectory)
    }

    private func loadRegistry() throws -> ToolAccountRegistry {
        guard fileManager.fileExists(atPath: registryURL.path) else { return ToolAccountRegistry() }
        do {
            return try JSONDecoder().decode(ToolAccountRegistry.self, from: Data(contentsOf: registryURL))
        } catch {
            throw ToolAccountError.corruptedStore
        }
    }

    private func saveRegistry(_ registry: ToolAccountRegistry) throws {
        try prepareDirectories()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try writeSecret(encoder.encode(registry), to: registryURL)
    }

    private func prepareDirectories() throws {
        for url in [baseURL, baseURL.appending(path: "tool-accounts", directoryHint: .isDirectory)] {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
            try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        }
    }

    private func writeSecret(_ data: Data, to destination: URL) throws {
        try fileManager.createDirectory(
            at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try data.write(to: destination, options: [.atomic])
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
    }

    public func profiles(tool: ExternalTool) throws -> [ToolAccountProfile] {
        lock.lock(); defer { lock.unlock() }
        return try loadRegistry().profiles.filter { $0.tool == tool }
    }

    public func activeProfileID(tool: ExternalTool) throws -> UUID? {
        lock.lock(); defer { lock.unlock() }
        return try loadRegistry().activeByTool[tool.rawValue]
    }

    /// Identity (email/account) of the currently signed-in tool, if any.
    public func liveIdentity(tool: ExternalTool) -> (email: String?, accountID: String?)? {
        let bundle = (try? capture(tool)) ?? nil
        guard let bundle, !bundle.isEmpty else { return nil }
        return (bundle.email, bundle.accountID)
    }

    // MARK: - Save / switch / delete

    /// Parks the live login as (or updates) a saved profile and marks it active.
    @discardableResult
    public func saveCurrent(tool: ExternalTool) throws -> ToolAccountProfile {
        let bundle = try capture(tool)
        guard !bundle.isEmpty else { throw ToolAccountError.noLiveLogin(tool) }
        lock.lock(); defer { lock.unlock() }
        var registry = try loadRegistry()
        if let index = registry.profiles.firstIndex(where: {
            $0.tool == tool && Self.matches($0, bundle)
        }) {
            var profile = registry.profiles[index]
            profile.email = bundle.email ?? profile.email
            profile.accountID = bundle.accountID ?? profile.accountID
            profile.lastUsedAt = Date()
            try storeBundle(bundle, tool: tool, id: profile.id)
            registry.profiles[index] = profile
            registry.activeByTool[tool.rawValue] = profile.id
            try saveRegistry(registry)
            return profile
        }
        let profile = ToolAccountProfile(tool: tool, email: bundle.email, accountID: bundle.accountID, lastUsedAt: Date())
        try storeBundle(bundle, tool: tool, id: profile.id)
        registry.profiles.append(profile)
        registry.activeByTool[tool.rawValue] = profile.id
        try saveRegistry(registry)
        return profile
    }

    private static func matches(_ profile: ToolAccountProfile, _ bundle: ToolAccountBundle) -> Bool {
        if let accountID = bundle.accountID, let known = profile.accountID {
            return accountID == known
        }
        if let email = bundle.email, let known = profile.email {
            return email.caseInsensitiveCompare(known) == .orderedSame
        }
        return false
    }

    /// Parks the live login, applies the target profile, and rolls back to the
    /// parked login if applying fails.
    @discardableResult
    public func switchTo(tool: ExternalTool, id: UUID) throws -> ToolSwitchResult {
        let target: ToolAccountProfile
        lock.lock()
        let registry = try loadRegistry()
        lock.unlock()
        guard let found = registry.profiles.first(where: { $0.id == id && $0.tool == tool }) else {
            throw ToolAccountError.profileNotFound(id)
        }
        target = found
        let bundle = try loadBundle(tool: tool, id: id)
        guard !bundle.isEmpty else { throw ToolAccountError.corruptedStore }

        // Park whatever is live now so rotated tokens are never lost; if the
        // live login has no saved profile yet this creates one.
        let parked = try? capture(tool)
        if let parked, !parked.isEmpty {
            _ = try? saveCurrent(tool: tool)
        }

        let warnings: [String]
        do {
            warnings = try apply(tool: tool, bundle: bundle)
        } catch {
            if let parked, !parked.isEmpty { _ = try? apply(tool: tool, bundle: parked) }
            throw ToolAccountError.applyFailed(tool)
        }

        lock.lock(); defer { lock.unlock() }
        var updated = try loadRegistry()
        if let index = updated.profiles.firstIndex(where: { $0.id == id }) {
            updated.profiles[index].lastUsedAt = Date()
            updated.activeByTool[tool.rawValue] = id
            try saveRegistry(updated)
            return ToolSwitchResult(profile: updated.profiles[index], warnings: warnings)
        }
        return ToolSwitchResult(profile: target, warnings: warnings)
    }

    public func delete(tool: ExternalTool, id: UUID) throws {
        lock.lock(); defer { lock.unlock() }
        var registry = try loadRegistry()
        registry.profiles.removeAll { $0.id == id }
        if registry.activeByTool[tool.rawValue] == id {
            registry.activeByTool.removeValue(forKey: tool.rawValue)
        }
        try fileManager.removeItem(at: profileDirectory(tool: tool, id: id))
        try saveRegistry(registry)
    }

    private func storeBundle(_ bundle: ToolAccountBundle, tool: ExternalTool, id: UUID) throws {
        let directory = profileDirectory(tool: tool, id: id)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        for (slot, data) in bundle.slots {
            try writeSecret(data, to: directory.appending(path: "\(slot).bin"))
        }
    }

    private func loadBundle(tool: ExternalTool, id: UUID) throws -> ToolAccountBundle {
        let directory = profileDirectory(tool: tool, id: id)
        guard let names = try? fileManager.contentsOfDirectory(atPath: directory.path) else {
            return ToolAccountBundle(slots: [:])
        }
        var slots: [String: Data] = [:]
        for name in names where name.hasSuffix(".bin") {
            if let data = try? Data(contentsOf: directory.appending(path: name)) {
                slots[String(name.dropLast(4))] = data
            }
        }
        let profile = (try? loadRegistry())?.profiles.first { $0.id == id }
        return ToolAccountBundle(slots: slots, email: profile?.email, accountID: profile?.accountID)
    }

    // MARK: - Capture / apply dispatch

    func capture(_ tool: ExternalTool) throws -> ToolAccountBundle {
        switch tool {
        case .claudeCode: return try captureClaudeCode()
        case .antigravity: return try captureAntigravity()
        }
    }

    func apply(tool: ExternalTool, bundle: ToolAccountBundle) throws -> [String] {
        switch tool {
        case .claudeCode: return try applyClaudeCode(bundle)
        case .antigravity: return try applyAntigravity(bundle)
        }
    }

    // MARK: - Claude Code

    private var claudeConfigDir: URL {
        let override = effectiveClientSettings.claudeConfigDirOverride
        if !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath)
        }
        if let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: (dir as NSString).expandingTildeInPath)
        }
        return homeDirectory.appending(path: ".claude", directoryHint: .isDirectory)
    }

    private var claudeServiceName: String {
        let base = "Claude Code-credentials"
        guard claudeConfigDir.path != homeDirectory.appending(path: ".claude").path else { return base }
        #if canImport(CryptoKit)
        let digest = SHA256.hash(data: Data(claudeConfigDir.path.utf8))
        let suffix = digest.map { String(format: "%02x", $0) }.joined().prefix(8)
        return base + "-" + suffix
        #else
        return base
        #endif
    }

    private var claudeIdentityURL: URL {
        let custom = claudeConfigDir.appending(path: ".claude.json")
        if ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] != nil,
           fileManager.fileExists(atPath: custom.path) {
            return custom
        }
        return homeDirectory.appending(path: ".claude.json")
    }

    func captureClaudeCode() throws -> ToolAccountBundle {
        var slots: [String: Data] = [:]
        var credentials: Data?
        if let keychain, let secret = try? keychain.read(service: claudeServiceName, account: nil),
           secret.range(of: Data("accessToken".utf8)) != nil {
            credentials = secret
        } else if let data = try? Data(contentsOf: claudeConfigDir.appending(path: ".credentials.json")) {
            credentials = data
        }
        if let credentials { slots["credentials"] = credentials }

        var email: String?, accountID: String?
        if let data = try? Data(contentsOf: claudeIdentityURL),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            var identity: [String: Any] = [:]
            if let oauth = object["oauthAccount"] as? [String: Any] {
                identity["oauthAccount"] = oauth
                email = oauth["emailAddress"] as? String
                accountID = oauth["accountUuid"] as? String
            }
            if let userID = object["userID"] { identity["userID"] = userID }
            if !identity.isEmpty {
                slots["identity"] = try JSONSerialization.data(withJSONObject: identity, options: [.sortedKeys])
            }
        }
        if email == nil, let credentials {
            email = Self.jwtEmail(in: credentials)
        }
        return ToolAccountBundle(slots: slots, email: email, accountID: accountID)
    }

    func applyClaudeCode(_ bundle: ToolAccountBundle) throws -> [String] {
        guard let credentials = bundle.slots["credentials"] else {
            throw ToolAccountError.applyFailed(.claudeCode)
        }
        var warnings: [String] = []
        if let keychain {
            do {
                try keychain.write(
                    service: claudeServiceName,
                    account: NSUserName(),
                    secret: credentials
                )
            } catch {
                warnings.append("claude_keychain_write_failed")
            }
        }
        // Mirror to the file store (Linux/Windows canonical, macOS fallback)
        // so both sources agree after a switch, unless the user turned the
        // mirror off in Claude Code settings (Keychain-only switching).
        if effectiveClientSettings.claudeMirrorCredentialsFile {
            try fileManager.createDirectory(at: claudeConfigDir, withIntermediateDirectories: true)
            try writeSecret(credentials, to: claudeConfigDir.appending(path: ".credentials.json"))
        } else if keychain == nil {
            warnings.append("claude_credentials_file_not_mirrored")
        }

        if let identityData = bundle.slots["identity"],
           let identity = try? JSONSerialization.jsonObject(with: identityData) as? [String: Any],
           let existing = try? Data(contentsOf: claudeIdentityURL),
           var object = try? JSONSerialization.jsonObject(with: existing) as? [String: Any] {
            for key in ["oauthAccount", "userID"] {
                if let value = identity[key] { object[key] = value }
            }
            let updated = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            try writeSecret(updated, to: claudeIdentityURL)
        }
        return warnings
    }

    // MARK: - Antigravity

    private var geminiDir: URL {
        let override = effectiveClientSettings.antigravityGeminiDirOverride
        if !override.isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
        }
        return homeDirectory.appending(path: ".gemini", directoryHint: .isDirectory)
    }

    private var antigravityFileSlots: [(slot: String, relativePath: String)] {
        [
            ("jetski", "jetski-standalone-oauth-token"),
            ("cliToken", "antigravity-cli/antigravity-oauth-token"),
            ("oauthCreds", "oauth_creds.json"),
            ("googleAccounts", "google_accounts.json"),
        ]
    }

    private func antigravityFileURL(_ relativePath: String) -> URL {
        geminiDir.appending(path: relativePath)
    }

    private var antigravityDatabases: [(slot: String, url: URL)] {
        var candidates: [(String, URL)] = []
        #if os(macOS)
        let support = homeDirectory.appending(path: "Library/Application Support", directoryHint: .isDirectory)
        candidates.append(("vscdb", support.appending(path: "Antigravity/User/globalStorage/state.vscdb")))
        candidates.append(("vscdbIde", support.appending(path: "Antigravity IDE/User/globalStorage/state.vscdb")))
        #endif
        candidates.append(("vscdb", homeDirectory.appending(path: ".config/Antigravity/User/globalStorage/state.vscdb")))
        candidates.append(("vscdbIde", homeDirectory.appending(path: ".config/Antigravity IDE/User/globalStorage/state.vscdb")))
        return candidates.filter { fileManager.fileExists(atPath: $1.path) }
    }

    func captureAntigravity() throws -> ToolAccountBundle {
        var slots: [String: Data] = [:]
        if let keychain, let secret = try? keychain.read(service: "gemini", account: "antigravity"),
           !secret.isEmpty {
            slots["keychain"] = secret
        }
        for entry in antigravityFileSlots {
            let url = antigravityFileURL(entry.relativePath)
            if let data = try? Data(contentsOf: url), !data.isEmpty {
                slots[entry.slot] = data
            }
        }
        #if os(macOS)
        for database in antigravityDatabases {
            if let rows = try? Self.readStateRows(at: database.url),
               !rows.isEmpty,
               let data = try? JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys]) {
                slots[database.slot] = data
            }
        }
        #endif
        let email = Self.antigravityEmail(slots: slots)
        return ToolAccountBundle(slots: slots, email: email)
    }

    func applyAntigravity(_ bundle: ToolAccountBundle) throws -> [String] {
        guard !bundle.slots.isEmpty else { throw ToolAccountError.applyFailed(.antigravity) }
        var warnings: [String] = []
        if let secret = bundle.slots["keychain"], let keychain {
            do {
                try keychain.write(service: "gemini", account: "antigravity", secret: secret)
            } catch {
                warnings.append("antigravity_keychain_write_failed")
            }
        }
        for entry in antigravityFileSlots {
            guard let data = bundle.slots[entry.slot] else { continue }
            try writeSecret(data, to: antigravityFileURL(entry.relativePath))
        }
        #if os(macOS)
        for database in antigravityDatabases {
            guard let data = bundle.slots[database.slot],
                  let rows = try? JSONSerialization.jsonObject(with: data) as? [String: String]
            else { continue }
            try Self.writeStateRows(rows, at: database.url)
        }
        #endif
        return warnings
    }

    static func antigravityEmail(slots: [String: Data]) -> String? {
        for slot in ["oauthCreds", "keychain", "jetski", "cliToken"] {
            if let data = slots[slot], let email = jwtEmail(in: data) { return email }
        }
        if let data = slots["googleAccounts"],
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let active = object["active"] as? String, !active.isEmpty {
            return active
        }
        return nil
    }

    /// Extracts the `email` claim from any JWT embedded in a JSON credential
    /// blob (`id_token` fields or `access_token` when it is a JWT).
    static func jwtEmail(in data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        for key in ["id_token", "idToken", "access_token"] {
            if let token = object[key] as? String, let email = jwtEmail(token: token) {
                return email
            }
        }
        if let nested = object["token"] as? [String: Any] {
            for key in ["id_token", "idToken", "access_token"] {
                if let token = nested[key] as? String, let email = jwtEmail(token: token) {
                    return email
                }
            }
        }
        return nil
    }

    static func jwtEmail(token: String) -> String? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var payload = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while payload.count % 4 != 0 { payload += "=" }
        guard let data = Data(base64Encoded: payload),
              let claims = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return claims["email"] as? String
    }

    // MARK: - Antigravity state.vscdb (SQLite, opaque row values)

    #if os(macOS)
    static func readStateRows(at url: URL) throws -> [String: String] {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            throw ToolAccountError.corruptedStore
        }
        defer { sqlite3_close(db) }
        let sql = "SELECT key, value FROM ItemTable WHERE key LIKE 'antigravityUnifiedStateSync.%'"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw ToolAccountError.corruptedStore
        }
        defer { sqlite3_finalize(statement) }
        var rows: [String: String] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let key = sqlite3_column_text(statement, 0),
                  let value = sqlite3_column_text(statement, 1)
            else { continue }
            rows[String(cString: key)] = String(cString: value)
        }
        return rows
    }

    private static let sqliteTransient: (@convention(c) (UnsafeMutableRawPointer?) -> Void)? =
        unsafeBitCast(-1, to: (@convention(c) (UnsafeMutableRawPointer?) -> Void)?.self)

    static func writeStateRows(_ rows: [String: String], at url: URL) throws {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            throw ToolAccountError.applyFailed(.antigravity)
        }
        defer { sqlite3_close(db) }
        let sql = "INSERT OR REPLACE INTO ItemTable(key, value) VALUES(?1, ?2)"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw ToolAccountError.applyFailed(.antigravity)
        }
        defer { sqlite3_finalize(statement) }
        for (key, value) in rows {
            sqlite3_reset(statement)
            sqlite3_bind_text(statement, 1, key, -1, Self.sqliteTransient)
            sqlite3_bind_text(statement, 2, value, -1, Self.sqliteTransient)
            guard sqlite3_step(statement) == SQLITE_DONE else {
                throw ToolAccountError.applyFailed(.antigravity)
            }
        }
    }
    #endif
}

#if os(macOS)
/// Keychain access via the system `security` CLI, matching how other switcher
/// tools read items owned by Claude Code / Antigravity.
struct SecurityCLIKeychain: ToolKeychainServicing {
    private func run(_ arguments: [String]) throws -> (status: Int32, output: Data) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = arguments
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, data)
    }

    func read(service: String, account: String?) throws -> Data? {
        var arguments = ["find-generic-password", "-s", service]
        if let account { arguments += ["-a", account] }
        arguments += ["-w"]
        let result = try run(arguments)
        // Exit 44 = item not found. Any other failure is treated as "no item"
        // so file-based credentials still work; callers fall back to files.
        guard result.status == 0 else { return nil }
        var data = result.output
        while data.last == 0x0A || data.last == 0x0D { data.removeLast() }
        return data.isEmpty ? nil : data
    }

    func write(service: String, account: String, secret: Data) throws {
        guard let text = String(data: secret, encoding: .utf8) else {
            throw ToolAccountError.applyFailed(.claudeCode)
        }
        let result = try run([
            "add-generic-password", "-U", "-s", service, "-a", account, "-w", text,
        ])
        guard result.status == 0 else { throw ToolAccountError.applyFailed(.claudeCode) }
    }
}
#endif
