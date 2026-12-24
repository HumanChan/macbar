// macOS's saved order of the menu bar. macOS lets nobody else near this file until the user has picked it in an open
// panel; that pick, kept as a bookmark, is the whole of our access.
// Writing goes through macOS's preferences service, which is what makes the menu bar follow at once.
import AppKit
import UniformTypeIdentifiers

@MainActor
final class LayoutFile {
    static let name = "com.apple.MenuBar.plist"
    static let url = URL.homeDirectory.appending(path: "Library/Group Containers/com.apple.MenuBar/Library/Preferences/\(name)")

    private static let bookmarkKey = "layoutFileBookmark"
    private static let positionsKey = "TrailingItemPreferredPositions" as CFString
    /// A domain given as a path, without the extension.
    private static let domain = url.deletingPathExtension().path as CFString

    /// Held open for as long as MacBar runs: macOS accepts our changes only meanwhile.
    private var openURL: URL?

    var isOpen: Bool {
        if openURL != nil { return true }
        guard let bookmark = UserDefaults.standard.data(forKey: Self.bookmarkKey) else { return false }
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale),
            url.startAccessingSecurityScopedResource() else { return false }
        openURL = url
        if isStale { remember(url) }
        return true
    }

    /// - Returns: false when the user cancelled or picked something else.
    func askUser() async -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.propertyList]
        panel.directoryURL = Self.url
        panel.message = "请选中“\(Self.name)”。MacBar 用它保存图标顺序，只会访问这一个文件。"
        panel.prompt = "允许"
        NSApp.activate()
        guard await panel.begin() == .OK, let url = panel.url,
              url.standardizedFileURL.path == Self.url.standardizedFileURL.path else { return false }
        remember(url)
        return isOpen
    }

    /// Nil when the file isn't in the form we know. Better to do nothing than to guess.
    func positions() -> [String: Double]? {
        CFPreferencesAppSynchronize(Self.domain)
        return CFPreferencesCopyAppValue(Self.positionsKey, Self.domain) as? [String: Double]
    }

    func write(_ positions: [String: Double]) -> Bool {
        CFPreferencesSetAppValue(Self.positionsKey, positions as CFDictionary, Self.domain)
        return CFPreferencesAppSynchronize(Self.domain)
    }

    private func remember(_ url: URL) {
        do {
            UserDefaults.standard.set(try url.bookmarkData(options: .withSecurityScope), forKey: Self.bookmarkKey)
        } catch {
            Log.app.error("Could not keep access to the layout file: \(error.localizedDescription)")
        }
    }
}
