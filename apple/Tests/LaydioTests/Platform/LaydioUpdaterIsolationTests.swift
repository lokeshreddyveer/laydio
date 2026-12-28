import Testing
@testable import Laydio

/// The updater writes its own state to the app's real preferences and checks the network, so an isolated launch must never start it.
struct LaydioUpdaterIsolationTests {
    @Test func theUpdaterRunsOnlyInTheDownloadableAppOutsideTests() {
        #expect(LaydioUpdater.shouldRun(hasFeed: true, isolated: false))
        #expect(!LaydioUpdater.shouldRun(hasFeed: true, isolated: true), "an isolated launch leaves the real preferences alone")
        #expect(!LaydioUpdater.shouldRun(hasFeed: false, isolated: false), "a build without a feed stays quiet")
    }
}
