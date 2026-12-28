import Testing
import Foundation
@testable import Laydio

/// The effects feeder keeps about two seconds on the player node, counted in frames: small reader buffers must not shrink the headroom.
struct FrameBudgetTests {
    @Test func manySmallBuffersFitUnderTheSameBudgetAsOneBigOne() {
        let b = MusicFrameBudget(limit: 88_200)
        for _ in 0..<200 { #expect(b.acquire(441)) }
        #expect(b.waiting == 88_200, "two seconds in 10 ms buffers: far more than four buffers")
    }

    @Test func aFullBudgetWaitsUntilSomethingIsPlayed() async {
        let b = MusicFrameBudget(limit: 1_000)
        #expect(b.acquire(800))
        let r = Flag()
        Task.detached { r.set(b.acquire(400)) }
        #expect(await waitFor(0.2) { r.done } == false, "it does not fit yet")
        b.release(800)
        #expect(await waitFor(2) { r.done }, "released frames let the waiter in")
        #expect(r.value == true)
        #expect(b.waiting == 400)
        b.close()
    }

    @Test func aBufferBiggerThanTheWholeBudgetStillGoesInWhenNothingWaits() async {
        let b = MusicFrameBudget(limit: 1_000)
        let r = Flag()
        Task.detached { r.set(b.acquire(5_000)) }
        #expect(await waitFor(2) { r.done }, "otherwise the loop would stall for good")
        #expect(r.value == true)
        b.close()
    }

    @Test func closingFreesAWaiterAndRefusesLaterOnes() async {
        let b = MusicFrameBudget(limit: 1_000)
        _ = b.acquire(900)
        let r = Flag()
        Task.detached { r.set(b.acquire(500)) }
        #expect(await waitFor(0.1) { r.done } == false)
        b.close()
        #expect(await waitFor(2) { r.done }, "close wakes the waiter")
        #expect(r.value == false)
        #expect(b.acquire(10) == false)
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Bool?
    func set(_ v: Bool) { lock.lock(); result = v; lock.unlock() }
    var done: Bool { lock.lock(); defer { lock.unlock() }; return result != nil }
    var value: Bool? { lock.lock(); defer { lock.unlock() }; return result }
}
