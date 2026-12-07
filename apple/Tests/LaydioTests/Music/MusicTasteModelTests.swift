import Foundation
import Testing
@testable import Laydio

@Suite("Taste model")
struct MusicTasteModelTests {
    private func track(_ title: String, artist: String, album: String, year: String, ms: Int64 = 200_000) -> MusicTrack {
        MusicTrack(id: title, providerID: "p", title: title, durationMs: ms, artists: [MusicArtistRef(id: artist, name: artist)],
                   album: MusicAlbumRef(id: album, title: album, releaseDate: year))
    }

    /// A listener who plays two families of songs in separate sessions, never mixing them, and skips the other family when it comes up.
    private func listener(now: Date) -> (history: [PlayRecord], rockA: MusicTrack, rockNew: MusicTrack, popA: MusicTrack, popNew: MusicTrack) {
        let rock = (0..<5).map { track("rock\($0)", artist: "Band\($0 % 3)", album: "RockAlbum", year: "1995") }
        let pop = (0..<5).map { track("pop\($0)", artist: "Star\($0 % 3)", album: "PopAlbum", year: "2020") }
        var h: [PlayRecord] = []
        var t = now.addingTimeInterval(-20 * 86_400)
        for day in 0..<12 {
            for s in (day % 2 == 0 ? rock : pop) + (day % 2 == 0 ? rock : pop) { h.append(PlayRecord(track: s, at: t, playedMs: 190_000)); t += 220 }
            t += 4 * 3600
        }
        let rockNew = track("rockNew", artist: "Newcomer", album: "RockAlbum", year: "1995")
        let popNew = track("popNew", artist: "Fresh", album: "PopAlbum", year: "2020")
        return (h, rock[0], rockNew, pop[0], popNew)
    }

    @Test func aSongNextToWhatYouPlayIsCloserThanOneFromAnotherWorld() {
        let now = Date()
        let l = listener(now: now)
        // only rock is liked and played last: the taste leans to it
        let model = MusicTasteModel.train(history: l.history, liked: [l.rockA], now: now)
        #expect(model.isUseful)
        let session = model.session(playing: l.rockA, before: [])
        #expect(session != nil)
        let near = model.fit(l.rockNew, session: session!) ?? -1, far = model.fit(l.popNew, session: session!) ?? -1
        #expect(near > far, "a new artist on the same album and era sits nearer than a pop one: \(near) vs \(far)")
    }

    @Test func trainingIsRepeatable() {
        let now = Date()
        let l = listener(now: now)
        let a = MusicTasteModel.train(history: l.history, liked: [], now: now), b = MusicTasteModel.train(history: l.history, liked: [], now: now)
        #expect(a.affinity(of: l.rockNew) == b.affinity(of: l.rockNew))
    }

    @Test func aNewListenerGetsNoBoost() {
        let m = MusicTasteModel.train(history: [], liked: [], now: Date())
        #expect(!m.isUseful)
        #expect(m.boost(track("x", artist: "a", album: "b", year: "2000")) == 1)
    }

    @Test func autoplayPutsTheSessionFirstInsideItsBand() {
        let now = Date()
        let l = listener(now: now)
        let model = MusicTasteModel.train(history: l.history, liked: [], now: now)
        let session = model.session(playing: l.rockA, before: [])!
        var ctx = MusicAutoplayContext()
        ctx.tasteFit = { t in model.fit(t, session: session) }
        // the pop song is ranked first by its source; the rock one follows the session and the two ranks are a band step apart
        let pool = [MusicAutoplayCandidate(track: l.popNew, reason: MusicAutoplayReason(.radio), rank: 0),
                    MusicAutoplayCandidate(track: l.rockNew, reason: MusicAutoplayReason(.radio), rank: 30)]
        var rng = MusicSeededRNG(seed: 1)
        let picks = MusicAutoplaySelector.select(pool, context: ctx, policy: MusicAutoplayLanguagePolicy(seedScript: nil, allowed: []), want: 1, offline: false, using: &rng)
        #expect(picks.first?.track.uid == l.rockNew.uid)
    }

    @Test func tileBanditSinksAnArtistShownOftenAndNeverStarted() {
        var a = HomeShelfAffinity()
        let items = (0..<3).map { i in var h = HomeItem.make(MusicTrack(id: "t\(i)", providerID: "p", title: "t\(i)", durationMs: 200_000, artists: [MusicArtistRef(id: "x", name: "Ignored")])); h.artistKey = "ignored"; return h }
        let sec = HomeSection(id: "quickPicks", kind: .quickPicks, title: "q", reason: nil, items: items)
        var loved = items[0]; loved.artistKey = "loved"
        for _ in 0..<12 { a.noteShown([sec, HomeSection(id: "rediscover", kind: .rediscover, title: "r", reason: nil, items: [loved])]); a.noteEngaged(artistKey: "loved") }
        var ignored = 0.0, lovedF = 0.0
        for seed in 1...40 { ignored += a.tileFactor(artistKey: "ignored", seed: UInt64(seed)); lovedF += a.tileFactor(artistKey: "loved", seed: UInt64(seed)) }
        #expect(lovedF > ignored)
        #expect(HomeShelfAffinity().tileFactor(artistKey: "ignored", seed: 1) == 1, "no evidence, no change")
    }
}
