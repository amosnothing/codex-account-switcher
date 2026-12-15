import CryptoKit
import Foundation
import SwitcherCore
import Yams

struct ClientConfiguration: Identifiable, Codable, Equatable {
    var id = UUID()
    let client: SwitcherClientTool
    var name: String
    var connection: ClaudeManualAPIConfiguration
    var format: UpstreamAPIFormat = .chatCompletions

    func validated() throws -> Self {
        var result = self
        result.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = connection.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty else { throw ManualConfigurationError.invalidInput }
        if !address.contains("://") {
            result.connection.baseURL = "https://" + address
            if client != .claudeCode && !address.contains("/") { result.connection.baseURL += "/v1" }
        }
        do {
            result.connection = try result.connection.validated()
        } catch {
            throw ManualConfigurationError.invalidInput
        }
        let api = result.connection
        guard client != .codex, !api.baseURL.isEmpty, !api.authToken.isEmpty,
            client == .claudeCode || !api.modelID.isEmpty
        else { throw ManualConfigurationError.invalidInput }
        _ = try ManualAPIConfiguration(name: result.name, domain: api.baseURL, key: api.authToken)
        return result
    }
}

/// Separate from the login registry: inactive providers never replace login snapshots.
struct ClientConfigurationStore {
    let service: ToolAccountService
    private let files = FileManager.default
    private var directory: URL { service.baseURL.appending(path: "client-configurations") }
    private var registry: URL { directory.appending(path: "profiles.json") }
    private var workBuddy: URL { service.homeDirectory.appending(path: ".workbuddy/models.json") }
    private var patch: URL { service.homeDirectory.appending(path: ".dsh/profiles/desktop/cordis.patch.yml") }
    private var credentials: URL { service.homeDirectory.appending(path: ".dsh/.credentials.yaml") }

    func path(for client: SwitcherClientTool) -> String {
        switch client {
        case .workBuddy: workBuddy.path
        case .deepSeek: patch.path
        case .claudeCode: service.displayClaudeConfigDir().appending(path: "settings.json").path
        case .codex: ""
        }
    }

    private func read(_ url: URL) throws -> Data? {
        do { return try Data(contentsOf: url) } catch CocoaError.fileReadNoSuchFile { return nil }
    }

