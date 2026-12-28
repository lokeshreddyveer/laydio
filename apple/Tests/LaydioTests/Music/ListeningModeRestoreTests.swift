import Foundation
import Testing
@testable import Laydio

@MainActor @Suite(.serialized) struct ListeningModeRestoreTests {
    private func hub() throws -> (MusicHub, URL, String) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("mode-restore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "moderestore.\(UUID().uuidString)"
        let defaults = try #require(TestDefaults.make(suite))
        let hub = MusicHub(directory: root, defaults: defaults)
        hub.player.stopAndClear()
        return (hub, root, suite)
    }

    @Test func leavingAlbumModeBringsShuffleBack() throws {
        let (hub, root, suite) = try hub()
        defer { TestDefaults.make(suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let modes = MusicListeningModes()
        if modes.mode != .standard { modes.set(.standard, hub: hub) }
        hub.player.shuffle = true
        modes.set(.album, hub: hub)
        #expect(!hub.player.shuffle, "album mode plays in order")
        modes.set(.standard, hub: hub)
        #expect(hub.player.shuffle, "shuffle comes back when the mode ends")
    }

    @Test func shuffleThatWasOffStaysOff() throws {
        let (hub, root, suite) = try hub()
        defer { TestDefaults.make(suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let modes = MusicListeningModes()
        if modes.mode != .standard { modes.set(.standard, hub: hub) }
        hub.player.shuffle = false
        modes.set(.classical, hub: hub)
        modes.set(.standard, hub: hub)
        #expect(!hub.player.shuffle)
    }

    @Test func aModeThatNeverTouchedShuffleLeavesThePersonsChoiceAlone() throws {
        let (hub, root, suite) = try hub()
        defer { TestDefaults.make(suite)?.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let modes = MusicListeningModes()
        if modes.mode != .standard { modes.set(.standard, hub: hub) }
        hub.player.shuffle = false
        modes.set(.study, hub: hub)
        hub.player.shuffle = true   // the person turns it on inside the mode
        modes.set(.standard, hub: hub)
        #expect(hub.player.shuffle, "leaving a mode does not undo what the person chose inside it")
    }
}
