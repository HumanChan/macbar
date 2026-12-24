// From Cheeks (Apache-2.0, see LICENSES/), changed for MacBar.
// The shortcut recorder's state machine, free of views and events so it can be tested.
// While recording, the current shortcut is unregistered: otherwise pressing it again
// would open the shelf instead of reaching this window.
import Carbon.HIToolbox
import CheeksModel
import MacBarCore
import Observation

@MainActor @Observable
final class ShortcutRecorder {
    enum Phase: Equatable {
        case idle
        case recording(heldModifiers: UInt32)
    }

    enum Problem: Equatable {
        case needsModifier
        case taken(HotKey)
    }

    private(set) var phase = Phase.idle
    private(set) var problem: Problem?
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let register: (HotKey?) -> Bool

    init(settings: AppSettings, register: @escaping (HotKey?) -> Bool) {
        self.settings = settings
        self.register = register
    }

    var isRecording: Bool { phase != .idle }
    var current: HotKey? { settings.hotKey }

    func start() {
        guard !isRecording else { return }
        problem = nil
        phase = .recording(heldModifiers: 0)
        _ = register(nil)
    }

    func cancel() {
        guard isRecording else { return }
        phase = .idle
        problem = nil
        restore()
    }

    func hold(_ modifiers: UInt32) {
        guard isRecording else { return }
        phase = .recording(heldModifiers: modifiers)
    }

    func press(keyCode: UInt32, modifiers: UInt32) {
        guard isRecording else { return }
        let key = HotKey(keyCode: keyCode, modifiers: modifiers)
        switch Int(keyCode) {
        case kVK_Escape where modifiers == 0:
            cancel()
        case kVK_Delete where modifiers == 0, kVK_ForwardDelete where modifiers == 0:
            phase = .idle
            problem = nil
            settings.hotKey = nil
        case _ where !key.isUsable:
            problem = .needsModifier
        default:
            accept(key)
        }
    }

    private func accept(_ key: HotKey) {
        phase = .idle
        guard register(key) else {
            restore()
            problem = .taken(key)
            return
        }
        problem = nil
        settings.hotKey = key
    }

    private func restore() {
        guard let current else { return }
        if !register(current) { problem = .taken(current) }
    }
}
