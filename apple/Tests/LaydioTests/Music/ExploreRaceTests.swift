import Foundation
import Testing
@testable import Laydio

@Suite("Explore deadline race and load gate") struct ExploreRaceTests {
    @Test func aFastAnswerWinsAndIsReturnedAtOnce() async throws {
        let v = try await MusicStreamResolver.withDeadline(5) { 42 }
        #expect(v == 42)
    }

    @Test(.timeLimit(.minutes(1))) func aSlowAnswerTimesOutWithoutWaitingForTheWork() async {
        do {
            // the deadline passes when the test says (now); the work ignores cancellation and would answer only after ten minutes
            _ = try await MusicStreamResolver.withDeadline(0.1, wait: { _ in }) { () async throws -> Int in
                // Work that ignores cancellation and takes much longer than the deadline.
                await withCheckedContinuation { c in DispatchQueue.global().asyncAfter(deadline: .now() + 600) { c.resume() } }
                return 1
            }
            Issue.record("expected a timeout")
        } catch {
            var isTimeout = false
            if case MusicError.network(let m) = error { isTimeout = m == "timed out" }
            #expect(isTimeout, "only the deadline may end this call; the caller does not wait for work that ignores cancellation")
        }
    }

    @Test func aWorkErrorComesThroughAsItIs() async {
        struct Boom: Error {}
        do { _ = try await MusicStreamResolver.withDeadline(5) { () async throws -> Int in throw Boom() }; Issue.record("expected an error") }
        catch { #expect(error is Boom) }
    }

    @Test func cancellingTheCallerEndsTheRace() async {
        let t = Task { () async -> Bool in
            do { _ = try await MusicStreamResolver.withDeadline(30) { () async throws -> Int in try await Task.sleep(nanoseconds: 20_000_000_000); return 1 }; return false }
            catch { return true }
        }
        try? await Task.sleep(nanoseconds: 50_000_000)
        t.cancel()
        #expect(await t.value)
    }

    @Test(.timeLimit(.minutes(1))) func aBadDurationDoesNotCrash() async throws {
        // A deadline that is not a number counts as the shortest one: the wait asked for is the shortest, and slow work times out instead of waiting for ever.
        final class Asked: @unchecked Sendable { let l = NSLock(); var v: [TimeInterval] = []; func add(_ x: TimeInterval) { l.lock(); v.append(x); l.unlock() } }
        let asked = Asked()
        var timedOut = false
        do {
            _ = try await MusicStreamResolver.withDeadline(.nan, wait: { asked.add($0) }) { () async throws -> Int in
                await withCheckedContinuation { c in DispatchQueue.global().asyncAfter(deadline: .now() + 600) { c.resume() } }
                return 1
            }
        } catch MusicError.network(let m) { timedOut = m == "timed out" } catch { timedOut = false }
        #expect(timedOut)
        #expect(asked.v == [0.01], "a deadline that is not a number becomes the shortest wait")
    }

    @Test func theLoadGateNeverLetsMoreThanSixRunAtOnce() async {
        let gate = MusicExploreLoadGate()
        final class Counter: @unchecked Sendable { var now = 0, peak = 0; let l = NSLock()
            func enter() { l.lock(); now += 1; peak = max(peak, now); l.unlock() }
            func leave() { l.lock(); now -= 1; l.unlock() } }
        let c = Counter()
        await withTaskGroup(of: Void.self) { g in
            for _ in 0..<12 {
                g.addTask {
                    guard await gate.enter() else { return }; c.enter()
                    try? await Task.sleep(nanoseconds: 20_000_000)
                    c.leave(); await gate.leave()
                }
            }
        }
        #expect(c.peak <= MusicExploreLoadGate.limit && c.peak >= 1, "peak was \(c.peak)")
    }

    @Test func aWaitingRowThatIsCancelledLeavesTheLineAtOnce() async {
        let gate = MusicExploreLoadGate()
        for _ in 0..<MusicExploreLoadGate.limit { _ = await gate.enter() }
        let waiter = Task { await gate.enter() }
        try? await Task.sleep(nanoseconds: 50_000_000)
        waiter.cancel()
        let got = await waiter.value
        #expect(got == false)
        for _ in 0..<MusicExploreLoadGate.limit { await gate.leave() }
    }
}

/// The deadline race on the real clock, run on request one at a time (`LAYDIO_REAL_CLOCK_TESTS=1 swift test --no-parallel --filter RealClock`): wall-clock bounds only mean something
/// when nothing else competes for the threads.
@Suite("Explore deadline race, real clock", .serialized, .enabled(if: ProcessInfo.processInfo.environment["LAYDIO_REAL_CLOCK_TESTS"] != nil))
struct ExploreRaceRealClockTests {
    @Test func aSlowAnswerTimesOutInTime() async {
        let start = Date()
        do {
            _ = try await MusicStreamResolver.withDeadline(0.1) { () async throws -> Int in
                await withCheckedContinuation { c in DispatchQueue.global().asyncAfter(deadline: .now() + 3) { c.resume() } }
                return 1
            }
            Issue.record("expected a timeout")
        } catch { #expect(Date().timeIntervalSince(start) < 1.5) }
    }

    @Test func aBadDurationTimesOutAtOnce() async {
        let start = Date()
        _ = try? await MusicStreamResolver.withDeadline(.nan) { () async throws -> Int in
            await withCheckedContinuation { c in DispatchQueue.global().asyncAfter(deadline: .now() + 3) { c.resume() } }
            return 1
        }
        #expect(Date().timeIntervalSince(start) < 1.5)
    }
}
