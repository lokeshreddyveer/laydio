import Foundation
import Testing
@testable import Laydio

@Suite("Visualizer use")
struct VisualizerUseTests {
    @Test func theTapStaysOnUntilEveryVisualizerHasEnded() {
        var c = MusicVisualizerUseCounter()
        let a = UUID(), b = UUID()
        c.begin(a); c.begin(b)
        c.end(a)
        #expect(!c.isEmpty)
        c.end(b)
        #expect(c.isEmpty)
    }

    @Test func endingTwiceForOneTokenDoesNotEndAnotherVisualizer() {
        var c = MusicVisualizerUseCounter()
        let window = UUID(), inline = UUID()
        c.begin(window); c.begin(inline)
        c.end(window); c.end(window)
        #expect(!c.isEmpty)
    }

    @Test func beginningTwiceIsOneUse() {
        var c = MusicVisualizerUseCounter()
        let t = UUID()
        c.begin(t); c.begin(t)
        c.end(t)
        #expect(c.isEmpty)
    }

    @Test func thePreferencesDecideWhetherTheTapRunsWhileAVisualizerIsOpen() {
        var c = MusicVisualizerUseCounter()
        let t = UUID()
        #expect(!c.tapShouldRun(allowed: true))
        c.begin(t)
        #expect(c.tapShouldRun(allowed: true))
        #expect(!c.tapShouldRun(allowed: false))
        c.end(t)
        #expect(!c.tapShouldRun(allowed: true))
    }
}
