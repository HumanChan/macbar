// Reads the menu bar through Accessibility, on a queue of its own: these calls block, and one slow app must never
// hold up the UI or Swift's shared thread pool.
import CheeksModel
import Dispatch
import Foundation

public actor BarReader {
    private static let limit: DispatchTimeInterval = .milliseconds(1500)

    private let queue = DispatchQueue(label: "cheeks.bar-reader", qos: .userInitiated)
    private var lastGood = BarSnapshot.empty

    public init() {}

    /// Call before their icons leave the bar, so no read finds them missing.
    public nonisolated func setHiddenOwners(_ owners: Set<String>) { BarWalker.shared.setHiddenOwners(owners) }

    /// Empty without Accessibility permission. When MenuBarAgent doesn't answer in time, the previous snapshot.
    /// Icons of the owners given to `setHiddenOwners` are included while their apps run, as tucked.
    /// macOS rebuilds the bar over a second or two after a change: only two equal reads in a row mean it has settled.
    public func read() async -> BarSnapshot {
        let outcome = await withTimeLimit(Self.limit, on: queue) { () -> Result<BarSnapshot, AXFailure> in
            do throws(AXFailure) {
                return .success(try BarWalker.shared.walk().snapshot)
            } catch {
                return .failure(error)
            }
        }
        switch outcome {
        case .success(let snapshot):
            lastGood = snapshot
            return snapshot
        case nil, .failure(.noAnswer):
            NSLog("[BarReader] MenuBarAgent did not answer in time; keeping the previous snapshot")
            return lastGood
        case .failure(let error):
            NSLog("[BarReader] menu bar unreadable: \(error)")
            return .empty
        }
    }
}
