import AppKit
import CheeksModel
import Testing
@testable import CheeksBar

struct IdentityTests {
    @Test func everySymbolExists() {
        let items = Array(SystemItems.menuExtras.values) + Array(SystemItems.agents.values)
        for symbol in items.map(\.symbol) + [SystemItems.fallbackSymbol, "switch.2"] {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }
    }

    @Test func unknownExtrasUseTheirSpokenNameWithoutItsState() {
        let item = SystemItems.menuExtra("com.apple.menuextra.novelty", label: "Novelty, connected")
        #expect(item == SystemItem(name: "Novelty", symbol: SystemItems.fallbackSymbol))
        #expect(SystemItems.menuExtra("com.apple.menuextra.novelty", label: nil).name == "novelty")
    }

    @Test func appleAgentsCountAsSystemItems() {
        let owner = Owner(pid: 7, bundleID: "com.apple.TextInputMenuAgent", name: "TextInputMenuAgent")
        let item = BarClassifier.classify(bar(RawNode(role: .appIcon(owner: owner, identifier: nil), frame: slot(1058, 44)))).snapshot.items[0]
        #expect(item.kind == .system(symbol: "keyboard"))
        #expect(item.id == "com.apple.TextInputMenuAgent")
    }

    @Test func helpersBelongToTheOutermostApp() {
        #expect(OwnerDirectory.outermostApp(of: "/Applications/A.app/Contents/Library/LoginItems/B.app/Contents/MacOS/B")?.path == "/Applications/A.app")
        #expect(OwnerDirectory.outermostApp(of: "/Applications/Side.app/Contents/Resources/daemon")?.path == "/Applications/Side.app")
        #expect(OwnerDirectory.outermostApp(of: "/opt/homebrew/bin/tray") == nil)
    }

    @Test func aProcessThatQuitHasNoOwner() throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/true")
        try process.run()
        process.waitUntilExit()
        #expect(OwnerDirectory().owner(of: process.processIdentifier) { nil } == nil)
        #expect(OwnerDirectory().owner(of: getpid()) { nil } != nil)
    }
}
