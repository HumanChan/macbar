// MacBar: Beijing time in the menu bar, and a menu bar in the order you want.
import AppKit
import CheeksModel
import MacBarCore
import os
import SwiftUI

/// Counts and states only, never which apps are in the bar.
enum Log {
    static let app = Logger(subsystem: "local.humanchan.macbar", category: "app")
}

@main
enum MacBarApp {
    @MainActor static func main() {
        let delegate = AppDelegate()
        NSApplication.shared.delegate = delegate
        NSApplication.shared.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings()
    private let hotKey = GlobalHotKey()
    private let panel = DropPanel()
    private lazy var manager = BarManager(settings: settings)
    private lazy var recorder = ShortcutRecorder(settings: settings) { [hotKey] in hotKey.register($0) }
    private lazy var settingsWindow = SettingsWindow(manager: manager, recorder: recorder)
    private var clock: ClockItem?
    /// Which half of the clock opened the panel. Clicking it again closes whatever the panel shows by then.
    private var opener: ClockItem.Click?

    func applicationDidFinishLaunching(_: Notification) {
        NSApp.mainMenu = Self.makeMainMenu()
        let clock = ClockItem()
        clock.onClick = { [weak self] in self?.handle($0) }
        self.clock = clock
        panel.isPointerOnClock = { [weak clock] in clock?.frame(of: .menu)?.insetBy(dx: -8, dy: -8).contains(NSEvent.mouseLocation) ?? false }
        hotKey.onPress = { [weak self] in self?.toggle(.icons, under: .time) }
        if !hotKey.register(settings.hotKey) { Log.app.notice("The shortcut is taken") }
        manager.setClockVisible = { [weak clock] in clock?.isVisible = $0 }
        manager.start()
        if !settings.hasLaunchedBefore { welcome() }
        #if UITESTING
        listenForTests()
        #endif
    }

    func applicationWillTerminate(_: Notification) { manager.stop() }

    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        settingsWindow.show()
        return false
    }

    private func welcome() {
        settings.hasLaunchedBefore = true
        do {
            try LoginItem.setEnabled(true)
        } catch {
            Log.app.error("Could not open at login: \(error.localizedDescription)")
        }
        settingsWindow.show()
    }

    #if UITESTING
    /// Lets a script open things without the mouse. Not part of the normal build: see scripts/build-app.sh.
    private func listenForTests() {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("local.humanchan.macbar.test"), object: nil, queue: .main
        ) { [weak self] note in
            let command = note.object as? String ?? ""
            MainActor.assumeIsolated { self?.runTest(command) }
        }
    }

    private func runTest(_ command: String) {
        switch command {
        case "day": toggle(.calendar, under: .day)
        case "time": toggle(.icons, under: .time)
        case "settings": settingsWindow.show()
        case "close": panel.close()
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "general":
            settingsWindow.show()
            (NSApp.windows.compactMap(\.contentViewController).first { $0 is NSTabViewController } as? NSTabViewController)?.selectedTabViewItemIndex = 1
        default:
            if let item = manager.panelItems.first(where: { $0.ownerID == command }) { open(item) }
        }
    }
    #endif

    // MARK: - The clock

    private func handle(_ click: ClockItem.Click) {
        switch click {
        case .day: toggle(.calendar, under: .day)
        case .time: toggle(.icons, under: .time)
        case .menu:
            panel.close()
            showMenu()
        }
    }

    private func toggle(_ content: DropPanel.Content, under click: ClockItem.Click) {
        guard panel.content == nil || opener != click else { return panel.close() }
        show(content, under: click)
    }

    private func show(_ content: DropPanel.Content, under click: ClockItem.Click) {
        opener = click
        guard let (anchor, screen) = place(of: click) else { return }
        switch content {
        case .calendar:
            panel.open(.calendar, under: anchor, on: screen) {
                CalendarView(onOpenCalendarApp: { [weak self] in self?.openCalendarApp() })
            }
        case .icons:
            manager.refreshNow()
            panel.open(.icons, under: anchor, on: screen) {
                PanelView(
                    manager: manager,
                    onOpen: { [weak self] in self?.open($0) },
                    onShowCalendar: { [weak self] in self?.show(.calendar, under: .time) },
                    onShowSettings: { [weak self] in
                        self?.panel.close()
                        self?.settingsWindow.show()
                    })
            }
        }
    }

    /// Under the clock; when macOS isn't drawing it, under the right end of the bar.
    private func place(of click: ClockItem.Click) -> (CGRect, NSScreen)? {
        guard let screen = NSScreen.screens.first else { return nil }
        if let frame = clock?.frame(of: click), let home = NSScreen.screens.first(where: { $0.frame.intersects(frame) }) { return (frame, home) }
        let height = max(screen.frame.maxY - screen.visibleFrame.maxY, NSStatusBar.system.thickness)
        return (CGRect(x: screen.frame.maxX - 200, y: screen.frame.maxY - height, width: 80, height: height), screen)
    }

    /// The panel goes first, or it would cover the menu that opens.
    private func open(_ item: BarItem) {
        panel.close()
        Task {
            await manager.open(item)
            if manager.problem != nil { show(.icons, under: .time) }
        }
    }

    private func openCalendarApp() {
        panel.close()
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") else {
            return Log.app.error("Calendar is not installed")
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Menus

    private func showMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "设置…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 MacBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let anchor = clock?.frame(of: .menu) ?? CGRect(origin: NSEvent.mouseLocation, size: .zero)
        menu.popUp(positioning: nil, at: CGPoint(x: anchor.minX, y: anchor.minY - 2), in: nil)
    }

    @objc private func showSettings() { settingsWindow.show() }

    /// Never seen, but it is what routes ⌘W, ⌘C and ⌘V in the settings window.
    private static func makeMainMenu() -> NSMenu {
        let app = NSMenu()
        app.addItem(withTitle: "退出 MacBar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let window = NSMenu(title: "窗口")
        window.addItem(withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let main = NSMenu()
        for submenu in [app, edit, window] {
            let holder = NSMenuItem()
            holder.submenu = submenu
            main.addItem(holder)
        }
        return main
    }
}
