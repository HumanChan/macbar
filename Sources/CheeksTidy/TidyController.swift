// Keeps every icon the user didn't choose out of the menu bar, by way of the switches in System Settings.
// Nothing else changes: an icon that comes back stands where it stood. Only putting icons in a new order takes the mouse.
import Foundation
import CheeksModel
import CheeksSwitches

@MainActor
public final class TidyController {
    struct Timing {
        var pollInterval: Duration = .milliseconds(150)
        /// An icon takes 0.8 s to leave the bar, and is back within 0.1 s.
        var settleLimit: Duration = .milliseconds(2500)
        var debounce: Duration = .milliseconds(250)
        var retryPause: Duration = .milliseconds(600)
        /// Blocks, because the app may be quitting.
        var resetRetryPause: TimeInterval = 0.1
    }

    /// Re-reads the bar; supplied by the app.
    public var readBar: () async -> BarSnapshot = { .empty }
    /// The icons the user wants in the bar; supplied by the app.
    public var shown: () -> [String] = { [] }
    /// Called before icons leave the bar or come back, with everyone whose icons are then out.
    public var willHide: (Set<String>) -> Void = { _ in }
    /// Opens or closes macOS's own overflow; supplied by the app.
    public var setOverflowOpen: (Bool) -> Void = { _ in }
    /// Tidying is off again, because the switches can't be used.
    public var didFail: (SwitchFailure) -> Void = { _ in }
    /// Switching off left some icons out of the bar.
    public var couldNotPutBack: (SwitchFailure) -> Void = { _ in }
    /// The user turned these owners back on in System Settings, so their icons belong in the bar from now on.
    public var wereTurnedOn: (Set<String>) -> Void = { _ in }
    /// Called when an order has been followed or given up.
    public var didArrange: (ArrangeOutcome, BarOrder) -> Void = { _, _ in }
    /// Called with the bar each time everything that should be out is.
    public var didSettle: (BarSnapshot) -> Void = { _ in }

    public private(set) var isOn = false
    public var isArranging: Bool { order != nil }
    /// The mouse is ours for a moment. Clicks seen now are not the user's.
    public var isDragging: Bool { arranger.isDragging }

    private let switches: any IconSwitching
    private let arranger: BarArranger
    private let timing: Timing

    private var order: BarOrder?
    /// Whose icons are out. Includes apps that have quit since: their icons stay out when they come back.
    private(set) var hidden: Set<String> = []
    /// Whose icons have to be in the bar, even if someone to be hidden shares their switch.
    private var spared: Set<String> = []
    /// Switched off, yet still in the bar after all the time in the world. No use waiting for these.
    private var stuck: Set<String> = []
    /// Shown for a moment so one of their icons can be pressed.
    private var lent: Set<String> = []
    private var run: Task<Void, Never>?
    private var pendingChange: Task<Void, Never>?
    private var changedDuringRun = false

    private static let maxPasses = 4
    private static let resetTries = 3

    public convenience init(switches: any IconSwitching) {
        self.init(switches: switches, arranger: BarArranger(mover: DragMover(), isUserBusy: { UserActivity.isBusy }))
    }

    init(switches: any IconSwitching, arranger: BarArranger, timing: Timing = Timing()) {
        self.switches = switches
        self.arranger = arranger
        self.timing = timing
    }

    /// Whether this owner's switch is off, whatever the bar shows.
    public func isSwitchedOff(_ ownerID: String) -> Bool { hidden.contains(ownerID) }

    // MARK: - Requests

    public func setTidy(_ isTidy: Bool) {
        guard isTidy else { return reset() }
        guard !isOn else { return }
        isOn = true
        if !isArranging { startRun() }
    }

