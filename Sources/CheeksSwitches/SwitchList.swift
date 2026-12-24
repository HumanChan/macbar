// The switches in System Settings > Menu Bar, as Control Center saves them: a flat list in which every app is followed
// by its record. `isAllowed` is all we change, except to add an app's own icon to its record when macOS has lost it
// (see `linking`). Whatever else is in there goes back untouched.
import Foundation

struct SwitchList: Equatable {
    struct App: Equatable {
        /// Who the switch belongs to: a bundle id, or the path of a program without one.
        let id: String
        /// Also the helpers that draw icons on its behalf.
        let iconOwners: Set<String>
        let isOn: Bool
    }

    let data: Data
    let apps: [App]

    /// Nil when the list isn't in the form we know. Better to do nothing than to guess at someone else's file.
    init?(_ data: Data) {
        guard let pairs = Self.pairs(in: data) else { return nil }
        self.data = data
        apps = pairs.compactMap(Self.app)
        if apps.isEmpty, !pairs.isEmpty { return nil }
    }

    /// The same list with these apps switched, or nil when that changes nothing.
    func switching(_ ids: Set<String>, on isOn: Bool) -> SwitchList? {
        changing { app, record in
            guard ids.contains(app.id), app.isOn != isOn else { return nil }
            return record.merging(["isAllowed": isOn]) { $1 }
        }
    }

    /// Adds each app's own icon to its record, or nil when they all have it. Once a copy of an app has been opened from
    /// another folder, the record may name only that copy, and the switch does nothing for the one in Applications.
    func linking(_ ids: Set<String>) -> SwitchList? {
        changing { app, record in
            // Programs without a bundle id go by their path, which can't go stale this way.
            guard ids.contains(app.id), !app.id.hasPrefix("/"), !app.iconOwners.contains(app.id),
                  let icons = record["menuItemLocations"] as? [Any] else { return nil }
            return record.merging(["menuItemLocations": icons + [["bundle": ["_0": app.id]]]]) { $1 }
        }
    }

    /// `change` returns the new record, or nil to leave it.
    private func changing(_ change: (App, [String: Any]) -> [String: Any]?) -> SwitchList? {
        guard var entries = Self.entries(in: data) else { return nil }
        var hasChanged = false
        for index in stride(from: 0, to: entries.count - 1, by: 2) {
            guard let app = Self.app((entries[index], entries[index + 1])), let record = entries[index + 1] as? [String: Any],
                  let changed = change(app, record) else { continue }
            entries[index + 1] = changed
            hasChanged = true
        }
        guard hasChanged, let data = try? PropertyListSerialization.data(fromPropertyList: entries, format: .binary, options: 0)
        else { return nil }
        return SwitchList(data)
    }

    /// The switch that decides whether an icon of `ownerID` is shown.
    func app(drawing ownerID: String) -> App? {
        apps.first { $0.id == ownerID } ?? apps.first { $0.iconOwners.contains(ownerID) }
    }

    // MARK: - The format

    private static func entries(in data: Data) -> [Any]? {
        (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [Any]
    }

    private static func pairs(in data: Data) -> [(Any, Any)]? {
        guard let entries = entries(in: data), entries.count.isMultiple(of: 2) else { return nil }
        return stride(from: 0, to: entries.count, by: 2).map { (entries[$0], entries[$0 + 1]) }
    }

    private static func app(_ pair: (owner: Any, record: Any)) -> App? {
        guard let id = ownerID(pair.owner), let record = pair.record as? [String: Any],
              let isOn = record["isAllowed"] as? Bool else { return nil }
        let locations = record["menuItemLocations"] as? [Any] ?? []
        return App(id: id, iconOwners: Set(locations.compactMap(ownerID)), isOn: isOn)
    }

    /// A bundle id, or the path of a program without one.
    private static func ownerID(_ location: Any) -> String? {
        guard let location = location as? [String: Any] else { return nil }
        if let bundle = location["bundle"] as? [String: Any] { return bundle["_0"] as? String }
        let file = (location["adhocBinary"] as? [String: Any])?["_0"] as? [String: Any]
        return (file?["relative"] as? String).flatMap { URL(string: $0) }?.path
    }
}
