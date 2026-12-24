// Puts the icons of the bar in order, one drag at a time, reading the settled bar again after each.
import CheeksModel
import CheeksSwitches
import Foundation

public enum ArrangeOutcome: Equatable, Sendable {
    case done
    /// The id of the icon that would not move, when there is one to name.
    case failed(String?)
    /// Nothing could be put away or brought back.
    case blocked(SwitchFailure)
    case userIsBusy
    case cancelled
}

@MainActor
final class BarArranger {
    struct Timing {
        var busyPoll: Duration = .milliseconds(100)
        var busyLimit: Duration = .seconds(30)
        var unfoldLimit: Duration = .seconds(5)
    }

    struct Bar {
        /// A settled bar, or nil when there is none to be had.
        let read: () async -> BarSnapshot?
        let setOverflowOpen: (Bool) -> Void
    }

    private struct Attempt: Hashable {
        let id: String
        let order: [String]
    }

    private static let maxTries = 2

    private let mover: any IconMover
    private let isUserBusy: () -> Bool
    private let timing: Timing
    private var hasOpenedOverflow = false

    init(mover: any IconMover, isUserBusy: @escaping () -> Bool, timing: Timing = Timing()) {
        self.mover = mover
        self.isUserBusy = isUserBusy
        self.timing = timing
    }

    /// `order` is asked for again before every drag, so a change made meanwhile is simply followed.
    func arrange(_ order: () -> [String], on bar: Bar) async -> ArrangeOutcome {
        let outcome = await moveUntilDone(order, on: bar)
        closeOverflow(on: bar)
        return outcome
    }

    var isDragging: Bool { mover.isDragging }

    /// Lets go and puts macOS's overflow back, synchronously.
    func finishNow(on bar: Bar) {
        mover.finishNow()
        closeOverflow(on: bar)
    }

    private func closeOverflow(on bar: Bar) {
        guard hasOpenedOverflow else { return }
        hasOpenedOverflow = false
        bar.setOverflowOpen(false)
    }

    private func moveUntilDone(_ order: () -> [String], on bar: Bar) async -> ArrangeOutcome {
        var tries: [Attempt: Int] = [:]
        while true {
            guard let now = await bar.read() else { return Task.isCancelled ? .cancelled : .failed(nil) }
            guard BarPlan.nextMove(in: now, for: order()) != nil else { return .done }
            guard await waitForQuiet() else { return Task.isCancelled ? .cancelled : .userIsBusy }

            // Whatever kept the user busy may have been in the bar.
            guard let fresh = await bar.read() else { return Task.isCancelled ? .cancelled : .failed(nil) }
            let wanted = order()
            guard var move = BarPlan.nextMove(in: fresh, for: wanted) else { return .done }
            if move.isFolded {
                guard let ready = await unfold(order, on: bar) else {
                    return Task.isCancelled ? .cancelled : .failed(move.id)
                }
                move = ready
            }
            guard !isUserBusy() else { continue }

            let outcome = await mover.move(move.frame, to: move.target)
            guard !Task.isCancelled else { return .cancelled }
            switch outcome {
            case .interrupted: continue
            case .notPossible: return .failed(move.id)
            case .dropped:
                let attempt = Attempt(id: move.id, order: wanted)
                tries[attempt, default: 0] += 1
                guard let after = await bar.read() else { return Task.isCancelled ? .cancelled : .failed(move.id) }
                let next = BarPlan.nextMove(in: after, for: order())
                if next == nil { return .done }
                if next?.id == move.id, tries[attempt]! >= Self.maxTries { return .failed(move.id) }
            }
        }
    }

    /// Opens macOS's overflow. Returns the same kind of move with frames that are true now.
    private func unfold(_ order: () -> [String], on bar: Bar) async -> BarPlan.Move? {
        let deadline = ContinuousClock.now + timing.unfoldLimit
        while !Task.isCancelled {
            guard let now = await bar.read(), let next = BarPlan.nextMove(in: now, for: order()) else { return nil }
            if !next.isFolded || BarPlan.canPickUp(next.frame, in: now) { return next }
            if !now.isOverflowOpen, now.overflowFrame != nil {
                hasOpenedOverflow = true
                bar.setOverflowOpen(true)
            }
            guard ContinuousClock.now < deadline else { return nil }
            try? await Task.sleep(for: timing.busyPoll)
        }
        return nil
    }

    private func waitForQuiet() async -> Bool {
        let deadline = ContinuousClock.now + timing.busyLimit
        while isUserBusy() {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: timing.busyPoll)
            guard !Task.isCancelled else { return false }
        }
        return !Task.isCancelled
    }
}
