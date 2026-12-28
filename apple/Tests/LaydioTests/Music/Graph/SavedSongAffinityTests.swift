import Foundation
import Testing
@testable import Laydio

private typealias T = GraphTestSupport

@Suite("Affinity: songs the person saved") struct SavedSongAffinityTests {
    @Test func likedAndPlaylistSongsFeedTheSavedFilmVector() async throws {
        let g = MusicInMemoryGraph()
        let ids = try await g.upsert([
            T.recording("Song", uid: "p:song"),
            MusicEntityDraft(kind: .film, name: "Some Film", year: 2010, externalIDs: [ExternalID(.tmdbMovie, "55")]),
        ]).map(\.id)
        _ = try await g.addEdges([MusicEdgeClaim(MusicEdge(subject: ids[0], predicate: .featuredIn, object: ids[1]), T.claim("tmdb"))])
        let resolver = MusicAffinityEventResolver(store: g, lookup: { uid in uid == "p:song" ? ids[0] : nil })
        let now = Date()
        let liked = await resolver.savedEvents(from: [MusicSavedSong(providerUID: "p:song", at: now, inPlaylist: false)])
        let v = MusicAffinityBuilder.build(events: liked, now: now, since: nil)
        #expect(v.savedFilm[ids[1]] ?? 0 > 0)
        let unknown = await resolver.savedEvents(from: [MusicSavedSong(providerUID: "p:other", at: now, inPlaylist: true)])
        #expect(unknown.isEmpty)
    }

    @Test func savedSongsAreListedOnceNewestLikeFirst() {
        func track(_ id: String) -> MusicTrack { MusicTrack(id: id, providerID: "p", title: id, durationMs: 1, artists: [MusicArtistRef(id: "", name: "A")]) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let list = MusicRecommenderRuntime.savedSongs(liked: [track("a"), track("b")], playlists: [LocalPlaylist(name: "P", tracks: [track("b"), track("c")], created: now.addingTimeInterval(-5 * 86_400))], cutoff: nil, now: now)
        #expect(list.map(\.providerUID) == [track("a").uid, track("b").uid, track("c").uid])
        #expect(list[0].at > list[1].at)
        #expect(list[2].inPlaylist && !list[0].inPlaylist)
    }

    @Test func afterAResetOnlyLaterSavesCount() {
        func track(_ id: String) -> MusicTrack { MusicTrack(id: id, providerID: "p", title: id, durationMs: 1, artists: [MusicArtistRef(id: "", name: "A")]) }
        let now = Date(timeIntervalSince1970: 1_800_000_000), reset = now.addingTimeInterval(-10 * 86_400)
        let dates = [track("old").uid: now.addingTimeInterval(-30 * 86_400), track("new").uid: now.addingTimeInterval(-2 * 86_400)]
        let list = MusicRecommenderRuntime.savedSongs(liked: [track("new"), track("old"), track("undated")], playlists: [], addedAt: { dates[$0] }, cutoff: reset, now: now)
        #expect(list.map(\.providerUID) == [track("new").uid])
        #expect(list[0].at == now.addingTimeInterval(-2 * 86_400))
    }
}
