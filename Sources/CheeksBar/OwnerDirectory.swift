// Resolves a pid to the app a person would recognise, once per process lifetime.
// Pids are reused, so entries are keyed by pid and process start time.
import AppKit
import Darwin
import Synchronization

final class OwnerDirectory: Sendable {
    static let shared = OwnerDirectory()

    private struct ProcessKey: Hashable {
        var pid: pid_t
        var startedAt: UInt64
    }

    private let known = Mutex<[ProcessKey: Owner]>([:])

    /// Nil once the process has quit: macOS keeps its icon in the tree for a moment longer.
    /// `spokenName` is asked for only when the process has no app around it to name it.
    func owner(of pid: pid_t, spokenName: () -> String?) -> Owner? {
        let key = ProcessKey(pid: pid, startedAt: Self.startTime(of: pid))
        if let owner = known.withLock({ $0[key] }) { return owner }
        guard let owner = Self.resolve(pid, spokenName: spokenName) else { return nil }
        known.withLock { $0[key] = owner }
        return owner
    }

    func forget(everyoneExcept alive: Set<pid_t>) {
        known.withLock { $0 = $0.filter { alive.contains($0.key.pid) } }
    }

    /// False for zombies too.
    static func isRunning(_ pid: pid_t) -> Bool { startTime(of: pid) != 0 }

    /// Owner id → pid, for those that are running.
    static func running(among owners: Set<String>) -> [String: pid_t] {
        guard !owners.isEmpty else { return [:] }
        let pairs = NSWorkspace.shared.runningApplications.compactMap { app -> (String, pid_t)? in
            let path = app.executableURL?.path
            guard let id = bundleID(of: app, at: path) ?? path, owners.contains(id), !app.isTerminated else { return nil }
            return (id, app.processIdentifier)
        }
        return Dictionary(pairs) { first, _ in first }
    }

    // MARK: - Resolving

    private static func resolve(_ pid: pid_t, spokenName: () -> String?) -> Owner? {
        let running = NSRunningApplication(processIdentifier: pid)
        let path = executablePath(of: pid) ?? running?.executableURL?.path
        guard path != nil || running?.bundleIdentifier != nil else { return nil }
        let app = path.flatMap(outermostApp) ?? running?.bundleURL
        let name = app.map(displayName)
            ?? spokenName()
            ?? running?.localizedName
            ?? path.map { ($0 as NSString).lastPathComponent }
            ?? ""
        return Owner(pid: pid, bundleID: bundleID(of: running, at: path), executablePath: path, bundleURL: app, name: name)
    }

    /// A bare program may carry its Info.plist inside, and macOS goes by the id in there.
    private static func bundleID(of running: NSRunningApplication?, at path: String?) -> String? {
        if let id = running?.bundleIdentifier { return id }
        guard let path else { return nil }
        let info = CFBundleCopyInfoDictionaryForURL(URL(filePath: path) as CFURL) as? [String: Any]
        return info?["CFBundleIdentifier"] as? String
    }

    /// /Applications/A.app/Contents/Library/LoginItems/B.app/Contents/MacOS/B → /Applications/A.app
    static func outermostApp(of path: String) -> URL? {
        let parts = path.split(separator: "/")
        guard let index = parts.firstIndex(where: { $0.lowercased().hasSuffix(".app") }) else { return nil }
        return URL(filePath: "/" + parts[...index].joined(separator: "/"), directoryHint: .isDirectory)
    }

    private static func displayName(of app: URL) -> String {
        let name = FileManager.default.displayName(atPath: app.path)
        return name.lowercased().hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    private static func executablePath(of pid: pid_t) -> String? {
        // PROC_PIDPATHINFO_MAXSIZE, a macro Swift can't import.
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }

    private static func startTime(of pid: pid_t) -> UInt64 {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return 0 }
        return info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec
    }
}
