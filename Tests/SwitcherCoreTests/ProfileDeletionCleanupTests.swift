import Foundation
import Testing

@testable import SwitcherCore

struct ProfileDeletionCleanupTests {
    @Test func deletingASuspendedRouteRemovesItsResumeState() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "suspended-delete-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: root.appending(path: "active"))
        try await store.addManualConfiguration(name: "Manual", domain: "example.test", key: "key")
        let profile = try #require(try await store.loadRegistry().accounts.first)
        try await store.beginRoutingConfiguration(targetID: profile.id, port: 19998, token: "local-token", models: ["model-a"])
        try await store.restoreRoutingConfiguration(preserveMode: true)
        #expect(try await store.routingConfigurationState()?.suspended == true)
        try await store.removeAccount(id: profile.id)
        #expect(try await store.routingConfigurationState() == nil)
        #expect(try await store.loadRegistry().accounts.isEmpty)
        let home = await store.profileHome(id: profile.id)
        #expect(!FileManager.default.fileExists(atPath: home.path))
    }

    @Test func deletingManualConfigurationRemovesItsCredentialsAndRelatedSnapshots() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "profile-cleanup-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let base = root.appending(path: "store")
        let store = AccountStore(baseURL: base, activeHomeURL: root.appending(path: "active"))
        try await store.addManualConfiguration(name: "Delete", domain: "example.test", key: "delete-secret")
        try await store.addManualConfiguration(name: "Keep", domain: "other.example.test", key: "keep-secret")
        let registry = try await store.loadRegistry()
        let profile = registry.accounts[0]
        let retained = registry.accounts[1]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let backup = base.appending(path: "recovery-backup-delete")
        let unrelated = base.appending(path: "recovery-backup-keep")
        for directory in [backup, unrelated] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        }
        try encoder.encode(registry).write(to: backup.appending(path: "file-4"))
        let auth = await store.profileHome(id: profile.id).appending(path: "auth.json")
        try Data(contentsOf: auth).write(to: backup.appending(path: "file-0"))
        try encoder.encode(AccountRegistry(activeAccountID: nil, accounts: [retained])).write(to: unrelated.appending(path: "file-4"))
        let metadataBackup = base.appending(path: "accounts-before-metadata-repair-test.json")
        try encoder.encode(registry).write(to: metadataBackup)
        let manualBackup = base.appending(path: "manual-config-before-repair-test.json")
        try encoder.encode(ManualConfigState(original: nil, installed: ManualAPIConfiguration.config(original: nil, profile: profile))).write(to: manualBackup)
        try await store.cacheWeeklyUsage(WeeklyUsage(remainingPercent: 50, resetsAt: Date()), profileID: profile.id)

        try await store.removeAccount(id: profile.id)
        #expect(try await store.loadRegistry().accounts.map(\.id) == [retained.id])
        #expect(try await store.loadUsageCache().entries.isEmpty)
        for path in [auth.deletingLastPathComponent(), backup, metadataBackup, manualBackup] {
            #expect(!FileManager.default.fileExists(atPath: path.path))
        }
        #expect(FileManager.default.fileExists(atPath: unrelated.path))
        #expect(try await store.manualConfigurationDetails(id: retained.id).key == "keep-secret")
    }
}
