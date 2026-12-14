import Foundation
import Testing
@testable import SwitcherCore

private final class FakeKeychain: ToolKeychainServicing, @unchecked Sendable {
    private var store: [String: Data] = [:]
    private let lock = NSLock()
    var failWrites = false

    func read(service: String, account: String?) throws -> Data? {
        lock.lock(); defer { lock.unlock() }
        if let account { return store["\(service)|\(account)"] }
        return store.values.first { _ in true }.flatMap { _ in
            store.first(where: { $0.key.hasPrefix(service + "|") })?.value
        }
    }

    func write(service: String, account: String, secret: Data) throws {
        lock.lock(); defer { lock.unlock() }
        if failWrites { throw ToolAccountError.applyFailed(.claudeCode) }
        store["\(service)|\(account)"] = secret
    }

    func seed(service: String, account: String, data: Data) {
        lock.lock(); defer { lock.unlock() }
        store["\(service)|\(account)"] = data
    }
}

private func makeTempHome() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appending(path: "tool-switcher-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func claudeCredentials(accessToken: String) -> Data {
    try! JSONSerialization.data(withJSONObject: [
        "claudeAiOauth": ["accessToken": accessToken, "refreshToken": "r-\(accessToken)", "expiresAt": 9999999999999],
    ])
}

