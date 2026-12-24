import Dispatch
import Foundation
import Synchronization
import Testing
@testable import CheeksBar

struct TimeLimitTests {
    @Test func returnsTheWorkWhenItIsQuick() async {
        #expect(await withTimeLimit(.seconds(5), on: .global()) { 7 } == 7)
    }

    @Test func hungWorkNeitherHoldsTheCallerNorLetsQueuedWorkRunLate() async throws {
        let queue = DispatchQueue(label: "test")
        let hang = DispatchSemaphore(value: 0)
        let ranLate = Flag()
        let start = ContinuousClock.now
        #expect(await withTimeLimit(.milliseconds(100), on: queue) { hang.wait(); return 1 } == nil)
        #expect(await withTimeLimit(.milliseconds(100), on: queue) { ranLate.value.store(true, ordering: .relaxed); return 2 } == nil)
        #expect(ContinuousClock.now - start < .seconds(2))
        hang.signal()
        await withCheckedContinuation { done in queue.async { done.resume() } }
        let didRunLate = ranLate.value.load(ordering: .relaxed)
        #expect(!didRunLate)
    }
}

private final class Flag: Sendable { let value = Atomic(false) }
