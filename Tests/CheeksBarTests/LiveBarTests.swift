// Reads the real menu bar. Off by default: needs Accessibility permission and a logged-in desktop.
// CHEEKS_LIVE=1 swift test --filter LiveBarTests
import CheeksModel
import Foundation
import Testing
@testable import CheeksBar

@Suite(.enabled(if: ProcessInfo.processInfo.environment["CHEEKS_LIVE"] != nil))
struct LiveBarTests {
    @Test func readsTheRealBar() async {
        let reader = BarReader()
        var snapshot = BarSnapshot.empty
        for attempt in 1...6 {
            let elapsed = await ContinuousClock().measure { snapshot = await reader.read() }
            print("read \(attempt): \(elapsed)")
        }
        for item in snapshot.items {
            print(item.placement, item.frame.minX, item.frame.width, item.kind, "|", item.name, "|", item.id, "|", item.bundleURL?.path ?? "-")
        }
        print("own", snapshot.ownFrame as Any, "overflow", snapshot.overflowFrame as Any, "leading", snapshot.leadingLimit)
        #expect(!snapshot.items.isEmpty)
        #expect(Set(snapshot.items.map(\.id)).count == snapshot.items.count)
    }
}
