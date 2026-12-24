import Foundation
import Testing
@testable import MacBarCore

@Suite struct ArrangementTests {
    private let sample = Arrangement(pinned: ["a", "b", "c"], more: ["m"], hidden: ["h"])

    @Test func firstLaunchKeepsWhatIsVisible() {
        let first = Arrangement().welcoming([
            Arrival(id: "folded", canHide: true, isVisible: false),
            Arrival(id: "a", canHide: true, isVisible: true),
            Arrival(id: "wifi", canHide: false, isVisible: true),
        ])
        #expect(first == Arrangement(pinned: ["a", "wifi"], more: ["folded"], hidden: []))
    }

    @Test func laterArrivalsGoToMore() {
        let next = sample.welcoming([Arrival(id: "new", canHide: true, isVisible: true), Arrival(id: "a", canHide: true, isVisible: true)])
        #expect(next.more == ["m", "new"])
        #expect(next.pinned == ["a", "b", "c"])
    }

    @Test func whatCannotHideIsPinnedOnTheLeft() {
        #expect(sample.welcoming([Arrival(id: "focus", canHide: false, isVisible: true)]).pinned == ["focus", "a", "b", "c"])
    }

    @Test func anIconListedTwiceArrivesOnce() {
        let twin = Arrival(id: "new", canHide: true, isVisible: true)
        #expect(sample.welcoming([twin, twin]).more == ["m", "new"])
    }

    @Test func movingBetweenTiers() {
        let moved = sample.moving("m", to: .pinned, before: "b")
        #expect(moved.pinned == ["a", "m", "b", "c"])
        #expect(moved.more.isEmpty)
        #expect(sample.moving("a", to: .hidden).hidden == ["h", "a"])
    }

    @Test func movingWithinATier() {
        #expect(sample.moving("c", to: .pinned, before: "a").pinned == ["c", "a", "b"])
        #expect(sample.moving("a", to: .pinned).pinned == ["b", "c", "a"])
        #expect(sample.moving("a", to: .pinned, before: "a") == sample)
    }

    @Test func whatWasNeverAnIconCannotBeMovedIn() {
        #expect(sample.moving("some dropped text", to: .more) == sample)
    }

    @Test func steppingLeftAndRight() {
        #expect(sample.stepping("b", by: -1).pinned == ["b", "a", "c"])
        #expect(sample.stepping("b", by: 1).pinned == ["a", "c", "b"])
        #expect(sample.stepping("a", by: -1) == sample)
        #expect(sample.stepping("c", by: 1) == sample)
    }

    @Test func aDragInTheBarBecomesTheOrder() {
        // b isn't running: it stays after a.
        #expect(sample.adopting(barOrder: ["c", "x", "a"]).pinned == ["c", "a", "b"])
    }

    @Test func survivesBeingSaved() throws {
        let data = try JSONEncoder().encode(sample)
        #expect(try JSONDecoder().decode(Arrangement.self, from: data) == sample)
    }
}

@Suite struct BarPlanTests {
    private let arrangement = Arrangement(pinned: ["a", "b", "c"], more: ["m"], hidden: [])

    @Test func followedWhenEverythingFits() {
        let plan = BarPlan(folded: [], visible: ["a", "b", "c"], arrangement: arrangement)
        #expect(plan.isFollowed)
        #expect(plan.squeezedOut.isEmpty)
    }

    @Test func notFollowedWhenSwapped() {
        let plan = BarPlan(folded: [], visible: ["b", "a", "c"], arrangement: arrangement)
        #expect(!plan.isFollowed)
        #expect(plan.order == ["a", "b", "c"])
    }

    @Test func iconsThatCannotLeaveStandOnTheLeft() {
        let plan = BarPlan(folded: [], visible: ["a", "m", "b", "c"], arrangement: arrangement)
        #expect(plan.order == ["m", "a", "b", "c"])
        #expect(!plan.isFollowed)
    }

    @Test func theLeftmostMayBeFolded() {
        let plan = BarPlan(folded: ["a"], visible: ["b", "c"], arrangement: arrangement)
        #expect(plan.isFollowed)
        #expect(plan.squeezedOut == ["a"])
    }

    @Test func foldingAnotherOneIsNotTheOrder() {
        #expect(!BarPlan(folded: ["c"], visible: ["a", "b"], arrangement: arrangement).isFollowed)
    }

