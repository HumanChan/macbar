// A menu bar with a switch per app, behaving the way macOS 27.3 was measured to.
import CheeksModel
import CheeksSwitches
import CoreGraphics
@testable import CheeksTidy

@MainActor
final class FakeBar: IconSwitching {
    struct Icon { var id: String; var owner: String?; var width: CGFloat = 30 }

    /// Left to right, whether shown or not: macOS remembers where a hidden icon stood.
    var icons: [Icon]
    var off: Set<String> = []
    /// Reads that still show an icon after it was switched off.
    var lag = 2
    /// Icons that don't fit, counted from the left, sit behind the chevron.
    var folded = 0
    var isOverflowOpen = false
    var isBlank = false
    var withoutSwitch: Set<String> = []
    var turnedOnByUser: Set<String> = []
    /// Their switch is linked to another copy of the app.
    var deaf: Set<String> = []
    /// Those that stay deaf whatever is written.
    var hopeless: Set<String> = []
    private(set) var links = 0
    var failure: SwitchFailure?
    var failuresLeft = Int.max
    private(set) var calls: [Set<String>] = []
    private(set) var known: Set<String> = []
    private var readsSinceSwitch = 99
    private var leaving: Set<String> = []

    init(_ ids: String...) {
        icons = ids.map { id in Icon(id: id, owner: id.hasPrefix("sys") || id == "own" ? nil : String(id.prefix { $0 != "#" })) }
    }

    func keepOut(_ owners: Set<String>, sparing spared: Set<String>) throws(SwitchFailure) -> StillIn {
        if let failure, failuresLeft > 0 {
            failuresLeft -= 1
            throw failure
        }
        calls.append(owners)
        let staying = withoutSwitch.union(spared)
        let next = owners.subtracting(staying).subtracting(turnedOnByUser)
        leaving = next.subtracting(off)
        off = next
        readsSinceSwitch = 0
        return StillIn(unswitchable: owners.intersection(staying), wantedByUser: owners.intersection(turnedOnByUser))
    }

    func link(_ owners: Set<String>) -> Bool {
        links += 1
        let curable = owners.intersection(deaf).subtracting(hopeless)
        deaf.subtract(curable)
        return !curable.isEmpty
    }

    func willHide(_ owners: Set<String>) { known = owners }

    func read() -> BarSnapshot {
        if isBlank { return .empty }
        readsSinceSwitch += 1
        let isListed = { (icon: Icon) in
            guard let owner = icon.owner, self.off.contains(owner), !self.deaf.contains(owner) else { return true }
            return self.leaving.contains(owner) && self.readsSinceSwitch <= self.lag
        }
        let listed = icons.filter(isListed)
        let away = icons.filter { icon in !isListed(icon) && icon.owner.map(known.contains) ?? false }
        var x: CGFloat = 1000, own: CGRect?, items: [BarItem] = []
        let shown = listed.dropFirst(folded)
        for icon in shown {
            let frame = CGRect(x: x, y: 0, width: icon.width, height: 33)
            if icon.id == "own" { own = frame } else { items.append(item(icon, frame, .visible)) }
            x += icon.width
        }
        let chevron = folded > 0 ? CGRect(x: 980, y: 0, width: 18, height: 30) : nil
        let behind = listed.prefix(folded).enumerated().map { index, icon in
            let left = isOverflowOpen ? 980 - CGFloat(folded - index) * icon.width : 997 - icon.width
            return item(icon, CGRect(x: left, y: 0, width: icon.width, height: 33), .tucked)
        }
        return BarSnapshot(
            items: away.map { item($0, CGRect(x: -30, y: 0, width: 30, height: 33), .tucked) } + behind + items,
            ownFrame: own, overflowFrame: chevron, leadingLimit: 0, isOverflowOpen: isOverflowOpen)
    }

    var shown: [String] { icons.filter { icon in !(icon.owner.map(off.contains) ?? false) && icon.id != "own" }.map(\.id) }

