import CoreGraphics

/// Posts the synthetic Cmd+Z and Cmd+V. Events come from a private source with
/// exactly the Command flag, so modifiers the user is physically holding cannot
/// leak in, and carry a tag so PasteBack's own taps ignore them.
final class KeyPoster {
    static let tag: Int64 = 0x5042_4B31   // "PBK1"

    private let source = CGEventSource(stateID: .privateState)
    private let resolver: KeyResolver

    init(resolver: KeyResolver) { self.resolver = resolver }

    func postUndo() { if let code = resolver.zKeyCode { post(code) } }
    func postPaste() { if let code = resolver.vKeyCode { post(code) } }

    static func isTagged(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.eventSourceUserData) == tag
    }

    private func post(_ code: CGKeyCode) {
        for keyDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: keyDown) else { continue }
            event.flags = .maskCommand
            event.setIntegerValueField(.eventSourceUserData, value: Self.tag)
            event.post(tap: .cghidEventTap)
        }
    }
}