    @Test func iconsOfOneAppCountOnceWhenTheyTouch() {
        #expect(BarPlan(folded: [], visible: ["a", "a", "b", "c"], arrangement: arrangement).isFollowed)
        #expect(!BarPlan(folded: [], visible: ["a", "b", "a", "c"], arrangement: arrangement).isFollowed)
    }
}

@Suite struct OrderAttemptsTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    private func plan(_ visible: [String]) -> BarPlan { BarPlan(folded: [], visible: visible, arrangement: Arrangement(pinned: ["a", "b", "c"])) }

    @Test func givesUpOnABarThatStaysAsItIs() {
        var attempts = OrderAttempts()
        let results = (0..<5).map { attempts.allow(plan(["b", "a", "c"]), at: start.addingTimeInterval(Double($0) * 1000)) }
        #expect(results == [true, true, true, false, false])
    }

    @Test func aNewScrambleIsPutRightAfterGivingUp() {
        var attempts = OrderAttempts()
        for index in 0..<4 { _ = attempts.allow(plan(["b", "a", "c"]), at: start.addingTimeInterval(Double(index) * 1000)) }
        let isAllowed = attempts.allow(plan(["c", "a", "b"]), at: start.addingTimeInterval(5000))
        #expect(isAllowed)
    }

    @Test func theSameScrambleAfterASuccessCountsAfresh() {
        var attempts = OrderAttempts()
        let results = (0..<5).map { index in
            defer { attempts.didSucceed() }
            return attempts.allow(plan(["b", "a", "c"]), at: start.addingTimeInterval(Double(index) * 1000))
        }
        #expect(results == Array(repeating: true, count: 5))
    }

    @Test func neverKeepsShufflingBackAndForth() {
        var attempts = OrderAttempts()
        let allowed = (0..<100).filter { index in
            attempts.allow(plan(index.isMultiple(of: 2) ? ["b", "a", "c"] : ["c", "a", "b"]), at: start.addingTimeInterval(Double(index)))
        }
        #expect(allowed.count == 6)
        let isAllowedLater = attempts.allow(plan(["a", "c", "b"]), at: start.addingTimeInterval(1000))
        #expect(isAllowedLater)
    }
}

@Suite struct OrderTableTests {
    private let table = OrderTable([
        "status:a::Item-0": 500, "status:b::x": 400, "status:b::y": 300, "status:Tool::Item-0": 250,
        "module:WiFi": 200, "module:BentoBox-0": 160, "module:Clock": 0, "status:gone::Item-0": 450,
    ])

    @Test func swapsTwoApps() throws {
        let next = try #require(table.arranged([["b"], ["a"]]))
        #expect(next["status:b::x"] == 500)
        #expect(next["status:b::y"] == 400)
        #expect(next["status:a::Item-0"] == 300)
        #expect(next["status:gone::Item-0"] == 450)
    }

    @Test func nothingToDo() { #expect(table.arranged([["a"], ["b"]]) == nil) }

    @Test func macOSItemsAreFoundWhateverTheirCase() throws {
        let next = try #require(table.arranged([["com.apple.menuextra.wifi"], ["a"]]))
        #expect(next["module:WiFi"] == 500)
        #expect(next["status:a::Item-0"] == 200)
    }

    @Test func theProgramNameIsAFallback() throws {
        let next = try #require(table.arranged([["com.example.tool", "Tool"], ["a"]]))
        #expect(next["status:Tool::Item-0"] == 500)
    }

    @Test func unknownAppsAreSkipped() { #expect(table.arranged([["unknown"], ["a"], ["b"]]) == nil) }

    @Test func anIconMacOSHasNotFiledYetCanBeAdded() throws {
        let next = try #require(table.adding(owner: "me", autosaveName: "clock").arranged([["a"], ["b"], ["me"]]))
        #expect(next["status:me::clock"]! > 160)
        #expect(next["status:me::clock"]! < next["status:b::y"]!)
        #expect(table.adding(owner: "a", autosaveName: "clock") == table)
    }

    @Test func equalAndLowValuesAreSpreadOut() throws {
        let tied = OrderTable(["status:a::0": 1, "status:b::0": 1, "status:c::0": 1, "module:BentoBox-0": 160])
        let next = try #require(tied.arranged([["a"], ["b"], ["c"]]))
        #expect(next["status:c::0"]! > 160)
        #expect(next["status:b::0"]! > next["status:c::0"]!)
        #expect(next["status:a::0"]! > next["status:b::0"]!)
    }
}
