import AppKit
import PasteBackCore

/// The menu bar icon and its menu: the app's entire user interface.
final class MenuBarController: NSObject, NSMenuDelegate {
    struct Actions {
        var setEnabled: (Bool) -> Void
        var setLimits: (HistoryLimits) -> Void
        var clearHistory: () -> Void
        var showPermissionHelp: () -> Void
    }

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let settings: SettingsStore
    private let actions: Actions

    /// Set when the app cannot work (missing permission); shows a warning icon.
    var warning: String? { didSet { updateIcon() } }

    init(settings: SettingsStore, actions: Actions) {
        self.settings = settings
        self.actions = actions
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateIcon()
    }

    private func updateIcon() {
        let name = warning == nil ? "doc.on.clipboard" : "exclamationmark.triangle"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "PasteBack")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.toolTip = warning ?? "PasteBack"
    }

    // Rebuilt each time it opens so checkmarks always reflect current settings.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let limits = settings.limits

        if let warning {
            let item = NSMenuItem(title: warning, action: #selector(showHelp), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
            menu.addItem(.separator())
        }

        let enabled = NSMenuItem(title: "Enabled", action: #selector(toggleEnabled), keyEquivalent: "")
        enabled.target = self
        enabled.state = settings.isEnabled ? .on : .off
        menu.addItem(enabled)

        menu.addItem(submenu("History Size", choices: HistoryLimits.entryChoices, current: limits.maxEntries,
                             label: { "\($0) entries" }, action: #selector(pickEntries(_:))))
        menu.addItem(submenu("Max Item Size", choices: HistoryLimits.itemChoicesMB,
                             current: limits.maxItemBytes / HistoryLimits.megabyte,
                             label: Self.megabyteLabel, action: #selector(pickItemSize(_:))))
        menu.addItem(submenu("Max Total Size", choices: HistoryLimits.totalChoicesMB,
                             current: limits.maxTotalBytes / HistoryLimits.megabyte,
                             label: Self.megabyteLabel, action: #selector(pickTotalSize(_:))))

        let clear = NSMenuItem(title: "Clear History", action: #selector(clearHistory), keyEquivalent: "")
        clear.target = self
        menu.addItem(clear)

        menu.addItem(.separator())
        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(login)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit PasteBack", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    static func megabyteLabel(_ megabytes: Int) -> String {
        megabytes >= 1024 ? "\(megabytes / 1024) GB" : "\(megabytes) MB"
    }

    private func submenu(_ title: String, choices: [Int], current: Int,
                         label: (Int) -> String, action: Selector) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu()
        for choice in choices {
            let item = NSMenuItem(title: label(choice), action: action, keyEquivalent: "")
            item.target = self
            item.tag = choice
            item.state = choice == current ? .on : .off
            menu.addItem(item)
        }
        parent.submenu = menu
        return parent
    }

    private func apply(_ change: (inout HistoryLimits) -> Void) {
        var limits = settings.limits
        change(&limits)
        settings.limits = limits
        actions.setLimits(settings.limits)
    }

    @objc private func toggleEnabled() {
        settings.isEnabled.toggle()
        actions.setEnabled(settings.isEnabled)
    }
    @objc private func pickEntries(_ sender: NSMenuItem) { apply { $0.maxEntries = sender.tag } }
    @objc private func pickItemSize(_ sender: NSMenuItem) { apply { $0.maxItemBytes = sender.tag * HistoryLimits.megabyte } }
    @objc private func pickTotalSize(_ sender: NSMenuItem) { apply { $0.maxTotalBytes = sender.tag * HistoryLimits.megabyte } }
    @objc private func clearHistory() { actions.clearHistory() }
    @objc private func toggleLogin() { LoginItem.setEnabled(!LoginItem.isEnabled) }
    @objc private func showHelp() { actions.showPermissionHelp() }
}
