// Makes the menu bar follow the user's arrangement: icons in "more" and "hidden" leave the bar through their switch in
// System Settings, and the rest are put in order through macOS's layout file.
import AppKit
import CheeksBar
import CheeksModel
import CheeksSwitches
import CheeksTidy
import MacBarCore
import Observation

@MainActor @Observable
final class BarManager {
    /// MacBar's own clock, which is arranged like any other icon.
    static let clockID = Bundle.main.bundleIdentifier ?? "local.humanchan.macbar"

    static let backupFolder = URL.applicationSupportDirectory.appending(path: "MacBar/Backups", directoryHint: .isDirectory)

    private static let pulseWhileWaiting: Duration = .seconds(2)
    private static let pulse: Duration = .seconds(15)
    private static let firstRetryPause: TimeInterval = 15
    private static let maxRetryPause: TimeInterval = 600
    private static let maxStartupReads = 10
    private static let startupPause: Duration = .seconds(1.5)

    private(set) var snapshot = BarSnapshot.empty
    private(set) var hasAccessibility = false
    private(set) var hasLayoutFile = false
    private(set) var hasSwitchFile = false
    /// Icons that should have left the bar but can't: they have no switch, or share it with a pinned icon.
    private(set) var stubborn: Set<String> = []
    /// Pinned icons that macOS folded away for lack of room.
    private(set) var squeezedOut: [String] = []
    /// The last thing that went wrong, in words for the user.
    private(set) var problem: String?

    let settings: AppSettings
    /// Shows or hides the clock; supplied by the app.
    @ObservationIgnored var setClockVisible: (Bool) -> Void = { _ in }

    @ObservationIgnored private let reader = BarReader()
    @ObservationIgnored private let opener = BarOpener()
    @ObservationIgnored private let monitor = BarMonitor()
    @ObservationIgnored private let layoutFile = LayoutFile()
    @ObservationIgnored private let switchFile = SwitchFile()
    @ObservationIgnored private let backups: SessionBackups
    @ObservationIgnored private let switches: MenuBarSwitches
    @ObservationIgnored private let tidy: TidyController
    @ObservationIgnored private var ledger = ReadLedger()
    @ObservationIgnored private var heart: Task<Void, Never>?
    @ObservationIgnored private let drags = DragWatcher()
    /// Every icon has been seen once, so new ones really are new.
    @ObservationIgnored private var isSettled = false
    @ObservationIgnored private var isStarting = false
    /// Icons left out by a crash are back.
    @ObservationIgnored private var hasRecovered = false
    @ObservationIgnored private var isLending = false
    /// The user changed the arrangement; write the order even if the visible icons already match it.
    @ObservationIgnored private var isOrderEdited = false
    @ObservationIgnored private var attempts = OrderAttempts()
    /// Set while the switches can't be changed, which is usually a passing thing.
    @ObservationIgnored private var retry: (count: Int, date: Date)?

    init(settings: AppSettings) {
        self.settings = settings
        let backups = SessionBackups(BackupFolder(Self.backupFolder))
        self.backups = backups
        switches = MenuBarSwitches(file: switchFile) { backups.ensure("switches", of: $0) }
        tidy = TidyController(switches: switches)
        wireTidy()
    }

    var isFullyAllowed: Bool { hasAccessibility && hasLayoutFile && hasSwitchFile }

    // MARK: - Life

    func start() {
        monitor.onChange = { [weak self] in self?.barMayHaveChanged() }
        monitor.start()
        drags.onDrop = { [weak self] in await self?.adoptBarOrder() }
        drags.start()
        refreshAccess()
        heart = Task { [weak self] in
            while !Task.isCancelled, let self {
                await beat()
                try? await Task.sleep(for: isFullyAllowed ? Self.pulse : Self.pulseWhileWaiting, tolerance: .seconds(1))
            }
        }
    }

    /// Puts every icon back before MacBar goes away.
    func stop() {
        heart?.cancel()
        monitor.stop()
        drags.stop()
        tidy.reset()
    }

    /// macOS sends no event when a permission is granted, or when an app adds an icon while running.
    private func beat() async {
        refreshAccess()
        // Needs only the switch file, so it doesn't wait for the other permissions.
        if hasSwitchFile, !hasRecovered { putBackLeftovers() }
        guard isFullyAllowed else { return pauseWithoutAccess() }
        guard isSettled else { return await begin() }
        if settings.isManaging, !tidy.isOn, Date.now >= retry?.date ?? .distantPast { return tidy.setTidy(true) }
        let before = Landmarks(snapshot)
        if Landmarks(await refresh()) != before { tidy.barDidChange() }
    }

