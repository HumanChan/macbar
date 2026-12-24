// The settings window. The panes are toolbar tabs, so macOS draws them in glass like its own settings windows.
import AppKit
import SwiftUI

@MainActor
final class SettingsWindow {
    private static let size = CGSize(width: 460, height: 400)

    private let manager: BarManager
    private let recorder: ShortcutRecorder
    private var window: NSWindow?

    init(manager: BarManager, recorder: ShortcutRecorder) {
        self.manager = manager
        self.recorder = recorder
    }

    func show() {
        let window = window ?? make()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        manager.refreshNow()
    }

    private func make() -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.addTabViewItem(tab("图标", symbol: "menubar.rectangle", IconsPane(manager: manager)))
        tabs.addTabViewItem(tab("通用", symbol: "gearshape", GeneralPane(manager: manager, recorder: recorder)))
        tabs.selectedTabViewItemIndex = manager.isFullyAllowed ? 0 : 1
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("settings")
        return window
    }

    /// The window takes its title from the tab in front.
    private func tab(_ title: String, symbol: String, _ pane: some View) -> NSTabViewItem {
        let host = NSHostingController(rootView: pane.frame(width: Self.size.width, height: Self.size.height))
        host.title = title
        host.preferredContentSize = Self.size
        let item = NSTabViewItem(viewController: host)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        return item
    }
}
