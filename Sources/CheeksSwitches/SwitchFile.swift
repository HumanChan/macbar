// Control Center's preferences file. macOS lets nobody else near it until the user has picked it in an open panel,
// and that pick, kept as a bookmark, is the whole of our access: this one file, revocable by deleting the bookmark.
import AppKit
import UniformTypeIdentifiers

@MainActor
public final class SwitchFile {
    private static let bookmarkKey = "switchFileBookmark"
    private static let container = URL.homeDirectory.appending(path: "Library/Group Containers/group.com.apple.controlcenter", directoryHint: .isDirectory)
    public static let name = "group.com.apple.controlcenter.plist"
    static let url = container.appending(path: "Library/Preferences/\(name)")

    private let store: UserDefaults
    /// Held open for as long as Cheeks runs: macOS accepts our changes only meanwhile.
    private var openURL: URL?

    public init(store: UserDefaults = .standard) { self.store = store }

    public var isOpen: Bool { open() }

    /// - Returns: false when there is no pick, or it no longer leads to the file.
    @discardableResult
    func open() -> Bool {
        if openURL != nil { return true }
        guard let bookmark = store.data(forKey: Self.bookmarkKey) else { return false }
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale),
              url.startAccessingSecurityScopedResource() else { return false }
        openURL = url
        if isStale { remember(url) }
        return true
    }

    public enum Pick { case granted, wrongFile, cancelled }

    /// The panel opens on the file itself, so the user only has to confirm.
    public func askUser(message: String, prompt: String) async -> Pick {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.propertyList]
        panel.directoryURL = Self.url
        panel.message = message
        panel.prompt = prompt
        NSApp.activate()
        guard await panel.begin() == .OK, let url = panel.url else { return .cancelled }
        guard url.standardizedFileURL.path == Self.url.standardizedFileURL.path else { return .wrongFile }
        openURL?.stopAccessingSecurityScopedResource()
        openURL = nil
        remember(url)
        return open() ? .granted : .cancelled
    }

    private func remember(_ url: URL) {
        guard let bookmark = try? url.bookmarkData(options: .withSecurityScope) else { return }
        store.set(bookmark, forKey: Self.bookmarkKey)
    }
}
