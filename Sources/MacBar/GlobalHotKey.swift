// From Cheeks (Apache-2.0, see LICENSES/), changed for MacBar.
// The system-wide shortcut. Carbon is old, but it is the only API that needs no permission.
import AppKit
import Carbon.HIToolbox
import CheeksModel

@MainActor
final class GlobalHotKey {
    var onPress: () -> Void = {}

    private var registration: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var current: HotKey?

    /// Replaces the shortcut; nil removes it. Returns false, and keeps the old one, when it is already taken.
    func register(_ hotKey: HotKey?) -> Bool {
        guard hotKey != current || registration == nil else { return true }
        guard let hotKey else {
            unregister()
            return true
        }
        guard !Self.isUsedByMacOS(hotKey) else { return false }
        installHandlerIfNeeded()

        var new: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x4348_454B, id: 1) // "CHEK"
        // Exclusive, because an ordinary registration never reports a clash. Even so, macOS only tells us
        // about apps that also registered exclusively; a clash with any other app cannot be detected.
        let status = RegisterEventHotKey(hotKey.keyCode, hotKey.modifiers, id, GetEventDispatcherTarget(), OptionBits(kEventHotKeyExclusive), &new)
        guard status == noErr, let new else {
            Log.app.notice("Shortcut not registered: \(status)")
            return false
        }
        unregister()
        registration = new
        current = hotKey
        return true
    }

    func unregister() {
        if let registration { UnregisterEventHotKey(registration) }
        registration = nil
        current = nil
    }

    private func installHandlerIfNeeded() {
        guard handler == nil else { return }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hotKey.onPress() }
            return noErr
        }, 1, &pressed, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// Registering a shortcut macOS uses (Spotlight, screenshots…) succeeds but never fires.
    private static func isUsedByMacOS(_ hotKey: HotKey) -> Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let entries = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return entries.contains { entry in
            entry[kHISymbolicHotKeyEnabled] as? Bool == true
                && (entry[kHISymbolicHotKeyCode] as? Int).map { $0 == Int(hotKey.keyCode) } == true
                && (entry[kHISymbolicHotKeyModifiers] as? Int).map { $0 == Int(hotKey.modifiers) } == true
        }
    }
}
