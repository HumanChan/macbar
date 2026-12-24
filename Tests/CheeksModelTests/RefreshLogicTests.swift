import CoreGraphics
import Testing
@testable import CheeksModel

struct ReadLedgerTests {
    /// Starts `count` reads at once, then lets them finish in the given order. Returns which ones landed.
    private func landings(of count: Int, finishing order: [Int]) -> [Bool] {
        var ledger = ReadLedger()
        let tickets = (0..<count).map { _ in ledger.begin() }
        return order.map { ledger.accept(tickets[$0]) }
    }

    @Test func readsInOrderAllLand() {
        #expect(landings(of: 3, finishing: [0, 1, 2]) == [true, true, true])
    }

    @Test func staleReadNeverOverwritesNewer() {
        #expect(landings(of: 3, finishing: [1, 0, 2]) == [true, false, true])
    }

    @Test func ticketCountsOnce() {
        #expect(landings(of: 1, finishing: [0, 0]) == [true, false])
    }

    @Test func unknownTicketIsRefused() {
        var ledger = ReadLedger()
        let landed = ledger.accept(1)
        #expect(!landed)
    }
}

struct HeartbeatTests {
    @Test func silentAtRest() {
        #expect(Heartbeat.needed(isPermitted: true, isAskingForPermission: true, isTidy: false) == nil)
        #expect(Heartbeat.needed(isPermitted: false, isAskingForPermission: false, isTidy: true) == nil)
    }

    @Test func beatsOnlyForAReason() {
        #expect(Heartbeat.needed(isPermitted: false, isAskingForPermission: true, isTidy: true) == .permission)
        #expect(Heartbeat.needed(isPermitted: true, isAskingForPermission: false, isTidy: true) == .tidy)
    }
}

struct StabilityGateTests {
    private func snapshot(own: CGRect?, limit: CGFloat = 0) -> BarSnapshot {
        BarSnapshot(items: [], ownFrame: own, overflowFrame: nil, leadingLimit: limit)
    }

    private func verdicts(_ snapshots: [BarSnapshot]) -> [Bool] {
        var gate = StabilityGate()
        return snapshots.map { gate.isStable(after: $0) }
    }

    @Test func needsTwoMatchingReads() {
        let own = CGRect(x: 1, y: 0, width: 44, height: 33)
        let reads = [snapshot(own: own), snapshot(own: own, limit: 5), snapshot(own: own, limit: 5)]
        #expect(verdicts(reads) == [false, false, true])
    }

    @Test func neverStableBeforeOwnIconAppears() {
        #expect(verdicts([.empty, .empty]) == [false, false])
    }
}

@Suite struct BarRoomTests {
    /// A bar measured beside a notch: its edge at 848, two pills, battery, Wi-Fi, control centre and clock.
    private func bar(appWidths: [CGFloat]) -> BarSnapshot {
        func item(_ id: String, _ x: CGFloat, _ width: CGFloat, _ kind: BarItem.Kind) -> BarItem {
            BarItem(id: id, name: id, bundleID: nil, bundleURL: nil, pid: 1, kind: kind,
                    frame: CGRect(x: x, y: 0, width: width, height: 33), placement: kind == .app ? .tucked : .visible)
        }
        let system = [("b", 1164, 26), ("w", 1206, 22), ("cc", 1322, 26), ("clock", 1364, 127)]
            .map { item($0.0, CGFloat($0.1), CGFloat($0.2), .system(symbol: "wifi")) }
        let apps = appWidths.enumerated().map { item("a\($0)", 0, $1, .app) }
        return BarSnapshot(items: apps + system, ownFrame: nil, overflowFrame: nil, leadingLimit: 1016, closestLimit: 994)
    }

    @Test func fourAppsFitBesideTheSystemIconsAndSixDoNot() {
        let system = ["b", "w", "cc", "clock"]
        #expect(bar(appWidths: [34, 34, 32, 38]).hasRoom(for: ["a0", "a1", "a2", "a3"] + system))
        let six = bar(appWidths: [34, 34, 32, 38, 34, 34])
        #expect(!six.hasRoom(for: ["a0", "a1", "a2", "a3", "a4", "a5"] + system))
        #expect(six.hasRoom(for: ["a4"] + system))
    }

    private func item(_ id: String, _ x: CGFloat, owner: String?) -> BarItem {
        BarItem(id: id, name: id, bundleID: nil, ownerID: owner, bundleURL: nil, pid: 1, kind: .app,
                frame: CGRect(x: x, y: 0, width: 30, height: 33), placement: .visible)
    }

    private var small: BarSnapshot {
        BarSnapshot(items: [item("new", 0, owner: "new"), item("a", 100, owner: "a"), item("b", 130, owner: "b"), item("sys", 160, owner: nil)],
                    ownFrame: CGRect(x: 60, y: 0, width: 40, height: 33), overflowFrame: nil, leadingLimit: 0)
    }

    @Test func remembersTheOrderOfWhatIsMeantToBeThere() {
        #expect(small.rememberedBar(after: ["b", "gone", "a"]) == ["a", "b", "gone", "sys"])
        #expect(small.rememberedBar(after: ["gone", "a"]) == ["gone", "a", "sys"])
    }

    @Test func aNewOrderKeepsPlacesOfAppsNotRunning() {
        #expect(small.placingAbsent(from: ["a", "gone", "b"], among: ["b", "a"]) == ["b", "a", "gone"])
    }

    @Test func theFirstTimeKeepsWhatIsBesideCheeks() { #expect(small.barBesideCheeks == ["a", "b", "sys"]) }

    @Test func anOwnerIsShownByAnyOfItsIcons() {
        let order = BarOrder(shown: ["x#menu", "/opt/tool@2", "y"], foldsTheRest: true)
        #expect(order.shows("x") && order.shows("/opt/tool") && order.shows("y"))
        #expect(!order.shows("x2") && !order.shows("z"))
    }
}
