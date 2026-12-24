import Foundation
import Testing
@testable import CheeksSwitches

@MainActor
private final class FakeStore: SwitchStore {
    var data: Data?
    var writes = 0
    var accepts = true
    var onWrite: () -> Void = {}
    init(_ data: Data?) { self.data = data }
    func read() -> Data? { data }
    func write(_ data: Data) -> Bool {
        writes += 1
        onWrite()
        if accepts { self.data = data }
        return accepts
    }
    var off: [String] { data.flatMap { SwitchList($0) }?.apps.filter { !$0.isOn }.map(\.id) ?? [] }
}

@MainActor @Suite final class MenuBarSwitchesTests {
    private let suite = "cheeks.tests.\(UUID().uuidString)"
    private let store = FakeStore(listData([("a", true, ["a"]), ("b", true, ["b"]), ("c", true, ["c.helper"]), ("off", false, ["off"])]))
    private lazy var notes = UserDefaults(suiteName: suite)!
    private var hasAccess = true

    deinit { UserDefaults().removePersistentDomain(forName: suite) }

    private func make() -> MenuBarSwitches { MenuBarSwitches(hasAccess: { self.hasAccess }, list: store, notes: notes) }

    @Test func turnsAppsOffAndBackOn() throws {
        let switches = make()
        #expect(try switches.keepOut(["a", "b"]) == StillIn())
        #expect(store.off == ["a", "b", "off"])
        try switches.keepOut(["b"])
        #expect(store.off == ["b", "off"])
        try switches.keepOut([])
        #expect(store.off == ["off"])
        #expect(switches.turnedOff.isEmpty)
    }

    @Test func neverTurnsOnWhatTheUserTurnedOff() throws {
        let switches = make()
        try switches.keepOut(["off", "a"])
        #expect(switches.turnedOff == ["a"])
        try switches.keepOut([])
        #expect(store.off == ["off"])
    }

    @Test func anotherLaunchCleansUpAfterACrash() throws {
        try make().keepOut(["a"])
        try make().keepOut([])
        #expect(store.off == ["off"])
    }

    @Test func writesTheNoteBeforeTheSwitch() throws {
        let switches = make()
        var noted: Set<String> = []
        store.onWrite = { noted = switches.turnedOff }
        try switches.keepOut(["a"])
        #expect(noted == ["a"])
    }

    @Test func namesTheAppsWithoutASwitch() throws {
        #expect(try make().keepOut(["a", "unlisted"]) == StillIn(unswitchable: ["unlisted"]))
        #expect(store.off == ["a", "off"])
    }

    @Test func neverUsesTheSwitchCheeksItselfHangsOn() throws {
        let switches = MenuBarSwitches(hasAccess: { true }, list: store, notes: notes, ownIDs: ["c.helper"])
        #expect(try switches.keepOut(["a", "c"]) == StillIn(unswitchable: ["c"]))
        #expect(store.off == ["a", "off"])
    }

    @Test func aHelpersIconIsSwitchedThroughItsApp() throws {
        let switches = make()
        try switches.keepOut(["c.helper"])
        #expect(store.off == ["c", "off"])
        try switches.keepOut(["c.helper"])
        #expect(store.writes == 1)
    }

    @Test func keepsTheNoteWhenSavingFails() throws {
        let switches = make()
        try switches.keepOut(["a"])
        store.accepts = false
        #expect(throws: SwitchFailure.notSaved) { try switches.keepOut([]) }
        #expect(switches.turnedOff == ["a"])
    }

    @Test func saysWhyItCannot() {
        hasAccess = false
        #expect(throws: SwitchFailure.noAccess) { try make().keepOut(["a"]) }
        #expect(throws: Never.self) { try make().keepOut([]) }
        hasAccess = true
        store.data = Data("new format".utf8)
        #expect(throws: SwitchFailure.unreadable) { try make().keepOut(["a"]) }
        #expect(store.writes == 0)
    }

    @Test func aSwitchSharedWithAnIconThatStaysIsLeftOn() throws {
        #expect(try make().keepOut(["a", "c.helper"], sparing: ["c"]) == StillIn(unswitchable: ["c.helper"]))
        #expect(store.off == ["a", "off"])
    }

    private func setByHand(_ ids: Set<String>, on isOn: Bool) { store.data = SwitchList(store.data!)!.switching(ids, on: isOn)!.data }

    @Test func oneAppTurnedBackOnByHandStaysOn() throws {
        let switches = make()
        try switches.keepOut(["a", "b"])
        setByHand(["a"], on: true)
        #expect(try switches.keepOut(["a", "b"]) == StillIn(wantedByUser: ["a"]))
        #expect(store.off == ["b", "off"] && switches.turnedOff == ["b"])
    }

    @Test func aListSavedOverByControlCenterIsPutRight() throws {
        let switches = make()
        try switches.keepOut(["a", "b"])
        setByHand(["a", "b"], on: true)
        #expect(try switches.keepOut(["a", "b"]) == StillIn())
        #expect(store.off == ["a", "b", "off"])
    }

    @Test func aFailedChangeLeavesNoFalseNote() {
        store.accepts = false
        let switches = make()
        #expect(throws: SwitchFailure.notSaved) { try switches.keepOut(["a"]) }
        #expect(switches.turnedOff.isEmpty)
    }

    @Test func anAppMissingFromTheListIsStillTurnedOnLater() throws {
        let switches = make()
        try switches.keepOut(["a", "b"])
        store.data = listData([("b", false, ["b"])])
        try switches.keepOut([])
        #expect(switches.turnedOff == ["a"])
        store.data = listData([("a", false, ["a"]), ("b", true, ["b"])])
        try switches.keepOut([])
        #expect(store.off.isEmpty && switches.turnedOff.isEmpty)
    }

    @Test func aFailedChangeKeepsOlderNotes() throws {
        let switches = make()
        try switches.keepOut(["a"])
        store.accepts = false
        // What a rejected write may look like from here: on in memory, still off on disk.
        store.onWrite = { [store] in store.data = SwitchList(store.data!)!.switching(["a"], on: true)!.data; store.onWrite = {} }
        #expect(throws: SwitchFailure.notSaved) { try switches.keepOut([]) }
        #expect(switches.turnedOff == ["a"])
    }

    @Test func nothingIsTurnedOffWithoutABackup() throws {
        let original = store.data!
        var saved: [Data] = [], canSave = true
        let switches = MenuBarSwitches(hasAccess: { true }, list: store, notes: notes) { if canSave { saved.append($0) }; return canSave }
        try switches.keepOut(["a"])
        #expect(saved == [original])
        canSave = false
        #expect(throws: SwitchFailure.notBackedUp) { try switches.keepOut(["a", "b"]) }
        #expect(store.off == ["a", "off"] && switches.turnedOff == ["a"])
        #expect(!switches.link(["c"]))
        // Putting icons back never waits for a backup.
        try switches.keepOut([])
        #expect(store.off == ["off"])
    }

    @Test func linksAnAppToItsSwitchOnce() throws {
        let switches = make()
        #expect(switches.link(["c"]))
        #expect(!switches.link(["c"]) && store.writes == 1)
        #expect(store.off == ["off"])
        hasAccess = false
        #expect(!switches.link(["c"]))
    }
}
