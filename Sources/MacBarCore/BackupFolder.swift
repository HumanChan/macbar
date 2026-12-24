// Copies of macOS's own settings, taken before MacBar changes them. The very first copy of each kind is kept for good;
// of the later ones, only the most recent.
import Foundation

public struct BackupFolder: Sendable {
    private static let fileExtension = "plist"

    private let url: URL
    private let limit: Int

    /// - Parameter limit: how many copies of each kind to keep, the first one included.
    public init(_ url: URL, limit: Int = 10) {
        self.url = url
        self.limit = max(limit, 2)
    }

    @discardableResult
    public func save(_ data: Data, as kind: String, at date: Date = .now) throws -> URL {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let file = url.appending(path: "\(kind)-\(Self.stamp(date)).\(Self.fileExtension)")
        try data.write(to: file, options: .withoutOverwriting)
        try prune(kind)
        return file
    }

    /// Names carry the time, so by name is by age.
    private func prune(_ kind: String) throws {
        let copies = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("\(kind)-") && $0.pathExtension == Self.fileExtension }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for old in copies.dropFirst().dropLast(limit - 1) { try FileManager.default.removeItem(at: old) }
    }

    /// In UTC, or a clock set back an hour would mix up the order.
    private static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }
}

/// Saves each kind once per launch: what macOS had before this session's first change.
@MainActor
public final class SessionBackups {
    private let folder: BackupFolder
    private var saved: Set<String> = []

    public init(_ folder: BackupFolder) { self.folder = folder }

    /// - Returns: whether there is a copy. Without one, nothing may be changed.
    public func ensure(_ kind: String, of data: Data) -> Bool {
        guard !saved.contains(kind) else { return true }
        do {
            try folder.save(data, as: kind)
        } catch {
            NSLog("[SessionBackups] could not back up \(kind): \(error)")
            return false
        }
        saved.insert(kind)
        return true
    }
}