private func writeClaudeLive(home: URL, accessToken: String, email: String, accountUUID: String) throws {
    let dir = home.appending(path: ".claude", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try claudeCredentials(accessToken: accessToken).write(to: dir.appending(path: ".credentials.json"))
    let identity: [String: Any] = [
        "oauthAccount": ["emailAddress": email, "accountUuid": accountUUID],
        "userID": "uid-\(accountUUID)",
        "projects": ["/some/project"],
        "unrelated": 42,
    ]
    var object = (try? JSONSerialization.jsonObject(
        with: Data(contentsOf: home.appending(path: ".claude.json"))) as? [String: Any]) ?? [:]
    for (key, value) in identity { object[key] = value }
    try JSONSerialization.data(withJSONObject: object).write(to: home.appending(path: ".claude.json"))
}

struct ToolAccountSwitcherTests {
    @Test("Claude Code: save, switch, and identity-only patching")
    func claudeCodeRoundTrip() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let keychain = FakeKeychain()
        let service = ToolAccountService(baseURL: home.appending(path: "store"), homeDirectory: home, keychain: keychain)

        try writeClaudeLive(home: home, accessToken: "token-a", email: "a@example.com", accountUUID: "uuid-a")
        let profileA = try service.saveCurrent(tool: .claudeCode)
        #expect(profileA.email == "a@example.com")

        try writeClaudeLive(home: home, accessToken: "token-b", email: "b@example.com", accountUUID: "uuid-b")
        let profileB = try service.saveCurrent(tool: .claudeCode)
        #expect(profileB.email == "b@example.com")

        // Live is now B; switching to A restores A's tokens and identity while
        // preserving unrelated ~/.claude.json keys.
        let result = try service.switchTo(tool: .claudeCode, id: profileA.id)
        #expect(result.profile.id == profileA.id)
        let credentials = try JSONSerialization.jsonObject(
            with: Data(contentsOf: home.appending(path: ".claude/.credentials.json"))) as? [String: Any]
        let oauth = credentials?["claudeAiOauth"] as? [String: Any]
        #expect(oauth?["accessToken"] as? String == "token-a")

        let claudeJSON = try JSONSerialization.jsonObject(
            with: Data(contentsOf: home.appending(path: ".claude.json"))) as? [String: Any]
        let account = claudeJSON?["oauthAccount"] as? [String: Any]
        #expect(account?["emailAddress"] as? String == "a@example.com")
        #expect(claudeJSON?["userID"] as? String == "uid-uuid-a")
        #expect(claudeJSON?["unrelated"] as? Int == 42)
        #expect((claudeJSON?["projects"] as? [String]) == ["/some/project"])
        // Keychain mirror was written too.
        let keychainSecret = try keychain.read(service: "Claude Code-credentials", account: nil)
        #expect(keychainSecret != nil)
        #expect(try service.activeProfileID(tool: .claudeCode) == profileA.id)

        // Switching back to B parks A's rotated tokens (no new profile for A).
        _ = try service.switchTo(tool: .claudeCode, id: profileB.id)
        #expect(try service.profiles(tool: .claudeCode).count == 2)
    }

    @Test("Claude Code: Keychain wins over a stale credentials file on capture")
    func claudeCodeKeychainPrecedence() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let keychain = FakeKeychain()
        keychain.seed(service: "Claude Code-credentials", account: NSUserName(), data: claudeCredentials(accessToken: "token-keychain"))
        try writeClaudeLive(home: home, accessToken: "token-stale-file", email: "k@example.com", accountUUID: "uuid-k")
        let service = ToolAccountService(baseURL: home.appending(path: "store"), homeDirectory: home, keychain: keychain)

        _ = try service.saveCurrent(tool: .claudeCode)
        // Apply a second profile, then switch back: the parked keychain token
        // (not the stale file token) must come back.
        try writeClaudeLive(home: home, accessToken: "token-other", email: "o@example.com", accountUUID: "uuid-o")
        keychain.seed(service: "Claude Code-credentials", account: NSUserName(), data: claudeCredentials(accessToken: "token-other"))
        let other = try service.saveCurrent(tool: .claudeCode)
        let first = try service.profiles(tool: .claudeCode).first { $0.email == "k@example.com" }
        #expect(first != nil)
        _ = try service.switchTo(tool: .claudeCode, id: first!.id)
        let secret = try keychain.read(service: "Claude Code-credentials", account: NSUserName())
        let object = try JSONSerialization.jsonObject(with: secret!) as? [String: Any]
        #expect((object?["claudeAiOauth"] as? [String: Any])?["accessToken"] as? String == "token-keychain")
        _ = other
    }

    @Test("Claude Code: failed apply rolls back to the parked login")
    func claudeCodeRollback() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let service = ToolAccountService(baseURL: home.appending(path: "store"), homeDirectory: home, keychain: nil)
        try writeClaudeLive(home: home, accessToken: "token-a", email: "a@example.com", accountUUID: "uuid-a")
        let profileA = try service.saveCurrent(tool: .claudeCode)
        try writeClaudeLive(home: home, accessToken: "token-b", email: "b@example.com", accountUUID: "uuid-b")
        _ = try service.saveCurrent(tool: .claudeCode)

        // Sabotage the target write: credentials path becomes a directory.
        let credentialsURL = home.appending(path: ".claude/.credentials.json")
        try FileManager.default.removeItem(at: credentialsURL)
        try FileManager.default.createDirectory(at: credentialsURL, withIntermediateDirectories: true)
        #expect(throws: ToolAccountError.self) {
            try service.switchTo(tool: .claudeCode, id: profileA.id)
        }
        // Live identity still belongs to B (rollback re-applied B's bundle).
        let claudeJSON = try JSONSerialization.jsonObject(
            with: Data(contentsOf: home.appending(path: ".claude.json"))) as? [String: Any]
        let account = claudeJSON?["oauthAccount"] as? [String: Any]
        #expect(account?["emailAddress"] as? String == "b@example.com")
    }

    @Test("Antigravity: file credentials and state.vscdb rows round-trip")
    func antigravityRoundTrip() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let service = ToolAccountService(baseURL: home.appending(path: "store"), homeDirectory: home, keychain: nil)

        func writeLive(email: String, tokenMarker: String) throws {
            let gemini = home.appending(path: ".gemini", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: gemini, withIntermediateDirectories: true)
            let idToken = try TestAuthFixture.jwtToken(claims: ["email": email])
            let creds: [String: Any] = [
                "access_token": "ya29.\(tokenMarker)", "refresh_token": "1//\(tokenMarker)",
                "id_token": idToken, "token_type": "Bearer",
            ]
            try JSONSerialization.data(withJSONObject: creds).write(to: gemini.appending(path: "oauth_creds.json"))
            try Data("jetski-\(tokenMarker)".utf8).write(to: gemini.appending(path: "jetski-standalone-oauth-token"))

            let dbURL = home.appending(path: "Library/Application Support/Antigravity/User/globalStorage/state.vscdb")
            try FileManager.default.createDirectory(
                at: dbURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: dbURL.path) {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
                process.arguments = [dbURL.path, "CREATE TABLE ItemTable(key TEXT PRIMARY KEY, value TEXT);"]
                try process.run(); process.waitUntilExit()
            }
            let insert = """
                INSERT OR REPLACE INTO ItemTable(key,value) VALUES('antigravityUnifiedStateSync.oauthToken','token-\(tokenMarker)'),('antigravityUnifiedStateSync.userStatus','status-\(tokenMarker)'),('unrelated.key','keep');
                """
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
            process.arguments = [dbURL.path, insert]
            try process.run(); process.waitUntilExit()
        }

        try writeLive(email: "g1@example.com", tokenMarker: "one")
        let first = try service.saveCurrent(tool: .antigravity)
        #expect(first.email == "g1@example.com")

        try writeLive(email: "g2@example.com", tokenMarker: "two")
        let second = try service.saveCurrent(tool: .antigravity)
        #expect(second.email == "g2@example.com")

        _ = try service.switchTo(tool: .antigravity, id: first.id)
        let jetski = try String(data: Data(contentsOf: home.appending(path: ".gemini/jetski-standalone-oauth-token")), encoding: .utf8)
        #expect(jetski == "jetski-one")

        let dbURL = home.appending(path: "Library/Application Support/Antigravity/User/globalStorage/state.vscdb")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        let pipe = Pipe()
        process.standardOutput = pipe
        process.arguments = [dbURL.path, "SELECT value FROM ItemTable WHERE key='antigravityUnifiedStateSync.oauthToken'; SELECT value FROM ItemTable WHERE key='unrelated.key';"]
        try process.run(); process.waitUntilExit()
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        #expect(out.contains("token-one"))
        #expect(out.contains("keep"))
        #expect(try service.profiles(tool: .antigravity).count == 2)
    }

