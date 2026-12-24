// The menu bar exactly as Accessibility describes it, before any judgement about what is an icon.
import CoreGraphics
import Foundation

struct RawBar: Equatable, Sendable {
    /// In Accessibility order, which macOS keeps as folded icons first, then pills, its own icons, and the rest.
    var nodes: [RawNode]
    /// Right edge of the notch, or 0 on a display without one.
    var notchEdge: CGFloat
    var ownPID: pid_t
    var isOverflowOpen = false
}

struct RawNode: Equatable, Sendable {
    enum Role: Equatable, Sendable {
        case pill
        case overflow
        /// Drawn by macOS. `identifier` is com.apple.menuextra.*
        case menuExtra(identifier: String, label: String?, pid: pid_t)
        case appIcon(owner: Owner, identifier: String?)
    }

    var role: Role
    /// The icon's slot in the bar, not the button inside it, which apps size as they like.
    var frame: CGRect
}

/// Who put an icon in the bar.
struct Owner: Hashable, Sendable {
    var pid: pid_t
    /// The process's own bundle, not its parent's. Nil for bare executables.
    var bundleID: String?
    var executablePath: String?
    /// The outermost .app around the executable.
    var bundleURL: URL?
    var name: String

    /// Outlives the process.
    var id: String? { bundleID ?? executablePath }
}
