import Foundation
import Testing
@testable import Laydio

@Suite("Overlapping loads") struct LoadGenerationTests {
    @Test func onlyTheNewestLoadMayClearTheLoadingState() {
        var gen = LoadGeneration()
        let first = gen.begin()
        let second = gen.begin()
        #expect(!gen.isCurrent(first), "an earlier load that ends late must leave the spinner to the newer one")
        #expect(gen.isCurrent(second))
        let third = gen.begin()
        #expect(!gen.isCurrent(second) && gen.isCurrent(third))
    }
}

@MainActor @Suite("Home graph shelves: stopped loads") struct HomeGraphStopTests {
    @Test func aStoppedGraphBuildDoesNotLeaveTheSkeletonUp() async throws {
        let model = MusicHomeFeedModel(defaults: TestDefaults.make("home-stop-" + UUID().uuidString)!)
        let task = Task { await model.applyGraph(key: "k", seed: 1, force: false) { _ in try? await Task.sleep(for: .seconds(30)); return .empty } }
        try await Task.sleep(for: .milliseconds(80))
        #expect(model.graphPhase == .loading)
        task.cancel()
        _ = await task.value
        #expect(model.graphPhase == .idle)
    }
}


@Suite("One at a time")
struct OneAtATimeTests {
    @Test func aSecondRequestWhileOneRunsIsTurnedAway() {
        var gate = OneAtATime()
        let first = gate.begin()
        let second = gate.begin()
        #expect(first && !second)
        #expect(gate.started == 1)
        gate.finish()
        let third = gate.begin()
        #expect(third)
        #expect(gate.started == 2)
    }
}
