import AppKit
import SwiftUI
import Testing
import SwitcherCore
@testable import CodexAccountSwitcher

@MainActor
struct MenuBarPopoverTests {
    @Test func codexDoesNotUseTheChatGPTIcon() {
        #expect(!ClientIcon.usesApplicationIcon(for: .codex, at: URL(filePath: "/Applications/ChatGPT.app")))
        #expect(ClientIcon.usesApplicationIcon(for: .codex, at: URL(filePath: "/Applications/Codex.app")))
    }

    @Test func claudeCodeUsesTheBundledMarkEvenWithClaudeDesktopInstalled() {
        #expect(ClientIcon.bundleIdentifier(for: .claudeCode) == nil)
    }

    @Test func everyClientHasADistinctOfflineIcon() throws {
        var icons = Set<Data>()
        for client in SwitcherClientTool.allCases {
            let image = try #require(ClientIcon.bundledIcon(for: client))
            #expect(image.isValid)
            let data = try #require(image.tiffRepresentation)
            #expect(icons.insert(data).inserted)
        }
    }

    @Test func clientNavigationStartsOnCodexAndPreservesPins() throws {
        let suite = "navigation-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let root = FileManager.default.temporaryDirectory.appending(path: suite)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: root.appending(path: "home"))
        func reopen() -> AppModel {
            AppModel(store: store, codex: LayoutClient(), switchService: LayoutSwitch(), clientDefaults: defaults)
        }
        defaults.set("antigravity", forKey: "selectedClientTool")
        let model = reopen()
        #expect(model.selectedClientTool == .codex)
        #expect(model.pinnedClients == Array(SwitcherClientTool.allCases.prefix(3)))
        #expect(model.clientShortcuts == [.claudeCode, .deepSeek])
        model.selectedClientTool = .claudeCode
        model.togglePin(.codex)
        #expect(model.clientShortcuts == [.deepSeek])
        model.togglePin(.codex)
        let restored = reopen()
        #expect(model.selectedClientTool == .claudeCode)
        #expect(restored.selectedClientTool == .codex)
        #expect(restored.pinnedClients == [.claudeCode, .deepSeek, .codex])
        #expect(restored.clientShortcuts == [.claudeCode, .deepSeek])
        for client in restored.pinnedClients { restored.togglePin(client) }
        #expect(reopen().pinnedClients.isEmpty)
        defaults.set(["antigravity", "unknown", "codex", "codex"], forKey: "pinnedClients")
        #expect(reopen().pinnedClients == [.codex])
    }

    @Test func clientSearchAndSavedAccountCounts() async throws {
        #expect(ClientDropdown.matches("  CoDe ") == [.codex, .claudeCode])
        #expect(ClientDropdown.matches("  ") == SwitcherClientTool.allCases)
        #expect(ClientDropdown.matches("no match").isEmpty)
        let root = FileManager.default.temporaryDirectory.appending(path: "client-counts-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let model = try await makeModel(root: root, accountCount: 2)
        model.toolProfiles[.claudeCode] = [ToolAccountProfile(tool: .claudeCode)]
        #expect(model.accountCount(for: .codex) == 2)
        #expect(model.accountCount(for: .claudeCode) == 1)
        #expect(model.accountCount(for: .deepSeek) == 0)
    }

    @Test func clientProfilesStayScopedWhenSwitchingPages() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "client-switch-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: root)
        let model = AppModel(store: store, codex: LayoutClient(), switchService: LayoutSwitch())
        let service = ToolAccountService(baseURL: root.appending(path: "store"), homeDirectory: root, keychain: nil)
        var settings = ToolClientSettings.default
        settings.claudeConfigDirOverride = root.appending(path: ".claude").path
        try service.saveClientSettings(settings)
        model.toolAccountService = service
        let api = ClaudeManualAPIConfiguration(
            baseURL: "https://example.test/v1", authToken: "fixture", modelID: "alpha")
        let deepSeek = ClientConfiguration(client: .deepSeek, name: "One", connection: api)
        let workBuddy = ClientConfiguration(client: .workBuddy, name: "Two", connection: api)
        try model.configurationStore.save(deepSeek)
        try model.configurationStore.save(workBuddy)
        model.loadToolAccounts()
        #expect(model.accountCount(for: .deepSeek) == 1)
        #expect(model.accountCount(for: .workBuddy) == 1)
        #expect(model.accountCount(for: .codex) == 0)
        model.selectedClientTool = .deepSeek
        model.applyConfiguration(deepSeek)
        #expect(model.appliedClientIDs[.deepSeek] == deepSeek.id)
        model.selectedClientTool = .workBuddy
        #expect(model.appliedClientIDs[.workBuddy] == nil)
        #expect(model.toolNotice == nil)
        model.applyConfiguration(workBuddy)
        #expect(model.appliedClientIDs[.workBuddy] == workBuddy.id)
        model.selectedClientTool = .deepSeek
        #expect(model.appliedClientIDs[.deepSeek] == deepSeek.id)
        #expect(model.visibleError == nil)
    }

