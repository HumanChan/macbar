import CheeksModel
import CheeksSwitches
import Testing
@testable import CheeksTidy

@MainActor @Suite struct TidyControllerTests {
    private func rig() -> Rig { Rig(FakeBar("a", "b", "own", "c", "d", "sysWifi", "sysClock"), shows: ["c", "sysWifi", "sysClock"]) }

    @Test func putsAwayEverythingThatWasNotChosen() async {
        let rig = rig()
        await rig.tidy()
        #expect(rig.bar.off == ["a", "b", "d"])
        #expect(rig.bar.shown == ["c", "sysWifi", "sysClock"])
        #expect(rig.mover.moves == 0)
    }

    @Test func hiddenIconsStayInTheSnapshot() async {
        let rig = rig()
        await rig.tidy()
        #expect(rig.bar.read().items.filter { $0.placement == .tucked }.map(\.id) == ["a", "b", "d"])
    }

    @Test func switchingOffPutsEverythingBackAtOnce() async {
        let rig = rig()
        await rig.tidy()
        rig.controller.setTidy(false)
        #expect(rig.bar.off.isEmpty && !rig.controller.isOn && rig.controller.hidden.isEmpty)
    }

    @Test func switchingOffDuringAReadIsFinal() async {
        let rig = rig()
        rig.controller.readBar = {
            try? await Task.sleep(for: .milliseconds(5))
            return rig.bar.read()
        }
        for delay in stride(from: 1, through: 20, by: 1) {
            rig.controller.setTidy(true)
            try? await Task.sleep(for: .milliseconds(delay))
            rig.controller.setTidy(false)
            try? await Task.sleep(for: .milliseconds(15))
            #expect(rig.bar.off.isEmpty && !rig.controller.isOn)
        }
    }

    @Test func aNewIconIsPutAwayToo() async {
        let rig = rig()
        await rig.tidy()
        rig.bar.icons.insert(.init(id: "new", owner: "new"), at: 0)
        let before = rig.settled
        rig.controller.barDidChange()
        await rig.wait { rig.settled > before }
        #expect(rig.bar.off.contains("new"))
    }

    @Test func anAppThatQuitsStaysAwayForNextTime() async {
        let rig = rig()
        await rig.tidy()
        rig.bar.icons.removeAll { $0.id == "a" }
        let before = rig.settled
        rig.controller.barDidChange()
        await rig.wait { rig.settled > before }
        #expect(rig.bar.off.contains("a"))
    }

    @Test func iconsWithoutASwitchStayAndAreNotMistakenForHidden() async {
        let rig = rig()
        rig.bar.withoutSwitch = ["b"]
        await rig.tidy()
        #expect(rig.bar.off == ["a", "d"])
        #expect(rig.controller.hidden == ["a", "d"])
        #expect(rig.failures.isEmpty)
    }

    @Test func anIconThatIgnoresItsSwitchIsLinkedToIt() async {
        let rig = rig()
        rig.bar.deaf = ["b"]
        await rig.tidy()
        #expect(rig.bar.links == 1)
        #expect(!rig.bar.read().items.contains { $0.id == "b" && $0.placement == .visible })
    }

    @Test func linksNothingThatObeys() async {
        let rig = rig()
        await rig.tidy()
        #expect(rig.bar.links == 0)
    }

    @Test func anIconThatWontObeyHoldsNothingUp() async {
        let rig = rig()
        rig.bar.deaf = ["b"]
        rig.bar.hopeless = ["b"]
        await rig.tidy()
        #expect(rig.controller.isSwitchedOff("b") && rig.failures.isEmpty)
        let start = ContinuousClock.now
        #expect(await rig.arrange(["sysWifi", "sysClock"]) == .done)
        #expect(ContinuousClock.now - start < .milliseconds(200))
    }

    @Test func oneChosenIconKeepsItsWholeAppInTheBar() async {
        let rig = Rig(FakeBar("x#1", "x#2", "y", "own"), shows: ["x#2"])
        await rig.tidy()
        #expect(rig.bar.off == ["y"])
    }

    @Test func withoutAccessItSaysSoAndIsOff() async {
        let rig = rig()
        rig.bar.failure = .noAccess
        await rig.tidy()
        #expect(rig.failures == [.noAccess])
        #expect(!rig.controller.isOn && rig.bar.known.isEmpty)
    }

    @Test func oneCollisionWithControlCenterIsRetried() async {
        let rig = rig()
        rig.bar.failure = .notSaved
        rig.bar.failuresLeft = 1
        await rig.tidy()
        #expect(rig.failures.isEmpty && rig.bar.off == ["a", "b", "d"])
    }

    @Test func aBarThatIsGoneIsLeftAlone() async {
        let rig = rig()
        rig.bar.isBlank = true
        rig.controller.setTidy(true)
        try? await Task.sleep(for: .milliseconds(40))
        #expect(rig.bar.calls.isEmpty && rig.failures.isEmpty && rig.controller.isOn)
    }

    @Test func failingToPutThingsBackIsReported() async {
        let rig = rig()
        var problem: SwitchFailure?
        rig.controller.couldNotPutBack = { problem = $0 }
        await rig.tidy()
        rig.bar.failure = .notSaved
        rig.controller.reset()
        #expect(problem == .notSaved)
    }

    // MARK: - Lending

    private func isVisible(_ id: String) -> (BarSnapshot) -> Bool {
        { $0.items.contains { $0.id == id && $0.placement == .visible } }
    }

