// Moves an icon the only way macOS offers: a ⌘-drag, made of posted mouse events.
// Two things must never happen: the button staying down, and a drop off the bar, which removes the icon.
import AppKit

enum MoveOutcome: Equatable { case dropped, interrupted, notPossible }

@MainActor
protocol IconMover: AnyObject {
    /// Frames in Accessibility coordinates. `.interrupted` means the user got there first and nothing was pressed.
    func move(_ icon: CGRect, to target: DropTarget) async -> MoveOutcome
    /// True while the mouse button is down on an icon's behalf.
    var isDragging: Bool { get }
    /// Ends a drag in progress at once, synchronously. Safe to call at any time.
    func finishNow()
}

@MainActor
final class DragMover: IconMover {
    private struct Drag {
        let target: CGPoint
        let pointerBefore: CGPoint
    }

    private static let steps = 12
    private static let pointerTolerance: CGFloat = 3

    private var drag: Drag?
    var isDragging: Bool { drag != nil }

    func move(_ icon: CGRect, to destination: DropTarget) async -> MoveOutcome {
        guard drag == nil, CGPreflightPostEventAccess(), let before = Self.pointer else { return .notPossible }
        // One height for the whole drag, so no point of it can be off the bar.
        let target = destination.point
        let start = CGPoint(x: icon.midX, y: target.y)

        Self.post(.mouseMoved, at: start)
        try? await Task.sleep(for: .milliseconds(60))
        guard !Task.isCancelled, Self.isPointer(near: start) else {
            // The pointer is the user's again; only put it back if they haven't taken it.
            if Self.isPointer(near: start) { Self.restorePointer(to: before) }
            return .interrupted
        }

        drag = Drag(target: target, pointerBefore: before)
        Self.post(.leftMouseDown, at: start)
        try? await Task.sleep(for: .milliseconds(80))
        var last = start
        for step in 1...Self.steps {
            // `drag` is nil once finishNow() has let go. A moved pointer or a cancellation skips to the drop.
            guard drag != nil else { return .dropped }
            guard !Task.isCancelled, Self.isPointer(near: last) else { break }
            last = CGPoint(x: start.x + (target.x - start.x) * CGFloat(step) / CGFloat(Self.steps), y: start.y)
            Self.post(.leftMouseDragged, at: last)
            try? await Task.sleep(for: .milliseconds(16))
        }
        if drag != nil, !Task.isCancelled, Self.isPointer(near: target) { try? await Task.sleep(for: .milliseconds(80)) }
        finishNow()
        return .dropped
    }

    func finishNow() {
        guard let drag else { return }
        self.drag = nil
        Self.post(.leftMouseDragged, at: drag.target)
        Self.post(.leftMouseUp, at: drag.target)
        Self.restorePointer(to: drag.pointerBefore)
    }

    // MARK: - Events

    private static var pointer: CGPoint? { CGEvent(source: nil)?.location }

    private static func isPointer(near point: CGPoint) -> Bool {
        guard let pointer else { return true }
        return abs(pointer.x - point.x) <= pointerTolerance && abs(pointer.y - point.y) <= pointerTolerance
    }

    private static func post(_ type: CGEventType, at point: CGPoint, flags: CGEventFlags = .maskCommand) {
        let event = CGEvent(
            mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type,
            mouseCursorPosition: point, mouseButton: .left)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }

    /// A posted move rather than a warp: it arrives after the mouse-up, and without ⌘ it clears the modifier.
    private static func restorePointer(to point: CGPoint) {
        post(.mouseMoved, at: point, flags: [])
    }
}
