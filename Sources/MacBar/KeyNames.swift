// From Cheeks (Apache-2.0, see LICENSES/), changed for MacBar.
// A HotKey as the glyphs macOS prints in its menus: ⌃⌥⇧⌘ and then the key.
import AppKit
@preconcurrency import Carbon.HIToolbox
import CheeksModel

extension HotKey {
    static let modifierGlyphs: [(mask: UInt32, flag: NSEvent.ModifierFlags, glyph: String)] = [
        (UInt32(controlKey), .control, "⌃"),
        (UInt32(optionKey), .option, "⌥"),
        (UInt32(shiftKey), .shift, "⇧"),
        (UInt32(cmdKey), .command, "⌘"),
    ]

    static func glyphs(for modifiers: UInt32) -> String {
        modifierGlyphs.filter { modifiers & $0.mask != 0 }.map(\.glyph).joined()
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        modifierGlyphs.reduce(0) { flags.contains($1.flag) ? $0 | $1.mask : $0 }
    }

    /// Shift alone would take a letter away from typing.
    var isUsable: Bool { modifiers & UInt32(controlKey | optionKey | cmdKey) != 0 }

    @MainActor var glyphs: String { Self.glyphs(for: modifiers) + keyName }

    @MainActor private var keyName: String {
        Self.namedKeys[Int(keyCode)] ?? printedCharacter ?? tr("按键 \(keyCode)", "Key \(keyCode)")
    }

    private static let namedKeys: [Int: String] = [
        kVK_Space: tr("空格", "Space"), kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌅", kVK_Tab: "⇥",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18",
        kVK_F19: "F19", kVK_F20: "F20",
    ]

    /// Asks the ASCII-capable layout, not the current one: under a Chinese input method
    /// the current source has no layout data and B would come back empty.
    @MainActor private var printedCharacter: String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { bytes in
            UCKeyTranslate(
                bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress, UInt16(keyCode), UInt16(kUCKeyActionDisplay),
                0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, characters.count, &length, &characters)
        }
        let text = String(utf16CodeUnits: characters, count: length).uppercased()
        return status == noErr && !text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).isEmpty ? text : nil
    }
}
