// Beijing time in the menu bar. The date half opens the calendar, the time half opens the panel.
import AppKit
import MacBarCore

@MainActor
final class ClockItem: NSObject {
    enum Click { case day, time, menu }

    static let zone = TimeZone(identifier: "Asia/Shanghai") ?? .gmt
    static let autosaveName = "clock"
    private static let padding: CGFloat = 6

    var isVisible: Bool {
        get { item.isVisible }
        set {
            // macOS forgets the position of an icon that is taken out.
            if newValue { Self.startAtTrailingEnd() }
            item.isVisible = newValue
        }
    }

    var onClick: (Click) -> Void = { _ in }

    private let item: NSStatusItem
    private var text = ClockText(.now, in: ClockItem.zone)
    private var timer: Timer?

    override init() {
        Self.startAtTrailingEnd()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        item.autosaveName = Self.autosaveName
        isVisible = true
        item.button?.target = self
        item.button?.action = #selector(didClick)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        item.button?.setAccessibilityLabel("北京时间")
        item.button?.setAccessibilityHelp("点日期打开日历，点时间打开面板")
        tick()
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification)
        observe(.default, .NSSystemClockDidChange)
    }

    // MARK: - Time

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        center.addObserver(self, selector: #selector(clockJumped), name: name, object: nil)
    }

    /// The clock-change notification may arrive on any thread.
    @objc private nonisolated func clockJumped() { Task { @MainActor in tick() } }

    private func tick() {
        text = ClockText(.now, in: Self.zone)
        if item.button?.title != text.full {
            item.button?.attributedTitle = NSAttributedString(string: text.full, attributes: [.font: Self.font])
            item.button?.setAccessibilityValue(text.full)
        }
        timer?.invalidate()
        let next = Timer(fire: ClockText.nextMinute(after: .now), interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    /// Digits of one width, so the icons beside the clock stay put.
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)

    // MARK: - Place

    /// Measured from the right end of the bar. Leaves a position macOS has kept alone.
    private static func startAtTrailingEnd() {
        let key = "NSStatusItem Preferred Position \(autosaveName)"
        guard UserDefaults.standard.object(forKey: key) == nil else { return }
        UserDefaults.standard.set(1, forKey: key)
    }

    /// Where the clicked half is, in screen coordinates. Nil while macOS isn't drawing the clock.
    func frame(of click: Click) -> CGRect? {
        guard let window = item.button?.window, window.screen != nil, window.frame.width > 0 else { return nil }
        let split = split(in: window.frame)
        return switch click {
        case .day: CGRect(x: window.frame.minX, y: window.frame.minY, width: split - window.frame.minX, height: window.frame.height)
        case .time: CGRect(x: split, y: window.frame.minY, width: window.frame.maxX - split, height: window.frame.height)
        case .menu: window.frame
        }
    }

    /// About what macOS gives the clock, for when it isn't drawn.
    static var width: CGFloat {
        (ClockText(.now, in: zone).full as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + 2 * padding
    }

    /// The middle of the gap between the date and the time.
    private func split(in frame: CGRect) -> CGFloat {
        let width = { (string: String) in (string as NSString).size(withAttributes: [.font: Self.font]).width }
        return frame.midX - width(text.full) / 2 + width(text.day) + width(ClockText.gap) / 2
    }

    // MARK: - Clicks

    /// macOS 27 delivers right-clicks as ordinary ones and strips the event's modifiers, so both are read live.
    @objc private func didClick() {
        if NSEvent.pressedMouseButtons & 2 != 0 || NSEvent.modifierFlags.contains(.control) { return onClick(.menu) }
        guard let frame = item.button?.window?.frame, frame.contains(NSEvent.mouseLocation) else { return onClick(.time) }
        onClick(NSEvent.mouseLocation.x < split(in: frame) ? .day : .time)
    }
}