@Test("Per-tool settings persist and drive Claude Code switching")
    func clientSettingsDriveSwitching() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let service = ToolAccountService(baseURL: home.appending(path: "store"), homeDirectory: home, keychain: nil)
        try writeClaudeLive(home: home, accessToken: "token-a", email: "a@example.com", accountUUID: "uuid-a")
        let profileA = try service.saveCurrent(tool: .claudeCode)
        try writeClaudeLive(home: home, accessToken: "token-b", email: "b@example.com", accountUUID: "uuid-b")
        _ = try service.saveCurrent(tool: .claudeCode)

        // Mirror off + no keychain: switching must not touch the credentials file.
        try service.saveClientSettings(ToolClientSettings(claudeMirrorCredentialsFile: false))
        #expect(try service.loadClientSettings().claudeMirrorCredentialsFile == false)
        let result = try service.switchTo(tool: .claudeCode, id: profileA.id)
        #expect(result.warnings.contains("claude_credentials_file_not_mirrored"))
        let credentials = try JSONSerialization.jsonObject(
            with: Data(contentsOf: home.appending(path: ".claude/.credentials.json"))) as? [String: Any]
        #expect((credentials?["claudeAiOauth"] as? [String: Any])?["accessToken"] as? String == "token-b")

        // Config-dir override redirects capture too.
        let customDir = home.appending(path: "claude-custom", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: customDir, withIntermediateDirectories: true)
        try claudeCredentials(accessToken: "token-custom").write(to: customDir.appending(path: ".credentials.json"))
        try service.saveClientSettings(ToolClientSettings(claudeConfigDirOverride: customDir.path))
        #expect(service.displayClaudeConfigDir().path == customDir.path)
        let identity = service.liveIdentity(tool: .claudeCode)
        #expect(identity != nil)
    }

    @Test("No live login throws and saves nothing")
    func noLiveLogin() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let service = ToolAccountService(baseURL: home.appending(path: "store"), homeDirectory: home, keychain: nil)
        #expect(throws: ToolAccountError.noLiveLogin(.claudeCode)) {
            try service.saveCurrent(tool: .claudeCode)
        }
        #expect(throws: ToolAccountError.noLiveLogin(.antigravity)) {
            try service.saveCurrent(tool: .antigravity)
        }
    }

    @Test("Claude Code: manual API override merges into settings.json env and clears cleanly")
    func claudeManualAPIConfiguration() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let service = ToolAccountService(baseURL: home.appending(path: "store"), homeDirectory: home, keychain: nil)

        // Pre-existing settings keep unrelated keys and env entries.
        let claudeDir = home.appending(path: ".claude", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: claudeDir, withIntermediateDirectories: true)
        let existing: [String: Any] = [
            "model": "opus",
            "env": ["KEEP_ME": "1", "ANTHROPIC_MODEL": "old-model"],
        ]
        try JSONSerialization.data(withJSONObject: existing).write(
            to: claudeDir.appending(path: "settings.json"))

        #expect(try service.loadClaudeManualAPIConfiguration().modelID == "old-model")
        try service.saveClaudeManualAPIConfiguration(ClaudeManualAPIConfiguration(
            baseURL: "https://api.example.test", authToken: "sk-test", modelID: "my/model-1"))
        let loaded = try service.loadClaudeManualAPIConfiguration()
        #expect(loaded.baseURL == "https://api.example.test")
        #expect(loaded.authToken == "sk-test")
        #expect(loaded.modelID == "my/model-1")
        let object = try JSONSerialization.jsonObject(
            with: Data(contentsOf: claudeDir.appending(path: "settings.json"))) as? [String: Any]
        #expect(object?["model"] as? String == "opus")
        let env = object?["env"] as? [String: Any]
        #expect(env?["KEEP_ME"] as? String == "1")
        #expect(env?["ANTHROPIC_BASE_URL"] as? String == "https://api.example.test")

        // Clearing removes only our keys; KEEP_ME and the top level survive.
        try service.saveClaudeManualAPIConfiguration(ClaudeManualAPIConfiguration())
        #expect(try service.loadClaudeManualAPIConfiguration().isEmpty)
        let cleared = try JSONSerialization.jsonObject(
            with: Data(contentsOf: claudeDir.appending(path: "settings.json"))) as? [String: Any]
        #expect((cleared?["env"] as? [String: Any])?["KEEP_ME"] as? String == "1")
        #expect(cleared?["env"] as? [String: Any] != nil)

        // Invalid input is rejected before anything is written.
        #expect(throws: ToolAccountError.invalidManualConfiguration) {
            try service.saveClaudeManualAPIConfiguration(ClaudeManualAPIConfiguration(
                baseURL: "https://user:pass@example.test"))
        }
        #expect(throws: ToolAccountError.invalidManualConfiguration) {
            try service.saveClaudeManualAPIConfiguration(ClaudeManualAPIConfiguration(
                authToken: "has space"))
        }
        #expect(try service.loadClaudeManualAPIConfiguration().isEmpty)
    }
}