    @Test func settingsSeparateSharedPreferencesFromClientOptions() {
        typealias Section = SettingsView.Section
        #expect(Section.sections(for: nil) == [.general, .updates])
        #expect(Section.sections(for: .codex) == [.codexDisplay, .automation])
        #expect(Section.sections(for: .workBuddy) == [.clientConfig])
        #expect(Section.sections(for: .claudeCode) == [.claudeCode])
        #expect(Section.sections(for: .deepSeek) == [.clientConfig])
    }

    @Test func recoveryDoesNotAddATopBanner() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "popover-recovery-banner-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appending(path: "home")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data(#"{"tokens":{"account_id":"official"}}"#.utf8).write(to: home.appending(path: "auth.json"))
        let store = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: home)
        let model = AppModel(store: store, codex: LayoutClient(), switchService: LayoutSwitch())
        await model.start()
        await model.waitForWeeklyUsageRefresh()
        func height() -> CGFloat {
            NSHostingController(rootView: MenuBarPopover(model: model, updater: AppUpdater()))
                .sizeThatFits(in: NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude)).height
        }
        let before = height()
        await model.recoverCodexAccount()
        #expect(model.visibleError == nil)
        #expect(model.recoveryNotice != nil)
        #expect(abs(height() - before) < 1)
    }

    @Test(arguments: [false, true])
    func accountHeightIsIndependentOfPreviousPageAndCappedAtFiveRows(
        expandedUsage: Bool
    ) async throws {
        let root = FileManager.default.temporaryDirectory
            .appending(path: "popover-layout-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        var heights: [Int: CGFloat] = [:]
        var manageHeights: [Int: CGFloat] = [:]
        for count in [0, 1, 2, 3, 4, 5, 6, 20] {
            let model = try await makeModel(root: root.appending(path: "\(count)"), accountCount: count)
            await model.setShowsFiveHourUsage(expandedUsage)
            let updater = AppUpdater()
            let host = NSHostingController(rootView: MenuBarPopover(
                model: model, updater: updater
            ))
            let maximumSize = NSSize(width: 400, height: CGFloat.greatestFiniteMagnitude)
            let manageHost = NSHostingController(rootView: ManageAccountsView(model: model, onBack: {}).frame(width: 400))
            let manageSize = manageHost.sizeThatFits(in: maximumSize)
            manageHeights[count] = manageSize.height
            let settingsSize = NSHostingController(rootView: SettingsView(model: model, updater: updater, onBack: {}))
                .sizeThatFits(in: maximumSize)

            let firstSize = host.sizeThatFits(in: NSSize(width: 400, height: 0))
            heights[count] = firstSize.height
            for proposal in [manageSize, settingsSize, maximumSize, NSSize(width: 400, height: firstSize.height + 600)] {
                let size = host.sizeThatFits(in: proposal)
                #expect(abs(size.height - firstSize.height) < 1)
                #expect(size.width == 400)
            }
        }
        let empty = try #require(heights[0])
        let one = try #require(heights[1])
        let two = try #require(heights[2])
        let three = try #require(heights[3])
        #expect(one > empty)
        #expect(two > one)
        #expect(three > two)
        let fiveRows = try #require(heights[5])
        // The fourth account is visible without scrolling; the default cap is five rows.
        #expect(heights[4] ?? 0 > three)
        #expect(heights[6] == fiveRows)
        #expect(heights[20] == fiveRows)
        // ManageAccountsView also caps its list height at 6 rows instead of overflowing off-screen.
        #expect(manageHeights[20] == manageHeights[6])
    }

    @Test func choosingMoreRowsGrowsTheViewportAndCapsOverflow() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "popover-rows-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let large = try await makeModel(root: root.appending(path: "large"), accountCount: 20)
        let eight = try await makeModel(root: root.appending(path: "eight"), accountCount: 8)
        let offer = NSSize(width: 400, height: 0)
        func height(_ model: AppModel) -> CGFloat {
            NSHostingController(rootView: MenuBarPopover(
                model: model, updater: AppUpdater()
            )).sizeThatFits(in: offer).height
        }
        let originalHeight = height(large)
        await large.setPopoverAccountRows(.eight)
        await eight.setPopoverAccountRows(.eight)
        #expect(height(large) > originalHeight)
        #expect(abs(height(large) - height(eight)) < 1)
        let reopened = AccountStore(baseURL: root.appending(path: "large/store"), activeHomeURL: root.appending(path: "large/home"))
        #expect(try await reopened.loadSettings().popoverAccountRows == .eight)
    }

    @Test func legacyThreeRowPreferenceStillShowsFiveRows() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "popover-legacy-rows-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let model = try await makeModel(root: root, accountCount: 20)
        func height() -> CGFloat {
            NSHostingController(rootView: MenuBarPopover(
                model: model, updater: AppUpdater()
            )).sizeThatFits(in: NSSize(width: 400, height: 0)).height
        }
        await model.setPopoverAccountRows(.three)
        let legacyHeight = height()
        await model.setPopoverAccountRows(.five)
        // A saved preference of 3 must not shrink the popover below five visible rows.
        #expect(abs(height() - legacyHeight) < 1)
    }

    @Test func rootRenderingRejectsExcessWindowHeight() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "popover-excess-height-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let model = try await makeModel(root: root, accountCount: 3)
        let renderer = ImageRenderer(content: MenuBarPopover(model: model, updater: AppUpdater()))
        renderer.scale = 1
        renderer.proposedSize = ProposedViewSize(width: 400, height: nil)
        let ideal = try #require(renderer.cgImage).height
        renderer.proposedSize = ProposedViewSize(width: 400, height: CGFloat(ideal + 600))
        #expect(try #require(renderer.cgImage).height == ideal)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func popoverBackgroundIsOpaqueAcrossItsEntireBounds(colorScheme: ColorScheme) async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "popover-opacity-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let model = try await makeModel(root: root, accountCount: 0)
        let renderer = ImageRenderer(content: MenuBarPopover(model: model, updater: AppUpdater())
            .environment(\.colorScheme, colorScheme))
        renderer.proposedSize = ProposedViewSize(width: 400, height: nil)
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)
        for (x, y) in [(1, 1), (image.width / 2, image.height / 2), (image.width - 2, image.height - 2)] {
            let color = try #require(bitmap.colorAt(x: x, y: y))
            #expect(color.alphaComponent > 0.99)
        }
    }

    private func makeModel(root: URL, accountCount: Int) async throws -> AppModel {
        let store = AccountStore(baseURL: root.appending(path: "store"), activeHomeURL: root.appending(path: "home"))
        for index in 0..<accountCount {
            let profile = AccountProfile(id: UUID(), displayName: "Account \(index)",
                                         email: "account\(index)@example.test", accountID: "account-\(index)",
                                         createdAt: Date())
            let home = try await store.createProfileDirectory(id: profile.id)
            try Data("fixture".utf8).write(to: home.appending(path: "auth.json"))
            try await store.addProfile(profile)
            try await store.cacheWeeklyUsage(
                WeeklyUsage(remainingPercent: 72, resetsAt: Date().addingTimeInterval(86_400),
                            fiveHourRemainingPercent: 85, fiveHourResetsAt: Date().addingTimeInterval(3_600)),
                profileID: profile.id
            )
        }
        let model = AppModel(store: store, codex: LayoutClient(), switchService: LayoutSwitch())
        await model.start()
        #expect(model.accounts.count == accountCount)
        #expect(model.visibleError == nil)
        return model
    }

    @Test func scrollFadeHidesOnlyAtTheBottom() {
        // Content taller than the viewport: the bottom stays below the fold
        // until scrolled to the end, where it meets the viewport height.
        #expect(!ScrollableListOverlay<EmptyView>.isAtBottom(contentBottom: 900, viewportHeight: 400))
        #expect(ScrollableListOverlay<EmptyView>.isAtBottom(contentBottom: 400, viewportHeight: 400))
        // Content that fits without scrolling never shows the fade.
        #expect(ScrollableListOverlay<EmptyView>.isAtBottom(contentBottom: 250, viewportHeight: 400))
    }
}

private struct LayoutClient: AccountClient {
    func readIdentity(profileHome: URL) async throws -> AccountIdentity {
        throw CodexClientError.loginFailed("Layout test must not read an identity")
    }
    func consumeResetCredit(profileHome: URL, creditID: String, idempotencyKey: String) async throws -> ResetCreditOutcome {
        throw CodexClientError.remoteError(code: nil, message: "Unexpected reset consumption in this fixture.")
    }
    func readWeeklyUsage(profileHome: URL) async throws -> WeeklyUsage {
        throw CodexClientError.loginFailed("Layout test must not request usage")
    }
    func login(profileHome: URL) async throws -> AccountIdentity {
        throw CodexClientError.loginFailed("Layout test must not log in")
    }
}

private struct LayoutSwitch: SwitchServicing {
    func switchAccount(to targetID: UUID) async throws {
        throw CodexClientError.loginFailed("Layout test must not switch accounts")
    }
}
