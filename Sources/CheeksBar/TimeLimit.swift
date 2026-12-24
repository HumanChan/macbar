// Runs blocking work on a queue, but never makes the caller wait longer than `limit`.
// Accessibility calls can't be cancelled, so work that overruns finishes unheard.
import Dispatch
import Synchronization

func withTimeLimit<Value: Sendable>(
    _ limit: DispatchTimeInterval, on queue: DispatchQueue, _ work: @escaping @Sendable () -> Value
) async -> Value? {
    await withCheckedContinuation { continuation in
        let reply = SingleReply(continuation)
        queue.async {
            // Work still queued behind a hung call when its caller gave up must not run late.
            guard reply.isAwaited else { return }
            reply.send(work())
        }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + limit) { reply.send(nil) }
    }
}

private final class SingleReply<Value: Sendable>: Sendable {
    private let continuation: Mutex<CheckedContinuation<Value?, Never>?>

    init(_ continuation: CheckedContinuation<Value?, Never>) { self.continuation = Mutex(continuation) }

    var isAwaited: Bool { continuation.withLock { $0 != nil } }

    func send(_ value: Value?) {
        let waiting = continuation.withLock { waiting in
            defer { waiting = nil }
            return waiting
        }
        waiting?.resume(returning: value)
    }
}