    @Test func aLentIconIsInTheBarOnlyMeanwhile() async {
        let rig = rig()
        await rig.tidy()
        var during: Set<String> = []
        #expect(await rig.controller.lend("a", isBack: isVisible("a")) { during = rig.bar.off })
        #expect(during == ["b", "d"])
        await rig.wait { rig.bar.off.contains("a") }
        #expect(rig.bar.off == ["a", "b", "d"])
    }

    @Test func anIconThatDoesNotComeBackIsNotPressed() async {
        let rig = rig()
        await rig.tidy()
        var isPressed = false
        #expect(await !rig.controller.lend("a", isBack: { _ in false }) { isPressed = true })
        #expect(!isPressed)
    }

    @Test func switchingOffWhileLendingWins() async {
        let rig = rig()
        await rig.tidy()
        _ = await rig.controller.lend("a", isBack: { _ in true }) { rig.controller.setTidy(false) }
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.bar.off.isEmpty)
    }

    // MARK: - The user's own switches

    @Test func whatTheUserTurnsOnIsReportedAndLeftAlone() async {
        let rig = rig()
        rig.controller.wereTurnedOn = { rig.wanted += $0 }
        await rig.tidy()
        rig.bar.turnedOnByUser = ["b"]
        rig.controller.barDidChange()
        await rig.wait { rig.wanted.contains("b") }
        #expect(rig.bar.off == ["a", "d"] && !rig.controller.isSwitchedOff("b"))
    }

    @Test func resettingTriesAgain() async {
        let rig = rig()
        await rig.tidy()
        rig.bar.failure = .notSaved
        rig.bar.failuresLeft = 2
        rig.controller.reset()
        #expect(rig.bar.off.isEmpty)
    }
}

@MainActor @Suite struct ArrangingTests {
    private func rig() -> Rig { Rig(FakeBar("a", "b", "c", "own", "d", "e", "sysClock"), shows: ["d", "e", "sysClock"]) }

    @Test func bringsAnIconBackAndPutsItInPlace() async {
        let rig = rig()
        await rig.tidy()
        #expect(await rig.arrange(["d", "b", "e", "sysClock"]) == .done)
        #expect(rig.bar.shown == ["d", "b", "e", "sysClock"])
        #expect(rig.mover.moves == 1)
    }

    @Test func puttingAwayNeedsNoMouse() async {
        let rig = rig()
        rig.isUserBusy = true
        await rig.tidy()
        #expect(await rig.arrange(["e", "sysClock"]) == .done)
        #expect(rig.bar.shown == ["e", "sysClock"] && rig.mover.moves == 0)
    }

    @Test func puttingAwaySwitchesTidyingOn() async {
        let rig = rig()
        #expect(await rig.arrange(["d", "sysClock"]) == .done)
        #expect(rig.controller.isOn && rig.bar.off == ["a", "b", "c", "e"])
    }

    @Test func reorderingAloneSwitchesNothing() async {
        let rig = rig()
        #expect(await rig.arrange(["a", "b", "c", "e", "d", "sysClock"], folds: false) == .done)
        #expect(rig.bar.shown == ["a", "b", "c", "e", "d", "sysClock"])
        #expect(rig.bar.calls.isEmpty && !rig.controller.isOn)
    }

    @Test func opensTheOverflowForAFoldedIconAndClosesIt() async {
        let rig = rig()
        rig.bar.folded = 2
        #expect(await rig.arrange(["b", "c", "a", "d", "e", "sysClock"], folds: false) == .done)
        #expect(rig.mover.moves > 0 && !rig.bar.isOverflowOpen)
    }

    @Test func givesUpOnAnIconThatWontMove() async {
        let rig = rig()
        rig.mover.behaviour = .misses
        await rig.tidy()
        #expect(await rig.arrange(["e", "d", "sysClock"]) == .failed("e"))
        #expect(rig.mover.moves == 2)
    }

    @Test func neverFightsTheUser() async {
        let rig = rig()
        await rig.tidy()
        rig.isUserBusy = true
        #expect(await rig.arrange(["e", "d", "sysClock"]) == .userIsBusy)
        #expect(rig.mover.moves == 0)
    }

    @Test func theNewestOrderWins() async {
        let rig = rig()
        await rig.tidy()
        rig.controller.arrange(BarOrder(shown: ["a", "d", "e", "sysClock"], foldsTheRest: true))
        #expect(await rig.arrange(["d", "c", "sysClock"]) == .done)
        #expect(rig.bar.shown == ["d", "c", "sysClock"])
        #expect(rig.outcomes.count == 1)
    }

    @Test func withoutAccessTheOrderIsReportedBack() async {
        let rig = rig()
        rig.bar.failure = .noAccess
        #expect(await rig.arrange(["d"]) == .blocked(.noAccess))
        #expect(!rig.controller.isOn)
    }

    @Test func resettingReportsOnce() async {
        let rig = rig()
        rig.mover.behaviour = .hangs
        rig.controller.arrange(BarOrder(shown: ["e", "d", "sysClock"], foldsTheRest: true))
        await rig.wait { rig.mover.moves > 0 }
        rig.controller.reset()
        try? await Task.sleep(for: .milliseconds(30))
        #expect(rig.outcomes == [.cancelled])
        #expect(rig.bar.off.isEmpty)
    }
}
