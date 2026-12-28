import Foundation
import Testing
@testable import Laydio

@Suite("Language from the graph") struct GraphLanguageTests {
    private func track(_ uid: String, _ title: String) -> MusicTrack {
        MusicTrack(id: uid, providerID: "t", title: title, durationMs: 1000, artists: [MusicArtistRef(id: "", name: "Someone")])
    }
    private func song(_ g: MusicInMemoryGraph, _ uid: String) async throws -> MusicEntityID {
        try await g.upsert(MusicEntityDraft(kind: .recording, name: "S" + uid, externalIDs: [ExternalID(.provider, "t:" + uid)])).id
    }
    private func work(_ g: MusicInMemoryGraph, _ kind: MusicEntityKind, _ name: String, lang: String?) async throws -> MusicEntityID {
        try await g.upsert(MusicEntityDraft(kind: kind, name: name, lang: lang, externalIDs: [ExternalID(.provider, "t:" + name)])).id
    }
    private func link(_ g: MusicInMemoryGraph, _ a: MusicEntityID, _ p: MusicPredicate, _ b: MusicEntityID) async throws {
        _ = try await g.addEdge(MusicEdge(subject: a, predicate: p, object: b), provenance: GraphTestSupport.mb)
    }

    @Test func eachSongTakesTheLanguageOfItsOwnThenItsFilmThenItsAlbumThenTheAlbumsFilm() async throws {
        let g = MusicInMemoryGraph()
        let viaFilm = try await song(g, "film"), viaAlbum = try await song(g, "album"), viaOst = try await song(g, "ost"), lost = try await song(g, "lost")
        // the song itself states Telugu
        _ = try await g.upsert(MusicEntityDraft(kind: .recording, name: "Sown", lang: "te", externalIDs: [ExternalID(.provider, "t:own")])).id
        let film = try await work(g, .film, "Film Te", lang: "te")
        let album = try await work(g, .album, "Album Ta", lang: "ta")
        let plain = try await work(g, .album, "Album None", lang: nil)
        let ostFilm = try await work(g, .film, "Film Ml", lang: "ml")
        try await link(g, viaFilm, .featuredIn, film)
        try await link(g, viaAlbum, .trackOn, album)
        try await link(g, viaOst, .trackOn, plain)
        try await link(g, plain, .soundtrackOf, ostFilm)
        let tracks = ["own", "film", "album", "ost", "lost"].map { track($0, "Latin Title \($0)") }
        let counted = CountingStore(g)
        let out = await MusicGraphLanguage.languages(of: tracks, store: counted)
        #expect(out[tracks[0].uid]?.code == "te")
        #expect(out[tracks[1].uid]?.code == "te")
        #expect(out[tracks[2].uid]?.code == "ta")
        #expect(out[tracks[3].uid]?.code == "ml")
        #expect(out[tracks[4].uid] == nil)
        // a handful of round trips for all five songs, not several per song
        #expect(counted.batchCalls <= 6 && counted.entityCalls == 0, "batches \(counted.batchCalls), single \(counted.entityCalls)")
    }

    @Test func theFilmWinsOverTheAlbumWhenBothStateALanguage() async throws {
        let g = MusicInMemoryGraph()
        let both = try await song(g, "both")
        let film = try await work(g, .film, "Film Hi", lang: "hi")
        let album = try await work(g, .album, "Album Ta", lang: "ta")
        try await link(g, both, .trackOn, album)
        try await link(g, both, .featuredIn, film)
        let out = await MusicGraphLanguage.languages(of: [track("both", "Latin Title both")], store: g)
        #expect(out[track("both", "x").uid]?.code == "hi")
    }
}
