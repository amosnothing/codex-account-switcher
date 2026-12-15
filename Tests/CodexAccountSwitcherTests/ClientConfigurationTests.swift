import Foundation
import SwitcherCore
import Testing

@testable import CodexAccountSwitcher

struct ClientConfigurationTests {
    private func withStore(_ body: (ClientConfigurationStore, URL) throws -> Void) throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let service = ToolAccountService(baseURL: home.appending(path: "store"), homeDirectory: home, keychain: nil)
        var settings = ToolClientSettings.default
        settings.claudeConfigDirOverride = home.appending(path: ".claude").path
        try service.saveClientSettings(settings)
        try body(ClientConfigurationStore(service: service), home)
    }

    private func profile(_ client: SwitcherClientTool, _ model: String) -> ClientConfiguration {
        ClientConfiguration(
            client: client, name: model,
            connection: .init(baseURL: "https://gateway.example/v1", authToken: "fixture-\(model)", modelID: model))
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    @Test(arguments: [SwitcherClientTool.claudeCode, .deepSeek, .workBuddy])
    func switchingAndEditingAreSeparate(client: SwitcherClientTool) throws {
        try withStore { store, home in
            let legacy = home.appending(path: "store/tool-accounts.json")
            let archived = #"{"profiles":[],"activeByTool":{"antigravity":"2C27D38B-2547-4444-A62E-142A018535E9"}}"#
            try write(archived, to: legacy)
            let first = profile(client, "alpha")
            let second = profile(client, "beta")
            try store.save(first)
            try store.save(second)
            func applied() throws -> UUID? { try store.appliedID(for: client, profiles: store.profiles()) }
            #expect(try applied() == nil)
            try store.apply(first)
            #expect(try applied() == first.id)
            try store.apply(second)
            #expect(try applied() == second.id)
            var edited = second
            edited.connection.authToken = "replacement"
            try store.save(edited, replacing: second)
            #expect(try applied() == nil)
            #expect(throws: ManualConfigurationError.staleConfiguration) { try store.apply(second) }
            try store.apply(edited)
            #expect(try applied() == second.id)
            try store.delete(first)
            #expect(try store.profiles() == [edited])
            #expect(try String(contentsOf: legacy, encoding: .utf8) == archived)
            for path in [
                store.path(for: client), home.appending(path: "store/client-configurations/profiles.json").path,
            ] {
                let attributes = try FileManager.default.attributesOfItem(atPath: path)
                #expect(attributes[.posixPermissions] as? Int == 0o600)
            }
        }
    }

    @Test func claudeRetainsPreviousOverrideAndOtherSettings() throws {
        try withStore { store, home in
            let settings = home.appending(path: ".claude/settings.json")
            try write(
                #"{"env":{"ANTHROPIC_BASE_URL":"https://old.example","ANTHROPIC_AUTH_TOKEN":"old","KEEP":"yes"},"theme":"dark"}"#,
                to: settings)
            let next = profile(.claudeCode, "beta")
            try store.save(next)
            try store.apply(next)
            #expect(try store.profiles().contains { $0.connection.baseURL == "https://old.example" })
            try store.setClaude(.init())
            #expect(try store.service.loadClaudeManualAPIConfiguration().isEmpty)
            let result = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: settings)) as? [String: Any])
            #expect(result["theme"] as? String == "dark")
            #expect(result["env"] as? [String: String] == ["KEEP": "yes"])
        }
    }

    @Test func workBuddyPreservesOtherModelsAndRefusesIDCollisions() throws {
        try withStore { store, home in
            let file = home.appending(path: ".workbuddy/models.json")
            try write(#"{"models":[{"id":"existing","name":"Original"}],"other":true}"#, to: file)
            var next = profile(.workBuddy, "beta")
            next.format = .responses
            try store.save(next)
            try store.apply(next)
            let bytes = try Data(contentsOf: file)
            let result = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
            let models = try #require(result["models"] as? [[String: Any]])
            #expect(result["other"] as? Bool == true)
            #expect(models.count == 2)
            #expect(models.first?["url"] as? String == "https://gateway.example/v1/responses")
            #expect(models.first?["api"] as? String == "openai-responses")
            #expect(models.last?["name"] as? String == "Original")
            let conflict = profile(.workBuddy, "existing")
            try store.save(conflict)
            #expect(throws: ClientConfigError.self) { try store.apply(conflict) }
            #expect(try Data(contentsOf: file) == bytes)
        }
    }

    @Test func deepSeekPreservesOtherProvidersAndSeparatesSecrets() throws {
        try withStore { store, home in
            let file = home.appending(path: ".dsh/profiles/desktop/cordis.patch.yml")
            let credentials = home.appending(path: ".dsh/.credentials.yaml")
            try write(
                """
                - id: agent-default-model
                  config: { provider: old, model: old, extra: keep }
                - id: llm-pi-ai
                  config:
                    providers:
                      original: { baseURL: https://example.org }
                - id: ui-theme
                  config: { preference: dark }
                """, to: file)
            try write("version: 1\nrecords: {}\nrefs:\n  PREVIOUS: keep\n", to: credentials)
            var next = profile(.deepSeek, "model")
            next.connection.modelID = "yes"
            next.connection.authToken = "123456"
            try store.save(next)
            try store.apply(next)
            let patch = try String(contentsOf: file, encoding: .utf8)
            #expect(patch.contains("original"))
            #expect(patch.contains("ui-theme"))
            #expect(patch.contains("extra"))
            #expect(patch.contains("openai-completions"))
            #expect(!patch.contains("123456"))
            let keys = try String(contentsOf: credentials, encoding: .utf8)
            #expect(keys.contains("PREVIOUS"))
            #expect(keys.contains("\"123456\""))
            #expect(try store.appliedID(for: .deepSeek, profiles: [next]) == next.id)
            try write("invalid: [", to: file)
            #expect(throws: ToolAccountError.corruptedStore) { try store.apply(next) }
            #expect(try String(contentsOf: credentials, encoding: .utf8) == keys)
        }
    }

    @Test func bareDomainsAndLegacyOverrides() throws {
        try withStore { store, home in
            var example = profile(.workBuddy, "demo")
            example.connection.baseURL = "example.test"
            #expect(try example.validated().connection.baseURL == "https://example.test/v1")
            let settings = home.appending(path: ".claude/settings.json")
            try write(#"{"env":{"ANTHROPIC_MODEL":"old-model"}}"#, to: settings)
            let first = profile(.claudeCode, "first")
            try store.save(first)
            try store.apply(first)
            let original = home.appending(path: "store/client-configurations/claude-original.json")
            let backup = try JSONDecoder().decode(ClaudeManualAPIConfiguration.self, from: Data(contentsOf: original))
            #expect(backup.modelID == "old-model")
            try store.delete(first)
            try store.setClaude(.init())
            #expect(try store.profiles().isEmpty)
        }
    }

    @Test func invalidProfilesCannotReplaceClientFiles() throws {
        try withStore { store, home in
            var unsafe = profile(.deepSeek, "unsafe")
            unsafe.connection.baseURL = "https://user:secret@example.test"
            #expect(throws: ManualConfigurationError.invalidInput) { try store.save(unsafe) }
            var missingModel = profile(.workBuddy, "missing")
            missingModel.connection.modelID = ""
            #expect(throws: ManualConfigurationError.invalidInput) { try store.save(missingModel) }
            let file = home.appending(path: ".workbuddy/models.json")
            try write(#"{"models":"unsupported"}"#, to: file)
            let valid = profile(.workBuddy, "valid")
            try store.save(valid)
            #expect(throws: ToolAccountError.corruptedStore) { try store.apply(valid) }
            #expect(try String(contentsOf: file, encoding: .utf8) == #"{"models":"unsupported"}"#)
        }
    }

    @Test func failedPatchWriteRestoresDeepSeekCredentials() throws {
        try withStore { store, home in
            let patch = home.appending(path: ".dsh/profiles/desktop/cordis.patch.yml")
            let target = home.appending(path: "external.yml")
            let credentials = home.appending(path: ".dsh/.credentials.yaml")
            let original = "version: 1\nrefs: { ORIGINAL: keep }"
            try write(original, to: credentials)
            try write("[]", to: target)
            try FileManager.default.createDirectory(
                at: patch.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(at: patch, withDestinationURL: target)
            let next = profile(.deepSeek, "new")
            try store.save(next)
            #expect(throws: CocoaError.self) { try store.apply(next) }
            #expect(try String(contentsOf: credentials, encoding: .utf8) == original)
            #expect(try String(contentsOf: target, encoding: .utf8) == "[]")
        }
    }
}
