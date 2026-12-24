// What the user wants the menu bar to show, and whether there is room for it.
import CoreGraphics

public struct BarOrder: Hashable, Sendable {
    /// Item ids, left to right.
    public let shown: [String]
    /// Everything else leaves the bar. Otherwise only the order of `shown` changes.
    public let foldsTheRest: Bool

    public init(shown: [String], foldsTheRest: Bool) {
        self.shown = shown
        self.foldsTheRest = foldsTheRest
    }

    /// Whether any icon of this owner is meant to be in the bar. Works for apps that aren't running too.
    public func shows(_ ownerID: String) -> Bool {
        shown.contains { $0 == ownerID || $0.hasPrefix("\(ownerID)#") || $0.hasPrefix("\(ownerID)@") }
    }
}

extension BarItem {
    /// macOS keeps these two at the trailing end and doesn't let anyone drag them.
    public var isFixedInPlace: Bool { Self.fixedIDs.contains(id) }
    private static let fixedIDs: Set<String> = ["com.apple.menuextra.clock", "com.apple.menuextra.controlcenter"]
}

extension BarSnapshot {
    /// The order the bar has now, of the icons that are meant to be in it and those of macOS. An icon whose app isn't
    /// running keeps its place after the neighbour it had.
    public func rememberedBar(after saved: [String]) -> [String] {
        let meant = Set(saved)
        let order = items.filter { $0.placement == .visible && ($0.ownerID == nil || meant.contains($0.id)) }
            .sorted { $0.frame.minX < $1.frame.minX }.map(\.id)
        return placingAbsent(from: saved, among: order)
    }

    /// Adds the saved ids of apps that aren't running to `order`, each after the neighbour it had.
    public func placingAbsent(from saved: [String], among order: [String]) -> [String] {
        let present = Set(items.map(\.id)).union(order)
        var result = order
        for (index, id) in saved.enumerated() where !present.contains(id) {
            let neighbour = saved[..<index].last(where: result.contains)
            result.insert(id, at: neighbour.flatMap(result.firstIndex).map { $0 + 1 } ?? 0)
        }
        return result
    }

    /// What to keep when tidying for the first time: whatever already stands on Cheeks' right.
    public var barBesideCheeks: [String] {
        guard let ownFrame else { return [] }
        return items.filter { $0.placement == .visible && $0.frame.midX > ownFrame.maxX }
            .sorted { $0.frame.minX < $1.frame.minX }.map(\.id)
    }

    /// macOS spaces its own icons this much wider than their frames; app icons carry their spacing inside.
    private static let systemIconSpacing: CGFloat = 16
    /// Cheeks (40 pt) and a little to spare. With everything else out, macOS needs no room for its overflow chevron.
    private static let overhead: CGFloat = 40 + 8

    /// Whether these icons fit beside Cheeks. Too many, and macOS folds some of them, or Cheeks itself.
    public func hasRoom(for ids: [String]) -> Bool {
        guard let trailingEdge = items.filter({ $0.placement == .visible }).map(\.frame.maxX).max() else { return true }
        let wanted = Set(ids)
        let needed = items.filter { wanted.contains($0.id) }.reduce(-Self.systemIconSpacing) { sum, item in
            if case .system = item.kind { return sum + item.frame.width + Self.systemIconSpacing }
            return sum + item.frame.width
        }
        return needed + Self.overhead <= trailingEdge - closestLimit
    }
}
