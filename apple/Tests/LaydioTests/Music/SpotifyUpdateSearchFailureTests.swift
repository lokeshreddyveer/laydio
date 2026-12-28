import Testing
import Foundation
@testable import Laydio

/// "Update from Spotify": a song whose search failed is not a miss. It must not be cached as "not found" nor marked as already seen, so the next check tries it again.
@MainActor
struct SpotifyUpdateSearchFailureTests {
    private final class Switch: @unchecked Sendable {
        private let lock = NSLock(); private var down = true
        var isDown: Bool { get { lock.withLock { down } } set { lock.withLock { down = newValue } } }
    }

    nonisolated private static func song(_ title: String) -> MusicTrack {
        MusicTrack(id: title.lowercased(), providerID: "p", title: title, durationMs: 200_000, artists: [MusicArtistRef(id: "ada", name: "Ada")])
    }

    @Test func aFailedSearchIsRetriedAtTheNextCheck() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("spotify-update-\(UUID().uuidString)", isDirectory: true)
        let defaults = TestDefaults.make("spotify-update.\(UUID().uuidString)")!
        defer { try? FileManager.default.removeItem(at: dir) }
        let library = MusicLibrary(directory: dir.appendingPathComponent("lib"), debounce: .milliseconds(1))
        let playlist = library.createPlaylist(name: "Mine", tracks: [Self.song("Alpha")])
        let alpha = ImportSourceTrack(spotifyID: "sp-alpha", title: "Alpha", artists: ["Ada"], album: nil, durationMs: 200_000, explicit: nil)
        let beta = ImportSourceTrack(spotifyID: "sp-beta", title: "Beta", artists: ["Ada"], album: nil, durationMs: 200_000, explicit: nil)
        let list = ImportList(kind: .playlist, name: "Mine", owner: nil, coverURL: nil, shareURL: "https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M", tracks: [alpha, beta])
        let spotifyDown = Switch()
        let job = SpotifyImportJob(registry: MusicRegistry(defaults: defaults), library: library, directory: dir, defaults: defaults,
                                   searcher: { q in
                                       if q.localizedCaseInsensitiveContains("beta") {
                                           if spotifyDown.isDown { throw MusicError.network("HTTP 503") }
                                           return [Self.song("Beta")]
                                       }
                                       return [Self.song("Alpha")]
                                   },
                                   reader: { _ in list }, sleeper: { _ in })
        job.sources.set(SpotifySourceRecord(url: list.shareURL ?? "", keys: ["sp-alpha"], checked: Date()), for: playlist.id)

        _ = try await job.update(playlist: playlist.id)
        #expect(job.cache.lookup("sp-beta") == nil, "an outage is not a 'not found'")
        #expect(job.sources.record(for: playlist.id)?.keys == ["sp-alpha"], "the song that could not be searched is still new")
        #expect(library.playlist(id: playlist.id)?.tracks.count == 1)

        spotifyDown.isDown = false
        let second = try await job.update(playlist: playlist.id)
        #expect(second.added == 1)
        #expect(library.playlist(id: playlist.id)?.tracks.map(\.title) == ["Alpha", "Beta"])
    }
}
