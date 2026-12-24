// Reads and writes the switch list through macOS's preferences service, which is what makes Control Center notice.
// Writing the file directly would change nothing until the next login.
import Foundation

/// Where the list lives. Replaced in tests.
@MainActor
protocol SwitchStore: AnyObject {
    func read() -> Data?
    func write(_ data: Data) -> Bool
}

@MainActor
final class ControlCenterStore: SwitchStore {
    private static let key = "trackedApplications" as CFString
    /// A domain given as a path, without the extension.
    private static let domain = SwitchFile.url.deletingPathExtension().path as CFString

    func read() -> Data? {
        CFPreferencesAppSynchronize(Self.domain)
        return CFPreferencesCopyAppValue(Self.key, Self.domain) as? Data
    }

    func write(_ data: Data) -> Bool {
        CFPreferencesSetAppValue(Self.key, data as CFData, Self.domain)
        return CFPreferencesAppSynchronize(Self.domain)
    }
}