    /// Icons that are out could be neither seen nor opened, so back they go.
    private func pauseWithoutAccess() {
        guard isSettled else { return }
        isSettled = false
        hasRecovered = false
        tidy.reset()
        (stubborn, squeezedOut) = ([], [])
    }

    private func begin() async {
        guard !isStarting else { return }
        isStarting = true
        // The first time, icons are sorted by what the user sees now. The clock would push some of them out of sight.
        let isFirstTime = settings.arrangement.isEmpty
        if isFirstTime { setClockVisible(false) }
        defer {
            isStarting = false
            if isFirstTime { setClockVisible(true) }
        }
        // At login icons keep arriving for a while.
        var gate = StabilityGate()
        for _ in 0..<Self.maxStartupReads {
            if gate.isStable(after: await refresh()) { break }
            try? await Task.sleep(for: Self.startupPause)
        }
        guard !snapshot.items.isEmpty else { return }
        isSettled = true
        await refresh()
        if settings.isManaging { tidy.setTidy(true) }
    }

    /// After a crash some icons are still out. Back they go first, so every one of them is seen.
    private func putBackLeftovers() {
        // Once managing has begun, icons that are out are out on purpose.
        guard !tidy.isOn, !switches.turnedOff.isEmpty else { return hasRecovered = true }
        do {
            _ = try switches.keepOut([])
            hasRecovered = true
        } catch {
            problem = "上次收起的图标没有全部放回，可以在“系统设置 › 菜单栏”里打开。"
        }
    }

    private func barMayHaveChanged() {
        guard isSettled else { return }
        if tidy.isOn { tidy.barDidChange() } else { Task { await refresh() } }
    }

    // MARK: - Permissions

    func refreshAccess() {
        set(\.hasAccessibility, to: AccessibilityPermission.isGranted)
        set(\.hasLayoutFile, to: layoutFile.isOpen)
        set(\.hasSwitchFile, to: switchFile.isOpen)
    }

    /// Observers are told of every assignment, even of the same value.
    private func set(_ access: ReferenceWritableKeyPath<BarManager, Bool>, to value: Bool) {
        if self[keyPath: access] != value { self[keyPath: access] = value }
    }

    func grantAccessibility() {
        AccessibilityPermission.request()
        AccessibilityPermission.openSystemSettings()
    }

    func pickLayoutFile() async {
        if await !layoutFile.askUser() { problem = "没有选中“\(LayoutFile.name)”，图标顺序暂时不能保存。" } else { problem = nil }
        refreshAccess()
    }

    func pickSwitchFile() async {
        let message = "请选中“\(SwitchFile.name)”。MacBar 用它收起图标，只会访问这一个文件。"
        switch await switchFile.askUser(message: message, prompt: "允许") {
        case .granted: problem = nil
        case .wrongFile, .cancelled: problem = "没有选中“\(SwitchFile.name)”，暂时不能收起图标。"
        }
        refreshAccess()
    }

    // MARK: - Managing

    func setManaging(_ isManaging: Bool) {
        settings.isManaging = isManaging
        problem = nil
        retry = nil
        attempts = OrderAttempts()
        guard isManaging else {
            tidy.reset()
            (stubborn, squeezedOut) = ([], [])
            return
        }
        isOrderEdited = true
        if isSettled { tidy.setTidy(true) }
    }

    /// Stops managing and puts the bar back the way it was before MacBar.
    func restoreEverything() {
        // Says so in `problem` when some icons can't be put back.
        setManaging(false)
        guard let original = settings.originalPositions else { return }
        guard layoutFile.isOpen, let current = layoutFile.positions(),
              layoutFile.write(current.merging(original) { $1 }) else {
            problem = [problem, "没能恢复原来的图标顺序。"].compactMap(\.self).joined()
            return
        }
        settings.originalPositions = nil
    }

    func canMove(_ id: String, to tier: Tier) -> Bool {
        settings.arrangement.tier(of: id) != nil && (tier == .pinned || Self.canHide(id))
    }

    private static func canHide(_ id: String) -> Bool { id != clockID && !id.hasPrefix("com.apple.") }

    func move(_ id: String, to tier: Tier, before target: String? = nil) {
        guard canMove(id, to: tier) else { return }
        edit(settings.arrangement.moving(id, to: tier, before: target))
    }

    func step(_ id: String, by step: Int) { edit(settings.arrangement.stepping(id, by: step)) }

