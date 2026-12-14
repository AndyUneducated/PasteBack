import AppKit
import PasteBackCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = SettingsStore()
    private let permissions = Permissions()
    private var controller: AppController!
    private var menuBar: MenuBarController!

    /// Test hook: behave as if "Enabled" were off, without touching the saved setting.
    private let startDisabled = CommandLine.arguments.contains("--start-disabled")

    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = AppController(limits: settings.limits)
        menuBar = MenuBarController(settings: settings, actions: .init(
            setEnabled: { [weak self] on in self?.applyEnabled(on) },
            setLimits: { [weak self] limits in self?.controller.setLimits(limits) },
            clearHistory: { [weak self] in self?.controller.clearHistory() },
            showPermissionHelp: { [weak self] in self?.permissions.showHelpWindow() }))
        applyEnabled(settings.isEnabled && !startDisabled)
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stop()
    }

    private func applyEnabled(_ on: Bool) {
        guard on else {
            controller.stop()
            menuBar.warning = nil
            return
        }
        Permissions.promptForClipboardAccessIfNeeded()
        if Permissions.clipboardAccessDenied {
            menuBar.warning = "Clipboard access is denied — allow it in System Settings › Privacy & Security"
            return
        }
        if controller.start() {
            menuBar.warning = nil
        } else {
            menuBar.warning = "Accessibility access needed…"
            permissions.requestAccessibility { [weak self] in
                guard let self, self.settings.isEnabled else { return }
                self.applyEnabled(true)
            }
        }
    }
}
