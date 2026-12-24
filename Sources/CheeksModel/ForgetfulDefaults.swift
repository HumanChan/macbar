// Defaults that live in memory only. Even an emptied suite leaves a file in ~/Library/Preferences,
// so tests and self-checks must never open a real one.
import Foundation

public final class ForgetfulDefaults: UserDefaults {
    private var values: [String: Any] = [:]

    public init() { super.init(suiteName: nil)! }

    override public func object(forKey key: String) -> Any? { values[key] }
    override public func set(_ value: Any?, forKey key: String) { values[key] = value }
    override public func set(_ value: Bool, forKey key: String) { values[key] = value }
    override public func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override public func data(forKey key: String) -> Data? { values[key] as? Data }
    override public func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
}
