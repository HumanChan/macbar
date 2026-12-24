// The decisions behind reading the bar, kept free of clocks and AppKit so they can be tested.
import Foundation

/// Reads overlap and can finish out of order. Each takes a ticket when it starts;
/// a result counts only if nothing that started later has already landed.
public struct ReadLedger: Sendable {
    private var lastIssued = 0
    private var lastAccepted = 0
    public init() {}

    public mutating func begin() -> Int {
        lastIssued += 1
        return lastIssued
    }

    public mutating func accept(_ ticket: Int) -> Bool {
        guard ticket > lastAccepted, ticket <= lastIssued else { return false }
        lastAccepted = ticket
        return true
    }
}

/// When Cheeks has any reason to look at the clock at all.
public enum Heartbeat: Hashable, Sendable {
    /// macOS sends no event when Accessibility is granted, so someone has to ask.
    case permission
    /// Apps can add or drop an icon without launching or quitting.
    case tidy

    public static func needed(isPermitted: Bool, isAskingForPermission: Bool, isTidy: Bool) -> Heartbeat? {
        guard isPermitted else { return isAskingForPermission ? .permission : nil }
        return isTidy ? .tidy : nil
    }

    public var interval: Duration {
        switch self {
        case .permission: .seconds(1)
        case .tidy: .seconds(10)
        }
    }
}

/// At login icons keep arriving for a while. The bar is stable once two reads in a row match.
public struct StabilityGate: Sendable {
    private var previous: BarSnapshot?
    public init() {}

    public mutating func isStable(after snapshot: BarSnapshot) -> Bool {
        defer { previous = snapshot }
        return snapshot.ownFrame != nil && snapshot == previous
    }
}
