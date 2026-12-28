import Testing
import Foundation
@testable import Laydio

/// "Delete everything Music keeps" has to reach what Explore keeps too: which countries, languages and categories were browsed.
@MainActor @Suite(.serialized) struct ExploreWipeTests {
    @Test func deletingEverythingForgetsWhatExploreRememberedAboutTheSources() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("wipe-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "wipe.\(UUID().uuidString)"
        let defaults = try #require(TestDefaults.make(suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let hub = MusicHub(directory: root, defaults: defaults)
        hub.player.stopAndClear()
        await ExploreModel.sharedObservations.recordSuccess("deezer|IN|hi|rock")
        let item = MusicBrowseItem.track(MusicTrack(id: "t", providerID: "p", title: "Song", durationMs: 1000, artists: [MusicArtistRef(id: "", name: "Artist")]))
        await ExploreModel.sharedChartCache.store("IN|hi", kind: .weeklyChart, tracks: [item], now: Date())
        let page = ExploreCataloguePage(albums: [MusicAlbum(id: "a", providerID: "p", title: "A", artists: [], thumbnails: [])], songs: [], artists: [], tags: [], total: 1)
        _ = try await ExploreModel.sharedCatalogueCache.loader(over: { @Sendable _, _ in page })(ExploreCatalogueQuery(genre: "rock"), .albums)
        let seeded = (await ExploreModel.sharedObservations.count, await ExploreModel.sharedChartCache.count, await ExploreModel.sharedCatalogueCache.count)
        #expect(seeded == (1, 1, 1))

        await hub.wipeAll()

        #expect(await ExploreModel.sharedObservations.count == 0)
        #expect(await ExploreModel.sharedChartCache.count == 0)
        #expect(await ExploreModel.sharedCatalogueCache.count == 0)
    }

    @Test func theQueueAndTheRenameJournalAreGoneAfterDeletingEverything() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("wipe-left-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "wipe.left.\(UUID().uuidString)"
        let defaults = try #require(TestDefaults.make(suite))
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let hub = MusicHub(directory: root, defaults: defaults)
        hub.player.stopAndClear()
        _ = hub.player.enqueue([MusicTrack(id: "t", providerID: "p", title: "Song", durationMs: 1000, artists: [MusicArtistRef(id: "", name: "Artist")])])
        hub.pendingMoves.add(old: "local:a", from: "/Music/a.mp3", to: "/Music/b.mp3", root: "/Music")
        #expect(!hub.player.queue.isEmpty && !hub.pendingMoves.moves.isEmpty)

        await hub.wipeAll()

        #expect(hub.player.queue.isEmpty, "a restored queue would show what was listened to")
        #expect(hub.pendingMoves.moves.isEmpty)
        #expect(MusicPendingMoves(directory: root).moves.isEmpty, "and nothing is left on disk")
    }
}
