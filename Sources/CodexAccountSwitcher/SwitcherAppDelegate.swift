import AppKit
import Combine
import UserNotifications

@MainActor
final class SwitcherAppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let model = AppModel.live()
    let updater = AppUpdater()

    private var menuBar: MenuBarController?
    private var wakeObservation: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBar = MenuBarController(model: model, updater: updater)
        model.onSettledChange = { [weak self] in
            guard let self else { return }
            self.updater.accountOperationInProgress = self.model.isMutating || self.model.isAddingAccount || self.model.isRoutingBusy
        }
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().delegate = self
            model.onLowUsage = { [weak model] title, message in
                model?.postLowUsageNotification(title: title, message: message)
            }
        }
        updater.start()
        wakeObservation = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .sink { [weak self] _ in
                Task { @MainActor in self?.model.refreshWeeklyUsage() }
            }
        Task { await model.startBackgroundUsageRefresh() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !model.isMutating, !model.isRoutingBusy else { return .terminateCancel }
        var choice = ManualQuitChoice.quit
        if model.hasActiveManualConfiguration && model.hasSavedCodexLogin {
            let alert = NSAlert()
            alert.messageText = model.text("manual_quit_title")
            alert.informativeText = model.text(model.routingTarget == nil ? "manual_quit_direct_body" : "manual_quit_routing_body")
            alert.addButton(withTitle: model.text("manual_quit_restore"))
            alert.addButton(withTitle: model.text("manual_quit_only"))
            alert.addButton(withTitle: model.text("cancel"))
            NSApp.activate(ignoringOtherApps: true)
            switch alert.runModal() {
            case .alertFirstButtonReturn: choice = .restoreAndRestart
            case .alertSecondButtonReturn: choice = .quit
            default: return .terminateCancel
            }
        }
        Task { [choice] in sender.reply(toApplicationShouldTerminate: await model.prepareForTermination(choice: choice)) }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.cancelAddingAccount()
        model.stopBackgroundUsageRefresh()
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}
