// Is the user's hand on the mouse or keyboard right now? Borrowing the pointer then would be a fight.
import CoreGraphics

enum UserActivity {
    private static let quietTime: CFTimeInterval = 0.4
    /// Other software's synthetic shortcuts can leave a modifier "down" for good. Seen on 27.3: ⌥⌘ reported held for
    /// minutes with nobody touching them. Past this age it's a lost key-up, not a finger.
    private static let longestHold: CFTimeInterval = 10
    private static let modifiers: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]
    private static let buttons: [CGMouseButton] = [.left, .right, .center]
    private static let signs: [CGEventType] = [
        .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp,
        .rightMouseDragged, .otherMouseDown, .otherMouseDragged, .scrollWheel, .keyDown, .keyUp, .flagsChanged,
    ]

    static var isBusy: Bool {
        let source = CGEventSourceStateID.hidSystemState
        return buttons.contains { CGEventSource.buttonState(source, button: $0) }
            || isModifierHeld(source)
            || signs.contains { CGEventSource.secondsSinceLastEventType(source, eventType: $0) < quietTime }
    }

    private static func isModifierHeld(_ source: CGEventSourceStateID) -> Bool {
        !CGEventSource.flagsState(source).isDisjoint(with: modifiers)
            && CGEventSource.secondsSinceLastEventType(source, eventType: .flagsChanged) < longestHold
    }
}
