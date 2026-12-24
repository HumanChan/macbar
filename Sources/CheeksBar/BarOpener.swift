// Presses an icon where it is, visible or tucked.
import CheeksModel
import Foundation

public enum OpenResult: Sendable, Equatable {
    case opened, gone, notPermitted
    /// Its app relaunched while we kept the icon out of the bar. macOS has to show it before it can be pressed.
    case needsShowing
}

public struct BarOpener: Sendable {
    /// AXPress returns only when the app's menu closes. After this long without an answer, the menu is up.
    private static let pressTimeout: Float = 0.4
    /// Past this, the user has moved on, and a menu popping up would be a surprise.
    private static let findLimit: Duration = .milliseconds(1500)
    private static let limit: DispatchTimeInterval = .milliseconds(2000)

    public init() {}

    /// Finds the icon again by id, since the bar may have moved or the app relaunched since `item` was read.
    public func open(_ item: BarItem) async -> OpenResult {
        let id = item.id
        return await withTimeLimit(Self.limit, on: .global(qos: .userInteractive)) { Self.press(id) } ?? .gone
    }

    private static func press(_ id: String) -> OpenResult {
        do throws(AXFailure) {
            let start = ContinuousClock.now
            let walk = try BarWalker.shared.walk()
            guard ContinuousClock.now - start < findLimit else { throw .noAnswer }
            guard let key = walk.pressable[id] else {
                return walk.snapshot.items.contains { $0.id == id } ? .needsShowing : .gone
            }
            return try press(key)
        } catch {
            NSLog("[BarOpener] could not press an icon: \(error)")
            return error == .notPermitted ? .notPermitted : .gone
        }
    }

    private static func press(_ key: AXElementKey) throws(AXFailure) -> OpenResult {
        do throws(AXFailure) {
            try AXNode(key.element, timeout: pressTimeout).press()
        } catch {
            guard error == .noAnswer else { throw error }
        }
        return .opened
    }
}
