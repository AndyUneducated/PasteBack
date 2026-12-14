import Carbon
import CoreGraphics
import PasteBackCore

/// Resolves the key codes that mean "V" and "Z" under the current keyboard
/// layout, with Command held (some layouts differ under Command). Posting a
/// wrong key code would trigger an arbitrary Command shortcut, so when either
/// key cannot be resolved cycling is switched off.
final class KeyResolver: @unchecked Sendable {
    private let codes = Locked<(v: CGKeyCode?, z: CGKeyCode?)>((nil, nil))

    var vKeyCode: CGKeyCode? { codes.get().v }
    var zKeyCode: CGKeyCode? { codes.get().z }
    var canCycle: Bool { let c = codes.get(); return c.v != nil && c.z != nil }

    /// Re-reads the layout. Call on the main thread, at launch and whenever the
    /// input source changes.
    func refresh() {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            codes.set((nil, nil))
            return
        }
        let layout = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        let command = UInt32(cmdKey >> 8) & 0xFF

        func translate(_ code: UInt16, _ modifiers: UInt32) -> String? {
            layout.withUnsafeBytes { bytes -> String? in
                guard let ptr = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
                var deadKeys: UInt32 = 0
                var length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(ptr, code, UInt16(kUCKeyActionDown), modifiers, UInt32(LMGetKbdType()),
                                            OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, 4, &length, &chars)
                guard status == noErr, length > 0 else { return nil }
                return String(utf16CodeUnits: chars, count: length)
            }
        }
        func find(_ character: String) -> CGKeyCode? {
            // No fallback to the unmodified layout: a key that is "z" only without
            // Command would be some other shortcut when posted with Command.
            KeyCodeSearch.keyCode(producing: character) { translate($0, command) }
        }
        codes.set((find("v"), find("z")))
        DebugLog.write("keys v=\(String(describing: vKeyCode)) z=\(String(describing: zKeyCode))")
    }
}