    /// Call after any change in the bar (app launched or quit, display changed, woke from sleep).
    public func barDidChange() {
        guard isOn, !isArranging else { return }
        pendingChange?.cancel()
        pendingChange = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: timing.debounce)
            guard !Task.isCancelled else { return }
            // A run in progress keeps reading fresh bars, so it isn't restarted: frequent changes would starve it.
            if run == nil { startRun() } else { changedDuringRun = true }
        }
    }

    /// Makes the bar show exactly this. Called again while one is being followed, the newer order takes over.
    /// An order that puts the rest away switches tidying on.
    public func arrange(_ newOrder: BarOrder) {
        let isFollowing = isArranging
        order = newOrder
        guard !isFollowing else { return }
        run?.cancel()
        pendingChange?.cancel()
        run = Task { [weak self] in
            guard let self else { return }
            var outcome = ArrangeOutcome.done
            var followed = newOrder
            repeat {
                followed = order ?? newOrder
                outcome = await follow(followed)
                // Cancelled means reset() has already reported it.
                guard !Task.isCancelled else { return }
            } while order != followed
            order = nil
            run = nil
            didArrange(outcome, followed)
            if isOn { startRun() }
        }
    }

    /// Puts everything back at once, synchronously. Called on quit.
    public func reset() {
        run?.cancel()
        run = nil
        pendingChange?.cancel()
        pendingChange = nil
        changedDuringRun = false
        // The app may be about to exit, so a drag can't be left for its task to end.
        arranger.finishNow(on: arrangerBar)
        isOn = false
        lent = []
        spared = []
        putEverythingBack(tries: Self.resetTries)
        if let order {
            self.order = nil
            didArrange(.cancelled, order)
        }
    }

    private func putEverythingBack(tries: Int) {
        do throws(SwitchFailure) {
            try keepOut([])
        } catch {
            guard error == .notSaved, tries > 1 else { return couldNotPutBack(error) }
            Thread.sleep(forTimeInterval: timing.resetRetryPause)
            putEverythingBack(tries: tries - 1)
        }
    }

    /// Shows the icons of one owner while `body` runs, for an icon that can't be pressed until macOS draws it.
    /// - Returns: whether the icon came back.
    public func lend(_ ownerID: String, isBack: (BarSnapshot) -> Bool, while body: () async -> Void) async -> Bool {
        let before = hidden
        guard before.contains(ownerID) else { return false }
        lent.insert(ownerID)
        do throws(SwitchFailure) {
            try keepOut(before)
        } catch {
            lent.remove(ownerID)
            return false
        }
        let deadline = ContinuousClock.now + timing.settleLimit
        var hasReturned = await isBack(readBar())
        while !hasReturned, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
            hasReturned = await isBack(readBar())
        }
        if hasReturned { await body() }
        lent.remove(ownerID)
        // The bar may have been rearranged, or tidying switched off, meanwhile.
        if isOn, !isArranging { startRun() }
        return hasReturned
    }

    // MARK: - Tidying

    private func startRun() {
        run?.cancel()
        changedDuringRun = false
        run = Task { [weak self] in
            await self?.tidyUntilSettled()
            // Cancelled means a newer request already owns `run`.
            guard !Task.isCancelled, let self else { return }
            run = nil
            if changedDuringRun { barDidChange() }
        }
    }

    private func tidyUntilSettled() async {
        for pass in 1...Self.maxPasses {
            guard let bar = await settledBar(), !Task.isCancelled else { return }
            // No bar at all (full screen, asleep, MenuBarAgent restarting): the next barDidChange tries again.
            guard bar.ownFrame != nil || !bar.items.isEmpty else { return }
            let before = hidden
            if let failure = await putAway(from: bar, for: BarOrder(shown: shown(), foldsTheRest: true)) {
                guard !Task.isCancelled else { return }
                isOn = false
                didFail(failure)
                return
            }
            if hidden == before || pass == Self.maxPasses {
                guard let settled = await settledBar(), !Task.isCancelled else { return }
                if !stuck.isEmpty, pass < Self.maxPasses, switches.link(stuck) {
                    stuck = []
                    continue
                }
                didSettle(settled)
                return
            }
        }
    }

    /// - Returns: why nothing could be changed.
    private func putAway(from bar: BarSnapshot, for order: BarOrder) async -> SwitchFailure? {
        let present = Set(bar.items.compactMap(\.ownerID)).union(hidden)
        spared = present.filter(order.shows)
        let owners = present.subtracting(spared)
        do throws(SwitchFailure) {
            try keepOut(owners)
            return nil
        } catch {
            guard error == .notSaved else { return error }
        }
        // Control Center was saving its own change at the same moment.
        try? await Task.sleep(for: timing.retryPause)
        guard !Task.isCancelled else { return nil }
        do throws(SwitchFailure) {
            try keepOut(owners)
            return nil
        } catch {
            return error
        }
    }

    private func keepOut(_ owners: Set<String>) throws(SwitchFailure) {
        let before = hidden
        let wanted = owners.subtracting(lent)
        willHide(wanted.union(before))
        do throws(SwitchFailure) {
            let stillIn = try switches.keepOut(wanted, sparing: spared.union(lent))
            hidden = wanted.subtracting(stillIn.unswitchable).subtracting(stillIn.wantedByUser)
            willHide(hidden)
            if !stillIn.wantedByUser.isEmpty { wereTurnedOn(stillIn.wantedByUser) }
        } catch {
            willHide(before)
            throw error
        }
    }

    // MARK: - Following an order

    private func follow(_ order: BarOrder) async -> ArrangeOutcome {
        guard let bar = await settledBar() else { return .failed(nil) }
        if order.foldsTheRest {
            isOn = true
            if let failure = await putAway(from: bar, for: order) {
                isOn = false
                return .blocked(failure)
            }
            guard await settledBar(with: Set(bar.items.map(\.id)).intersection(order.shown)) != nil else { return .failed(nil) }
        }
        return await arranger.arrange({ self.order?.shown ?? order.shown }, on: arrangerBar)
    }

    private var arrangerBar: BarArranger.Bar {
        .init(
            read: { [weak self] in await self?.settledBar() },
            setOverflowOpen: { [weak self] in self?.setOverflowOpen($0) }
        )
    }

    // MARK: - Reading

    /// Reads until two bars in a row agree, everything hidden has left and everything `expected` is there.
    /// After a while it makes do with the last one. Nil only when cancelled.
    private func settledBar(with expected: Set<String> = []) async -> BarSnapshot? {
        let deadline = ContinuousClock.now + timing.settleLimit
        var previous = await readBar()
        while !Task.isCancelled {
            try? await Task.sleep(for: timing.pollInterval)
            guard !Task.isCancelled else { return nil }
            let bar = await readBar()
            // Switched off while reading: whoever called must not act on this.
            guard !Task.isCancelled else { return nil }
            let remaining = hidden.intersection(bar.items.filter { $0.placement == .visible }.compactMap(\.ownerID))
            stuck.formIntersection(remaining)
            let isFollowed = remaining == stuck && expected.isSubset(of: bar.items.map(\.id))
            if isFollowed, Landmarks(bar) == Landmarks(previous) { return bar }
            if ContinuousClock.now >= deadline {
                stuck = remaining
                return bar
            }
            previous = bar
        }
        return nil
    }
}

/// What has to hold still before anyone measures: who is in the bar, and where.
private struct Landmarks: Equatable {
    let own: CGRect?
    let visible: [String: CGRect]

    init(_ bar: BarSnapshot) {
        own = bar.ownFrame?.integral
        visible = Dictionary(bar.items.filter { $0.placement == .visible }.map { ($0.id, $0.frame.integral) }) { first, _ in first }
    }
}
