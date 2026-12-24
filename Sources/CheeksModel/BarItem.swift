// One icon in the macOS menu bar, as read through Accessibility.
// Frames use Accessibility coordinates: origin at the top-left of the main display, y grows downward.
import CoreGraphics
import Foundation

public struct BarItem: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case app
        /// Drawn by macOS itself (battery, Wi-Fi…). `symbol` is an SF Symbol name.
        case system(symbol: String)
    }

    public enum Placement: Hashable, Sendable {
        case visible
        /// Out of the bar, by us or behind macOS's overflow chevron. The user cannot see it, but it can still be pressed.
        case tucked
    }

    /// Stable across relaunches: never contains a pid.
    public let id: String
    public let name: String
    public let bundleID: String?
    /// Who put the icon in the bar: a bundle id, or the path of a program that has none. All icons of one owner come and
    /// go together. Nil for the icons macOS draws itself, which aren't ours to put away.
    public let ownerID: String?
    /// The outermost .app that owns the icon, so helpers show their parent's icon.
    public let bundleURL: URL?
    public let pid: pid_t
    public let kind: Kind
    public let frame: CGRect
    public let placement: Placement

    public init(
        id: String, name: String, bundleID: String?, ownerID: String? = nil, bundleURL: URL?, pid: pid_t, kind: Kind,
        frame: CGRect, placement: Placement
    ) {
        self.id = id
        self.name = name
        self.bundleID = bundleID
        self.ownerID = ownerID ?? bundleID
        self.bundleURL = bundleURL
        self.pid = pid
        self.kind = kind
        self.frame = frame
        self.placement = placement
    }

    /// The same icon, out of the bar.
    public func tucked(at frame: CGRect, pid: pid_t? = nil) -> BarItem {
        BarItem(
            id: id, name: name, bundleID: bundleID, ownerID: ownerID, bundleURL: bundleURL, pid: pid ?? self.pid, kind: kind,
            frame: frame, placement: .tucked
        )
    }
}

/// One complete read of the menu bar on one display.
public struct BarSnapshot: Hashable, Sendable {
    /// Every icon except Cheeks itself, live activities and recording pills.
    public let items: [BarItem]
    /// Cheeks' own status item, when macOS is drawing it.
    public let ownFrame: CGRect?
    /// macOS's overflow chevron. Nil when everything fits.
    public let overflowFrame: CGRect?
    /// The x where status icons may begin: the right edge of the notch or of the last live-activity pill.
    public let leadingLimit: CGFloat
    /// Where that edge would be with the pills pushed up against the notch, as macOS does when it needs the space.
    public let closestLimit: CGFloat
    /// The user, or Cheeks, has opened macOS's overflow: folded icons are spread out and have real frames.
    public let isOverflowOpen: Bool

    public init(
        items: [BarItem], ownFrame: CGRect?, overflowFrame: CGRect?, leadingLimit: CGFloat,
        closestLimit: CGFloat? = nil, isOverflowOpen: Bool = false
    ) {
        self.items = items
        self.ownFrame = ownFrame
        self.overflowFrame = overflowFrame
        self.leadingLimit = leadingLimit
        self.closestLimit = closestLimit ?? leadingLimit
        self.isOverflowOpen = isOverflowOpen
    }

    public static let empty = BarSnapshot(items: [], ownFrame: nil, overflowFrame: nil, leadingLimit: 0)
}
