/// Which switch asks an app to expose its accessibility tree (design 6.5).
///
/// Electron apps honour `AXManualAccessibility`. Other Chromium-based apps
/// (Microsoft Teams) reject it and only react to `AXEnhancedUserInterface`,
/// the switch screen readers set. That one can slow down window managers, so
/// it is a fallback: used only when the first switch was rejected and the app
/// still reports no focused element at all.
public enum AccessibilitySwitch {
    public static let manual = "AXManualAccessibility"
    public static let enhanced = "AXEnhancedUserInterface"

    public static func needsEnhancedFallback(manualAccepted: Bool, reportsFocusedElement: Bool) -> Bool {
        !manualAccepted && !reportsFocusedElement
    }
}