    private func edit(_ arrangement: Arrangement) {
        guard arrangement != settings.arrangement else { return }
        settings.arrangement = arrangement
        isOrderEdited = true
        attempts = OrderAttempts()
        if tidy.isOn { tidy.barDidChange() }
    }

    // MARK: - Reading the bar

    @discardableResult
    private func refresh() async -> BarSnapshot {
        let ticket = ledger.begin()
        let bar = await reader.read()
        guard ledger.accept(ticket) else { return snapshot }
        if bar != snapshot { snapshot = bar }
        if isSettled, !isLending { welcome(bar) }
        return bar
    }

    private func welcome(_ bar: BarSnapshot) {
        guard !bar.items.isEmpty else { return }
        let folded = Self.ids(of: bar.items.filter { $0.placement == .tucked })
        let arrivals = folded.map { Arrival(id: $0, canHide: Self.canHide($0), isVisible: false) }
            + visibleIDs(in: bar, withClock: true).map { Arrival(id: $0, canHide: Self.canHide($0), isVisible: true) }
        let next = settings.arrangement.welcoming(arrivals)
        if next != settings.arrangement { settings.arrangement = next }
    }

    static func id(of item: BarItem) -> String { item.ownerID ?? item.id }
    private static func ids(of items: [BarItem]) -> [String] { items.filter { !$0.isFixedInPlace }.map(id) }

    /// Left to right.
    private func visibleIDs(in bar: BarSnapshot, withClock isClockCertain: Bool = false) -> [String] {
        let icons = bar.items.filter { $0.placement == .visible && !$0.isFixedInPlace }.map { (id: Self.id(of: $0), x: $0.frame.minX) }
        let clock = bar.ownFrame.map { (id: Self.clockID, x: $0.minX) } ?? (isClockCertain ? (id: Self.clockID, x: .infinity) : nil)
        return (icons + [clock].compactMap(\.self)).sorted { $0.x < $1.x }.map(\.id)
    }

    // MARK: - Hiding

    private func wireTidy() {
        tidy.readBar = { [weak self] in await self?.refresh() ?? .empty }
        tidy.shown = { [settings] in settings.arrangement.pinned }
        tidy.willHide = { [reader] in reader.setHiddenOwners($0) }
        tidy.didSettle = { [weak self] in self?.didSettle($0) }
        tidy.didFail = { [weak self] in self?.didFail($0) }
        tidy.couldNotPutBack = { [weak self] _ in self?.problem = "部分图标没能放回，可以在“系统设置 › 菜单栏”里打开。" }
        tidy.wereTurnedOn = { [weak self] owners in
            // Turned on by hand in System Settings, so that is where the user wants them.
            guard let self else { return }
            settings.arrangement = owners.sorted().reduce(settings.arrangement) { $0.moving($1, to: .pinned, before: $0.pinned.first) }
            let names = owners.sorted().map { "“\(IconInfo(id: $0, in: self.snapshot).name)”" }.joined(separator: "、")
            problem = "\(names)的菜单栏开关被重新打开了，已移到“常驻”。"
        }
    }

    private func didFail(_ failure: SwitchFailure) {
        let count = (retry?.count ?? 0) + 1
        let pause = min(Self.firstRetryPause * pow(2, Double(count - 1)), Self.maxRetryPause)
        retry = (count, .now.addingTimeInterval(pause))
        problem = switch failure {
        case .noAccess: "收起图标需要重新授权“\(SwitchFile.name)”。"
        case .unreadable: "读不懂 macOS 的菜单栏设置，暂时不能收起图标。MacBar 会稍后重试。"
        case .notSaved: "macOS 没有接受更改，暂时不能收起图标。MacBar 会稍后重试。"
        case .notBackedUp: "没能备份系统设置，所以没有收起图标。MacBar 会稍后重试。"
        }
    }

    private func didSettle(_ bar: BarSnapshot) {
        if retry != nil { (retry, problem) = (nil, nil) }
        let present = Set(Self.ids(of: bar.items))
        let away = settings.arrangement.more + settings.arrangement.hidden
        let staying = Set(away.filter { present.contains($0) && !tidy.isSwitchedOff($0) })
        if staying != stubborn { stubborn = staying }
        followOrder(in: bar)
    }

    // MARK: - Order

