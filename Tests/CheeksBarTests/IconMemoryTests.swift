import ApplicationServices
import CheeksModel
import Foundation
import Testing
@testable import CheeksBar

struct IconMemoryTests {
    private static let one = app("One", 1010), two = app("Two", 1050, 32, pid: 101)
    private let hidden: Set<String> = ["com.example.One"], running: [String: pid_t] = ["com.example.One": 100]

    private func seeded() -> IconMemory<String> {
        var memory = IconMemory<String>()
        _ = memory.recall(bar(Self.one, Self.two), keys: ["one", "two"], gone: [])
        return memory
    }

    @Test func anIconWePutAwayStaysAndCanBePressed() throws {
        var memory = seeded()
        let result = memory.recall(bar(Self.two), keys: ["two"], gone: [], hidden: hidden, running: running)
        #expect(result.snapshot.items.map(\.name) == ["One", "Two"])
        let one = try #require(result.snapshot.items.first)
        #expect(one.placement == .tucked && one.frame.maxX <= 0 && one.frame.width == 38)
        #expect(result.keys[one.id] == "one")
    }

    @Test func anIconItsAppHidIsLeftOut() {
        var memory = seeded()
        #expect(memory.recall(bar(Self.two), keys: ["two"], gone: []).snapshot.items.map(\.name) == ["Two"])
        #expect(memory.entries.count == 2)
    }

    @Test func goneIconsAreForgotten() {
        var memory = seeded()
        _ = memory.recall(bar(Self.two), keys: ["two"], gone: ["one"])
        #expect(memory.entries.map(\.key) == ["two"])
    }

    @Test func aHiddenAppThatQuitsDisappearsAndReturnsWithoutAButton() {
        var memory = seeded()
        let quit = memory.recall(bar(Self.two), keys: ["two"], gone: ["one"], hidden: hidden)
        #expect(quit.snapshot.items.map(\.name) == ["Two"])
        let back = memory.recall(bar(Self.two), keys: ["two"], gone: [], hidden: hidden, running: ["com.example.One": 555])
        #expect(back.snapshot.items.map(\.name) == ["One", "Two"])
        #expect(back.snapshot.items[0].pid == 555)
        #expect(back.keys["com.example.One"] == nil)
    }

    @Test func onlyIconsWithoutAButtonNeedLookingUp() {
        var memory = seeded()
        #expect(memory.ownersWithoutButton(gone: []).isEmpty)
        #expect(memory.ownersWithoutButton(gone: ["one"]) == ["com.example.One"])
        _ = memory.recall(bar(Self.two), keys: ["two"], gone: ["one"], hidden: hidden)
        #expect(memory.ownersWithoutButton(gone: []) == ["com.example.One"])
    }

    @Test func onceShownAgainItHasItsOldIDAndANewButton() {
        var memory = seeded()
        _ = memory.recall(bar(Self.two), keys: ["two"], gone: ["one"], hidden: hidden, running: running)
        let shown = memory.recall(bar(app("One", 1010, pid: 555), Self.two), keys: ["new", "two"], gone: [], hidden: hidden, running: running)
        #expect(shown.snapshot.items.map(\.id) == ["com.example.One", "com.example.Two"])
        #expect(shown.snapshot.items[0].placement == .visible)
        #expect(shown.keys["com.example.One"] == "new")
        #expect(memory.entries.count == 2)
        let away = memory.recall(bar(Self.two), keys: ["two"], gone: [], hidden: hidden, running: running)
        #expect(away.keys["com.example.One"] == "new")
    }

    @Test func aTwinKeepsItsOwnIDWhenTheOtherIsUnlisted() {
        var memory = IconMemory<String>()
        _ = memory.recall(bar(app("Twin", 1010), app("Twin", 1050)), keys: ["a", "b"], gone: [])
        let result = memory.recall(bar(app("Twin", 1010)), keys: ["b"], gone: [])
        #expect(result.keys == ["com.example.Twin": "a", "com.example.Twin@2": "b"])
    }

    @Test func ownAndSystemIconsAreNotRemembered() {
        var memory = IconMemory<String>()
        _ = memory.recall(bar(app("Cheeks", 1276, pid: ownPID), extra("wifi", 1214, 22)), keys: ["own", "wifi"], gone: [])
        #expect(memory.entries.isEmpty)
    }

    /// Taking the app for its icon would give the real one a second id.
    @Test func tellsAnAppFromItsIcon() {
        #expect(AXNode.application(getpid(), timeout: 0.1).isApplication)
        #expect(!AXNode(AXUIElementCreateSystemWide(), timeout: 0.1).isApplication)
    }
}
