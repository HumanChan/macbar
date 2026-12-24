// The next single drag that brings the bar closer to the order the user asked for. Pure: same bar, same answer.
// The longest run of icons already in the right order stays put, so one change takes one drag.
import CheeksModel
import CoreGraphics

/// Dropping on an icon's near side, coming from the far side, lands directly beside it.
enum DropTarget: Equatable {
    case rightOf(CGRect), leftOf(CGRect)

    private static let inset: CGFloat = 4

    var point: CGPoint {
        switch self {
        case .rightOf(let frame): CGPoint(x: frame.maxX - Self.inset, y: frame.midY)
        case .leftOf(let frame): CGPoint(x: frame.minX + Self.inset, y: frame.midY)
        }
    }
}

enum BarPlan {
    struct Move: Equatable {
        let id: String
        let frame: CGRect
        let target: DropTarget
        /// Behind macOS's chevron, which has to be open before the icon can be picked up.
        let isFolded: Bool
    }

    static func nextMove(in bar: BarSnapshot, for shown: [String]) -> Move? {
        let items = Dictionary(bar.items.map { ($0.id, $0) }) { first, _ in first }
        let wanted = shown.filter { items[$0] != nil }
        let rank = Dictionary(wanted.enumerated().map { ($1, $0) }) { first, _ in first }
        let current = currentOrder(of: bar).filter { rank[$0] != nil }
        let place = Dictionary(current.enumerated().map { ($1, $0) }) { first, _ in first }
        let settled = Set(longestRun(current.filter { items[$0]?.placement == .visible }) { rank[$0]! })

        for id in wanted where !settled.contains(id) {
            guard let index = rank[id], let here = place[id], let item = items[id] else { continue }
            let before = wanted[..<index].last(where: settled.contains)
            let after = wanted[(index + 1)...].first(where: settled.contains)
            let target: DropTarget
            if let before, let there = place[before], here < there, let frame = items[before]?.frame {
                target = .rightOf(frame)
            } else if let after, let there = place[after], here > there, let frame = items[after]?.frame {
                target = .leftOf(frame)
            } else {
                continue
            }
            return Move(id: id, frame: item.frame, target: target, isFolded: item.placement == .tucked)
        }
        return nil
    }

    /// Whether a folded icon is spread out where it can be picked up. One macOS left out is reported on the chevron.
    static func canPickUp(_ frame: CGRect, in bar: BarSnapshot) -> Bool {
        guard bar.isOverflowOpen, let chevron = bar.overflowFrame else { return false }
        return frame.maxX <= chevron.minX + 2
    }

    private static func currentOrder(of bar: BarSnapshot) -> [String] {
        let tucked = bar.items.filter { $0.placement == .tucked }
        let folded = bar.isOverflowOpen ? tucked.sorted { $0.frame.minX < $1.frame.minX } : tucked
        let visible = bar.items.filter { $0.placement == .visible }.sorted { $0.frame.minX < $1.frame.minX }
        return (folded + visible).map(\.id)
    }

    /// The longest subsequence whose ranks increase.
    private static func longestRun(_ ids: [String], rank: (String) -> Int) -> [String] {
        var best: [[String]] = []
        for (index, id) in ids.enumerated() {
            let previous = best[..<index].filter { rank($0.last!) < rank(id) }.max { $0.count < $1.count } ?? []
            best.append(previous + [id])
        }
        return best.max { $0.count < $1.count } ?? []
    }
}
