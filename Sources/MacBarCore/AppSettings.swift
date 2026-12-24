// Everything MacBar remembers between launches.
import CheeksModel
import Foundation
import Observation

@MainActor @Observable
public final class AppSettings {
    private enum Key: String {
        case arrangement, zones, isManaging, hotKey, hasLaunchedBefore, originalPositions
    }

    public static let defaultZones = ["America/New_York"]

    public var arrangement: Arrangement { didSet { if arrangement != oldValue { save(arrangement, for: .arrangement) } } }
    /// Time zone identifiers shown in the panel.
    public var zones: [String] { didSet { store.set(zones, forKey: Key.zones.rawValue) } }
    /// Whether MacBar hides and orders other apps' icons.
    public var isManaging: Bool { didSet { store.set(isManaging, forKey: Key.isManaging.rawValue) } }
    /// Nil means the user removed the shortcut.
    public var hotKey: HotKey? { didSet { save(hotKey, for: .hotKey) } }
    public var hasLaunchedBefore: Bool { didSet { store.set(hasLaunchedBefore, forKey: Key.hasLaunchedBefore.rawValue) } }
    /// macOS's icon positions from before MacBar first changed them.
    public var originalPositions: [String: Double]? { didSet { store.set(originalPositions, forKey: Key.originalPositions.rawValue) } }

    @ObservationIgnored private let store: UserDefaults

    public init(store: UserDefaults = .standard) {
        self.store = store
        store.register(defaults: [Key.isManaging.rawValue: true, Key.zones.rawValue: Self.defaultZones])
        arrangement = Self.load(Arrangement.self, for: .arrangement, from: store) ?? Arrangement()
        zones = store.stringArray(forKey: Key.zones.rawValue) ?? Self.defaultZones
        isManaging = store.bool(forKey: Key.isManaging.rawValue)
        // A removed shortcut is saved as "null", which is different from never having been set.
        hotKey = Self.load(HotKey?.self, for: .hotKey, from: store) ?? .standard
        hasLaunchedBefore = store.bool(forKey: Key.hasLaunchedBefore.rawValue)
        originalPositions = store.dictionary(forKey: Key.originalPositions.rawValue) as? [String: Double]
    }

    private func save(_ value: some Encodable, for key: Key) {
        do {
            store.set(try JSONEncoder().encode(value), forKey: key.rawValue)
        } catch {
            NSLog("[AppSettings] could not save \(key.rawValue): \(error)")
        }
    }

    private static func load<Value: Decodable>(_ type: Value.Type, for key: Key, from store: UserDefaults) -> Value? {
        guard let data = store.data(forKey: key.rawValue) else { return nil }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            NSLog("[AppSettings] \(key.rawValue) is unreadable and starts afresh: \(error)")
            return nil
        }
    }
}
