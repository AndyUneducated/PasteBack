/// Finds the virtual key code that produces a character under the current
/// keyboard layout. `translate` maps a key code to the character it produces
/// (the app target backs it with the system layout, with Command held).
public enum KeyCodeSearch {
    /// Key codes of the main alphanumeric block of ANSI/ISO/JIS keyboards.
    public static let candidates: ClosedRange<UInt16> = 0...50

    /// The key codes for paste ("v") and undo ("z"). Nil unless both resolve:
    /// posting a guessed key code would trigger some other shortcut.
    public static func pasteAndUndoKeys(translate: (UInt16) -> String?) -> (paste: UInt16, undo: UInt16)? {
        guard let paste = keyCode(producing: "v", translate: translate),
              let undo = keyCode(producing: "z", translate: translate) else { return nil }
        return (paste, undo)
    }

    public static func keyCode(producing character: String, translate: (UInt16) -> String?) -> UInt16? {
        candidates.first { translate($0)?.lowercased() == character.lowercased() }
    }
}
