// macOS's saved positions of the menu bar icons, and how to change them to get a certain order.
// The larger the number, the further left the icon. Keys look like "status:com.example.app::Item-0" or "module:WiFi".
import Foundation

public struct OrderTable: Equatable, Sendable {
    public let positions: [String: Double]

    /// macOS keeps these at the right end, whatever their number.
    private static let fixedKeys = ["module:BentoBox-0", "module:Clock"]
    private static let systemPrefix = "com.apple.menuextra."

    public init(_ positions: [String: Double]) { self.positions = positions }

    /// Files an icon that macOS hasn't filed yet, at the right end.
    public func adding(owner: String, autosaveName: String) -> OrderTable {
        guard keys(named: owner).isEmpty else { return self }
        return OrderTable(positions.merging(["status:\(owner)::\(autosaveName)": 0]) { $1 })
    }

    /// - Parameter order: left to right, the names each icon owner may be filed under, best first.
    /// - Returns: all positions, or nil when they already give this order.
    public func arranged(_ order: [[String]]) -> [String: Double]? {
        let keys = order.flatMap(keys(of:))
        let values = keys.compactMap { positions[$0] }.sorted(by: >)
        // The same numbers, handed out in the new order, so icons that aren't involved keep their place among them.
        var lowest = Self.fixedKeys.compactMap { positions[$0] }.max() ?? 0
        var next = positions
        for (key, value) in zip(keys, values).reversed() {
            let position = max(value, lowest + 1)
            next[key] = position
            lowest = position
        }
        return next == positions ? nil : next
    }

    /// Left to right. All icons of one owner stay side by side.
    private func keys(of names: [String]) -> [String] {
        let found = names.lazy.map(keys(named:)).first { !$0.isEmpty } ?? []
        return found.sorted { (positions[$0] ?? 0, $1) > (positions[$1] ?? 0, $0) }
    }

    private func keys(named name: String) -> [String] {
        if name.hasPrefix(Self.systemPrefix) {
            let module = "module:\(name.dropFirst(Self.systemPrefix.count))".lowercased()
            return positions.keys.filter { $0.lowercased() == module }
        }
        return positions.keys.filter { $0.hasPrefix("status:\(name)::") }
    }
}

/// Decides when to stop correcting the order. macOS places some icons its own way, and insisting would only make them
/// jump about.
public struct OrderAttempts: Sendable {
    private static let maxPerSituation = 3
    private static let maxPerPeriod = 6
    private static let period: TimeInterval = 600

    private var current: (plan: BarPlan, count: Int)?
    private var recent: [Date] = []

    public init() {}

    /// The bar is in order. The same disorder may be put right again later.
    public mutating func didSucceed() { current = nil }

    /// Counts as an attempt when it returns true.
    public mutating func allow(_ plan: BarPlan, at now: Date = .now) -> Bool {
        recent = recent.filter { now.timeIntervalSince($0) < Self.period }
        let count = current?.plan == plan ? current?.count ?? 0 : 0
        guard count < Self.maxPerSituation, recent.count < Self.maxPerPeriod else { return false }
        current = (plan, count + 1)
        recent.append(now)
        return true
    }
}
