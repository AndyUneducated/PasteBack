import AppKit
import ApplicationServices

/// Permission checks and the one help window the app has.
final class Permissions: NSObject {
    private var window: NSWindow?
    private var timer: Timer?

    static var hasAccessibility: Bool { AXIsProcessTrusted() }

    /// False only when the user has set clipboard access for PasteBack to "deny".
    static var clipboardAccessDenied: Bool {
        NSPasteboard.general.accessBehavior == .alwaysDeny
    }

    /// When clipboard access is not yet "always allow", reads the clipboard
    /// once, deliberately, so that macOS shows its permission prompt now, at
    /// launch, rather than at some later background poll. The value is ignored.
    static func promptForClipboardAccessIfNeeded() {
        guard NSPasteboard.general.accessBehavior != .alwaysAllow, !clipboardAccessDenied else { return }
        _ = NSPasteboard.general.string(forType: .string)
    }

    /// Shows the system's own Accessibility prompt (once per launch) and the
    /// help window, then calls `onGranted` as soon as the permission is there.
    func requestAccessibility(onGranted: @escaping () -> Void) {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        showHelpWindow()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            guard Permissions.hasAccessibility else { return }
            timer.invalidate()
            self?.window?.close()
            self?.window = nil
            onGranted()
        }
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func showHelpWindow() {
        if let window { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return }

        let title = NSTextField(labelWithString: "PasteBack needs Accessibility access")
        title.font = .boldSystemFont(ofSize: 15)

        let body = NSTextField(wrappingLabelWithString: """
            PasteBack watches for Cmd+V and, when you press V again while still holding Command, \
            sends an undo and a paste to replace what you just pasted with an older clipboard entry. \
            macOS only allows this for apps you have approved under Accessibility.

            PasteBack never reads the content of your documents. Clipboard history stays in memory \
            and is gone when you quit.

            Open System Settings › Privacy & Security › Accessibility and switch PasteBack on. \
            This window closes by itself once access is granted.
            """)
        body.preferredMaxLayoutWidth = 380

        let button = NSButton(title: "Open System Settings", target: self, action: #selector(openSettings))
        button.keyEquivalent = "\r"

        let stack = NSStackView(views: [title, body, button])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 260),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "PasteBack"
        window.contentView = stack
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window
    }

    @objc private func openSettings() { Self.openAccessibilitySettings() }
}
