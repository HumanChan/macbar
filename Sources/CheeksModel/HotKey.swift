// The system-wide shortcut. From Cheeks; changed for MacBar: the default key, and the rest of its preferences removed.
import Foundation

public struct HotKey: Codable, Hashable, Sendable {
    public var keyCode: UInt32
    /// Carbon modifier mask (cmdKey, optionKey, controlKey, shiftKey).
    public var modifiers: UInt32
    public init(keyCode: UInt32, modifiers: UInt32) { self.keyCode = keyCode; self.modifiers = modifiers }
    /// ⌃⌥M
    public static let standard = HotKey(keyCode: 46, modifiers: 0x1000 | 0x0800)
}