    /// What a ⌘-drag does: the icon lands directly beside the one it is dropped on.
    func drop(_ frame: CGRect, _ target: DropTarget) -> String? {
        let bar = read()
        let (there, offset) = switch target {
        case .rightOf(let frame): (frame, 1)
        case .leftOf(let frame): (frame, 0)
        }
        guard let moved = bar.items.first(where: { $0.frame == frame })?.id,
              let neighbour = bar.items.first(where: { $0.frame == there })?.id else { return nil }
        let icon = icons.remove(at: icons.firstIndex { $0.id == moved }!)
        icons.insert(icon, at: icons.firstIndex { $0.id == neighbour }! + offset)
        return moved
    }

    private func item(_ icon: Icon, _ frame: CGRect, _ placement: BarItem.Placement) -> BarItem {
        BarItem(id: icon.id, name: icon.id, bundleID: nil, ownerID: icon.owner, bundleURL: nil, pid: 1,
                kind: icon.owner == nil ? .system(symbol: "wifi") : .app, frame: frame, placement: placement)
    }
}

@MainActor
final class FakeMover: IconMover {
    enum Behaviour { case works, misses, hangs }
    let bar: FakeBar
    var behaviour = Behaviour.works
    private(set) var moves = 0
    init(_ bar: FakeBar) { self.bar = bar }
    var isDragging: Bool { false }
    func finishNow() {}

    func move(_ icon: CGRect, to target: DropTarget) async -> MoveOutcome {
        moves += 1
        switch behaviour {
        case .works: _ = bar.drop(icon, target)
        case .misses: break
        case .hangs: try? await Task.sleep(for: .seconds(60))
        }
        return .dropped
    }
}

@MainActor
final class Rig {
    let bar: FakeBar
    let mover: FakeMover
    let controller: TidyController
    var wanted: [String]
    var isUserBusy = false
    var failures: [SwitchFailure] = []
    var outcomes: [ArrangeOutcome] = []
    var settled = 0

    init(_ bar: FakeBar, shows wanted: [String]) {
        self.bar = bar
        self.wanted = wanted
        let mover = FakeMover(bar)
        self.mover = mover
        var isBusy: () -> Bool = { false }
        let arranger = BarArranger(
            mover: mover, isUserBusy: { isBusy() },
            timing: .init(busyPoll: .milliseconds(1), busyLimit: .milliseconds(30), unfoldLimit: .milliseconds(200)))
        controller = TidyController(
            switches: bar, arranger: arranger,
            timing: .init(pollInterval: .milliseconds(1), settleLimit: .milliseconds(200), debounce: .milliseconds(2), retryPause: .milliseconds(2), resetRetryPause: 0.001))
        isBusy = { [weak self] in self?.isUserBusy ?? false }
        controller.readBar = { bar.read() }
        controller.willHide = { bar.willHide($0) }
        controller.setOverflowOpen = { bar.isOverflowOpen = $0 }
        controller.shown = { [weak self] in self?.wanted ?? [] }
        controller.didFail = { [weak self] in self?.failures.append($0) }
        controller.didSettle = { [weak self] _ in self?.settled += 1 }
        controller.didArrange = { [weak self] outcome, _ in self?.outcomes.append(outcome) }
    }

    func wait(until isDone: () -> Bool) async {
        for _ in 0..<1500 where !isDone() { try? await Task.sleep(for: .milliseconds(2)) }
    }

    func tidy() async {
        let before = settled
        controller.setTidy(true)
        await wait { self.settled > before || !self.failures.isEmpty }
    }

    @discardableResult
    func arrange(_ shown: [String], folds: Bool = true) async -> ArrangeOutcome? {
        let before = outcomes.count
        if folds { wanted = shown }
        controller.arrange(BarOrder(shown: shown, foldsTheRest: folds))
        await wait { self.outcomes.count > before }
        return outcomes.count > before ? outcomes.last : nil
    }
}
