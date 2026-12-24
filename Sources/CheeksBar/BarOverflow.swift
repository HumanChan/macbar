// Opens and closes macOS's own overflow, the only state in which a folded icon can be picked up.
import CheeksModel
import Foundation

public enum BarOverflow {
    /// Synchronous, so it can also run while the app is quitting. Takes a few milliseconds.
    public static func setOpen(_ isOpen: Bool) {
        do throws(AXFailure) {
            try BarWalker.shared.setOverflowOpen(isOpen)
        } catch {
            NSLog("[BarOverflow] could not \(isOpen ? "open" : "close"): \(error)")
        }
    }
}
