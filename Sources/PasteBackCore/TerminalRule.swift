/// Built-in, non-editable rule: never cycle inside a terminal. Terminals report
/// an ordinary text area but have no undo, so entries would concatenate and a
/// trailing newline would run them as a command (design 6.5, R3).
public enum TerminalRule {
    public static let bundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "net.kovidgoyal.kitty",
        "org.alacritty",
        "com.github.wez.wezterm",
        "com.mitchellh.ghostty",
        "co.zeit.hyper",
        "org.tabby",
    ]

    public static func isTerminalApp(bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return bundleIDs.contains(bundleID)
    }

    /// `classLists` are the DOM class lists of the focused element and its
    /// nearest ancestors. xterm.js, used by terminals embedded in Electron
    /// apps, puts `xterm…` classes on them.
    public static func isEmbeddedTerminal(classLists: [[String]]) -> Bool {
        classLists.contains { $0.contains { $0.hasPrefix("xterm") } }
    }
}
