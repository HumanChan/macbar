import CheeksModel
import Testing
@testable import CheeksBar

struct BarClassifierTests {
    @Test func everythingFitsWithoutAChevron() {
        let snapshot = BarClassifier.classify(bar(
            extra("battery", 1138.5, 26), extra("clock", 1364.5, 127.5),
            app("Notes", 1058.5), app("Cheeks", 1276.5, pid: ownPID)
        )).snapshot
        #expect(snapshot.items.map(\.name) == ["Notes", tr("电池", "Battery"), tr("时钟", "Clock")])
        #expect(snapshot.items.allSatisfy { $0.placement == .visible })
        #expect(snapshot.overflowFrame == nil)
        #expect(snapshot.ownFrame == slot(1276.5, 38))
        #expect(snapshot.leadingLimit == 848.5)
    }

    @Test func iconsStackedOnTheChevronAreTucked() {
        let snapshot = BarClassifier.classify(bar(
            app("A", 1010), app("B", 991, 57), app("C", 1016, 32), chevron, app("D", 1058.5)
        )).snapshot
        #expect(snapshot.items.map(\.name) == ["A", "B", "C", "D"])
        #expect(snapshot.items.map(\.placement) == [.tucked, .tucked, .tucked, .visible])
        #expect(snapshot.overflowFrame == slot(1031, 18))
    }

    @Test func tuckedOrderComesFromAccessibilityNotFrames() {
        let snapshot = BarClassifier.classify(bar(app("Wide", 991, 57), app("Narrow", 1016, 32), app("Middle", 1010), chevron)).snapshot
        #expect(snapshot.items.map(\.name) == ["Wide", "Narrow", "Middle"])
    }

    @Test func visibleIconsAreOrderedLeftToRight() {
        let snapshot = BarClassifier.classify(bar(extra("wifi", 1214.5, 22), app("Right", 1244.5), app("Left", 1058.5))).snapshot
        #expect(snapshot.items.map(\.name) == ["Left", "Wi-Fi", "Right"])
    }

    /// Button frames, measured with the chevron at 1033.5+18.
    @Test(arguments: [(1019.0, 24.0), (1017, 34), (992, 59), (1011, 40), (1005, 46)])
    func foldedButtonsAreTuckedWhateverTheirWidth(x: Double, width: Double) {
        #expect(BarClassifier.placement(of: slot(x, width), overflow: slot(1033.5, 18)) == .tucked)
    }

    @Test(arguments: [(1065.0, 24.0), (1095, 36), (1058.5, 38)])
    func buttonsAfterTheChevronAreVisible(x: Double, width: Double) {
        #expect(BarClassifier.placement(of: slot(x, width), overflow: slot(1033.5, 18)) == .visible)
    }

    @Test func aSlidingIconCountsAsVisibleOnceMostlyPastTheChevron() {
        #expect(BarClassifier.placement(of: slot(1020, 38), overflow: chevron.frame) == .tucked)
        #expect(BarClassifier.placement(of: slot(1040, 38), overflow: chevron.frame) == .visible)
    }

    // MARK: - Our own icon

    @Test func ownIconIsNeverListedAndHasNoFrameWhileFolded() {
        let snapshot = BarClassifier.classify(bar(app("Cheeks", 1010, pid: ownPID), app("A", 1010), chevron)).snapshot
        #expect(snapshot.ownFrame == nil)
        #expect(snapshot.items.map(\.name) == ["A"])
    }

    @Test func ownIconCanBeMissing() {
        #expect(BarClassifier.classify(bar(app("A", 1058.5))).snapshot.ownFrame == nil)
    }

    // MARK: - Pills

    @Test func lastPillSetsTheLeadingLimitAndIsNotAnItem() {
        let snapshot = BarClassifier.classify(bar(pill(888, 65.5), pill(969.5, 49), app("A", 1058.5))).snapshot
        #expect(snapshot.leadingLimit == 1018.5)
        #expect(snapshot.items.count == 1)
    }

    // MARK: - Ids

    @Test func idsUseBundleThenIdentifierThenOrdinal() {
        let result = BarClassifier.classify(bar(
            app("Meter", 1100, identifier: "cpu"), app("Meter", 1140, identifier: "ram"), app("Twin", 1180), app("Twin", 1220)
        ))
        #expect(result.snapshot.items.map(\.id) == ["com.example.Meter#cpu", "com.example.Meter#ram", "com.example.Twin", "com.example.Twin@2"])
        #expect(result.nodeIndex["com.example.Twin@2"] == 3)
    }

    @Test func idsSurviveARelaunchAndAFold() {
        let before = BarClassifier.classify(bar(app("A", 1058.5, pid: 100))).snapshot.items[0]
        let after = BarClassifier.classify(bar(app("A", 1010, pid: 4321), chevron)).snapshot.items[0]
        #expect(before.id == after.id)
        #expect(after.placement == .tucked)
    }

    @Test func bareExecutablesAreKnownByPath() {
        let owner = Owner(pid: 5, executablePath: "/opt/tray", name: "Tray")
        let item = BarClassifier.classify(bar(RawNode(role: .appIcon(owner: owner, identifier: nil), frame: slot(1058, 38)))).snapshot.items[0]
        #expect(item.id == "/opt/tray")
        #expect(item.bundleID == nil)
    }
}
