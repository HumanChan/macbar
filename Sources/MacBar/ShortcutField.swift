// From Cheeks (Apache-2.0, see LICENSES/), changed for MacBar.
// The control that shows the shortcut and listens for a new one.
import AppKit
import CheeksModel
import SwiftUI

struct ShortcutField: View {
    let recorder: ShortcutRecorder
    @State private var isHovered = false

    var body: some View {
        Button { recorder.isRecording ? recorder.cancel() : recorder.start() } label: {
            Text(text)
                .font(.system(size: 13, weight: isEmpty ? .regular : .medium))
                .foregroundStyle(isEmpty ? .secondary : .primary)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .frame(minWidth: 64, minHeight: 20)
                .background(.primary.opacity(isHovered || recorder.isRecording ? 0.13 : 0.08), in: shape)
                .overlay { shape.strokeBorder(Color.accentColor, lineWidth: recorder.isRecording ? 2 : 0) }
                .contentShape(shape)
                .background(KeyCatcher(recorder: recorder))
        }
        .buttonStyle(PressStyle())
        .onHover { isHovered = $0 }
        .animation(.hover, value: isHovered)
        .animation(.hover, value: recorder.phase)
        .accessibilityLabel(tr("快捷键", "Shortcut"))
        .accessibilityValue(text)
        .accessibilityHint(tr("按下后输入新的快捷键", "Press, then type a new shortcut"))
    }

    private let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

    private var isEmpty: Bool {
        switch recorder.phase {
        case .idle: recorder.current == nil
        case .recording(let held): held == 0
        }
    }

    private var text: String {
        switch recorder.phase {
        case .idle: recorder.current?.glyphs ?? tr("设置…", "Set…")
        case .recording(0): tr("请按键", "Press keys")
        case .recording(let held): HotKey.glyphs(for: held)
        }
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.snappy(duration: 0.25), value: configuration.isPressed)
    }
}

/// Sees keys before the responder chain, so ⌘W or Return can be recorded instead of acted on.
/// A click elsewhere or losing the window ends the recording.
private struct KeyCatcher: NSViewRepresentable {
    let recorder: ShortcutRecorder

    func makeNSView(context: Context) -> CatcherView { CatcherView(recorder: recorder) }
    func updateNSView(_ view: CatcherView, context: Context) { view.isListening = recorder.isRecording }
    static func dismantleNSView(_ view: CatcherView, coordinator: ()) {
        view.isListening = false
        view.recorder.cancel()
    }

    final class CatcherView: NSView {
        let recorder: ShortcutRecorder
        private var monitor: Any?

        init(recorder: ShortcutRecorder) {
            self.recorder = recorder
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        var isListening = false {
            didSet {
                guard isListening != oldValue else { return }
                isListening ? listen() : stop()
            }
        }

        private func listen() {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown]) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
            }
            NotificationCenter.default.addObserver(
                self, selector: #selector(windowLostKey), name: NSWindow.didResignKeyNotification, object: window)
        }

        private func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            NotificationCenter.default.removeObserver(self)
        }

        @objc private func windowLostKey() { recorder.cancel() }

        /// True when the event was used up.
        private func handle(_ event: NSEvent) -> Bool {
            let modifiers = HotKey.carbonModifiers(from: event.modifierFlags)
            switch event.type {
            case .keyDown:
                if !event.isARepeat { recorder.press(keyCode: UInt32(event.keyCode), modifiers: modifiers) }
                return true
            case .flagsChanged:
                recorder.hold(modifiers)
                return false
            default:
                let isOnField = event.window === window && bounds.contains(convert(event.locationInWindow, from: nil))
                if !isOnField { recorder.cancel() }
                return false
            }
        }
    }
}
