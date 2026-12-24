// Where the user wants each icon. An id is the app that owns the icon, or macOS's identifier for its own icons:
// macOS shows and hides all icons of one app together, so they are arranged together too.
import Foundation

public enum Tier: String, CaseIterable, Codable, Sendable {
    case pinned, more, hidden
}

/// An icon seen in the menu bar.
public struct Arrival: Equatable, Sendable {
    public let id: String
    public let canHide: Bool
    public let isVisible: Bool

    public init(id: String, canHide: Bool, isVisible: Bool) {
        self.id = id
        self.canHide = canHide
        self.isVisible = isVisible
    }
}

public struct Arrangement: Codable, Equatable, Sendable {
    /// Each left to right.
    public let pinned: [String]
    public let more: [String]
    public let hidden: [String]

    public init(pinned: [String] = [], more: [String] = [], hidden: [String] = []) {
        self.pinned = pinned
        self.more = more
        self.hidden = hidden
    }

    public var isEmpty: Bool { Tier.allCases.allSatisfy { ids(in: $0).isEmpty } }

    public func ids(in tier: Tier) -> [String] {
        switch tier {
        case .pinned: pinned
        case .more: more
        case .hidden: hidden
        }
    }

    public func tier(of id: String) -> Tier? { Tier.allCases.first { ids(in: $0).contains(id) } }

    /// Finds a place for icons never seen before. The first time that is wherever they already are; later it is `more`.
    public func welcoming(_ arrivals: [Arrival]) -> Arrangement {
        let isFirstTime = isEmpty
        let new = arrivals.filter { tier(of: $0.id) == nil }.reduce(into: [Arrival]()) { found, arrival in
            if !found.contains(where: { $0.id == arrival.id }) { found.append(arrival) }
        }
        guard !new.isEmpty else { return self }
        let staying = new.filter { !$0.canHide || (isFirstTime && $0.isVisible) }.map(\.id)
        let leaving = new.map(\.id).filter { !staying.contains($0) }
        return Arrangement(pinned: staying + pinned, more: more + leaving, hidden: hidden)
    }

    /// - Parameter target: the icon to stand left of. Nil means the right end.
    public func moving(_ id: String, to tier: Tier, before target: String? = nil) -> Arrangement {
        // Anything can be dropped on a tray, such as text from another app.
        guard target != id, self.tier(of: id) != nil else { return self }
        return mapping { current, ids in
            let others = ids.filter { $0 != id }
            guard current == tier else { return others }
            let index = target.flatMap(others.firstIndex) ?? others.endIndex
            return Array(others[..<index]) + [id] + Array(others[index...])
        }
    }

    public func stepping(_ id: String, by step: Int) -> Arrangement {
        mapping { _, ids in
            guard let index = ids.firstIndex(of: id), ids.indices.contains(index + step) else { return ids }
            var next = ids
            next.swapAt(index, index + step)
            return next
        }
    }

    /// Takes over the order the user made by dragging in the menu bar itself. Pinned icons that aren't there now stay
    /// after the neighbour they had.
    public func adopting(barOrder: [String]) -> Arrangement {
        let present = barOrder.filter(pinned.contains).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        var next = present
        for (index, id) in pinned.enumerated() where !present.contains(id) {
            let neighbour = pinned[..<index].last(where: next.contains)
            next.insert(id, at: neighbour.flatMap(next.firstIndex).map { $0 + 1 } ?? 0)
        }
        return Arrangement(pinned: next, more: more, hidden: hidden)
    }

    private func mapping(_ change: (Tier, [String]) -> [String]) -> Arrangement {
        Arrangement(pinned: change(.pinned, pinned), more: change(.more, more), hidden: change(.hidden, hidden))
    }
}

/// Compares the menu bar with the arrangement.
public struct BarPlan: Equatable, Sendable {
    /// How the icons in the bar should stand, left to right. Icons that should have left but can't go first, so macOS
    /// folds those before any pinned one.
    public let order: [String]
    public let isFollowed: Bool
    /// What is in the bar now, with neighbours of one app counted once.
    public let visible: [String]
    /// Pinned icons macOS folded away for lack of room.
    public let squeezedOut: [String]

    /// - Parameters:
    ///   - folded: icons behind macOS's own « button.
    ///   - visible: icons in the bar, left to right.
    public init(folded: [String], visible: [String], arrangement: Arrangement) {
        let runs = visible.reduce(into: [String]()) { if $0.last != $1 { $0.append($1) } }
        self.visible = runs
        let present = Set(folded + visible)
        let strays = (folded + runs).reduce(into: [String]()) { found, id in
            if !arrangement.pinned.contains(id), !found.contains(id) { found.append(id) }
        }
        order = strays + arrangement.pinned.filter(present.contains)
        isFollowed = Array(order.suffix(runs.count)) == runs
        squeezedOut = arrangement.pinned.filter { folded.contains($0) && !visible.contains($0) }
    }
}
