// A glass panel that drops from the menu bar. It takes the keyboard without activating MacBar, so the app in front
// stays in front.
import AppKit
import SwiftUI

@MainActor
final class DropPanel {
    enum Content { case calendar, icons }

    /// Around the glass, so its shadow isn't cut off.
    static let shadowRoom: CGFloat = 24
    private static let gap: CGFloat = 6
    private static let screenMargin: CGFloat = 8
    private static let fadeDuration = 0.14

    /// What is open. Accurate at mouse-down: a click on the clock never closes the panel by itself, so the app can toggle.
    private(set) var content: Content?

    private let window = KeyPanel()
    private var anchor = CGRect.zero
    private var screen: NSScreen?
    private var clickMonitor: Any?
    private var observers: [(NotificationCenter, any NSObjectProtocol)] = []

    init() { window.onCancel = { [weak self] in self?.close() } }

    /// - Parameter anchor: what was clicked, in screen coordinates.
    func open(_ content: Content, under anchor: CGRect, on screen: NSScreen, @ViewBuilder view: () -> some View) {
        stopWatching()
        self.content = content
        self.anchor = anchor
        self.screen = screen
        let host = FirstClickHost(rootView: AnyView(
            view().fixedSize().padding(Self.shadowRoom)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] in self?.fit($0) }
        ))
        host.sizingOptions = []
        window.contentView = host
        fit(host.fittingSize)
        fade(in: true)
        window.makeKeyAndOrderFront(nil)
        watchForDismissal()
    }

    func close() {
        guard content != nil else { return }
        content = nil
        stopWatching()
        fade(in: false)
    }

    private func fit(_ size: CGSize) {
        guard let screen, size.width > 0, size.height > 0 else { return }
        let left = screen.frame.minX + Self.screenMargin - Self.shadowRoom
        let right = screen.frame.maxX - Self.screenMargin + Self.shadowRoom - size.width
        let top = anchor.minY - Self.gap + Self.shadowRoom
        window.setFrame(
            CGRect(x: max(left, min(right, anchor.midX - size.width / 2)), y: top - size.height, width: size.width, height: size.height),
            display: true)
    }

    private func fade(in isAppearing: Bool) {
        window.alphaValue = isAppearing ? 0 : window.alphaValue
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : Self.fadeDuration
            window.animator().alphaValue = isAppearing ? 1 : 0
        } completionHandler: { [weak self] in
            // It may have been opened again meanwhile.
            MainActor.assumeIsolated {
                guard let self, self.content == nil else { return }
                self.window.orderOut(nil)
                self.window.contentView = nil
            }
        }
    }

    // MARK: - Dismissal

    private func watchForDismissal() {
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeUnlessOnClock() }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.didActivateApplicationNotification) { $0.close() }
        observe(workspace, NSWorkspace.activeSpaceDidChangeNotification) { $0.close() }
        observe(.default, NSApplication.didChangeScreenParametersNotification) { $0.close() }
        observe(.default, NSWindow.didResignKeyNotification, object: window) { $0.closeUnlessOnClock() }
    }

    /// Closing here on a click on the clock would make the app's own toggle open the panel again.
    private func closeUnlessOnClock() {
        let isClick = NSEvent.pressedMouseButtons != 0
        guard !(isClick && isPointerOnClock()) else { return }
        close()
    }

    /// Supplied by the app: the clock moves when its neighbours do.
    var isPointerOnClock: () -> Bool = { false }

    private func observe(
        _ center: NotificationCenter, _ name: Notification.Name, object: AnyObject? = nil, _ action: @escaping @MainActor (DropPanel) -> Void
    ) {
        let token = center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
        observers.append((center, token))
    }

    private func stopWatching() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        observers.forEach { $0.0.removeObserver($0.1) }
        observers = []
    }
}

private final class KeyPanel: NSPanel {
    var onCancel: () -> Void = {}

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        title = "MacBar"
    }

    override var canBecomeKey: Bool { true }
    /// AppKit would otherwise nudge the window away from the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func cancelOperation(_ sender: Any?) { onCancel() }
}

private final class FirstClickHost: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// One slab of glass. With Reduce Transparency on, macOS makes the glass solid by itself.
struct GlassModule: ViewModifier {
    static let radius: CGFloat = 16
    /// Between slabs.
    static let gap: CGFloat = 6

    func body(content: Content) -> some View {
        content
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: Self.radius, style: .continuous))
    }
}

extension View {
    func glassModule() -> some View { modifier(GlassModule()) }
}
