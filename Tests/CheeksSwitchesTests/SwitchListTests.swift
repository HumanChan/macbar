import Foundation
import Testing
@testable import CheeksSwitches

/// The shape Control Center writes: owner, record, owner, record…
func listData(_ apps: [(id: String, isOn: Bool, owners: [String])]) -> Data {
    let entries: [Any] = apps.flatMap { app -> [Any] in
        [
            ["bundle": ["_0": app.id]],
            [
                "location": ["bundle": ["_0": app.id]], "isAllowed": app.isOn, "somethingNew": 7,
                "menuItemLocations": app.owners.map { ["bundle": ["_0": $0]] },
            ],
        ]
    }
    return try! PropertyListSerialization.data(fromPropertyList: entries, format: .binary, options: 0)
}

struct SwitchListTests {
    let data = listData([("a", true, ["a"]), ("b", false, ["b"]), ("c", true, ["c.helper"])])

    @Test func readsEveryApp() throws {
        let list = try #require(SwitchList(data))
        #expect(list.apps.map(\.id) == ["a", "b", "c"])
        #expect(list.apps.map(\.isOn) == [true, false, true])
    }

    @Test func switchesOnlyWhatWasAsked() throws {
        let list = try #require(SwitchList(data)?.switching(["a", "unknown"], on: false))
        #expect(list.apps.map(\.isOn) == [false, false, true])
    }

    @Test func leavesEverythingElseInTheRecordAlone() throws {
        let list = try #require(SwitchList(data)?.switching(["a"], on: false)?.switching(["a"], on: true))
        let before = try PropertyListSerialization.propertyList(from: data, format: nil) as? NSArray
        let after = try PropertyListSerialization.propertyList(from: list.data, format: nil) as? NSArray
        #expect(before == after)
    }

    @Test func isNilWhenNothingWouldChange() throws {
        let list = try #require(SwitchList(data))
        #expect(list.switching(["b"], on: false) == nil)
        #expect(list.switching([], on: false) == nil)
    }

    @Test func findsTheAppBehindAHelpersIcon() throws {
        let list = try #require(SwitchList(data))
        #expect(list.app(drawing: "c.helper")?.id == "c")
        #expect(list.app(drawing: "a")?.id == "a")
        #expect(list.app(drawing: "unlisted") == nil)
    }

    @Test func refusesAFormItDoesNotKnow() throws {
        #expect(SwitchList(Data("nonsense".utf8)) == nil)
        let odd = try PropertyListSerialization.data(fromPropertyList: [["bundle": ["_0": "a"]]], format: .binary, options: 0)
        #expect(SwitchList(odd) == nil)
        let renamed = try PropertyListSerialization.data(fromPropertyList: [["bundle": ["_0": "a"]], ["isShown": true]], format: .binary, options: 0)
        #expect(SwitchList(renamed) == nil)
    }

    @Test func knowsProgramsWithoutABundleIDByTheirPath() throws {
        let program: [String: Any] = ["adhocBinary": ["_0": ["relative": "file:///opt/my%20tools/tray"]]]
        let entries: [Any] = [program, ["isAllowed": true, "menuItemLocations": [program]]]
        let list = try #require(SwitchList(PropertyListSerialization.data(fromPropertyList: entries, format: .binary, options: 0)))
        #expect(list.app(drawing: "/opt/my tools/tray")?.isOn == true)
        #expect(list.switching(["/opt/my tools/tray"], on: false)?.apps.first?.isOn == false)
    }

    @Test func linkingAddsOnlyTheAppsOwnIcon() throws {
        let list = try #require(SwitchList(data)?.linking(["a", "c", "unknown"]))
        #expect(list.apps.map(\.iconOwners) == [["a"], ["b"], ["c", "c.helper"]])
        #expect(list.apps.map(\.isOn) == [true, false, true])
        let expected = listData([("a", true, ["a"]), ("b", false, ["b"]), ("c", true, ["c.helper", "c"])])
        #expect(try PropertyListSerialization.propertyList(from: list.data, format: nil) as? NSArray
            == PropertyListSerialization.propertyList(from: expected, format: nil) as? NSArray)
        #expect(list.linking(["a", "c"]) == nil)
    }
}
