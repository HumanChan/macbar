// macOS stops listing an icon once its app is switched off in the menu bar, though its button still works.
// This remembers every app icon seen, so the ones we put away stay in the snapshot. Pure: the caller does the asking.
//
// An icon its app has hidden (isVisible = false) is unlisted too. Only `hidden` tells them apart.
import CheeksModel
import Foundation

/// `Key` identifies a live icon: the button's AX element, or anything hashable in tests.
struct IconMemory<Key: Hashable> {
    struct Entry: Equatable {
        /// Nil once the app has quit or redrawn its icon. The next time macOS lists the icon, it has one again.
        var key: Key?
        var item: BarItem
    }

    struct Recollection {
        var snapshot: BarSnapshot
        /// The items that can be pressed: those listed by macOS, and the remembered ones with a live button.
        var keys: [String: Key]
    }

    /// In bar order.
    private(set) var entries: [Entry] = []

    func unlisted(in listed: [Key]) -> [Key] {
        let listed = Set(listed)
        return entries.compactMap(\.key).filter { !listed.contains($0) }
    }

    /// Owners of icons that have no live button. Only those have to be looked up among the running apps.
    func ownersWithoutButton(gone: Set<Key>) -> Set<String> {
        Set(entries.filter { $0.key.map(gone.contains) ?? true }.compactMap(\.item.ownerID))
    }

    /// - Parameters:
    ///   - keys: parallel to `bar.nodes`.
    ///   - gone: the unlisted icons whose app quit or removed them.
    ///   - hidden: owners we keep out of the bar.
    ///   - running: the pid of each owner without a live button that is running.
    mutating func recall(
        _ bar: RawBar, keys: [Key], gone: Set<Key>, hidden: Set<String> = [], running: [String: pid_t] = [:]
    ) -> Recollection {
        func isHidden(_ item: BarItem) -> Bool { item.ownerID.map(hidden.contains) ?? false }
        entries = entries.compactMap { entry in
            guard let key = entry.key else { return isHidden(entry.item) ? entry : nil }
            guard gone.contains(key) else { return entry }
            return isHidden(entry.item) ? Entry(key: nil, item: entry.item) : nil
        }
        let idByKey = Dictionary(entries.compactMap { entry in entry.key.map { ($0, entry.item.id) } }) { first, _ in first }
        let missingKeys = Set(unlisted(in: keys))
        let missing = entries.filter { $0.key.map(missingKeys.contains) ?? false }
        // An entry without a button gives up its id to the first icon that claims it: that is the same icon, back.
        let classified = BarClassifier.classify(bar, knownIDs: keys.map { idByKey[$0] }, reserved: Set(missing.map(\.item.id)))

        var keyByID = classified.nodeIndex.mapValues { keys[$0] }
        for entry in missing { keyByID[entry.item.id] = entry.key }
        note(classified.snapshot.items, keyByID: keyByID)

        let snapshot = classified.snapshot
        let listed = Set(snapshot.items.map(\.id))
        // Any other unlisted icon stays in memory only: a read taken mid-animation can be misleading.
        let away = entries.compactMap { entry -> BarItem? in
            guard !listed.contains(entry.item.id), isHidden(entry.item), let owner = entry.item.ownerID,
                  let pid = entry.key == nil ? running[owner] : entry.item.pid else { return nil }
            return entry.item.tucked(at: Self.offScreen(entry.item.frame), pid: pid)
        }
        return Recollection(
            snapshot: BarSnapshot(
                items: away + snapshot.items, ownFrame: snapshot.ownFrame,
                overflowFrame: snapshot.overflowFrame, leadingLimit: snapshot.leadingLimit,
                closestLimit: snapshot.closestLimit, isOverflowOpen: snapshot.isOverflowOpen
            ),
            keys: keyByID
        )
    }

    /// Adopts the order macOS lists now. An unlisted icon keeps its place before the neighbour it last had.
    private mutating func note(_ items: [BarItem], keyByID: [String: Key]) {
        var noted: [Entry] = items.compactMap { item in
            // macOS redraws its own icons under new elements, and we never put them away.
            guard item.ownerID != nil, let key = keyByID[item.id] else { return nil }
            return Entry(key: key, item: item)
        }
        let listed = Set(noted.map(\.item.id))
        var neighbour: String?
        for entry in entries.reversed() {
            if !listed.contains(entry.item.id) {
                let index = noted.firstIndex { $0.item.id == neighbour } ?? noted.endIndex
                noted.insert(entry, at: index)
            }
            neighbour = entry.item.id
        }
        entries = noted
    }

    /// So nobody measures against it. The width is still needed, to tell whether it would fit.
    private static func offScreen(_ frame: CGRect) -> CGRect {
        CGRect(x: -frame.width, y: frame.minY, width: frame.width, height: frame.height)
    }
}
