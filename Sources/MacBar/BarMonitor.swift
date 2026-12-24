// From Cheeks (Apache-2.0, see LICENSES/), changed for MacBar.
// Notices when the bar may have changed. Event-driven, with no clock of its own.
import AppKit

@MainActor
final class BarMonitor {
    /// Called after things have calmed down, never in a burst.
    var onChange: () -> Void = {}

    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var runningApps: NSKeyValueObservation?
    private var pending: Task<Void, Never>?

    func start() {
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.didWakeNotification)
        observe(workspace, NSWorkspace.screensDidWakeNotification)
        observe(workspace, NSWorkspace.activeSpaceDidChangeNotification)
        observe(.default, NSApplication.didChangeScreenParametersNotification)
        // didLaunchApplicationNotification skips menu-bar-only apps, the very ones that matter here.
        runningApps = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            Task { @MainActor in self?.barMayHaveChanged() }
        }
    }

    func stop() {
        observers.forEach { $0.removeObserver($1) }
        observers = []
        runningApps = nil
        pending?.cancel()
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.barMayHaveChanged() }
        }
        observers.append((center, token))
    }

    /// Reported twice: once when the burst ends, and once more for apps that add their icon late.
    func barMayHaveChanged() {
        pending?.cancel()
        pending = Task { [weak self] in
            for delay in [Duration.seconds(1), .seconds(4)] {
                try? await Task.sleep(for: delay, tolerance: .milliseconds(300))
                guard !Task.isCancelled else { return }
                self?.onChange()
            }
        }
    }
}

/// Notices when the user ⌘-drags an icon in the menu bar. A ⌘-click without moving doesn't count.
@MainActor
final class DragWatcher {
    /// The icon was let go, and macOS has had a moment to settle it.
    var onDrop: () async -> Void = {}

    private static let minTravel: CGFloat = 4
    private static let settleTime: Duration = .seconds(1)
    /// A drag this old whose end was never reported is over.
    private static let staleAge: TimeInterval = 30

    private var monitors: [Any] = []
    private var drag: (origin: CGPoint, start: Date)?
    private var drop: Task<Void, Never>?

    /// From the press until `onDrop` has returned.
    var isDragging: Bool {
        if drop != nil { return true }
        guard let drag else { return false }
        return NSEvent.pressedMouseButtons != 0 || Date.now.timeIntervalSince(drag.start) < Self.staleAge
    }

    func start() {
        let down = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            MainActor.assumeIsolated { self?.didPress() }
        }
        let up = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            MainActor.assumeIsolated { self?.didRelease() }
        }
        monitors = [down, up].compactMap(\.self)
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        drop?.cancel()
    }

    private func didPress() {
        drag = nil
        guard NSEvent.modifierFlags.contains(.command), Self.isPointerInMenuBar else { return }
        drop?.cancel()
        drop = nil
        drag = (NSEvent.mouseLocation, .now)
    }

    private func didRelease() {
        guard let origin = drag?.origin else { return }
        drag = nil
        let end = NSEvent.mouseLocation
        guard hypot(end.x - origin.x, end.y - origin.y) >= Self.minTravel else { return }
        drop = Task { [weak self] in
            try? await Task.sleep(for: Self.settleTime)
            guard !Task.isCancelled, let self else { return }
            await onDrop()
            // Cancelled means another drag has begun and `drop` isn't this task any more.
            if !Task.isCancelled { drop = nil }
        }
    }

    private static var isPointerInMenuBar: Bool {
        let pointer = NSEvent.mouseLocation
        return NSScreen.screens.contains { $0.frame.contains(pointer) && pointer.y >= $0.visibleFrame.maxY }
    }
}