    private func followOrder(in bar: BarSnapshot) {
        // With macOS's own « open, icons stand on both sides of the notch and say nothing about the order.
        guard settings.isManaging, hasLayoutFile, !bar.isOverflowOpen, !drags.isDragging, !isLending else { return }
        let folded = Self.ids(of: bar.items.filter { $0.placement == .tucked && !tidy.isSwitchedOff(Self.id(of: $0)) })
            + (bar.ownFrame == nil ? [Self.clockID] : [])
        let plan = BarPlan(folded: folded, visible: visibleIDs(in: bar), arrangement: settings.arrangement)
        if plan.squeezedOut != squeezedOut { squeezedOut = plan.squeezedOut }
        if plan.isFollowed { attempts.didSucceed() }
        guard isOrderEdited || !plan.isFollowed, attempts.allow(plan) else { return }
        write(plan.order)
    }

    private func write(_ order: [String]) {
        guard let positions = layoutFile.positions() else {
            problem = "这个版本的 macOS 改了图标顺序的保存格式，MacBar 不会再改动顺序。"
            return
        }
        isOrderEdited = false
        guard let next = OrderTable(positions).adding(owner: Self.clockID, autosaveName: ClockItem.autosaveName).arranged(order.map(names)) else { return }
        guard let copy = try? PropertyListEncoder().encode(positions), backups.ensure("order", of: copy) else {
            problem = "没能备份系统设置，MacBar 没有改动图标顺序。"
            return
        }
        if settings.originalPositions == nil { settings.originalPositions = positions }
        guard layoutFile.write(next) else {
            problem = "macOS 没有接受新的图标顺序。"
            return
        }
        monitor.barMayHaveChanged()
    }

    /// The names macOS may file this icon under: its bundle id, or for some apps the name of the program.
    private func names(of id: String) -> [String] {
        let pid = id == Self.clockID ? getpid() : snapshot.items.first { Self.id(of: $0) == id }?.pid
        let program = pid.flatMap(NSRunningApplication.init(processIdentifier:))?.executableURL?.lastPathComponent
        return [id, program].compactMap(\.self)
    }

    /// An order made by ⌘-dragging in the bar itself becomes the saved one.
    private func adoptBarOrder() async {
        let bar = await refresh()
        guard !Task.isCancelled, settings.isManaging, isSettled, !bar.isOverflowOpen else { return }
        settings.arrangement = settings.arrangement.adopting(barOrder: visibleIDs(in: bar))
        attempts = OrderAttempts()
    }

    /// How much too wide the pinned icons are. Nil when macOS doesn't tell the width of one that is folded.
    var excessWidth: CGFloat? {
        let widths = squeezedOut.map { id in
            id == Self.clockID ? ClockItem.width : snapshot.items.filter { Self.id(of: $0) == id }.reduce(0) { $0 + $1.frame.width }
        }
        guard !widths.isEmpty, widths.allSatisfy({ $0 > 0 }), let area = NSScreen.screens.first?.auxiliaryTopRightArea,
              let leftmost = snapshot.items.filter({ $0.placement == .visible }).map(\.frame.minX).min() else { return nil }
        let excess = widths.reduce(0, +) - max(0, leftmost - area.minX)
        return excess > 0 ? excess : nil
    }

    // MARK: - Opening an icon

    /// The icons the panel offers: everything in "more", and pinned icons that found no room.
    var panelItems: [BarItem] {
        (squeezedOut + settings.arrangement.more).flatMap { id in snapshot.items.filter { Self.id(of: $0) == id } }
    }

    func open(_ item: BarItem) async {
        // One at a time: an icon on loan must be back before the next.
        guard !isLending else { return }
        var result = await opener.open(item)
        if result == .needsShowing, let owner = item.ownerID {
            isLending = true
            _ = await tidy.lend(
                owner, isBack: { bar in bar.items.contains { $0.id == item.id && $0.placement == .visible } }
            ) { result = await opener.open(item) }
            isLending = false
        }
        problem = switch result {
        case .opened: nil
        case .gone, .needsShowing: "“\(item.name)”没有回应，可能已经退出。"
        case .notPermitted: "打开图标需要辅助功能权限。"
        }
    }

    func refreshNow() { Task { await refresh() } }
}

/// What makes one bar different from another, leaving out widths that change with every number shown.
private struct Landmarks: Equatable {
    let visible: [String]
    let tucked: Set<String>

    init(_ bar: BarSnapshot) {
        visible = bar.items.filter { $0.placement == .visible }.sorted { $0.frame.minX < $1.frame.minX }.map(\.id)
        tucked = Set(bar.items.filter { $0.placement == .tucked }.map(\.id))
    }
}
