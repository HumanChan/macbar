import CheeksModel
import Foundation
import Testing
@testable import MacBarCore

@MainActor
@Suite struct AppSettingsTests {
    private let store: UserDefaults

    init() {
        let name = "macbar.tests.\(UUID().uuidString)"
        store = UserDefaults(suiteName: name)!
        store.removePersistentDomain(forName: name)
    }

    @Test func firstLaunch() {
        let settings = AppSettings(store: store)
        #expect(settings.arrangement.isEmpty)
        #expect(settings.zones == ["America/New_York"])
        #expect(settings.isManaging)
        #expect(settings.hotKey == .standard)
        #expect(!settings.hasLaunchedBefore)
        #expect(settings.originalPositions == nil)
    }

    @Test func everythingSurvivesRelaunch() {
        let before = AppSettings(store: store)
        before.arrangement = Arrangement(pinned: ["a"], more: ["b"], hidden: ["c"])
        before.zones = []
        before.isManaging = false
        before.hotKey = HotKey(keyCode: 1, modifiers: 0x0100)
        before.hasLaunchedBefore = true
        before.originalPositions = ["status:a::Item-0": 12]
        let after = AppSettings(store: store)
        #expect(after.arrangement == before.arrangement)
        #expect(after.zones.isEmpty)
        #expect(!after.isManaging)
        #expect(after.hotKey == HotKey(keyCode: 1, modifiers: 0x0100))
        #expect(after.hasLaunchedBefore)
        #expect(after.originalPositions == ["status:a::Item-0": 12])
    }

    @Test func aRemovedShortcutStaysRemoved() {
        AppSettings(store: store).hotKey = nil
        #expect(AppSettings(store: store).hotKey == nil)
    }

    @Test func damagedDataStartsAfresh() {
        store.set(Data("nonsense".utf8), forKey: "arrangement")
        store.set(Data("nonsense".utf8), forKey: "hotKey")
        let settings = AppSettings(store: store)
        #expect(settings.arrangement.isEmpty)
        #expect(settings.hotKey == .standard)
    }
}
