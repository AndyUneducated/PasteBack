/// Finds the virtual key code that produces a character under the current
/// keyboard layout. `translate` maps a key code to the character it produces
/// (the app target backs it with the system layout, with Command held).
public enum KeyCodeSearch {
    /// Key codes of the main alphanumeric block of ANSI/ISO/JIS keyboards.
    public static let candidates: ClosedRange<UInt16> = 0...50

    public static func keyCode(producing character: String, translate: (UInt16) -> String?) -> UInt16? {
        candidates.first { translate($0)?.lowercased() == character.lowercased() }
    }
}