    // Write to an owner-only sibling before publishing. Never truncate an existing file in place.
    private func replace(_ url: URL, original: Data?, data: Data) throws {
        let parent = url.deletingLastPathComponent()
        try files.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let temp = parent.appending(path: ".uniswitch-\(UUID())")
        guard files.createFile(atPath: temp.path, contents: nil, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        do {
            try data.write(to: temp)
            guard try read(url) == original else { throw ManualConfigurationError.staleConfiguration }
            if original != nil {
                guard try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else {
                    throw CocoaError(.fileWriteNoPermission)
                }
                _ = try files.replaceItemAt(url, withItemAt: temp, options: .usingNewMetadataOnly)
            } else {
                try files.moveItem(at: temp, to: url)
            }
        } catch {
            if files.fileExists(atPath: temp.path) { try files.removeItem(at: temp) }
            throw error
        }
    }

    private func decode(_ data: Data?) throws -> [ClientConfiguration] {
        guard let data else { return [] }
        let rows = try JSONDecoder().decode([ClientConfiguration].self, from: data)
        guard Set(rows.map(\.id)).count == rows.count else { throw ToolAccountError.corruptedStore }
        return try rows.map { try $0.validated() }
    }

    func profiles() throws -> [ClientConfiguration] { try decode(read(registry)) }

    func save(_ profile: ClientConfiguration, replacing old: ClientConfiguration? = nil) throws {
        let profile = try profile.validated()
        let data = try read(registry)
        var rows = try decode(data)
        if let i = rows.firstIndex(where: { $0.id == profile.id }) {
            guard rows[i] == old, old?.client == profile.client else {
                throw ManualConfigurationError.staleConfiguration
            }
            rows[i] = profile
        } else {
            guard old == nil else { throw ManualConfigurationError.staleConfiguration }
            rows.append(profile)
        }
        try replace(registry, original: data, data: JSONEncoder().encode(rows))
    }

    func delete(_ profile: ClientConfiguration) throws {
        let data = try read(registry)
        var rows = try decode(data)
        guard let i = rows.firstIndex(of: profile) else { throw ManualConfigurationError.staleConfiguration }
        rows.remove(at: i)
        try replace(registry, original: data, data: JSONEncoder().encode(rows))
    }

    func apply(_ profile: ClientConfiguration) throws {
        guard try profiles().contains(profile) else { throw ManualConfigurationError.staleConfiguration }
        switch profile.client {
        case .claudeCode:
            try setClaude(profile.connection)
        case .workBuddy:
            try setWorkBuddy(profile)
        case .deepSeek:
            try setDeepSeek(profile)
        case .codex:
            throw ManualConfigurationError.invalidInput
        }
    }

    /// Preserve a pre-existing manual override before returning to login or changing providers.
    func setClaude(_ next: ClaudeManualAPIConfiguration) throws {
        let current = try service.loadClaudeManualAPIConfiguration()
        if current == next { return }
        // Only import the initial override. Edited or deleted profiles can still be live.
        let original = directory.appending(path: "claude-original.json")
        if try read(original) == nil {
            if !current.baseURL.isEmpty, !current.authToken.isEmpty,
                try !profiles().contains(where: { $0.client == .claudeCode && $0.connection == current })
            {
                try save(
                    ClientConfiguration(
                        client: .claudeCode, name: URL(string: current.baseURL)?.host ?? "Claude Code",
                        connection: current))
            }
            try replace(original, original: nil, data: JSONEncoder().encode(current))
        }
        try service.saveClaudeManualAPIConfiguration(next)
    }

    private typealias Object = [String: Any]

    private func workBuddyModels(_ data: Data?) throws -> (Object?, [Object]) {
        guard let data else { return (nil, []) }
        let value = try JSONSerialization.jsonObject(with: data)
        if let list = value as? [Object] { return (nil, list) }
        guard let root = value as? Object, let list = root["models"] as? [Object] else {
            throw ToolAccountError.corruptedStore
        }
        return (root, list)
    }

    private func workBuddyRow(_ profile: ClientConfiguration) -> Object {
        let api = profile.connection
        let responses = profile.format == .responses
        var url = api.baseURL
        while url.hasSuffix("/") { url.removeLast() }
        let suffix = responses ? "/responses" : "/chat/completions"
        if !url.hasSuffix(suffix) { url += suffix }
        var row: Object = [
            "id": api.modelID, "name": "UniSwitch · " + profile.name, "vendor": "Custom",
            "url": url, "apiKey": api.authToken, "supportsToolCall": true, "isDefault": true,
            "uniSwitchProfile": profile.id.uuidString,
        ]
        if responses { row["api"] = "openai-responses" }
        return row
    }

    private func setWorkBuddy(_ profile: ClientConfiguration) throws {
        let data = try read(workBuddy)
        var (root, rows) = try workBuddyModels(data)
        rows.removeAll { row in
            guard let marker = row["uniSwitchProfile"] as? String, UUID(uuidString: marker) != nil else { return false }
            return (row["name"] as? String)?.hasPrefix("UniSwitch · ") == true
        }
        guard !rows.contains(where: { $0["id"] as? String == profile.connection.modelID }) else {
            throw ClientConfigError.modelConflict
        }
        rows.insert(workBuddyRow(profile), at: 0)
        root?["models"] = rows
        let value: Any = root.map { $0 as Any } ?? rows
        try replace(
            workBuddy, original: data,
            data: JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]))
    }

    func appliedID(for client: SwitcherClientTool, profiles: [ClientConfiguration]) throws -> UUID? {
        let options = profiles.filter { $0.client == client }
        guard !options.isEmpty else { return nil }
        switch client {
        case .claudeCode:
            let api = try service.loadClaudeManualAPIConfiguration()
            return options.first { $0.connection == api }?.id
        case .workBuddy:
            let (_, rows) = try workBuddyModels(read(workBuddy))
            return options.first { profile in
                let row = workBuddyRow(profile)
                return rows.contains { candidate in
                    row.allSatisfy { key, value in (candidate[key] as? NSObject)?.isEqual(value) == true }
                }
            }?.id
        case .deepSeek:
            let rows = try patchRows(read(patch))
            let choice = rows.first { $0["id"]?.string == "agent-default-model" }?["config"]
            guard choice?["provider"]?.string == "uniswitch" else { return nil }
            let provider = rows.first { $0["id"]?.string == "llm-pi-ai" }?["config"]?["providers"]?["uniswitch"]
            let secrets = try credentialDocument(read(credentials))
            return options.first {
                choice?["model"]?.string == $0.connection.modelID
                    && provider?["baseURL"]?.string == $0.connection.baseURL
                    && provider?["api"]?.string == protocolName($0) && provider?["apiKeyEnv"]?.string == keyRef($0)
                    && secrets["refs"]?[keyRef($0)]?.string == $0.connection.authToken
            }?.id
        case .codex: return nil
        }
    }

    private func patchRows(_ data: Data?) throws -> [Node] {
        guard let data, let node = try parse(data) else { return [] }
        guard let sequence = node.sequence else { throw ToolAccountError.corruptedStore }
        return Array(sequence)
    }

    private func credentialDocument(_ data: Data?) throws -> Node {
        guard let data, let node = try parse(data) else { return ["version": 1] }
        guard node["version"]?.int == 1,
            node["refs"] == nil || node["refs"]?.mapping != nil,
            node["records"] == nil || node["records"]?.mapping != nil
        else {
            throw ToolAccountError.corruptedStore
        }
        return node
    }

    private func parse(_ data: Data) throws -> Node? {
        guard let string = String(data: data, encoding: .utf8) else { throw ToolAccountError.corruptedStore }
        // Parser errors can include a source line with credentials.
        do { return try compose(yaml: string) } catch { throw ToolAccountError.corruptedStore }
    }

    private func encodeDocument(_ node: Node) throws -> Data {
        let data = Data(try serialize(node: node, allowUnicode: true).utf8)
        guard try parse(data) == node else { throw ToolAccountError.corruptedStore }
        return data
    }

    private func protocolName(_ profile: ClientConfiguration) -> String {
        profile.format == .responses ? "openai-responses" : "openai-completions"
    }

    private func keyRef(_ profile: ClientConfiguration) -> String {
        // A changed endpoint must never inherit the previous endpoint's live key during a two-file switch.
        let scope = profile.id.uuidString + "|" + profile.connection.baseURL
        return "UNISWITCH_" + SHA256.hash(data: Data(scope.utf8)).prefix(16).map { String(format: "%02X", $0) }.joined()
    }

    private func setDeepSeek(_ profile: ClientConfiguration) throws {
        let original = try read(patch)
        let oldCredentials = try read(credentials)
        var rows = try patchRows(original)
        var secrets = try credentialDocument(oldCredentials)
        func update(_ id: String, _ modify: (inout Node) throws -> Void) throws {
            let indices = rows.indices.filter { rows[$0]["id"]?.string == id }
            guard indices.count <= 1 else { throw ToolAccountError.corruptedStore }
            let i = indices.first ?? rows.count
            if i == rows.count { rows.append(["id": Node(id), "name": Node("@deepseek-ai/dsh-" + id)]) }
            var config = rows[i]["config"] ?? [:]
            guard config.mapping != nil else { throw ToolAccountError.corruptedStore }
            try modify(&config)
            rows[i]["config"] = config
        }
        let api = profile.connection
        let ref = keyRef(profile)
        try update("llm-pi-ai") { config in
            var providers = config["providers"] ?? [:]
            guard providers.mapping != nil else { throw ToolAccountError.corruptedStore }
            if let existing = providers["uniswitch"], existing["apiKeyEnv"]?.string?.hasPrefix("UNISWITCH_") != true {
                throw ClientConfigError.modelConflict
            }
            providers["uniswitch"] = [
                "displayName": "UniSwitch", "baseURL": Node(api.baseURL, Tag(.str), .doubleQuoted),
                "api": Node(protocolName(profile)), "apiKeyEnv": Node(ref),
                "models": [["id": Node(api.modelID, Tag(.str), .doubleQuoted)]],
            ]
            config["providers"] = providers
        }
        try update("agent-default-model") { config in
            config["provider"] = "uniswitch"
            config["model"] = Node(api.modelID, Tag(.str), .doubleQuoted)
        }
        var refs = secrets["refs"] ?? [:]
        refs[ref] = Node(api.authToken, Tag(.str), .doubleQuoted)
        secrets["refs"] = refs
        let next = try encodeDocument(Node(rows))
        let keys = try encodeDocument(secrets)
        try replace(credentials, original: oldCredentials, data: keys)
        do {
            try replace(patch, original: original, data: next)
        } catch {
            guard try read(credentials) == keys else { throw ManualConfigurationError.staleConfiguration }
            if let oldCredentials {
                try replace(credentials, original: keys, data: oldCredentials)
            } else {
                try files.removeItem(at: credentials)
            }
            throw error
        }
    }
}

enum ClientConfigError: Error { case modelConflict }
