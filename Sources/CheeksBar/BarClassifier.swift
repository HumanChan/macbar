// Turns a raw walk into a BarSnapshot. Pure, so every odd state of the bar can be a test.
import CheeksModel
import Foundation

struct ClassifiedBar: Equatable {
    var snapshot: BarSnapshot
    /// Item id → index into RawBar.nodes, so the opener can find the live element behind an id.
    var nodeIndex: [String: Int]
}

enum BarClassifier {
    /// Between the notch and the first pill.
    private static let pillMargin: CGFloat = 16

    /// - Parameters:
    ///   - knownIDs: parallel to bar.nodes, the id each icon had last time. Keeps twins from swapping ids when one is missing.
    ///   - reserved: ids of icons that exist but aren't in `bar`.
    static func classify(_ bar: RawBar, knownIDs: [String?] = [], reserved: Set<String> = []) -> ClassifiedBar {
        let overflow = bar.nodes.first { $0.role == .overflow }?.frame
        let pills = bar.nodes.filter { $0.role == .pill }.map(\.frame).reduce(CGRect.null) { $0.union($1) }
        let leadingLimit = pills.isNull ? bar.notchEdge : pills.maxX
        let closestLimit = pills.isNull ? bar.notchEdge : min(pills.maxX, bar.notchEdge + pills.width + pillMargin)

        var ownFrame: CGRect?
        var nodeIndex: [String: Int] = [:]
        var items: [BarItem] = []
        var taken = reserved.union(knownIDs.compactMap(\.self))
        for (index, node) in bar.nodes.enumerated() {
            let placement = placement(of: node.frame, overflow: overflow)
            if case .appIcon(let owner, _) = node.role, owner.pid == bar.ownPID {
                if placement == .visible, ownFrame == nil { ownFrame = node.frame }
                continue
            }
            guard let draft = draft(of: node) else { continue }
            let known = knownIDs.indices.contains(index) ? knownIDs[index] : nil
            let id = known.flatMap { isSameIdentity($0, draft.id) ? $0 : nil } ?? firstFreeID(draft.id, taken: taken)
            taken.insert(id)
            nodeIndex[id] = index
            items.append(BarItem(
                id: id, name: draft.name, bundleID: draft.bundleID, ownerID: draft.ownerID, bundleURL: draft.bundleURL, pid: draft.pid,
                kind: draft.kind, frame: node.frame, placement: placement
            ))
        }

        // Folded icons share one spot, so their frames say nothing about order; Accessibility order does.
        let tucked = items.filter { $0.placement == .tucked }
        let visible = items.filter { $0.placement == .visible }.sorted { $0.frame.minX < $1.frame.minX }
        let snapshot = BarSnapshot(
            items: tucked + visible, ownFrame: ownFrame, overflowFrame: overflow, leadingLimit: leadingLimit,
            closestLimit: closestLimit, isOverflowOpen: bar.isOverflowOpen
        )
        return ClassifiedBar(snapshot: snapshot, nodeIndex: nodeIndex)
    }

    /// Folded icons are stacked under the chevron; visible ones start after it. Comparing trailing edges instead fails
    /// for 24 pt buttons, which are centred in a wider slot and end 8 pt short of the chevron.
    static func placement(of frame: CGRect, overflow: CGRect?) -> BarItem.Placement {
        guard let overflow else { return .visible }
        return frame.midX < overflow.maxX ? .tucked : .visible
    }

    // MARK: - Identity

    private struct Draft {
        var id: String
        var name: String
        var bundleID: String?
        var ownerID: String?
        var bundleURL: URL?
        var pid: pid_t
        var kind: BarItem.Kind
    }

    private static func draft(of node: RawNode) -> Draft? {
        switch node.role {
        case .pill, .overflow:
            return nil
        case .menuExtra(let identifier, let label, let pid):
            let known = SystemItems.menuExtra(identifier, label: label)
            return Draft(id: identifier, name: known.name, pid: pid, kind: .system(symbol: known.symbol))
        case .appIcon(let owner, let identifier):
            let base = owner.id ?? owner.name
            let known = owner.bundleID.flatMap(SystemItems.agent)
            return Draft(
                id: identifier.map { "\(base)#\($0)" } ?? base,
                name: known?.name ?? owner.name,
                bundleID: owner.bundleID, ownerID: owner.id, bundleURL: owner.bundleURL, pid: owner.pid,
                kind: known.map { .system(symbol: $0.symbol) } ?? .app
            )
        }
    }

    /// False when an app named its button only after we first saw it.
    private static func isSameIdentity(_ id: String, _ base: String) -> Bool { id == base || id.hasPrefix("\(base)@") }

    /// The first icon keeps the plain id, so an app that later adds a second icon doesn't lose its place in the shelf.
    private static func firstFreeID(_ base: String, taken: Set<String>) -> String {
        guard taken.contains(base) else { return base }
        var ordinal = 2
        while taken.contains("\(base)@\(ordinal)") { ordinal += 1 }
        return "\(base)@\(ordinal)"
    }
}
